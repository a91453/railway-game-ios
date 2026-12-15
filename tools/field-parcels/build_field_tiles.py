#!/usr/bin/env python3
"""Fields of The World, second edition: Taiwan's field parcels as compact
z16 tiles the 3D map can read (decision 1496,
TAIWAN-FTW-FIELD-PARCEL-TILES-SPEC), gzipped, in a PMTiles v3 archive.

    pip install duckdb numpy     # extract and build only; not the tests
    python3 tools/field-parcels/build_field_tiles.py \\
        extract SOURCE fields.parquet [--box W,S,E,N] [--id-column C] [--score-column C]
    python3 tools/field-parcels/build_field_tiles.py \\
        build fields.parquet OUT [--tolerance 3.3]
    python3 tools/field-parcels/build_field_tiles.py --emit-swift-fixture

SOURCE is FTW's GeoParquet (a path, a glob or a URL DuckDB reads). `extract`
keeps the parcels whose box meets `--box` (default Taiwan and Penghu, the
footprint tool's first box) with each one's id, score (0–100), centroid and
outline as WKB. `build` also reads a GeoJSON FeatureCollection (`.geojson`,
`.json`) or one Feature a line (`.ndjson`) without DuckDB, each feature's
`id` and `score` from its properties. It writes
OUT/taiwan_fields.pmtiles and OUT/report.json. The same input gives
byte-identical files: parcels in a fixed order, gzip at level 9 without a
time stamp (`build_footprint_tiles.py`'s rules).

Only `extract` and a parquet `build` import DuckDB, and `build` imports
`basemap/build_basemap.py` for its PMTiles writer (which needs NumPy, as
the footprint tool's `build` does), each only when it runs, so the unit
tests (`test_field_tiles.py`) and `--emit-swift-fixture` need nothing
outside the standard library.

A tile (before gzip), every number an unsigned LEB128 varint, signed ones
zigzagged (`fields/1`):

    version (1), parcels (at most MAX_PARCELS)
    each parcel, by centroid (`build_footprint_tiles.sort_key`):
        header: colorSeed << 8 | confidenceBand << 4 | cropHint
            colorSeed: 0–15, the first byte of SHA-256 of the parcel's id
                (low four bits), so neighbouring fields differ
            confidenceBand: 0–3, FTW's score 0–100 in quarters (100 is 3)
            cropHint: 0–15; 0 rice paddy or field (the only one written
                now; tea, orchards and terraces later)
        points: 3–64, the outline only, not closed
        each point: zigzag x and y step from the last point written in the
            tile (the first from 0, 0)

x and y are the tile's own units, EXTENT (4096) a side (0.14 m in
Taiwan), east and south of its north-west corner, each within
MIN_COORD…MAX_COORD (-2048…6144): a parcel belongs to the tile its
centroid is in, so a large one reaches up to half a tile past an edge;
one reaching farther is left out (`outOfRange` in the report). Outlines
run counter-clockwise seen from above and start at their northmost point
(the westmost of equals); holes are dropped (a farmhouse in a field is
drawn by the footprint tiles).

What is kept: an outline of at least MIN_AREA (400 m²) before
simplifying; Douglas–Peucker at `--tolerance` metres (TOLERANCE, 3.3 m;
2.0–6.0 allowed), raised by a quarter at a time until at most MAX_POINTS
(64) points are left; repeated and straight-through points dropped; an
outline that rounds to no area is left out.

Fields of The World, second edition (CC BY 4.0). Contains modified
Copernicus Sentinel data (2025), Taylor Geospatial mosaics. DuckDB is MIT.
The geometry, varint and PMTiles helpers are
`overture-footprint-tiles/build_footprint_tiles.py`'s and
`basemap/build_basemap.py`'s.
"""
import argparse
import gzip
import hashlib
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'overture-footprint-tiles'))
sys.path.insert(0, os.path.join(HERE, '..', 'basemap'))

from build_footprint_tiles import (  # noqa: E402  (standard library only)
    ZOOM, area, douglas_peucker, metre_of, polygons, snap, sort_key, tile_of, varint, zigzag)

