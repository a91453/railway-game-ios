#!/usr/bin/env python3
"""`measure_kansai_prefectures.py --regions` (decision 1266): which 0.01°
cells lie wholly inside a border, the boxes chosen over them, and the
boxes the game holds (`OverseasStartLand.partRegions`): each place a game
begins at in its own part's boxes and in no other's. The measurement
itself reads OpenStreetMap's extract and is not run here. Needs pyosmium,
as the tool imports it; skipped without it.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
try:
    import measure_kansai_prefectures as mp
except ImportError as missing:  # pyosmium
    mp = None
    REASON = str(missing)
import kansai_contracts as kc  # noqa: E402

BOX = {"north": 0.05, "south": 0.0, "west": 0.0, "east": 0.06}


def square(west, south, east, north):
    corners = [(west, south), (east, south), (east, north), (west, north), (west, south)]
    return list(zip(corners, corners[1:]))


@unittest.skipIf(mp is None, "pyosmium is not installed")
class RegionTests(unittest.TestCase):
    def test_a_cell_is_held_only_when_wholly_inside(self):
        # A border from 0.01 to 0.035 north and 0.01 to 0.05 east: the
        # cells from 0.01 to 0.03 north and 0.01 to 0.05 east are whole.
        mask = mp.cell_mask(square(0.01, 0.01, 0.05, 0.035), BOX)
        self.assertEqual(len(mask), 5)
        self.assertEqual(len(mask[0]), 6)
        whole = {(r, c) for r, row in enumerate(mask) for c, held in enumerate(row) if held}
        self.assertEqual(whole, {(r, c) for r in (1, 2) for c in (1, 2, 3, 4)})

    def test_the_boxes_go_to_the_stations_first(self):
        # An L: a long arm along the south and a short one up the west.
        mask = [[True] * 6, [True, False, False, False, False, False], [True, False, False, False, False, False]]
        self.assertEqual(mp.chosen_boxes(mask, 1), [(0, 1, 0, 6)])
        # A station at the top of the short arm takes the first box there.
        self.assertEqual(mp.chosen_boxes(mask, 1, {(2, 0)}), [(0, 3, 0, 1)])
        self.assertEqual(mp.chosen_boxes(mask, 2, {(2, 0)}), [(0, 3, 0, 1), (0, 1, 0, 6)])
        # Nothing is left after the two: no third.
        self.assertEqual(len(mp.chosen_boxes(mask, 3)), 2)
        self.assertEqual(mp.in_degrees((0, 3, 0, 1), BOX), {"north": 0.03, "south": 0.0, "west": 0.0, "east": 0.01})

    def test_the_game_s_boxes_hold_each_start_in_its_own_part(self):
        with open(mp.SWIFT, encoding="utf-8") as f:
            regions = mp.swift_regions(f.read())
        packs = kc.load("kansai_packs.json")
        starts = kc.load("kansai_region.json")["starts"]
        self.assertEqual(sorted(regions), sorted(part["folder"] for part in packs["parts"]))
        self.assertTrue(all(1 <= len(boxes) <= mp.MOST for boxes in regions.values()))

        def holders(latitude, longitude):
            return {folder for folder, boxes in regions.items()
                    if any(b["south"] <= latitude <= b["north"] and b["west"] <= longitude <= b["east"] for b in boxes)}
        for part in packs["parts"]:
            start = starts[part["start"]]
            self.assertEqual(holders(start["latitude"], start["longitude"]), {part["folder"]}, part["folder"])
        osaka = starts[packs["base"]["start"]]
        self.assertEqual(holders(osaka["latitude"], osaka["longitude"]), set(), "Osaka is the base pack's")


if __name__ == "__main__":
    unittest.main()
