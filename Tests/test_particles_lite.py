"""Synthetic effect graphs only: no game content is embedded in these tests."""
import copy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import particles_lite as p


def graph(count=30, label="Dust", renderer="Sprite", extra="", condition="Once"):
    mesh = ('MeshType="System" MeshShape="Quad" MeshFilePath=""' if renderer == "Sprite"
            else 'MeshType="Mesh" MeshFilePath="target\\data\\prein\\effects\\gfx\\ms_fragment_test.jxm"')
    return (f'<?xml version="1.0" encoding="utf-8"?>\r\n'
            f'<effect xmlns="{p.NS}" xmlns:mstns="{p.NS}" '
            'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">\r\n'
            f'<mstns:Element xsi:type="mstns:EmitterType" name="Emitter_1" label="{label}" '
            f'enable="true" SpawnCondition="{condition}" SpawnCount="{count}" LifeMin="1" LifeMax="3" />\r\n'
            f'<mstns:Element xsi:type="mstns:MaterialType" name="Material_1" enable="true" '
            f'RendererType="{renderer}" {mesh} />\r\n'
            '<mstns:Connection outputNode="Material_1" outputPin="0" inputNode="Emitter_1" '
            f'inputPin="4" enable="true" />{extra}\r\n</effect>').encode("utf-8")


class EmissionRules(unittest.TestCase):
    def test_only_selected_count_changes_bom_and_format_preserved(self):
        original = b"\xef\xbb\xbf" + graph()
        modified, changes, _ = p.modify_effect(original, "test_break.jpx")
        self.assertEqual(modified, original.replace(b'SpawnCount="30"', b'SpawnCount="24"'))
        self.assertEqual(len(changes), 1)

    def test_rounding_never_exceeds_twenty_percent(self):
        for count in (5, 6, 9, 10, 31, 99, 1000, 999999):
            with self.subTest(count=count):
                _, changes, _ = p.modify_effect(graph(count), "test_break.jpx")
                new = int(changes[0]["new"])
                self.assertGreaterEqual(5 * new, 4 * count)
                self.assertLess(new, count)

    def test_small_impacts_and_unknown_counts_are_preserved(self):
        for count in (0, 1, 2, 3, 4, "3.5", "-1", 1000001):
            with self.subTest(count=count):
                original = graph(count)
                self.assertEqual(p.modify_effect(original, "test_break.jpx")[:2], (original, []))

    def test_visual_mesh_and_collision_parameters(self):
        collision = ('<mstns:Element xsi:type="mstns:CollisionType" name="Collision_1" '
                     'enable="true" Bounce="0.5" />'
                     '<mstns:Connection outputNode="Collision_1" inputNode="Emitter_1" '
                     'inputPin="7" enable="true" />')
        original = graph(renderer="Mesh", label="Pieces", extra=collision)
        modified, changes, _ = p.modify_effect(original, "test_shatter.jpx")
        self.assertEqual(len(changes), 1)
        self.assertEqual(modified, original.replace(b'SpawnCount="30"', b'SpawnCount="24"'))

    def test_disabled_nodes_connections_and_ambiguous_material_are_preserved(self):
        variants = [graph().replace(b'enable="true"', b'enable="false"', 1),
                    graph().replace(b'name="Material_1" enable="true"', b'name="Material_1" enable="false"'),
                    graph().replace(b'inputPin="4" enable="true"', b'inputPin="4" enable="false"'),
                    graph().replace(b'inputPin="4"', b'inputPin="8"'),
                    graph().replace(b'RendererType="Sprite"', b'RendererType="Unknown"'),
                    graph(label="Flash"), graph(condition="Unknown"),
                    graph(renderer="Mesh").replace(b'ms_fragment_test.jxm', b'interactive_object.jxm'),
                    graph().replace(b'</effect>', b'<mstns:Connection outputNode="Material_1" inputNode="Emitter_1" inputPin="4" enable="true" /></effect>')]
        for original in variants:
            with self.subTest(original=original[-100:]):
                self.assertEqual(p.modify_effect(original, "test_break.jpx")[:2], (original, []))

    def test_gameplay_names_and_neighbor_nodes_are_preserved(self):
        original = graph()
        for name in ("dust.jpx", "coin_break.jpx", "ui_break.jpx", "attack_break.jpx", "../test_break.jpx"):
            self.assertEqual(p.modify_effect(original, name)[:2], (original, []))
        for node in ("EventType", "TriggerType", "ChildEffectType", "SpawnObjectType", "GameplayType"):
            extra = (f'<mstns:Element xsi:type="mstns:{node}" name="Other" enable="true" />'
                     '<mstns:Connection outputNode="Emitter_1" inputNode="Other" inputPin="0" enable="true" />')
            original = graph(extra=extra)
            self.assertEqual(p.modify_effect(original, "test_break.jpx")[:2], (original, []))

    def test_xml_with_comments_doctype_or_duplicate_nodes_is_rejected(self):
        for data in (graph(extra="<!-- unsupported -->"), b'<!DOCTYPE effect>' + graph(),
                     graph(extra='<mstns:Element name="Emitter_1" />')):
            with self.assertRaises((ValueError, p.ET.ParseError)):
                p.modify_effect(data, "test_break.jpx")

    def test_other_emitter_is_byte_identical(self):
        extra = ('<mstns:Element xsi:type="mstns:EmitterType" name="Flash" label="Flash" '
                 'enable="true" SpawnCondition="Once" SpawnCount="30" LifeMax="0.1" />')
        original = graph(extra=extra)
        modified, changes, _ = p.modify_effect(original, "test_break.jpx")
        self.assertEqual(len(changes), 1)
        self.assertEqual(modified, original.replace(b'SpawnCount="30"', b'SpawnCount="24"', 1))


