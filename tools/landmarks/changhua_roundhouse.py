#!/usr/bin/env python3
"""Decision 1154: the Changhua Roundhouse (彰化扇形車庫, 1922), remade from
the owner's earlier version the way decision 1135 made Bungo-Mori's
(`bungo_mori_roundhouse.py`, whose helpers this uses), in place of decision
581's model drawn in code (the owner, 2026-12-04: the earlier version's
roundhouse, fitted to the real one, looks better).

The earlier version's roundhouse (`item_0b7296fe8458392569167aac.glb`, the
same as Bungo-Mori's) already has Changhua's front: open stalls between
piers with corner haunches, a band of steel sashes over each doorway, a
cornice, a low flat roof and, set back from it, a clerestory up to the main
roof that slopes down to the back wall. This tool

- bakes it as `tools/old-models/bake_texture.py` does (the game draws no
  textures), into this landmark's materials;
- lays it on the real one (`tools/landmarks/changhua_osm.json`,
  OpenStreetMap, ODbL: the outline, way 220285047; the turntable, way
  220285048, whose middle the stalls radiate from; the twelve stall
  tracks): the piers midway between the stall tracks' bearings, the fan's
  ends at the back wall's end corners, the piers' faces on the outline's
  front, each stall as deep as the outline at its track (stalls 5 to 8
  reach 6 m further back; their roof is the white one of the aerial
  photograph). Each stall is the old middle stall mapped corner to corner
  onto it, its heights the old ones times ``HEIGHT``; the low roof in front
  of the clerestory is ``LOW_ROOF`` metres deep (the front photograph:
  the smokejacks just behind the cornice, the clerestory seen over them),
  its piers narrowed to the photograph's (``slim``);
- stands a smokejack with a cap on every stall (the photographs: twelve,
  numbered), up to ``STACK_TOP``;
- adds the east and west wings (the outline's two annexes), the stall
  tracks from the turntable's pit, through the doorways to the back, and
  the wooden walkway across them in front of the doors.

The turntable itself is decision 441's (``Map3DDepotFacilities``), which
decision 1154 moves onto the turntable's real middle; the model leaves its
pit (``PIT`` metres round that middle) clear.

The colours are Changhua's from the photographs (ochre walls, blue-grey
sashes, grey and white roofs), each an existing ``Map3DPalette`` colour.

    python3 -I tools/landmarks/changhua_roundhouse.py \\
        --old ~/SwiftRailMac/assets/models --out /tmp/ch
    python3 -I tools/landmarks/glb_to_swift.py --enum Map3DChanghuaRoundhouse \\
        --materials wall,opening,roof,frame,glass,gravel,rail,timber,edge,green,whiteRoof \\
        --source "tools/landmarks/changhua_roundhouse.py" \\
        --out Sources/GamePresentation/Map3DChanghuaRoundhouseMesh.swift \\
        /tmp/ch/tw-changhua-roundhouse.glb /tmp/ch/tw-changhua-roundhouse-far.glb

(The old GLB is kept in `a91453/railway-assets-private-2`
`game-art-previews/docs/art/jp-bungo-mori-roundhouse-2026-12/old-version/`.)
The model stays in decision 581's frame: metres east and north of the
outline's bounding box's middle (24.0858608 N, 120.5401168 E). It prints
the stall bounds and radii ``Map3DRoundhouseStock`` parks its locomotives
by.
"""

import argparse
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "old-models"))
import ocean_park_dress as kit  # noqa: E402  (Mesh, write_glb)
import bake_texture  # noqa: E402
import bungo_mori_roundhouse as bm  # noqa: E402  (the old model's bay, its plan, the fan's geometry)

ROOT = os.path.dirname(os.path.dirname(HERE))
OSM = os.path.join(ROOT, "tools/landmarks/changhua_osm.json")
NAME = "tw-changhua-roundhouse"
# Decision 581's origin: way 220285047's bounding box's middle.
ORIGIN = (24.0858608, 120.5401168)
METRES = (110759.57586307148, 101712.67166308117)  # per degree north and east there

MATERIALS = ["wall", "opening", "roof", "frame", "glass", "gravel", "rail", "timber", "edge", "green", "whiteRoof"]
kit.COLOURS.update({
    "wall": 0xBBB2A9,      # Map3DPalette.hallWalls' warm grey: the weathered walls, piers and smokejacks
    "opening": 0x2B2F36,   # dark: the stalls' insides
    "roof": 0x8A9099,      # steel: the low roof and the old roofs, dark grey (aerial photograph)
    "frame": 0x7A93A6,     # paneSky: the blue-grey steel sashes
    "glass": 0x4F5660,     # slateRoofTile: the panes
    "gravel": 0x7E786D,    # ballast: the tracks' bed
    "rail": 0x6E7379,      # rail
    "timber": 0x9A7657,    # timber: the walkway and the sleepers
    "edge": 0xB56A4C,      # terracottaTile: the walkway's orange edge
    "green": 0x6D8E82,     # patinaGreen: the wings' green dado
    "whiteRoof": 0xDADCDD, # hallWalls' white: stalls 5-8's white roof (aerial photograph)
})

