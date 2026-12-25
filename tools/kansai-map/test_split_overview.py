#!/usr/bin/env python3
"""`tools/fukuoka-map/split_prefectures.py` (decisions 991 and 2186): the
base map's far tiles all in the first part, the closer ones where their
middle is, none lost and none in two. On made-up maps, and on Japan's two
as they are here. (Beside the Kansai map's tests, which CI runs.)

    python3 -B -m unittest discover -s tools/kansai-map -p test_split_overview.py
"""
import contextlib
import gzip
import io
import json
import os
import sys
import tempfile
import types
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
PACKS = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks")
# `build_basemap` takes the coast from a tool that needs numpy; nothing here
# draws a coast.
with mock.patch.dict(sys.modules, {"build_water_grid": types.SimpleNamespace(coastline=None)}), \
        mock.patch.object(sys, "path", [os.path.join(REPO, "tools", "fukuoka-map")] + sys.path):
    import split_prefectures as split

build_basemap, pack_manifest = split.build_basemap, split.pack_manifest
FOLDERS = ("town", "town-west", "town-east")
PREFECTURES = ("中県", "西県", "東県")
FILES = ("basemap.pmtiles", "buildings.pmtiles")
# As the ground tools write a map: vector tiles, gzipped, zooms 0 to 11.
HEADER = (2, 1, 0, 11)


class Thirds:
    """West of 134°E the second part's, east of 137°E the third's."""

    def part(self, longitude, latitude):
        return 1 if longitude < 134 else 2 if longitude > 137 else 0


def made_up_map():
    """Every tile of zooms 0 to 11 over a box round Kansai, by its id."""
    def column(longitude, z):
        return int((longitude + 180) / 360 * 2 ** z)

    tiles = {}
    for z in range(12):
        # Rows 806 to 825 of zoom 11 are some 36 to 33°N.
        for x in range(column(132.5, z), column(138.5, z) + 1):
            for y in range(806 >> 11 - z, (825 >> 11 - z) + 1):
                tiles[build_basemap.tile_id(z, x, y)] = gzip.compress(f"{z}/{x}/{y}".encode(), mtime=0)
    return tiles


def zoom(tile_id):
    return split.zxy(tile_id)[0]


def contents(root, folders, name):
    return [split.read_pmtiles(os.path.join(root, folder, name)) for folder in folders]


def bytes_of(root):
    found = {}
    for folder, _, names in os.walk(root):
        for name in names:
            with open(os.path.join(folder, name), "rb") as f:
                found[os.path.relpath(os.path.join(folder, name), root)] = f.read()
    return found


