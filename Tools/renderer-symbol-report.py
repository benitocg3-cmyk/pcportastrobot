"""Resolve engine RVAs only when its code section matches the profiled build."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import subprocess


def fingerprint(path):
    data = Path(path).read_bytes()
    if data[:2] != b"MZ":
        raise ValueError("Expected a Windows PE image")
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe:pe + 4] != b"PE\0\0":
        raise ValueError("Invalid PE signature")
    count = struct.unpack_from("<H", data, pe + 6)[0]
    optional_size = struct.unpack_from("<H", data, pe + 20)[0]
    sections = {}
    for index in range(count):
        start = pe + 24 + optional_size + 40 * index
        name = data[start:start + 8].rstrip(b"\0").decode("ascii")
        size, rva, raw_size, raw_offset = struct.unpack_from("<IIII", data, start + 8)
        if raw_offset + raw_size > len(data):
            raise ValueError("PE section extends beyond the file")
        sections[name] = {
            "rva": rva, "virtual_size": size,
            "raw_sha256": hashlib.sha256(data[raw_offset:raw_offset + raw_size]).hexdigest(),
        }
    return {"dll_sha256": hashlib.sha256(data).hexdigest(), "sections": sections}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dll", required=True)
    parser.add_argument("--addresses")
    parser.add_argument("--symbolizer")
    parser.add_argument("--output")
    args = parser.parse_args()
    result = fingerprint(args.dll)
    if args.addresses:
        requested = json.loads(Path(args.addresses).read_text(encoding="utf-8-sig"))
        result["code_matches_profiled_build"] = all(
            result["sections"].get(name) == value
            for name, value in requested["required_sections"].items()
        )
        if result["code_matches_profiled_build"]:
            if not args.symbolizer:
                parser.error("--symbolizer is required with --addresses")
            pdb = Path(args.dll).with_suffix(".pdb")
            if not pdb.is_file():
                raise FileNotFoundError(pdb)
            addresses = requested["rvas"]
            command = [
                args.symbolizer, "--obj=" + str(Path(args.dll).resolve()),
                "--pdb=" + str(pdb.resolve()), "--relative-address",
                "--output-style=JSON", "--inlines", *addresses,
            ]
            completed = subprocess.run(command, check=True, capture_output=True, text=True)
            result["symbols"] = json.loads(completed.stdout)
        else:
            result["symbols"] = []
            result["warning"] = "Code layout differs: old profile RVAs were NOT resolved."
    text = json.dumps(result, indent=2)
    if args.output:
        Path(args.output).write_text(text + "\n", encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
