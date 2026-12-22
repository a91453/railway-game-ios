#!/usr/bin/env python3
"""`build_kansai_ground.py` (decisions 1262 and 1266): the boxes and grid
it points Japan's first map's ground tools at, its steps and what each
makes, the record of what a step read, and its `plan`, which fetches and
writes nothing. The steps themselves are a Mac's hours of downloads and
are not run here.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import contextlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_kansai_ground as bg  # noqa: E402
import kansai_contracts as kc  # noqa: E402


class PlaceTests(unittest.TestCase):
    def test_the_extract_s_box_is_the_map_s_and_a_margin(self):
        e = kc.load("kansai_region.json")["extent"]
        west, south, east, north = bg.box()
        self.assertAlmostEqual(west, e["west"] - bg.MARGIN)
        self.assertAlmostEqual(south, e["south"] - bg.MARGIN)
        self.assertAlmostEqual(east, e["east"] + bg.MARGIN)
        self.assertAlmostEqual(north, e["north"] + bg.MARGIN)
        self.assertIn(",".join(f"{v:g}" for v in bg.box()), bg.cut_from())

    def test_the_heights_grid_starts_on_the_census_lattice(self):
        corner = bg.grid_corner()
        self.assertEqual(corner["cellDegrees"], 1 / 120)
        # The map's north-west corner, on the 30 arc-second lattice.
        for value in (corner["north"], corner["west"]):
            self.assertAlmostEqual(value * 120, round(value * 120), places=6)
        self.assertEqual((corner["north"], corner["west"]), (35.80, 135.00))

    def test_the_checks_lie_on_the_map(self):
        e = bg.extent()
        for name, (latitude, longitude, height) in bg.CHECKS:
            self.assertTrue(e["south"] < latitude < e["north"] and e["west"] < longitude < e["east"], name)
            self.assertGreater(height, 500, name)

    def test_osaka_is_the_base_then_each_part(self):
        packs = kc.load("kansai_packs.json")
        found = bg.parts()
        self.assertEqual(found[0], ("kansai", "大阪府"))
        self.assertEqual(found[1:], tuple((p["folder"], p["prefecture"]) for p in packs["parts"]))
        self.assertEqual(len(found), 6)


class StepTests(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.work)

    def test_each_step_has_a_maker_and_a_list_of_what_it_makes(self):
        self.assertEqual(set(bg.MAKES), set(bg.STEPS))
        for step in bg.STEPS:
            self.assertTrue(callable(getattr(bg, "step_" + step)), step)
        self.assertEqual(bg.STEPS[0], "extract")
        self.assertEqual(bg.STEPS[-1], "check")
        # The parts are cut after the ground they cut is made.
        self.assertLess(bg.STEPS.index("grids"), bg.STEPS.index("split"))
        self.assertLess(bg.STEPS.index("dem"), bg.STEPS.index("grids"))

    def test_what_a_step_makes_is_in_the_work_or_the_pack(self):
        pack = os.path.join(self.work, "MapPacks", "kansai")
        self.assertEqual(bg.MAKES["extract"](self.work, pack),
                         [os.path.join(self.work, "kansai-map.pbf"), os.path.join(self.work, "admin4.pbf")])
        self.assertEqual(bg.MAKES["people"](self.work, pack), [os.path.join(pack, "population.json")])
        split = bg.MAKES["split"](self.work, pack)
        self.assertEqual([os.path.basename(os.path.dirname(path)) for path in split], [folder for folder, _ in bg.parts()[1:]])
        self.assertTrue(all(path.startswith(os.path.join(self.work, "MapPacks")) for path in split))
        self.assertEqual(bg.MAKES["check"](self.work, pack), [])

    def test_all_goes_on_from_the_first_step_not_made(self):
        pack = os.path.join(self.work, "pack")
        ran = []
        steps = {name: (lambda name: lambda work, p: ran.append(name))(name) for name in bg.STEPS}
        made = {name: (lambda work, p: []) for name in bg.STEPS}
        made["extract"] = lambda work, p: [os.path.join(work, "here")]
        open(os.path.join(self.work, "here"), "w").close()
        os.makedirs(os.path.join(self.work, "gsi"))
        with mock.patch.dict(bg.MAKES, made), contextlib.redirect_stdout(io.StringIO()), \
                mock.patch.dict(bg.__dict__, {"step_" + name: step for name, step in steps.items()}):
            bg.main(["all", self.work, pack])
        self.assertEqual(ran, list(bg.STEPS[1:]))
        self.assertTrue(os.path.exists(os.path.join(self.work, "gsi", ".done")), "the tiles are marked fetched")

    def test_a_refresh_makes_its_steps_again_though_their_files_are_there(self):
        ran = []
        steps = {"step_" + name: (lambda name: lambda work, p: ran.append(name))(name) for name in bg.STEPS}
        made = {name: (lambda work, p: [work]) for name in bg.STEPS}
        with mock.patch.dict(bg.MAKES, made), contextlib.redirect_stdout(io.StringIO()), mock.patch.dict(bg.__dict__, steps):
            bg.main(["all", self.work, os.path.join(self.work, "pack")])
            self.assertEqual(ran, [], "all finds every file made")
            bg.main(["refresh", self.work, os.path.join(self.work, "pack")])
        self.assertEqual(ran, ["extract", "basemap", "buildings", "land", "split", "check"])
        self.assertLessEqual(set(bg.REFRESH), set(bg.STEPS))
        self.assertEqual(sorted(bg.REFRESH, key=bg.STEPS.index), list(bg.REFRESH))

    def test_a_refresh_names_its_work_folder(self):
        with self.assertRaises(SystemExit):
            bg.main(["refresh"])

    def test_where_the_extracts_came_from_is_recorded(self):
        self.assertIn("osmtoday.com", bg.cut_from())
        ran = []
        with mock.patch.object(bg, "OSM_FROM", None), \
                mock.patch.dict(bg.__dict__, {"step_check": lambda work, pack: ran.append((work, bg.cut_from()))}):
            bg.main(["check", self.work, "--osm-from", "https://example.org/kansai-latest.osm.pbf"])
        self.assertEqual(ran[0][0], self.work)
        self.assertTrue(ran[0][1].startswith("https://example.org/kansai-latest.osm.pbf (osmium merge)"))
        self.assertNotIn("osmtoday.com", ran[0][1])

    def test_parts_cut_already_are_cut_again_a_file_at_a_time(self):
        """`split_prefectures.main` stops on a `pack.json` that lists parts
        unless it is told which file to cut: the first cut names none, a
        refresh names each."""
        pack = os.path.join(self.work, "MapPacks", "kansai")
        os.makedirs(pack)
        for files, expected in (({"basemap.pmtiles": {}}, [None]),
                                ({"basemap.pmtiles": {}, "kansai-nara/basemap.pmtiles": {}},
                                 ["basemap.pmtiles", "buildings.pmtiles"])):
            with open(os.path.join(pack, "pack.json"), "w", encoding="utf-8") as f:
                json.dump({"files": files}, f)
            split = mock.Mock(FILES=("basemap.pmtiles", "buildings.pmtiles"))
            split.main.side_effect = lambda extract, packs, only=None: {only or "both": {"bytes": 1}}
            recorded = {}
            with mock.patch.object(bg, "retarget", return_value=(None, None, split)), \
                    mock.patch.object(bg, "record", side_effect=recorded.__setitem__):
                bg.step_split(self.work, pack)
            self.assertEqual([call.args for call in split.main.call_args_list],
                             [(os.path.join(self.work, "admin4.pbf"), os.path.dirname(pack), name) for name in expected])
            self.assertEqual(set(recorded["the parts"]), {name or "both" for name in expected})

    def test_a_step_named_alone_is_made_again(self):
        ran = []
        with mock.patch.dict(bg.__dict__, {"step_check": lambda work, pack: ran.append((work, pack))}):
            bg.main(["check", self.work, os.path.join(self.work, "pack")])
        self.assertEqual(ran, [(self.work, os.path.join(self.work, "pack"))])

    def test_an_unknown_step_is_refused(self):
        for argv in ([], ["everything"], ["plan", "a", "b", "c"]):
            with self.assertRaises(SystemExit):
                bg.main(argv)

    def test_a_step_s_inputs_are_recorded(self):
        record = os.path.join(self.work, "sources.json")
        with mock.patch.object(bg, "RECORD", record):
            bg.record("kansai.pbf", {"sha256": "0" * 64})
            bg.record("chubu.pbf", {"sha256": "1" * 64})
        with open(record, encoding="utf-8") as f:
            sources = json.load(f)
        self.assertEqual(sources["decision"], bg.DECISION)
        self.assertEqual(sources["task"], "KANSAI-DAY3-BUILD-LOADABLE-PACK")
        self.assertEqual(sorted(sources["inputs"]), ["chubu.pbf", "kansai.pbf"])

    def test_the_hash_of_a_file(self):
        path = os.path.join(self.work, "abc")
        with open(path, "wb") as f:
            f.write(b"abc")
        self.assertEqual(bg.sha256(path), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

    def test_step_people_retargets_census_record_and_restores_it(self):
        import japan_census_grid
        original = japan_census_grid.RECORD
        seen = []

        def fake_main(argv):
            seen.append((argv[0], japan_census_grid.RECORD))
            if argv[0] == "build":
                with open(japan_census_grid.RECORD, "w", encoding="utf-8") as f:
                    json.dump({"residents": 123}, f)

        record = os.path.join(self.work, "sources.json")
        with mock.patch.object(bg, "RECORD", record), mock.patch.object(japan_census_grid, "main", side_effect=fake_main):
            bg.step_people(self.work, os.path.join(self.work, "pack"))
        self.assertEqual(japan_census_grid.RECORD, original)
        expected_record = os.path.join(self.work, "estat", "japan_sources.json")
        self.assertEqual(seen, [("fetch", expected_record), ("build", expected_record)])
        with open(record, encoding="utf-8") as f:
            sources = json.load(f)
        self.assertEqual(sources["inputs"]["e-Stat census"], {"residents": 123})

    def test_retarget_points_ground_tools_at_kansai(self):
        try:
            ground, rail, split = bg.retarget()
        except (ImportError, ModuleNotFoundError) as error:
            self.skipTest(str(error))
        self.assertEqual(ground.TITLE, "Kansai")
        self.assertEqual(ground.CHECKS, bg.CHECKS)
        self.assertEqual(ground.BOX, bg.box())
        self.assertEqual(ground.GRID_CORNER, bg.grid_corner())
        self.assertEqual(ground.RECORD, bg.RECORD)
        self.assertNotEqual(ground.DOWNLOADED, "2026-12-03")
        self.assertEqual(rail.EXTENT, bg.extent())
        self.assertEqual(split.PARTS, bg.parts())


class PlanTests(unittest.TestCase):
    def test_the_plan_touches_nothing(self):
        """`plan` names the map, the parts and every step, and leaves the
        work folder unmade. It needs the Kyushu tools' own modules
        (numpy, Pillow): skipped on a machine without them."""
        work = os.path.join(tempfile.mkdtemp(), "work")
        self.addCleanup(shutil.rmtree, os.path.dirname(work))
        done = subprocess.run([sys.executable, "-I", os.path.join(HERE, "build_kansai_ground.py"), "plan", work],
                              capture_output=True, text=True, cwd=HERE)
        if done.returncode and ("ModuleNotFoundError" in done.stderr or "ImportError" in done.stderr):
            self.skipTest(done.stderr.strip().splitlines()[-1])
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("The map: N35.8 S34.15 W135.0 E136.46", done.stdout)
        self.assertIn("kansai-wakayama (和歌山県)", done.stdout)
        self.assertIn("shapely ", done.stdout)
        for step in bg.STEPS:
            self.assertIn(f"  {step}: ", done.stdout)
        self.assertFalse(os.path.exists(work))


if __name__ == "__main__":
    unittest.main()
