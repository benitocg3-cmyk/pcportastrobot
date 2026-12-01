"""Exercise the real CMD helper on synthetic mod folders, without launching a game."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

HELPER = Path(__file__).resolve().parents[1] / "Tools/resolve-mod-overlays.cmd"


@unittest.skipUnless(os.name == "nt", "Windows CMD integration tests")
class ModRouting(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="astro mods ")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.mods = self.root / "mods avec espaces"
        self.gfx = self.mods / "data/prein/effects/gfx"

    def route(self, existing=None):
        script = self.root / "probe.cmd"
        script.write_text('@echo off\ncall "' + str(HELPER) + '" "' + str(self.mods) + '"\n'
                          'if errorlevel 1 exit /b 1\n'
                          'if defined APS5_PATH_OVERLAYS (set APS5_PATH_OVERLAYS) else (echo APS5_PATH_OVERLAYS=)\n', encoding="utf-8")
        env = dict(os.environ)
        env.pop("APS5_PATH_OVERLAYS", None)
        if existing is not None:
            env["APS5_PATH_OVERLAYS"] = existing
        result = subprocess.run(["cmd.exe", "/d", "/v:off", "/c", str(script)], env=env,
                                check=True, capture_output=True, text=True, errors="replace")
        lines = [line for line in result.stdout.splitlines() if line.startswith("APS5_PATH_OVERLAYS=")]
        self.assertEqual(len(lines), 1, result.stdout + result.stderr)
        return lines[0].split("=", 1)[1]

    def assert_route(self, actual, guest, host):
        prefix, destination = actual.split("=", 1)
        self.assertEqual(prefix, guest)
        # CMD can return the canonical capitalization of a Windows directory.
        self.assertEqual(Path(destination), host)

    def test_absent_or_empty_mod_folder_needs_no_overlay(self):
        self.assertEqual(self.route(), "")
        self.mods.mkdir()
        self.assertEqual(self.route(), "")

    def test_empty_particle_directories_after_disable_need_no_overlay(self):
        self.gfx.mkdir(parents=True)
        self.assertEqual(self.route(), "")

    def test_effect_only_profile_uses_exact_guest_prefix(self):
        self.gfx.mkdir(parents=True)
        (self.gfx / "synthetic_break.jpx").write_bytes(b"fixture")
        expected = "/app0/data/prein/effects/gfx=" + str(self.gfx)
        self.assert_route(self.route(), "/app0/data/prein/effects/gfx", self.gfx)
        self.assertFalse("/app0/data/prein/bg/gfx/rock.gnfp".startswith(expected.split("=", 1)[0] + "/"))
        self.assertTrue("/app0/data/prein/effects/gfx/synthetic_break.jpx".startswith(expected.split("=", 1)[0] + "/"))

    def test_nested_effect_files_remain_under_the_same_prefix(self):
        nested = self.gfx / "nested"
        nested.mkdir(parents=True)
        (nested / "fixture.jxm").touch()
        self.assert_route(self.route(), "/app0/data/prein/effects/gfx", self.gfx)

    def test_other_mods_keep_full_root_routing(self):
        self.gfx.mkdir(parents=True)
        (self.gfx / "fixture.jpx").touch()
        for parent in (self.mods, self.mods / "data", self.mods / "data/prein", self.mods / "data/prein/effects"):
            with self.subTest(parent=parent):
                other = parent / "another_mod.bin"
                other.touch()
                self.assert_route(self.route(), "/app0", self.mods)
                other.unlink()

    def test_user_route_is_preserved(self):
        route = "/app0/custom=C:\\custom mods;/app0/other=C:\\other"
        self.assertEqual(self.route(route), route)


if __name__ == "__main__":
    unittest.main()
