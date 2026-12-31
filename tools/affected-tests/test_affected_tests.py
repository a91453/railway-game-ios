#!/usr/bin/env python3
"""Tests for .github/scripts/affected-tests.py's landmark lists (decision 2434).

    python3 -I -B -m unittest discover -s tools/affected-tests -p 'test_*.py'

Each test makes a pull request in a small repository of its own, as the merge
commit GitHub tests, and runs the script on the changed files. FarTests, the
tests of a landmark 200 km from the new one, weigh more than half of
everything: followed whole, a change of the list reaches them and the script
gives up (exit 3), and the caller runs the broad tier.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CHECKOUT = Path(__file__).resolve().parents[2]
SCRIPT = CHECKOUT / ".github/scripts/affected-tests.py"
SOURCES, TESTS = "Sources/GamePresentation", "Tests/GamePresentationTests"
LIST = f"{SOURCES}/Map3DLandmarkRegistryList.swift"
GROUND = f"{SOURCES}/Map3DSurveyedGround.swift"
CUTS = f"{SOURCES}/Map3DNeighbourCuts.swift"
JAPANESE = f"{SOURCES}/Translations/Japanese_T_Z.swift"
STATIONS = f"{TESTS}/Map3DStationLandmarksTests.swift"
KIT_PAINT = f"{SOURCES}/Map3DKit/Map3DKitPaint.swift"
NEW = f"{SOURCES}/Map3DNew.swift"
WEIGHTS = "FarTests:4000 BigTests:3000"


def landmark(name, identity, latitude, longitude, size="(80, 60, 20)"):
    return f"""import Map3DMeshData

enum {name} {{
    static let registration = Map3DLandmarkRegistration(
        id: "{identity}", map: "taiwan",
        // Its middle (OpenStreetMap).
        latitude: {latitude}, longitude: {longitude},
        palette: [Map3DPalette.steel],
        size: {size})
}}
"""


def test_class(name, *body):
    lines = "".join(f"        {line}\n" for line in body)
    return f"@testable import GamePresentation\nimport XCTest\n\nfinal class {name}: XCTestCase {{\n    func testIt() {{\n{lines}    }}\n}}\n"


def lookup(identity):
    return f'XCTAssertNotNil(Map3DLandmarkRegistry.registration("{identity}"))'


BASE = {
    f"{SOURCES}/Map3DKit/Map3DLandmarkRegistry.swift": """enum Map3DLandmarkRegistry {
    static func registration(_ id: String) -> Map3DLandmarkRegistration? { landmarks.first { $0.id == id } }
}
""",
    LIST: """// Every landmark, one line each.
extension Map3DLandmarkRegistry {
    static let landmarks: [Map3DLandmarkRegistration] = [
        Map3DFar.registration,
        Map3DBeside.registration,
    ]
}
""",
    GROUND: """struct Map3DSurveyedGround {
    static let near = 2.0
}

enum Map3DSurveyedGrounds {
    static let grounds: [Map3DSurveyedGround] = [
        Map3DFar.ground,
    ]
}