# The old model's texture colours, each standing for one of the materials.
bake_texture.MODELS["changhua-roundhouse"] = {
    "classes": MATERIALS, "scale": 0.5, "raw": True,
    "nearOnly": ("glass",), "square": ("glass",),
    "materials": {
        # The roof, the smokejacks (left out) and the inner parapet.
        0: [("roof", (10, 40, 35)), ("roof", (0, 28, 24)), ("wall", (130, 130, 105)), ("wall", (110, 110, 90)),
            ("opening", (55, 55, 62)), ("opening", (22, 22, 22)), ("roof", (130, 80, 45)), ("wall", (150, 150, 150))],
        # The walls: concrete, its pilasters, steel-sash windows, a dark plinth.
        1: [("wall", (175, 175, 150)), ("wall", (190, 190, 168)), ("wall", (145, 145, 122)), ("wall", (168, 168, 168)),
            ("wall", (100, 100, 76)), ("glass", (12, 32, 32)), ("glass", (5, 8, 8)), ("frame", (28, 28, 28))],
    },
}

# Heights: the old cornice (its low roof, 14.31) at Changhua's 7.06 m
# (decision 581's survey of the photographs), so the old main roof's top
# (17.09) stands at 8.43 m and a doorway's lintel (10.72) at 5.29 m.
HEIGHT = 7.06 / bm.OLD_ROOF_INNER
# The fan's two ends (degrees anticlockwise from east round the
# turntable's middle): the back wall's end corners, nodes 2294127393 and
# 3121764006 in the east (55.62 and 55.66), 2294127389 in the west.
EAST_END, WEST_END = 55.64, 157.50
# Old plan y (out from the old turntable's middle at a bay's middle): the
# piers' faces and the cornice's front (29.6), the window recess and the
# piers' backs (31.22), the clerestory's face (34.8).
OLD_FACE, OLD_RECESS, OLD_CLERESTORY = 29.6, 31.22, 34.8
# The low roof between the cornice and the clerestory, 2.6 m in the old
# model (the first review: 8 m hid the clerestory behind the smokejacks;
# the second: at 4.5 m the cornice still hid it from the turntable, where
# the front photograph sees a dark band of windows between the stacks).
# The smokejacks' caps reach 2.68 m behind the doorways.
LOW_ROOF = 3.0
# The piers: the old ones, across a bay, 0 to 0.104 of it on each side
# at their faces (old x 4.7 to 5.97 at y 30) and to 0.11 at their backs,
# are a fifth of a bay, 0.84 to 0.96 m here; the front photograph's are
# 13 to 15% of a bay (the second review: 0.55 to 0.65 m). Each half pier
# is narrowed round the pier's middle by PIER_SCALE (`slim`), at the
# front, easing back to the old width between the piers' backs and the
# clerestory (old `t`, set in `build`).
PIER, PIER_SCALE = 0.11, 0.673
PIER_T = [0.0, 0.0]
# The clerestory's face (old units, above the low roof, 14.31): its old
# sashes are drawn dark (the second review: the front photograph reads a
# dark band of windows between the smokejacks) with light glazing bars
# over them: upright ones every 1.5 (74 cm) and a sill and a transom.
CLERESTORY_SILL = 14.31 - 0.05
CLERESTORY_X, CLERESTORY_Z = 6.2, (14.31, 17.09)
CLERESTORY_BARS = tuple(-6.0 + 1.5 * k for k in range(9))
CLERESTORY_RAILS = (14.55, 15.75)
# The smokejacks, one to a stall, numbered on the real ones: STACK_AT
# metres behind the doorways' line, up to 10.28 m (decision 581's survey).
STACK_AT, STACK_R, STACK_TOP = 2.0, 0.45, 10.28
CAP_R, CAP = 0.68, 0.32
# The stalls whose roof is the white one (the aerial photograph): 5 to 8.
WHITE_STALLS = (5, 6, 7, 8)
WHITE_LIFT = 0.06  # the white roof over the grey where they meet at a pier
# The band of sashes over a doorway, in the old bay's plan (x across, z
# up): on the fascia (old y 30), between the piers (old x 4.7).
BAND_X, BAND_Z = 4.65, (10.85, 13.15)
BAND_SASHES, BAND_COLUMNS = ((-4.55, -0.05), (0.05, 4.55)), 4
BAND_ROWS = ((11.0, 11.95), (12.05, 13.0))
BAND_BAR = 0.07  # half a glazing bar, old units
FRAME_OUT, PANE_OUT_OLD = 0.15, 0.3  # old units in front of the fascia (7 and 15 cm)
# The white roof's vents: on each stall's middle, this far from the
# turntable's middle (the aerial photograph).
VENT_AT, VENT_R, VENT_UP = 47.0, 0.4, 0.7
# The addition's back windows: two to a stall, each of two sashes.
BACK_WINDOWS = (1.2, 5.8)
BACK_PANES = ((1.4, 3.4), (3.6, 5.6))
# The stall tracks end here (OpenStreetMap: 49.2 to 51.3 m out).
TRACK_END = 52.5
INSIDE = 0.93  # how far back a stall's inside wall is drawn, of its depth
PANE_OUT = 0.07
FLOOR = 0.01  # the stalls' floor, just above the ground, under the tracks' bed
TINY = 0.2  # old square metres: a face the far model leaves out
# Decision 441's turntable pit, round the turntable's middle.
PIT = 13.0
# The tracks: a gravel bed 1.9 m wide to 0.07 m, rails 1,067 mm apart to
# 0.19 m (``Map3DRoundhouseStock.railTop``); an inspection pit in each
# stall, a dark strip between the rails; sleepers in the yard. (The
# levels keep 6 cm apart: landmark_check's 5 cm.)
BED_W, BED_Z, GAUGE, RAIL_W, RAIL_TOP = 1.9, 0.07, 1.067, 0.11, 0.19
PIT_W, PIT_Z = 0.76, 0.13
SLEEPERS = (0.18, 0.38, 0.58, 0.78)
TRACK_BACK = 2.0  # the tracks stop short of the back wall
# The walkway in front of the doors (the photographs: boards with an
# orange edge across the tracks), from 2.3 to 1.05 m before the faces.
WALK = (2.3, 1.05)
WALK_Z, EDGE_W = 0.13, 0.2
# The wings: east 6.2 m, west 6.0 m high (decision 581), a green dado.
WING_EAST_H, WING_WEST_H, DADO = 6.2, 6.0, 1.0
WING_WINDOWS = (1.9, 4.8)


