#!/usr/bin/env python3
"""Write the Ocean Park Ferris wheel stand's far model (decision 1109).

The studio's far stand (`hk-ocean-park-wheel-far.glb`'s `stand` node, 108
triangles) keeps nearly all of its near one's 132, and a registered
landmark's far model has at most half its near one's
(`Map3DLandmarkRegistryTests.testTheModels`). This keeps the near stand's
base and its two axle bearings as they are, draws each of its four legs as
a bar of three sides from its foot to its top, and leaves out the two
crossbars and the steel parts at the foot: 60 triangles, standing where
the near one does, as tall.

    python3 -I tools/landmarks/ocean_park_wheel_far.py \
        Sources/Map3DMeshData/Map3DOceanParkWheelMesh.swift \
        Sources/Map3DMeshData/Map3DOceanParkWheelFarMesh.swift

`--pack` writes the mesh to `Packs/<enum>.m3mp` beside the second file
(decision 2374); the first is read from its own pack once it has one.

Reads the near model's encoding (`glb_to_swift.py`'s: the vertex count,
each vertex x and y in signed and z in unsigned centimetres, the triangle
count, each triangle's three indices and palette index; UInt16 but the
palette's UInt8, little-endian) from the first file and writes the far
one's to the second.
"""

import base64
import math
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "meshpack"))
import meshpack  # noqa: E402

STONE, STEEL, YELLOW = 0, 1, 2


def signed(v):
    return v - 65536 if v >= 32768 else v


def main():
    (source, out), pack = meshpack.take_pack_flag(sys.argv[1:])
    data = meshpack.load_mesh_file(source)["hk-ocean-park-wheel"]
    count = struct.unpack_from("<H", data, 0)[0]
    points = [struct.unpack_from("<HHH", data, 2 + 6 * i) for i in range(count)]
    points = [(signed(x), signed(y), z) for x, y, z in points]
    at = 2 + 6 * count
    faces = []
    for _ in range(struct.unpack_from("<H", data, at)[0]):
        faces.append(struct.unpack_from("<HHHB", data, at + 2))
        at += 7
    # The parts: the triangles joined by their corners.
    parent = list(range(count))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c, _ in faces:
        parent[root(a)] = root(b)
        parent[root(c)] = root(a)
    parts = {}
    for face in faces:
        parts.setdefault(root(face[0]), []).append(face)
    top = max(z for _, _, z in points)
    kept, legs = [], []
    for part in parts.values():
        paint = part[0][3]
        zs = [points[i][2] for f in part for i in f[:3]]
        if paint == STONE or (paint == YELLOW and max(zs) == top):
            kept += part  # the base and the bearings
        elif paint == YELLOW and min(zs) < 100 and max(zs) - min(zs) > 1000:
            ids = {i for f in part for i in f[:3]}
            low, high = min(zs), max(zs)

            def middle(z):
                ring = [points[i] for i in ids if points[i][2] == z]
                return tuple(sum(p[k] for p in ring) / len(ring) for k in range(3))

            width = max(max(points[i][0] for i in ids if points[i][2] == low) - min(points[i][0] for i in ids if points[i][2] == low),
                        max(points[i][1] for i in ids if points[i][2] == low) - min(points[i][1] for i in ids if points[i][2] == low))
            legs.append((middle(low), middle(high), min(width, 80)))
        # else: a crossbar or the steel at the foot
    if len(legs) != 4:
        raise SystemExit(f"expected four legs, found {len(legs)}")
    out_points, out_faces, index = [], [], {}

    def vertex(p):
        key = tuple(int(round(v)) for v in p)
        if key not in index:
            index[key] = len(out_points)
            out_points.append(key)
        return index[key]

    for a, b, c, paint in kept:
        out_faces.append((vertex(points[a]), vertex(points[b]), vertex(points[c]), paint))
    for foot, head, width in legs:
        # Three corners round the leg, level, at its foot and its top.
        radius = width / math.sqrt(3)
        rings = []
        for centre in (foot, head):
            rings.append([vertex((centre[0] + radius * math.cos(k * 2 * math.pi / 3),
                                  centre[1] + radius * math.sin(k * 2 * math.pi / 3), centre[2])) for k in range(3)])
        for k in range(3):
            a, b = rings[0][k], rings[0][(k + 1) % 3]
            c, d = rings[1][k], rings[1][(k + 1) % 3]
            out_faces += [(a, b, d, YELLOW), (a, d, c, YELLOW)]
    blob = bytearray(struct.pack("<H", len(out_points)))
    for x, y, z in out_points:
        blob += struct.pack("<hhH", x, y, max(z, 0))
    blob += struct.pack("<H", len(out_faces))
    for face in out_faces:
        blob += struct.pack("<HHHB", *face)
    encoded = base64.b64encode(bytes(blob)).decode()
    lines = "\n".join("        " + encoded[i:i + 120] for i in range(0, len(encoded), 120))
    stem = os.path.splitext(os.path.basename(out))[0]
    about = ("    /// The stand's far model (decision 1109): the near one's base and bearings,\n"
             f"    /// its legs as bars. {len(out_points)} vertices, {len(out_faces)} triangles.\n")
    text = ("// Generated by tools/landmarks/ocean_park_wheel_far.py from Map3DOceanParkWheelMesh.swift; do not edit by hand.\n\n"
            f"public enum {stem} {{\n" + about + '    public static let farStand = """\n' + lines + '\n        """\n}\n')
    meshpack.write_mesh_source(out, text, pack, about + meshpack.constants("farStand"))
    print(f"hk-ocean-park-wheel-far: {len(out_points)} vertices, {len(out_faces)} triangles")


if __name__ == "__main__":
    main()