extension Map3DTerrain {
    func surveyedCorners() -> Int { 0 }
}
""",
    CUTS: """enum Map3DNeighbourCuts {
    static let cuts: [Map3DNeighbourCut] = [
        Map3DFar.cut,
    ]

    static func beyondTheLine() -> Int { 0 }
}
""",
    f"{SOURCES}/Map3DFar.swift": landmark("Map3DFar", "tw-far", 23.0, 120.2),
    f"{SOURCES}/Map3DBeside.swift": landmark("Map3DBeside", "tw-beside", 25.02, 121.5),
    f"{SOURCES}/Map3DFootprints.swift": "struct Map3DFootprints {\n    static let zoom = 16\n}\n",
    KIT_PAINT: "package enum Map3DKitPaint {\n    package static let coats = 2\n}\n",
    f"{TESTS}/KitPaintTests.swift": test_class("KitPaintTests", "XCTAssertEqual(Map3DKitPaint.coats, 2)"),
    f"{SOURCES}/Map3DEncoder.swift": "enum Map3DEncoder {}\n",
    f"{SOURCES}/Translations/TranslationTable.swift": "struct TranslationTable {}\n",
    JAPANESE: 'extension TranslationTable {\n    static let japaneseSource_T_Z = #"""\nTaichung\t台中\nWest\t西\n"""#\n}\n',
    f"{TESTS}/FarTests.swift": test_class(
        "FarTests", lookup("tw-far"), "_ = Map3DStationLandmarksTests.built(1)", "_ = Map3DFootprints.zoom",
        "_ = terrain.surveyedCorners()", "_ = Map3DNeighbourCuts.beyondTheLine()"),
    f"{TESTS}/BesideTests.swift": test_class("BesideTests", lookup("tw-beside")),
    f"{TESTS}/ByIDTests.swift": test_class(
        "ByIDTests", 'let id = "tw-far"', "XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1)"),
    f"{TESTS}/UnplacedTests.swift": test_class("UnplacedTests", lookup("tw-nobody-knows")),
    f"{TESTS}/EveryLandmarkTests.swift": """import XCTest

final class EveryLandmarkTests: XCTestCase {
    static func all() -> [String] { Map3DLandmarkRegistry.landmarks.map(\\.id) }
    func testAll() { XCTAssertFalse(Self.all().isEmpty) }
}
""",
    f"{TESTS}/ThroughAHelperTests.swift": test_class("ThroughAHelperTests", "XCTAssertFalse(EveryLandmarkTests.all().isEmpty)"),
    f"{TESTS}/Map3DLandmarkRegistryTests.swift": """import XCTest

final class Map3DLandmarkRegistryTests: XCTestCase {
    static let locks = root.appendingPathComponent("tools/landmarks/locks")
    func testTheLocks() { _ = Self.locks }
}
""",
    STATIONS: """import XCTest

final class Map3DStationLandmarksTests: XCTestCase {
    static let sunkIDs: Set<String> = [
        "tw-far",
    ]

    func testTheStations() {
        XCTAssertEqual(stations, [
            "tw-far",
        ])
    }

