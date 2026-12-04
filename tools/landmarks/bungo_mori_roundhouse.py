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
  332691979): twelve open stalls end to end (the photographs show no closed
  end room, only the end walls' two rows of windows), every bay a chord
  between two bearings from the turntable's middle. Each new bay is the old
  middle stall mapped corner to corner onto it, so the old piers, window
  bands and roof panels keep their places in the bay; heights are the old
  ones times ``HEIGHT`` (the roof at about 8 m, measured on the photographs
  against a stall's width). The front over the doors is the real one: a
  wall with a dark-framed band of glass (``BAND_*``), and the two north
  stalls stand a step higher (``STEP_BAYS``);
- stands the smokejacks where they still stand (``SMOKEJACKS`` tall with a
  cap, ``STUMPS`` cut short; the photographs from the turntable);
- puts the old girder bridge, scaled to Bungo-Mori's 18.5 m turntable, in a
  flush pit (the map's ground is not dug, so the pit's floor is drawn just
  above it, inside a concrete coping), at rest along the bearing the GSI
  aerial photograph shows (``GIRDER_BEARING``), with low radial tracks from
  the pit to each stall. The real one no longer turns, so the model is still.

The colours are Bungo-Mori's, not the old model's green roof and cream
walls: dark sooted concrete, a lighter glass band, a grey roof, the girder's
red oxide, a grey pit floor and gravel tracks (Wikimedia Commons
photographs, CC BY-SA, listed in the decision).

    python3 -I tools/landmarks/bungo_mori_roundhouse.py \\
        --old ~/SwiftRailMac/assets/models --out /tmp/bm
    python3 -I tools/landmarks/glb_to_swift.py --enum Map3DBungoMoriRoundhouse \\
        --materials wall,opening,roof,stack,oxide,glass,gravel \\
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
MATERIALS = ["wall", "opening", "roof", "stack", "oxide", "glass", "gravel"]
kit.COLOURS.update({
    "wall": 0x464B51,      # mtrCharcoal: the sooted, near-black concrete
    "opening": 0x2B2F36,   # dark: the stalls' insides, the window frames
    "roof": 0xBABDC8,      # cityRoof: the light grey roof (GSI aerial photograph)
    "stack": 0xC8CDD2,     # tankSteel: the smokejacks, the pit's coping
    "oxide": 0x9E5846,     # heritageBrick: the turntable's red-oxide steel
    "glass": 0x8A9099,     # steel: the panes (broken, the sky through them), the pit's floor
    "gravel": 0x7E786D,    # ballast: the tracks to the stalls, the pit's bank
})

# The old models' texture colours, each standing for one of the materials
# (bake_texture's references, per old material).
bake_texture.MODELS["old-roundhouse"] = {
    "classes": MATERIALS, "scale": 0.5, "raw": True,
    "nearOnly": ("glass",), "square": ("glass",),
    "materials": {
        # The roof, the smokejacks and the inner parapet.
        0: [("roof", (10, 40, 35)), ("roof", (0, 28, 24)), ("wall", (130, 130, 105)), ("wall", (110, 110, 90)),
            ("opening", (55, 55, 62)), ("opening", (22, 22, 22)), ("roof", (130, 80, 45)), ("stack", (150, 150, 150))],
        # The walls: concrete, its pilasters, steel-sash windows, a dark plinth.
        1: [("wall", (175, 175, 150)), ("wall", (190, 190, 168)), ("wall", (145, 145, 122)), ("wall", (168, 168, 168)),
            ("wall", (100, 100, 76)), ("glass", (12, 32, 32)), ("glass", (5, 8, 8)), ("opening", (28, 28, 28))],
    },
}
bake_texture.MODELS["old-girder"] = {
    "classes": MATERIALS, "scale": 0.4, "raw": True,
    "nearOnly": (), "square": (),
    "materials": {
        0: [("oxide", (72, 6, 6)), ("oxide", (48, 4, 4)), ("oxide", (110, 30, 26)), ("oxide", (180, 60, 50))],
        1: [("oxide", (80, 30, 6)), ("oxide", (72, 30, 30)), ("opening", (55, 55, 55)), ("opening", (10, 10, 10)),
            ("opening", (80, 80, 80)), ("opening", (24, 52, 52))],
        2: [("oxide", (105, 30, 28)), ("oxide", (50, 4, 4)), ("oxide", (150, 50, 30)), ("opening", (170, 170, 170))],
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
OLD_OPENING_TOP = 10.72  # an old stall's opening's top (and where the front over it starts)
OLD_ROOF_INNER = 14.31  # the old front's flat roof, under its clerestory
INSIDE = 0.93  # how far back a stall's inside wall is drawn, of its depth
TINY = 0.2  # old square metres: a face the far model leaves out (a sash, a ledge)
# Twelve open stalls fill the fan, end to end: the photographs show no
# closed end room (the old model's two), only the end walls' windows.
STALLS = 12
# The north end's two stalls stand a step higher (the photographs from
# the turntable: their roof line over the others').
STEP_BAYS, STEP = (0, 1), 0.7
# The smokejacks that stand, from the north end: three tall ones with a
# cap and a stump (the photographs from the turntable).
SMOKEJACKS, STUMPS = (0, 2, 3), (1,)
STACK_Y = 32.2  # where across an old bay (out from the middle) they stand
STACK_R, STACK_UP, STUMP_UP = 0.5, 2.3, 0.8
CAP_R, CAP = 0.7, 0.25
# The turntable: the GSI aerial photograph (z18) shows the bridge at
# rest along 115 / 295 degrees (the long axis of its red deck's pixels,
# 114 to 118 by how far round it they are taken; the second review read
# 115 to 116 between its ends), its cabin, a dark dot, at the east end
# by the stalls, the lead out to the north-west along the bridge; the
# pit's floor grey with a dark running rail, its coping
# flush with the grass. The pit is 20 m across (OpenStreetMap, way
# 332691979), the bridge 18.5 m (Agency for Cultural Affairs, 登録有形文化財 258522).
GIRDER_BEARING = 115.0  # the bridge's axis; its cabin at this end
TURNTABLE_R = 9.25
RIM = 0.75
COPING = 0.12  # the coping's top over the ground
PIT_FLOOR = 0.06  # the pit's floor, drawn just above the map's ground (it is not dug)
RAIL_RING = (8.75, 9.0)  # the running rail's ring
RAIL_RING_Z = 0.12
TRACK_W, TRACK_Z, LEAD = 1.6, 0.02, 14.0  # the tracks to the stalls (gravel), the lead's length
TRACK_GAP = 0.6  # the tracks stop short of the coping and the stalls (they are drawn on the ground)
OLD_ROOF_TOP, OLD_ROOF_BACK = 17.09, 15.63  # the old main roof at the clerestory and at the outer wall
ROOF_FROM = (35.5 - OLD_IN) / (OLD_OUT - OLD_IN)  # where the main roof starts, behind the clerestory
VENT, VENT_RISE = 0.6, 0.3  # a roof vent's side and how far it stands up
VENT_ROWS = (0.55,)  # where across the roof (0 the inner wall, 1 the outer)
END_WINDOWS, END_WINDOW_WIDTH = 5, 2.4
END_WINDOW_ROWS = ((1.3, 3.1), (4.0, 5.6))
PANE_OUT = 0.07  # a pane over its frame or wall (landmark_check's 5 cm)
RAIL_LIFT = 0.07
PLINTH = 1.1  # the skirt under it all, and the registration's `sink`
PLINTH_OUT = 0.08  # how far the skirt stands proud of the walls
# The front over the openings, in the old bay's plan (x across, y out
# from the middle, z up): the old one (a fascia, a cornice, a low flat
# roof and a clerestory set 2.6 back) is replaced by one upright wall up
# to the roof, as on the photographs, with a band of steel sashes the
# full width of the stall: dark frames, light panes.
FRONT_Y, FRONT_HALF = 30.0, 5.97
BAND_X, BAND_Z = 5.5, (11.0, 15.9)
BAND_PANES = (((-5.1, -0.45), (0.45, 5.1)), 3, ((11.35, 13.35), (13.75, 15.55)))  # two sashes, 3 columns, 2 rows
FRAME_OUT, PANE_OUT_OLD = 0.15, 0.3  # old plan units in front of the wall (about 7 and 15 cm)
FLOOR = 0.08  # the stalls' floor, just above the map's ground (and the tracks)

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
    stall = span / STALLS
    # From the north end (smallest bearing), twelve stalls.
    edges = [end + k * stall for k in range(STALLS)] + [start]
    rin = [radius_along(f, inner, b) for b in edges]
    rout = [radius_along(f, outer, b) for b in edges]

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

    def radius(b, i, t):
        """How far from the middle, at bearing `b` in bay `i`, a point `t`
        of the way from its inner wall to its outer one is."""
        k = (edges[i] - b) / (edges[i] - edges[i + 1])
        r_in = chord(b, i)
        return r_in + t * (rout[i] + k * (rout[i + 1] - rout[i]) - r_in)

    def front_t(b, i):
        """The front wall's `t` at bearing `b` (the old fascia's chord)."""
        h = math.radians(OLD_BAY / 2)
        s = (edges[i] - b) / (edges[i] - edges[i + 1])
        a = (s - 0.5) * 2 * h
        rho = FRONT_Y / math.cos(a)
        return (rho - OLD_IN * math.cos(h) / math.cos(a)) / (OLD_OUT - OLD_IN)

    near, far = kit.Mesh(), kit.Mesh()
    centre = 4 * OLD_BAY  # the old middle stall, the one every bay is made of
    for mesh, is_far in ((near, False), (far, True)):
        faces = bake_texture.bake(os.path.join(old_dir, OLD_ROUNDHOUSE), "old-roundhouse", is_far)
        stall_bay = [(p, c) for p, c in faces if 78.75 <= old_angle(p) < 101.25]
        for i in range(bays):
            lift = STEP if i in STEP_BAYS else 0.0

            def put(p):
                x, y, z = place(p, i, centre)
                return x, y, z + (lift if p[1] > OLD_OPENING_TOP + 1e-3 else 0.0)
            for pts, c in stall_bay:
                if is_smokejack(pts, centre) or is_old_front(pts, centre):
                    continue
                if is_far and tri_area(pts) < TINY:
                    continue
                if is_far and c == "glass":
                    c = "wall"
                mesh.tri(c, *[put(p) for p in pts])
            # The front over the opening: a wall up to the roof, its roof
            # back to where the old main roof starts, and its band of sashes.
            fa = [put(old_point(x, FRONT_Y, z, centre)) for x, z in
                  ((-FRONT_HALF, OLD_OPENING_TOP), (FRONT_HALF, OLD_OPENING_TOP), (FRONT_HALF, OLD_ROOF_TOP), (-FRONT_HALF, OLD_ROOF_TOP))]
            mesh.quad("wall", *fa)
            back = 35.5
            lid = [put(old_point(x * y / FRONT_Y, y, OLD_ROOF_TOP, centre)) for x, y in
                   ((-FRONT_HALF, FRONT_Y), (FRONT_HALF, FRONT_Y), (FRONT_HALF, back), (-FRONT_HALF, back))]
            mesh.facing("roof", True, *lid)
            frame = [put(old_point(x, FRONT_Y - FRAME_OUT, z, centre)) for x, z in
                     ((-BAND_X, BAND_Z[0]), (BAND_X, BAND_Z[0]), (BAND_X, BAND_Z[1]), (-BAND_X, BAND_Z[1]))]
            if is_far:
                # Far away the band is one light face.
                mesh.quad("glass", *frame)
            else:
                mesh.quad("opening", *frame)
                sashes, columns, rows = BAND_PANES
                for x0, x1 in sashes:
                    w = (x1 - x0) / columns
                    for k in range(columns):
                        for z0, z1 in rows:
                            a0, a1 = x0 + k * w + 0.12, x0 + (k + 1) * w - 0.12
                            mesh.quad("glass", *[put(old_point(x, FRONT_Y - PANE_OUT_OLD, z, centre)) for x, z in
                                                 ((a0, z0), (a1, z0), (a1, z1), (a0, z1))])
            lo, hi = edges[i], edges[i + 1]
            # The stall's inside: open right through in the old model, so a
            # dark wall at its back and its sooted floor, which the game's
            # camera, looking down, sees through the opening; on the back
            # wall the light of its windows (the photographs).
            inside = [at(f, b, radius(b, i, INSIDE)) for b in (lo, hi)]
            top = OLD_OPENING_TOP * HEIGHT
            mesh.quad("opening", (*inside[0], 0), (*inside[1], 0), (*inside[1], top), (*inside[0], top))
            front = [at(f, lo, rin[i]), at(f, hi, rin[i + 1])]
            mesh.facing("opening", True, (*front[0], FLOOR), (*front[1], FLOOR), (*inside[1], FLOOR), (*inside[0], FLOOR))
            if not is_far:
                # On the dark wall's own straight line (a chord: the
                # radius at the stall's middle is shorter), just in front.
                wx, wy = inside[1][0] - inside[0][0], inside[1][1] - inside[0][1]
                wl = math.hypot(wx, wy)
                nx, ny = wy / wl, -wx / wl
                mx, my = (inside[0][0] + inside[1][0]) / 2, (inside[0][1] + inside[1][1]) / 2
                if nx * (f[0] - mx) + ny * (f[1] - my) < 0:
                    nx, ny = -nx, -ny
                for s0, s1 in ((0.12, 0.44), (0.56, 0.88)):
                    pane = [(inside[0][0] + s * wx + nx * PANE_OUT, inside[0][1] + s * wy + ny * PANE_OUT) for s in (s0, s1)]
                    mesh.quad("glass", (*pane[0], 1.0), (*pane[1], 1.0), (*pane[1], top - 0.4), (*pane[0], top - 0.4))
                # The roof's vents (the GSI aerial photograph: small hoods,
                # here one to a stall, a little darker than the roof).
                b = (lo + hi) / 2
                for t in VENT_ROWS:
                    x, y = at(f, b, radius(b, i, t))
                    z = roof_height(t) + lift
                    mesh.box(x, y, VENT, VENT, z - 0.1, z + VENT_RISE, "glass", yaw=math.radians(90 - b))
            # The smokejacks: a round stack with a cap, on the front's roof.
            if i in SMOKEJACKS or i in STUMPS:
                x, y, z = put(old_point(0, STACK_Y, OLD_ROOF_TOP, centre))
                up = STACK_UP if i in SMOKEJACKS else STUMP_UP
                sides = 6 if is_far else 10
                mesh.cylinder(x, y, STACK_R, z - 0.1, z + up, "stack", sides=sides, cap="stack" if i in STUMPS or is_far else None)
                if i in SMOKEJACKS and not is_far:
                    mesh.cylinder(x, y, CAP_R, z + up, z + up + CAP, "stack", sides=sides, cap="opening")
                    # the cap's underside
                    cap = [(x + CAP_R * math.cos(2 * math.pi * k / sides), y + CAP_R * math.sin(2 * math.pi * k / sides)) for k in range(sides)]
                    for k in range(1, sides - 1):
                        mesh.tri("stack", (*cap[0], z + up), (*cap[k + 1], z + up), (*cap[k], z + up))
        # The end walls, with two rows of windows (the photographs), and the
        # step between the north end's higher stalls and the rest.
        for i, b, outward in ((0, edges[0], -1), (bays - 1, edges[-1], 1)):
            lift = STEP if i in STEP_BAYS else 0.0
            t0 = front_t(b, i)
            prof = [(t0, 0.0), (1.0, 0.0), (1.0, OLD_ROOF_BACK * HEIGHT + lift), (ROOF_FROM, OLD_ROOF_TOP * HEIGHT + lift), (t0, OLD_ROOF_TOP * HEIGHT + lift)]
            pts = [(*at(f, b, radius(b, i, t)), z) for t, z in prof]
            for k in range(1, len(pts) - 1):
                facing_out(mesh, "wall", (pts[0], pts[k], pts[k + 1]), b, outward)
            if not is_far:
                end_windows(mesh, f, b, lambda bb, ii=i: radius(bb, ii, 0), rout[0] if i == 0 else rout[-1], outward)
        b = edges[max(STEP_BAYS) + 1]
        i = max(STEP_BAYS) + 1
        t0 = front_t(b, i)
        for (ta, za), (tb, zb) in zip(((t0, OLD_ROOF_TOP), (ROOF_FROM, OLD_ROOF_TOP)), ((ROOF_FROM, OLD_ROOF_TOP), (1.0, OLD_ROOF_BACK))):
            pa, pb = at(f, b, radius(b, i, ta)), at(f, b, radius(b, i, tb))
            facing_out(mesh, "wall", ((*pa, za * HEIGHT), (*pb, zb * HEIGHT), (*pb, zb * HEIGHT + STEP)), b, 1)
            facing_out(mesh, "wall", ((*pa, za * HEIGHT), (*pb, zb * HEIGHT + STEP), (*pa, za * HEIGHT + STEP)), b, 1)
    # The tracks from the turntable to each stall and its lead out to the
    # north-west (the GSI aerial photograph: gravel bands in the grass).
    for i in range(bays):
        b = (edges[i] + edges[i + 1]) / 2
        track(near, f, b, TURNTABLE_R + RIM + TRACK_GAP, chord(b, i) - TRACK_GAP)
    track(near, f, (GIRDER_BEARING + 180) % 360, TURNTABLE_R + RIM + TRACK_GAP, TURNTABLE_R + RIM + LEAD)
    # The old bridge's cabin is at the end its bearing points away from.
    turntable(near, far, f, (GIRDER_BEARING + 180) % 360, old_dir)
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
        mesh.prism(outline, 0, PLINTH, "wall")
        mesh.prism(pit[::step], 0, PLINTH, "gravel")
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


def is_old_front(pts, centre):
    """Whether an old face is part of the old front over the openings (its
    fascia, cornice, low roof and clerestory), which the new front replaces."""
    cs = [bay_coords(p, centre) for p in pts]
    return all(t < ROOF_FROM - 1e-3 or (t < 0.06 and z < OLD_ROOF_TOP - 1e-3) for _, t, z in cs) and \
        all(z > OLD_OPENING_TOP - 1e-3 for _, _, z in cs) and max(t for _, t, _ in cs) < 0.06


def facing_out(mesh, mat, tri, b, outward):
    """A triangle in an upright plane along bearing `b`, wound to face the
    side `outward` (+1 the larger bearings, -1 the smaller)."""
    d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
    n = (d[1] * outward, -d[0] * outward)  # towards the larger bearings when outward is +1
    a, b_, c = tri
    u = [b_[k] - a[k] for k in range(3)]
    v = [c[k] - a[k] for k in range(3)]
    nx, ny = u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2]
    mesh.tri(mat, *(tri if nx * n[0] + ny * n[1] > 0 else (a, c, b_)))


def end_windows(mesh, f, b, inner, r_out, outward):
    """An end wall's windows (the photographs: two rows of steel sashes),
    panes just proud of the wall at bearing `b`, facing the side
    `outward`; `inner(b)` the inner wall's radius there."""
    r_in = inner(b)
    d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
    n = (d[1] * outward, -d[0] * outward)
    out = (n[0] * PANE_OUT, n[1] * PANE_OUT)
    depth = r_out - r_in
    for z0, z1 in END_WINDOW_ROWS:
        for k in range(END_WINDOWS):
            a = r_in + depth * (k + 0.5) / END_WINDOWS - END_WINDOW_WIDTH / 2
            c = a + END_WINDOW_WIDTH
            pa, pc = at(f, b, a), at(f, b, c)
            q = [(pa[0] + out[0], pa[1] + out[1], z0), (pc[0] + out[0], pc[1] + out[1], z0),
                 (pc[0] + out[0], pc[1] + out[1], z1), (pa[0] + out[0], pa[1] + out[1], z1)]
            facing_out(mesh, "glass", (q[0], q[1], q[2]), b, outward)
            facing_out(mesh, "glass", (q[0], q[2], q[3]), b, outward)


def track(mesh, f, b, r0, r1):
    """A gravel band from `r0` to `r1` out along bearing `b`."""
    d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
    n = (d[1] * TRACK_W / 2, -d[0] * TRACK_W / 2)
    p0, p1 = at(f, b, r0), at(f, b, r1)
    mesh.facing("gravel", True, (p0[0] - n[0], p0[1] - n[1], TRACK_Z), (p0[0] + n[0], p0[1] + n[1], TRACK_Z),
                (p1[0] + n[0], p1[1] + n[1], TRACK_Z), (p1[0] - n[0], p1[1] - n[1], TRACK_Z))


def roof_height(t):
    """The old main roof's height at `t` (0 the inner wall, 1 the outer):
    a lean-to falling from the clerestory's top to the outer wall."""
    return HEIGHT * (OLD_ROOF_TOP + (OLD_ROOF_BACK - OLD_ROOF_TOP) * (t - ROOF_FROM) / (1 - ROOF_FROM))


def turntable(near, far, f, girder_bearing, old_dir):
    sides = 24

    def circle(r, n=sides):
        return [(f[0] + r * math.cos(2 * math.pi * k / n), f[1] + r * math.sin(2 * math.pi * k / n)) for k in range(n)]
    for mesh, n in ((near, sides), (far, 12)):
        ring, rim = circle(TURNTABLE_R, n), circle(TURNTABLE_R + RIM, n)
        # The pit's light grey floor just above the ground, flush with the
        # grass, its coping a low concrete ring, its dark running rail.
        for k in range(1, n - 1):
            mesh.tri("glass", (*ring[0], PIT_FLOOR), (*ring[k], PIT_FLOOR), (*ring[k + 1], PIT_FLOOR))
        for k in range(n):
            j = (k + 1) % n
            mesh.quad("stack", (*rim[k], 0), (*rim[j], 0), (*rim[j], COPING), (*rim[k], COPING))
            mesh.facing("stack", True, (*rim[k], COPING), (*rim[j], COPING), (*ring[j], COPING), (*ring[k], COPING))
            mesh.quad("stack", (*ring[j], PIT_FLOOR), (*ring[k], PIT_FLOOR), (*ring[k], COPING), (*ring[j], COPING))
        if mesh is near:
            a, b = circle(RAIL_RING[0]), circle(RAIL_RING[1])
            for k in range(sides):
                j = (k + 1) % sides
                near.facing("opening", True, (*a[k], RAIL_RING_Z), (*a[j], RAIL_RING_Z), (*b[j], RAIL_RING_Z), (*b[k], RAIL_RING_Z))
    # The old girder bridge (47.68 m along its z, its middle at its origin),
    # scaled to the bridge's 18.5 m and turned to where it rests.
    scale = (2 * TURNTABLE_R - 0.2) / 47.68
    b = math.radians(girder_bearing)
    cb, sb = math.cos(b), math.sin(b)

    def place(p):
        x, y, z = old_plan(p)
        x, y = x * scale, y * scale
        return (f[0] + x * cb + y * sb, f[1] - x * sb + y * cb, z * scale)
    gantry = []
    for pts, c in bake_texture.bake(os.path.join(old_dir, OLD_GIRDER), "old-girder", False):
        old = pts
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
        if c == "opening" and tri_area(pts) < 0.05 and abs(pts[0][2] - pts[1][2]) + abs(pts[0][2] - pts[2][2]) > 0.05:
            continue
        lift = RAIL_LIFT if c == "opening" else 0.0
        near.tri(c, *[(p[0], p[1], max(p[2], 0.0) + lift) for p in pts])
        if c == "oxide" and min(p[2] for p in pts) > 1.6:
            gantry += [old_plan(p) for p in old]
    # Far away the bridge is its deck, a box to the old deck's height, and
    # its gantry two posts and a beam.
    gx, gy, _ = place((0, 0, 0))
    far.box(gx, gy, 5.8 * scale, 47.68 * scale, 0.2 * scale, 3.3 * scale, "oxide", yaw=-b)
    if gantry:
        xs = [p[0] for p in gantry]
        ys = [p[1] for p in gantry]
        top = max(p[2] for p in gantry) * scale
        mid_y = (min(ys) + max(ys)) / 2
        for x in (min(xs) + 0.4 / scale, max(xs) - 0.4 / scale):
            px, py, _ = place((x, 0, -mid_y))
            far.box(px, py, 0.35, 0.35, 3.3 * scale, top, "oxide", yaw=-b)
        px, py, _ = place(((min(xs) + max(xs)) / 2, 0, -mid_y))
        far.box(px, py, (max(xs) - min(xs)) * scale, 0.35, top - 0.35, top, "oxide", yaw=-b)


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
