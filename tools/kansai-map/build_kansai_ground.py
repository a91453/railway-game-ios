#!/usr/bin/env python3
"""The Kansai map's ground for its map pack (decision 1262): the base map,
the buildings, the people, the water, the heights, the airports and the
land no one builds on, cut along the prefectures' borders into Osaka's
base pack and the five prefectures' parts (`kansai_packs.json`).

    python3 -I tools/kansai-map/build_kansai_ground.py plan
    python3 -I tools/kansai-map/build_kansai_ground.py all WORK
    python3 -I tools/kansai-map/build_kansai_ground.py refresh WORK [PACK] [--osm-from TEXT]
    python3 -I tools/kansai-map/build_kansai_ground.py <step> WORK [PACK]

It makes nothing new: every step is a tool Japan's first map already uses,
pointed at Kansai (`retarget`), so the two maps' ground is made the same
way and a fix to a tool mends both:

| step | makes | with |
|---|---|---|
| `extract` | `WORK/kansai-map.pbf`, `WORK/admin4.pbf` | `osmium merge`, `extract`, `tags-filter` (the command, GPL-3.0, run and not copied) |
| `people` | `population.json` | `tools/census-grid/japan_census_grid.py` |
| `basemap` | `basemap.pmtiles` | `tools/basemap/build_basemap.py`, `overseas_ground.coast_in_box` |
| `buildings` | `buildings.pmtiles` | `tools/overseas-map/overseas_buildings.py` |
| `land` | `airfields.json`, `no_build.json` | `tools/airfields/build_airfields.py`, `tools/no-build-land/build_no_build.py` |
| `dem` | `WORK/gsi/*.png` | `tools/fukuoka-map/fetch_gsi_dem.py` |
| `grids` | `heights.dat`, `water.json`, `terrain.pmtiles` | `tools/fukuoka-map/build_fukuoka_ground.py grids` |
| `split` | the five parts' `basemap.pmtiles`, `buildings.pmtiles` | `tools/fukuoka-map/split_prefectures.py` |
| `check` | `pack.json` again, the contracts | `extract_kansai_runs.write_manifest`, `kansai_contracts.py` |

`all` runs them in that order and goes on from the first whose file is
not there; a step named alone is made again. `plan` prints what `all`
would read, fetch and write and which of its needs this machine has, and
touches nothing.

`refresh` is the month's newer OpenStreetMap on the pack as it ships: it
makes `REFRESH`'s steps again whether their files are there or not (`all`
would find every one made and do nothing), and leaves the people, the
heights and the water as they are (their sources do not move by the
month; the water's shore moves by under 0.1 %). Give it a new WORK each
month, or it reads last month's extracts. It stops at the first step that
fails, with the base pack's files already the whole map's: then
`git checkout -- 'RailwayGameApp/Resources/MapPacks/kansai*'` before trying again.

`--osm-from` is where WORK's `kansai.pbf` and `chubu.pbf` came from when
they were put there by hand (osmtoday.com has had days of empty files):
it goes in the records in place of osmtoday.com's addresses.

WORK holds what is downloaded and worked on: `kansai.pbf` and `chubu.pbf`
(OpenStreetMap, https://osmtoday.com/asia/japan/, the two
`build_kansai_lines.py` reads; fetched when they are not there), the
census tables, GSI's elevation tiles. Some 28,000 tiles of 5 m and 10 m
heights over the six prefectures (about an hour at `DEM_WORKERS` at once)
and a base map of Japan's second city: a Mac's job, hours not minutes.

Left for later steps, their tools made per map: `place_names.json`
(`tools/place-names/build_overseas_place_names.py`), `road_levels.dat`
(`tools/fukuoka-map/build_fukuoka_road_levels.py`), and Overture's and
PLATEAU's building outlines where OpenStreetMap has few.

The heights' grid is Taiwan's 1.875 arc-second cells from the map's own
north-west corner (35.80°N 135.00°E, on the 30 arc-second lattice the
census's cells lie on). The checks: Mount Ikoma (生駒山, 642 m) and Mount
Rokko (六甲山, 931 m) within 25 m of GSI's heights; of the model's pixels
above 1 m, at least 97 % land by OpenStreetMap's coastline.
"""
import datetime
import hashlib
import json
import os
import shutil
import subprocess
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
REPO = os.path.dirname(TOOLS)
for folder in ("fukuoka-map", "overseas-map", "basemap", "real-world-population", "hk-map", "census-grid", "airfields",
               "no-build-land"):
    sys.path.insert(0, os.path.join(TOOLS, folder))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402

