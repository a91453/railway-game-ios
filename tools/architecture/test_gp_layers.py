#!/usr/bin/env python3
"""Unit and repository tests for tools/architecture/gp_layers.py (decision 2494).

    python3 -I -m unittest discover -s tools/architecture -p 'test_*.py' -v
"""

from __future__ import annotations

import contextlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import gp_layers  # noqa: E402

REPO_ROOT = Path(HERE).resolve().parents[1]


class StripSwiftTests(unittest.TestCase):
    def test_strips_line_comments_and_nested_block_comments(self) -> None:
        source = (
            "// FakeType in line comment\n"
            "/* outer CommentType\n"
            "   /* nested InnerType \"not a string */\n"
            "   still outer StillCommentType */\n"
            "public struct RealType {}\n"
        )
        stripped, balanced = gp_layers.strip_swift_comments_and_strings(source)
        self.assertTrue(balanced)
        idents = gp_layers.extract_identifiers(stripped)
        self.assertIn("RealType", idents)
        self.assertNotIn("FakeType", idents)
        self.assertNotIn("CommentType", idents)
        self.assertNotIn("InnerType", idents)
        self.assertNotIn("StillCommentType", idents)

    def test_strips_string_literals_but_keeps_interpolation_identifiers(self) -> None:
        source = (
            'let a = "StringOnlyType // not comment /* not comment"\n'
            r'let b = "prefix \(InterpType.render(ArgType(1))) suffix"' + "\n"
            r'let c = "nested \(flag ? "NestedStrType" : "\(DeepInterpType.value)")"' + "\n"
            'let d = #"""\n'
            "RawStringType \\(NotRawInterp)\n"
            "RawInterp: \\#(RawInterpType.name)\n"
            '"""#\n'
            'let e = "escaped quote \\"AfterEscapeType\\" end"\n'
        )
        stripped, balanced = gp_layers.strip_swift_comments_and_strings(source)
        self.assertTrue(balanced)
        idents = gp_layers.extract_identifiers(stripped)

        for expected in ("InterpType", "ArgType", "DeepInterpType", "RawInterpType", "flag"):
            self.assertIn(expected, idents)
        for excluded in (
            "StringOnlyType",
            "NestedStrType",
            "RawStringType",
            "NotRawInterp",
            "AfterEscapeType",
        ):
            self.assertNotIn(excluded, idents)

    def test_extracts_top_level_declarations_and_skips_private_and_nested(self) -> None:
        source = (
            "public struct PublicStruct { struct NestedStruct {} }\n"
            "final class PublicClass {}\n"
            "enum InternalEnum { case alpha }\n"
            "protocol PublicProto: Sendable, class {}\n"
            "actor SharedActor {}\n"
            "public typealias AliasType = Int\n"
            "func topFunc(_ x: Int) -> Int { let localVar = 1; return localVar }\n"
            "public let topLet: Int\n"
            "struct AfterTypedLet {}\n"
            "public private(set) var readableVar = 0\n"
            "private let hiddenLet = 1\n"
            "fileprivate func hiddenFunc() {}\n"
            "private extension PublicStruct { func extMember() {} }\n"
            "struct AfterPrivateExt {}\n"
        )
        stripped, balanced = gp_layers.strip_swift_comments_and_strings(source)
        self.assertTrue(balanced)
        decls = gp_layers.extract_top_level_declarations(stripped)
        self.assertEqual(
            decls,
            {
                "PublicStruct",
                "PublicClass",
                "InternalEnum",
                "PublicProto",
                "SharedActor",
                "AliasType",
                "topFunc",
                "topLet",
                "AfterTypedLet",
                "readableVar",
                "AfterPrivateExt",
            },
        )


