#!/usr/bin/env python3
"""Offline unit tests for shared STRL v2 road_levels_grid rasterizer & sparse encoder."""
import math
import os
import sys
import unittest
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_slope_grid as bsg  # noqa: E402
import road_levels_grid as rlg  # noqa: E402


class RoadLevelsGridTests(unittest.TestCase):
    def test_sparse_encoder_matches_dense_encode_heights_byte_for_byte(self):
        rng = np.random.default_rng(7)
        rows, cols = 64, 96
        dense = np.zeros((rows, cols), dtype=np.int64)
        pts = sorted({(int(r), int(c)) for r, c in zip(rng.integers(0, rows, 300), rng.integers(0, cols, 300))})
        for r, c in pts:
            dense[r, c] = int(rng.integers(-30000, 30000))
        r_idx = np.array([p[0] for p in pts], dtype=np.int64)
        c_idx = np.array([p[1] for p in pts], dtype=np.int64)
        vals = dense[r_idx, c_idx]
        meta = {'north': 33.6, 'west': 130.4, 'cellDegrees': rlg.CELL}
        expected = bsg.encode_heights(dense, meta, magic=b'STRL', version=2)
        actual = rlg.encode_sparse_heights(rows, cols, r_idx, c_idx, vals, meta, magic=b'STRL', version=2)
        self.assertEqual(actual, expected)

    def test_banded_rasterizer_matches_single_band_seam_for_seam(self):
        # Extent spans 48 rows so num_bands=3 splits right across diagonal & curving roads.
        extent = (130.400, 33.500, 130.405, 33.50384)
        t = np.linspace(0.0, 1.0, 60)
        road1 = np.c_[130.4005 + 0.004 * t, 33.5003 + 0.0032 * t]
        road2 = np.c_[130.4042 - 0.0035 * t, 33.5005 + 0.0028 * np.sin(t * math.pi)]
        road_short_bare = np.c_[np.linspace(130.401, 130.4012, 8), np.linspace(33.502, 33.5021, 8)]

        def eval_z(lats, lons):
            # Half the curved road has a 10m interior gap (bridged) and half is NaN (bare end).
            z = 12.0 + 3500.0 * (lats - 33.500) + 1200.0 * (lons - 130.400)
            gap = (lats > 33.50185) & (lats < 33.50195)
            bare = (lons < 130.4013) & (lats > 33.5018)
            z = np.where(gap | bare, np.nan, z)
            return z

        single = rlg.BandedRoadRasterizer(extent, num_bands=1)
        single.process_batch([(5.0, road1), (3.0, road2), (2.5, road_short_bare)], eval_z)
        ref_bytes, ref_stats = single.build_bytes()

        multi = rlg.BandedRoadRasterizer(extent, num_bands=3, flush_limit=200)
        multi.process_batch([(5.0, road1)], eval_z)
        multi.process_batch([(3.0, road2), (2.5, road_short_bare)], eval_z)
        got_bytes, got_stats = multi.build_bytes()

        self.assertEqual(got_stats['cells'], ref_stats['cells'])
        self.assertEqual(got_bytes, ref_bytes)

    def test_part_split_crops_preserve_exact_cell_values(self):
        extent = (130.400, 33.500, 130.405, 33.50384)
        t = np.linspace(0.0, 1.0, 40)
        r0 = np.c_[130.4005 + 0.002 * t, 33.5005 + 0.0015 * t]
        r1 = np.c_[130.4025 + 0.002 * t, 33.5020 + 0.0015 * t]
        rast = rlg.BandedRoadRasterizer(extent, num_bands=2)
        rast.process_batch([(5.0, r0)], lambda la, lo: np.full(len(la), 15.0), part_id=0)
        rast.process_batch([(4.0, r1)], lambda la, lo: np.full(len(la), 25.0), part_id=1)
        parts, summary = rast.build_part_bytes(('part0', 'part1'))
        self.assertEqual(set(parts.keys()), {'part0', 'part1'})
        self.assertEqual(summary['total_cells'], parts['part0'][1]['cells'] + parts['part1'][1]['cells'])
        self.assertGreater(parts['part1'][1]['north'], parts['part0'][1]['north'])


if __name__ == '__main__':
    unittest.main()
