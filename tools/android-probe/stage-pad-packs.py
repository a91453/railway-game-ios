#!/usr/bin/env python3
"""Stage the regional 3D (.m3da + _anchors.json) and 2D (.pmtiles) assets and
the overseas maps' real railways (.json, .geojson) into the Google Play Asset
Delivery modules (decisions 2232, 2287 and 2291).

    python3 -I tools/android-probe/stage-pad-packs.py \
        --scene3d-dir regional-scene3d-packs \
        --mappacks-dir RailwayGameApp/Resources/MapPacks \
        --android-dir Android
    python3 -I tools/android-probe/stage-pad-packs.py --clean --android-dir Android
    python3 -I tools/android-probe/stage-pad-packs.py --selftest

Each of the five Android 1.0 PAD modules (on-demand `pack_hongkong`,
`pack_kyushu`, `pack_kansai`, `pack_rovaniemi`, and install-time
`pack_taiwan_3d`, whose base map is in the APK; 5 of Play's 100-pack quota)
keeps only a tiny committed `src/main/assets/<packName>_meta.json` in Git so
local development and PR CI stay fast and green without large binaries in Git.

Before building a Play release `.aab`, this script stages:
- `scene3d/<regionKey>_pack.m3da` and `scene3d/<regionKey>_anchors.json`
- `mappacks/<folder>/basemap.pmtiles` (processed by `tools/basemap/sea_box.py`
  by default so MapLibre Android fills ocean polygons correctly) and
  `mappacks/<mainFolder>/terrain.pmtiles` when present
- `mappacks/<mainFolder>/` the five files of REAL_RAILWAY_FILES, the real lines
  the map sells (Taiwan's are in the APK)
- the cabin announcer's station names (decision 2615): `mappacks/<mainFolder>/`
  CAB_STATION_FILES, and Taiwan's in `pack_taiwan_3d`, as `CabStations/taiwan/`

Every staged file is verified before exit (M3DA header, JSON array start,
PMTiles v3 header >= 127 bytes, the landmarks of REQUIRED_LANDMARKS both
anchored and in their pack, real railways that parse and hold something, and
station names whose every clip is there, whole). A generated `*_pack.m3da` that no module takes
fails the run, so no region is dropped from a release unseen. Uses only the Python standard library.
"""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

PLAY_ASSET_PACK_QUOTA = 100
PMTILES_HEADER_BYTES = 127
PMTILES_MAGIC_V3 = b"PMTiles\x03"
M3DA_MAGIC = b"M3DA"

# (gradle_module_name, (m3da_region_key, ...), (main_basemap_folder, *prefecture_part_folders))
PAD_PACKS = (
    ("pack_hongkong", ("hongKong",), ("hongkong",)),
    (
        "pack_kyushu",
        ("kyushu",),
        (
            "fukuoka",
            "fukuoka-kagoshima",
            "fukuoka-kumamoto",
            "fukuoka-miyazaki",
            "fukuoka-nagasaki",
            "fukuoka-oita",
            "fukuoka-saga",
            "fukuoka-yamaguchi",
        ),
    ),
    (
        "pack_kansai",
        ("kansai",),
        (
            "kansai",
            "kansai-hyogo",
            "kansai-kyoto",
            "kansai-nara",
            "kansai-shiga",
            "kansai-wakayama",
        ),
    ),
    ("pack_rovaniemi", ("rovaniemi",), ("rovaniemi",)),
    # Decision 2287: installed with the game; Taiwan's base map is in the APK.
    ("pack_taiwan_3d", ("taipeiNorth", "taiwanSouth"), ()),
)

# Decision 2287: landmarks a release never goes out without, by region key.
REQUIRED_LANDMARKS = {
    "taipeiNorth": ("tw-station-hsr-taoyuan", "tw-station-a18-taoyuan-hsr"),
    "taiwanSouth": ("tw-station-hsr-taichung", "tw-station-hsr-zuoying", "tw-landmark-kaohsiung-new-station", "tw-landmark-changhua-roundhouse"),
}

# Decision 2291: what the app reads of an overseas map's real railways
# (RealRailwayData.MAP_FILES), and the member of each that must not be empty.
REAL_RAILWAY_FILES = {
    "track_lines.geojson": "features",
    "track_stations.geojson": "features",
    "station_names.json": "systems",
    "metro_runs.json": "lines",
    "rail_structures.json": "structures",
}

