#!/usr/bin/env python3
"""Decision 1135: the former Bungo-Mori roundhouse (旧豊後森機関庫, Kusu,
Oita, 1934) and its turntable, from the owner's earlier version bent onto
OpenStreetMap's outline and coloured from photographs.

The owner's earlier version (SwiftRailMac) has a roundhouse, 扇形機関庫
(`item_0b7296fe8458392569167aac.glb`: seven bays of 22.5 degrees, a closed
room at each end, five open stalls, a smokejack on each bay, its walls,
windows and roof drawn on two textures) and a turntable's red girder bridge
with its gantry and cabin (転車台１６方向, `item_aab2ad157d178e8bb55736a7.glb`).
This tool

- bakes both as `tools/old-models/bake_texture.py` does (the game draws no
  textures: each texture's windows, piers and roof panels become faces in
  the game's colours, decision 922), into this landmark's materials;
- lays the fan on Bungo-Mori's real one (`tools/landmarks/bungo_mori_osm.json`,
  OpenStreetMap, ODbL: the outline, way 332691978, and the turntable, way
  332691979): from the north end, a closed room, twelve stalls and a closed
  room, every bay a chord between two bearings from the turntable's middle.
  Each new bay is one old bay (an end room takes the old end bay, a stall
  the old middle one) mapped corner to corner onto it, so the old piers,
  window bands and roof panels keep their places in the bay; heights are
  the old ones times ``HEIGHT`` (the roof at about 8 m, measured on the
  photographs against a stall's width);
- keeps the old smokejacks only on the stalls where they still stand
  (``SMOKEJACKS``, the north-east half on the photographs);
- puts the old girder bridge, scaled to Bungo-Mori's 18.5 m turntable, in a
  pit of its own (the map's ground is not dug, so the pit's floor is drawn
  just above it), pointing at the middle stall. The real one no longer
  turns, so the model is still.

The colours are Bungo-Mori's, not the old model's green roof and cream
walls: sooted grey concrete, dark steel sashes, a grey roof, the girder's
red oxide (Wikimedia Commons photographs, CC BY-SA, listed in the decision).

    python3 -I tools/landmarks/bungo_mori_roundhouse.py \\
        --old ~/SwiftRailMac/assets/models --out /tmp/bm
    python3 -I tools/landmarks/glb_to_swift.py --enum Map3DBungoMoriRoundhouse \\
        --materials wall,pierFoot,windows,opening,roof,stack,oxide \\
        --source "tools/landmarks/bungo_mori_roundhouse.py" \\
        --out Sources/GamePresentation/Map3DBungoMoriRoundhouseMesh.swift \\
        /tmp/bm/jp-bungo-mori-roundhouse.glb /tmp/bm/jp-bungo-mori-roundhouse-far.glb

(The two old GLBs are kept in `a91453/railway-assets-private-2`
`game-art-previews/docs/art/jp-bungo-mori-roundhouse-2026-12/old-version/`.)
It prints the registration's latitude, longitude and size, and where the
outline's own middle (the building the map draws there) is.
"""

import argparse
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "old-models"))
import ocean_park_dress as kit  # noqa: E402  (Mesh, write_glb, metres_per_degree)
import bake_texture  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
OSM = os.path.join(ROOT, "tools/landmarks/bungo_mori_osm.json")
NAME = "jp-bungo-mori-roundhouse"
OLD_ROUNDHOUSE = "item_0b7296fe8458392569167aac.glb"
OLD_GIRDER = "item_aab2ad157d178e8bb55736a7.glb"

# Materials, in the registration's palette order, each a Map3DPalette slot.
MATERIALS = ["wall", "pierFoot", "windows", "opening", "roof", "stack", "oxide"]
kit.COLOURS.update({
    "wall": 0x6F6A64,      # arcade: the sooted concrete
    "pierFoot": 0xCFCBC2,  # concrete: the turntable pit's rim
    "windows": 0x4F5660,   # slateRoofTile: the steel sashes and broken panes
    "opening": 0x464B51,   # mtrCharcoal: the stalls' dark insides, the plinth
    "roof": 0xBABDC8,      # cityRoof: the light grey roof (GSI aerial photograph)
    "stack": 0xC8CDD2,     # tankSteel: the smokejacks, the girder's rails
    "oxide": 0x9E5846,     # heritageBrick: the turntable's red-oxide steel
})