PACK = kc.PACK
DECISION = 1262
# The extract's box (west, south, east, north): the map and 0.04° round it.
MARGIN = 0.04
EXTRACTS = ("kansai.pbf", "chubu.pbf")
EXTRACT_URL = "https://osmtoday.com/asia/japan/{name}"
# The summits the heights are checked at: (latitude, longitude, metres),
# from GSI's map.
CHECKS = (("Mount Ikoma", (34.6785, 135.6790, 642)), ("Mount Rokko", (34.7780, 135.2636, 931)))
# Kansai International, Osaka (Itami), Kobe and Yao: the airports
# `airfields.json` should hold, by OpenStreetMap's `iata` or `icao`.
AIRPORTS = {"KIX": "關西國際機場", "ITM": "大阪國際（伊丹）機場", "UKB": "神戶機場", "RJOY": "八尾機場"}
DEM_WORKERS = 40
STEPS = ("extract", "people", "basemap", "buildings", "land", "dem", "grids", "split", "check")
# What a month's newer OpenStreetMap makes again (`refresh`).
REFRESH = ("extract", "basemap", "buildings", "land", "split", "check")
RECORD = os.path.join(HERE, "kansai_ground_sources.json")
# Where the extracts came from, when not from `EXTRACT_URL` (`--osm-from`).
OSM_FROM = None


def extent():
    return kc.load("kansai_region.json")["extent"]


def box():
    e = extent()
    return (round(e["west"] - MARGIN, 2), round(e["south"] - MARGIN, 2), round(e["east"] + MARGIN, 2), round(e["north"] + MARGIN, 2))


def grid_corner():
    """The heights' grid's corner and the cell it is cut from: the map's
    north-west corner on the 30 arc-second lattice."""
    e = extent()
    return {"north": e["north"], "west": e["west"], "cellDegrees": 1 / 120}


def parts():
    """`split_prefectures.PARTS` for Kansai: the base's folder and
    prefecture first, then each part's."""
    packs = kc.load("kansai_packs.json")
    return ((packs["base"]["folder"], packs["base"]["prefecture"]),) + tuple((p["folder"], p["prefecture"]) for p in packs["parts"])


