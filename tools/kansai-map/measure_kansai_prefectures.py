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

import osmium

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

CAPITALS = {"大阪府": "大阪市", "京都府": "京都市", "兵庫県": "神戸市", "奈良県": "奈良市", "滋賀県": "大津市", "和歌山県": "和歌山市"}


class Borders(osmium.SimpleHandler):
    def __init__(self, names):
        super().__init__()
        self.names, self.members = names, {}

    def relation(self, r):
        tags = dict(r.tags)
        if tags.get("boundary") == "administrative" and tags.get("admin_level") == "4" and tags.get("name") in self.names:
            self.members[tags["name"]] = {m.ref for m in r.members if m.type == "w"}


def shapes(extract, members, cities, extent):
    """Each prefecture's (south, north, west, east) inside the map's box
    and each city's place."""
    # A way between two prefectures is both's.
    of = {}
    for name, refs in members.items():
        for ref in refs:
            of.setdefault(ref, []).append(name)
    boxes, places = {}, {}
    ways = osmium.FileProcessor(extract).with_locations().with_filter(osmium.filter.EntityFilter(osmium.osm.WAY)) \
        .with_filter(osmium.filter.IdFilter(list(of)).enable_for(osmium.osm.WAY))
    for w in ways:
        points = [(n.lon, n.lat) for n in w.nodes]
        kept = [end for a, b in zip(points, points[1:]) for end in (kg.clip_segment(a, b, extent) or ())]
        if not kept:
            continue
        lats, lons = [p[1] for p in kept], [p[0] for p in kept]
        for name in of[w.id]:
            box = boxes.setdefault(name, [90.0, -90.0, 180.0, -180.0])
            box[0], box[1] = min(box[0], *lats), max(box[1], *lats)
            box[2], box[3] = min(box[2], *lons), max(box[3], *lons)
    nodes = osmium.FileProcessor(extract).with_filter(osmium.filter.EntityFilter(osmium.osm.NODE)) \
        .with_filter(osmium.filter.KeyFilter("place"))
    for n in nodes:
        if n.tags.get("place") == "city" and n.tags.get("name") in cities:
            places[n.tags["name"]] = (n.location.lat, n.location.lon)
    return boxes, places


def measure(extract, extent):
    borders = Borders(set(CAPITALS))
    borders.apply_file(extract, filters=[osmium.filter.EntityFilter(osmium.osm.RELATION)])
    missing = sorted(set(CAPITALS) - set(borders.members))
    if missing:
        sys.exit(f"OpenStreetMap's extract has no border of {missing}")
    boxes, places = shapes(extract, borders.members, set(CAPITALS.values()), extent)
    out = {}
    for name, (south, north, west, east) in boxes.items():
        out[name] = {
            "box": {"north": min(extent["north"], math.ceil(north * 100) / 100), "south": max(extent["south"], math.floor(south * 100) / 100),
                    "west": max(extent["west"], math.floor(west * 100) / 100), "east": min(extent["east"], math.ceil(east * 100) / 100)},
            "capital": places.get(CAPITALS[name]),
        }
    return out


GRID = 0.01
# Boxes per prefecture: Kyoto is long and bent, and four hold most of it.
MOST = 4
STATION_WEIGHT = 1000
PACK = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "MapPacks", "kansai")
SWIFT = os.path.join(HERE, "..", "..", "Sources", "GamePresentation", "OverseasStartLand.swift")


def border_segments(extract, members):
    """Every segment of each prefecture's border ways, in (lon, lat), not
    clipped: the even-odd rule over them is the prefecture's inside
    whatever order the ways are in."""
    of = {}
    for name, refs in members.items():
        for ref in refs:
            of.setdefault(ref, []).append(name)
    segments = {name: [] for name in members}
    ways = osmium.FileProcessor(extract).with_locations().with_filter(osmium.filter.EntityFilter(osmium.osm.WAY)) \
        .with_filter(osmium.filter.IdFilter(list(of)).enable_for(osmium.osm.WAY))
    for w in ways:
        points = [(n.lon, n.lat) for n in w.nodes]
        for name in of[w.id]:
            segments[name].extend(zip(points, points[1:]))
    return segments


