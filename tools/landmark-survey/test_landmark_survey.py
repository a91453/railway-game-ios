#!/usr/bin/env python3
"""Tests of survey.py and landmark_check.py without the network or an extract:

    uv run --with numpy python -I tools/landmark-survey/test_landmark_survey.py
"""

import io
import json
import math
import struct
import sys
import tempfile
import unittest
import zlib
from contextlib import redirect_stdout
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import landmark_check  # noqa: E402
import style_audit  # noqa: E402
import survey  # noqa: E402


def glb(path, triangles, colours=None, factors=None):
    """A GLB of `triangles` (n, 3, 3) in glTF axes, one material per colour index."""
    triangles = np.asarray(triangles, np.float32)
    colours = colours or [0] * len(triangles)
    blob, meshes, accessors, views, prims = b"", [], [], [], []
    for c in sorted(set(colours)):
        pts = triangles[[i for i, k in enumerate(colours) if k == c]].reshape(-1, 3)
        idx = np.arange(len(pts), dtype=np.uint32)
        for data, kind, typ in ((pts.tobytes(), 5126, "VEC3"), (idx.tobytes(), 5125, "SCALAR")):
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
            acc = {"bufferView": len(views) - 1, "componentType": kind, "count": len(pts), "type": typ}
            if typ == "VEC3":
                acc["min"], acc["max"] = pts.min(0).tolist(), pts.max(0).tolist()
            accessors.append(acc)
            blob += data
        prims.append({"attributes": {"POSITION": len(accessors) - 2}, "indices": len(accessors) - 1, "material": c})
    meshes.append({"primitives": prims})
    mat_count = max(colours) + 1
    gltf = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}],
            "meshes": meshes, "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}],
            "materials": [
                {"name": f"m{c}", "pbrMetallicRoughness": {
                    "baseColorFactor": list(factors[c]) if factors and c < len(factors) else [c / 10, 0.5, 0.5, 1]
                }}
                for c in range(mat_count)
            ]}
    text = json.dumps(gltf).encode()
    text += b" " * (-len(text) % 4)
    blob += b"\0" * (-len(blob) % 4)
    body = struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(blob), b"BIN\0") + blob
    Path(path).write_bytes(struct.pack("<4sII", b"glTF", 2, 12 + len(body)) + body)


def cuboid(L, W, H, lid=True):
    """A box L (x) × W × H standing on y = 0 in glTF axes (y up), faces out."""
    x, z = L / 2, W / 2
    v = {k: np.array(p, float) for k, p in {
        "a": (-x, 0, -z), "b": (x, 0, -z), "c": (x, 0, z), "d": (-x, 0, z),
        "e": (-x, H, -z), "f": (x, H, -z), "g": (x, H, z), "h": (-x, H, z)}.items()}
    quads = ["adcb", "abfe", "bcgf", "cdhg", "daeh"] + (["efgh"] if lid else [])
    tris = []
    for q in quads:
        p = [v[k] for k in q]
        n = np.cross(p[1] - p[0], p[2] - p[0])
        mid = sum(p) / 4 - np.array([0, H / 2, 0])
        if n @ mid < 0:
            p = p[::-1]
        tris += [[p[0], p[1], p[2]], [p[0], p[2], p[3]]]
    return np.array(tris)


def survey_for(L, W, height=None, estimate=False):
    ring = [[-L / 2, -W / 2], [L / 2, -W / 2], [L / 2, W / 2], [-L / 2, W / 2]]
    return {"footprint": {"ring": ring, "box": survey.box(np.array(ring)), "area": L * W},
            "height": {"value": height, "estimate": estimate, "source": "test"} if height else None}


