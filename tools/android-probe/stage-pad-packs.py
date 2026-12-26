#!/usr/bin/env python3
"""Stage overseas regional 3D (.m3da + _anchors.json) and 2D (.pmtiles) assets
into Google Play Asset Delivery on-demand modules (decision 2232).

    python3 -I tools/android-probe/stage-pad-packs.py \
        --scene3d-dir regional-scene3d-packs \
        --mappacks-dir RailwayGameApp/Resources/MapPacks \
        --android-dir Android
    python3 -I tools/android-probe/stage-pad-packs.py --clean --android-dir Android
    python3 -I tools/android-probe/stage-pad-packs.py --selftest

Each of the four Android 1.0 on-demand PAD modules (`pack_hongkong`,
`pack_kyushu`, `pack_kansai`, `pack_rovaniemi`; 4 of Play's 100-pack quota)
keeps only a tiny committed `src/main/assets/<packName>_meta.json` in Git so
local development and PR CI stay fast and green without large binaries in Git.

Before building a Play release `.aab`, this script stages:
- `scene3d/<regionKey>_pack.m3da` and `scene3d/<regionKey>_anchors.json`
- `mappacks/<folder>/basemap.pmtiles` (processed by `tools/basemap/sea_box.py`
  by default so MapLibre Android fills ocean polygons correctly) and
  `mappacks/<mainFolder>/terrain.pmtiles` when present

Every staged file is verified before exit (M3DA header, JSON array start,
PMTiles v3 header >= 127 bytes). Uses only the Python standard library.
"""

import argparse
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

# (gradle_module_name, m3da_region_key, (main_basemap_folder, *prefecture_part_folders))
PAD_PACKS = (
    ("pack_hongkong", "hongKong", ("hongkong",)),
    (
        "pack_kyushu",
        "kyushu",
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
        "kansai",
        (
            "kansai",
            "kansai-hyogo",
            "kansai-kyoto",
            "kansai-nara",
            "kansai-shiga",
            "kansai-wakayama",
        ),
    ),
    ("pack_rovaniemi", "rovaniemi", ("rovaniemi",)),
)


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


def verify_pmtiles(path: Path) -> None:
    if not path.is_file() or path.stat().st_size < PMTILES_HEADER_BYTES:
        raise ValueError(f"Missing or truncated PMTiles archive: {path}")
    with path.open("rb") as f:
        if f.read(len(PMTILES_MAGIC_V3)) != PMTILES_MAGIC_V3:
            raise ValueError(f"Not a PMTiles v3 archive: {path}")