def crossings(segments, latitude):
    """The sorted longitudes where the border crosses `latitude`."""
    found = []
    for (x1, y1), (x2, y2) in segments:
        if (y1 > latitude) != (y2 > latitude):
            found.append(x1 + (latitude - y1) * (x2 - x1) / (y2 - y1))
    return sorted(found)


def inside(row, longitude):
    """Whether `longitude` is inside, by the even-odd rule, on a scan line
    whose crossings are `row`."""
    count = 0
    for x in row:
        if x >= longitude:
            break
        count += 1
    return count % 2 == 1


def cell_mask(segments, extent):
    """Whether each 0.01° cell of the map's box lies wholly inside: rows
    from the south, columns from the west."""
    south, west = extent["south"], extent["west"]
    rows = round((extent["north"] - south) / GRID)
    columns = round((extent["east"] - west) / GRID)
    # Scan lines on every half cell; a sample a hair inside the cell so a
    # border exactly on a grid line counts on one side only.
    nudge = 1e-7
    lines = []
    for k in range(2 * rows + 1):
        latitude = south + k * GRID / 2 + (nudge if k == 0 else -nudge if k == 2 * rows else 0)
        lines.append(crossings(segments, latitude))
    mask = []
    for r in range(rows):
        row = []
        for c in range(columns):
            ok = True
            for k in (2 * r, 2 * r + 1, 2 * r + 2):
                for j in range(3):
                    longitude = west + c * GRID + j * GRID / 2 + (nudge if j == 0 else -nudge if j == 2 else 0)
                    if not inside(lines[k], longitude):
                        ok = False
                        break
                if not ok:
                    break
            row.append(ok)
        mask.append(row)
    return mask


def maximal_boxes(mask):
    """Every box of the mask's cells that no wider or taller one holds,
    as (row0, row1, col0, col1), ends excluded: the histogram method on
    each row."""
    rows, columns = len(mask), len(mask[0]) if mask else 0
    heights = [0] * columns
    found = set()
    for r in range(rows):
        heights = [heights[c] + 1 if mask[r][c] else 0 for c in range(columns)]
        for c0 in range(columns):
            least = rows + 1
            for c1 in range(c0, columns):
                least = min(least, heights[c1])
                if least == 0:
                    break
                found.add((r + 1 - least, r + 1, c0, c1 + 1))
    return found


def chosen_boxes(mask, most=3, stations=()):
    """Up to `most` boxes, greedily: each the one holding the most cells
    the ones before it left, a cell with one of the pack's stations in it
    counting as `STATION_WEIGHT` (the boxes go where the railways are
    before the hills), the first found on a tie."""
    candidates = sorted(maximal_boxes(mask))
    rows, columns = len(mask), len(mask[0]) if mask else 0
    left = [[1] * columns for _ in range(rows)]
    for r, c in stations:
        if 0 <= r < rows and 0 <= c < columns:
            left[r][c] = STATION_WEIGHT
    chosen = []
    for _ in range(most):
        # Sums of the cells not yet held, so a box's gain is four lookups.
        sums = [[0] * (columns + 1) for _ in range(rows + 1)]
        for r in range(rows):
            for c in range(columns):
                sums[r + 1][c + 1] = left[r][c] + sums[r][c + 1] + sums[r + 1][c] - sums[r][c]
        best, gain = None, 0
        for box in candidates:
            r0, r1, c0, c1 = box
            new = sums[r1][c1] - sums[r0][c1] - sums[r1][c0] + sums[r0][c0]
            if new > gain:
                best, gain = box, new
        if best is None:
            break
        chosen.append(best)
        r0, r1, c0, c1 = best
        for r in range(r0, r1):
            for c in range(c0, c1):
                left[r][c] = 0
    return chosen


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


def in_degrees(box, extent):
    r0, r1, c0, c1 = box
    return {"north": round(extent["south"] + r1 * GRID, 2), "south": round(extent["south"] + r0 * GRID, 2),
            "west": round(extent["west"] + c0 * GRID, 2), "east": round(extent["west"] + c1 * GRID, 2)}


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
    borders = Borders(set(names))
    borders.apply_file(extract, filters=[osmium.filter.EntityFilter(osmium.osm.RELATION)])
    missing = sorted(set(names) - set(borders.members))
    if missing:
        sys.exit(f"OpenStreetMap's extract has no border of {missing}")
    segments = border_segments(extract, borders.members)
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
    measured = measure(extract, region["extent"])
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
