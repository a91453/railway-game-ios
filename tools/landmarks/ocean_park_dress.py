#!/usr/bin/env python3
"""Decision 1113: Ocean Park's rides and theatre, made from OpenStreetMap.

Writes one GLB pair (near and far) for each of Ocean Park's landmarks that
the local studio has not modelled, from the ways in
`tools/landmarks/ocean_park_osm.json` (OpenStreetMap, ODbL; see its
`source`) laid on the Hong Kong map's ground
(`RailwayGameApp/Resources/MapPacks/hongkong/heights.dat`):

- `hk-ocean-park-theatre`: the Ocean Theatre's stand (way 92241292) in
  rows of blue seats on white steps under a white roof, its pool
  (way 92241250) on a deck, the yellow stage at its north bank.
- `hk-ocean-park-slides`: Water World's named slides (every
  `attraction=water_slide` way inside way 536527853), joined end to end,
  each a coloured tube on posts falling from its tower to its pool.
- `hk-ocean-park-arctic-blast`: the Arctic Blast bobsleigh coaster's
  track (`roller_coaster=track` ways), a white channel on white posts,
  as high as each way's `layer` says (an estimate: 3 m a layer).
- `hk-ocean-park-galleon`, `-flying-swing`, `-whirly-bird`,
  `-rev-booster`, `-merry-go-round`: the rides OSM maps by their outline,
  each drawn at its outline's middle and size.

A model hillside-wide (the stand, the slides, the coaster) is built in
the ground's own heights: its 0 is the lowest ground under it less
`FEET` metres, and the registration's `sink:` (decision 913) is how far
that is under the ground at its middle, printed with the middle's
latitude and longitude for the registration. Then
`tools/landmarks/glb_to_swift.py` (no `--centre`: the models are already
centred) writes each into Swift.

    python3 -I tools/landmarks/ocean_park_dress.py --out /tmp/op-glb
"""

import argparse
import base64
import json
import math
import os
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OSM = os.path.join(ROOT, "tools/landmarks/ocean_park_osm.json")
HEIGHTS = os.path.join(ROOT, "RailwayGameApp/Resources/MapPacks/hongkong/heights.dat")
FEET = 2.0

# Palette slots (Map3DPalette) by the material names the GLBs carry.
COLOURS = {
    "tileWhite": 0xEDEFF0, "canopy": 0x2F6DB5, "trimBlue": 0x4A72A8, "water": 0x86D3E3,
    "platformEdge": 0xF2C94C, "lantern": 0xE0392C, "templeTeal": 0x12A08F, "steel": 0x8A9099,
    "dark": 0x2B2F36, "stone": 0xBFBBB2, "tankBlue": 0x3B7DD8, "roofSlate": 0x5A5F65,
    "oceanParkCrownPink": 0xE64053, "mtrRoofSilver": 0xB4B9BD, "e500Orange": 0xEB7332,
    "plaza": 0xEAD9BF, "wallCream": 0xE9E1CF,
}


# ---------------------------------------------------------------- ground

class Heights:
    """The map's ground (``HeightGrid``): rows of zigzag varint steps,
    a 0 followed by a run; bilinear between the cells' middles."""

    def __init__(self, path):
        data = open(path, "rb").read()
        if data[:4] != b"TWHG":
            raise SystemExit(f"{path}: not a heights grid")
        self.north, self.west, self.cell = struct.unpack_from("<ddd", data, 8)
        self.rows, self.columns = struct.unpack_from("<II", data, 32)
        header = 40
        self.offsets = [struct.unpack_from("<I", data, header + 4 * i)[0] for i in range(self.rows + 1)]
        self.body = data[header + 4 * (self.rows + 1):]
        self.memo = {}

    def row(self, r):
        if r not in self.memo:
            i, end, out, h = self.offsets[r], self.offsets[r + 1], [], 0
            while i < end:
                v, shift = 0, 0
                while True:
                    c = self.body[i]
                    i += 1
                    v |= (c & 0x7F) << shift
                    if c < 0x80:
                        break
                    shift += 7
                if v == 0:
                    n, shift = 0, 0
                    while True:
                        c = self.body[i]
                        i += 1
                        n |= (c & 0x7F) << shift
                        if c < 0x80:
                            break
                        shift += 7
                    out += [h] * n
                else:
                    h += (v >> 1) ^ -(v & 1)
                    out.append(h)
            self.memo[r] = out
        return self.memo[r]

    def at(self, lat, lon):
        y = (self.north - lat) / self.cell - 0.5
        x = (lon - self.west) / self.cell - 0.5
        r, c = math.floor(y), math.floor(x)
        fy, fx = y - r, x - c

        def g(r, c):
            return self.row(r)[c] if 0 <= r < self.rows and 0 <= c < self.columns else 0
        return (g(r, c) * (1 - fx) * (1 - fy) + g(r, c + 1) * fx * (1 - fy)
                + g(r + 1, c) * (1 - fx) * fy + g(r + 1, c + 1) * fx * fy)


def metres_per_degree(lat):
    """North and east, as the game's tiles measure them."""
    p = math.radians(lat)
    return (111132.954 - 559.822 * math.cos(2 * p) + 1.175 * math.cos(4 * p),
            111412.84 * math.cos(p) - 93.5 * math.cos(3 * p))


class Place:
    """Metres east and north of (lat0, lon0), and back; the ground there."""

    def __init__(self, heights, lat0, lon0):
        self.heights, self.lat0, self.lon0 = heights, lat0, lon0
        self.mn, self.me = metres_per_degree(lat0)

    def local(self, p):
        return ((p[1] - self.lon0) * self.me, (p[0] - self.lat0) * self.mn)

    def latlon(self, x, y):
        return (self.lat0 + y / self.mn, self.lon0 + x / self.me)

    def ground(self, x, y):
        return self.heights.at(*self.latlon(x, y))