class Check(unittest.TestCase):
    def run_check(self, tris, s=None, colours=None, extra=()):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "m.glb"
            glb(path, tris, colours)
            args = [str(path)]
            if s:
                Path(d, "s.json").write_text(json.dumps(s))
                args += ["--survey", str(Path(d) / "s.json")]
            return landmark_check.main(args + list(extra))

    def test_a_closed_box_of_the_surveyed_size_passes(self):
        self.assertEqual(self.run_check(cuboid(20, 12, 18), survey_for(20, 12, 18)), 0)

    def test_an_open_top_fails(self):
        # the back of the far walls shows from above: Pocket City's open shaft
        self.assertEqual(self.run_check(cuboid(20, 12, 18, lid=False), survey_for(20, 12, 18)), 1)

    def test_a_box_too_long_fails(self):
        self.assertEqual(self.run_check(cuboid(23, 12, 18), survey_for(20, 12, 18)), 1)

    def test_too_tall_fails_but_an_estimate_only_prints(self):
        self.assertEqual(self.run_check(cuboid(20, 12, 24), survey_for(20, 12, 18)), 1)
        self.assertEqual(self.run_check(cuboid(20, 12, 24), survey_for(20, 12, 18, estimate=True)), 0)

    def test_a_ground_plate_fails(self):
        plate = np.array([[[-30, 0, -30], [-30, 0, 30], [30, 0, 30]], [[-30, 0, -30], [30, 0, 30], [30, 0, -30]]], float)
        tris = np.concatenate([cuboid(20, 12, 18), plate])
        self.assertEqual(self.run_check(tris), 1)
        self.assertEqual(self.run_check(tris, extra=["--allow-ground-plate"]), 0)

    def test_two_colours_in_one_plane_fail(self):
        box = cuboid(20, 12, 18)
        lid = box[-2:].copy()
        tris = np.concatenate([box, lid[:, ::-1][:, [0, 2, 1]]])
        self.assertEqual(self.run_check(tris, colours=[0] * len(box) + [1, 1]), 1)


