#!/usr/bin/env python3
"""Decision 2335: the 3D map's street vehicles, as the Android app reads them.

    python3 -I Android/street/pack_street_vehicles.py MESH_FOLDER BUSES.bin OUT.bin

Reads the encoded meshes in `Sources/Map3DMeshData` (the one copy of them in
this repository; from a Swift file or its pack, decision 2374), puts each vehicle together as the iOS app does
(`Map3DTaiwanCars`, `Map3DJapanCars`, `Map3DHongKongVehicles`,
`Map3DScooterModels`, `Map3DStreetVehiclesWaveB1`) and writes them in one file.
The Gradle build runs it (`streetVehicleMeshes` in app/build.gradle.kts). The
three single-deck buses have no encoded mesh, as Swift code makes them:
`buses.bin` holds what it made (`Android/street/README.md`). Python's own
library only.

The file, little-endian (`StreetVehicleMeshes.kt`), is one mesh after another:
u8 length and the name; u8 paints, each u32 ABGR (alpha 0: the vehicle's own
paint) and u8 1 for a lamp; u16 points, each i16 x, y, z in millimetres (x
ahead, y left, z up); u16 triangles, each u16 a, b, c and u8 paint.
"""
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools/meshpack'))
import meshpack  # noqa: E402

TAIWAN = [0xff342e2b, 0xff4f4641, 0xffa8a09a, 0xff3d3126, 0x00f4f7f7, 0xffd6f4ff, 0xff2f40e0, 0xffe6f1f4]
JAPAN = [0xff514b46, 0xff60564f, 0xff99908a, 0xffa6937a, 0x00f0efed, 0xffa6e2ff, 0xff4e5cb6, 0xff81c5e5]
HONG_KONG = [
    0x00f4f7f7, 0xff362f2b, 0xff514b46, 0xff7b746e, 0xffd2cdc8, 0xff99d0eb, 0xff99d0eb, 0xffc8d6dc, 0xffa2b9d9, 0xffa2b9d9,
    0xff5a73b8, 0xff5a73b8, 0xff2f40e0, 0xffa6e2ff, 0xffa6e2ff,
]
SCOOTERS = [
    0x00ffffff, 0xff342e2b, 0xff2e2926, 0xff847f7a, 0xff3d3633, 0xff38322e, 0xffefece9, 0xff36312e, 0xff553b2e, 0xffd6f4ff,
    0xff2f40e0, 0xffeef2f2, 0xff6bc8ff, 0xff3d3126, 0xffb56d2f, 0xff4a57e8, 0xff664a3e, 0xffa0c4ed,
]
LORRIES = [
    0xff514b46, 0xff60564f, 0xff99908a, 0xffa6937a, 0x00f0efed, 0xfff0efed, 0xff4e5cb6, 0xffb56d2f, 0xff4a90a8, 0xff6d787e,
    0xffa6e2ff, 0xff6675d3, 0xff81c5e5,
]
TOP_CASE = 7
MINIBUS_CREAM, ROOF_SILVER, ROOF_SIGN = 0xff99d0eb, 0xffd2cdc9, 0xffe6f1f4
LOW_FLOOR_ACCENT = 0xffa8784e

# The vehicle, its mesh there, and for Hong Kong's the size it is fitted to, millimetres.
CARS = {
    'car': 'tw-sedan', 'van': 'tw-van', 'suv': 'tw-suv', 'yellowTaxi': 'tw-taxi',
    'keiWagon': 'jp-kei-wagon', 'keiTruck': 'jp-kei-truck',
}
HONG_KONGS = {
    'doubleDecker': ('hk-double-decker', (12100, 2500, 4400)),
    'minibus': ('hk-minibus', (7000, 2100, 2750)),
    'taxi': ('hk-taxi', (4400, 1840, 1450)),
}
RIDDEN = {
    'scooter': ['scooter-far'],
    'scooterPair': ['scooter-pair-far'],
    'stepScooter': ['scooter-step', 'scooter-rider'],
    'stepScooterPair': ['scooter-step', 'scooter-rider', 'scooter-pillion'],
    'electricScooter': ['scooter-electric', 'scooter-rider'],
    'deliveryScooter': ['scooter-delivery', 'scooter-rider'],
}
# `StreetVehiclesWaveB1`'s, in the order they are written: a pack keeps none.
WAVE_B1 = [
    'veh-fire-truck', 'veh-fire-truck-far', 'veh-ambulance', 'veh-ambulance-far', 'veh-logistics-van', 'veh-logistics-van-far',
    'veh-box-truck', 'veh-box-truck-far', 'veh-semi-flatbed', 'veh-semi-flatbed-far', 'veh-tow-truck', 'veh-tow-truck-far',
    'veh-dump-truck', 'veh-dump-truck-far', 'car-sedan-far', 'car-compact-far',
]
BUSES = {'bus-low-floor': 'bus', 'bus-coach': 'coachBus', 'bus-midi': 'midiBus'}