# ---------------------------------------------------------------- meshes

class Mesh:
    """Triangles by material, points metres east, north and up; every face
    wound anticlockwise seen from outside."""

    def __init__(self):
        self.parts = {}

    def tri(self, mat, a, b, c):
        self.parts.setdefault(mat, []).append((a, b, c))

    def quad(self, mat, a, b, c, d):
        self.tri(mat, a, b, c)
        self.tri(mat, a, c, d)

    def facing(self, mat, up, a, b, c, d):
        """A quad whose two triangles each face up (`up` True) or down,
        however its corners twist (the roof's ends, where the front and
        back lines cross over)."""
        for t in ((a, b, c), (a, c, d)):
            u, v = [t[1][k] - t[0][k] for k in range(3)], [t[2][k] - t[0][k] for k in range(3)]
            nz = u[0] * v[1] - u[1] * v[0]
            if abs(nz) < 1e-9:
                if not up:
                    self.tri(mat, *t)
                continue
            self.tri(mat, *(t if (nz > 0) == up else (t[0], t[2], t[1])))

    def count(self):
        return sum(len(t) for t in self.parts.values())

    def moved(self, dx, dy, dz):
        out = Mesh()
        for mat, tris in self.parts.items():
            out.parts[mat] = [tuple((p[0] + dx, p[1] + dy, p[2] + dz) for p in t) for t in tris]
        return out

    def bounds(self):
        pts = [p for tris in self.parts.values() for t in tris for p in t]
        return [min(p[k] for p in pts) for k in range(3)], [max(p[k] for p in pts) for k in range(3)]

    def add(self, other):
        for mat, tris in other.parts.items():
            self.parts.setdefault(mat, []).extend(tris)

    # -- shapes

    def prism(self, ring, bottom, top, side, cap=None, base=False):
        """`ring` (anticlockwise from above) from `bottom` to `top`;
        `bottom`/`top` a number or a list (one a corner)."""
        n = len(ring)
        lo = bottom if isinstance(bottom, list) else [bottom] * n
        hi = top if isinstance(top, list) else [top] * n
        for i in range(n):
            j = (i + 1) % n
            (x0, y0), (x1, y1) = ring[i], ring[j]
            self.quad(side, (x0, y0, lo[i]), (x1, y1, lo[j]), (x1, y1, hi[j]), (x0, y0, hi[i]))
        if cap:
            for a, b, c in triangulate(ring):
                self.tri(cap, (*ring[a], hi[a]), (*ring[b], hi[b]), (*ring[c], hi[c]))
        if base:
            for a, b, c in triangulate(ring):
                self.tri(side, (*ring[a], lo[a]), (*ring[c], lo[c]), (*ring[b], lo[b]))

    def box(self, cx, cy, w, d, z0, z1, mat, yaw=0.0, cap=None):
        c, s = math.cos(yaw), math.sin(yaw)
        ring = [(cx + c * x - s * y, cy + s * x + c * y) for x, y in ((-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2))]
        self.prism(ring, z0, z1, mat, cap or mat)

    def post(self, x, y, z0, z1, w, mat):
        """A square post with no top or bottom: 8 triangles."""
        h = w / 2
        ring = [(x - h, y - h), (x + h, y - h), (x + h, y + h), (x - h, y + h)]
        self.prism(ring, z0, z1, mat)

    def strut(self, a, b, w, mat, sides=4):
        """A rod from point `a` to `b`, `sides` faces, no ends."""
        u, v = frame(sub(b, a))
        r = w / 2
        offsets = [add3(mul(u, r * math.cos(2 * math.pi * k / sides)), mul(v, r * math.sin(2 * math.pi * k / sides)))
                   for k in range(sides)]
        for k in range(sides):
            n = (k + 1) % sides
            self.quad(mat, add3(a, offsets[k]), add3(a, offsets[n]), add3(b, offsets[n]), add3(b, offsets[k]))

    def cylinder(self, x, y, r, z0, z1, mat, sides=12, cap=None):
        ring = [(x + r * math.cos(2 * math.pi * k / sides), y + r * math.sin(2 * math.pi * k / sides)) for k in range(sides)]
        self.prism(ring, z0, z1, mat, cap)

    def cone(self, x, y, r, z0, z1, mat, sides=12):
        top = (x, y, z1)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            b = 2 * math.pi * (k + 1) / sides
            self.tri(mat, (x + r * math.cos(a), y + r * math.sin(a), z0), (x + r * math.cos(b), y + r * math.sin(b), z0), top)

    def tube(self, path, r, mat, sides=6, flat=False):
        """A tube round polyline `path` (3D points), its sections upright
        across the path; `flat`: an open trough (the lower half)."""
        rings = []
        for i, p in enumerate(path):
            a = path[max(0, i - 1)]
            b = path[min(len(path) - 1, i + 1)]
            t = norm(sub(b, a))
            side = norm((-t[1], t[0], 0)) if abs(t[0]) + abs(t[1]) > 1e-6 else (1, 0, 0)
            up = cross(side, t)
            ring = []
            for k in range(sides + (1 if flat else 0)):
                ang = (math.pi + math.pi * k / sides) if flat else 2 * math.pi * k / sides
                ring.append(add3(p, add3(mul(side, r * math.cos(ang)), mul(up, r * math.sin(ang)))))
            rings.append(ring)
        m = len(rings[0])
        for i in range(len(rings) - 1):
            a, b = rings[i], rings[i + 1]
            for k in range(m if not flat else m - 1):
                n = (k + 1) % m
                if flat:
                    # A trough's inside faces up and its outside down,
                    # also where a tight curve folds the rings over.
                    self.facing(mat, True, a[k], b[k], b[n], a[n])
                    self.facing(mat, False, a[k], b[k], b[n], a[n])
                else:
                    self.quad(mat, a[k], b[k], b[n], a[n])
        if not flat:
            # Its two ends closed (the top one is seen from above).
            first, last = rings[0], rings[-1]
            for k in range(1, m - 1):
                self.tri(mat, first[0], first[k + 1], first[k])
                self.tri(mat, last[0], last[k], last[k + 1])


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def add3(a, b):
    return tuple(x + y for x, y in zip(a, b))


