#!/usr/bin/env python3
"""`extract_kansai_runs.py` (decisions 1262 and 1266): each line's day laid
out from its headways, the rings' laps, where each file of the pack says
it comes from, and the pack's railway files made again from `staged/`
byte for byte the ones the game bundles. Decision 1693: the game's longer
station in a line's times (`game`), a ring's lap, the first trains further
apart, the trains one way after the other's, and the two lines it changed.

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
import unittest.mock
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

    def test_the_first_trains_further_apart(self):
        # Decision 1693 (`early`): 450 s apart until 06:00, then the day's.
        service = {"first": 5 * HOUR, "last": 7 * HOUR, "peak": 300, "offpeak": 300, "early": (6 * HOUR, 450)}
        times = er.leaves(service)
        gaps = [b - a for a, b in zip(times, times[1:])]
        self.assertEqual({gap for at, gap in zip(times, gaps) if at < 6 * HOUR}, {450})
        self.assertEqual({gap for at, gap in zip(times, gaps) if at >= 6 * HOUR}, {300})
        self.assertEqual(times[:9], [5 * HOUR + 450 * n for n in range(9)])
        self.assertEqual(times[8], 6 * HOUR)
        # Without it, the day's from the first train.
        del service["early"]
        self.assertEqual({b - a for a, b in zip(er.leaves(service), er.leaves(service)[1:])}, {300})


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

    def test_the_game_s_longer_station_is_in_every_time_between_two(self):
        # Decision 1693 (`game`): each time between two stations 17 s
        # longer, both ways; the first departures as before.
        it = line(["A", "B", "C"], [100, 200], [0, 30, 0])
        service = {"first": 0, "last": 0, "peak": 600, "offpeak": 600, "game": 17}
        self.assertEqual(er.day_trips(it, service), [[0, 0, 1, 147, 2, 364], [2, 0, 1, 217, 0, 364]])

    def test_the_trains_toward_the_first_station_leave_after_the_others(self):
        # Decision 1693 (`back`): 300 s after, every one of them.
        it = line(["A", "B", "C"], [100, 200], [0, 30, 0])
        service = {"first": 0, "last": 600, "peak": 600, "offpeak": 600, "back": 300}
        trips = er.day_trips(it, service)
        self.assertEqual([trip[1] for trip in trips], [0, 600, 300, 900])
        self.assertEqual(trips[2], [2, 300, 1, 500, 0, 630])
        del service["back"]
        self.assertEqual([trip[1] for trip in er.day_trips(it, service)], [0, 600, 0, 600])

    def test_a_ring_s_lap_is_as_long_as_asked(self):
        # Decision 1693 (`lap`): the ring's own lap is 360 s, with the
        # game's station 393; one of 400 s gives each time 2 s more and
        # the first of them the second left over.
        ring = line(["A", "B", "C"], [100, 100, 100], [20, 20, 20], loop=True)
        self.assertEqual(er.ring_hops(ring, {}), [120, 120, 120])
        self.assertEqual(er.ring_hops(ring, {"game": 11}), [131, 131, 131])
        self.assertEqual(er.ring_hops(ring, {"game": 11}, 400), [134, 133, 133])
        self.assertEqual(er.ring_hops(ring, {"game": 11}, 393), [131, 131, 131])
        trips = er.ring_trips(ring, {"first": 0, "last": 0, "peak": 600, "offpeak": 600, "game": 11, "lap": 400})
        # The other way round takes the same times between the same stations.
        self.assertEqual(trips, [[0, 0, 1, 134, 2, 267, 0, 400], [0, 0, 2, 133, 1, 266, 0, 400]])
        # A lap shorter than the ring's own is refused.
        with self.assertRaises(SystemExit):
            er.ring_hops(ring, {"game": 11}, 392)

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
        # game's dwell, with time at each end to make a delay good; twelve
        # of its 20 trains stand between the ends overnight, in its depots'
        # sidings. Decision 1693: its times hold the game's station
        # already (`SERVICE`'s `game`), so its trains are not counted 11 s
        # a call later again: the times alone take 19 trains, counted
        # later again 21, with five minutes at Osaka-Umeda and 220 s at
        # Motomachi 20, and with five minutes at both 21.
        self.assertEqual(er.GAME_DWELL_LINES, {"hanshin:HS"})
        self.assertEqual(set(er.LINE_RECOVERY), {"hanshin:HS"})
        self.assertEqual(er.LINE_RECOVERY["hanshin:HS"], {"大阪梅田": 300, "元町": 220})
        sys.path.insert(0, os.path.join(HERE, "..", "real-timetables"))
        import extract_branch_runs as branch
        import extract_metro_runs as metro
        line = next(l for l in er.read(BUNDLED, "metro_runs.json")["lines"] if l["id"] == "hanshin:HS")
        trips = [r for r in line["runs"] if not r.get("positioning")]
        late = metro.GAME_DWELL - metro.DWELL
        self.assertEqual(late, er.GAME_CALL)
        self.addCleanup(setattr, branch, "LATE_PER_CALL", branch.LATE_PER_CALL)
        self.addCleanup(setattr, branch, "RECOVERY", branch.RECOVERY)
        ends = (line["stops"][0], line["stops"][-1])
        self.assertEqual(sum(line["overnight"].values()), 20)
        self.assertEqual(sum(n for s, n in line["overnight"].items() if s not in ends), 12)
        recovery = er.LINE_RECOVERY["hanshin:HS"]
        for per_call, at_ends, trains in ((0, {}, 19), (late, {}, 21), (0, recovery, 20), (0, dict(recovery, 元町=300), 21)):
            branch.LATE_PER_CALL, branch.RECOVERY = per_call, at_ends
            self.assertEqual(max(sum(branch.needs(trips, day).values()) for day in range(7)), trains, (per_call, at_ends))
        # Every run of every weekday finds a train, the ends' time counted;
        # Motomachi's first too, whose train a positioning run brings.
        branch.LATE_PER_CALL, branch.RECOVERY = 0, recovery
        for day in range(7):
            _, stuck = branch.play(line["runs"], day, line["overnight"])
            self.assertIsNone(stuck, day)
        self.assertTrue(all(line["tracks"][end] <= metro.END_TRACKS for end in ends))

    def test_the_lines_whose_times_hold_the_game_s_station(self):
        # Decision 1693: the Hanshin Main Line and the Osaka Loop Line, and
        # no other line; `runs` tells `extract_metro_runs.py` of both
        # (`GAME_DWELL_IN_TIMES`, decision 1157's).
        # Decision 1711: and JR Kyoto–Kobe, the Keihan Main Line and the
        # Nankai Main Line (`test_decision_1711_s_three_lines`).
        # Decision 1723: the Sanyo Shinkansen has `back` too
        # (`test_decision_1723_s_sanyo_shinkansen`).
        # Decision 1746: and the Haruka both (`test_decision_1746_s_haruka`).
        timed = {key for key, service in er.SERVICE.items() if service.get("game")}
        self.assertEqual(timed, {"hanshin:HS", "jrwest:O", "jrwest:A", "keihan:KH", "nankai:NK", "jrwest:HRK"})
        self.assertEqual(er.GAME_CALL, 11)
        self.assertEqual(er.SERVICE["hanshin:HS"]["game"], er.GAME_CALL + er.GAME_RUN["hanshin:HS"])
        self.assertEqual(er.SERVICE["jrwest:O"]["game"], er.GAME_CALL)
        self.assertEqual({key for key, service in er.SERVICE.items() if {"lap", "early", "back"} & set(service)},
                         {"hanshin:HS", "jrwest:O", "sanyoshinkansen:SYK", "jrwest:HRK"})
        # The Hanshin Main Line: each time between two stations the staged
        # run, the station's dwell and 17 s; a train toward Osaka-Umeda
        # five minutes after each from it.
        staged = next(l for l in er.read(os.path.join(er.STAGED, "hanshin"), "hanshin.json")["lines"] if l["id"] == "HS")
        hop = [seg["run"] + dwell + 17 for seg, dwell in zip(staged["segs"], staged["dwellSec"][1:])]
        self.assertEqual(sum(hop), 3944)
        trips = er.read(BUNDLED, "hanshin_times.json")["lines"]["HS"]["sets"]["每日"]
        last = len(staged["stations"]) - 1
        out = [trip for trip in trips if trip[0] == 0]
        back = [trip for trip in trips if trip[0] == last]
        self.assertEqual((len(out), len(back)), (125, 125))
        for trip in out:
            self.assertEqual([b - a for a, b in zip(trip[1::2], trip[3::2])], hop)
        for trip in back:
            self.assertEqual([b - a for a, b in zip(trip[1::2], trip[3::2])], hop[::-1])
        self.assertEqual([trip[1] + 300 for trip in out], [trip[1] for trip in back])
        # The Osaka Loop Line: a lap of 2,550 s each way, twelve an hour
        # from 06:00 (eight before), 225 a way; nine sets a way, whose
        # five minutes apart leave 150 s where a lap began.
        ring = next(l for l in er.read(os.path.join(er.STAGED, "jrwest"), "jrwest.json")["lines"] if l["id"] == "O")
        service = er.SERVICE["jrwest:O"]
        own = er.ring_hops(ring, service)
        self.assertEqual((sum(own), service["lap"]), (2460, 2550))
        self.assertEqual(sum(er.ring_hops(ring, service, service["lap"])), 2550)
        laps = er.read(BUNDLED, "jrwest_times.json")["lines"]["O"]["sets"]["每日"]
        self.assertEqual(len(laps), 450)
        self.assertEqual({lap[-1] - lap[1] for lap in laps}, {2550})
        self.assertEqual({(lap[0], lap[-2]) for lap in laps}, {(laps[0][0], laps[0][0])})
        starts = sorted({lap[1] for lap in laps})
        self.assertEqual(len(starts), 225)
        gaps = [b - a for a, b in zip(starts, starts[1:])]
        self.assertEqual({gap for at, gap in zip(starts, gaps) if at < 6 * HOUR}, {450})
        self.assertEqual({gap for at, gap in zip(starts, gaps) if at >= 6 * HOUR}, {300})
        loop = next(l for l in er.read(BUNDLED, "metro_runs.json")["lines"] if l["id"] == "jrwest:O")
        self.assertEqual(len(loop["runs"]), 450)
        self.assertEqual(sum(loop["overnight"].values()), 18)
        self.assertEqual(9 * 300 - service["lap"], 150)

    def test_decision_1711_s_three_lines(self):
        # Each time between two stations is the staged run, the station's
        # dwell and the line's `game` (the game's longer call and what its
        # train takes longer between stations, `GAME_RUN`), both ways; the
        # two ends' trains still leave at the same seconds, and the day
        # has as many trips as before. The sets are the tool's count from
        # those times: two, four and four more than the staged times took.
        # JR Kyoto–Kobe's 3 s more a leg since decision 2549, whose special
        # rapid trains (`test_shinkaisoku.py`) are not of these trips.
        self.assertEqual(er.GAME_RUN, {"hanshin:HS": 6, "jrwest:A": 5, "keihan:KH": 5, "nankai:NK": 6})
        runs = {l["id"]: l for l in er.read(BUNDLED, "metro_runs.json")["lines"]}
        for key, more, way, trips, sets in (("jrwest:A", 16, 5632, 306, 26), ("keihan:KH", 16, 5464, 326, 32),
                                            ("nankai:NK", 17, 5858, 250, 28)):
            system, lid = key.split(":")
            self.assertEqual(er.SERVICE[key]["game"], er.GAME_CALL + er.GAME_RUN[key], key)
            self.assertEqual(er.SERVICE[key]["game"], more, key)
            self.assertNotIn(key, er.GAME_DWELL_LINES)
            self.assertNotIn(key, er.LINE_RECOVERY)
            staged = next(l for l in er.read(os.path.join(er.STAGED, system), system + ".json")["lines"] if l["id"] == lid)
            hop = [seg["run"] + dwell + more for seg, dwell in zip(staged["segs"], staged["dwellSec"][1:])]
            self.assertEqual(sum(hop), way, key)
            days = er.read(BUNDLED, system + "_times.json")["lines"][lid]["sets"]["每日"]
            last = len(staged["stations"]) - 1
            out = [trip for trip in days if trip[0] == 0]
            back = [trip for trip in days if trip[0] == last]
            self.assertEqual((len(out), len(back)), (trips // 2, trips // 2), key)
            for trip in out:
                self.assertEqual([b - a for a, b in zip(trip[1::2], trip[3::2])], hop, key)
            for trip in back:
                self.assertEqual([b - a for a, b in zip(trip[1::2], trip[3::2])], hop[::-1], key)
            self.assertEqual([trip[1] for trip in out], [trip[1] for trip in back], key)
            line = runs[key]
            self.assertEqual(len([r for r in line["runs"] if r["type"] not in ("回送", "新快速")]), trips, key)
            self.assertEqual(sum(line["overnight"].values()), sets, key)

    def test_decision_1723_s_sanyo_shinkansen(self):
        # The trains toward Shin-Kobe leave Shin-Osaka a headway (450 s)
        # after those from it, and Shin-Kobe's first two of the morning
        # (06:00 and 06:07:30) are not run (`skip`): 139 from Shin-Kobe,
        # 141 from Shin-Osaka and two empty runs back to Shin-Osaka at
        # night, so one set starts the day at Shin-Kobe and three at
        # Shin-Osaka, where the line's sidings are; the runs the hourly
        # through train takes (`ShinkansenThroughRuns`: Shin-Kobe's :15:00
        # and Shin-Osaka's :30:00) are still in the day. The Hanshin Namba
        # Line, the Kintetsu Namba and Nara Line and the Hanwa Line,
        # measured by the same decision, keep their days.
        service = er.SERVICE["sanyoshinkansen:SYK"]
        self.assertEqual((service["back"], service["peak"], service["offpeak"]), (450, 450, 450))
        self.assertEqual(service["skip"], [6 * HOUR, 6 * HOUR + 450])
        self.assertNotIn("game", service)
        # Decision 1746: the Haruka has a `skip` too.
        self.assertEqual([key for key, other in er.SERVICE.items() if "skip" in other], ["sanyoshinkansen:SYK", "jrwest:HRK"])
        staged = next(l for l in er.read(os.path.join(er.STAGED, "sanyoshinkansen"), "sanyoshinkansen.json")["lines"] if l["id"] == "SYK")
        self.assertEqual([s["name"] for s in staged["stations"]], ["新神戶", "新大阪"])
        days = er.read(BUNDLED, "sanyoshinkansen_times.json")["lines"]["SYK"]["sets"]["每日"]
        out = [trip for trip in days if trip[0] == 0]
        back = [trip for trip in days if trip[0] == 1]
        self.assertEqual((len(out), len(back)), (139, 141))
        self.assertEqual([6 * HOUR + 450, 6 * HOUR + 900] + [trip[1] + 450 for trip in out], [trip[1] for trip in back])
        self.assertEqual((out[0][1], out[1][1], out[-1][1]), (6 * HOUR + 900, 6 * HOUR + 1350, 23 * HOUR + 1800))
        self.assertEqual((back[0][1], back[-1][1]), (6 * HOUR + 450, 23 * HOUR + 2250))
        for hour in range(6, 24):
            self.assertIn(hour * HOUR + 900, [trip[1] for trip in out], hour)
            self.assertIn(hour * HOUR + 1800, [trip[1] for trip in back], hour)
        line = next(l for l in er.read(BUNDLED, "metro_runs.json")["lines"] if l["id"] == "sanyoshinkansen:SYK")
        empty = [run for run in line["runs"] if run.get("positioning")]
        self.assertEqual((len(line["runs"]), len(empty)), (282, 2))
        for run in empty:
            self.assertEqual([call[0] for call in run["calls"]], ["新神戶", "新大阪"])
            # After the trains that brought the sets to Shin-Kobe.
            self.assertGreater(run["calls"][0][1], 23 * HOUR + 1800 + 694)
        self.assertEqual(line["overnight"], {"新神戶": 1, "新大阪": 3})
        # Both ends keep three tracks (`TRACKS_AT_LEAST`): laid as before.
        self.assertEqual(er.TRACKS_AT_LEAST["sanyoshinkansen:SYK"], {"新神戶": 3, "新大阪": 3})
        self.assertEqual(line["tracks"], {"新神戶": 3, "新大阪": 3})
        for key in ("hanshin:HSN", "kintetsu:A", "jrwest:R"):
            self.assertEqual(set(er.SERVICE[key]), {"first", "last", "peak", "offpeak"}, key)

    def test_decision_1746_s_haruka(self):
        # The Haruka leaves Kyoto at :11 and :41 and Kansai Airport at :23
        # and :53, each time between two stations 30 s longer than staged
        # (the game's train); no train from Kyoto at 05:11, so 34 from
        # Kyoto (05:41 to 22:11) and 35 from the airport (05:23 to 22:23).
        # Decision 2416: on the Hanwa Line's track it takes 128 s more from
        # Tennoji to Hineno, its times at the airport as they were.
        service = er.SERVICE["jrwest:HRK"]
        self.assertEqual((service["first"], service["last"], service["peak"], service["offpeak"]),
                         (5 * HOUR + 660, 22 * HOUR + 660, 1800, 1800))
        self.assertEqual((service["back"], service["game"], service["skip"]), (720, 30, [5 * HOUR + 660]))
        lines = {l["id"]: l for l in er.read(os.path.join(er.STAGED, "jrwest"), "jrwest.json")["lines"]}
        staged = lines["HRK"]
        names = [s["name"] for s in staged["stations"]]
        self.assertEqual(names, ["京都", "新大阪", "大阪", "天王寺", "日根野", "關西機場"])
        hop = [seg["run"] + dwell + 30 for seg, dwell in zip(staged["segs"], staged["dwellSec"][1:])]
        self.assertEqual(sum(hop), 3929)
        more = er.hanwa.HARUKA_LEG + er.hanwa.CALL - hop[3]
        self.assertEqual(more, 128)
        hop[3] += more
        days = er.read(BUNDLED, "jrwest_times.json")["lines"]
        trips = days["HRK"]["sets"]["每日"]
        out = [trip for trip in trips if trip[0] == 0]
        back = [trip for trip in trips if trip[0] == 5]
        self.assertEqual((len(out), len(back)), (34, 35))
        self.assertEqual([trip[1] for trip in out], [5 * HOUR + 41 * 60 - more + 1800 * n for n in range(34)])
        self.assertEqual([trip[1] for trip in back], [5 * HOUR + 23 * 60 + 1800 * n for n in range(35)])
        for trip in out:
            self.assertEqual([b - a for a, b in zip(trip[1::2], trip[3::2])], hop)
        for trip in back:
            self.assertEqual([b - a for a, b in zip(trip[1::2], trip[3::2])], hop[::-1])
        # A round trip is 150 minutes, five trains half an hour apart:
        # six and a half minutes at the airport, eight at Kyoto, where a
        # sixth stands (decision 2416) and each has half an hour more.
        self.assertEqual(2 * sum(hop) + 391 + 495, 5 * 1800)
        self.assertEqual({b[1] - a[-1] for a in out for b in back if 0 <= b[1] - a[-1] < 1800}, {391})
        self.assertEqual({a[1] - b[-1] for a in out for b in back if 0 <= a[1] - b[-1] < 1800}, {495})
        # Beside the Kansai Airport Line's train at the airport's two
        # platforms, which comes in at :09:51 and leaves at :15:00, every
        # quarter of an hour (that line's day is as it was): a Haruka
        # comes in 89 s after one has left and 502 s before the next comes
        # in, and leaves eight minutes after one and seven before the next.
        self.assertEqual(er.SERVICE["jrwest:S"], {"first": 5 * HOUR + 1800, "last": 23 * HOUR + 1800, "peak": 900, "offpeak": 900})
        self.assertEqual(er.SERVICE["jrwest:R"], {"first": 5 * HOUR, "last": 23 * HOUR + 2700, "peak": 450, "offpeak": 450})
        self.assertEqual([s["name"] for s in lines["S"]["stations"]][-1], "關西機場")
        airport = len(lines["S"]["stations"]) - 1
        shuttle = days["S"]["sets"]["每日"]
        comes = sorted(trip[-1] for trip in shuttle if trip[-2] == airport)
        goes = sorted(trip[1] for trip in shuttle if trip[0] == airport)
        self.assertEqual(({at % 900 for at in comes}, {at % 900 for at in goes}), ({591}, {0}))
        for trip in out:
            at = trip[-1]
            self.assertEqual(at - max(t for t in goes if t <= at), 89, at)
            self.assertEqual(min((t for t in comes if t >= at), default=at + 502) - at, 502, at)
        for trip in back:
            at = trip[1]
            if goes[0] <= at:
                self.assertEqual(at - max(t for t in goes if t <= at), 480, at)
            self.assertEqual(min(t for t in goes if t >= at) - at, 420, at)
        # Six sets (decision 2416), where the plan of the two lines on one
        # track stands them overnight, none at Hineno; its six empty runs,
        # none the line's whole way; and each station the two tracks it was
        # laid with (`TRACKS_AT_LEAST` for the three the new times stand one
        # train at).
        self.assertEqual(er.MAX_END_OVERNIGHT, {"jrwest:HRK": {"關西機場": 1, "京都": 1}})
        self.assertEqual(er.TRACKS_AT_LEAST["jrwest:HRK"], {"新大阪": 2, "大阪": 2, "天王寺": 2})
        line = next(l for l in er.read(BUNDLED, "metro_runs.json")["lines"] if l["id"] == "jrwest:HRK")
        self.assertEqual(line["overnight"], er.hanwa.HARUKA_OVERNIGHT)
        self.assertEqual(line["tracks"], {name: 2 for name in names})
        empty = [run for run in line["runs"] if run.get("positioning")]
        self.assertEqual((len(line["runs"]), len(empty)), (75, 6))
        ways = sorted((run["calls"][0][0], run["calls"][-1][0]) for run in empty)
        self.assertEqual(ways, sorted((a, b) for a, b, _ in er.hanwa.EMPTY))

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

    def test_decision_1693_changed_two_lines_and_no_other(self):
        # The pack made with the Hanshin Main Line's and the Osaka Loop
        # Line's days as they were before decision 1693: every other
        # line's day and runs are the bundled ones, to the byte of each
        # line, and those two are not.
        before = {
            "hanshin:HS": {"first": 5 * HOUR, "last": 24 * HOUR, "peak": 450, "offpeak": 600},
            "jrwest:O": {"first": 5 * HOUR, "last": 24 * HOUR, "peak": 225, "offpeak": 300, "home": "大阪城公園"},
        }
        self.assertTrue(all(er.SERVICE[key].get("game") for key in before))
        self.addCleanup(er.SERVICE.update, {key: er.SERVICE[key] for key in before})
        self.addCleanup(er.LINE_RECOVERY.update, {"hanshin:HS": er.LINE_RECOVERY["hanshin:HS"]})
        er.SERVICE.update(before)
        er.LINE_RECOVERY["hanshin:HS"] = {"大阪梅田": 300, "元町": 300}
        er.merge(self.pack)
        er.write_times(self.pack)
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", ResourceWarning)
            er.runs(self.pack)
        changed = set()
        for name in sorted(os.listdir(self.pack)):
            if filecmp.cmp(os.path.join(self.pack, name), os.path.join(BUNDLED, name), shallow=False):
                continue
            was, now = er.read(self.pack, name), er.read(BUNDLED, name)
            self.assertEqual({k: v for k, v in was.items() if k != "lines"}, {k: v for k, v in now.items() if k != "lines"}, name)
            if name == "metro_runs.json":
                self.assertEqual([l["id"] for l in was["lines"]], [l["id"] for l in now["lines"]])
                changed |= {a["id"] for a, b in zip(was["lines"], now["lines"]) if a != b}
            else:
                self.assertTrue(name.endswith("_times.json"), name)
                self.assertEqual(list(was["lines"]), list(now["lines"]), name)
                changed |= {f"{name[:-len('_times.json')]}:{key}" for key in now["lines"] if was["lines"][key] != now["lines"][key]}
        self.assertEqual(changed, set(before))
        # As it was: 498 laps and 22 sets round the ring, 20 on the Main Line.
        lines = {l["id"]: l for l in er.read(self.pack, "metro_runs.json")["lines"]}
        self.assertEqual((len(lines["jrwest:O"]["runs"]), sum(lines["jrwest:O"]["overnight"].values())), (498, 22))
        self.assertEqual(sum(lines["hanshin:HS"]["overnight"].values()), 20)

    def test_decision_1711_changed_three_lines_and_no_other(self):
        # The pack made with JR Kyoto–Kobe's, the Keihan Main Line's and
        # the Nankai Main Line's days as they were before decision 1711:
        # every other line's day and runs are the bundled ones, to the
        # byte of each line, and those three are not.
        before = {key: {k: v for k, v in er.SERVICE[key].items() if k != "game"} for key in ("jrwest:A", "keihan:KH", "nankai:NK")}
        self.assertTrue(all(er.SERVICE[key].get("game") for key in before))
        self.addCleanup(er.SERVICE.update, {key: er.SERVICE[key] for key in before})
        er.SERVICE.update(before)
        er.merge(self.pack)
        er.write_times(self.pack)
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", ResourceWarning)
            er.runs(self.pack)
        changed = set()
        for name in sorted(os.listdir(self.pack)):
            if filecmp.cmp(os.path.join(self.pack, name), os.path.join(BUNDLED, name), shallow=False):
                continue
            was, now = er.read(self.pack, name), er.read(BUNDLED, name)
            self.assertEqual({k: v for k, v in was.items() if k != "lines"}, {k: v for k, v in now.items() if k != "lines"}, name)
            if name == "metro_runs.json":
                self.assertEqual([l["id"] for l in was["lines"]], [l["id"] for l in now["lines"]])
                changed |= {a["id"] for a, b in zip(was["lines"], now["lines"]) if a != b}
            else:
                self.assertTrue(name.endswith("_times.json"), name)
                self.assertEqual(list(was["lines"]), list(now["lines"]), name)
                changed |= {f"{name[:-len('_times.json')]}:{key}" for key in now["lines"] if was["lines"][key] != now["lines"][key]}
        self.assertEqual(changed, set(before))
        # As they were: 24, 28 and 24 sets, but JR Kyoto–Kobe's, whose
        # stopping trains' 26 stand where decision 2549 says.
        lines = {l["id"]: l for l in er.read(self.pack, "metro_runs.json")["lines"]}
        self.assertEqual([sum(lines[key]["overnight"].values()) for key in sorted(before)], [26, 28, 24])

    def test_decision_1723_changed_one_line_and_no_other(self):
        # The pack made with the Sanyo Shinkansen's day as it was before
        # decision 1723: every other line's day and runs are the bundled
        # ones, to the byte of each line, and that one is not.
        before = {"sanyoshinkansen:SYK": {k: v for k, v in er.SERVICE["sanyoshinkansen:SYK"].items() if k not in ("back", "skip")}}
        self.assertTrue(er.SERVICE["sanyoshinkansen:SYK"].get("back"))
        self.addCleanup(er.SERVICE.update, {key: er.SERVICE[key] for key in before})
        er.SERVICE.update(before)
        er.merge(self.pack)
        er.write_times(self.pack)
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", ResourceWarning)
            er.runs(self.pack)
        changed = set()
        for name in sorted(os.listdir(self.pack)):
            if filecmp.cmp(os.path.join(self.pack, name), os.path.join(BUNDLED, name), shallow=False):
                continue
            was, now = er.read(self.pack, name), er.read(BUNDLED, name)
            self.assertEqual({k: v for k, v in was.items() if k != "lines"}, {k: v for k, v in now.items() if k != "lines"}, name)
            if name == "metro_runs.json":
                self.assertEqual([l["id"] for l in was["lines"]], [l["id"] for l in now["lines"]])
                changed |= {a["id"] for a, b in zip(was["lines"], now["lines"]) if a != b}
            else:
                self.assertTrue(name.endswith("_times.json"), name)
                self.assertEqual(list(was["lines"]), list(now["lines"]), name)
                changed |= {f"{name[:-len('_times.json')]}:{key}" for key in now["lines"] if was["lines"][key] != now["lines"][key]}
        self.assertEqual(changed, set(before))
        # As it was: two sets at each end.
        lines = {l["id"]: l for l in er.read(self.pack, "metro_runs.json")["lines"]}
        self.assertEqual(lines["sanyoshinkansen:SYK"]["overnight"], {"新神戶": 2, "新大阪": 2})

    def test_decision_2416_changed_the_two_lines_on_one_track_and_no_other(self):
        # The pack made without the plan of the Hanwa Line and the Haruka on
        # one pair of tracks: every other line's day and runs are the bundled
        # ones, to the byte of each line, and those two are not.
        for target, name, value in ((er.hanwa, "trips", dict), (er.hanwa, "OVERNIGHT", {}),
                                    (er, "with_positioning", lambda tool, text, key, empty: text)):
            patch = unittest.mock.patch.object(target, name, value)
            patch.start()
            self.addCleanup(patch.stop)
        before = {"jrwest:R", "jrwest:HRK"}
        er.merge(self.pack)
        er.write_times(self.pack)
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", ResourceWarning)
            er.runs(self.pack)
        changed = set()
        for name in sorted(os.listdir(self.pack)):
            if filecmp.cmp(os.path.join(self.pack, name), os.path.join(BUNDLED, name), shallow=False):
                continue
            was, now = er.read(self.pack, name), er.read(BUNDLED, name)
            self.assertEqual({k: v for k, v in was.items() if k != "lines"}, {k: v for k, v in now.items() if k != "lines"}, name)
            if name == "metro_runs.json":
                self.assertEqual([l["id"] for l in was["lines"]], [l["id"] for l in now["lines"]])
                changed |= {a["id"] for a, b in zip(was["lines"], now["lines"]) if a != b}
            else:
                self.assertTrue(name.endswith("_times.json"), name)
                self.assertEqual(list(was["lines"]), list(now["lines"]), name)
                changed |= {f"{name[:-len('_times.json')]}:{key}" for key in now["lines"] if was["lines"][key] != now["lines"][key]}
        self.assertEqual(changed, before)
        # As they were: decision 1746's five sets, one overnight at each
        # station but Osaka, and the Hanwa Line's 26.
        lines = {l["id"]: l for l in er.read(self.pack, "metro_runs.json")["lines"]}
        self.assertEqual(lines["jrwest:HRK"]["overnight"], {"京都": 1, "新大阪": 1, "天王寺": 1, "日根野": 1, "關西機場": 1})
        self.assertEqual(sum(lines["jrwest:R"]["overnight"].values()), 26)

    def test_the_options_are_checked(self):
        with self.assertRaises(SystemExit):
            er.main(self.pack, "--everything")


if __name__ == "__main__":
    unittest.main()
