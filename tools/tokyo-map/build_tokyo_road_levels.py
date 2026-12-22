#!/usr/bin/env python3
"""The Tokyo map's surveyed street levels (`road_levels.dat`), Fukuoka's
(`tools/fukuoka-map/build_fukuoka_road_levels.py`, decision 1223) pointed
at the four packs of `tokyo_packs.json` (decision 1839).

    python3 -I tools/tokyo-map/build_tokyo_road_levels.py fetch <dem_dir> [--pack <folder>] [--urban-1m] [--workers N] [--dry-run]
    python3 -I tools/tokyo-map/build_tokyo_road_levels.py build <dem_dir> [--pack <folder>] [--qa-dir <dir>] [--dry-run]

`--pack` is the base pack's folder (`MapPacks/tokyo`, the default); the
three parts are the folders beside it that `tokyo_packs.json` names.

`fetch` saves GSI's elevation tiles over the map's box into `<dem_dir>`,
the base pack's first: the 10 m model, the 5 m ones on land, and with
`--urban-1m` the 1 m laser survey round the four places the map begins at
(`URBAN_HALF`). It may be `build_tokyo_ground.py`'s `WORK/gsi`, whose names
are the same: then only what is not there is asked for. `build` writes each
pack's `road_levels.dat` from the ground roads of its `basemap.pmtiles` and
lists them in `pack.json`. `--dry-run` says what either would do, asks for
nothing and writes nothing.

The work is `tools/map_pack_common/street_levels.py` and `gsi_tiles.py`'s,
as Kansai's (`tools/kansai-map/build_kansai_road_levels.py` says how a
street's level is made). `fetch` and `--dry-run` need Python alone;
`build` needs `numpy`, `imagecodecs`, `scipy` and `mapbox_vector_tile`.

Licence: 国土地理院コンテンツ利用規約 (compatible with CC BY 4.0), with the
credit 「国土地理院の標高タイルを加工して作成」; the roads are
OpenStreetMap's (ODbL 1.0).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import validate_tokyo_packs as tp  # noqa: E402  (puts tools/map_pack_common on the path)
from build_tokyo_ground import sources_of  # noqa: E402,F401
from street_levels import StreetLevels  # noqa: E402

NAME = "Tokyo"
CONTRACTS = "validate_tokyo_packs"
PACK = tp.PACK
region, packs = tp.region, tp.packs
# Half the width and height, in degrees of longitude and latitude, of the
# 1 m tiles asked for round each place the map begins at: Tokyo from
# Shibuya's valley to Ueno's bluff, Yokohama's Yamate, the edge of the
# Omiya upland, Chiba's.
URBAN_HALF = {
    "Tokyo": (0.09, 0.07),
    "Yokohama": (0.06, 0.05),
    "Saitama": (0.05, 0.06),
    "Chiba": (0.05, 0.04),
}
# The QA figures: (file name, title, west, south, east, north).
QA_SPOTS = (
    ("shibuya_dogenzaka", "Shibuya - Dogenzaka and Miyamasuzaka", 139.692, 35.650, 139.712, 35.667),
    ("ueno_yanaka", "Ueno - the bluff to Yanaka", 139.762, 35.708, 139.782, 35.728),
    ("yokohama_yamate", "Yokohama Motomachi - Yamate", 139.638, 35.432, 139.660, 35.448),
    ("atami_slopes", "Atami - the slopes over the station", 139.064, 35.090, 139.084, 35.110),
)

_SHARED = None
LEVELS = StreetLevels(sys.modules[__name__])
main = LEVELS.main


if __name__ == "__main__":
    main()