def record(name, entry):
    """What a step read, in `kansai_ground_sources.json`."""
    sources = {"task": "KANSAI-DAY3-BUILD-LOADABLE-PACK", "decision": DECISION, "inputs": {}}
    if os.path.exists(RECORD):
        with open(RECORD, encoding="utf-8") as f:
            sources = json.load(f)
    sources["inputs"][name] = entry
    with open(RECORD, "w", encoding="utf-8") as f:
        json.dump(sources, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def retarget():
    """Japan's first map's ground tools pointed at Kansai: they read the
    map's box, places to begin, parts and manifest from their own modules
    when they run, so those are set here. Returns the modules."""
    import build_fukuoka_ground
    import build_fukuoka_rail
    import extract_kansai_runs
    import split_prefectures
    header = kc.load(os.path.join("staged", "pack_header.json"))
    build_fukuoka_rail.EXTENT = dict(extent())
    build_fukuoka_rail.STARTS = header["starts"]
    build_fukuoka_rail.OLDER = []
    build_fukuoka_rail.EARLIER = []
    build_fukuoka_rail.write_manifest = extract_kansai_runs.write_manifest
    build_fukuoka_ground.GRID_CORNER = grid_corner()
    build_fukuoka_ground.BOX = box()
    build_fukuoka_ground.TITLE = "Kansai"
    build_fukuoka_ground.CHECKS = CHECKS
    build_fukuoka_ground.DOWNLOADED = datetime.date.today().isoformat()
    build_fukuoka_ground.RECORD = RECORD
    build_fukuoka_ground.record = record
    split_prefectures.PARTS = parts()
    return build_fukuoka_ground, build_fukuoka_rail, split_prefectures


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def run(*command):
    print("$ " + " ".join(command), flush=True)
    subprocess.run(command, check=True)


def cut_from():
    return ((OSM_FROM or "https://osmtoday.com/asia/japan/kansai.pbf and chubu.pbf") + " (osmium merge), cut with osmium extract -b "
            + ",".join(f"{v:g}" for v in box()) + " -s smart")


# MARK: - The steps

def step_extract(work, pack):
    for name in EXTRACTS:
        path = os.path.join(work, name)
        if not os.path.exists(path):
            print(f"fetching {EXTRACT_URL.format(name=name)}", flush=True)
            urllib.request.urlretrieve(EXTRACT_URL.format(name=name), path)
    merged = os.path.join(work, "merged.pbf")
    run("osmium", "merge", *[os.path.join(work, name) for name in EXTRACTS], "-o", merged, "--overwrite")
    run("osmium", "extract", "-b", ",".join(f"{v:g}" for v in box()), "-s", "smart", "-o", os.path.join(work, "kansai-map.pbf"),
        merged, "--overwrite")
    # The prefectures' borders whole: `extract` cuts a box's relations.
    run("osmium", "tags-filter", "-o", os.path.join(work, "admin4.pbf"), merged, "r/admin_level=4", "--overwrite")
    for name in EXTRACTS:
        record(name + " (the ground)", {"sha256": sha256(os.path.join(work, name)), "from": OSM_FROM or EXTRACT_URL.format(name=name),
                                         "licence": "ODbL 1.0, © OpenStreetMap contributors"})


def step_people(work, pack):
    import japan_census_grid
    zips = os.path.join(work, "estat")
    os.makedirs(zips, exist_ok=True)
    census_record = os.path.join(zips, "japan_sources.json")
    previous = japan_census_grid.RECORD
    japan_census_grid.RECORD = census_record
    try:
        japan_census_grid.main(["fetch", pack, zips])
        japan_census_grid.main(["build", zips, pack])
    finally:
        japan_census_grid.RECORD = previous
    if os.path.exists(census_record):
        with open(census_record, encoding="utf-8") as f:
            record("e-Stat census", json.load(f))


def step_basemap(work, pack):
    import build_basemap
    import overseas_ground
    retarget()
    e = extent()
    build_basemap.SEA_MARGIN = 0.05
    build_basemap.main(os.path.join(work, "kansai-map.pbf"), os.path.join(pack, "basemap.pmtiles"), name="Kansai base map",
                       center=(round((e["west"] + e["east"]) / 2, 2), round((e["south"] + e["north"]) / 2, 2), 10),
                       coastline=overseas_ground.coast_in_box(box()))


def step_buildings(work, pack):
    import build_hk_buildings as hk
    import extract_kansai_runs
    import overseas_buildings
    use_of = dict(hk.USE_OF, agricultural="agricultural", roof="transportation")
    overseas_buildings.make(
        os.path.join(work, "kansai-map.pbf"), pack, dict(extent()), title="Kansai building footprints", use_of=use_of,
        report_path=os.path.join(HERE, "kansai_buildings.json"), extract_from=cut_from(), decision=DECISION,
        write_manifest=extract_kansai_runs.write_manifest)


def step_land(work, pack):
    import build_airfields
    import build_no_build
    source = os.path.join(work, "kansai-map.pbf")
    build_airfields.main(source, os.path.join(pack, "airfields.json"))
    build_no_build.main(source, os.path.join(pack, "no_build.json"))
    with open(os.path.join(pack, "airfields.json"), encoding="utf-8") as f:
        text = f.read()
    missing = [f"{code} ({name})" for code, name in AIRPORTS.items() if code not in text]
    if missing:
        print("airfields.json does not name " + ", ".join(missing) + ": look at what OpenStreetMap tags them", flush=True)


def step_dem(work, pack):
    import fetch_gsi_dem
    retarget()
    fetch_gsi_dem.WORKERS = DEM_WORKERS
    fetch_gsi_dem.main(os.path.join(work, "gsi"))


def step_grids(work, pack):
    ground, _, _ = retarget()
    ground.grids(os.path.join(work, "gsi"), os.path.join(work, "kansai-map.pbf"), pack)


def step_split(work, pack):
    _, _, split = retarget()
    with open(os.path.join(pack, "pack.json"), encoding="utf-8") as f:
        cut = any("/" in name for name in json.load(f)["files"])
    report = {}
    # The first cut takes both files at once; parts cut already
    # (`refresh`) are cut again a file at a time, `split.main` stopping
    # otherwise.
    for name in split.FILES if cut else (None,):
        report.update(split.main(os.path.join(work, "admin4.pbf"), os.path.dirname(os.path.abspath(pack)), name))
    record("the parts", report)


def step_check(work, pack):
    import extract_kansai_runs
    manifest = extract_kansai_runs.write_manifest(pack)
    print(f"pack.json: {len(manifest['files'])} files, {manifest['bytes'] / 1e6:.1f} MB", flush=True)
    problems = kc.check_all()
    for problem in problems:
        print(problem)
    if problems:
        sys.exit(f"{len(problems)} problems")
    print("The Kansai map's files agree.")


MAKES = {
    "extract": lambda work, pack: [os.path.join(work, "kansai-map.pbf"), os.path.join(work, "admin4.pbf")],
    "people": lambda work, pack: [os.path.join(pack, "population.json")],
    "basemap": lambda work, pack: [os.path.join(pack, "basemap.pmtiles")],
    "buildings": lambda work, pack: [os.path.join(pack, "buildings.pmtiles")],
    "land": lambda work, pack: [os.path.join(pack, "airfields.json"), os.path.join(pack, "no_build.json")],
    "dem": lambda work, pack: [os.path.join(work, "gsi", ".done")],
    "grids": lambda work, pack: [os.path.join(pack, name) for name in ("heights.dat", "water.json", "terrain.pmtiles")],
    "split": lambda work, pack: [os.path.join(os.path.dirname(os.path.abspath(pack)), folder, "basemap.pmtiles") for folder, _ in parts()[1:]],
    "check": lambda work, pack: [],
}


def dem_tiles():
    """How many tiles `dem` asks GSI for at most: (10 m, 5 m)."""
    import fetch_gsi_dem
    retarget()
    return len(fetch_gsi_dem.tiles(14)), len(fetch_gsi_dem.tiles(15))


def plan(work, pack):
    e, b = extent(), box()
    print(f"The map: N{e['north']} S{e['south']} W{e['west']} E{e['east']}; the extract's box {','.join(f'{v:g}' for v in b)}")
    print(f"The heights' grid from {grid_corner()['north']}°N {grid_corner()['west']}°E; checked at " + ", ".join(
        f"{name} ({height} m)" for name, (_, _, height) in CHECKS))
    print("The parts: " + ", ".join(f"{folder} ({prefecture})" for folder, prefecture in parts()))
    ten, five = dem_tiles()
    print(f"GSI's elevation tiles: at most {ten} of 10 m and {five} of 5 m (the sea's are not asked for)")
    needs = {"osmium (the command)": shutil.which("osmium") is not None}
    for module in ("osmium", "numpy", "PIL", "imagecodecs", "shapely"):
        try:
            __import__(module)
            needs[module] = True
        except ImportError:
            needs[module] = False
    print("This machine has: " + ", ".join(f"{name} {'yes' if there else 'NO'}" for name, there in needs.items()))
    for step in STEPS:
        made = MAKES[step](work, pack)
        state = "always" if not made else "made" if all(os.path.exists(path) for path in made) else "to make"
        print(f"  {step}: {state}" + (": " + ", ".join(os.path.relpath(path, REPO) if path.startswith(REPO) else path for path in made) if made else ""))
    return needs


def main(argv):
    global OSM_FROM
    argv = list(argv)
    if "--osm-from" in argv:
        at = argv.index("--osm-from")
        if not argv[at + 1:at + 2]:
            sys.exit(__doc__)
        OSM_FROM = argv[at + 1]
        del argv[at:at + 2]
    if not argv or argv[0] not in STEPS + ("all", "refresh", "plan") or len(argv) > 3 or argv == ["refresh"]:
        sys.exit(__doc__)
    work = os.path.abspath(argv[1]) if len(argv) > 1 else os.path.join(REPO, ".kansai-work")
    pack = os.path.abspath(argv[2]) if len(argv) > 2 else PACK
    if argv[0] == "plan":
        plan(work, pack)
        return
    os.makedirs(work, exist_ok=True)
    steps = {name: globals()["step_" + name] for name in STEPS}
    if argv[0] == "refresh":
        for name in REFRESH:
            print(f"== {name}", flush=True)
            steps[name](work, pack)
        return
    if argv[0] != "all":
        steps[argv[0]](work, pack)
        return
    for name in STEPS:
        made = MAKES[name](work, pack)
        if made and all(os.path.exists(path) for path in made):
            print(f"== {name}: made already", flush=True)
            continue
        print(f"== {name}", flush=True)
        steps[name](work, pack)
        if name == "dem":
            open(os.path.join(work, "gsi", ".done"), "w").close()


if __name__ == "__main__":
    main(sys.argv[1:])
