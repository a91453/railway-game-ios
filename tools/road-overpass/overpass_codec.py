#!/usr/bin/env python3
"""The tables of elevated roads' reference points, made and checked offline.

Decision 2346. `Map3DRoadOverpassControlPoints` (Swift and Kotlin) reads one
table a region: base64 of squares of 0.01 degree, each its row (2 bytes,
little-endian), column and count from the region's south-west corner, then 3
bytes a point: the height (5 bits, metres) and how far east and north in the
square (9 bits each, 1/50,000 degree). This writes and reads the same bytes,
and picks which of a road model's samples go into them.

Only Python's standard library is used, and nothing is fetched:
    python3 -I tools/road-overpass/overpass_codec.py --verify-taiwan \\
        Sources/GamePresentation/Map3DRoadOverpassControlPoints.swift
    python3 -I -m unittest discover -s tools/road-overpass -v
"""

import argparse
import base64
import bisect
import collections
import hashlib
import math
import pathlib
import re
import sys

# A square is 0.01 degree, and 500 steps of 1/50,000 degree across.
STEPS = 500
UNITS_PER_DEGREE = 100 * STEPS
# Swift and Kotlin look a table up in squares 0...400 and 0...255.
LAST_ROW, LAST_COLUMN = 400, 255
EDGE_ROWS, EDGE_COLUMNS = (0, LAST_ROW), (0, LAST_COLUMN)
CELL_LIMIT = 255
MAX_RISE = 31

MIN_RISE_M, MAX_RISE_M = 5.0, 27.0
STATION_RADIUS_M = 8_000.0
GRID_M = 44.0
RUN_POINTS, RUN_LENGTH_M = 3, 150.0
# Two samples of one bridge further apart than this are two stretches of it.
RUN_GAP_M = 100.0

EARTH_RADIUS_M = 6_371_008.8
METRES_PER_DEGREE = EARTH_RADIUS_M * math.pi / 180

Point = collections.namedtuple("Point", "lat lon rise")
# One sample of a road model: `bridge` names the bridge it is on, and the
# samples of one bridge come in their order along it.
Sample = collections.namedtuple("Sample", "bridge lat lon rise_m is_ramp is_footbridge", defaults=(False, False))
Filtered = collections.namedtuple("Filtered", "points dropped capped")


class Region(collections.namedtuple("Region", "name lat lon rows columns")):
    """A table's south-west corner, hundredths of a degree, and its size."""

    __slots__ = ()

    def holds(self, row, column):
        return 0 <= row < self.rows and 0 <= column < self.columns


REGION_BOUNDS = {region.name: region for region in (
    Region("taiwan", 2180, 11990, 360, 220),
    Region("kansai", 3330, 13410, 250, 240),
    Region("kyushu-west", 3090, 12940, 360, 170),
    Region("kyushu-east-yamaguchi", 3090, 13110, 360, 140),
    Region("hongkong", 2210, 11380, 60, 70),
    Region("rovaniemi", 6630, 2540, 40, 80),
)}


# Regions

def overlapping_regions(regions=None):
    """The pairs of regions that share a square; empty when all are apart."""
    regions = list(REGION_BOUNDS.values() if regions is None else regions)
    return [(a.name, b.name) for index, a in enumerate(regions) for b in regions[index + 1:]
            if a.lat < b.lat + b.rows and b.lat < a.lat + a.rows
            and a.lon < b.lon + b.columns and b.lon < a.lon + a.columns]


def _units(degrees):
    """Degrees as whole steps of 1/50,000, the nearest one."""
    if not math.isfinite(degrees):
        raise ValueError(f"not a coordinate: {degrees}")
    return math.floor(degrees * UNITS_PER_DEGREE + 0.5)


def _square(lat, lon, region):
    """The row and column of a place, and its steps north and east in them."""
    row, north = divmod(_units(lat) - region.lat * STEPS, STEPS)
    column, east = divmod(_units(lon) - region.lon * STEPS, STEPS)
    return row, column, north, east


