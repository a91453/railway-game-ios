#!/usr/bin/env python3
"""Verify that every shipped map pack's pack.json matches its files on disk.

Decision 1792: if any file under RailwayGameApp/Resources/MapPacks/ is edited
without updating its city's pack.json `files[name].bytes` and top-level `bytes`,
Release iOS builds refuse the downloaded asset pack as `.incomplete(...)`.

Run before packaging `.aar` asset packs (tools/asset-packs/package.sh) and
before local TestFlight builds (tools/release/testflight-local.sh) to fail fast
on any byte mismatch, missing file, or unlisted file.

Only Python's standard library is used:
    python3 -I tools/asset-packs/verify_manifests.py
    python3 -I tools/asset-packs/verify_manifests.py --root path/to/MapPacks
    python3 -I tools/asset-packs/verify_manifests.py --selftest
"""

import argparse
import json
import pathlib
import sys
import tempfile

DEFAULT_ROOT = pathlib.Path(__file__).resolve().parents[2] / "RailwayGameApp" / "Resources" / "MapPacks"


def verify_map_packs(root):
    """Return a list of problem strings; empty means every pack.json matches disk."""
    root = pathlib.Path(root)
    if not root.is_dir():
        return [f"MapPacks directory not found: {root}"]

    manifests = sorted(root.glob("*/pack.json"))
    if not manifests:
        return [f"No */pack.json found under {root}"]

    problems = []
    covered_folders = set()

    for manifest_path in manifests:
        city_dir = manifest_path.parent
        city_name = city_dir.name
        covered_folders.add(city_name)

        try:
            data = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as error:
            problems.append(f"{city_name}/pack.json: cannot parse JSON ({error})")
            continue

        if not isinstance(data, dict):
            problems.append(f"{city_name}/pack.json: top-level JSON is not an object")
            continue

        manifest_id = data.get("id")
        if manifest_id != city_name:
            problems.append(f"{city_name}/pack.json: id is {manifest_id!r}, expected {city_name!r}")

        top_bytes = data.get("bytes")
        if not isinstance(top_bytes, int) or isinstance(top_bytes, bool):
            problems.append(f"{city_name}/pack.json: top-level 'bytes' must be an integer")

        files = data.get("files")
        if not isinstance(files, dict) or not files:
            problems.append(f"{city_name}/pack.json: 'files' must be a non-empty object")
            continue

        part_folders = set()
        parts_field = data.get("parts")
        if isinstance(parts_field, dict):
            part_folders.update(parts_field.keys())

        listed_sum = 0
        listed_paths = set()
        for name, entry in sorted(files.items()):
            if not isinstance(entry, dict) or not isinstance(entry.get("bytes"), int) or isinstance(entry.get("bytes"), bool):
                problems.append(f"{city_name}/pack.json: files[{name!r}].bytes must be an integer")
                continue

            listed_bytes = entry["bytes"]
            listed_sum += listed_bytes

            if "/" in name:
                part_folder = name.split("/", 1)[0]
                part_folders.add(part_folder)
                disk_path = root / name
            else:
                disk_path = city_dir / name

            if not disk_path.is_file():
                problems.append(f"{city_name}/pack.json: listed file {name!r} is missing on disk")
                continue

            listed_paths.add(disk_path.resolve())
            actual_bytes = disk_path.stat().st_size
            if actual_bytes != listed_bytes:
                problems.append(
                    f"{city_name}/pack.json: {name} listed {listed_bytes} B, actual file is {actual_bytes} B "
                    f"(delta {actual_bytes - listed_bytes:+d} B)"
                )

        if isinstance(top_bytes, int) and not isinstance(top_bytes, bool) and top_bytes != listed_sum:
            problems.append(
                f"{city_name}/pack.json: top-level bytes {top_bytes} != sum of listed files {listed_sum} "
                f"(delta {listed_sum - top_bytes:+d} B)"
            )

        manifest_resolved = manifest_path.resolve()
        for folder_name in sorted({city_name} | part_folders):
            covered_folders.add(folder_name)
            folder = root / folder_name
            if not folder.is_dir():
                problems.append(f"{city_name}/pack.json: expected folder {folder_name!r} missing on disk")
                continue
            for item in sorted(folder.rglob("*")):
                if not item.is_file():
                    continue
                resolved = item.resolve()
                if resolved == manifest_resolved:
                    continue
                if resolved not in listed_paths:
                    rel = item.relative_to(root).as_posix()
                    problems.append(f"{city_name}/pack.json: disk file {rel!r} is not listed in pack.json")

    for child in sorted(root.iterdir()):
        if child.is_dir() and child.name not in covered_folders:
            problems.append(f"MapPacks/{child.name}: directory is not owned by any pack.json")

    return problems