# The old models' texture colours, each standing for one of the materials
# (bake_texture's references, per old material).
bake_texture.MODELS["old-roundhouse"] = {
    "classes": MATERIALS, "scale": 0.5, "raw": True,
    "nearOnly": ("windows",), "square": ("windows",),
    "materials": {
        # The roof, the smokejacks and the inner parapet.
        0: [("roof", (10, 40, 35)), ("roof", (0, 28, 24)), ("wall", (130, 130, 105)), ("wall", (110, 110, 90)),
            ("opening", (55, 55, 62)), ("opening", (22, 22, 22)), ("windows", (130, 80, 45)), ("stack", (150, 150, 150))],
        # The walls: concrete, its pilasters, steel-sash windows, a dark plinth.
        1: [("wall", (175, 175, 150)), ("wall", (190, 190, 168)), ("wall", (145, 145, 122)), ("wall", (168, 168, 168)),
            ("wall", (100, 100, 76)), ("windows", (12, 32, 32)), ("windows", (5, 8, 8)), ("opening", (28, 28, 28))],
    },
}
bake_texture.MODELS["old-girder"] = {
    "classes": MATERIALS, "scale": 0.4, "raw": True,
    "nearOnly": ("windows",), "square": (),
    "materials": {
        0: [("oxide", (72, 6, 6)), ("oxide", (48, 4, 4)), ("oxide", (110, 30, 26)), ("oxide", (180, 60, 50))],
        1: [("oxide", (80, 30, 6)), ("oxide", (72, 30, 30)), ("opening", (55, 55, 55)), ("opening", (10, 10, 10)),
            ("stack", (80, 80, 80)), ("windows", (24, 52, 52))],
        2: [("oxide", (105, 30, 28)), ("oxide", (50, 4, 4)), ("oxide", (150, 50, 30)), ("stack", (170, 170, 170))],
    },
}

# The old roundhouse: its turntable's middle at its origin, bay k (0..6)
# centred on 22.5 * (k + 1) degrees anticlockwise from its +x (in its plan,
# x and -z), its inner wall chords whose corners are 33.2 from the middle
# on the bays' sides, its outer wall an arc 81.5 from it.
OLD_BAY = 22.5
OLD_IN, OLD_OUT = 33.2, 81.5
OLD_STACK_R = 32.6  # where on a bay's middle its smokejack stands
HEIGHT = 8.0 / 18.35  # the old roof's top (18.35) to Bungo-Mori's (about 8 m)
OLD_OPENING_TOP = 10.72  # an old stall's opening's top
OLD_ROOF_INNER, OLD_STACK_TOP = 14.31, 18.56  # the smokejack's foot and top
INSIDE = 0.5  # how far back a stall's dark inside is drawn, of its depth
TINY = 0.2  # old square metres: a face the far model leaves out (a sash, a ledge)
STALLS = 12
END_ROOM = 1.25    # an end room's width, in stalls
SMOKEJACKS = (0, 1, 2, 3, 4)   # the stalls, from the north end, whose smokejacks stand
TURNTABLE_R = 9.25  # 18.5 m across (Agency for Cultural Affairs, 登録有形文化財 258522)
RIM = 0.35
OLD_ROOF_TOP, OLD_ROOF_BACK = 17.09, 15.63  # the old main roof at the clerestory and at the outer wall
ROOF_FROM = (35.5 - OLD_IN) / (OLD_OUT - OLD_IN)  # where the main roof starts, behind the clerestory
VENT, VENT_RISE = 0.9, 0.45  # a roof vent's side and how far it stands up
VENT_ROWS = (0.38, 0.72)  # where across the roof (0 the inner wall, 1 the outer)
END_WINDOWS, END_WINDOW_WIDTH = 5, 2.4
END_WINDOW_ROWS = ((1.3, 3.1), (4.0, 5.6))
PANE_OUT = 0.07  # the end windows' panes, proud of the wall (landmark_check's 5 cm)
RAIL_LIFT = 0.07
PLINTH = 1.1  # the skirt under it all, and the registration's `sink`
PLINTH_OUT = 0.08  # how far the skirt stands proud of the walls
PIT_FLOOR = 0.08
# The front windows, in the old bay's plan: its fascia's face is 30.0 out,
# 10.72 to 13.26 up (the cornice over it to 14.31), 5.97 either side; the
# panes stand 0.3 in front of it, as tall as the photographs' (a third of
# the front).
FRONT_PANE_Y = 29.7
FRONT_PANES = ((-5.3, -0.35), (0.35, 5.3))
FRONT_PANE_Z = (10.85, 13.85)
FLOOR = 0.06  # the stalls' floor, just above the map's ground  # the pit's floor, drawn just above the map's ground