FORMAT = 'fields/1'
VERSION = 1
EXTENT = 4096
# A parcel's points stay within half a tile past each edge.
MIN_COORD = -EXTENT // 2
MAX_COORD = EXTENT + EXTENT // 2
MIN_POINTS = 3
MAX_POINTS = 64
# Parcels a tile: a z16 tile is about 0.31 km² in Taiwan, some 780
# parcels of MIN_AREA; five times that leaves room for those reaching in.
MAX_PARCELS = 4096
# The fewest bytes a parcel takes: header, point count, 3 points of 2 bytes.
MIN_PARCEL_BYTES = 1 + 1 + MIN_POINTS * 2
# Parcels smaller than this (m², the outline before simplifying) are noise.
MIN_AREA = 400.0
# Douglas–Peucker's tolerance in metres: the default and the range allowed.
TOLERANCE = 3.3
TOLERANCE_RANGE = (2.0, 6.0)
# How the tolerance grows while a parcel has more than MAX_POINTS points.
TOLERANCE_STEP = 1.25
TOLERANCE_STEPS = 64
CROP_FIELD = 0
# Taiwan and Penghu (`build_footprint_tiles.BOXES[0]`).
TAIWAN_BOX = (119.3, 21.8, 122.1, 25.4)
ATTRIBUTION = ('Fields of The World, second edition (CC BY 4.0) Contains modified Copernicus Sentinel data (2025), '
               'Taylor Geospatial mosaics')


class FieldTileError(ValueError):
    """A tile that breaks `fields/1`, named as the Swift decoder's
    `Map3DFieldParcelsCodec.Failure` cases are."""

    def __init__(self, kind, value=None):
        super().__init__(f'{kind}: {value}' if value is not None else kind)
        self.kind = kind
        self.value = value


# --- attributes ------------------------------------------------------------

def color_seed(parcel_id):
    """0–15: the low four bits of the first byte of SHA-256 of the id."""
    return hashlib.sha256(str(parcel_id).encode('utf-8')).digest()[0] & 15


