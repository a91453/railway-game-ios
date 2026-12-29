#!/usr/bin/env python3
"""Decision 2406: the Airport Express and the Tung Chung Line of Hong Kong's
pack do not run through each other where they share one pair of tracks.

    python3 -B -m unittest discover -s tools/hk-map -v
"""
import copy
import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hk_shared_corridor as corridor  # noqa: E402

PACK = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "MapPacks", "hongkong")


def meetings(a, b):
    """How far along `a` it meets `b`: crossing it, touching it or lying on it."""
    def side(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])

    found = []
    for i, (p, q) in enumerate(zip(a.points, a.points[1:])):
        for r, s in zip(b.points, b.points[1:]):
            if any(max(p[k], q[k]) < min(r[k], s[k]) or min(p[k], q[k]) > max(r[k], s[k]) for k in (0, 1)):
                continue
            ends = side(r, s, p), side(r, s, q)
            if side(p, q, r) * side(p, q, s) <= 0 and ends[0] * ends[1] <= 0:
                share = ends[0] / (ends[0] - ends[1]) if ends[0] != ends[1] else 0.0
                place = a.along[i] + share * math.dist(p, q)
                # A meeting at a corner is on both sides of it, and one meeting.
                if not found or place - found[-1] > 1:
                    found.append(place)
    return found


def at(path, along):
    return path.beside(along, 0.0)


class SyntheticCorridor(unittest.TestCase):
    """A line that comes onto another's track from its left, wanders either side of it, and leaves on its right."""

    def lines(self):
        def degrees(points):
            return [corridor.degrees((12_710_000.0 + x, 2_480_000.0 + y)) for x, y in points]
        host = [(x, 0.0) for x in range(0, 6001, 500)]
        line = [(0, 20), (400, 20), (700, 0)] + [(x, 0.6 if x % 400 else -0.6) for x in range(900, 4000, 200)] + [(4000, 0), (4400, -8), (6000, -8)]
        stations = [{"name": "青衣", "lon": degrees([(100, 20)])[0][0], "lat": degrees([(100, 20)])[0][1], "d": 0.1},
                    {"name": "機場", "lon": degrees([(6000, -8)])[0][0], "lat": degrees([(6000, -8)])[0][1], "d": 6.0}]
        return [{"id": "AEL", "shape": degrees(line), "stations": stations,
                 "structures": [{"kind": "bridge", "points": degrees([(1500, 0), (2500, 0)])}]},
                {"id": "TCL", "shape": degrees(host), "stations": [], "structures": []}]

    def test_the_line_is_held_to_the_right_and_the_host_stays(self):
        lines = self.lines()
        before = copy.deepcopy(lines)
        self.assertTrue(corridor.separate(lines))
        self.assertEqual(lines[1], before[1])
        line, host = (corridor.Path([corridor.flat(p) for p in x["shape"]]) for x in lines)
        self.assertEqual(len(meetings(line, host)), 1, "only where it comes onto the track")
        for along in range(1100, 5900, 50):
            self.assertGreater(host.nearest(at(line, along))[2], corridor.OFFSET - 0.2, along)
        bridge = [corridor.flat(p) for p in lines[0]["structures"][0]["points"]]
        self.assertLess(max(line.nearest(p)[0] for p in bridge), 0.3)
        self.assertEqual(lines[0]["stations"][0], before[0]["stations"][0])

    def test_a_line_already_held_is_left_alone(self):
        lines = self.lines()
        corridor.separate(lines)
        once = copy.deepcopy(lines)
        self.assertFalse(corridor.separate(lines))
        self.assertEqual(lines, once)

    def test_a_line_that_only_crosses_is_left_alone(self):
        lines = self.lines()
        lines[0]["shape"] = [corridor.degrees((12_710_000.0 + x, 2_480_000.0 + y)) for x, y in [(0, 20), (3000, 20), (3400, -20), (6000, -20)]]
        self.assertFalse(corridor.separate(lines))


class CommittedPack(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tracks = {f["properties"]["id"]: f for f in corridor.read(PACK, "track_lines.geojson")["features"]}
        cls.book = {line["id"]: line for line in corridor.read(PACK, "hkmtr.json")["lines"]}
        cls.express, cls.local = (corridor.Path([corridor.flat(p) for p in cls.tracks[i]["geometry"]["coordinates"]]) for i in ("AEL", "TCL"))

    def along(self, line, name):
        station = next(s for s in self.book[line]["stations"] if s["name"] == name)
        return self.express.nearest(corridor.flat((station["lon"], station["lat"])))[1]

    def test_past_tsing_yi_the_lines_meet_only_where_they_really_cross(self):
        yi = self.along("AEL", "青衣")
        found = [m for m in meetings(self.express, self.local) if m > yi]
        # On to the shared track past Tsing Yi, under the Tung Chung Line past
        # Siu Ho Wan (OpenStreetMap way 219993962, a tunnel), and over the Tung
        # Chung Line's tunnel at Tung Chung (way 264571634).
        self.assertEqual(len(found), 3, found)
        for expected, place in zip((11_718, 28_329, 30_665), found):
            self.assertLess(abs(place - expected), 60, found)
        bay, expo = self.along("TCL", "欣澳"), self.along("AEL", "博覽館")
        self.assertEqual(len([m for m in found if bay <= m <= expo]), 2)

    def test_they_stand_side_by_side_on_the_shared_track(self):
        for along in range(12_200, 27_900, 10):
            right = self.local.nearest(at(self.express, along))[2]
            self.assertTrue(3.8 <= right <= 9.5, f"{right} m at {along}")

    def test_the_two_files_draw_one_line(self):
        for line_id, feature in self.tracks.items():
            self.assertEqual([[x, y] for y, x in self.book[line_id]["shape"]], feature["geometry"]["coordinates"], line_id)
        total = self.express.along[-1] / 1000
        self.assertLess(abs(self.book["AEL"]["stations"][-1]["d"] - total), 0.05)

    def test_the_express_bridges_and_tunnels_are_on_it(self):
        structures = corridor.own_structures(corridor.read(PACK, "rail_structures.json")["structures"], self.express)
        self.assertGreater(len(structures), 35)
        for structure in structures:
            self.assertLess(max(self.express.nearest(corridor.flat(p))[0] for p in structure["points"]), 1.5, structure["way"])

    def test_no_sharp_corner(self):
        points = self.express.points
        for a, b, c in zip(points, points[1:], points[2:]):
            turn = math.atan2(c[1] - b[1], c[0] - b[0]) - math.atan2(b[1] - a[1], b[0] - a[0])
            self.assertLess(abs(math.degrees(math.remainder(turn, math.tau))), 10)

    def test_the_manifest_has_the_sizes(self):
        pack = corridor.read(PACK, "pack.json")
        for name, entry in pack["files"].items():
            self.assertEqual(entry["bytes"], os.path.getsize(os.path.join(PACK, name)), name)
        self.assertEqual(pack["bytes"], sum(f["bytes"] for f in pack["files"].values()))


if __name__ == "__main__":
    unittest.main()