def bearing(f, p):
    return math.degrees(math.atan2(p[0] - f[0], p[1] - f[1])) % 360


def at(f, b, r):
    return (f[0] + r * math.sin(math.radians(b)), f[1] + r * math.cos(math.radians(b)))


def radius_along(f, line, b):
    """Where the ray from `f` at bearing `b` crosses polyline `line`."""
    d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
    best = None
    for p, q in zip(line, line[1:]):
        ex, ey = q[0] - p[0], q[1] - p[1]
        den = d[0] * ey - d[1] * ex
        if abs(den) < 1e-12:
            continue
        wx, wy = p[0] - f[0], p[1] - f[1]
        t = (wx * ey - wy * ex) / den
        s = (wx * d[1] - wy * d[0]) / den
        if -1e-6 <= s <= 1 + 1e-6 and t > 0:
            best = t if best is None else min(best, t)
    if best is None:
        raise SystemExit(f"no wall at bearing {b:.1f}")
    return best


def old_plan(p):
    """An old point's plan position and height (glTF: +y up, plan x, -z)."""
    return p[0], -p[2], p[1]


def old_angle(pts):
    x = sum(old_plan(p)[0] for p in pts) / 3
    y = sum(old_plan(p)[1] for p in pts) / 3
    return math.degrees(math.atan2(y, x))


def bay_coords(p, centre):
    """An old point as (s, t, z) in the old bay centred on `centre` degrees:
    s 0..1 across it anticlockwise (by its bearing from the middle), t 0..1
    from the inner wall to the outer along that bearing, z its height
    (outside the bay they run on). The old inner wall is a chord between
    the bay's sides, its outer wall an arc."""
    x, y, z = old_plan(p)
    c, s_ = math.cos(math.radians(centre)), math.sin(math.radians(centre))
    radial, lateral = x * c + y * s_, -x * s_ + y * c
    h = math.radians(OLD_BAY / 2)
    a = math.atan2(lateral, radial)
    rho = math.hypot(radial, lateral)
    rho_in = OLD_IN * math.cos(h) / math.cos(a)
    rho_out = OLD_OUT
    return 0.5 + a / (2 * h), (rho - rho_in) / (rho_out - rho_in), z


def tri_area(pts):
    u = [pts[1][k] - pts[0][k] for k in range(3)]
    v = [pts[2][k] - pts[0][k] for k in range(3)]
    return math.hypot(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]) / 2


def is_smokejack(pts, centre):
    """Whether an old face is part of the smokejack on the bay at `centre`."""
    sx = OLD_STACK_R * math.cos(math.radians(centre))
    sy = OLD_STACK_R * math.sin(math.radians(centre))
    return all(math.hypot(old_plan(p)[0] - sx, old_plan(p)[1] - sy) < 2.6 and p[1] > 14.0 for p in pts)


