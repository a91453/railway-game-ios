#!/usr/bin/env python3
"""Check Japan's landmarks and station buildings against PLATEAU's LOD1
outlines (decision 1411): size, bearing, where the middle stands, height.

    python3 -I tools/jp-plateau/audit_lod1_footprints.py inspect fukuoka-tower --cache /tmp/plateau
    python3 -I tools/jp-plateau/audit_lod1_footprints.py audit --cache /tmp/plateau --out /tmp/plateau/out

PLATEAU (国土交通省 Project PLATEAU) gives every building of a town that
has it a box, LOD1: its outline pushed up to its measured height. A box is
not a model, and is never drawn as one or as a far model; it is a ruler.
A landmark modelled from photographs and OpenStreetMap, in a square that
has only LOD1, is laid over PLATEAU's outline here:

- the model's footprint (every triangle of its near model, from above)
  and PLATEAU's outlines, as two pictures of half-metre squares;
- how much they overlap (the squares in both over the squares in either);
- the turn and the move that would make them overlap most, the model
  turned about its own middle;
- each one's box east and north, the narrowest rectangle round it and
  the bearing of that rectangle's long side;
- the model's height beside PLATEAU's measured height
  (`bldg:measuredHeight`) and the box's own (its top less its foot).

`inspect` lists PLATEAU's buildings under and round one landmark, to
choose which of them are the landmark; `audit` measures every landmark of
`lod1_targets.json` and writes `lod1_audit.tsv`, `.json` and `.md`.

The towns' files are found in PLATEAU's catalogue
(https://api.plateau.reearth.io/datacatalog/citygml/<town>), which names
one CityGML file a third-order mesh square (about 1 km) with the finest
LOD in it: only those squares are read, never a town's whole archive, and
`--cache` keeps them, so a second run reads nothing from the network
(`--offline` refuses to).

A landmark's place and size are read from its registration
(`Sources/GamePresentation`), its model from its mesh file
(`Sources/Map3DMeshData`) or its pack, as the game reads them.

Licence: PLATEAU's data are under MLIT's terms of use, compatible with
CC BY 4.0 (https://www.mlit.go.jp/plateau/site-policy/); credit
「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成. This tool
writes measurements only; no PLATEAU geometry goes into the game.
"""

import argparse
import gzip
import json
import math
import os
import re
import struct
import sys
import urllib.request
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'meshpack'))
import meshpack  # noqa: E402

CITYGML = 'https://api.plateau.reearth.io/datacatalog/citygml/'
TARGETS = os.path.join(HERE, 'lod1_targets.json')

# The picture's square (metres), and how far the fit looks.
CELL = 0.5
SHIFT_REACH = 20.0
TURN_REACH = 8.0
# Beyond these a landmark is listed for correction: its middle, its box and
# its bearing (the bearing only of an outline long enough to have one).
CENTRE_LIMIT = 3.0
SIZE_LIMIT = 0.03
BEARING_LIMIT = 3.0
LONG_ENOUGH = 1.15
# PLATEAU's outlines under less than this share of the model say nothing of
# the whole model (it was built after the survey, or stands over a road).
COVER_LEAST = 0.25
# Another building counts as reached over from this much of it (m²).
OTHER_LEAST = 5.0
# A move or a turn is asked for only when it adds this much to the overlap:
# a model that lies wholly inside PLATEAU's outline, or wholly over it,
# overlaps it as much wherever it stands.
GAIN_LEAST = 0.02
# A shorter move is asked for too, from this far, when it adds this much:
# the two outlines are then one shape, one beside the other.
CLEAR_MOVE = 2.0
CLEAR_GAIN = 0.10
# The model's crown: its points in this share of its height from its top.
CROWN = 0.1

# GRS80.
_A = 6378137.0
_F = 1.0 / 298.257222101
_E2 = _F * (2.0 - _F)


# Where: degrees, metres and mesh squares.

def metres_per_degree(latitude):
    """(metres a degree of latitude, metres a degree of longitude) at `latitude`."""
    s = math.sin(math.radians(latitude))
    d = 1.0 - _E2 * s * s
    return (math.radians(1.0) * _A * (1.0 - _E2) / (d * math.sqrt(d)),
            math.radians(1.0) * _A / math.sqrt(d) * math.cos(math.radians(latitude)))


def mesh3(latitude, longitude):
    """JIS X 0410's third-order mesh square (8 digits, 30″ by 45″) of a place."""
    row, column = math.floor(latitude * 120.0 + 1e-11), math.floor((longitude - 100.0) * 80.0 + 1e-11)
    p, rest = divmod(row, 80)
    q, r = divmod(rest, 10)
    u, rest = divmod(column, 80)
    v, w = divmod(rest, 10)
    return f'{p:02d}{u:02d}{q}{v}{r}{w}'


def mesh3_bounds(code):
    """(south, north, west, east) of a third-order mesh square, degrees."""
    row = int(code[0:2]) * 80 + int(code[4]) * 10 + int(code[6])
    column = int(code[2:4]) * 80 + int(code[5]) * 10 + int(code[7])
    return row / 120.0, (row + 1) / 120.0, 100.0 + column / 80.0, 100.0 + (column + 1) / 80.0


def meshes_round(latitude, longitude, reach):
    """The mesh squares within `reach` metres of a place, its own first."""
    north, east = metres_per_degree(latitude)
    own = mesh3(latitude, longitude)
    found = {own}
    for dy in (-reach, 0.0, reach):
        for dx in (-reach, 0.0, reach):
            found.add(mesh3(latitude + dy / north, longitude + dx / east))
    return [own] + sorted(found - {own})


# PLATEAU's CityGML.

