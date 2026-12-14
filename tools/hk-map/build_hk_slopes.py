#!/usr/bin/env python3
"""Hong Kong's man-made slopes and retaining walls (decision 1459, Phase B5).

    python3 -I tools/hk-map/build_hk_slopes.py --fetch --save-geojson /tmp/hk/slopes/slopes.geojson \\
        --out /tmp/hk/slopes/slopes.dat --json-report /tmp/hk/slopes/report.json
    python3 -I tools/hk-map/build_hk_slopes.py --in-geojson /tmp/hk/slopes/slopes.geojson \\
        --out /tmp/hk/slopes/slopes.dat [--bounds W,S,E,N] [--json-report report.json]

The data: Registered Man-made Slopes (the Catalogue of Slopes), the
Geotechnical Engineering Office of the Civil Engineering and Development
Department, via DATA.GOV.HK and the CSDI Portal (dataset
`cedd_rcd_1636517655915_91216`, layer `Slopes`, polygons on the HK1980
Grid, EPSG:2326, no levels); Terms and Conditions of Use of GEO Data and
DATA.GOV.HK's Terms and Conditions of Use. The terms let the data be
distributed "in their original format", so the game gets only what this
tool works out of it (a simplified face, its class, height and angle),
never a record: no slope number, place, maintenance party or consequence
category is fetched or written.

What is read (field names matched without regard to case):

- `SLOPE_NO`: the class is the code after the slash (`10NE-A/C   36` is
  C): C cut slope, CR cut slope with retaining wall, F fill slope, FR fill
  slope with retaining wall, R retaining wall (`KINDS`); ND and NS (natural
  terrain defence and stabilisation works) and DT (disturbed terrain) are
  counted and left out; any other code stops the tool (a new class: add
  it, do not guess).
- `OVERALL_HT`, `OVERALL_AN`, `SLOPE1_HT`...`SLOPE3_HT`,
  `SLOPE1_ANG`...`SLOPE3_ANG`, `WALL1_HT`...`WALL3_HT`, `WALL1_ANG`...
  `WALL3_ANG`: height (m) and angle (degrees). The height is `OVERALL_HT`,
  else the largest part's; the wall's the largest `WALL*_HT` (an R with
  none: `OVERALL_HT`); the angle `OVERALL_AN`, else the steepest part's.
- `DISTRICT`: only counted in the report.

The rules (`surface`; the data has no surface field, so these are the
game's rules, not the data's): R, and a CR or FR whose wall is
`MIN_WALL_HEIGHT` or more, is a wall; a C or CR at `HARD_ANGLE` or steeper
is hard (shotcrete, chunam); below `GREEN_ANGLE`, and every F or FR, is
green; the rest hard.

Left out: a face under `--min-area` (m², plan), with no height or under
`--min-height`, with fewer than three distinct corners. Holes are not kept
(the face is a simplified patch). Each R also gives a wall line: the long
axis of its smallest enclosing rectangle, with the wall's height, if it is
`--min-wall-length` or longer.

Each face's outer ring is simplified (Douglas-Peucker, `--tolerance` m),
turned counter-clockwise and started from its smallest corner, edges
longer than `MAX_EDGE` split, and the faces and the walls are sorted by
where they are, so the same data in any order writes the same bytes.

Input: `--in-geojson` (GeoJSON or Esri JSON; EPSG:2326 or WGS 84, read as
`build_hk_footbridges.py` reads them; `--in-esri-json`/`--in-shp-json` are
the same option), or `--fetch` from the FeatureServer
(`build_hk_footbridges.fetch_pages`, some 21 pages).

Output (`--out`): `slopes.dat`, little-endian (`write_slopes`, read back
by `read_slopes`):

    header  4s magic 'HKSL', u16 version 1, u16 flags 0,
            i32 x4 min E, min N, max E, max N (decimetres, HK1980 Grid),
            u32 faces, u32 walls, u32 vertices, u32 0          (40 bytes)
    face    u8 class (1 C, 2 CR, 3 F, 4 FR, 5 R), u8 surface (1 green,
            2 hard, 3 wall), u8 angle (degrees, 0 unknown), u8 rings,
            u16 height (dm), u16 wall height (dm, 0 none); each ring:
            u16 corners, i32 E, N of the first (dm), then i16 dE, dN
            from the corner before (dm)
    wall    i32 E, N of one end (dm), i16 dE, dN to the other (dm),
            u16 height (dm), u8 angle, u8 0                   (16 bytes)

`--json-report`: counts by class, surface, district and what was left out
and why, the area, the walls' length, the box, size and SHA-256. Standard
library only.
"""
import argparse
import hashlib
import math
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_hk_footbridges as common  # noqa: E402

