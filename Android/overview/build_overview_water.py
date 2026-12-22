#!/usr/bin/env python3
"""Decision 1842: the water the network overview draws its land against.

    pip install shapely
    python3 Android/overview/build_overview_water.py

Reads the base maps already in this repository (the iOS app's
`Resources/BaseMap/taiwan.pmtiles` and each map pack's `basemap.pmtiles`,
© OpenMapTiles © OpenStreetMap contributors, ODbL) and writes
`Android/app/src/main/assets/overview/water.txt`: for each map the box it is
known in and the sea, lakes and wide rivers inside it, simplified. What is in
the box and not in a ring is land (even-odd fill).

The file, integers of a ten-thousandth of a degree (about 11 m):

    region <name> <west> <south> <east> <north>
    ring <lon> <lat> <dlon> <dlat> ...     each point from the one before it
"""
import glob
import gzip
import math
import os
import sys

from shapely.geometry import Polygon, box
from shapely.ops import unary_union
from shapely.validation import make_valid

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'basemap'))
import sea_box  # noqa: E402
import slim_tiles as slim  # noqa: E402

RESOURCES = os.path.join(ROOT, 'RailwayGameApp', 'Resources')
TARGET = os.path.join(ROOT, 'Android', 'app', 'src', 'main', 'assets', 'overview', 'water.txt')

# name, archives, box (west, south, east, north; a map pack's own `extent`,
# outside which its tiles call land sea), tile zoom, simplification
# in degrees, smallest island and smallest lake kept in square kilometres.
REGIONS = (
    ('taiwan', ['BaseMap/taiwan.pmtiles'], (118.0, 21.6, 122.4, 26.6), 9, 0.0008, 0.3, 0.8),
    ('hongkong', ['MapPacks/hongkong/basemap.pmtiles'], (113.8333, 22.15, 114.4417, 22.5584), 10, 0.0003, 0.03, 0.1),
    ('kansai', ['MapPacks/kansai*/basemap.pmtiles'], (135.0, 34.15, 136.46, 35.8), 9, 0.0010, 0.4, 0.6),
    ('kyushu', ['MapPacks/fukuoka*/basemap.pmtiles'], (129.34, 30.98, 132.25, 34.7), 8, 0.0016, 1.0, 1.5),
    ('rovaniemi', ['MapPacks/rovaniemi/basemap.pmtiles'], (25.2, 66.3, 27.6, 66.8), 10, 0.0006, 0.1, 0.4),
)
CLASSES = {b'ocean', b'lake', b'river', b'reservoir', b'bay'}


def lon_lat(z, x, y, extent, px, py):
    n = 1 << z
    u, v = (x + px / extent) / n, (y + py / extent) / n
    return u * 360 - 180, math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * v))))


def signed(ring):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1])) / 2


def water_of(z, x, y, data, square):
    """The tile's water, cut to the tile's own square so neighbours meet once."""
    out = []
    for layer in slim.decode_tile(data):
        if layer['name'] != 'water':
            continue
        for _, tags, kind, geometry in layer['features']:
            name = dict(tags).get('class', b'')[2:]
            if kind != 3 or name not in CLASSES:
                continue
            shape, holes = None, []
            pieces = []
            for ring in sea_box.rings_of(geometry):
                if len(ring) < 3:
                    continue
                # A vector tile's outer rings have a positive area with y down.
                if signed(ring) > 0:
                    if shape:
                        pieces.append((shape, holes))
                    shape, holes = ring, []
                else:
                    holes.append(ring)
            if shape:
                pieces.append((shape, holes))
            for outer, inner in pieces:
                polygon = make_valid(Polygon(outer, inner)).intersection(square)
                if not polygon.is_empty:
                    out.append(polygon)
    return out


def polygons(shape):
    if shape.geom_type == 'Polygon':
        return [shape]
    return [p for part in getattr(shape, 'geoms', ()) for p in polygons(part)]


def region(patterns, bounds, z):
    west, south, east, north = bounds
    tiles = {}
    for pattern in patterns:
        for path in sorted(glob.glob(os.path.join(RESOURCES, pattern))):
            for tid, blob in slim.read_archive(path)[0].items():
                tz, x, y = slim.zxy(tid)
                if tz == z:
                    tiles.setdefault((x, y), blob)
    shapes, squares = [], []
    for (x, y), blob in sorted(tiles.items()):
        w, n = lon_lat(z, x, y, 1, 0, 0)
        e, s = lon_lat(z, x, y, 1, 1, 1)
        if e < west or w > east or n < south or s > north:
            continue
        data = gzip.decompress(blob) if blob[:2] == b'\x1f\x8b' else blob
        extents = [layer['extent'] for layer in slim.decode_tile(data) if layer['name'] == 'water']
        extent = extents[0] if extents else 4096
        squares.append(box(w, s, e, n))
        for shape in water_of(z, x, y, data, box(0, 0, extent, extent)):
            for p in polygons(shape):
                turn = lambda ring: [lon_lat(z, x, y, extent, px, py) for px, py in ring.coords]  # noqa: E731
                shapes.append(make_valid(Polygon(turn(p.exterior), [turn(r) for r in p.interiors])))
    # A hair wider so that tiles' shared edges join, then back.
    joined = unary_union([s.buffer(1e-6) for s in shapes]).buffer(-1e-6) if shapes else Polygon()
    known = unary_union([s.buffer(1e-6) for s in squares])
    return joined.intersection(box(*bounds)), known


def main():
    lines = [
        '# Decision 1842. Water of the launch maps for the network overview; made by',
        '# Android/overview/build_overview_water.py. (c) OpenMapTiles (c) OpenStreetMap contributors, ODbL.',
    ]
    for name, patterns, bounds, z, tolerance, island, lake in REGIONS:
        water, known = region(patterns, bounds, z)
        square = 111.32 ** 2 * math.cos(math.radians((bounds[1] + bounds[3]) / 2))
        missing = box(*bounds).difference(known).area / box(*bounds).area
        lines.append('region %s %d %d %d %d' % ((name,) + tuple(round(v * 1e4) for v in bounds)))
        points = rings = 0
        for p in sorted(polygons(water.simplify(tolerance)), key=lambda p: -p.area):
            if p.area * square < lake:
                continue
            for ring in [p.exterior] + [r for r in p.interiors if Polygon(r).area * square >= island]:
                at, out = (0, 0), []
                for lon, lat in list(ring.coords)[:-1]:
                    here = (round(lon * 1e4), round(lat * 1e4))
                    if out and here == at:
                        continue
                    out += [here[0] - at[0], here[1] - at[1]]
                    at = here
                if len(out) >= 6:
                    lines.append('ring ' + ' '.join(map(str, out)))
                    points += len(out) // 2
                    rings += 1
        print(f'{name}: {rings} rings, {points} points, {missing:.1%} of its box without tiles')
    with open(TARGET, 'w', encoding='ascii', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    print(os.path.getsize(TARGET), 'bytes')


if __name__ == '__main__':
    main()
