#!/usr/bin/env python3
"""Tests of the depot kit's two tools (decision 1820): the sheds' clear
boxes, and where they are stood. Each rule is also broken on purpose.

    python3 -B -m unittest discover -s tools/rail-depots
"""
import json
import math
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import depot_kit_check as check  # noqa: E402
import depot_kit_sites as sites  # noqa: E402

ORIGIN = (24.0, 120.7)


def berth(way, across, length=140.0, lean=0.0, level="surface"):
    """A track running north to its far end at the origin's latitude,
    `across` metres east there, leaning `lean` degrees."""
    plane = sites.Plane(ORIGIN)
    a = math.radians(lean)
    points = [(across - d * math.sin(a), -d * math.cos(a)) for d in (length, length / 2, 0.0)]
    return {"way": way, "points": [plane.geo(p) for p in points], "levels": [level] * 3}


def ring(half=200.0):
    plane = sites.Plane(ORIGIN)
    return [list(plane.geo(p)) for p in ((-half, -half), (half, -half), (half, half), (-half, half), (-half, -half))]


def data(land=None, tracks=()):
    return {"land": [{"way": 1, "name": None, "outline": land or ring()}], "tracks": list(tracks),
            "source": {"file": "x.pbf", "bytes": 1, "sha256": "0"}}


def tried(berths, land=None, tracks=(), **options):
    return sites.site(data(land, tracks), berths, **options)


class SitesTests(unittest.TestCase):
    def kinds(self, berths, **options):
        return [shed.kind for shed, _ in tried(berths, **options)[2]]

    def test_two_tracks_take_the_two_track_shed_over_where_the_trains_stand(self):
        plane, _, standing, _, _ = tried([berth(1, 0), berth(2, 5.2)])
        (shed, tracks), = standing
        self.assertEqual((shed.kind, [t["way"] for t in tracks]), ("twoTrack", [1, 2]))
        east, north = sites.Plane(ORIGIN).flat(plane.geo(shed.middle))
        self.assertAlmostEqual(east, 2.6, delta=0.02)
        self.assertAlmostEqual(north, -(48.6 / 2 + 1), delta=0.02)
        self.assertLess(sites.turn(shed.bearing, 0), 0.05)

    def test_four_tracks_take_one_four_track_shed(self):
        self.assertEqual(self.kinds([berth(i, i * 5.2) for i in range(4)]), ["fourTrack"])

    def test_tracks_off_their_slots_get_none(self):
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2 + 0.8)]), ["twoTrack"])
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2 + 0.9)]), [])

    def test_a_track_beside_the_wall_stops_it(self):
        # The wall 7.18 m from the middle at 2.6 m, and 1.84 m more.
        edge = 2.6 + 7.18 + 1.84
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2), berth(3, edge + 0.05)]), ["twoTrack"])
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2), berth(3, edge - 0.05)]), [])

    def test_tracks_leaning_from_each_other_slide_it_back_or_stop_it(self):
        # 6.25 m apart at the far end, 0.8 degrees nearer each other back.
        near = [berth(1, 0), berth(2, 6.25, lean=0.8)]
        plane, _, standing, _, _ = tried(near)
        (shed, _), = standing
        self.assertLess(sites.Plane(ORIGIN).flat(plane.geo(shed.middle))[1], -(48.6 / 2 + 1) - 10)
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2, lean=3)]), [])

    def test_the_land_and_the_tunnel(self):
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2)], land=ring(30)), [])
        self.assertEqual(self.kinds([berth(1, 0, level="tunnel"), berth(2, 5.2, level="tunnel")]), [])
        self.assertEqual(self.kinds([berth(1, 0, length=40), berth(2, 5.2, length=40)]), [])

    def test_a_real_track_the_game_does_not_lay_is_named_and_can_count(self):
        beside = {"way": 9, "kind": "yard", "level": "surface", "points": berth(9, 8.5)["points"]}
        berths = [berth(1, 0), berth(2, 5.2)]
        _, _, standing, _, near = tried(berths, tracks=[beside])
        self.assertEqual(len(standing), 1)
        self.assertEqual([way for way, _ in near[0]], [9])
        self.assertEqual(self.kinds([berth(1, 0), berth(2, 5.2)], tracks=[beside], every_track=True), [])

    def test_a_shed_moved_a_metre_or_turned_three_degrees_is_red(self):
        berths = [berth(1, 0), berth(2, 5.2)]
        plane, land, ((shed, tracks),), _, _ = tried(berths)
        outline = [plane.flat(p) for p in land["outline"]]
        self.assertEqual(sites.faults(shed, tracks, berths, outline, []), [])
        moved = sites.Shed(shed.kind, tuple(m + r for m, r in zip(shed.middle, shed.right)), shed.bearing)
        self.assertTrue(sites.faults(moved, tracks, berths, outline, []))
        turned = sites.Shed(shed.kind, shed.middle, shed.bearing + 3)
        self.assertTrue(sites.faults(turned, tracks, berths, outline, []))
        self.assertTrue(sites.faults(shed, tracks, berths, outline, [shed]))

    def test_the_sheds_are_the_meshes_the_game_carries(self):
        with open(check.MESH, encoding="utf-8") as file:
            meshes = check.read_swift(file.read())
        for kind, name in (("twoTrack", "depot-shed-2track"), ("fourTrack", "depot-shed-4track")):
            points = [p for t in meshes[name] for p in t]
            for axis, key in ((0, "length"), (1, "width")):
                size = max(p[axis] for p in points) - min(p[axis] for p in points)
                self.assertAlmostEqual(size, sites.SHEDS[kind][key], delta=0.02)
            shed = sites.Shed(kind, (0, 0), 0)
            self.assertEqual([round(slot, 3) for slot in shed.slots], list(check.SLOTS[name]))