def selftest():
    def write_pack(root, city, files, *, top_bytes=None, parts=None, extra_files=None):
        city_dir = root / city
        city_dir.mkdir(parents=True, exist_ok=True)
        manifest_files = {}
        total = 0
        for name, (listed_size, disk_content) in files.items():
            manifest_files[name] = {"bytes": listed_size}
            total += listed_size
            if disk_content is not None:
                target = root / name if "/" in name else city_dir / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(disk_content)
        manifest = {
            "id": city,
            "bytes": total if top_bytes is None else top_bytes,
            "files": manifest_files,
        }
        if parts:
            manifest["parts"] = parts
        (city_dir / "pack.json").write_text(json.dumps(manifest), encoding="utf-8")
        for rel, content in (extra_files or {}).items():
            target = root / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content)

    # 1. Valid city + part pack passes.
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        write_pack(
            root,
            "demo",
            {
                "station_names.json": (10, b"0123456789"),
                "demo-south/basemap.pmtiles": (4, b"abcd"),
            },
            parts={"demo-south": "South"},
        )
        assert verify_map_packs(root) == [], verify_map_packs(root)

    # 2. Byte size mismatch is caught.
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        write_pack(root, "demo", {"station_names.json": (10, b"0123456789extra")})
        probs = verify_map_packs(root)
        assert any("listed 10 B, actual file is 15 B" in p for p in probs), probs

    # 3. Top-level bytes sum mismatch is caught.
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        write_pack(root, "demo", {"station_names.json": (10, b"0123456789")}, top_bytes=99)
        probs = verify_map_packs(root)
        assert any("top-level bytes 99 != sum of listed files 10" in p for p in probs), probs

    # 4. Missing listed file is caught.
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        write_pack(root, "demo", {"station_names.json": (10, None)})
        probs = verify_map_packs(root)
        assert any("missing on disk" in p for p in probs), probs

    # 5. Unlisted file on disk (base and part) is caught.
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        write_pack(
            root,
            "demo",
            {
                "station_names.json": (10, b"0123456789"),
                "demo-south/basemap.pmtiles": (4, b"abcd"),
            },
            parts={"demo-south": "South"},
            extra_files={"demo-south/unlisted.dat": b"x"},
        )
        probs = verify_map_packs(root)
        assert any("not listed in pack.json" in p for p in probs), probs

    # 6. Part file byte mismatch is caught.
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        write_pack(
            root,
            "demo",
            {
                "station_names.json": (10, b"0123456789"),
                "demo-south/basemap.pmtiles": (4, b"abcdef"),
            },
            parts={"demo-south": "South"},
        )
        probs = verify_map_packs(root)
        assert any("demo-south/basemap.pmtiles listed 4 B, actual file is 6 B" in p for p in probs), probs

    print("verify_manifests.py selftest: passed (6 cases)")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", default=str(DEFAULT_ROOT), help="MapPacks root directory")
    parser.add_argument("--selftest", action="store_true", help="run self-tests on temporary packs")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()

    problems = verify_map_packs(args.root)
    if problems:
        print(f"Map pack manifest verification failed ({len(problems)} problem(s)):", file=sys.stderr)
        for problem in problems:
            print(f"  - {problem}", file=sys.stderr)
        return 1

    manifests = sorted(pathlib.Path(args.root).glob("*/pack.json"))
    print(f"Map pack manifest verification passed ({len(manifests)} cities, 0 mismatches).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
