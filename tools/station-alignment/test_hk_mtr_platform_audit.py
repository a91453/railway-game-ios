#!/usr/bin/env python3
"""Unit and offline end-to-end gate tests for hk_mtr_platform_audit.py (decision 2486, PR-0).

    python3 -I -m unittest discover -s tools/station-alignment -p 'test_hk_mtr*.py' -v

Strictly offline: never makes any network call.
"""

from __future__ import annotations

import contextlib
import copy
import io
import json
import pathlib
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import hk_mtr_platform_audit as audit  # noqa: E402


class TestHkMtrPackExtractionAndVariants(unittest.TestCase):
    def test_extracts_all_12_lines_122_stops_97_unique_stations(self) -> None:
        report, errors = audit.build_audit_report(audit.ROOT)
        self.assertEqual(errors, [])
        summary = report["summary"]
        self.assertEqual(summary["lineCount"], 12)
        self.assertEqual(summary["stationStopCount"], 122)
        self.assertEqual(summary["uniqueStationCount"], 97)
        self.assertEqual(len(report["stops"]), 122)
        self.assertEqual(
            summary["onSaleLineIds"],
            ["AEL", "DRL", "EAL_LMC", "SIL", "TCL", "TKL_LHP"],
        )
        self.assertEqual(summary["onSaleStopCount"], 24)
        self.assertEqual(
            summary["notOnSaleLineIds"],
            ["EAL", "ISL", "KTL", "TKL", "TML", "TWL"],
        )
        self.assertEqual(summary["realPlatformsHkEntryCount"], 15)

        per_line_counts: dict[str, int] = {}
        for row in report["stops"]:
            per_line_counts[row["lineId"]] = per_line_counts.get(row["lineId"], 0) + 1
        self.assertEqual(
            per_line_counts,
            {
                "AEL": 5,
                "TCL": 8,
                "TML": 27,
                "EAL": 14,
                "EAL_LMC": 2,
                "TWL": 16,
                "ISL": 17,
                "KTL": 17,
                "TKL": 7,
                "TKL_LHP": 2,
                "SIL": 5,
                "DRL": 2,
            },
        )

    def test_canonical_variant_chars_preserved_in_pack(self) -> None:
        hkmtr = audit.read_json(audit.ROOT / audit.HKMTR_REL)
        self.assertEqual(audit.validate_pack_variant_chars(hkmtr["lines"]), [])

        by_key = {
            (line["id"], st["name"]): st
            for line in hkmtr["lines"]
            for st in line["stations"]
        }
        # 茘景 (U+8318), 茘枝角 (U+8318), 炮台山 (U+70AE)
        self.assertIn(("TCL", "\u8318\u666f"), by_key)
        self.assertIn(("TWL", "\u8318\u679d\u89d2"), by_key)
        self.assertIn(("TWL", "\u8318\u666f"), by_key)
        self.assertIn(("ISL", "\u70ae\u53f0\u5c71"), by_key)
        self.assertEqual(audit.format_codepoints("\u8318\u666f"), ["U+8318", "U+666F"])

    def test_variant_char_guard_rejects_u8354_and_u7832(self) -> None:
        hkmtr = audit.read_json(audit.ROOT / audit.HKMTR_REL)
        pack_stops = {line["id"]: [s["name"] for s in line["stations"]] for line in hkmtr["lines"]}

        # Deliberately pass 荔景 (U+8354) instead of 茘景 (U+8318) -> MUST fail!
        errors_lai_king = audit.validate_station_names_against_pack(
            {"TCL": ["\u8354\u666f"]}, pack_stops, "test-override"
        )
        self.assertEqual(len(errors_lai_king), 1)
        self.assertIn("U+8354", errors_lai_king[0])
        self.assertIn("U+8318", errors_lai_king[0])
        self.assertIn("variant character mismatch", errors_lai_king[0])

        # Deliberately pass 荔枝角 (U+8354) on TWL -> MUST fail!
        errors_lck = audit.validate_station_names_against_pack(
            {"TWL": ["\u8354\u679d\u89d2"]}, pack_stops, "test-override"
        )
        self.assertEqual(len(errors_lck), 1)
        self.assertIn("U+8354", errors_lck[0])
        self.assertIn("U+8318", errors_lck[0])

        # Deliberately pass 砲台山 (U+7832) instead of 炮台山 (U+70AE) -> MUST fail!
        errors_fortress = audit.validate_station_names_against_pack(
            {"ISL": ["\u7832\u53f0\u5c71"]}, pack_stops, "test-override"
        )
        self.assertEqual(len(errors_fortress), 1)
        self.assertIn("U+7832", errors_fortress[0])
        self.assertIn("U+70AE", errors_fortress[0])

        # Canonical 茘景 (U+8318) and 炮台山 (U+70AE) MUST pass!
        self.assertEqual(
            audit.validate_station_names_against_pack(
                {"TCL": ["\u8318\u666f"], "TWL": ["\u8318\u679d\u89d2", "\u8318\u666f"], "ISL": ["\u70ae\u53f0\u5c71"]},
                pack_stops,
                "test-override",
            ),
            [],
        )

    def test_pack_variant_guard_detects_mutated_pack_character(self) -> None:
        hkmtr = audit.read_json(audit.ROOT / audit.HKMTR_REL)
        mutated = copy.deepcopy(hkmtr["lines"])
        for line in mutated:
            if line["id"] == "TCL":
                for st in line["stations"]:
                    if st["name"] == "\u8318\u666f":
                        st["name"] = "\u8354\u666f"
        errors = audit.validate_pack_variant_chars(mutated)
        self.assertTrue(any("U+8354" in e for e in errors), errors)
        self.assertTrue(any("missing canonical variant stop TCL|\u8318\u666f" in e for e in errors), errors)