_BUILDING = re.compile(r'<bldg:Building gml:id="([^"]+)"')
_POLYGON = re.compile(r'<gml:Polygon[^>]*>(.*?)</gml:Polygon>', re.S)
_RING = re.compile(r'<gml:(exterior|interior)>.*?<gml:posList[^>]*>(.*?)</gml:posList>', re.S)
_POSLIST = re.compile(r'<gml:posList[^>]*>(.*?)</gml:posList>', re.S)
_NAME = re.compile(r'<gml:name>([^<]*)</gml:name>')
_HEIGHT = re.compile(r'<bldg:measuredHeight[^>]*>([^<]*)</bldg:measuredHeight>')


def _blocks(text, tag):
    """The text inside each `<bldg:tag>…</bldg:tag>` of `text`."""
    out, at, opening, closing = [], 0, f'<bldg:{tag}>', f'</bldg:{tag}>'
    while True:
        start = text.find(opening, at)
        if start < 0:
            return out
        end = text.find(closing, start)
        if end < 0:
            return out
        out.append(text[start + len(opening):end])
        at = end + len(closing)


def _rings(text):
    """[[outer, holes...]] of the gml:Polygons in `text`, each ring
    (longitude, latitude, height) without its closing point."""
    out = []
    for polygon in _POLYGON.findall(text):
        rings = []
        for _, positions in _RING.findall(polygon):
            numbers = [float(v) for v in positions.split()]
            ring = [(numbers[i + 1], numbers[i], numbers[i + 2]) for i in range(0, len(numbers) - 2, 3)]
            if len(ring) > 1 and ring[0] == ring[-1]:
                ring.pop()
            if len(ring) >= 3:
                rings.append(ring)
        if rings:
            out.append(rings)
    return out


def _heights(blocks):
    """(lowest, highest) of the heights in `blocks`' posLists, or None."""
    low, high = math.inf, -math.inf
    for block in blocks:
        for positions in _POSLIST.findall(block):
            numbers = positions.split()
            for i in range(2, len(numbers), 3):
                z = float(numbers[i])
                low, high = min(low, z), max(high, z)
    return (low, high) if low <= high else None


def buildings(text):
    """PLATEAU's buildings of a CityGML file, its parts counted with it:

    id, names, measured (bldg:measuredHeight, the tallest part's, or None),
    outline ([[outer, holes...]] of (longitude, latitude): its roof edge,
    else its footprint, else the level faces at its LOD1 solid's foot),
    lod1 and lod2 ((foot, top) heights of that LOD's geometry, or None),
    lod3 (whether it has any).
    """
    marks = [(m.start(), m.group(1)) for m in _BUILDING.finditer(text)]
    out = []
    for number, (start, name) in enumerate(marks):
        end = text.find('</bldg:Building>', start)
        stop = marks[number + 1][0] if number + 1 < len(marks) else len(text)
        block = text[start:stop if end < 0 or end > stop else end]
        solid = _blocks(block, 'lod1Solid')
        outline = []
        for tag in ('lod0RoofEdge', 'lod0FootPrint'):
            outline = [p for part in _blocks(block, tag) for p in _rings(part)]
            if outline:
                break
        lod1 = _heights(solid)
        if not outline and lod1:
            for part in solid:
                level = [p for p in _rings(part)
                         if max(z for _, _, z in p[0]) - min(z for _, _, z in p[0]) < 0.01]
                foot = min((p[0][0][2] for p in level), default=None)
                outline += [p for p in level if abs(p[0][0][2] - foot) < 0.01]
        heights = [float(v) for v in _HEIGHT.findall(block) if v.strip() and float(v) > -9000]
        lod2 = _heights(_blocks(block, 'lod2MultiSurface') + _blocks(block, 'lod2Solid'))
        out.append({
            'id': name,
            'names': list(dict.fromkeys(n.strip() for n in _NAME.findall(block) if n.strip())),
            'measured': max(heights) if heights else None,
            'outline': [[[(lon, lat) for lon, lat, _ in ring] for ring in polygon] for polygon in outline],
            'lod1': lod1,
            'lod2': lod2,
            'lod3': '<bldg:lod3' in block,
        })
    return out


# The game's landmark.

def _source_with(folder, needle):
    for name in sorted(os.listdir(folder)):
        if name.endswith('.swift'):
            path = os.path.join(folder, name)
            with open(path, encoding='utf-8') as f:
                text = f.read()
            if needle in text:
                return path, text
    raise KeyError(f'{needle} is in no Swift file of {folder}')


def registration(text, name):
    """A landmark's registration in its Swift source: latitude, longitude,
    size (east, north, up), sink."""
    start = text.find(f'id: "{name}"')
    if start < 0:
        raise KeyError(name)
    end = text.find('id: "', start + 1)
    block = text[start:end if end > 0 else len(text)]
    place = re.search(r'latitude:\s*(-?[\d.]+),\s*longitude:\s*(-?[\d.]+)', block)
    size = re.search(r'size:\s*\(\s*(-?[\d.]+),\s*(-?[\d.]+),\s*(-?[\d.]+)\s*\)', block)
    sink = re.search(r'\bsink:\s*(-?[\d.]+)', block)
    if not place or not size:
        raise ValueError(f'{name}: its registration has no place or no size')
    return {'latitude': float(place.group(1)), 'longitude': float(place.group(2)),
            'size': tuple(float(size.group(i)) for i in (1, 2, 3)), 'sink': float(sink.group(1)) if sink else 0.0}


def _mesh(root, name):
    """The bytes of the mesh `name`, in whichever enum has it: from a pack
    (decision 2374), else from a Swift file."""
    folder = os.path.join(root, 'Sources', 'Map3DMeshData')
    packs = os.path.join(folder, 'Packs')
    for file in sorted(os.listdir(packs)) if os.path.isdir(packs) else ():
        if file.endswith('.m3mp'):
            if name in meshpack.read_pack(os.path.join(packs, file), verify=False):
                path = os.path.join(folder, file[:-len('.m3mp')] + '.swift')
                break
    else:
        path, _ = _source_with(folder, f'"{name}": """')
    return meshpack.load_mesh_file(path)[name]


