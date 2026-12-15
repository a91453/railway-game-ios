"""Tests of decision 1484's timetable checker. Nothing is written back to disk."""
import copy
import io
import json
import unittest
from contextlib import redirect_stdout

import tokyo_wave12_timetable_contracts as contracts


class TimetableTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base_spec = contracts.load(contracts.SPEC)
        cls.base_wiring = contracts.load(contracts.WIRING)
        cls.base_swift = contracts.SWIFT.read_text(encoding="utf-8")
        cls.base_portals = contracts.PORTALS.read_text(encoding="utf-8")

    def setUp(self):
        self.spec = copy.deepcopy(self.base_spec)
        self.wiring = copy.deepcopy(self.base_wiring)
        self.lines = {line["lineID"]: line for line in self.spec["lines"]}
        self.patterns = {p["id"]: p for line in self.spec["lines"] for p in line["patterns"]}

    def problems(self, swift=None, portals=None):
        """The JSON's own problems, the Swift twin left out unless given."""
        return contracts.check_everything(self.spec, self.wiring, swift_text=swift, portals_text=portals,
                                          read_sources=False)

    def reject(self, reason, **sources):
        found = " | ".join(self.problems(**sources))
        self.assertIn(reason, found)


class RepositoryTests(TimetableTestCase):
    def test_repository_is_clean(self):
        self.assertEqual(contracts.check_everything(), [])

    def test_main_check_summary_and_pending(self):
        for argv in ([], ["--check"], ["--summary"], ["--pending"]):
            with self.subTest(argv=argv), redirect_stdout(io.StringIO()) as out:
                self.assertEqual(contracts.main(argv), 0)
            self.assertTrue(out.getvalue())
        with redirect_stdout(io.StringIO()) as out:
            contracts.main(["--pending"])
        self.assertEqual(json.loads(out.getvalue()), self.spec["pendingItems"])

    def test_same_lines_as_the_wiring(self):
        self.assertEqual([l["lineID"] for l in self.spec["lines"]], [l["id"] for l in self.wiring["lines"]])
        self.assertEqual(len(self.patterns), 17)

    def test_headways_are_decision_1425s(self):
        for wiring in self.wiring["lines"]:
            minutes = self.lines[wiring["id"]]["headwayMinutes"]
            self.assertEqual(minutes["peak"], wiring["service"]["peakHeadwayMin"])
            self.assertEqual(minutes["offpeak"], wiring["service"]["offpeakHeadwayMin"])

    def test_consists_formula(self):
        self.assertEqual(contracts.required_consists(3600, 150, 0), 24)
        self.assertEqual(contracts.required_consists(2 * 112 * 60, 180, 300), 78)
        self.assertEqual(contracts.required_consists(1, 3600, 0), 1)
        self.assertEqual(contracts.required_consists(3600, 3600, 0), 1)
        for bad in ((0, 150, 0), (3600, 0, 0), (3600, 150, -1), (3600.0, 150, 0), (True, 150, 0)):
            with self.subTest(bad=bad):
                self.assertIsNone(contracts.required_consists(*bad))

    def test_whole_seconds(self):
        self.assertEqual(contracts.whole_seconds(2.5), 150)
        self.assertEqual(contracts.whole_seconds(5), 300)
        for bad in (0, -1, 2.501, float("nan"), float("inf"), "5", None):
            with self.subTest(bad=bad):
                self.assertIsNone(contracts.whole_seconds(bad))

    def test_loop_both_ways_never_together(self):
        offsets = self.spec["loop"]["counterClockwiseOffsetSeconds"]
        for period in contracts.PERIODS:
            headway = self.patterns["jreast:JY|outer"][period]["headwaySeconds"]
            outer = contracts.dispatch(headway, 0)
            inner = contracts.dispatch(headway, offsets[period])
            self.assertEqual(len(outer), len(inner))
            self.assertFalse(set(outer) & set(inner))
            self.assertEqual(len(outer) * headway, 3600)

    def test_loop_closes_round_every_station(self):
        loop = self.spec["loop"]
        stations = set(self.wiring["lines"][0]["stations"])
        for key in ("clockwiseOrder", "counterClockwiseOrder"):
            order = loop[key]
            self.assertEqual(order[0], order[-1])
            self.assertEqual(set(order[:-1]), stations)
            self.assertEqual(len(order[:-1]), len(stations))

    def test_express_stops_are_strict_subsets(self):
        checker = contracts.Checker(self.spec, self.wiring)
        for pid, p in self.patterns.items():
            if p["kind"] in contracts.STOPS_EVERYWHERE:
                continue
            with self.subTest(pattern=pid):
                route = checker.route(p)
                self.assertLess(set(p["stops"]), set(route))
                self.assertEqual((p["stops"][0], p["stops"][-1]), (route[0], route[-1]))

    def test_transfers_cover_both_shinkansen_hubs(self):
        hubs = {w["hub"] for w in self.spec["transfers"]}
        self.assertEqual(hubs, {"tokyo", "shinagawa"})
        self.assertEqual(len(self.spec["transfers"]), 21 + 15)


