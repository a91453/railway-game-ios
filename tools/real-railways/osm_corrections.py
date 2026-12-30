#!/usr/bin/env python3
"""What OpenStreetMap has corrected since the snapshot `rail_structures.json`
and `rail_tracks.json` were made from (2026-09-07), for `extract_structures.py`
and `extract_tracks.py` to put into what they write (decision 2298).

    python3 -I tools/real-railways/osm_corrections.py RailwayGameApp/Resources/RealRailways
    python3 -I tools/real-railways/osm_corrections.py --check RailwayGameApp/Resources/RealRailways

puts them into the two files as they are; run again, it changes nothing.
`--check` verifies both files already hold every correction, without writing.

The Taichung Metro Green Line at Beitun Main, whose platforms are on the
ground (the metro's own station page: platforms on the first floor, the
concourse over them): the snapshot had the last 576 m as one viaduct, right
into the station. OpenStreetMap now has it on the ground as far as 224 m
south of the station's stop (way 506697304 version 15, 2026-12-19), on an
embankment for 98 m more (way 1594772893) and on the viaduct from there
(way 1221899431 version 4). Read from osmtoday.com's `asia/taiwan.pbf`
downloaded 2026-12-27, sha256 in ``EXTRACT``. ODbL 1.0.

Decision 2398, heights only (every way keeps its points, in number and in
place, so `rail_dispatch.json`'s point numbers still hold):

- The Taipei Circular Line between Zhongyuan, Qiaohe and Zhonghe is one
  viaduct of two decks (``stack``): towards Dapinglin on the fifth floor,
  towards New Taipei Industrial Park on the third. The snapshot has both
  tracks 8 m up, one in the other, but where they cross in plan.
- Five short tunnels dropped 8 % from their mouths (``ease_portals``).
"""

import json
import math
import os
import sys

EXTRACT = "f3304131e458d697c254ac64acb4940c0a461996efe2fefcbb04c0aa4a950504"
GROUND, VIADUCT = "506697304", "1221899431"
# Where the ground ends and where the viaduct begins, on the snapshot's line.
FOOT = (120.709292, 24.186918)
ABUTMENT = (120.709488, 24.186056)


# Tenths of a metre over the ground: the Circular Line's lower deck, as its
# viaduct either side, and how far its upper deck is over it.
DECK, STOREY = 80, 70
# Each deck's ways where one is over the other and where the upper one climbs
# to it, the way its trains run: OpenStreetMap's `layer` has the first 1 and
# the second 2 over all the stretch where they lie on one another.
TO_INDUSTRIAL_PARK = ("665151385", "741259907", "741259908", "492239306", "767908306")
TO_DAPINGLIN = ("492239307", "767908307", "741259909", "198159369", "741259906", "584844917")
# Points of the upper deck's ways: it climbs over the first two (212 m, east
# of Banxin) and comes down over the last two (282 m, towards Jingan), all of
# it where the tracks are still over 2 m apart.
CLIMB = ((121479106, 25010712), (121480939, 25009779))
DESCENT = ((121496941, 25001087), (121498870, 24999262))

# Tunnels whose height over the ground fell 8 % from a mouth, and the
# steepest their system climbs in the open (`source.heights`). The two of
# 23 m at Keelung (533464251, 533464253) are left: decision 2398.
PORTALS = {"118296630": 0.025, "376922441": 0.025, "525611070": 0.025, "533464245": 0.025, "229143353": 0.06}


def cut(points, at):
    """`points` (longitude, latitude, ...) up to `at` and from it on, `at`
    in both, between the two it lies between."""
    for index, (a, b) in enumerate(zip(points, points[1:])):
        if a[1] > at[1] > b[1]:
            return points[: index + 1] + [at], [at] + points[index + 1 :]
    sys.exit(f"{at} is not on the way")


def split(points):
    """The snapshot's way `GROUND`, north to south, as the way on the ground
    and the embankment and what the viaduct begins with; `None` once it is
    corrected."""
    if points[-1][1] >= ABUTMENT[1]:
        return None
    return cut(points, ABUTMENT)


def correct_structures(structures):
    """`rail_structures.json`'s ways without the bridge on the way to the
    station. The viaduct is listed from where it is at its full height on:
    the game holds a line at a listed viaduct's height right from its first
    point, so the 222 m that climb to it are left to the line's own grade."""
    return [s for s in structures if s["way"] != GROUND]


def unpacked(packed):
    points, last = [], (0, 0, 0)
    for i in range(0, len(packed), 3):
        last = tuple(a + b for a, b in zip(last, packed[i : i + 3]))
        points.append(last)
    return points


def packed(points):
    out, last = [], (0, 0, 0)
    for point in points:
        out.extend(a - b for a, b in zip(point, last))
        last = point
    return out


