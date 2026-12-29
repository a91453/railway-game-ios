#!/usr/bin/env python3
"""Write the Ocean Park Ferris wheel's turning parts (decision 1109).

The studio's `hk-ocean-park-wheel.glb` and `-far.glb` hold the wheel's ring
and its 20 cabins in one node, `wheel`, about its axle (`revision-1`'s
README: 「吊廂剛體隨輪旋轉」). Turned as one, the cabins would turn upside
down at the top; so this splits the node into the ring (everything but the
cabins) and one cabin model a colour, each about its middle (the studio
stands every cabin upright with its middle 11.15 m from the axle; the steel
bar it hangs from stays on the ring, 0.62 m from that middle, inside the
cabin wherever the ring has turned it), turns them 19°
anticlockwise as the stand is (`glb_to_swift.py --turn 19`), and writes
them with where each of the 20 cabins hangs, for decision 1110's turning
parts: the ring turning about the axle, each cabin carried round by it and
turning back as much, so it hangs upright.

    python3 -I tools/landmarks/ocean_park_wheel_parts.py \
        DIR/hk-ocean-park-wheel.glb DIR/hk-ocean-park-wheel-far.glb \
        Sources/Map3DMeshData/Map3DOceanParkWheelRotorMesh.swift

`--pack` writes the meshes to `Packs/<enum>.m3mp` beside the Swift file,
which keeps where the cabins hang (decision 2374).

Reads the GLBs with `tools/train-models/glb_to_swift.py` (`--node wheel`'s
`triangles`) and writes its encoding (millimetres, the game's +x east, +y
north, +z up about each part's point).
"""

import importlib.util
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "meshpack"))
import meshpack  # noqa: E402

TURN = 19.0
STEEL, YELLOW, SILVER, DARK, BLUE, TEAL, WHITE = range(7)
MATERIALS = ["steel", "yellow", "silver", "dark", "blue", "roofTeal", "wallWhite"]
COLOURS = {YELLOW: "yellow", BLUE: "blue", TEAL: "teal", WHITE: "white"}
SOURCE = "railway-assets-private-2, game-art-previews/docs/art/hk-ocean-park-landmarks-2026-11/revision-1"


def tool():
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.path.join(here, "..", "train-models", "glb_to_swift.py")
    spec = importlib.util.spec_from_file_location("train_glb_to_swift", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def parts(tris):
    """The triangles joined by their corners (to the millimetre), each a list."""
    parent = {}

    def key(p):
        return tuple(round(v * 1000) for v in p)

    def root(k):
        parent.setdefault(k, k)
        while parent[k] != k:
            parent[k] = parent[parent[k]]
            k = parent[k]
        return k

    for pts, _ in tris:
        a, b, c = (root(key(p)) for p in pts)
        parent[b] = a
        parent[root(c)] = a
    out = {}
    for tri in tris:
        out.setdefault(root(key(tri[0][0])), []).append(tri)
    return list(out.values())


def turned(p, degrees=TURN):
    r = math.radians(degrees)
    return (p[0] * math.cos(r) - p[1] * math.sin(r), p[0] * math.sin(r) + p[1] * math.cos(r), p[2])


def split(tris):
    """The ring's triangles, and each cabin's colour, triangles and middle."""
    ring, cabins = [], []
    for part in parts(tris):
        paints = {paint for _, paint in part}
        colour = paints & set(COLOURS)
        if not colour:
            ring += part
            continue
        points = [p for pts, _ in part for p in pts]
        xs, ys, zs = ([p[k] for p in points] for k in range(3))
        hang = ((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, (min(zs) + max(zs)) / 2)
        cabins.append((COLOURS[colour.pop()], part, hang))
    return ring, cabins


def moved(tris, by):
    return [([tuple(v - d for v, d in zip(p, by)) for p in pts], paint) for pts, paint in tris]


def turned_all(tris):
    return [([turned(p) for p in pts], paint) for pts, paint in tris]


def main():
    (near_glb, far_glb, out), pack = meshpack.take_pack_flag(sys.argv[1:])
    t = tool()
    materials = MATERIALS
    near = t.triangles(near_glb, materials, only="wheel")
    far = t.triangles(far_glb, materials, only="wheel")
    ring, cabins = split(near)
    ring_far, cabins_far = split(far)
    if len(cabins) != 20 or len(cabins_far) != 20:
        raise SystemExit(f"expected 20 cabins near and far, found {len(cabins)} and {len(cabins_far)}")
    models = {"hk-ocean-park-wheel-ring": turned_all(ring), "hk-ocean-park-wheel-ring-far": turned_all(ring_far)}
    for colour in COLOURS.values():
        # One cabin of the colour about its middle; every cabin of a colour
        # is the same shape.
        _, part, hang = next(c for c in cabins if c[0] == colour)
        models["hk-ocean-park-wheel-cabin-" + colour] = turned_all(moved(part, hang))
        _, part, hang = next(c for c in cabins_far if c[0] == colour)
        models["hk-ocean-park-wheel-cabin-" + colour + "-far"] = turned_all(moved(part, hang))
    # Round the wheel from the top, the way the cabins come.
    cabins.sort(key=lambda c: math.atan2(c[2][0], c[2][2]) % (2 * math.pi))
    stem = os.path.splitext(os.path.basename(out))[0]
    lines = [f"// Generated by tools/landmarks/ocean_park_wheel_parts.py from {SOURCE}; do not edit by hand.",
             "// Palette order: " + ", ".join(MATERIALS) + ".", "",
             f"public enum {stem} {{",
             "    /// The ring and each colour's cabin, near and far, by model name (decision 1109).",
             "    public static let encoded: [String: String] = ["]
    for name, tris in models.items():
        text, count = t.encode(tris)
        lines.append(f"        // {count} triangles.")
        lines.append(f'        "{name}": """')
        lines += ["        " + text[i:i + 120] for i in range(0, len(text), 120)]
        lines.append('        """,')
        print(f"{name}: {count} triangles")
    places = ["    /// Each cabin's colour and its middle, metres east, north and",
              "    /// up of the axle, as the wheel stands at the start of a turn.",
              "    public static let cabins: [(colour: String, east: Float, north: Float, up: Float)] = ["]
    for colour, _, hang in cabins:
        e, n, u = turned(hang)
        places.append(f'        ("{colour}", {e:.3f}, {n:.3f}, {u:.3f}),')
    places.append("    ]")
    lines += ["    ]", "", *places, "}", ""]
    meshpack.write_mesh_source(out, "\n".join(lines), pack, "\n".join(places))


if __name__ == "__main__":
    main()
