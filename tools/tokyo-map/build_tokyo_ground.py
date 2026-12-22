#!/usr/bin/env python3
"""The Tokyo map's ground for its map packs (decision 1839): the base map,
the buildings, the people, the water, the heights, the airports and the
land no one builds on, cut along the prefectures' borders into Tokyo's base
pack and the three parts of `tokyo_packs.json`.

    python3 -I tools/tokyo-map/build_tokyo_ground.py plan
    python3 -I tools/tokyo-map/build_tokyo_ground.py all WORK [PACK] [--dry-run]
    python3 -I tools/tokyo-map/build_tokyo_ground.py refresh WORK [PACK] [--osm-from TEXT] [--dry-run]
    python3 -I tools/tokyo-map/build_tokyo_ground.py <step> WORK [PACK] [--dry-run]

The steps are Kansai's (`tools/kansai-map/build_kansai_ground.py` lists
what each makes and with which tool), shared in
`tools/map_pack_common/ground_steps.py`: `extract`, `people`, `basemap`,
`buildings`, `land`, `dem`, `grids`, `split`, `check`. One comes before
them here, `header`: the `pack.json` the others read the map's box from,
which Kansai had from its railways. `check` ends with
`validate_tokyo_packs.py`'s checks, so a pack over 110 MB stops the build.

`all` goes on from the first step whose file is not there; a step named
alone is made again; `refresh` is the month's newer OpenStreetMap on packs
already made (a new WORK each month). `plan` prints what `all` would read,
fetch and write, and which of its needs this machine has. `--dry-run`
prints that and the commands the steps asked for would run; neither fetches
or writes anything.

WORK holds what is downloaded and worked on: `kanto.pbf` (604 MB) and
`chubu.pbf` (586 MB, Yamanashi and Shizuoka) from osmtoday.com, the census
tables, GSI's elevation tiles. `--osm-from` is where the two extracts came
from when they were put there by hand.

Two things are not Kansai's: a pack may hold several prefectures' land
(Kanagawa's has Shizuoka's and Yamanashi's in the box), and Tokyo's border
is not whole in Kanto's extract (five ways round its farthest islands are
not there), so the borders are read by
`tools/map_pack_common/prefecture_borders.py`'s `pack_shapes`, which needs
only the rings on the map closed.

Left for later steps, their tools made per map: the railways, the place
names, the cab's voices, and `road_levels.dat` (`build_tokyo_road_levels.py`).

The heights' grid is Taiwan's 1.875 arc-second cells from the map's own
north-west corner (36.10°N 138.95°E, on the 30 arc-second lattice the
census's cells lie on). The checks: Mount Takao (高尾山, 599 m) and Mount
Oyama (大山, 1252 m) within 25 m of GSI's heights.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import validate_tokyo_packs as tp  # noqa: E402  (puts tools/map_pack_common on the path)
import game_portals  # noqa: E402
import ground_steps  # noqa: E402
import pack_config  # noqa: E402
import pack_manifest  # noqa: E402

NAME, SLUG = "Tokyo", "tokyo"
TASK = "TOKYO-GROUND"
DECISION = tp.DECISION
PACK = tp.PACK
# How far past the map the extract is cut, in degrees.
MARGIN = 0.04
EXTRACTS = ("kanto.pbf", "chubu.pbf")
EXTRACT_URL = "https://osmtoday.com/asia/japan/{name}"
# The summits the heights are checked at: (latitude, longitude, metres),
# from GSI's map.
CHECKS = (("Mount Takao", (35.6252, 139.2436, 599)), ("Mount Oyama", (35.4408, 139.2312, 1252)))
# The airports `airfields.json` should hold, by OpenStreetMap's `iata` or `icao`.
AIRPORTS = {"HND": "羽田機場", "NRT": "成田國際機場", "RJTF": "調布機場"}
DEM_WORKERS = 40
STEPS = ("header",) + ground_steps.STEPS
REFRESH = ground_steps.REFRESH
RECORD = os.path.join(HERE, "tokyo_ground_sources.json")
# Where the extracts came from, when not from `EXTRACT_URL` (`--osm-from`).
OSM_FROM = None
GROUND_SOURCES = pack_manifest.ground_sources("build_tokyo_ground.py")
LICENCES = {pack_manifest.OSM: pack_manifest.OSM_LICENCE}

region, packs = tp.region, tp.packs


def sources_of(name, prefecture=None):
    """Where the packs' file `name` comes from (`pack.json`'s `sources`)."""
    base = os.path.basename(name)
    if base not in GROUND_SOURCES:
        sys.exit(f"{name}: no source is written for it (the railways' files are their own tool's to name)")
    return pack_manifest.with_prefecture(base, GROUND_SOURCES[base], prefecture)


def write_manifest(pack):
    header = pack_config.pack_header(region(), packs(), game_portals.portal_catalog(), game_portals.region_ids(), DECISION)
    return pack_manifest.write_manifest(pack, packs(), header, sources_of, LICENCES, "Tokyo ground data. Made by tools/tokyo-map.")


def problems_of(pack):
    return tp.check_config() + tp.check_made(pack, tp.GROUND)


def step_header(work, pack):
    os.makedirs(pack, exist_ok=True)
    write_manifest(pack)


GROUND = ground_steps.GroundBuilder(sys.modules[__name__])
MAKES = dict(GROUND.makes(), header=lambda work, pack: [os.path.join(pack, "pack.json")])
box, grid_corner, parts, record = GROUND.box, GROUND.grid_corner, GROUND.parts, GROUND.record
retarget, cut_from, main = GROUND.retarget, GROUND.cut_from, GROUND.main
step_extract = GROUND.step_extract
step_people = GROUND.step_people
step_basemap = GROUND.step_basemap
step_buildings = GROUND.step_buildings
step_land = GROUND.step_land
step_dem = GROUND.step_dem
step_grids = GROUND.step_grids
step_split = GROUND.step_split
step_check = GROUND.step_check


if __name__ == "__main__":
    main(sys.argv[1:])
