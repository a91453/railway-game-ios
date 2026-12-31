"""`duplicate_ways.py` (decision 2417): what is a track drawn twice and what is
two tracks, on made-up tracks and on the game's own.

    python3 -I -B -m unittest discover -s tools/real-railways -p 'test_*.py'
"""

import contextlib
import copy
import hashlib
import io
import json
import math
import os
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import duplicate_ways as dup  # noqa: E402
import extract_tracks  # noqa: E402
import osm_corrections  # noqa: E402

REAL = os.path.join(HERE, "..", "..", "RailwayGameApp", "Resources", "RealRailways")
# The four of the audit: two ways within 2 m of each other for 200 m or more.
# Three are the two tracks of a double line; at Shifen they are the station's
# tracks 1 and 2, the second a spare no train runs the length of.
DOUBLE = [("479986816", "808484288"), ("197761739", "461912852"), ("1075249287", "1075249288")]
SHIFEN = ("746106071", "976013552")


def at(east, north, height=0.0):
    """A place, metres from 23.7 N 120.5 E, as the file writes it."""
    scale = dup.DEGREE_M / 1e6
    return round(120_500_000 + east / scale / math.cos(math.radians(23.7))), round(23_700_000 + north / scale), round(height * 10)


def way(name, places, kind="s", system=0):
    return {"way": name, "system": system, "kind": kind, "points": osm_corrections.packed([at(*p) for p in places])}


def line(name, east, first=0, last=600, step=100, **more):
    """A straight track north, `east` metres off."""
    return way(name, [(east, north) for north in range(first, last + 1, step)], **more)


class MadeUpTests(unittest.TestCase):
    # Track M south to north in three pieces; the middle one is what is
    # drawn again.
    main = [line("south", 0, -500, 0), line("middle", 0), line("north", 0, 600, 1100)]

    def removed(self, extra, paths=()):
        made = copy.deepcopy(self.main) + extra
        ways, moved, gone = dup.remove(made, [list(p) for p in paths])
        self.assertEqual({w["way"] for w in ways} | set(gone), {w["way"] for w in made})
        # Done again, nothing more goes.
        self.assertEqual(dup.remove(ways, moved), (ways, moved, {}))
        return gone, moved

    def test_a_track_drawn_twice_goes(self):
        for name, extra in {
            "on the same points": line("repeated", 0),
            "beside it, joined to nothing": line("repeated", 1.2, 50, 550),
            "joined at one end": way("repeated", [(0, 0), (1, 100), (1, 300), (1, 500)]),
        }.items():
            with self.subTest(name):
                self.assertEqual(self.removed([extra])[0], {"repeated": "middle"})

    def test_a_short_piece_drawn_again_from_point_to_point_goes(self):
        """Decision 2443: as at Sandiaoling (144 m) and Ershui (38 m)."""
        for name, extra in {
            "at its end": line("repeated", 0, 500, 600),
            "half way": line("repeated", 0, 200, 300),
            "the other way about": way("repeated", [(0, 300), (0, 200)]),
        }.items():
            with self.subTest(name):
                self.assertEqual(self.removed([extra])[0], {"repeated": "middle"})
        for name, extra in {
            "a bridge": line("repeated", 0, 200, 300, kind="b"),
            "one deck over the other": way("repeated", [(0, 200, 7), (0, 300, 7)]),
            "another system's": line("repeated", 0, 200, 300, system=1),
            "a curve of its own between the same two points": way("repeated", [(0, 200), (1.5, 250), (0, 300)]),
            "a track that goes on from it": way("repeated", [(0, 200), (0, 300), (30, 400)]),
        }.items():
            with self.subTest(name):
                self.assertEqual(self.removed([extra])[0], {})

    def test_a_double_line_drawn_too_close_stays(self):
        second = [line("south2", 1.5, -500, 0), line("middle2", 1.5), line("north2", 1.5, 600, 1100)]
        self.assertEqual(self.removed(second)[0], {})

    def test_what_only_looks_drawn_twice_stays(self):
        for name, extra in {
            "a passing loop drawn too close": way("repeated", [(0, 0), (1.5, 100), (1.5, 500), (0, 600)]),
            "beside it for less than 200 m": line("repeated", 1, 0, 180, 60),
            "a track that leaves it after 400 m": way("repeated", [(1, 0), (1, 400), (40, 600)]),
            "one deck over the other": way("repeated", [(0.3, n, 7) for n in range(50, 551, 100)]),
            "a bridge over a track": line("repeated", 0.3, 50, 550, kind="b"),
            "another system's track": line("repeated", 0.3, 50, 550, system=1),
            "over 2 m away": line("repeated", 2.4, 50, 550),
        }.items():
            with self.subTest(name):
                self.assertEqual(self.removed([extra])[0], {})
        # A way joined to a track of its own half way.
        self.assertEqual(self.removed([line("repeated", 1, 0, 600), way("branch", [(1, 300), (60, 500)])])[0], {})

    def test_trains_go_to_the_way_kept(self):
        # `repeated` is drawn the other way about.
        extra = way("repeated", [(0, n) for n in range(600, -1, -100)])
        paths = [["south", 0, 5, "repeated", 6, 2, "repeated", 2, 0, "north", 0, 5], ["south", 0, 5, "middle", 0, 6]]
        gone, moved = self.removed([extra], paths)
        self.assertEqual(gone, {"repeated": "middle"})
        self.assertEqual(moved, [["south", 0, 5, "middle", 0, 4, "middle", 4, 6, "north", 0, 5], ["south", 0, 5, "middle", 0, 6]])

    def test_trains_one_way_each_are_two_tracks(self):
        paths = [["south", 0, 5, "middle", 0, 6, "north", 0, 5], ["north", 5, 0, "repeated", 6, 0, "south", 5, 0]]
        self.assertEqual(self.removed([line("repeated", 0)], paths), ({}, paths))

    def test_a_train_that_cannot_be_moved_keeps_its_way(self):
        # It begins 40 m from any point of the track kept.
        paths = [["repeated", 0, 1]]
        self.assertEqual(self.removed([way("repeated", [(1, 140), (1, 440)])], paths), ({}, paths))

    def test_tunnels_that_cross_at_one_height(self):
        def crossing(height, over=0):
            made = [way("a", [(-50, over, -16), (50, over, -16)], "t"), way("b", [(0, -50, height), (0, 50, height)], "t")]
            return [c[:4] for c in dup.crossings(made)]

        self.assertEqual(crossing(-15), [("a", "b", -16, -15)])
        self.assertEqual(crossing(-9), [])
        self.assertEqual(crossing(-16, over=80), [])
        joined = [way("a", [(-50, 0, -16), (0, 0, -16), (50, 0, -16)], "t"), way("b", [(0, -50, -16), (0, 0, -16), (0, 50, -16)], "t")]
        self.assertEqual(dup.crossings(joined), [])