def build(old_dir):
    osm = json.load(open(OSM))
    mn, me = METRES

    def local(p):
        return ((p[1] - ORIGIN[1]) * me, (p[0] - ORIGIN[0]) * mn)
    ring = [local(p) for p in osm["roundhouse"]["ring"][:-1]]
    table = [local(p) for p in osm["turntable"]["ring"][:-1]]
    f = (sum(p[0] for p in table) / len(table), sum(p[1] for p in table) / len(table))

    def angle(p):
        return math.degrees(math.atan2(p[1] - f[1], p[0] - f[0]))

    def polar(r, a):
        return (f[0] + r * math.cos(math.radians(a)), f[1] + r * math.sin(math.radians(a)))
    # Each stall track's bearing: its end furthest in.
    tracks = []
    for t in osm["stallTracks"]:
        pts = [local(p) for p in t["line"]]
        tracks.append(angle(max(pts, key=lambda p: math.dist(f, p))))
    tracks.sort()
    bounds = [EAST_END] + [(a + b) / 2 for a, b in zip(tracks, tracks[1:])] + [WEST_END]
    # The front (the outline's inner wall, its west wing's corner with
    # it) and the back (its outer wall), as polylines.
    front = sorted((p for p in ring if 28 <= math.dist(f, p) <= 32), key=angle)
    back = [p for p in ring if math.dist(f, p) > 50 and EAST_END - 0.1 <= angle(p) <= WEST_END + 0.1]
    # bm's fan runs by bearing (clockwise from north), from its smallest:
    # here bay 0 is the west stall, 12, and bay 11 the east one, 1.
    edges = [90 - a for a in reversed(bounds)]
    bays = len(edges) - 1

    def stall(i):
        return bays - i
    reach = [bm.radius_along(f, back, (edges[i] + edges[i + 1]) / 2) for i in range(bays)]
    # The old fan ends at the back wall of the stalls round it; stalls 5
    # to 8 reach further back with a flat-roofed addition (the aerial
    # photograph's white roof), drawn on its own.
    deep = [i for i in range(bays) if stall(i) in WHITE_STALLS]
    shallow = [reach[min(deep) - 1], reach[max(deep) + 1]]
    rout = [sum(shallow) / 2 if i in deep else reach[i] for i in range(bays)]
    face = [bm.radius_along(f, front, b) for b in edges]
    # The old piers' faces stand in front of the old inner wall (by this
    # much of a stall's depth), so the inner wall a bay is mapped onto is
    # set back that far behind the outline's front, each bay by its own
    # depth.
    t_face = bm.bay_coords(bm.old_point(0, OLD_FACE, 0, 90), 90)[1]
    rin = [((face[i] - t_face * rout[i]) / (1 - t_face), (face[i + 1] - t_face * rout[i]) / (1 - t_face)) for i in range(bays)]
    t_recess = bm.bay_coords(bm.old_point(0, OLD_RECESS, 0, 90), 90)[1]
    t_clerestory = bm.bay_coords(bm.old_point(0, OLD_CLERESTORY, 0, 90), 90)[1]
    PIER_T[:] = [t_recess + 0.005, t_clerestory - 0.005]

    def chord(b, i):
        """How far from the middle, at bearing `b`, bay `i`'s inner wall
        is (a chord between its corners)."""
        p, q = bm.at(f, edges[i + 1], rin[i][1]), bm.at(f, edges[i], rin[i][0])
        d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
        ex, ey = q[0] - p[0], q[1] - p[1]
        wx, wy = p[0] - f[0], p[1] - f[1]
        return (wx * ey - wy * ex) / (d[0] * ey - d[1] * ex)

    def door_line(b, i):
        """How far from the middle, at bearing `b`, bay `i`'s piers'
        faces are (the line between its two corners on the outline)."""
        p, q = bm.at(f, edges[i + 1], face[i + 1]), bm.at(f, edges[i], face[i])
        d = (math.sin(math.radians(b)), math.cos(math.radians(b)))
        ex, ey = q[0] - p[0], q[1] - p[1]
        wx, wy = p[0] - f[0], p[1] - f[1]
        return (wx * ey - wy * ex) / (d[0] * ey - d[1] * ex)

    def warp(t, i):
        """The old `t` widened behind the window recess so that the
        clerestory's face stands ``LOW_ROOF`` behind the cornice."""
        if t <= t_recess:
            return t
        depth = rout[i] - rin[i][0]
        want = t_face + LOW_ROOF / depth
        if t <= t_clerestory:
            return t_recess + (t - t_recess) * (want - t_recess) / (t_clerestory - t_recess)
        return want + (t - t_clerestory) * (1 - want) / (1 - t_clerestory)

    def radius(b, i, t):
        r_in = chord(b, i)
        return r_in + t * (rout[i] - r_in)

    def place(p, i, centre):
        """An old point of the old bay at `centre` in new bay `i` (as
        bm.build's `place`, the depth warped)."""
        s, t, z = bm.bay_coords(p, centre)
        while s > 1 and i > 0:
            i, centre = i - 1, centre + bm.OLD_BAY
            s, t, z = bm.bay_coords(p, centre)
        while s < 0 and i < bays - 1:
            i, centre = i + 1, centre - bm.OLD_BAY
            s, t, z = bm.bay_coords(p, centre)
        s = slim(min(max(s, 0.0), 1.0), t)
        b = edges[i + 1] + s * (edges[i] - edges[i + 1])
        return bm.at(f, b, radius(b, i, warp(t, i))) + (z * HEIGHT,)

    def profile(i, t):
        """The top of bay `i` at `t` along its side: the cornice and low
        roof to the clerestory, the main roof from there down to the back."""
        if t < t_clerestory:
            return bm.OLD_ROOF_INNER * HEIGHT
        return bm.roof_height(1 - (1 - t) * (1 - bm.ROOF_FROM) / (1 - t_clerestory)) * HEIGHT / bm.HEIGHT

    near, far = kit.Mesh(), kit.Mesh()
    vents = []
    centre = 4 * bm.OLD_BAY  # the old middle stall
    for mesh, is_far in ((near, False), (far, True)):
        faces = bake_texture.bake(os.path.join(old_dir, bm.OLD_ROUNDHOUSE), "changhua-roundhouse", is_far)
        stall_bay = [(p, c) for p, c in faces if 78.75 <= bm.old_angle(p) < 101.25]
        for i in range(bays):
            white = stall(i) in WHITE_STALLS
            for pts, c in stall_bay:
                if bm.is_smokejack(pts, centre):
                    continue
                if is_far and bm.tri_area(pts) < TINY:
                    continue
                if is_far and c in ("glass", "frame"):
                    c = "glass"  # far off a window is its dark panes
                if c == "frame" and min(p[1] for p in pts) > CLERESTORY_SILL:
                    # the clerestory's sashes: dark panes (the front
                    # photograph: a dark band between the smokejacks), their
                    # bars drawn over them below
                    c = "glass"
                if c == "roof":
                    # white over stalls 5 to 8 behind the clerestory, by
                    # the stall it lies over (an old roof panel reaches
                    # over a pier into the next one)
                    cs = [bm.bay_coords(p, centre) for p in pts]
                    s_mid, t_mid = sum(q[0] for q in cs) / 3, sum(q[1] for q in cs) / 3
                    j = i - 1 if s_mid > 1 else i + 1 if s_mid < 0 else i
                    if 0 <= j < bays and stall(j) in WHITE_STALLS and t_mid > t_clerestory:
                        c = "whiteRoof"
                placed = [place(p, i, centre) for p in pts]
                if c == "whiteRoof":
                    # a hand above the grey where a panel reaches over
                    # the pier into the grey stall beside it
                    placed = [(x, y, z + WHITE_LIFT) for x, y, z in placed]
                mesh.tri(c, *placed)
            lo, hi = edges[i], edges[i + 1]
            # The stall's inside, dark (open right through in the old
            # model), its back wall's windows light.
            inside = [bm.at(f, b, radius(b, i, INSIDE)) for b in (lo, hi)]
            top = bm.OLD_OPENING_TOP * HEIGHT
            mesh.quad("opening", (*inside[0], 0), (*inside[1], 0), (*inside[1], top), (*inside[0], top))
            door = [bm.at(f, lo, face[i]), bm.at(f, hi, face[i + 1])]
            mesh.facing("opening", True, (*door[0], FLOOR), (*door[1], FLOOR), (*inside[1], FLOOR), (*inside[0], FLOOR))
            if not is_far:
                wx, wy = inside[1][0] - inside[0][0], inside[1][1] - inside[0][1]
                wl = math.hypot(wx, wy)
                nx, ny = wy / wl, -wx / wl
                mx, my = (inside[0][0] + inside[1][0]) / 2, (inside[0][1] + inside[1][1]) / 2
                if nx * (f[0] - mx) + ny * (f[1] - my) < 0:
                    nx, ny = -nx, -ny
                for s0, s1 in ((0.12, 0.44), (0.56, 0.88)):
                    pane = [(inside[0][0] + s * wx + nx * PANE_OUT, inside[0][1] + s * wy + ny * PANE_OUT) for s in (s0, s1)]
                    mesh.quad("frame", (*pane[0], 1.0), (*pane[1], 1.0), (*pane[1], top - 0.4), (*pane[0], top - 0.4))
            # The smokejack: a round stack with a cap, on the low roof.
            b = (lo + hi) / 2
            x, y = bm.at(f, b, door_line(b, i) + STACK_AT)
            z = bm.OLD_ROOF_INNER * HEIGHT
            sides = 6 if is_far else 10
            mesh.cylinder(x, y, STACK_R, z - 0.05, STACK_TOP - CAP, "wall", sides=sides)
            mesh.cylinder(x, y, CAP_R, STACK_TOP - CAP, STACK_TOP, "wall", sides=sides, cap="wall")
            cap = [(x + CAP_R * math.cos(2 * math.pi * k / sides), y + CAP_R * math.sin(2 * math.pi * k / sides)) for k in range(sides)]
            for k in range(1, sides - 1):
                mesh.tri("wall", (*cap[0], STACK_TOP - CAP), (*cap[k + 1], STACK_TOP - CAP), (*cap[k], STACK_TOP - CAP))
            # The band of sashes over the doorway, on the fascia between
            # the piers (the photographs: blue-grey frames, two sashes
            # of four panes by two).
            frame = [place(bm.old_point(x, bm.FRONT_Y - FRAME_OUT, z, centre), i, centre) for x, z in
                     ((-BAND_X, BAND_Z[0]), (BAND_X, BAND_Z[0]), (BAND_X, BAND_Z[1]), (-BAND_X, BAND_Z[1]))]
            mesh.quad("glass" if is_far else "frame", *frame)
            if not is_far:
                for x0, x1 in BAND_SASHES:
                    w = (x1 - x0) / BAND_COLUMNS
                    for k in range(BAND_COLUMNS):
                        for z0, z1 in BAND_ROWS:
                            a0, a1 = x0 + k * w + BAND_BAR, x0 + (k + 1) * w - BAND_BAR
                            mesh.quad("glass", *[place(bm.old_point(x, bm.FRONT_Y - PANE_OUT_OLD, z, centre), i, centre)
                                                 for x, z in ((a0, z0), (a1, z0), (a1, z1), (a0, z1))])
            if not is_far:
                # the clerestory's glazing bars over its dark panes
                for x in CLERESTORY_BARS:
                    mesh.quad("frame", *[place(bm.old_point(x + dx, OLD_CLERESTORY - FRAME_OUT, z, centre), i, centre)
                                         for dx, z in ((-BAND_BAR, CLERESTORY_Z[0]), (BAND_BAR, CLERESTORY_Z[0]),
                                                       (BAND_BAR, CLERESTORY_Z[1]), (-BAND_BAR, CLERESTORY_Z[1]))])
                for z in CLERESTORY_RAILS:
                    mesh.quad("frame", *[place(bm.old_point(x, OLD_CLERESTORY - FRAME_OUT, z + dz, centre), i, centre)
                                         for x, dz in ((-CLERESTORY_X, -BAND_BAR), (CLERESTORY_X, -BAND_BAR),
                                                       (CLERESTORY_X, BAND_BAR), (-CLERESTORY_X, BAND_BAR))])
            if white and not is_far:
                vents.append(bm.at(f, b, VENT_AT))
        # The addition behind stalls 5 to 8: from the old back wall to the
        # outline's, flat-roofed at the old back wall's top, two tall
        # windows to a stall in its back wall.
        top_z = bm.OLD_ROOF_BACK * HEIGHT + WHITE_LIFT
        for i in deep:
            lo, hi = edges[i], edges[i + 1]
            # its front on the old roof's back edge, corner for corner:
            # that edge is the old outer wall's chords, a little inside
            # the arc at `rout` (a front of its own left slits of ground)
            seam = {}
            for t in mesh.parts["whiteRoof"]:
                for p in t:
                    b = bm.bearing(f, p)
                    if abs(math.dist(f, p[:2]) - rout[i]) < 0.05 and abs(p[2] - top_z) < 0.01 and lo - 1e-3 <= b <= hi + 1e-3:
                        seam[round(b, 4)] = p[:2]
            for b in (lo, hi):
                if not any(abs(k - b) < 1e-3 for k in seam):
                    seam[b] = bm.at(f, b, rout[i])
            arcs = sorted(seam)
            arc_in = [seam[b] for b in arcs]
            arc_out = [bm.at(f, b, reach[i]) for b in arcs]
            for k in range(len(arcs) - 1):
                mesh.facing("whiteRoof", True, (*arc_in[k], top_z), (*arc_in[k + 1], top_z), (*arc_out[k + 1], top_z), (*arc_out[k], top_z))
                a, c = arc_out[k], arc_out[k + 1]
                outward_quad(mesh, "wall", f, (*a, 0), (*c, 0), (*c, top_z), (*a, top_z))
            for b, j in ((lo, i - 1), (hi, i + 1)):
                if j in deep:
                    continue
                q = [(*bm.at(f, b, rout[i]), 0), (*bm.at(f, b, reach[i]), 0), (*bm.at(f, b, reach[i]), top_z), (*bm.at(f, b, rout[i]), top_z)]
                bm.facing_out(mesh, "wall", (q[0], q[1], q[2]), b, -1 if b == lo else 1)
                bm.facing_out(mesh, "wall", (q[0], q[2], q[3]), b, -1 if b == lo else 1)
            for s0, s1 in ((0.14, 0.42), (0.58, 0.86)):
                b0, b1 = lo + s0 * (hi - lo), lo + s1 * (hi - lo)
                p0, p1 = bm.at(f, b0, reach[i] + PANE_OUT), bm.at(f, b1, reach[i] + PANE_OUT)
                outward_quad(mesh, "glass" if is_far else "frame", f, (*p0, BACK_WINDOWS[0]), (*p1, BACK_WINDOWS[0]),
                             (*p1, BACK_WINDOWS[1]), (*p0, BACK_WINDOWS[1]))
                if not is_far:
                    for c0, c1 in ((0.08, 0.46), (0.54, 0.92)):
                        for z0, z1 in BACK_PANES:
                            q0 = bm.at(f, b0 + c0 * (b1 - b0), reach[i] + 2 * PANE_OUT)
                            q1 = bm.at(f, b0 + c1 * (b1 - b0), reach[i] + 2 * PANE_OUT)
                            outward_quad(mesh, "glass", f, (*q0, z0), (*q1, z0), (*q1, z1), (*q0, z1))
        # The fan's two end walls, upright on their rays.
        for i, b, outward in ((0, edges[0], -1), (bays - 1, edges[-1], 1)):
            t0 = t_face
            tc = warp(t_clerestory, i)
            low, high, back_z = bm.OLD_ROOF_INNER * HEIGHT, bm.OLD_ROOF_TOP * HEIGHT, bm.OLD_ROOF_BACK * HEIGHT
            for poly in (((t0, 0.0), (tc, 0.0), (tc, low), (t0, low)), ((tc, 0.0), (1.0, 0.0), (1.0, back_z), (tc, high))):
                pts = [(*bm.at(f, b, radius(b, i, t)), z) for t, z in poly]
                for k in range(1, len(pts) - 1):
                    bm.facing_out(mesh, "wall", (pts[0], pts[k], pts[k + 1]), b, outward)
        # Where two stalls side by side reach back differently (4 and 5,
        # 8 and 9), the wall between them where one stands over the other.
        for i in range(bays - 1):
            if abs(rout[i] - rout[i + 1]) < 0.05:
                continue
            b = edges[i + 1]

            def top(j, r):
                t = (r - radius(b, j, 0)) / (rout[j] - radius(b, j, 0))
                if t > 1 + 1e-6:
                    return 0.0
                # back from the warped t to the old one
                tw = t
                depth = rout[j] - rin[j][0]
                want = t_face + LOW_ROOF / depth
                if tw <= want:
                    return bm.OLD_ROOF_INNER * HEIGHT
                return profile(j, t_clerestory + (tw - want) * (1 - t_clerestory) / (1 - want))
            breaks = set()
            for j in (i, i + 1):
                depth = rout[j] - rin[j][0]
                for t in (t_face, t_face + LOW_ROOF / depth, 1.0):
                    breaks.add(radius(b, j, t))
            rs = sorted(breaks)
            for r0, r1 in zip(rs, rs[1:]):
                a0, a1 = top(i, r0 + 1e-4), top(i, r1 - 1e-4)
                c0, c1 = top(i + 1, r0 + 1e-4), top(i + 1, r1 - 1e-4)
                p0, p1 = bm.at(f, b, r0), bm.at(f, b, r1)
                for (lo0, lo1, hi0, hi1, outward) in ((a0, a1, c0, c1, -1), (c0, c1, a0, a1, 1)):
                    if hi0 > lo0 + 1e-3 and hi1 > lo1 + 1e-3:
                        q = [(*p0, lo0), (*p1, lo1), (*p1, hi1), (*p0, hi0)]
                        bm.facing_out(mesh, "wall", (q[0], q[1], q[2]), b, outward)
                        bm.facing_out(mesh, "wall", (q[0], q[2], q[3]), b, outward)
        # The wings: the outline's two annexes, flat-roofed, a green dado.
        # (the outline's nodes by their place in the way: the east wing
        # 17 to 20, the west 39 to 41 and 0; each closed by the fan's end
        # wall, which is not drawn twice)
        east = [bm.at(f, edges[-1], face[-1]), ring[20], ring[19], ring[18], ring[17], bm.at(f, edges[-1], rout[-1])]
        west = [bm.at(f, edges[0], rout[0]), ring[41], ring[40], ring[39], bm.at(f, edges[0], face[0])]
        for wing, height, side in ((east, WING_EAST_H, 2), (west, WING_WEST_H, 0)):
            ccw = kit.area(wing) > 0
            n = len(wing)
            for k in range(n - 1):  # the last side is the fan's end wall
                a, b = (wing[k], wing[k + 1]) if ccw else (wing[k + 1], wing[k])
                for z0, z1, mat in ((0, DADO, "green"), (DADO, height, "wall")):
                    mesh.quad(mat, (*a, z0), (*b, z0), (*b, z1), (*a, z1))
            ring_ccw = wing if ccw else wing[::-1]
            for a, b, c in kit.triangulate(ring_ccw):
                mesh.tri("roof", (*ring_ccw[a], height), (*ring_ccw[b], height), (*ring_ccw[c], height))
            if not is_far:
                # windows along the long outer side
                p, q = wing[side], wing[side + 1]
                for t0, t1 in ((0.15, 0.36), (0.44, 0.65), (0.72, 0.88)):
                    pa = (p[0] + t0 * (q[0] - p[0]), p[1] + t0 * (q[1] - p[1]))
                    pb = (p[0] + t1 * (q[0] - p[0]), p[1] + t1 * (q[1] - p[1]))
                    ex, ey = q[0] - p[0], q[1] - p[1]
                    el = math.hypot(ex, ey)
                    nx, ny = (ey / el, -ex / el) if ccw else (-ey / el, ex / el)
                    pa, pb = (pa[0] + nx * PANE_OUT, pa[1] + ny * PANE_OUT), (pb[0] + nx * PANE_OUT, pb[1] + ny * PANE_OUT)
                    a, b = (pa, pb) if ccw else (pb, pa)
                    mesh.quad("frame", (*a, WING_WINDOWS[0]), (*b, WING_WINDOWS[0]), (*b, WING_WINDOWS[1]), (*a, WING_WINDOWS[1]))
    # The white roof's vents (the aerial photograph's dots), standing on it.
    for x, y in vents:
        z = roof_at(near.parts["whiteRoof"], x, y)
        near.cylinder(x, y, VENT_R, z - 0.2, z + VENT_UP, "wall", sides=8, cap="roof")
    # The tracks: from the pit's edge, through each doorway, to the back.
    for i in range(bays):
        a = 90 - (edges[i] + edges[i + 1]) / 2
        door = (face[i] + face[i + 1]) / 2
        for mesh, is_far in ((near, False), (far, True)):
            strip(mesh, f, a, PIT + 0.05, min(rout[i], TRACK_END) - TRACK_BACK, BED_W, 0, BED_Z, "gravel")
            if is_far:
                continue
            for side in (-GAUGE / 2, GAUGE / 2):
                strip(mesh, f, a, PIT + 0.05, min(rout[i], TRACK_END) - TRACK_BACK, RAIL_W, BED_Z, RAIL_TOP, "rail", offset=side)
            strip(mesh, f, a, door + 0.4, min(rout[i], TRACK_END) - TRACK_BACK - 1.2, PIT_W, BED_Z, PIT_Z, "opening")
            for k in SLEEPERS:
                r = PIT + 0.05 + k * (door - WALK[0] - PIT)
                strip(mesh, f, a, r - 0.13, r + 0.13, BED_W - 0.2, BED_Z, WALK_Z, "timber")
        # The walkway in front of the doors, with its orange edge.
        lo, hi = 90 - edges[i + 1], 90 - edges[i]
        for mesh, is_far in ((near, False), (far, True)):
            r0 = [face[i + 1] - WALK[0], face[i] - WALK[0]]
            r1 = [face[i + 1] - WALK[1], face[i] - WALK[1]]
            slab(mesh, f, (lo, hi), r0, r1, 0, WALK_Z, "timber", open_inner=not is_far)
            if not is_far:
                slab(mesh, f, (lo, hi), [r - EDGE_W for r in r0], r0, 0, WALK_Z, "edge", open_outer=True)
    facts = dict(focus=f, bounds=bounds, tracks=tracks, face=face, rout=list(reversed(rout)),
                 door=[door_line((edges[i] + edges[i + 1]) / 2, i) for i in reversed(range(bays))])
    return near, far, facts