def encoded(folder, name):
    """Each mesh of one of the enums: its points and its faces."""
    meshes = meshpack.load_mesh_file(Path(folder) / f'Map3D{name}Mesh.swift')
    return {key: decoded(mesh, key) for key, mesh in meshes.items()}


def decoded(data, name):
    count = struct.unpack_from('<H', data)[0]
    points = [struct.unpack_from('<3h', data, 2 + 6 * i) for i in range(count)]
    at = 2 + 6 * count
    triangles = struct.unpack_from('<H', data, at)[0]
    if len(data) != at + 2 + 7 * triangles:
        raise SystemExit(f'{name}: {len(data)} bytes for {count} points and {triangles} triangles')
    return points, [struct.unpack_from('<3HB', data, at + 2 + 7 * i) for i in range(triangles)]


def painted(colours, lamps):
    return [(colour, index in lamps) for index, colour in enumerate(colours)]


def fitted(mesh, size, vehicle):
    """`Map3DHongKongVehicles.model`: to its size, on its wheels, its roof in its own paint."""
    points, faces = mesh
    low = [min(p[axis] for p in points) for axis in range(3)]
    high = [max(p[axis] for p in points) for axis in range(3)]
    middle = [(low[0] + high[0]) / 2, (low[1] + high[1]) / 2, low[2]]
    exact = [[(p[a] - middle[a]) * size[a] / (high[a] - low[a]) for a in range(3)] for p in points]
    paints = painted(HONG_KONG, {6, 9, 11, 12, 14})
    body, silver, sign = 0, len(paints), len(paints) + 1
    paints += [(ROOF_SILVER, False), (ROOF_SIGN, True)]
    paints += [(shaded(ROOF_SIGN, share), True) for share in (0.92, 0.80, 0.70, 0.86)]
    out = []
    for a, b, c, paint in faces:
        corners = [exact[i] for i in (a, b, c)]
        lowest = min(p[2] for p in corners)
        colour, lamp = paints[paint]
        # Any lit cream is left as it is: it is a lamp.
        if vehicle == 'minibus' and colour == MINIBUS_CREAM and not lamp and lowest > size[2] - 400:
            paint = body
        if vehicle == 'taxi' and colour >> 24 == 0 and lowest > size[2] - 200 and upward(corners) > 0.8:
            paint = silver
        out.append((a, b, c, paint))
    points = [tuple(round(n) for n in p) for p in exact]
    if vehicle == 'taxi':
        # `addRoofSign`: a lit box on the roof.
        first = len(points)
        x, y, z = (-370, -130), (-250, 250), (size[2] - 20, size[2] + 140)
        points += [(i, j, k) for k in z for i, j in ((x[1], y[0]), (x[1], y[1]), (x[0], y[1]), (x[0], y[0]))]
        quads = [((4, 5, 6, 7), sign)] + [((i, (i + 1) % 4, (i + 1) % 4 + 4, i + 4), sign + 1 + n) for n, i in enumerate((0, 3, 2, 1))]
        for (a, b, c, d), paint in quads:
            out += [(first + a, first + b, first + c, paint), (first + a, first + c, first + d, paint)]
    return paints, points, out


