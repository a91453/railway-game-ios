#!/usr/bin/env python3
"""Pure-stdlib, 100% offline unit tests for tools/jp-gsi/optbv_query.py.

Generates synthetic PMTiles v3 + MVT v2.1 archives in memory / tempdir so
zero network requests are ever made.

Run:
    python3 -I -m unittest discover -s tools/jp-gsi -p "test_*.py" -v
"""

from __future__ import annotations

import gzip
import json
import math
import struct
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import optbv_query as oq  # noqa: E402


# --- Synthetic MVT v2.1 & PMTiles v3 builders (test fixtures) ------------------

def _varint_encode(v: int) -> bytes:
    if v < 0:
        v &= (1 << 64) - 1
    out = bytearray()
    while True:
        b = v & 0x7F
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def _zigzag_encode(v: int) -> int:
    return (v << 1) ^ (v >> 63)


def _pb_varint(field_num: int, val: int) -> bytes:
    return _varint_encode((field_num << 3) | 0) + _varint_encode(val)


def _pb_bytes(field_num: int, data: bytes) -> bytes:
    return _varint_encode((field_num << 3) | 2) + _varint_encode(len(data)) + data


def _pb_packed_varints(field_num: int, vals: list[int]) -> bytes:
    body = b"".join(_varint_encode(v) for v in vals)
    return _pb_bytes(field_num, body)


def _encode_mvt_value(val) -> bytes:
    if isinstance(val, bool):
        return _pb_varint(7, 1 if val else 0)
    if isinstance(val, int):
        return _pb_varint(4, val)
    if isinstance(val, float):
        return _varint_encode((3 << 3) | 1) + struct.pack("<d", val)
    return _pb_bytes(1, str(val).encode("utf-8"))


def _encode_geom(gtype: int, geom) -> list[int]:
    """Encode tile-coord geometry into MVT v2.1 command integers."""
    cmds: list[int] = []
    cx = cy = 0

    def move_to(pts: list[tuple[int, int]]) -> None:
        nonlocal cx, cy
        cmds.append((len(pts) << 3) | 1)
        for x, y in pts:
            cmds.append(_zigzag_encode(x - cx))
            cmds.append(_zigzag_encode(y - cy))
            cx, cy = x, y

    def line_to(pts: list[tuple[int, int]]) -> None:
        nonlocal cx, cy
        if not pts:
            return
        cmds.append((len(pts) << 3) | 2)
        for x, y in pts:
            cmds.append(_zigzag_encode(x - cx))
            cmds.append(_zigzag_encode(y - cy))
            cx, cy = x, y

    if gtype == 1:  # Point(s)
        move_to(geom)
    elif gtype == 2:  # LineString(s)
        for line in geom:
            move_to([line[0]])
            line_to(line[1:])
    elif gtype == 3:  # Polygon rings (list of rings)
        for ring in geom:
            move_to([ring[0]])
            line_to(ring[1:])
            cmds.append((1 << 3) | 7)  # ClosePath
    return cmds


