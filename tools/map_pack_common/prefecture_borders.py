"""The prefectures' borders as OpenStreetMap draws them, for every map cut
along them (moved out of `tools/kansai-map/measure_kansai_prefectures.py`,
decision 1839): each one's box inside a map's, the 0.01° cells of the map
it holds, the few boxes that lie wholly in it, and the shapes
`tools/fukuoka-map/split_prefectures.py` cuts a map's tiles by.

The borders are `boundary=administrative`, `admin_level=4` relations. Only
reading them needs pyosmium, and only `pack_shapes` shapely: the rest is
the standard library's.
"""
import math
import sys

import box_geometry
import pack_config

# The grid the cells and the boxes of `chosen_boxes` lie on, in degrees.
GRID = 0.01
STATION_WEIGHT = 1000


def members(extract, names=None):
    """{prefecture: the ids of its border's ways}, of `names` or all of them."""
    import osmium
    found = {}

    class Borders(osmium.SimpleHandler):
        def relation(self, r):
            tags = r.tags
            name = tags.get("name")
            if (tags.get("boundary") == "administrative" and tags.get("admin_level") == "4" and name
                    and (names is None or name in names)):
                found[name] = {m.ref for m in r.members if m.type == "w"}

    Borders().apply_file(extract, filters=[osmium.filter.EntityFilter(osmium.osm.RELATION)])
    missing = sorted(set(names or ()) - set(found))
    if missing:
        sys.exit(f"OpenStreetMap's extract has no border of {missing}")
    return found


def shapes(extract, members, cities, extent):
    """Each prefecture's (south, north, west, east) inside the map's box
    and each city's place."""
    import osmium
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
        kept = [end for a, b in zip(points, points[1:]) for end in (box_geometry.clip_segment(a, b, extent) or ())]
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


def measure(extract, extent, capitals):
    """{prefecture: {"box", "capital"}} of each of `capitals` ({prefecture:
    its capital's name}): the box inside the map's, rounded outward to
    0.01°, and the place of the capital's `place` node."""
    boxes, places = shapes(extract, members(extract, set(capitals)), set(capitals.values()), extent)
    return {name: {"box": rounded(box, extent), "capital": places.get(capitals[name])} for name, box in boxes.items()}


def rounded(box, extent):
    """A (south, north, west, east) box, rounded outward to 0.01° and cut to the map's."""
    south, north, west, east = box
    return {"north": min(extent["north"], math.ceil(north * 100) / 100), "south": max(extent["south"], math.floor(south * 100) / 100),
            "west": max(extent["west"], math.floor(west * 100) / 100), "east": min(extent["east"], math.ceil(east * 100) / 100)}


def border_segments(extract, members):
    """Every segment of each prefecture's border ways, in (lon, lat), not
    clipped: the even-odd rule over them is the prefecture's inside
    whatever order the ways are in."""
    import osmium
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


def prefecture_cells(segments, extent):
    """Which prefecture holds the middle of each 0.01° cell of the map's
    box: rows from the north, columns from the west, `None` where none does
    (the sea). `segments` is `border_segments`'."""
    rows = round((extent["north"] - extent["south"]) / GRID)
    columns = round((extent["east"] - extent["west"]) / GRID)
    cells = []
    for r in range(rows):
        latitude = extent["north"] - (r + 0.5) * GRID
        lines = {name: crossings(own, latitude) for name, own in segments.items()}
        cells.append([next((name for name, line in lines.items() if inside(line, extent["west"] + (c + 0.5) * GRID)), None)
                      for c in range(columns)])
    return cells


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


def in_degrees(box, extent):
    r0, r1, c0, c1 = box
    return {"north": round(extent["south"] + r1 * GRID, 2), "south": round(extent["south"] + r0 * GRID, 2),
            "west": round(extent["west"] + c0 * GRID, 2), "east": round(extent["west"] + c1 * GRID, 2)}


def closed_shape(name, lines, extent):
    """The land inside `lines`, a prefecture's border ways, by the even-odd
    rule over their closed rings. A ring some of whose ways the extract
    does not have is left open (Tokyo's farthest islands are beyond
    Kanto's extract): that is nothing to a map it lies wholly outside, and
    an error on one it reaches."""
    import shapely
    from shapely.geometry import Polygon, box
    from shapely.ops import linemerge
    merged = linemerge(lines)
    shape = Polygon()
    here = box(extent["west"], extent["south"], extent["east"], extent["north"])
    for ring in getattr(merged, "geoms", [merged]):
        if not ring.is_ring:
            if ring.intersects(here):
                sys.exit(f"{name}: its border is not closed on the map (the extract has only some of its ways)")
            continue
        shape = shape.symmetric_difference(shapely.make_valid(Polygon(ring)))
    if shape.is_empty:
        sys.exit(f"{name}: no closed border")
    return shape


def pack_shapes(extract, packs, extent, simplify):
    """The shape of each pack's land, the base's first, in the order
    `split_prefectures.PARTS` lists them: its prefectures' together, each
    simplified by `simplify` degrees as `split_prefectures.borders` does."""
    import osmium
    from shapely.geometry import LineString
    from shapely.ops import unary_union
    groups = [pack_config.prefectures_of(pack) for pack in [packs["base"]] + packs["parts"]]
    of = {}
    for name, refs in members(extract, {name for group in groups for name in group}).items():
        for ref in refs:
            of.setdefault(ref, []).append(name)
    lines = {}
    ways = osmium.FileProcessor(extract).with_locations().with_filter(osmium.filter.EntityFilter(osmium.osm.WAY)) \
        .with_filter(osmium.filter.IdFilter(list(of)).enable_for(osmium.osm.WAY))
    for w in ways:
        line = LineString([(n.lon, n.lat) for n in w.nodes])
        for name in of[w.id]:
            lines.setdefault(name, []).append(line)
    return [unary_union([closed_shape(name, lines.get(name, []), extent).simplify(simplify) for name in group]) for group in groups]
