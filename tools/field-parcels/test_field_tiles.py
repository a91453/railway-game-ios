"""Tests of `build_field_tiles.py` (decision 1496), standard library only:

    python3 -I -m unittest discover -s tools/field-parcels -p 'test_*.py' -v
"""
import gzip
import hashlib
import math
import os
import unittest

import build_field_tiles as fields

HERE = os.path.dirname(os.path.abspath(__file__))
SWIFT_TESTS = os.path.join(HERE, '..', '..', 'Tests', 'GamePresentationTests', 'Map3DFieldParcelsCodecTests.swift')
KEY = fields.GOLDEN_KEY
BEGIN = '// BEGIN fields/1 golden'
END = '// END fields/1 golden'


def varint_bytes(value):
    out = bytearray()
    fields.varint(value, out)
    return bytes(out)


def read_varint(data):
    value = shift = 0
    for at, byte in enumerate(data):
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, at + 1
        shift += 7
    raise ValueError('truncated')


def unzigzag(value):
    return (value >> 1) ^ -(value & 1)


def source(parcel_id, ring_metres, score=80, key=KEY):
    return (parcel_id, score, fields.CROP_FIELD, [fields.lonlat_of(key, x, y) for x, y in ring_metres])


def rectangle(x, y, width, height):
    return [(x, y), (x + width, y), (x + width, y + height), (x, y + height)]


def encoded(*parcels, tolerance=fields.TOLERANCE):
    raw, stats = fields.encode_tile(KEY, list(parcels), tolerance)
    return fields.decode_tile(raw), stats


class VarintTests(unittest.TestCase):
    def test_varint_round_trips_at_every_byte_boundary(self):
        for value in [0, 1, 0x7F, 0x80, 0x3FFF, 0x4000, 0xFFF, 4096, 12_288, 2 ** 32 - 1, 2 ** 62]:
            data = varint_bytes(value)
            self.assertEqual(read_varint(data), (value, len(data)))
            self.assertEqual(len(data), max(1, math.ceil(value.bit_length() / 7)))
        self.assertEqual(varint_bytes(300), bytes([0xAC, 0x02]))
        self.assertEqual(varint_bytes(12_288), bytes([0x80, 0x60]))

    def test_zigzag_round_trips_negatives_and_wide_steps(self):
        self.assertEqual([fields.zigzag(v) for v in (0, -1, 1, -2, 2)], [0, 1, 2, 3, 4])
        for value in [-8192, -6144, -4097, -2049, -2048, -1, 0, 1, 2047, 4096, 6144, 8192, -(2 ** 40), 2 ** 40]:
            self.assertGreaterEqual(fields.zigzag(value), 0)
            self.assertEqual(unzigzag(fields.zigzag(value)), value)
        # The widest step a tile can hold: one edge of the range to the other.
        span = fields.MAX_COORD - fields.MIN_COORD
        self.assertEqual(unzigzag(read_varint(varint_bytes(fields.zigzag(-span)))[0]), -span)


class SimplifyTests(unittest.TestCase):
    def test_douglas_peucker_drops_a_wobble_under_the_tolerance(self):
        # A point half way along the west side, and a 1 m bump on the north.
        ring = rectangle(40, 40, 120, 60) + [(40, 70.5)]
        (parcel,), _ = encoded(source('a', [(40, 40), (100, 41), (160, 40), (160, 100), (40, 100)]))
        self.assertEqual(len(parcel[3]), 4)
        (parcel,), _ = encoded(source('b', ring))
        self.assertEqual(len(parcel[3]), 4)

    def test_douglas_peucker_keeps_a_corner_over_the_tolerance(self):
        (parcel,), _ = encoded(source('a', [(40, 40), (100, 50), (160, 40), (160, 100), (40, 100)]))
        self.assertEqual(len(parcel[3]), 5)

    def test_a_jagged_field_is_cut_to_64_points(self):
        # 200 teeth 8 m deep along a 400 m field: Douglas–Peucker at 3.3 m
        # keeps them all, so the tolerance is raised.
        top = [(20 + 2 * i, 100 if i % 2 else 108) for i in range(200)]
        ring = top + [(420, 160), (20, 160)]
        (parcel,), stats = encoded(source('jag', ring))
        self.assertLessEqual(len(parcel[3]), fields.MAX_POINTS)
        self.assertGreaterEqual(len(parcel[3]), fields.MIN_POINTS)
        self.assertEqual(stats['toleranceRaised'], 1)
        local = [((wx - KEY[0]) * fields.EXTENT, (wy - KEY[1]) * fields.EXTENT)
                 for wx, wy in (fields.tile_of(lon, lat) for lon, lat in source('jag', ring)[3])]
        self.assertGreater(len(fields.snap(fields.douglas_peucker(local, (fields.TOLERANCE * fields.metre_of(KEY[1])) ** 2))),
                           fields.MAX_POINTS)

    def test_every_tolerance_allowed_keeps_within_64_points(self):
        ring = [(300 + 60 * math.cos(2 * math.pi * i / 500) * (1 + 0.05 * (i % 7)),
                 300 + 60 * math.sin(2 * math.pi * i / 500) * (1 + 0.05 * (i % 5))) for i in range(500)]
        for tolerance in (2.0, 3.3, 4.4, 5.5, 6.0):
            (parcel,), _ = encoded(source('ring', ring), tolerance=tolerance)
            self.assertLessEqual(len(parcel[3]), fields.MAX_POINTS)

    def test_tolerance_outside_its_range_is_refused(self):
        self.assertEqual(fields.tolerance_of('2.0'), 2.0)
        self.assertEqual(fields.tolerance_of('6'), 6.0)
        for value in ('1.9', '6.1', '0'):
            with self.assertRaises(Exception):
                fields.tolerance_of(value)