def regions_near(lat, lon, radius_m=0.0):
    """The names of the regions a box of `radius_m` round a place touches."""
    north = radius_m / METRES_PER_DEGREE
    east = north / math.cos(math.radians(lat))
    found = []
    for region in REGION_BOUNDS.values():
        top, right, _, _ = _square(lat + north, lon + east, region)
        bottom, left, _, _ = _square(lat - north, lon - east, region)
        if top >= 0 and bottom < region.rows and right >= 0 and left < region.columns:
            found.append(region.name)
    return found


def region_holding(lat, lon, radius_m=0.0):
    """The region the whole box round a place lies in, or None."""
    north = radius_m / METRES_PER_DEGREE
    east = north / math.cos(math.radians(lat))
    for region in REGION_BOUNDS.values():
        if (region.holds(*_square(lat + north, lon + east, region)[:2])
                and region.holds(*_square(lat - north, lon - east, region)[:2])):
            return region.name
    return None


# The bytes

def quantise(lat, lon, rise_m, region):
    """`(row, column, packed)` of a point, to the nearest step and metre."""
    row, column, north, east = _square(lat, lon, region)
    if not region.holds(row, column):
        raise ValueError(f"{lat}, {lon} lies outside {region.name}")
    if not math.isfinite(rise_m):
        raise ValueError(f"not a height: {rise_m}")
    rise = math.floor(rise_m + 0.5)
    if not 0 <= rise <= MAX_RISE:
        raise ValueError(f"{rise_m} m does not fit in 5 bits")
    return row, column, rise | east << 5 | north << 14


def check_edge_squares(squares, region):
    """Raise when a square at the edge of the lookup, `(row, column)`, is taken.

    A lookup that clamps its range to the table's (Swift before decision 2346)
    finds these squares from anywhere beyond them.
    """
    taken = sorted(square for square in set(squares) if square[0] in EDGE_ROWS or square[1] in EDGE_COLUMNS)
    if taken:
        raise ValueError(f"{region.name}: edge squares must be empty, taken: {taken}")


def encode_cells(points, region, allow_edge_squares=False):
    """The table of `points` (lat, lon, rise): squares south to north and west
    to east, and so the points in each, whatever order they come in.

    `allow_edge_squares` is for test tables only.
    """
    cells = collections.defaultdict(list)
    for lat, lon, rise in points:
        row, column, packed = quantise(lat, lon, rise, region)
        cells[row, column].append(packed)
    if not allow_edge_squares:
        check_edge_squares(cells, region)
    raw = bytearray()
    for (row, column), packed in sorted(cells.items()):
        if len(packed) > CELL_LIMIT:
            raise ValueError(f"{region.name}: square {row}, {column} has {len(packed)} points, at most {CELL_LIMIT} fit")
        raw += row.to_bytes(2, "little") + bytes((column, len(packed)))
        for value in sorted(packed):
            raw += value.to_bytes(3, "little")
    return bytes(raw)


def decode_bytes(raw, region):
    """The points of a table, in its order, the very doubles Swift and Kotlin
    read. Unlike them it raises on a table that is not whole."""
    points, seen, at = [], set(), 0
    while at < len(raw):
        if at + 4 > len(raw):
            raise ValueError(f"{region.name}: cut short in a square's head at byte {at}")
        row, column, count = raw[at] | raw[at + 1] << 8, raw[at + 2], raw[at + 3]
        at += 4
        if at + count * 3 > len(raw):
            raise ValueError(f"{region.name}: cut short in square {row}, {column}")
        if not region.holds(row, column):
            raise ValueError(f"{region.name}: square {row}, {column} lies outside")
        if (row, column) in seen:
            raise ValueError(f"{region.name}: square {row}, {column} comes twice")
        seen.add((row, column))
        for start in range(at, at + count * 3, 3):
            packed = int.from_bytes(raw[start:start + 3], "little")
            north, east = packed >> 14, packed >> 5 & 511
            if north >= STEPS or east >= STEPS:
                raise ValueError(f"{region.name}: a point beyond its square {row}, {column}")
            points.append(Point(((region.lat + row) * 1_000 + north * 2) / 100_000,
                                ((region.lon + column) * 1_000 + east * 2) / 100_000,
                                float(packed & 31)))
        at += count * 3
    return points