def slim(s, t):
    """An old bay's `s` at `t` with its half piers narrowed round the
    piers' middles: at the front (to the piers' backs, ``PIER_T``) each
    side's 0..PIER (a half pier and its back's corner) squeezed by
    PIER_SCALE and the doorway stretched to fill, so the haunches and the
    band of sashes, which reach to the piers, follow them; easing back to
    the old `s` by the clerestory (the stalls' insides, their columns and
    the brackets on them, keep theirs)."""
    if s > 0.5:
        return 1 - slim(1 - s, t)
    narrow = PIER * PIER_SCALE
    new = s * PIER_SCALE if s <= PIER else narrow + (s - PIER) * (0.5 - narrow) / (0.5 - PIER)
    w = min(max((PIER_T[1] - t) / (PIER_T[1] - PIER_T[0]), 0.0), 1.0)
    return s + w * (new - s)


def roof_at(tris, x, y):
    """The highest of `tris` over (`x`, `y`)."""
    best = None
    for a, b, c in tris:
        d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(d) < 1e-12:
            continue
        w0 = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / d
        w1 = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / d
        w2 = 1 - w0 - w1
        if min(w0, w1, w2) >= -1e-9:
            z = w0 * a[2] + w1 * b[2] + w2 * c[2]
            best = z if best is None else max(best, z)
    if best is None:
        raise SystemExit(f"no roof over {x:.1f}, {y:.1f}")
    return best


