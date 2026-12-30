"""`osm_corrections.py` (decisions 2298, 2398, 2460): Circular Line stacked
viaduct separation, portal grade easing, and Beitun Main ground transition,
on synthetic fixtures and on the game's bundled files.

    python3 -I -B -m unittest discover -s tools/real-railways -p 'test_*.py'
"""

import bisect
import copy
import json
import math
import os
import shutil
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import duplicate_ways as dup  # noqa: E402
import osm_corrections as corr  # noqa: E402

REAL = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "RealRailways")

# The five named Circular Line stacked viaduct way pairs (decision 2460).
CIRCULAR_STACKED_PAIRS = [
    ("中和站一帶", "198159369", "741259907"),
    ("中和站南", "741259906", "665151385"),
    ("橋和—中和", "741259909", "741259908"),
    ("中原—橋和", "767908307", "492239306"),
    ("中原站一帶", "492239307", "767908306"),
]


def _make_way(way_id, points, kind="b", system=3):
    return {"way": way_id, "system": system, "kind": kind, "points": corr.packed(points)}


def _chain_points(ways_by_id, ids):
    """Concatenates connected ways into (east_m, north_m, height_m) points."""
    out = []
    for wid in ids:
        raw = corr.unpacked(ways_by_id[wid]["points"])
        for idx, (lon, lat, h) in enumerate(raw):
            if out and idx == 0:
                continue
            x, y = dup.metres(lon, lat)
            out.append((x, y, h / 10.0))
    return out


