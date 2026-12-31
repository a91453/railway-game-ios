"""A changed mesh pack counts as its enum's Swift file does (decision 2367) in
affected-tests.py and lessons-link.yml; ui-gate.py's cases are in its own
--selftest."""
import os
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
AFFECTED = os.path.join(ROOT, ".github", "scripts", "affected-tests.py")
LESSONS = os.path.join(ROOT, ".github", "workflows", "lessons-link.yml")
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "meshpack-tools.yml")

MESH = "Sources/Map3DMeshData/Map3DTowerMesh.swift"
PACK = "Sources/Map3DMeshData/Packs/Map3DTowerMesh.m3mp"
TREE = {
    MESH: "public enum Map3DTowerMesh {\n    public static let encoded: [String: String] = [:]\n}\n",
    PACK: "M3MP",
    "Sources/Map3DMeshData/Packs/Map3DNobodyMesh.m3mp": "M3MP",
    "Sources/Map3DMeshData/Map3DMeshPack.swift": 'public struct Map3DMeshPack {\n    let folder = "Packs"\n}\n',
    "Sources/GamePresentation/Map3DTower.swift":
        "enum Map3DTower {}\n\nextension Map3DTower {\n"
        "    static var encoded: [String: String] { Map3DMeshData.Map3DTowerMesh.encoded }\n}\n",
    "Tests/GamePresentationTests/Map3DTowerTests.swift":
        "final class Map3DTowerTests: XCTestCase {\n    func testTower() { _ = Map3DTower.encoded }\n}\n",
    "Tests/GamePresentationTests/Map3DMeshPackTests.swift":
        "final class Map3DMeshPackTests: XCTestCase {\n    func testPack() { _ = Map3DMeshPack.self }\n}\n",
    "Tests/GamePresentationTests/BigTests.swift":
        "final class BigTests: XCTestCase {\n    func testBig() {}\n}\n",
}


class AffectedTests(unittest.TestCase):
    def selected(self, path, **changes):
        """The tests the changed path selects, or None for the broad tier."""
        files = {**TREE, **changes.get("files", {})}
        with tempfile.TemporaryDirectory() as tree:
            for name, text in files.items():
                if text is not None:
                    os.makedirs(os.path.dirname(os.path.join(tree, name)), exist_ok=True)
                    with open(os.path.join(tree, name), "w", encoding="utf-8") as file:
                        file.write(text)
            run = subprocess.run([sys.executable, "-I", "-B", AFFECTED], cwd=tree, input=path + "\n", text=True,
                                 capture_output=True, env={**os.environ, "BROAD_TIER": "full",
                                                           "CLASS_WEIGHTS": "BigTests:2000"})
        if run.returncode == 3:
            return None
        self.assertEqual(run.returncode, 0, run.stderr)
        return re.search(r"^tests=(.*)$", run.stdout, re.MULTILINE).group(1).split()

    def test_a_pack_selects_what_its_swift_file_does(self):
        self.assertEqual(self.selected(MESH), ["Map3DTowerTests"])
        self.assertEqual(self.selected(PACK), ["Map3DTowerTests"])

    def test_a_pack_whose_swift_file_is_gone(self):
        reader = ('enum Map3DTower {}\n\nextension Map3DTower {\n'
                  '    static let pack = Map3DMeshPack.named("Map3DTowerMesh")\n}\n')
        self.assertEqual(self.selected(PACK, files={MESH: None, "Sources/GamePresentation/Map3DTower.swift": reader}),
                         ["Map3DTowerTests"])

    def test_a_pack_nobody_names_or_that_is_deleted_runs_the_broad_tier(self):
        self.assertIsNone(self.selected("Sources/Map3DMeshData/Packs/Map3DNobodyMesh.m3mp"))
        self.assertIsNone(self.selected(PACK, files={PACK: None}))