def decoded_model(data):
    """A landmark's encoded near model: its points (metres east, north and
    up of its middle) and its triangles (three indices)."""
    count = struct.unpack_from('<H', data, 0)[0]
    points = [tuple(v / 100.0 for v in struct.unpack_from('<hhH', data, 2 + 6 * i)) for i in range(count)]
    at = 2 + 6 * count
    triangles = [struct.unpack_from('<HHH', data, at + 2 + 7 * i) for i in range(struct.unpack_from('<H', data, at)[0])]
    return points, triangles


def landmark(name, root=ROOT):
    """A landmark as the game has it: its registration and its near model."""
    _, source = _source_with(os.path.join(root, 'Sources', 'GamePresentation'), f'id: "{name}"')
    points, triangles = decoded_model(_mesh(root, name))
    return dict(registration(source, name), points=points, triangles=triangles)


# Outlines: hulls, rectangles, pictures.

def hull(points):
    """The convex hull of (x, y) points, anticlockwise."""
    points = sorted(set(points))
    if len(points) < 3:
        return points

    def half(sequence):
        out = []
        for p in sequence:
            while len(out) >= 2 and ((out[-1][0] - out[-2][0]) * (p[1] - out[-2][1])
                                     - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0])) <= 0:
                out.pop()
            out.append(p)
        return out[:-1]
    return half(points) + half(reversed(points))


def narrowest_rectangle(points):
    """The rectangle of least area round (east, north) points, one side
    along an edge of their hull: its middle, its long and short sides
    (metres) and its long side's bearing (degrees clockwise of north, 0 to
    180), or None for fewer than three points."""
    ring = hull(points)
    if len(ring) < 3:
        return None
    best = None
    for i in range(len(ring)):
        (ax, ay), (bx, by) = ring[i], ring[(i + 1) % len(ring)]
        length = math.hypot(bx - ax, by - ay)
        if length < 1e-6:
            continue
        ux, uy = (bx - ax) / length, (by - ay) / length
        us = [x * ux + y * uy for x, y in ring]
        vs = [-x * uy + y * ux for x, y in ring]
        area = (max(us) - min(us)) * (max(vs) - min(vs))
        if best is None or area < best[0]:
            best = (area, ux, uy, min(us), max(us), min(vs), max(vs))
    if best is None:
        return None
    _, ux, uy, u0, u1, v0, v1 = best
    cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
    long_, short = u1 - u0, v1 - v0
    if long_ < short:
        long_, short, ux, uy = short, long_, -uy, ux
    return {'centre': (cu * best[1] - cv * best[2], cu * best[2] + cv * best[1]), 'long': long_, 'short': short,
            'bearing': math.degrees(math.atan2(ux, uy)) % 180.0}


def bearing_between(a, b, period=180.0):
    """b less a, the bearings of two undirected sides, within half a period."""
    return (b - a + period / 2) % period - period / 2


def box(points):
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    return min(xs), min(ys), max(xs), max(ys)


def ring_area(ring):
    return abs(sum(ring[i][0] * ring[(i + 1) % len(ring)][1] - ring[(i + 1) % len(ring)][0] * ring[i][1]
                   for i in range(len(ring)))) / 2


class Picture:
    """Squares of `CELL` metres, a row an integer whose bits are its
    squares: a square is in when its middle is inside."""

    def __init__(self, west, south, columns, rows):
        self.west, self.south, self.columns, self.rows = west, south, columns, rows
        self.bits = [0] * rows

    def _span(self, row, x0, x1):
        first = max(0, math.ceil((x0 - self.west) / CELL - 0.5))
        last = min(self.columns - 1, math.floor((x1 - self.west) / CELL - 0.5))
        if first <= last:
            self.bits[row] |= ((1 << (last - first + 1)) - 1) << first

    def _rows(self, y0, y1):
        first = max(0, math.ceil((y0 - self.south) / CELL - 0.5))
        last = min(self.rows - 1, math.floor((y1 - self.south) / CELL - 0.5))
        return range(first, last + 1)

    def add_triangle(self, a, b, c):
        for row in self._rows(min(a[1], b[1], c[1]), max(a[1], b[1], c[1])):
            y = self.south + (row + 0.5) * CELL
            xs = []
            for (px, py), (qx, qy) in ((a, b), (b, c), (c, a)):
                if py == qy:
                    if py == y:
                        xs += [px, qx]
                elif min(py, qy) <= y <= max(py, qy):
                    xs.append(px + (qx - px) * (y - py) / (qy - py))
            if xs:
                self._span(row, min(xs), max(xs))

    def add_polygon(self, rings):
        """An outer ring and its holes (even-odd)."""
        ys = [y for ring in rings for _, y in ring]
        for row in self._rows(min(ys), max(ys)):
            y = self.south + (row + 0.5) * CELL
            xs = []
            for ring in rings:
                for i in range(len(ring)):
                    (px, py), (qx, qy) = ring[i], ring[(i + 1) % len(ring)]
                    if (py <= y) != (qy <= y):
                        xs.append(px + (qx - px) * (y - py) / (qy - py))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                self._span(row, xs[i], xs[i + 1])

    def count(self):
        return sum(bits.bit_count() for bits in self.bits)

    def like(self):
        """An empty picture of the same frame."""
        return Picture(self.west, self.south, self.columns, self.rows)

    def holds(self, x, y):
        column, row = math.floor((x - self.west) / CELL), math.floor((y - self.south) / CELL)
        return 0 <= row < self.rows and 0 <= column < self.columns and bool(self.bits[row] >> column & 1)

    def grown(self, metres):
        """The picture with every square within `metres` east or north of
        one of its own."""
        cells, out, whole = round(metres / CELL), self.like(), (1 << self.columns) - 1
        wide = []
        for bits in self.bits:
            for _ in range(cells):
                bits |= bits << 1 | bits >> 1
            wide.append(bits & whole)
        for _ in range(cells):
            wide = [wide[i] | (wide[i - 1] if i else 0) | (wide[i + 1] if i + 1 < self.rows else 0) for i in range(self.rows)]
        out.bits = wide
        return out

    def area(self):
        return self.count() * CELL * CELL

    def overlap(self, other, east=0, north=0):
        """(squares in both, squares in either) with `other` moved `east`
        and `north` squares; both pictures of one frame."""
        both = either = 0
        for row in range(self.rows):
            mine = self.bits[row]
            source = row - north
            theirs = other.bits[source] if 0 <= source < other.rows else 0
            theirs = theirs << east if east >= 0 else theirs >> -east
            both += (mine & theirs).bit_count()
            either += (mine | theirs).bit_count()
        return both, either


