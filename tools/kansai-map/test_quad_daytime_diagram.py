"""Independent checks of the B2 trial, including mutations of the exported data."""
from collections import Counter
import contextlib
import copy
import hashlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import extract_kansai_runs as extract  # noqa: E402
import kansai_contracts as kc  # noqa: E402
import quad_daytime_diagram as trial  # noqa: E402


def at(run, number):
    return next(c for c in run["calls"] if c["code"] == f"JR-A{number}")


class QuadDaytimeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.quad = kc.load("quad_jrwest_a.json")
        cls.committed = kc.load("quad_jrwest_a_daytime_runs.json")

    def setUp(self):
        self.doc = copy.deepcopy(self.committed)
        self.runs = self.doc["runs"]

    def train(self, kind, direction="D", destination=None):
        return next(r for r in self.runs if r["service"] == kind and r["direction"] == direction
                    and (not destination or r["destination"] == destination)
                    and any(c["code"] == "JR-A47" and 43200 <= c["depSec"] < 44100 for c in r["calls"]))

    def rejected(self, *phrases):
        errors = kc.validate_quad_daytime_diagram(self.doc, self.quad)
        for phrase in phrases:
            self.assertTrue(any(phrase in e for e in errors), (phrase, errors[:6]))

    def test_standalone_export(self):
        def fingerprints():
            return [hashlib.sha256((Path(kc.PACK) / name).read_bytes()).hexdigest()
                    for name in ("jrwest.json", "metro_runs.json")]

        before = fingerprints()
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / trial.CANDIDATE.name
            with patch.object(trial, "CANDIDATE", output), patch.object(extract, "merge") as merge:
                with contextlib.redirect_stdout(io.StringIO()):
                    extract.main("--quad-daytime")
                with self.assertRaises(SystemExit):
                    extract.main(kc.PACK, "--quad-daytime")
                merge.assert_not_called()
            self.assertEqual(output.read_bytes(), trial.CANDIDATE.read_bytes())
        self.assertEqual(fingerprints(), before)
        metro = HERE.parent / "real-timetables" / "extract_metro_runs.py"
        self.assertIn("BETWEEN_TRACKS = 3", metro.read_text(encoding="utf-8").splitlines())

    def test_candidate_and_stops(self):
        self.assertEqual(kc.validate_quad_daytime_diagram(self.doc), [])
        self.assertTrue(self.doc["testDataOnly"])
        self.assertEqual(len(self.runs), 150)
        self.assertEqual(self.doc["labels"]["R"], {"A31-A38": "普通", "A38-A63": "快速", "sameTrain": True})
        for direction in ("D", "U"):
            for kind, count in (("S", 8), ("R", 19), ("Rm", 14)):
                run = next(r for r in self.runs if r["direction"] == direction and r["service"] == kind)
                self.assertEqual(sum(c["faceID"] is not None for c in run["calls"]), count)
            s, r, p = (self.train(k, direction) for k in ("S", "R", "P"))
            self.assertEqual(at(s, 54)["trackKey"], f"E{direction}_STOP")
            self.assertEqual(at(p, 38)["trackKey"], f"L{direction}_LOOP")
            self.assertEqual(at(r, 38)["trackKey"], "L" + direction)
            self.assertEqual([s["lane"], r["lane"], p["lane"]], ["express", "local", "local"])
            for number in (46, 47):
                self.assertEqual(at(s, number)["faceID"], at(r, number)["faceID"])
                self.assertNotEqual(at(r, number)["faceID"], at(p, number)["faceID"])

    def test_two_hours_by_directed_section_and_branch(self):
        # Independently count arrivals at the far end of every interval,
        # while the production check counts departures at the near end.
        for direction in ("D", "U"):
            counts, branches = Counter(), Counter()
            for run in self.runs:
                if run["direction"] != direction or run["service"] not in ("P", "R", "S"):
                    continue
                calls = run["calls"]
                for a, b in zip(calls, calls[1:]):
                    if 43200 <= b["arrSec"] < 50400:
                        counts[min(a["code"], b["code"]), run["service"]] += 1
                for key in ("origin", "destination"):
                    if run[key].startswith("A49/") and 43200 <= at(run, 49)["depSec"] < 50400:
                        branches[key, run[key]] += 1
            for i in range(31, 63):
                self.assertEqual([counts[f"JR-A{i}", k] for k in ("S", "R", "P")],
                                 [8, 8, 0 if i < 38 else 16])
            self.assertEqual(branches, {("origin", "A49/Tozai" if direction == "D" else "A49/Takarazuka"): 8,
                                        ("destination", "A49/Takarazuka" if direction == "D" else "A49/Tozai"): 8})

    def test_kyoto_local_overlay(self):
        p = self.train("P")
        # Add eight all-stop paths per hour east of Takatsuki.
        for i in range(16):
            extra = copy.deepcopy(p)
            extra.update(id=f"extra-{i}", origin="A31/L", destination="A38/L_LOOP")
            extra["calls"] = copy.deepcopy(self.train("R")["calls"][:8])
            for j, c in enumerate(extra["calls"]):
                c.update(arrSec=43200 + 450 * i + 210 * j, depSec=43230 + 450 * i + 210 * j)
            self.runs.append(extra)
        self.rejected("JR-A31", "expected P 0 tph", "invalid P direction")

    def test_tsukamoto_length(self):
        self.train("P")["cars"] = 12
        self.rejected("JR-A48: unknown or exceeded car limit")

    def test_unknown_length_is_not_unlimited(self):
        quad = copy.deepcopy(self.quad)
        face = next(f for f in quad["stations"][17]["faces"] if f["trackKey"] == "LD")
        face["maxCars"] = None
        self.assertIn("JR-A48: unknown or exceeded car limit", "\n".join(kc.validate_quad_daytime_diagram(self.doc, quad)))

    def test_closed_outer_platform(self):
        at(self.train("P"), 48).update(trackKey="ED", faceID="A48-ED")
        self.rejected("JR-A48: closed or mismatched face")

    def test_ashiya_through_track_has_no_stop(self):
        at(self.train("S", "U"), 54).update(trackKey="EU", faceID="A54-EU")
        self.rejected("expected track EU_STOP", "closed or mismatched face")

    def test_branch_loss(self):
        self.runs.remove(self.train("P", destination="A49/Takarazuka"))
        self.rejected("A49/Takarazuka: unbalanced branch", "expected P 8 tph", "overnight inventory")

    def test_shared_face_clearance(self):
        # A positive gap of 29 seconds still fails, even on different lanes.
        r, s = self.train("R"), self.train("S")
        at(r, 47)["arrSec"] = at(s, 47)["depSec"] + 29
        self.rejected("('JR-A47', 'ED'): track occupation conflict")

    def test_freight_conflicts_even_without_boarding(self):
        f, r = self.train("F", "U"), self.train("R", "U")
        self.assertTrue(all(c["faceID"] is None for c in f["calls"]))
        t = at(r, 46)["depSec"]
        at(f, 46).update(arrSec=t, depSec=t)
        self.rejected("('JR-A46', 'EU'): track occupation conflict")

    def test_missing_lane(self):
        del self.train("S")["lane"]
        self.rejected("lane must be express")

    def test_same_stops_cannot_change_lane(self):
        self.train("R", "U")["lane"] = "express"
        self.rejected("conflicting lanes for identical stops")

    def test_station_walk_cannot_skip_passes(self):
        self.train("S")["calls"].pop(1)
        self.rejected("incomplete or out-of-order section walk")

    def test_first_last_and_midnight(self):
        balance = self.doc["overnight"]
        self.assertEqual(len(balance["awayAtMidnight"]), 1)
        self.assertEqual(balance["awayAtMidnight"], [self.runs[-1]["id"]])
        self.assertTrue(all(t["opening"] == t["closing"] for t in balance["tracks"]))
        self.assertEqual(sum(t["opening"] - t["midnight"] for t in balance["tracks"]), 1)
        self.assertEqual(self.runs[0]["origin"], "A34/L_DEPOT")
        self.assertEqual(self.runs[-1]["origin"], "A49/L_TURN")
        self.runs.pop()
        # Even a recomputed ledger must fail on a missing return.
        self.doc["overnight"] = trial.stock_ledger(self.runs)
        self.rejected("overnight inventory", "cross-midnight depot return missing")

    def test_wrong_overnight_track_even_with_same_total(self):
        a, b = self.doc["overnight"]["tracks"][:2]
        a["midnight"] += 1
        b["midnight"] -= 1
        self.rejected("overnight inventory")

    def test_turnback_needs_time_to_reverse(self):
        first, back = self.runs[:2]
        shift = first["calls"][-1]["depSec"] + 359 - back["calls"][0]["arrSec"]
        for c in back["calls"]:
            c["arrSec"] += shift
            c["depSec"] += shift
        self.doc["overnight"] = trial.stock_ledger(self.runs)
        self.rejected("overlapping depot and turnback")

    def test_midnight_does_not_wrap(self):
        last = self.runs[-1]["calls"][-1]
        last["arrSec"] %= 86400
        last["depSec"] %= 86400
        self.rejected("invalid service-day times", "cross-midnight depot return missing")

    def test_morning_template_cannot_replace_daytime_stops(self):
        self.train("R")["service"] = "Rm"
        self.rejected("morning template outside morning peak", "incorrect Rm stops")


if __name__ == "__main__":
    unittest.main()