def build(old_dir):
    osm = json.load(open(OSM))
    ring_ll = osm["roundhouse"]["ring"][:-1]
    table_ll = osm["turntable"]["ring"][:-1]
    lat0 = sum(p[0] for p in ring_ll) / len(ring_ll)
    lon0 = sum(p[1] for p in ring_ll) / len(ring_ll)
    mn, me = kit.metres_per_degree(lat0)

    def local(p):
        return ((p[1] - lon0) * me, (p[0] - lat0) * mn)
    ring = [local(p) for p in ring_ll]
    table = [local(p) for p in table_ll]
    f = (sum(p[0] for p in table) / len(table), sum(p[1] for p in table) / len(table))
    # The outline: its outer (back) wall from one end round to the other,
    # then its inner (front) wall back again.
    bearings = [bearing(f, p) for p in ring]
    radii = [math.dist(f, p) for p in ring]
    split = max(range(len(ring) - 1), key=lambda i: abs(radii[i] - radii[i + 1]))
    outer, inner = ring[:split + 1], ring[split + 1:]
    # The fan's two ends: where both walls reach (the end walls are not
    # quite on a ray from the middle).
    start = min(bearings[0], bearings[-1])
    end = max(bearings[split], bearings[split + 1])
    span = start - end
    stall = span / (STALLS + 2 * END_ROOM)
    # From the north end (smallest bearing): end room, 12 stalls, end room.
    edges = [end, end + END_ROOM * stall] + [end + END_ROOM * stall + k * stall for k in range(1, STALLS + 1)] + [start]
    rin = [radius_along(f, inner, b) for b in edges]
    rout = [radius_along(f, outer, b) for b in edges]
    girder_bearing = (edges[1 + STALLS // 2] + edges[STALLS // 2]) / 2

    def chord(b, i):
        """How far from the middle, at bearing `b`, bay `i`'s inner wall is
        (a chord between its corners)."""
        p, q = at(f, edges[i + 1], rin[i + 1]), at(f, edges[i], rin[i])
        d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
        ex, ey = q[0] - p[0], q[1] - p[1]
        wx, wy = p[0] - f[0], p[1] - f[1]
        return (wx * ey - wy * ex) / (d[0] * ey - d[1] * ex)

    bays = len(edges) - 1

    def place(p, i, centre):
        """An old point of the old bay at `centre` drawn in new bay `i`: its
        bearing across the bay, its place between the inner wall (a chord)
        and the outer one (from one corner's radius to the other's), its
        height. A point past the bay's side (a roof panel or a pier that
        crosses it) goes into the next bay, as the old one did; an old
        bay's s runs anticlockwise, from the larger bearing to the smaller."""
        s, t, z = bay_coords(p, centre)
        while s > 1 and i > 0:
            i, centre = i - 1, centre + OLD_BAY
            s, t, z = bay_coords(p, centre)
        while s < 0 and i < bays - 1:
            i, centre = i + 1, centre - OLD_BAY
            s, t, z = bay_coords(p, centre)
        # The old end walls lean (their feet and their tops are on
        # different bearings), and past the fan's ends there is no bay to
        # move to: such a point goes onto the end's own bearing, so each
        # end wall stands upright on its ray.
        s = min(max(s, 0.0), 1.0)
        b = edges[i + 1] + s * (edges[i] - edges[i + 1])
        r_in = chord(b, i)
        r_out = rout[i + 1] + s * (rout[i] - rout[i + 1])
        return at(f, b, r_in + t * (r_out - r_in)) + (z * HEIGHT,)

    near, far = kit.Mesh(), kit.Mesh()
    for mesh, is_far in ((near, False), (far, True)):
        faces = bake_texture.bake(os.path.join(old_dir, OLD_ROUNDHOUSE), "old-roundhouse", is_far)
        # The old bays this one is made of: the two end rooms and the middle stall.
        north_room = [(p, c) for p, c in faces if old_angle(p) >= 146.25]
        stall_bay = [(p, c) for p, c in faces if 78.75 <= old_angle(p) < 101.25]
        south_room = [(p, c) for p, c in faces if old_angle(p) < 33.75]
        for i in range(bays):
            if i == 0:
                source, centre = north_room, 7 * OLD_BAY
            elif i == bays - 1:
                source, centre = south_room, OLD_BAY
            else:
                source, centre = stall_bay, 4 * OLD_BAY
            stall_here = 0 < i < bays - 1
            keep_stack = stall_here and (i - 1) in SMOKEJACKS
            for pts, c in source:
                if is_smokejack(pts, centre) and (is_far or not keep_stack):
                    continue
                if is_far and tri_area(pts) < TINY:
                    continue
                if is_far and c == "windows":
                    c = "wall"
                if not stall_here and c == "opening" and on_end_wall(pts, centre, i == 0):
                    # The old end wall's texture is dark at its foot, and
                    # one of its two faces baked dark all over.
                    c = "wall"
                mesh.tri(c, *[place(p, i, centre) for p in pts])
            if not stall_here and not is_far:
                end_windows(mesh, f, edges[i] if i == 0 else edges[i + 1], chord, i, rout[i] if i == 0 else rout[i + 1], -1 if i == 0 else 1)
            # The old bays are open right through (nothing inside
            # faces the turntable): a dark wall halfway back, so an
            # opening shows a dark inside, not the ground behind.
            lo, hi = edges[i], edges[i + 1]
            inside = [at(f, b, chord(b, i) + INSIDE * (r - chord(b, i))) for b, r in ((lo, rout[i]), (hi, rout[i + 1]))]
            top = OLD_OPENING_TOP * HEIGHT
            mesh.quad("opening", (*inside[0], 0), (*inside[1], 0), (*inside[1], top), (*inside[0], top))
            # And the stall's sooted floor up to it, which the game's
            # camera, looking down, sees through the opening.
            front = [at(f, lo, rin[i]), at(f, hi, rin[i + 1])]
            mesh.facing("opening", True, (*front[0], FLOOR), (*front[1], FLOOR), (*inside[1], FLOOR), (*inside[0], FLOOR))
            if not is_far:
                # The windows over the opening (the photographs: a band of
                # steel sashes the full width of each stall, above its
                # door; the old model has them behind a plain fascia).
                for x0, x1 in FRONT_PANES:
                    corners = [old_point(x, FRONT_PANE_Y, z, centre) for x, z in
                               ((x0, FRONT_PANE_Z[0]), (x1, FRONT_PANE_Z[0]), (x1, FRONT_PANE_Z[1]), (x0, FRONT_PANE_Z[1]))]
                    mesh.quad("windows", *[place(q, i, centre) for q in corners])
            if stall_here and not is_far:
                # The roof's vents (the GSI aerial photograph: two rows of
                # dark hoods over the stalls, on a light grey roof).
                b = (edges[i] + edges[i + 1]) / 2
                r0, r1 = chord(b, i), (rout[i] + rout[i + 1]) / 2
                for t in VENT_ROWS:
                    x, y = at(f, b, r0 + t * (r1 - r0))
                    z = roof_height(t)
                    mesh.box(x, y, VENT, VENT, z - 0.1, z + VENT_RISE, "opening", yaw=math.radians(90 - b))
            if is_far and keep_stack:
                # The smokejack as a box to its old top.
                x, y, _ = place((OLD_STACK_R * math.cos(math.radians(centre)), 0, -OLD_STACK_R * math.sin(math.radians(centre))), i, centre)
                mesh.box(x, y, 0.9, 0.9, OLD_ROOF_INNER * HEIGHT, OLD_STACK_TOP * HEIGHT, "stack", yaw=math.radians(90 - (edges[i] + edges[i + 1]) / 2))
    turntable(near, far, f, girder_bearing, old_dir)
    # The plinth: the ground under the outline falls 1.4 m (GSI 5 m DEM,
    # its mean 1.1 m over its lowest), so everything stands on a dark
    # skirt that far deep, which the ground buries where it is higher.
    outline = []
    for k in range(bays - 1, -1, -1):  # the back wall, anticlockwise from above
        for q in range(4):
            s = q / 4
            outline.append(at(f, edges[k + 1] + s * (edges[k] - edges[k + 1]), rout[k + 1] + s * (rout[k] - rout[k + 1])))
    outline.append(at(f, edges[0], rout[0]))
    outline += [at(f, edges[k], rin[k]) for k in range(bays + 1)]  # the front, chord by chord
    pit = [(f[0] + (TURNTABLE_R + RIM) * math.cos(2 * math.pi * k / 24), f[1] + (TURNTABLE_R + RIM) * math.sin(2 * math.pi * k / 24))
           for k in range(24)]
    area = (abs(shoelace(outline)), abs(shoelace(ring)))
    outline = outset(outline, PLINTH_OUT)
    lifted = []
    for mesh, step in ((near, 1), (far, 2)):
        mesh = mesh.moved(0, 0, PLINTH)
        mesh.prism(outline, 0, PLINTH, "opening")
        mesh.prism(pit[::step], 0, PLINTH, "opening")
        lifted.append(mesh)
    near, far = lifted
    middle = (sum(p[0] for p in ring) / len(ring), sum(p[1] for p in ring) / len(ring))
    return near, far, (lat0, lon0, mn, me), middle, dict(focus=f, stall=stall, span=span, rin=(min(rin), max(rin)),
                                                         rout=(min(rout), max(rout)), width=math.dist(at(f, edges[1], rin[1]), at(f, edges[2], rin[2])), area=area)


def shoelace(ring):
    return sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(ring, ring[1:] + ring[:1])) / 2


def outset(ring, d):
    """An anticlockwise ring moved `d` outwards (mitred corners)."""
    n = len(ring)
    out = []
    for i in range(n):
        a, b, c = ring[i - 1], ring[i], ring[(i + 1) % n]
        normals = []
        for p, q in ((a, b), (b, c)):
            ex, ey = q[0] - p[0], q[1] - p[1]
            length = math.hypot(ex, ey)
            normals.append((ey / length, -ex / length))
        mx, my = normals[0][0] + normals[1][0], normals[0][1] + normals[1][1]
        k = d / max(0.2, (mx * normals[0][0] + my * normals[0][1]))
        out.append((b[0] + mx * k, b[1] + my * k))
    return out


def old_point(x, y, z, centre):
    """An old (glTF) point given in the plan of the old bay at 90 degrees
    (x across it, y out from the middle, z up), turned to the bay at
    `centre`."""
    a = math.radians(centre - 90)
    px, py = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)
    return (px, z, -py)


