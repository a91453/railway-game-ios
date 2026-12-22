#!/usr/bin/env python3
"""The Tokyo map's box and four packs, checked (decision 1839).

    python3 -I tools/tokyo-map/validate_tokyo_packs.py                  # the files here alone
    python3 -I tools/tokyo-map/validate_tokyo_packs.py PACK             # and the made packs: PACK is .../MapPacks/tokyo
    python3 -I tools/tokyo-map/validate_tokyo_packs.py PACK --ground    # the railways' files may still be missing

Exits 1 and prints each problem when anything is wrong:

1. **Size**: a pack's files come to more than 110 MB (110,000,000 bytes on
   disk; `tokyo_packs.json`'s `maxPackBytes`, which may say less, never more).
2. **Files**: a file of `partFiles` or `sharedFiles` missing from a pack,
   empty, listed twice, or in a pack whose file it is not.
3. **Land**: a place of `tokyo_region.json`'s `checkPoints`, or any place
   `tokyo_wave12_spec.json` gives, outside the box or in another pack than
   it should be; a prefecture the box reaches that no pack holds, or two do
   (`tokyo_prefecture_cells.json`, measured from OpenStreetMap's borders).
4. **The game's contracts**: the region, its portal, its asset packs' names
   and what a part holds, as `kansai_contracts.py` checks Kansai's.

Standard library only; nothing is fetched. The checks themselves are
`tools/map_pack_common/`'s (`pack_config.py`, `pack_checks.py`).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
REPO = os.path.dirname(TOOLS)
sys.path.insert(0, os.path.join(TOOLS, "map_pack_common"))
import box_geometry  # noqa: E402
import game_portals  # noqa: E402
import pack_checks  # noqa: E402
import pack_config  # noqa: E402

REGION = "jp-tokyo"
DECISION = 1839
PACK = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks", "tokyo")
JAPAN_PACK = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks", "fukuoka", "pack.json")
CELLS = os.path.join(HERE, "tokyo_prefecture_cells.json")
# What `build_tokyo_ground.py` makes; the railways', the place names, the
# cab's voices and the street levels come from tools of their own.
GROUND = ("pack.json", "heights.dat", "terrain.pmtiles", "water.json", "population.json", "no_build.json", "airfields.json",
          "basemap.pmtiles", "buildings.pmtiles")
# The most one region may take to download, all its packs together
# (decision 1525, `OfflineMapCacheBudgetSpec.maxCompressedPackBytes`).
REGION_DOWNLOAD_BYTES = 268_435_456


def load(name):
    return pack_config.load(name, HERE)


def region():
    return load("tokyo_region.json")


def packs():
    return load("tokyo_packs.json")


def spec_places(value):
    """Every {"lat", "lon"} of `tokyo_wave12_spec.json`, and what it is of."""
    if isinstance(value, dict):
        if "lat" in value and "lon" in value:
            yield str(value.get("code") or value.get("ja") or "a place"), value["lat"], value["lon"]
        for item in value.values():
            yield from spec_places(item)
    elif isinstance(value, list):
        for item in value:
            yield from spec_places(item)


def check_spec(spec, area, cells, of_packs):
    """Whether every place the planned lines give is on the map and some pack's."""
    problems = []
    owner = pack_checks.pack_of_prefecture(of_packs)
    for name, latitude, longitude in spec_places(spec):
        if not box_geometry.inside(area["extent"], (longitude, latitude)):
            problems.append(f"tokyo_wave12_spec.json's {name}: it is outside the map's box")
        elif cells.prefecture_at(latitude, longitude) not in owner:
            problems.append(f"tokyo_wave12_spec.json's {name}: no pack holds it")
    return problems


def check_config(area=None, of_packs=None, spec=None, cells=None):
    """The problems of the files in this folder."""
    area, of_packs = area or region(), of_packs or packs()
    spec = spec or load("tokyo_wave12_spec.json")
    cells = cells or pack_checks.PrefectureCells.open(CELLS)
    names, catalog = game_portals.region_ids(), game_portals.portal_catalog()
    systems = sorted({line["id"].split(":")[0] for line in spec["lines"]})
    return (pack_config.check_region(area, catalog, names, REGION)
            + pack_config.check_packs(of_packs, area, JAPAN_PACK)
            + pack_config.check_systems(of_packs, systems)
            + pack_checks.check_lists(of_packs)
            + pack_checks.check_cells(cells, of_packs, area)
            + pack_checks.check_points(area["checkPoints"], cells, of_packs, area)
            + check_spec(spec, area, cells, of_packs))


def check_made(base_path, required=None, of_packs=None):
    """The problems of the packs made at `base_path` and beside it."""
    of_packs = of_packs or packs()
    sizes = pack_checks.sizes_on_disk(of_packs, base_path)
    return pack_checks.check_files(of_packs, sizes, required) + pack_checks.check_sizes(of_packs, sizes)


def main(argv):
    ground = "--ground" in argv
    paths = [item for item in argv if item != "--ground"]
    if len(paths) > 1 or (ground and not paths) or any(item.startswith("-") for item in paths):
        sys.exit(__doc__)
    problems = check_config()
    if paths:
        problems += check_made(paths[0], GROUND if ground else None)
        sizes = pack_checks.sizes_on_disk(packs(), paths[0])
        for folder, files in sizes.items():
            print(f"{folder}: {len(files)} files, {pack_checks.megabytes(sum(files.values()))}")
        total = sum(sum(files.values()) for files in sizes.values())
        print(f"all: {pack_checks.megabytes(total)}")
        if total > REGION_DOWNLOAD_BYTES:
            print(f"notice: decision 1525 lets one region take {REGION_DOWNLOAD_BYTES} bytes to download; settle that before release")
    for problem in problems:
        print(problem)
    print(f"{len(problems)} problem(s)" if problems else "The Tokyo map's files agree.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