def _max_sliding_grade(points, window_m=20.0):
    """Maximum |dh| / window_m and maximum |dh| over a sliding window."""
    cum = [0.0]
    for a, b in zip(points, points[1:]):
        cum.append(cum[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    total = cum[-1]
    if total < window_m:
        return 0.0, 0.0

    def height_at(dist):
        idx = bisect.bisect_right(cum, dist) - 1
        idx = max(0, min(idx, len(cum) - 2))
        span = cum[idx + 1] - cum[idx]
        f = (dist - cum[idx]) / span if span > 0 else 0.0
        return points[idx][2] + (points[idx + 1][2] - points[idx][2]) * f

    max_grade = 0.0
    max_delta = 0.0
    d = 0.0
    while d + window_m <= total:
        dh = abs(height_at(d + window_m) - height_at(d))
        max_delta = max(max_delta, dh)
        max_grade = max(max_grade, dh / window_m)
        d += 1.0
    return max_grade, max_delta


class SyntheticStackTests(unittest.TestCase):
    """Exercises `osm_corrections.stack` on synthetic Circular Line chains."""

    def _synthetic_circular(self):
        # Build connected upper and lower chains using the real ramp anchors
        # so CLIMB and DESCENT match exact vertices, starting completely flat
        # at 8.0 m (with a 4.5 m dip on the lower deck, as pre-2398 data had).
        foot, top = corr.CLIMB
        down, end = corr.DESCENT
        mid_a = ((top[0] + down[0]) // 2, (top[1] + down[1]) // 2)
        mid_b = (mid_a[0] + 2000, mid_a[1] - 1000)
        mid_c = (down[0] - 500, down[1] + 500)
        pre = (foot[0] - 1000, foot[1] + 500)
        post = (end[0] + 1000, end[1] - 1000)

        upper_geom = [
            ("492239307", [(*pre, 80), (*foot, 80), ((foot[0] + top[0]) // 2, (foot[1] + top[1]) // 2, 80), (*top, 80)]),
            ("767908307", [(*top, 80), (*mid_a, 115)]),
            ("741259909", [(*mid_a, 115), (*mid_b, 80)]),
            ("198159369", [(*mid_b, 80), (*mid_c, 80)]),
            ("741259906", [(*mid_c, 80), (*down, 80)]),
            ("584844917", [(*down, 80), ((down[0] + end[0]) // 2, (down[1] + end[1]) // 2, 80), (*end, 80), (*post, 80)]),
        ]
        # Lower deck runs in reverse direction, horizontally offset by ~0.3 m
        # in the core, and dipped to 4.5 m in the middle before correction.
        lower_geom = [
            ("665151385", [(*down, 80), (*mid_c, 80)]),
            ("741259907", [(*mid_c, 80), (*mid_b, 80)]),
            ("741259908", [(*mid_b, 80), (*mid_a, 45)]),
            ("492239306", [(*mid_a, 45), (*top, 80)]),
            ("767908306", [(*top, 80), (*foot, 80)]),
        ]
        return {wid: _make_way(wid, pts) for wid, pts in upper_geom + lower_geom}

    def test_stack_separates_decks_and_preserves_vertices(self):
        by_id = self._synthetic_circular()
        counts_before = {wid: len(w["points"]) for wid, w in by_id.items()}
        coords_before = {wid: [p[:2] for p in corr.unpacked(w["points"])] for wid, w in by_id.items()}

        corr.stack(by_id)

        # Vertex count and plan coordinates are untouched (safe for rail_dispatch.json).
        self.assertEqual({wid: len(w["points"]) for wid, w in by_id.items()}, counts_before)
        self.assertEqual({wid: [p[:2] for p in corr.unpacked(w["points"])] for wid, w in by_id.items()}, coords_before)

        # Lower deck returns to flat 8.0 m (80 tenths).
        for wid in corr.TO_INDUSTRIAL_PARK:
            heights = [p[2] for p in corr.unpacked(by_id[wid]["points"])]
            self.assertEqual(set(heights), {corr.DECK}, wid)

        # Upper deck core is 15.0 m (7.0 m clearance >= 5.5 m) and ramps back to 8.0 m.
        for wid in ("767908307", "741259909", "198159369"):
            heights = [p[2] for p in corr.unpacked(by_id[wid]["points"])]
            self.assertEqual(set(heights), {corr.DECK + corr.STOREY}, wid)
        self.assertEqual(corr.unpacked(by_id["492239307"]["points"])[0][2], corr.DECK)
        self.assertEqual(corr.unpacked(by_id["584844917"]["points"])[-1][2], corr.DECK)

        # Idempotent on second run.
        after_first = copy.deepcopy(by_id)
        corr.stack(by_id)
        self.assertEqual(by_id, after_first)

    def test_stack_rejects_broken_upper_or_lower_connectivity(self):
        broken_upper = self._synthetic_circular()
        pts = corr.unpacked(broken_upper["741259909"]["points"])
        pts[0] = (pts[0][0] + 10, pts[0][1], pts[0][2])
        broken_upper["741259909"]["points"] = corr.packed(pts)
        with self.assertRaises(SystemExit):
            corr.stack(broken_upper)

        broken_lower = self._synthetic_circular()
        pts = corr.unpacked(broken_lower["741259908"]["points"])
        pts[0] = (pts[0][0] + 10, pts[0][1], pts[0][2])
        broken_lower["741259908"]["points"] = corr.packed(pts)
        with self.assertRaises(SystemExit):
            corr.stack(broken_lower)

    def test_ease_portals_clamps_steep_drop_and_is_idempotent(self):
        way_id = "118296630"
        # 100 m tunnel with 8% drop from mouth 0 m to -8.0 m at 100 m, back to 0 m at 200 m.
        pts = [(120_987_000, 22_576_000 + i * 900, h) for i, h in enumerate([0, -80, 0])]
        by_id = {way_id: _make_way(way_id, pts, kind="t", system=0)}
        # Only test this single portal way.
        orig = corr.PORTALS
        try:
            corr.PORTALS = {way_id: 0.025}
            corr.ease_portals(by_id)
            eased = [p[2] for p in corr.unpacked(by_id[way_id]["points"])]
            self.assertEqual(eased[0], 0)
            self.assertEqual(eased[-1], 0)
            # At ~100 m and 2.5% limit, middle is raised to about -2.5 m (-25 tenths).
            self.assertGreaterEqual(eased[1], -26)
            self.assertLessEqual(eased[1], -24)
            snap = copy.deepcopy(by_id)
            corr.ease_portals(by_id)
            self.assertEqual(by_id, snap)
        finally:
            corr.PORTALS = orig


class BundledRealCorrectionsTests(unittest.TestCase):
    """Verifies the bundled Taiwan files satisfy every 2398/2460 invariant."""

    @classmethod
    def setUpClass(cls):
        with open(os.path.join(REAL, "rail_tracks.json"), encoding="utf-8") as f:
            cls.tracks_file = json.load(f)
        cls.ways = {w["way"]: w for w in cls.tracks_file["ways"]}

    def test_check_passes_on_bundled_files_and_fails_on_drift(self):
        corr.check(REAL)
        with tempfile.TemporaryDirectory() as folder:
            for name in ("rail_structures.json", "rail_tracks.json"):
                shutil.copy2(os.path.join(REAL, name), os.path.join(folder, name))
            corr.check(folder)
            # Corrupt one stacked way back to flat 8.0 m and verify --check catches it.
            path = os.path.join(folder, "rail_tracks.json")
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            for w in data["ways"]:
                if w["way"] == "741259909":
                    corr.with_heights(w, [80] * (len(w["points"]) // 3))
            with open(path, "w", encoding="utf-8") as f:
                json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
                f.write("\n")
            with self.assertRaises(SystemExit):
                corr.check(folder)
            # Running main() repairs it back to identical bytes.
            corr.main(folder)
            corr.check(folder)
            with open(path, "rb") as a, open(os.path.join(REAL, "rail_tracks.json"), "rb") as b:
                self.assertEqual(a.read(), b.read())

    def test_five_circular_stacked_pairs_have_clearance_and_gentle_20m_grades(self):
        for label, upper_id, lower_id in CIRCULAR_STACKED_PAIRS:
            with self.subTest(label):
                upper = dup.Way(self.ways[upper_id])
                lower = dup.Way(self.ways[lower_id])
                overlap_m = 0.0
                for seg_len, x, y, h in upper.samples(2.0):
                    dist, other_h = lower.nearest(x, y)
                    if dist <= 2.0:
                        overlap_m += seg_len
                        self.assertGreaterEqual(h - other_h, 5.5, f"{label}: {h} vs {other_h}")
                        self.assertAlmostEqual(h - other_h, 7.0, delta=0.2)
                self.assertGreater(overlap_m, 60.0, f"{label} overlap too short")

        upper_chain = _chain_points(self.ways, ("492239305",) + corr.TO_DAPINGLIN)
        lower_chain = _chain_points(self.ways, ("198159370",) + corr.TO_INDUSTRIAL_PARK + ("492239303",))
        for name, chain in (("upper", upper_chain), ("lower", lower_chain)):
            grade20, delta20 = _max_sliding_grade(chain, window_m=20.0)
            _, delta8 = _max_sliding_grade(chain, window_m=8.0)
            self.assertLessEqual(grade20, 0.05, f"{name} 20 m grade {grade20:.4f}")
            self.assertLessEqual(delta20, 3.0, f"{name} 20 m jump {delta20:.2f} m")
            self.assertLessEqual(delta8, 3.0, f"{name} 8 m jump {delta8:.2f} m")

    def test_all_taiwan_viaducts_keep_20m_grade_and_jump_within_limits(self):
        checked = 0
        for raw in self.tracks_file["ways"]:
            if raw["kind"] != "b":
                continue
            checked += 1
            pts = _chain_points(self.ways, (raw["way"],))
            grade20, delta20 = _max_sliding_grade(pts, window_m=20.0)
            self.assertLessEqual(grade20, 0.06, f"way {raw['way']} 20 m grade {grade20:.4f}")
            self.assertLessEqual(delta20, 3.0, f"way {raw['way']} 20 m delta {delta20:.2f} m")
        self.assertGreater(checked, 1800)


if __name__ == "__main__":
    unittest.main()
