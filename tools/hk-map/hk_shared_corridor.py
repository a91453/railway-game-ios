#!/usr/bin/env python3
"""Decision 2406: the Airport Express drawn beside the Tung Chung Line where
the two run on one pair of tracks.

    python3 -I tools/hk-map/hk_shared_corridor.py \\
        RailwayGameApp/Resources/MapPacks/hongkong

From west of Tsing Yi, over the Lantau Link and past Sunny Bay to Siu Ho Wan
the two lines share one pair of tracks, and OpenStreetMap's route relations of
one direction name the same track for both. `build_hk_mtr.py` simplifies each
line from stop to stop, and the two do not stop at the same stations, so the
one track came out as two drawings up to a metre apart that cross each other
again and again.

Here the Airport Express is held at least `OFFSET` metres to the right of the
Tung Chung Line's drawing along that stretch: where the other track of the
pair is (3.4 to 5.0 m to the right in OpenStreetMap, 14 m in the tunnels), and
where the Airport Express's own track is once the two have parted. Nothing
else moves: the Tung Chung Line, every station, and the Airport Express before
and after the stretch, with the places it really passes over or under the
Tung Chung Line.

`build_hk_mtr.py` calls `separate` as it builds. Run by itself, this does the
same to the files of a pack already built, without the OpenStreetMap extract;
a pack already done is left as it is. Standard library only.
"""
import json
import math
import os
import sys

LINE, HOST = "AEL", "TCL"
# The line's last station before the two come onto one track.
AFTER = "青衣"
# How far to the right of the host's drawing the line is held, metres.
OFFSET = 4.0
# Nearer than this for this long the two are on one track, metres: where one
# passes under the other they are near for some 60.
TOGETHER, RUN = 1.5, 150
# Over how far the line comes out to `OFFSET`, metres.
RAMP = 300.0

# What `pack.json` says of it, beside the OpenStreetMap geometry.
SOURCE = "the Airport Express beside the Tung Chung Line on their one pair of tracks (hk_shared_corridor.py)"

KY = 111320.0
KX = KY * math.cos(math.radians(22.3))


def flat(point):
    """Metres east and north of a (lon, lat) point."""
    return point[0] * KX, point[1] * KY


def degrees(point):
    return [round(point[0] / KX, 6), round(point[1] / KY, 6)]


class Path:
    """A line on the plane, by how far along it a place is."""

    def __init__(self, points):
        self.points = points
        self.along = [0.0]
        for a, b in zip(points, points[1:]):
            self.along.append(self.along[-1] + math.dist(a, b))

    def nearest(self, p):
        """(how far off, how far along, how far to the right) of the nearest place to `p`."""
        best = None
        for i, (a, b) in enumerate(zip(self.points, self.points[1:])):
            dx, dy = b[0] - a[0], b[1] - a[1]
            length = math.hypot(dx, dy)
            if not length:
                continue
            t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / length ** 2))
            off = math.dist(p, (a[0] + t * dx, a[1] + t * dy))
            if best is None or off < best[0]:
                side = (p[0] - a[0]) * dy - (p[1] - a[1]) * dx
                best = off, self.along[i] + t * length, math.copysign(off, side)
        return best

    def beside(self, along, right):
        """The place `right` metres to the right of the one `along` it; at a corner, on both sides' parallels."""
        i = min(max(sum(d <= along for d in self.along) - 1, 0), len(self.points) - 2)
        a, b = self.points[i], self.points[i + 1]
        length = self.along[i + 1] - self.along[i]
        t = (along - self.along[i]) / length
        at = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
        normal = (b[1] - a[1]) / length, -(b[0] - a[0]) / length
        if i > 0 and along - self.along[i] < 1e-6:
            z = self.points[i - 1]
            before = math.dist(z, a)
            other = (a[1] - z[1]) / before, -(a[0] - z[0]) / before
            both = normal[0] + other[0], normal[1] + other[1]
            scale = 2 / (both[0] ** 2 + both[1] ** 2)
            normal = both[0] * scale, both[1] * scale
        return at[0] + normal[0] * right, at[1] + normal[1] * right


def thinned(points, tolerance=0.05):
    """`points` without those within `tolerance` metres of the line between those kept."""
    if len(points) < 3:
        return points
    line = Path([points[0], points[-1]])
    worst = max(range(1, len(points) - 1), key=lambda i: line.nearest(points[i])[0])
    if line.nearest(points[worst])[0] <= tolerance:
        return [points[0], points[-1]]
    return thinned(points[:worst + 1], tolerance)[:-1] + thinned(points[worst:], tolerance)


