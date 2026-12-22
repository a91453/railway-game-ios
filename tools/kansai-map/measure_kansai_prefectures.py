#!/usr/bin/env python3
"""The six prefectures of the Kansai map (decision 1257) as OpenStreetMap
draws them: each one's box inside the map's (`kansai_packs.json`'s `box`,
which says where a part's tiles can lie) and the place of each
prefecture's capital (`kansai_region.json`'s `starts`).

    python3 -I tools/kansai-map/measure_kansai_prefectures.py kansai.pbf
    python3 -I tools/kansai-map/measure_kansai_prefectures.py kansai.pbf --regions

Prints what it measured beside what the two files hold, and exits 1 when
they differ: the files are written by hand from this, so the numbers in
them have a measurement behind them.

`--regions` (decision 1266) measures instead the boxes the game asks
whether a place needs a part (`OverseasStartLand.partRegions` in
`Sources/GamePresentation/OverseasStartLand.swift`): for each prefecture
but Osaka, at most four boxes on a 0.01° grid whose every cell lies
wholly in that prefecture (its corners, edges' middles and middle, nine
points, inside its border), so a place in a box never lies in Osaka or
another prefecture; chosen greedily, each the box holding the most cells
the ones before it left, a cell with a station of the game's Kansai pack
or a place a game begins at (`kansai_region.json`'s `starts`) in it
worth a thousand. It prints them beside the Swift file's, and
exits 1 when they differ.

The borders are `boundary=administrative`, `admin_level=4` relations
(大阪府, 京都府, 兵庫県, 奈良県, 滋賀県, 和歌山県), read whole from
osmtoday.com's Kansai extract, as `tools/fukuoka-map/split_prefectures.py`
reads Kyushu's. A prefecture on the sea has its border out at sea, and
some reach beyond the map, so a box is that of the border's parts inside
the map's box, rounded outward to 0.01°. A capital
is OpenStreetMap's `place` node of the city, rounded to 0.001° (some
100 m), as Kyushu's starts are.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402  (puts tools/map_pack_common on the path)
from prefecture_borders import (  # noqa: E402,F401
    GRID, border_segments, cell_mask, chosen_boxes, in_degrees, measure, members)

CAPITALS = {"大阪府": "大阪市", "京都府": "京都市", "兵庫県": "神戸市", "奈良県": "奈良市", "滋賀県": "大津市", "和歌山県": "和歌山市"}
# Boxes per prefecture: Kyoto is long and bent, and four hold most of it.
MOST = 4
PACK = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "MapPacks", "kansai")
SWIFT = os.path.join(HERE, "..", "..", "Sources", "GamePresentation", "OverseasStartLand.swift")


def pack_stations(extent):
    """The cells (row, column) of every station in the game's Kansai pack."""
    import glob
    import json
    cells = set()
    for path in sorted(glob.glob(os.path.join(PACK, "*.json"))):
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        if not isinstance(data, dict) or not isinstance(data.get("lines"), list):
            continue
        for line in data["lines"]:
            for station in line.get("stations", []):
                cells.add((math.floor((station["lat"] - extent["south"]) / GRID), math.floor((station["lon"] - extent["west"]) / GRID)))
    return cells


def swift_regions(text):
    """The Kansai folders' boxes in `OverseasStartLand.partRegions`."""
    import re
    found = {}
    for folder, body in re.findall(r'\("(kansai-[a-z]+)", \[(.*?)\]\)', text, re.S):
        found[folder] = [dict(zip(("north", "south", "west", "east"), map(float, box)))
                         for box in re.findall(r"north: ([-0-9.]+), south: ([-0-9.]+), west: ([-0-9.]+), east: ([-0-9.]+)", body)]
    return found


def regions(extract):
    region, packs = kc.load("kansai_region.json"), kc.load("kansai_packs.json")
    extent = region["extent"]
    names = {part["prefecture"]: part["folder"] for part in packs["parts"]}
    segments = border_segments(extract, members(extract, set(names)))
    with open(SWIFT, encoding="utf-8") as f:
        swift = swift_regions(f.read())
    # The places a game begins at weigh as a station: each must be in its
    # own part's boxes.
    stations = pack_stations(extent) | {(math.floor((start["latitude"] - extent["south"]) / GRID),
                                         math.floor((start["longitude"] - extent["west"]) / GRID)) for start in region["starts"]}
    differ = 0
    for name, folder in names.items():
        mask = cell_mask(segments[name], extent)
        chosen = chosen_boxes(mask, MOST, stations)
        boxes = [in_degrees(box, extent) for box in chosen]
        total = sum(map(sum, mask))
        held = {(r, c) for r0, r1, c0, c1 in chosen for r in range(r0, r1) for c in range(c0, c1)}
        own = {(r, c) for r, c in stations if 0 <= r < len(mask) and 0 <= c < len(mask[0]) and mask[r][c]}
        same = swift.get(folder) == boxes
        differ += not same
        print(f"{folder} {name}: {len(boxes)} boxes holding {len(held)} of its {total} whole cells "
              f"({100 * len(held) // max(total, 1)}%) and {len(own & held)} of the {len(own)} with a station")
        for box in boxes:
            print(f"    MapPack.Extent(north: {box['north']:.2f}, south: {box['south']:.2f}, west: {box['west']:.2f}, east: {box['east']:.2f}),")
        if not same:
            print(f"  <- the Swift file holds {swift.get(folder)}")
    sys.exit(1 if differ else 0)


def main(extract, *flags):
    if "--regions" in flags:
        regions(extract)
        return
    region, packs = kc.load("kansai_region.json"), kc.load("kansai_packs.json")
    measured = measure(extract, region["extent"], CAPITALS)
    differ = 0
    for pack in [packs["base"]] + packs["parts"]:
        found = measured[pack["prefecture"]]
        start = region["starts"][pack["start"]]
        capital = found["capital"]
        place = (round(capital[0], 3), round(capital[1], 3)) if capital else None
        same = found["box"] == pack.get("box") and place == (start["latitude"], start["longitude"])
        differ += not same
        print(f"{pack['folder']} {pack['prefecture']}: box {found['box']}, {CAPITALS[pack['prefecture']]} at {place}"
              + ("" if same else f"  <- the files hold {pack.get('box')} and {(start['latitude'], start['longitude'])}"))
    sys.exit(1 if differ else 0)


if __name__ == "__main__":
    main(*sys.argv[1:])
