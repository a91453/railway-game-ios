#!/usr/bin/env python3
"""`build_kansai_road_levels.py`: the six packs it finds and their order,
the GSI tiles `fetch` asks for (and does not ask for twice), the 1 m, then
5 m, then 10 m heights `build` samples, the `pack.json` it rewrites, and
its QA figures. Offline: every tile and pack here is made up in a
temporary folder.

    python3 -B -m unittest discover -s tools/kansai-map -p "test_build_kansai_road_levels.py" -v

The sampling tests need `numpy` (skipped without it). Where `imagecodecs`
or `scipy` is missing they stand in for it while Fukuoka's builder is
imported: a small PNG reader for `imagecodecs.png_decode`, and a
`scipy.spatial` these tests never call.
"""
import copy
import io
import json
import os
import shutil
import struct
import sys
import tempfile
import types
import unittest
import urllib.error
import zlib
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_kansai_road_levels as kr  # noqa: E402
import extract_kansai_runs as ekr  # noqa: E402

try:
    import numpy as np
except ImportError:  # pragma: no cover - the sampling tests are skipped
    np = None

ORDER = ["kansai", "kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama"]
BUNDLED = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "MapPacks", "kansai")


# MARK: - Made-up tiles

def png_rgb(width, height, pixel):
    """An 8-bit RGB PNG whose pixel (column, row) is `pixel(column, row)`."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    raw = bytearray()
    for row in range(height):
        raw.append(0)
        for column in range(width):
            raw.extend(pixel(column, row))
    return (kr.PNG_SIGNATURE + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b""))


def gsi_rgb(metres):
    """GSI's elevation tile colour for `metres` (None: no data)."""
    if metres is None:
        return (128, 0, 0)
    u = int(round(metres * 100)) % (1 << 24)
    return (u >> 16, (u >> 8) & 0xFF, u & 0xFF)


def gsi_tile(metres):
    colour = gsi_rgb(metres)
    return png_rgb(256, 256, lambda column, row: colour)


def png_decode(data):
    """`imagecodecs.png_decode` for the tiles made here: 8-bit RGB or RGBA,
    any of PNG's five row filters."""
    at, idat, width = 8, b"", None
    while at < len(data):
        length, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + length]
        if kind == b"IHDR":
            width, height, depth, colour_type = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and colour_type in (2, 6)
            channels = 3 if colour_type == 2 else 4
        elif kind == b"IDAT":
            idat += body
        at += 12 + length
    raw = zlib.decompress(idat)
    stride = width * channels
    out = bytearray()
    previous = bytearray(stride)
    for row in range(height):
        kind = raw[row * (stride + 1)]
        line = bytearray(raw[row * (stride + 1) + 1:(row + 1) * (stride + 1)])
        for i in range(stride):
            left = line[i - channels] if i >= channels else 0
            up = previous[i]
            corner = previous[i - channels] if i >= channels else 0
            if kind == 1:
                line[i] = (line[i] + left) & 0xFF
            elif kind == 2:
                line[i] = (line[i] + up) & 0xFF
            elif kind == 3:
                line[i] = (line[i] + (left + up) // 2) & 0xFF
            elif kind == 4:
                p = left + up - corner
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - corner)
                line[i] = (line[i] + (left if pa <= pb and pa <= pc else up if pb <= pc else corner)) & 0xFF
        out += line
        previous = line
    return np.frombuffer(bytes(out), dtype=np.uint8).reshape(height, width, channels)


SHARED = None