def confidence_band(score):
    """FTW's score (0–100) in quarters, 0–3; unknown is 0."""
    if score is None or score != score:
        return 0
    return min(3, max(0, int(min(100.0, max(0.0, float(score))) // 25)))


def header_of(seed, band, crop):
    if not (0 <= seed <= 15 and 0 <= band <= 3 and 0 <= crop <= 15):
        raise FieldTileError('invalidHeader', (seed, band, crop))
    return seed << 8 | band << 4 | crop


# --- geometry --------------------------------------------------------------

def square_metres(ring, metre):
    """The area of `ring` (tile units, `metre` units a metre) in m²."""
    return abs(area(ring)) / 2 / metre ** 2 if len(ring) >= 3 else 0.0


def centroid(ring):
    """The area centroid of `ring`, or its points' mean when it has none;
    taken about the first point, so world units (some 55,000 a side at
    z16) keep their precision."""
    ox, oy = ring[0]
    twice = cx = cy = 0.0
    for i in range(len(ring)):
        x1, y1 = ring[i - 1][0] - ox, ring[i - 1][1] - oy
        x2, y2 = ring[i][0] - ox, ring[i][1] - oy
        cross = x1 * y2 - x2 * y1
        twice += cross
        cx += (x1 + x2) * cross
        cy += (y1 + y2) * cross
    if twice == 0:
        return sum(x for x, _ in ring) / len(ring), sum(y for _, y in ring) / len(ring)
    return ox + cx / (3 * twice), oy + cy / (3 * twice)


def counter_clockwise(ring):
    """`ring` (whole units, y down) counter-clockwise seen from above,
    starting at its northmost point (the westmost of equals)."""
    if area(ring) < 0:
        ring = [ring[0]] + ring[:0:-1]
    start = min(range(len(ring)), key=lambda i: (ring[i][1], ring[i][0]))
    return ring[start:] + ring[:start]


def simplified(local, metre, tolerance):
    """`local` (tile units) simplified on whole units, the tolerance raised
    until at most MAX_POINTS are left, and how many times it was raised."""
    for step in range(TOLERANCE_STEPS):
        tol = tolerance * TOLERANCE_STEP ** step
        ring = snap(douglas_peucker(local, (tol * metre) ** 2))
        if len(ring) <= MAX_POINTS:
            return ring, step
    raise FieldTileError('invalidPointCount', len(ring))


def parcel_of(key, ring_lonlat, tolerance, stats):
    """One parcel's outline (lon, lat, not closed) in tile `key` as whole
    tile units, counter-clockwise; None when it is left out (counted in
    `stats`)."""
    tx, ty = key
    metre = metre_of(ty)
    local = []
    for lon, lat in ring_lonlat:
        wx, wy = tile_of(lon, lat)
        local.append(((wx - tx) * EXTENT, (wy - ty) * EXTENT))
    while len(local) > 1 and local[0] == local[-1]:
        local.pop()
    stats['pointsBefore'] += len(local)
    if square_metres(local, metre) < MIN_AREA:
        stats['tooSmall'] += 1
        return None
    ring, raised = simplified(local, metre, tolerance)
    stats['toleranceRaised'] += raised > 0
    if len(ring) < MIN_POINTS or area(ring) == 0:
        stats['degenerate'] += 1
        return None
    if any(not (MIN_COORD <= v <= MAX_COORD) for p in ring for v in p):
        stats['outOfRange'] += 1
        return None
    return counter_clockwise(ring)


def new_stats():
    return {'parcelsIn': 0, 'parcels': 0, 'tooSmall': 0, 'degenerate': 0, 'outOfRange': 0,
            'toleranceRaised': 0, 'pointsBefore': 0, 'pointsAfter': 0}


def tile_key(ring_lonlat):
    """The z16 tile the outline's centroid is in."""
    cx, cy = centroid([tile_of(lon, lat) for lon, lat in ring_lonlat])
    return int(math.floor(cx)), int(math.floor(cy))


def by_tile(parcels):
    """Source parcels [(id, score, crop, outline (lon, lat))] by tile,
    tiles and their parcels in order of id."""
    tiles = {}
    for parcel in sorted(parcels, key=lambda p: str(p[0])):
        tiles.setdefault(tile_key(parcel[3]), []).append(parcel)
    return tiles


def encoded_parcels(key, parcels, tolerance, stats):
    """A tile's parcels in written order: (seed, band, crop, points)."""
    out = []
    for parcel_id, score, crop, ring in parcels:
        stats['parcelsIn'] += 1
        points = parcel_of(key, ring, tolerance, stats)
        if points is None:
            continue
        stats['parcels'] += 1
        stats['pointsAfter'] += len(points)
        out.append(sort_key(points, str(parcel_id))
                   + ((color_seed(parcel_id), confidence_band(score), crop, points),))
    out.sort(key=lambda p: p[:5])
    return [p[5] for p in out]


# --- tiles -----------------------------------------------------------------

def written(parcels):
    """A tile's bytes (before gzip) of [(seed, band, crop, points)] in order."""
    parcels = list(parcels)
    if len(parcels) > MAX_PARCELS:
        raise FieldTileError('excessiveParcelCount', len(parcels))
    out = bytearray()
    varint(VERSION, out)
    varint(len(parcels), out)
    cursor = (0, 0)
    for seed, band, crop, points in parcels:
        varint(header_of(seed, band, crop), out)
        if not MIN_POINTS <= len(points) <= MAX_POINTS:
            raise FieldTileError('invalidPointCount', len(points))
        varint(len(points), out)
        for x, y in points:
            if not (MIN_COORD <= x <= MAX_COORD and MIN_COORD <= y <= MAX_COORD):
                raise FieldTileError('coordinateOutOfRange', (x, y))
            varint(zigzag(x - cursor[0]), out)
            varint(zigzag(y - cursor[1]), out)
            cursor = (x, y)
    return bytes(out)


def encode_tile(key, parcels, tolerance=TOLERANCE):
    """One tile's bytes before gzip and what was dropped."""
    stats = new_stats()
    return written(encoded_parcels(key, parcels, tolerance, stats)), stats


def gzipped(raw):
    return gzip.compress(raw, 9, mtime=0)


def decode_tile(data):
    """The parcels of a tile's bytes (unzipped): [(seed, band, crop,
    points)], checked as `Map3DFieldParcelsCodec.decodeTile` checks them."""
    at = 0

    def read():
        nonlocal at
        value = shift = 0
        while True:
            if at >= len(data):
                raise FieldTileError('truncatedData')
            if shift >= 63:
                raise FieldTileError('malformedVarint')
            byte = data[at]
            at += 1
            value |= (byte & 0x7F) << shift
            if byte < 0x80:
                return value
            shift += 7

    def signed():
        v = read()
        return (v >> 1) ^ -(v & 1)

    version = read()
    if version != VERSION:
        raise FieldTileError('unsupportedVersion', version)
    count = read()
    if count > MAX_PARCELS or count * MIN_PARCEL_BYTES > len(data) - at:
        raise FieldTileError('excessiveParcelCount', count)
    cursor = [0, 0]
    out = []
    for _ in range(count):
        header = read()
        if header > 0xFFF or (header >> 4 & 15) > 3:
            raise FieldTileError('invalidHeader', header)
        n = read()
        if not MIN_POINTS <= n <= MAX_POINTS:
            raise FieldTileError('invalidPointCount', n)
        points = []
        for _ in range(n):
            cursor[0] += signed()
            cursor[1] += signed()
            if not (MIN_COORD <= cursor[0] <= MAX_COORD and MIN_COORD <= cursor[1] <= MAX_COORD):
                raise FieldTileError('coordinateOutOfRange', tuple(cursor))
            points.append(tuple(cursor))
        out.append((header >> 8, header >> 4 & 15, header & 15, points))
    if at != len(data):
        raise FieldTileError('trailingData', len(data) - at)
    return out


# --- the Swift tests' fixture ----------------------------------------------

GOLDEN_KEY = (54695, 28275)  # Changhua's plain, 120.45° E 23.95° N
GOLDEN_SCORE = {'TW-CHW-0001': 92, 'TW-CHW-0002': 55, 'TW-CHW-0003': 10, 'TW-CHW-0004': 99,
                'TW-CHW-0005': 74.9, 'TW-CHW-0006': 40, 'TW-CHW-0007': 80}


def lonlat_of(key, x_metres, y_metres):
    """The point `x_metres` east and `y_metres` south of tile `key`'s
    north-west corner."""
    tx, ty = key
    metre = metre_of(ty)
    wx = tx + x_metres * metre / EXTENT
    wy = ty + y_metres * metre / EXTENT
    lon = (wx / (1 << ZOOM) - 0.5) * 360
    lat = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * wy / (1 << ZOOM)))))
    return lon, lat