class Survey(unittest.TestCase):
    def test_box_of_a_turned_rectangle(self):
        t = math.radians(30)
        rot = np.array([[math.cos(t), -math.sin(t)], [math.sin(t), math.cos(t)]])
        ring = np.array([[-10, -4], [10, -4], [10, 4], [-10, 4]]) @ rot.T
        b = survey.box(ring)
        self.assertAlmostEqual(b["L"], 20, 2)
        self.assertAlmostEqual(b["W"], 8, 2)
        self.assertAlmostEqual(b["bearing"], 60, 1)

    def test_png_and_both_elevation_codes(self):
        rgb = np.array([[[0, 39, 16], [128, 0, 0]], [[255, 255, 156], [128, 0, 0]]], np.uint8)   # 100.00 m, no data, -1.00 m
        raw = b"".join(b"\x00" + bytes(r.reshape(-1)) for r in rgb)

        def chunk(kind, data):
            return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 2, 0, 0, 0)) + \
            chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
        h = survey.decode("dem5a_png", survey.png_rgb(png))
        self.assertAlmostEqual(h[0, 0], 100.0)
        self.assertTrue(math.isnan(h[0, 1]))
        self.assertAlmostEqual(h[1, 0], -1.0)
        self.assertAlmostEqual(survey.decode("terrarium", np.array([[[128, 10, 128]]]))[0, 0], 10.5)

    def test_picks_the_named_building_and_what_it_covers(self):
        lat, lon = 33.8845, 130.8741

        def square(cx, cy, half):
            dlat, dlon = 1 / 110574.0, 1 / (111320.0 * math.cos(math.radians(lat)))
            return [[lat + (cy + y) * dlat, lon + (cx + x) * dlon] for x, y in ((-half, -half), (half, -half), (half, half), (-half, half))]
        osm = {"lat": lat, "lon": lon, "read": "2026-11-26", "source": "test", "elements": [
            {"ref": "way/1", "type": "area", "tags": {"building": "yes", "name": "小倉城", "height": "18.8", "wikidata": "Q1"},
             "rings": [square(0, 0, 10)]},
            {"ref": "way/2", "type": "area", "tags": {"building": "yes"}, "rings": [square(2, 2, 2)]},
            {"ref": "way/3", "type": "area", "tags": {"building": "yes", "name": "庭園", "tourism": "museum"},
             "rings": [square(40, 0, 5)]},
            {"ref": "way/4", "type": "area", "tags": {"building:part": "yes", "height": "6"}, "rings": [square(0, 0, 9)]}]}
        with tempfile.TemporaryDirectory() as d:
            r = survey.survey(osm, lat, lon, None, "小倉", 200, "none", None, d)
            self.assertTrue(Path(d, "plan.svg").exists() and Path(d, "survey.md").exists())
        self.assertEqual(r["ref"], "way/1")
        self.assertAlmostEqual(r["footprint"]["box"]["L"], 20, 1)
        self.assertEqual(r["height"]["value"], 18.8)
        self.assertFalse(r["height"]["estimate"])
        self.assertEqual([c["ref"] for c in r["covers"]], ["way/2"])
        self.assertEqual([p["ref"] for p in r["parts"]], ["way/4"])
        self.assertEqual([f["ref"] for f in r["famous"]], ["way/3"])

    def _make_local_gsi_pmtiles(self, root_dir, lat, lon):
        jp_gsi_dir = HERE.parent / "jp-gsi"
        if str(jp_gsi_dir) not in sys.path:
            sys.path.insert(0, str(jp_gsi_dir))
        import optbv_query as oq
        import test_optbv_query as toq

        tx, ty = oq.latlon_to_tile(lat, lon, 16)

        def rect_px(cx, cy, hx, hy):
            # CW in tile pixel coords (+x right, +y down) = NW -> NE -> SE -> SW
            corners_local = [(cx - hx, cy + hy), (cx + hx, cy + hy), (cx + hx, cy - hy), (cx - hx, cy - hy)]
            return [toq._latlon_to_tile_px(*oq.local_to_latlon(x, y, lat, lon), 16, tx, ty) for x, y in corners_local]

        mvt = toq.build_synthetic_mvt([
            {
                "name": "BldA",
                "features": [
                    {"id": 101, "type": 3, "props": {"vt_code": 3102, "vt_lvorder": 0}, "geom": [rect_px(0, 0, 15, 8)]},
                    {"id": 102, "type": 3, "props": {"vt_code": 3111, "vt_lvorder": 0}, "geom": [rect_px(0, 20, 12, 4)]},
                ],
            },
            {
                "name": "RailTrCL",
                "features": [
                    {
                        "id": 201,
                        "type": 2,
                        "props": {"vt_code": 2842},
                        "geom": [[
                            toq._latlon_to_tile_px(*oq.local_to_latlon(-30, 20, lat, lon), 16, tx, ty),
                            toq._latlon_to_tile_px(*oq.local_to_latlon(30, 20, lat, lon), 16, tx, ty),
                        ]],
                    }
                ],
            },
            {
                "name": "RdEdg",
                "features": [
                    {
                        "id": 301,
                        "type": 2,
                        "props": {"vt_code": 2201},
                        "geom": [[
                            toq._latlon_to_tile_px(*oq.local_to_latlon(-30, -18, lat, lon), 16, tx, ty),
                            toq._latlon_to_tile_px(*oq.local_to_latlon(30, -18, lat, lon), 16, tx, ty),
                        ]],
                    }
                ],
            },
        ])
        return toq.build_synthetic_pmtiles(Path(root_dir) / "local_gsi.pmtiles", {(16, tx, ty): mvt})

    def test_gsi_optbv_standalone_and_overlay_offline(self):
        lat, lon = 33.5900, 130.4204
        with tempfile.TemporaryDirectory() as d:
            pm = self._make_local_gsi_pmtiles(d, lat, lon)
            out_standalone = Path(d) / "standalone"
            cache_dir = Path(d) / "cache"
            buf = io.StringIO()
            with redirect_stdout(buf):
                survey.main([
                    "--gsi-optbv",
                    "--optbv-source", str(pm),
                    "--optbv-cache", str(cache_dir),
                    "--lat", str(lat),
                    "--lon", str(lon),
                    "--name", "博多駅テスト",
                    "--radius", "120",
                    "--out", str(out_standalone),
                ])
            s_doc = json.loads((out_standalone / "survey.json").read_text(encoding="utf-8"))
            self.assertEqual(s_doc["name"], "博多駅テスト")
            self.assertAlmostEqual(s_doc["footprint"]["box"]["L"], 30.0, delta=1.5)
            self.assertAlmostEqual(s_doc["footprint"]["box"]["W"], 16.0, delta=1.5)
            self.assertIn("gsi_optbv", s_doc)
            self.assertEqual(len(s_doc["gsi_optbv"]["buildings"]), 1)
            self.assertEqual(len(s_doc["gsi_optbv"]["canopies"]), 1)
            self.assertEqual(len(s_doc["gsi_optbv"]["rail_tracks"]), 1)
            self.assertEqual(len(s_doc["gsi_optbv"]["road_edges"]), 1)
            svg_txt = (out_standalone / "plan.svg").read_text(encoding="utf-8")
            self.assertIn("国土地理院最適化ベクトルタイル", svg_txt)
            self.assertIn("RailTrCL", svg_txt)
            md_txt = (out_standalone / "survey.md").read_text(encoding="utf-8")
            self.assertIn("国土地理院最適化ベクトルタイル", md_txt)
            self.assertIn("無壁舎／車站雨棚", md_txt)

            # Combined mode: OSM slice + --gsi-optbv overlay
            dlat, dlon = 1 / 110574.0, 1 / (111320.0 * math.cos(math.radians(lat)))
            ring = [[lat + y * dlat, lon + x * dlon] for x, y in ((-15, -8), (15, -8), (15, 8), (-15, 8))]
            osm_slice = {
                "lat": lat, "lon": lon, "read": "2026-12-07", "source": "test",
                "elements": [{"ref": "way/99", "type": "area", "tags": {"building": "yes", "name": "博多駅"}, "rings": [ring]}],
            }
            out_combo = Path(d) / "combo"
            r_combo = survey.survey(
                osm_slice, lat, lon, None, "博多", 120, "none", None, str(out_combo),
                gsi_optbv=True, optbv_cache=str(cache_dir), optbv_source=str(pm),
            )
            self.assertEqual(r_combo["ref"], "way/99")
            self.assertEqual(len(r_combo["gsi_optbv"]["canopies"]), 1)
            self.assertEqual(len(r_combo["gsi_optbv"]["rail_tracks"]), 1)

            # Align helper offline check (no shapely required for outline extraction)
            align_dir = HERE.parent / "landmark-align"
            if str(align_dir) not in sys.path:
                sys.path.insert(0, str(align_dir))
            import align  # noqa: E402

            self.assertTrue(align.is_japan_map("fukuoka", [{"latitude": lat, "longitude": lon}]))
            self.assertFalse(align.is_japan_map("taiwan", [{"latitude": 25.04, "longitude": 121.51}]))
            gsi_outlines = align.read_gsi_optbv(
                [{"latitude": lat, "longitude": lon}], cache_dir=str(cache_dir), source=str(pm)
            )
            self.assertEqual(len(gsi_outlines), 2)
            self.assertTrue(all(o["id"].startswith("gsi:") for o in gsi_outlines))
            self.assertEqual(sum(1 for o in gsi_outlines if o["is_canopy"]), 1)


