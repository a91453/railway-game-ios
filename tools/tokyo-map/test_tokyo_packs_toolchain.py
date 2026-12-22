#!/usr/bin/env python3
"""The Tokyo map's packs and the tools that make them (decision 1839):
`tokyo_region.json`, `tokyo_packs.json`, `validate_tokyo_packs.py`,
`build_tokyo_ground.py` and `build_tokyo_road_levels.py`, on made-up packs,
tiles and borders. Nothing is fetched (a test that tried would fail).

The tests whose names begin with `test_red_` hold the ways a pack goes
wrong: each must be reported. The two that cut and build a whole map need
the builders' own modules and are skipped without them.

    python3 -B -m unittest discover -s tools/tokyo-map
"""
import contextlib
import gzip
import io
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import unittest
import urllib.error
import zlib
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_tokyo_ground as bg  # noqa: E402
import build_tokyo_road_levels as br  # noqa: E402
import validate_tokyo_packs as tp  # noqa: E402
import gsi_tiles  # noqa: E402
import pack_checks  # noqa: E402
from street_levels import StrlReader  # noqa: E402

FOLDERS = ["tokyo", "tokyo-kanagawa", "tokyo-saitama", "tokyo-chiba"]
PART_FILES = ["basemap.pmtiles", "buildings.pmtiles", "road_levels.dat"]
LIMIT = 110_000_000
SPEC = tp.load("tokyo_wave12_spec.json")
CELLS = pack_checks.PrefectureCells.open(tp.CELLS)


def missing_modules(*names):
    missing = []
    for name in names:
        try:
            __import__(name)
        except ImportError:
            missing.append(name)
    return missing


def no_network(*args, **kwargs):
    raise AssertionError(f"these tests ask nothing of the network: {args[:1]}")


def setUpModule():
    patch = mock.patch("urllib.request.urlopen", no_network), mock.patch("urllib.request.urlretrieve", no_network)
    for one in patch:
        one.start()
        unittest.addModuleCleanup(one.stop)