# Decision 2615: an overseas map's station names for the cabin announcer, the list
# and the clips it cuts out of one file (CabAnnouncerManifest.kt).
CAB_STATION_FILES = ("cab_stations_index.json", "cab_stations.bin")
# Taiwan's are a folder of clips and their list, where the app's own assets are read.
TAIWAN_CAB_PACK = "pack_taiwan_3d"
TAIWAN_CAB_FOLDER = "CabStations/taiwan"


def repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def verify_m3da(path: Path) -> None:
    if not path.is_file() or path.stat().st_size < 16:
        raise ValueError(f"Missing or truncated M3DA pack: {path}")
    with path.open("rb") as f:
        if f.read(4) != M3DA_MAGIC:
            raise ValueError(f"Invalid M3DA header magic in {path}")


def verify_anchors(path: Path) -> None:
    if not path.is_file() or path.stat().st_size == 0:
        raise ValueError(f"Missing or empty anchors JSON: {path}")
    with path.open("rb") as f:
        first = f.read(1)
        if first != b"[":
            raise ValueError(f"Anchors JSON does not start with '[': {path}")


def verify_required_landmarks(region_key: str, m3da: Path, anchors: Path) -> None:
    required = REQUIRED_LANDMARKS.get(region_key, ())
    if not required:
        return
    anchored = {item["name"] for item in json.loads(anchors.read_text(encoding="utf-8"))}
    packed = m3da.read_bytes()
    for name in required:
        # A mesh's record begins with its name's length and the name.
        record = len(name.encode()).to_bytes(4, "little") + name.encode()
        if name not in anchored or record not in packed:
            raise ValueError(f"Landmark {name} is missing from {m3da.name} or {anchors.name}")


def verify_pmtiles(path: Path) -> None:
    if not path.is_file() or path.stat().st_size < PMTILES_HEADER_BYTES:
        raise ValueError(f"Missing or truncated PMTiles archive: {path}")
    with path.open("rb") as f:
        if f.read(len(PMTILES_MAGIC_V3)) != PMTILES_MAGIC_V3:
            raise ValueError(f"Not a PMTiles v3 archive: {path}")


def verify_real_railways(path: Path, member: str) -> None:
    if not path.is_file():
        raise ValueError(f"Missing real railway file: {path}")
    try:
        content = json.loads(path.read_text(encoding="utf-8"))
    except ValueError as exc:
        raise ValueError(f"Not a JSON file: {path}: {exc}") from exc
    if not isinstance(content, dict) or not content.get(member):
        raise ValueError(f"No {member} in {path}")


def verify_cab_stations(listing: Path, packed: Path | None) -> list[str]:
    """The clips [listing] names, each whole: cut out of [packed], or a file beside [listing]."""
    if not listing.is_file():
        raise ValueError(f"Missing station name list: {listing}")
    if packed is not None and not packed.is_file():
        raise ValueError(f"Missing station name clips: {packed}")
    try:
        entries = json.loads(listing.read_text(encoding="utf-8"))["entries"]
        clips = [(str(e["file"]), int(e["sizeBytes"]), str(e["sha256"]), int(e.get("offset", 0))) for e in entries]
    except (ValueError, KeyError, TypeError) as exc:
        raise ValueError(f"Not a station name list: {listing}: {exc!r}") from exc
    if not clips:
        raise ValueError(f"No station names in {listing}")
    whole = packed.read_bytes() if packed is not None else b""
    for name, size, digest, offset in clips:
        if name.startswith("/") or ".." in name.split("/"):
            raise ValueError(f"{listing} names {name}, outside its folder")
        if packed is None:
            file = listing.parent / name
            clip = file.read_bytes() if file.is_file() else b""
        else:
            clip = whole[offset : offset + size]
        if len(clip) != size or hashlib.sha256(clip).hexdigest() != digest:
            raise ValueError(f"The clip {name} of {listing} is missing or not the one listed")
    return [name for name, _, _, _ in clips]


def clean_packs(android_dir: Path) -> None:
    for pack_name, _, _ in PAD_PACKS:
        assets_dir = android_dir / pack_name / "src" / "main" / "assets"
        for sub in ("scene3d", "mappacks", "CabStations"):
            target = assets_dir / sub
            if target.exists():
                shutil.rmtree(target)