class FilterTests(unittest.TestCase):
    def test_parcels_under_400_square_metres_are_dropped(self):
        parcels, stats = encoded(source('small', rectangle(100, 100, 19, 20)), source('big', rectangle(200, 100, 20, 20.5)))
        self.assertEqual(len(parcels), 1)
        self.assertEqual(stats['tooSmall'], 1)
        self.assertEqual(stats['parcels'], 1)

    def test_closing_repeated_and_straight_through_points_go(self):
        ring = [(40, 60), (80, 60), (80, 60), (120, 60), (120, 110), (40, 110), (40, 60), (40, 60)]
        ((_, _, _, points),), _ = encoded(source('a', ring))
        self.assertEqual(len(points), 4)
        self.assertEqual(len(set(points)), 4)
        self.assertNotEqual(points[0], points[-1])

    def test_winding_is_counter_clockwise_from_the_northmost_point(self):
        clockwise = rectangle(40, 60, 80, 50)
        anticlockwise = clockwise[::-1]
        rotated = clockwise[2:] + clockwise[:2]
        outlines = [encoded(source('a', ring))[0][0][3] for ring in (clockwise, anticlockwise, rotated)]
        self.assertEqual(outlines[0], outlines[1])
        self.assertEqual(outlines[0], outlines[2])
        self.assertGreater(fields.area(outlines[0]), 0)
        self.assertEqual(outlines[0][0], min(outlines[0], key=lambda p: (p[1], p[0])))

    def test_a_parcel_reaching_past_half_a_tile_is_left_out(self):
        # Its centroid is in the tile, its east end 0.6 of a tile past the edge.
        width = 2 * 4096 / fields.metre_of(KEY[1])
        parcels, stats = encoded(source('long', rectangle(0, 100, width * 0.8, 60)))
        self.assertEqual(parcels, [])
        self.assertEqual(stats['outOfRange'], 1)

    def test_a_sliver_that_rounds_flat_is_left_out(self):
        # 500 m by 0.9 m: 450 m² before, one row of units after 3.3 m.
        parcels, stats = encoded(source('sliver', rectangle(20, 200, 500, 0.9)))
        self.assertEqual(parcels, [])
        self.assertEqual(stats['degenerate'], 1)

    def test_parcels_go_to_the_tile_their_centroid_is_in(self):
        tiles = fields.by_tile(fields.golden_sources())
        self.assertEqual(sorted(tiles), [KEY, (KEY[0] + 1, KEY[1])])
        self.assertEqual([p[0] for p in tiles[(KEY[0] + 1, KEY[1])]], ['TW-CHW-0007'])

    def test_attributes(self):
        self.assertEqual([fields.confidence_band(s) for s in (None, float('nan'), -5, 0, 24.9, 25, 49.99, 50, 74.9, 75, 99, 100, 140)],
                         [0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 3, 3])
        self.assertEqual(fields.color_seed('TW-CHW-0001'), hashlib.sha256(b'TW-CHW-0001').digest()[0] & 15)
        self.assertEqual(fields.color_seed(42), fields.color_seed('42'))
        self.assertEqual(len({fields.color_seed(f'id-{i}') for i in range(200)}), 16)
        self.assertEqual(fields.header_of(15, 3, 15), 0xF3F)
        for bad in ((16, 0, 0), (0, 4, 0), (0, 0, 16), (-1, 0, 0)):
            with self.assertRaises(fields.FieldTileError):
                fields.header_of(*bad)


