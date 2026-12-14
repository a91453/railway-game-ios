#!/usr/bin/env python3
"""Hong Kong's footbridges, elevated walkways and their stairs (decision 1459, Phase B4).

    python3 -I tools/hk-map/build_hk_footbridges.py --fetch --save-geojson /tmp/hk/footbridges/ped.geojson \\
        --out /tmp/hk/footbridges/footbridges.dat --json-report /tmp/hk/footbridges/report.json
    python3 -I tools/hk-map/build_hk_footbridges.py --in-geojson /tmp/hk/footbridges/ped.geojson \\
        --out /tmp/hk/footbridges/footbridges.dat [--bounds W,S,E,N] [--json-report report.json]

The data: the Lands Department's 3D Pedestrian Network (CSDI dataset
`landsd_rcd_1637222018065_52265`, layer `PedestrianRoute`, the same layer
`build_hk_road_levels.py` reads; CSDI Portal Terms and Conditions of Use).
Each line is one stretch of walkway on the HK1980 Grid (EPSG:2326) with its
surveyed level (metres over the Principal Datum) at every vertex. The layer
has no width, no height over the ground, and no air-conditioning, roof or
structure field; what it has, and what this tool reads (names matched
without regard to case, so an export with upper-case field names reads the
same):

- `FeatureType`: 1 footway, 2 footbridge, 5 service lane, 6 traffic island,
  7 run-in, 8 escalator, 10 lift, 11 ramp, 12 staircase, 30-33 the four
  kinds of crossing (the rest are not read);
- `Location`: 1 outdoor, 2 indoor, 3 paid area;
- `WeatherProof`: 1 covered, 2 not covered, 3 unclassified;
- `FloorID`: set when the line is on a floor of a building;
- `Enabled` (1 true, 2 false), `LevelSource` (8 proposal, 10 estimation)
  and `PositionCertainty` (0 uncertain);
- `AliasNameEN`, `AliasNameTC`: the bridge's name.

The rules:

1. Read: `Enabled` not 2, `FloorID` empty, not a level that is both an
   estimate or proposal (`LevelSource` 8, 10) and uncertain
   (`PositionCertainty` 0).
2. The ground: the vertices of the outdoor crossings, traffic islands,
   run-ins and service lanes (`GROUND_KINDS`, always at street level); the
   ground at a point is the median of their levels within `GROUND_REACH`.
3. The backbone: every footbridge (`FeatureType` 2), outdoor, and indoor
   too (the enclosed, mostly air-conditioned links between buildings that
   the layer files as `Location` 2 with no floor; `--outdoor-only` leaves
   them out).
4. Elevated walkways: an outdoor footway (`FeatureType` 1) whose median
   level is `MIN_RISE` or more over the ground and one of whose ends meets
   the backbone or an elevated walkway already taken (within `JOIN` in 3D),
   repeated up to `MAX_ROUNDS` times so that a podium deck is not crawled
   into.
5. Bridges: the lines whose ends meet (within `JOIN`) are one bridge. A
   bridge shorter than `MIN_LENGTH`, or whose deck is less than `MIN_RISE`
   over the ground where the ground is known, is dropped. Its name is its
   lines' most common one; it is covered when most of its length is
   `WeatherProof` 1 and enclosed when most of it is indoor (`CATEGORIES`).
6. Landings: a staircase, ramp, escalator or lift (outdoor, no floor) one
   end of which meets a bridge and the other end of which is within
   `LANDING_GROUND` of the ground: its foot, top, bottom and heading.
7. Each line is simplified (Douglas-Peucker, `TOLERANCE` in plan, the kept
   vertices' own levels) and started from its smaller end, and the bridges,
   their lines and the landings are sorted by where they are, so the same
   data in any order writes the same bytes.
8. Corridors: each bridge is tagged with the first of `CORRIDORS` (this
   project's boxes round the well-known networks) its middle lies in, for
   the report and for the game to pick the networks it draws first.

Input: `--in-geojson` reads a GeoJSON FeatureCollection (the file
`--save-geojson` wrote, or the portal's own GeoJSON export); its `crs`
names EPSG:2326 or EPSG:4326 (otherwise told by the size of the numbers, or
`--in-crs`). WGS 84 is taken to the HK1980 Grid as the other Hong Kong
tools take it (`hk80_point`, the constants of `build_hk_road_levels.py`).
`--fetch` pages the layer through the portal's FeatureServer as
`build_hk_road_levels.py` does (`OBJECTID>last`, 3,000 a page, retries),
only the kinds above, inside `--bounds` when given.

Output (`--out`): `footbridges.dat`, little-endian (`write_footbridges`,
read back by `read_footbridges`):

    header   4s magic 'HKFB', u16 version 1, u16 flags 0,
             i32 x4 min E, min N, max E, max N (centimetres, HK1980 Grid),
             u32 bridges, u32 landings, u32 vertices, u32 0     (40 bytes)
    bridge   u8 category (0 open, 1 covered, 2 enclosed), u8 corridor
             (0 none, else 1 + its index in CORRIDORS), u16 lines,
             u16 width (dm), i16 deck over ground (dm, -32768 unknown),
             u32 length (dm); u8 n + n bytes UTF-8 English name, the same
             for the Chinese name; then each line: u16 vertices and per
             vertex i32 E, N, level (centimetres)
    landing  u32 bridge, u8 kind (8 escalator, 10 lift, 11 ramp,
             12 staircase), u8 0, i16 heading (0.1 degree clockwise from
             grid north, foot to top), i32 E, N, top level, foot level (cm)

`--json-report` writes the counts (by category, corridor, what was
dropped and why), the box, the file's size and SHA-256. Standard library
only.
"""
import argparse
import hashlib
import json
import math
import os
import struct
import sys
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_hk_road_levels as road_levels  # noqa: E402