def build_synthetic_mvt(layers_spec: list[dict], extent: int = 4096) -> bytes:
    """Encode layers_spec = [{'name': str, 'features': [{'id', 'type', 'props', 'geom'}]}] -> MVT bytes."""
    tile_parts: list[bytes] = []
    for lspec in layers_spec:
        keys: list[str] = []
        key_idx: dict[str, int] = {}
        vals: list = []
        val_idx: dict[tuple[type, object], int] = {}
        feat_blobs: list[bytes] = []

        for f in lspec["features"]:
            tags: list[int] = []
            for k, v in f.get("props", {}).items():
                if k not in key_idx:
                    key_idx[k] = len(keys)
                    keys.append(k)
                vk = (type(v), v)
                if vk not in val_idx:
                    val_idx[vk] = len(vals)
                    vals.append(v)
                tags.extend([key_idx[k], val_idx[vk]])
            gtype = f["type"]
            cmds = _encode_geom(gtype, f["geom"])
            fbody = bytearray()
            if f.get("id") is not None:
                fbody += _pb_varint(1, f["id"])
            if tags:
                fbody += _pb_packed_varints(2, tags)
            fbody += _pb_varint(3, gtype)
            fbody += _pb_packed_varints(4, cmds)
            feat_blobs.append(bytes(fbody))

        lbody = bytearray()
        lbody += _pb_varint(15, 2)  # version 2
        lbody += _pb_bytes(1, lspec["name"].encode("utf-8"))
        for fb in feat_blobs:
            lbody += _pb_bytes(2, fb)
        for k in keys:
            lbody += _pb_bytes(3, k.encode("utf-8"))
        for v in vals:
            lbody += _pb_bytes(4, _encode_mvt_value(v))
        lbody += _pb_varint(5, extent)
        tile_parts.append(_pb_bytes(3, bytes(lbody)))
    return b"".join(tile_parts)


def _encode_pmtiles_dir(entries: list[tuple[int, int, int, int]]) -> bytes:
    """Encode [(tile_id, offset, length, run_length)] into PMTiles v3 directory bytes."""
    out = bytearray()
    out += _varint_encode(len(entries))
    last_id = 0
    for tid, _, _, _ in entries:
        out += _varint_encode(tid - last_id)
        last_id = tid
    for _, _, _, rl in entries:
        out += _varint_encode(rl)
    for _, _, ln, _ in entries:
        out += _varint_encode(ln)
    for i, (_, off, ln, _) in enumerate(entries):
        if i > 0 and off == entries[i - 1][1] + entries[i - 1][2]:
            out += _varint_encode(0)
        else:
            out += _varint_encode(off + 1)
    return bytes(out)


def build_synthetic_pmtiles(
    path: Path,
    tiles: dict[tuple[int, int, int], bytes],
    *,
    use_leaf_dir: bool = False,
    metadata: dict | None = None,
) -> Path:
    """Write a valid PMTiles v3 archive with gzip-compressed directories & MVT tiles."""
    sorted_items = sorted((oq.zxy_to_tileid(z, x, y), z, raw) for (z, x, y), raw in tiles.items())
    tile_data = bytearray()
    tile_entries: list[tuple[int, int, int, int]] = []
    min_z = min(z for _, z, _ in sorted_items) if sorted_items else 0
    max_z = max(z for _, z, _ in sorted_items) if sorted_items else 16
    for tid, _z, raw in sorted_items:
        gz = gzip.compress(raw)
        off = len(tile_data)
        tile_data += gz
        tile_entries.append((tid, off, len(gz), 1))

    if use_leaf_dir and tile_entries:
        leaf_raw = gzip.compress(_encode_pmtiles_dir(tile_entries))
        root_entries = [(tile_entries[0][0], 0, len(leaf_raw), 0)]
        root_raw = gzip.compress(_encode_pmtiles_dir(root_entries))
    else:
        leaf_raw = b""
        root_raw = gzip.compress(_encode_pmtiles_dir(tile_entries))

    meta_raw = gzip.compress(json.dumps(metadata or {"name": "synthetic"}).encode("utf-8"))

    root_off = 127
    meta_off = root_off + len(root_raw)
    leaf_off = meta_off + len(meta_raw)
    data_off = leaf_off + len(leaf_raw)

    header = bytearray(b"PMTiles")
    header += struct.pack(
        "<BQQQQQQQQQQQBBBBBBiiiiBii",
        3,  # version
        root_off,
        len(root_raw),
        meta_off,
        len(meta_raw),
        leaf_off,
        len(leaf_raw),
        data_off,
        len(tile_data),
        len(tile_entries),
        len(tile_entries),
        len(tile_entries),
        1,  # clustered
        2,  # internal_compression = gzip
        2,  # tile_compression = gzip
        1,  # tile_type = mvt
        min_z,
        max_z,
        int(129.0 * 1e7),
        int(31.0 * 1e7),
        int(132.0 * 1e7),
        int(35.0 * 1e7),
        min_z,
        int(130.42 * 1e7),
        int(33.59 * 1e7),
    )
    assert len(header) == 127
    path.write_bytes(bytes(header) + root_raw + meta_raw + leaf_raw + bytes(tile_data))
    return path