def clean_packs(android_dir: Path) -> None:
    for pack_name, _, _ in PAD_PACKS:
        assets_dir = android_dir / pack_name / "src" / "main" / "assets"
        for sub in ("scene3d", "mappacks"):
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
) -> dict[str, int]:
    if len(PAD_PACKS) > PLAY_ASSET_PACK_QUOTA:
        raise ValueError(f"PAD pack count {len(PAD_PACKS)} exceeds Play quota {PLAY_ASSET_PACK_QUOTA}")

    if grow_sea and sea_box_script is None:
        candidate = repo_root() / "tools" / "basemap" / "sea_box.py"
        if not candidate.is_file():
            raise ValueError(f"sea_box.py not found at {candidate}")
        sea_box_script = candidate

    clean_packs(android_dir)
    totals: dict[str, int] = {}
    lines = [
        "## Android Play Asset Delivery Regional Packs",
        "",
        "| PAD Module | Region Key | 3D (`.m3da` + anchors) | 2D Basemaps (`.pmtiles`) | Total |",
        "| --- | --- | ---: | ---: | ---: |",
    ]

    for pack_name, region_key, basemap_folders in PAD_PACKS:
        module_dir = android_dir / pack_name
        assets_dir = module_dir / "src" / "main" / "assets"
        if not assets_dir.is_dir():
            raise ValueError(f"PAD module assets directory missing: {assets_dir}")

        scene_dst = assets_dir / "scene3d"
        scene_dst.mkdir(parents=True, exist_ok=True)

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
        scene_bytes = dst_m3da.stat().st_size + dst_anchors.stat().st_size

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

        total = scene_bytes + basemap_bytes
        totals[pack_name] = total
        mb = 1024 * 1024
        lines.append(
            f"| `:{pack_name}` | `{region_key}` | {scene_bytes / mb:.2f} MB | {basemap_bytes / mb:.2f} MB | {total / mb:.2f} MB |"
        )
        print(
            f"staged :{pack_name} ({region_key}): 3D {scene_bytes / mb:.2f} MB + 2D {basemap_bytes / mb:.2f} MB = {total / mb:.2f} MB",
            flush=True,
        )

    grand_total = sum(totals.values())
    lines.append(f"| **Total ({len(PAD_PACKS)}/{PLAY_ASSET_PACK_QUOTA} packs)** | | | | **{grand_total / (1024 * 1024):.2f} MB** |")
    if summary_file is not None:
        with summary_file.open("a", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    return totals


def selftest() -> bool:
    def make_pmtiles(size: int = 200) -> bytes:
        buf = bytearray(size)
        buf[: len(PMTILES_MAGIC_V3)] = PMTILES_MAGIC_V3
        return bytes(buf)

    def make_m3da() -> bytes:
        return M3DA_MAGIC + b"\x02\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00"

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        scene_dir = root / "scene3d"
        mappacks_dir = root / "MapPacks"
        android_dir = root / "Android"
        summary = root / "summary.md"
        scene_dir.mkdir()

        for pack_name, region_key, folders in PAD_PACKS:
            (scene_dir / f"{region_key}_pack.m3da").write_bytes(make_m3da())
            (scene_dir / f"{region_key}_anchors.json").write_text('[{"name":"a","latitude":0,"longitude":0,"baseHeight":0}]', encoding="utf-8")
            assets = android_dir / pack_name / "src" / "main" / "assets"
            assets.mkdir(parents=True)
            (assets / f"{pack_name}_meta.json").write_text("{}", encoding="utf-8")
            for idx, folder in enumerate(folders):
                fdir = mappacks_dir / folder
                fdir.mkdir(parents=True)
                (fdir / "basemap.pmtiles").write_bytes(make_pmtiles(256 + idx))
                if idx == 0:
                    (fdir / "terrain.pmtiles").write_bytes(make_pmtiles(160))

        totals = stage_packs(scene_dir, mappacks_dir, android_dir, grow_sea=False, summary_file=summary)
        assert sorted(totals.keys()) == sorted(p[0] for p in PAD_PACKS)
        assert (android_dir / "pack_hongkong/src/main/assets/scene3d/hongKong_pack.m3da").is_file()
        assert (android_dir / "pack_hongkong/src/main/assets/scene3d/hongKong_anchors.json").is_file()
        assert (android_dir / "pack_hongkong/src/main/assets/mappacks/hongkong/basemap.pmtiles").is_file()
        assert (android_dir / "pack_hongkong/src/main/assets/mappacks/hongkong/terrain.pmtiles").is_file()
        assert (android_dir / "pack_kyushu/src/main/assets/mappacks/fukuoka-yamaguchi/basemap.pmtiles").is_file()
        assert (android_dir / "pack_kansai/src/main/assets/mappacks/kansai-kyoto/basemap.pmtiles").is_file()
        assert "4/100 packs" in summary.read_text(encoding="utf-8")

        # Clean removes staged assets while keeping per-pack metadata intact.
        clean_packs(android_dir)
        assert (android_dir / "pack_hongkong/src/main/assets/pack_hongkong_meta.json").is_file()
        assert not (android_dir / "pack_hongkong/src/main/assets/scene3d").exists()
        assert not (android_dir / "pack_hongkong/src/main/assets/mappacks").exists()

        # Corrupt M3DA is rejected.
        (scene_dir / "hongKong_pack.m3da").write_bytes(b"BAD!" + b"\x00" * 32)
        try:
            stage_packs(scene_dir, mappacks_dir, android_dir, grow_sea=False)
            raise AssertionError("Expected corrupt M3DA to fail")
        except ValueError:
            pass

        # Corrupt PMTiles is rejected.
        (scene_dir / "hongKong_pack.m3da").write_bytes(make_m3da())
        (mappacks_dir / "hongkong/basemap.pmtiles").write_bytes(b"PMTiles\x02" + b"\x00" * 200)
        try:
            stage_packs(scene_dir, mappacks_dir, android_dir, grow_sea=False)
            raise AssertionError("Expected PMTiles v2 to fail")
        except ValueError:
            pass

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
