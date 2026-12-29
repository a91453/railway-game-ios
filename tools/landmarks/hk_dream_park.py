#!/usr/bin/env python3
"""Decision 1110: write the local studio's fairy-tale theme park (Hong Kong,
Penny's Bay) into the game, laid out as the studio's `layout.json` lays it
(no third-party modules).

    python3 -I tools/landmarks/hk_dream_park.py \
        --art ../railway-assets-private-2/game-art-previews/docs/art \
        --out Sources/Map3DMeshData

The studio made the park as seven briefs (`hk-dream-castle-2026-11`
revision 2, `hk-park-layout-2026-11` revision 1 with its `layout.json`,
`hk-park-main-street-2026-11`, `hk-park-rides-2026-11` and
`hk-park-zones-north-2026-11` revision 1, `hk-park-zones-south-2026-11`
revision 2) whose models stand in the park's own metres (+x east, +y north,
the castle's middle at the origin). This tool

- places every model as `layout.json` does (turned anticlockwise by its
  `rotZ_deg`, moved to its `x`, `y`, `z`) and writes each registered
  landmark (``Map3DLandmarkRegistration``) as `glb_to_swift.py` would: its
  footprint's middle at its origin, its foot at 0, its materials in the
  order of its own palette;
- joins each row of the main street's six shops into one landmark, and cuts
  the park's paths, lawns and trees (680 m by 560 m) into a west and an east
  half at the castle's meridian, each tree and slab going to the half its
  middle is in, so neither reaches past the encoding's 327 m;
- lifts the moat to the ground: the game draws its ground over anything
  under it, so the water the studio laid 2.4 m down (the castle's island and
  the moat's banks with it) is set on the ground, its surface
  ``MOAT_SURFACE`` up, the island's top ``ISLAND_TOP`` up, and all above the
  park's ground that much higher in the castle (``moat_height``);
- leaves out of each ride the parts that turn (the carousel's turntable,
  the teacups' turntable and its three cup plates, the two spinners' arms)
  and writes them, each about its own axle, in `tools/train-models`' format
  (x front, y left, z up, millimetres), for the model pack, with where
  their axles stand in their landmark (`Map3DHKDreamPark.swift` reads the
  printed pivots).

It prints each landmark's latitude, longitude, size and palette for its
registration. `--pack` writes the meshes to `Packs/<enum>.m3mp` beside the
Swift files, which then only name them (decision 2374).
"""

import argparse
import base64
import json
import math
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb_to_swift  # noqa: E402
import ground_plate  # noqa: E402
import meshpack  # noqa: E402  (glb_to_swift puts its folder on the path)

# PARK.md §7: the park's origin (the castle's middle) and its metres.
ORIGIN = (22.31263, 114.04108)
METRES_PER_DEGREE_EAST = 102_985.0
METRES_PER_DEGREE_NORTH = 110_750.0

# The moat lifted to the ground (``moat_height``): its water's bottom on the
# ground, its surface and the island's top this far up (metres).
MOAT_BOTTOM = -2.8
MOAT_WATER = -2.4
MOAT_SURFACE = 0.10
ISLAND_TOP = 0.40

# The studio's material names and the game's colours they stand for
# (PARK.md §5, hk-park-layout §4), as Swift expressions.
COLOURS = {
    "awning": "Map3DPalette.awningCream", "blue": "Map3DPalette.canopy", "brick": "Map3DPalette.redBrick",
    "cream": "Map3DPalette.wallCream", "dark": "Map3DPalette.dark", "gold": "Map3DPalette.gold",
    "granite": "Map3DPalette.granite", "lawn": "Map3DPalette.park", "leaf": "Map3DPalette.crown",
    "leafDark": "Map3DPalette.signs[3]", "ochre": "Map3DPalette.gold", "orange": "Map3DPalette.e500Orange",
    "pink": "Map3DPalette.signs[0]", "plaza": "Map3DPalette.plaza", "roofBlue": "Map3DPalette.canopy",
    "roofRed": "Map3DPalette.lantern", "roofTeal": "Map3DPalette.templeTeal", "rust": "Map3DPalette.heritageBrick",
    "silver": "Map3DPalette.mtrRoofSilver", "slate": "Map3DPalette.roofSlate", "snow": "Map3DPalette.ground",
    "steel": "Map3DPalette.steel", "stone": "Map3DPalette.stone", "stoneLavender": "Map3DPalette.tunnelWall",
    "stonePurple": "Map3DPalette.stonePink", "timber": "Map3DPalette.timber", "timberDark": "Map3DPalette.timberSiding",
    "trimBlue": "Map3DPalette.trimBlue", "trunk": "Map3DPalette.trunk", "wallWhite": "Map3DPalette.tileWhite",
    "water": "Map3DPalette.water", "yellow": "Map3DPalette.platformEdge",
}
# Two names for one colour are one palette entry (the studio's roof blue is
# the canopy's blue).
SAME = {"roofBlue": "blue"}

