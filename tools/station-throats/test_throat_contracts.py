"""Tests of throat_contracts.py on made-up data."""
import copy
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import extract_throats as X
import throat_contracts as C
from test_extract_throats import Yard, double, scissors


def region(two=True):
    y = Yard()
    double(y)
    if two:
        scissors(y)
    site = y.site()
    return {"sites": [site]}, {"schema": 1, "region": "test", "attribution": "© OpenStreetMap contributors, ODbL 1.0", "stations": [X.extract(site, y.data())],
                               "source": {"file": "x.osm.pbf", "bytes": 1, "sha256": "0" * 64, "osm_date": "2026-12-01"}}, y


class Tests(unittest.TestCase):
    def test_clean(self):
        sites, data, _ = region()
        self.assertEqual(C.data_problems("test", sites, data, {}), [])

    def test_a_flag_waits_for_a_person(self):
        sites, data, _ = region(two=False)
        self.assertEqual(C.data_problems("test", sites, data, {}), ["test: to be looked at (double_approach_no_crossover)"])
        why = {"flags": ["double_approach_no_crossover"], "why": "seen", "source": "a photograph", "by": "owner"}
        self.assertEqual(C.data_problems("test", sites, data, {"test": why}), [])
        self.assertEqual(len(C.data_problems("test", sites, data, {"test": {**why, "flags": ["gap_in_main_track"]}})), 1)

    def test_an_old_approval_and_a_hidden_flag(self):
        sites, data, _ = region()
        self.assertEqual(len(C.data_problems("test", sites, data, {"test": {"why": "old"}})), 1)
        bad = copy.deepcopy(data)
        bad["stations"][0]["flags"] = ["gap_in_main_track"]
        self.assertIn("test: needs_manual_verify does not follow from its flags", C.data_problems("test", sites, bad, {}))

    def test_missing_extra_and_a_path(self):
        sites, data, _ = region()
        self.assertEqual(C.data_problems("test", {"sites": []}, data, {}), ["test: extracted and not asked for"])
        self.assertEqual(C.data_problems("test", sites, {**data, "stations": []}, {}), ["test: asked for and not extracted"])
        data["source"]["file"] = "/tmp/x.osm.pbf"
        self.assertEqual(len(C.data_problems("test", sites, data, {})), 1)

    def test_fifteen_metres(self):
        _, data, y = region()
        real = data["stations"][0]
        self.assertFalse(C.off_real_tracks(real, [y.put((x, 14)) for x in range(0, 700, 10)])[0])
        self.assertTrue(C.off_real_tracks(real, [y.put((x, 16)) for x in range(0, 700, 10)])[0])

    def test_whole_map(self):
        ends = {("a", "1"), ("a", "2")}
        self.assertEqual(C.whole_map_problems(ends, {("a", "1")}, {("a", "2"): "why"}), [])
        self.assertEqual(len(C.whole_map_problems(ends, {("a", "1")}, {})), 1)
        self.assertEqual(len(C.whole_map_problems(ends, {("a", "1"), ("b", "1")}, {("a", "1"): "", ("a", "2"): "", ("c", "1"): ""})), 3)

    def test_reads_the_table(self):
        self.assertEqual(C.ENTRY.findall('RealLineTerminalThroat(line: "tra:A", stop: "B", form: .single, tracks: ['), [("tra:A", "B")])


if __name__ == "__main__":
    unittest.main()