def golden_sources():
    """Seven made-up parcels on Changhua's plain as FTW would give them
    (id, score, crop, outline lon/lat): a clockwise one closed, with a
    repeated and a straight-through point; one with a 1 m wobble; an L;
    a 300 m² speck; one reaching past the tile's east edge; a round one of
    48 points; and one in the next tile."""
    rings = {
        'TW-CHW-0001': [(40, 60), (80, 60), (120, 60), (120, 60), (120, 110), (40, 110), (40, 60)],
        'TW-CHW-0002': [(120, 60), (120, 110), (200, 110), (200, 60), (160, 61)],
        'TW-CHW-0003': [(40, 110), (40, 190), (200, 190), (200, 150), (120, 150), (120, 110)],
        'TW-CHW-0004': [(300, 60), (300, 80), (315, 80), (315, 60)],
        'TW-CHW-0005': [(500, 300), (500, 380), (600, 380), (600, 300)],
        'TW-CHW-0006': [(300 + 35 * math.cos(2 * math.pi * i / 48), 400 - 35 * math.sin(2 * math.pi * i / 48))
                        for i in range(48)],
        'TW-CHW-0007': [(620, 60), (620, 140), (700, 140), (700, 60)],
    }
    return [(pid, GOLDEN_SCORE[pid], CROP_FIELD, [lonlat_of(GOLDEN_KEY, x, y) for x, y in ring])
            for pid, ring in rings.items()]


