"""Prepare an opt-in, reversible destruction-VFX overlay from the player's files."""
import argparse
from collections import Counter
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

NS = "http://scei.sony.co.jp/EffectEditor.xsd"
XSI_TYPE = "{http://www.w3.org/2001/XMLSchema-instance}type"
RELATIVE = Path("data/prein/effects/gfx")
TAG = re.compile(r"<mstns:Element\b[^<>]*>", re.DOTALL)
ATTRIBUTE = re.compile(r'([A-Za-z_][\w:.-]*)="([^"]*)"')
DESTRUCTION = re.compile(r"(?:break|debris|fragment|shatter|smash|destruct|destroy|crash)", re.I)
EXCLUDED = re.compile(r"(?:^ui_|_ui_|coin|pickup|trophy|damage|attack|weapon|tutorial|limitbreak)", re.I)
DECORATIVE = re.compile(r"dust|smk|smoke|soil|sand|debris|fragment|chip|spark|snow", re.I)
FORBIDDEN_NODE = re.compile(r"event|trigger|child|spawnobject|spawnodx|gameplay|script", re.I)
SAFE_NAME = re.compile(r"[A-Za-z0-9_.-]+\.jpx\Z")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def node_type(element):
    return element.get(XSI_TYPE, "").removeprefix("mstns:")


def parse_document(data):
    text = data.decode("utf-8-sig", errors="strict")
    if "<!DOCTYPE" in text.upper() or "<!--" in text:
        raise ValueError("Unsupported XML declarations/comments")
    root = ET.fromstring(text)
    if root.tag != f"{{{NS}}}effect":
        raise ValueError("Unsupported effect root")
    nodes = [el for el in root.iter() if el.tag == f"{{{NS}}}Element"]
    by_name = {}
    for node in nodes:
        name = node.get("name")
        if not name or name in by_name:
            raise ValueError("Missing or duplicate graph node name")
        by_name[name] = node
    connections = [el for el in root.iter()
                   if el.get("inputNode") is not None and el.get("outputNode") is not None
                   and el.get("enable") == "true"]
    return text, by_name, connections


def modify_effect(data, filename):
    if not SAFE_NAME.fullmatch(filename) or not DESTRUCTION.search(filename) or EXCLUDED.search(filename):
        return data, [], "not_destruction_scope"
    text, nodes, connections = parse_document(data)
    changes = {}
    for name, emitter in nodes.items():
        if node_type(emitter) != "EmitterType" or emitter.get("enable") != "true":
            continue
        count_text = emitter.get("SpawnCount", "")
        if not re.fullmatch(r"[0-9]+", count_text):
            continue
        count = int(count_text)
        if not 5 <= count <= 1_000_000 or emitter.get("SpawnCondition") not in ("Once", "Time"):
            continue
        incoming = [c for c in connections if c.get("inputNode") == name]
        adjacent_names = {c.get("outputNode") for c in incoming}
        adjacent_names.update(c.get("inputNode") for c in connections if c.get("outputNode") == name)
        if any(FORBIDDEN_NODE.search(node_type(nodes[n])) for n in adjacent_names if n in nodes):
            continue
        materials = [nodes[c.get("outputNode")] for c in incoming
                     if c.get("inputPin") == "4" and c.get("outputNode") in nodes]
        if len(materials) != 1:
            continue
        material = materials[0]
        if node_type(material) != "MaterialType" or material.get("enable") != "true":
            continue
        renderer = material.get("RendererType")
        mesh_path = material.get("MeshFilePath", "").replace("\\", "/").lower()
        sprite = (renderer == "Sprite" and material.get("MeshType") == "System"
                  and material.get("MeshShape") == "Quad" and not mesh_path
                  and DECORATIVE.search(emitter.get("label", "")))
        fragment = (renderer == "Mesh" and material.get("MeshType") == "Mesh"
                    and re.fullmatch(r"target/data/prein/effects/gfx/ms_fragment_[a-z0-9_.-]+\.jxm", mesh_path))
        if not (sprite or fragment):
            continue
        new_count = (4 * count + 4) // 5  # ceil(80%): never reduce by more than 20%.
        if new_count == count:
            continue
        changes[name] = {"node": name, "label": emitter.get("label", ""), "renderer": renderer,
                         "old": count_text, "new": str(new_count)}
    if not changes:
        return data, [], "no_eligible_emitters"

    def rewrite(source, reverse=False):
        seen = Counter()
        def replace(match):
            tag = match.group()
            attrs = {m.group(1): m for m in ATTRIBUTE.finditer(tag)}
            if "name" not in attrs or "xsi:type" not in attrs:
                return tag
            name = attrs["name"].group(2)
            if name not in changes or attrs["xsi:type"].group(2) != "mstns:EmitterType":
                return tag
            change = changes[name]
            old, new = (change["new"], change["old"]) if reverse else (change["old"], change["new"])
            field = attrs.get("SpawnCount")
            if not field or field.group(2) != old:
                raise ValueError("Emitter source changed or uses unsupported attribute syntax")
            seen[name] += 1
            return tag[:field.start(2)] + new + tag[field.end(2):]
        result = TAG.sub(replace, source)
        if any(seen[name] != 1 for name in changes):
            raise ValueError("Emitter tag was not uniquely matched")
        return result
    modified = rewrite(text)
    parse_document(modified.encode("utf-8"))
    if rewrite(modified, reverse=True) != text:
        raise ValueError("Unexpected change outside selected SpawnCount attributes")
    prefix = b"\xef\xbb\xbf" if data.startswith(b"\xef\xbb\xbf") else b""
    return prefix + modified.encode("utf-8"), list(changes.values()), "modified"