def frame(shapes, margin):
    """An empty picture round every (x, y) of `shapes` and `margin` more."""
    west, south, east, north = box([p for shape in shapes for p in shape])
    west, south = math.floor(west - margin), math.floor(south - margin)
    return Picture(west, south, math.ceil((east + margin - west) / CELL), math.ceil((north + margin - south) / CELL))


def turned(point, degrees):
    """A point turned `degrees` clockwise (seen from above) about the origin."""
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    return point[0] * c + point[1] * s, -point[0] * s + point[1] * c


def best_move(model, plateau, reach=SHIFT_REACH):
    """(share, east, north): the move of `model`, metres, that makes it
    overlap `plateau` most (coarse, then to the square), and that share."""
    def share(east, north):
        both, either = plateau.overlap(model, east, north)
        return both / either if either else 0.0
    step, limit = max(1, round(2.0 / CELL)), round(reach / CELL)
    best = max(((share(e, n), -abs(e) - abs(n), e, n) for e in range(-limit, limit + 1, step)
                for n in range(-limit, limit + 1, step)))
    best = max(((share(e, n), -abs(e) - abs(n), e, n) for e in range(best[2] - step, best[2] + step + 1)
                for n in range(best[3] - step, best[3] + step + 1)))
    return best[0], best[2] * CELL, best[3] * CELL


def fit(triangles, outlines, turn_reach=TURN_REACH, shift_reach=SHIFT_REACH):
    """How the model's footprint (triangles of (east, north) points) lies
    on PLATEAU's outlines ([outer, holes...] of (east, north)), and the
    turn about its middle and the move that would make them overlap most.

    PLATEAU is turned the other way instead of the model (its outlines
    are few, the model's triangles many); the move found in that frame is
    turned back."""
    points = [p for t in triangles for p in t]
    rings = [ring for outline in outlines for ring in outline]
    reach = max(math.hypot(*p) for ring in rings for p in ring)
    empty = frame([points, [(-reach, -reach), (reach, reach)]], shift_reach + 2)
    model = Picture(empty.west, empty.south, empty.columns, empty.rows)
    for a, b, c in triangles:
        model.add_triangle(a, b, c)

    def plateau(degrees):
        picture = Picture(empty.west, empty.south, empty.columns, empty.rows)
        for outline in outlines:
            picture.add_polygon([[turned(p, -degrees) for p in ring] for ring in outline])
        return picture

    as_is = plateau(0.0)
    both, either = as_is.overlap(model)
    moved = best_move(model, as_is, shift_reach)
    best = (moved[0], 0.0, moved[1], moved[2])
    for step, around in ((1.0, turn_reach), (0.25, 0.75)):
        middle = best[1]
        count = round(around / step)
        for i in range(-count, count + 1):
            degrees = middle + i * step
            if i == 0:
                continue
            share, east, north = best_move(model, plateau(degrees), shift_reach)
            if share > best[0] + 1e-9:
                best = (share, degrees, east, north)
    east, north = turned((best[2], best[3]), best[1])
    return {
        'model_area': model.area(), 'plateau_area': as_is.area(),
        'overlap': both / either if either else 0.0,
        'model_on_plateau': both / model.count() if model.count() else 0.0,
        'plateau_under_model': both / as_is.count() if as_is.count() else 0.0,
        'moved': {'overlap': moved[0], 'east': moved[1], 'north': moved[2]},
        'fitted': {'overlap': best[0], 'turn': best[1], 'east': east, 'north': north},
    }


# Reading PLATEAU.

def fetch(url, path, offline=False):
    """`url`'s bytes, kept at `path`."""
    if os.path.exists(path):
        with open(path, 'rb') as f:
            return f.read()
    if offline:
        raise FileNotFoundError(f'{path} is not in the cache, and --offline reads nothing else')
    request = urllib.request.Request(url, headers={'Accept-Encoding': 'gzip', 'User-Agent': 'jp-plateau-lod1-audit/1.0'})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=300) as response:
                data = response.read()
                if response.headers.get('Content-Encoding') == 'gzip':
                    data = gzip.decompress(data)
            break
        except OSError:
            if attempt == 3:
                raise
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + '.part', 'wb') as f:
        f.write(data)
    os.replace(path + '.part', path)
    return data


def town(code, cache, offline=False):
    """A town's newest year with buildings in PLATEAU's catalogue: its
    name, year, archive's address and its files by mesh square."""
    catalogue = json.loads(fetch(CITYGML + code, os.path.join(cache, f'catalogue-{code}.json'), offline))
    cities = [c for c in catalogue.get('cities', []) if c.get('files', {}).get('bldg')]
    if not cities:
        raise LookupError(f'PLATEAU has no buildings of {code}')
    city = max(cities, key=lambda c: c['year'])
    return {'code': code, 'name': city.get('cityName', ''), 'year': city['year'], 'archive': city.get('url', ''),
            'files': {f['code']: f for f in city['files']['bldg']}}