# The parts of the rides that turn: model, node, the node it rides on, and
# its seconds a turn (anticlockwise seen from above when positive).
TURNING = [
    ("hk-park-carousel", "turntable", None, 18.0),
    ("hk-park-teacups", "turntable", None, 14.0),
    ("hk-park-teacups", "sub1", "turntable", -6.0),
    ("hk-park-teacups", "sub2", "turntable", -6.0),
    ("hk-park-teacups", "sub3", "turntable", -6.0),
    ("hk-park-arm-spinner", "arms", None, 9.0),
    ("hk-park-rocket-spinner", "arms", None, 8.0),
]


def nodes_of(path):
    """Each mesh node's name, world translation (east, north, up) and its
    triangles in its own frame ((east, north, up) * 3, material name)."""
    gltf, blob = glb_to_swift.read_glb(path)
    parents = {}
    for index, node in enumerate(gltf["nodes"]):
        for child in node.get("children", []):
            parents[child] = index
    out = []
    for index, node in enumerate(gltf["nodes"]):
        if "mesh" not in node:
            continue
        if "matrix" in node or "rotation" in node or "scale" in node:
            raise SystemExit(f"{path}: node {node.get('name')} is turned or scaled")
        at, walk = [0.0, 0.0, 0.0], index
        while walk is not None:
            t = gltf["nodes"][walk].get("translation", (0, 0, 0))
            at = [at[k] + t[k] for k in range(3)]
            walk = parents.get(walk)
        # glTF (+x east, +y up, +z south) onto (+x east, +y north, +z up).
        place = (at[0], -at[2], at[1])
        triangles = []
        for prim in gltf["meshes"][node["mesh"]]["primitives"]:
            if prim.get("mode", 4) != 4:
                raise SystemExit(f"{path}: only triangle lists are read")
            name = gltf["materials"][prim["material"]]["name"]
            pos = glb_to_swift.accessor(gltf, blob, prim["attributes"]["POSITION"])
            idx = glb_to_swift.accessor(gltf, blob, prim["indices"]) if "indices" in prim else list(range(len(pos)))
            for k in range(0, len(idx), 3):
                corners = tuple((pos[i][0], -pos[i][2], pos[i][1]) for i in idx[k:k + 3])
                triangles.append((corners, name))
        out.append((node.get("name", ""), place, gltf["nodes"][index].get("name"), triangles, parents.get(index)))
    return out


def turned(point, degrees):
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    return (point[0] * c - point[1] * s, point[0] * s + point[1] * c, point[2])


def moat_height(z, castle):
    """Decision 1110: a height in the park's metres with the moat lifted to
    the ground: the water's bottom on it, its surface ``MOAT_SURFACE`` up,
    the island's top ``ISLAND_TOP`` up; above the park's ground the castle
    stands that much higher, the moat's banks, plaza and towers outside it
    as they were."""
    if z <= MOAT_WATER:
        return max(z - MOAT_BOTTOM, 0) * MOAT_SURFACE / (MOAT_WATER - MOAT_BOTTOM)
    if z < 0:
        return MOAT_SURFACE + (z - MOAT_WATER) * (ISLAND_TOP - MOAT_SURFACE) / -MOAT_WATER
    return z + ISLAND_TOP if castle else z


def placed(item, art, leave_out=(), keep_only=None):
    """The triangles of `layout.json`'s `item` in the park's metres, its
    `leave_out` nodes left out (or only its `keep_only` node), and those
    nodes' places."""
    path = os.path.join(art, item["folder"], item["model"] + ".glb")
    return placed_path(path, item, leave_out, keep_only)


def placed_path(path, item, leave_out=(), keep_only=None):
    triangles = []
    for name, at, _, tris, _ in nodes_of(path):
        if name in leave_out or (keep_only is not None and name != keep_only):
            continue
        for corners, material in tris:
            moved = []
            for p in corners:
                q = turned((p[0] + at[0], p[1] + at[1], p[2] + at[2]), item["rotZ_deg"])
                moved.append((q[0] + item["x"], q[1] + item["y"], q[2] + item.get("z", 0.0)))
            triangles.append((tuple(moved), material))
    return triangles