def mul(a, s):
    return tuple(x * s for x in a)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a):
    length = math.sqrt(sum(x * x for x in a)) or 1
    return tuple(x / length for x in a)


def frame(axis):
    """Two unit vectors across `axis`, (u, v, axis) right-handed."""
    t = norm(axis)
    ref = (0, 0, 1) if abs(t[2]) < 0.9 else (1, 0, 0)
    u = norm(cross(ref, t))
    return u, cross(t, u)


def area(ring):
    return sum(ring[i][0] * ring[(i + 1) % len(ring)][1] - ring[(i + 1) % len(ring)][0] * ring[i][1] for i in range(len(ring))) / 2


def anticlockwise(ring):
    return ring if area(ring) > 0 else ring[::-1]


def triangulate(ring):
    """Ear clipping of a simple anticlockwise ring: index triples."""
    idx = list(range(len(ring)))
    out = []

    def inside(p, a, b, c):
        def s(p1, p2, p3):
            return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
        d1, d2, d3 = s(p, a, b), s(p, b, c), s(p, c, a)
        return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))
    guard = 0
    while len(idx) > 3 and guard < 10000:
        guard += 1
        for k in range(len(idx)):
            i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            a, b, c = ring[i0], ring[i1], ring[i2]
            if (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]) <= 1e-9:
                continue
            if any(inside(ring[j], a, b, c) for j in idx if j not in (i0, i1, i2)):
                continue
            out.append((i0, i1, i2))
            idx.pop(k)
            break
        else:
            break
    if len(idx) == 3:
        out.append(tuple(idx))
    return out


def resample(line, n):
    """`n` points evenly along polyline `line` (2D or 3D)."""
    lengths = [0.0]
    for a, b in zip(line, line[1:]):
        lengths.append(lengths[-1] + math.dist(a, b))
    out = []
    for k in range(n):
        s = lengths[-1] * k / (n - 1)
        i = max(0, min(len(line) - 2, next((j for j in range(len(lengths) - 1) if lengths[j + 1] >= s), len(line) - 2)))
        f = (s - lengths[i]) / max(1e-9, lengths[i + 1] - lengths[i])
        out.append(tuple(line[i][d] + (line[i + 1][d] - line[i][d]) * f for d in range(len(line[0]))))
    return out


def length(line):
    return sum(math.dist(a, b) for a, b in zip(line, line[1:]))