class SplitCase(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = scratch.name
        self.tiles = made_up_map()

    def cut(self, name, **options):
        return split.cut_tiles(name, HEADER, {"name": "made up"}, self.tiles, Thirds(),
                               [os.path.join(self.root, folder) for folder in FOLDERS], **options)

    def cut_as_before(self):
        """The packs as they were cut until decision 2186, and their `pack.json`."""
        files = {}
        for name in FILES:
            for folder, prefecture, (size, _) in zip(FOLDERS, PREFECTURES, self.cut(name, overview_max_zoom=None)):
                files[name if folder == FOLDERS[0] else f"{folder}/{name}"] = {"bytes": size, "sources": {
                    "roads": "OpenStreetMap",
                    f"the tiles whose middle {prefecture} holds, or is nearest (tools/fukuoka-map/split_prefectures.py)": "OpenStreetMap"}}
        manifest = {"id": "town", "bytes": sum(entry["bytes"] for entry in files.values()), "files": files,
                    "parts": dict(zip(FOLDERS[1:], PREFECTURES[1:])), "starts": [1, 2]}
        with open(os.path.join(self.root, "town", "pack.json"), "w", encoding="utf-8") as f:
            f.write(json.dumps(manifest, ensure_ascii=False, separators=(",", ":")) + "\n")
        return manifest

    def promote(self, zooms=8):
        with contextlib.redirect_stdout(io.StringIO()):
            return split.promote_overview(self.root, "town", zooms)

    def assert_split(self, shares):
        """Far tiles in the first alone, closer ones by their middle, all there once."""
        self.assertEqual(sum(map(len, shares)), len(self.tiles), "no tile in two parts")
        self.assertEqual({t: blob for share in shares for t, blob in share.items()}, self.tiles, "none lost or changed")
        self.assertEqual({t for t in shares[0] if zoom(t) <= 8}, {t for t in self.tiles if zoom(t) <= 8})
        for number, share in enumerate(shares):
            for tile in share:
                z, x, y = split.zxy(tile)
                if z > 8:
                    self.assertEqual(Thirds().part(split.corner(z, x, y)[0] / 2 + split.corner(z, x + 1, y)[0] / 2, 35), number)


class CutTests(SplitCase):
    def test_the_far_tiles_go_to_the_first_part(self):
        self.cut("basemap.pmtiles")
        self.assert_split([share for _, _, share in contents(self.root, FOLDERS, "basemap.pmtiles")])

    def test_the_buildings_are_cut_at_every_zoom(self):
        self.cut("buildings.pmtiles")
        after = bytes_of(self.root)
        self.cut("buildings.pmtiles", overview_max_zoom=None)
        self.assertEqual(bytes_of(self.root), after)
        far = [sum(zoom(t) <= 8 for t in share) for _, _, share in contents(self.root, FOLDERS, "buildings.pmtiles")]
        self.assertTrue(all(far), far)

    def test_a_file_says_where_it_has_tiles(self):
        self.cut("basemap.pmtiles")
        first, west, east = contents(self.root, FOLDERS, "basemap.pmtiles")
        self.assertEqual([header for header, _, _ in (first, west, east)], [(2, 1, 0, 11), (2, 1, 9, 11), (2, 1, 9, 11)])
        # The first's bounds are the whole map's: MapLibre asks for no tile outside them.
        whole = split.box_of(self.tiles, 11)
        self.assertEqual(first[1]["bounds"], [round(v, 6) for v in whole])
        self.assertLess(west[1]["bounds"][2], 134.2)
        self.assertGreater(east[1]["bounds"][0], 136.8)

    def test_a_map_with_no_far_tiles_is_cut_as_before(self):
        self.tiles = {t: blob for t, blob in self.tiles.items() if zoom(t) > 8}
        folders = [os.path.join(self.root, folder) for folder in FOLDERS]
        split.cut_tiles("basemap.pmtiles", (2, 1, 9, 11), {}, self.tiles, Thirds(), folders)
        after = bytes_of(self.root)
        split.cut_tiles("basemap.pmtiles", (2, 1, 9, 11), {}, self.tiles, Thirds(), folders, overview_max_zoom=None)
        self.assertEqual(bytes_of(self.root), after)


class PromoteTests(SplitCase):
    def test_parts_cut_before_are_as_if_cut_now(self):
        self.cut_as_before()
        before = bytes_of(self.root)
        report = self.promote()
        after = bytes_of(self.root)
        self.assertEqual({name for name in after if after[name] != before[name]},
                         {f"{folder}/basemap.pmtiles" for folder in FOLDERS} | {"town/pack.json"}, "the buildings are as they were")
        self.assert_split([share for _, _, share in contents(self.root, FOLDERS, "basemap.pmtiles")])
        self.cut("basemap.pmtiles")
        self.assertEqual(bytes_of(self.root), after)
        self.assertEqual(sum(entry["tiles"] for entry in report.values()), len(self.tiles))

    def test_the_manifest_goes_with_the_files(self):
        old = self.cut_as_before()
        self.promote()
        with open(os.path.join(self.root, "town", "pack.json"), encoding="utf-8") as f:
            text = f.read()
        new = json.loads(text)
        self.assertTrue(text.endswith("}\n"))
        self.assertEqual({k: v for k, v in new.items() if k not in ("bytes", "files")}, {k: v for k, v in old.items() if k not in ("bytes", "files")})
        for name, entry in new["files"].items():
            folder, _, file = name.rpartition("/")
            self.assertEqual(entry["bytes"], os.path.getsize(os.path.join(self.root, folder or "town", file)))
            if file == "buildings.pmtiles":
                self.assertEqual(entry, old["files"][name])
        self.assertEqual(new["bytes"], sum(entry["bytes"] for entry in new["files"].values()))
        by = "(tools/fukuoka-map/split_prefectures.py)"
        self.assertEqual(list(new["files"]["basemap.pmtiles"]["sources"]),
                         ["roads", f"every tile of zooms 0 to 8 {by}", f"the tiles of zoom 9 and closer whose middle 中県 holds, or is nearest {by}"])
        self.assertEqual(list(new["files"]["town-west/basemap.pmtiles"]["sources"]),
                         ["roads", f"the tiles of zoom 9 and closer whose middle 西県 holds, or is nearest {by}"])

    def test_done_again_it_changes_nothing(self):
        self.cut_as_before()
        first = self.promote()
        after = bytes_of(self.root)
        self.assertEqual(self.promote(), first)
        self.assertEqual(bytes_of(self.root), after)

    def test_red_nothing_is_written_over_a_tile_in_two_parts(self):
        self.cut_as_before()
        header, metadata, share = split.read_pmtiles(os.path.join(self.root, "town-west", "basemap.pmtiles"))
        path = os.path.join(self.root, "town-east", "basemap.pmtiles")
        build_basemap.write_pmtiles(path, list(share.items()), metadata, (132, 33, 134, 36), (133, 34, 10), zooms=header[2:])
        before = bytes_of(self.root)
        with self.assertRaises(SystemExit) as stopped:
            self.promote()
        self.assertIn("tiles in two parts", str(stopped.exception))
        with self.assertRaises(SystemExit):
            self.promote(11)
        self.assertEqual(bytes_of(self.root), before)


class DeliveredTests(unittest.TestCase):
    """The packs the game ships."""

    def test_the_first_pack_has_every_far_tile_and_no_tile_is_in_two(self):
        for city, far in (("kansai", 99), ("fukuoka", 138)):
            with open(os.path.join(PACKS, city, "pack.json"), encoding="utf-8") as f:
                folders = [city] + list(json.load(f)["parts"])
            # Stops at a tile in two parts.
            header, metadata, shares = split.read_parts([os.path.join(PACKS, folder, "basemap.pmtiles") for folder in folders])
            self.assertEqual([sum(zoom(t) <= 8 for t in share) for share in shares], [far] + [0] * (len(folders) - 1), city)
            boxes = list(zip(*(m["bounds"] for m in metadata)))
            self.assertEqual(metadata[0]["bounds"], [min(boxes[0]), min(boxes[1]), max(boxes[2]), max(boxes[3])], city)

    def test_kansai_s_record_is_of_these_files(self):
        with open(os.path.join(HERE, "kansai_ground_sources.json"), encoding="utf-8") as f:
            parts = json.load(f)["inputs"]["the parts"]
        for name, entry in parts.items():
            if name.endswith("basemap.pmtiles"):
                path = os.path.join(PACKS, name if "/" in name else f"kansai/{name}")
                self.assertEqual((entry["bytes"], entry["sha256"]), (os.path.getsize(path), split.sha256(path)), name)


if __name__ == "__main__":
    unittest.main()
