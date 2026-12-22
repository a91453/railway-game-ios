#!/usr/bin/env python3
"""Where the depot kit's sheds stand over a real depot's stabling tracks
(decision 1820), as the Swift table the game places them from
(`Sources/GamePresentation/RealDepotKitPlacements.swift`).

    # 1. The depots' land and tracks, from a whole OpenStreetMap extract.
    python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --site daliao=... --out traces/
    # 2. A depot with no `landuse=railway` ring: the ring of another way
    #    (its boundary wall), added to its JSON. Needs pyosmium.
    python3 -I tools/rail-depots/depot_kit_sites.py --add-ring taiwan.pbf traces/kaohsiungSouth.json 90424340
    # 3. Try every depot, say what fits and why the rest does not, and
    #    write the table.
    python3 -I tools/rail-depots/depot_kit_sites.py traces/daliao.json traces/beitun.json \\
        traces/kaohsiungSouth.json --swift Sources/GamePresentation/RealDepotKitPlacements.swift

Real coordinates are kept: a shed is moved to the tracks, never a track to
a shed. The tracks are the game's own table (`RealLineDepotTraces.swift`,
© OpenStreetMap contributors, ODbL 1.0), so what is tried is what the game
lays. The rules:

- Berths whose last 40 m run within 2.5 degrees of each other are one
  bundle. Side by side in it, four tracks are tried for the four-track shed
  and then two for the two-track one, from one side to the other.
- Every metre of the shed's length, each track stands within 0.40 m of its
  slot (5.2 m apart): 1 cm less than the game allows, for its rounding.
- Every other track the game lays keeps `--apart` metres (1.84) from the
  shed's outside, sampled every metre.
- The shed ends 1 m short of the nearest far end of its tracks, so it
  stands over where the trains do and every track runs its whole length;
  where the tracks stray there, it slides back up to 35 m, a metre at a
  time, to the first place it fits.
- Its four corners stand inside the depot's ring, and it overlaps no other.
- A berth the game lays in a tunnel is left alone.

A real track the game does not lay (its table leaves out those nearer
their neighbours than two trains may stand) does not stop a shed; the
report names each one nearer than `--apart`, and `--every-track` makes
them count.
"""
import argparse
import json
import math
import os
import re
import sys

METRES_A_DEGREE = 111_320.0
#: The kit's sheds: tracks, length and width over all (metres), as
#: `depot_kit_check.py` measures them.
SHEDS = {
    "fourTrack": {"tracks": 4, "length": 60.7, "width": 26.4},
    "twoTrack": {"tracks": 2, "length": 48.6, "width": 14.36},
}
SLOT = 5.2
#: The kit's nearest part to a slot's middle (2.25 m) less half the widest
#: car (1.69 m) and 0.15 m, 0.41 m (`Map3DRealDepotKit.stray`), less 1 cm:
#: the game rounds the tracks' and the shed's places, and tries them again.
STRAY = 0.40
APART = 1.84
PARALLEL = 2.5
TAIL = 40.0
#: How far the shed ends short of its tracks' far ends.
SHORT = 1.0
#: How much further back it may slide, a metre at a time, to where its
#: tracks lie nearer their slots (real ones are not quite parallel): a
#: train of three cars or more still stands in it.
BACK = 35
STEP = 1.0

#: The depots the game places the kit at: the name their trace has, and
#: how the game knows them.
DEPOTS = {
    "daliao": {"line": "krtc:KO", "chinese": "大寮機廠"},
    "beitun": {"line": "tmrt:TG", "chinese": "北屯機廠"},
    "kaohsiungSouth": {"line": "krtc:KR", "chinese": "高雄捷運南機廠"},
}


# --- The game's table ---------------------------------------------------

def read_trace(source, name):
    """The trace `name` of the Swift source text `source`: its berths as
    `{"way", "points", "levels"}`, points as (latitude, longitude)."""
    start = source.find(f"static let {name} = RealLineDepotTrace(")
    if start < 0:
        raise SystemExit(f"no trace named {name}")
    body = source[start:source.index("\n    )\n", start)]
    nodes = [(float(a), float(b), level) for a, b, level in re.findall(r"Node\((-?[\d.]+), (-?[\d.]+), \.(\w+)\)", body)]
    berths = []
    for way, indices in re.findall(r"Berth\(way: (\d+), nodes: \[([^\]]*)\]\)", body):
        picked = [nodes[int(i)] for i in indices.split(",")]
        berths.append({"way": int(way), "points": [p[:2] for p in picked], "levels": [p[2] for p in picked]})
    return berths


