import base64
import contextlib
import hashlib
import io
import math
import pathlib
import struct
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import overpass_codec as codec  # noqa: E402
from overpass_codec import METRES_PER_DEGREE, REGION_BOUNDS, Point, Region, Sample  # noqa: E402

SWIFT = pathlib.Path(__file__).resolve().parents[2] / "Sources/GamePresentation/Map3DRoadOverpassControlPoints.swift"
TAIWAN = REGION_BOUNDS["taiwan"]
WEST, EAST = REGION_BOUNDS["kyushu-west"], REGION_BOUNDS["kyushu-east-yamaguchi"]

# The places of the shipped maps' track_stations.geojson.
STATIONS = [
    ("臺北", 25.048042, 121.517027, "taiwan"),
    ("臺中", 24.137047, 120.686877, "taiwan"),
    ("高雄", 22.639435, 120.302551, "taiwan"),
    ("花蓮", 23.992667, 121.600862, "taiwan"),
    ("臺東", 22.793468, 121.122361, "taiwan"),
    ("大阪", 34.702401, 135.495443, "kansai"),
    ("京都", 34.98462, 135.758451, "kansai"),
    ("神戶三宮", 34.693601, 135.195574, "kansai"),
    ("近鐵奈良", 34.684123, 135.828409, "kansai"),
    ("和歌山", 34.232859, 135.191329, "kansai"),
    ("博多", 33.590077, 130.420612, "kyushu-west"),
    ("熊本", 32.789872, 130.688538, "kyushu-west"),
    ("鹿兒島中央", 31.583821, 130.541008, "kyushu-west"),
    ("長崎", 32.752274, 129.869078, "kyushu-west"),
    ("大分", 33.232174, 131.606798, "kyushu-east-yamaguchi"),
    ("宮崎", 31.916127, 131.431957, "kyushu-east-yamaguchi"),
    ("新山口", 34.093219, 131.397106, "kyushu-east-yamaguchi"),
    ("香港", 22.285016, 114.158366, "hongkong"),
    ("羅瓦涅米", 66.498014, 25.705335, "rovaniemi"),
]


def bits(points):
    return [(struct.pack(">d", p.lat).hex(), struct.pack(">d", p.lon).hex(), struct.pack(">f", p.rise).hex()) for p in points]


def line(bridge, lat, lon, rise, east_m, **kind):
    """Samples of one bridge at `east_m` metres east of a place."""
    width = METRES_PER_DEGREE * math.cos(math.radians(lat))
    return [Sample(bridge, lat, lon + metres / width, rise, **kind) for metres in east_m]


class TaiwanTableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SWIFT.read_text(encoding="utf-8")
        cls.lines = codec.read_swift_table(cls.source, "taiwan")
        cls.raw = base64.b64decode("".join(cls.lines), validate=True)

    def test_it_comes_out_the_same_to_the_byte(self):
        self.assertEqual(codec.verify_taiwan(self.source), {"bytes": 40_833, "cells": 915, "points": 12_391, "base64": 54_444})
        points = codec.decode_bytes(self.raw, TAIWAN)
        self.assertEqual(codec.encode_cells(points, TAIWAN), self.raw)
        self.assertEqual(codec.encode_cells(reversed(points), TAIWAN), self.raw, "whatever order they come in")

    def test_its_points_are_swifts_to_the_bit(self):
        # What Map3DRoadOverpassControlPointsTest.kt has from the Swift file.
        text = "".join(f"{struct.unpack('>q', struct.pack('>d', p.lat))[0]} {struct.unpack('>q', struct.pack('>d', p.lon))[0]} "
                       f"{struct.unpack('>i', struct.pack('>f', p.rise))[0]}\n" for p in codec.decode_bytes(self.raw, TAIWAN))
        self.assertEqual(hashlib.sha256(text.encode()).hexdigest(), "d0dc19889b0ea43535fea947397c37046f0709345c544a79e0877472c90ca45d")

    def test_a_changed_table_fails(self):
        changed = self.source.replace(self.lines[3], self.lines[3][:-1] + ("A" if self.lines[3][-1] != "A" else "B"))
        for source in (changed, self.source.replace(self.lines[3], ""), "nothing here"):
            with self.assertRaises(ValueError):
                codec.verify_taiwan(source)

    def test_the_command(self):
        def run(path):
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                return codec.main(["--verify-taiwan", str(path)]), out.getvalue(), err.getvalue()
        code, out, _ = run(SWIFT)
        self.assertEqual(code, 0)
        self.assertIn("40,833 bytes, 915 squares, 12,391 points", out)
        with tempfile.TemporaryDirectory() as folder:
            broken = pathlib.Path(folder) / "Broken.swift"
            broken.write_text(self.source.replace(self.lines[0], ""), encoding="utf-8")
            code, _, err = run(broken)
            self.assertEqual(code, 1)
            self.assertIn("FAILED", err)
            self.assertEqual(run(pathlib.Path(folder) / "none.swift")[0], 1)