DATASET = 'cedd_rcd_1636517655915_91216'
LAYER = f'https://portal.csdi.gov.hk/server/rest/services/common/{DATASET}/FeatureServer/0/query'
MAGIC, VERSION = b'HKSL', 1

KINDS = {'C': 1, 'CR': 2, 'F': 3, 'FR': 4, 'R': 5}
LEFT_OUT_KINDS = {'ND', 'NS', 'DT'}
SURFACES = ('none', 'green', 'hard', 'wall')
GREEN, HARD, WALL = 1, 2, 3
MIN_WALL_HEIGHT = 1.5
HARD_ANGLE = 45
GREEN_ANGLE = 35
MIN_AREA = 20.0
MIN_HEIGHT = 0.0
MIN_WALL_LENGTH = 3.0
TOLERANCE = 1.0
MAX_EDGE = 3000.0       # m, an i16 decimetre step

PARTS = ('SLOPE1', 'SLOPE2', 'SLOPE3')
WALLS = ('WALL1', 'WALL2', 'WALL3')
#: Never LOCATION, MAINT_PART or CTL_CAT (the module's docstring).
FIELDS = ('OBJECTID', 'SLOPE_NO', 'DISTRICT', 'OVERALL_HT', 'OVERALL_AN') + tuple(
    f'{p}_{x}' for p in PARTS + WALLS for x in ('HT', 'ANG')) + tuple(f'{w}_L' for w in WALLS)


def kind_of(slope_no):
    """The class code after the slash of `SLOPE_NO`, or None."""
    if not isinstance(slope_no, str) or '/' not in slope_no:
        return None
    at = slope_no.index('/')
    return slope_no[at + 1:at + 3].strip().upper() or None


def number(properties, key):
    value = properties.get(key.lower())
    if value is None or value == '':
        return None
    try:
        value = float(value)
    except (TypeError, ValueError):
        return None
    return value if math.isfinite(value) else None


def measures(kind, p):
    """(height, wall height, angle) of a record (`number`s or None)."""
    parts = [number(p, f'{x}_HT') for x in PARTS]
    walls = [number(p, f'{x}_HT') for x in WALLS]
    known = [v for v in parts + walls if v is not None and v > 0]
    height = number(p, 'OVERALL_HT')
    if not height or height <= 0:
        height = max(known) if known else None
    wall = max((v for v in walls if v is not None and v > 0), default=None)
    if kind == 'R' and wall is None:
        wall = height
    angle = number(p, 'OVERALL_AN')
    if not angle or angle <= 0:
        angles = [number(p, f'{x}_ANG') for x in PARTS + (WALLS if kind == 'R' else ())]
        angle = max((v for v in angles if v is not None and v > 0), default=None)
    return height, wall, angle


def surface(kind, wall, angle):
    if kind == 'R' or (kind in ('CR', 'FR') and wall is not None and wall >= MIN_WALL_HEIGHT):
        return WALL
    if kind in ('C', 'CR') and angle is not None and angle >= HARD_ANGLE:
        return HARD
    if kind in ('F', 'FR') or (angle is not None and angle < GREEN_ANGLE):
        return GREEN
    return HARD


def polygons_of(geometry):
    if not geometry:
        return []
    kind, coordinates = geometry.get('type'), geometry.get('coordinates') or []
    if kind == 'Polygon':
        return [coordinates]
    if kind == 'MultiPolygon':
        return list(coordinates)
    return []


def normalized(ring):
    """The ring without its closing corner or repeated corners,
    counter-clockwise, from its smallest corner."""
    points = []
    for p in ring:
        q = (p[0], p[1])
        if not points or points[-1] != q:
            points.append(q)
    while len(points) > 1 and points[0] == points[-1]:
        points.pop()
    if len(points) < 3:
        return points
    if common.signed_area(points) < 0:
        points.reverse()
    start = points.index(min(points))
    return points[start:] + points[:start]