def corridor(line, host, start):
    """How far along `host` the two come onto one track past `start` metres
    along `line`, and where the line stands `OFFSET` off it for good; `None`
    when they are never on one track."""
    first = end = came = None
    for step in range(int(start), int(line.along[-1]), 5):
        i = sum(d <= step for d in line.along) - 1
        t = (step - line.along[i]) / (line.along[i + 1] - line.along[i])
        a, b = line.points[i], line.points[i + 1]
        off, along, right = host.nearest((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
        if off < TOGETHER:
            came = along if came is None else came
            if along - came >= RUN:
                first, end = came if first is None else first, None
            continue
        came = None
        if first is not None and end is None and right >= OFFSET:
            end = along
        if first is not None and off > 200:
            break
    return None if first is None or end is None else (first, end)


def held(points, host, stretch):
    """The part of `points` (metres) within `stretch` of `host`, held to its side."""
    first, end = stretch
    line = Path(points)
    places = [host.nearest(p) for p in points]
    inside = [i for i, (off, along, _) in enumerate(places) if first <= along <= end and off < 50]
    if not inside:
        return points
    low, high = inside[0], inside[-1]
    # From where the stretch begins, or these points do, to where either ends.
    begin = first if low > 0 else places[low][1]
    finish = end if high < len(points) - 1 else places[high][1]
    along = {begin, finish} | {s for s in host.along if begin < s < finish}
    along |= {begin + step for step in range(20, int(min(RAMP, finish - begin)), 20)}
    along |= {places[i][1] for i in inside if all(abs(places[i][1] - s) > 2 for s in along)}
    moved = []
    for s in sorted(along):
        t = min(max((s - first) / RAMP, 0.0), 1.0)
        off, _, right = line.nearest(host.beside(s, 0.0))
        # `right` is the host's side of the line; the line's of the host is the other.
        moved.append(host.beside(s, max(-right, OFFSET * t * t * (3 - 2 * t))) if t else host.beside(s, -right))
    return points[:low] + thinned(moved) + points[high + 1:]


def separate(lines):
    """Hold `LINE` beside `HOST` in `lines` (`build_hk_mtr.line_of`'s), in
    place: its shape, its bridges and tunnels, and how far along it the
    stations past the stretch are. Whether anything moved."""
    by_id = {line["id"]: line for line in lines}
    line, host = by_id[LINE], Path([flat(p) for p in by_id[HOST]["shape"]])
    points = [flat(p) for p in line["shape"]]
    before = Path(points)
    station = next(s for s in line["stations"] if s["name"] == AFTER)
    start = before.nearest(flat((station["lon"], station["lat"])))[1]
    stretch = corridor(before, host, start)
    if stretch is None:
        return False
    # The line leaves the station on the host's left and comes onto its
    # track from there; a line already held is never on it past the ramp.
    if stretch[1] - stretch[0] < 2 * RAMP:
        return False
    after = Path(held(points, host, stretch))
    longer = (after.along[-1] - before.along[-1]) / 1000
    line["shape"] = [degrees(p) for p in after.points]
    for s in line["stations"]:
        if before.nearest(flat((s["lon"], s["lat"])))[1] > start + 1:
            s["d"] = round(s["d"] + longer, 4)
    for structure in line["structures"]:
        run = [flat(p) for p in structure["points"]]
        if before.nearest(run[0])[1] > start:
            structure["points"] = [degrees(p) for p in held(run, host, stretch)]
    return True


def read(folder, name):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def write(folder, name, value):
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        json.dump(value, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def own_structures(structures, path):
    """The structures of the first line in `rail_structures.json`: they are
    written line by line, each line's in its order."""
    count, last = 0, -1.0
    for structure in structures:
        off, along, _ = path.nearest(flat(structure["points"][0]))
        if off > 3 or along < last - 5:
            break
        count, last = count + 1, along
    return structures[:count]


def main(folder):
    book, tracks = read(folder, "hkmtr.json"), read(folder, "track_lines.geojson")
    built, pack = read(folder, "rail_structures.json"), read(folder, "pack.json")
    if book["lines"][0]["id"] != LINE:
        sys.exit(f"{LINE} is not the first line: its bridges and tunnels cannot be told")
    lines = [{"id": line["id"], "stations": line["stations"], "shape": [[x, y] for y, x in line["shape"]], "structures": []}
             for line in book["lines"]]
    lines[0]["structures"] = own_structures(built["structures"], Path([flat(p) for p in lines[0]["shape"]]))
    if not separate(lines):
        print("already side by side: nothing written")
        return
    book["lines"][0]["shape"] = [[y, x] for x, y in lines[0]["shape"]]
    for feature in tracks["features"]:
        if feature["properties"]["id"] == LINE:
            feature["geometry"]["coordinates"] = lines[0]["shape"]
    changed = {"hkmtr.json": book, "track_lines.geojson": tracks, "rail_structures.json": built}
    for name, value in changed.items():
        write(folder, name, value)
        pack["files"][name]["sources"][SOURCE] = "this project"
        pack["files"][name]["bytes"] = os.path.getsize(os.path.join(folder, name))
    pack["bytes"] = sum(f["bytes"] for f in pack["files"].values())
    write(folder, "pack.json", pack)
    print(f"{LINE}: {len(lines[0]['shape'])} points, {lines[0]['stations'][-1]['d']} km, "
          f"{len(lines[0]['structures'])} structures")


if __name__ == "__main__":
    main(*sys.argv[1:])