# --- Plane geometry -----------------------------------------------------

class Plane:
    """Metres east and north of a middle."""

    def __init__(self, middle):
        self.middle = middle
        self.east = METRES_A_DEGREE * math.cos(math.radians(middle[0]))

    def flat(self, point):
        return ((point[1] - self.middle[1]) * self.east, (point[0] - self.middle[0]) * METRES_A_DEGREE)

    def geo(self, point):
        return (self.middle[0] + point[1] / METRES_A_DEGREE, self.middle[1] + point[0] / self.east)


def axes(bearing):
    """The unit vectors along `bearing` (degrees clockwise from north) and
    to its right."""
    a = math.radians(bearing)
    return (math.sin(a), math.cos(a)), (math.cos(a), -math.sin(a))


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def turn(a, b):
    """Degrees between two bearings, 0 to 180."""
    return abs((a - b + 180) % 360 - 180)


def tail_bearing(points, need=TAIL):
    """The bearing of the last `need` metres of the flat line `points`,
    towards its far end."""
    end, left = points[-1], need
    for a, b in zip(reversed(points[:-1]), reversed(points[1:])):
        d = math.dist(a, b)
        if d >= left and d > 0:
            t = left / d
            start = (b[0] + (a[0] - b[0]) * t, b[1] + (a[1] - b[1]) * t)
            return math.degrees(math.atan2(end[0] - start[0], end[1] - start[1])) % 360
        left -= d
    start = points[0]
    return math.degrees(math.atan2(end[0] - start[0], end[1] - start[1])) % 360


def samples(points, step=STEP):
    """A point every `step` metres or nearer along the flat line."""
    out = [points[0]]
    for a, b in zip(points, points[1:]):
        count = max(1, math.ceil(math.dist(a, b) / step))
        out += [(a[0] + (b[0] - a[0]) * i / count, a[1] + (b[1] - a[1]) * i / count) for i in range(1, count + 1)]
    return out


class Shed:
    """A shed stood somewhere: its middle (flat), its bearing and kind."""

    def __init__(self, kind, middle, bearing):
        self.kind, self.middle, self.bearing = kind, middle, bearing
        self.half = (SHEDS[kind]["length"] / 2, SHEDS[kind]["width"] / 2)
        self.along, self.right = axes(bearing)

    def local(self, point):
        d = (point[0] - self.middle[0], point[1] - self.middle[1])
        return dot(d, self.along), dot(d, self.right)

    def away(self, point):
        """Metres from the shed's outside to `point`, 0 inside."""
        x, y = self.local(point)
        return math.hypot(max(0, abs(x) - self.half[0]), max(0, abs(y) - self.half[1]))

    @property
    def corners(self):
        return [(self.middle[0] + self.along[0] * x + self.right[0] * y, self.middle[1] + self.along[1] * x + self.right[1] * y)
                for x, y in ((self.half[0], -self.half[1]), (self.half[0], self.half[1]), (-self.half[0], self.half[1]), (-self.half[0], -self.half[1]))]

    @property
    def slots(self):
        count = SHEDS[self.kind]["tracks"]
        return [(i - (count - 1) / 2) * SLOT for i in range(count)]


def across_at(shed, points):
    """How far right of the shed's middle the flat line runs at every
    metre of the shed's length; `None` where it does not reach there."""
    count = math.ceil(2 * shed.half[0] / STEP)
    step = 2 * shed.half[0] / count
    out = [None] * (count + 1)
    x0, y0 = shed.local(points[0])
    for point in points[1:]:
        x1, y1 = shed.local(point)
        if x0 != x1:
            first = max(0, math.ceil((min(x0, x1) + shed.half[0]) / step - 1e-9))
            last = min(count, math.floor((max(x0, x1) + shed.half[0]) / step + 1e-9))
            for i in range(first, last + 1):
                out[i] = y0 + (y1 - y0) * (i * step - shed.half[0] - x0) / (x1 - x0)
        x0, y0 = x1, y1
    return out


def inside(point, ring):
    held = False
    for a, b in zip(ring, ring[1:] + ring[:1]):
        if (a[1] > point[1]) != (b[1] > point[1]) and point[0] < (b[0] - a[0]) * (point[1] - a[1]) / (b[1] - a[1]) + a[0]:
            held = not held
    return held