def shared():
    """Fukuoka's builder and the shared rasterizer, with stand-ins for the
    packages this machine lacks while they are imported."""
    global SHARED
    if SHARED is None:
        stubs = {}
        try:
            import imagecodecs  # noqa: F401
        except ImportError:
            stubs["imagecodecs"] = types.ModuleType("imagecodecs")
            stubs["imagecodecs"].png_decode = png_decode
        try:
            import scipy.spatial  # noqa: F401
        except ImportError:
            spatial = types.ModuleType("scipy.spatial")

            def no_tree(*args, **kwargs):
                raise AssertionError("these tests make no street with an end without heights")
            spatial.cKDTree = no_tree
            scipy = types.ModuleType("scipy")
            scipy.spatial = spatial
            stubs.update({"scipy": scipy, "scipy.spatial": spatial})
        with mock.patch.dict(sys.modules, stubs):
            kr._SHARED = None
            SHARED = kr.shared()
    return SHARED


def tearDownModule():
    # The modules imported with stand-ins go no further than these tests.
    kr._SHARED = None


def tile_centre(x, y, z, fx=0.5, fy=0.5):
    west, south, east, north = kr.tile_bounds(x, y, z)
    return north - (north - south) * fy, west + (east - west) * fx


class TempPacks(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)

    def folder(self, name, files=()):
        path = os.path.join(self.root, name)
        os.makedirs(path, exist_ok=True)
        for file_name, size in files:
            with open(os.path.join(path, file_name), "wb") as f:
                f.write(bytes(n % 251 for n in range(size)))
        return path


# MARK: - The six packs

class PartsTests(TempPacks):
    def test_the_six_packs_are_found_in_kansai_packs_order(self):
        # Made in another order, with folders beside them no pack names.
        for name in ("kansai-wakayama", "kansai-osaka-old", "kansai-shiga", "kansai-hyogo", "kansai-kyoto-2",
                     "kansai-nara", "kansai-kyoto", "kansai"):
            self.folder(name, [("basemap.pmtiles", 10)])
        parts = kr.discover_parts(os.path.join(self.root, "kansai"), need="basemap.pmtiles")
        self.assertEqual([p.folder for p in parts], ORDER)
        self.assertEqual([p.key for p in parts], ["road_levels.dat"] + [f"{f}/road_levels.dat" for f in ORDER[1:]])
        self.assertEqual([p.prefecture for p in parts], ["大阪府", "京都府", "兵庫県", "奈良県", "滋賀県", "和歌山県"])
        self.assertEqual(parts[0].path, os.path.join(self.root, "kansai"))

    def test_a_part_without_its_base_map_is_left_out_in_place(self):
        for name in ORDER:
            self.folder(name, [] if name == "kansai-nara" else [("basemap.pmtiles", 10)])
        parts = kr.discover_parts(os.path.join(self.root, "kansai"), need="basemap.pmtiles")
        self.assertEqual([p.folder for p in parts], [f for f in ORDER if f != "kansai-nara"])
        self.assertEqual(len(kr.discover_parts(os.path.join(self.root, "kansai"))), 6)

    def test_the_base_pack_must_have_its_base_map(self):
        for name in ORDER[1:]:
            self.folder(name, [("basemap.pmtiles", 10)])
        self.folder("kansai")
        with self.assertRaises(SystemExit):
            kr.discover_parts(os.path.join(self.root, "kansai"), need="basemap.pmtiles")

    def test_the_base_pack_is_osaka_s_whatever_its_folder_is_called(self):
        parts = kr.discover_parts(os.path.join(self.root, "work", "osaka-pack"))
        self.assertEqual(parts[0].key, "road_levels.dat")
        self.assertEqual(parts[1].path, os.path.join(self.root, "work", "kansai-kyoto"))

    def test_the_boxes_and_the_cities(self):
        west, south, east, north = kr.region_box()
        self.assertEqual((west, south, east, north), (135.00, 34.15, 136.46, 35.80))
        self.assertEqual([folder for folder, _ in kr.pack_boxes()], ORDER)
        cores = dict(kr.urban_cores())
        self.assertEqual(list(cores), ["Osaka", "Kyoto", "Kobe", "Nara", "Otsu", "Wakayama"])
        for start in kr.load("kansai_region.json")["starts"]:
            w, s, e, n = cores[start["english"]]
            self.assertTrue(west <= w < start["longitude"] < e <= east, start["english"])
            self.assertTrue(south <= s < start["latitude"] < n <= north, start["english"])
        # The QA figures lie on the map, the three cities' in their 1 m boxes.
        in_core = {"kobe_sannomiya_kitanozaka": "Kobe", "kyoto_higashiyama_kiyomizuzaka": "Kyoto",
                   "osaka_umeda_nakanoshima": "Osaka"}
        for slug, _, w, s, e, n in kr.QA_SPOTS:
            self.assertTrue(west < w < e < east and south < s < n < north, slug)
            if slug in in_core:
                cw, cs, ce, cn = cores[in_core[slug]]
                self.assertTrue(cw <= w and e <= ce and cs <= s and n <= cn, slug)