def lifted(triangles, castle):
    return [(tuple((p[0], p[1], moat_height(p[2], castle)) for p in corners), m) for corners, m in triangles]


def encode_landmark(triangles, materials, shift):
    """`glb_to_swift.py`'s encoding of `triangles` moved by `shift` (east,
    north, up), welded at 1 cm."""
    keys, points, out_tris = {}, [], []
    for corners, material in triangles:
        paint = materials.index(SAME.get(material, material))
        local = []
        for p in corners:
            key = tuple(round((p[k] - shift[k]) * 100) for k in range(3))
            if key not in keys:
                keys[key] = len(points)
                points.append(key)
            local.append(keys[key])
        a, b, c = local
        if a != b and b != c and a != c:
            out_tris.append((a, b, c, paint))
    if len(points) > 65535 or len(out_tris) > 65535:
        raise SystemExit("too many vertices or triangles")
    out = bytearray(struct.pack("<H", len(points)))
    for x, y, z in points:
        if not (-32768 <= x <= 32767 and -32768 <= y <= 32767 and 0 <= z <= 65535):
            raise SystemExit(f"vertex {(x, y, z)} cm out of range")
        out += struct.pack("<hhH", x, y, z)
    out += struct.pack("<H", len(out_tris))
    for a, b, c, paint in out_tris:
        out += struct.pack("<HHHB", a, b, c, paint)
    return bytes(out), len(points), len(out_tris)


def encode_part(triangles, materials, pivot):
    """`tools/train-models/glb_to_swift.py`'s encoding (x front, y left,
    z up, millimetres) of `triangles` about `pivot`, the part facing east."""
    keys, points, out_tris = {}, [], []
    for corners, material in triangles:
        paint = materials.index(SAME.get(material, material))
        local = []
        for p in corners:
            key = tuple(round((p[k] - pivot[k]) * 1000) for k in range(3))
            if key not in keys:
                keys[key] = len(points)
                points.append(key)
            local.append(keys[key])
        a, b, c = local
        if a != b and b != c and a != c:
            out_tris.append((a, b, c, paint))
    out = bytearray(struct.pack("<H", len(points)))
    for x, y, z in points:
        if not all(-32768 <= v <= 32767 for v in (x, y, z)):
            raise SystemExit(f"vertex {(x, y, z)} mm out of range")
        out += struct.pack("<hhh", x, y, z)
    out += struct.pack("<H", len(out_tris))
    for a, b, c, paint in out_tris:
        out += struct.pack("<HHHB", a, b, c, paint)
    return bytes(out), len(points), len(out_tris)


def lightened(far, near):
    """Decision 1110 (continued): a ride's base whose far model the turning
    parts left with more than half its near one's triangles (the test's
    rule): its biggest triangles, and those that hold its box's sides, so
    it still stands as wide and as tall where the near one does."""
    most = len(near) // 2
    if len(far) <= most:
        return far
    def area(t):
        (a, b, c), _ = t
        u = [b[k] - a[k] for k in range(3)]
        v = [c[k] - a[k] for k in range(3)]
        n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        return (n[0] ** 2 + n[1] ** 2 + n[2] ** 2) ** 0.5
    low, high = bounds(far)
    keep = set()
    for k in range(3):
        for edge, pick in ((low[k], min), (high[k], max)):
            keep.add(min(range(len(far)), key=lambda i: abs(pick(p[k] for p in far[i][0]) - edge)))
    order = sorted((i for i in range(len(far)) if i not in keep), key=lambda i: -area(far[i]))
    chosen = sorted(keep | set(order[:most - len(keep)]))
    return [far[i] for i in chosen]


def bounds(triangles):
    xs = [p[0] for c, _ in triangles for p in c]
    ys = [p[1] for c, _ in triangles for p in c]
    zs = [p[2] for c, _ in triangles for p in c]
    return (min(xs), min(ys), min(zs)), (max(xs), max(ys), max(zs))


def materials_of(triangles):
    names = []
    for _, m in triangles:
        m = SAME.get(m, m)
        if m not in names:
            names.append(m)
    return names


def centroid(corners):
    return tuple(sum(p[k] for p in corners) / 3 for k in range(3))