def overlap(one, two):
    """Whether two sheds' rectangles meet (separating axes)."""
    for axis in (one.along, one.right, two.along, two.right):
        a, b = [dot(p, axis) for p in one.corners], [dot(p, axis) for p in two.corners]
        if max(a) <= min(b) or max(b) <= min(a):
            return False
    return True


# --- Trying a shed ------------------------------------------------------

def bundles(berths):
    """The berths (with `flat`, `bearing`) by the way their tails run."""
    groups = []
    for berth in berths:
        for group in groups:
            if turn(group[0]["bearing"], berth["bearing"]) < PARALLEL:
                group.append(berth)
                break
        else:
            groups.append([berth])
    for group in groups:
        right = axes(group[0]["bearing"])[1]
        group.sort(key=lambda berth: dot(berth["flat"][-1], right))
    return groups


def stand(kind, group, back=0.0):
    """The shed `kind` over the tracks `group`, its end `back` metres
    further short of the nearest far end than ``SHORT``, turned and moved
    across so that its tracks stray least from their slots."""
    first = group[0]["bearing"]
    mean = first + sum((b["bearing"] - first + 180) % 360 - 180 for b in group) / len(group)

    def at(bearing):
        """The shed at `bearing`, and the furthest a track strays."""
        along, right = axes(bearing)
        x = min(dot(berth["flat"][-1], along) for berth in group) - SHORT - back - SHEDS[kind]["length"] / 2
        y = sum(dot(berth["flat"][-1], right) for berth in group) / len(group)
        shed = Shed(kind, (along[0] * x + right[0] * y, along[1] * x + right[1] * y), bearing % 360)
        off = [v - slot for berth, slot in zip(group, shed.slots) for v in across_at(shed, berth["flat"]) if v is not None]
        if not off:
            return shed, math.inf
        y += (min(off) + max(off)) / 2
        return Shed(kind, (along[0] * x + right[0] * y, along[1] * x + right[1] * y), bearing % 360), (max(off) - min(off)) / 2

    # The furthest stray has one lowest point over the bearing.
    low, high = mean - 0.9, mean + 0.9
    for _ in range(12):
        third = (high - low) / 3
        if at(low + third)[1] <= at(high - third)[1]:
            high -= third
        else:
            low += third
    # As the table writes it.
    return at(round((low + high) / 2, 2))[0]


def strays(shed, group):
    """The furthest any of the tracks strays from its slot."""
    return max((abs(y - slot) for berth, slot in zip(group, shed.slots) for y in across_at(shed, berth["flat"]) if y is not None), default=math.inf)


def nearest(shed, track):
    """Metres from the shed's outside to the flat line of `track`, sampled
    every metre (once: the samples are kept); only its pieces within 50 m
    are read, `inf` where it has none."""
    if "samples" not in track:
        track["samples"] = samples(track["flat"])
        track["blocks"] = [track["samples"][i:i + 50] for i in range(0, len(track["samples"]), 50)]
    # No two points of a block are further apart than its 50 steps.
    return min((shed.away(p) for block in track["blocks"] if shed.away(block[0]) < 50 + 50 * STEP for p in block), default=math.inf)


def faults(shed, group, others, ring, standing, apart=APART):
    """Why `shed` does not stand over `group`: the empty list when it does."""
    found = []
    for berth, slot in zip(group, shed.slots):
        line = across_at(shed, berth["flat"])
        if any(y is None for y in line):
            found.append(f"way {berth['way']} does not run the shed's length")
            continue
        stray = max(abs(y - slot) for y in line)
        if stray > STRAY + 1e-6:
            found.append(f"way {berth['way']} strays {stray:.2f} m from its slot")
        if turn(shed.bearing, berth["bearing"]) > 1:
            found.append(f"way {berth['way']} runs {turn(shed.bearing, berth['bearing']):.1f} degrees off")
    ways = {berth["way"] for berth in group}
    for other in others:
        if other["way"] in ways:
            continue
        near = nearest(shed, other)
        if near < apart:
            found.append(f"way {other['way']} is {near:.2f} m from its wall")
    if ring and not all(inside(corner, ring) for corner in shed.corners):
        found.append("a corner stands outside the depot's land")
    if any(overlap(shed, other) for other in standing):
        found.append("it overlaps another shed")
    return found