class ExtractTests(unittest.TestCase):
    """`extract_tracks.py` from made-up inputs of the site's own shape."""

    def extract(self, folder, second):
        def source(name, east, first, last):
            return {"id": name, "system": "tra_sched", "tags": {}, "coordinates": [[x / 1e6, y / 1e6] for x, y, _ in (at(east, n) for n in range(first, last + 1, 100))]}

        ways = [source("south", 0, -500, 0), source("middle", 0, 0, 600), source(*second), source("north", 0, 600, 1100)]
        network = {"source": {"at": "now"}, "ways": ways, "paths": {"7": {"walk": [[0, 0, 5], [2, 0, 6]]}, "8": {"walk": [[3, 0, 5]]}}}
        metro = {"source": {"at": "now"}, "ways": []}
        stops = json.dumps([["tra:甲", 0, 0], ["tra:乙", 60, 90], ["tra:丙", 120, 120]])
        dispatch = {"source": {"at": "now"}, "assignmentBasis": "made up", "plans": {"tra_sched:1:0:120": {"stopSignature": stops, "pathIds": [7, 8]}}}

        def put(name, data):
            path = os.path.join(folder, name)
            with open(path, "w", encoding="utf-8") as f:
                json.dump(data, f)
            with open(path, "rb") as f:
                return path, hashlib.sha256(f.read()).hexdigest()

        (net, net_sha), (met, met_sha) = put("network.json", network), put("metro-network.json", metro)
        profiles, _ = put("profiles.json", {"inputSha256": {"network.json": net_sha, "metro-network.json": met_sha}, "entries": {}, "flatBasis": ""})
        out = [os.path.join(folder, name) for name in ("rail_tracks.json", "rail_dispatch.json")]
        # `osm_corrections.py` looks for real ways, which are not here.
        with contextlib.redirect_stdout(io.StringIO()), mock.patch.object(osm_corrections, "correct_tracks", lambda ways: ways):
            extract_tracks.main(net, met, profiles, out[0], put("dispatch.json", dispatch)[0], out[1])
        tracks, assignment = (dup.read(folder, name) for name in ("rail_tracks.json", "rail_dispatch.json"))
        return [w["way"] for w in tracks["ways"] if w["system"] == 0], assignment["paths"]

    def test_a_track_drawn_twice_is_left_out_of_both_files(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(self.extract(folder, ("repeated", 0, 0, 600)),
                             (["north", "south", "middle"], [["south", 0, 5, "middle", 0, 6], ["north", 0, 5]]))

    def test_another_track_is_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(self.extract(folder, ("other", 3, 0, 600)),
                             (["north", "other", "south", "middle"], [["south", 0, 5, "other", 0, 6], ["north", 0, 5]]))


class RealTests(unittest.TestCase):
    """The game's own files. Way numbers and heights change when they are
    made again, so nothing here holds them to what they are today."""

    @classmethod
    def setUpClass(cls):
        cls.files = {name: dup.read(REAL, name) for name in ("rail_tracks.json", "rail_dispatch.json", "rail_structures.json")}
        cls.made, cls.paths = cls.files["rail_tracks.json"]["ways"], cls.files["rail_dispatch.json"]["paths"]
        cls.tracks, cls.pairs = dup.pairs_and_reasons(cls.made, cls.paths)

    def test_no_track_is_drawn_twice(self):
        self.assertEqual([(a.id, b.id) for a, b, first, second in self.pairs if not first or not second], [])

    def test_the_four_of_the_audit_are_two_tracks_each(self):
        for a, b in DOUBLE + [SHIFEN]:
            with self.subTest(f"{a} {b}"):
                if a not in self.tracks.ways or b not in self.tracks.ways:
                    self.skipTest("OpenStreetMap has other ways here now")
                double = (a, b) in DOUBLE
                a, b = self.tracks.ways[a], self.tracks.ways[b]
                for one, other in ((a, b), (b, a)):
                    why = " ".join(self.tracks.why_kept(one, other))
                    self.assertIn("it joins tracks the other does not", why)
                    if double:
                        self.assertIn("trains run one way on it and the other way on the other", why)

    def test_no_tunnels_cross_at_one_height_but_those_known(self):
        self.assertEqual({c[:2] for c in dup.crossings(self.made)} - dup.CROSSINGS, set())

    def test_writing_changes_nothing_where_nothing_is_drawn_twice(self):
        with tempfile.TemporaryDirectory() as folder:
            before = self.copied(folder, self.made, self.paths)
            self.write(folder)
            self.assertEqual(self.contents(folder), before)

    def test_a_real_track_drawn_again_goes_with_its_trains(self):
        """The southbound track north of Tongluo, drawn again backwards, its trains
        on the second drawing: they come back to where they were."""
        name = DOUBLE[0][0]
        if name not in self.tracks.ways:
            self.skipTest("OpenStreetMap has other ways here now")
        real = next(w for w in self.made if w["way"] == name)
        points = osm_corrections.unpacked(real["points"])
        again = dict(real, way="99999999999", points=osm_corrections.packed(points[::-1]))
        paths = [list(p) for p in self.paths]
        for path in paths:
            for i in range(0, len(path), 3):
                if path[i] == name:
                    path[i : i + 3] = [again["way"], len(points) - 1 - path[i + 1], len(points) - 1 - path[i + 2]]
        self.assertNotEqual(paths, self.paths)
        with tempfile.TemporaryDirectory() as folder:
            self.copied(folder, self.made + [again], paths, [{"way": again["way"], "kind": "bridge"}])
            self.write(folder)
            self.assertEqual({n: dup.read(folder, n) for n in self.files}, self.files)

    def copied(self, folder, made, paths, structures=()):
        for name, data in self.files.items():
            data = dict(data)
            if "ways" in data:
                data["ways"] = made
            elif "paths" in data:
                data["paths"] = paths
            else:
                data["structures"] = data["structures"] + list(structures)
            with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
                json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
        return self.contents(folder)

    def contents(self, folder):
        out = {}
        for name in self.files:
            with open(os.path.join(folder, name), "rb") as f:
                out[name] = f.read()
        return out

    def write(self, folder):
        with contextlib.redirect_stdout(io.StringIO()):
            dup.main("--write", folder)


if __name__ == "__main__":
    unittest.main()