class TestSwiftKotlinParityParsers(unittest.TestCase):
    def test_real_swift_and_kotlin_island_stations_match_1_to_1(self) -> None:
        swift_src = (audit.ROOT / audit.SWIFT_ACQUISITION_REL).read_text(encoding="utf-8")
        kotlin_src = (audit.ROOT / audit.KOTLIN_ACQUISITION_REL).read_text(encoding="utf-8")

        swift_map = audit.parse_swift_hkmtr_island_stations(swift_src)
        kotlin_map = audit.parse_kotlin_hkmtr_island_stations(kotlin_src)

        self.assertEqual(audit.compare_swift_kotlin_island_stations(swift_map, kotlin_map), [])
        self.assertEqual(
            swift_map,
            {
                "TCL": ["香港", "九龍", "奧運", "東涌"],
                "SIL": ["金鐘", "利東", "黃竹坑", "海怡半島"],
                "EAL_LMC": ["落馬洲"],
                "TKL_LHP": ["將軍澳", "康城"],
            },
        )

    def test_detects_single_side_station_drift_between_swift_and_kotlin(self) -> None:
        swift_src = (audit.ROOT / audit.SWIFT_ACQUISITION_REL).read_text(encoding="utf-8")
        kotlin_src = (audit.ROOT / audit.KOTLIN_ACQUISITION_REL).read_text(encoding="utf-8")

        # Simulate Kotlin dropping "東涌" from TCL
        mutated_kotlin = kotlin_src.replace(
            'network == "TCL" -> listOf("香港", "九龍", "奧運", "東涌")',
            'network == "TCL" -> listOf("香港", "九龍", "奧運")',
        )
        self.assertNotEqual(mutated_kotlin, kotlin_src)
        swift_map = audit.parse_swift_hkmtr_island_stations(swift_src)
        kotlin_map = audit.parse_kotlin_hkmtr_island_stations(mutated_kotlin)
        drift = audit.compare_swift_kotlin_island_stations(swift_map, kotlin_map)
        self.assertEqual(len(drift), 1)
        self.assertIn("TCL", drift[0])

        # Simulate Swift dropping an entire network branch (EAL_LMC)
        mutated_swift = swift_src.replace('case "EAL_LMC": ["落馬洲"]', "")
        self.assertNotEqual(mutated_swift, swift_src)
        swift_missing = audit.parse_swift_hkmtr_island_stations(mutated_swift)
        kotlin_orig = audit.parse_kotlin_hkmtr_island_stations(kotlin_src)
        drift2 = audit.compare_swift_kotlin_island_stations(swift_missing, kotlin_orig)
        self.assertEqual(len(drift2), 1)
        self.assertIn("EAL_LMC", drift2[0])

    def test_real_swift_and_kotlin_overseas_lanes_match_1_to_1_and_detect_drift(self) -> None:
        swift_src = (audit.ROOT / audit.SWIFT_OVERSEAS_MAPS_REL).read_text(encoding="utf-8")
        kotlin_src = (audit.ROOT / audit.KOTLIN_OVERSEAS_MAPS_REL).read_text(encoding="utf-8")

        swift_lanes = audit.parse_swift_hkmtr_overseas_lanes(swift_src)
        kotlin_lanes = audit.parse_kotlin_hkmtr_overseas_lanes(kotlin_src)
        self.assertEqual(audit.compare_swift_kotlin_overseas_lanes(swift_lanes, kotlin_lanes), [])
        self.assertEqual(
            swift_lanes,
            {
                "hkmtr:AEL": {"beside": "hkmtr:TCL", "offsetM": 25.0, "sharesIslands": True},
                "hkmtr:DRL": {"beside": "hkmtr:TCL", "offsetM": -45.0, "sharesIslands": True},
            },
        )

        # Simulate drift on sharesIslands
        mutated_lanes = copy.deepcopy(kotlin_lanes)
        mutated_lanes["hkmtr:AEL"]["sharesIslands"] = False
        drift = audit.compare_swift_kotlin_overseas_lanes(swift_lanes, mutated_lanes)
        self.assertEqual(len(drift), 1)
        self.assertIn("hkmtr:AEL", drift[0])