def square(found, code, cache, offline=False):
    """PLATEAU's buildings of one mesh square of a town, or [] where the
    town has no file of it."""
    entry = found['files'].get(code)
    if entry is None:
        return []
    path = os.path.join(cache, found['code'], os.path.basename(entry['url']))
    return buildings(fetch(entry['url'], path, offline).decode('utf-8'))


# One landmark.

def local(building, latitude, longitude):
    """A building's outline as (east, north) metres of a place."""
    north, east = metres_per_degree(latitude)
    return [[[((lon - longitude) * east, (lat - latitude) * north) for lon, lat in ring] for ring in polygon]
            for polygon in building['outline']]


def outline_area(outline):
    return sum(ring_area(polygon[0]) - sum(ring_area(hole) for hole in polygon[1:]) for polygon in outline)


def candidates(target, game, cache, offline=False):
    """PLATEAU's buildings round a landmark, each with its outline in the
    landmark's metres, its area and the share of it under the model."""
    found = town(target['town'], cache, offline)
    reach = math.hypot(game['size'][0], game['size'][1]) / 2 + float(target.get('reach', 30.0))
    triangles = [tuple(game['points'][i][:2] for i in t) for t in game['triangles']]
    points = [p for t in triangles for p in t]
    picture = frame([points, [(-reach, -reach), (reach, reach)]], 2)
    for a, b, c in triangles:
        picture.add_triangle(a, b, c)
    out, squares = [], meshes_round(game['latitude'], game['longitude'], reach)
    for code in squares:
        for building in square(found, code, cache, offline):
            outline = local(building, game['latitude'], game['longitude'])
            if not outline:
                continue
            corners = [p for polygon in outline for p in polygon[0]]
            west, south, east, north = box(corners)
            if west > reach or east < -reach or south > reach or north < -reach:
                continue
            own = Picture(picture.west, picture.south, picture.columns, picture.rows)
            for polygon in outline:
                own.add_polygon(polygon)
            both, _ = picture.overlap(own)
            out.append(dict(building, mesh=code, local=outline, area=outline_area(outline),
                            under=both / own.count() if own.count() else 0.0,
                            middle=((west + east) / 2, (south + north) / 2),
                            holds_middle=own.holds(0.0, 0.0)))
    return found, squares, out


def chosen(target, found):
    """The buildings of `found` that are the landmark: those named
    (`ids`, a whole gml:id or its beginning), else those at least
    `under` of whose outline lies under the model (0.5) and no smaller
    than `least` m² (20), else the one its middle stands in."""
    if target.get('ids'):
        return [b for b in found if any(b['id'] == i or b['id'].startswith(i) for i in target['ids'])]
    under, least = float(target.get('under', 0.5)), float(target.get('least', 20.0))
    left_out = target.get('not', [])
    picked = [b for b in found if b['under'] >= under and b['area'] >= least
              and not any(b['id'].startswith(i) for i in left_out)]
    return picked or [b for b in found if b['holds_middle']]


def measure(target, cache, offline=False, root=ROOT, pictures=None):
    """A landmark beside PLATEAU: everything `audit` writes of it (and,
    with `pictures`, a folder, its overlay there)."""
    game = landmark(target['id'], root)
    found, squares, near = candidates(target, game, cache, offline)
    picked = chosen(target, near)
    outlines = [polygon for b in picked for polygon in b['local']]
    triangles = [tuple(game['points'][i] for i in t) for t in game['triangles']]
    whole = len(triangles)
    if picked and target.get('near') is not None:
        triangles = close_to(triangles, outlines, float(target['near']))
    points = [p[:2] for t in triangles for p in t] or [p[:2] for p in game['points']]
    west, south, east, north = box(points)
    lods = {code: found['files'][code].get('maxLod') for code in squares if code in found['files']}
    result = {
        'id': label(target),
        'town': found['name'], 'year': found['year'], 'town_code': found['code'], 'archive': found['archive'],
        'part': target.get('part', ''), 'meshes': squares, 'mesh_max_lod': lods,
        'game': {
            'latitude': game['latitude'], 'longitude': game['longitude'], 'size': game['size'], 'sink': game['sink'],
            'height': game['size'][2] - game['sink'], 'triangles': len(triangles), 'triangles_of': whole,
            'box': (east - west, north - south), 'box_middle': ((west + east) / 2, (south + north) / 2),
            'rectangle': narrowest_rectangle(points), 'crown': crown([p for t in triangles for p in t] or game['points']),
        },
        'buildings': [{'id': b['id'], 'mesh': b['mesh'], 'names': b['names'], 'measured': b['measured'],
                       'lod1': b['lod1'], 'lod2': b['lod2'], 'lod3': b['lod3'], 'area': round(b['area'], 1),
                       'under': round(b['under'], 3)} for b in picked],
    }
    if not picked or result['game']['rectangle'] is None or not triangles:
        result['verdict'] = 'PLATEAU has no building here' + ('; known: ' + target['known'] if target.get('known') else '')
        if pictures:
            overlay(os.path.join(pictures, label(target).replace('/', '-') + '.png'),
                    [tuple(p[:2] for p in t) for t in triangles], [], [polygon for b in near for polygon in b['local']])
        return result
    corners = [p for polygon in outlines for p in polygon[0]]
    pw, ps, pe, pn = box(corners)
    measured = [b['measured'] for b in picked if b['measured'] is not None]
    lod2 = [b['lod2'] for b in picked if b['lod2']]
    result['plateau'] = {
        'box': (pe - pw, pn - ps), 'box_middle': ((pw + pe) / 2, (ps + pn) / 2),
        'latitude': game['latitude'] + (ps + pn) / 2 / metres_per_degree(game['latitude'])[0],
        'longitude': game['longitude'] + (pw + pe) / 2 / metres_per_degree(game['latitude'])[1],
        'rectangle': narrowest_rectangle(corners),
        'measured': max(measured) if measured else None,
        'lod1_tallest': max((b['lod1'][1] - b['lod1'][0] for b in picked if b['lod1']), default=None),
        'lod1_foot': min((b['lod1'][0] for b in picked if b['lod1']), default=None),
        'lod2_buildings': len(lod2),
        'lod2_tallest': max((high - low for low, high in lod2), default=None),
        'area': sum(b['area'] for b in picked),
    }
    top = top_over([p for t in triangles for p in t], outlines)
    result['game']['top_over_plateau'] = top - game['sink'] if top is not None else None
    others = [b for b in near if b not in picked]
    result['others'] = [{'id': b['id'], 'names': b['names'], 'area': round(b['area'], 1), 'under': round(b['under'], 3),
                         'reached': round(b['under'] * b['area'], 1)} for b in others if b['under'] * b['area'] >= OTHER_LEAST]
    flat = [tuple(p[:2] for p in t) for t in triangles]
    result['fit'] = fit(flat, outlines)
    result['difference'] = differences(result)
    result['verdict'] = verdict(result) + ('; known: ' + target['known'] if target.get('known') else '')
    if pictures:
        overlay(os.path.join(pictures, label(target).replace('/', '-') + '.png'), flat, outlines,
                [polygon for b in others for polygon in b['local']])
    return result