class GraphAlgorithmTests(unittest.TestCase):
    def test_tarjan_scc_and_closure_pure_leaf(self) -> None:
        adj = {"leaf.swift": set(), "user.swift": {"leaf.swift"}}
        sccs = gp_layers.tarjan_scc(adj)
        self.assertEqual(sccs, [["leaf.swift"], ["user.swift"]])
        self.assertEqual(gp_layers.outgoing_transitive_closure(adj, {"leaf.swift"}), [])
        self.assertEqual(gp_layers.outgoing_transitive_closure(adj, {"user.swift"}), ["leaf.swift"])

    def test_tarjan_scc_and_closure_two_node_cycle(self) -> None:
        adj = {
            "a.swift": {"b.swift"},
            "b.swift": {"a.swift"},
            "caller.swift": {"a.swift"},
        }
        sccs = gp_layers.tarjan_scc(adj)
        self.assertEqual(sccs, [["a.swift", "b.swift"], ["caller.swift"]])
        self.assertEqual(
            gp_layers.outgoing_transitive_closure(adj, {"a.swift", "b.swift"}),
            [],
        )
        self.assertEqual(
            gp_layers.outgoing_transitive_closure(adj, {"caller.swift"}),
            ["a.swift", "b.swift"],
        )

    def test_tarjan_scc_and_closure_layered_dag(self) -> None:
        adj = {
            "l0_base.swift": set(),
            "l1_mid_a.swift": {"l0_base.swift"},
            "l1_mid_b.swift": {"l0_base.swift"},
            "l2_top.swift": {"l1_mid_a.swift", "l1_mid_b.swift"},
        }
        sccs = gp_layers.tarjan_scc(adj)
        self.assertEqual(len(sccs), 4)
        self.assertTrue(all(len(c) == 1 for c in sccs))
        self.assertEqual(
            gp_layers.outgoing_transitive_closure(adj, {"l2_top.swift"}),
            ["l0_base.swift", "l1_mid_a.swift", "l1_mid_b.swift"],
        )
        self.assertEqual(
            gp_layers.outgoing_transitive_closure(adj, {"l1_mid_a.swift"}),
            ["l0_base.swift"],
        )
        self.assertEqual(
            gp_layers.outgoing_transitive_closure(adj, {"l0_base.swift"}),
            [],
        )


class ClassificationTests(unittest.TestCase):
    def test_classifies_every_functional_group_and_landmark_infra(self) -> None:
        cases = [
            ("DisplayLanguage.swift", "public enum DisplayLanguage {}", "GameText"),
            ("Translations/DisplayLanguage.swift", "public enum DisplayLanguage {}", "GameText"),
            ("Translations/Japanese_A_C.swift", "extension TranslationTable {}", "GameText"),
            ("WhatsNew.swift", "public enum WhatsNew {}", "GameWhatsNew"),
            ("CabAnnouncer.swift", "public enum CabAnnouncerMode {}", "CabAnnouncer"),
            ("CabChime.swift", "public enum CabChimePreset {}", "CabAnnouncer"),
            ("CabStationAudioLibrary.swift", "public enum CabStationAudioLibrary {}", "CabAnnouncer"),
            ("CablewayCabins.swift", "public enum CablewayCabins {}", "Other"),
            ("AndroidScene3DPack.swift", "public enum AndroidScene3DPack {}", "AndroidScene3D"),
            (
                "Map3DFukuokaTower.swift",
                "enum Map3DFukuokaTower { static let registration = Map3DLandmarkRegistration(id: ) }",
                "Map3DLandmarks",
            ),
            (
                "Map3DKit/Map3DLandmarkRegistry.swift",
                "public final class Map3DLandmarkRegistration { func make() { Map3DLandmarkRegistration() } }",
                "Map3DKit",
            ),
            (
                "Map3DLandmarkRegistryList.swift",
                "extension Map3DLandmarkRegistry { static let one = Map3DLandmarkRegistration() }",
                "Map3DOther",
            ),
            (
                "TaiwanOverlayPackLoader.swift",
                "func load() { return Map3DLandmarkRegistration() }",
                "Other",
            ),
            ("Map3DScene.swift", "public struct Map3DScene {}", "Map3DScene"),
            ("Map3DSceneRebuild.swift", "extension Map3DScene {}", "Map3DScene"),
            ("Map3DSceneryProps.swift", "enum Map3DSceneryProps {}", "Map3DOther"),
            ("Map3DKit/Map3DPalette.swift", "public enum Map3DPalette {}", "Map3DKit"),
            ("Map3DKitExports.swift", "@_exported import Map3DKit", "Map3DOther"),
            ("RealLineAcquisition.swift", "public enum RealLineAcquisition {}", "RealLine"),
            ("BuildToolbar.swift", "public enum BuildToolbar {}", "UI"),
            ("StationLayout.swift", "public enum StationLayout {}", "Other"),
            ("GameSession.swift", "public final class GameSession {}", "Other"),
        ]
        seen_groups: set[str] = set()
        for rel, code, expected in cases:
            actual = gp_layers.classify_file(rel, code)
            self.assertEqual(actual, expected, f"misclassified {rel}")
            seen_groups.add(actual)
        self.assertEqual(seen_groups, set(gp_layers.GROUP_ORDER))


