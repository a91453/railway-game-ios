import gzip
import pathlib
import struct
import sys
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import extract  # noqa: E402
import overpass_codec as codec  # noqa: E402
from extract import Bridge  # noqa: E402


def varint(value):
    out = bytearray()
    while value > 127:
        out.append(value & 127 | 128)
        value >>= 7
    return bytes(out + bytes((value,)))


def field(number, value):
    if isinstance(value, int):
        return varint(number << 3) + varint(value)
    return varint(number << 3 | 2) + varint(len(value)) + value


def tile(*features):
    """A tile of `transportation` lines: each (tags, points)."""
    keys, values, body = [], [], b""
    for tags, points in features:
        numbers = []
        for key, value in tags.items():
            if key not in keys:
                keys.append(key)
            blob = field(1, value.encode()) if isinstance(value, str) else field(5, value)
            if blob not in values:
                values.append(blob)
            numbers += (keys.index(key), values.index(blob))
        steps, last = [], (0, 0)
        for index, point in enumerate(points):
            if index < 2:
                steps.append(1 | 1 << 3 if index == 0 else 2 | len(points) - 1 << 3)
            steps += [(d << 1) ^ (d >> 63) for d in (point[0] - last[0], point[1] - last[1])]
            last = point
        body += field(2, field(2, b"".join(map(varint, numbers))) + field(3, 2) + field(4, b"".join(map(varint, steps))))
    return field(3, field(1, b"transportation") + body + b"".join(field(3, key.encode()) for key in keys)
                 + b"".join(field(4, value) for value in values) + field(5, 4096))


BRIDGE = {"class": "motorway", "brunnel": "bridge"}


def line(east_m, north_m=0.0, lat=34.7, lon=135.5, level=1, road_class="motorway", is_ramp=False):
    """A bridge through places `east_m` metres east of one."""
    width = codec.METRES_PER_DEGREE * extract.math.cos(extract.math.radians(lat))
    return Bridge(road_class, level, is_ramp, [(lat + north_m / codec.METRES_PER_DEGREE, lon + metres / width) for metres in east_m])


class TileTests(unittest.TestCase):
    def test_only_road_bridges_are_read(self):
        road = [(100, 100), (300, 100)]
        found = extract.tile_bridges(tile(
            (BRIDGE, road), ({**BRIDGE, "layer": 3, "ramp": 1}, road), ({**BRIDGE, "layer": 9}, road),
            ({"class": "motorway"}, road), ({"class": "motorway", "brunnel": "tunnel"}, road),
            ({"class": "rail", "brunnel": "bridge"}, road), ({"class": "path", "brunnel": "bridge"}, road)), 0, 0)
        self.assertEqual([(b.road_class, b.level, b.is_ramp) for b in found],
                         [("motorway", 1, False), ("motorway", 3, True), ("motorway", 5, False)])

    def test_a_line_is_cut_at_its_tiles_edge(self):
        # Osaka's tile and the one east of it, each with 64 units past its edge.
        column, row = 14358, 6507
        west, = extract.tile_bridges(tile((BRIDGE, [(4000, 10), (4160, 10)])), column, row)
        east, = extract.tile_bridges(tile((BRIDGE, [(-64, 10), (200, 10)])), column + 1, row)
        self.assertEqual(west.points[-1], east.points[0])
        self.assertAlmostEqual(west.points[0][1], ((column + 4000 / 4096) / (1 << 14)) * 360 - 180, places=9)
        self.assertEqual(len(extract.chains([east, west])), 1)
        # Out and in again: two pieces.
        self.assertEqual(len(extract.tile_bridges(tile((BRIDGE, [(4000, 10), (4200, 10), (4200, 50), (4000, 50)])), column, row)), 2)
        self.assertEqual(extract.tile_bridges(tile((BRIDGE, [(-60, 10), (-10, 10)])), column, row), [])

    def test_tile_ids_are_the_archives(self):
        # The PMTiles specification's own examples, and the ends of a zoom.
        self.assertEqual([extract.tile_xy(number, zoom) for number, zoom in ((0, 0), (1, 1), (2, 1), (3, 1), (4, 1))],
                         [(0, 0), (0, 0), (0, 1), (1, 1), (1, 0)])
        self.assertEqual(extract.tile_xy(19078479, 12), (3423, 1763))
        self.assertIsNone(extract.tile_xy(19078479))
        first = ((1 << 28) - 1) // 3
        self.assertEqual((extract.tile_xy(first), extract.tile_xy(first - 1), extract.tile_xy(first + (1 << 28))), ((0, 0), None, None))

    def test_an_archive_gives_its_tiles(self):
        first = ((1 << 28) - 1) // 3
        blob = gzip.compress(b"one")
        # One entry over two tiles, in a leaf.
        leaf = gzip.compress(b"".join(map(varint, (1, first, 2, len(blob), 1))))
        root = gzip.compress(b"".join(map(varint, (1, first, 0, len(leaf), 1))))
        head = b"PMTiles\x03" + struct.pack("<7Q", 127, len(root), 0, 0, 127 + len(root), len(leaf), 127 + len(root) + len(leaf))
        archive = head.ljust(127, b"\0") + root + leaf + blob
        self.assertEqual(list(extract.zoom_tiles(archive)), [((0, 0), b"one"), ((1, 0), b"one")])
        with self.assertRaises(ValueError):
            list(extract.zoom_tiles(b"PMTiles\x02" + bytes(200)))


