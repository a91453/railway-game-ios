"""B8 timetable, connection and shared-resource counterexamples."""
from collections import Counter
from contextlib import redirect_stdout
from copy import deepcopy
from io import StringIO
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import quad_jrwest_a_connections as b8  # noqa: E402


class Connections(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.quad, cls.diagram, cls.spec = b8.load_inputs()
        cls.stations = {s["code"]: s for s in cls.quad["stations"]}
        cls.policy = cls.spec["resources"]
        cls.trains, cls.locks, cls.results, cls.collisions = b8.evaluate(cls.quad, cls.diagram, cls.spec)

    def test_full_trial_preserves_inputs_and_reserves_even_non_passenger_slots(self):
        self.assertEqual((self.quad, self.diagram, self.spec), b8.load_inputs())
        self.assertEqual(len(self.trains), 150)
        self.assertEqual(sum(len(r["calls"]) for r in self.trains.values()), 3594)
        self.assertEqual(self.collisions, [])
        self.assertEqual(list(b8.conflicts(self.locks)), [])
        self.assertEqual({w.kind for w in self.locks}, {"section", "switch", "face", "crossing", "siding"})
        for kind in ("F", "T"):
            ids = {name for name, r in self.trains.items() if r["service"] == kind}
            self.assertEqual(len(ids), 2)
            for name in ids:
                self.assertTrue(any(w.train == name and w.kind == "section" for w in self.locks))
                self.assertTrue(any(w.train == name and w.key == "in-E" + self.trains[name]["direction"]
                                    and w.station == "JR-A54" for w in self.locks))

    def test_all_guarantees_still_hold_after_propagation(self):
        self.assertEqual(len(self.results), 192)
        self.assertEqual(Counter(reason for _, _, reason in self.results),
                         {"": 152, "超過120秒": 24, "占用衝突/switch": 15, "占用衝突/face": 1})
        for p, wait, reason in self.results:
            source, target = self.trains[p.feeder], self.trains[p.receiver]
            self.assertEqual(source["direction"], target["direction"])
            a, b = b8.at(source, p.code), b8.at(target, p.code)
            if reason:
                self.assertGreater(a["arrSec"] + p.seconds, b["depSec"])
            else:
                self.assertLessEqual(wait, 120)
                self.assertLessEqual(a["arrSec"] + p.seconds, b["depSec"])
            if p.code == "JR-A54":
                self.assertEqual(a["faceID"], b["faceID"])
                self.assertLessEqual(a["depSec"] + 30, b["arrSec"])

    def test_osaka_local_and_rapid_share_section_but_not_face(self):
        pairs = [(p, wait, reason) for p, wait, reason in self.results if p.code == "JR-A47"]
        self.assertEqual(len(pairs), 32)
        self.assertEqual(Counter((p.feeder[0], p.receiver[0]) for p, _, _ in pairs),
                         {("R", "P"): 16, ("P", "R"): 16})
        for p, wait, reason in pairs:
            self.assertEqual((p.seconds, wait, reason), (60, 0, ""))
            for name in (p.feeder, p.receiver):
                run = self.trains[name]
                for code in ("JR-A46", "JR-A47"):
                    c = b8.at(run, code)
                    line = "L" + run["direction"]
                    self.assertEqual((c["entry"], c["exit"]), (line, line))
                    self.assertEqual(c["trackKey"], ("E" if name.startswith("R") else "L") + run["direction"])

    def test_amagasaki_cross_island_both_ways_and_downstream_shift(self):
        pairs = [(p, wait, reason) for p, wait, reason in self.results if p.code == "JR-A49"]
        self.assertEqual(Counter((p.feeder[0], p.receiver[0]) for p, _, _ in pairs),
                         {("S", "P"): 16, ("P", "S"): 16})
        self.assertEqual(Counter(wait for _, wait, _ in pairs), {31: 8, 29: 8, 1: 8, 0: 8})
        for p, wait, reason in pairs:
            self.assertEqual((p.seconds, reason), (180, ""))
            if wait == 31:
                before = next(r for r in self.diagram["runs"] if r["id"] == p.receiver)
                after = self.trains[p.receiver]
                self.assertEqual(b8.at(after, "JR-A49")["depSec"], b8.at(before, "JR-A49")["depSec"] + 31)
                self.assertEqual(b8.at(after, "JR-A50")["arrSec"], b8.at(before, "JR-A50")["arrSec"] + 31)
                self.assertEqual(b8.at(after, "JR-A48"), dict(b8.at(before, "JR-A48"), entry="ED", exit="ED"))

    def test_change_level_and_unconfirmed_island(self):
        spec = deepcopy(self.spec)
        spec["hubs"]["JR-A49"]["path"] = "changeLevel"
        pairs = list(b8.requests(self.trains.values(), spec, self.diagram["windowSec"]))
        self.assertEqual({p.seconds for p in pairs if p.code == "JR-A49"}, {240})
        spec["hubs"]["JR-A49"]["path"] = "sameIsland"
        with self.assertRaisesRegex(ValueError, "island not confirmed"):
            b8.evaluate(self.quad, self.diagram, spec)

    def test_morning_authorization_covers_both_directions_and_passes(self):
        for name in self.spec["morning"]["outerSpans"]:
            r = self.trains[name]
            side = r["direction"]
            for code in ("JR-A41", "JR-A52", "JR-A58"):
                c = b8.at(r, code)
                self.assertEqual(c["faceID"], code[3:] + "-E" + side)
                self.assertFalse(next(f["daytimeEnabled"] for f in self.stations[code]["faces"]
                                      if f["faceID"] == c["faceID"]))
            self.assertEqual(b8.at(r, "JR-A54")["trackKey"], "E" + side + "_STOP")
            self.assertEqual(b8.at(r, "JR-A57")["trackKey"], "L" + side)
            for code in ("JR-A39", "JR-A40", "JR-A42", "JR-A43", "JR-A44", "JR-A45"):
                c = b8.at(r, code)
                self.assertEqual((c["entry"], c["trackKey"], c["exit"], c["faceID"]),
                                 ("E" + side, "E" + side, "E" + side, None))
            self.assertNotEqual(b8.at(r, "JR-A38")["entry"], b8.at(r, "JR-A38")["exit"])

    def test_peak_stop_rejects_daytime_wrong_train_and_wrong_service(self):
        for name in self.spec["morning"]["outerSpans"]:
            r = self.trains[name]
            for code in ("JR-A41", "JR-A52", "JR-A58"):
                c = b8.at(r, code)
                for run, call in ((r, dict(c, arrSec=43200, depSec=43230)), (dict(r, id="extra"), c),
                                  (dict(r, service="R"), c), (r, dict(c, arrSec=32390, depSec=32410))):
                    with self.subTest(code=code, train=run["id"]), self.assertRaisesRegex(ValueError, "unauthorized"):
                        b8.check_face(self.stations[code], call, run, self.spec["morning"])

    def test_wrong_morning_crossover_rejected(self):
        spec = deepcopy(self.spec)
        spec["morning"]["outerSpans"]["Rm-D-A31/L-24360"][0][1] = "JR-A57"
        with self.assertRaisesRegex(ValueError, "morning span"):
            b8.evaluate(self.quad, self.diagram, spec)

    def test_other_system_and_retired_numbers_not_available(self):
        r = next(r for r in self.trains.values() if r["service"] == "S" and r["direction"] == "D")
        for code, forbidden in (("JR-A46", [1, 2]), ("JR-A47", [21, 22, 23, 24]),
                                ("JR-A49", [2, 3, 6, 7]), ("JR-A63", [6])):
            for number in forbidden:
                with self.subTest(code=code, number=number):
                    call = dict(b8.at(r, code), publicNumber=number)
                    with self.assertRaisesRegex(ValueError, "excluded"):
                        b8.check_face(self.stations[code], call, r, self.spec["morning"])
                    station = deepcopy(self.stations[code])
                    face = next(f for f in station["faces"] if f["faceID"] == call["faceID"])
                    face["publicNumber"] = number
                    with self.assertRaisesRegex(ValueError, "excluded"):
                        b8.check_face(station, call, r, self.spec["morning"])

    def test_kobe_siding_length(self):
        call = dict(faceID="A63-EU_LOOP", trackKey="EU_LOOP", arrSec=40000, depSec=40030)
        for cars in (8, 12):
            r = dict(direction="U", cars=cars)
            if cars == 8:
                b8.check_face(self.stations["JR-A63"], call, r, self.spec["morning"])
            else:
                with self.assertRaisesRegex(ValueError, "length"):
                    b8.check_face(self.stations["JR-A63"], call, r, self.spec["morning"])

    def test_ashiya_overtake_needs_both_switches_clear(self):
        for when, expected in ((36039, "in-ED"), (36040, None), (36140, None), (36141, "out-ED")):
            spec = deepcopy(self.spec)
            spec["ashiyaOvertake"]["pass"]["atSec"] = when
            overlap = list(b8.conflicts(b8.example_locks(spec, self.stations)))
            self.assertEqual([a.key for a, _ in overlap], [expected] if expected else [])
        spec["ashiyaOvertake"]["stop"]["track"] = "ED"
        with self.assertRaisesRegex(ValueError, "Ashiya"):
            b8.evaluate(self.quad, self.diagram, spec)

    def test_ashiya_shared_switch_conflict_rejects_trial_before_holds(self):
        spec = deepcopy(self.spec)
        spec["ashiyaOvertake"]["pass"]["atSec"] = 36005
        _, _, results, conflicts = b8.evaluate(self.quad, self.diagram, spec)
        self.assertEqual(results, [])
        self.assertEqual([a.resource for a, _ in conflicts], [("JR-A54", "switch", "in-ED")])

    def test_branch_diamond_and_turnback_clearance(self):
        turns = [w for w in self.locks if w.station == "JR-A49" and w.kind == "siding"]
        self.assertEqual([(w.start, w.end) for w in turns], [(17100, 18570), (83700, 85170)])
        diamond = [w for w in self.locks if w.key == "branches"]
        self.assertEqual(len(diamond), 60)
        entry = next(w for w in diamond if w.train == turns[0].train)
        self.assertEqual((entry.start, entry.end), (17090, 17190))
        main_switch = next(w for w in self.locks if w.train == entry.train and
                           w.station == "JR-A49" and w.key == "out-LD")
        self.assertEqual(main_switch.end, entry.end)
        straight = b8.Lock("JR-A49", "switch", "out-LD", 17160, 17200, "straight")
        self.assertEqual(len(list(b8.conflicts([main_switch, straight]))), 1)
        for t, n in ((17189, 1), (17190, 0)):
            other = b8.Lock("JR-A49", "crossing", "branches", t, t + 30, "branch")
            self.assertEqual(len(list(b8.conflicts(diamond + [other]))), n)
        # Opposite directions and different branch switches still share a diamond.
        a = next(w for w in diamond if "Takarazuka" in w.train)
        b = next(w for w in diamond if "Tozai" in w.train)
        other = b8.Lock(b.station, b.kind, b.key, a.start, a.end, b.train)
        self.assertEqual(len(list(b8.conflicts([a, other]))), 1)

    def test_last_service_changes_to_local_before_depot(self):
        trial = [w for w in self.locks if w.train == "last-S"]
        self.assertEqual([(w.key, w.start) for w in trial if w.kind == "section"],
                         [("ED>JR-A64", 86280), ("LD>depot", 86430)])
        self.assertTrue(any(w.station == "JR-A64" and w.kind == "crossing" for w in trial))
        for patch in ({"tracks": ["ED", "ED"]}, {"atSec": 30}, {"to": "JR-A63"}):
            spec = deepcopy(self.spec)
            spec["hyogo"].update(patch)
            with self.assertRaisesRegex(ValueError, "Hyogo"):
                list(b8.example_locks(spec, self.stations))

    def test_contract_cannot_disable_guards(self):
        for patch in ({"maxHoldSec": 121}, {"rejectWaitCycles": False}, {"testDataOnly": False}):
            with self.assertRaises(ValueError):
                b8.validate_spec(dict(self.spec, **patch), self.quad, self.diagram, self.stations)

    def test_b2_walk_cannot_drop_a_pass_or_stop_on_peak_face(self):
        for code in ("JR-A39", "JR-A41"):
            diagram = deepcopy(self.diagram)
            run = next(r for r in diagram["runs"] if r["service"] == "R" and r["direction"] == "D")
            call = b8.at(run, code)
            if code == "JR-A39":
                run["calls"].remove(call)
            else:
                call.update(trackKey="ED", faceID="A41-ED")
            with self.assertRaisesRegex(ValueError, "section walk|closed or mismatched face"):
                b8.evaluate(self.quad, diagram, self.spec)


class HoldTests(unittest.TestCase):
    def setUp(self):
        self.spec = b8.load_inputs()[2]

    @staticmethod
    def train(name, track, arr, dep):
        call = dict(code="JR-A47", trackKey=track, entry=track, exit=track, faceID="A47-" + track,
                    arrSec=arr, depSec=dep)
        return dict(id=name, calls=[call], origin="east", destination="west")

    def trial(self, trains, pairs, fixed=None):
        return b8.schedule(trains, pairs, {}, self.spec["resources"], fixed or [], self.spec["maxHoldSec"])

    def test_120_is_inclusive_and_121_is_a_miss(self):
        for seconds in (120, 121):
            trains = [self.train("R", "ED", 43000, 43030), self.train("P", "LD", 42900, 43060 - seconds)]
            pair = b8.Pair("JR-A47", "R", "P", "sameIsland", 60)
            final, _, results, collisions = self.trial(trains, [pair])
            self.assertFalse(collisions)
            self.assertEqual(results, [(pair, seconds, "" if seconds == 120 else "超過120秒")])
            self.assertEqual(final["P"]["calls"][0]["depSec"], 43060 if seconds == 120 else 42939)

    def test_cancel_both_waits_and_report_cycle_even_when_under_limit(self):
        trains = [self.train("R", "ED", 43000, 43030), self.train("P", "LD", 43000, 43030)]
        pairs = [b8.Pair("JR-A47", x, y, "sameIsland", 60) for x, y in (("R", "P"), ("P", "R"))]
        result = self.trial(trains, pairs)
        self.assertEqual(result[0], {r["id"]: r for r in trains})
        self.assertEqual({(wait, reason) for _, wait, reason in result[2]}, {(30, "循環等待")})
        output = StringIO()
        with redirect_stdout(output):
            b8.report(self.spec, *result)
        self.assertIn("循環等待=2", output.getvalue())
        self.assertIn("達成 0 失接 2", output.getvalue())

    def test_multiple_feeders_cannot_stack_holds_beyond_cap(self):
        trains = [self.train("R", "ED", 43000, 43030), self.train("S", "ED", 43070, 43100),
                  self.train("P", "LD", 42900, 43000)]
        pairs = [b8.Pair("JR-A47", x, "P", "sameIsland", 60) for x in ("R", "S")]
        final, _, results, collisions = self.trial(trains, pairs)
        self.assertEqual(final["P"]["calls"][0]["depSec"], 43060)
        self.assertEqual(results, [(pairs[0], 60, ""), (pairs[1], 70, "超過120秒")])
        self.assertFalse(collisions)

    def test_indirect_cycle_excludes_unrelated_wait(self):
        pairs = [b8.Pair("JR-A47", x, y, "sameIsland", 60) for x, y in ("AB", "BC", "CA", "AD")]
        self.assertEqual(set(b8.wait_cycles(pairs)), set(pairs[:3]))

    def test_blocked_hold_rolls_back_all_reservations(self):
        trains = [self.train("R", "ED", 43000, 43030), self.train("P", "LD", 42900, 43000)]
        fixed = [b8.Lock("JR-A47", "switch", "out-LD", 43050, 43080, "third")]
        pair = b8.Pair("JR-A47", "R", "P", "sameIsland", 60)
        before = self.trial(trains, [], fixed)
        after = self.trial(trains, [pair], fixed)
        self.assertEqual(before[:2], after[:2])
        self.assertEqual(after[2], [(pair, 60, "占用衝突/switch")])
        self.assertFalse(after[3])


if __name__ == "__main__":
    unittest.main()
