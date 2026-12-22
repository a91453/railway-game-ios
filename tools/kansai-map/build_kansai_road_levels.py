#!/usr/bin/env python3
"""The Kansai map's surveyed street levels (`road_levels.dat`), Fukuoka's
(`tools/fukuoka-map/build_fukuoka_road_levels.py`, decision 1223) pointed
at the six packs of `kansai_packs.json` (decision 1257).

    python3 -I tools/kansai-map/build_kansai_road_levels.py fetch <dem_dir> [--pack <folder>] [--urban-1m] [--workers N]
    python3 -I tools/kansai-map/build_kansai_road_levels.py build <dem_dir> [--pack <folder>] [--qa-dir <dir>]

`--pack` is the base pack's folder (`MapPacks/kansai`, the default); the
five parts are the folders beside it that `kansai_packs.json` names.

`fetch` saves GSI's elevation tiles (標高タイル,
https://maps.gsi.go.jp/development/demtile.html) over the map's box
(`kansai_region.json`, 34.15..35.80 N, 135.00..136.46 E) into `<dem_dir>`
as `<layer>_<z>_<x>_<y>.png`, the names `fetch_gsi_dem.py` and
`GSITileSampler` use, pack by pack in `kansai_packs.json`'s order (Osaka's
first, so a run that stops half way has made the base pack's):

1. the 10 m model (`dem_png`, zoom 14) over the whole box; a tile GSI does
   not have is the sea, and no finer tile under it is asked for;
2. the 5 m models (`dem5a_png`, then `dem5b_png`, then `dem5c_png`, zoom
   15) where the 10 m tile above is land and `water.json` is not all water;
3. with `--urban-1m`, the 1 m laser survey (`dem1a_png`, zoom 17) over the
   six cities the map begins in (`kansai_region.json`'s `starts`: Osaka,
   Kyoto, Kobe, Nara, Otsu, Wakayama), `URBAN_HALF` round each.

A tile already saved is not asked for again, and one GSI answered 404 for
is remembered as `<layer>_<z>_<x>_<y>.none`, so a run that stopped goes on
from where it was. Each tile is written whole or not at all.

`build` reads the ground roads (`transportation`, no bridges or tunnels) of
all six packs' `basemap.pmtiles`, leaves out water (`water.json`), samples
each street every 2 m from the 1 m tiles where there are some, else the
5 m, else the 10 m (`GSITileSampler`), smooths each profile over 30 m,
fades its ends, blends twice over 5 x 5 cells and writes each pack's
sparse `STRL` v2 `road_levels.dat`
(`tools/real-world-population/road_levels_grid.py`'s
`BandedRoadRasterizer`), then lists them in `MapPacks/kansai/pack.json`
(`refresh_manifest`) with `extract_kansai_runs.py`'s sources and byte
counts: `road_levels.dat` for Osaka's, `kansai-<prefecture>/road_levels.dat`
for each part's. `--qa-dir` draws four of Kansai's slopes and city centres
as SVG (`QA_SPOTS`).

The work itself is `tools/map_pack_common/street_levels.py` and
`gsi_tiles.py`'s, every region's the same (decision 1839); what is
Kansai's is here. `--dry-run` says what a step would do and does nothing.

`fetch` needs Python alone. `build` needs what Fukuoka's builder does:
`numpy`, `imagecodecs`, `scipy` and `mapbox_vector_tile`.

Licence: 国土地理院コンテンツ利用規約 (compatible with CC BY 4.0), with the
credit 「国土地理院の標高タイルを加工して作成」; the roads are
OpenStreetMap's (ODbL 1.0).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
REPO = os.path.dirname(TOOLS)
PACK = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks", "kansai")
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(TOOLS, "map_pack_common"))
import pack_config  # noqa: E402
from gsi_tiles import (  # noqa: E402,F401
    FIVE_LAYERS, FIVE_ZOOM, MARGIN, ONE_LAYER, ONE_ZOOM, PNG_SIGNATURE, TEN_LAYER, TEN_ZOOM, URL, WORKERS, WaterMask,
    ancestor, get_tile, open_url, ordered_tiles, run_plan, tile_bounds, tile_path, tile_xy, tiles_in)
from pack_manifest import manifest_order  # noqa: E402,F401
from street_levels import StreetLevels, StrlReader, lookup_in, ramp, render_spot_svg, tiered_eval  # noqa: E402,F401

NAME = "Kansai"
CONTRACTS = "kansai_contracts"
# Half the width and height, in degrees of longitude and latitude, of the
# 1 m tiles asked for round each city the map begins in: each city's
# centre and its nearest hills (Kobe's Kitano, Kyoto's Higashiyama).
URBAN_HALF = {
    "Osaka": (0.10, 0.08),
    "Kyoto": (0.07, 0.07),
    "Kobe": (0.09, 0.05),
    "Nara": (0.05, 0.04),
    "Otsu": (0.05, 0.04),
    "Wakayama": (0.05, 0.04),
}
# The QA figures: (file name, title, west, south, east, north).
QA_SPOTS = (
    ("kobe_sannomiya_kitanozaka", "Kobe Sannomiya - Kitano-zaka", 135.183, 34.688, 135.200, 34.705),
    ("kyoto_higashiyama_kiyomizuzaka", "Kyoto Higashiyama - Kiyomizu-zaka", 135.770, 34.990, 135.790, 35.006),
    ("osaka_umeda_nakanoshima", "Osaka Umeda - Nakanoshima", 135.485, 34.688, 135.505, 34.708),
    ("ikoma_nara_basin_rim", "Ikoma - the Nara Basin's rim", 135.680, 34.665, 135.740, 34.705),
)


def load(name):
    return pack_config.load(name, HERE)


def region():
    return load("kansai_region.json")


def packs():
    return load("kansai_packs.json")


def sources_of(name, prefecture=None):
    import extract_kansai_runs
    return extract_kansai_runs.sources_of(name, prefecture)


_SHARED = None
LEVELS = StreetLevels(sys.modules[__name__])
shared = LEVELS.shared
region_box = LEVELS.region_box
discover_parts = LEVELS.discover_parts
pack_boxes = LEVELS.pack_boxes
urban_cores = LEVELS.urban_cores
fetch_plan = LEVELS.fetch_plan
fetch = LEVELS.fetch
build = LEVELS.build
write_part_outputs = LEVELS.write_part_outputs
refresh_manifest = LEVELS.refresh_manifest
render_qa = LEVELS.render_qa
main = LEVELS.main


if __name__ == "__main__":
    main()