def simplified(ring, tolerance):
    """Douglas-Peucker of a closed ring: the two halves either side of the
    corner farthest from the first."""
    if len(ring) <= 4 or tolerance <= 0:
        return list(ring)
    far = max(range(len(ring)), key=lambda i: (math.hypot(ring[i][0] - ring[0][0], ring[i][1] - ring[0][1]), -i))
    first = common.simplify([list(p) + [0.0] for p in ring[:far + 1]], tolerance)
    second = common.simplify([list(p) + [0.0] for p in ring[far:] + ring[:1]], tolerance)
    out = [(p[0], p[1]) for p in first[:-1] + second[:-1]]
    return out if len(out) >= 3 else list(ring)


def densified(ring, longest=MAX_EDGE):
    out = []
    for i, a in enumerate(ring):
        b = ring[(i + 1) % len(ring)]
        out.append(a)
        pieces = math.ceil(math.hypot(b[0] - a[0], b[1] - a[1]) / longest)
        for k in range(1, pieces):
            out.append((a[0] + (b[0] - a[0]) * k / pieces, a[1] + (b[1] - a[1]) * k / pieces))
    return out


def hull(points):
    """Convex hull (monotone chain), counter-clockwise."""
    points = sorted(set(points))
    if len(points) < 3:
        return points

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in points:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(points):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def wall_line(ring):
    """The long axis of the ring's smallest enclosing rectangle (its two
    ends, the smaller first), or None for a ring with no area."""
    corners = hull(ring)
    if len(corners) < 3:
        return None
    best = None
    for i, a in enumerate(corners):
        b = corners[(i + 1) % len(corners)]
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        if length == 0:
            continue
        ux, uy = (b[0] - a[0]) / length, (b[1] - a[1]) / length
        along = [p[0] * ux + p[1] * uy for p in corners]
        across = [-p[0] * uy + p[1] * ux for p in corners]
        lo_u, hi_u, lo_v, hi_v = min(along), max(along), min(across), max(across)
        area = (hi_u - lo_u) * (hi_v - lo_v)
        if best is None or area < best[0] - 1e-9:
            best = (area, ux, uy, lo_u, hi_u, lo_v, hi_v)
    _, ux, uy, lo_u, hi_u, lo_v, hi_v = best
    if hi_v - lo_v > hi_u - lo_u:  # the long side is across
        ux, uy, lo_u, hi_u, lo_v, hi_v = -uy, ux, lo_v, hi_v, -hi_u, -lo_u
    mid_v = (lo_v + hi_v) / 2

    def at(u):
        return (u * ux - mid_v * uy, u * uy + mid_v * ux)
    ends = sorted((at(lo_u), at(hi_u)))
    return ends[0], ends[1]


def read(document, crs='auto', bounds=None, min_area=MIN_AREA, min_height=MIN_HEIGHT,
         min_wall_length=MIN_WALL_LENGTH, tolerance=TOLERANCE):
    """Faces and walls from the slopes' features, and the counts."""
    crs = common.crs_of(document, crs)
    faces, walls = [], []
    stats = {'features': 0, 'byKindIn': {}, 'byDistrict': {}, 'left': {}, 'areaSquareMetres': 0.0,
             'wallMetres': 0.0}

    def count(table, key):
        stats[table][key] = stats[table].get(key, 0) + 1
    unknown = []
    for feature in document.get('features') or []:
        stats['features'] += 1
        p = common.lower_keys(feature.get('properties'))
        kind = kind_of(p.get('slope_no'))
        count('byKindIn', kind or '?')
        if kind in LEFT_OUT_KINDS:
            count('left', 'naturalTerrainOrDisturbed')
            continue
        if kind not in KINDS:
            unknown.append(p.get('slope_no'))
            continue
        rings = []
        for polygon in polygons_of(feature.get('geometry')):
            if polygon:
                rings.append(([tuple(common.to_grid(c, crs)[:2]) for c in polygon[0]],
                              [[tuple(common.to_grid(c, crs)[:2]) for c in hole] for hole in polygon[1:]]))
        outers = [normalized(outer) for outer, _ in rings]
        if not outers or any(len(r) < 3 for r in outers) or not any(common.signed_area(r) > 0 for r in outers):
            count('left', 'degenerate')
            continue
        if bounds and not common.in_bounds([c for r in outers for c in r], bounds):
            count('left', 'outsideBounds')
            continue
        area = sum(abs(common.signed_area(outer)) - sum(abs(common.signed_area(h)) for h in holes)
                   for outer, holes in rings)
        if area < min_area:
            count('left', 'small')
            continue
        height, wall, angle = measures(kind, p)
        if height is None or height < min_height or height <= 0:
            count('left', 'noHeight')
            continue
        kept = [densified(simplified(r, tolerance)) for r in outers if len(r) >= 3 and common.signed_area(r) > 0]
        district = p.get('district')
        count('byDistrict', district.strip() if isinstance(district, str) and district.strip() else '?')
        stats['areaSquareMetres'] += area
        faces.append({'kind': kind, 'surface': surface(kind, wall, angle), 'angle': angle, 'height': height,
                      'wall': wall if wall is not None and kind in ('CR', 'FR', 'R') else None, 'rings': kept})
        if kind == 'R':
            line = wall_line([c for r in outers for c in r])
            if line is None or math.dist(*line) < min_wall_length:
                count('left', 'shortWall')
            else:
                walls.append({'ends': line, 'height': wall, 'angle': angle})
                stats['wallMetres'] += math.dist(*line)
    if unknown:
        raise ValueError('slope classes not known (add them to KINDS or LEFT_OUT_KINDS): '
                         + ', '.join(sorted({repr(u) for u in unknown})))
    faces.sort(key=lambda f: (f['rings'][0][0], KINDS[f['kind']], f['height'], f['rings']))
    walls.sort(key=lambda w: (w['ends'], w['height']))
    stats['byKind'] = {k: sum(1 for f in faces if f['kind'] == k) for k in KINDS}
    stats['bySurface'] = {SURFACES[s]: sum(1 for f in faces if f['surface'] == s) for s in (GREEN, HARD, WALL)}
    if sum(stats['byKind'].values()) != len(faces):
        raise AssertionError('the classes do not add up to the faces')
    return faces, walls, stats


