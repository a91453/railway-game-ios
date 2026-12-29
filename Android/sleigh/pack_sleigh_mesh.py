#!/usr/bin/env python3
"""Decision 1973: Santa's sleigh, as the Android app reads it.

    python3 -I Android/sleigh/pack_sleigh_mesh.py MESH.swift OUT.bin

Reads `Sources/Map3DMeshData/Map3DReindeerMesh.swift`, or its pack
`Packs/Map3DReindeerMesh.m3mp` beside it once it has one (decision 2374; the one
copy of the studio's own model in this repository), and writes the sleigh's mesh as the
bytes it is encoded in. The Gradle build runs it (`santaSleighMesh` in
app/build.gradle.kts), so the repository holds no second copy. Python's own
library only.

The file, little-endian (`SantaSleighMesh.kt`): u16 points, i16 x, y, z in
millimetres each (x ahead, y left, z up), u16 triangles, u16 a, b, c and
u8 paint each.
"""
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools/meshpack'))
import meshpack  # noqa: E402

SLEIGH = 'santa-sleigh-single'


def packed(path):
    meshes = meshpack.load_mesh_file(path)
    if SLEIGH not in meshes:
        raise SystemExit(f'no {SLEIGH} among the meshes of {path}')
    mesh = meshes[SLEIGH]
    points = struct.unpack_from('<H', mesh)[0]
    triangles = struct.unpack_from('<H', mesh, 2 + 6 * points)[0]
    if len(mesh) != 4 + 6 * points + 7 * triangles:
        raise SystemExit(f'{len(mesh)} bytes for {points} points and {triangles} triangles')
    return mesh


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    data = packed(sys.argv[1])
    with open(sys.argv[2], 'wb') as file:
        file.write(data)