def format_swift_base64(raw, line_width=128):
    """The base64 of a table in lines, as a Swift or Kotlin literal takes it."""
    if line_width < 1:
        raise ValueError(f"no lines of {line_width}")
    text = base64.b64encode(raw).decode("ascii")
    return "\n".join(text[at:at + line_width] for at in range(0, len(text), line_width))


# Which samples go in

def distance_m(a, b):
    """Metres between two places, each with a `lat` and a `lon`."""
    lat_a, lat_b = math.radians(a.lat), math.radians(b.lat)
    h = (math.sin((lat_b - lat_a) / 2) ** 2
         + math.cos(lat_a) * math.cos(lat_b) * math.sin(math.radians(b.lon - a.lon) / 2) ** 2)
    return 2 * EARTH_RADIUS_M * math.asin(min(1.0, math.sqrt(h)))


def continuous_runs(samples):
    """The samples of one bridge, in their order, that lie on a stretch of at
    least 3 places and 150 m: a stray sample must not lift a level road."""
    kept, run, length = [], [], 0.0

    def close():
        if len({(s.lat, s.lon) for s in run}) >= RUN_POINTS and length >= RUN_LENGTH_M:
            kept.extend(run)

    for sample in samples:
        step = distance_m(run[-1], sample) if run else 0.0
        if step > RUN_GAP_M:
            close()
            run, step, length = [], 0.0, 0.0
        run.append(sample)
        length += step
    close()
    return kept


def grid_square(lat, lon):
    """The square of 44 m by 44 m on the ground a place lies in. Its columns
    are as wide in metres at 66 degrees north as at 22."""
    row = math.floor(lat * METRES_PER_DEGREE / GRID_M)
    middle = math.radians((row + 0.5) * GRID_M / METRES_PER_DEGREE)
    return row, math.floor(lon * METRES_PER_DEGREE * math.cos(middle) / GRID_M)


def _highest(points):
    """Highest first, then south to north and west to east."""
    return sorted(points, key=lambda p: (-p.rise, p.lat, p.lon))


def filter_overpass_points(samples, stations, region):
    """The points of `region` out of a road model's `samples`.

    `stations` are `(lat, lon)`. The steps, in order: no ramps or footbridges;
    5 to 27 m up; on a stretch of 3 points and 150 m of one bridge; within 8 km
    of a station; in the region; the highest of each 44 m square; the highest
    255 of each 0.01 degree square. A bridge is measured whole, before the
    station's reach and the squares thin it out.

    Returns the points, how many each step dropped, and the squares of 0.01
    degree that were too full, each with how many it lost. Raises when a point
    lands in an edge square.
    """
    dropped = collections.Counter()
    bridges = collections.defaultdict(list)
    for sample in samples:
        if sample.is_ramp or sample.is_footbridge:
            dropped["ramp or footbridge"] += 1
        elif not MIN_RISE_M <= sample.rise_m <= MAX_RISE_M:
            dropped["height"] += 1
        else:
            bridges[sample.bridge].append(sample)

    places = sorted(Point(lat, lon, 0.0) for lat, lon in stations)
    latitudes = [place.lat for place in places]
    reach = STATION_RADIUS_M / METRES_PER_DEGREE * (1 + 1e-9)

    def near_station(sample):
        first = bisect.bisect_left(latitudes, sample.lat - reach)
        last = bisect.bisect_right(latitudes, sample.lat + reach)
        return any(distance_m(sample, place) <= STATION_RADIUS_M for place in places[first:last])

    squares = collections.defaultdict(list)
    for bridge in bridges.values():
        kept = continuous_runs(bridge)
        dropped["isolated"] += len(bridge) - len(kept)
        for sample in kept:
            if not near_station(sample):
                dropped["far from stations"] += 1
            elif not region.holds(*_square(sample.lat, sample.lon, region)[:2]):
                dropped["outside the region"] += 1
            else:
                squares[grid_square(sample.lat, sample.lon)].append(Point(sample.lat, sample.lon, sample.rise_m))

    cells = collections.defaultdict(dict)
    for square in squares.values():
        dropped["same 44 m square"] += len(square) - 1
        point = _highest(square)[0]
        row, column, packed = quantise(*point, region)
        # Two squares' points either side of their border may round to one place.
        cell, place = cells[row, column], packed >> 5
        if place in cell:
            dropped["same 44 m square"] += 1
            point = _highest([cell[place], point])[0]
        cell[place] = point
    check_edge_squares(cells, region)

    points, capped = [], {}
    for square, cell in sorted(cells.items()):
        ranked = _highest(cell.values())
        if len(ranked) > CELL_LIMIT:
            capped[square] = len(ranked) - CELL_LIMIT
            dropped["full 0.01 degree square"] += capped[square]
        points.extend(sorted(ranked[:CELL_LIMIT]))
    return Filtered(points, +dropped, capped)