def pushed(triangles, low, high, by):
    """The triangles with every corner in the box `low` to `high` moved."""
    held = lambda p: all(a - 1e-6 <= v <= b + 1e-6 for v, a, b in zip(p, low, high))
    moved = [tuple(tuple(v + d for v, d in zip(p, by)) if held(p) else p for p in t) for t in triangles]
    assert moved != triangles, "nothing there to push"
    return moved


def box(low, high):
    corners = [(x, y, z) for x in (low[0], high[0]) for y in (low[1], high[1]) for z in (low[2], high[2])]
    faces = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
    return [tuple(corners[i] for i in t) for a, b, c, d in faces for t in ((a, b, c), (a, c, d))]


class CheckTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(check.MESH, encoding="utf-8") as file:
            cls.sheds = check.read_swift(file.read())

    def test_both_sheds_are_clear_and_fit_a_metro(self):
        self.assertEqual({name: len(t) for name, t in self.sheds.items()}, {"depot-shed-2track": 872, "depot-shed-4track": 1276})
        for name, triangles in self.sheds.items():
            faults, clear, systems = check.check(name, triangles)
            self.assertEqual(faults, [], name)
            self.assertGreaterEqual(clear, 6.58 - 1e-6, name)
            self.assertEqual(systems, ["metro"], name)

    def test_a_pier_pushed_a_tenth_of_a_metre_in_is_red(self):
        # The door's middle pier, 0.35 m either side: its right face.
        two = pushed(self.sheds["depot-shed-2track"], (23.7, 0.34, 0), (24.01, 0.36, 6.61), (0, 0.1, 0))
        faults, _, _ = check.check("depot-shed-2track", two)
        self.assertEqual(len(faults), 1)
        self.assertIn("track +2.6", faults[0])

    def test_a_crane_lowered_to_six_point_one_is_red(self):
        # The crane's hoist, its underside 7.2 m up.
        for name, moved in (("depot-shed-4track", (0, 0, -1.1)),):
            four = pushed(self.sheds[name], (-11, -13, 7.15), (13, 13, 8.11), moved)
            faults, clear, systems = check.check(name, four)
            self.assertTrue(faults)
            self.assertAlmostEqual(clear, 6.1, delta=0.02)
            self.assertEqual(systems, [])

    def test_a_beam_whose_corners_are_all_outside_the_box_is_found(self):
        beam = box((-1, -50, 5), (1, 50, 5.5))
        self.assertTrue(any(check.meets(t, (-10, -2.2, 0), (10, 2.2, 6.2)) for t in beam))
        self.assertAlmostEqual(check.lowest_over(beam, 0), 5)
        self.assertFalse(any(check.meets(t, (-10, -2.2, 0), (10, 2.2, 6.2)) for t in box((-10, -3, -1), (10, 3, 0))))

    def test_a_glb_is_read_in_the_games_axes(self):
        # One triangle, glTF's (x, y up, z right).
        points = struct.pack("<9f", 0, 1, 2, 3, 1, 2, 0, 1, 5)
        blob = points + struct.pack("<3H", 0, 1, 2) + b"\0\0"
        gltf = {"nodes": [{"mesh": 0, "name": "GL|wall|steel"}], "materials": [{"name": "steel"}],
                "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1, "material": 0}]}],
                "accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"},
                              {"bufferView": 1, "componentType": 5123, "count": 3, "type": "SCALAR"}],
                "bufferViews": [{"buffer": 0, "byteLength": 36}, {"buffer": 0, "byteOffset": 36, "byteLength": 6}]}
        text = json.dumps(gltf).encode()
        text += b" " * (-len(text) % 4)
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "one.glb")
            with open(path, "wb") as file:
                file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob)) + struct.pack("<I4s", len(text), b"JSON") + text
                           + struct.pack("<I4s", len(blob), b"BIN\0") + blob)
            triangle, = check.read_glb(path)
        self.assertEqual([tuple(map(float, p)) for p in triangle], [(0, -2, 1), (3, -2, 1), (0, -5, 1)])


if __name__ == "__main__":
    unittest.main()
