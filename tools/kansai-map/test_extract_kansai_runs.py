#!/usr/bin/env python3
"""`extract_kansai_runs.py` (decisions 1262 and 1266): each line's day laid
out from its headways, the rings' laps, where each file of the pack says
it comes from, and the pack's railway files made again from `staged/`
byte for byte the ones the game bundles.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import contextlib
import filecmp
import io
import os
import shutil
import sys
import tempfile
import unittest
import warnings

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import extract_kansai_runs as er  # noqa: E402
import kansai_contracts as kc  # noqa: E402

BUNDLED = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "MapPacks", "kansai")
HOUR = 3600


def line(names, runs, dwells, loop=False):
    """A line as `staged/<system>.json` has one: its stations, the seconds
    between each and the next, and each station's dwell."""
    out = {"id": "T", "stations": [{"name": name} for name in names], "segs": [{"run": run} for run in runs], "dwellSec": dwells}
    if loop:
        out["loop"] = True
    return out


class LeavesTests(unittest.TestCase):
    def test_the_peaks_and_the_rest_of_the_day(self):
        service = {"first": 6 * HOUR, "last": 10 * HOUR, "peak": 900, "offpeak": 1800}
        times = er.leaves(service)
        self.assertEqual(times[0], 6 * HOUR)
        self.assertLessEqual(times[-1], service["last"])
        gaps = [b - a for a, b in zip(times, times[1:])]
        # Off-peak before 7:00, every 15 minutes from 7:00 to 9:30, then off-peak.
        self.assertEqual(gaps[:2], [1800, 1800])
        self.assertIn(7 * HOUR, times)
        self.assertEqual({gap for at, gap in zip(times, gaps) if 7 * HOUR <= at < 9 * HOUR + 30 * 60}, {900})
        self.assertEqual({gap for at, gap in zip(times, gaps) if at >= 9 * HOUR + 30 * 60}, {1800})

    def test_the_last_train_is_kept_when_it_falls_on_the_headway(self):
        self.assertEqual(er.leaves({"first": 0, "last": 600, "peak": 300, "offpeak": 300}), [0, 300, 600])
        self.assertEqual(er.leaves({"first": 0, "last": 599, "peak": 300, "offpeak": 300}), [0, 300])


class KindsTests(unittest.TestCase):
    def test_a_line_of_one_kind(self):
        self.assertEqual(er.kinds_of({}, [0, 1, 2]), [None, None, None])

    def test_a_kind_with_a_share_takes_the_first_slot_that_long_after_its_last(self):
        fast = {"name": "Fast", "between": ("A", "B"), "share": 900}
        slow = {"name": "Slow", "between": ("A", "C"), "share": None}
        kinds = er.kinds_of({"kinds": [slow, fast]}, [0, 300, 600, 900, 1200, 1500, 1800])
        self.assertEqual([k["name"] for k in kinds], ["Fast", "Slow", "Slow", "Fast", "Slow", "Slow", "Fast"])


class DayTripsTests(unittest.TestCase):
    def test_every_trip_calls_everywhere_both_ways(self):
        it = line(["A", "B", "C"], [100, 200], [0, 30, 0])
        service = {"first": 0, "last": 600, "peak": 600, "offpeak": 600}
        trips = er.day_trips(it, service)
        self.assertEqual(len(trips), 4)
        self.assertEqual(trips[0], [0, 0, 1, 130, 2, 330])
        self.assertEqual(trips[1], [0, 600, 1, 730, 2, 930])
        # Toward the first station, timed from where every kind is (here
        # the last station): leaving C at the same second a train leaves A.
        self.assertEqual(trips[2], [2, 0, 1, 200, 0, 330])

    def test_a_kind_runs_between_its_own_stations(self):
        it = line(["A", "B", "C"], [100, 100], [0, 0, 0])
        service = {"first": 0, "last": 0, "peak": 600, "offpeak": 600,
                   "kinds": [{"name": "Short", "between": ("A", "B"), "share": None}]}
        trips = er.day_trips(it, service)
        self.assertEqual(trips, [[0, 0, 1, 100], [1, 0, 0, 100]])

    def test_a_ring_laps_back_to_where_it_began(self):
        ring = line(["A", "B", "C"], [100, 100, 100], [20, 20, 20], loop=True)
        trips = er.ring_trips(ring, {"first": 0, "last": 0, "peak": 600, "offpeak": 600})
        self.assertEqual(trips, [[0, 0, 1, 120, 2, 240, 0, 360], [0, 0, 2, 120, 1, 240, 0, 360]])

    def test_a_ring_with_a_run_missing_is_refused(self):
        ring = line(["A", "B", "C"], [100, 100], [20, 20, 20], loop=True)
        with self.assertRaises(SystemExit):
            er.ring_trips(ring, {"first": 0, "last": 0, "peak": 600, "offpeak": 600})