class LessonsLinkTests(unittest.TestCase):
    def passes(self, *files, body=""):
        with open(LESSONS, encoding="utf-8") as file:
            script = textwrap.dedent(re.search(r"<<'PY'\n(.*?)\n +PY\n", file.read(), re.DOTALL).group(1))
        with tempfile.TemporaryDirectory() as folder:
            listing = os.path.join(folder, "files.tsv")
            with open(listing, "w", encoding="utf-8") as file:
                file.writelines(f"{status}\t{path}\n" for status, path in files)
            run = subprocess.run([sys.executable, "-I", "-", listing], input=script, text=True, capture_output=True,
                                 env={**os.environ, "BODY": body})
        self.assertIn(run.returncode, (0, 1), run.stderr)
        self.assertEqual(run.stderr, "")
        return run.returncode == 0

    def test_a_new_model_names_its_lessons(self):
        for path in (MESH, PACK):
            self.assertFalse(self.passes(("added", path)), path)
            self.assertTrue(self.passes(("added", path), body="經驗：只是修正，沒有新模型"), path)
            self.assertTrue(self.passes(("modified", path)), path)
            self.assertTrue(self.passes(("removed", path)), path)
        self.assertFalse(self.passes(("added", MESH), ("added", PACK)))

    def test_moving_meshes_to_a_pack_brings_no_model(self):
        for status in ("modified", "removed"):
            self.assertTrue(self.passes((status, MESH), ("added", PACK)), status)
        self.assertFalse(self.passes(("removed", MESH), ("added", PACK.replace("Tower", "Fort"))))


class MeshpackWorkflowTests(unittest.TestCase):
    """Decision 2465 (P3-3): meshpack-tools.yml watches every tool and input
    exercised by tools/meshpack tests, identically on pull_request and push."""

    def workflow_paths(self):
        with open(WORKFLOW, encoding="utf-8") as file:
            text = file.read()
        pr = re.search(r"pull_request:\n    paths:\n((?:      - [^\n]+\n)+)", text)
        push = re.search(r"push:\n    branches: \[main\]\n    paths:\n((?:      - [^\n]+\n)+)", text)
        self.assertIsNotNone(pr)
        self.assertIsNotNone(push)
        return (
            re.findall(r'      - "([^"]+)"', pr.group(1)),
            re.findall(r'      - "([^"]+)"', push.group(1)),
        )

    def test_pull_request_and_push_paths_match_and_exist(self):
        pr_paths, push_paths = self.workflow_paths()
        self.assertEqual(pr_paths, push_paths)
        self.assertEqual(len(pr_paths), len(set(pr_paths)), "duplicate path in meshpack-tools.yml")
        for path in pr_paths:
            if not path.endswith("/**"):
                self.assertTrue(os.path.isfile(os.path.join(ROOT, path)), f"missing file in meshpack-tools.yml: {path}")

    def test_every_tool_tested_under_meshpack_triggers_workflow(self):
        pr_paths, _ = self.workflow_paths()
        covered = set(pr_paths)
        required = {
            "tools/meshpack/**",
            "Sources/Map3DMeshData/**",
            "Sources/GamePresentation/Map3DFukuokaTower.swift",
            "tools/train-models/glb_to_swift.py",
            "tools/landmarks/glb_to_swift.py",
            "tools/landmarks/ground_plate.py",
            "tools/landmarks/storey_glb_to_swift.py",
            "tools/landmarks/drop_parts.py",
            "tools/landmarks/ocean_park_wheel_far.py",
            "tools/rail-depots/depot_kit_check.py",
            "tools/jp-plateau/audit_lod1_footprints.py",
            "tools/landmark-survey/style_audit.py",
            "Android/cutaway/pack_station_mesh.py",
            "Android/sleigh/pack_sleigh_mesh.py",
            "Android/street/pack_street_vehicles.py",
            "Android/street/buses.bin",
            ".github/scripts/affected-tests.py",
            ".github/workflows/lessons-link.yml",
            ".github/workflows/meshpack-tools.yml",
        }
        self.assertEqual(required - covered, set())


if __name__ == "__main__":
    unittest.main()