class LineMutationTests(TimetableTestCase):
    def test_missing_line(self):
        self.spec["lines"].pop()
        self.reject("line inventory")

    def test_line_order(self):
        self.spec["lines"].reverse()
        self.reject("line inventory")

    def test_topology(self):
        self.lines["jreast:JY"]["topology"] = "linear"
        self.reject("jreast:JY: topology")

    def test_peak_headway_drift(self):
        self.lines["metro:G"]["headwayMinutes"]["peak"] = 2.25
        self.reject("metro:G: headway differs from decision 1425")

    def test_late_night_shorter_than_daytime(self):
        self.lines["toei:A"]["headwayMinutes"]["lateNight"] = 4
        self.reject("toei:A: lateNight headway")

    def test_headway_not_a_divisor_of_the_hour(self):
        self.lines["jreast:JK"]["headwayMinutes"]["lateNight"] = 7
        self.reject("jreast:JK|lateNight: headway not a divisor of the hour")

    def test_header(self):
        self.spec["decision"] = 1478
        self.reject("header")


class PatternMutationTests(TimetableTestCase):
    def test_duplicate_pattern(self):
        line = self.lines["jreast:JK"]
        line["patterns"].append(copy.deepcopy(line["patterns"][0]))
        self.reject("jreast:JK|local: pattern")

    def test_unknown_station(self):
        self.patterns["tokyu:TY|limitedExpress"]["stops"][2] = "TY99"
        self.reject("tokyu:TY|limitedExpress: stops not on the route")

    def test_stops_out_of_order(self):
        stops = self.patterns["keikyu:KK|kaitoku"]["stops"]
        stops[1], stops[2] = stops[2], stops[1]
        self.reject("keikyu:KK|kaitoku: stops out of order")

    def test_express_stopping_everywhere(self):
        p = self.patterns["jreast:JC|specialRapid"]
        p["stops"] = list(self.lines["jreast:JC"]["patterns"][0]["stops"])
        self.reject("jreast:JC|specialRapid: express stops not a strict subset with both ends")

    def test_express_skipping_its_end(self):
        self.patterns["tokyu:TY|limitedExpress"]["stops"].pop()
        self.reject("tokyu:TY|limitedExpress: express stops not a strict subset with both ends")

    def test_local_skipping_a_station(self):
        self.patterns["metro:G|local"]["stops"].remove("G10")
        self.reject("metro:G|local: a local stops everywhere")

    def test_branch_case(self):
        self.patterns["metro:M|branchShuttle"]["segments"][0]["from"] = "M03"
        self.reject("metro:M|branchShuttle: route")

    def test_reversed_segment(self):
        seg = self.patterns["jreast:JO|local"]["segments"][0]
        seg["from"], seg["to"] = seg["to"], seg["from"]
        self.reject("jreast:JO|local: route")

    def test_spur_from_the_wrong_station(self):
        self.patterns["keikyu:KK-airport|airportRapid"]["segments"][0]["to"] = "KK10"
        self.reject("keikyu:KK-airport|airportRapid: route")

    def test_overtake_at_an_end(self):
        self.patterns["keikyu:KK|kaitoku"]["overtakeAt"].append("KK37")
        self.reject("keikyu:KK|kaitoku: overtakeAt")

    def test_short_turnaround(self):
        for turn in (119, 0, None, 150.0):
            with self.subTest(turn=turn):
                self.patterns["metro:G|local"]["minTurnaroundSeconds"] = turn
                self.reject("metro:G|local: turnaround under 120 s")

    def test_loop_with_turnaround(self):
        self.patterns["jreast:JY|inner"]["minTurnaroundSeconds"] = 120
        self.reject("jreast:JY|inner: the loop has no turnaround")

    def test_consists_not_the_formula(self):
        self.patterns["jreast:JK|local"]["peak"]["activeConsists"] = 77
        self.reject("jreast:JK|local|peak: activeConsists 77 != 78")

    def test_run_time_change_moves_consists(self):
        self.patterns["metro:M|local"]["planningRunMinutes"] = 48
        self.reject("metro:M|local|peak: activeConsists")

    def test_no_peak(self):
        self.patterns["tokyu:TY|limitedExpress"]["peak"] = None
        self.reject("tokyu:TY|limitedExpress: no peak service")

    def test_non_trunk_local(self):
        self.patterns["toei:A|local"]["trunk"] = False
        self.reject("toei:A|local: only a shuttle runs outside the trunk")

    def test_trunk_frequency(self):
        p = self.patterns["keikyu:KK|kaitoku"]["offpeak"]
        p["headwaySeconds"], p["activeConsists"] = 1200, 3
        self.reject("keikyu:KK|offpeak: trunk trains an hour differ from the line's")


