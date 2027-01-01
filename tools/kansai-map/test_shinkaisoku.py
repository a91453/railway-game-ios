"""Tests of the special rapid trains' day (`shinkaisoku.py`, decision 2549)."""
import collections
import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402
import shinkaisoku as sk  # noqa: E402


class SpecialRapidTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(os.path.join(kc.PACK, "metro_runs.json"), encoding="utf-8") as f:
            cls.line = next(line for line in json.load(f)["lines"] if line["id"] == "jrwest:A")
        cls.fast = [run for run in cls.line["runs"] if run.get("lane") == "express"]

    def test_the_pack_holds_the_tools_day(self):
        slow = next(run["calls"] for run in self.line["runs"] if "lane" not in run and [c[0] for c in run["calls"]] == self.line["stops"])
        made = sk.runs(self.line["stops"], [b[2] - a[2] for a, b in zip(slow, slow[1:])])
        self.assertEqual(sk.problems(made), [])
        self.assertEqual(sorted(made, key=lambda run: run["train"]), sorted(self.fast, key=lambda run: run["train"]))
        self.assertEqual(self.line["expressOvernight"], sk.overnight())

    def test_they_stop_at_eight_stations_and_pass_the_others(self):
        self.assertEqual(len(self.fast), 150)
        for run in self.fast:
            names = [call[0] for call in run["calls"]]
            stops = self.line["stops"]
            way = stops if stops.index(names[0]) < stops.index(names[-1]) else stops[::-1]
            self.assertEqual(names, way[way.index(names[0]):way.index(names[-1]) + 1], run["train"])
            self.assertEqual(run["passes"], [name for name in names if name not in sk.STOPS], run["train"])
            for name, arrival, departure in run["calls"]:
                self.assertEqual(departure - arrival, sk.DWELL if name in sk.STOPS and name not in (names[0], names[-1]) else 0, run["train"])

    def test_one_every_quarter_of_an_hour_in_54_minutes(self):
        whole = [run for run in self.fast if len(run["calls"]) == len(self.line["stops"])]
        self.assertEqual({run["calls"][-1][1] - run["calls"][0][2] for run in whole}, {54 * 60})
        for first in ("京都", "神戶"):
            leaves = sorted(run["calls"][0][2] for run in whole if run["calls"][0][0] == first)
            self.assertEqual({b - a for a, b in zip(leaves, leaves[1:])}, {900}, first)

    def test_a_station_on_the_way_holds_one_set_for_the_night(self):
        # The game sends a run with the first set standing at its first stop.
        sets = collections.Counter({name: sum(counts) for name, counts in self.line["expressOvernight"].items()})
        for name, count in self.line["overnight"].items():
            sets[name] += count
        for name, count in sets.items():
            self.assertLessEqual(count, 4 if name in ("京都", "神戶") else 1, name)
        self.assertEqual(sum(sum(counts) for counts in self.line["expressOvernight"].values()), 8)

    def test_a_missing_set_is_found(self):
        short = [run for run in self.fast if run["calls"][0][0] != "高槻"]
        self.assertTrue(sk.problems(short))


if __name__ == "__main__":
    unittest.main()