class SyntheticRepoGuardTests(unittest.TestCase):
    def _write_files(self, root: Path, files: dict[str, str]) -> None:
        for rel, content in files.items():
            path = root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")

    def test_guard_passes_for_clean_leaf_and_whats_new_and_ignores_whats_new_next(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_files(
                root,
                {
                    "Sources/GamePresentation/DisplayLanguage.swift": (
                        "public enum DisplayLanguage {\n"
                        "    func translate() -> String { TranslationTable.lookup() }\n"
                        "}\n"
                    ),
                    "Sources/GamePresentation/Translations/TranslationTable.swift": (
                        "public struct TranslationTable {\n"
                        "    static func lookup() -> String { \"\" }\n"
                        "    var lang: DisplayLanguage?\n"
                        "}\n"
                    ),
                    "Sources/GamePresentation/WhatsNew.swift": (
                        "// Mentions UpperService only in comment\n"
                        "public enum WhatsNew {\n"
                        "    static let note = \"UpperService in string\"\n"
                        "    static func text(_ l: DisplayLanguage) -> String { l.translate() }\n"
                        "}\n"
                    ),
                    "Sources/GamePresentation/WhatsNewNext/new/ignored.swift": (
                        "let broken = UpperService()\n"
                    ),
                    "Sources/GamePresentation/UpperService.swift": (
                        "public struct UpperService { let lang: DisplayLanguage }\n"
                    ),
                    ".github/workflows/ci.yml": "path: Sources/GamePresentation/Translations\n",
                    "tools/translations/extract.py": "TARGET = 'DisplayLanguage.swift'\n",
                    "tools/architecture/gp_layers.py": "IGNORE = 'WhatsNew.swift'\n",
                    "Tests/ExampleTests.swift": "let ref = \"AndroidScene3D\"\n",
                },
            )
            report = gp_layers.analyze_repository(root)
            self.assertTrue(report["checks"]["passed"], report["checks"]["violations"])
            self.assertEqual(report["summary"]["total_files"], 4)
            self.assertEqual(report["leaf_candidates"]["GameText"]["transitive_outgoing_files"], [])
            self.assertEqual(
                report["leaf_candidates"]["GameWhatsNew"]["non_game_text_transitive_outgoing_files"],
                [],
            )
            # Path coupling excludes tools/architecture/
            self.assertEqual(report["path_coupling"]["totals"]["Sources/GamePresentation/Translations"], 1)
            self.assertEqual(report["path_coupling"]["totals"]["DisplayLanguage.swift"], 1)
            self.assertEqual(report["path_coupling"]["totals"]["WhatsNew.swift"], 0)
            self.assertEqual(report["path_coupling"]["totals"]["AndroidScene3D"], 1)

    def test_guard_fails_when_game_text_or_whats_new_regresses(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_files(
                root,
                {
                    "Sources/GamePresentation/DisplayLanguage.swift": (
                        'public enum DisplayLanguage { let bad = "\\(UpperService.tag)" }\n'
                    ),
                    "Sources/GamePresentation/WhatsNew.swift": (
                        "public enum WhatsNew { let bad = UpperService.tag }\n"
                    ),
                    "Sources/GamePresentation/UpperService.swift": (
                        "public enum UpperService { static let tag = 1 }\n"
                    ),
                },
            )
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                # Default CLI mode (no explicit mode flag) runs --check.
                code = gp_layers.main(["--root", str(root)])
            self.assertEqual(code, 1)
            self.assertIn("[GameText]", err.getvalue())
            self.assertIn("[GameWhatsNew]", err.getvalue())
            self.assertIn("UpperService", err.getvalue())

    def test_guard_accepts_display_language_beside_the_translation_tables(self) -> None:
        # Decision 2483, option A2: DisplayLanguage.swift moved into Translations/.
        table = "public struct TranslationTable { var lang: DisplayLanguage? }\n"
        files = {
            "Sources/GamePresentation/Translations/DisplayLanguage.swift": (
                "public enum DisplayLanguage { static let table = TranslationTable() }\n"
            ),
            "Sources/GamePresentation/Translations/TranslationTable.swift": table,
            "Sources/GamePresentation/WhatsNew.swift": (
                "public enum WhatsNew { static func text(_ l: DisplayLanguage) {} }\n"
            ),
            "Sources/GamePresentation/UpperService.swift": "public enum UpperService {}\n",
        }
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_files(root, files)
            checks = gp_layers.analyze_repository(root, include_path_coupling=False)["checks"]
            self.assertTrue(checks["passed"], checks["violations"])
            self.assertTrue(checks["game_text_outgoing_zero"])

            # Moved, it is guarded as strictly as before.
            self._write_files(root, {
                "Sources/GamePresentation/Translations/DisplayLanguage.swift": (
                    "public enum DisplayLanguage { let bad = UpperService.self }\n"
                ),
            })
            checks = gp_layers.analyze_repository(root, include_path_coupling=False)["checks"]
            self.assertFalse(checks["game_text_outgoing_zero"])
            self.assertIn(
                "[GameText] forbidden outgoing dependency: "
                "Translations/DisplayLanguage.swift -> UpperService.swift (UpperService)",
                checks["violations"],
            )

        # In neither place, it is missing.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_files(root, {
                path: text for path, text in files.items() if not path.endswith("/DisplayLanguage.swift")
            })
            checks = gp_layers.analyze_repository(root, include_path_coupling=False)["checks"]
            self.assertFalse(checks["game_text_outgoing_zero"])
            self.assertIn("[GameText] DisplayLanguage.swift missing from GameText group", checks["violations"])