    static func built(_ reach: Int) -> Int {
        reach
    }
}
""",
    f"{TESTS}/SunkTests.swift": test_class("SunkTests", "XCTAssertFalse(Map3DStationLandmarksTests.sunkIDs.isEmpty)"),
    f"{TESTS}/TableTests.swift": test_class("TableTests", 'XCTAssertTrue(TranslationTable.japanese.has("West"))'),
    f"{TESTS}/GoldenScenarioTests.swift": test_class("GoldenScenarioTests"),
    f"{TESTS}/BigTests.swift": test_class("BigTests"),
    "tools/landmarks/locks/tw-far.json": "{}\n",
}
SMOKE = {"GoldenScenarioTests"}
GUARDS = {"EveryLandmarkTests", "ThroughAHelperTests", "Map3DLandmarkRegistryTests", "Map3DStationLandmarksTests"}


class PullRequest(unittest.TestCase):
    """A repository of its own for each test, and the script run on it."""

    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.folder = Path(folder.name)
        cls.template = cls.folder / "template"
        for path, text in BASE.items():
            cls.write(cls.template, path, text)
        cls.git(cls.template, "init", "-q")
        cls.git(cls.template, "add", "-A")
        cls.git(cls.template, "commit", "-q", "-m", "base")

    @staticmethod
    def environment():
        return {k: v for k, v in os.environ.items() if k != "AFFECTED_BASE" and not k.startswith("GIT_")}

    @staticmethod
    def write(root, path, text):
        file = root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")

    @classmethod
    def git(cls, root, *arguments):
        return subprocess.run(
            ["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", *arguments],
            cwd=root, check=True, capture_output=True, text=True, env=cls.environment()).stdout.strip()

    def setUp(self):
        self.root = self.folder / self._testMethodName
        shutil.copytree(self.template, self.root)
        self.base = self.git(self.root, "rev-parse", "HEAD")

    def replace(self, path, old, new):
        text = (self.root / path).read_text(encoding="utf-8")
        self.assertEqual(text.count(old), 1, f"{path}: {old!r}")
        self.write(self.root, path, text.replace(old, new))

    def add_landmark(self, latitude=25.0, size="(80, 60, 20)"):
        """A landmark south of Map3DBeside (2.2 km), its line at the list's end."""
        self.write(self.root, NEW, landmark("Map3DNew", "tw-new", latitude, 121.5, size))
        self.write(self.root, f"{TESTS}/Map3DNewTests.swift", test_class("Map3DNewTests", lookup("tw-new")))
        self.replace(LIST, "        Map3DBeside.registration,\n",
                     "        Map3DBeside.registration,\n        // Decision 2434.\n        Map3DNew.registration,\n")

    def commit(self, merge=True):
        """Commits the files as they are, on the base; as GitHub's merge
        commit of that pull request unless told not to. Its changed files."""
        self.git(self.root, "add", "-A")
        tree = self.git(self.root, "write-tree")
        head = self.git(self.root, "commit-tree", tree, "-p", self.base, "-m", "change")
        if merge:
            head = self.git(self.root, "commit-tree", tree, "-p", self.base, "-p", head, "-m", "merge")
        self.git(self.root, "update-ref", "HEAD", head)
        return self.git(self.root, "diff", "--name-only", "--no-renames", self.base, "HEAD") + "\n"

    def run_on(self, files, **environment):
        """The classes chosen, or None when the script gives up, and its log."""
        result = subprocess.run(
            [sys.executable, "-I", "-B", str(SCRIPT)], cwd=self.root, input=files, capture_output=True, text=True,
            env={**self.environment(), "BROAD_TIER": "presentation", "BROAD_TESTS": "GamePresentationTests.*",
                 "CLASS_WEIGHTS": WEIGHTS, "CLASS_WEIGHT_DEFAULT": "1", **environment})
        self.assertIn(result.returncode, (0, 3), result.stderr)
        if result.returncode == 3:
            return None, result.stderr
        return set(re.search(r"^tests=(.*)$", result.stdout, re.M).group(1).split()), result.stderr

    def chosen(self):
        tests, log = self.run_on(self.commit())
        self.assertIsNotNone(tests, log)
        return tests, log

    def assert_whole(self, files=None, **environment):
        """The change is followed whole, to FarTests, so it is not narrowed."""
        tests, log = self.run_on(files or self.commit(), **environment)
        self.assertIsNone(tests, log)
        self.assertIn("more than 50% of the broad tier", log)