class TileTests(unittest.TestCase):
    def test_golden_tile_round_trips_and_is_byte_identical_twice(self):
        raw, stats = fields.golden_tile()
        again, _ = fields.golden_tile()
        self.assertEqual(hashlib.sha256(raw).hexdigest(), hashlib.sha256(again).hexdigest())
        self.assertEqual(stats['parcelsIn'], 6)
        self.assertEqual(stats['parcels'], 5)
        self.assertEqual(stats['tooSmall'], 1)
        parcels = fields.decode_tile(raw)
        self.assertEqual(fields.written(parcels), raw)
        self.assertEqual([p[:3] for p in parcels], [(8, 3, 0), (6, 2, 0), (7, 0, 0), (9, 2, 0), (5, 1, 0)])
        # The tile is the same whatever order the source lists its parcels in.
        reordered = fields.encode_tile(KEY, list(reversed(fields.by_tile(fields.golden_sources())[KEY])))[0]
        self.assertEqual(reordered, raw)

    def test_gzip_is_deterministic(self):
        raw, _ = fields.golden_tile()
        packed = fields.gzipped(raw)
        self.assertEqual(packed, fields.gzipped(raw))
        self.assertEqual(packed[4:8], b'\0\0\0\0')  # no time stamp
        self.assertEqual(gzip.decompress(packed), raw)

    def test_written_layout_is_the_spec(self):
        points = [(0, 0), (0, 10), (10, 10), (10, 0)]
        raw = fields.written([(5, 2, 1, points)])
        self.assertEqual(raw.hex(), '0101a10a' + '04' + '0000' + '0014' + '1400' + '0013')
        self.assertEqual(fields.written([]), bytes([1, 0]))

    def test_decoder_refuses_broken_tiles(self):
        cases = {
            b'': 'truncatedData',
            bytes([2, 0]): 'unsupportedVersion',
            bytes([1]): 'truncatedData',
            bytes([1] + [0xFF] * 10 + [0]): 'malformedVarint',
            bytes([1, 0x81, 0x20] + [0] * 40_000): 'excessiveParcelCount',
            bytes([1, 2, 0, 3, 0, 0, 0, 0, 0, 0]): 'excessiveParcelCount',
            bytes([1, 1, 0x40, 3, 0, 0, 0, 0, 0, 0]): 'invalidHeader',
            bytes([1, 1, 0x80, 0x20, 3, 0, 0, 0, 0, 0]): 'invalidHeader',
            bytes([1, 1, 0, 2, 0, 0, 2, 2, 0, 0]): 'invalidPointCount',
            bytes([1, 1, 0, 65] + [0] * 130): 'invalidPointCount',
            bytes([1, 1, 0, 3, 0x82, 0x60, 0, 0, 0, 0, 0]): 'coordinateOutOfRange',
            bytes([1, 1, 0, 3, 0, 0x81, 0x20, 0, 0, 0, 0]): 'coordinateOutOfRange',
            bytes([1, 1, 0x80, 0, 3, 0, 0, 2, 0, 0]): 'truncatedData',
            bytes([1, 1, 0, 3, 0, 0, 2, 0, 0, 2, 7]): 'trailingData',
            bytes([1, 0, 0]): 'trailingData',
        }
        for data, kind in cases.items():
            with self.subTest(data=data[:12].hex()), self.assertRaises(fields.FieldTileError) as caught:
                fields.decode_tile(data)
            self.assertEqual(caught.exception.kind, kind)
        edge = fields.decode_tile(bytes([1, 1, 0, 3, 0x80, 0x60, 0xFF, 0x1F, 0, 0, 0, 0]))
        self.assertEqual(edge[0][3], [(6144, -2048)] * 3)

    def test_every_cut_of_the_golden_tile_is_refused(self):
        raw, _ = fields.golden_tile()
        for length in range(len(raw)):
            with self.assertRaises(fields.FieldTileError):
                fields.decode_tile(raw[:length])

    def test_encoder_refuses_what_the_decoder_refuses(self):
        square = [(0, 0), (0, 10), (10, 10), (10, 0)]
        for parcel, kind in [((16, 0, 0, square), 'invalidHeader'), ((0, 4, 0, square), 'invalidHeader'),
                             ((0, 0, 0, square[:2]), 'invalidPointCount'),
                             ((0, 0, 0, [(i, i % 2) for i in range(65)]), 'invalidPointCount'),
                             ((0, 0, 0, square + [(-2049, 0)]), 'coordinateOutOfRange')]:
            with self.assertRaises(fields.FieldTileError) as caught:
                fields.written([parcel])
            self.assertEqual(caught.exception.kind, kind)
        with self.assertRaises(fields.FieldTileError):
            fields.written([(0, 0, 0, square)] * (fields.MAX_PARCELS + 1))


class SwiftFixtureTests(unittest.TestCase):
    def test_swift_tests_hold_the_golden_block_verbatim(self):
        with open(SWIFT_TESTS, encoding='utf-8') as file:
            text = file.read()
        start = text.index(BEGIN)
        stop = text.index(END, start) + len(END) + 1
        self.assertEqual(text[start:stop], fields.emit_swift_fixture())

    def test_golden_block_hex_is_the_tiles_bytes(self):
        raw, _ = fields.golden_tile()
        block = fields.emit_swift_fixture()
        hexed = ''.join(block.split('static let hex = """')[1].split('"""')[0].split())
        self.assertEqual(bytes.fromhex(hexed), raw)
        self.assertIn(hashlib.sha256(raw).hexdigest(), block)
        self.assertEqual(len(raw), 105)

    def test_emit_flag_prints_the_block(self):
        import contextlib
        import io
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            self.assertEqual(fields.main(['--emit-swift-fixture']), 0)
        self.assertEqual(buffer.getvalue(), fields.emit_swift_fixture())


if __name__ == '__main__':
    unittest.main()