class RegionTests(unittest.TestCase):
    def test_the_six_are_as_specified_and_apart(self):
        self.assertEqual([tuple(region) for region in REGION_BOUNDS.values()], [
            ("taiwan", 2180, 11990, 360, 220), ("kansai", 3330, 13410, 250, 240),
            ("kyushu-west", 3090, 12940, 360, 170), ("kyushu-east-yamaguchi", 3090, 13110, 360, 140),
            ("hongkong", 2210, 11380, 60, 70), ("rovaniemi", 6630, 2540, 40, 80)])
        self.assertEqual(codec.overlapping_regions(), [])
        for region in REGION_BOUNDS.values():
            self.assertLessEqual(region.rows, codec.LAST_ROW + 1)
            self.assertLessEqual(region.columns, codec.LAST_COLUMN + 1)
        wider = WEST._replace(columns=171)
        self.assertEqual(codec.overlapping_regions([wider, EAST]), [("kyushu-west", "kyushu-east-yamaguchi")])

    def test_19_stations_lie_whole_in_one_region(self):
        self.assertEqual(len(STATIONS), 19)
        for name, lat, lon, region in STATIONS:
            with self.subTest(name):
                self.assertEqual(codec.regions_near(lat, lon, 8_000), [region])
                self.assertEqual(codec.region_holding(lat, lon, 8_000), region)

    def test_stations_by_the_border_take_both_tables(self):
        # 131.10 E runs through their 8 km: each side's table has its part.
        for name, lat, lon in (("阿蘇", 32.937, 131.080), ("宮地", 32.937, 131.117), ("宇島", 33.621, 131.127), ("厚狹", 34.053, 131.160)):
            with self.subTest(name):
                self.assertEqual(codec.regions_near(lat, lon, 8_000), ["kyushu-west", "kyushu-east-yamaguchi"])
                self.assertIsNone(codec.region_holding(lat, lon, 8_000))

    def test_the_border_belongs_to_the_east(self):
        self.assertEqual(codec.regions_near(33.6, 131.09998), ["kyushu-west"])
        self.assertEqual(codec.regions_near(33.6, 131.1), ["kyushu-east-yamaguchi"])
        # Nearest step is the border itself.
        self.assertEqual(codec.regions_near(33.6, 131.099995), ["kyushu-east-yamaguchi"])