def lengths(points):
    """How far along each of `points` (millionths of a degree) is, metres."""
    along = [0.0]
    for a, b in zip(points, points[1:]):
        east = (b[0] - a[0]) * math.cos(math.radians((a[1] + b[1]) / 2e6))
        along.append(along[-1] + math.hypot(east, b[1] - a[1]) * 0.11132)
    return along


def with_heights(way, heights):
    way["points"] = packed([(x, y, h) for (x, y, _), h in zip(unpacked(way["points"]), heights)])


def stack(by_id):
    """The Circular Line's two decks: the lower at `DECK` throughout, the
    upper `STOREY` over it, climbing and coming down evenly either end."""
    last = None
    for way in TO_INDUSTRIAL_PARK:
        points = unpacked(by_id[way]["points"])
        if last is not None and last != points[0][:2]:
            sys.exit(f"way {way} does not begin where the one before it ends")
        last = points[-1][:2]
        with_heights(by_id[way], [DECK] * len(points))
    # The upper deck's ways as one line, each beginning where the last ends.
    line, starts = [], []
    for way in TO_DAPINGLIN:
        points = unpacked(by_id[way]["points"])
        if line and line[-1][:2] != points[0][:2]:
            sys.exit(f"way {way} does not begin where the one before it ends")
        starts.append(len(line))
        line += points
    along = lengths(line)

    def at(point):
        for place, (x, y, _) in zip(along, line):
            if (x, y) == point:
                return place
        sys.exit(f"{point} is not a point of the Circular Line")

    foot, top = map(at, CLIMB)
    down, end = map(at, DESCENT)
    heights = [DECK + round(STOREY * max(0, min(1, (s - foot) / (top - foot), (end - s) / (end - down)))) for s in along]
    for way, start, stop in zip(TO_DAPINGLIN, starts, starts[1:] + [len(line)]):
        with_heights(by_id[way], heights[start:stop])


def ease_portals(by_id):
    """`PORTALS`' tunnels no steeper from either mouth than their system's
    limit; the mouths and every point already above that stay."""
    for way, grade in PORTALS.items():
        points = unpacked(by_id[way]["points"])
        along, (first, last) = lengths(points), (points[0][2], points[-1][2])
        # Up to a whole tenth, so that a second run finds nothing to raise.
        with_heights(by_id[way], [
            h if i in (0, len(points) - 1) else
            max(h, math.ceil(max(first - grade * 10 * s, last - grade * 10 * (along[-1] - s))))
            for i, (s, (_, _, h)) in enumerate(zip(along, points))
        ])


def correct_tracks(ways):
    """`rail_tracks.json`'s ways, corrected."""
    by_id = {w["way"]: w for w in ways}
    beitun(by_id)
    stack(by_id)
    ease_portals(by_id)
    return ways


def beitun(by_id):
    """On the ground from Beitun Main to `FOOT`, then up evenly to the
    viaduct's height where the snapshot's way ended."""
    points = [(x / 1e6, y / 1e6, h) for x, y, h in unpacked(by_id[GROUND]["points"])]
    if split(points) is None:
        return
    top, foot = points[-1], FOOT[1]
    level, climb = cut([p[:2] for p in points], FOOT)
    north, south = cut([p for p in level] + climb[1:], ABUTMENT)

    def raised(point):
        share = max(0, (foot - point[1]) / (foot - top[1]))
        return round(point[0] * 1e6), round(point[1] * 1e6), round(top[2] * share)

    by_id[GROUND].update(kind="s", points=packed([raised(p) for p in north]))
    viaduct = by_id[VIADUCT]
    viaduct["points"] = packed([raised(p) for p in south[:-1]] + unpacked(viaduct["points"]))


def main(folder):
    for name, key, correct in (("rail_structures.json", "structures", correct_structures), ("rail_tracks.json", "ways", correct_tracks)):
        path = os.path.join(folder, name)
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        data[key] = correct(data[key])
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
            f.write("\n")


def check(folder):
    """Exit non-zero if either file still differs from its corrected form."""
    drift = []
    for name, key, correct in (("rail_structures.json", "structures", correct_structures), ("rail_tracks.json", "ways", correct_tracks)):
        path = os.path.join(folder, name)
        with open(path, encoding="utf-8") as f:
            before = f.read()
        data = json.loads(before)
        data[key] = correct(data[key])
        after = json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n"
        if after != before:
            drift.append(name)
    if drift:
        sys.exit("corrections missing or out of date in: " + ", ".join(drift))


if __name__ == "__main__":
    if len(sys.argv) == 2:
        main(sys.argv[1])
    elif len(sys.argv) == 3 and sys.argv[1] == "--check":
        check(sys.argv[2])
    else:
        sys.exit(__doc__)