DATASET = 'landsd_rcd_1637222018065_52265'
LAYER = road_levels.LAYER
MAGIC, VERSION = b'HKFB', 1

FOOTWAY, FOOTBRIDGE = 1, 2
ESCALATOR, LIFT, RAMP, STAIRCASE = 8, 10, 11, 12
LANDING_KINDS = {ESCALATOR, LIFT, RAMP, STAIRCASE}
#: Always at street level: service lane, traffic island, run-in, crossings.
GROUND_KINDS = {5, 6, 7, 30, 31, 32, 33}
OUTDOOR, INDOOR = 1, 2
COVERED = 1
UNCERTAIN_LEVEL_SOURCES = {8, 10}

CATEGORIES = ('open', 'covered', 'enclosed')
JOIN = 0.5              # m, ends that meet (3D)
GROUND_REACH = 60.0     # m, ground points round a point
GROUND_CELL = 50.0      # m, the ground index's cells
MIN_RISE = 4.5          # m, a deck over the ground
LANDING_GROUND = 1.5    # m, a landing's foot over the ground
MIN_LENGTH = 12.0       # m, a whole bridge
MAX_ROUNDS = 10
TOLERANCE = 0.5         # m, Douglas-Peucker in plan
WIDTH = 3.0             # m, the layer has no width
UNKNOWN_RISE = -32768

#: The well-known networks, (key, south, west, north, east) in WGS 84
#: degrees: this project's boxes, for tagging and the report only.
CORRIDORS = (
    ('central-mid-levels-escalator', 22.2790, 114.1500, 22.2840, 114.1555),
    ('central-connaught-road', 22.2800, 114.1520, 22.2890, 114.1640),
    ('admiralty', 22.2740, 114.1640, 22.2830, 114.1700),
    ('causeway-bay', 22.2760, 114.1790, 22.2840, 114.1890),
    ('tsim-sha-tsui', 22.2930, 114.1660, 22.3020, 114.1780),
    ('mong-kok', 22.3125, 114.1625, 22.3260, 114.1765),
    ('tsuen-wan', 22.3645, 114.1110, 22.3780, 114.1250),
    ('sha-tin', 22.3755, 114.1810, 22.3890, 114.1950),
    ('tseung-kwan-o', 22.3000, 114.2540, 22.3200, 114.2700),
)

FIELDS = ('OBJECTID', 'FeatureType', 'Location', 'WeatherProof', 'FloorID', 'Enabled', 'LevelSource',
          'PositionCertainty', 'AliasNameEN', 'AliasNameTC')


# --- coordinates ---------------------------------------------------------