def outward_quad(mesh, mat, f, a, b, c, d):
    """An upright quad wound to face away from `f`."""
    u = [b[k] - a[k] for k in range(3)]
    v = [c[k] - a[k] for k in range(3)]
    nx, ny = u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2]
    mx, my = (a[0] + c[0]) / 2 - f[0], (a[1] + c[1]) / 2 - f[1]
    if nx * mx + ny * my > 0:
        mesh.quad(mat, a, b, c, d)
    else:
        mesh.quad(mat, d, c, b, a)


def strip(mesh, f, a, r0, r1, w, z0, z1, mat, offset=0.0):
    """A box `w` wide from `r0` to `r1` out along `a` (degrees from east
    round `f`), `offset` to its left, from `z0` to `z1`."""
    c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
    n = (-s, c)
    ring = []
    for r, side in ((r0, -1), (r1, -1), (r1, 1), (r0, 1)):
        k = offset + side * w / 2
        ring.append((f[0] + r * c + n[0] * k, f[1] + r * s + n[1] * k))
    mesh.prism(ring, z0, z1, mat, mat)


def slab(mesh, f, angles, r0, r1, z0, z1, mat, open_inner=False, open_outer=False):
    """A slab between radii `r0` and `r1` (each at the two angles),
    without its side along `r0` (`open_inner`) or `r1` (`open_outer`)
    where another slab stands against it."""
    ring = []
    for a, r in ((angles[1], r0[1]), (angles[0], r0[0]), (angles[0], r1[0]), (angles[1], r1[1])):
        ring.append((f[0] + r * math.cos(math.radians(a)), f[1] + r * math.sin(math.radians(a))))
    # anticlockwise from above: r0's side first, r1's third
    for k in range(4):
        if (k == 0 and open_inner) or (k == 2 and open_outer):
            continue
        p, q = ring[k], ring[(k + 1) % 4]
        mesh.quad(mat, (*p, z0), (*q, z0), (*q, z1), (*p, z1))
    mesh.quad(mat, *[(*p, z1) for p in ring])