def close_to(triangles, outlines, metres):
    """The model's triangles whose middle is within `metres` (east or
    north) of PLATEAU's outlines: the part of a model that PLATEAU has a
    building of, when the rest (a row of torii, the towers beside a
    station's roof) is no part of that building."""
    corners = [p for polygon in outlines for p in polygon[0]]
    picture = frame([corners], metres + 2)
    for polygon in outlines:
        picture.add_polygon(polygon)
    picture = picture.grown(metres)
    return [t for t in triangles if picture.holds(sum(p[0] for p in t) / 3, sum(p[1] for p in t) / 3)]


def crown(points):
    """The middle (east, north) of the box round the model's highest
    points, those within `CROWN` of its height from its top: its ridge,
    its spire, its mast. A roof's ridge or a tower's top stands where the
    real one does even when the model's eaves, stage or steps reach
    further than PLATEAU's outline, or less far."""
    top = max(p[2] for p in points)
    west, south, east, north = box([p[:2] for p in points if p[2] >= top * (1 - CROWN)])
    return (west + east) / 2, (south + north) / 2


def top_over(points, outlines):
    """The highest of the model's points that stand over PLATEAU's
    outlines (metres over the model's foot), or None when none does: the
    model's height where PLATEAU measured, whatever stands beside it."""
    corners = [p for polygon in outlines for p in polygon[0]]
    picture = frame([corners], 2)
    for polygon in outlines:
        picture.add_polygon(polygon)
    # A wall that stands on the outline itself is over it.
    picture = picture.grown(CELL)
    inside = [z for x, y, z in points if picture.holds(x, y)]
    return max(inside) if inside else None


def overlay(path, triangles, outlines, others):
    """A picture of the model over PLATEAU, north up, a square of `CELL`
    a pixel: the model alone blue, PLATEAU's chosen outlines alone red,
    both purple, PLATEAU's other buildings grey; a PNG written with the
    standard library only."""
    points = [p for t in triangles for p in t] + [p for polygon in outlines for p in polygon[0]]
    west, south, east, north = box(points)
    model = frame([points], 12)
    plateau, rest = model.like(), model.like()
    for a, b, c in triangles:
        model.add_triangle(a, b, c)
    for polygon in outlines:
        plateau.add_polygon(polygon)
    for polygon in others:
        w, s, e, n = box(polygon[0])
        if e >= west - 12 and w <= east + 12 and n >= south - 12 and s <= north + 12:
            rest.add_polygon(polygon)
    colours = {0: (255, 255, 255), 1: (70, 120, 220), 2: (225, 80, 70), 3: (125, 60, 150), 4: (190, 190, 190)}
    rows = []
    for row in range(model.rows - 1, -1, -1):
        line = bytearray(b'\x00')
        m, p, r = model.bits[row], plateau.bits[row], rest.bits[row]
        for column in range(model.columns):
            kind = (m >> column & 1) | (p >> column & 1) << 1
            if not kind and r >> column & 1:
                kind = 4
            elif kind == 1 and r >> column & 1:
                line += bytes((40, 60, 110))
                continue
            line += bytes(colours[kind])
        rows.append(bytes(line))

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', model.columns, model.rows, 8, 2, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(b''.join(rows), 9)) + chunk(b'IEND', b''))


def differences(result):
    game, plateau = result['game'], result['plateau']
    east, north = game['box'][0] - plateau['box'][0], game['box'][1] - plateau['box'][1]
    centre = (plateau['box_middle'][0] - game['box_middle'][0], plateau['box_middle'][1] - game['box_middle'][1])
    a, b = game['rectangle'], plateau['rectangle']
    period = 180.0 if all(r['long'] >= LONG_ENOUGH * r['short'] for r in (a, b)) else 90.0
    height = game['height']
    return {
        'box_east': east, 'box_north': north,
        'box_east_share': east / plateau['box'][0], 'box_north_share': north / plateau['box'][1],
        'middle_east': centre[0], 'middle_north': centre[1], 'middle': math.hypot(*centre),
        'crown_east': plateau['box_middle'][0] - game['crown'][0], 'crown_north': plateau['box_middle'][1] - game['crown'][1],
        'bearing': bearing_between(b['bearing'], a['bearing'], period), 'bearing_period': period,
        'long': a['long'] - b['long'], 'short': a['short'] - b['short'],
        'height_measured': height - plateau['measured'] if plateau['measured'] is not None else None,
        'height_lod1': height - plateau['lod1_tallest'] if plateau['lod1_tallest'] is not None else None,
    }


