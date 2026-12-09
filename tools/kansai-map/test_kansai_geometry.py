#!/usr/bin/env python3
"""`kansai_geometry.py`: lengths, bearings and places along a line.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import math
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kansai_geometry as kg  # noqa: E402

DEGREE_M = math.radians(1) * kg.EARTH_RADIUS_M
BOX = {"north": 35.0, "south": 34.0, "west": 135.0, "east": 136.0}


class KansaiGeometryTests(unittest.TestCase):
    def test_a_degree_of_latitude_and_of_longitude(self):
        self.assertAlmostEqual(kg.metres((135.0, 34.0), (135.0, 35.0)), DEGREE_M, places=3)
        self.assertAlmostEqual(kg.metres((135.0, 0.0), (136.0, 0.0)), DEGREE_M, places=3)
        self.assertAlmostEqual(kg.metres((135.0, 60.0), (136.0, 60.0)), DEGREE_M / 2, delta=10)
        self.assertEqual(kg.metres((135.5, 34.7), (135.5, 34.7)), 0.0)

    def test_the_length_up_to_each_point(self):
        line = [(135.0, 34.0), (135.0, 34.5), (135.0, 35.0)]
        reach = kg.along(line)
        self.assertEqual(reach[0], 0.0)
        self.assertAlmostEqual(reach[1], DEGREE_M / 2, places=3)
        self.assertAlmostEqual(kg.length(line), DEGREE_M, places=3)
        self.assertEqual(kg.along([(135.0, 34.0)]), [0.0])

    def test_bearings_run_clockwise_from_north(self):
        here = (135.5, 34.7)
        self.assertAlmostEqual(kg.bearing(here, (135.5, 34.8)), 0.0, places=6)
        self.assertAlmostEqual(kg.bearing(here, (135.6, 34.7)), 90.0, delta=0.05)
        self.assertAlmostEqual(kg.bearing(here, (135.5, 34.6)), 180.0, places=6)
        self.assertAlmostEqual(kg.bearing(here, (135.4, 34.7)), 270.0, delta=0.05)
        self.assertTrue(0 <= kg.bearing(here, (135.4999, 34.8)) < 360)

    def test_two_bearings_are_at_most_half_a_turn_apart(self):
        self.assertEqual(kg.turn(10, 350), 20)
        self.assertEqual(kg.turn(350, 10), 20)
        self.assertEqual(kg.turn(0, 180), 180)
        self.assertEqual(kg.turn(95, 95), 0)
        self.assertEqual(kg.turn(725, 0), 5)

    def test_the_place_on_a_line_nearest_a_point(self):
        line = [(135.0, 34.0), (135.1, 34.0), (135.1, 34.1)]
        found = kg.project(line, (135.05, 34.001))
        self.assertEqual(found["segment"], 0)
        self.assertAlmostEqual(found["offset"], 0.001 * DEGREE_M, delta=0.5)
        self.assertAlmostEqual(found["along"], kg.metres(line[0], (135.05, 34.0)), delta=0.5)
        self.assertAlmostEqual(found["at"][0], 135.05, places=5)
        # Beyond the line's end: its last point.
        beyond = kg.project(line, (135.1, 34.2))
        self.assertEqual(beyond["segment"], 1)
        self.assertAlmostEqual(beyond["along"], kg.length(line), places=3)
        self.assertEqual(beyond["at"], (135.1, 34.1))
        # Two points at one place do not divide by nothing.
        self.assertAlmostEqual(kg.project([(135.0, 34.0), (135.0, 34.0)], (135.0, 34.001))["offset"], 0.001 * DEGREE_M, delta=0.5)
        with self.assertRaises(ValueError):
            kg.project([(135.0, 34.0)], (135.0, 34.0))

    def test_the_place_so_far_along_a_line(self):
        line = [(135.0, 34.0), (135.0, 34.5), (135.0, 35.0)]
        self.assertEqual(kg.point_at(line, -5), (135.0, 34.0))
        self.assertEqual(kg.point_at(line, 10 * DEGREE_M), (135.0, 35.0))
        middle = kg.point_at(line, DEGREE_M * 0.75)
        self.assertAlmostEqual(middle[1], 34.75, places=6)
        # A place and the length to it agree.
        self.assertAlmostEqual(kg.project(line, middle)["along"], DEGREE_M * 0.75, delta=0.01)

    def test_which_way_a_line_runs(self):
        line = [(135.0, 34.0), (135.0, 34.01), (135.01, 34.01)]
        self.assertAlmostEqual(kg.heading_at(line, 0.0), 0.0, places=3)
        self.assertAlmostEqual(kg.heading_at(line, kg.length(line)), 90.0, delta=0.05)
        # At the corner the chord cuts it.
        self.assertAlmostEqual(kg.heading_at(line, kg.along(line)[1], chord=400.0), 45.0, delta=6)

    def test_inside_a_box_with_a_margin(self):
        self.assertTrue(kg.inside(BOX, (135.5, 34.5)))
        self.assertTrue(kg.inside(BOX, (135.0, 34.0)))
        self.assertFalse(kg.inside(BOX, (134.999, 34.5)))
        self.assertFalse(kg.inside(BOX, (135.5, 35.001)))
        self.assertTrue(kg.inside(BOX, (135.04, 34.5), 0.04))
        self.assertFalse(kg.inside(BOX, (135.03, 34.5), 0.04))
        self.assertFalse(kg.inside(BOX, (135.5, 34.97), 0.04))

    def test_the_part_of_a_segment_inside_a_box(self):
        self.assertEqual(kg.clip_segment((135.2, 34.2), (135.8, 34.8), BOX), ((135.2, 34.2), (135.8, 34.8)))
        a, b = kg.clip_segment((134.5, 34.5), (135.5, 34.5), BOX)
        self.assertAlmostEqual(a[0], 135.0)
        self.assertEqual(b, (135.5, 34.5))
        a, b = kg.clip_segment((134.5, 34.5), (136.5, 34.5), BOX)
        self.assertAlmostEqual(a[0], 135.0)
        self.assertAlmostEqual(b[0], 136.0)
        self.assertIsNone(kg.clip_segment((134.0, 34.5), (134.5, 34.5), BOX))
        self.assertIsNone(kg.clip_segment((134.0, 33.0), (134.0, 36.0), BOX))
        # Along an edge is inside; a corner cut outside is not.
        self.assertIsNotNone(kg.clip_segment((135.0, 34.2), (135.0, 34.8), BOX))
        self.assertIsNone(kg.clip_segment((134.9, 34.05), (135.05, 33.9), BOX))

    def test_ten_millionths_of_a_degree(self):
        self.assertEqual(kg.e7(34.6978189), 346_978_189)
        self.assertEqual(kg.e7(135.152383), 1_351_523_830)
        self.assertEqual(kg.e7(-0.00000004), 0)
        self.assertAlmostEqual(kg.degrees(1_364_133_866), 136.4133866, places=9)
        self.assertEqual(kg.e7(kg.degrees(357_476_813)), 357_476_813)


if __name__ == "__main__":
    unittest.main()