def on_end_wall(pts, centre, north):
    """Whether an old face lies on its end room's end wall."""
    side = 1.0 if north else 0.0
    return all(abs(bay_coords(p, centre)[0] - side) < 0.01 for p in pts)


def end_windows(mesh, f, b, chord, i, r_out, outward):
    """The end room's end wall's windows (the photographs: two rows of
    steel sashes), dark panes just proud of the wall at bearing `b`;
    `outward` the bearing's sign away from the fan."""
    r_in = chord(b, i)
    d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
    n = (d[1] * outward, -d[0] * outward)  # the wall's outward normal
    out = (n[0] * PANE_OUT, n[1] * PANE_OUT)
    depth = r_out - r_in
    for z0, z1 in END_WINDOW_ROWS:
        for k in range(END_WINDOWS):
            a = r_in + depth * (k + 0.5) / END_WINDOWS - END_WINDOW_WIDTH / 2
            c = a + END_WINDOW_WIDTH
            pa, pc = at(f, b, a), at(f, b, c)
            mesh.quad("windows", (pa[0] + out[0], pa[1] + out[1], z0), (pc[0] + out[0], pc[1] + out[1], z0),
                      (pc[0] + out[0], pc[1] + out[1], z1), (pa[0] + out[0], pa[1] + out[1], z1))