# MARK: - Fetch

class Server:
    """GSI's tiles as a dict of URL to PNG; anything else is a 404."""

    def __init__(self, tiles):
        self.tiles = dict(tiles)
        self.asked = []

    def __call__(self, url):
        self.asked.append(url)
        if url in self.tiles:
            return self.tiles[url]
        raise urllib.error.HTTPError(url, 404, "Not Found", {}, io.BytesIO(b""))


def url(layer, z, xy):
    return kr.URL.format(layer=layer, z=z, x=xy[0], y=xy[1])


class FetchTests(TempPacks):
    def test_the_plan_covers_the_map_osaka_first_each_tile_once(self):
        plan = kr.fetch_plan(urban_1m=True)
        for key in ("ten", "five", "one"):
            self.assertEqual(len(plan[key]), len(set(plan[key])), key)
        osaka = set(kr.tiles_in(kr.pack_boxes()[0][1], kr.FIVE_ZOOM))
        first = [xy in osaka for xy in plan["five"]]
        self.assertTrue(all(first[:len(osaka)]) and not any(first[len(osaka):]))
        # Every corner of the map has its tiles.
        west, south, east, north = kr.region_box()
        for lat, lon in ((north, west), (north, east), (south, west), (south, east)):
            self.assertIn(kr.tile_xy(lat, lon, kr.TEN_ZOOM), plan["ten"])
            self.assertIn(kr.tile_xy(lat, lon, kr.FIVE_ZOOM), plan["five"])
        ten = set(plan["ten"])
        self.assertTrue(all(kr.ancestor(xy, kr.FIVE_ZOOM, kr.TEN_ZOOM) in ten for xy in plan["five"]))
        self.assertIn(kr.tile_xy(34.695, 135.195, kr.ONE_ZOOM), plan["one"])
        self.assertEqual(kr.fetch_plan(urban_1m=False)["one"], [])

    def test_water_all_over_leaves_out_the_fine_tiles(self):
        # Lake Biwa's middle, all water; the rest dry.
        lat, lon = 35.25, 136.10
        x, y = kr.tile_xy(lat, lon, kr.FIVE_ZOOM)
        west, south, east, north = kr.tile_bounds(x, y, kr.FIVE_ZOOM)
        cell = 0.001
        rows, cols = 3000, 2000
        r0, r1 = int((35.80 - north) / cell) - 2, int((35.80 - south) / cell) + 2
        c0, c1 = int((west - 135.0) / cell) - 2, int((east - 135.0) / cell) + 2
        path = os.path.join(self.folder("kansai"), "water.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump({"north": 35.80, "west": 135.0, "cellDegrees": cell, "rows": rows, "columns": cols,
                       "water": [[r, c0, c1 - c0] for r in range(r0, r1 + 1)]}, f)
        water = kr.WaterMask(path)
        self.assertTrue(water.wet(lat, lon))
        self.assertFalse(water.wet(34.70, 135.50))
        plan = kr.fetch_plan(urban_1m=False, water=water)
        self.assertNotIn((x, y), plan["five"])
        self.assertIn((x + 2, y), plan["five"])
        self.assertIn(kr.tile_xy(lat, lon, kr.TEN_ZOOM), plan["ten"])

    def test_the_finer_tiles_fall_back_and_a_second_run_asks_nothing(self):
        land = kr.tile_xy(34.695, 135.195, kr.TEN_ZOOM)
        sea = (land[0] + 3, land[1] + 3)
        five = [(2 * land[0] + i, 2 * land[1] + j) for j in (0, 1) for i in (0, 1)]
        sea_five = (2 * sea[0], 2 * sea[1])
        one = [(4 * five[0][0], 4 * five[0][1]), (4 * five[0][0] + 1, 4 * five[0][1]), (8 * sea[0], 8 * sea[1])]
        server = Server({
            url(kr.TEN_LAYER, 14, land): gsi_tile(30.0),
            url("dem5a_png", 15, five[0]): gsi_tile(20.0),
            url("dem5b_png", 15, five[1]): gsi_tile(21.0),
            url("dem5c_png", 15, five[2]): gsi_tile(22.0),
            url(kr.ONE_LAYER, 17, one[0]): gsi_tile(10.0),
        })
        plan = {"ten": [land, sea], "five": five + [sea_five], "one": one}
        dem = os.path.join(self.root, "gsi")
        counts = kr.run_plan(dem, plan, workers=3, opener=server, sleep=lambda s: None, log=lambda *a, **k: None)
        self.assertEqual(counts, {kr.TEN_LAYER: 1, "dem5a_png": 1, "dem5b_png": 1, "dem5c_png": 1, "none (5 m)": 1,
                                  kr.ONE_LAYER: 1})
        # Under the sea's 10 m tile nothing finer is asked for.
        self.assertFalse(any(f"/{sea_five[0]}/" in u and "dem5" in u for u in server.asked))
        self.assertNotIn(url(kr.ONE_LAYER, 17, one[2]), server.asked)
        # dem5b only after dem5a's 404, never dem5c where dem5b answered.
        self.assertIn(url("dem5a_png", 15, five[1]), server.asked)
        self.assertNotIn(url("dem5c_png", 15, five[1]), server.asked)
        names = sorted(os.listdir(dem))
        self.assertIn(f"dem5b_png_15_{five[1][0]}_{five[1][1]}.png", names)
        self.assertIn(f"dem_png_14_{sea[0]}_{sea[1]}.none", names)
        self.assertFalse([n for n in names if n.endswith(".part")])

        def no_network(url):
            raise AssertionError(f"asked again: {url}")
        again = kr.run_plan(dem, plan, workers=3, opener=no_network, sleep=lambda s: None, log=lambda *a, **k: None)
        self.assertEqual(again, counts)

    def test_a_tile_is_asked_again_after_a_failure_and_written_whole(self):
        answers = [OSError("reset"), b"<html>busy</html>", urllib.error.HTTPError("u", 503, "busy", {}, io.BytesIO()),
                   gsi_tile(5.0)]

        def flaky(url):
            answer = answers.pop(0)
            if isinstance(answer, Exception):
                raise answer
            return answer
        dem = self.folder("gsi")
        self.assertTrue(kr.get_tile(dem, "dem5a_png", 15, 1, 2, opener=flaky, sleep=lambda s: None))
        self.assertEqual(os.listdir(dem), ["dem5a_png_15_1_2.png"])
        with self.assertRaises(RuntimeError):
            kr.get_tile(dem, "dem5a_png", 15, 1, 3, opener=lambda u: b"nope", sleep=lambda s: None)
        self.assertEqual(os.listdir(dem), ["dem5a_png_15_1_2.png"])