def dm(value):
    return int(round(value * 10))


def u16(value):
    return max(0, min(65535, dm(value))) if value is not None else 0


def write_slopes(faces, walls):
    points = [c for f in faces for r in f['rings'] for c in r]
    box = (dm(min(p[0] for p in points)), dm(min(p[1] for p in points)),
           dm(max(p[0] for p in points)), dm(max(p[1] for p in points))) if points else (0, 0, 0, 0)
    out = bytearray(struct.pack('<4sHH4i4I', MAGIC, VERSION, 0, *box, len(faces), len(walls), len(points), 0))
    for f in faces:
        angle = max(0, min(90, int(round(f['angle'])))) if f['angle'] is not None else 0
        out += struct.pack('<BBBBHH', KINDS[f['kind']], f['surface'], angle, len(f['rings']), u16(f['height']),
                           u16(f['wall']))
        for ring in f['rings']:
            quantized = [(dm(c[0]), dm(c[1])) for c in ring]
            out += struct.pack('<Hii', len(quantized), *quantized[0])
            for a, b in zip(quantized, quantized[1:]):
                out += struct.pack('<hh', b[0] - a[0], b[1] - a[1])
    for w in walls:
        (e0, n0), (e1, n1) = [(dm(c[0]), dm(c[1])) for c in w['ends']]
        angle = max(0, min(90, int(round(w['angle'])))) if w['angle'] is not None else 0
        out += struct.pack('<iihhHBB', e0, n0, e1 - e0, n1 - n0, u16(w['height']), angle, 0)
    return bytes(out)


def read_slopes(data):
    """`write_slopes`'s bytes back, in metres."""
    try:
        return _read_slopes(data)
    except (struct.error, IndexError, UnicodeDecodeError, KeyError) as error:
        raise ValueError(f'truncated or damaged: {error}') from error


def _read_slopes(data):
    magic, version, _, *rest = struct.unpack_from('<4sHH4i4I', data, 0)
    if magic != MAGIC or version != VERSION:
        raise ValueError('not a slopes file of version 1')
    box, (face_count, wall_count, vertex_count, _) = rest[:4], rest[4:]
    names = {v: k for k, v in KINDS.items()}
    at = struct.calcsize('<4sHH4i4I')
    faces, walls = [], []
    for _ in range(face_count):
        kind, surface_code, angle, ring_count, height, wall = struct.unpack_from('<BBBBHH', data, at)
        at += 8
        rings = []
        for _ in range(ring_count):
            count, e, n = struct.unpack_from('<Hii', data, at)
            at += 10
            ring = [(e / 10, n / 10)]
            for _ in range(count - 1):
                de, dn = struct.unpack_from('<hh', data, at)
                at += 4
                e, n = e + de, n + dn
                ring.append((e / 10, n / 10))
            rings.append(ring)
        faces.append({'kind': names[kind], 'surface': surface_code, 'angle': angle or None, 'height': height / 10,
                      'wall': wall / 10 or None, 'rings': rings})
    for _ in range(wall_count):
        e, n, de, dn, height, angle, _ = struct.unpack_from('<iihhHBB', data, at)
        at += 16
        walls.append({'ends': ((e / 10, n / 10), ((e + de) / 10, (n + dn) / 10)), 'height': height / 10,
                      'angle': angle or None})
    if at != len(data):
        raise ValueError(f'{len(data) - at} bytes left over')
    if sum(len(r) for f in faces for r in f['rings']) != vertex_count:
        raise ValueError('vertex count does not match')
    return {'version': version, 'box': [v / 10 for v in box], 'faces': faces, 'walls': walls}