class BytesTests(unittest.TestCase):
    # The same tables and bits are in the Swift and Kotlin tests.
    WESTERN = [Point(33.62184, 131.09998, 14), Point(33.62502, 131.0911, 9), Point(33.61777, 131.08346, 21)]
    EASTERN = [Point(33.62184, 131.1, 15), Point(33.62836, 131.10534, 10), Point(33.63312, 131.11222, 27)]

    def test_the_tables_swift_and_kotlin_read(self):
        west = codec.encode_cells(self.WESTERN, WEST)
        self.assertEqual(codec.format_swift_base64(west), "DwGoAbVVYRABqQJuPhfpxj4=")
        self.assertEqual(bits(codec.decode_bytes(west, WEST)), [
            ("4040cf136a400fbb", "406062abb44e50c6", "41a80000"),
            ("4040cf9873ffac1d", "406063330941c821", "41600000"),
            ("4040d000a7c5ac47", "406062ea4a8c154d", "41100000")])
        east = codec.encode_cells(self.EASTERN, EAST, allow_edge_squares=True)
        self.assertEqual(codec.format_swift_base64(east), "EAEAAg8AF2qhaBEBAQH7DSc=")
        self.assertEqual(bits(codec.decode_bytes(east, EAST)), [
            ("4040cf9873ffac1d", "4060633333333333", "41700000"),
            ("4040d06e19b90eaa", "4060635ef1fddebe", "41200000"),
            ("4040d10a137f38c5", "406063974e65bea1", "41d80000")])
        edges = Region("edges", 3000, 13000, 401, 256)
        points = [Point(30.005 + row / 100, 130.005 + column / 100, 9) for row in (0, 200, 400) for column in (0, 100, 255)]
        raw = codec.encode_cells(points[:4] + points[5:], edges, allow_edge_squares=True)
        self.assertEqual(codec.format_swift_base64(raw), "AAAAAUmfPgAAZAFJnz4AAP8BSZ8+yAAAAUmfPsgA/wFJnz6QAQABSZ8+kAFkAUmfPpAB/wFJnz4=")

    def test_every_region_reads_back_what_it_wrote(self):
        for region in REGION_BOUNDS.values():
            with self.subTest(region.name):
                points = [Point((region.lat + row + 0.25) / 100, (region.lon + column + 0.75) / 100, float(5 + (row + column) % 23))
                          for row in range(1, region.rows, 7) for column in range(1, region.columns, 11)]
                raw = codec.encode_cells(points, region)
                again = codec.decode_bytes(raw, region)
                self.assertEqual(len(again), len(points))
                for a, b in zip(points, again):
                    self.assertAlmostEqual(a.lat, b.lat, delta=1.0001e-5)
                    self.assertAlmostEqual(a.lon, b.lon, delta=1.0001e-5)
                    self.assertEqual(a.rise, b.rise)
                self.assertEqual(codec.encode_cells(again, region), raw)

    def test_quantise_takes_the_nearest_step_and_metre(self):
        self.assertEqual(codec.quantise(25.0, 121.5, 12.4, TAIWAN), (320, 160, 12))
        self.assertEqual(codec.quantise(25.0, 121.5, 12.5, TAIWAN), (320, 160, 13))
        self.assertEqual(codec.quantise(25.000024, 121.500036, 9, TAIWAN), (320, 160, 9 | 2 << 5 | 1 << 14))
        self.assertEqual(codec.quantise(25.009996, 121.5, 9, TAIWAN), (321, 160, 9), "rounded into the next square")
        for lat, lon, rise in ((21.79, 121, 9), (25.4, 121, 9), (25, 119.89, 9), (25, 122.1, 9), (25, 121.5, 32), (25, 121.5, -1),
                               (math.nan, 121.5, 9), (25, math.inf, 9), (25, 121.5, math.nan)):
            with self.subTest((lat, lon, rise)), self.assertRaises(ValueError):
                codec.quantise(lat, lon, rise, TAIWAN)

    def test_edge_squares_are_refused(self):
        wide = Region("wide", 3000, 13000, 401, 256)
        for row, column in ((0, 9), (400, 9), (9, 0), (9, 255)):
            place = [Point((3000 + row + 0.5) / 100, (13000 + column + 0.5) / 100, 9)]
            with self.subTest((row, column)), self.assertRaisesRegex(ValueError, "edge squares"):
                codec.encode_cells(place, wide)
        for row, column in ((1, 1), (399, 254)):
            place = [Point((3000 + row + 0.5) / 100, (13000 + column + 0.5) / 100, 9)]
            self.assertEqual(len(codec.encode_cells(place, wide)), 7)
        with self.assertRaisesRegex(ValueError, "edge squares"):
            codec.encode_cells(self.EASTERN, EAST)

    def test_more_points_than_a_square_counts_are_refused(self):
        points = [Point(25.001 + index * 2e-5, 121.505, 9) for index in range(256)]
        self.assertEqual(codec.encode_cells(points[:255], TAIWAN)[3], 255)
        with self.assertRaisesRegex(ValueError, "256 points"):
            codec.encode_cells(points, TAIWAN)

    def test_a_broken_table_is_refused(self):
        whole = bytes((1, 0, 2, 1, 9, 0, 0))
        self.assertEqual(len(codec.decode_bytes(whole, TAIWAN)), 1)
        for name, raw in (("head", whole + b"\2\0"), ("points", whole + bytes((2, 0, 2, 3, 9, 0, 0))), ("twice", whole * 2),
                          ("outside", bytes((104, 1, 2, 1, 9, 0, 0))), ("beyond", bytes((1, 0, 2, 1, 255, 255, 255)))):
            with self.subTest(name), self.assertRaises(ValueError):
                codec.decode_bytes(raw, TAIWAN)

    def test_lines_are_128_wide(self):
        raw = bytes(range(256))
        lines = codec.format_swift_base64(raw).split("\n")
        self.assertEqual([len(text) for text in lines], [128, 128, 88])
        self.assertEqual(base64.b64decode("".join(lines)), raw)
        self.assertEqual(len(codec.format_swift_base64(raw, 120).split("\n")[0]), 120)
        self.assertEqual(codec.format_swift_base64(b""), "")
        with self.assertRaises(ValueError):
            codec.format_swift_base64(raw, 0)


