"""Decision 1389. Mutate in memory only, leaving the timetable and CI intact."""
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
from io import StringIO
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import quad_phase2b_gate_validator as gate  # noqa: E402


class Phase2BGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inputs = gate.load_inputs()
        cls.matrix, cls.core, cls.extension, cls.diagram, cls.spec, cls.maps = cls.inputs

    def reject(self, index, path, value, message):
        args = list(self.inputs)
        obj = args[index] = deepcopy(args[index])
        for key in path[:-1]:
            obj = obj[key]
        obj[path[-1]] = value
        with self.assertRaisesRegex(ValueError, message):
            gate.check_data(*args)

    def test_repository_contracts_and_unchanged_inputs(self):
        gap, west, walks, metrics = gate.check_data(*self.inputs)
        self.assertEqual((gap, west), (5, 135))
        self.assertEqual((walks["stopPairs"], walks["changes"], walks["adjustedConflicts"]), (2100, 56, 0))
        self.assertEqual(len(walks["rawConflicts"]), 2)
        self.assertEqual((metrics["paths"], metrics["occupancies"], metrics["conflicts"]), (150, 23469, 0))
        self.assertEqual((metrics["requests"], metrics["made"], metrics["held"], metrics["missed"]),
                         (192, 152, 24, 40))
        self.assertEqual(len(metrics["hubs"]), 7)
        self.assertEqual(self.inputs, gate.load_inputs())

    def test_names_forms_and_track_order(self):
        self.reject(1, ("stations", 23, "ja"), "蘆屋", "JR-A54")
        self.reject(1, ("stations", 30, "zh"), "三ノ宮", "JR-A61")
        self.reject(1, ("stations", 2, "sectionCode"), "Q-II", "JR-A33")
        self.reject(1, ("stations", 7, "trackKeys"), ["ED", "LD", "LD_LOOP", "LU", "LU_LOOP", "EU"],
                    "extraTrackOrders")
        self.reject(2, ("east", "stations", 2, "zh"), "瀬田", "JR-A26")
        self.reject(2, ("west", "stations", 10, "ja"), "明石", "JR-A74")

    def test_seams_order_and_transition(self):
        self.reject(2, ("east", "sections", -1, "toCode"), "JR-A32", "broken section")
        self.reject(2, ("west", "sections", 0, "fromCode"), "JR-A52", "broken section")
        self.reject(2, ("constraints", "JR-A64", "sharedNode"), True, "sharedNode")
        self.reject(2, ("constraints", "JR-A64", "toArrangement"), "directional", "toArrangement")
        self.reject(1, ("sections", 1, "arrangement"), "byLine", "arrangement")
        self.reject(1, ("sections", 4, "slotOrder"), ["LD", "ED", "EU", "LU"], "slotOrder")
        self.reject(1, ("directionConvention", "up", "up"), True, "up")
        self.reject(1, ("sections", 7, "corridorGroup"), "kyoto-takatsuki", "corridorGroup")

    def test_numeric_drift_even_when_still_operable(self):
        self.reject(1, ("stations", 0, "faces", 0, "maxCars"), 13, "coreDetails")
        self.reject(1, ("stations", 0, "faces", 1, "publicNumber"), 9, "coreDetails")
        self.reject(1, ("sections", 1, "lengthKm"), 2.7706, "lengthKm")
        self.reject(1, ("sections", 2, "maxSpeedKmh", "E"), 131, "maxSpeedKmh")
        self.reject(1, ("services", "daytimeRapid", "headwaySec"), 901, "headwaySec")
        self.reject(4, ("hyogo", "arrSec"), 86881, "depotSec")

    def test_station_and_service_contracts(self):
        self.reject(1, ("stations", 2, "swiftForm"), "twinIslands", "swiftForm")
        self.reject(1, ("stations", 26, "swiftExpressUse"), "open", "swiftExpressUse")
        self.reject(1, ("stations", 23, "customSection", "spacingsM", 0), 4.5, "spacingsM")
        self.reject(1, ("electrification",), "none", "electrification")
        self.reject(1, ("services", "specialRapid", "designCars", 1), 10, "designCars")

    def test_candidate_version_and_old_games(self):
        self.reject(1, ("layoutVersion",), "double-33", "version")
        self.reject(2, ("onSale",), True, "onSale")
        self.reject(2, ("mapContract", "oldGames"), "moveAnchor", "oldGames")
        self.reject(2, ("mapContract", "newWest"), 134.9, "newWest")
        self.reject(2, ("mapContract", "legacyExtent", "west"), 134.99, "west")
        self.reject(2, ("mapContract", "outsideExtent"), "clip", "outsideExtent")
        self.reject(4, ("testDataOnly",), False, "B8")

    def test_legacy_west_envelope_includes_tail(self):
        extent = self.extension["mapContract"]["legacyExtent"]
        samples = {key: [(135.00, 34.6)] for key in gate.ends.ENVELOPES}
        gate.ends.check_envelopes(extent, samples)
        samples["trainTail"] = [(134.999999, 34.6)]
        with self.assertRaisesRegex(ValueError, "trainTail"):
            gate.ends.check_envelopes(extent, samples)

    def test_b2_b3_and_hubs(self):
        self.reject(3, ("runs",), self.diagram["runs"][:-1], "quad:")
        self.reject(3, ("runs", 0, "id"), "renamed", "B2 differs")
        self.reject(4, ("hubs", "JR-A54", "name"), "蘆屋", "JR-A54.name")
        self.reject(4, ("hubs", "JR-A46", "excludedPublicTracks"), [], "excluded")
        self.reject(4, ("hubs",), dict(list(self.spec["hubs"].items())[:-1]), "hubs")
        self.reject(4, ("maxHoldSec",), 121, "transfer")
        self.reject(0, ("B3", "rawConflicts"), [], "rawConflicts")
        self.reject(0, ("B8", "hubs", "JR-A61", 2), 9, "JR-A61")

    def test_recomputes_every_b8_total(self):
        for key in ("paths", "requests", "occupancies", "conflicts", "held", "made", "missed"):
            with self.subTest(key=key):
                self.reject(0, ("B8", key), self.matrix["B8"][key] + 1, key)

    def test_actual_collision_fails(self):
        result = gate.b8.evaluate(self.core, self.diagram, self.spec)
        with patch.object(gate.b8, "evaluate", return_value=(*result[:3], [("a", "b")])):
            with self.assertRaisesRegex(ValueError, "conflicts"):
                gate.check_data(*self.inputs)

    def test_gate_schema_and_limits_cannot_be_weakened(self):
        gates = self.matrix["gates3D"]
        self.assertEqual(len(gates), 14)
        self.reject(0, ("gates3D",), dict(list(gates.items())[1:]), "gates3D")
        self.reject(0, ("gates3D", "positionError", "op"), ">=", "positionError")
        self.reject(0, ("gates3D", "headingError", "unit"), "rad", "headingError")
        for key, rule in gates.items():
            with self.subTest(key=key):
                self.reject(0, ("gates3D", key, "limit"), rule["limit"] + 1, key)

    def test_inclusive_boundaries_and_invalid_measurements(self):
        gates = self.matrix["gates3D"]
        for key, limit, outside in (
            ("positionError", 0.05, 0.050001), ("headingError", 0.2, 0.200001),
            ("sameLevelSpacing", 4.0, 3.999999), ("flyoverSeparation", 8.0, 7.999999),
            ("wireClearance", 4.2, 4.199999), ("legacyWest", 135.0, 135.01),
            ("activeSources", 1, 2), ("layerJumps", 0, 1),
        ):
            gate.check_sample(gates, key, limit)
            for bad in (outside, -1, False, None, float("inf"), float("nan")):
                with self.subTest(key=key, bad=bad), self.assertRaisesRegex(ValueError, key):
                    gate.check_sample(gates, key, bad)
        self.reject(1, ("crossSections", "Q-L", "offsetsM", 1), -6.1, "sameLevelSpacing")


class ShardTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.names = gate.swift_classes()
        cls.script = (gate.ROOT / ".github/scripts/swift-shards.sh").read_text(encoding="utf-8")
        cls.table = '''classes_of() {
  case "$1" in
    campaigns-1) echo "OtherTests" ;;
    campaigns-4) echo "''' + " ".join(cls.names) + '''" ;;
    *) return 1 ;;
  esac
}
CAMPAIGN_SHARDS=(campaigns-1 campaigns-4)
'''

    def test_live_declarations_and_table(self):
        matrix = gate.load_inputs()[0]
        self.assertEqual(sorted(matrix["swiftTests"].values()), self.names)
        self.assertIn("QuadTrackPhase2BD5VehiclePoseTests", self.names)
        self.assertIn("Map3DTrackLayoutTests", self.names)
        self.assertIn("RealLineLaneRoundTripTests", self.names)
        actual = gate.shard_assignments(self.script, self.names)
        self.assertEqual(actual["QuadWalkTests"], ["campaigns-4"])

    def test_report_without_check_exposes_unassigned_classes(self):
        status, output = self.run_table(self.table.replace("QuadTrackLaneTests", "OtherTests"), "--report")
        self.assertEqual(status, 0, output)
        self.assertIn("QuadTrackLaneTests: rest", output)
        self.assertIn("FAIL", output)

    def test_comments_weights_and_substrings_do_not_assign(self):
        script = self.table.replace("QuadWalkTests", "OldQuadWalkTests")
        script += '# QuadWalkTests\nCLASS_WEIGHTS="QuadWalkTests 42"\n'
        self.assertEqual(gate.shard_assignments(script, self.names)["QuadWalkTests"], [])

    def test_deleted_inactive_or_duplicate_branch(self):
        for script in ("", self.table.replace(" campaigns-4)", " campaigns-3)", 1),
                       self.table.replace("campaigns-1 campaigns-4", "campaigns-1"),
                       self.table + self.table):
            with self.subTest(script=script), self.assertRaises(ValueError):
                gate.shard_assignments(script, self.names)

    def run_table(self, table, *args):
        output = StringIO()
        assigned = gate.shard_assignments(table, self.names)
        with patch.object(gate, "shard_assignments", return_value=assigned), \
                patch.object(gate, "swift_classes", return_value=self.names), \
                redirect_stdout(output), redirect_stderr(output):
            status = gate.main(args)
        return status, output.getvalue()

    def test_complete_table_and_report(self):
        status, report = self.run_table(self.table, "--check", "--report")
        self.assertEqual(status, 0, report)
        for fragment in ("23,469", "UNVERIFIED", "wireClearance", "QuadWalkTests: campaigns-4"):
            self.assertIn(fragment, report)

    def test_missing_duplicate_or_moved_class_fails_strict_check(self):
        missing = self.table.replace("QuadWalkTests", "OtherWalkTests")
        for table in (missing, self.table.replace("OtherTests", "QuadWalkTests"),
                      missing.replace("OtherTests", "QuadWalkTests"),
                      self.table.replace("QuadWalkTests", "QuadWalkTests QuadWalkTests")):
            status, report = self.run_table(table, "--check", "--report")
            self.assertEqual(status, 1, report)
            self.assertIn("expected campaigns-4", report)
        self.assertIn("rest", self.run_table(missing, "--report")[1])

    def test_malformed_input_fails_without_traceback(self):
        with patch.object(gate, "load_inputs", side_effect=ValueError("invalid JSON")), \
                redirect_stderr(StringIO()) as errors:
            self.assertEqual(gate.main(["--check"]), 1)
            self.assertIn("FAIL: invalid JSON", errors.getvalue())
