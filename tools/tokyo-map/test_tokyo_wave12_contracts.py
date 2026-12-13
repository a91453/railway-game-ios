"""Mutation tests for decision 1425. No fixture is written back to disk."""
import json
import unittest

import tokyo_wave12_contracts as contracts


class TokyoContractTests(unittest.TestCase):
    def setUp(self):
        self.data = contracts.load_contract()
        self.nagoya = contracts.load_contract(contracts.NAGOYA)
        self.lines = contracts.index(self.data["lines"], "id")
        self.stations = contracts.index(self.data["stations"], "code")
        self.nodes = self.data["throughNodes"]
        self.service = self.lines["jreast:JY"]["service"]
        self.train = self.lines["jreast:JY"]["rollingStock"][0]

    def reject(self, reason):
        problems = contracts.check_everything(self.data, self.nagoya)
        self.assertIn(reason, " ".join(problems))

    def test_repository(self):
        self.assertEqual(contracts.check_everything(), [])
        self.assertEqual(len(self.stations), 238)
        self.assertEqual(sum(line["wave"] == 1 for line in self.lines.values()), 4)

    def test_duplicate_json_key(self):
        with self.assertRaisesRegex(ValueError, "duplicate"):
            json.loads('{"A07": {}, "A07": {}}', object_pairs_hook=contracts.unique_object)

    def test_duplicate_station(self):
        self.data["stations"].append(self.stations["JY01"])
        self.reject("duplicate code")

    def test_missing_station(self):
        self.data["stations"].pop()
        self.reject("station inventory")

    def test_wrong_line(self):
        self.stations["KK12"]["line"] = "keikyu:KK"
        self.reject("KK12")

    def test_wrong_wave(self):
        self.lines["jreast:JO"]["wave"] = 1
        self.reject("metadata")

    def test_missing_line(self):
        self.data["lines"].pop()
        self.reject("line inventory")

    def test_loop(self):
        self.lines["jreast:JY"]["topology"] = "linear"
        self.reject("station order")

    def test_wrong_number_even_if_index_changed(self):
        self.lines["jreast:JK"]["stations"][20] = "JK48"
        self.stations["JK21"]["code"] = "JK48"
        self.reject("station order")

    def test_reversed_yokosuka(self):
        self.lines["jreast:JO"]["stations"].reverse()
        self.reject("station order")

    def test_gateway(self):
        self.stations["JY26"]["ja"] = "品川"
        self.reject("JY26")

    def test_branch_case(self):
        self.lines["metro:M"]["branch"]["stations"][0] = "M03"
        self.reject("branch")

    def test_airport_junction(self):
        self.lines["keikyu:KK-airport"]["joins"] = "KK18"
        self.reject("joins")

    def test_small_offset(self):
        self.stations["TY01"]["lon"] += 0.0005
        self.assertEqual(contracts.check_everything(self.data, self.nagoya), [])

    def test_drift(self):
        self.stations["JK26"]["lat"] += 0.001
        self.reject("tokyo: drift")

    def test_pairwise_drift(self):
        self.stations["JY01"]["lat"] += 0.0006
        self.stations["M17"]["lat"] -= 0.0006
        self.reject("tokyo: drift")

    def test_nonfinite_coordinate(self):
        self.stations["KK17"]["lon"] = float("nan")
        self.reject("coordinates")

    def test_missing_member_both_sides(self):
        self.data["interchanges"]["yotsuya"]["members"].remove("M12")
        del self.stations["M12"]["hub"]
        self.reject("members")

    def test_one_way(self):
        self.nodes["A07"]["peer"] = "A20"
        self.reject("through link")

    def test_both_ends_missing(self):
        del self.nodes["A20"], self.nodes["keisei:KS45"]
        self.reject("through nodes")

    def test_external_hub(self):
        self.nodes["mm:MM01"]["hub"] = "shibuya"
        self.reject("through link")

    def test_swapped_reciprocal_links(self):
        for a, b in [("TY01", "mm:MM01"), ("TY21", "metro:F16")]:
            self.nodes[a]["peer"], self.nodes[b]["peer"] = b, a
        self.reject("through link")

    def test_invalid_formation(self):
        for cars in ([], [10], [11, 11], [11.0], [True]):
            with self.subTest(cars=cars):
                self.train["cars"] = cars
                self.reject("cars")

    def test_speed(self):
        for speed in (59, 131, float("inf"), "90"):
            with self.subTest(speed=speed):
                self.train["maxKmh"] = speed
                self.reject("maxKmh")

    def test_headway(self):
        for peak, off in ((1, 5), (5, 3), (3, 31), (True, 3), (2, float("nan"))):
            with self.subTest(peak=peak, off=off):
                self.service.update(peakHeadwayMin=peak, offpeakHeadwayMin=off)
                self.reject("headway")

    def test_shared_anchor(self):
        for row in self.data["plateau_stations"]:
            with self.subTest(station=row["id"]):
                old = row["registration"]["lat"]
                row["registration"]["lat"] += 0.000001
                self.reject(row["id"] + ": PLATEAU mismatch")
                row["registration"]["lat"] = old

    def test_nagoya_changed(self):
        shared = contracts.index(self.nagoya["plateau_stations"], "id")
        del shared["shin-yokohama"]["modelOrigin"]
        self.reject("shin-yokohama: PLATEAU mismatch")

    def test_missing_plateau(self):
        self.data["plateau_stations"].pop()
        self.reject("PLATEAU inventory")

    def test_flag(self):
        for data in (self.data, self.nagoya):
            for flag in (0, True):
                with self.subTest(decision=data["decision"], flag=flag):
                    data["game"]["tokyo_pack_in_game"] = flag
                    self.reject("tokyo_pack_in_game")
                    data["game"]["tokyo_pack_in_game"] = False


if __name__ == "__main__":
    unittest.main()
