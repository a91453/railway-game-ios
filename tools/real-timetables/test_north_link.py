#!/usr/bin/env python3
"""Decision 1360: the North-Link Line's two extraction tools and the files
they wrote.

    python3 -I -m unittest discover -s tools/real-timetables -p 'test_*.py' -v

The committed files are checked against the game's `tra.json` and
`station_names.json`; the tools' rules against a small made-up timetable.
With `NORTH_LINK_DENSE=<the reference website's tra_schedule_dense.json>`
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


SCHEDULE = tool("extract_north_link_schedule")
RUNS = tool("extract_north_link_runs")
STOPS = ["蘇澳新", "永樂", "東澳", "南澳", "武塔", "漢本", "和平", "和仁", "崇德", "新城 (太魯閣)", "景美", "北埔", "花蓮"]


def stop(name, seconds, calls=True):
    return {"name": name, "lat": 24.0, "lon": 121.6, "arrSec": seconds, "depSec": seconds, "stop": calls}


class TheFiles(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tra = read("tra.json")
        cls.schedule = read("tra-north-link-schedule.json")
        cls.names = read("station_names.json")["systems"]["tra_sched"]
        cls.entry = next(entry for entry in read("tra_branch_runs.json")["lines"] if entry["network"] == "北迴線")

    def test_the_line_is_tra_jsons(self):
        self.assertEqual(SCHEDULE.stations(self.tra), STOPS)
        self.assertEqual(RUNS.line_stops(self.tra), STOPS)

    def test_the_timetable_is_a_monday_of_the_lines_stations(self):
        self.assertEqual(self.schedule["date"], "20261019")
        self.assertEqual(len(self.schedule["trains"]), 98)
        for train in self.schedule["trains"]:
            names = [s["name"] for s in train["stops"]]
            self.assertTrue(set(names) <= set(STOPS), train["train"])
            self.assertNotIn("新城", names, "the game's name, 新城 (太魯閣)")
            self.assertTrue(train["stops"][0]["stop"] and train["stops"][-1]["stop"], train["train"])
            self.assertEqual([s["order"] for s in train["stops"]], list(range(1, len(names) + 1)))
            # One way along the line.
            places = [STOPS.index(name) for name in names]
            self.assertIn(places, (sorted(places), sorted(places, reverse=True)), train["train"])
        self.assertTrue(any(s["name"] == "新城 (太魯閣)" for t in self.schedule["trains"] for s in t["stops"]))

    def test_every_station_has_its_names(self):
        for name in STOPS:
            self.assertIn(name, self.names)
        self.assertEqual(self.names["新城 (太魯閣)"], {"en": "Xincheng (Taroko)", "ja": "新城（太魯閣）"})
        self.assertEqual(self.names["枋野"], {"en": "Fangye", "ja": "枋野"})

    def test_the_runs_entry(self):
        self.assertEqual(self.entry["id"], "northlink")
        self.assertEqual(self.entry["stops"], STOPS)
        self.assertEqual(self.entry["overnight"], {"花蓮": 10, "蘇澳新": 5})
        self.assertEqual(sorted(self.entry["tracks"]), sorted(STOPS))
        for name in RUNS.OVERTAKE_STATIONS:
            self.assertEqual(self.entry["tracks"][name], 4, name)
        self.assertEqual(sum(1 for run in self.entry["runs"] if not run.get("positioning")), 116)


class TheRules(unittest.TestCase):
    def test_a_train_running_on_past_an_end_calls_there(self):
        data = {"dates": {SCHEDULE.DATE: [0, 1, 2]}, "trains": [
            # From Yilan, passing Su'aoxin, to Hualien.
            {"train": "1", "typeName": "自強", "carName": "EMU3000", "color": "", "stops": [
                stop("宜蘭", 0), stop("蘇澳新", 600, False), stop("南澳", 1200, False), stop("新城", 2400), stop("花蓮", 3000)]},
            # One call on the line only.
            {"train": "2", "typeName": "區間車", "carName": "", "color": "", "stops": [stop("花蓮", 0), stop("吉安", 300)]},
            # Starts and ends between, Hualien passed at neither end.
            {"train": "3", "typeName": "區間車", "carName": "", "color": "", "stops": [
                stop("南澳", 0), stop("武塔", 300, False), stop("和平", 900)]},
        ]}
        trains = SCHEDULE.extract(data, set(STOPS))
        # By the time each leaves its first call.
        self.assertEqual([t["train"] for t in trains], ["3", "1"])
        first = trains[1]["stops"]
        self.assertEqual([s["name"] for s in first], ["蘇澳新", "南澳", "新城 (太魯閣)", "花蓮"])
        self.assertEqual([s["stop"] for s in first], [True, False, True, True])
        self.assertEqual([s["stop"] for s in trains[0]["stops"]], [True, False, True])


@unittest.skipUnless(os.environ.get("NORTH_LINK_DENSE"), "set NORTH_LINK_DENSE to the reference website's tra_schedule_dense.json")
class TheTimetable(unittest.TestCase):
    def test_the_files_are_the_timetables(self):
        dense = os.environ["NORTH_LINK_DENSE"]
        tra = os.path.join(DATA, "tra.json")
        self.assertEqual(SCHEDULE.main(["--check", dense, tra, os.path.join(DATA, "tra-north-link-schedule.json")]), 0)
        self.assertEqual(RUNS.main(["--check", dense, tra, os.path.join(DATA, "tra_branch_runs.json")]), 0)


if __name__ == "__main__":
    unittest.main()