def drop_slivers(mesh):
    """Leaves out the triangles two of whose corners fall on the same
    centimetre, which `glb_to_swift.py` would drop."""
    for mat, tris in mesh.parts.items():
        def key(p):
            return tuple(round(v * 100) for v in p)
        mesh.parts[mat] = [t for t in tris if len({key(p) for p in t}) == 3]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--old", required=True, help="the earlier version's assets/models folder (or a copy of its GLB)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    near, far, facts = build(os.path.expanduser(args.old))
    for name, mesh in ((NAME, near), (NAME + "-far", far)):
        missing = set(mesh.parts) - set(MATERIALS)
        if missing:
            raise SystemExit(f"{name}: materials {missing} not in {MATERIALS}")
        drop_slivers(mesh)
        kit.write_glb(os.path.join(args.out, name + ".glb"), mesh)
    lo, hi = near.bounds()  # (after drop_slivers)
    print(json.dumps({
        "size": [round(hi[k] - lo[k], 2) for k in range(3)], "bounds": [[round(v, 2) for v in lo], [round(v, 2) for v in hi]],
        "near": near.count(), "far": far.count(),
        "focus": [round(v, 2) for v in facts["focus"]],
        "stall bounds (east to west)": [round(a, 2) for a in facts["bounds"]],
        "stall tracks": [round(a, 2) for a in facts["tracks"]],
        "doorway radius at each stall's middle": [round(r, 2) for r in facts["door"]],
        "back wall radius": [round(r, 2) for r in facts["rout"]],
    }, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
