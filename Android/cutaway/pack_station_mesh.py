#!/usr/bin/env python3
"""Decision 1853: the demonstration station's mesh, as the Android app reads it.

    python3 -I Android/cutaway/pack_station_mesh.py MESH.swift OUT.bin

Reads `Sources/Map3DMeshData/Map3DMinquanWestMesh.swift`, or its pack
`Packs/Map3DMinquanWestMesh.m3mp` beside it once it has one (decision 2374; the
one copy of the station's own model in this repository), and writes its groups
as bytes. The Gradle build runs it (`stationCutawayMesh` in app/build.gradle.kts), so the
repository holds no second copy. Python's own library only.

The file, little-endian:

    "SCUT"  u16 version (1)  u16 groups
    each group: u8 length, name (`storey|part|material`), u32 length, mesh

A mesh is as the Swift file encodes it: u16 points, i16 x, y, z in
centimetres each, u16 triangles, u16 a, b, c each.
"""
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools/meshpack'))
import meshpack  # noqa: E402

# A group in the `order` the Swift file keeps beside a pack, which has none.
PLACE = re.compile(r'\("([^"\\]+)", (\d+), (\d+)\)')


def packed(path):
    meshes = meshpack.load_mesh_file(path)
    names = list(meshes)
    if Path(meshpack.pack_path(path)).exists():
        names = [name for name, _, _ in PLACE.findall(Path(path).read_text(encoding='utf-8'))]
        if sorted(names) != sorted(meshes):
            raise SystemExit(f'the order in {path} does not name the groups of its pack')
    out = [b'SCUT', struct.pack('<HH', 1, len(names))]
    for name in names:
        mesh = meshes[name]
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
    data = packed(sys.argv[1])
    with open(sys.argv[2], 'wb') as file:
        file.write(data)