def verdict(result):
    """What to say of a landmark: which of its box, middle and bearing are
    beyond the limits, from the boxes and from the best overlap alike."""
    d, f = result['difference'], result['fit']
    if f['model_on_plateau'] < COVER_LEAST:
        return "not comparable: PLATEAU's outlines lie under less than a quarter of the model"
    over = []
    if max(abs(d['box_east_share']), abs(d['box_north_share'])) > SIZE_LIMIT:
        over.append('box')
    if d['middle'] > CENTRE_LIMIT:
        over.append('middle')
    if abs(d['bearing']) > BEARING_LIMIT:
        over.append('bearing')
    fitted = []
    far, gain = math.hypot(f['moved']['east'], f['moved']['north']), f['moved']['overlap'] - f['overlap']
    if (far > CENTRE_LIMIT and gain >= GAIN_LEAST) or (far >= CLEAR_MOVE and gain >= CLEAR_GAIN):
        fitted.append('move')
    if abs(f['fitted']['turn']) > BEARING_LIMIT and f['fitted']['overlap'] - f['moved']['overlap'] >= GAIN_LEAST:
        fitted.append('turn')
    if not over and not fitted:
        return 'within limits'
    if not fitted:
        return 'boxes differ (' + ', '.join(over) + '), best overlap asks no move or turn'
    return 'beyond limits: ' + ', '.join(over + ['best overlap asks a ' + w for w in fitted])


# What it writes.

def _f(value, digits=2, signed=False):
    if value is None:
        return ''
    return f'{value:+.{digits}f}' if signed else f'{value:.{digits}f}'


COLUMNS = ('id', 'town', 'year', 'meshes', 'mesh_max_lod', 'plateau_buildings', 'plateau_lod2_buildings',
           'game_box_e', 'game_box_n', 'game_height', 'plateau_box_e', 'plateau_box_n', 'plateau_measured_height',
           'plateau_lod1_height', 'plateau_lod2_height', 'box_e_diff', 'box_n_diff', 'box_e_diff_pct', 'box_n_diff_pct',
           'middle_e', 'middle_n', 'middle_dist', 'crown_to_plateau_middle_e', 'crown_to_plateau_middle_n', 'game_bearing', 'plateau_bearing', 'bearing_diff',
           'game_long', 'game_short', 'plateau_long', 'plateau_short',
           'overlap', 'model_on_plateau', 'plateau_under_model', 'best_move_e', 'best_move_n', 'best_move_overlap',
           'best_turn', 'best_turn_move_e', 'best_turn_move_n', 'best_turn_overlap', 'height_diff_measured',
           'game_top_over_plateau', 'others_reached_over', 'plateau_latitude', 'plateau_longitude', 'verdict')


def row(result):
    game = result['game']
    out = {'id': result['id'], 'town': result['town'], 'year': str(result['year']), 'meshes': ' '.join(result['meshes']),
           'mesh_max_lod': ' '.join(f'{k}:{v}' for k, v in result['mesh_max_lod'].items()),
           'plateau_buildings': str(len(result['buildings'])),
           'game_box_e': _f(game['box'][0]), 'game_box_n': _f(game['box'][1]), 'game_height': _f(game['height']),
           'game_bearing': _f(game['rectangle']['bearing'], 1), 'game_long': _f(game['rectangle']['long']),
           'game_short': _f(game['rectangle']['short']), 'verdict': result['verdict']}
    if 'plateau' in result:
        p, d, f = result['plateau'], result['difference'], result['fit']
        out.update({
            'plateau_lod2_buildings': str(p['lod2_buildings']),
            'plateau_box_e': _f(p['box'][0]), 'plateau_box_n': _f(p['box'][1]),
            'plateau_measured_height': _f(p['measured']), 'plateau_lod1_height': _f(p['lod1_tallest']),
            'plateau_lod2_height': _f(p['lod2_tallest']),
            'box_e_diff': _f(d['box_east'], 2, True), 'box_n_diff': _f(d['box_north'], 2, True),
            'box_e_diff_pct': _f(d['box_east_share'] * 100, 1, True), 'box_n_diff_pct': _f(d['box_north_share'] * 100, 1, True),
            'middle_e': _f(d['middle_east'], 2, True), 'middle_n': _f(d['middle_north'], 2, True), 'middle_dist': _f(d['middle']),
            'crown_to_plateau_middle_e': _f(d['crown_east'], 2, True), 'crown_to_plateau_middle_n': _f(d['crown_north'], 2, True),
            'plateau_bearing': _f(p['rectangle']['bearing'], 1), 'bearing_diff': _f(d['bearing'], 1, True),
            'plateau_long': _f(p['rectangle']['long']), 'plateau_short': _f(p['rectangle']['short']),
            'overlap': _f(f['overlap'], 3), 'model_on_plateau': _f(f['model_on_plateau'], 3),
            'plateau_under_model': _f(f['plateau_under_model'], 3),
            'best_move_e': _f(f['moved']['east'], 1, True), 'best_move_n': _f(f['moved']['north'], 1, True),
            'best_move_overlap': _f(f['moved']['overlap'], 3),
            'best_turn': _f(f['fitted']['turn'], 2, True), 'best_turn_move_e': _f(f['fitted']['east'], 1, True),
            'best_turn_move_n': _f(f['fitted']['north'], 1, True), 'best_turn_overlap': _f(f['fitted']['overlap'], 3),
            'height_diff_measured': _f(d['height_measured'], 2, True),
            'game_top_over_plateau': _f(game['top_over_plateau']),
            'others_reached_over': _f(sum(o['reached'] for o in result['others']), 1),
            'plateau_latitude': _f(p['latitude'], 7), 'plateau_longitude': _f(p['longitude'], 7),
        })
    return out


def table(results):
    lines = ['\t'.join(COLUMNS)]
    for result in results:
        cells = row(result)
        lines.append('\t'.join(cells.get(c, '') for c in COLUMNS))
    return '\n'.join(lines) + '\n'


