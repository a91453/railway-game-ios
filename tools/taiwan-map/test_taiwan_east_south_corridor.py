"""Decision 1388. All mutations stay in memory."""
import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import taiwan_east_south_corridor_contracts as corridor  # noqa: E402


class Corridor(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = corridor.load_data()

    def setUp(self):
        self.data = copy.deepcopy(self.original)
        self.spec = self.data["spec"]
        self.lines = self.spec["lines"]
        self.south = self.lines["南迴線"]
        self.schedule = self.data["schedule"]
        self.trains = {t["train"]: t["stops"] for t in self.schedule["trains"]}
        self.plan = self.data["branch"]["spec"]["platforms"]

    def rejects(self, pattern):
        with self.assertRaisesRegex(ValueError, pattern):
            corridor.validate(self.data)

    def stop(self, number, name):
        return next(s for s in self.trains[number] if s["name"] == name)

    def test_route_joins_once_and_branches_before_suao(self):
        result = corridor.validate(self.data)
        route = result["route"]
        self.assertEqual((route[0], route[-1], len(route)), ("八堵", "枋寮", 75))
        self.assertNotIn("蘇澳", route)
        for name in ("蘇澳新", "花蓮", "臺東", "枋寮"):
            self.assertEqual(route.count(name), 1)
        self.assertEqual(route[-12:], self.south["stations"][::-1])
        self.assertEqual(self.data, self.original)

    def test_report(self):
        report = corridor.report(self.spec, corridor.validate(self.data))
        for item in ("40 班全數 stop=false", "411/162", "3003/164", "估時提示 17", "推估同時在線 11",
                     "243.5625 m", "35.5625 m", "284.15625 m", "44.15625 m", "康樂｜200｜2｜未知",
                     "金崙｜240｜13｜289.0", "瀧溪｜200｜2｜252.7", "1402 月台 m"):
            self.assertIn(item, report)

    def test_not_runtime_data(self):
        self.spec["testDataOnly"] = 1
        self.rejects("testDataOnly")

    def test_junction_identity(self):
        self.spec["junctions"][1]["code"] = "6000"
        self.rejects("花蓮 code")

    def test_broken_connection(self):
        self.spec["junctions"][2]["lines"][1] = "屏東線"
        self.rejects("臺東 lines")

    def test_pingtung_must_reach_same_location(self):
        station = self.data["branch"]["tra"]["屏東線"]["stations"][-1]
        self.assertEqual(station["name"], "枋寮")
        station["lat"] += 0.01
        self.rejects("枋寮 coordinates")

    def test_missing_station(self):
        self.lines["北迴線"]["stations"].pop(0)
        self.rejects("北迴線 stations")

    def test_gap_between_segments(self):
        self.lines["臺東線"]["segments"][2]["from"] = "大富"
        self.rejects("continuity")

    def test_changed_track_count(self):
        self.lines["臺東線"]["segments"][4]["tracks"] = 2
        self.rejects("redundant split|tracks")

    def test_electrification_independent_of_track_count(self):
        self.south["segments"][0]["electrified"] = False
        self.rejects("electrified")

    def test_no_meet_at_neishi(self):
        section = self.south["segments"][0]
        section["passing"].insert(1, "內獅")
        section["no_passing"].clear()
        self.rejects("passing")

    def test_no_meet_at_ruihe(self):
        self.lines["臺東線"]["segments"][6]["passing"].insert(5, "瑞和")
        self.rejects("passing")

    def test_no_simultaneous_calls_at_neishi(self):
        self.stop("727", "內獅").update(arrSec=45600, depSec=46010)
        self.stop("3018", "內獅").update(arrSec=45995, depSec=46005, stop=True)
        self.rejects("內獅 no passing track")

    def test_no_signal_allows_passengers(self):
        for name in ("枋野", "中央號誌", "古莊號誌"):
            with self.subTest(name=name):
                signal = self.south["signals"][name]
                signal["allows_passenger_stop"] = True
                self.rejects(name + " allows_passenger_stop")
                signal["allows_passenger_stop"] = False

    def test_boundary_is_not_an_extra_loop(self):
        self.south["signals"]["中央號誌"]["has_passing_loop"] = True
        self.rejects("has_passing_loop")

    def test_reject_single_track_override(self):
        self.south["segments"][1]["tracks"] = 1
        self.rejects("redundant split|tracks")

    def test_fraction_is_not_a_chainage(self):
        self.south["partial"]["parallel_fraction"] = 1
        self.rejects("parallel_fraction")

    def test_44_trains_but_40_passes(self):
        self.assertEqual(len(self.trains), 44)
        flags = [s["stop"] for stops in self.trains.values() for s in stops if s["name"] == "枋野"]
        self.assertEqual(flags, [False] * 40)
        self.assertEqual({n for n, stops in self.trains.items() if len(stops) < 12},
                         {"3303", "3310", "402", "417"})

    def test_missing_train(self):
        self.schedule["trains"].pop()
        self.rejects("trains")

    def test_wrong_day(self):
        self.schedule["date"] = "20261020"
        self.rejects("date")

    def test_out_of_order_departures(self):
        self.schedule["trains"].reverse()
        self.rejects("departure order")

    def test_truncated_full_run_does_not_become_a_short_turn(self):
        self.trains["3006"].pop()
        self.rejects("short_turns")

    def test_duplicate_train(self):
        self.schedule["trains"][0]["train"] = "411"
        self.rejects("duplicate train")

    def test_passenger_call_at_fangye(self):
        self.stop("411", "枋野")["stop"] = True
        self.rejects("411 枋野 stop")

    def test_numeric_false_is_not_boolean(self):
        self.stop("162", "枋野")["stop"] = 0
        self.rejects("boolean")

    def test_skip_even_when_renumbered(self):
        self.trains["162"].remove(self.stop("162", "內獅"))
        for i, stop in enumerate(self.trains["162"], 1):
            stop["order"] = i
        self.rejects("162 station sequence")

    def test_wrong_order_value(self):
        self.stop("411", "大武")["order"] += 1
        self.rejects("order")

    def test_arrival_before_previous_departure(self):
        self.stop("411", "大武")["arrSec"] = self.stop("411", "枋野")["depSec"] - 1
        self.rejects("大武 times")

    def test_negative_dwell(self):
        stop = self.stop("162", "大武")
        stop["depSec"] = stop["arrSec"] - 1
        self.rejects("times")

    def test_dwell_at_pass(self):
        self.stop("411", "枋野")["depSec"] += 1
        self.rejects("枋野 pass")

    def test_real_calls_conflict_fails_check(self):
        self.stop("3310", "加祿").update(arrSec=24650, depSec=24650)
        result = corridor.analyse(self.schedule, self.south)
        self.assertIn(["枋寮", "加祿", "3303", "3310", 24650, 24720], result["conflicts"])
        self.rejects("single-track conflict.*3303.*3310")

    def test_block_includes_neishi_dwell_even_if_edges_do_not_overlap(self):
        def train(number, names):
            return {"train": number, "stops": [
                dict(name=n, arrSec=a, depSec=d, stop=True)
                for n, (a, d) in zip(names, [(1, 2), (10, 20), (30, 31)])]}
        names = ["加祿", "內獅", "枋山"]
        sample = {"trains": [train("E", names), train("W", names[::-1])]}
        result = corridor.analyse(sample, self.south)
        self.assertEqual(result["conflicts"], [["加祿", "枋山", "E", "W", 2, 30]])

    def test_touching_intervals_and_same_direction_do_not_conflict(self):
        def event(t):
            return dict(arrSec=t, depSec=t, stop=True)
        paths = {"A": {"x": event(1), "y": event(5)}, "B": {"x": event(2), "y": event(4)},
                 "C": {"y": event(5), "x": event(9)}}
        self.assertEqual(list(corridor.overlaps(paths, "x", "y")), [])
        paths["C"]["y"] = event(4)
        paths["C"]["x"]["stop"] = False
        self.assertEqual(list(corridor.overlaps(paths, "x", "y")), [(["A", "C", 4, 5], False)])

    def test_actual_hints_and_double_pairs(self):
        result = corridor.analyse(self.schedule, self.south)
        self.assertEqual(result["conflicts"], [])
        self.assertEqual(len(result["hints"]), 17)
        self.assertIn(["加祿", "枋山", "727", "3018", 45991, 46020], result["hints"])
        self.assertEqual(len(result["outer"]), 11)
        self.assertEqual(len(result["double"]), 11)
        self.assertIn(["411", "162", 23854, 24569], result["outer"])
        self.assertIn(["411", "162", 23981, 24433], result["double"])
        self.assertIn(["3003", "164", 30442, 30464], result["double"])
        self.assertIn(["301", "164", 29861, 30464], result["double"])

    def test_outer_overlap_does_not_guarantee_double_overlap(self):
        sample = {"trains": [{"train": n, "stops": self.trains[n]} for n in ("411", "162")]}
        self.stop("162", "枋野").update(arrSec=23890, depSec=23890)
        result = corridor.analyse(sample, self.south)
        self.assertEqual(result["outer"], [["411", "162", 23854, 23890]])
        self.assertEqual(result["double"], [])
        self.assertEqual(result["hints"][0][:2], ["枋野", "中央號誌"])

    def test_time_drift_with_same_pair_count(self):
        self.stop("411", "枋野").update(arrSec=23860, depSec=23860)
        self.rejects("estimated_double_pairs")

    def test_missing_1372_station(self):
        self.spec["platforms"]["stations"].remove("池上")
        self.rejects("1372 stations")

    def plan_of(self, name):
        return next(s for s in self.plan["stations"] if s["name"] == name)

    def test_every_south_emu3000_call_has_a_platform(self):
        rows = corridor.validate(self.data)["platforms"]
        self.assertEqual(len(rows), 28)
        self.assertEqual([n for n, plan, _, _ in rows if plan is None], [])
        self.assertEqual([(n, plan, count) for n, plan, count, _ in rows if count],
                         [("臺東", 300, 26), ("康樂", 200, 2), ("知本", 300, 23), ("太麻里", 300, 19),
                          ("金崙", 240, 13), ("瀧溪", 200, 2), ("大武", 300, 19), ("枋寮", 300, 26)])
        self.assertEqual([n for n, _, _, chord in rows if chord is None], ["鳳林", "光復", "瑞穗", "池上", "康樂"])

    def test_missing_observed_stop(self):
        del self.spec["platforms"]["south_emu3000_calls"]["瀧溪"]
        self.rejects("south_emu3000_calls")

    def test_south_emu3000_call_without_a_platform(self):
        route = corridor.validate(copy.deepcopy(self.data))["route"]
        emu = dict(self.spec["platforms"]["south_emu3000_calls"], 加祿=1)
        self.spec["platforms"]["south_emu3000_calls"] = emu
        with self.assertRaisesRegex(ValueError, r"without a 1402 platform: \['加祿'\]"):
            corridor.check_platforms(self.data, route, emu)

    def test_conservative_south_stations_seat_no_emu3000(self):
        self.assertEqual(self.spec["platforms"]["south_emu3000_short"], ["康樂", "金崙", "瀧溪"])
        minimum = self.spec["platforms"]["consists"]["EMU3000"]["minimum_m"]
        for name in ("康樂", "金崙", "瀧溪"):
            self.assertLess(self.plan_of(name)["plannedMetres"], minimum)
        self.spec["platforms"]["south_emu3000_short"].remove("金崙")
        self.rejects("south_emu3000_short")

    def test_short_emu_platform(self):
        self.plan_of("金崙")["shortFor"] = ["PUSHPULL"]
        self.rejects("金崙 shortFor")

    def test_short_pp_platform(self):
        self.plan_of("鹿野")["shortFor"] = []
        self.rejects("鹿野 shortFor")

    def test_osm_longer_reading_is_not_the_platform(self):
        self.plan_of("瀧溪").update(plannedMetres=252, shortFor=["PUSHPULL"])
        self.rejects("瀧溪 plannedMetres")

    def test_osm_reading_is_the_bundled_span(self):
        self.plan_of("南澳").update(readings={"osm": 311}, plannedMetres=311)
        self.rejects("南澳 OSM reading 311 m, span 308.9 m")

    def test_osm_reading_without_a_measured_span(self):
        self.plan_of("鳳林")["readings"]["osm"] = 300
        self.rejects("鳳林 OSM reading 300 beside span None")

    def test_no_rounding_away_a_world_unit(self):
        self.plan["consists"]["EMU3000"]["required"] -= 1
        self.rejects("EMU3000")

    def test_changed_standard_gap(self):
        self.spec["platforms"]["consists"]["PUSHPULL"]["shortfall_m"] = 44.16
        self.rejects("PUSHPULL")


if __name__ == "__main__":
    unittest.main()