# Taiwan's table

TAIWAN_BYTES, TAIWAN_CELLS, TAIWAN_POINTS, TAIWAN_BASE64 = 40_833, 915, 12_391, 54_444
# Its bytes as decision 2256 made them: another table of the same size is not it.
TAIWAN_SHA256 = "f15b5629116a7aff4ce92b4e979af117c0389d4c55f3addae211d261a7018f5d"


def read_swift_table(source, name):
    """The lines of the base64 literal `name` in a Swift source."""
    found = re.findall(rf'static let {re.escape(name)} = """\n(.*?)\n\s*"""', source, re.S)
    if len(found) != 1:
        raise ValueError(f"{len(found)} tables named {name}, expected one")
    return [line.strip() for line in found[0].splitlines()]


def verify_taiwan(source):
    """Take Taiwan's table apart into degrees and metres and put it together
    again. Returns what was counted; raises unless every byte is the same."""
    region = REGION_BOUNDS["taiwan"]
    lines = read_swift_table(source, "taiwan")
    text = "".join(lines)
    raw = base64.b64decode(text, validate=True)
    points = decode_bytes(raw, region)
    again = encode_cells(points, region)
    if again != raw:
        at = next((i for i, (a, b) in enumerate(zip(raw, again)) if a != b), min(len(raw), len(again)))
        raise ValueError(f"encoded again it differs from byte {at} on ({len(raw)} and {len(again)} bytes)")
    if format_swift_base64(again, len(lines[0])).split("\n") != lines:
        raise ValueError("the same bytes, but not the same lines of base64")
    counts = {"bytes": len(raw), "cells": len({quantise(*point, region)[:2] for point in points}),
              "points": len(points), "base64": len(text)}
    expected = {"bytes": TAIWAN_BYTES, "cells": TAIWAN_CELLS, "points": TAIWAN_POINTS, "base64": TAIWAN_BASE64}
    if counts != expected:
        raise ValueError(f"counted {counts}, expected {expected}")
    if hashlib.sha256(raw).hexdigest() != TAIWAN_SHA256:
        raise ValueError("a whole table, but not decision 2256's")
    return counts


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--verify-taiwan", metavar="SWIFT", type=pathlib.Path, required=True,
                        help="decode and encode the Taiwan table of this Swift file and compare every byte")
    path = parser.parse_args(argv).verify_taiwan
    try:
        counts = verify_taiwan(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        print(f"FAILED: {error}", file=sys.stderr)
        return 1
    print(f"OK: {counts['bytes']:,} bytes, {counts['cells']:,} squares, {counts['points']:,} points, "
          f"{counts['base64']:,} base64 characters, every byte the same")
    return 0


if __name__ == "__main__":
    sys.exit(main())
