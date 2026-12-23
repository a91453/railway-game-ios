#!/usr/bin/env python3
"""Decision 1853: the demonstration station's mesh, as the Android app reads it.

    python3 -I Android/cutaway/pack_station_mesh.py MESH.swift OUT.bin

Reads `Sources/Map3DMeshData/Map3DMinquanWestMesh.swift` (the one copy of the
station's own model in this repository) and writes its groups as bytes. The
Gradle build runs it (`stationCutawayMesh` in app/build.gradle.kts), so the
repository holds no second copy. Python's own library only.

The file, little-endian:

    "SCUT"  u16 version (1)  u16 groups
    each group: u8 length, name (`storey|part|material`), u32 length, mesh

A mesh is as the Swift file encodes it: u16 points, i16 x, y, z in
centimetres each, u16 triangles, u16 a, b, c each.
"""
import base64
import re
import struct
import sys

GROUP = re.compile(r'\("([^"\\]+)", """\n(.*?)"""\)', re.S)


def packed(source):
    groups = GROUP.findall(source)
    if not groups or len(groups) != source.count('", """'):
        raise SystemExit('the mesh file is not in the form this tool reads')
    out = [b'SCUT', struct.pack('<HH', 1, len(groups))]
    for name, text in groups:
        mesh = base64.b64decode(''.join(text.split()), validate=True)
        points = struct.unpack_from('<H', mesh)[0]
        triangles = struct.unpack_from('<H', mesh, 2 + 6 * points)[0]
        if len(mesh) != 4 + 6 * points + 6 * triangles:
            raise SystemExit(f'{name}: {len(mesh)} bytes for {points} points and {triangles} triangles')
        label = name.encode()
        out += [struct.pack('<B', len(label)), label, struct.pack('<I', len(mesh)), mesh]
    return b''.join(out)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    with open(sys.argv[1], encoding='utf-8') as file:
        data = packed(file.read())
    with open(sys.argv[2], 'wb') as file:
        file.write(data)