class LoopMutationTests(TimetableTestCase):
    def test_open_loop(self):
        self.spec["loop"]["clockwiseOrder"].pop()
        self.reject("loop: clockwiseOrder is not closed round every station")

    def test_wrong_way_round(self):
        loop = self.spec["loop"]
        loop["clockwiseOrder"], loop["counterClockwiseOrder"] = loop["counterClockwiseOrder"], loop["clockwiseOrder"]
        self.reject("loop: counterClockwiseOrder is not closed round every station")

    def test_station_twice(self):
        self.spec["loop"]["counterClockwiseOrder"][5] = "JY01"
        self.reject("loop: counterClockwiseOrder")

    def test_names_swapped(self):
        self.spec["loop"]["clockwiseJaName"] = "内回り"
        self.reject("loop: jaName")

    def test_both_ways_together(self):
        self.spec["loop"]["counterClockwiseOffsetSeconds"]["peak"] = 0
        self.reject("loop|peak: offset is not half a headway")

    def test_circuit(self):
        self.spec["loop"]["circuitMinutes"] = 59
        self.reject("loop: clockwise circuitMinutes")

    def test_depot_off_the_loop(self):
        self.spec["loop"]["depotNodes"][1]["code"] = "JK20"
        self.reject("loop: depot JK20")

    def test_depot_name(self):
        self.spec["loop"]["depotNodes"][3]["jaName"] = "駒込"
        self.reject("loop: depot JY09")

    def test_depot_not_reference(self):
        self.spec["loop"]["referenceStation"] = "JY13"
        self.reject("loop: the depot is the reference station")

    def test_invented_tracks_must_be_positive(self):
        self.spec["loop"]["depotNodes"][0]["sidingTracks"] = 0
        self.reject("loop: depot JY24")