def hull(points):
    pts = sorted(set(points))

    def turn(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and turn(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and turn(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


# ---------------------------------------------------------------- GLB

def write_glb(path, mesh):
    """One primitive per material, named by its palette slot; glTF axes
    (+x east, +y up, +z south)."""
    blob = bytearray()
    gltf = {"asset": {"version": "2.0", "generator": "tools/landmarks/ocean_park_dress.py"},
            "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": os.path.basename(path)[:-4]}],
            "meshes": [{"primitives": []}], "materials": [], "accessors": [], "bufferViews": [], "buffers": []}
    for mat in sorted(mesh.parts):
        tris = mesh.parts[mat]
        colour = COLOURS[mat]
        gltf["materials"].append({"name": mat, "pbrMetallicRoughness": {
            "baseColorFactor": [((colour >> 16) & 255) / 255, ((colour >> 8) & 255) / 255, (colour & 255) / 255, 1],
            "metallicFactor": 0, "roughnessFactor": 1}})
        pts = [(p[0], p[2], -p[1]) for t in tris for p in t]
        start = len(blob)
        for p in pts:
            blob += struct.pack("<fff", *p)
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": start, "byteLength": len(blob) - start, "target": 34962})
        gltf["accessors"].append({"bufferView": len(gltf["bufferViews"]) - 1, "componentType": 5126, "count": len(pts), "type": "VEC3",
                                  "min": [min(p[k] for p in pts) for k in range(3)], "max": [max(p[k] for p in pts) for k in range(3)]})
        position = len(gltf["accessors"]) - 1
        start = len(blob)
        for i in range(len(pts)):
            blob += struct.pack("<I", i)
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": start, "byteLength": len(blob) - start, "target": 34963})
        gltf["accessors"].append({"bufferView": len(gltf["bufferViews"]) - 1, "componentType": 5125, "count": len(pts), "type": "SCALAR"})
        gltf["meshes"][0]["primitives"].append({"attributes": {"POSITION": position}, "indices": len(gltf["accessors"]) - 1,
                                                "material": len(gltf["materials"]) - 1, "mode": 4})
    gltf["buffers"].append({"byteLength": len(blob)})
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    blob += b"\0" * (-len(blob) % 4)
    out = b"glTF" + struct.pack("<II", 2, 12 + 8 + len(text) + 8 + len(blob))
    out += struct.pack("<I", len(text)) + b"JSON" + text + struct.pack("<I", len(blob)) + b"BIN\0" + bytes(blob)
    open(path, "wb").write(out)


# ---------------------------------------------------------------- landmarks

def finish(name, place, near, far, out, report, levelled=False):
    """Centre both models on the near one's footprint middle; with
    `levelled` False their heights are the ground's own, so their 0 goes
    to the lowest ground less FEET and `sink` is reported."""
    (lo, hi) = near.bounds()
    mx, my = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    if levelled:
        base, sink = lo[2], 0.0
    else:
        base = lo[2]
        sink = place.ground(mx, my) - base
    near, far = near.moved(-mx, -my, -base), far.moved(-mx, -my, -base)
    lat, lon = place.latlon(mx, my)
    (lo, hi) = near.bounds()
    write_glb(os.path.join(out, name + ".glb"), near)
    write_glb(os.path.join(out, name + "-far.glb"), far)
    report[name] = {"latitude": round(lat, 7), "longitude": round(lon, 7), "sink": round(sink, 2),
                    "size": [round(hi[k] - lo[k], 2) for k in range(3)], "near": near.count(), "far": far.count(),
                    "materials": sorted(near.parts)}


def theatre(osm, heights, out, report):
    pool_ll = osm["theatre-pool"]["points"]
    lat0 = sum(p[0] for p in pool_ll) / len(pool_ll)
    lon0 = sum(p[1] for p in pool_ll) / len(pool_ll)
    place = Place(heights, lat0, lon0)
    pool = anticlockwise([place.local(p) for p in pool_ll[:-1]])
    stand = [place.local(p) for p in osm["theatre-stand"]["points"][:-1]]
    # The stand's way: its inner (front) edge west to east, then its
    # outer (back) edge east to west.
    inner, outer = stand[:11], stand[11:][::-1]
    rows = 14
    front, back = resample(inner, 17), resample(outer, 17)
    # The deck level with the highest ground under it and the pool (the
    # map's ground is a 58 m grid, so the pool is not dug into it), the
    # stand rising from it to the ground at its back.
    deck_ring = anticlockwise(hull(pool + inner))
    xs, ys = [p[0] for p in deck_ring], [p[1] for p in deck_ring]
    under = [place.ground(x, y) for x in frange(min(xs), max(xs), 4) for y in frange(min(ys), max(ys), 4) if inside((x, y), deck_ring)]
    deck = round(max(under) + 0.8, 1)
    top_row = max(deck + rows * 0.9, max(place.ground(*p) for p in outer) + 1.0)
    # The far model's corners: every fourth, and the back edge's
    # outermost, so it reaches as far as the near one.
    extremes = {min(range(len(back)), key=lambda i: back[i][d] * sign) for d in (0, 1) for sign in (1, -1)}
    coarse = sorted(set(range(0, len(back), 4)) | {len(back) - 1} | extremes)

    def thin(line, every):
        return line if every == 1 else [line[i] for i in coarse]
    lines = [[(f[0] + (b[0] - f[0]) * k / rows, f[1] + (b[1] - f[1]) * k / rows) for f, b in zip(front, back)] for k in range(rows + 1)]
    lowest = min(place.ground(*p) for p in stand + pool) - FEET
    near, far = Mesh(), Mesh()
    rise = (top_row - deck - 1.0) / rows

    def step(k):
        return deck + 1.0 + rise * k
    # Each row: a solid step from the ground up, its tread blue (the
    # seats), its riser and ends white.
    for k in range(rows):
        a, b = lines[k], lines[k + 1]
        z = step(k + 1)
        for mesh, every in ((near, 1), (far, 4)):
            ring_a, ring_b = thin(a, every), thin(b, every)
            top = z + (rise if mesh is far else 0)
            seat = "canopy" if mesh is far or k % 2 == 0 else "trimBlue"
            # The front row's riser stands on the deck, whose side is below.
            foot = deck if k == 0 else lowest
            for i in range(len(ring_a) - 1):
                mesh.quad(seat, (*ring_a[i], top), (*ring_a[i + 1], top), (*ring_b[i + 1], top), (*ring_b[i], top))
                mesh.quad("tileWhite", (*ring_a[i + 1], foot), (*ring_a[i], foot), (*ring_a[i], top), (*ring_a[i + 1], top))
            for (p, q) in ((ring_b[0], ring_a[0]), (ring_a[-1], ring_b[-1])):
                mesh.quad("tileWhite", (*p, lowest), (*q, lowest), (*q, top), (*p, top))
    # The back wall, up to the roof.
    roof_from = 7
    eave = step(rows) + 5.5
    for mesh, every in ((near, 1), (far, 4)):
        back_line = thin(lines[rows], every)
        for i in range(len(back_line) - 1):
            p, q = back_line[i], back_line[i + 1]
            mesh.quad("tileWhite", (*q, lowest), (*p, lowest), (*p, eave), (*q, eave))
    # The roof: a white canopy over the back ten rows, falling to the
    # front, on steel posts at its front edge.
    roof_front = [(f[0] + (b[0] - f[0]) * roof_from / rows - (b[0] - f[0]) * 0.08, f[1] + (b[1] - f[1]) * roof_from / rows - (b[1] - f[1]) * 0.08)
                  for f, b in zip(front, back)]
    roof_back = lines[rows]
    front_z = step(roof_from) + 4.2
    for mesh, every in ((near, 1), (far, 4)):
        fa, ba = thin(roof_front, every), thin(roof_back, every)
        for i in range(len(fa) - 1):
            mesh.facing("tileWhite", True, (*fa[i], front_z), (*fa[i + 1], front_z), (*ba[i + 1], eave), (*ba[i], eave))
            mesh.facing("mtrRoofSilver", False, (*fa[i], front_z - 0.5), (*fa[i + 1], front_z - 0.5), (*ba[i + 1], eave - 0.5), (*ba[i], eave - 0.5))
            mesh.quad("tileWhite", (*fa[i + 1], front_z - 0.5), (*fa[i + 1], front_z), (*fa[i], front_z), (*fa[i], front_z - 0.5))
        for (p, zp), (q, zq) in (((fa[0], front_z), (ba[0], eave)), ((ba[-1], eave), (fa[-1], front_z))):
            mesh.quad("tileWhite", (*p, zp - 0.5), (*q, zq - 0.5), (*q, zq), (*p, zp))
    for i in range(0, len(roof_front), 4):
        x, y = roof_front[i]
        near.post(x, y, step(roof_from) - 0.5, front_z - 0.5, 0.5, "steel")
    # The deck round the pool and before the stand; the pool on it.
    for mesh in (near, far):
        mesh.prism(deck_ring, lowest, deck, "stone", "plaza")
    for mesh in (near, far):
        mesh.prism(pool, deck, deck + 0.15, "tileWhite", "water")
    # The stage: a yellow tongue from the pool's north bank, its dolphin
    # arch blue.
    north_bank = max(pool, key=lambda p: p[1])
    sx, sy = -2.4, 6.5
    stage = [(sx + 7 * math.cos(a), sy + 3.2 * math.sin(a)) for a in [math.pi * k / 8 for k in range(16)]]
    stage = anticlockwise([(x, y) for x, y in stage])
    for mesh in (near, far):
        mesh.prism(stage, deck + 0.15, deck + 0.6, "platformEdge", "platformEdge")
    near.strut((sx - 2.5, sy, deck + 0.6), (sx, sy, deck + 3.6), 0.5, "tankBlue")
    near.strut((sx, sy, deck + 3.6), (sx + 2.5, sy, deck + 0.6), 0.5, "tankBlue")
    del north_bank
    finish("hk-ocean-park-theatre", place, near, far, out, report)


def frange(low, high, step):
    out, v = [], low
    while v <= high:
        out.append(v)
        v += step
    return out


def chains(ways):
    """Join polylines that meet end to start into longer ones."""
    lines = [list(w) for w in ways]
    joined = True
    while joined:
        joined = False
        for i in range(len(lines)):
            for j in range(len(lines)):
                if i != j and math.dist(lines[i][-1], lines[j][0]) < 0.5:
                    lines[i] = lines[i] + lines[j][1:]
                    lines.pop(j)
                    joined = True
                    break
            if joined:
                break
    return lines


def inside(p, ring):
    x, y, c = p[0], p[1], False
    for i in range(len(ring)):
        a, b = ring[i], ring[i - 1]
        if (a[1] > y) != (b[1] > y) and x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0]:
            c = not c
    return c