def report(faces, walls, stats, data, crs, bounds):
    return {
        'dataset': DATASET, 'format': {'magic': MAGIC.decode(), 'version': VERSION},
        'inputCrs': 'EPSG:' + crs if crs != 'auto' else 'auto', 'bounds': list(bounds) if bounds else None,
        'box': read_slopes(data)['box'], 'features': stats['features'], 'faces': len(faces), 'walls': len(walls),
        'vertices': sum(len(r) for f in faces for r in f['rings']),
        'byKindIn': dict(sorted(stats['byKindIn'].items())), 'byKind': stats['byKind'],
        'bySurface': stats['bySurface'], 'byDistrict': dict(sorted(stats['byDistrict'].items())),
        'left': dict(sorted(stats['left'].items())), 'areaSquareMetres': round(stats['areaSquareMetres'], 1),
        'wallMetres': round(stats['wallMetres'], 1), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(),
    }


def fetch(bounds=None, opener=None):
    features = common.fetch_pages(LAYER, '1=1', FIELDS, bounds, opener=opener)
    return {'type': 'FeatureCollection', 'crs': {'type': 'name', 'properties': {'name': 'EPSG:2326'}},
            'features': [common.esri_to_geojson(f) for f in features]}


def main(argv=None):
    parser = argparse.ArgumentParser(description='Hong Kong man-made slopes and retaining walls (decision 1459).')
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--in-geojson', '--in-esri-json', '--in-shp-json', dest='in_geojson',
                        help='a GeoJSON or Esri JSON FeatureCollection of the Registered Man-made Slopes')
    source.add_argument('--fetch', action='store_true', help='page the layer from the CSDI Portal FeatureServer')
    parser.add_argument('--save-geojson', help='with --fetch: keep what was fetched as GeoJSON (EPSG:2326)')
    parser.add_argument('--out', required=True, help='the slopes.dat to write')
    parser.add_argument('--json-report', help='the counts, box, size and SHA-256 as JSON')
    parser.add_argument('--bounds', help='W,S,E,N in HK1980 metres or WGS 84 degrees')
    parser.add_argument('--in-crs', choices=('auto', '2326', '4326'), default='auto')
    parser.add_argument('--min-area', type=float, default=MIN_AREA, help='m², smaller faces are left out')
    parser.add_argument('--min-height', type=float, default=MIN_HEIGHT, help='m, lower faces are left out')
    parser.add_argument('--min-wall-length', type=float, default=MIN_WALL_LENGTH, help='m, shorter wall lines are left out')
    parser.add_argument('--tolerance', type=float, default=TOLERANCE, help='m, Douglas-Peucker of the faces')
    args = parser.parse_args(argv)
    try:
        bounds = common.parse_bounds(args.bounds)
    except ValueError as error:
        parser.error(str(error))
    if args.fetch:
        document = fetch(bounds)
        if args.save_geojson:
            common.write_json(args.save_geojson, document)
    else:
        document = common.load_document(args.in_geojson)
    crs = common.crs_of(document, args.in_crs)
    try:
        faces, walls, stats = read(document, crs, bounds, args.min_area, args.min_height, args.min_wall_length,
                                   args.tolerance)
    except ValueError as error:
        sys.exit(str(error))
    data = write_slopes(faces, walls)
    with open(args.out, 'wb') as f:
        f.write(data)
    summary = report(faces, walls, stats, data, crs, bounds)
    if args.json_report:
        common.write_json(args.json_report, summary)
    print(f"{args.out}: {summary['faces']} faces ({summary['bySurface']}), {summary['walls']} wall lines, "
          f"{summary['areaSquareMetres']} m², {len(data)} bytes")
    return summary


if __name__ == '__main__':
    main()