# MARK: - Sampling

@unittest.skipIf(np is None, "numpy is not installed")
class SamplingTests(TempPacks):
    def test_the_layers_are_fukuoka_s(self):
        fk, _ = shared()
        self.assertEqual((fk.ONE_LAYER, fk.FIVE_LAYERS, fk.TEN_LAYER), (kr.ONE_LAYER, kr.FIVE_LAYERS, kr.TEN_LAYER))

    def test_one_metre_then_five_then_ten_and_nothing_on_water(self):
        fk, rlg = shared()
        dem = self.folder("gsi")

        def put(layer, z, xy, metres):
            with open(kr.tile_path(dem, layer, z, xy[0], xy[1]), "wb") as f:
                f.write(gsi_tile(metres))
        # A 5 m tile at Sannomiya, on an even column so its neighbour east
        # shares its 10 m tile.
        x15, y15 = kr.tile_xy(34.695, 135.195, 15)
        x15 -= x15 % 2
        y15 -= y15 % 2
        t15 = (x15, y15)
        put("dem5a_png", 15, t15, 20.0)
        put("dem5b_png", 15, (x15 + 1, y15), 25.0)
        put("dem5c_png", 15, (x15, y15 + 1), 27.0)
        put(kr.TEN_LAYER, 14, (x15 // 2, y15 // 2), 30.0)
        put(kr.ONE_LAYER, 17, (4 * x15, 4 * y15), 10.0)
        put(kr.ONE_LAYER, 17, (4 * x15 + 1, 4 * y15), None)
        points = {
            "1 m": (tile_centre(4 * x15, 4 * y15, 17), 10.0),
            "1 m without data, so 5 m": (tile_centre(4 * x15 + 1, 4 * y15, 17), 20.0),
            "5 m (dem5a)": (tile_centre(4 * x15 + 2, 4 * y15 + 2, 17), 20.0),
            "5 m (dem5b)": (tile_centre(x15 + 1, y15, 15), 25.0),
            "5 m (dem5c)": (tile_centre(x15, y15 + 1, 15), 27.0),
            "10 m": (tile_centre(x15 + 1, y15 + 1, 15), 30.0),
            "no tile": (tile_centre(x15 + 9, y15 + 9, 15), None),
            "water": (tile_centre(4 * x15 + 3, 4 * y15 + 3, 17), None),
        }
        lats = np.array([p[0][0] for p in points.values()])
        lons = np.array([p[0][1] for p in points.values()])
        cell = 0.001
        north, west = float(lats.max()) + 0.05, float(lons.min()) - 0.05
        rows, cols = 200, 300
        mask = np.zeros((rows, cols), dtype=bool)
        lat_w, lon_w = points["water"][0]
        mask[int((north - lat_w) / cell), int((lon_w - west) / cell)] = True
        sampler = fk.GSITileSampler(dem)
        got = kr.tiered_eval(sampler, (mask, north, west, cell, rows, cols), rlg)(lats, lons)
        for (name, (_, want)), value in zip(points.items(), got):
            if want is None:
                self.assertTrue(np.isnan(value), name)
            else:
                self.assertAlmostEqual(float(value), want, places=4, msg=name)
        self.assertEqual(sampler.tier_counts, {"dem1a": 1, "dem5": 4, "dem10": 1, "missing": 1})

    def test_a_street_s_level_comes_back_from_road_levels_dat(self):
        fk, rlg = shared()
        dem = self.folder("gsi")
        x15, y15 = kr.tile_xy(34.995, 135.783, 15)
        with open(kr.tile_path(dem, "dem5a_png", 15, x15, y15), "wb") as f:
            f.write(gsi_tile(48.5))
        west, south, east, north = kr.tile_bounds(x15, y15, 15)
        road = np.array([[west + (east - west) * t, south + (north - south) * 0.5] for t in (0.2, 0.5, 0.8)])
        rast = rlg.BandedRoadRasterizer((west, south, east, north), num_bands=2)
        water = (np.zeros((1, 1), dtype=bool), north, west, 1.0, 1, 1)
        rast.process_batch([(4.2, road)], kr.tiered_eval(fk.GSITileSampler(dem), water, rlg), part_id=1)
        outputs, _ = rast.build_part_bytes(["kansai", "kansai-kyoto"])
        self.assertEqual(list(outputs), ["kansai-kyoto"])
        reader = kr.StrlReader(outputs["kansai-kyoto"][0])
        level, weight = reader.cell_at(road[1, 1], road[1, 0])
        self.assertAlmostEqual(level, 48.5)
        self.assertEqual(weight, 1.0)
        self.assertIsNone(reader.cell_at(north + 1.0, west))

    def test_the_reader_reads_what_the_encoder_writes(self):
        _, rlg = shared()
        cells = [(0, 1, 1 + 480 * 4 + 3), (0, 2, 1 + 480 * 4 + 3), (2, 0, 1 + 520 * 4 + 1), (2, 5, 1 + 16382 * 4 + 3)]
        rows, cols = 4, 6
        values = [v - 65536 if v >= 32768 else v for _, _, v in cells]
        data = rlg.encode_sparse_heights(rows, cols, [c[0] for c in cells], [c[1] for c in cells], values,
                                         {"north": 35.0, "west": 135.0, "cellDegrees": 0.001})
        reader = kr.StrlReader(data)
        self.assertEqual(reader.cell_at(34.9995, 135.0015), (20.0, 1.0))
        self.assertEqual(reader.cell_at(34.9975, 135.0005), (30.0, 0.5))
        self.assertEqual(reader.cell_at(34.9975, 135.0055), (16382 * 0.25 - 100.0, 1.0))
        self.assertIsNone(reader.cell_at(34.9985, 135.0005))
        with self.assertRaises(ValueError):
            kr.StrlReader(b"TWHG" + data[4:])


# MARK: - pack.json

def no_duplicates(pairs):
    keys = [k for k, _ in pairs]
    if len(keys) != len(set(keys)):
        raise AssertionError(f"duplicate keys: {keys}")
    return dict(pairs)


class ManifestTests(TempPacks):
    def setUp(self):
        super().setUp()
        self.pack = self.folder("kansai", [("basemap.pmtiles", 700), ("heights.dat", 300), ("water.json", 50)])
        for name in ORDER[1:]:
            self.folder(name, [("basemap.pmtiles", 200 + len(name)), ("buildings.pmtiles", 90)])
        files = {"basemap.pmtiles": {"bytes": 700, "sources": {"roads": "OpenStreetMap"}},
                 "heights.dat": {"bytes": 300, "sources": {"heights": "GSI elevation tiles"}},
                 "water.json": {"bytes": 50, "sources": {"water": "OpenStreetMap"}}}
        for name in ORDER[1:]:
            files[f"{name}/basemap.pmtiles"] = {"bytes": 200 + len(name), "sources": {"part": name}}
            files[f"{name}/buildings.pmtiles"] = {"bytes": 90, "sources": {"part": name}}
        self.original = {"id": "jp-kansai", "decision": 1262, "bytes": sum(e["bytes"] for e in files.values()),
                         "licences": {"OpenStreetMap": "ODbL"}, "files": files, "parts": [{"id": "kyoto"}]}
        with open(os.path.join(self.pack, "pack.json"), "w", encoding="utf-8") as f:
            json.dump(self.original, f, ensure_ascii=False, separators=(",", ":"))
            f.write("\n")

    def write_levels(self, sizes):
        for folder, size in sizes.items():
            path = os.path.join(self.root, folder, "road_levels.dat")
            if size is None:
                os.remove(path)
                continue
            with open(path, "wb") as f:
                f.write(b"STRL" + bytes(size - 4))

    def read(self):
        with open(os.path.join(self.pack, "pack.json"), encoding="utf-8") as f:
            text = f.read()
        return text, json.loads(text, object_pairs_hook=no_duplicates)

    def snapshot(self):
        out = {}
        for folder in ORDER:
            for name in sorted(os.listdir(os.path.join(self.root, folder))):
                if name not in ("pack.json", "road_levels.dat"):
                    with open(os.path.join(self.root, folder, name), "rb") as f:
                        out[f"{folder}/{name}"] = f.read()
        return out

    def test_the_six_files_are_listed_with_their_sizes_and_the_rest_kept(self):
        before = self.snapshot()
        sizes = {"kansai": 1000, "kansai-kyoto": 401, "kansai-hyogo": 333, "kansai-nara": 87, "kansai-shiga": 64,
                 "kansai-wakayama": 129}
        self.write_levels(sizes)
        manifest = kr.refresh_manifest(self.pack)
        text, read = self.read()
        self.assertEqual(read, manifest)
        self.assertTrue(text.endswith("}\n"))
        for name, entry in self.original["files"].items():
            self.assertEqual(read["files"][name], entry)
        for key in ("id", "decision", "parts"):
            self.assertEqual(read[key], self.original[key])
        self.assertEqual(read["licences"]["OpenStreetMap"], "ODbL")
        self.assertIn("GSI elevation tiles", read["licences"])
        for part in kr.discover_parts(self.pack):
            entry = read["files"][part.key]
            self.assertEqual(entry["bytes"], sizes[part.folder])
            self.assertEqual(entry["sources"], ekr.sources_of(part.key, part.prefecture))
        self.assertEqual(read["bytes"], self.original["bytes"] + sum(sizes.values()))
        self.assertEqual(read["bytes"], sum(e["bytes"] for e in read["files"].values()))
        # write_manifest's order: the base's by name, then each part's.
        expected = sorted(n for n in read["files"] if "/" not in n)
        for name in ORDER[1:]:
            expected += sorted(n for n in read["files"] if n.startswith(name + "/"))
        self.assertEqual(list(read["files"]), expected)
        self.assertEqual(self.snapshot(), before)

    def test_running_again_leaves_one_entry_each_and_drops_the_gone(self):
        self.write_levels({"kansai": 1000, "kansai-kyoto": 401, "kansai-shiga": 64})
        kr.refresh_manifest(self.pack)
        first, _ = self.read()
        kr.refresh_manifest(self.pack)
        self.assertEqual(self.read()[0], first)
        # A file grown, one gone, one new, and a stray entry by another name.
        self.write_levels({"kansai": 1500, "kansai-shiga": None, "kansai-nara": 77})
        manifest = json.loads(first)
        manifest["files"]["./road_levels.dat"] = {"bytes": 5, "sources": {}}
        manifest["bytes"] += 5
        with open(os.path.join(self.pack, "pack.json"), "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
        kr.refresh_manifest(self.pack)
        text, read = self.read()
        levels = sorted(n for n in read["files"] if os.path.basename(n) == "road_levels.dat")
        self.assertEqual(levels, ["kansai-kyoto/road_levels.dat", "kansai-nara/road_levels.dat", "road_levels.dat"])
        self.assertEqual(text.count('road_levels.dat"'), 3)
        self.assertEqual(read["files"]["road_levels.dat"]["bytes"], 1500)
        self.assertEqual(read["bytes"], self.original["bytes"] + 1500 + 401 + 77)

    def test_write_part_outputs_refuses_empty_prefecture_without_deleting_existing(self):
        # Decision 1297: `kansai_contracts.check_pack` requires every pack to
        # ship `road_levels.dat` once ground files are present, so an empty
        # output for any prefecture fails fast before touching files on disk.
        self.write_levels({folder: 32 for folder in ORDER})
        parts = kr.discover_parts(self.pack)
        incomplete = {
            folder: (b"STRL" + bytes(20), {"bytes": 24, "cells": 1, "rows": 1, "cols": 1})
            for folder in ORDER if folder != "kansai-nara"
        }
        with self.assertRaises(RuntimeError) as ctx:
            kr.write_part_outputs(parts, incomplete)
        self.assertIn("kansai-nara", str(ctx.exception))
        self.assertIn("kansai_contracts", str(ctx.exception))
        # Nothing on disk was deleted or partially overwritten.
        for folder in ORDER:
            path = os.path.join(self.root, folder, "road_levels.dat")
            self.assertTrue(os.path.isfile(path), folder)
            self.assertEqual(os.path.getsize(path), 32, folder)

    def test_write_part_outputs_writes_all_parts_when_complete(self):
        parts = kr.discover_parts(self.pack)
        complete = {
            folder: (b"STRL" + bytes(10 + idx), {"bytes": 14 + idx, "cells": idx + 1, "rows": 2, "cols": 2})
            for idx, folder in enumerate(ORDER)
        }
        kr.write_part_outputs(parts, complete)
        for idx, folder in enumerate(ORDER):
            path = os.path.join(self.root, folder, "road_levels.dat")
            self.assertTrue(os.path.isfile(path), folder)
            self.assertEqual(os.path.getsize(path), 14 + idx, folder)

    def test_the_order_rule_is_the_bundled_pack_s(self):
        with open(os.path.join(BUNDLED, "pack.json"), encoding="utf-8") as f:
            names = list(json.load(f)["files"])
        order = kr.manifest_order(kr.load("kansai_packs.json"))
        self.assertEqual([n for _, n in sorted(enumerate(names), key=order)], names)
        mixed = copy.copy(names)
        mixed.reverse()
        self.assertEqual([n for _, n in sorted(enumerate(mixed), key=order)], names)


# MARK: - QA

class QATests(unittest.TestCase):
    def test_a_figure_shows_levels_fades_and_gaps(self):
        box = (135.183, 34.688, 135.200, 34.705)
        roads = [(3.0, [(135.185, 34.690), (135.195, 34.700)]), (6.0, [(135.184, 34.703), (135.199, 34.703)]),
                 (5.0, [(136.0, 35.0), (136.1, 35.1)])]

        def lookup(lat, lon):
            if lat > 34.702:
                return None
            return (10.0 + (lat - 34.688) * 5000.0, 1.0 if lon < 135.19 else 0.5)
        svg = kr.render_spot_svg("Kobe <Kitano> & Sannomiya", box, roads, lookup, per_road=2)
        self.assertTrue(svg.startswith("<svg") and svg.rstrip().endswith("</svg>"))
        self.assertIn("Kobe &lt;Kitano&gt; &amp; Sannomiya", svg)
        self.assertEqual(svg.count("<polyline"), 2)
        self.assertEqual(svg.count('fill="#dc2626"'), 2)
        self.assertIn(">20.0 m<", svg)
        self.assertIn(">70.0 m<", svg)
        self.assertIn("surveyed 1", svg)
        self.assertIn("fading 1", svg)

    def test_the_ramp_runs_blue_to_orange(self):
        self.assertEqual(kr.ramp(0.0), "#2563eb")
        self.assertEqual(kr.ramp(1.0), "#ea580c")
        self.assertEqual(kr.ramp(2.0), kr.ramp(1.0))

    def test_lookup_in_picks_highest_weight_cell_across_readers(self):
        class FakeReader:
            def __init__(self, cells):
                self.cells = cells

            def cell_at(self, lat, lon):
                return self.cells.get((lat, lon))

        a = FakeReader({(34.7, 135.5): (12.0, 0.5), (34.8, 135.6): (20.0, 1.0)})
        b = FakeReader({(34.7, 135.5): (14.5, 1.0), (34.9, 135.7): (5.0, 0.25)})
        lookup = kr.lookup_in([a, b])
        self.assertEqual(lookup(34.7, 135.5), (14.5, 1.0))
        self.assertEqual(lookup(34.8, 135.6), (20.0, 1.0))
        self.assertEqual(lookup(34.9, 135.7), (5.0, 0.25))
        self.assertIsNone(lookup(35.0, 135.0))


if __name__ == "__main__":
    unittest.main()
