"""Decision 2416's trial timetable: found again, checked apart from how it was found, and spoiled to see the check bite."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import hanwa_overtake_diagram as trial  # noqa: E402


class HanwaOvertakeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.plan, cls.slow, cls.fast = trial.build()

    def kinds(self, slow, fast=None):
        return {kind for _, _, kind in trial.conflicts(slow, fast or self.fast)}

    def test_the_file_is_what_the_tool_finds(self):
        doc = trial.document(self.plan, self.slow, self.fast)
        self.assertEqual(trial.PLAN.read_text(encoding="utf-8"), trial.text(doc))

    def test_no_conflict_all_day(self):
        self.assertEqual(trial.conflicts(self.slow, self.fast), [])

    def test_every_pass_is_at_a_real_loop(self):
        count = trial.passed(self.slow, self.fast)
        self.assertLessEqual(set(count), set(trial.LOOPS))
        # How many Hanwa trains each Haruka passes on its way by day.
        self.assertEqual(sum(len(extra) for _, extra in self.plan["south"]), 5)
        self.assertEqual(sum(len(extra) for _, extra in self.plan["north"]), 5)

    def test_the_headways_alone_on_one_pair_of_tracks_do_conflict(self):
        slow, fast = trial.lines()
        found = trial.conflicts([r["calls"] for r in slow["runs"]], [r["calls"] for r in fast["runs"]])
        self.assertGreater(len(found), 100)

    def test_a_train_that_does_not_stand_longer_is_caught(self):
        slow = copy.deepcopy(self.slow)
        run = next(r for r in slow if r[0][0] == trial.NORTH and r[0][2] > 10 * 3600 and r[0][2] % 1800 == 1065)
        k = [c[0] for c in run].index("和泉府中")
        for call in run[k:]:
            call[1] -= 156 if call is not run[k] else 0
            call[2] -= 156
        self.assertTrue(self.kinds(slow))

    def test_a_pass_away_from_a_loop_is_caught(self):
        slow = copy.deepcopy(self.slow)
        for run in slow:
            names = [c[0] for c in run]
            if "和泉府中" not in names:
                continue  # into Hineno from Wakayama
            k = names.index("和泉府中")
            if run[0][0] == trial.NORTH and run[k][2] - run[k][1] > 150:
                run[k][0] = "信太山"
                run[k - 1][0] = "和泉府中"
        self.assertIn("passed without a loop", self.kinds(slow))

    def test_a_short_stand_is_caught(self):
        slow = copy.deepcopy(self.slow)
        for run in slow:
            for call in run:
                if call[0] == "上野芝" and call[2] - call[1] > 200:
                    call[2] -= 40
        self.assertIn("too short a stand", self.kinds(slow))

    def test_the_harukas_leg_and_its_airport_side(self):
        _, line = trial.lines()
        kept = {tuple(c) for r in line["runs"] if len(r["calls"]) == 6 for c in r["calls"] if c[0] == "關西機場"}
        moved = {tuple(c) for r in self.fast if len(r) == 6 for c in r if c[0] == "關西機場"}
        self.assertEqual(kept, moved)
        for run in self.fast:
            at = {c[0]: c for c in run}
            if trial.NORTH in at and trial.SOUTH in at:
                a, b = sorted((at[trial.NORTH], at[trial.SOUTH]), key=lambda c: c[1])
                self.assertEqual(b[1] - a[2], trial.HARUKA_LEG)

    def test_every_haruka_keeps_the_half_hours_seconds(self):
        # The runs that begin or end on the way too: the first of the day
        # from Hineno, minutes off, met the airport line's train.
        for way in (1, -1):
            seconds = {c[1 if way == 1 else 2] % 1800 for r in self.fast for c in r[::way][-1:]
                       if c[0] == "關西機場"}
            self.assertEqual(len(seconds), 1, way)

    def test_every_day_ends_where_the_next_begins(self):
        self.assertEqual(sorted(r[0][0] for r in self.fast), sorted(r[-1][0] for r in self.fast))
        empty = trial.positioning()
        self.assertEqual([(r[0][0], r[-1][0]) for r in empty], [(a, b) for a, b, _ in trial.EMPTY])
        # Nor does any Haruka stand on the Hanwa Line's tracks overnight.
        self.assertNotIn(trial.SOUTH, {r[k][0] for r in self.fast for k in (0, -1)})
        self.assertNotIn(trial.SOUTH, trial.HARUKA_OVERNIGHT)
        self.assertEqual({key: sum(at.values()) for key, at in trial.OVERNIGHT.items()}, {"jrwest:R": 28, "jrwest:HRK": 6})

    def test_every_hanwa_train_ends_the_day_where_the_next_begins(self):
        begins = {end: sum(r[0][0] == end for r in self.slow) for end in trial.HANWA_OVERNIGHT}
        self.assertEqual(begins, {end: sum(r[-1][0] == end for r in self.slow) for end in trial.HANWA_OVERNIGHT})
        # All of the depot's leave it to run in the morning, and come back.
        self.assertEqual(begins[trial.SOUTH], trial.HANWA_OVERNIGHT[trial.SOUTH])
        self.assertEqual({r[-1][0] for r in self.slow if r[0][0] == trial.SOUTH}, {trial.NORTH})
        # The times asked for are all trains of the half hour's four.
        late = [r for r in self.slow if r[0][2] >= trial.EVENING_FROM]
        for way in ("south", "north"):
            start = trial.NORTH if way == "south" else "和歌山"
            gone = [(trial.clock(r[0][2]), r[-1][0] == trial.SOUTH) for r in late if r[0][0] == start]
            self.assertEqual(sorted(t for t, depot in gone if not depot), sorted(trial.THROUGH[way]))
            self.assertEqual(sorted(t for t, depot in gone if depot), sorted(trial.TO_DEPOT[way]))

    def test_no_train_waits_at_wakayama_while_the_depot_has_a_siding_free(self):
        # The game would send it into the depot, and another of the depot's
        # would stand at Hineno all night, in the airport line's way.
        self.assertEqual(trial.stays_out_of_order(self.slow), [])
        last = max((r for r in self.slow if r[0][0] == "和歌山" and r[-1][0] == trial.NORTH), key=lambda r: r[0][2])
        fewer = [r for r in self.slow if r is not last]
        self.assertIn("和歌山", {end for end, _ in trial.stays_out_of_order(fewer)})

    def test_the_last_from_hineno_leaves_before_wakayama_wants_its_train(self):
        # At 08:28 it was sent empty to Wakayama instead, and its run was lost.
        out = sorted(trial.clock(r[0][2]) for r in self.slow if r[0][0] == trial.SOUTH)
        self.assertEqual(tuple(out), trial.FROM_DEPOT)
        self.assertLess(out[-1], "08:12")
        for way, start in (("south", trial.NORTH), ("north", "和歌山")):
            gone = [trial.clock(r[0][2]) for r in self.slow if r[0][0] == start and r[0][2] < trial.MORNING_UNTIL[way]]
            self.assertEqual(tuple(gone), trial.MORNING[way])

    def test_the_depot_has_time_to_send_each_train_out(self):
        # After a train from Wakayama the depot's next comes out only when
        # that is gone; sooner, it was brought out first and held the other.
        # Before one, it is gone five minutes earlier.
        at = sorted((next(c for c in r if c[0] == trial.SOUTH)[2], r[0][0] == trial.SOUTH) for r in self.slow
                    if trial.heads(r) == "north" and r[0][2] < trial.MORNING_UNTIL["north"])
        last = max(t for t, depot in at if depot)
        for (a, was), (b, now) in zip(at, at[1:]):
            if b <= last:
                self.assertGreaterEqual(b - a, 300 if was else 490)
        # When its first comes out, seven minutes before it leaves, each end
        # wants within the hour all it still has of the night's: under the
        # simple rules the game sends one more into the siding just left.
        first = min(t for t, depot in at if depot) - 7 * 60
        for end in (trial.NORTH, "和歌山"):
            left = sorted(r[0][2] for r in self.slow if r[0][0] == end)[:trial.HANWA_OVERNIGHT[end]]
            self.assertLessEqual(left[-1], first + 3600, end)

    def test_no_train_is_in_the_harukas_way_where_it_comes_onto_the_line(self):
        for fast in self.fast:
            at = {c[0]: c for c in fast}
            if not {trial.NORTH, trial.SOUTH} <= set(at):
                continue
            south = at[trial.NORTH][1] < at[trial.SOUTH][1]
            for slow in self.slow:
                if south and slow[0][0] == trial.NORTH:
                    after = slow[0][2] - at[trial.NORTH][2]
                    self.assertFalse(-trial.BEHIND < after < trial.CLEAR_AT_TENNOJI, trial.clock(slow[0][2]))
                elif not south and trial.heads(slow) == "north":
                    before = at[trial.SOUTH][1] - next(c for c in slow if c[0] == trial.SOUTH)[2]
                    # At dawn, before the last of the depot's is out, a train
                    # from Wakayama may be a few minutes late at Tennoji.
                    dawn = trial.clock(slow[0][2]) in trial.MORNING["north"][:6] + trial.FROM_DEPOT
                    self.assertFalse(0 <= before < (trial.BEHIND if dawn else trial.CLEAR_AT_HINENO) - 1,
                                     trial.clock(slow[0][2]))

    def test_the_last_toward_the_airport_do_not_shut_each_other_in(self):
        late = [r for r in self.fast if r[0][0] == "京都" and r[-1][0] != "關西機場"]
        self.assertEqual([r[-1][0] for r in late], [trial.NORTH, "大阪"])

    def test_the_packs_trips_are_the_plans(self):
        out = trial.trips()
        self.assertEqual(set(out), set(trial.OVERNIGHT))
        slow, _ = trial.lines()
        rows, stands = out["jrwest:R"]
        self.assertEqual(len(rows), len(self.slow))
        longer = {(n, slow["stops"][i]): s for n, i, s in stands}
        for n, run in enumerate(self.slow):
            self.assertEqual(rows[n][1::2], [c[2] for c in run])
            self.assertEqual({k[1]: s for k, s in longer.items() if k[0] == n},
                             {c[0]: c[2] - c[1] for c in run[1:-1] if c[2] - c[1] != trial.CALL})
        self.assertEqual(len(out["jrwest:HRK"][0]) + len(trial.EMPTY), len(self.fast))

    def test_times_run_forward_and_calls_keep_their_length(self):
        for run in self.slow:
            for before, after in zip(run, run[1:]):
                self.assertGreater(after[1], before[2])
            for call in run[1:-1]:
                self.assertLessEqual(25, call[2] - call[1])
                self.assertLessEqual(call[2] - call[1], trial.LONGEST_CALL)

    def test_the_day_is_full_between_a_thinner_morning_and_evening(self):
        south = [r[0][2] for r in self.slow if r[0][0] == trial.NORTH]
        thin = [s for s in south if s < trial.MORNING_UNTIL["south"]]
        self.assertEqual(len(thin), 12)
        hours = [sum(h * 3600 <= s < (h + 1) * 3600 for s in south) for h in range(7, 21)]
        self.assertEqual(set(hours), {8})


if __name__ == "__main__":
    unittest.main()