def copy_basemap(src: Path, dst: Path, sea_box_script: Path | None) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if sea_box_script is not None:
        subprocess.run(
            [sys.executable, "-I", str(sea_box_script), str(src), str(dst)],
            check=True,
        )
    else:
        shutil.copy2(src, dst)


def stage_packs(
    scene3d_dir: Path,
    mappacks_dir: Path,
    android_dir: Path,
    grow_sea: bool = True,
    sea_box_script: Path | None = None,
    summary_file: Path | None = None,
    cab_stations_dir: Path | None = None,
) -> dict[str, int]:
    if len(PAD_PACKS) > PLAY_ASSET_PACK_QUOTA:
        raise ValueError(f"PAD pack count {len(PAD_PACKS)} exceeds Play quota {PLAY_ASSET_PACK_QUOTA}")

    if grow_sea and sea_box_script is None:
        candidate = repo_root() / "tools" / "basemap" / "sea_box.py"
        if not candidate.is_file():
            raise ValueError(f"sea_box.py not found at {candidate}")
        sea_box_script = candidate

    if cab_stations_dir is None:
        cab_stations_dir = repo_root() / "Sources/GamePresentation/Resources/CabStations"

    staged_keys = {key for _, region_keys, _ in PAD_PACKS for key in region_keys}
    for generated in sorted(scene3d_dir.glob("*_pack.m3da")):
        if generated.name.removesuffix("_pack.m3da") not in staged_keys:
            raise ValueError(f"No PAD module takes {generated.name}: it would be left out of the release")

    clean_packs(android_dir)
    totals: dict[str, int] = {}
    lines = [
        "## Android Play Asset Delivery Regional Packs",
        "",
        "| PAD Module | Region Keys | 3D (`.m3da` + anchors) | 2D Basemaps (`.pmtiles`) | Real Railways | Station Names | Total |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: |",
    ]

    for pack_name, region_keys, basemap_folders in PAD_PACKS:
        module_dir = android_dir / pack_name
        assets_dir = module_dir / "src" / "main" / "assets"
        if not assets_dir.is_dir():
            raise ValueError(f"PAD module assets directory missing: {assets_dir}")

        scene_dst = assets_dir / "scene3d"
        scene_dst.mkdir(parents=True, exist_ok=True)

        scene_bytes = 0
        for region_key in region_keys:
            src_m3da = scene3d_dir / f"{region_key}_pack.m3da"
            src_anchors = scene3d_dir / f"{region_key}_anchors.json"
            dst_m3da = scene_dst / src_m3da.name
            dst_anchors = scene_dst / src_anchors.name

            if not src_m3da.is_file():
                raise ValueError(f"Missing generated 3D pack: {src_m3da}")
            if not src_anchors.is_file():
                raise ValueError(f"Missing generated anchors file: {src_anchors}")

            shutil.copy2(src_m3da, dst_m3da)
            shutil.copy2(src_anchors, dst_anchors)
            verify_m3da(dst_m3da)
            verify_anchors(dst_anchors)
            verify_required_landmarks(region_key, dst_m3da, dst_anchors)
            scene_bytes += dst_m3da.stat().st_size + dst_anchors.stat().st_size

        basemap_bytes = 0
        for index, folder in enumerate(basemap_folders):
            src_folder = mappacks_dir / folder
            dst_folder = assets_dir / "mappacks" / folder
            src_basemap = src_folder / "basemap.pmtiles"
            if not src_basemap.is_file():
                raise ValueError(f"Missing basemap archive: {src_basemap}")
            dst_basemap = dst_folder / "basemap.pmtiles"
            copy_basemap(src_basemap, dst_basemap, sea_box_script if grow_sea else None)
            verify_pmtiles(dst_basemap)
            basemap_bytes += dst_basemap.stat().st_size

            # Main folder also carries hill-shading terrain.pmtiles when available.
            if index == 0:
                src_terrain = src_folder / "terrain.pmtiles"
                if src_terrain.is_file():
                    dst_terrain = dst_folder / "terrain.pmtiles"
                    shutil.copy2(src_terrain, dst_terrain)
                    verify_pmtiles(dst_terrain)
                    basemap_bytes += dst_terrain.stat().st_size

        railway_bytes = 0
        for folder in basemap_folders[:1]:
            for name, member in REAL_RAILWAY_FILES.items():
                src_file = mappacks_dir / folder / name
                verify_real_railways(src_file, member)
                dst_file = assets_dir / "mappacks" / folder / name
                shutil.copy2(src_file, dst_file)
                railway_bytes += dst_file.stat().st_size

        voice_bytes = 0
        for folder in basemap_folders[:1]:
            sources = [mappacks_dir / folder / name for name in CAB_STATION_FILES]
            verify_cab_stations(sources[0], sources[1])
            for src_file in sources:
                shutil.copy2(src_file, assets_dir / "mappacks" / folder / src_file.name)
                voice_bytes += src_file.stat().st_size
        if pack_name == TAIWAN_CAB_PACK:
            listing = cab_stations_dir / "taiwan" / "manifest.json"
            for name in [listing.name, *verify_cab_stations(listing, None)]:
                dst_file = assets_dir / TAIWAN_CAB_FOLDER / name
                dst_file.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(listing.parent / name, dst_file)
                voice_bytes += dst_file.stat().st_size

        total = scene_bytes + basemap_bytes + railway_bytes + voice_bytes
        totals[pack_name] = total
        mb = 1024 * 1024
        keys = ", ".join(region_keys)
        lines.append(
            f"| `:{pack_name}` | `{keys}` | {scene_bytes / mb:.2f} MB | {basemap_bytes / mb:.2f} MB | {railway_bytes / mb:.2f} MB | {voice_bytes / mb:.2f} MB | {total / mb:.2f} MB |"
        )
        print(
            f"staged :{pack_name} ({keys}): 3D {scene_bytes / mb:.2f} MB + 2D {basemap_bytes / mb:.2f} MB + railways {railway_bytes / mb:.2f} MB + station names {voice_bytes / mb:.2f} MB = {total / mb:.2f} MB",
            flush=True,
        )

    grand_total = sum(totals.values())
    lines.append(f"| **Total ({len(PAD_PACKS)}/{PLAY_ASSET_PACK_QUOTA} packs)** | | | | | | **{grand_total / (1024 * 1024):.2f} MB** |")
    if summary_file is not None:
        with summary_file.open("a", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    return totals


def selftest() -> bool:
    def make_pmtiles(size: int = 200) -> bytes:
        buf = bytearray(size)
        buf[: len(PMTILES_MAGIC_V3)] = PMTILES_MAGIC_V3
        return bytes(buf)

    def landmarks_of(region_key: str) -> tuple[str, ...]:
        return REQUIRED_LANDMARKS.get(region_key, ("a",))

    def make_m3da(names: tuple[str, ...] = ("a",)) -> bytes:
        records = b"".join(len(n.encode()).to_bytes(4, "little") + n.encode() for n in names)
        return M3DA_MAGIC + b"\x02\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00" + records

    def make_anchors(names: tuple[str, ...]) -> str:
        return json.dumps([{"name": n, "latitude": 0, "longitude": 0, "baseHeight": 0} for n in names])

    def cab_listing(files: dict[str, bytes]) -> str:
        at, entries = 0, []
        for name, clip in files.items():
            entries.append({"file": name, "sizeBytes": len(clip), "sha256": hashlib.sha256(clip).hexdigest(), "offset": at})
            at += len(clip)
        return json.dumps({"entries": entries})

    def stage(summary_file: Path | None = None) -> dict[str, int]:
        return stage_packs(scene_dir, mappacks_dir, android_dir, grow_sea=False, summary_file=summary_file, cab_stations_dir=cab_dir)

    def expect_refused(what: str) -> None:
        try:
            stage()
        except ValueError:
            return
        raise AssertionError(f"Expected {what} to fail")

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        scene_dir = root / "scene3d"
        mappacks_dir = root / "MapPacks"
        android_dir = root / "Android"
        summary = root / "summary.md"
        scene_dir.mkdir()
        cab_dir = root / "CabStations"
        clips = {"en-US/en_taipei.m4a": b"one", "zh-TW/tw_taipei.m4a": b"three"}
        for name, clip in clips.items():
            (cab_dir / "taiwan" / name).parent.mkdir(parents=True)
            (cab_dir / "taiwan" / name).write_bytes(clip)
        (cab_dir / "taiwan/manifest.json").write_text(cab_listing(clips), encoding="utf-8")

        for pack_name, region_keys, folders in PAD_PACKS:
            for region_key in region_keys:
                names = landmarks_of(region_key)
                (scene_dir / f"{region_key}_pack.m3da").write_bytes(make_m3da(names))
                (scene_dir / f"{region_key}_anchors.json").write_text(make_anchors(names), encoding="utf-8")
            assets = android_dir / pack_name / "src" / "main" / "assets"
            assets.mkdir(parents=True)
            (assets / f"{pack_name}_meta.json").write_text("{}", encoding="utf-8")
            for idx, folder in enumerate(folders):
                fdir = mappacks_dir / folder
                fdir.mkdir(parents=True)
                (fdir / "basemap.pmtiles").write_bytes(make_pmtiles(256 + idx))
                if idx == 0:
                    (fdir / "terrain.pmtiles").write_bytes(make_pmtiles(160))
                    for name, member in REAL_RAILWAY_FILES.items():
                        (fdir / name).write_text(json.dumps({member: [folder]}), encoding="utf-8")
                    (fdir / "cab_stations.bin").write_bytes(b"".join(clips.values()))
                    (fdir / "cab_stations_index.json").write_text(cab_listing(clips), encoding="utf-8")

        totals = stage(summary_file=summary)
        assert sorted(totals.keys()) == sorted(p[0] for p in PAD_PACKS)
        assert (android_dir / "pack_hongkong/src/main/assets/scene3d/hongKong_pack.m3da").is_file()
        assert (android_dir / "pack_hongkong/src/main/assets/scene3d/hongKong_anchors.json").is_file()
        assert (android_dir / "pack_hongkong/src/main/assets/mappacks/hongkong/basemap.pmtiles").is_file()
        assert (android_dir / "pack_hongkong/src/main/assets/mappacks/hongkong/terrain.pmtiles").is_file()
        assert (android_dir / "pack_kyushu/src/main/assets/mappacks/fukuoka-yamaguchi/basemap.pmtiles").is_file()
        assert (android_dir / "pack_kansai/src/main/assets/mappacks/kansai-kyoto/basemap.pmtiles").is_file()
        # Decisions 2291 and 2615: each overseas map's real railways and station names lie beside its
        # base map, and in no part's folder.
        for pack_name, _, folders in PAD_PACKS:
            for idx, folder in enumerate(folders):
                staged = android_dir / pack_name / "src/main/assets/mappacks" / folder
                found = {f.name for f in staged.iterdir()} - {"basemap.pmtiles", "terrain.pmtiles"}
                assert found == ({*REAL_RAILWAY_FILES, *CAB_STATION_FILES} if idx == 0 else set()), f"{folder}: {found}"
        # Decision 2287: both halves of Taiwan, 3D alone, in the one install-time module.
        assert dict((p[0], p[1]) for p in PAD_PACKS)["pack_taiwan_3d"] == ("taipeiNorth", "taiwanSouth")
        taiwan = android_dir / "pack_taiwan_3d/src/main/assets"
        assert sorted(f.name for f in (taiwan / "scene3d").iterdir()) == [
            "taipeiNorth_anchors.json", "taipeiNorth_pack.m3da", "taiwanSouth_anchors.json", "taiwanSouth_pack.m3da",
        ]
        assert not (taiwan / "mappacks").exists()
        # Decision 2615: and its station names, where the app's own assets are read.
        names = taiwan / TAIWAN_CAB_FOLDER
        assert {str(f.relative_to(names)) for f in names.rglob("*") if f.is_file()} == {"manifest.json", *clips}
        assert totals["pack_taiwan_3d"] == sum(
            f.stat().st_size for part in ("scene3d", "CabStations") for f in (taiwan / part).rglob("*") if f.is_file()
        )
        assert "5/100 packs" in summary.read_text(encoding="utf-8")
        assert "`taipeiNorth, taiwanSouth`" in summary.read_text(encoding="utf-8")

        # Clean removes staged assets while keeping per-pack metadata intact.
        clean_packs(android_dir)
        assert (android_dir / "pack_hongkong/src/main/assets/pack_hongkong_meta.json").is_file()
        assert not (android_dir / "pack_hongkong/src/main/assets/scene3d").exists()
        assert not (android_dir / "pack_hongkong/src/main/assets/mappacks").exists()
        assert (taiwan / "pack_taiwan_3d_meta.json").is_file()
        assert not (taiwan / "scene3d").exists()
        assert not (taiwan / "CabStations").exists()

        # Decision 2287: a release without half of Taiwan, or one of its named landmarks, is refused.
        for region_key in ("taipeiNorth", "taiwanSouth"):
            names = landmarks_of(region_key)
            pack = scene_dir / f"{region_key}_pack.m3da"
            anchors = scene_dir / f"{region_key}_anchors.json"
            pack.unlink()
            expect_refused(f"no {pack.name}")
            pack.write_bytes(make_m3da(names[1:]))
            expect_refused(f"{names[0]} without a mesh")
            pack.write_bytes(make_m3da(names))
            anchors.write_text(make_anchors(names[1:]), encoding="utf-8")
            expect_refused(f"{names[0]} without an anchor")
            anchors.write_text(make_anchors(names), encoding="utf-8")
        # So is a generated pack that no module takes, as Taiwan's two once were.
        (scene_dir / "tokyo_pack.m3da").write_bytes(make_m3da())
        expect_refused("a pack no module takes")
        (scene_dir / "tokyo_pack.m3da").unlink()
        stage()

        # Decision 2291: so is a map whose real railways are missing, cut short or empty.
        runs = mappacks_dir / "fukuoka/metro_runs.json"
        whole = runs.read_bytes()
        runs.unlink()
        expect_refused("no metro_runs.json")
        for wrong in (whole[:-3], b'{"lines": []}', b"[]", b""):
            runs.write_bytes(wrong)
            expect_refused(f"metro_runs.json holding {wrong!r}")
        runs.write_bytes(whole)
        stage()

        # Decision 2615: so are station names with a clip missing or changed, or no list.
        for clip_file in (cab_dir / "taiwan/zh-TW/tw_taipei.m4a", mappacks_dir / "kansai/cab_stations.bin"):
            whole = clip_file.read_bytes()
            for wrong in (whole[:-1], whole[:-1] + b"?"):
                clip_file.write_bytes(wrong)
                expect_refused(f"{clip_file.name} holding {wrong!r}")
            clip_file.unlink()
            expect_refused(f"no {clip_file.name}")
            clip_file.write_bytes(whole)
        for listing in (cab_dir / "taiwan/manifest.json", mappacks_dir / "rovaniemi/cab_stations_index.json"):
            whole = listing.read_bytes()
            for wrong in (b'{"entries": []}', b"[]", whole.replace(b"en-US/", b"../")):
                listing.write_bytes(wrong)
                expect_refused(f"{listing.name} holding {wrong!r}")
            listing.write_bytes(whole)
        stage()

        # Corrupt M3DA is rejected.
        (scene_dir / "hongKong_pack.m3da").write_bytes(b"BAD!" + b"\x00" * 32)
        expect_refused("corrupt M3DA")

        # Corrupt PMTiles is rejected.
        (scene_dir / "hongKong_pack.m3da").write_bytes(make_m3da())
        (mappacks_dir / "hongkong/basemap.pmtiles").write_bytes(b"PMTiles\x02" + b"\x00" * 200)
        expect_refused("PMTiles v2")

    print("stage-pad-packs: selftest passed")
    return True


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--selftest", action="store_true", help="Run built-in self-test")
    parser.add_argument("--clean", action="store_true", help="Remove staged scene3d/ and mappacks/ assets")
    parser.add_argument("--scene3d-dir", type=Path, help="Directory holding generated *_pack.m3da and *_anchors.json")
    parser.add_argument("--mappacks-dir", type=Path, default=repo_root() / "RailwayGameApp/Resources/MapPacks")
    parser.add_argument("--android-dir", type=Path, default=repo_root() / "Android")
    parser.add_argument("--no-grow-sea", action="store_true", help="Copy basemap.pmtiles as-is instead of running sea_box.py")
    parser.add_argument("--summary-file", type=Path, default=None, help="Append Markdown size table to this file")
    args = parser.parse_args(argv)

    if args.selftest:
        return 0 if selftest() else 1
    if args.clean:
        clean_packs(args.android_dir)
        print("stage-pad-packs: cleaned staged PAD assets")
        return 0
    if args.scene3d_dir is None:
        parser.error("--scene3d-dir is required unless --selftest or --clean is given")
    try:
        stage_packs(
            scene3d_dir=args.scene3d_dir,
            mappacks_dir=args.mappacks_dir,
            android_dir=args.android_dir,
            grow_sea=not args.no_grow_sea,
            summary_file=args.summary_file,
        )
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"::error::stage-pad-packs failed: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