def markdown(results):
    lines = ['| id | squares (finest LOD) | PLATEAU buildings (with LOD2) | game E × N × up | PLATEAU E × N, measured / LOD1 up | '
             'box E / N | middle E / N (m) | bearing game / PLATEAU (Δ) | overlap | best move E / N → overlap | '
             'best turn, move → overlap | verdict |', '| ' + ' | '.join(['---'] * 12) + ' |']
    for result in results:
        c = row(result)
        if 'plateau' not in result:
            lines.append(f"| `{c['id']}` | {c['mesh_max_lod']} | 0 | {c['game_box_e']} × {c['game_box_n']} × {c['game_height']} "
                         f"| | | | | | | | {c['verdict']} |")
            continue
        lines.append(
            f"| `{c['id']}` | {c['mesh_max_lod']} | {c['plateau_buildings']} ({c['plateau_lod2_buildings']}) "
            f"| {c['game_box_e']} × {c['game_box_n']} × {c['game_height']} "
            f"| {c['plateau_box_e']} × {c['plateau_box_n']}, {c['plateau_measured_height'] or '–'} / {c['plateau_lod1_height'] or '–'} "
            f"| {c['box_e_diff']} ({c['box_e_diff_pct']}%) / {c['box_n_diff']} ({c['box_n_diff_pct']}%) "
            f"| {c['middle_e']} / {c['middle_n']} ({c['middle_dist']}) "
            f"| {c['game_bearing']}° / {c['plateau_bearing']}° ({c['bearing_diff']}°) | {c['overlap']} "
            f"| {c['best_move_e']} / {c['best_move_n']} → {c['best_move_overlap']} "
            f"| {c['best_turn']}°, {c['best_turn_move_e']} / {c['best_turn_move_n']} → {c['best_turn_overlap']} | {c['verdict']} |")
    return '\n'.join(lines) + '\n'


def label(target):
    """A target's name: its landmark's, and its part's when it is one
    part of a landmark laid on PLATEAU's building of that part."""
    return target['id'] + ('/' + target['part'] if target.get('part') else '')


def targets(path=TARGETS):
    with open(path, encoding='utf-8') as f:
        found = json.load(f)['landmarks']
    names = [label(t) for t in found]
    if len(names) != len(set(names)):
        raise ValueError('a landmark is listed twice')
    return found


def inspect(target, cache, offline, root=ROOT):
    game = landmark(target['id'], root)
    found, squares, near = candidates(target, game, cache, offline)
    picked = {b['id'] for b in chosen(target, near)}
    print(f"{label(target)}: {game['latitude']}, {game['longitude']}, {game['size']}; {found['name']} {found['year']}")
    for code in squares:
        entry = found['files'].get(code)
        print(f"  square {code}: " + (', '.join(f'{k} {entry[k]}' for k in ('maxLod', 'features', 'lod1', 'lod2', 'lod3') if k in entry)
                                      if entry else 'no file'))
    print('  chosen\tunder\tarea\tmeasured\tlod1\tlod2\tE\tN\tbox E × N\tid\tnames')
    for b in sorted(near, key=lambda b: (-b['under'], math.hypot(*b['middle']))):
        if b['under'] <= 0 and math.hypot(*b['middle']) > float(target.get('reach', 30.0)) + 40:
            continue
        w, s, e, n = box([p for polygon in b['local'] for p in polygon[0]])
        lod1 = f"{b['lod1'][1] - b['lod1'][0]:.2f}" if b['lod1'] else '-'
        lod2 = f"{b['lod2'][1] - b['lod2'][0]:.2f}" if b['lod2'] else '-'
        print(f"  {'*' if b['id'] in picked else ' '}\t{b['under']:.2f}\t{b['area']:.0f}\t{_f(b['measured']) or '-'}\t{lod1}\t{lod2}"
              f"\t{b['middle'][0]:+.1f}\t{b['middle'][1]:+.1f}\t{e - w:.1f} × {n - s:.1f}\t{b['id']}\t{' '.join(b['names'])}")


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('command', choices=('inspect', 'audit'))
    parser.add_argument('ids', nargs='*', help='landmarks of lod1_targets.json (all of them when none)')
    parser.add_argument('--cache', required=True, help="where PLATEAU's files are kept")
    parser.add_argument('--offline', action='store_true', help='read the cache only')
    parser.add_argument('--targets', default=TARGETS)
    parser.add_argument('--out', help='audit: the folder of lod1_audit.tsv, .json and .md')
    parser.add_argument('--pictures', action='store_true', help="audit: each landmark's overlay, a PNG, in --out's pictures")
    args = parser.parse_args(arguments)
    listed = targets(args.targets)
    unknown = set(args.ids) - {label(t) for t in listed}
    if unknown:
        parser.error('not in the targets: ' + ', '.join(sorted(unknown)))
    wanted = [t for t in listed if not args.ids or label(t) in args.ids]
    if args.command == 'inspect':
        for target in wanted:
            inspect(target, args.cache, args.offline)
        return 0
    results = []
    for target in wanted:
        results.append(measure(target, args.cache, args.offline,
                               pictures=os.path.join(args.out, 'pictures') if args.out and args.pictures else None))
        print(f"{label(target)}: {results[-1]['verdict']}", file=sys.stderr)
    if args.out:
        os.makedirs(args.out, exist_ok=True)
        with open(os.path.join(args.out, 'lod1_audit.tsv'), 'w', encoding='utf-8') as f:
            f.write(table(results))
        with open(os.path.join(args.out, 'lod1_audit.json'), 'w', encoding='utf-8') as f:
            json.dump(results, f, ensure_ascii=False, indent=1)
        with open(os.path.join(args.out, 'lod1_audit.md'), 'w', encoding='utf-8') as f:
            f.write(markdown(results))
    else:
        sys.stdout.write(table(results))
    return 0


if __name__ == '__main__':
    sys.exit(main())
