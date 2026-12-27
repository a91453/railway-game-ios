#!/usr/bin/env python3
"""What OpenStreetMap has corrected since the snapshot `rail_structures.json`
and `rail_tracks.json` were made from (2026-09-07), for `extract_structures.py`
and `extract_tracks.py` to put into what they write (decision 2298).

    python3 -I tools/real-railways/osm_corrections.py RailwayGameApp/Resources/RealRailways

puts them into the two files as they are; run again, it changes nothing.

The Taichung Metro Green Line at Beitun Main, whose platforms are on the
ground (the metro's own station page: platforms on the first floor, the
concourse over them): the snapshot had the last 576 m as one viaduct, right
into the station. OpenStreetMap now has it on the ground as far as 224 m
south of the station's stop (way 506697304 version 15, 2026-12-19), on an
embankment for 98 m more (way 1594772893) and on the viaduct from there
(way 1221899431 version 4). Read from osmtoday.com's `asia/taiwan.pbf`
downloaded 2026-12-27, sha256 in ``EXTRACT``. ODbL 1.0.
"""

import json
import os
import sys

EXTRACT = "f3304131e458d697c254ac64acb4940c0a461996efe2fefcbb04c0aa4a950504"
GROUND, VIADUCT = "506697304", "1221899431"
# Where the ground ends and where the viaduct begins, on the snapshot's line.
FOOT = (120.709292, 24.186918)
ABUTMENT = (120.709488, 24.186056)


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


def correct_tracks(ways):
    """`rail_tracks.json`'s ways: on the ground from the station to `FOOT`,
    then up evenly to the viaduct's height where the snapshot's way ended."""
    by_id = {w["way"]: w for w in ways}
    points = [(x / 1e6, y / 1e6, h) for x, y, h in unpacked(by_id[GROUND]["points"])]
    if split(points) is None:
        return ways
    top, foot = points[-1], FOOT[1]
    level, climb = cut([p[:2] for p in points], FOOT)
    north, south = cut([p for p in level] + climb[1:], ABUTMENT)

    def raised(point):
        share = max(0, (foot - point[1]) / (foot - top[1]))
        return round(point[0] * 1e6), round(point[1] * 1e6), round(top[2] * share)

    by_id[GROUND].update(kind="s", points=packed([raised(p) for p in north]))
    viaduct = by_id[VIADUCT]
    viaduct["points"] = packed([raised(p) for p in south[:-1]] + unpacked(viaduct["points"]))
    return ways


def main(folder):
    for name, key, correct in (("rail_structures.json", "structures", correct_structures), ("rail_tracks.json", "ways", correct_tracks)):
        path = os.path.join(folder, name)
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        data[key] = correct(data[key])
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
            f.write("\n")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