def golden_tile():
    """The golden tile's bytes (before gzip) and its stats."""
    return encode_tile(GOLDEN_KEY, by_tile(golden_sources())[GOLDEN_KEY])


def emit_swift_fixture():
    """The block `Map3DFieldParcelsCodecTests.swift` holds verbatim."""
    raw, _ = golden_tile()
    lines = ['// BEGIN fields/1 golden (tools/field-parcels/build_field_tiles.py --emit-swift-fixture)',
             'enum Map3DFieldParcelsGolden {',
             f'    static let tileX = {GOLDEN_KEY[0]}',
             f'    static let tileY = {GOLDEN_KEY[1]}',
             f'    static let sha256 = "{hashlib.sha256(raw).hexdigest()}"',
             '    static let hex = """']
    hexed = raw.hex()
    lines += ['        ' + hexed[i:i + 64] for i in range(0, len(hexed), 64)]
    lines += ['        """',
              '    static let parcels: [Map3DFieldParcel] = [']
    for seed, band, crop, points in decode_tile(raw):
        lines.append(f'        Map3DFieldParcel(colorSeed: {seed}, confidenceBand: {band}, cropHint: {crop}, points: [')
        for i in range(0, len(points), 4):
            lines.append('            ' + ' '.join(f'.init(x: {x}, y: {y}),' for x, y in points[i:i + 4]))
        lines.append('        ]),')
    lines += ['    ]', '}', '// END fields/1 golden']
    return '\n'.join(lines) + '\n'


# --- extract and build -----------------------------------------------------

def extract(source, out, box=TAIWAN_BOX, id_column='id', score_column='score'):
    import duckdb
    west, south, east, north = box
    connection = duckdb.connect()
    connection.sql('INSTALL spatial; LOAD spatial;')
    if source.startswith(('http://', 'https://', 's3://')):
        connection.sql('INSTALL httpfs; LOAD httpfs;')
    connection.sql(f"""
        COPY (
            WITH raw AS (
                SELECT CAST({id_column} AS VARCHAR) AS id, CAST({score_column} AS DOUBLE) AS score,
                       ST_GeomFromWKB(ST_AsWKB(geometry)) AS geom
                FROM read_parquet('{source}')
            )
            SELECT id, score, ST_X(ST_Centroid(geom)) AS lon, ST_Y(ST_Centroid(geom)) AS lat,
                   ST_AsWKB(geom) AS outline
            FROM raw
            WHERE ST_XMax(geom) >= {west} AND ST_XMin(geom) <= {east}
              AND ST_YMax(geom) >= {south} AND ST_YMin(geom) <= {north}
            ORDER BY id
        ) TO '{out}' (FORMAT parquet, COMPRESSION zstd)
    """)
    kept = connection.sql(f"SELECT count(*) FROM read_parquet('{out}')").fetchall()[0][0]
    print(f'{kept} parcels in the box', file=sys.stderr)


def _rings_of_geojson(geometry):
    if geometry is None:
        return []
    if geometry['type'] == 'Polygon':
        return [geometry['coordinates'][0]]
    if geometry['type'] == 'MultiPolygon':
        return [polygon[0] for polygon in geometry['coordinates']]
    return []


def read_sources(path):
    """The parcels of an extract: [(id, score, crop, outline (lon, lat))],
    one a polygon (a multipolygon's polygons as `id#n`)."""
    out = []

    def add(parcel_id, score, outlines):
        for n, ring in enumerate(outlines):
            ring = [(float(p[0]), float(p[1])) for p in ring]
            if len(ring) >= 3:
                out.append((parcel_id if len(outlines) == 1 else f'{parcel_id}#{n}', score, CROP_FIELD, ring))

    if path.endswith('.parquet'):
        import duckdb
        for parcel_id, score, wkb in duckdb.connect().sql(
                f"SELECT id, score, outline FROM read_parquet('{path}') ORDER BY id").fetchall():
            add(parcel_id, score, [rings[0] for rings in polygons(bytes(wkb)) if rings])
        return out
    with open(path, encoding='utf-8') as file:
        if path.endswith('.ndjson'):
            features = [json.loads(line) for line in file if line.strip()]
        else:
            features = json.load(file)['features']
    for index, feature in enumerate(features):
        properties = feature.get('properties') or {}
        parcel_id = properties.get('id', feature.get('id', index))
        add(parcel_id, properties.get('score'), _rings_of_geojson(feature.get('geometry')))
    return out