def _srgb_u8_to_linear(c):
    v = c / 255.0
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def _hex_to_linear_rgba(hx):
    r, g, b = style_audit.hex_to_rgb(hx)
    return [_srgb_u8_to_linear(r), _srgb_u8_to_linear(g), _srgb_u8_to_linear(b), 1.0]


class GamutCheck(unittest.TestCase):
    ARCHITECTURAL_SLOTS = ("7A93A6", "9E5846", "6D8E82", "DDD2BE", "4F5660", "B56A4C")

    def test_srgb_to_lab_references_and_architectural_slots(self):
        l0, a0, b0 = landmark_check.srgb_to_lab(0, 0, 0)
        self.assertAlmostEqual(l0, 0.0, places=2)
        self.assertAlmostEqual(math.hypot(a0, b0), 0.0, places=2)

        l1, a1, b1 = landmark_check.srgb_to_lab(255, 255, 255)
        self.assertAlmostEqual(l1, 100.0, places=2)
        self.assertLess(math.hypot(a1, b1), 0.05)

        for hx in self.ARCHITECTURAL_SLOTS:
            l_star, a_star, b_star = landmark_check.srgb_to_lab(*style_audit.hex_to_rgb(hx))
            c_star = math.hypot(a_star, b_star)
            self.assertGreaterEqual(l_star, 20.0, hx)
            self.assertLessEqual(l_star, 95.0, hx)
            self.assertLessEqual(c_star, 45.0, hx)

    def test_check_palette_gamut_building_bounds(self):
        ok_res = landmark_check.check_palette_gamut(list(self.ARCHITECTURAL_SLOTS), kind="building")
        self.assertTrue(ok_res["ok"], ok_res["violations"])
        self.assertEqual(ok_res["violations"], [])

        # Too dark (L* < 20), too bright (L* > 95), and neon high-chroma (C* > 45)
        bad_res = landmark_check.check_palette_gamut(
            [(0, 0, 0), (255, 255, 255), (255, 0, 0)],
            kind="building",
        )
        self.assertFalse(bad_res["ok"])
        self.assertEqual(len(bad_res["violations"]), 3)

    def test_check_palette_gamut_train_bounds(self):
        # Deep bogie (L* ~ 13) + saturated commuter red (C* ~ 69): fails building, passes train
        train_colors = [(30, 34, 38), (180, 30, 30)]
        self.assertFalse(landmark_check.check_palette_gamut(train_colors, kind="building")["ok"])
        train_ok = landmark_check.check_palette_gamut(train_colors, kind="train")
        self.assertTrue(train_ok["ok"], train_ok["violations"])

        # Pure black (L* < 12) and neon green (C* > 78) fail even train gamut
        train_bad = landmark_check.check_palette_gamut([(0, 0, 0), (0, 255, 0)], kind="train")
        self.assertFalse(train_bad["ok"])
        self.assertEqual(len(train_bad["violations"]), 2)

    def test_train_lamp_slots_are_exempt(self):
        # Decision 1164: the standard headlamp #FFF4D6 (L* 96.3) and tail lamp
        # #E0392C (C* 78.4) pass the train gamut and are not custom colours,
        # even with no custom colour allowed; a building still fails them, and
        # a colour one step off the headlamp is still held to the gamut.
        lamps = ["#FFF4D6", "#E0392C"]
        train = landmark_check.check_palette_gamut(lamps, kind="train", max_custom=0, palette_hexes={"C1272F"})
        self.assertTrue(train["ok"], train["violations"])
        self.assertEqual(train["custom_colors"], [])
        self.assertEqual([c["lamp"] for c in train["checked"]], ["Map3DTrainStyle.headlamp", "Map3DPalette.lantern"])
        self.assertFalse(landmark_check.check_palette_gamut(lamps, kind="building")["ok"])
        self.assertFalse(landmark_check.check_palette_gamut(["#FFF5D7"], kind="train")["ok"])

    def test_small_accent_threshold_is_configurable(self):
        # Warm yellow #FFC86B has L* ~ 83.8, C* ~ 54.1 (> 45, <= 60)
        accent = [{"name": "lamp", "rgb": "FFC86B", "share": 0.02}]
        warn_only = landmark_check.check_palette_gamut(accent, kind="building", accent_share=0.05)
        self.assertTrue(warn_only["ok"])
        self.assertEqual(len(warn_only["warnings"]), 1)

        strict = landmark_check.check_palette_gamut(accent, kind="building", accent_share=0.0)
        self.assertFalse(strict["ok"])

        extreme = [{"name": "neon", "rgb": (255, 0, 0), "share": 0.01}]
        self.assertFalse(landmark_check.check_palette_gamut(extreme, kind="building", accent_share=0.05)["ok"])

    def test_max_custom_colors_enforced_against_palette(self):
        palette = set(self.ARCHITECTURAL_SLOTS)
        # 1 palette colour + 2 custom muted colours passes max_custom=2
        two_custom = ["7A93A6", "818283", "919293"]
        res_ok = landmark_check.check_palette_gamut(two_custom, kind="building", max_custom=2, palette_hexes=palette)
        self.assertTrue(res_ok["ok"], res_ok["violations"])
        self.assertEqual(len(res_ok["custom_colors"]), 2)

        # 3 custom muted colours fails max_custom=2
        three_custom = ["7A93A6", "818283", "919293", "A1A2A3"]
        res_fail = landmark_check.check_palette_gamut(three_custom, kind="building", max_custom=2, palette_hexes=palette)
        self.assertFalse(res_fail["ok"])
        self.assertEqual(len(res_fail["custom_colors"]), 3)

    def test_cli_gamut_flag_is_opt_in_and_checks_glb(self):
        box = cuboid(20, 12, 18)
        s = survey_for(20, 12, 18)
        with tempfile.TemporaryDirectory() as d:
            s_path = Path(d) / "s.json"
            s_path.write_text(json.dumps(s))

            # Neon GLB: default CLI stays 100% backwards-compatible (passes), --check-gamut fails
            neon_glb = Path(d) / "neon.glb"
            glb(neon_glb, box, factors=[[1.0, 0.0, 0.0, 1.0]])
            with redirect_stdout(io.StringIO()):
                self.assertEqual(landmark_check.main([str(neon_glb), "--survey", str(s_path)]), 0)
                self.assertEqual(landmark_check.main([str(neon_glb), "--survey", str(s_path), "--check-gamut", "building"]), 1)

            # Muted palette GLB: passes --check-gamut building
            good_glb = Path(d) / "good.glb"
            glb(good_glb, box, factors=[_hex_to_linear_rgba("7A93A6")])
            with redirect_stdout(io.StringIO()):
                self.assertEqual(landmark_check.main([str(good_glb), "--survey", str(s_path), "--check-gamut", "building"]), 0)

            # Train red GLB: fails building, passes train
            train_glb = Path(d) / "train.glb"
            glb(train_glb, box, factors=[_hex_to_linear_rgba("B41E1E")])
            with redirect_stdout(io.StringIO()):
                self.assertEqual(landmark_check.main([str(train_glb), "--survey", str(s_path), "--check-gamut", "building"]), 1)
                self.assertEqual(landmark_check.main([str(train_glb), "--survey", str(s_path), "--check-gamut", "train"]), 0)

            # Two distinct non-palette custom colours fail --max-custom-colors 1
            custom_glb = Path(d) / "custom.glb"
            colours = [0] * (len(box) // 2) + [1] * (len(box) - len(box) // 2)
            glb(custom_glb, box, colours=colours, factors=[_hex_to_linear_rgba("636465"), _hex_to_linear_rgba("737475")])
            with redirect_stdout(io.StringIO()):
                self.assertEqual(
                    landmark_check.main([str(custom_glb), "--survey", str(s_path), "--check-gamut", "building", "--max-custom-colors", "1"]),
                    1,
                )
                self.assertEqual(
                    landmark_check.main([str(custom_glb), "--survey", str(s_path), "--check-gamut", "building", "--max-custom-colors", "2"]),
                    0,
                )


class StyleAudit(unittest.TestCase):
    def test_style_audit_repo_smoke_json_and_markdown(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = style_audit.main(["--json"])
        self.assertEqual(rc, 0)
        report = json.loads(buf.getvalue())
        self.assertGreater(report["files_scanned"], 100)
        self.assertGreater(report["palette"]["total_hexes"], 100)
        self.assertIn("cielab_outliers", report)
        self.assertIn("custom_rgb_files", report)
        self.assertIn("low_poly_near_meshes", report)
        # None of the 6 universal architectural slots should be flagged as palette outliers
        pal_outlier_hexes = {item["hex"] for item in report["palette"]["palette_swift_outliers"]}
        for hx in GamutCheck.ARCHITECTURAL_SLOTS:
            self.assertNotIn(hx, pal_outlier_hexes)

        md_buf = io.StringIO()
        with redirect_stdout(md_buf):
            rc_md = style_audit.main([])
        self.assertEqual(rc_md, 0)
        md = md_buf.getvalue()
        self.assertIn("# Map3D Style & Palette Audit", md)
        self.assertIn("Low-Poly Near-LOD Meshes", md)

    def test_style_audit_synthetic_repo(self):
        with tempfile.TemporaryDirectory() as d:
            src = Path(d) / "Sources" / "GamePresentation"
            (src / "Map3DKit").mkdir(parents=True)
            (src / "Map3DKit" / "Map3DPalette.swift").write_text(
                "public enum Map3DPalette {\n"
                "    public static let paneSky = Map3DColor.rgb(0x7A93A6)\n"
                "}\n",
                encoding="utf-8",
            )
            (src / "Map3DTestStation.swift").write_text(
                "enum Map3DTestStation {\n"
                "    static let neon = Map3DColor.rgb(0xFF0000)\n"
                "    static let ok = Map3DColor.rgb(0x7A93A6)\n"
                "}\n",
                encoding="utf-8",
            )
            (src / "Map3DTestTrain.swift").write_text(
                "enum Map3DTestTrain {\n"
                "    static let red = Map3DColor.rgb(0xB41E1E)\n"
                "}\n",
                encoding="utf-8",
            )
            (src / "Map3DTestLandmarkMesh.swift").write_text(
                "extension Map3DTestLandmark {\n"
                "    static let encoded: [String: String] = [\n"
                "        // 48 triangles.\n"
                '        "test-landmark": """\nAAAA\n""",\n'
                "        // 32 triangles.\n"
                '        "test-landmark-far": """\nAAAA\n""",\n'
                "    ]\n"
                "}\n",
                encoding="utf-8",
            )
            report = style_audit.audit_repo(Path(d), low_poly_threshold=120)
            self.assertEqual(report["files_scanned"], 4)
            self.assertEqual(report["palette"]["palette_swift_outliers"], [])
            self.assertEqual([(o["file"], o["hex"]) for o in report["cielab_outliers"]], [("Map3DTestStation.swift", "FF0000")])
            self.assertEqual(
                [(m["file"], m["mesh"], m["triangles"]) for m in report["low_poly_near_meshes"]],
                [("Map3DTestLandmarkMesh.swift", "test-landmark", 48)],
            )


if __name__ == "__main__":
    unittest.main()
