"""Made-up stations in metres for extract_throats.py: run with
python3 -B -m unittest discover -s tools/station-throats"""
import contextlib
import io
import json
import math
import os
import random
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import extract_throats as X

O = (135.0, 34.0)


def ll(x, y):
    return (O[0] + x / (X.K * math.cos(math.radians(O[1]))), O[1] + y / X.K)


class Yard:
    """A made-up station in metres: x along the line, y to its left."""

    def __init__(self, bend=None):
        self.ids, self.names, self.ways, self.tags = 0, {}, [], {}
        self.bend = bend

    def put(self, p):
        x, y = p
        if self.bend:
            r = self.bend
            a = x / r
            x, y = (r - y) * math.sin(a), r - (r - y) * math.cos(a)
        return ll(x, y)

    def node(self, p):
        return self.names.setdefault((round(p[0], 2), round(p[1], 2)), str(len(self.names) + 1))

    def way(self, *pts, service=None, railway="rail", dense=None, **tags):
        if dense:
            out = [pts[0]]
            for a, b in zip(pts, pts[1:]):
                n = max(1, int(math.dist(a, b) // dense))
                out += [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(1, n + 1)]
            pts = out
        self.ids += 1
        t = {"railway": railway, **tags, **({"service": service} if service else {})}
        self.ways.append({"id": str(self.ids), "tags": t, "nodes": [self.node(p) for p in pts], "coordinates": [self.put(p) for p in pts]})
        return str(self.ids)

    def tag(self, p, railway):
        self.tags[self.node(p)] = {"railway": railway}

    def data(self):
        return {"ways": self.ways, "nodeTags": self.tags}

    def site(self, long=1200, **k):
        axis = [self.put((x, 0)) for x in range(0, long, 20)]
        return {"id": "test", "lon": axis[0][0], "lat": axis[0][1], "axis": axis, "expect_tracks": 2, **k}


def double(y, tail=60, xs=(100, 160), long=1100):
    """Two main tracks 4 m apart, dead ends `tail` m past the middle."""
    y.way((-tail, 0), (xs[0], 0), (xs[1], 0), (long, 0), dense=20)
    y.way((-tail, -4), (xs[0], -4), (xs[1], -4), (long, -4), dense=20)
    for v in (0, -4):
        y.tag((-tail, v), "buffer_stop")


def scissors(y, shared=True, a=100, b=160):
    m = ((a + b) / 2, -2)
    if shared:
        y.way((a, 0), m, (b, -4), service="crossover")
        y.way((a, -4), m, (b, 0), service="crossover")
        y.tag(m, "railway_crossing")
    else:
        y.way((a, 0), (b, -4), service="crossover")
        y.way((a, -4), (b, 0), service="crossover")
    for p in ((a, 0), (b, 0), (a, -4), (b, -4)):
        y.tag(p, "switch")


class Tests(unittest.TestCase):
    def forms(self, r):
        return [(c["form"], round(c["from"]), round(c["to"])) for c in r["crossovers"]]

    def test_scissors(self):
        for shared in (True, False):
            y = Yard(); double(y); scissors(y, shared)
            r = X.extract(y.site(), y.data())
            self.assertEqual(self.forms(r), [("scissors", 100, 160)])
            self.assertEqual(r["approach_tracks"], 2)
            self.assertEqual(r["flags"], [])
            self.assertEqual([(t["from_centre"], t["buffer"]) for t in r["tails"]], [(60.0, True), (60.0, True)])

    def test_diagonals_split_at_the_diamond(self):
        y = Yard(); double(y); m = (130, -2)
        for p in ((100, 0), (160, -4), (100, -4), (160, 0)):
            y.way(p, m, service="crossover")
        r = X.extract(y.site(), y.data())
        self.assertEqual(self.forms(r), [("scissors", 100, 160)])
        self.assertEqual(sum(t["kind"] == "diamond" for t in r["switches"]), 1)

    def test_two_single_crossovers_are_not_a_scissors(self):
        y = Yard(); double(y); y.way((100, 0), (160, -4), service="crossover"); y.way((220, -4), (280, 0), service="crossover")
        self.assertEqual(self.forms(X.extract(y.site(), y.data())), [("single", 100, 160), ("single", 220, 280)])

    def test_single_track_is_not_made_double(self):
        y = Yard(); y.way((-60, 0), (1100, 0), dense=20)
        r = X.extract(y.site(), y.data())
        self.assertEqual(r["approach_tracks"], 1)
        self.assertIn("approach_1_expected_2", r["flags"])
        self.assertTrue(r["needs_manual_verify"])

    def test_missing_leg_is_reported(self):
        y = Yard(); y.way((-60, 0), (100, 0), (160, 0), (1100, 0), dense=20); y.way((160, -4), (1100, -4), dense=20); y.way((160, -4), (100, 0), service="crossover")
        r = X.extract(y.site(), y.data())
        self.assertIn("main_track_cut_at_junction", r["flags"])

    def test_no_track(self):
        r = X.extract(Yard().site(), {"ways": [], "nodeTags": {}})
        self.assertEqual((r["status"], r["needs_manual_verify"]), ("not_in_osm", True))

    def test_another_line_beside_is_left_out(self):
        y = Yard(); double(y); scissors(y)
        y.way((-900, 20), (1100, 20), dense=20); y.way((-900, 24), (1100, 24), dense=20)
        r = X.extract(y.site(), y.data())
        self.assertEqual({m["tracks"] for m in r["main_runs"]}, {0, 2})

    def test_a_curve(self):
        y = Yard(bend=300); double(y); scissors(y)
        r = X.extract(y.site(), y.data())
        self.assertEqual(r["approach_tracks"], 2)
        (c,) = r["crossovers"]
        self.assertEqual(c["form"], "scissors")
        self.assertAlmostEqual(c["from"], 100, delta=3); self.assertAlmostEqual(c["to"], 160, delta=3)

    def test_radius_cuts_a_crossover(self):
        y = Yard(); double(y); y.way((600, 0), (820, -4), service="crossover")
        self.assertIn("crossover_cut_by_radius", X.extract(y.site(), y.data())["flags"])

    def test_looks_further_for_a_crossover(self):
        y = Yard(); double(y, long=1700, xs=(940, 1000)); y.way((940, 0), (1000, -4), service="crossover")
        r = X.measure(y.site(long=1700), y.data())
        self.assertEqual((r["radius_used_m"], self.forms(r), r["turnback"]), (1200, [("single", 940, 1000)], "one_way"))
        y = Yard(); double(y, long=1900)
        r = X.measure(y.site(long=1900), y.data())
        self.assertEqual((r["looked_m"], r["flags"], r["turnback"]), (1600, ["double_approach_no_crossover"], "none"))

    def test_turning_back_both_ways(self):
        y = Yard(); double(y); y.way((100, 0), (160, -4), service="crossover"); y.way((220, -4), (280, 0), service="crossover")
        self.assertEqual(X.measure(y.site(), y.data())["turnback"], "both_ways")

    def test_a_crossover_without_its_tag_is_only_suspected(self):
        y = Yard(); double(y); y.way((100, 0), (160, -4))
        r = X.measure(y.site(), y.data())
        self.assertEqual(len(r["suspects"]), 1)
        self.assertEqual(r["crossovers"], [])
        self.assertTrue(r["needs_manual_verify"])

    def test_a_crossover_to_a_siding_does_not_turn_the_line_back(self):
        y = Yard(); double(y); y.way((40, 6), (300, 6), dense=20, service="siding"); y.way((100, 0), (160, 6), service="crossover")
        r = X.extract(y.site(), y.data())
        self.assertEqual(r["crossovers"][0]["between"], "other")
        self.assertIn("double_approach_no_crossover", r["flags"])

    def test_the_line_decides_at_a_junction(self):
        y = Yard(); y.way((-60, 0), (200, 0), (1100, 0), dense=20)
        y.way((200, 0), (400, 30), (1100, 330), dense=20); y.way((200, -4), (400, 26), (1100, 326), dense=20)
        line = [y.put(p) for p in ((0, 0), (200, 0), (400, 30), (750, 180), (1100, 330))]
        r = X.extract(y.site(axis=line), y.data())
        self.assertAlmostEqual(X.flat(line[0], line[-1])[1], 330, delta=1)
        self.assertEqual([m["tracks"] for m in r["main_runs"] if m["to"] == 800], [2])

    def test_a_track_drawn_crooked_still_goes_on(self):
        y = Yard(); y.way((-60, 0), (100, 0), (101, 6), (107, 6), (108, 0), (1100, 0)); y.way((-60, -4), (1100, -4), dense=20)
        r = X.extract(y.site(), y.data())
        self.assertEqual((r["approach_tracks"], r["flags"]), (2, ["double_approach_no_crossover"]))

    def test_a_crossover_past_the_next_stop(self):
        y = Yard(); double(y, xs=(500, 560)); scissors(y, a=500, b=560)
        r = X.extract(y.site(next_m=480), y.data())
        self.assertEqual(r["turnback"], "none")
        self.assertIn("crossover_beyond_next_stop", r["flags"])

    def test_envelope(self):
        y = Yard(bend=300); double(y); scissors(y)
        tracks = X.measure(y.site(), y.data())["envelope"]
        on, off = [y.put((x, 0)) for x in range(0, 300, 7)], [y.put((x, 20)) for x in range(0, 300, 7)]
        self.assertLess(X.off_envelope(on, tracks), 0.3)
        self.assertGreater(X.off_envelope(off, tracks), 15)
        self.assertEqual(X.off_envelope(on, []), math.inf)

    def test_passing_place_between_stations(self):
        y = Yard(); y.way((0, 0), (1500, 0), (1900, 0), (3000, 0), dense=20)
        y.way((1500, 0), (1530, 4), (1870, 4), (1900, 0), dense=20)
        for p in ((1500, 0), (1900, 0)):
            y.tag(p, "switch")
        site = {"id": "test:a-b", "from": "a", "to": "b", "axis": [y.put((x, 0)) for x in range(0, 3001, 50)]}
        r = X.measure(site, y.data())
        (one,) = r["passing_places"]
        self.assertEqual((round(one["from"]), round(one["to"]), one["tracks"], r["flags"]), (1500, 1900, 2, []))
        self.assertLess(math.dist(X.flat(y.put((1500, 0)), one["ends"][0]), (0, 0)), 0.5)
        y = Yard(); y.way((0, 0), (3000, 0), dense=20)
        self.assertEqual(X.measure(site, y.data())["flags"], ["no_passing_place"])

    def test_command_writes_the_same_bytes_twice(self):
        y = Yard(); double(y); scissors(y)
        with tempfile.TemporaryDirectory() as d:
            for name, what in (("s.json", {"region": "test", "sites": [y.site()]}), ("w.json", y.data())):
                with open(os.path.join(d, name), "w") as f:
                    json.dump(what, f)
            made = []
            for out in ("1.json", "2.json"):
                with contextlib.redirect_stdout(io.StringIO()):
                    X.main(["--sites", os.path.join(d, "s.json"), "--ways", os.path.join(d, "w.json"), "--osm-date", "2026-12-01", "--out", os.path.join(d, out)])
                with open(os.path.join(d, out), "rb") as f:
                    made.append(f.read())
            self.assertEqual(made[0], made[1])
            self.assertIn("ODbL", json.loads(made[0])["attribution"])

    def test_saved_ways_give_the_same_answers(self):
        y = Yard(); double(y); scissors(y); y.way((-900, 700), (1100, 700), dense=20)
        for w in y.ways:
            w["tags"]["name"] = "not needed"
            w["coordinates"] = [(round(x, 7), round(y, 7)) for x, y in w["coordinates"]]  # as fine as OSM has them
        with tempfile.TemporaryDirectory() as d:
            at = lambda name: os.path.join(d, name)
            for name, what in (("s.json", {"region": "test", "sites": [y.site()]}), ("w.json", y.data())):
                with open(at(name), "w", encoding="utf-8") as f:
                    json.dump(what, f)
            with contextlib.redirect_stdout(io.StringIO()):
                X.main(["--sites", at("s.json"), "--ways", at("w.json"), "--osm-date", "2026-12-01", "--out", at("1.json"), "--save-ways", at("kept.json")])
                X.main(["--sites", at("s.json"), "--ways", at("kept.json"), "--out", at("2.json")])
            made = []
            for name in ("1.json", "2.json", "kept.json"):
                with open(at(name), encoding="utf-8") as f:
                    made.append(json.load(f))
        self.assertEqual(made[0], made[1])  # the source too: it is still the first file's
        self.assertEqual(len(made[2]["ways"]), len(y.ways) - 1)
        self.assertNotIn("not needed", json.dumps(made[2]))

    def test_says_what_to_do_without_pyosmium(self):
        with tempfile.TemporaryDirectory() as d, mock.patch.dict(sys.modules, {"osmium": None}):
            site = os.path.join(d, "s.json")
            with open(site, "w", encoding="utf-8") as f:
                json.dump({"region": "test", "sites": []}, f)
            said = io.StringIO()
            with contextlib.redirect_stderr(said), self.assertRaises(SystemExit) as stop:
                X.main(["--sites", site, "--pbf", os.path.join(d, "x.osm.pbf"), "--osm-date", "2026-12-01", "--out", os.path.join(d, "o.json")])
            self.assertEqual(stop.exception.code, 2)
            self.assertIn("pip install osmium", said.getvalue())
            self.assertFalse(os.path.exists(os.path.join(d, "o.json")))

    def test_order_and_direction_do_not_matter(self):
        y = Yard(); double(y); scissors(y); y.way((40, 0), (60, 4), (-40, 8), service="siding")
        whole = X.extract(y.site(), y.data())
        rng = random.Random(1)
        for _ in range(20):
            ways = [dict(w) for w in y.ways]
            rng.shuffle(ways)
            for w in ways:
                if rng.random() < 0.5:
                    w["nodes"], w["coordinates"] = w["nodes"][::-1], w["coordinates"][::-1]
            again = X.extract(y.site(), {"ways": ways, "nodeTags": y.tags})
            self.assertEqual(again, whole)


if __name__ == "__main__":
    unittest.main()
