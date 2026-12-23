"""Taiwan's 45 places measured again from the real ways kept in
fixtures/taiwan_ways.json, offline: against what was found without this tool,
and against the answers last looked at.

    python3 -B tools/station-throats/test_taiwan_answers.py --write   # the answers again, after a new extract or a new rule
"""
import json
import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import extract_throats as X

ANSWERS = os.path.join(HERE, "fixtures", "taiwan_answers.json")


def load(*path):
    with open(os.path.join(HERE, *path), encoding="utf-8") as f:
        return json.load(f)


def summary(r):
    """What of an extraction a table of terminals is filled in from."""
    out = {"id": r["id"], "flags": r["flags"], "status": r["status"]}
    if "passing_places" in r:
        return {**out, "passing_places": [[p["from"], p["to"], p["tracks"], p["open_end"]] for p in r["passing_places"]]}
    return {**out, "approach": r["approach_tracks"], "centre": r["tracks_at_centre"], "turnback": r["turnback"], "radius": r["radius_used_m"],
            "crossovers": [[c["form"], c["from"], c["to"], c["between"]] for c in r["crossovers"]]}


def measured():
    data = load("fixtures", "taiwan_ways.json")
    return {s["id"]: X.measure(s, data) for s in load("sites", "taiwan.json")["sites"]}


# The crossovers trains change track over, as found without this tool when
# Taiwan's terminals were first looked at (decision 1845): their ways, and the
# stretch of line they take. The two count from slightly different places, so
# 10 m between them. Both read OpenStreetMap: a check of the reckoning, not a
# second source.
SEPARATELY = {
    "thsr_sched:THSR@左營": ({"501134072", "501132942"}, 606, 971),
    "tra:宜蘭線@蘇澳": ({"1033291383", "1342590439"}, 301, 441),
    "tra:北迴線@蘇澳新": ({"1342590457", "1342590445"}, 328, 497),
    "krtc:KR@岡山車站": ({"1316259259", "1316259260"}, 149, 266),
    "ntdlrt:V@紅樹林": ({"658152869", "658152870"}, 23, 58),
    "ntdlrt:V@崁頂": ({"605463607", "605463608"}, 42, 95),
    "ntalrt:K@十四張": ({"1137756551", "1137756552"}, 46, 107),
}


class TaiwanTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.found = measured()

    def test_every_place_is_as_last_looked_at(self):
        answers = {a["id"]: a for a in load("fixtures", "taiwan_answers.json")["stations"]}
        self.assertEqual(len(answers), 45)
        self.assertEqual(sorted(self.found), sorted(answers))
        for i, answer in answers.items():
            with self.subTest(i):
                self.assertEqual(summary(self.found[i]), answer)

    def test_the_crossovers_found_separately(self):
        for i, (ways, start, end) in SEPARATELY.items():
            with self.subTest(i):
                found = [c for c in self.found[i]["crossovers"] if set(c["ways"]) & ways and c["between"] == "main-main"]
                self.assertEqual({w for c in found for w in c["ways"]}, ways)
                self.assertAlmostEqual(min(c["from"] for c in found), start, delta=10)
                self.assertAlmostEqual(max(c["to"] for c in found), end, delta=10)
                self.assertEqual(self.found[i]["turnback"], "both_ways")

    def test_the_only_place_to_pass_on_the_pingxi_line_is_shifen(self):
        """As its timetable has it: two trains meet at Shifen, and nowhere else between the ends."""
        between = [p for p in self.found["tra:PINGXI@三貂嶺-菁桐"]["passing_places"] if not p["open_end"]]
        self.assertEqual(len(between), 1)
        for end in between[0]["ends"]:
            self.assertLess(math.hypot(*X.flat((121.7751, 25.0411), end)), 400)

    def test_a_crossover_tagged_as_a_yard_track_waits_for_a_person(self):
        """Fisherman's Wharf: its two tracks bend sharply where they were drawn
        crooked, and its scissors (873076881, 873076882) is tagged as a yard."""
        r = self.found["ntdlrt:VB@淡水漁人碼頭"]
        self.assertEqual((r["approach_tracks"], r["turnback"], r["needs_manual_verify"]), (2, "none", True))
        self.assertEqual(r["flags"], ["double_approach_no_crossover"])


if __name__ == "__main__":
    if sys.argv[1:] == ["--write"]:
        X.write(ANSWERS, {"attribution": X.ATTRIBUTION, "source": load("fixtures", "taiwan_ways.json")["source"]}, "stations", [summary(r) for _, r in sorted(measured().items())])
    else:
        unittest.main()
