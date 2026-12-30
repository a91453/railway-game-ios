#!/usr/bin/env python3
"""A track of `rail_tracks.json` drawn twice, told from the two tracks of a
double line drawn too close together (decision 2417).

    python3 -I tools/real-railways/duplicate_ways.py --report RailwayGameApp/Resources/RealRailways
    python3 -I tools/real-railways/duplicate_ways.py --check  RailwayGameApp/Resources/RealRailways
    python3 -I tools/real-railways/duplicate_ways.py --write  RailwayGameApp/Resources/RealRailways

`--report` lists every two ways of one system that lie within `BESIDE` of
each other for `LONG` or more, or of which one runs from point to point of
the other however short it is (decision 2443), and why each is or is not one
track drawn twice; and every place two tunnels cross less than `CLEARANCE` apart in
height. `--check` fails for a track drawn twice, or a tunnel crossing not in
`CROSSINGS`. `--write` takes the second drawings out of `rail_tracks.json`
and `rail_structures.json`, and puts the trains of `rail_dispatch.json` that
ran on them on the one kept; run again, it changes nothing. Where there is
nothing to take out, it writes nothing. `extract_tracks.py` does the same to
what it writes.

Lying close is no proof: OpenStreetMap draws many of Taiwan's double lines 2
to 3 m apart, and a stacked metro's two tracks on one another. So a way is
only taken out when every one of these holds (`why_kept`):

- all of it, not a stretch, lies within `BESIDE` of the other;
- the two are of one kind (surface, bridge, tunnel), and nowhere further
  apart in height than `LEVEL`;
- it leads nowhere the other does not: each point it shares with a third way
  is a point of the other as well. The two tracks of a double line each join
  the next piece of their own track;
- it is not a passing loop, which leaves the other track and comes back to
  it: joined to it at both ends, it must lie on it (`SAME`) all along;
- the trains do not run one way on it and the other way on the other;
- each train that runs on it can be put on the other, point for point.
"""

import json
import math
import os
import sys
from collections import defaultdict

# `-I` leaves the script's own folder out.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import osm_corrections  # noqa: E402

# Metres.
BESIDE = 2.0
LONG = 200.0
SAME = 0.5
LEVEL = 1.0
CLEARANCE = 5.0
# How far apart the points looked at along a way are: to find a pair, and to
# measure it.
COARSE, FINE = 20.0, 2.0
# Millionths of a degree: the side of a square of the grid the ways are in.
SQUARE = 200
DEGREE_M = 6371000 * math.pi / 180

# The pairs of tunnels known to cross with less than `CLEARANCE` between
# them, a list to shorten and not a list of what is right: which is over
# which, and where that is known from, is in `docs/decisions/2417.md`.
CROSSINGS = {
    # Bannan Line and the TRA, south of Ximen.
    ("194118015", "198199169"),
    ("194118015", "198199170"),
    ("194118038", "198199169"),
    ("194118038", "198199170"),
    # Zhonghe-Xinlu Line and Tamsui-Xinyi Line, south-west of Dongmen.
    ("194618358", "197881267"),
    ("194618359", "197881267"),
    # The two tracks of the Zhonghe-Xinlu Line at Jingan.
    ("197881974", "24836707"),
}


class Way:
    """A way's points in metres east and north, and heights over the ground."""

    def __init__(self, made):
        self.id, self.system, self.kind = made["way"], made["system"], made["kind"]
        self.raw = osm_corrections.unpacked(made["points"])
        self.nodes = [point[:2] for point in self.raw]
        self.points = [metres(x, y) + (h / 10,) for x, y, h in self.raw]
        self.length = sum(math.dist(a[:2], b[:2]) for a, b in zip(self.points, self.points[1:]))

    def samples(self, step):
        """(length it stands for, x, y, height) all along the way."""
        for a, b in zip(self.points, self.points[1:]):
            length = math.dist(a[:2], b[:2])
            count = max(1, math.ceil(length / step))
            for i in range(count):
                f = (i + 0.5) / count
                yield (length / count, *(p + (q - p) * f for p, q in zip(a, b)))

    def nearest(self, x, y):
        """How far the way passes from a place, and its height there."""
        return min(to_segment(x, y, a, b) for a, b in zip(self.points, self.points[1:]))