def place(berths, ring, apart=APART, extra=()):
    """The sheds that stand over `berths`, as (shed, tracks), and a line
    for each that was tried and does not."""
    standing, notes = [], []
    open_air = [berth for berth in berths if berth["levels"][-1] != "tunnel"]
    for berth in berths:
        if berth not in open_air:
            notes.append(f"way {berth['way']}: in a tunnel")
    taken = set()
    for group in bundles(open_air):
        for kind, size in SHEDS.items():
            at = 0
            while at + size["tracks"] <= len(group):
                tracks = group[at:at + size["tracks"]]
                if any(track["way"] in taken for track in tracks):
                    at += 1
                    continue
                why = []
                for back in range(BACK + 1):
                    shed = stand(kind, tracks, back)
                    if back and strays(shed, tracks) > STRAY:
                        continue
                    found = faults(shed, tracks, [*berths, *extra], ring, [s for s, _ in standing], apart)
                    why = why or found
                    if not found:
                        why = []
                        break
                if why:
                    notes.append(f"{kind} over {', '.join(str(t['way']) for t in tracks)}: {'; '.join(why)}")
                    at += 1
                    continue
                standing.append((shed, tracks))
                taken.update(track["way"] for track in tracks)
                at += size["tracks"]
    return standing, notes


def site(data, berths, apart=APART, every_track=False):
    """A depot's sheds from its extract JSON `data` and the game's
    `berths`: the plane, the ring used, the sheds, the notes, and for each
    shed the real tracks the game does not lay nearer than `apart`."""
    middle = [sum(b["points"][-1][i] for b in berths) / len(berths) for i in (0, 1)]
    plane = Plane(middle)
    for berth in berths:
        berth["flat"] = [plane.flat(p) for p in berth["points"]]
        berth["bearing"] = tail_bearing(berth["flat"])
    lands = [(land, [plane.flat(p) for p in land["outline"]]) for land in data["land"]]
    land, ring = max(lands, key=lambda pair: sum(inside(b["flat"][-1], pair[1]) for b in berths), default=(None, None))
    if ring is None:
        raise SystemExit("no ring round this depot: give one with --add-ring")
    unlaid = [{"way": t["way"], "flat": [plane.flat(p) for p in t["points"]]} for t in data["tracks"]
              if t["kind"] != "main" and t["level"] != "elevated"]
    laid = [p for berth in berths for p in samples(berth["flat"])]
    unlaid = [t for t in unlaid if stands_apart(t["flat"], laid)]
    standing, notes = place(berths, ring, apart, unlaid if every_track else ())
    near = [[(t["way"], nearest(shed, t)) for t in unlaid] for shed, _ in standing]
    return plane, land, standing, notes, [[(w, d) for w, d in row if d < apart] for row in near]


def stands_apart(points, laid, within=1.0):
    """Whether most of the real track `points` is further than `within`
    metres from every track the game lays (`laid`, sampled)."""
    cells = {}
    for p in laid:
        cells.setdefault((math.floor(p[0] / 2), math.floor(p[1] / 2)), []).append(p)
    found = samples(points)
    alone = 0
    for p in found:
        x, y = math.floor(p[0] / 2), math.floor(p[1] / 2)
        near = (q for i in (-1, 0, 1) for j in (-1, 0, 1) for q in cells.get((x + i, y + j), ()))
        alone += all(math.dist(p, q) > within for q in near)
    return alone * 2 > len(found)


# --- Writing ------------------------------------------------------------

HEAD = """\
// Generated by tools/rail-depots/depot_kit_sites.py; do not edit by hand.
// © OpenStreetMap contributors, ODbL 1.0.

/// Decision 1820: where the depot kit's sheds stand over the real depots'
/// stabling tracks, worked out off line from the tracks the game lays
/// (``RealLineDepotTrace``) and each depot's ring in OpenStreetMap.
struct RealDepotKitSite: Sendable {
    /// One shed: over which of the depot's berths, its middle, the way it
    /// lies (degrees clockwise from north, towards the tracks' far ends)
    /// and how far every other track the game lays keeps from its outside.
    struct Placement: Sendable {
        let shed: Map3DRealDepotKit.Shed
        let latitude: Double
        let longitude: Double
        let bearing: Double
        /// The berths' OpenStreetMap ways, from its left to its right.
        let ways: [Int64]
        let clearance: Double
    }

    let line: String
    let chinese: String
    let trace: RealLineDepotTrace
    /// The way of the depot's ring, and its corners (latitude, longitude).
    let landWay: Int64
    let land: [(latitude: Double, longitude: Double)]
    let placements: [Placement]
}

extension RealDepotKitSite {
"""