class FilterTests(unittest.TestCase):
    LAT, LON = 25.0452, 121.5152
    STATION = [(25.0452, 121.5152)]
    ALONG = range(0, 401, 50)

    def filtered(self, samples, stations=None, region=TAIWAN):
        return codec.filter_overpass_points(samples, self.STATION if stations is None else stations, region)

    def test_a_plain_viaduct_stays(self):
        found = self.filtered(line("a", self.LAT, self.LON, 9, self.ALONG))
        self.assertEqual((len(found.points), found.dropped, found.capped), (9, {}, {}))
        self.assertEqual(len(codec.decode_bytes(codec.encode_cells(found.points, TAIWAN), TAIWAN)), 9)

    def test_ramps_and_footbridges_go(self):
        for kind in ("is_ramp", "is_footbridge"):
            found = self.filtered(line("a", self.LAT, self.LON, 9, self.ALONG, **{kind: True}))
            self.assertEqual((found.points, found.dropped), ([], {"ramp or footbridge": 9}))

    def test_heights_from_5_to_27_metres(self):
        for rise, kept in ((4.9, 0), (5, 9), (27, 9), (27.1, 0), (math.nan, 0)):
            with self.subTest(rise):
                self.assertEqual(len(self.filtered(line("a", self.LAT, self.LON, rise, self.ALONG)).points), kept)

    def test_eight_kilometres_from_a_station(self):
        east = METRES_PER_DEGREE * math.cos(math.radians(self.LAT))
        near = [(self.LAT, self.LON - 7_500 / east)]
        self.assertEqual(len(self.filtered(line("a", self.LAT, self.LON, 9, self.ALONG), near).points), 9)
        split = [(self.LAT, self.LON - 7_825 / east)]
        found = self.filtered(line("a", self.LAT, self.LON, 9, self.ALONG), split)
        self.assertEqual((len(found.points), found.dropped), (4, {"far from stations": 5}))
        north = [(self.LAT + 8_100 / METRES_PER_DEGREE, self.LON)]
        self.assertEqual(self.filtered(line("a", self.LAT, self.LON, 9, self.ALONG), north).points, [])
        self.assertEqual(self.filtered(line("a", self.LAT, self.LON, 9, self.ALONG), []).points, [])

    def test_a_bridge_needs_3_points_and_150_metres(self):
        for name, along, kept in (("one", [0], 0), ("two", [0, 90], 0), ("short", [0, 50, 100, 149], 0), ("enough", [0, 75, 151], 3),
                                  ("one place", [0, 90, 0], 0), ("a gap", [0, 50, 100, 250, 300, 350], 0),
                                  ("a stray", [0, 50, 100, 151, 400], 4)):
            with self.subTest(name):
                found = self.filtered(line("a", self.LAT, self.LON, 9, along))
                self.assertEqual(len(found.points), kept)
                self.assertEqual(found.dropped["isolated"], len(along) - kept)
        # Two bridges do not make up one.
        halves = line("a", self.LAT, self.LON, 9, [0, 50, 100]) + line("b", self.LAT, self.LON, 9, [150, 200, 250])
        self.assertEqual(self.filtered(halves).points, [])

    def test_the_highest_of_a_44_metre_square_stays(self):
        low = line("low", self.LAT, self.LON, 9, self.ALONG)
        high = line("high", self.LAT, self.LON, 15, self.ALONG)
        for samples in (low + high, high + low):
            found = self.filtered(samples)
            self.assertEqual([point.rise for point in found.points], [15] * 9)
            self.assertEqual(found.dropped, {"same 44 m square": 9})

    def test_the_squares_are_metres_at_every_latitude(self):
        for name, lat, lon in (("臺北", 25.048, 121.517), ("羅瓦涅米", 66.5, 25.7)):
            with self.subTest(name):
                wide = METRES_PER_DEGREE * math.cos(math.radians(lat))
                row, _ = codec.grid_square(lat, lon)
                columns = {codec.grid_square(lat, lon + metres / wide) for metres in range(4_400)}
                self.assertEqual({square[0] for square in columns}, {row})
                self.assertIn(len(columns), (100, 101))
                rows = {codec.grid_square(lat + metres / METRES_PER_DEGREE, lon)[0] for metres in range(4_400)}
                self.assertIn(len(rows), (100, 101))

    def test_rovaniemi_is_not_thinned_by_its_latitude(self):
        # 50 m apart: more than a square, though 0.0011 degree of longitude.
        found = self.filtered(line("a", 66.5, 25.7, 9, self.ALONG), [(66.498014, 25.705335)], REGION_BOUNDS["rovaniemi"])
        self.assertEqual(len(found.points), 9)
        close = self.filtered(line("a", 66.5, 25.7, 9, range(0, 401, 10)), [(66.498014, 25.705335)], REGION_BOUNDS["rovaniemi"])
        self.assertIn(len(close.points), (10, 11))

    def test_a_full_square_keeps_its_255_highest_and_says_so(self):
        # 20 roads of 19 points, 45 m or more apart, in one square of 0.01 degree.
        samples = []
        for road in range(20):
            samples += line(road, 25.0402 + road * 48 / METRES_PER_DEGREE, 121.5102, 6 + road, range(0, 19 * 48, 48))
        found = self.filtered(samples)
        self.assertEqual(found.capped, {(324, 161): 380 - 255})
        self.assertEqual(found.dropped, {"full 0.01 degree square": 125})
        rises = sorted((point.rise for point in found.points), reverse=True)
        self.assertEqual(rises, sorted((sample.rise_m for sample in samples), reverse=True)[:255])
        self.assertEqual(codec.encode_cells(found.points, TAIWAN)[3], 255)

    def test_a_point_in_an_edge_square_is_an_error(self):
        samples = line("a", 33.6212, 131.1012, 9, self.ALONG)
        with self.assertRaisesRegex(ValueError, "edge squares"):
            self.filtered(samples, [(33.621, 131.127)], EAST)

    def test_a_bridge_over_a_border_leaves_its_far_side_out(self):
        # Only the part west of 131.10 E lies in the west's table.
        samples = line("a", 33.6212, 131.0985, 9, self.ALONG)
        found = self.filtered(samples, [(33.621, 131.127)], WEST)
        self.assertEqual((len(found.points), found.dropped), (3, {"outside the region": 6}))

    def test_the_order_of_bridges_does_not_matter(self):
        a, b = line("a", self.LAT, self.LON, 9, self.ALONG), line("b", self.LAT, self.LON, 9, range(20, 421, 50))
        self.assertEqual(self.filtered(a + b).points, self.filtered(b + a).points)


if __name__ == "__main__":
    unittest.main()
