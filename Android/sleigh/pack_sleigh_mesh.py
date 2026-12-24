#!/usr/bin/env python3
"""Decision 1973: Santa's sleigh, as the Android app reads it.

    python3 -I Android/sleigh/pack_sleigh_mesh.py MESH.swift OUT.bin

Reads `Sources/Map3DMeshData/Map3DReindeerMesh.swift` (the one copy of the
studio's own model in this repository) and writes the sleigh's mesh as the
bytes it is encoded in. The Gradle build runs it (`santaSleighMesh` in
app/build.gradle.kts), so the repository holds no second copy. Python's own
library only.

The file, little-endian (`SantaSleighMesh.kt`): u16 points, i16 x, y, z in
millimetres each (x ahead, y left, z up), u16 triangles, u16 a, b, c and
u8 paint each.
"""
import base64
import re
import struct
import sys

SLEIGH = re.compile(r'"santa-sleigh-single": """\n(.*?)"""', re.S)


def packed(source):
    found = SLEIGH.findall(source)
    if len(found) != 1:
        raise SystemExit('the mesh file is not in the form this tool reads')
    mesh = base64.b64decode(''.join(found[0].split()), validate=True)
    points = struct.unpack_from('<H', mesh)[0]
    triangles = struct.unpack_from('<H', mesh, 2 + 6 * points)[0]
    if len(mesh) != 4 + 6 * points + 7 * triangles:
        raise SystemExit(f'{len(mesh)} bytes for {points} points and {triangles} triangles')
    return mesh


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    with open(sys.argv[1], encoding='utf-8') as file:
        data = packed(file.read())
    with open(sys.argv[2], 'wb') as file:
        file.write(data)
