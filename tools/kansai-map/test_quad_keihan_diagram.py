"""Decision 1365. Mutate the committed inputs independently of the exporter."""
from collections import Counter
import copy
from pathlib import Path
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import kansai_contracts as kc  # noqa: E402
import quad_keihan_diagram as trial  # noqa: E402


def at(run, code):
    return next(c for c in run["calls"] if c["code"] == code)


class KeihanTests(unittest.TestCase):
    def setUp(self):
        self.layout = kc.load("quad_keihan_kh.json")
        self.doc = kc.load("quad_keihan_kh_daytime_runs.json")
        self.runs = self.doc["runs"]

    def reject(self, reason):
        errors = kc.validate_quad_keihan_diagram(self.doc, self.layout)
        self.assertIn(reason, "\n".join(errors))

    def test_rebuild(self):
        self.assertEqual(kc.validate_quad_keihan_diagram(self.doc, self.layout), [])
        rebuilt = trial.serialize(trial.build_diagram(self.layout))
        self.assertEqual(rebuilt.encode(), (HERE / "quad_keihan_kh_daytime_runs.json").read_bytes())

    def test_layout_and_endpoints(self):
        self.assertEqual(kc.validate_quad_keihan_kh(self.layout), [])
        self.assertEqual(sum(round(s["lengthKm"] * 1000) for s in self.layout["sections"]), 11500)
        self.assertEqual(Counter(f["boardRule"] for s in self.layout["stations"] for f in s["faces"]),
                         {"open": 36, "closed": 2})
        for i, change in [(0, {"sources": {}}), (0, {"toDirectional": {}}), (1, {"tier": 0}),
                          (1, {"floor": 3}), (4, {"fenced": []}), (8, {"turnbacks": ["stub"]}),
                          (8, {"kyotoCrossovers": [["B_O", "A_O"]]}), (13, {"localMerge": []})]:
            with self.subTest(i=i, change=change):
                layout = copy.deepcopy(self.layout)
                layout["stations"][i].update(change)
                self.assertTrue(kc.validate_quad_keihan_kh(layout))
        self.layout["stations"][0]["portal"]["sharedNode"] = True
        self.layout["stations"][1]["transfer"]["sharedTracks"] = True
        self.layout["stations"][13]["yard"]["exit"] = "A_O"
        self.reject("KH03: expected portal")
        self.reject("KH04: expected transfer")
        self.reject("KH16: expected yard")

    def test_sections(self):
        for change in [dict(defaultSlotOrder=["A_K", "B_K", "B_O", "A_O"]), dict(expressSide="outer"),
                       dict(gaugeMm=1067), dict(maxSpeedKmh={"A": 100, "B": 110}),
                       dict(testDataOnly=False), dict(electrification="AC")]:
            with self.subTest(change=change):
                self.assertTrue(kc.validate_quad_keihan_kh({**self.layout, **change}))
        for i in (5, 6):
            section = self.layout["sections"][i]
            self.assertEqual(section["lengthKm"], 0.4)
            section["bidirectionalCrossovers"] = True
            self.reject("bidirectionalCrossovers")
            section["bidirectionalCrossovers"] = False
        self.layout["sections"].pop()
        self.reject("13 sections")

    def test_fence_and_absent_faces(self):
        stations = self.layout["stations"]
        stations[4]["faces"][1]["boardRule"] = "open"
        stations[2]["faces"].append(stations[1]["faces"][1])
        self.reject("KH07/A_K: expected boardRule=closed")
        self.reject("KH05: wrong platform tracks")

    def test_phase_and_branch_counts(self):
        self.assertEqual(len(self.runs), 60)
        for way, phases in [("K", [1, 7, 9, 13, 19, 21]), ("O", [0, 6, 10, 12, 18, 22])]:
            runs = [r for r in self.runs if r["direction"] == way]
            self.assertEqual(Counter(r["lane"] for r in runs), {"express": 20, "local": 10})
            self.assertEqual(Counter(r["service"] for r in runs), {"T": 10, "Q": 5, "F": 5, "L": 10})
            self.assertEqual(sorted(at(r, "KH04")["depSec"] for r in runs),
                             [43200 + 1440 * n + 60 * m for n in range(5) for m in phases])
        self.runs.pop()
        self.reject("120-minute pattern")

    def test_kyobashi_clearance_across_window(self):
        last = max((r for r in self.runs if r["direction"] == "O"), key=lambda r: at(r, "KH04")["depSec"])
        at(last, "KH04")["depSec"] += 1
        self.reject("O KH04 A departures: only 119s clearance")

    def test_merge_conflict(self):
        t = next(r for r in self.runs if r["origin"] == "淀屋橋" and r["service"] == "T"
                 and at(r, "KH04")["depSec"] % 1440 == 19 * 60)
        c = at(t, "KH16")
        c.update(arrSec=c["arrSec"] + 1, depSec=c["depSec"] + 1)
        self.reject("K KH16 merge: only 119s")

    def test_interchange_both_directions_of_transfer(self):
        local = next(r for r in self.runs if r["destination"] == "出町柳" and r["service"] == "L")
        c = at(local, "KH11")
        self.assertEqual((c["arrSec"], c["depSec"]), (43920, 44220))
        for field, shift in (("arrSec", 1), ("depSec", -1)):
            c[field] += shift
            self.reject("KH11: failed K interchange")
            c[field] -= shift

        short = next(r for r in self.runs if r["origin"] == "萱島")
        at(short, "KH11")["depSec"] = 43500
        self.reject("KH11: failed O interchange")

    def test_turn_ledger(self):
        ids = {r["id"]: r for r in self.runs}
        turns = self.doc["turns"]
        self.assertEqual(len(turns), 5)
        self.assertEqual(sum(t["shiftSec"] == 7200 for t in turns), 3)
        for t in turns:
            a = ids[t["inbound"]]["calls"][-1]
            b = ids[t["outbound"]]["calls"][0]
            self.assertEqual([a["faceID"], b["faceID"]], ["KH16-B_K", "KH16-B_O"])
            self.assertEqual(b["depSec"] + t["shiftSec"] - a["arrSec"], 1710)
        t = turns[0]
        for field, value in (("enterSec", t["enterSec"] - 1), ("leaveSec", t["leaveSec"] + 1),
                             ("leaveSec", t["enterSec"] + 239), ("shiftSec", 7200),
                             ("path", ["KH16-B_K", "Neyagawa", "KH16-A_O"])):
            old = t[field]
            t[field] = value
            self.reject("invalid turn")
            t[field] = old
        t["leaveSec"] = turns[1]["enterSec"] + 1
        self.reject("berth overlap 1s")
        turns.pop()
        self.reject("missing or reused")

    def test_short_turn_599_seconds(self):
        turn = self.doc["turns"][0]
        runs = {r["id"]: r for r in self.runs}
        end = runs[turn["inbound"]]["calls"][-1]["arrSec"] + 599
        runs[turn["outbound"]]["calls"][0].update(arrSec=end, depSec=end)
        self.reject("(+599s)")

    def test_no_false_terminal(self):
        t = next(r for r in self.runs if r["service"] == "T" and r["direction"] == "K")
        t["calls"].pop()
        self.reject("missing continuation")
        t["calls"][-1]["faceID"] = "KH16-A_K"
        self.reject("incorrect T stops")
        t["calls"] = t["calls"][:3]
        self.reject("missing continuation")

    def test_ten_templates(self):
        self.assertEqual({r["service"]: sum(c["faceID"] is not None for c in r["calls"]) - 2
                          for r in self.doc["samples"]},
                         dict(L=14, C=8, Q=4, Qm=3, X=3, F=3, Fm=2, T=2, I=2, Z=2))
        for r in self.doc["samples"]:
            with self.subTest(kind=r["service"]):
                c = at(r, "KH07")
                old = c["faceID"]
                c["faceID"] = None if old else "KH07-" + c["trackKey"]
                self.reject("incorrect " + r["service"] + " stops")
                c["faceID"] = old
        self.doc["samples"].pop()
        self.reject("ten kinds")

    def test_times_and_source(self):
        r = self.runs[0]
        at(r, "KH03")["trackKey"] = "N_K"
        at(r, "KH05")["arrSec"] = at(r, "KH04")["depSec"] + 1
        self.reject("wrong track or face")
        self.reject("speed cap exceeded")
        self.reject("invalid times")
        r["lane"] = "local"
        self.reject("wrong direction, lane")


if __name__ == "__main__":
    unittest.main()