class SettingsTests(unittest.TestCase):
    def test_every_line_has_its_day_and_a_place_in_the_runs(self):
        keys = [f"{section['system']}:{section['lineID']}" for _, section in er.sections()]
        self.assertEqual(sorted(er.SERVICE), sorted(keys))
        # On sale, held back or left out: each line one of them.
        for key in keys:
            states = [key in kc.ON_SALE, key in er.HELD_BACK, key in er.LEFT_OUT]
            self.assertEqual(states.count(True), 1, key)
        self.assertEqual([key for key in er.ORDER if key in kc.ON_SALE], list(kc.ON_SALE))
        self.assertEqual(set(er.ORDER), set(keys) - set(er.LEFT_OUT))

    def test_private_railway_passenger_trips(self):
        lines = {l["id"]: l for l in er.read(BUNDLED, "metro_runs.json")["lines"]}
        for key, count in (("hanshin:HS", 250), ("hanshin:HSN", 250), ("kintetsu:A", 270),
                           ("keihan:KH", 326), ("keihan:KHN", 222), ("nankai:NK", 250), ("nankai:NKA", 218)):
            line = lines[key]
            trips = [r for r in line["runs"] if r["type"] != "回送"]
            self.assertEqual(len(trips), count)
            for stops in (line["stops"], line["stops"][::-1]):
                self.assertEqual(sum([c[0] for c in r["calls"]] == stops for r in trips), count // 2)
            system, lid = key.split(":")
            stored = next(l for l in er.read(BUNDLED, system + ".json")["lines"] if l["id"] == lid)
            for period in ("peak", "offpeak"):
                self.assertEqual(er.SERVICE[key][period], stored[period + "HeadwaySec"])

    def test_the_hanshin_main_line_has_trains_for_the_game_s_dwell(self):
        # Decision 1427: only the Hanshin Main Line is counted by the
        # game's dwell, with five minutes at each end: its 31 calls 11 s
        # longer each and the two turns take 20 trains, where the
        # timetable alone would take 16; twelve of them stand between the
        # ends overnight, in the Amagasaki Depot's twelve sidings.
        self.assertEqual(er.GAME_DWELL_LINES, {"hanshin:HS"})
        self.assertEqual(set(er.LINE_RECOVERY), {"hanshin:HS"})
        sys.path.insert(0, os.path.join(HERE, "..", "real-timetables"))
        import extract_branch_runs as branch
        import extract_metro_runs as metro
        line = next(l for l in er.read(BUNDLED, "metro_runs.json")["lines"] if l["id"] == "hanshin:HS")
        trips = [r for r in line["runs"] if not r.get("positioning")]
        late = metro.GAME_DWELL - metro.DWELL
        self.assertEqual(late, 11)
        self.addCleanup(setattr, branch, "LATE_PER_CALL", branch.LATE_PER_CALL)
        self.addCleanup(setattr, branch, "RECOVERY", branch.RECOVERY)
        ends = (line["stops"][0], line["stops"][-1])
        self.assertEqual(sum(line["overnight"].values()), 20)
        self.assertEqual(sum(n for s, n in line["overnight"].items() if s not in ends), 12)
        for per_call, recovery, trains in ((0, {}, 16), (late, {}, 18), (late, er.LINE_RECOVERY["hanshin:HS"], 20)):
            branch.LATE_PER_CALL, branch.RECOVERY = per_call, recovery
            self.assertEqual(max(sum(branch.needs(trips, day).values()) for day in range(7)), trains, (per_call, recovery))
        # Every run of every weekday finds a train, the game's dwell and
        # the ends' five minutes counted; Motomachi's 05:40 too, whose
        # train a positioning run brings with those five minutes to spare.
        for day in range(7):
            _, stuck = branch.play(line["runs"], day, line["overnight"])
            self.assertIsNone(stuck, day)
        self.assertTrue(all(line["tracks"][end] <= metro.END_TRACKS for end in ends))

    def test_the_pack_s_own_system_comes_first(self):
        found = er.systems()
        self.assertEqual(found[0], kc.load("kansai_packs.json")["system"])
        self.assertEqual(len(found), len(set(found)))
        self.assertEqual(set(found), {section["system"] for _, section in er.sections()})

    def test_each_file_says_where_it_comes_from(self):
        self.assertEqual(er.sources_of("track_lines.geojson"), er.RAIL_SOURCES["track_lines.geojson"])
        self.assertEqual(er.sources_of("hankyu.json"), er.SYSTEM_SOURCES)
        self.assertEqual(er.sources_of("hankyu_times.json"), er.TIMES_SOURCES)
        self.assertEqual(er.sources_of("heights.dat"), er.GROUND_SOURCES["heights.dat"])
        part = er.sources_of("kansai-kyoto/basemap.pmtiles", "京都府")
        self.assertTrue(any("京都府 holds" in key for key in part))
        # The streets' heights are not cut by prefecture.
        self.assertEqual(er.sources_of("kansai-kyoto/road_levels.dat", "京都府"), er.GROUND_SOURCES["road_levels.dat"])
        with self.assertRaises(SystemExit):
            er.sources_of("unknown.bin")


class RemadeTests(unittest.TestCase):
    """The pack's railway files made again from `staged/` are the ones the
    game bundles, so a hand edit to either shows."""

    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.pack = os.path.join(self.root, "kansai")
        os.makedirs(self.pack)
        self.addCleanup(shutil.rmtree, self.root)

    def test_the_lines_days_runs_and_manifest_are_the_bundled_ones(self):
        er.merge(self.pack)
        counts = er.write_times(self.pack)
        self.assertEqual(set(counts), set(er.SERVICE))
        # `extract_metro_runs.py` leaves its files to be closed.
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", ResourceWarning)
            self.assertEqual(er.runs(self.pack), list(kc.ON_SALE))
            # Decision 1273: and the runs of the lines held back, beside
            # the tool and not in the pack.
            held = os.path.join(self.root, "held_runs.json")
            self.assertEqual(er.runs(self.pack, [key for key in er.ORDER if key in er.HELD_BACK], out=held), sorted(er.HELD_BACK))
        self.assertTrue(filecmp.cmp(held, er.HELD_RUNS, shallow=False), "held_runs.json")
        self.assertEqual(os.path.dirname(er.HELD_RUNS), er.HERE)
        railway = sorted(os.listdir(self.pack))
        for name in railway:
            self.assertTrue(filecmp.cmp(os.path.join(self.pack, name), os.path.join(BUNDLED, name), shallow=False), name)
        bundled = sorted(name for name in os.listdir(BUNDLED) if not name.startswith("."))
        ground = sorted(set(bundled) - set(railway) - {"pack.json"})
        self.assertTrue(set(ground) <= set(er.GROUND_SOURCES), ground)
        # Link the bundled ground and prefecture parts beside `self.pack` so
        # `write_manifest` remakes the bundled `pack.json` byte for byte.
        for name in ground:
            os.symlink(os.path.join(BUNDLED, name), os.path.join(self.pack, name))
        beside = os.path.dirname(os.path.abspath(BUNDLED))
        for part in kc.load("kansai_packs.json")["parts"]:
            src = os.path.join(beside, part["folder"])
            if os.path.isdir(src):
                os.symlink(src, os.path.join(self.root, part["folder"]))
        er.write_manifest(self.pack)
        self.assertTrue(filecmp.cmp(os.path.join(self.pack, "pack.json"), os.path.join(BUNDLED, "pack.json"), shallow=False),
                        "pack.json")

    def test_the_options_are_checked(self):
        with self.assertRaises(SystemExit):
            er.main(self.pack, "--everything")


if __name__ == "__main__":
    unittest.main()