def inventory(dump_root):
    dump = Path(dump_root).resolve(strict=True)
    folder = dump / RELATIVE
    if not folder.is_dir():
        raise ValueError("Expected a folder dump containing data/prein/effects/gfx")
    entries, reasons = [], Counter()
    for source in sorted(folder.glob("*.jpx")):
        if not source.resolve().is_relative_to(dump):
            raise ValueError("Effect path escapes the selected dump")
        data = source.read_bytes()
        try:
            modified, changes, reason = modify_effect(data, source.name)
        except (ValueError, ET.ParseError, UnicodeError):
            reasons["unsupported_xml"] += 1
            continue
        reasons[reason] += 1
        if changes:
            entries.append({"relative": (RELATIVE / source.name).as_posix(),
                            "source_sha256": sha(data), "modified_sha256": sha(modified),
                            "changes": changes, "_data": modified})
    summary = {"files": len(entries), "emitters": sum(len(e["changes"]) for e in entries),
               "nominal_count_before": sum(int(c["old"]) for e in entries for c in e["changes"]),
               "nominal_count_after": sum(int(c["new"]) for e in entries for c in e["changes"]),
               "scope": "destruction dust/smoke sprites and ms_fragment visual meshes",
               "maximum_emission_reduction_percent": 20,
               "changes_lifetimes_or_physics_files": False, "gameplay_validation": "pending",
               "reasons": dict(reasons)}
    return dump, entries, summary