class AirportShinkansenTransferTests(TimetableTestCase):
    def test_airport_junction(self):
        self.spec["airport"]["junction"] = "KK10"
        self.reject("airport: junction")

    def test_airport_terminals(self):
        self.spec["airport"]["terminals"] = ["KK17"]
        self.reject("airport: terminals")

    def test_through_from_the_wrong_hub(self):
        self.spec["airport"]["throughFromHub"] = "oshiage"
        self.reject("does not come through onto both terminals")

    def test_through_skipping_terminal_three(self):
        self.patterns["keikyu:KK-airport|airportRapid"]["stops"].remove("KK16")
        self.reject("does not come through onto both terminals")

    def test_unlisted_through_pattern(self):
        self.spec["airport"]["throughPatterns"] = []
        self.reject("airport: throughPatterns")

    def test_window_needs_more_trains(self):
        self.spec["airport"]["peakWindows"][0]["minTrainsPerHour"] = 13
        self.reject("airport: window morningToAirport")

    def test_window_backwards(self):
        self.spec["airport"]["peakWindows"][1]["toMinute"] = 1000
        self.reject("airport: window eveningFromAirport")

    def test_shinkansen_turnaround_under_cleaning(self):
        self.spec["shinkansen"]["hubs"][0]["minTurnaroundSeconds"] = 600
        self.reject("shinkansen: hub tokyo")

    def test_shinkansen_terminal_order(self):
        self.spec["shinkansen"]["hubs"].reverse()
        self.reject("shinkansen: westboundCalls")

    def test_shinkansen_headways(self):
        self.spec["shinkansen"]["portalHeadwaySeconds"]["lateNight"] = 200
        self.reject("shinkansen: portalHeadwaySeconds")

    def test_portal_in_gamecore(self):
        self.assertEqual(self.problems(portals=self.base_portals), [])
        self.spec["shinkansen"]["portal"] = "portal-tokaido-central"
        self.reject("does not join jp-tokyo westward", portals=self.base_portals)
        self.spec["shinkansen"]["portal"] = "portal-nowhere"
        self.reject("not in GameCore", portals=self.base_portals)

    def test_transfer_twice_either_way(self):
        walk = copy.deepcopy(self.spec["transfers"][0])
        walk["lines"].reverse()
        self.spec["transfers"].append(walk)
        self.reject("transfer tokyo|jreast:JK~jreast:JY")

    def test_transfer_line_not_at_the_hub(self):
        self.spec["transfers"][0]["lines"][1] = "metro:G"
        self.reject("transfer tokyo|jreast:JY~metro:G")

    def test_transfer_missing(self):
        self.spec["transfers"].pop()
        self.reject("transfer shinagawa|jreast:JO~tokaidoshinkansen missing")

    def test_transfer_too_long(self):
        self.spec["transfers"][3]["seconds"] = 901
        self.reject("transfer tokyo|jreast:JY~metro:M")

    def test_pending_owed(self):
        self.spec["pendingItems"] = [p for p in self.spec["pendingItems"] if p["field"] != "depotTracks"]
        self.reject("pending jreast:JY|depotTracks missing")

    def test_pending_twice(self):
        self.spec["pendingItems"].append(dict(self.spec["pendingItems"][0]))
        self.reject("pending timetable|officialStationSeconds")

    def test_pending_blank(self):
        self.spec["pendingItems"][1]["resolveWhen"] = " "
        self.reject("pending timetable|planningRunMinutes")

    def test_malformed_is_reported_not_raised(self):
        del self.spec["airport"]["lineID"]
        self.assertTrue(self.problems())


class SwiftSyncTests(TimetableTestCase):
    def test_swift_matches(self):
        self.assertEqual(self.problems(swift=self.base_swift, portals=self.base_portals), [])

    def test_swift_consists_drift(self):
        swift = self.base_swift.replace("activeConsists: 78", "activeConsists: 79", 1)
        self.reject("swift: jreast:JK|local differs from the JSON", swift=swift)

    def test_swift_stop_drift(self):
        swift = self.base_swift.replace('"TY01", "TY03", "TY07"', '"TY01", "TY02", "TY07"', 1)
        self.reject("swift: tokyu:TY|limitedExpress differs from the JSON", swift=swift)

    def test_swift_pattern_missing(self):
        swift = self.base_swift.replace('id: "keikyu:KK|kaitoku"', 'id: "keikyu:KK|tokkyu"', 1)
        self.reject("swift: pattern ids", swift=swift)

    def test_swift_transfer_drift(self):
        swift = self.base_swift.replace('lines: ["jreast:JY", "jreast:JK"], seconds: 60', 'lines: ["jreast:JY", "jreast:JK"], seconds: 90', 1)
        self.reject("swift: transfers differ from the JSON", swift=swift)

    def test_swift_pending_drift(self):
        swift = self.base_swift.replace('field: "depotTracks"', 'field: "depotTrack"', 1)
        self.reject("swift: pending differs from the JSON", swift=swift)

    def test_swift_turnaround_drift(self):
        swift = self.base_swift.replace("cleaningTurnaroundSeconds: 720", "cleaningTurnaroundSeconds: 600", 1)
        self.reject("swift: missing tokyoToShinagawaMinutes", swift=swift)

    def test_json_drift_is_seen_from_the_swift_side(self):
        self.lines["jreast:JY"]["headwayMinutes"]["lateNight"] = 12
        self.reject("swift: jreast:JY headways differ from the JSON", swift=self.base_swift)


if __name__ == "__main__":
    unittest.main()
