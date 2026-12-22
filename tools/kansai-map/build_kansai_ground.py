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
pointed at Kansai (`retarget`), so the maps' ground is made the same way
and a fix to a tool mends them all. The steps themselves are
`tools/map_pack_common/ground_steps.py`'s, every region's the same
(decision 1839); what is Kansai's is here:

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
touches nothing; `--dry-run` after any other says what that would run.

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
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "map_pack_common"))
from ground_steps import REFRESH, STEPS, GroundBuilder, run, sha256  # noqa: E402,F401
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402

NAME, SLUG = "Kansai", "kansai"
TASK = "KANSAI-DAY3-BUILD-LOADABLE-PACK"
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
RECORD = os.path.join(HERE, "kansai_ground_sources.json")
# Where the extracts came from, when not from `EXTRACT_URL` (`--osm-from`).
OSM_FROM = None


def region():
    return kc.load("kansai_region.json")


def packs():
    return kc.load("kansai_packs.json")


def write_manifest(pack):
    import extract_kansai_runs
    return extract_kansai_runs.write_manifest(pack)


def problems_of(pack):
    return kc.check_all()


GROUND = GroundBuilder(sys.modules[__name__])
MAKES = GROUND.makes()
extent, box, grid_corner, parts = GROUND.extent, GROUND.box, GROUND.grid_corner, GROUND.parts
record, retarget, cut_from, plan, main = GROUND.record, GROUND.retarget, GROUND.cut_from, GROUND.plan, GROUND.main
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
