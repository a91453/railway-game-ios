#!/usr/bin/env python3
"""Decision 1367: the South-Link Line's two extraction tools and the weekday
schedule file they produce.

    python3 -I -m unittest tools/real-timetables/test_south_link.py -v

The committed schedule is checked against the game's `tra.json`,
`tra-yilan-schedule.json`, `tra_overtake_tracks.json` and `station_names.json`;
both tools' rules and CLI modes (`--check`, `--dry-run`) are checked against
small synthetic timetables. With
`SOUTH_LINK_DENSE=<reference>/Railway/rail-reference/regions/taiwan/source/data/tra_schedule_dense.json`
both tools also run against the real timetable (`--check` for the schedule and
`--dry-run` for the runs entry).
"""
import contextlib
import importlib.util
import io
import json
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
DATA = os.path.join(ROOT, "RailwayGameApp", "Resources", "RealRailways")


def tool(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read(name):
    with open(os.path.join(DATA, name), encoding="utf-8") as f:
        return json.load(f)


SCHEDULE = tool("extract_south_link_schedule")
RUNS = tool("extract_south_link_runs")
STOPS = [
    "枋寮", "加祿", "內獅", "枋山", "枋野", "大武",
    "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東",
]
PASSENGER_STOPS = [s for s in STOPS if s != "枋野"]
WEEK_DATES = [
    "2026-10-16", "2026-10-17", "2026-10-18", "2026-10-19",
    "2026-10-20", "2026-10-21", "2026-10-22",
]


def stop(name, seconds, calls=True, dwell=0):
    return {
        "name": name,
        "lat": 22.5,
        "lon": 120.8,
        "arrSec": seconds,
        "depSec": seconds + dwell,
        "stop": calls,
    }


def make_full_line_stops(start_sec, reverse=False, stop_names=None, step_sec=300):
    order = list(reversed(STOPS)) if reverse else list(STOPS)
    if stop_names is None:
        stop_names = {"枋寮", "大武", "金崙", "太麻里", "知本", "臺東"}
    return [
        stop(name, start_sec + i * step_sec, calls=(name in stop_names), dwell=(60 if name in stop_names else 0))
        for i, name in enumerate(order)
    ]


def make_synthetic_dense():
    """Minimal 7-day timetable exercising boundary stops, Fangye signal pass,
    charters, and a balanced two-train cycle."""
    trains = [
        # 0: Eastbound express from Pingtung Line passing 枋寮, mistakenly marking 枋野 stop=True.
        {
            "train": "301",
            "typeName": "自強",
            "carName": "EMU3000",
            "color": "#C0392B",
            "stops": [stop("林邊", 24600, True)] + make_full_line_stops(
                25200, reverse=False, stop_names={"枋野", "大武", "知本", "臺東"}
            ),
        },
        # 1: Westbound express from Taitung Line passing 臺東 and 枋寮 onto Pingtung Line.
        {
            "train": "302",
            "typeName": "自強",
            "carName": "EMU3000",
            "color": "#C0392B",
            "stops": [stop("鹿野", 32400, True)] + make_full_line_stops(
                33000, reverse=True, stop_names={"大武", "金崙", "太麻里"}
            ) + [stop("林邊", 36900, True)],
        },
        # 2: Local train calling at all passenger stations (and passing 枋野).
        {
            "train": "3501",
            "typeName": "區間車",
            "carName": "區間車",
            "color": "#2E6FB0",
            "stops": make_full_line_stops(39600, reverse=False, stop_names=set(PASSENGER_STOPS)),
        },
        # 3: Return local train.
        {
            "train": "3502",
            "typeName": "區間車",
            "carName": "區間車",
            "color": "#2E6FB0",
            "stops": make_full_line_stops(46800, reverse=True, stop_names=set(PASSENGER_STOPS)),
        },
        # 4: Commercial charter (excluded by runs extractor).
        {
            "train": "1",
            "typeName": "自強",
            "carName": "自強(商專)",
            "color": "#C0392B",
            "stops": make_full_line_stops(54000, reverse=False, stop_names={"枋寮", "臺東"}),
        },
        # 5: Scenic special train of type 其他 (excluded by runs extractor).
        {
            "train": "5899",
            "typeName": "其他",
            "carName": "普通車(專)",
            "color": "#8E44AD",
            "stops": make_full_line_stops(60000, reverse=True, stop_names={"枋寮", "大武", "臺東"}),
        },
    ]
    return {
        "types": [
            {"key": "其他", "color": "#8E44AD"},
            {"key": "區間車", "color": "#2E6FB0"},
            {"key": "自強", "color": "#C0392B"},
        ],
        "dates": {date: list(range(len(trains))) for date in WEEK_DATES},
        "trains": trains,
    }


class TheFiles(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tra = read("tra.json")
        cls.schedule = read("tra-south-link-schedule.json")
        cls.yilan = read("tra-yilan-schedule.json")
        cls.names = read("station_names.json")["systems"]["tra_sched"]
        cls.overtake = read("tra_overtake_tracks.json")["stations"]

    def test_the_line_is_tra_jsons(self):
        self.assertEqual(len(STOPS), 12)
        self.assertEqual(SCHEDULE.stations(self.tra), STOPS)
        self.assertEqual(RUNS.line_stops(self.tra), STOPS)

    def test_format_matches_yilan_schedule(self):
        self.assertEqual(list(self.schedule.keys()), list(self.yilan.keys()))
        self.assertEqual(self.schedule["system"], "臺鐵南迴線時刻表")
        self.assertEqual(self.schedule["date"], "20261019")
        self.assertEqual(self.schedule["types"], self.yilan["types"])
        yilan_train_keys = list(self.yilan["trains"][0].keys())
        yilan_stop_keys = list(self.yilan["trains"][0]["stops"][0].keys())
        for train in self.schedule["trains"]:
            self.assertEqual(list(train.keys()), yilan_train_keys, train["train"])
            for s in train["stops"]:
                self.assertEqual(list(s.keys()), yilan_stop_keys, train["train"])

    def test_the_timetable_order_monotonicity_and_uniqueness(self):
        trains = self.schedule["trains"]
        self.assertEqual(len(trains), 44)
        # Unique train numbers, no duplicates.
        train_ids = [t["train"] for t in trains]
        self.assertEqual(len(train_ids), len(set(train_ids)))
        # Sorted by first stop depSec then train number.
        sort_keys = [(t["stops"][0]["depSec"], t["train"]) for t in trains]
        self.assertEqual(sort_keys, sorted(sort_keys))

        for train in trains:
            stops = train["stops"]
            names = [s["name"] for s in stops]
            self.assertTrue(set(names) <= set(STOPS), train["train"])
            self.assertTrue(stops[0]["stop"] and stops[-1]["stop"], train["train"])
            self.assertEqual([s["order"] for s in stops], list(range(1, len(names) + 1)), train["train"])
            # One way along the line, every station between its ends.
            places = [STOPS.index(name) for name in names]
            step = 1 if places[-1] > places[0] else -1
            self.assertEqual(places, list(range(places[0], places[-1] + step, step)), train["train"])
            # Monotonic non-decreasing arrival and departure times.
            prev_dep = -1
            for s in stops:
                self.assertLessEqual(s["arrSec"], s["depSec"], f"{train['train']} at {s['name']}")
                self.assertGreaterEqual(s["arrSec"], prev_dep, f"{train['train']} at {s['name']}")
                prev_dep = s["depSec"]
                if s["name"] == "枋野":
                    self.assertFalse(s["stop"], f"枋野 must never stop: {train['train']}")

    def test_station_coverage_and_fangye_signal_only(self):
        calls = {name: 0 for name in STOPS}
        passes = {name: 0 for name in STOPS}
        for train in self.schedule["trains"]:
            for s in train["stops"]:
                if s["stop"]:
                    calls[s["name"]] += 1
                else:
                    passes[s["name"]] += 1
        for name in PASSENGER_STOPS:
            self.assertGreater(calls[name], 0, f"{name} should have passenger calls")
        self.assertEqual(calls["枋野"], 0, "枋野 is a signal crossing station")
        self.assertGreater(passes["枋野"], 0, "trains should pass through 枋野")

    def test_passenger_stations_have_names(self):
        for name in PASSENGER_STOPS:
            self.assertIn(name, self.names, name)
        self.assertEqual(self.names["枋寮"], {"en": "Fangliao", "ja": "枋寮"})
        self.assertEqual(self.names["內獅"], {"en": "Neishi", "ja": "内獅"})
        self.assertEqual(self.names["臺東"], {"en": "Taitung", "ja": "台東"})

    def test_passing_table_matches_overtake_tracks(self):
        self.assertEqual(set(RUNS.PASSING), set(STOPS[1:-1]))
        self.assertEqual(RUNS.PASSING["內獅"], 1, "內獅 cannot pass two trains")
        self.assertEqual(RUNS.PASSING["枋野"], 3, "枋野 is a 3-track signal crossing station")
        self.assertEqual(RUNS.SIGNAL_STATIONS, {"枋野"})
        for name, tracks in RUNS.PASSING.items():
            dirs = self.overtake[name]["dirs"]
            measured = max(len(lanes) for lanes in dirs.values())
            self.assertEqual(tracks, measured, name)


class TheRules(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tra = read("tra.json")

    def test_a_train_running_on_past_an_end_calls_there(self):
        data = {"dates": {SCHEDULE.DATE: [0, 1, 2, 3]}, "trains": [
            # From Pingtung Line passing 枋寮, to 臺東 and beyond onto Taitung Line passing 臺東.
            {"train": "1", "typeName": "自強", "carName": "EMU3000", "color": "", "stops": [
                stop("林邊", 0), stop("枋寮", 600, False), stop("大武", 1800), stop("臺東", 3600, False), stop("山里", 4200)]},
            # One call on the line only (Taitung Line local).
            {"train": "2", "typeName": "區間車", "carName": "", "color": "", "stops": [
                stop("臺東", 0), stop("山里", 300)]},
            # Short turn within the line.
            {"train": "3", "typeName": "區間車", "carName": "", "color": "", "stops": [
                stop("知本", 300), stop("康樂", 600, False), stop("臺東", 900)]},
            # Train whose only inner stop is 枋野 (wrongly marked True): forced False -> dropped.
            {"train": "4", "typeName": "區間車", "carName": "", "color": "", "stops": [
                stop("枋寮", 100), stop("枋野", 500, True)]},
        ]}
        trains = SCHEDULE.extract(data, set(STOPS))
        self.assertEqual([t["train"] for t in trains], ["3", "1"])
        through = trains[1]["stops"]
        self.assertEqual([s["name"] for s in through], ["枋寮", "大武", "臺東"])
        self.assertEqual([s["stop"] for s in through], [True, True, True])
        self.assertEqual([s["stop"] for s in trains[0]["stops"]], [True, False, True])

    def test_fangye_is_always_forced_non_stop_in_schedule_and_runs(self):
        data = make_synthetic_dense()
        trains = SCHEDULE.extract(data, set(STOPS))
        t301 = next(t for t in trains if t["train"] == "301")
        fangye = next(s for s in t301["stops"] if s["name"] == "枋野")
        self.assertFalse(fangye["stop"])
        # Boundary stop 枋寮 was upgraded to True because train 301 came from 林邊.
        self.assertEqual(t301["stops"][0]["name"], "枋寮")
        self.assertTrue(t301["stops"][0]["stop"])

        days = {i: set(range(7)) for i in range(len(data["trains"]))}
        found, _, passed, models = RUNS.extract_trains(data, days, STOPS)
        # Charters (1, 5899) are excluded.
        self.assertEqual([t["train"] for t in found], ["301", "302", "3501", "3502"])
        for train_no in ("301", "302", "3501", "3502"):
            self.assertIn("枋野", passed[train_no], train_no)
        self.assertEqual(models, {"301": "EMU3000", "302": "EMU3000"})

    def test_runs_entry_and_branch_runs_merge(self):
        data = make_synthetic_dense()
        entry = RUNS.entry(data, self.tra, overnight={"枋寮": 1, "臺東": 1})
        self.assertEqual(entry["id"], "southlink")
        self.assertEqual(entry["network"], "南迴線")
        self.assertEqual(entry["stops"], STOPS)
        self.assertEqual(entry["tracks"]["內獅"], 1)
        self.assertEqual(entry["tracks"]["枋野"], 3)
        for name, count in RUNS.PASSING.items():
            self.assertEqual(entry["tracks"][name], count, name)
        real_runs = [r for r in entry["runs"] if not r.get("positioning")]
        self.assertEqual(len(real_runs), 4)
        for r in real_runs:
            self.assertIn("枋野", r.get("passes", ()), r["train"])
        models = {r["train"]: r.get("model") for r in real_runs}
        self.assertEqual(models["301"], "EMU3000")
        self.assertEqual(models["302"], "EMU3000")
        self.assertIsNone(models["3501"])
        self.assertIsNone(models["3502"])

        with open(os.path.join(DATA, "tra_branch_runs.json"), encoding="utf-8") as f:
            existing = f.read()
        # Decision 1601: the file has the line's entry, which the merge
        # replaces where it stands; the other lines stay as they are.
        others = [l for l in json.loads(existing)["lines"] if l["network"] != "南迴線"]
        rendered = RUNS.entry_text(entry)
        merged_once = RUNS.with_entry(existing, rendered)
        parsed_once = json.loads(merged_once)
        self.assertEqual(len(parsed_once["lines"]), len(others) + 1)
        self.assertEqual([l["id"] for l in parsed_once["lines"]].count("southlink"), 1)
        original = json.loads(existing)["lines"]
        index = next(i for i, line in enumerate(original) if line["network"] == "南迴線")
        self.assertEqual(parsed_once["lines"], original[:index] + [entry] + original[index + 1:])
        # Replacing an existing entry is idempotent and does not duplicate.
        merged_twice = RUNS.with_entry(merged_once, rendered)
        self.assertEqual(merged_twice, merged_once)

    def test_cli_check_and_dry_run(self):
        data = make_synthetic_dense()
        tra_path = os.path.join(DATA, "tra.json")
        branch_path = os.path.join(DATA, "tra_branch_runs.json")
        with open(branch_path, encoding="utf-8") as f:
            branch_text = f.read()

        with tempfile.TemporaryDirectory() as tmp:
            dense_path = os.path.join(tmp, "dense.json")
            sched_path = os.path.join(tmp, "south-link-schedule.json")
            runs_path = os.path.join(tmp, "branch_runs.json")
            with open(dense_path, "w", encoding="utf-8") as f:
                json.dump(data, f, ensure_ascii=False)
            with open(runs_path, "w", encoding="utf-8") as f:
                f.write(branch_text)

            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                self.assertEqual(SCHEDULE.main([dense_path, tra_path, sched_path]), 0)
                self.assertEqual(SCHEDULE.main(["--check", dense_path, tra_path, sched_path]), 0)
                self.assertEqual(SCHEDULE.main(["--check", dense_path]), 2)
            with open(sched_path, "a", encoding="utf-8") as f:
                f.write(" ")
            with contextlib.redirect_stdout(buf):
                self.assertEqual(SCHEDULE.main(["--check", dense_path, tra_path, sched_path]), 1)

            # Dry-run must not modify runs_path, and works with 2 or 3 arguments.
            with contextlib.redirect_stdout(buf):
                self.assertEqual(RUNS.main(["--dry-run", dense_path, tra_path]), 0)
                self.assertEqual(RUNS.main(["--dry-run", dense_path, tra_path, runs_path]), 0)
                self.assertEqual(RUNS.main(["--dry-run", dense_path]), 2)
            with open(runs_path, encoding="utf-8") as f:
                self.assertEqual(f.read(), branch_text)

            # Check fails before writing, passes after writing.
            with contextlib.redirect_stdout(buf):
                self.assertEqual(RUNS.main(["--check", dense_path, tra_path, runs_path]), 1)
                self.assertEqual(RUNS.main([dense_path, tra_path, runs_path]), 0)
                self.assertEqual(RUNS.main(["--check", dense_path, tra_path, runs_path]), 0)


@unittest.skipUnless(
    os.environ.get("SOUTH_LINK_DENSE"),
    "set SOUTH_LINK_DENSE to the reference website's tra_schedule_dense.json",
)
class TheTimetable(unittest.TestCase):
    def test_the_files_are_the_timetables(self):
        dense = os.environ["SOUTH_LINK_DENSE"]
        tra = os.path.join(DATA, "tra.json")
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            self.assertEqual(
                SCHEDULE.main(["--check", dense, tra, os.path.join(DATA, "tra-south-link-schedule.json")]),
                0,
            )
            self.assertEqual(
                RUNS.main(["--dry-run", dense, tra, os.path.join(DATA, "tra_branch_runs.json")]),
                0,
            )
        with open(dense, encoding="utf-8") as f:
            data = json.load(f)
        entry = RUNS.entry(data, read("tra.json"))
        real = [r for r in entry["runs"] if not r.get("positioning")]
        pos = [r for r in entry["runs"] if r.get("positioning")]
        self.assertEqual(len(real), 44)
        self.assertEqual(len(pos), 2)
        self.assertEqual(entry["overnight"], {"枋寮": 5, "臺東": 4})
        self.assertEqual(entry["tracks"]["內獅"], 1)
        self.assertEqual(entry["tracks"]["枋野"], 3)
        crossing_fangye = [r for r in real if any(c[0] == "枋野" for c in r["calls"])]
        self.assertEqual(len(crossing_fangye), 40)
        for r in crossing_fangye:
            self.assertIn("枋野", r.get("passes", ()), r["train"])


if __name__ == "__main__":
    unittest.main()