def _latlon_to_tile_px(lat: float, lon: float, z: int, tx: int, ty: int, extent: int = 4096) -> tuple[int, int]:
    n = 1 << z
    px = round(((lon + 180.0) / 360.0 * n - tx) * extent)
    y_norm = (1.0 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2.0 * n
    py = round((y_norm - ty) * extent)
    return int(px), int(py)


# --- Unit Tests ----------------------------------------------------------------

class HilbertAndCoordsTests(unittest.TestCase):
    def test_hilbert_roundtrip_all_z0_to_z5(self):
        seen = set()
        for z in range(6):
            n = 1 << z
            for x in range(n):
                for y in range(n):
                    tid = oq.zxy_to_tileid(z, x, y)
                    self.assertNotIn(tid, seen)
                    seen.add(tid)
                    self.assertEqual(oq.tileid_to_zxy(tid), (z, x, y))

    def test_hakata_z16_tileid_matches_gsi_spec(self):
        tx, ty = oq.latlon_to_tile(33.5900, 130.4204, 16)
        self.assertEqual((tx, ty), (56510, 26269))
        tid = oq.zxy_to_tileid(16, tx, ty)
        self.assertEqual(tid, 4878205954)
        self.assertEqual(oq.tileid_to_zxy(tid), (16, 56510, 26269))

    def test_local_coord_roundtrip(self):
        lat0, lon0 = 33.5900, 130.4204
        xe, yn = oq.latlon_to_local(33.5909, 130.4215, lat0, lon0)
        lat2, lon2 = oq.local_to_latlon(xe, yn, lat0, lon0)
        self.assertAlmostEqual(lat2, 33.5909, places=6)
        self.assertAlmostEqual(lon2, 130.4215, places=6)


class PMTilesAndMVTTests(unittest.TestCase):
    def _make_sample_mvt(self) -> bytes:
        # CW outer ring (positive area in +x right, +y down tile coords)
        outer = [(1000, 1000), (1400, 1000), (1400, 1400), (1000, 1400)]
        # CCW hole ring (negative area in tile coords)
        hole = [(1100, 1100), (1100, 1300), (1300, 1300), (1300, 1100)]
        canopy = [(1600, 1000), (2000, 1000), (2000, 1200), (1600, 1200)]

        return build_synthetic_mvt([
            {
                "name": "BldA",
                "features": [
                    {"id": 1, "type": 3, "props": {"vt_code": 3102, "vt_lvorder": 0}, "geom": [outer, hole]},
                    {"id": 2, "type": 3, "props": {"vt_code": 3111, "vt_lvorder": 0}, "geom": [canopy]},
                ],
            },
            {
                "name": "RailCL",
                "features": [
                    {
                        "id": 10,
                        "type": 2,
                        "props": {
                            "vt_code": 8201,
                            "vt_railstate": "橋・高架",
                            "vt_sngldbl": "複線以上",
                            "vt_rtcode": "JR",
                            "vt_lvorder": 1,
                        },
                        "geom": [[(1000, 2000), (3000, 2000)]],
                    }
                ],
            },
            {
                "name": "RailTrCL",
                "features": [
                    {"id": 20, "type": 2, "props": {"vt_code": 2842}, "geom": [[(1000, 2020), (3000, 2020)]]},
                    {"id": 21, "type": 2, "props": {"vt_code": 2801}, "geom": [[(1000, 2060), (3000, 2060)]]},
                ],
            },
            {
                "name": "RdCL",
                "features": [
                    {
                        "id": 30,
                        "type": 2,
                        "props": {
                            "vt_code": 2703,
                            "vt_width": 1235,
                            "vt_rnkwidth": "5.5m-13m未満",
                            "vt_rdctg": "国道",
                            "vt_lvorder": 1,
                        },
                        "geom": [[(500, 2500), (3500, 2500)]],
                    }
                ],
            },
            {
                "name": "RdEdg",
                "features": [
                    {"id": 40, "type": 2, "props": {"vt_code": 2201}, "geom": [[(500, 2450), (3500, 2450)]]},
                ],
            },
            {
                "name": "Anno",
                "features": [
                    {"id": 50, "type": 1, "props": {"vt_code": 100, "vt_text": "博多駅"}, "geom": [(2048, 2048)]},
                ],
            },
        ])

    def test_mvt_decode_point_linestring_polygon_with_hole(self):
        raw = self._make_sample_mvt()
        dec = oq.decode_mvt(raw)
        self.assertEqual(set(dec.keys()), {"BldA", "RailCL", "RailTrCL", "RdCL", "RdEdg", "Anno"})

        # Point
        anno = dec["Anno"]["features"][0]
        self.assertEqual(anno["type"], "Point")
        self.assertEqual(anno["geometry"], [(2048, 2048)])
        self.assertEqual(anno["properties"]["vt_text"], "博多駅")

        # Polygon with exterior + hole
        bld0 = dec["BldA"]["features"][0]
        self.assertEqual(bld0["type"], "Polygon")
        self.assertEqual(len(bld0["geometry"]), 1)
        self.assertEqual(len(bld0["geometry"][0]["outer"]), 4)
        self.assertEqual(len(bld0["geometry"][0]["holes"]), 1)
        self.assertEqual(len(bld0["geometry"][0]["holes"][0]), 4)

        # Layer filtering skips unwanted layers
        only_rd = oq.decode_mvt(raw, layers={"RdCL"})
        self.assertEqual(list(only_rd.keys()), ["RdCL"])

    def test_pmtiles_root_leaf_and_disk_cache_offline(self):
        lat, lon = 33.5900, 130.4204
        tx, ty = oq.latlon_to_tile(lat, lon, 16)
        raw = self._make_sample_mvt()

        for use_leaf in (False, True):
            with tempfile.TemporaryDirectory() as td:
                pm_path = build_synthetic_pmtiles(Path(td) / "syn.pmtiles", {(16, tx, ty): raw}, use_leaf_dir=use_leaf)
                cache_dir = Path(td) / "cache"

                # First run reads local PMTiles and populates cache
                res1 = oq.query_area(
                    lat,
                    lon,
                    300.0,
                    layers=("BldA", "RailCL", "RailTrCL", "RdCL", "RdEdg", "Anno"),
                    source=pm_path,
                    cache_dir=cache_dir,
                )
                self.assertEqual(res1["summary"]["BldA"]["count"], 2)
                self.assertEqual(res1["summary"]["BldA"]["canopy_count"], 1)
                self.assertEqual(res1["summary"]["RailCL"]["by_railstate"]["橋・高架"], 1)
                self.assertEqual(res1["summary"]["RailTrCL"]["by_rail_class"]["shinkansen"], 1)
                self.assertEqual(res1["summary"]["RailTrCL"]["by_rail_class"]["conventional"], 1)

                # Verify vt_width cm -> m conversion and bridge vt_code=2703
                rd_sem = res1["layers"]["RdCL"][0]["semantic"]
                self.assertEqual(rd_sem["width_cm"], 1235)
                self.assertAlmostEqual(rd_sem["width_m"], 12.35, places=2)
                self.assertEqual(rd_sem["structure_kind"], "bridge")

                # Cache contains z16_x_y.mvt
                self.assertTrue((cache_dir / f"z16_{tx}_{ty}.mvt").is_file())
                self.assertTrue((cache_dir / "header.bin").is_file())

                # Second run: hits disk cache directly for the tile
                with oq.PMTilesReader(source=pm_path, cache_dir=cache_dir) as r2:
                    tile_bytes = r2.get_tile(16, tx, ty)
                    self.assertEqual(tile_bytes, raw)
                    self.assertEqual(r2.stats["file_reads"], 0)
                    self.assertEqual(r2.stats["http_requests"], 0)
                    self.assertEqual(r2.stats["cache_hits"], 1)
                    # Absent tile returns None cleanly
                    self.assertIsNone(r2.get_tile(16, tx + 5, ty + 5))

                # SVG rendering check
                svg_path = Path(td) / "out.svg"
                svg_text = oq.render_svg(res1, out_path=svg_path, title="Test Station")
                self.assertTrue(svg_path.is_file())
                self.assertIn("<svg ", svg_text)
                self.assertIn("10 m", svg_text)
                self.assertIn("N↑", svg_text)
                self.assertIn("BldA 3111/3112 雨棚", svg_text)
                self.assertIn("国土地理院最適化ベクトルタイル", svg_text)

                # Building outline extractor for align.py / survey.py
                outlines = oq.extract_building_outlines(lat, lon, 300.0, source=pm_path, cache_dir=cache_dir)
                self.assertEqual(len(outlines), 2)
                self.assertEqual(sum(1 for o in outlines if o["is_canopy"]), 1)
                self.assertEqual(len(outlines[0]["rings"][0]["holes"]), 1)


class AuditLogicTests(unittest.TestCase):
    def test_audit_rail_detects_structure_mismatch_and_offset(self):
        # Build a synthetic track at Hakata tile (56510, 26269):
        # Segment A (west): matches GSI RailCL (bridge) -> OK
        # Segment B (middle): game says surface, GSI says 橋・高架 -> state mismatch
        # Segment C (east): shifted 35 m north from GSI RailCL -> offset outlier
        tx, ty = 56510, 26269
        p0 = oq.tile_pixel_to_latlon(16, tx, ty, 600, 2000)
        p1 = oq.tile_pixel_to_latlon(16, tx, ty, 1800, 2000)
        p2 = oq.tile_pixel_to_latlon(16, tx, ty, 3000, 2000)
        p3_shifted = oq.tile_pixel_to_latlon(16, tx, ty, 3600, 1700)  # ~35 m north

        gsi_mvt = build_synthetic_mvt([
            {
                "name": "RailCL",
                "features": [
                    {
                        "id": 1,
                        "type": 2,
                        "props": {"vt_code": 8201, "vt_railstate": "橋・高架", "vt_sngldbl": "複線以上", "vt_rtcode": "JR"},
                        "geom": [[(500, 2000), (3700, 2000)]],
                    }
                ],
            }
        ])

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            pm_path = build_synthetic_pmtiles(root / "gsi.pmtiles", {(16, tx, ty): gsi_mvt})
            mp = root / "mappack"
            mp.mkdir()
            (mp / "track_lines.geojson").write_text(
                json.dumps({
                    "type": "FeatureCollection",
                    "features": [
                        {
                            "type": "Feature",
                            "properties": {"sys": "jrkyushu", "id": "T1", "lineKey": "jrkyushu|T1", "name": "測試線"},
                            "geometry": {
                                "type": "LineString",
                                "coordinates": [
                                    [p0[1], p0[0]],
                                    [p1[1], p1[0]],
                                    [p2[1], p2[0]],
                                    [p3_shifted[1], p3_shifted[0]],
                                ],
                            },
                        }
                    ],
                }),
                encoding="utf-8",
            )
            # Only p0..p1 is marked bridge in game; p1..p2 is surface -> mismatch!
            (mp / "rail_structures.json").write_text(
                json.dumps({
                    "structures": [
                        {"way": 1001, "system": "jrkyushu", "kind": "bridge", "points": [[p0[1], p0[0]], [p1[1], p1[0]]]}
                    ]
                }),
                encoding="utf-8",
            )

            rep = oq.audit_rail(mp, source=pm_path, sample_step_m=40.0, offset_threshold_m=15.0)
            self.assertEqual(len(rep["lines"]), 1)
            self.assertGreaterEqual(len(rep["state_mismatch_candidates"]), 1)
            self.assertEqual(rep["state_mismatch_candidates"][0]["game_state"], "surface")
            self.assertEqual(rep["state_mismatch_candidates"][0]["gsi_railstate"], "橋・高架")
            self.assertGreaterEqual(len(rep["offset_outlier_candidates"]), 1)
            self.assertGreater(rep["offset_outlier_candidates"][0]["max_offset_m"], 15.0)

            md = oq.format_audit_rail_markdown(rep)
            self.assertIn("jrkyushu|T1", md)
            self.assertIn("橋・高架", md)

    def test_audit_roads_detects_width_anomaly_and_brunnel_diff(self):
        lat0, lon0 = 33.5900, 130.4204
        b_tx, b_ty = oq.latlon_to_tile(lat0, lon0, 14)
        g_tx, g_ty = oq.latlon_to_tile(lat0, lon0, 16)

        # Build an east-west road right across (lat0, lon0)
        ll_a = oq.local_to_latlon(-60.0, 0.0, lat0, lon0)
        ll_b = oq.local_to_latlon(60.0, 0.0, lat0, lon0)

        base_mvt = build_synthetic_mvt([
            {
                "name": "transportation",
                "features": [
                    {
                        "id": 1,
                        "type": 2,
                        "props": {"class": "minor", "brunnel": "surface", "layer": 0},
                        "geom": [[
                            _latlon_to_tile_px(ll_a[0], ll_a[1], 14, b_tx, b_ty),
                            _latlon_to_tile_px(ll_b[0], ll_b[1], 14, b_tx, b_ty),
                        ]],
                    }
                ],
            }
        ])
        gsi_mvt = build_synthetic_mvt([
            {
                "name": "RdCL",
                "features": [
                    {
                        "id": 2,
                        "type": 2,
                        "props": {
                            "vt_code": 2703,  # bridge
                            "vt_width": 2895,  # 28.95 m -> exceeds minor max 15 m!
                            "vt_rnkwidth": "19.5m以上",
                            "vt_rdctg": "国道",
                            "vt_lvorder": 1,
                        },
                        "geom": [[
                            _latlon_to_tile_px(ll_a[0], ll_a[1], 16, g_tx, g_ty),
                            _latlon_to_tile_px(ll_b[0], ll_b[1], 16, g_tx, g_ty),
                        ]],
                    }
                ],
            }
        ])

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            mp = root / "mappack"
            mp.mkdir()
            build_synthetic_pmtiles(mp / "basemap.pmtiles", {(14, b_tx, b_ty): base_mvt})
            gsi_pm = build_synthetic_pmtiles(root / "gsi.pmtiles", {(16, g_tx, g_ty): gsi_mvt})

            rep = oq.audit_roads(mp, hubs=[f"test:{lat0},{lon0}"], radius_m=120.0, source=gsi_pm)
            self.assertEqual(rep["hubs"][0]["matched_segments"], 1)
            self.assertEqual(rep["hubs"][0]["width_anomalies"], 1)
            self.assertEqual(rep["hubs"][0]["brunnel_mismatches"], 1)
            self.assertAlmostEqual(rep["global_by_class"]["minor"]["median_m"], 28.95, places=2)

            md = oq.format_audit_roads_markdown(rep)
            self.assertIn("28.95", md)
            self.assertIn("bridge", md)


if __name__ == "__main__":
    unittest.main()