def swift(results):
    out = [HEAD, f"    static let all: [RealDepotKitSite] = [{', '.join(name for name, *_ in results)}]\n"]
    for name, source, plane, land, standing, apart in results:
        who = DEPOTS[name]
        out.append(f"\n    /// {source['file']} ({source['bytes']} bytes, sha256 {source['sha256']}).\n")
        out.append(f"    static let {name} = RealDepotKitSite(\n")
        out.append(f"        line: \"{who['line']}\", chinese: \"{who['chinese']}\", trace: .{name}, landWay: {land['way']},\n        land: [\n")
        outline = land["outline"][:-1] if land["outline"][0] == land["outline"][-1] else land["outline"]
        for start in range(0, len(outline), 4):
            out.append("            " + " ".join(f"({a:.7f}, {b:.7f})," for a, b in outline[start:start + 4]) + "\n")
        out.append("        ],\n        placements: [\n")
        for shed, tracks in standing:
            latitude, longitude = plane.geo(shed.middle)
            out.append(f"            Placement(shed: .{shed.kind}, latitude: {latitude:.7f}, longitude: {longitude:.7f}, bearing: {shed.bearing:.2f},\n"
                       f"                      ways: [{', '.join(str(t['way']) for t in tracks)}], clearance: {apart}),\n")
        out.append("        ]\n    )\n")
    out.append("}\n")
    return "".join(out)


def add_ring(pbf, path, way):
    """Adds the way `way` of the extract `pbf` to the JSON's `land`: a ring,
    or a boundary wall left open at its gate, closed straight across."""
    import osmium

    found = []
    for way_found in osmium.FileProcessor(pbf, osmium.osm.NODE | osmium.osm.WAY).with_locations().with_filter(osmium.filter.IdFilter([way]).enable_for(osmium.osm.WAY)):
        if way_found.is_way() and way_found.id == way:
            found = [[node.lat, node.lon] for node in way_found.nodes]
    if len(found) < 4:
        raise SystemExit(f"way {way} is not in {pbf}, or is no ring")
    gap = math.dist(*(Plane(found[0]).flat(end) for end in (found[0], found[-1])))
    if gap:
        found.append(found[0])
    with open(path, encoding="utf-8") as file:
        data = json.load(file)
    data["land"] = [land for land in data["land"] if land["way"] != way] + [{"way": way, "name": None, "outline": found}]
    with open(path, "w", encoding="utf-8") as file:
        json.dump(data, file, ensure_ascii=False, sort_keys=True)
    print(f"{path}: ring {way}, {len(found)} points" + (f", a gap of {gap:.0f} m closed straight" if gap else ""))


def main():
    root = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("sites", nargs="*", help="extract_real_depot_tracks.py's JSON files, named by their trace")
    parser.add_argument("--traces", default=os.path.join(root, "Sources/GamePresentation/RealLineDepotTraces.swift"))
    parser.add_argument("--apart", type=float, default=APART)
    parser.add_argument("--every-track", action="store_true", help="real tracks the game does not lay stop a shed too")
    parser.add_argument("--swift", metavar="OUT")
    parser.add_argument("--add-ring", nargs=3, metavar=("PBF", "JSON", "WAY"))
    options = parser.parse_args()
    if options.add_ring:
        return add_ring(options.add_ring[0], options.add_ring[1], int(options.add_ring[2]))
    if not options.sites:
        parser.error("give a site's JSON")
    with open(options.traces, encoding="utf-8") as file:
        source = file.read()
    results = []
    for path in options.sites:
        name = os.path.splitext(os.path.basename(path))[0]
        with open(path, encoding="utf-8") as file:
            data = json.load(file)
        plane, land, standing, notes, near = site(data, read_trace(source, name), options.apart, options.every_track)
        print(f"{name}: ring {land['way']}, {len(standing)} shed(s)")
        for (shed, tracks), row in zip(standing, near):
            latitude, longitude = plane.geo(shed.middle)
            print(f"  {shed.kind} at {latitude:.6f}, {longitude:.6f} bearing {shed.bearing:.2f} over {', '.join(str(t['way']) for t in tracks)}")
            for way, metres in row:
                print(f"    real way {way}, not laid by the game, is {metres:.2f} m from its wall")
        for note in notes:
            print(f"  no {note}")
        if standing and name in DEPOTS:
            results.append((name, data["source"], plane, land, standing, options.apart))
    if options.swift:
        with open(options.swift, "w", encoding="utf-8") as file:
            file.write(swift(results))
        print(f"wrote {options.swift}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
