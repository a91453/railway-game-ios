"""Offline tests for decision 1483's timetable contract. Mutations only touch in-memory copies.

    python3 -I -B -m unittest discover -s tools/nagoya-map -p 'test_nagoya_wave1_timetable.py' -v
"""
import contextlib
import copy
import io
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nagoya_wave1_contracts as nc  # noqa: E402
import nagoya_wave1_timetable_contracts as nt  # noqa: E402


class Timetable(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = nt.load_timetable()
        cls.spec = nc.load_contract()
        cls.swift = nt.SWIFT.read_text(encoding="utf-8")
        cls.portals = nt.PORTALS.read_text(encoding="utf-8")

    def setUp(self):
        self.tt = copy.deepcopy(self.original)

    def line(self, lid):
        return next(x for x in self.tt["lines"] if x["id"] == lid)

    def pattern(self, pid):
        return next(p for x in self.tt["lines"] for p in x["patterns"] if p["id"] == pid)

    def hub(self, hid):
        return next(h for h in self.tt["transfers"] if h["hub"] == hid)

    def problems(self, swift=None, portals=None):
        """Problems of the in-memory copy; the Swift side is compared only when given."""
        found = nt.problems(self.tt, self.spec, swift_text=swift if swift is not None else "", portal_text=portals or self.portals)
        return [p for p in found if swift is not None or not p.startswith("swift:")]

    def assertProblem(self, fragment):
        found = self.problems()
        self.assertTrue(any(fragment in p for p in found), f"no problem with {fragment!r} in {found}")

    # ------------------------------------------------------------ the shipped files

    def test_shipped_timetable_has_no_problems(self):
        self.assertEqual(nt.problems(self.original, self.spec), [])

    def test_main_check_exits_zero(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(nt.main(["--check"]), 0)
        self.assertIn("0 problems", out.getvalue())

    def test_summary_and_pending_modes(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(nt.main(["--summary"]), 0)
        self.assertEqual(len(out.getvalue().strip().splitlines()), 9)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(nt.main(["--pending"]), 0)
        ledger = json.loads(out.getvalue())
        self.assertEqual([(p["scope"], p["field"]) for p in ledger], nt.required_pending(self.original))

    def test_line_ids_and_figures_match_the_contract(self):
        specs = {x["id"]: x for x in self.spec["lines"]}
        self.assertEqual([x["id"] for x in self.tt["lines"]], list(specs))
        for line in self.tt["lines"]:
            service = specs[line["id"]]["service"]
            self.assertEqual((line["peakTph"], line["offpeakTph"]), (service["peakTph"], service["offpeakTph"]))
            self.assertEqual(line["lateNightTph"], -(-line["offpeakTph"] // 2))

    def test_every_stop_is_on_its_line_in_order(self):
        specs = {x["id"]: x for x in self.spec["lines"]}
        for line in self.tt["lines"]:
            stations = specs[line["id"]]["stations"]
            for p in line["patterns"]:
                positions = [stations.index(c) for c in p["stops"]]
                self.assertEqual(positions, sorted(set(positions)), p["id"])
                self.assertTrue(set(p["partialStops"]) <= set(stations), p["id"])

    def test_consists_formula(self):
        self.assertEqual(nt.ceil_div(6630 * 17, 3600), 32)
        line = self.line("meitetsu:TA")
        self.assertEqual(line["fleet"], {"basisPattern": "meitetsu:TA|local", "roundTripSeconds": 6630,
                                         "peak": 32, "offpeak": 15, "lateNight": 8})
        meijo = self.line("nagoyasubway:M")
        self.assertEqual(meijo["fleet"]["roundTripSeconds"], 2970 + 120)
        self.assertEqual(meijo["fleet"]["peak"], 2 * nt.ceil_div(3090 * 19, 3600))

    def test_loop_dispatch_both_ways(self):
        loop = self.tt["meijoLoop"]
        self.assertEqual(loop["clockwise"][0], "M01")
        self.assertEqual(loop["clockwise"][-1], "M01")
        self.assertEqual(loop["counterClockwise"], list(reversed(loop["clockwise"])))
        self.assertEqual(loop["dispatch"]["peak"]["counterClockwise"][0], 3600 // 38)
        for period, gap in (("peak", 94), ("offpeak", 300), ("lateNight", 600)):
            d = loop["dispatch"][period]
            self.assertEqual(min(nt.circular_gap(a, b) for a in d["clockwise"] for b in d["counterClockwise"]), gap)
            self.assertFalse(set(d["clockwise"]) & set(d["counterClockwise"]))

    def test_airport_express_is_a_strict_subset(self):
        musky = self.pattern("meitetsu:TA|musky")
        served = set(musky["stops"]) | set(musky["partialStops"])
        for other in ("meitetsu:TA|ltdexp", "meitetsu:TA|local"):
            o = self.pattern(other)
            self.assertLess(served, set(o["stops"]) | set(o["partialStops"]))
        self.assertEqual(musky["oneWaySeconds"], self.spec["airport"]["fastestRailToMeitetsuNagoyaMin"] * 60)

    def test_transfer_hubs_are_the_nine_interchanges(self):
        self.assertEqual([h["hub"] for h in self.tt["transfers"]], list(self.spec["interchanges"]))
        nagoya = self.hub("nagoya")
        self.assertEqual(len(nagoya["pairs"]), 15)
        self.assertEqual(len(self.hub("kanayama")["pairs"]), 6)

    def test_swift_table_matches_the_json(self):
        table = nt.swift_table(self.swift)
        self.assertEqual(len(table["patterns"]), 12)
        self.assertEqual(len(table["lines"]), 7)
        self.assertEqual(len(table["pairs"]), 25)
        self.assertEqual(len(table["pending"]), len(self.original["pendingItems"]))
        self.assertEqual(nt.check_swift(self.original, self.swift), [])

    def test_portals_are_read_from_the_game(self):
        portals = nt.portal_regions(self.portals)
        for pid in nt.PORTAL_IDS:
            regions, systems = portals[pid]
            self.assertIn("jpNagoya", regions)
            self.assertIn(nt.SHINKANSEN, systems)

    # ------------------------------------------------------------ mutations

    def test_unknown_station_code(self):
        self.pattern("meitetsu:TA|musky")["stops"][1] = "NH35"
        self.assertProblem("stop NH35 is not a station of meitetsu:TA")

    def test_stops_out_of_order(self):
        stops = self.pattern("jrcentral:CA|newrapid")["stops"]
        stops[1], stops[2] = stops[2], stops[1]
        self.assertProblem("jrcentral:CA|newrapid: stops are not in line order")

    def test_pattern_not_end_to_end(self):
        self.pattern("kintetsu:E|express")["stops"].pop()
        self.assertProblem("kintetsu:E|express: does not run terminus to terminus")

    def test_line_missing(self):
        self.tt["lines"].pop()
        self.assertProblem("line ids")

    def test_peak_tph_conflicts_with_spec(self):
        self.line("aonami:AN")["peakTph"] = 7
        self.assertProblem("aonami:AN: peakTph 7 differs from spec 6")

    def test_headway_conflicts_with_spec(self):
        self.line("jrcentral:CF")["offpeakHeadwayMin"] = 9.0
        self.assertProblem("jrcentral:CF: offpeakHeadwayMin differs from spec")

    def test_late_night_rule(self):
        self.line("nagoyasubway:H")["lateNightTph"] = 6
        self.assertProblem("nagoyasubway:H: lateNightTph must be ceil(offpeakTph / 2)")

    def test_pattern_split_must_sum(self):
        self.pattern("meitetsu:TA|local")["offpeakTph"] = 5
        self.assertProblem("meitetsu:TA: offpeak patterns sum to 9, not 8")

    def test_game_services_must_match(self):
        self.pattern("jrcentral:CA|newrapid")["gameService"] = "快速"
        self.assertProblem("jrcentral:CA: patterns do not match gameServices")

    def test_turnaround_floor(self):
        self.line("aonami:AN")["minTurnaroundSeconds"] = 119
        self.assertProblem("aonami:AN: minTurnaroundSeconds below 120")

    def test_fleet_must_follow_the_formula(self):
        self.line("nagoyasubway:H")["fleet"]["peak"] = 27
        self.assertProblem("nagoyasubway:H: fleet.peak is not ceil(roundTripSeconds * tph / 3600)")

    def test_night_stabling_holds_the_peak_fleet(self):
        self.line("kintetsu:E")["nightStabling"]["consists"] = 10
        self.assertProblem("kintetsu:E: night stabling must hold the peak fleet")

    def test_one_way_follows_planning_speed(self):
        self.pattern("aonami:AN|local")["oneWaySeconds"] = 1400
        self.assertProblem("aonami:AN|local: oneWaySeconds does not follow planningSpeedKmh")

    def test_cars_from_the_contract(self):
        self.pattern("nagoyasubway:H|local")["cars"] = 8
        self.assertProblem("nagoyasubway:H|local: series or cars not the line's rolling stock")

    def test_loop_direction_missing(self):
        self.tt["meijoLoop"]["counterClockwise"] = []
        self.assertProblem("meijoLoop: counterClockwise is not the loop reversed")
        self.assertProblem("meijoLoop: counterClockwise does not close at M01")

    def test_loop_not_closed(self):
        self.tt["meijoLoop"]["clockwise"] = self.tt["meijoLoop"]["clockwise"][:-1]
        self.assertProblem("meijoLoop: clockwise does not close at M01")

    def test_loop_departures_together(self):
        self.tt["meijoLoop"]["dispatch"]["offpeak"]["counterClockwise"] = [0, 600, 1200, 1800, 2400, 3000]
        self.assertProblem("meijoLoop: dispatch.offpeak is not the even, offset schedule")

    def test_loop_guard_too_small(self):
        self.tt["meijoLoop"]["antiSimultaneousGuardSeconds"] = 30
        self.assertProblem("meijoLoop: antiSimultaneousGuardSeconds below 60")

    def test_guard_larger_than_the_peak_gap(self):
        self.tt["meijoLoop"]["antiSimultaneousGuardSeconds"] = 120
        self.assertProblem("meijoLoop: peak departures 94 s apart at M01")

    def test_meiko_through_running_stays_out(self):
        self.tt["meijoLoop"]["meikoThroughRunningInWave1"] = True
        self.assertProblem("meijoLoop: the Meiko Line through running is not in Wave 1")

    def test_airport_express_not_a_subset(self):
        self.pattern("meitetsu:TA|musky")["partialStops"].append("TA03")
        self.assertProblem("airportExpress: stops are not a strict subset of meitetsu:TA|ltdexp")

    def test_airport_run_time(self):
        self.pattern("meitetsu:TA|musky")["oneWaySeconds"] = 1700
        self.assertProblem("meitetsu:TA|musky: a spec run time is the airport's fastest run")

    def test_overtake_needs_a_faster_train(self):
        self.pattern("jrcentral:CF|sectrapid")["oneWaySeconds"] = 3500
        self.pattern("jrcentral:CF|sectrapid")["planningSpeedKmh"] = None
        self.pattern("jrcentral:CF|sectrapid")["oneWayBasis"] = "spec"
        self.assertProblem("jrcentral:CF|sectrapid must stop at fewer stations and run faster")

    def test_hub_missing(self):
        self.tt["transfers"] = [h for h in self.tt["transfers"] if h["hub"] != "sakae"]
        self.assertProblem("transfers: hubs")

    def test_hub_pair_missing(self):
        self.hub("nagoya")["pairs"].pop()
        self.assertProblem("transfers: nagoya pairs must cover every two members on different lines once")

    def test_hub_pair_outside_the_hub(self):
        self.hub("sakae")["pairs"][0]["b"] = "M06"
        self.assertProblem("transfers: sakae pair H10-M06 is not two of its members")

    def test_walk_too_short(self):
        self.hub("chikusa")["pairs"][0]["walkSeconds"] = 30
        self.assertProblem("transfers: chikusa pair CF03-H12 walk must be at least 60 s")

    def test_shinkansen_portal_unknown(self):
        self.tt["shinkansen"]["portals"][0] = "portal-sanyo-kansai"
        self.assertProblem("shinkansen: portals must be")
        self.assertProblem("shinkansen: portal portal-sanyo-kansai is not a Tokaido Shinkansen portal of jp-nagoya")

    def test_shinkansen_stop_without_a_walk(self):
        self.hub("toyohashi")["external"] = []
        self.assertProblem("shinkansen: こだま stops at toyohashi with no walk to the platforms")

    def test_pending_item_missing(self):
        self.tt["pendingItems"] = [p for p in self.tt["pendingItems"] if p["scope"] != "airportExpress"]
        self.assertProblem("pendingItems differ from the data: missing [('airportExpress', 'flightBankWindows')]")

    def test_pending_follows_the_data(self):
        self.pattern("aonami:AN|local")["partialStops"] = ["AN03"]
        self.assertProblem("('aonami:AN|local', 'partialStops')")

    def test_swift_drift_is_caught(self):
        drifted = self.swift.replace('walkSeconds: 120)', 'walkSeconds: 150)', 1)
        self.assertNotEqual(drifted, self.swift)
        found = self.problems(swift=drifted)
        self.assertIn("swift: pairs differ from the JSON", found)
        self.assertIn("swift: NagoyaWave1TimetableSpec.swift is missing", nt.check_swift(self.tt, None))


if __name__ == "__main__":
    unittest.main()