def shaded(colour, share):
    return colour & 0xff000000 | sum(int((colour >> bit & 0xff) * share + 0.5) << bit for bit in (0, 8, 16))


def upward(corners):
    u, v = ([corners[i][axis] - corners[0][axis] for axis in range(3)] for i in (1, 2))
    normal = u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]
    size = sum(n * n for n in normal) ** 0.5
    return normal[2] / size if size else 0


def together(meshes, leaves_out=None):
    points, faces = [], []
    for more, triangles in meshes:
        first = len(points)
        points += more
        faces += [(a + first, b + first, c + first, paint) for a, b, c, paint in triangles if paint != leaves_out]
    return points, faces


def buses(path):
    data = Path(path).read_bytes()
    at = 0
    while at < len(data):
        name = data[at + 1:at + 1 + data[at]].decode('ascii')
        at += 1 + data[at]
        count = data[at]
        paints = [struct.unpack_from('<IB', data, at + 1 + 5 * i) for i in range(count)]
        at += 1 + 5 * count
        points = struct.unpack_from('<H', data, at)[0]
        length = 2 + 6 * points
        length += 2 + 7 * struct.unpack_from('<H', data, at + length)[0]
        yield name, [(colour, lamp != 0) for colour, lamp in paints], *decoded(data[at:at + length], name)
        at += length


def written(name, paints, points, faces):
    # Only the points and paints its faces use.
    used = sorted({i for face in faces for i in face[:3]})
    paint_used = sorted({face[3] for face in faces})
    new = {old: i for i, old in enumerate(used)}
    new_paint = {old: i for i, old in enumerate(paint_used)}
    out = bytes([len(name)]) + name.encode('ascii') + bytes([len(paint_used)])
    out += b''.join(struct.pack('<IB', *paints[i]) for i in paint_used)
    out += struct.pack('<H', len(used)) + b''.join(struct.pack('<3h', *points[i]) for i in used)
    return out + struct.pack('<H', len(faces)) + b''.join(struct.pack('<3HB', new[a], new[b], new[c], new_paint[p]) for a, b, c, p in faces)


def packed(folder, bus_file):
    out = []
    cars = {key: (mesh, TAIWAN, {5, 6, 7}) for key, mesh in encoded(folder, 'TaiwanCars').items()}
    cars.update({key: (mesh, JAPAN, {5, 6}) for key, mesh in encoded(folder, 'JapanCars').items()})
    for vehicle, key in CARS.items():
        mesh, colours, lamps = cars[key]
        out.append(written(vehicle, painted(colours, lamps), *mesh))
    hong_kong = encoded(folder, 'HongKongVehicles')
    for vehicle, (key, size) in HONG_KONGS.items():
        out.append(written(vehicle, *fitted(hong_kong[key], size, vehicle)))
    scooters = encoded(folder, 'Scooter')
    for vehicle, parts in RIDDEN.items():
        # The pillion sits where the top case is.
        mesh = together([scooters[part] for part in parts], TOP_CASE if vehicle == 'stepScooterPair' else None)
        out.append(written(vehicle, painted(SCOOTERS, {9, 10}), *mesh))
    for key, paints, points, faces in buses(bus_file):
        out.append(written(BUSES[key], paints, points, faces))
        if key == 'bus-low-floor':
            # The game's own low-floor bus: its stripes in its own colour, not the vehicle's.
            own = [(colour if colour >> 24 else shaded(LOW_FLOOR_ACCENT, (colour & 0xff) / 255), lamp) for colour, lamp in paints]
            out.append(written('lowFloorBus', own, points, faces))
    lorries = encoded(folder, 'StreetVehiclesWaveB1')
    if sorted(lorries) != sorted(WAVE_B1):
        raise SystemExit('Map3DStreetVehiclesWaveB1Mesh and WAVE_B1 do not have the same vehicles')
    for key in WAVE_B1:
        out.append(written(key, painted(LORRIES, {10, 11, 12}), *lorries[key]))
    return b''.join(out)


if __name__ == '__main__':
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    Path(sys.argv[3]).write_bytes(packed(sys.argv[1], sys.argv[2]))