class TestGeometrySideClassification(unittest.TestCase):
    def test_eastbound_track_left_right_both_and_center(self) -> None:
        track = [(0.0, 0.0), (100.0, 0.0)]

        # North of an eastbound track is LEFT (+y)
        left = audit.classify_segment_endpoints_side(track, (20.0, 6.0), (80.0, 6.0))
        self.assertEqual(left["side"], "left")
        self.assertAlmostEqual(left["lengthM"], 60.0)
        self.assertGreater(left["midpointOffsetM"], 5.9)

        # South of an eastbound track is RIGHT (-y)
        right = audit.classify_segment_endpoints_side(track, (20.0, -5.5), (80.0, -5.5))
        self.assertEqual(right["side"], "right")
        self.assertLess(right["midpointOffsetM"], -5.4)

        # Endpoints straddling opposite sides -> BOTH
        both = audit.classify_segment_endpoints_side(track, (20.0, 5.0), (80.0, -5.0))
        self.assertEqual(both["side"], "both")
        self.assertGreater(both["end1OffsetM"], 0.0)
        self.assertLess(both["end2OffsetM"], 0.0)

        # Endpoints within center tolerance -> CENTER
        center = audit.classify_segment_endpoints_side(track, (20.0, 0.5), (80.0, -0.5))
        self.assertEqual(center["side"], "center")

    def test_northbound_track_rotation_invariance(self) -> None:
        track = [(0.0, 0.0), (0.0, 100.0)]
        # West (-x) is LEFT of heading North; East (+x) is RIGHT.
        left = audit.classify_segment_endpoints_side(track, (-4.0, 20.0), (-4.0, 80.0))
        right = audit.classify_segment_endpoints_side(track, (4.0, 20.0), (4.0, 80.0))
        self.assertEqual(left["side"], "left")
        self.assertEqual(right["side"], "right")

    def test_degenerate_zero_vector_defenses(self) -> None:
        # Zero-length track segment only
        deg_track = audit.classify_segment_endpoints_side([(10.0, 10.0), (10.0, 10.0)], (0.0, 5.0), (20.0, 5.0))
        self.assertEqual(deg_track["side"], "degenerate")
        self.assertEqual(deg_track["reason"], "zero_length_track")

        # Single-point track
        deg_single = audit.classify_segment_endpoints_side([(0.0, 0.0)], (0.0, 5.0), (20.0, 5.0))
        self.assertEqual(deg_single["side"], "degenerate")
        self.assertEqual(deg_single["reason"], "zero_length_track")

        # Empty track
        deg_empty = audit.classify_segment_endpoints_side([], (0.0, 5.0), (20.0, 5.0))
        self.assertEqual(deg_empty["side"], "degenerate")

        # Zero-length platform endpoints (end1 == end2)
        deg_plat = audit.classify_segment_endpoints_side([(0.0, 0.0), (100.0, 0.0)], (50.0, 5.0), (50.0, 5.0))
        self.assertEqual(deg_plat["side"], "degenerate")
        self.assertEqual(deg_plat["reason"], "zero_length_platform")
        self.assertEqual(deg_plat["lengthM"], 0.0)

        # Track with duplicate consecutive point mixed with valid segment skips zero segment cleanly
        mixed = audit.classify_segment_endpoints_side(
            [(0.0, 0.0), (0.0, 0.0), (100.0, 0.0)], (20.0, 5.0), (80.0, 5.0)
        )
        self.assertEqual(mixed["side"], "left")