class ListTests(PullRequest):
    def test_added_landmark_leaves_only_far_lookups_out(self):
        self.add_landmark()
        tests, log = self.chosen()
        self.assertEqual(tests, SMOKE | GUARDS | {"Map3DNewTests", "BesideTests", "UnplacedTests"}, log)
        self.assertIn("only adds tw-new", log)

    def test_neighbours_are_measured_edge_to_edge(self):
        self.add_landmark(latitude=24.96)   # 6.7 km from Map3DBeside
        self.assertNotIn("BesideTests", self.chosen()[0])
        self.replace(NEW, "size: (80, 60, 20)", "size: (3600, 60, 20)")
        self.assertIn("BesideTests", self.chosen()[0])

    def test_coordinates_declared_beside_the_registration_are_read(self):
        self.add_landmark()
        self.replace(NEW, "latitude: 25.0, longitude: 121.5,", "latitude: latitude, longitude: longitude,")
        self.replace(NEW, "enum Map3DNew {\n", "enum Map3DNew {\n    static let latitude = 25.0, longitude = 121.5\n")
        tests, log = self.chosen()
        self.assertIn("BesideTests", tests, log)
        self.assertNotIn("FarTests", tests, log)

    def test_changed_line_is_followed_whole(self):
        self.add_landmark()
        self.replace(LIST, "Map3DFar.registration,", "Map3DFar.winterRegistration,")
        self.assert_whole()

    def test_removed_line_is_followed_whole(self):
        self.add_landmark()
        self.replace(LIST, "        Map3DBeside.registration,\n", "")
        self.assert_whole()

    def test_moved_line_is_followed_whole(self):
        self.add_landmark()
        self.replace(LIST, "        Map3DFar.registration,\n        Map3DBeside.registration,\n",
                     "        Map3DBeside.registration,\n        Map3DFar.registration,\n")
        self.assert_whole()

    def test_line_outside_the_list_is_followed_whole(self):
        self.add_landmark()
        self.replace(LIST, "    ]\n}\n", "    ]\n    static let spare = 1\n}\n")
        self.assert_whole()

    def test_code_in_the_list_is_followed_whole(self):
        self.add_landmark()
        self.replace(LIST, "Map3DNew.registration,", "Map3DNew.registration.turned(by: 3),")
        self.assert_whole()

    def test_landmark_of_an_unchanged_file_is_followed_whole(self):
        self.replace(LIST, "        Map3DBeside.registration,\n",
                     "        Map3DBeside.registration,\n        Map3DFar.registration,\n")
        self.assert_whole()

    def test_landmark_without_a_readable_place_is_followed_whole(self):
        self.add_landmark(size="Self.size")
        self.assert_whole()

    def test_added_ground_and_cut(self):
        self.add_landmark()
        self.replace(GROUND, "        Map3DFar.ground,\n", "        Map3DFar.ground,\n        Map3DNew.ground,\n")
        self.replace(CUTS, "        Map3DFar.cut,\n", "        Map3DFar.cut,\n        Map3DNew.cut,\n")
        tests, log = self.chosen()
        self.assertNotIn("FarTests", tests, log)
        self.assertIn("BesideTests", tests, log)

    def test_changed_ground_rule_is_followed_whole(self):
        self.add_landmark()
        self.replace(GROUND, "        Map3DFar.ground,\n", "        Map3DFar.ground,\n        Map3DNew.ground,\n")
        self.replace(GROUND, "near = 2.0", "near = 3.0")
        self.assert_whole()