class OverlayLifecycle(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.dump = self.root / "dump"
        self.folder = self.dump / p.RELATIVE
        self.folder.mkdir(parents=True)
        self.source = self.folder / "test_break.jpx"
        self.source.write_bytes(graph())
        self.physics = self.folder / "test.pfbhk"
        self.physics.write_bytes(b"synthetic physics bytes")
        self.prepared = self.root / "prepared"
        self.install = self.root / "install"
        self.install.mkdir()
        (self.install / "AstroHybrid.exe").touch()
        (self.install / "Run-AstroHybrid.bat").write_text('APS5_PATH_OVERLAYS=/app0=%ROOT%mods')
        self.state = self.install / "Build/particle-profiles/active-particles.json"
        self.target = self.install / "mods" / p.RELATIVE / self.source.name
        self.guard = patch.object(p, "ensure_game_closed")
        self.guard.start()
        self.addCleanup(self.guard.stop)
        self.manifest = p.prepare(self.dump, self.prepared)

    def test_prepare_does_not_activate_or_modify_source_or_physics(self):
        self.assertEqual(self.source.read_bytes(), graph())
        self.assertEqual(self.physics.read_bytes(), b"synthetic physics bytes")
        self.assertFalse((self.install / "mods").exists())
        self.assertEqual(self.manifest["summary"]["emitters"], 1)
        self.assertNotIn("_data", self.manifest["files"][0])
        self.assertEqual(len(list((self.prepared / "payload").rglob("*.*"))), 1)

    def test_enable_disable_keeps_other_mods(self):
        unrelated = self.install / "mods/other.txt"
        unrelated.parent.mkdir()
        unrelated.write_bytes(b"another mod")
        p.activate(self.prepared, self.install)
        self.assertTrue(self.state.exists())
        self.assertEqual(self.target.read_bytes(), graph(24))
        p.deactivate(self.install)
        self.assertFalse(self.target.exists())
        self.assertFalse(self.state.exists())
        self.assertEqual(unrelated.read_bytes(), b"another mod")
        self.assertEqual(self.source.read_bytes(), graph())

    def test_conflicting_mod_fails_before_any_write(self):
        self.target.parent.mkdir(parents=True)
        self.target.write_bytes(b"existing mod")
        with self.assertRaisesRegex(ValueError, "Existing mod"):
            p.activate(self.prepared, self.install)
        self.assertEqual(self.target.read_bytes(), b"existing mod")
        self.assertFalse(self.state.exists())

    def test_changed_source_refuses_stale_profile(self):
        self.source.write_bytes(graph(40))
        with self.assertRaisesRegex(ValueError, "source changed"):
            p.activate(self.prepared, self.install)
        self.assertFalse(self.target.exists())

    def test_payload_tampering_is_rejected_even_with_updated_hash(self):
        payload = self.prepared / "payload" / p.RELATIVE / self.source.name
        payload.write_bytes(graph(1))
        manifest = copy.deepcopy(self.manifest)
        manifest["files"][0]["modified_sha256"] = p.sha(payload.read_bytes())
        (self.prepared / "profile.json").write_text(json.dumps(manifest))
        with self.assertRaisesRegex(ValueError, "conservative emission"):
            p.activate(self.prepared, self.install)
        self.assertFalse(self.target.exists())

    def test_edited_active_mod_is_not_deleted(self):
        p.activate(self.prepared, self.install)
        self.target.write_bytes(b"edited mod")
        with self.assertRaisesRegex(ValueError, "edited"):
            p.deactivate(self.install)
        self.assertEqual(self.target.read_bytes(), b"edited mod")
        self.assertTrue(self.state.exists())

    def test_partial_state_write_rolls_back_created_overrides(self):
        original_dumps = p.json.dumps
        def fail_state(value, *args, **kwargs):
            if self.target.exists():
                raise OSError("synthetic interrupted state write")
            return original_dumps(value, *args, **kwargs)
        with patch.object(p.json, "dumps", side_effect=fail_state):
            with self.assertRaisesRegex(OSError, "synthetic interrupted"):
                p.activate(self.prepared, self.install)
        self.assertFalse(self.target.exists())
        self.assertFalse(self.state.exists())

    def test_manifest_empty_duplicate_or_path_escape_is_rejected(self):
        for entries in ([], self.manifest["files"] * 2,
                        [dict(self.manifest["files"][0], relative="../other.jpx")]):
            manifest = dict(self.manifest, files=entries)
            (self.prepared / "profile.json").write_text(json.dumps(manifest))
            with self.assertRaises(ValueError):
                p.activate(self.prepared, self.install)
            self.assertFalse(self.target.exists())


class ProcessGuard(unittest.TestCase):
    def test_running_game_refuses_mutation_and_query_failure_is_not_ignored(self):
        with patch.object(p.os, "name", "nt"):
            with patch.object(p.subprocess, "run", return_value=subprocess.CompletedProcess([], 0,
                              '"AstroBot-NonRT-SoftAssert.exe","123","Console","1","100 K"\n', "")):
                with self.assertRaisesRegex(ValueError, "Close the game"):
                    p.ensure_game_closed()
            with patch.object(p.subprocess, "run", side_effect=OSError("query failed")):
                with self.assertRaises(OSError):
                    p.ensure_game_closed()


if __name__ == "__main__":
    unittest.main()