class TestOsmFilteringAndOverpassOfflineParsing(unittest.TestCase):
    def test_heavy_rail_platform_filter_excludes_tram_lrt_and_bus(self) -> None:
        self.assertTrue(audit.is_heavy_rail_osm_platform({"railway": "platform", "subway": "yes"}))
        self.assertTrue(audit.is_heavy_rail_osm_platform({"railway": "platform"}))
        self.assertTrue(audit.is_heavy_rail_osm_platform({"public_transport": "platform", "train": "yes"}))
        self.assertTrue(audit.is_heavy_rail_osm_platform({"public_transport": "platform", "subway": "yes"}))
        # Bare public_transport=platform without rail mode (HK minibus/bus bays) must be excluded.
        self.assertFalse(audit.is_heavy_rail_osm_platform({"public_transport": "platform"}))
        self.assertFalse(audit.is_heavy_rail_osm_platform({"public_transport": "platform", "name": "上水站小巴總站"}))
        self.assertFalse(audit.is_heavy_rail_osm_platform({"railway": "platform", "tram": "yes"}))
        self.assertFalse(audit.is_heavy_rail_osm_platform({"public_transport": "platform", "light_rail": "yes"}))
        self.assertFalse(audit.is_heavy_rail_osm_platform({"public_transport": "platform", "highway": "bus_stop"}))
        self.assertFalse(audit.is_heavy_rail_osm_platform({"railway": "platform", "public_transport": "no"}))

    def test_overpass_query_builder_and_response_parser(self) -> None:
        # Single unique coordinate uses around:250
        q_single = audit.build_overpass_query([(22.285016, 114.158366), (22.285016, 114.158366)], radius_m=250, timeout_sec=15)
        self.assertIn("[out:json][timeout:15];", q_single)
        self.assertEqual(q_single.count("around:250,22.285016,114.158366"), 3)

        # Multiple coordinates use a tight padded bounding box (3 clauses total)
        q_multi = audit.build_overpass_query([(22.285016, 114.158366), (22.358341, 114.107421)], radius_m=250, timeout_sec=15)
        self.assertIn("[out:json][timeout:15];", q_multi)
        self.assertNotIn("around:", q_multi)
        self.assertEqual(q_multi.count("nwr["), 3)

        mock_payload = {
            "elements": [
                {
                    "type": "way",
                    "id": 223260659,
                    "center": {"lat": 22.3482, "lon": 114.1260},
                    "tags": {"railway": "platform", "subway": "yes", "ref": "4", "layer": "2"},
                },
                {
                    "type": "node",
                    "id": 999001,
                    "lat": 22.3049,
                    "lon": 114.1615,
                    "tags": {"public_transport": "platform", "subway": "yes", "level": "-3"},
                },
                {
                    "type": "way",
                    "id": 308826969,
                    "center": {"lat": 22.2840, "lon": 114.1580},
                    "tags": {"railway": "platform", "tram": "yes"},
                },
            ]
        }
        parsed = audit.parse_overpass_elements(mock_payload)
        self.assertEqual([e["id"] for e in parsed], ["n999001", "w223260659"])

    def test_evidence_status_derivation_and_snapshot_validation(self) -> None:
        self.assertEqual(audit.derive_osm_evidence_status({"platformCount": 2}, None), audit.EVIDENCE_OSM)
        self.assertEqual(audit.derive_osm_evidence_status({"platformCount": 0}, None), audit.EVIDENCE_NEEDS_MTR_MAP)
        self.assertEqual(
            audit.derive_osm_evidence_status({"platformCount": 0}, {"status": audit.EVIDENCE_OSM_TIMEOUT}),
            audit.EVIDENCE_OSM_TIMEOUT,
        )
        self.assertEqual(
            audit.derive_osm_evidence_status(
                {"platformCount": 0},
                {"status": audit.EVIDENCE_OSM, "platformCount": 1, "elementIds": ["n1"]},
            ),
            audit.EVIDENCE_OSM,
        )

        # Reject fabricated VERIFIED_OSM without elementIds
        errs = audit.validate_overpass_snapshot(
            {"performed": True, "queryDate": "2026-12-31", "status": audit.EVIDENCE_OSM},
            {("TCL", "九龍"): {"status": audit.EVIDENCE_OSM, "elementIds": []}},
        )
        self.assertTrue(any("without elementIds" in e for e in errs), errs)