class BesideTheListTests(PullRequest):
    def test_engine_file_is_followed_as_before(self):
        self.add_landmark()
        self.replace(f"{SOURCES}/Map3DFootprints.swift", "zoom = 16", "zoom = 15")
        self.assert_whole()

    def test_a_map3dkit_file_is_followed_as_the_presentations(self):
        # Decision 2508: a target of its own, its folder inside GamePresentation's.
        self.write(self.root, KIT_PAINT, "package enum Map3DKitPaint {\n    package static let coats = 3\n}\n")
        tests, log = self.chosen()
        self.assertEqual(tests, {"KitPaintTests"} | SMOKE, log)
        self.assertNotIn("module", log)

    def test_the_package_gives_up(self):
        self.add_landmark()
        self.write(self.root, "Package.swift", "// swift-tools-version: 6.0\n")
        tests, log = self.run_on(self.commit())
        self.assertIsNone(tests)
        self.assertIn("the package or the CI scripts", log)

    def test_deleted_source_gives_up(self):
        self.add_landmark()
        (self.root / SOURCES / "Map3DEncoder.swift").unlink()
        tests, log = self.run_on(self.commit())
        self.assertIsNone(tests)
        self.assertIn("deleted or renamed", log)

    def test_ids_added_to_a_test_reach_nothing_else(self):
        self.replace(STATIONS, '            "tw-far",\n', '            "tw-far",\n            "tw-new",\n')
        tests, log = self.chosen()
        self.assertEqual(tests, SMOKE | {"Map3DStationLandmarksTests"}, log)

    def test_ids_added_to_a_shared_list_reach_its_users(self):
        self.replace(STATIONS, '= [\n        "tw-far",\n', '= [\n        "tw-far",\n        "tw-new",  // Decision 2434.\n')
        tests, log = self.chosen()
        self.assertEqual(tests, SMOKE | {"Map3DStationLandmarksTests", "SunkTests"}, log)

    def test_code_added_to_a_helper_is_followed_whole(self):
        self.replace(STATIONS, "        reach\n", "        precondition(reach > 0)\n        reach\n")
        self.assert_whole()

    def test_changed_line_of_a_test_file_is_followed_whole(self):
        self.replace(STATIONS, '            "tw-far",\n', '            "tw-near",\n')
        self.assert_whole()

    def test_new_member_of_a_test_file_is_followed_whole(self):
        self.replace(STATIONS, "    func testTheStations() {", "    static func more() {}\n\n    func testTheStations() {")
        self.assert_whole()

    def test_a_test_class_others_inherit_is_followed_whole(self):
        self.write(self.root, f"{TESTS}/HeirTests.swift",
                   "import XCTest\n\nfinal class HeirTests: Map3DStationLandmarksTests {\n    func testMore() {}\n}\n")
        self.replace(STATIONS, '            "tw-far",\n', '            "tw-far",\n            "tw-new",\n')
        self.assert_whole()

    def test_lock_file_reaches_the_tests_of_its_folder(self):
        self.write(self.root, "tools/landmarks/locks/tw-new.json", "{}\n")
        tests, log = self.chosen()
        self.assertEqual(tests, SMOKE | {"Map3DLandmarkRegistryTests"}, log)

    def test_art_and_other_tools_reach_nothing(self):
        self.write(self.root, "docs/art/new/overview.jpg", "x")
        self.write(self.root, "tools/landmarks/notes.py", "x = 1\n")
        self.assertEqual(self.chosen()[0], SMOKE)

    def test_japanese_reaches_the_table_readers_added_or_changed(self):
        self.replace(JAPANESE, "West\t西\n", "Wenxin\t文心\nWest\t西\n")
        added, log = self.chosen()
        self.assertEqual(added, SMOKE | {"TableTests"}, log)
        self.replace(JAPANESE, "West\t西\n", "West\t西側\n")
        changed, log = self.chosen()
        self.assertGreaterEqual(changed, added, log)


class EvidenceTests(PullRequest):
    def test_without_git_the_list_is_followed_whole(self):
        self.add_landmark()
        files = self.commit()
        shutil.rmtree(self.root / ".git")
        self.assert_whole(files, GIT_CEILING_DIRECTORIES=str(self.root.parent))

    def test_a_plain_commit_needs_affected_base(self):
        self.add_landmark()
        files = self.commit(merge=False)
        self.assert_whole(files)
        self.assertIsNotNone(self.run_on(files, AFFECTED_BASE=self.base)[0])
        self.assert_whole(files, AFFECTED_BASE="no-such-commit")

    def test_a_base_that_does_not_show_every_file_is_no_evidence(self):
        self.add_landmark()
        self.assert_whole(self.commit() + f"{SOURCES}/Map3DBeside.swift\n")


class CheckoutTests(unittest.TestCase):
    """The names the script relies on are still there in this checkout."""

    def test_the_lists_and_their_guards(self):
        scope = {"__name__": "affected_tests"}
        exec(compile(SCRIPT.read_text(encoding="utf-8"), str(SCRIPT), "exec"), scope)
        classes = set()
        for file in (CHECKOUT / "Tests").glob("*/*.swift"):
            classes |= set(re.findall(r"^final class (\w+)", file.read_text(encoding="utf-8"), re.M))
        self.assertEqual(len(scope["ADDED_LISTS"]), 3)
        for path, added in scope["ADDED_LISTS"].items():
            parts = scope["split_list"]((CHECKOUT / path).read_text(encoding="utf-8"), added.opening)
            self.assertIsNotNone(parts, path)
            for line in parts[1]:
                self.assertTrue(scope["LIST_ENTRY"].match(line) or line.strip().startswith("//"), f"{path}: {line}")
            self.assertLessEqual(set(added.guards), classes, path)


if __name__ == "__main__":
    unittest.main()
