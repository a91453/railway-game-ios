#!/usr/bin/env python3
"""Decision 1643. Set PINGTUNG_DENSE to check both files against the original feed."""
import json
import os
from pathlib import Path
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import extract_pingtung_runs as runs
import extract_pingtung_schedule as schedule

DATA = HERE.parents[1] / "RailwayGameApp/Resources/RealRailways"


def read(name):
    return json.loads((DATA / (name + ".json")).read_text())


class PingtungTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tra = read("tra")
        cls.stops = runs.stations(cls.tra)
        cls.day = read("tra-pingtung-schedule")
        cls.line, = [line for line in read("tra_branch_runs")["lines"] if line["network"] == "屏東線"]

    def test_traces_join_once_at_kaohsiung(self):
        self.assertEqual(self.line["stops"], self.stops)
        self.assertEqual(len(set(self.stops)), 27)
        self.assertEqual(self.stops[:7], ["新左營", "左營(舊城)", "內惟", "美術館", "鼓山", "三塊厝", "高雄"])
        self.assertEqual(self.stops[-1], "枋寮")
        sections = read("tra_track_sections")["pairs"]
        names = ["左營" if s == "左營(舊城)" else s for s in self.stops]
        legs = [sections["|".join(sorted(pair))]["tracks"] for pair in zip(names, names[1:])]
        self.assertEqual(legs, [2] * 19 + [1, 1, 2, 2, 1, 1, 1])

    def test_monday_matches_weekly_runs_including_passes(self):
        self.assertEqual(self.day["date"], "20261019")
        monday = [r for r in self.line["runs"] if 1 in r["days"] and not r.get("positioning")]
        self.assertEqual(len(monday), 216)
        self.assertEqual(len(self.day["trains"]), len(monday))
        for train, run in zip(self.day["trains"], monday):
            self.assertEqual(train["train"], run["train"])
            self.assertNotIn("專", train["carName"])
            self.assertNotEqual(train["typeName"], "其他")
            self.assertEqual(run.get("model", run["type"]), train["carName"])
            stops = train["stops"]
            self.assertEqual(run["calls"], [[s["name"], s["arrSec"], s["depSec"]] for s in stops])
            self.assertEqual(run.get("passes", []), [s["name"] for s in stops if not s["stop"]])
            self.assertEqual([s["order"] for s in stops], list(range(1, len(stops) + 1)))
            self.assertTrue(stops[0]["stop"] and stops[-1]["stop"])
            self.assertGreaterEqual(len(stops), 2)
            indices = [self.stops.index(s["name"]) for s in stops]
            self.assertEqual(abs(indices[-1] - indices[0]), len(indices) - 1)

    def test_peak_and_positioning_trips(self):
        departures = [t["stops"][0]["depSec"] for t in self.day["trains"] if t["stops"][0]["name"] == "新左營"]
        self.assertEqual(len(departures), 102)
        self.assertEqual(max(sum(start <= t < start + 3600 for t in departures) for start in departures), 9)
        transfers = [r for r in self.line["runs"] if r["type"] == "調度回送"]
        self.assertEqual(len(transfers), 23)
        for run in transfers:
            self.assertTrue(run["positioning"])
            self.assertEqual(run["train"], "回送")
            self.assertEqual(run["passes"], [stop[0] for stop in run["calls"][1:-1]])
        for day in range(7):
            passenger = [r for r in self.line["runs"] if day in r["days"] and not r.get("positioning")]
            self.assertEqual(len(passenger), 216)

    def test_daily_fleet_balances(self):
        start = self.line["overnight"]
        for day in range(7):
            idle, stuck = runs.branch.play(self.line["runs"], day, start)
            self.assertIsNone(stuck)
            self.assertEqual({s: len(t) for s, t in idle.items() if t}, start)

    def test_through_train_in_either_direction(self):
        for names, expected in [
            (["楠梓", "新左營", "左營", "內惟", "美術館"], ["新左營", "左營(舊城)", "內惟"]),
            (["加祿", "枋寮", "東海", "佳冬"], ["枋寮", "東海"]),
        ]:
            train = {"train": "A", "typeName": "自強", "carName": "自強(PP障)",
                     "stops": [{"name": s, "stop": s == expected[-1]} for s in names]}
            result = runs.clipped(train, self.stops)
            self.assertEqual([s["name"] for s in result["stops"]], expected)
            self.assertEqual([s["stop"] for s in result["stops"]], [True] + [False] * (len(expected) - 2) + [True])
            train["stops"].reverse()
            self.assertEqual(runs.clipped(train, self.stops)["stops"], result["stops"][::-1])
        self.assertIsNone(runs.clipped(dict(train, carName="普通車(專)"), self.stops))
        self.assertIsNone(runs.clipped(dict(train, typeName="其他"), self.stops))
        self.assertIsNone(runs.clipped(dict(train, stops=train["stops"][:2]), self.stops))

    @unittest.skipUnless(os.getenv("PINGTUNG_DENSE"), "set PINGTUNG_DENSE to replay the source")
    def test_source(self):
        data = json.loads(Path(os.environ["PINGTUNG_DENSE"]).read_text())
        self.assertEqual(schedule.schedule(data, self.tra), self.day)
        self.assertEqual(runs.entry(data, self.tra), self.line)


if __name__ == "__main__":
    unittest.main()
