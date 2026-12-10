#!/usr/bin/env python3
"""Pure-stdlib, 100% offline unit tests for tools/jp-gsi/snap_fukuoka_to_gsi.py.

Covers cross-tile MVT clipping & stitching, T-junction splitting, intersection
direction filtering, Y-junction branch continuity, double-track co-linear
convergence, max-offset guardrail, safe orthogonal station projection with
strictly monotonic `d`, profile filtering, and end-to-end synthetic calibration.

Run:
    python3 -I -m unittest discover -s tools/jp-gsi -p "test_*.py" -v
"""

from __future__ import annotations

import json
import math
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import optbv_query as oq  # noqa: E402
import snap_fukuoka_to_gsi as sn  # noqa: E402
from test_optbv_query import build_synthetic_mvt  # noqa: E402


class TestSnapFukuokaToGSI(unittest.TestCase):
    def test_clip_polyline_removes_mvt_buffer_overhang(self) -> None:
        # Line extending outside [0, 4096] on both sides
        pts = [(-256, 2048), (1024, 2048), (4352, 2048)]
        clipped = sn.clip_polyline_to_box(pts, 4096.0)
        self.assertEqual(len(clipped), 1)
        self.assertAlmostEqual(clipped[0][0][0], 0.0, places=4)
        self.assertAlmostEqual(clipped[0][0][1], 2048.0, places=4)
        self.assertAlmostEqual(clipped[0][-1][0], 4096.0, places=4)
        self.assertAlmostEqual(clipped[0][-1][1], 2048.0, places=4)

        # Fully outside segment yields empty list
        self.assertEqual(sn.clip_polyline_to_box([(-500, -100), (-100, -100)], 4096.0), [])

    def test_cross_tile_stitching_and_stub_removal(self) -> None:
        # Two segments meeting across a tile seam with 0.25 m quantization jitter,
        # plus a 0.2 m tile-corner stub that should be dropped.
        seg_west = [(0.0, 0.0), (50.0, 0.0), (100.0, 0.0)]
        seg_east = [(100.2, 0.15), (150.0, 0.0), (200.0, 0.0)]
        tiny_stub = [(100.1, 0.05), (100.25, 0.12)]

        graph = sn.build_railcl_graph([seg_west, seg_east, tiny_stub], stitch_tol_m=1.5, simplify_tol_m=0.25)
        self.assertEqual(len(graph.edges), 1, "compatible degree-2 seam should contract into 1 corridor edge")
        self.assertEqual(len(graph.nodes), 2)
        self.assertAlmostEqual(graph.edges[0].length, 200.0, delta=0.5)

    def test_tjunction_splitting_connects_branch(self) -> None:
        trunk = [(0.0, 0.0), (200.0, 0.0)]
        branch = [(100.0, 0.4), (100.0, 80.0)]  # ends 0.4 m from trunk interior
        graph = sn.build_railcl_graph([trunk, branch], stitch_tol_m=1.5, simplify_tol_m=0.2)
        # Trunk splits into west/east + branch = 3 edges meeting at a degree-3 junction
        self.assertEqual(len(graph.edges), 3)
        degrees = sorted(len(v) for v in graph.adj.values())
        self.assertEqual(degrees, [1, 1, 1, 3])

    def test_intersection_direction_filter_ignores_perpendicular_cross_track(self) -> None:
        # East-west main line + perpendicular north-south crossing at x=100.
        # Original tram line runs east-west, offset +2.5 m north, with a vertex right
        # next to the north-south track at (100, 2.5) where perpendicular track is 0 m away!
        ew_rail = [(0.0, 0.0), (100.0, 0.0), (200.0, 0.0)]
        ns_rail = [(100.0, -80.0), (100.0, 0.0), (100.0, 80.0)]
        graph = sn.build_railcl_graph([ew_rail, ns_rail], stitch_tol_m=1.5, simplify_tol_m=0.2)

        orig = [(0.0, 2.5), (50.0, 2.5), (100.0, 2.5), (150.0, 2.5), (200.0, 2.5)]
        snapped, stats = sn.snap_polyline_to_graph(orig, graph, max_offset_m=8.0, probe_step_m=10.0)
        self.assertEqual(stats["fallback_probes"], 0)
        self.assertEqual(stats["gap_jumps"], 0)
        # Every snapped point must lie strictly along y == 0 (never jumping onto y != 0 cross track)
        for x, y in snapped:
            self.assertAlmostEqual(y, 0.0, delta=0.1, msg=f"jumped off EW track at ({x}, {y})")
        self.assertAlmostEqual(snapped[0][0], 0.0, delta=0.1)
        self.assertAlmostEqual(snapped[-1][0], 200.0, delta=0.1)

    def test_colinear_double_track_converges_to_zero_divergence(self) -> None:
        # Curved centerline + two opposite-direction OSM tracks (+1.8 m and -1.8 m apart = 3.6 m split)
        center = [(float(i * 20), 8.0 * math.sin(i * 0.25)) for i in range(16)]
        graph = sn.build_railcl_graph([center], stitch_tol_m=1.5, simplify_tol_m=0.2)

        track_left = [(x, y + 1.8) for x, y in center]
        track_right = [(x, y - 1.8) for x, y in center]
        snap_a, _ = sn.snap_polyline_to_graph(track_left, graph, max_offset_m=8.0, probe_step_m=10.0)
        snap_b, _ = sn.snap_polyline_to_graph(track_right, graph, max_offset_m=8.0, probe_step_m=10.0)

        lat0, lon0 = 32.80, 130.71
        ll_a = [[round(la, 6), round(lo, 6)] for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in snap_a)]
        ll_b = [[round(la, 6), round(lo, 6)] for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in snap_b)]

        co = sn.evaluate_colinear_divergence(ll_a, ll_b, lat0, lon0)
        self.assertGreater(co["shared_samples"], 40)
        self.assertLessEqual(co["median_m"], 0.05)
        self.assertLessEqual(co["max_m"], 0.15)
        self.assertEqual(co["gt_0_5m"], 0)

    def test_y_junction_shared_trunk_and_clean_split(self) -> None:
        # Shared trunk (0..100, 0) splitting smoothly to north-east (A) and south-east (B)
        trunk = [(0.0, 0.0), (100.0, 0.0)]
        branch_a = [(100.0, 0.0), (150.0, 25.0), (220.0, 60.0)]
        branch_b = [(100.0, 0.0), (150.0, -25.0), (220.0, -60.0)]
        graph = sn.build_railcl_graph([trunk, branch_a, branch_b], stitch_tol_m=1.5, simplify_tol_m=0.2)

        orig_a = [(0.0, 2.0), (100.0, 2.0), (150.0, 27.0), (220.0, 62.0)]
        orig_b = [(0.0, -2.0), (100.0, -2.0), (150.0, -27.0), (220.0, -62.0)]
        snap_a, stats_a = sn.snap_polyline_to_graph(orig_a, graph, max_offset_m=8.0, probe_step_m=10.0)
        snap_b, stats_b = sn.snap_polyline_to_graph(orig_b, graph, max_offset_m=8.0, probe_step_m=10.0)
        self.assertEqual(stats_a["gap_jumps"], 0)
        self.assertEqual(stats_b["gap_jumps"], 0)
        self.assertGreater(snap_a[-1][1], 50.0)
        self.assertLess(snap_b[-1][1], -50.0)

        lat0, lon0 = 32.80, 130.71
        ll_a = [[round(la, 6), round(lo, 6)] for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in snap_a)]
        ll_b = [[round(la, 6), round(lo, 6)] for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in snap_b)]
        ev_a = sn.evaluate_line_against_railcl(ll_a, [trunk, branch_a, branch_b], lat0, lon0)
        ev_b = sn.evaluate_line_against_railcl(ll_b, [trunk, branch_a, branch_b], lat0, lon0)
        self.assertEqual(ev_a["turns_gt_145"], 0)
        self.assertEqual(ev_b["turns_gt_145"], 0)
        self.assertLessEqual(ev_a["max_m"], 0.2)
        self.assertLessEqual(ev_b["max_m"], 0.2)

    def test_max_offset_guardrail_keeps_original_when_too_far(self) -> None:
        # RailCL is 25 m away, max_offset_m is 8.0 m -> must fall back without jumping 25 m
        rail = [(0.0, 0.0), (100.0, 0.0)]
        graph = sn.build_railcl_graph([rail], stitch_tol_m=1.5, simplify_tol_m=0.2)
        orig = [(0.0, 25.0), (50.0, 25.0), (100.0, 25.0)]
        snapped, stats = sn.snap_polyline_to_graph(orig, graph, max_offset_m=8.0, probe_step_m=10.0)
        self.assertEqual(stats["matched_probes"], 0)
        self.assertEqual(stats["fallback_probes"], stats["total_probes"])
        for _, y in snapped:
            self.assertAlmostEqual(y, 25.0, delta=0.1)

    def test_station_projection_is_orthogonal_monotonic_and_on_shape(self) -> None:
        lat0, lon0 = 32.80, 130.71
        snapped_xy = [(0.0, 0.0), (150.0, 0.0), (300.0, 0.0), (450.0, 0.0)]
        # Stations offset +2.2 m laterally at x = 0, 120, 280, 450
        orig_stations = []
        for idx, (x, d_km) in enumerate([(0.0, 0.0), (120.0, 0.12), (280.0, 0.28), (450.0, 0.45)]):
            la, lo = oq.local_to_latlon(x, 2.2, lat0, lon0)
            orig_stations.append({"name": f"St{idx}", "lat": round(la, 6), "lon": round(lo, 6), "d": d_km})

        shape_ll, new_sts, st_stats = sn.project_stations_and_insert_vertices(
            snapped_xy, orig_stations, lat0, lon0, max_offset_m=8.0
        )
        # Strictly monotonic d starting at 0.0
        ds = [s["d"] for s in new_sts]
        self.assertEqual(ds[0], 0.0)
        for a, b in zip(ds, ds[1:]):
            self.assertGreater(b, a)
        # Lateral shift ~2.2 m (never pulled longitudinally)
        self.assertLessEqual(st_stats["max_station_shift_m"], 2.5)
        self.assertAlmostEqual(new_sts[1]["d"], 0.12, delta=0.002)
        self.assertAlmostEqual(new_sts[2]["d"], 0.28, delta=0.002)
        # Every station is an exact vertex of shape
        shape_set = {(p[0], p[1]) for p in shape_ll}
        for s in new_sts:
            self.assertIn((s["lat"], s["lon"]), shape_set)

    def test_profile_filter_rejects_non_tram_and_sidings(self) -> None:
        prof = sn.SYSTEM_PROFILES["kumamoto-tram"]
        self.assertTrue(sn.feature_matches_profile({"vt_rtcode": "路面", "vt_sngldbl": "複線以上"}, prof))
        self.assertTrue(sn.feature_matches_profile({"vt_rtcode": "路面", "vt_sngldbl": "駅部分"}, prof))
        self.assertFalse(sn.feature_matches_profile({"vt_rtcode": "路面", "vt_sngldbl": "側線"}, prof))
        self.assertFalse(sn.feature_matches_profile({"vt_rtcode": "JR", "vt_sngldbl": "複線以上"}, prof))
        self.assertFalse(sn.feature_matches_profile({"vt_rtcode": "地下鉄", "vt_sngldbl": "複線以上"}, prof))

    def test_end_to_end_synthetic_offline_calibration(self) -> None:
        # Build a 2-tile synthetic cache with a straight east-west RailCL(路面) across the tile seam
        z, tx0, ty = 16, 56565, 26500
        tx1 = tx0 + 1
        mvt0 = build_synthetic_mvt([
            {
                "name": "RailCL",
                "features": [
                    {
                        "id": 1,
                        "type": 2,
                        "props": {"vt_rtcode": "路面", "vt_railstate": "通常部", "vt_sngldbl": "複線以上"},
                        "geom": [[(512, 2048), (4200, 2048)]],  # includes +104 px buffer overhang
                    },
                    {
                        "id": 2,
                        "type": 2,
                        "props": {"vt_rtcode": "JR", "vt_railstate": "通常部", "vt_sngldbl": "複線以上"},
                        "geom": [[(512, 2100), (4096, 2100)]],  # nearby JR line that must be ignored
                    },
                ],
            },
            {
                "name": "RdEdg",
                "features": [
                    {"id": 10, "type": 2, "props": {}, "geom": [[(512, 1950), (4096, 1950)], [(512, 2146), (4096, 2146)]]}
                ],
            },
        ])
        mvt1 = build_synthetic_mvt([
            {
                "name": "RailCL",
                "features": [
                    {
                        "id": 3,
                        "type": 2,
                        "props": {"vt_rtcode": "路面", "vt_railstate": "通常部", "vt_sngldbl": "複線以上"},
                        "geom": [[(-120, 2048), (3584, 2048)]],  # includes -120 px buffer overhang
                    }
                ],
            }
        ])

        p_start = oq.tile_pixel_to_latlon(z, tx0, ty, 600, 2048, 4096)
        p_mid = oq.tile_pixel_to_latlon(z, tx0, ty, 4096, 2048, 4096)
        p_end = oq.tile_pixel_to_latlon(z, tx1, ty, 3500, 2048, 4096)
        # Offset Line A north by +2.0 m (~+0.000018 deg lat) and Line B south by -2.0 m
        dlat = 2.0 / 110574.0

        def make_line(lid: str, sign: float) -> dict:
            pts = [[round(p[0] + sign * dlat, 6), round(p[1], 6)] for p in (p_start, p_mid, p_end)]
            d1 = round(sn.haversine_m(pts[0][0], pts[0][1], pts[1][0], pts[1][1]) / 1000.0, 4)
            d2 = round(d1 + sn.haversine_m(pts[1][0], pts[1][1], pts[2][0], pts[2][1]) / 1000.0, 4)
            return {
                "id": lid,
                "name": f"Line {lid}",
                "color": "#E50014",
                "stations": [
                    {"name": "S0", "lat": pts[0][0], "lon": pts[0][1], "d": 0.0},
                    {"name": "S1", "lat": pts[1][0], "lon": pts[1][1], "d": d1},
                    {"name": "S2", "lat": pts[2][0], "lon": pts[2][1], "d": d2},
                ],
                "shape": pts,
                "segs": [{"run": 40}, {"run": 40}],
                "dwellSec": [20, 20, 20],
            }

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cache = root / "cache"
            cache.mkdir()
            (cache / f"z{z}_{tx0}_{ty}.mvt").write_bytes(mvt0)
            (cache / f"z{z}_{tx1}_{ty}.mvt").write_bytes(mvt1)

            staged = root / "staged" / "kumamoto-tram"
            staged.mkdir(parents=True)
            lines = [make_line("A", +1.0), make_line("B", -1.0)]
            (staged / "kumamotocity.json").write_text(
                json.dumps({"system": "KUMAMOTOCITY", "source_notes": "OSM.", "lines": lines}),
                encoding="utf-8",
            )
            (staged / "track_lines.geojson").write_text(
                json.dumps({
                    "type": "FeatureCollection",
                    "source": "OSM.",
                    "features": [
                        {
                            "type": "Feature",
                            "properties": {"sys": "kumamotocity", "id": l["id"]},
                            "geometry": {"type": "LineString", "coordinates": [[p[1], p[0]] for p in l["shape"]]},
                        }
                        for l in lines
                    ],
                }),
                encoding="utf-8",
            )
            (staged / "track_stations.geojson").write_text(
                json.dumps({
                    "type": "FeatureCollection",
                    "source": "OSM.",
                    "features": [
                        {
                            "type": "Feature",
                            "properties": {"sys": "kumamotocity", "lineId": l["id"], "name": s["name"]},
                            "geometry": {"type": "Point", "coordinates": [s["lon"], s["lat"]]},
                        }
                        for l in lines
                        for s in l["stations"]
                    ],
                }),
                encoding="utf-8",
            )
            (staged / "rail_structures.json").write_text(
                json.dumps({
                    "structures": [
                        {
                            "way": 1,
                            "system": "kumamotocity",
                            "kind": "bridge",
                            "line": "A",
                            "points": [[lines[0]["shape"][0][1], lines[0]["shape"][0][0]], [lines[0]["shape"][1][1], lines[0]["shape"][1][0]]],
                        }
                    ]
                }),
                encoding="utf-8",
            )

            reader = sn.OfflineTileCacheReader(cache)
            prof = sn.SYSTEM_PROFILES["kumamoto-tram"]
            rep = sn.calibrate_system(
                prof, staged_root=root / "staged", mappack_dir=root / "pack", reader=reader, dry_run=False
            )
            self.assertEqual(reader.stats["http_requests"], 0)
            self.assertEqual(rep["graph_edges"], 1)
            self.assertLessEqual(rep["lines"][0]["after"]["max_m"], 0.15)
            self.assertLessEqual(rep["lines"][1]["after"]["max_m"], 0.15)
            self.assertLessEqual(rep["colinear"][0]["after"]["max_m"], 0.15)

            # Verify written files are synchronized & idempotent credit note
            sys_out = json.loads((staged / "kumamotocity.json").read_text(encoding="utf-8"))
            tl_out = json.loads((staged / "track_lines.geojson").read_text(encoding="utf-8"))
            ts_out = json.loads((staged / "track_stations.geojson").read_text(encoding="utf-8"))
            self.assertIn("国土地理院最適化ベクトルタイル", sys_out["source_notes"])
            self.assertEqual(
                tl_out["features"][0]["geometry"]["coordinates"],
                [[p[1], p[0]] for p in sys_out["lines"][0]["shape"]],
            )
            self.assertEqual(
                ts_out["features"][0]["geometry"]["coordinates"],
                [sys_out["lines"][0]["stations"][0]["lon"], sys_out["lines"][0]["stations"][0]["lat"]],
            )

    def test_recover_missing_bridges_adds_genuine_and_ignores_parallel_or_crossing(self) -> None:
        lat0, lon0 = 33.30, 130.35
        shape_xy = [(0.0, 0.0), (500.0, 0.0)]
        shape_ll = [
            [round(la, 6), round(lo, 6)]
            for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in shape_xy)
        ]

        # Synthetic RailCL features:
        # 1. Genuine 60 m bridge split across a 1.2 m tile seam at x=100..160 -> should merge & recover as 1 bridge
        # 2. Short 12 m culvert bridge at x=220..232 -> below min_bridge_len_m=20, ignored
        # 3. Parallel Shinkansen viaduct 10 m north at x=260..420 -> > match_tol_m=3.0, ignored
        # 4. Crossing overpass at x=350 (angle 45 deg) -> > max_angle_deg=25, ignored
        feats = [
            sn.ClippedRailFeature(xy=[(100.0, 0.0), (130.0, 0.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
            sn.ClippedRailFeature(xy=[(131.2, 0.0), (160.0, 0.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
            sn.ClippedRailFeature(xy=[(220.0, 0.0), (232.0, 0.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
            sn.ClippedRailFeature(xy=[(260.0, 10.0), (420.0, 10.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
            sn.ClippedRailFeature(xy=[(320.0, -30.0), (380.0, 30.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
        ]
        # Existing benign short OSM bridge at x=20..35 (GSI says surface) -> must be preserved intact
        p_a = oq.local_to_latlon(20.0, 0.0, lat0, lon0)
        p_b = oq.local_to_latlon(35.0, 0.0, lat0, lon0)
        existing = [
            {
                "way": 999,
                "system": "jrkyushu",
                "kind": "bridge",
                "line": "RK",
                "points": [[round(p_a[1], 6), round(p_a[0], 6)], [round(p_b[1], 6), round(p_b[0], 6)]],
            }
        ]

        updated, stats = sn.recover_missing_bridges_for_line(
            existing, "jrkyushu", "RK", shape_ll, feats, lat0, lon0, min_bridge_len_m=20.0
        )
        self.assertEqual(stats["recovered_count"], 1)
        self.assertAlmostEqual(stats["recovered_total_m"], 60.0, delta=1.5)
        self.assertEqual(len(updated), 2)
        self.assertEqual(updated[0]["way"], 999, "existing benign OSM bridge must be preserved")
        self.assertIsNone(updated[1]["way"])
        self.assertEqual(updated[1]["kind"], "bridge")
        self.assertEqual(updated[1]["note"], sn.GSI_RECOVERED_BRIDGE_NOTE)

        # Idempotency check: running again adds 0 bridges
        updated2, stats2 = sn.recover_missing_bridges_for_line(
            updated, "jrkyushu", "RK", shape_ll, feats, lat0, lon0, min_bridge_len_m=20.0
        )
        self.assertEqual(stats2["recovered_count"], 0)
        self.assertEqual(len(updated2), len(updated))

    def test_recover_missing_bridges_respects_existing_tunnels_and_partial_bridges(self) -> None:
        lat0, lon0 = 33.30, 130.35
        shape_xy = [(0.0, 0.0), (400.0, 0.0)]
        shape_ll = [
            [round(la, 6), round(lo, 6)]
            for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in shape_xy)
        ]
        feats = [
            # 100 m GSI bridge at x=50..150 where OSM already covers 50..100 -> recover only 100..150 (50 m)
            sn.ClippedRailFeature(xy=[(50.0, 0.0), (150.0, 0.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
            # 80 m span at x=250..330 already tagged as tunnel -> must not emit a bridge over tunnel
            sn.ClippedRailFeature(xy=[(250.0, 0.0), (330.0, 0.0)], railstate="橋・高架", sngldbl="複線以上", rtcode="JR"),
        ]
        def seg_ll(x0: float, x1: float) -> list[list[float]]:
            a = oq.local_to_latlon(x0, 0.0, lat0, lon0)
            b = oq.local_to_latlon(x1, 0.0, lat0, lon0)
            return [[round(a[1], 6), round(a[0], 6)], [round(b[1], 6), round(b[0], 6)]]

        existing = [
            {"way": 10, "system": "jrkyushu", "kind": "bridge", "line": "RK", "points": seg_ll(50.0, 100.0)},
            {"way": 11, "system": "jrkyushu", "kind": "tunnel", "line": "RK", "points": seg_ll(250.0, 330.0)},
        ]
        updated, stats = sn.recover_missing_bridges_for_line(
            existing, "jrkyushu", "RK", shape_ll, feats, lat0, lon0, min_bridge_len_m=20.0
        )
        self.assertEqual(stats["recovered_count"], 1)
        self.assertAlmostEqual(stats["recovered_spans"][0]["start_m"], 100.0, delta=1.0)
        self.assertAlmostEqual(stats["recovered_spans"][0]["end_m"], 150.0, delta=1.0)
        self.assertEqual(len(updated), 3)

    def test_local_siding_allowance_matches_only_inside_configured_zone(self) -> None:
        prof = sn.SYSTEM_PROFILES["relay-kamome"]
        siding_props = {"vt_rtcode": "側線", "vt_sngldbl": "側線", "vt_railstate": "通常部"}
        # Rejected globally
        self.assertFalse(sn.feature_matches_profile(siding_props, prof))
        # Allowed inside Takeo-Onsen Track 10 zone (~33.1967, 130.0238, r=350 m)
        self.assertTrue(sn._feature_matches_or_local_siding(siding_props, prof, (33.1964, 130.0232)))
        # Rejected outside zone (e.g. Saga / Hakata yards)
        self.assertFalse(sn._feature_matches_or_local_siding(siding_props, prof, (33.2643, 130.2974)))
        self.assertFalse(sn._feature_matches_or_local_siding(siding_props, prof, (33.5894, 130.4207)))

    def test_extra_rtcode_zone_matches_only_inside_configured_bbox(self) -> None:
        prof = sn.SYSTEM_PROFILES["fksubway"]
        jr_main = {"vt_rtcode": "JR", "vt_sngldbl": "複線以上", "vt_railstate": "橋・高架"}
        jr_siding = {"vt_rtcode": "JR", "vt_sngldbl": "側線", "vt_railstate": "通常部"}
        # Rejected globally (fksubway only allows 地下鉄 by default)
        self.assertFalse(sn.feature_matches_profile(jr_main, prof))
        # Allowed inside Meinohama local bbox (33.5800..33.5880, 130.3150..130.3350)
        self.assertTrue(sn._feature_matches_or_local_siding(jr_main, prof, (33.5836, 130.3256)))
        # Sidings stay excluded even inside the bbox
        self.assertFalse(sn._feature_matches_or_local_siding(jr_siding, prof, (33.5836, 130.3256)))
        # Rejected outside bbox (e.g. Hakata surface JR tracks must never pull underground K/N)
        self.assertFalse(sn._feature_matches_or_local_siding(jr_main, prof, (33.5898, 130.4206)))

    def test_station_projection_handles_intermediate_curve_length_drift(self) -> None:
        """Long lines with balanced S-curve expansion + contraction keep global scale ~1.0,
        so tracking inter-station distance from `projected_s[-1]` avoids clamping mid-line stations.
        """
        lat0, lon0 = 33.00, 131.50
        # Build a snapped polyline ~20 km long:
        # 0..10 km has +300 m extra curve length; 10..20 km is shortened by 300 m -> total = 20,000 m.
        # Construct exact piece lengths: 5150 m + 5150 m = 10,300 m for first half, 9,700 m for second half = 20,000 m
        dy = math.sqrt(5150.0 ** 2 - 5000.0 ** 2)
        snapped_xy = [(0.0, 0.0), (5000.0, dy), (10000.0, 0.0), (19700.0, 0.0)]
        # True station B lies on the snapped polyline at x=10000, y=0 (s = 10,300 m), while orig d = 10.0 km!
        st_b_ll = oq.local_to_latlon(10000.0, 0.0, lat0, lon0)
        st_c_ll = oq.local_to_latlon(19700.0, 0.0, lat0, lon0)
        orig_stations = [
            {"id": "A", "name": "Start", "lat": lat0, "lon": lon0, "d": 0.0},
            {"id": "B", "name": "Mid", "lat": round(st_b_ll[0], 6), "lon": round(st_b_ll[1], 6), "d": 10.0},
            {"id": "C", "name": "End", "lat": round(st_c_ll[0], 6), "lon": round(st_c_ll[1], 6), "d": 20.0},
        ]
        _, new_stations, st_stats = sn.project_stations_and_insert_vertices(
            snapped_xy, orig_stations, lat0, lon0, max_offset_m=35.0
        )
        # Without inter-station anchor tracking, window=105 m around s=10000 m clamped 195 m short of B!
        self.assertLess(st_stats["station_shifts_m"][1], 1.0)
        self.assertAlmostEqual(new_stations[1]["d"], 10.3, places=1)

    def test_lateral_offset_shifts_only_configured_corridor_and_direction(self) -> None:
        lat0, lon0 = 33.230, 131.615
        pts = [oq.latlon_to_local(33.230, lon, lat0, lon0) for lon in (131.608, 131.612, 131.616, 131.622)]
        rule = sn.LateralOffsetRule("HH", 33.229, 33.231, 131.610, 131.620, offset_m=8.5, side="south")
        shifted = sn.apply_lateral_offsets(pts, "HH", (rule,), lat0, lon0)
        self.assertEqual(shifted[0], pts[0])
        self.assertEqual(shifted[-1], pts[-1])
        self.assertAlmostEqual(shifted[1][1] - pts[1][1], -8.5, places=2)
        self.assertAlmostEqual(shifted[2][1] - pts[2][1], -8.5, places=2)
        self.assertEqual(sn.apply_lateral_offsets(pts, "NS", (rule,), lat0, lon0), pts)

    def test_clean_micro_segments_removes_tile_seam_kink_and_preserves_stations(self) -> None:
        # Station at 0, near-station 1.5m stub at 1, mid-line 12m S-kink (2-3), station at 4
        pts = [(0.0, 0.0), (1.5, 0.0), (500.0, 0.0), (512.0, 2.2), (1000.0, 2.2)]
        cleaned, st_map = sn.clean_micro_segments(pts, {0: 0, 1: 4}, min_segment_m=25.0)
        self.assertEqual(len(cleaned), 3)
        self.assertEqual(cleaned[st_map[0]], (0.0, 0.0))
        self.assertEqual(cleaned[st_map[1]], (1000.0, 2.2))
        self.assertAlmostEqual(cleaned[1][0], 506.0, places=2)
        self.assertAlmostEqual(cleaned[1][1], 1.1, places=2)

    def test_start_anchor_lock_preserves_prefix_and_smoothly_blends(self) -> None:
        orig_xy = [(0.0, 0.0), (0.0, -65.0), (0.0, -300.0), (0.0, -600.0)]
        snapped_xy = [(6.0, 0.0), (6.0, -300.0), (6.0, -600.0)]
        out = sn.apply_start_anchor_lock(orig_xy, snapped_xy, lock_start_m=70.0, blend_start_m=200.0)
        # Prefix 0..70 m matches orig_xy exactly (x == 0.0).
        self.assertEqual(out[0], (0.0, 0.0))
        self.assertEqual(out[1], (0.0, -65.0))
        self.assertAlmostEqual(out[2][0], 0.0, places=6)
        self.assertAlmostEqual(out[2][1], -70.0, places=6)
        # Suffix beyond 270 m lies squarely on snapped_xy (x == 6.0).
        self.assertAlmostEqual(out[-1][0], 6.0, places=6)
        self.assertAlmostEqual(out[-1][1], -600.0, places=6)
        # No sharp turn anywhere through the cosine blend.
        for a, b, c in zip(out, out[1:], out[2:]):
            v1 = (b[0] - a[0], b[1] - a[1])
            v2 = (c[0] - b[0], c[1] - b[1])
            n1 = math.hypot(*v1)
            n2 = math.hypot(*v2)
            cos_a = max(-1.0, min(1.0, (v1[0] * v2[0] + v1[1] * v2[1]) / (n1 * n2)))
            self.assertLess(math.degrees(math.acos(cos_a)), 5.0)

    def test_high_fallback_cost_stays_on_continuous_corridor_over_disconnected_stub(self) -> None:
        # Continuous main track at y=15 m from x=0..1000 m; a disconnected parallel
        # stub sits closer to orig_xy (y=0) over x=200..700 m. With high
        # fallback_emission_cost, Viterbi stays on the continuous main track
        # instead of teleporting onto the stub and back via fallback=-1.
        main_line = [(0.0, 15.0), (1000.0, 15.0)]
        stub = [(200.0, 2.0), (700.0, 2.0)]
        graph = sn.build_railcl_graph([main_line, stub], stitch_tol_m=1.0, simplify_tol_m=0.2)
        orig_xy = [(0.0, 15.0), (150.0, 15.0), (250.0, 0.0), (650.0, 0.0), (750.0, 15.0), (1000.0, 15.0)]
        out, stats = sn.snap_polyline_to_graph(
            orig_xy,
            graph,
            max_offset_m=30.0,
            probe_step_m=25.0,
            fallback_emission_cost=2000.0,
        )
        self.assertEqual(stats["fallback_probes"], 0)
        self.assertEqual(stats["gap_jumps"], 0)
        for _, y in out:
            self.assertAlmostEqual(y, 15.0, places=2)


if __name__ == "__main__":
    unittest.main()