def tolerance_of(value):
    tolerance = float(value)
    low, high = TOLERANCE_RANGE
    if not low <= tolerance <= high:
        raise argparse.ArgumentTypeError(f'tolerance {tolerance} m is outside {low}–{high} m')
    return tolerance


def build(extract_path, out, tolerance=TOLERANCE):
    from build_basemap import tile_id, write_pmtiles
    tiles = by_tile(read_sources(extract_path))
    totals = new_stats()
    entries, raw_bytes = [], 0
    for key in sorted(tiles):
        raw, stats = encode_tile(key, tiles[key], tolerance)
        for name, value in stats.items():
            totals[name] += value
        if stats['parcels'] == 0:
            continue
        raw_bytes += len(raw)
        entries.append((tile_id(ZOOM, key[0], key[1]), gzipped(raw), key))
    os.makedirs(out, exist_ok=True)
    path = os.path.join(out, 'taiwan_fields.pmtiles')
    keys = [e[2] for e in entries] or [(0, 0)]
    west = min(k[0] for k in keys) / (1 << ZOOM) * 360 - 180
    east = (max(k[0] for k in keys) + 1) / (1 << ZOOM) * 360 - 180
    north = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * min(k[1] for k in keys) / (1 << ZOOM)))))
    south = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * (max(k[1] for k in keys) + 1) / (1 << ZOOM)))))
    metadata = {'name': 'Taiwan field parcels', 'format': FORMAT, 'zoom': ZOOM, 'extent': EXTENT,
                'tolerance': tolerance, 'minArea': MIN_AREA, 'maxPoints': MAX_POINTS, 'attribution': ATTRIBUTION}
    write_pmtiles(path, [(t, b) for t, b, _ in entries], metadata, (west, south, east, north),
                  ((west + east) / 2, (south + north) / 2, ZOOM), tile_type=0, tile_compression=2, zooms=(ZOOM, ZOOM))
    with open(path, 'rb') as file:
        whole = file.read()
    report = dict(extract=os.path.basename(extract_path), format=FORMAT, tolerance=tolerance, tiles=len(entries),
                  **totals, rawBytes=raw_bytes, gzippedTileBytes=sum(len(e[1]) for e in entries),
                  archiveBytes=len(whole), bytesPerParcel=round(len(whole) / max(1, totals['parcels']), 2),
                  sha256=hashlib.sha256(whole).hexdigest(), attribution=ATTRIBUTION)
    with open(os.path.join(out, 'report.json'), 'w', encoding='utf-8') as file:
        json.dump(report, file, ensure_ascii=False, indent=1)
    print(json.dumps(report, ensure_ascii=False, indent=1))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--emit-swift-fixture', action='store_true',
                        help='print the golden block Map3DFieldParcelsCodecTests.swift holds')
    commands = parser.add_subparsers(dest='command')
    one = commands.add_parser('extract')
    one.add_argument('source')
    one.add_argument('out')
    one.add_argument('--box', default=','.join(str(v) for v in TAIWAN_BOX))
    one.add_argument('--id-column', default='id')
    one.add_argument('--score-column', default='score')
    two = commands.add_parser('build')
    two.add_argument('extract')
    two.add_argument('out')
    two.add_argument('--tolerance', type=tolerance_of, default=TOLERANCE)
    arguments = parser.parse_args(argv)
    if arguments.emit_swift_fixture:
        sys.stdout.write(emit_swift_fixture())
    elif arguments.command == 'extract':
        box = tuple(float(v) for v in arguments.box.split(','))
        if len(box) != 4:
            parser.error('--box takes W,S,E,N')
        extract(arguments.source, arguments.out, box, arguments.id_column, arguments.score_column)
    elif arguments.command == 'build':
        build(arguments.extract, arguments.out, arguments.tolerance)
    else:
        parser.print_help()
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
