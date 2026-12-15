#!/usr/bin/env python3
"""Decision 1363: the Taitung Line's two extraction tools and the files
they wrote.

    python3 -I -m unittest discover -s tools/real-timetables -p 'test_taitung.py' -v

The committed files are checked against the game's `tra.json` and
`station_names.json`; the tools' rules against a small made-up timetable.
With `TAITUNG_DENSE=<the reference website's tra_schedule_dense.json>`
both tools also run with `--check`, so the files are the ones the timetable
gives.
"""
import importlib.util
import json
import os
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


SCHEDULE = tool("extract_taitung_schedule")
RUNS = tool("extract_taitung_runs")
STOPS = [
    "臺東", "山里", "鹿野", "瑞源", "瑞和", "關山", "海端", "池上", "富里", "東竹", "東里", "玉里", "三民", "瑞穗",
    "富源", "大富", "光復", "萬榮", "鳳林", "南平", "林榮新光", "豐田", "壽豐", "平和", "志學", "吉安", "花蓮",
]
# `RealLineTrackProfile.taitungLine`: the stations its double stretches run
# from and to, by their index in STOPS.
DOUBLE = [(0, 1), (10, 11), (12, 13), (16, 22)]


def stop(name, seconds, calls=True):
    return {"name": name, "lat": 23.0, "lon": 121.2, "arrSec": seconds, "depSec": seconds, "stop": calls}


def double(index):
    """Whether the second track runs past the station at `index`."""
    return any(first <= index <= last for first, last in DOUBLE)


class TheFiles(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tra = read("tra.json")
        cls.schedule = read("tra-taitung-schedule.json")
        cls.names = read("station_names.json")["systems"]["tra_sched"]
        cls.entry = next(entry for entry in read("tra_branch_runs.json")["lines"] if entry["network"] == "臺東線")

    def test_the_line_is_tra_jsons(self):
        self.assertEqual(len(STOPS), 27)
        self.assertEqual(SCHEDULE.stations(self.tra), STOPS)
        self.assertEqual(RUNS.line_stops(self.tra), STOPS)

    def test_the_timetable_is_a_monday_of_the_lines_stations(self):
        self.assertEqual(self.schedule["date"], "20261019")
        self.assertEqual(len(self.schedule["trains"]), 69)
        for train in self.schedule["trains"]:
            names = [s["name"] for s in train["stops"]]
            self.assertTrue(set(names) <= set(STOPS), train["train"])
            self.assertTrue(train["stops"][0]["stop"] and train["stops"][-1]["stop"], train["train"])
            self.assertEqual([s["order"] for s in train["stops"]], list(range(1, len(names) + 1)))
            # One way along the line, every station between its ends.
            places = [STOPS.index(name) for name in names]
            step = 1 if places[-1] > places[0] else -1
            self.assertEqual(places, list(range(places[0], places[-1] + step, step)), train["train"])

    def test_every_station_has_its_names(self):
        for name in STOPS:
            self.assertIn(name, self.names)
        self.assertEqual(self.names["臺東"], {"en": "Taitung", "ja": "台東"})
        self.assertEqual(self.names["玉里"], {"en": "Yuli", "ja": "玉里"})

    def test_the_runs_entry(self):
        self.assertEqual(self.entry["id"], "taitung")
        self.assertEqual(self.entry["stops"], STOPS)
        self.assertEqual(self.entry["overnight"], {"臺東": 9, "玉里": 3, "花蓮": 4})
        self.assertEqual(sorted(self.entry["tracks"]), sorted(STOPS))
        self.assertEqual(sum(1 for run in self.entry["runs"] if not run.get("positioning")), 79)
        for name, tracks in RUNS.PASSING.items():
            self.assertEqual(self.entry["tracks"][name], tracks, name)
        self.assertEqual(self.entry["tracks"]["玉里"], 4)
        for name in ("瑞和", "大富", "平和"):
            self.assertEqual(self.entry["tracks"][name], 1, f"{name} cannot pass two trains")

    def test_the_single_stretches_stations_are_the_passing_ones(self):
        # Every station of a single stretch between its ends (none of a
        # double one) has its real tracks in PASSING.
        single = {STOPS[i] for i in range(1, len(STOPS) - 1) if not double(i)}
        self.assertEqual(single, set(RUNS.PASSING))
        # And a station of a double stretch between the ends holds its two
        # main tracks and at most one loop, or Yuli's two.
        for i in range(1, len(STOPS) - 1):
            if double(i):
                self.assertIn(self.entry["tracks"][STOPS[i]], (2, 3) if STOPS[i] != "玉里" else (4,), STOPS[i])


class TheRules(unittest.TestCase):
    def test_a_train_running_on_past_an_end_calls_there(self):
        data = {"dates": {SCHEDULE.DATE: [0, 1, 2]}, "trains": [
            # From Kaohsiung by the South-Link Line, passing Taitung, to
            # Hualien.
            {"train": "1", "typeName": "自強", "carName": "EMU3000", "color": "", "stops": [
                stop("知本", 0), stop("臺東", 600, False), stop("山里", 900, False), stop("玉里", 2400), stop("花蓮", 4800)]},
            # One call on the line only.
            {"train": "2", "typeName": "區間車", "carName": "", "color": "", "stops": [stop("花蓮", 0), stop("北埔", 300)]},
            # Starts and ends between, Taitung passed at neither end.
            {"train": "3", "typeName": "區間車", "carName": "", "color": "", "stops": [
                stop("池上", 0), stop("海端", 300, False), stop("關山", 900)]},
        ]}
        trains = SCHEDULE.extract(data, set(STOPS))
        self.assertEqual([t["train"] for t in trains], ["3", "1"])
        first = trains[1]["stops"]
        self.assertEqual([s["name"] for s in first], ["臺東", "山里", "玉里", "花蓮"])
        self.assertEqual([s["stop"] for s in first], [True, False, True, True])
        self.assertEqual([s["stop"] for s in trains[0]["stops"]], [True, False, True])


@unittest.skipUnless(os.environ.get("TAITUNG_DENSE"), "set TAITUNG_DENSE to the reference website's tra_schedule_dense.json")
class TheTimetable(unittest.TestCase):
    def test_the_files_are_the_timetables(self):
        dense = os.environ["TAITUNG_DENSE"]
        tra = os.path.join(DATA, "tra.json")
        self.assertEqual(SCHEDULE.main(["--check", dense, tra, os.path.join(DATA, "tra-taitung-schedule.json")]), 0)
        self.assertEqual(RUNS.main(["--check", dense, tra, os.path.join(DATA, "tra_branch_runs.json")]), 0)


if __name__ == "__main__":
    unittest.main()