def metres(longitude, latitude):
    """Millionths of a degree to metres. One scale east for all of Taiwan,
    that of 23.7 N: at most 1.4 % out at either end, 3 cm in `BESIDE`."""
    return longitude / 1e6 * DEGREE_M * math.cos(math.radians(23.7)), latitude / 1e6 * DEGREE_M


def to_segment(x, y, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    squared = dx * dx + dy * dy
    t = max(0.0, min(1.0, ((x - a[0]) * dx + (y - a[1]) * dy) / squared)) if squared else 0.0
    return math.hypot(x - a[0] - t * dx, y - a[1] - t * dy), a[2] + (b[2] - a[2]) * t


def retraced(ways):
    """Every two ways of one system, by their numbers, of which one is drawn
    from point to point of the other all along, however short it is: what is
    left where OpenStreetMap split a way between two readings of it (decision
    2443). Two tracks have points of their own."""
    sides = [{frozenset(side) for side in zip(way.nodes, way.nodes[1:]) if side[0] != side[1]} for way in ways]
    drawn = defaultdict(set)
    for number, way in enumerate(ways):
        for side in sides[number]:
            drawn[way.system, side].add(number)
    found = set()
    for number, way in enumerate(ways):
        if sides[number]:
            for other in set.intersection(*(drawn[way.system, side] for side in sides[number])) - {number}:
                found.add((min(number, other), max(number, other)))
    return found


def close_pairs(ways):
    """Every two ways of one system with `LONG` or more of one, without a
    break, within `BESIDE` of the other, and those `retraced`."""
    side = SQUARE / 1e6 * DEGREE_M
    grid = defaultdict(set)
    for number, way in enumerate(ways):
        for index, (a, b) in enumerate(zip(way.points, way.points[1:])):
            steps = max(1, math.ceil(math.dist(a[:2], b[:2]) / (side / 2)))
            for i in range(steps + 1):
                x, y = (p + (q - p) * i / steps for p, q in zip(a[:2], b[:2]))
                grid[int(x // side), int(y // side)].add((number, index))
    found = set()
    for number, way in enumerate(ways):
        if way.length < LONG:
            continue
        run = defaultdict(float)
        for length, x, y, _ in way.samples(COARSE):
            column, row = int(x // side), int(y // side)
            close = set()
            for c in (column - 1, column, column + 1):
                for r in (row - 1, row, row + 1):
                    for other, index in grid.get((c, r), ()):
                        if other == number or other in close or ways[other].system != way.system:
                            continue
                        points = ways[other].points
                        if to_segment(x, y, points[index], points[index + 1])[0] <= BESIDE:
                            close.add(other)
            for other in list(run):
                if other not in close:
                    del run[other]
            for other in close:
                run[other] += length
                # A little short: `overlap` measures it.
                if run[other] >= LONG - 2 * COARSE:
                    found.add((min(number, other), max(number, other)))
    again = retraced(ways)
    return [(ways[a], ways[b]) for a, b in sorted(found | again)
            if (a, b) in again or max(overlap(ways[a], ways[b])[0], overlap(ways[b], ways[a])[0]) >= LONG]


def overlap(way, other):
    """The longest stretch and all of `way` within `BESIDE` of `other`,
    metres; how far off it is at most; and the most between their heights
    where it is within."""
    longest = run = total = furthest = apart = 0.0
    for length, x, y, height in way.samples(FINE):
        off, level = other.nearest(x, y)
        furthest = max(furthest, off)
        if off <= BESIDE:
            run += length
            total += length
            longest = max(longest, run)
            apart = max(apart, abs(height - level))
        else:
            run = 0.0
    return longest, total, furthest, apart


class Tracks:
    """The ways, where they join, and the dispatched trains' `paths`
    (`rail_dispatch.json`)."""

    def __init__(self, made, paths):
        self.ways = {w["way"]: Way(w) for w in made}
        self.joined = defaultdict(set)
        for way in self.ways.values():
            for node in way.nodes:
                self.joined[node].add(way.id)
        self.runs = defaultdict(list)
        for number, path in enumerate(paths):
            for at in range(0, len(path), 3):
                self.runs[path[at]].append((number, at, path[at + 1], path[at + 2]))

    def headings(self, way, other):
        """Which ways trains run on `way`, +1 as `other` is drawn, -1 against."""
        out = set()
        for _, _, first, last in self.runs[way.id]:
            a, b = (along(other, *way.points[i][:2]) for i in (first, last))
            if a != b:
                out.add(1 if b > a else -1)
        return out

    def moved(self, way, other):
        """Each point of `way` a train's path begins or ends a stretch at, as
        a point of `other`; `None` when one has none, or a stretch would be
        no stretch."""
        to = {}
        for _, _, first, last in self.runs[way.id]:
            for index in (first, last):
                x, y, _ = way.points[index]
                off, at = min((math.dist((x, y), p[:2]), i) for i, p in enumerate(other.points))
                if off > (0 if len(self.joined[way.nodes[index]]) > 1 else BESIDE):
                    return None
                to[index] = at
            if to[first] == to[last]:
                return None
        return to

    def why_kept(self, way, other):
        """Every reason `way` is not `other` drawn again; none when it is."""
        why = []
        _, total, furthest, apart = overlap(way, other)
        if way.kind != other.kind:
            why.append("one is on a bridge or in a tunnel and the other is not")
        if apart > LEVEL:
            why.append(f"one is up to {apart:.1f} m over the other")
        shared = set(other.nodes)
        own = {w for node in way.nodes if node not in shared for w in self.joined[node]} - {way.id}
        if own:
            why.append("it joins tracks the other does not: " + ", ".join(sorted(own)))
        a, b = self.headings(way, other), self.headings(other, other)
        if len(a) == 1 and len(b) == 1 and a != b:
            why.append("trains run one way on it and the other way on the other")
        if furthest > BESIDE:
            why.append(f"only {total:.0f} m of its {way.length:.0f} m are beside the other")
        elif way.nodes[0] in shared and way.nodes[-1] in shared and furthest > SAME:
            why.append(f"it leaves the other track and comes back to it, up to {furthest:.1f} m off: a passing loop")
        if self.moved(way, other) is None:
            why.append("a train on it cannot be put on the other")
        return why


def along(way, x, y):
    """How far along `way` the point of it nearest a place is."""
    best, at, done = math.inf, 0.0, 0.0
    for a, b in zip(way.points, way.points[1:]):
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        t = max(0.0, min(1.0, ((x - a[0]) * dx + (y - a[1]) * dy) / length**2)) if length else 0.0
        off = math.hypot(x - a[0] - t * dx, y - a[1] - t * dy)
        if off < best:
            best, at = off, done + length * t
        done += length
    return at


def pairs_and_reasons(made, paths):
    """Every close pair as (way, other, why `way` is kept, why `other` is),
    the one to go first if both could: the shorter, or the newer number."""
    tracks = Tracks(made, paths)
    out = []
    for a, b in close_pairs(list(tracks.ways.values())):
        a, b = sorted((a, b), key=lambda w: (len(w.id), w.id), reverse=True)
        a, b = sorted((a, b), key=lambda w: round(w.length))
        out.append((a, b, tracks.why_kept(a, b), tracks.why_kept(b, a)))
    return tracks, out


def remove(made, paths):
    """`rail_tracks.json`'s ways without those drawn twice, `paths`
    (`rail_dispatch.json`'s) with the trains on those kept, and which went:
    {way: the one kept}. One at a time, as each changes what joins what."""
    tracks, pairs = pairs_and_reasons(made, paths)
    close = [(a.id, b.id) for a, b, _, _ in pairs]
    gone = {}
    while True:
        found = next(((way, kept) for a, b in close for way, kept in ((a, b), (b, a))
                      if not {a, b} & set(gone) and not tracks.why_kept(tracks.ways[way], tracks.ways[kept])), None)
        if found is None:
            return made, paths, gone
        way, kept = found
        to = tracks.moved(tracks.ways[way], tracks.ways[kept])
        paths = [list(path) for path in paths]
        for number, at, first, last in tracks.runs[way]:
            paths[number][at : at + 3] = [kept, to[first], to[last]]
        made = [w for w in made if w["way"] != way]
        gone[way] = kept
        tracks = Tracks(made, paths)


def crossings(made):
    """Every place two tunnels cross in plan, at no point of both, less than
    `CLEARANCE` apart in height: (the two ways, their heights, where)."""
    side = SQUARE / 1e6 * DEGREE_M
    tunnels = [Way(w) for w in made if w["kind"] == "t"]
    grid = defaultdict(set)
    for number, way in enumerate(tunnels):
        for index, (a, b) in enumerate(zip(way.points, way.points[1:])):
            for c in range(int(min(a[0], b[0]) // side), int(max(a[0], b[0]) // side) + 1):
                for r in range(int(min(a[1], b[1]) // side), int(max(a[1], b[1]) // side) + 1):
                    grid[c, r].add((number, index))
    tried, out = set(), []
    for here in grid.values():
        here = sorted(here)
        for i, one in enumerate(here):
            for two in here[i + 1 :]:
                if one[0] == two[0] or (one, two) in tried:
                    continue
                tried.add((one, two))
                p, q = tunnels[one[0]], tunnels[two[0]]
                a, b, c, d = p.points[one[1]], p.points[one[1] + 1], q.points[two[1]], q.points[two[1] + 1]
                ux, uy, vx, vy = b[0] - a[0], b[1] - a[1], d[0] - c[0], d[1] - c[1]
                across = ux * vy - uy * vx
                if not across:
                    continue
                t = ((c[0] - a[0]) * vy - (c[1] - a[1]) * vx) / across
                s = ((c[0] - a[0]) * uy - (c[1] - a[1]) * ux) / across
                if not (0 <= t <= 1 and 0 <= s <= 1):
                    continue
                heights = a[2] + (b[2] - a[2]) * t, c[2] + (d[2] - c[2]) * s
                e, f = p.raw[one[1]], p.raw[one[1] + 1]
                place = tuple(e[k] + (f[k] - e[k]) * t for k in (1, 0))
                shared = set(p.nodes) & set(q.nodes)
                if any(math.dist(metres(*n), (a[0] + ux * t, a[1] + uy * t)) < 1 for n in shared):
                    continue
                if abs(heights[0] - heights[1]) < CLEARANCE:
                    pair = sorted(((p.id, heights[0]), (q.id, heights[1])))
                    out.append((pair[0][0], pair[1][0], pair[0][1], pair[1][1], place[0] / 1e6, place[1] / 1e6))
    return sorted(out)


def read(folder, name):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def main(what, folder):
    tracks, dispatch = read(folder, "rail_tracks.json"), read(folder, "rail_dispatch.json")
    made, paths = tracks["ways"], dispatch["paths"]
    if what == "--write":
        made, paths, gone = remove(made, paths)
        print(f"{len(gone)} ways drawn twice", *(f"{way} is {kept}" for way, kept in gone.items()), sep="\n")
        if not gone:
            return
        structures = read(folder, "rail_structures.json")
        structures["structures"] = [s for s in structures["structures"] if s["way"] not in gone]
        tracks["ways"], dispatch["paths"] = made, paths
        for name, data in (("rail_tracks.json", tracks), ("rail_dispatch.json", dispatch), ("rail_structures.json", structures)):
            with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
                json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
                f.write("\n")
        return
    _, pairs = pairs_and_reasons(made, paths)
    crossed = crossings(made)
    if what == "--report":
        for a, b, first, second in pairs:
            print(f"{tracks['systems'][a.system]} {a.kind}{b.kind} {overlap(a, b)[0]:.0f} m: {a.id} and {b.id}")
            print(f"    {a.id}: {'; '.join(first) or 'DRAWN TWICE'}")
            print(f"    {b.id}: {'; '.join(second) or 'DRAWN TWICE'}")
        for a, b, low, high, latitude, longitude in crossed:
            print(f"crossing {latitude:.6f},{longitude:.6f}: {a} at {low:.1f} m, {b} at {high:.1f} m")
    wrong = [f"{a.id} and {b.id} are one track drawn twice" for a, b, first, second in pairs if not first or not second]
    wrong += [f"tunnels {a} and {b} cross at one height and are not in CROSSINGS" for a, b in sorted({c[:2] for c in crossed} - CROSSINGS)]
    print(f"{len(pairs)} close pairs, {len(crossed)} tunnel crossings under {CLEARANCE:.0f} m, {len(wrong)} wrong")
    if what == "--check" and wrong:
        sys.exit("\n".join(wrong))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("--report", "--check", "--write"):
        sys.exit(__doc__)
    main(*sys.argv[1:])