def hk80_point(lat, lon):
    """WGS 84 degrees to HK1980 Grid easting and northing (metres): the
    formula of `build_hk_road_levels.hk80` (and `build_hk_ground_grids.
    hk80_grid`) with its own constants, for one point without numpy."""
    a_, f_ = road_levels._A, road_levels._F
    e2 = f_ * (2 - f_)
    ep2 = e2 / (1 - e2)

    def meridian(phi):
        e4, e6 = e2 * e2, e2 ** 3
        return a_ * ((1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi
                     - (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * math.sin(2 * phi)
                     + (15 * e4 / 256 + 45 * e6 / 1024) * math.sin(4 * phi) - (35 * e6 / 3072) * math.sin(6 * phi))
    phi, lam = math.radians(lat + 5.5 / 3600), math.radians(lon - 8.8 / 3600)
    n = a_ / math.sqrt(1 - e2 * math.sin(phi) ** 2)
    t, c, a = math.tan(phi) ** 2, ep2 * math.cos(phi) ** 2, (lam - road_levels._LON0) * math.cos(phi)
    x = n * (a + (1 - t + c) * a ** 3 / 6 + (5 - 18 * t + t * t + 72 * c - 58 * ep2) * a ** 5 / 120)
    y = meridian(phi) - meridian(road_levels._LAT0) + n * math.tan(phi) * (
        a * a / 2 + (5 - t + 9 * c + 4 * c * c) * a ** 4 / 24 + (61 - 58 * t + t * t + 600 * c - 330 * ep2) * a ** 6 / 720)
    return road_levels._FE + x, road_levels._FN + y


def corridor_boxes():
    """`CORRIDORS` on the HK1980 Grid: (key, min E, min N, max E, max N)."""
    boxes = []
    for key, south, west, north, east in CORRIDORS:
        corners = [hk80_point(lat, lon) for lat in (south, north) for lon in (west, east)]
        boxes.append((key, min(c[0] for c in corners), min(c[1] for c in corners),
                      max(c[0] for c in corners), max(c[1] for c in corners)))
    return boxes


def parse_bounds(text):
    """`W,S,E,N` as HK1980 metres, or as WGS 84 degrees (taken to the grid)."""
    if text is None:
        return None
    values = [float(v) for v in text.split(',')]
    if len(values) != 4:
        raise ValueError('--bounds takes four numbers: W,S,E,N')
    w, s, e, n = values
    if w >= e or s >= n:
        raise ValueError('--bounds: west must be below east and south below north')
    if max(abs(v) for v in values) <= 360:
        corners = [hk80_point(lat, lon) for lat in (s, n) for lon in (w, e)]
        return (min(c[0] for c in corners), min(c[1] for c in corners),
                max(c[0] for c in corners), max(c[1] for c in corners))
    return (w, s, e, n)


def in_bounds(points, bounds):
    if bounds is None:
        return True
    return any(bounds[0] <= p[0] <= bounds[2] and bounds[1] <= p[1] <= bounds[3] for p in points)


# --- reading -------------------------------------------------------------

def crs_of(document, override='auto'):
    """'2326' or '4326' for a GeoJSON or Esri JSON document; 'auto' when it
    does not say (then `to_grid` tells by the numbers)."""
    if override != 'auto':
        return override
    name = str(((document.get('crs') or {}).get('properties') or {}).get('name', ''))
    reference = document.get('spatialReference') or {}
    wkids = {str(reference.get('wkid')), str(reference.get('latestWkid'))}
    if '2326' in name or wkids & {'2326', '102140'}:
        return '2326'
    if '4326' in name or 'CRS84' in name or '4326' in wkids:
        return '4326'
    return 'auto'


def to_grid(coordinate, crs):
    """One GeoJSON position to [E, N, level] on the HK1980 Grid (level 0
    when the position has none)."""
    x, y = float(coordinate[0]), float(coordinate[1])
    z = float(coordinate[2]) if len(coordinate) > 2 and coordinate[2] is not None else 0.0
    if crs == '4326' or (crs == 'auto' and abs(x) <= 360 and abs(y) <= 90):
        x, y = hk80_point(y, x)
    return [x, y, z]


def lower_keys(properties):
    return {str(k).lower(): v for k, v in (properties or {}).items()}


def integer(properties, key, default=None):
    value = properties.get(key.lower())
    if value is None or value == '':
        return default
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def text(properties, key):
    value = properties.get(key.lower())
    return value.strip() if isinstance(value, str) else ''


def lines_of(geometry):
    if not geometry:
        return []
    kind, coordinates = geometry.get('type'), geometry.get('coordinates') or []
    if kind == 'LineString':
        return [coordinates]
    if kind == 'MultiLineString':
        return list(coordinates)
    return []


def esri_to_geojson(feature):
    """An Esri JSON polyline or polygon feature as a GeoJSON feature."""
    geometry = feature.get('geometry') or {}
    if 'paths' in geometry:
        shape = {'type': 'MultiLineString', 'coordinates': geometry['paths']}
    elif 'rings' in geometry:
        polygons = []
        for ring in geometry['rings']:
            # Esri: outer rings clockwise, holes counter-clockwise.
            if signed_area(ring) <= 0 or not polygons:
                polygons.append([ring])
            else:
                polygons[-1].append(ring)
        shape = {'type': 'MultiPolygon', 'coordinates': polygons}
    else:
        shape = None
    return {'type': 'Feature', 'properties': feature.get('attributes') or {}, 'geometry': shape}


def signed_area(ring):
    """Shoelace area, counter-clockwise positive (closing vertex optional)."""
    total = 0.0
    count = len(ring)
    for i in range(count):
        x0, y0 = ring[i][0], ring[i][1]
        x1, y1 = ring[(i + 1) % count][0], ring[(i + 1) % count][1]
        total += x0 * y1 - x1 * y0
    return total / 2


def load_document(path):
    with open(path, encoding='utf-8') as f:
        document = json.load(f)
    if 'features' not in document:
        raise ValueError(f'{path}: not a FeatureCollection')
    if document['features'] and 'attributes' in document['features'][0]:
        # Esri JSON (the FeatureServer's own `f=json`).
        crs = crs_of(document)
        document = {'type': 'FeatureCollection', 'features': [esri_to_geojson(f) for f in document['features']]}
        if crs != 'auto':
            document['crs'] = {'type': 'name', 'properties': {'name': 'EPSG:' + crs}}
    return document


def segments_from(document, crs='auto', bounds=None):
    """The layer's lines as dicts (one per GeoJSON line), on the grid, and
    the counts of what was not read and why."""
    crs = crs_of(document, crs)
    segments, dropped = [], {}

    def drop(reason):
        dropped[reason] = dropped.get(reason, 0) + 1
    for index, feature in enumerate(document.get('features') or []):
        p = lower_keys(feature.get('properties'))
        kind = integer(p, 'FeatureType')
        if kind is None:
            drop('noFeatureType')
            continue
        if integer(p, 'Enabled', 1) == 2:
            drop('disabled')
            continue
        if integer(p, 'FloorID') is not None:
            drop('onAFloor')
            continue
        if integer(p, 'LevelSource') in UNCERTAIN_LEVEL_SOURCES and integer(p, 'PositionCertainty') == 0:
            drop('uncertainLevel')
            continue
        for line in lines_of(feature.get('geometry')):
            points = [to_grid(c, crs) for c in line]
            if len(points) < 2 or length_of(points) == 0:
                drop('degenerate')
                continue
            if not in_bounds(points, bounds):
                drop('outsideBounds')
                continue
            segments.append({
                'oid': integer(p, 'OBJECTID', index), 'kind': kind, 'location': integer(p, 'Location', OUTDOOR),
                'weather': integer(p, 'WeatherProof', 3), 'nameEN': text(p, 'AliasNameEN'),
                'nameTC': text(p, 'AliasNameTC'), 'points': points})
    return segments, dropped


# --- geometry ------------------------------------------------------------

def length_of(points):
    return sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(points, points[1:]))


def simplify(points, tolerance):
    """Douglas-Peucker in plan; the kept vertices keep their own levels."""
    if len(points) <= 2:
        return [list(p) for p in points]
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        ax, ay = points[first][0], points[first][1]
        bx, by = points[last][0], points[last][1]
        dx, dy = bx - ax, by - ay
        norm = math.hypot(dx, dy)
        far, at = -1.0, None
        for i in range(first + 1, last):
            px, py = points[i][0], points[i][1]
            d = abs(dy * (px - ax) - dx * (py - ay)) / norm if norm else math.hypot(px - ax, py - ay)
            if d > far:
                far, at = d, i
        if at is not None and far > tolerance:
            keep[at] = True
            stack.extend(((first, at), (at, last)))
    return [list(p) for p, k in zip(points, keep) if k]


def oriented(points):
    """The line started from its smaller end, so its direction does not
    depend on how the source drew it."""
    return list(points) if tuple(points[0]) <= tuple(points[-1]) else list(reversed(points))


def median(values):
    ordered = sorted(values)
    middle = len(ordered) // 2
    return ordered[middle] if len(ordered) % 2 else (ordered[middle - 1] + ordered[middle]) / 2


class PointIndex:
    """Points hashed by plan cells, for the points within a distance."""

    def __init__(self, cell):
        self.cell, self.cells = cell, {}

    def add(self, point, value):
        key = (math.floor(point[0] / self.cell), math.floor(point[1] / self.cell))
        self.cells.setdefault(key, []).append((point, value))

    def near(self, point, reach, levels=False):
        cx, cy = math.floor(point[0] / self.cell), math.floor(point[1] / self.cell)
        span = math.ceil(reach / self.cell)
        for i in range(cx - span, cx + span + 1):
            for j in range(cy - span, cy + span + 1):
                for other, value in self.cells.get((i, j), ()):
                    d = math.hypot(other[0] - point[0], other[1] - point[1])
                    if levels:
                        d = math.hypot(d, other[2] - point[2])
                    if d <= reach:
                        yield value


def ground_index(segments):
    index = PointIndex(GROUND_CELL)
    for s in segments:
        if s['kind'] in GROUND_KINDS and s['location'] == OUTDOOR:
            for p in s['points']:
                index.add(p, p[2])
    return index


def ground_at(index, point):
    levels = list(index.near(point, GROUND_REACH))
    return median(levels) if levels else None


def rise_of(index, points):
    """Median of the points' levels over the ground, None where no ground."""
    over = [p[2] - g for p in points for g in (ground_at(index, p),) if g is not None]
    return median(over) if over else None


class Joins:
    """Union-find of the lines whose ends meet."""

    def __init__(self, keys):
        self.parent = {k: k for k in keys}

    def find(self, k):
        while self.parent[k] != k:
            self.parent[k] = self.parent[self.parent[k]]
            k = self.parent[k]
        return k

    def union(self, a, b):
        a, b = self.find(a), self.find(b)
        if a != b:
            self.parent[max(a, b)] = min(a, b)


def vertex_index(segments):
    index = PointIndex(max(JOIN, 1.0))
    for i, s in enumerate(segments):
        for p in s['points']:
            index.add(p, i)
    return index


# --- the rules -----------------------------------------------------------

def build(segments, outdoor_only=False, width=WIDTH):
    """Bridges and landings from the lines (`segments_from`), and the counts."""
    stats = {'segments': len(segments), 'footbridgeLines': 0, 'elevatedWalkwayLines': 0, 'groundLines': 0,
             'dropped': {}}

    def drop(reason, count=1):
        stats['dropped'][reason] = stats['dropped'].get(reason, 0) + count
    ground = ground_index(segments)
    stats['groundLines'] = sum(1 for s in segments if s['kind'] in GROUND_KINDS and s['location'] == OUTDOOR)

    taken = []
    for s in segments:
        if s['kind'] != FOOTBRIDGE:
            continue
        if s['location'] == OUTDOOR or (s['location'] == INDOOR and not outdoor_only):
            taken.append(s)
        else:
            drop('footbridgeNotOutdoor')
    stats['footbridgeLines'] = len(taken)

    # Only the footways that reach what is taken are weighed against the
    # ground (most of the 350,000 never are); a low one that reaches it is
    # ground-level and is not weighed again.
    candidates = [s for s in segments if s['kind'] == FOOTWAY and s['location'] == OUTDOOR]
    for _ in range(MAX_ROUNDS):
        index = vertex_index(taken)
        reaching = [s for s in candidates
                    if any(True for end in (s['points'][0], s['points'][-1]) for _ in index.near(end, JOIN, levels=True))]
        if not reaching:
            break
        ids = {id(s) for s in reaching}
        candidates = [s for s in candidates if id(s) not in ids]
        joined = [s for s in reaching for rise in (rise_of(ground, s['points']),) if rise is not None and rise >= MIN_RISE]
        if not joined:
            break
        taken.extend(joined)
        stats['elevatedWalkwayLines'] += len(joined)

    index = vertex_index(taken)
    joins = Joins(range(len(taken)))
    for i, s in enumerate(taken):
        for end in (s['points'][0], s['points'][-1]):
            for j in index.near(end, JOIN, levels=True):
                joins.union(i, j)
    groups = {}
    for i in range(len(taken)):
        groups.setdefault(joins.find(i), []).append(taken[i])

    boxes = corridor_boxes()
    bridges = []
    for members in groups.values():
        lines = [oriented(simplify(s['points'], TOLERANCE)) for s in members]
        length = sum(length_of(s['points']) for s in members)
        if length < MIN_LENGTH:
            drop('shortBridge')
            continue
        rise = rise_of(ground, [p for s in members for p in s['points']])
        if rise is not None and rise < MIN_RISE:
            drop('lowBridge')
            continue

        def share(test):
            return sum(length_of(s['points']) for s in members if test(s)) / length
        category = 2 if share(lambda s: s['location'] == INDOOR) > 0.5 else 1 if share(lambda s: s['weather'] == COVERED) > 0.5 else 0
        points = [p for line in lines for p in line]
        middle = ((min(p[0] for p in points) + max(p[0] for p in points)) / 2,
                  (min(p[1] for p in points) + max(p[1] for p in points)) / 2)
        corridor = next((k + 1 for k, (_, w, s_, e, n) in enumerate(boxes) if w <= middle[0] <= e and s_ <= middle[1] <= n), 0)
        lines.sort(key=lambda line: (tuple(line[0]), tuple(line[-1]), len(line)))
        bridges.append({'category': category, 'corridor': corridor, 'width': width, 'rise': rise, 'length': length,
                        'nameEN': most_common(s['nameEN'] for s in members),
                        'nameTC': most_common(s['nameTC'] for s in members), 'lines': lines,
                        '_members': members})
    bridges.sort(key=lambda b: (tuple(b['lines'][0][0]), tuple(b['lines'][0][-1]), b['length']))

    deck = PointIndex(max(JOIN, 1.0))
    for number, b in enumerate(bridges):
        for s in b.pop('_members'):
            for p in s['points']:
                deck.add(p, number)
    landings = []
    for s in segments:
        if s['kind'] not in LANDING_KINDS or s['location'] != OUTDOOR:
            continue
        a, b = s['points'][0], s['points'][-1]
        made = None
        for top, foot in ((a, b), (b, a)):
            on = sorted(set(deck.near(top, JOIN, levels=True)))
            if not on:
                continue
            g = ground_at(ground, foot)
            if g is None:
                drop('landingNoGround')
                break
            if foot[2] - g <= LANDING_GROUND:
                heading = math.degrees(math.atan2(top[0] - foot[0], top[1] - foot[1])) % 360
                made = {'bridge': on[0], 'kind': s['kind'], 'heading': heading, 'e': foot[0], 'n': foot[1],
                        'top': top[2], 'foot': foot[2]}
            else:
                drop('landingFootOffGround')
            break
        if made:
            landings.append(made)
    landings.sort(key=lambda m: (m['bridge'], m['e'], m['n'], m['foot'], m['kind'], m['top'], m['heading']))
    return bridges, landings, stats


def most_common(names):
    counts = {}
    for name in names:
        if name:
            counts[name] = counts.get(name, 0) + 1
    if not counts:
        return ''
    return min(counts, key=lambda k: (-counts[k], k))


# --- the file ------------------------------------------------------------

def cm(value):
    return int(round(value * 100))


def dm(value):
    return int(round(value * 10))


def short_utf8(value):
    data = value.encode('utf-8')
    while len(data) > 255:
        value = value[:-1]
        data = value.encode('utf-8')
    return bytes([len(data)]) + data


def write_footbridges(bridges, landings):
    points = [p for b in bridges for line in b['lines'] for p in line]
    box = (cm(min(p[0] for p in points)), cm(min(p[1] for p in points)),
           cm(max(p[0] for p in points)), cm(max(p[1] for p in points))) if points else (0, 0, 0, 0)
    out = bytearray(struct.pack('<4sHH4i4I', MAGIC, VERSION, 0, *box, len(bridges), len(landings), len(points), 0))
    for b in bridges:
        rise = UNKNOWN_RISE if b['rise'] is None else max(-32767, min(32767, dm(b['rise'])))
        out += struct.pack('<BBHHhI', b['category'], b['corridor'], len(b['lines']), dm(b['width']), rise, dm(b['length']))
        out += short_utf8(b['nameEN']) + short_utf8(b['nameTC'])
        for line in b['lines']:
            out += struct.pack('<H', len(line))
            for p in line:
                out += struct.pack('<3i', cm(p[0]), cm(p[1]), cm(p[2]))
    for m in landings:
        out += struct.pack('<IBBh4i', m['bridge'], m['kind'], 0, int(round(m['heading'] * 10)) % 3600,
                           cm(m['e']), cm(m['n']), cm(m['top']), cm(m['foot']))
    return bytes(out)


def read_footbridges(data):
    """`write_footbridges`'s bytes back, in metres."""
    try:
        return _read_footbridges(data)
    except (struct.error, IndexError, UnicodeDecodeError, KeyError) as error:
        raise ValueError(f'truncated or damaged: {error}') from error


def _read_footbridges(data):
    magic, version, _, *rest = struct.unpack_from('<4sHH4i4I', data, 0)
    if magic != MAGIC or version != VERSION:
        raise ValueError('not a footbridges file of version 1')
    box, (bridge_count, landing_count, vertex_count, _) = rest[:4], rest[4:]
    at = struct.calcsize('<4sHH4i4I')
    bridges, landings = [], []

    def name():
        nonlocal at
        size = data[at]
        value = data[at + 1:at + 1 + size].decode('utf-8')
        at += 1 + size
        return value
    for _ in range(bridge_count):
        category, corridor, line_count, width, rise, length = struct.unpack_from('<BBHHhI', data, at)
        at += struct.calcsize('<BBHHhI')
        bridge = {'category': category, 'corridor': corridor, 'width': width / 10,
                  'rise': None if rise == UNKNOWN_RISE else rise / 10, 'length': length / 10,
                  'nameEN': name(), 'nameTC': name(), 'lines': []}
        for _ in range(line_count):
            (count,) = struct.unpack_from('<H', data, at)
            at += 2
            line = []
            for _ in range(count):
                e, n, z = struct.unpack_from('<3i', data, at)
                at += 12
                line.append([e / 100, n / 100, z / 100])
            bridge['lines'].append(line)
        bridges.append(bridge)
    for _ in range(landing_count):
        bridge, kind, _, heading, e, n, top, foot = struct.unpack_from('<IBBh4i', data, at)
        at += struct.calcsize('<IBBh4i')
        landings.append({'bridge': bridge, 'kind': kind, 'heading': heading / 10, 'e': e / 100, 'n': n / 100,
                         'top': top / 100, 'foot': foot / 100})
    if at != len(data):
        raise ValueError(f'{len(data) - at} bytes left over')
    if sum(len(line) for b in bridges for line in b['lines']) != vertex_count:
        raise ValueError('vertex count does not match')
    return {'version': version, 'box': [v / 100 for v in box], 'bridges': bridges, 'landings': landings}


def report(bridges, landings, stats, data, crs, bounds):
    keys = ['none'] + [c[0] for c in CORRIDORS]
    corridors = {}
    for b in bridges:
        entry = corridors.setdefault(keys[b['corridor']], {'bridges': 0, 'lengthMetres': 0.0})
        entry['bridges'] += 1
        entry['lengthMetres'] = round(entry['lengthMetres'] + b['length'], 1)
    header = read_footbridges(data)
    return {
        'dataset': DATASET, 'format': {'magic': MAGIC.decode(), 'version': VERSION},
        'inputCrs': 'EPSG:' + crs if crs != 'auto' else 'auto', 'bounds': list(bounds) if bounds else None,
        'box': header['box'], 'bridges': len(bridges), 'landings': len(landings),
        'vertices': sum(len(line) for b in bridges for line in b['lines']),
        'byCategory': {name: sum(1 for b in bridges if b['category'] == k) for k, name in enumerate(CATEGORIES)},
        'byLandingKind': {str(k): sum(1 for m in landings if m['kind'] == k) for k in sorted(LANDING_KINDS)},
        'byCorridor': dict(sorted(corridors.items())),
        'lengthMetres': round(sum(b['length'] for b in bridges), 1),
        'riseUnknown': sum(1 for b in bridges if b['rise'] is None),
        'lines': {k: stats[k] for k in ('segments', 'footbridgeLines', 'elevatedWalkwayLines', 'groundLines')},
        'dropped': dict(sorted(stats['dropped'].items())),
        'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(),
    }


def checks(bridges):
    """The whole-of-Hong-Kong checks (`--check-hk`): a deck 10-13 m over
    the Principal Datum at Exchange Square, and fewer bridges in Tsim Sha
    Tsui (its subways) than in Tsuen Wan."""
    failed = []
    exchange = [b for b in bridges if any(834_200 <= p[0] <= 834_350 and 816_100 <= p[1] <= 816_250
                                          for line in b['lines'] for p in line)]
    if not any(10 <= median([p[2] for line in b['lines'] for p in line]) <= 13 for b in exchange):
        failed.append('Exchange Square: no bridge with its deck 10-13 m over the Principal Datum')
    keys = [c[0] for c in CORRIDORS]
    tst = sum(1 for b in bridges if b['corridor'] == keys.index('tsim-sha-tsui') + 1)
    tw = sum(1 for b in bridges if b['corridor'] == keys.index('tsuen-wan') + 1)
    if not tst < tw:
        failed.append(f'Tsim Sha Tsui has {tst} bridges, Tsuen Wan {tw}: expected fewer in Tsim Sha Tsui')
    return failed


# --- fetching ------------------------------------------------------------

def fetch_pages(layer, where, out_fields, bounds=None, return_z=False, out_sr=2326, page=3000, opener=None):
    """Every feature of an ArcGIS FeatureServer layer matching `where`, by
    pages of `OBJECTID>last` (the portal's order), as Esri JSON features."""
    opener = opener or (lambda url: json.load(urllib.request.urlopen(url, timeout=180)))
    last, features = 0, []
    while True:
        query = {'where': f'OBJECTID>{last} AND ({where})', 'outFields': ','.join(out_fields), 'f': 'json',
                 'outSR': out_sr, 'resultRecordCount': page, 'orderByFields': 'OBJECTID', 'geometryPrecision': 2}
        if return_z:
            query['returnZ'] = 'true'
        if bounds:
            query.update({'geometry': ','.join(f'{v:.2f}' for v in bounds), 'geometryType': 'esriGeometryEnvelope',
                          'inSR': 2326, 'spatialRel': 'esriSpatialRelIntersects'})
        url = layer + '?' + urllib.parse.urlencode(query)
        for _ in range(6):
            try:
                answer = opener(url)
                if 'features' in answer:
                    break
            except Exception as error:  # the portal drops a page now and then
                print('retry', error, file=sys.stderr)
                time.sleep(5)
        else:
            raise SystemExit('The portal did not answer.')
        if not answer['features']:
            return features
        for feature in answer['features']:
            last = max(last, int(feature['attributes']['OBJECTID']))
        features.extend(answer['features'])
        print(len(features), file=sys.stderr, flush=True)


def fetch(bounds=None, opener=None):
    kinds = sorted({FOOTWAY, FOOTBRIDGE} | LANDING_KINDS | GROUND_KINDS)
    where = (f'Enabled=1 AND FloorID IS NULL AND ((Location=1 AND FeatureType IN ({",".join(map(str, kinds))})) '
             f'OR (Location=2 AND FeatureType=2))')
    features = fetch_pages(LAYER, where, FIELDS, bounds, return_z=True, opener=opener)
    return {'type': 'FeatureCollection', 'crs': {'type': 'name', 'properties': {'name': 'EPSG:2326'}},
            'features': [esri_to_geojson(f) for f in features]}


def write_json(path, value):
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(value, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write('\n')


def main(argv=None):
    parser = argparse.ArgumentParser(description='Hong Kong footbridges and elevated walkways (decision 1459).')
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--in-geojson', help='a GeoJSON (or Esri JSON) FeatureCollection of the 3D Pedestrian Network')
    source.add_argument('--fetch', action='store_true', help='page the layer from the CSDI Portal FeatureServer')
    parser.add_argument('--save-geojson', help='with --fetch: keep what was fetched as GeoJSON (EPSG:2326)')
    parser.add_argument('--out', required=True, help='the footbridges.dat to write')
    parser.add_argument('--json-report', help='the counts, box, size and SHA-256 as JSON')
    parser.add_argument('--bounds', help='W,S,E,N in HK1980 metres or WGS 84 degrees')
    parser.add_argument('--in-crs', choices=('auto', '2326', '4326'), default='auto')
    parser.add_argument('--width', type=float, default=WIDTH, help='deck width in metres (the layer has none)')
    parser.add_argument('--outdoor-only', action='store_true', help='leave out the indoor (enclosed) footbridges')
    parser.add_argument('--check-hk', action='store_true', help="the whole of Hong Kong's checks (`checks`)")
    args = parser.parse_args(argv)
    try:
        bounds = parse_bounds(args.bounds)
    except ValueError as error:
        parser.error(str(error))
    if args.fetch:
        document = fetch(bounds)
        if args.save_geojson:
            write_json(args.save_geojson, document)
    else:
        document = load_document(args.in_geojson)
    crs = crs_of(document, args.in_crs)
    segments, dropped = segments_from(document, crs, bounds)
    bridges, landings, stats = build(segments, outdoor_only=args.outdoor_only, width=args.width)
    for reason, count in dropped.items():
        stats['dropped'][reason] = stats['dropped'].get(reason, 0) + count
    data = write_footbridges(bridges, landings)
    with open(args.out, 'wb') as f:
        f.write(data)
    summary = report(bridges, landings, stats, data, crs, bounds)
    summary['features'] = len(document.get('features') or [])
    if args.json_report:
        write_json(args.json_report, summary)
    print(f"{args.out}: {summary['bridges']} bridges ({summary['byCategory']}), {summary['landings']} landings, "
          f"{summary['lengthMetres']} m, {len(data)} bytes")
    if args.check_hk:
        failed = checks(bridges)
        if failed:
            sys.exit('; '.join(failed))
    return summary


if __name__ == '__main__':
    main()
