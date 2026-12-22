#!/usr/bin/env python3
"""Whether trains pass through the depot kit's sheds (decision 1820).

    python3 -I tools/rail-depots/depot_kit_check.py                 # the meshes the game carries
    python3 -I tools/rail-depots/depot_kit_check.py DIR/depot-shed-2track.glb DIR/depot-shed-4track.glb

Every triangle of a shed is tried against the box each of its tracks needs
clear, |across| < 2.2 m and 0 < height < 6.2 m over its whole length, by
separating axes (not by sampling). Then the lowest thing over each track,
with the shed stood as the game stands it (its floor `SINK` under the rails'
top), is held against the height each kind of depot needs
(`Map3DDepotYardKit.System.clearHeight`), which says the kinds of depot the
shed may stand at. Red (exit 1) when a triangle stands in a box, or when a
shed is too low for a metro's depot.
"""
import argparse
import base64
import os
import re
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "train-models"))
import glb_to_swift  # noqa: E402

HALF, HEIGHT = 2.2, 6.2
#: `Map3DRealDepotKit.railTop`: the rails' top over the shed's floor.
SINK = 0.41
#: `Map3DDepotYardKit.System.clearHeight`, the rails' top to a portal.
SYSTEMS = {"metro": 6.0, "lightRail": 6.3, "taiwanRail": 7.2}
SLOTS = {"depot-shed-2track": (-2.6, 2.6), "depot-shed-4track": (-7.8, -2.6, 2.6, 7.8)}
#: Touching a box (the floor's top is its underside) is not standing in it.
TOUCH = 1e-3
MESH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Sources", "Map3DMeshData", "Map3DRealDepotKitMesh.swift")


def read_swift(text):
    """Each shed of the game's mesh file: its triangles, corners (x along,
    y left, z up) in metres, by its name."""
    sheds = {}
    for name, body in re.findall(r'"([\w-]+)": """\n(.*?)"""', text, re.S):
        data = base64.b64decode("".join(body.split()))
        count = struct.unpack_from("<H", data)[0]
        points = [tuple(v / 1000 for v in struct.unpack_from("<3h", data, 2 + 6 * i)) for i in range(count)]
        at = 2 + 6 * count
        faces = struct.unpack_from("<H", data, at)[0]
        sheds[name] = [tuple(points[i] for i in struct.unpack_from("<3H", data, at + 2 + 7 * f)) for f in range(faces)]
    return sheds


def read_glb(path):
    """The triangles of a GLB, as `read_swift` gives them."""
    gltf, _ = glb_to_swift.read_glb(path)
    materials = [material.get("name") for material in gltf["materials"]]
    return [tuple(points) for points, _ in glb_to_swift.triangles(path, materials)]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def meets(triangle, low, high):
    """Whether the triangle reaches inside the box from `low` to `high`
    (separating axes: the box's three, the triangle's face, and each edge
    of one across each of the other)."""
    middle = [(a + b) / 2 for a, b in zip(low, high)]
    half = [(b - a) / 2 - TOUCH for a, b in zip(low, high)]
    points = [[p[i] - middle[i] for i in range(3)] for p in triangle]
    edges = [[points[(k + 1) % 3][i] - points[k][i] for i in range(3)] for k in range(3)]
    unit = ((1, 0, 0), (0, 1, 0), (0, 0, 1))
    for axis in (*unit, cross(edges[0], edges[1]), *(cross(u, e) for u in unit for e in edges)):
        if max(map(abs, axis)) < 1e-12:
            continue
        reach = sum(h * abs(a) for h, a in zip(half, axis))
        along = [sum(p[i] * axis[i] for i in range(3)) for p in points]
        if min(along) >= reach or max(along) <= -reach:
            return False
    return True


def lowest_over(triangles, slot):
    """The lowest thing over the track at `slot`: of every triangle, the
    part within its box's width, higher than a platform's top."""
    found = []
    for triangle in triangles:
        part = list(triangle)
        for side in (1, -1):
            clipped = []
            for a, b in zip(part, part[1:] + part[:1]):
                da, db = HALF - TOUCH - side * (a[1] - slot), HALF - TOUCH - side * (b[1] - slot)
                if da >= 0:
                    clipped.append(a)
                if (da > 0 > db) or (da < 0 < db):
                    t = da / (da - db)
                    clipped.append(tuple(p + (q - p) * t for p, q in zip(a, b)))
            part = clipped
            if not part:
                break
        if part and min(p[2] for p in part) > 0.5:
            found.append(min(p[2] for p in part))
    return min(found, default=float("inf"))


def check(name, triangles):
    """What stands in a track's box of the shed `name`, as text, and the
    systems its lowest beam leaves room for."""
    slots = next((slots for key, slots in SLOTS.items() if key in name), None)
    if slots is None:
        raise SystemExit(f"{name}: not one of the kit's sheds ({', '.join(SLOTS)})")
    ends = min(p[0] for t in triangles for p in t), max(p[0] for t in triangles for p in t)
    faults = []
    for slot in slots:
        inside = [t for t in triangles if meets(t, (ends[0], slot - HALF, 0), (ends[1], slot + HALF, HEIGHT))]
        if inside:
            faults.append(f"track {slot:+.1f}: {len(inside)} triangle(s) in its box, the first at "
                          f"{tuple(round(sum(p[i] for p in inside[0]) / 3, 2) for i in range(3))}")
    clear = min(lowest_over(triangles, slot) for slot in slots)
    return faults, clear, [system for system, need in SYSTEMS.items() if clear - SINK >= need]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("glb", nargs="*", help="GLBs to check in place of the game's meshes")
    options = parser.parse_args(argv)
    if options.glb:
        sheds = {os.path.splitext(os.path.basename(path))[0]: read_glb(path) for path in options.glb}
    else:
        with open(MESH, encoding="utf-8") as file:
            sheds = read_swift(file.read())
    red = not sheds
    for name, triangles in sheds.items():
        faults, clear, systems = check(name, triangles)
        print(f"{name}: {len(triangles)} triangles, lowest over a track {clear:.2f} m, {clear - SINK:.2f} m over the rails: "
              f"{', '.join(systems) or 'no depot'}")
        for fault in faults:
            print(f"  RED {fault}")
        if "metro" not in systems:
            print("  RED too low for a metro's depot")
        red = red or bool(faults) or "metro" not in systems
    return 1 if red else 0


if __name__ == "__main__":
    sys.exit(main())