def roof_height(t):
    """The old main roof's height at `t` (0 the inner wall, 1 the outer):
    a lean-to falling from the clerestory's top to the outer wall."""
    return HEIGHT * (OLD_ROOF_TOP + (OLD_ROOF_BACK - OLD_ROOF_TOP) * (t - ROOF_FROM) / (1 - ROOF_FROM))


def turntable(near, far, f, girder_bearing, old_dir):
    sides = 24
    ring = [(f[0] + TURNTABLE_R * math.cos(2 * math.pi * k / sides), f[1] + TURNTABLE_R * math.sin(2 * math.pi * k / sides)) for k in range(sides)]
    rim = [(f[0] + (TURNTABLE_R + RIM) * math.cos(2 * math.pi * k / sides), f[1] + (TURNTABLE_R + RIM) * math.sin(2 * math.pi * k / sides))
           for k in range(sides)]
    # The pit's floor just above the ground, its rim a low concrete ring.
    for k in range(1, sides - 1):
        near.tri("opening", (*ring[0], PIT_FLOOR), (*ring[k], PIT_FLOOR), (*ring[k + 1], PIT_FLOOR))
    for k in range(sides):
        j = (k + 1) % sides
        near.quad("pierFoot", (*rim[k], 0), (*rim[j], 0), (*rim[j], 0.25), (*rim[k], 0.25))
        near.quad("pierFoot", (*rim[k], 0.25), (*rim[j], 0.25), (*ring[j], 0.25), (*ring[k], 0.25))
        near.quad("pierFoot", (*ring[j], PIT_FLOOR), (*ring[k], PIT_FLOOR), (*ring[k], 0.25), (*ring[j], 0.25))
    coarse = [rim[k] for k in range(0, sides, 2)]
    far.prism(coarse, 0, 0.1, "opening", "opening")
    # The old girder bridge (47.68 m along its z, its middle at its origin),
    # scaled to the pit and turned to the middle stall's bearing.
    scale = (2 * TURNTABLE_R - 0.2) / 47.68
    b = math.radians(girder_bearing)
    cb, sb = math.cos(b), math.sin(b)

    def place(p):
        x, y, z = old_plan(p)
        x, y = x * scale, y * scale
        return (f[0] + x * cb + y * sb, f[1] - x * sb + y * cb, z * scale)
    for pts, c in bake_texture.bake(os.path.join(old_dir, OLD_GIRDER), "old-girder", False):
        pts = [place(p) for p in pts]
        # The old bridge hangs 0.42 m (here) below its pit's rim, and the
        # map's ground is not dug: what lies wholly under the pit's floor
        # is left out, and what reaches below the ground stops at it
        # (under the floor, where it is not seen).
        if all(p[2] < PIT_FLOOR for p in pts):
            continue
        # The rails and their sleepers lie on the deck's texture; drawn as
        # faces they stand a little proud of it, so the two do not fight.
        # A rail's end (a few square centimetres, upright) then stands in
        # the bridge's end plate, and is left out.
        if c == "stack" and tri_area(pts) < 0.01 and abs(pts[0][2] - pts[1][2]) + abs(pts[0][2] - pts[2][2]) > 0.05:
            continue
        lift = RAIL_LIFT if c == "stack" else 0.0
        near.tri(c, *[(p[0], p[1], max(p[2], 0.0) + lift) for p in pts])
    # Far away the bridge is its deck, a box to the old deck's height.
    gx, gy, _ = place((0, 0, 0))
    far.box(gx, gy, 5.8 * scale, 47.68 * scale, 0.2 * scale, 3.3 * scale, "oxide", yaw=-b)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--old", required=True, help="the earlier version's assets/models folder (or a copy of the two GLBs)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    near, far, (lat0, lon0, mn, me), middle, facts = build(os.path.expanduser(args.old))
    lo, hi = near.bounds()
    mx, my = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    near, far = near.moved(-mx, -my, 0), far.moved(-mx, -my, 0)
    for name, mesh in ((NAME, near), (NAME + "-far", far)):
        missing = set(mesh.parts) - set(MATERIALS)
        if missing:
            raise SystemExit(f"{name}: materials {missing} not in {MATERIALS}")
        kit.write_glb(os.path.join(args.out, name + ".glb"), mesh)
    lo, hi = near.bounds()
    report = {
        "latitude": round(lat0 + my / mn, 7), "longitude": round(lon0 + mx / me, 7),
        "size": [round(hi[k] - lo[k], 2) for k in range(3)],
        "near": near.count(), "far": far.count(),
        "outline middle (east, north of the model's middle)": [round(middle[0] - mx, 2), round(middle[1] - my, 2)],
        "turntable middle": [round(facts["focus"][0] - mx, 2), round(facts["focus"][1] - my, 2)],
        "fan": {"span": round(facts["span"], 1), "stall degrees": round(facts["stall"], 2), "stall width at the front": round(facts["width"], 2),
                "area (model, OpenStreetMap)": [round(a, 1) for a in facts["area"]],
                "front radius": [round(r, 2) for r in facts["rin"]], "back radius": [round(r, 2) for r in facts["rout"]]},
    }
    print(json.dumps(report, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