class ChainTests(unittest.TestCase):
    def test_pieces_end_to_end_are_one_viaduct(self):
        pieces = [line([0, 60]), line([140, 60.5], level=2), line([140, 200], road_class="trunk")]
        for order in (pieces, pieces[::-1], [pieces[1], pieces[2], pieces[0]]):
            chain, = extract.chains(order)
            self.assertEqual(sorted(b.level for b in chain), [1, 1, 2])
            self.assertEqual(chain[1].level, 2)
            for a, b in zip(chain, chain[1:]):
                self.assertLess(extract.math.hypot(*extract._metres(a.points[-1], b.points[0])), extract.JOIN_M)
        self.assertEqual(len(extract.chains([line([0, 60]), line([63, 120])])), 2, "3 m apart")
        self.assertEqual(len(extract.chains([line([0, 60]), line([60, 0], north_m=30)])), 2, "side by side")

    def test_a_fork_goes_straight_on(self):
        ahead, turning = line([100, 200]), line([100, 130])
        turning = turning._replace(points=[turning.points[0], (turning.points[0][0] + 40 / codec.METRES_PER_DEGREE, turning.points[1][1])])
        found = extract.chains([turning, line([0, 100]), ahead])
        self.assertEqual(sorted(len(chain) for chain in found), [1, 2])
        self.assertIn(ahead.points, [b.points for chain in found if len(chain) == 2 for b in chain])

    def test_a_ring_is_walked_once(self):
        ring = [line([0, 100]), line([100, 0], north_m=0)]
        self.assertEqual(sum(len(chain) for chain in extract.chains(ring)), 2)

    def test_a_viaduct_cut_short_everywhere_still_counts_whole(self):
        # Eight pieces of 25 m: none 150 m by itself.
        station = [(34.7, 135.5)]
        pieces = [line([at, at + 25]) for at in range(0, 200, 25)]
        kept = codec.filter_overpass_points(extract.samples_of(pieces), station, codec.REGION_BOUNDS["kansai"])
        self.assertGreaterEqual(len(kept.points), 4)
        kept = codec.filter_overpass_points(extract.samples_of(pieces[:5]), station, codec.REGION_BOUNDS["kansai"])
        self.assertEqual((kept.points, kept.dropped["isolated"]), ([], 7), "125 m")

    def test_a_link_is_not_part_of_its_main_road(self):
        samples = extract.samples_of([line([0, 100]), line([100, 200], is_ramp=True)])
        self.assertEqual({s.is_ramp for s in samples}, {False, True})
        self.assertEqual(len({s.bridge for s in samples}), 2)

    def test_samples_are_20_metres_apart_at_any_latitude(self):
        for lat in (22.3, 66.5):
            samples = extract.samples_of([line([0, 33, 101, 205], lat=lat)])
            self.assertEqual(len(samples), 11)
            for a, b in zip(samples, samples[1:]):
                self.assertAlmostEqual(codec.distance_m(a, b), 20, delta=0.02)


class TableTests(unittest.TestCase):
    def test_the_apps_tables_are_whole_and_alike(self):
        self.assertEqual(len(extract.self_test()), 2 + 5)

    def test_every_height_is_a_levels_storey(self):
        storeys = {extract.storey(level) for level in range(1, 6)}
        self.assertTrue(all(codec.MIN_RISE_M <= height <= codec.MAX_RISE_M for height in storeys))
        for output in extract.OUTPUTS:
            source = (extract.SWIFT_FOLDER / f"Map3DRoadOverpassControlPoints+{output.file}.swift").read_text(encoding="utf-8")
            for table in output.tables:
                raw = extract.base64.b64decode("".join(codec.read_swift_table(source, table.name)))
                self.assertLessEqual({p.rise for p in codec.decode_bytes(raw, codec.REGION_BOUNDS[table.region])}, storeys)


if __name__ == "__main__":
    unittest.main()