def quietly(call, *args, **kwargs):
    """(what `call` returns, what it printed)."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        value = call(*args, **kwargs)
    return value, out.getvalue()


class TempPacks(unittest.TestCase):
    def setUp(self):
        self.root = os.path.join(self.enterContext(tempfile.TemporaryDirectory()), "MapPacks")
        self.pack = os.path.join(self.root, "tokyo")

    def write(self, folder, name, size=64):
        """A file of `size` bytes, sparse: 110 MB takes no room."""
        os.makedirs(os.path.join(self.root, folder), exist_ok=True)
        with open(os.path.join(self.root, folder, name), "wb") as f:
            f.truncate(size)

    def whole(self):
        for folder, names in pack_checks.files_of(tp.packs()).items():
            for name in names:
                self.write(folder, name)

    def size_of(self, folder):
        path = os.path.join(self.root, folder)
        return sum(os.path.getsize(os.path.join(path, name)) for name in os.listdir(path))

    def found(self, problems, *words):
        self.assertTrue(any(all(word in problem for word in words) for problem in problems), f"no {words} in {problems}")

    def validator(self, *argv):
        """`validate_tokyo_packs.py` as a command."""
        return subprocess.run([sys.executable, "-I", os.path.join(HERE, "validate_tokyo_packs.py"), *argv],
                              capture_output=True, text=True, encoding="utf-8", env={**os.environ, "PYTHONIOENCODING": "utf-8"})


# MARK: - The two files

class ConfigTests(TempPacks):
    def changed(self, region=None, packs=None):
        area, of_packs = tp.region(), tp.packs()
        if region:
            region(area)
        if packs:
            packs(of_packs)
        return tp.check_config(area, of_packs, SPEC, CELLS)

    def test_the_files_agree(self):
        self.assertEqual(tp.check_config(), [])

    def test_the_box_is_locked(self):
        # Decision 969: a map grows cheaply only to the south and the east,
        # so its north and its west are for good.
        area = tp.region()
        self.assertEqual(area["regionID"], "jp-tokyo")
        self.assertEqual(area["extent"], {"north": 36.10, "south": 35.05, "west": 138.95, "east": 140.45})
        for value in (area["extent"]["north"], area["extent"]["west"]):
            self.assertAlmostEqual(value * 120, round(value * 120), places=6, msg="the 30 arc-second lattice")
        self.assertEqual(area.keys() - {"checkPoints"}, kansai("kansai_region.json").keys())

    def test_the_four_packs(self):
        packs = tp.packs()
        held = [packs["base"]] + packs["parts"]
        self.assertEqual([(p["folder"], p["assetPackID"], p["prefectures"]) for p in held], [
            ("tokyo", "mappack-tokyo", ["東京都"]),
            ("tokyo-kanagawa", "mappack-tokyo-kanagawa", ["神奈川県", "静岡県", "山梨県"]),
            ("tokyo-saitama", "mappack-tokyo-saitama", ["埼玉県", "群馬県"]),
            ("tokyo-chiba", "mappack-tokyo-chiba", ["千葉県", "茨城県"])])
        self.assertEqual(packs["partFiles"], PART_FILES)
        self.assertEqual(packs["maxPackBytes"], LIMIT)
        self.assertEqual(pack_checks.MAX_PACK_BYTES, LIMIT)
        # The ground's shared files are Kansai's.
        own = set(tp.GROUND) | {"road_levels.dat", "place_names.json", "cab_stations.bin", "cab_stations_index.json"}
        self.assertLessEqual(own - set(PART_FILES), set(packs["sharedFiles"]))
        self.assertLessEqual(own - set(PART_FILES), set(kansai("kansai_packs.json")["sharedFiles"]))

    def test_the_limits_beside_the_game_s_budget(self):
        with open(os.path.join(tp.REPO, "Sources", "GamePresentation", "OfflineMapCacheBudgetSpec.swift"), encoding="utf-8") as f:
            swift = f.read()
        budget = {name: int(value.replace("_", "")) for name, value in re.findall(r"static let (\w+): Int64 = ([\d_]+)", swift)}
        self.assertEqual(budget["maxCompressedPackBytes"], tp.REGION_DOWNLOAD_BYTES)
        self.assertLess(len(FOLDERS) * LIMIT, budget["maxUncompressedPackBytes"])

    def test_every_cell_of_the_map_is_one_pack_s(self):
        owner = pack_checks.pack_of_prefecture(tp.packs())
        self.assertEqual(sorted(owner), sorted(CELLS.names))
        counts = dict.fromkeys(FOLDERS, 0)
        for row in CELLS.rows:
            for index in row:
                self.assertNotEqual(index, pack_checks.SEA)
                counts[owner[CELLS.names[index]]] += 1
        self.assertEqual(sum(counts.values()), 105 * 150)
        self.assertTrue(all(count > 1000 for count in counts.values()), counts)

    def test_red_a_prefecture_no_pack_holds(self):
        self.found(self.changed(packs=lambda p: p["parts"][2]["prefectures"].remove("茨城県")), "茨城県", "no pack holds")
        self.found(self.changed(packs=lambda p: p["parts"][0]["prefectures"].remove("静岡県")), "熱海", "no pack")
        self.found(self.changed(packs=lambda p: p["parts"][0]["prefectures"].remove("山梨県")), "山梨県", "no pack holds")

    def test_red_a_prefecture_two_packs_hold(self):
        self.found(self.changed(packs=lambda p: p["parts"][1]["prefectures"].append("茨城県")), "listed twice")
        self.found(self.changed(packs=lambda p: p["parts"][1]["prefectures"].append("長野県")), "長野県", "does not reach it")

    def test_red_the_file_lists(self):
        self.found(self.changed(packs=lambda p: p["partFiles"].remove("road_levels.dat")), "a part holds")
        self.found(self.changed(packs=lambda p: p["partFiles"].append("basemap.pmtiles")), "basemap.pmtiles", "listed twice")
        self.found(self.changed(packs=lambda p: p["sharedFiles"].append("buildings.pmtiles")), "buildings.pmtiles", "listed twice")
        self.found(self.changed(packs=lambda p: p["sharedFiles"].remove("pack.json")), "pack.json")
        self.found(self.changed(packs=lambda p: p["sharedFiles"].remove("toei.json")), "does not hold toei.json")

    def test_red_a_limit_over_110_mb(self):
        for limit in (LIMIT + 1, 115_343_360, 0, -1, 110e6, "110000000", None, True):
            self.found(self.changed(packs=lambda p: p.update(maxPackBytes=limit)), "maxPackBytes")
        self.assertEqual(self.changed(packs=lambda p: p.update(maxPackBytes=50_000_000)), [])

    def test_red_a_box_or_a_portal_out_of_shape(self):
        self.found(self.changed(region=lambda r: r["extent"].update(north=36.0)), "not the map's box")
        self.found(self.changed(region=lambda r: r["extent"].update(west=139.0)), "portal-tokaido-east", "inside the box")
        self.found(self.changed(region=lambda r: r["portals"].clear()), "the region's portals are the game's")
        self.found(self.changed(region=lambda r: r["starts"][0].update(latitude=36.5)), "Tokyo: it begins outside")
        self.found(self.changed(packs=lambda p: p["parts"][2]["box"].update(west=139.9)), "千葉県", "outside tokyo-chiba's box")


def kansai(name):
    with open(os.path.join(HERE, "..", "kansai-map", name), encoding="utf-8") as f:
        return json.load(f)


# MARK: - The places

class PlaceTests(TempPacks):
    def test_the_named_places_are_on_the_map_and_in_their_packs(self):
        points = {point["name"]: point["pack"] for point in tp.region()["checkPoints"]}
        for name, pack in {"大宮": "tokyo-saitama", "高尾": "tokyo", "大船": "tokyo-kanagawa", "羽田空港第1・第2ターミナル": "tokyo",
                           "成田": "tokyo-chiba", "成田空港": "tokyo-chiba", "熱海（靜岡縣）": "tokyo-kanagawa",
                           "小田原": "tokyo-kanagawa", "東京": "tokyo", "新宿": "tokyo", "品川": "tokyo"}.items():
            self.assertEqual(points.get(name), pack, name)
        self.assertEqual(pack_checks.check_points(tp.region()["checkPoints"], CELLS, tp.packs(), tp.region()), [])

    def test_every_place_of_the_planned_lines_is_on_the_map(self):
        places = list(tp.spec_places(SPEC))
        # 36 stations, 11 interchanges and the big stations' three places each.
        self.assertGreaterEqual(len(places), 36 + 11 + 3)
        extent = tp.region()["extent"]
        for name, latitude, longitude in places:
            self.assertTrue(extent["south"] < latitude < extent["north"] and extent["west"] < longitude < extent["east"], name)
        self.assertEqual(tp.check_spec(SPEC, tp.region(), CELLS, tp.packs()), [])

    def test_red_a_box_that_leaves_places_out(self):
        for side, value, name in (("north", 35.85, "大宮"), ("west", 139.30, "高尾"), ("south", 35.40, "大船"),
                                  ("east", 139.78, "羽田"), ("east", 140.30, "成田"), ("south", 35.11, "熱海")):
            area = tp.region()
            area["extent"][side] = value
            self.found(pack_checks.check_points(area["checkPoints"], CELLS, tp.packs(), area), name, "outside the map's box")
        area["extent"].update(tp.region()["extent"], north=35.70)
        self.found(tp.check_spec(SPEC, area, CELLS, tp.packs()), "tokyo_wave12_spec.json", "outside the map's box")

    def test_red_a_place_in_another_pack(self):
        area = tp.region()
        area["checkPoints"][0]["pack"] = "tokyo-chiba"
        self.found(pack_checks.check_points(area["checkPoints"], CELLS, tp.packs(), area), "東京", "not tokyo-chiba's")

    def test_a_place_at_sea_is_the_nearest_prefecture_s(self):
        cells = pack_checks.PrefectureCells({"north": 1.0, "west": 0.0, "cellDegrees": 0.1, "prefectures": ["A", "B"],
                                             "rows": [[[0, 1], [-1, 5], [1, 2]]] * 3})
        self.assertEqual(cells.prefecture_at(0.95, 0.25), "A")
        self.assertEqual(cells.prefecture_at(0.75, 0.55), "B")
        self.assertEqual(cells.prefecture_at(0.75, 9.0), "B")


# MARK: - The made packs

class MadePackTests(TempPacks):
    def setUp(self):
        super().setUp()
        self.whole()

    def test_whole_packs_pass(self):
        self.assertEqual(tp.check_made(self.pack), [])
        done = self.validator(self.pack)
        self.assertEqual((done.returncode, done.stderr), (0, ""), done.stdout)
        self.assertIn("The Tokyo map's files agree.", done.stdout)

    def test_red_any_pack_over_110_mb(self):
        for folder in FOLDERS:
            with self.subTest(folder):
                rest = self.size_of(folder) - 64
                self.write(folder, "buildings.pmtiles", LIMIT - rest)
                self.assertEqual(self.size_of(folder), LIMIT)
                self.assertEqual(tp.check_made(self.pack), [], "110,000,000 bytes is still within it")
                self.write(folder, "buildings.pmtiles", LIMIT - rest + 1)
                self.assertEqual(len(tp.check_made(self.pack)), 1)
                self.found(tp.check_made(self.pack), f"{folder}: 110000001 bytes, 1 over the 110000000")
                done = self.validator(self.pack)
                self.assertEqual(done.returncode, 1, done.stdout)
                self.assertIn(f"{folder}: 110000001 bytes", done.stdout)
                self.write(folder, "buildings.pmtiles")

    def test_red_many_files_over_110_mb_together(self):
        for name in PART_FILES:
            self.write("tokyo-chiba", name, 40_000_000)
        self.found(tp.check_made(self.pack), "tokyo-chiba: 120000000 bytes")

    def test_red_a_raised_limit_does_not_let_a_pack_through(self):
        packs = dict(tp.packs(), maxPackBytes=115_343_360)
        self.write("tokyo", "heights.dat", 112_000_000)
        self.found(tp.check_made(self.pack, of_packs=packs), "tokyo: 112", "over the 110000000")
        lower = dict(tp.packs(), maxPackBytes=50_000_000)
        self.write("tokyo", "heights.dat", 60_000_000)
        self.found(tp.check_made(self.pack, of_packs=lower), "over the 50000000")

    def test_red_a_missing_part_file(self):
        for folder in FOLDERS:
            for name in PART_FILES:
                with self.subTest(f"{folder}/{name}"):
                    os.remove(os.path.join(self.root, folder, name))
                    self.assertEqual(tp.check_made(self.pack), [f"{folder}: {name} is missing"])
                    self.write(folder, name)
        os.remove(os.path.join(self.root, "tokyo-saitama", "road_levels.dat"))
        done = self.validator(self.pack)
        self.assertEqual(done.returncode, 1)
        self.assertIn("tokyo-saitama: road_levels.dat is missing", done.stdout)

    def test_red_a_missing_shared_file_or_pack(self):
        os.remove(os.path.join(self.pack, "heights.dat"))
        self.found(tp.check_made(self.pack), "tokyo: heights.dat is missing")
        for name in PART_FILES:
            os.remove(os.path.join(self.root, "tokyo-chiba", name))
        os.rmdir(os.path.join(self.root, "tokyo-chiba"))
        self.found(tp.check_made(self.pack), "tokyo-chiba: the pack is not there")

    def test_red_an_empty_or_a_stray_file(self):
        self.write("tokyo-kanagawa", "basemap.pmtiles", 0)
        self.write("tokyo-kanagawa", "heights.dat")
        self.write("tokyo", "notes.txt")
        problems = tp.check_made(self.pack)
        self.found(problems, "tokyo-kanagawa: basemap.pmtiles is empty")
        self.found(problems, "tokyo-kanagawa: heights.dat is not one of its files (the base pack's)")
        self.found(problems, "tokyo: notes.txt is not one of its files")

    def test_the_ground_alone(self):
        for folder, names in pack_checks.files_of(tp.packs()).items():
            for name in set(names) - set(tp.GROUND):
                os.remove(os.path.join(self.root, folder, name))
        self.assertEqual(tp.check_made(self.pack, tp.GROUND), [])
        self.assertEqual(self.validator(self.pack, "--ground").returncode, 0)
        self.assertEqual(self.validator(self.pack).returncode, 1)

    def test_a_region_too_large_to_download_is_said(self):
        for folder in FOLDERS:
            self.write(folder, "buildings.pmtiles", 80_000_000)
        done = self.validator(self.pack)
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertIn("notice: decision 1525", done.stdout)

    def test_the_command_line(self):
        for argv in (["--ground"], ["a", "b"], ["--everything"]):
            self.assertEqual(self.validator(*argv).returncode, 1, argv)


# MARK: - The ground's builder

class GroundCase(TempPacks):
    def setUp(self):
        super().setUp()
        self.work = os.path.join(os.path.dirname(self.root), "work")
        self.enterContext(mock.patch.object(bg, "RECORD", os.path.join(os.path.dirname(self.root), "sources.json")))

    def ground(self):
        """The files `build_tokyo_ground.py` makes, made up."""
        for folder, names in pack_checks.files_of(tp.packs()).items():
            for name in set(names) & set(tp.GROUND):
                self.write(folder, name)


class GroundTests(GroundCase):
    def test_the_place_it_points_the_tools_at(self):
        self.assertEqual(bg.box(), (138.91, 35.01, 140.49, 36.14))
        self.assertEqual(bg.grid_corner(), {"north": 36.10, "west": 138.95, "cellDegrees": 1 / 120})
        self.assertEqual(bg.parts(), (("tokyo", "東京都"), ("tokyo-kanagawa", "神奈川県、静岡県、山梨県"),
                                      ("tokyo-saitama", "埼玉県、群馬県"), ("tokyo-chiba", "千葉県、茨城県")))
        self.assertTrue(bg.cut_from().startswith("https://osmtoday.com/asia/japan/kanto.pbf and chubu.pbf (osmium merge)"))
        extent = tp.region()["extent"]
        for name, (latitude, longitude, _) in bg.CHECKS:
            self.assertTrue(extent["south"] < latitude < extent["north"] and extent["west"] < longitude < extent["east"], name)

    def test_each_step_has_a_maker(self):
        self.assertEqual(set(bg.MAKES), set(bg.STEPS))
        self.assertEqual(bg.STEPS[:2], ("header", "extract"))
        for step in bg.STEPS:
            self.assertTrue(callable(getattr(bg, "step_" + step)), step)

    def test_a_dry_run_fetches_and_writes_nothing(self):
        for argv in (["all"], ["refresh"], ["split"], ["extract"]):
            with mock.patch("subprocess.run", side_effect=AssertionError("ran a command")):
                _, text = quietly(bg.main, [*argv, self.work, self.pack, "--dry-run"])
            self.assertIn("Dry run: nothing fetched, nothing written.", text)
            self.assertEqual("osmium extract -b 138.91,35.01,140.49,36.14" in text, argv != ["split"])
            self.assertFalse(os.path.exists(self.work) or os.path.exists(self.root))
        _, text = quietly(bg.main, ["all", self.work, self.pack, "--dry-run"])
        self.assertEqual(re.findall(r"^== (\w+): would run", text, re.M), list(bg.STEPS))
        self.assertIn("tokyo-kanagawa (神奈川県、静岡県、山梨県)", text)

    def test_the_header_is_the_packs_first_pack_json(self):
        quietly(bg.main, ["header", self.work, self.pack])
        with open(os.path.join(self.pack, "pack.json"), encoding="utf-8") as f:
            manifest = json.load(f)
        self.assertEqual((manifest["id"], manifest["decision"], manifest["files"]), ("tokyo", 1839, {}))
        self.assertEqual(manifest["extent"], tp.region()["extent"])
        self.assertEqual(manifest["parts"], {"tokyo-kanagawa": "神奈川県", "tokyo-saitama": "埼玉県", "tokyo-chiba": "千葉県"})
        self.assertEqual([p["id"] for p in manifest["borderPortals"]], ["portal-tokaido-east"])
        self.assertEqual(manifest["connectedRegionIDs"], ["jp-nagoya"])

    def test_the_check_lists_every_file_and_passes(self):
        self.ground()
        _, text = quietly(bg.main, ["check", self.work, self.pack])
        self.assertIn("The Tokyo map's files agree.", text)
        with open(os.path.join(self.pack, "pack.json"), encoding="utf-8") as f:
            manifest = json.load(f)
        self.assertEqual(len(manifest["files"]), 6 + 4 * 2)
        self.assertIn("神奈川県、静岡県、山梨県", " ".join(manifest["files"]["tokyo-kanagawa/basemap.pmtiles"]["sources"]))
        self.assertIn("東京都", " ".join(manifest["files"]["basemap.pmtiles"]["sources"]))
        self.assertIn("GSI elevation tiles", manifest["licences"])

    def test_red_the_build_stops_on_a_pack_over_110_mb(self):
        self.ground()
        self.write("tokyo-chiba", "buildings.pmtiles", LIMIT + 1)
        with self.assertRaises(SystemExit) as stopped:
            quietly(bg.main, ["check", self.work, self.pack])
        self.assertIn("1 problems", str(stopped.exception))

    def test_red_a_file_with_no_source(self):
        with self.assertRaises(SystemExit):
            bg.sources_of("jreast.json")

    @unittest.skipIf(missing_modules("numpy", "osmium"), "the ground's own tools need numpy and pyosmium")
    def test_the_tools_go_back_to_kansai_after_tokyo(self):
        sys.path.insert(0, os.path.join(HERE, "..", "kansai-map"))
        self.addCleanup(sys.path.remove, os.path.join(HERE, "..", "kansai-map"))
        import build_kansai_ground
        ground, rail, split = bg.retarget()
        self.assertEqual((ground.TITLE, rail.EXTENT, split.PARTS), ("Tokyo", tp.region()["extent"], bg.parts()))
        self.assertIsNot(split.borders, split.one_prefecture_borders)
        build_kansai_ground.retarget()
        self.assertEqual((ground.TITLE, split.PARTS), ("Kansai", build_kansai_ground.parts()))
        self.assertIs(split.borders, split.one_prefecture_borders)


# MARK: - The cut, on made-up borders and tiles

# Eight made-up prefectures as boxes (west, south, east, north) that fill
# the map and run past it, each holding the real one's check points.
LANDS = {
    "山梨県": (138.5, 35.5, 139.13, 35.7), "静岡県": (138.5, 34.8, 139.1, 35.5), "神奈川県": (139.1, 34.8, 139.72, 35.5),
    "東京都": (139.13, 35.5, 139.9, 35.7), "群馬県": (138.5, 36.05, 139.0, 36.5), "埼玉県": (139.0, 35.7, 139.9, 36.5),
    "千葉県": (139.9, 34.8, 141.0, 35.87), "茨城県": (139.9, 35.87, 141.0, 36.5),
}


def osm_borders(path, broken=None):
    """`LANDS` as an OpenStreetMap file: a relation each, its border in two
    ways (`broken`'s in one). Tokyo's also names a way the file does not
    have and holds one ring's open half, far south, as Kanto's extract does."""
    nodes, ways, relations = [], [], []

    def way(points):
        refs = []
        for lon, lat in points:
            nodes.append(f'<node id="{len(nodes) + 1}" version="1" lat="{lat}" lon="{lon}"/>')
            refs.append(len(nodes))
        ways.append(f'<way id="{len(ways) + 1}" version="1">' + "".join(f'<nd ref="{ref}"/>' for ref in refs) + "</way>")
        return len(ways)

    for number, (name, (west, south, east, north)) in enumerate(LANDS.items(), 1):
        own = [way([(west, south), (east, south), (east, north)]), way([(east, north), (west, north), (west, south)])]
        if name == broken:
            own.pop()
        if name == "東京都":
            own += [way([(141.0, 27.0), (141.2, 27.0), (141.2, 27.2)]), 99999]
        relations.append(f'<relation id="{number}" version="1">' + "".join(f'<member type="way" ref="{ref}" role="outer"/>' for ref in own)
                         + f'<tag k="boundary" v="administrative"/><tag k="admin_level" v="4"/><tag k="name" v="{name}"/>'
                         '<tag k="type" v="boundary"/></relation>')
    with open(path, "w", encoding="utf-8") as f:
        f.write('<osm version="0.6">' + "".join(nodes + ways + relations) + "</osm>")


@unittest.skipIf(missing_modules("numpy", "osmium", "shapely"), "the cut needs numpy, pyosmium and shapely")
class CutTests(GroundCase):
    def tiles(self, folder, name):
        """{(z, x, y)} of a PMTiles file."""
        _, _, split = bg.retarget()
        return {split.zxy(tile) for tile in split.read_pmtiles(os.path.join(self.root, folder, name))[2]}

    def whole_map(self):
        """Every tile of the map from zoom 9 to 12, in the base pack."""
        import build_basemap
        extent = tp.region()["extent"]
        edges = (extent["west"], extent["south"], extent["east"], extent["north"])
        self.ground()
        everything = [(z, x, y) for z in range(9, 13) for x, y in gsi_tiles.tiles_in(edges, z, margin=0)]
        for name in ("basemap.pmtiles", "buildings.pmtiles"):
            build_basemap.write_pmtiles(
                os.path.join(self.pack, name), [(build_basemap.tile_id(*tile), gzip.compress(repr(tile).encode(), mtime=0)) for tile in everything],
                {"name": name}, edges, (139.7, 35.6, 10), zooms=(9, 12))
            for folder in FOLDERS[1:]:
                os.remove(os.path.join(self.root, folder, name))
        for folder in FOLDERS[1:]:
            os.rmdir(os.path.join(self.root, folder))
        # The step reads WORK/admin4.pbf, and pyosmium tells a file's
        # format by its name, so the made-up borders are written as one.
        import osmium
        os.makedirs(self.work)
        osm_borders(os.path.join(self.work, "borders.osm"))
        writer = osmium.SimpleWriter(os.path.join(self.work, "admin4.pbf"))
        for thing in osmium.FileProcessor(os.path.join(self.work, "borders.osm")):
            writer.add(thing)
        writer.close()
        bg.write_manifest(self.pack)
        return set(everything)

    def cut(self):
        return quietly(bg.main, ["split", self.work, self.pack])

    def test_every_tile_goes_to_one_pack_and_the_check_passes(self):
        everything = self.whole_map()
        self.cut()
        for name in ("basemap.pmtiles", "buildings.pmtiles"):
            shares = [self.tiles(folder, name) for folder in FOLDERS]
            self.assertTrue(all(shares))
            self.assertEqual(sum(map(len, shares)), len(everything), "no tile in two packs")
            self.assertEqual(set().union(*shares), everything, "no tile in none")
        # A tile goes by its middle: Atami's and Uenohara's to Kanagawa's
        # pack, Toride's side of Ibaraki to Chiba's.
        for latitude, longitude, folder in ((35.10, 139.03, "tokyo-kanagawa"), (35.62, 139.03, "tokyo-kanagawa"),
                                            (36.00, 140.20, "tokyo-chiba"), (35.60, 139.60, "tokyo"), (36.00, 139.50, "tokyo-saitama")):
            self.assertIn((12, *gsi_tiles.tile_xy(latitude, longitude, 12)), self.tiles(folder, "basemap.pmtiles"), folder)
        _, text = quietly(bg.main, ["check", self.work, self.pack])
        self.assertIn("The Tokyo map's files agree.", text)
        with open(bg.RECORD, encoding="utf-8") as f:
            self.assertEqual(len(json.load(f)["inputs"]["the parts"]), 8)

    def test_the_cut_again_is_the_same(self):
        self.whole_map()
        self.cut()

        def read():
            return {(folder, name): open_bytes(os.path.join(self.root, folder, name))
                    for folder in FOLDERS for name in ("basemap.pmtiles", "buildings.pmtiles")}
        first = read()
        # A month's refresh makes the whole map again, then cuts a file at a time.
        _, _, split = bg.retarget()
        import build_basemap
        for name in ("basemap.pmtiles", "buildings.pmtiles"):
            tiles = {}
            for folder in FOLDERS:
                header, metadata, share = split.read_pmtiles(os.path.join(self.root, folder, name))
                tiles.update(share)
            build_basemap.write_pmtiles(os.path.join(self.pack, name), list(tiles.items()), {"name": name}, (138.95, 35.05, 140.45, 36.10),
                                        (139.7, 35.6, 10), zooms=(9, 12))
        import build_fukuoka_rail
        with mock.patch.object(build_fukuoka_rail, "SOURCES", {name: {} for name in split.FILES}):
            self.cut()
        self.assertEqual(read(), first)

    def test_red_a_border_not_closed_on_the_map(self):
        import prefecture_borders
        path = os.path.join(os.path.dirname(self.root), "broken.osm")
        osm_borders(path, broken="千葉県")
        with self.assertRaises(SystemExit) as stopped:
            prefecture_borders.pack_shapes(path, tp.packs(), tp.region()["extent"], 0.001)
        self.assertIn("千葉県", str(stopped.exception))


def open_bytes(path):
    with open(path, "rb") as f:
        return f.read()


# MARK: - The street levels

def gsi_tile(metres):
    """A GSI elevation tile, `metres` all over."""
    value = round(metres * 100)
    row = b"\0" + bytes((value >> 16 & 255, value >> 8 & 255, value & 255)) * 256

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return (gsi_tiles.PNG_SIGNATURE + chunk(b"IHDR", struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(row * 256)) + chunk(b"IEND", b""))


class LevelTests(TempPacks):
    def test_the_plan_covers_the_map_and_the_base_pack_comes_first(self):
        plan = br.LEVELS.fetch_plan(urban_1m=True)
        west, south, east, north = br.LEVELS.region_box()
        for key, zoom in (("ten", gsi_tiles.TEN_ZOOM), ("five", gsi_tiles.FIVE_ZOOM)):
            self.assertEqual(len(plan[key]), len(set(plan[key])))
            for latitude, longitude in ((north, west), (north, east), (south, west), (south, east)):
                self.assertIn(gsi_tiles.tile_xy(latitude, longitude, zoom), plan[key])
        self.assertEqual([folder for folder, _ in br.LEVELS.pack_boxes()], FOLDERS)
        tokyo = gsi_tiles.tiles_in(br.LEVELS.pack_boxes()[0][1], gsi_tiles.FIVE_ZOOM)
        self.assertEqual(plan["five"][:len(tokyo)], tokyo)
        self.assertEqual(set(br.URBAN_HALF), {start["english"] for start in tp.region()["starts"]})
        for slug, _, w, s, e, n in br.QA_SPOTS:
            self.assertTrue(west < w < e < east and south < s < n < north, slug)

    def test_a_dry_run_asks_and_writes_nothing(self):
        dem = os.path.join(os.path.dirname(self.root), "gsi")
        _, text = quietly(br.main, ["fetch", dem, "--pack", self.pack, "--urban-1m", "--dry-run"])
        self.assertIn("nothing asked for, nothing written", text)
        self.write("tokyo", "basemap.pmtiles")
        _, text = quietly(br.main, ["build", dem, "--pack", self.pack, "--dry-run"])
        self.assertIn("tokyo (東京都): basemap.pmtiles there, would write road_levels.dat", text)
        self.assertIn("tokyo-chiba (千葉県、茨城県): basemap.pmtiles MISSING", text)
        self.assertFalse(os.path.exists(dem))
        self.assertEqual(os.listdir(self.pack), ["basemap.pmtiles"])

    def test_the_fetch_takes_made_up_tiles(self):
        land = gsi_tiles.tile_xy(35.681, 139.766, 14)
        five = (2 * land[0], 2 * land[1])
        answers = {gsi_tiles.URL.format(layer="dem_png", z=14, x=land[0], y=land[1]): gsi_tile(4.0),
                   gsi_tiles.URL.format(layer="dem5a_png", z=15, x=five[0], y=five[1]): gsi_tile(3.5)}

        def server(url):
            if url in answers:
                return answers[url]
            raise urllib.error.HTTPError(url, 404, "Not Found", {}, io.BytesIO())
        dem = os.path.join(os.path.dirname(self.root), "gsi")
        small = {"ten": [land, (land[0] + 1, land[1])], "five": [five, (five[0] + 2, five[1])], "one": []}
        with mock.patch.object(br.LEVELS, "fetch_plan", return_value=small):
            counts, _ = quietly(br.LEVELS.fetch, dem, self.pack, opener=server)
        self.assertEqual(counts, {"dem_png": 1, "dem5a_png": 1})
        self.assertIn(f"dem5a_png_15_{five[0]}_{five[1]}.png", os.listdir(dem))

    def test_red_a_pack_without_street_levels(self):
        self.whole()
        parts = br.LEVELS.discover_parts(self.pack)
        outputs = {folder: (b"STRL", {"bytes": 4, "cells": 1, "rows": 1, "cols": 1}) for folder in FOLDERS[:-1]}
        with self.assertRaises(RuntimeError) as refused:
            br.LEVELS.write_part_outputs(parts, outputs)
        self.assertIn("tokyo-chiba", str(refused.exception))
        self.assertIn("validate_tokyo_packs", str(refused.exception))
        self.assertEqual(self.size_of("tokyo-saitama"), 3 * 64, "nothing was written")

    @unittest.skipIf(missing_modules("numpy", "imagecodecs", "scipy", "mapbox_vector_tile", "osmium"),
                     "the street levels need numpy, imagecodecs, scipy and mapbox_vector_tile")
    def test_a_street_of_each_pack_gets_its_level(self):
        import mapbox_vector_tile
        bg.retarget()
        import build_basemap
        streets = {"tokyo": (35.681, 139.70, 34.5), "tokyo-kanagawa": (35.104, 139.078, 62.0),
                   "tokyo-saitama": (35.906, 139.624, 15.25), "tokyo-chiba": (35.777, 140.318, 31.75)}
        dem = os.path.join(os.path.dirname(self.root), "gsi")
        os.makedirs(dem)
        for folder, (latitude, longitude, metres) in streets.items():
            os.makedirs(os.path.join(self.root, folder), exist_ok=True)
            x, y = gsi_tiles.tile_xy(latitude, longitude, 14)
            for i in (0, 1):
                for j in (0, 1):
                    with open(gsi_tiles.tile_path(dem, "dem5a_png", 15, 2 * x + i, 2 * y + j), "wb") as f:
                        f.write(gsi_tile(metres))
            street = {"geometry": "LINESTRING(1000 2048, 3000 2048)", "properties": {"class": "primary"}}
            blob = mapbox_vector_tile.encode([{"name": "transportation", "features": [street]}])
            build_basemap.write_pmtiles(os.path.join(self.root, folder, "basemap.pmtiles"),
                                        [(build_basemap.tile_id(14, x, y), gzip.compress(blob, mtime=0))], {"name": "made up"},
                                        gsi_tiles.tile_bounds(x, y, 14), (longitude, latitude, 14), zooms=(14, 14))
        with open(os.path.join(self.pack, "water.json"), "w", encoding="utf-8") as f:
            json.dump({"north": 36.10, "west": 138.95, "cellDegrees": 0.05, "rows": 21, "columns": 30, "water": []}, f)
        bg.write_manifest(self.pack)
        quietly(br.main, ["build", dem, "--pack", self.pack])
        for folder, (latitude, longitude, metres) in streets.items():
            west, south, east, north = gsi_tiles.tile_bounds(*gsi_tiles.tile_xy(latitude, longitude, 14), 14)
            reader = StrlReader.open(os.path.join(self.root, folder, "road_levels.dat"))
            level, weight = reader.cell_at((south + north) / 2, west + (east - west) * 2000 / 4096)
            self.assertAlmostEqual(level, metres, delta=0.25, msg=folder)
            self.assertEqual(weight, 1.0)
        with open(os.path.join(self.pack, "pack.json"), encoding="utf-8") as f:
            manifest = json.load(f)
        for folder in FOLDERS:
            key = "road_levels.dat" if folder == "tokyo" else f"{folder}/road_levels.dat"
            self.assertEqual(manifest["files"][key]["bytes"], os.path.getsize(os.path.join(self.root, folder, "road_levels.dat")))
        self.assertEqual(manifest["bytes"], sum(entry["bytes"] for entry in manifest["files"].values()))


if __name__ == "__main__":
    unittest.main()