class Map3DKitGuardTests(unittest.TestCase):
    """Decision 2508: the Map3DKit module reaches nothing in GamePresentation outside its folder."""

    CLEAN = {
        "Translations/DisplayLanguage.swift": "public enum DisplayLanguage {}\n",
        "WhatsNew.swift": "public enum WhatsNew {}\n",
        "Map3DKit/Map3DGeometry.swift": "public struct Map3DPoint {}\n",
        "Map3DKit/Map3DPalette.swift": "// not ``DisplayLanguage``\nenum Map3DPalette { static let ground = Map3DPoint() }\n",
        "Map3DKit/Map3DLandmarkParts.swift": "import Foundation\nstruct Map3DLandmarkTerrace {}\n",
        "Map3DKit/Map3DLandmarkRegistry.swift": (
            "import Foundation\nimport Map3DMeshData\n"
            "final class Map3DLandmarkRegistration { let t: Map3DLandmarkTerrace; let p: Map3DPoint }\n"
        ),
        "Map3DScene.swift": "struct Map3DScene { let p: Map3DPoint; let c = Map3DPalette.ground }\n",
    }
    MANIFEST = (
        '.target(name: "GameText", path: "Sources/GamePresentation/Translations"),\n'
        ".target(\n"
        '    name: "Map3DKit",\n'
        '    dependencies: ["Map3DMeshData"], // not "GameText"\n'
        '    path: "Sources/GamePresentation/Map3DKit"\n'
        "),\n"
        '.target(name: "GamePresentation", dependencies: ["GameText", "Map3DKit"]),\n'
    )

    def _report(self, changes: dict[str, str | None], manifest: str | None = MANIFEST) -> dict:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            if manifest is not None:
                (root / "Package.swift").write_text(manifest, encoding="utf-8")
            for rel, content in {**self.CLEAN, **changes}.items():
                if content is None:
                    continue
                path = root / "Sources/GamePresentation" / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content, encoding="utf-8")
            return gp_layers.analyze_repository(root, include_path_coupling=False)

    def _assert_violation(self, report: dict, expected: str) -> None:
        self.assertFalse(report["checks"]["passed"])
        self.assertFalse(report["checks"]["map3d_kit_closed"])
        self.assertIn(expected, report["checks"]["violations"])

    def test_passes_for_a_module_that_reaches_only_itself(self) -> None:
        report = self._report({})
        self.assertTrue(report["checks"]["passed"], report["checks"]["violations"])
        self.assertTrue(report["checks"]["map3d_kit_closed"])
        kit = report["map3d_kit"]
        self.assertEqual(sorted(kit["files"]), sorted(gp_layers.MAP3D_KIT_FILES))
        self.assertEqual(kit["outside_transitive_outgoing_files"], [])
        self.assertEqual(kit["files"]["Map3DKit/Map3DGeometry.swift"]["in_degree"], 3)
        self.assertEqual(kit["files"]["Map3DKit/Map3DGeometry.swift"]["direct_outgoing_files"], [])
        self.assertEqual(kit["files"]["Map3DKit/Map3DLandmarkRegistry.swift"]["imports"], ["Foundation", "Map3DMeshData"])
        self.assertEqual(report["groups"]["Map3DKit"]["files"], 4)

    def test_fails_when_a_file_names_an_upper_file(self) -> None:
        report = self._report({"Map3DKit/Map3DGeometry.swift": "public struct Map3DPoint { let s: Map3DScene }\n"})
        self._assert_violation(
            report,
            "[Map3DKit] forbidden outgoing dependency: Map3DKit/Map3DGeometry.swift -> Map3DScene.swift (Map3DScene)",
        )
        self.assertIn("Map3DScene.swift", report["map3d_kit"]["outside_transitive_outgoing_files"])

    def test_fails_when_a_new_file_of_the_module_names_even_a_leaf(self) -> None:
        # GameText is no dependency of the target; neither is a file that references nothing.
        report = self._report({"Map3DKit/Map3DNew.swift": "struct Map3DNew { let l: DisplayLanguage }\n"})
        self._assert_violation(
            report,
            "[Map3DKit] forbidden outgoing dependency: "
            "Map3DKit/Map3DNew.swift -> Translations/DisplayLanguage.swift (DisplayLanguage)",
        )

    def test_fails_when_a_file_imports_another_module(self) -> None:
        for line in ("import GameCore", "@testable import GameCore", "public import struct GameCore.Money"):
            report = self._report({"Map3DKit/Map3DGeometry.swift": f"{line}\npublic struct Map3DPoint {{}}\n"})
            self._assert_violation(report, "[Map3DKit] forbidden import: Map3DKit/Map3DGeometry.swift imports GameCore")

    def test_fails_when_a_file_is_missing_or_moved_back(self) -> None:
        missing = "[Map3DKit] files missing: ['Map3DKit/Map3DPalette.swift']"
        self._assert_violation(self._report({"Map3DKit/Map3DPalette.swift": None}), missing)
        moved = {"Map3DKit/Map3DPalette.swift": None, "Map3DPalette.swift": self.CLEAN["Map3DKit/Map3DPalette.swift"]}
        self._assert_violation(self._report(moved), missing)

    def test_fails_when_the_manifest_changes_the_target(self) -> None:
        for old, new, expected in (
            ('["Map3DMeshData"]', '["Map3DMeshData", "GameCore"]', "[Map3DKit] forbidden target dependency in Package.swift: GameCore"),
            ('name: "Map3DKit",', 'name: "Other",', "[Map3DKit] Package.swift has no Map3DKit target"),
            ("GamePresentation/Map3DKit", "Map3DKit", "[Map3DKit] the target's path is not Sources/GamePresentation/Map3DKit"),
        ):
            self._assert_violation(self._report({}, self.MANIFEST.replace(old, new)), expected)