SLIDE_COLOURS = {"Vortex!": "lantern", "Cavern Chase": "tankBlue", "Rainbow Rush": None, "Thunder Loop": "platformEdge",
                 "Daredevil Drop": "e500Orange", "Bravery Cliffs": "oceanParkCrownPink", "Skyhigh Falls": "templeTeal",
                 "Tropical Twist": "platformEdge", "Cyclone Spin": "e500Orange"}
RAINBOW = ["lantern", "e500Orange", "platformEdge", "templeTeal", "tankBlue", "canopy", "oceanParkCrownPink", "lantern"]


def slides(osm, heights, out, report):
    park_ll = osm["water-world"]["points"]
    place = Place(heights, sum(p[0] for p in park_ll) / len(park_ll), sum(p[1] for p in park_ll) / len(park_ll))
    park = [place.local(p) for p in park_ll]
    by_name = {}
    for key, way in osm.items():
        if not key.startswith("slide:"):
            continue
        pts = [place.local(p) for p in way["points"]]
        if not inside(pts[0], park):
            continue
        name = way["tags"].get("name:en")
        if name:
            by_name.setdefault(name, []).append(pts)
    near, far = Mesh(), Mesh()
    lowest = 1e9
    tower_tops = []
    for name in sorted(by_name):
        lines = chains(by_name[name])
        for n, line in enumerate(lines):
            # From the end on higher ground down to the other.
            if place.ground(*line[0]) < place.ground(*line[-1]):
                line = line[::-1]
            total = length(line)
            steps = max(2, int(total / 2.5) + 1)
            path2 = resample(line, steps)
            top = place.ground(*path2[0]) + (5.0 if name == "Rainbow Rush" else 11.0)
            end = place.ground(*path2[-1]) + 0.8
            path = []
            for k, (x, y) in enumerate(path2):
                z = top + (end - top) * k / (steps - 1)
                path.append((x, y, max(z, place.ground(x, y) + 0.8)))
            colour = SLIDE_COLOURS[name] or RAINBOW[n % len(RAINBOW)]
            wide = name == "Rainbow Rush"
            near.tube(path, 0.7 if wide else 0.75, colour, sides=3 if wide else 6, flat=wide)
            far_path = resample(path, max(2, steps // 3))
            if not wide or n % 2 == 0:
                far.tube(far_path, 0.9 if wide else 0.75, colour, sides=3, flat=wide)
            for k in range(0, steps, 4):
                x, y, z = path[k]
                g = place.ground(x, y)
                if z - g > 1.2:
                    near.post(x, y, g - FEET, z - 0.6, 0.35, "tileWhite")
                lowest = min(lowest, g - FEET)
            lowest = min(lowest, min(place.ground(x, y) for x, y, _ in path) - FEET)
            tower_tops.append(path[0])
    # The towers the slides start from: one where several start together.
    towers = []
    for p in tower_tops:
        for t in towers:
            if math.dist(p[:2], t[0][:2]) < 12:
                t.append(p)
                break
        else:
            towers.append([p])
    for t in towers:
        x = sum(p[0] for p in t) / len(t)
        y = sum(p[1] for p in t) / len(t)
        z = max(p[2] for p in t) + 0.6
        g = min(place.ground(x, y), min(place.ground(p[0], p[1]) for p in t))
        side = 5.0 if len(t) > 1 else 3.0
        for mesh in (near, far):
            mesh.box(x, y, side, side, g - FEET, z, "tileWhite", cap="canopy")
        for mesh in (near, far):
            mesh.box(x, y, side + 0.6, side + 0.6, z + 2.4, z + 2.8, "canopy")
        for dx in (-1, 1):
            for dy in (-1, 1):
                near.post(x + dx * side / 2, y + dy * side / 2, z, z + 2.4, 0.25, "steel")
    finish("hk-ocean-park-slides", place, near, far, out, report)


def arctic_blast(osm, heights, out, report):
    ways = [w for k, w in osm.items() if k.startswith("arctic-blast:")]
    pts = [p for w in ways for p in w["points"]]
    place = Place(heights, sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))
    near, far = Mesh(), Mesh()
    lowest = min(place.ground(*place.local(p)) for p in pts) - FEET
    for w in ways:
        line = [place.local(p) for p in w["points"]]
        layer = int(w["tags"].get("layer", "1"))
        rise = 3.0 * layer
        steps = max(2, int(length(line) / 2.5) + 1)
        path2 = resample(line, steps)
        # Ease in and out of each piece's own height from the next's.
        path = []
        for k, (x, y) in enumerate(path2):
            path.append((x, y, place.ground(x, y) + rise))
        near.tube(path, 1.0, "tileWhite", sides=3, flat=True)
        near.tube([(x, y, z - 0.25) for x, y, z in path], 0.55, "tankBlue", sides=2, flat=True)
        far.tube(resample(path, max(2, steps // 3)), 1.0, "tileWhite", sides=2, flat=True)
        for k in range(0, steps, 3):
            x, y, z = path[k]
            for mesh in (near, far):
                mesh.post(x, y, place.ground(x, y) - FEET, z - 0.9, 0.4, "tileWhite")
    del lowest
    finish("hk-ocean-park-arctic-blast", place, near, far, out, report)


def outline(osm, key, heights):
    pts = osm[key]["points"]
    place = Place(heights, sum(p[0] for p in pts[:-1]) / (len(pts) - 1), sum(p[1] for p in pts[:-1]) / (len(pts) - 1))
    ring = [place.local(p) for p in pts[:-1]]
    return place, ring


def swing_ride(near, far, height, reach, chairs, colours, canopy):
    """A swing carousel: a tower, a crown, chairs hung out on their
    chains as if it turned."""
    for mesh in (near, far):
        mesh.cylinder(0, 0, reach + 1.2, 0, 0.6, "stone", sides=16 if mesh is near else 8, cap="stone")
        mesh.cylinder(0, 0, 0.9, 0.6, height, "steel", sides=8 if mesh is near else 4)
        mesh.cone(0, 0, reach * 0.75, height - 1.0, height + 1.6, canopy, sides=16 if mesh is near else 8)
    near.cylinder(0, 0, reach * 0.75, height - 2.0, height - 1.0, "platformEdge", sides=16)
    for k in range(chairs):
        a = 2 * math.pi * k / chairs
        hang = (reach * 0.72 * math.cos(a), reach * 0.72 * math.sin(a), height - 2.0)
        seat = (reach * math.cos(a), reach * math.sin(a), height - 2.0 - (reach * 0.5 + 2.5))
        near.strut(hang, seat, 0.12, "steel", sides=3)
        near.box(seat[0], seat[1], 0.8, 0.8, seat[2] - 0.6, seat[2], colours[k % len(colours)], yaw=a)


def rides(osm, heights, out, report):
    # Crazy Galleon: a pirate ship hung from an A-frame, its long axis
    # along the outline's.
    place, ring = outline(osm, "crazy-galleon", heights)
    axis = max(((ring[i], ring[(i + 1) % len(ring)]) for i in range(len(ring))), key=lambda e: math.dist(*e))
    yaw = math.atan2(axis[1][1] - axis[0][1], axis[1][0] - axis[0][0])
    c, s = math.cos(yaw), math.sin(yaw)

    def r(x, y):
        return (c * x - s * y, s * x + c * y)
    near, far = Mesh(), Mesh()
    hull_l, hull_w = 17.0, 4.6
    for mesh, n in ((near, 17), (far, 4)):
        prof = [(hull_l / 2 * math.cos(math.pi * k / (n - 1)), 0) for k in range(n)]
        # Hull: a boat section from bow to stern, deck at 5.5 m.
        deck_ring, keel = [], []
        for k in range(n):
            t = k / (n - 1)
            x = -hull_l / 2 + hull_l * t
            half = hull_w / 2 * math.sin(math.pi * (0.08 + 0.84 * t)) ** 0.5
            deck_ring.append((x, half))
            keel.append((x, half * 0.35))
        ring_top = [r(x, y) for x, y in deck_ring] + [r(x, -y) for x, y in deck_ring[::-1]]
        ring_bot = [r(x, y) for x, y in keel] + [r(x, -y) for x, y in keel[::-1]]
        ring_top, ring_bot = ring_top, ring_bot
        m = len(ring_top)
        for i in range(m):
            j = (i + 1) % m
            mesh.quad("e500Orange" if mesh is near else "lantern", (*ring_bot[i], 3.0), (*ring_bot[j], 3.0), (*ring_top[j], 5.8), (*ring_top[i], 5.8))
        for a, b, cc in triangulate(anticlockwise(ring_top)):
            pass
        top = anticlockwise(ring_top)
        for a, b, cc in triangulate(top):
            mesh.tri("platformEdge", (*top[a], 5.8), (*top[b], 5.8), (*top[cc], 5.8))
        bot = anticlockwise(ring_bot)
        for a, b, cc in triangulate(bot):
            mesh.tri("lantern", (*bot[a], 3.0), (*bot[cc], 3.0), (*bot[b], 3.0))
        del prof
    # Its sail and mast, and the A-frame on each side.
    for mesh in (near,):
        mesh.strut((0, 0, 5.8), (0, 0, 13.0), 0.4, "dark")
        sx, sy = r(0, 0)
        mesh.prism([r(-3.5, -0.1), r(3.5, -0.1), r(3.5, 0.1), r(-3.5, 0.1)], 7.0, 12.0, "tileWhite", "tileWhite")
    for mesh in (near, far):
        for side in (-1, 1):
            for end in (-1, 1):
                mesh.strut((*r(end * 6.5, side * 4.2), 0.4), (*r(0, side * 3.0), 15.5), 0.6, "lantern", sides=4 if mesh is near else 3)
        mesh.strut((*r(0, -3.0), 15.5), (*r(0, 3.0), 15.5), 0.8, "lantern", sides=4 if mesh is near else 3)
    for mesh in (near, far):
        mesh.prism(anticlockwise([r(-9, -5), r(9, -5), r(9, 5), r(-9, 5)]), 0, 0.4, "stone", "stone")
    finish("hk-ocean-park-galleon", place, near, far, out, report, levelled=True)

    # Flying Swing and Whirly Bird: swing carousels.
    for key, name, height, reach, canopy in (("flying-swing", "hk-ocean-park-flying-swing", 9.0, 7.5, "canopy"),
                                             ("whirly-bird", "hk-ocean-park-whirly-bird", 14.0, 11.0, "lantern")):
        place, ring = outline(osm, key, heights)
        near, far = Mesh(), Mesh()
        swing_ride(near, far, height, reach, 24 if reach > 8 else 16, ["platformEdge", "lantern", "canopy", "templeTeal"], canopy)
        finish(name, place, near, far, out, report, levelled=True)

    # Rev Booster: a round shed roof (OSM's building=roof) over a turning
    # arm; Merry-Go-Round: a carousel under its striped tent.
    place, ring = outline(osm, "rev-booster", heights)
    near, far = Mesh(), Mesh()
    rr = max(math.hypot(*p) for p in ring)
    for mesh, sides in ((near, 24), (far, 8)):
        mesh.cylinder(0, 0, rr, 0, 0.5, "stone", sides=sides, cap="stone")
        mesh.cylinder(0, 0, 1.6, 0.5, 9.0, "steel", sides=sides // 2)
    near.strut((-7.5, 0, 2.0), (7.5, 0, 16.0), 1.0, "oceanParkCrownPink")
    near.box(7.5, 0, 2.2, 3.0, 15.0, 17.5, "platformEdge")
    near.box(-7.5, 0, 2.2, 3.0, 0.8, 3.3, "platformEdge")
    far.strut((-7.5, 0, 2.0), (7.5, 0, 16.0), 1.0, "oceanParkCrownPink", sides=3)
    far.box(7.5, 0, 2.2, 3.0, 15.0, 17.5, "platformEdge")
    finish("hk-ocean-park-rev-booster", place, near, far, out, report, levelled=True)

    place, ring = outline(osm, "merry-go-round", heights)
    near, far = Mesh(), Mesh()
    rr = max(math.hypot(*p) for p in ring) - 0.3
    for mesh, sides in ((near, 16), (far, 8)):
        mesh.cylinder(0, 0, rr, 0, 0.8, "stone", sides=sides, cap="platformEdge")
        mesh.cylinder(0, 0, 1.2, 0.8, 5.5, "tileWhite", sides=sides // 2)
    for k in range(16):
        a0, a1 = 2 * math.pi * k / 16, 2 * math.pi * (k + 1) / 16
        stripe = "lantern" if k % 2 else "tileWhite"
        near.tri(stripe, (rr * math.cos(a0), rr * math.sin(a0), 4.8), (rr * math.cos(a1), rr * math.sin(a1), 4.8), (0, 0, 8.0))
        near.quad("platformEdge", (rr * math.cos(a0), rr * math.sin(a0), 4.0), (rr * math.cos(a1), rr * math.sin(a1), 4.0),
                  (rr * math.cos(a1), rr * math.sin(a1), 4.8), (rr * math.cos(a0), rr * math.sin(a0), 4.8))
        if k % 2 == 0:
            near.post(rr * 0.92 * math.cos(a0), rr * 0.92 * math.sin(a0), 0.8, 4.0, 0.2, "platformEdge")
            near.box(rr * 0.75 * math.cos(a0 + 0.2), rr * 0.75 * math.sin(a0 + 0.2), 1.6, 0.5, 1.2, 2.2, "tileWhite", yaw=a0 + 0.2 + math.pi / 2)
    far.cone(0, 0, rr, 4.0, 8.0, "lantern", sides=8)
    for mesh in (near, far):
        mesh.cylinder(0, 0, 0.3, 8.0, 9.2, "platformEdge", sides=4)
    finish("hk-ocean-park-merry-go-round", place, near, far, out, report, levelled=True)


def swift_file(out, report, path, pack=False):
    """Every model encoded (`glb_to_swift.encode`, its near model's
    materials in order for both) into one Swift file."""
    import sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import glb_to_swift
    import ground_plate
    import meshpack  # glb_to_swift puts its folder on the path
    stem = os.path.splitext(os.path.basename(path))[0]
    lines = [
        "// Generated by tools/landmarks/ocean_park_dress.py from tools/landmarks/ocean_park_osm.json (OpenStreetMap",
        "// contributors, ODbL 1.0) on the Hong Kong map's ground; do not edit by hand.",
        "",
        f"public enum {stem} {{",
        "    /// Each model's encoded mesh, by its name (decision 1113).",
        "    public static let encoded: [String: String] = [",
    ]
    for name in sorted(report):
        materials = report[name]["materials"]
        for model in (name, name + "-far"):
            data, v, t, _, _ = glb_to_swift.encode(os.path.join(out, model + ".glb"), materials)
            ground_plate.check(data, model, allow=True)
            text = base64.b64encode(data).decode()
            lines.append(f"        // {v} vertices, {t} triangles; palette {', '.join(materials)}.")
            lines.append(f'        "{model}": """')
            for i in range(0, len(text), 120):
                lines.append("        " + text[i:i + 120])
            lines.append('        """,')
    lines += ["    ]", "}", ""]
    meshpack.write_mesh_source(path, "\n".join(lines), pack)


# Each landmark's Swift name and doc comment, in the order they are listed.
REGISTRATIONS = [
    ("hk-ocean-park-theatre", "theatre",
     "The Ocean Theatre (海洋劇場): its stand of blue seats on white steps up the hillside under a white roof "
     "(OSM way 92241292), the pool before it (way 92241250) on its deck, the yellow stage at the pool's north bank."),
    ("hk-ocean-park-slides", "slides",
     "Water World (水上樂園)'s named slides (OSM's `water_slide` ways in way 536527853), each a tube on posts from "
     "its tower down the hill to its pool; Rainbow Rush's eight lanes open troughs."),
    ("hk-ocean-park-arctic-blast", "arcticBlast",
     "Arctic Blast (極地時速), the bobsleigh coaster: a white channel on white posts along OSM's track ways, 3 m "
     "up a `layer` (an estimate)."),
    ("hk-ocean-park-galleon", "galleon",
     "Crazy Galleon (沖天搖擺船): the pirate ship hung in its red A-frame (OSM way 92241271), drawn at rest."),
    ("hk-ocean-park-flying-swing", "flyingSwing",
     "Flying Swing (飛天鞦韆, OSM way 92241248): a swing carousel, its chairs swung out."),
    ("hk-ocean-park-whirly-bird", "whirlyBird",
     "Whirly Bird (超速旋風, OSM way 657954683): the taller swing carousel under a red crown."),
    ("hk-ocean-park-rev-booster", "revBooster",
     "Rev Booster (雷霆節拍, OSM way 657954681): its pink arm on its tower."),
    ("hk-ocean-park-merry-go-round", "merryGoRound",
     "The Merry-Go-Round (幻彩旋轉馬, OSM way 92191867): a carousel under its red and white tent."),
]


def registrations_file(report, path, osm=None):
    """The registrations of the models ``swift_file`` writes."""
    import textwrap
    lines = [
        "// Generated by tools/landmarks/ocean_park_dress.py (decision 1113); do not edit by hand.",
        "",
        "/// Decision 1113: Ocean Park's theatre, Water World's slides and the rides",
        "/// the local studio has not modelled (``Map3DOceanPark`` has its five),",
        "/// made from OpenStreetMap's ways (`tools/landmarks/ocean_park_osm.json`,",
        "/// ODbL) on the map's ground: one hillside-wide sunk by its `sink:`",
        "/// (decision 913), a ride on its own base (`plinth:`).",
        "enum Map3DOceanParkRides {",
        "    /// The near and far models of landmark `id`.",
        "    static func models(_ id: String) -> [String: String] {",
        "        encoded.filter { $0.key == id || $0.key == id + \"-far\" }",
        "    }",
    ]
    for key, name, doc in REGISTRATIONS:
        v = report[key]
        lines.append("")
        for row in textwrap.wrap(doc + " Palette " + ", ".join(v["materials"]) + ".", 100):
            lines.append("    /// " + row)
        lines.append(f"    static let {name} = Map3DLandmarkRegistration(")
        lines.append(f'        id: "{key}", map: "hongkong", latitude: {v["latitude"]}, longitude: {v["longitude"]},')
        if v["sink"] > 0:
            lines.append(f"        sink: {v['sink']},")
        lines.append("        palette: [" + ", ".join("Map3DPalette." + m for m in v["materials"]) + "],")
        lines.append(f'        encoded: models("{key}"),')
        if v["sink"] == 0:
            lines.append("        plinth: Map3DPalette.stone,")
        x, y, z = v["size"]
        lines.append(f"        size: ({x}, {y}, {z}))")
    if osm is not None:
        lines.append("")
        lines.append("    /// Decision 1113: the park's grounds (OSM ways 52049846, 155997168 and")
        lines.append("    /// 536527853: the Summit, the Waterfront and Water World), latitude and")
        lines.append("    /// longitude, whose own buildings are drawn in the park's colours")
        lines.append("    /// (``Map3DScene/Builder/oceanParkWalls``).")
        lines.append("    static let grounds: [[(latitude: Double, longitude: Double)]] = [")
        for key in ("summit", "waterfront", "water-world"):
            pts = osm[key]["points"][:-1]
            lines.append("        [")
            row = []
            for lat, lon in pts:
                row.append(f"({lat}, {lon})")
            for i in range(0, len(row), 4):
                lines.append("            " + ", ".join(row[i:i + 4]) + ",")
            lines.append("        ],")
        lines.append("    ]")
    lines += ["}", ""]
    open(path, "w").write("\n".join(lines))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", required=True)
    parser.add_argument("--osm", default=OSM)
    parser.add_argument("--swift", help="also write the models into this Swift file (e.g. Sources/Map3DMeshData/Map3DOceanParkRidesMesh.swift)")
    parser.add_argument("--pack", action="store_true",
                        help="with --swift, write the meshes to Packs/<enum>.m3mp beside it, which then only names them")
    parser.add_argument("--registrations", help="and their registrations into this one")
    a = parser.parse_args()
    os.makedirs(a.out, exist_ok=True)
    osm = json.load(open(a.osm))["ways"]
    heights = Heights(HEIGHTS)
    report = {}
    theatre(osm, heights, a.out, report)
    slides(osm, heights, a.out, report)
    arctic_blast(osm, heights, a.out, report)
    rides(osm, heights, a.out, report)
    json.dump(report, open(os.path.join(a.out, "report.json"), "w"), indent=1, sort_keys=True)
    if a.swift:
        swift_file(a.out, report, a.swift, a.pack)
    if a.registrations:
        registrations_file(report, a.registrations, osm)
    for name, r in sorted(report.items()):
        print(f"{name}: {r['latitude']}, {r['longitude']} sink {r['sink']} size {r['size']} near {r['near']} far {r['far']} {r['materials']}")


if __name__ == "__main__":
    main()