class TestEndToEndOfflineCheck(unittest.TestCase):
    def test_cli_check_passes_offline_with_zero_drift(self) -> None:
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            code = audit.main(["--check"])
        self.assertEqual(code, 0, f"stderr={stderr.getvalue()}\nstdout={stdout.getvalue()}")
        self.assertIn("12 lines, 122 stops", stdout.getvalue())
        self.assertIn("0 report drift", stdout.getvalue())

    def test_cli_check_forbids_fetch_osm(self) -> None:
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            code = audit.main(["--check", "--fetch-osm"])
        self.assertEqual(code, 2)
        self.assertIn("strictly offline", stderr.getvalue())

    def test_check_report_drift_detects_modified_report(self) -> None:
        original = audit.read_json(audit.ROOT / audit.REPORT_REL)
        mutated = copy.deepcopy(original)
        mutated["stops"][0]["gameIslandInSwift"] = not mutated["stops"][0]["gameIslandInSwift"]
        with tempfile.TemporaryDirectory() as tmp:
            tmp_report = pathlib.Path(tmp) / "mutated_report.json"
            audit.write_report(mutated, tmp_report)
            errors = audit.check_report_drift(audit.ROOT, tmp_report)
            self.assertTrue(any("Report drift" in e for e in errors), errors)

    def test_committed_report_evidence_integrity(self) -> None:
        report = audit.read_json(audit.ROOT / audit.REPORT_REL)
        self.assertEqual(len(report["stops"]), 122)
        for row in report["stops"]:
            self.assertEqual(row["gameEvidenceGrade"], audit.EVIDENCE_GAME_PACK)
            self.assertEqual(row["mtrOfficialPlanStatus"], audit.EVIDENCE_NEEDS_MTR_MAP)
            self.assertIn(row["osmEvidenceStatus"], audit.VALID_OSM_STATUSES)
            if row["osmEvidenceStatus"] == audit.EVIDENCE_OSM:
                has_extract_ids = bool(row["osmExtract"].get("elementIds"))
                has_overpass_ids = bool((row["osmOverpass"] or {}).get("elementIds"))
                self.assertTrue(
                    has_extract_ids or has_overpass_ids,
                    f"{row['lineId']}|{row['stationName']} marked VERIFIED_OSM without OSM element IDs",
                )

    def test_parsers_raise_on_missing_signatures(self) -> None:
        with self.assertRaises(ValueError):
            audit.parse_swift_hkmtr_island_stations("struct Empty {}")
        with self.assertRaises(ValueError):
            audit.parse_kotlin_hkmtr_island_stations("object Empty {}")
        deg = audit.analyze_real_platform_ends([(22.28, 114.15), (22.29, 114.16)], [22.28, 114.15])
        self.assertEqual(deg["sideRelativeToTrack"], "degenerate")
        self.assertEqual(deg["degenerateReason"], "invalid_ends_length")


if __name__ == "__main__":
    unittest.main()