def parts_by_middle(triangles):
    """`triangles` grouped into the parts joined through shared corners
    (a tree, a slab), each with its footprint's middle."""
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    def key(p):
        return tuple(round(v * 100) for v in p)

    for corners, _ in triangles:
        a = find(key(corners[0]))
        for p in corners[1:]:
            b = find(key(p))
            if a != b:
                parent[b] = a
    groups = {}
    for t in triangles:
        groups.setdefault(find(key(t[0][0])), []).append(t)
    out = []
    for tris in groups.values():
        (x0, y0, _), (x1, y1, _) = bounds(tris)
        out.append(((x0 + x1) / 2, (y0 + y1) / 2, tris))
    return out


def swift_file(enum, source, models):
    lines = [
        f"// Generated by tools/landmarks/hk_dream_park.py from {source}; do not edit by hand.",
        "",
        f"public enum {enum} {{",
        "    /// Each model's encoded mesh, by its name (decision 1110).",
        "    public static let encoded: [String: String] = [",
    ]
    for name, data, v, t, palette in models:
        text = base64.b64encode(data).decode()
        lines.append(f"        // {v} vertices, {t} triangles; palette {', '.join(palette)}.")
        lines.append(f'        "{name}": """')
        for i in range(0, len(text), 120):
            lines.append("        " + text[i:i + 120])
        lines.append('        """,')
    lines += ["    ]", "}", ""]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--art", required=True, help="railway-assets-private-2's game-art-previews/docs/art")
    parser.add_argument("--out", required=True, help="Sources/Map3DMeshData")
    parser.add_argument("--report", help="write the registrations' numbers as JSON here")
    parser.add_argument("--pack", action="store_true", help=meshpack.PACK_HELP)
    a = parser.parse_args()
    layout = json.load(open(os.path.join(a.art, "hk-park-layout-2026-11/revision-1/layout.json")))
    items = layout["items"]

    def item(model, nth=0):
        found = [i for i in items if i["model"] == model]
        return found[nth]

    rides_turning = {}
    for model, node, carrier, seconds in TURNING:
        rides_turning.setdefault(model, []).append((node, carrier, seconds))

    def far_of(it):
        return dict(it, model=it["model"] + "-far")

    # Each landmark: id, its group's enum, its near and far triangles, and
    # whether it is the castle (lifted with the island) or the moat's banks.
    landmarks = []

    def add(ident, enum, near, far, turning=None):
        landmarks.append(dict(id=ident, enum=enum, near=near, far=far, turning=turning or []))

    castle = item("hk-dream-castle")
    add("hk-dream-castle", "Map3DHKDreamParkCastle", lifted(placed(castle, a.art), True), lifted(placed(far_of(castle), a.art), True))
    grounds = item("hk-park-castle-grounds")
    add("hk-park-castle-grounds", "Map3DHKDreamParkCastle", lifted(placed(grounds, a.art), False),
        lifted(placed(far_of(grounds), a.art), False))
    paths = item("hk-park-paths-trees")
    for half, west in (("west", True), ("east", False)):
        def side(tris):
            return [t for x, _, part in parts_by_middle(tris) for t in part if (x < 0) == west]
        add(f"hk-park-paths-trees-{half}", "Map3DHKDreamParkCastle", side(placed(paths, a.art)), side(placed(far_of(paths), a.art)))
    # The main street: its two rows of six shops, and the entrance station.
    shops = [i for i in items if i["model"].startswith("hk-park-main-street-")]
    for row, turn in (("north", 9.46), ("south", 189.46)):
        mine = [i for i in shops if abs(i["rotZ_deg"] - turn) < 0.01]
        assert len(mine) == 6, (row, len(mine))
        add(f"hk-park-main-street-{row}", "Map3DHKDreamParkStreet", [t for i in mine for t in placed(i, a.art)],
            [t for i in mine for t in placed(far_of(i), a.art)])
    station = item("hk-park-entrance-station")
    add("hk-park-entrance-station", "Map3DHKDreamParkStreet", placed(station, a.art), placed(far_of(station), a.art))
    for model in ("hk-park-carousel", "hk-park-teacups", "hk-park-arm-spinner", "hk-park-rocket-spinner",
                  "hk-park-drop-tower", "hk-park-u-coaster"):
        it = item(model)
        turning = rides_turning.get(model, [])
        out = [n for n, _, _ in turning]
        near = placed(it, a.art, out)
        add(model, "Map3DHKDreamParkRides", near, lightened(placed(far_of(it), a.art, out), near), turning)
    for model in ("hk-park-show-hall", "hk-park-snow-village", "hk-park-space-dome", "hk-park-future-hall",
                  "hk-park-manor", "hk-park-rock-mountain", "hk-park-tree-island", "hk-park-round-theatre"):
        it = item(model)
        add(model, "Map3DHKDreamParkZones", placed(it, a.art), placed(far_of(it), a.art))

    files = {}
    report = []
    for lm in landmarks:
        (x0, y0, z0), (x1, y1, z1) = bounds(lm["near"])
        mid = ((x0 + x1) / 2, (y0 + y1) / 2, z0)
        materials = materials_of(lm["near"])
        for m in materials_of(lm["far"]):
            if m not in materials:
                raise SystemExit(f"{lm['id']}: far material {m} not in the near model")
        near, nv, nt = encode_landmark(lm["near"], materials, mid)
        far, fv, ft = encode_landmark(lm["far"], materials, mid)
        for data, name in ((near, lm["id"]), (far, lm["id"] + "-far")):
            ground_plate.check(data, name, allow=lm["id"].startswith("hk-park-paths-trees") or lm["id"] == "hk-park-castle-grounds")
        (fx0, fy0, fz0), (fx1, fy1, fz1) = bounds(lm["far"])
        entry = dict(id=lm["id"], enum=lm["enum"],
                     latitude=round(ORIGIN[0] + mid[1] / METRES_PER_DEGREE_NORTH, 7),
                     longitude=round(ORIGIN[1] + mid[0] / METRES_PER_DEGREE_EAST, 7),
                     size=[round(x1 - x0, 2), round(y1 - y0, 2), round(z1 - z0, 2)],
                     far_top=round(fz1 - z0, 2), far_foot=round(fz0 - z0, 2),
                     palette=materials, colours=[COLOURS[m] for m in materials], near=nt, far=ft, turning=[])
        files.setdefault(lm["enum"], []).append((lm["id"], near, nv, nt, materials))
        files[lm["enum"]].append((lm["id"] + "-far", far, fv, ft, materials))
        # The turning parts, each about its axle (its node's origin), facing
        # east as the ride was turned, and where that axle stands in the
        # landmark (metres east, north and up of its middle and foot).
        it = item(lm["id"]) if lm["turning"] else None
        for node, carrier, seconds in lm["turning"]:
            path = os.path.join(a.art, it["folder"], it["model"] + ".glb")
            far_path = os.path.join(a.art, it["folder"], it["model"] + "-far.glb")
            place = next(p for n, p, _, _, _ in nodes_of(path) if n == node)
            q = turned(place, it["rotZ_deg"])
            axle = (q[0] + it["x"], q[1] + it["y"], q[2] + it.get("z", 0.0))
            part_near = placed_path(path, it, keep_only=node)
            part_far = placed_path(far_path, it, keep_only=node)
            part_materials = materials_of(part_near)
            name = f"{lm['id']}-{node}"
            pn, pnv, pnt = encode_part(part_near, part_materials, axle)
            pf, pfv, pft = encode_part(part_far, part_materials, axle)
            files.setdefault("Map3DHKDreamParkTurning", []).append((name, pn, pnv, pnt, part_materials))
            files["Map3DHKDreamParkTurning"].append((name + "-far", pf, pfv, pft, part_materials))
            entry["turning"].append(dict(name=name, node=node, carrier=carrier, seconds=seconds,
                                         pivot=[round(axle[0] - mid[0], 2), round(axle[1] - mid[1], 2), round(axle[2] - z0, 2)],
                                         palette=part_materials, colours=[COLOURS[m] for m in part_materials],
                                         near=pnt, far=pft))
        report.append(entry)
        print(json.dumps(entry, ensure_ascii=False))
    source = ("railway-assets-private-2, game-art-previews/docs/art/hk-dream-castle-2026-11/revision-2 and the hk-park-* "
              "folders hk-park-layout-2026-11/revision-1/layout.json lays out")
    names = {"Map3DHKDreamParkCastle": "Map3DHKDreamParkCastleMesh.swift", "Map3DHKDreamParkStreet": "Map3DHKDreamParkStreetMesh.swift",
             "Map3DHKDreamParkRides": "Map3DHKDreamParkRidesMesh.swift", "Map3DHKDreamParkZones": "Map3DHKDreamParkZonesMesh.swift",
             "Map3DHKDreamParkTurning": "Map3DHKDreamParkTurningMesh.swift"}
    for enum, models in files.items():
        stem = os.path.splitext(names[enum])[0]
        meshpack.write_mesh_source(os.path.join(a.out, names[enum]), swift_file(stem, source, models), a.pack)
    if a.report:
        json.dump(report, open(a.report, "w"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