def prepare(dump_root, output):
    output = Path(output).resolve()
    if output.exists():
        raise ValueError("Choose a new prepared-profile folder")
    dump, entries, summary = inventory(dump_root)
    if not entries:
        raise ValueError("No compatible destruction emitters found")
    output.mkdir(parents=True)
    for entry in entries:
        destination = output / "payload" / entry["relative"]
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(entry.pop("_data"))
    manifest = {"format": 1, "profile": "destruction-vfx-80", "dump_root": str(dump),
                "summary": summary, "files": entries}
    (output / "profile.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def safe_relative(value):
    relative = Path(value)
    if (relative.parent.as_posix() != RELATIVE.as_posix() or not SAFE_NAME.fullmatch(relative.name)
            or relative.is_absolute()):
        raise ValueError("Profile contains an unexpected override path")
    return relative


def installation(root):
    root = Path(root).resolve(strict=True)
    if not (root / "AstroHybrid.exe").is_file() or not (root / "Run-AstroHybrid.bat").is_file():
        raise ValueError("Select the folder containing AstroHybrid.exe")
    launch = (root / "Run-AstroHybrid.bat").read_text(encoding="utf-8-sig", errors="replace")
    if "APS5_PATH_OVERLAYS" not in launch or "%ROOT%mods" not in launch:
        raise ValueError("Launcher does not advertise the expected mods overlay")
    return root


def ensure_game_closed():
    # Read-only query. Never terminate, launch, or attach to a game process.
    if os.name == "nt":
        result = subprocess.run(["tasklist.exe", "/FI", "IMAGENAME eq AstroBot*", "/FO", "CSV", "/NH"],
                                capture_output=True, text=True, errors="replace", check=True)
        for row in csv.reader(result.stdout.splitlines()):
            if row and row[0].lower().startswith("astrobot") and row[0].lower().endswith(".exe"):
                raise ValueError("Close the game before enabling or disabling particle overrides")


def profile_files(manifest):
    if manifest.get("format") != 1 or manifest.get("profile") != "destruction-vfx-80":
        raise ValueError("Unsupported particle profile")
    files = manifest.get("files")
    if not isinstance(files, list) or not files:
        raise ValueError("Profile contains no overrides")
    names = [safe_relative(entry["relative"]).as_posix() for entry in files]
    if len(set(names)) != len(names):
        raise ValueError("Profile contains duplicate override paths")
    return files


def activate(prepared, install_root):
    root, prepared = installation(install_root), Path(prepared).resolve(strict=True)
    ensure_game_closed()
    state_path = root / "Build/particle-profiles/active-particles.json"
    if state_path.exists():
        raise ValueError("A particle profile is already active; disable it first")
    manifest = json.loads((prepared / "profile.json").read_text(encoding="utf-8"))
    staged = []
    dump = Path(manifest["dump_root"]).resolve(strict=True)
    for entry in profile_files(manifest):
        relative = safe_relative(entry["relative"])
        source, target = prepared / "payload" / relative, root / "mods" / relative
        if not source.resolve().is_relative_to(prepared):
            raise ValueError("Prepared payload escapes its folder")
        if not target.resolve().is_relative_to(root / "mods"):
            raise ValueError("Existing mods redirect outside the installation")
        if target.exists():
            raise ValueError(f"Existing mod would be replaced: {relative}")
        payload = source.read_bytes()
        if sha(payload) != entry["modified_sha256"]:
            raise ValueError("Prepared payload hash mismatch")
        original = dump / relative
        if not original.resolve(strict=True).is_relative_to(dump):
            raise ValueError("Game source path escapes the selected dump")
        original_data = original.read_bytes()
        if sha(original_data) != entry["source_sha256"]:
            raise ValueError("Game source changed since profile preparation")
        expected, changes, _ = modify_effect(original_data, relative.name)
        if not changes or changes != entry["changes"] or payload != expected:
            raise ValueError("Prepared payload does not match the conservative emission rules")
        staged.append((payload, target))
    state_path.parent.mkdir(parents=True, exist_ok=True)
    created = []
    state_created = False
    try:
        for payload, target in staged:
            target.parent.mkdir(parents=True, exist_ok=True)
            # Exclusive create also refuses a mod created after the preflight.
            with target.open("xb") as out:
                created.append(target)
                out.write(payload)
        with state_path.open("x", encoding="utf-8") as state:
            state_created = True
            state.write(json.dumps(manifest, indent=2) + "\n")
    except BaseException:
        for target in reversed(created):
            target.unlink(missing_ok=True)
        if state_created:
            state_path.unlink(missing_ok=True)
        raise
    return manifest["summary"]


def deactivate(install_root):
    root = installation(install_root)
    ensure_game_closed()
    state_path = root / "Build/particle-profiles/active-particles.json"
    if not state_path.exists():
        raise ValueError("No particle profile was installed by this tool")
    manifest = json.loads(state_path.read_text(encoding="utf-8"))
    targets = []
    for entry in profile_files(manifest):
        target = root / "mods" / safe_relative(entry["relative"])
        if not target.resolve().is_relative_to(root / "mods"):
            raise ValueError("Override path escapes the installation")
        if target.exists() and sha(target.read_bytes()) != entry["modified_sha256"]:
            raise ValueError("An active override was edited; refusing to remove it")
        targets.append(target)
    for target in targets:
        target.unlink(missing_ok=True)
    state_path.unlink()
    return {"status": "disabled", "removed_overrides": len(targets)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    plan = sub.add_parser("plan"); plan.add_argument("--dump-root", required=True)
    prep = sub.add_parser("prepare"); prep.add_argument("--dump-root", required=True); prep.add_argument("--out", required=True)
    enable = sub.add_parser("enable"); enable.add_argument("--profile", required=True); enable.add_argument("--install-root", required=True)
    disable = sub.add_parser("disable"); disable.add_argument("--install-root", required=True)
    args = parser.parse_args()
    if args.action == "plan":
        _, _, result = inventory(args.dump_root)
    elif args.action == "prepare":
        result = prepare(args.dump_root, args.out)["summary"]
    elif args.action == "enable":
        result = activate(args.profile, args.install_root)
    else:
        result = deactivate(args.install_root)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError, ET.ParseError, subprocess.SubprocessError) as error:
        print(f"Particle profile: {error}", file=sys.stderr)
        raise SystemExit(1)