class RealRepositoryTests(unittest.TestCase):
    def test_real_repo_json_determinism_and_check_invariants(self) -> None:
        out1 = io.StringIO()
        with contextlib.redirect_stdout(out1):
            rc1 = gp_layers.main(["--json", "--root", str(REPO_ROOT)])
        self.assertEqual(rc1, 0)
        json_text_1 = out1.getvalue()

        out2 = io.StringIO()
        with contextlib.redirect_stdout(out2):
            rc2 = gp_layers.main(["--json", "--root", str(REPO_ROOT)])
        self.assertEqual(rc2, 0)
        json_text_2 = out2.getvalue()

        # Byte-for-byte deterministic JSON output across repeated runs.
        self.assertEqual(json_text_1, json_text_2)

        report = json.loads(json_text_1)
        checks = report["checks"]
        self.assertTrue(checks["passed"], checks["violations"])
        self.assertTrue(checks["coverage_complete"])
        self.assertTrue(checks["game_text_outgoing_zero"])
        self.assertTrue(checks["whats_new_non_game_text_outgoing_zero"])

        gt = report["leaf_candidates"]["GameText"]
        wn = report["leaf_candidates"]["GameWhatsNew"]
        self.assertEqual(gt["direct_outgoing_files"], [])
        self.assertEqual(gt["transitive_outgoing_files"], [])
        self.assertEqual(wn["non_game_text_direct_outgoing_files"], [])
        self.assertEqual(wn["non_game_text_transitive_outgoing_files"], [])

        # Decision 2508: the Map3DKit module is closed, and in no cycle.
        self.assertTrue(checks["map3d_kit_closed"])
        kit = report["map3d_kit"]
        self.assertLessEqual(set(gp_layers.MAP3D_KIT_FILES), set(kit["files"]))
        self.assertEqual(kit["outside_transitive_outgoing_files"], [])
        for name, info in kit["files"].items():
            self.assertEqual(info["scc_size"], 1, name)

        # Confirm 100% file coverage across the functional groups.
        total_files = report["summary"]["total_files"]
        self.assertGreater(total_files, 1500)
        grouped_files = sum(g["files"] for g in report["groups"].values())
        self.assertEqual(grouped_files, total_files)

        # Confirm --summary renders cleanly without error.
        summary_text = gp_layers.format_summary(report)
        self.assertIn("Guard status: PASS", summary_text)
        self.assertIn("Map3DKit Module", summary_text)

    def test_real_repo_cli_check_mode_passes(self) -> None:
        out = io.StringIO()
        err = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = gp_layers.main(["--check", "--root", str(REPO_ROOT)])
        self.assertEqual(rc, 0, err.getvalue())
        self.assertIn("OK:", out.getvalue())
        self.assertIn("GameText_out=0", out.getvalue())
        self.assertIn("WhatsNew_non_GameText_out=0", out.getvalue())
        self.assertIn("Map3DKit_out=0", out.getvalue())


if __name__ == "__main__":
    unittest.main()
