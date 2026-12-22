#!/usr/bin/env python3
"""Unit tests for the 3-build retention Cleanup block in testflight-local.sh (Decision 1799).

Extracts and runs the exact inline `python3 -I` Cleanup block from
`tools/release/testflight-local.sh` against temporary directories so the test
always verifies the real script without drift.
"""

import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

SCRIPT_PATH = pathlib.Path(__file__).resolve().parent / "testflight-local.sh"


def extract_cleanup_python() -> str:
    text = SCRIPT_PATH.read_text(encoding="utf-8")
    match = re.search(
        r'step "Cleanup".*?python3 -I - "\$HOME/RailwayTestFlight" <<\'PY\'\n(.*?)\nPY\n',
        text,
        flags=re.DOTALL,
    )
    if not match:
        raise AssertionError(f"Could not find Cleanup python3 -I block in {SCRIPT_PATH}")
    return match.group(1)


def run_cleanup(root: pathlib.Path) -> subprocess.CompletedProcess:
    code = extract_cleanup_python()
    return subprocess.run(
        [sys.executable, "-I", "-", str(root)],
        input=code,
        text=True,
        capture_output=True,
        check=True,
    )


def make_build_dir(root: pathlib.Path, build: str, *, with_archive: bool = True) -> pathlib.Path:
    bdir = root / build
    bdir.mkdir(parents=True, exist_ok=True)
    (bdir / "archive.log").write_text(f"log for {build}\n", encoding="utf-8")
    (bdir / "whats-new.txt").write_text(f"whats new {build}\n", encoding="utf-8")
    if with_archive:
        arc = bdir / "RailwayGame.xcarchive"
        dsyms = arc / "dSYMs" / "RailwayGame.app.dSYM"
        dsyms.mkdir(parents=True, exist_ok=True)
        (dsyms / "dwarf").write_text(f"dsym-{build}", encoding="utf-8")
        (arc / "Info.plist").write_text(f"<plist>{build}</plist>", encoding="utf-8")
        app = arc / "Products" / "Applications" / "RailwayGame.app"
        app.mkdir(parents=True, exist_ok=True)
        (app / "RailwayGame").write_bytes(b"binary")
    return bdir


class TestFlightLocalCleanupTests(unittest.TestCase):
    def test_retains_newest_three_builds_and_evicts_fourth_and_older(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            for build in ["172", "173", "174", "174.1", "175", "176", "177"]:
                make_build_dir(root, build)

            # Top-level files: metadata, old logs/inputs/whats-new, kept logs/whats-new, future staged, unrelated.
            (root / "last-release.json").write_text('{"build":"177","commit":"abc"}\n', encoding="utf-8")
            (root / "172-release.log").write_text("old", encoding="utf-8")
            (root / "173-archive.log").write_text("old", encoding="utf-8")
            (root / "174-input").write_text("old input file", encoding="utf-8")
            (root / "174.1-input").mkdir()
            (root / "174.1-input" / "note.txt").write_text("old input dir", encoding="utf-8")
            (root / "174.1-release.log").write_text("old dotted", encoding="utf-8")
            (root / "whats-new-173.txt").write_text("old notes", encoding="utf-8")
            (root / "whats-new-174.1.txt").write_text("old dotted notes", encoding="utf-8")

            (root / "175-release.log").write_text("keep 175", encoding="utf-8")
            (root / "176-release.log").write_text("keep 176", encoding="utf-8")
            (root / "177-release.log").write_text("keep 177", encoding="utf-8")
            (root / "whats-new-175.txt").write_text("keep 175 notes", encoding="utf-8")
            (root / "whats-new-177.txt").write_text("keep 177 notes", encoding="utf-8")
            (root / "whats-new-178.txt").write_text("pre-staged next build", encoding="utf-8")
            (root / "notes-draft.log").write_text("unrelated", encoding="utf-8")
            (root / "misc-dir").mkdir()

            run_cleanup(root)

            # Newest 2 builds keep full .xcarchive.
            for build in ["177", "176"]:
                self.assertTrue((root / build / "RailwayGame.xcarchive").is_dir(), build)
                self.assertTrue((root / build / "archive.log").is_file(), build)

            # 3rd newest build (175) keeps dSYMs/, archive-Info.plist and logs, but .xcarchive is removed.
            self.assertTrue((root / "175").is_dir())
            self.assertFalse((root / "175" / "RailwayGame.xcarchive").exists())
            self.assertTrue((root / "175" / "dSYMs" / "RailwayGame.app.dSYM" / "dwarf").is_file())
            self.assertTrue((root / "175" / "archive-Info.plist").is_file())
            self.assertTrue((root / "175" / "archive.log").is_file())
            self.assertTrue((root / "175" / "whats-new.txt").is_file())

            # 4th oldest and beyond are completely removed.
            for build in ["174.1", "174", "173", "172"]:
                self.assertFalse((root / build).exists(), f"{build} should be deleted")

            # Old build-specific top-level artifacts are removed.
            for gone in [
                "172-release.log",
                "173-archive.log",
                "174-input",
                "174.1-input",
                "174.1-release.log",
                "whats-new-173.txt",
                "whats-new-174.1.txt",
            ]:
                self.assertFalse((root / gone).exists(), f"{gone} should be deleted")

            # Metadata, newest 3 builds' top-level files, pre-staged newer notes, and unrelated entries stay.
            for kept in [
                "last-release.json",
                "175-release.log",
                "176-release.log",
                "177-release.log",
                "whats-new-175.txt",
                "whats-new-177.txt",
                "whats-new-178.txt",
                "notes-draft.log",
                "misc-dir",
            ]:
                self.assertTrue((root / kept).exists(), f"{kept} should be preserved")

    def test_fewer_than_three_builds_keeps_everything(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            make_build_dir(root, "176")
            make_build_dir(root, "177")
            (root / "last-release.json").write_text('{"build":"177"}\n', encoding="utf-8")

            run_cleanup(root)

            self.assertTrue((root / "176" / "RailwayGame.xcarchive").is_dir())
            self.assertTrue((root / "177" / "RailwayGame.xcarchive").is_dir())
            self.assertTrue((root / "last-release.json").is_file())

    def test_exactly_three_builds_cleans_orphaned_older_logs_and_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            make_build_dir(root, "175")
            make_build_dir(root, "176")
            make_build_dir(root, "177")
            (root / "170-release.log").write_text("orphan old log", encoding="utf-8")
            (root / "170-input").write_text("orphan old input", encoding="utf-8")
            (root / "whats-new-170.txt").write_text("orphan old notes", encoding="utf-8")
            (root / "175-release.log").write_text("kept 3rd log", encoding="utf-8")
            (root / "last-release.json").write_text('{"build":"177"}\n', encoding="utf-8")

            run_cleanup(root)
            # Re-running cleanup a second time must be idempotent.
            run_cleanup(root)

            self.assertFalse((root / "170-release.log").exists())
            self.assertFalse((root / "170-input").exists())
            self.assertFalse((root / "whats-new-170.txt").exists())
            self.assertTrue((root / "175-release.log").is_file())
            self.assertTrue((root / "175" / "dSYMs" / "RailwayGame.app.dSYM" / "dwarf").is_file())
            self.assertFalse((root / "175" / "RailwayGame.xcarchive").exists())
            self.assertTrue((root / "176" / "RailwayGame.xcarchive").is_dir())
            self.assertTrue((root / "177" / "RailwayGame.xcarchive").is_dir())
            self.assertTrue((root / "last-release.json").is_file())

    def test_third_build_with_preexisting_dsyms_still_removes_xcarchive(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            make_build_dir(root, "175")
            (root / "175" / "dSYMs").mkdir()
            (root / "175" / "dSYMs" / "existing.txt").write_text("kept", encoding="utf-8")
            make_build_dir(root, "176")
            make_build_dir(root, "177")

            run_cleanup(root)

            self.assertFalse((root / "175" / "RailwayGame.xcarchive").exists())
            self.assertTrue((root / "175" / "dSYMs" / "existing.txt").is_file())


if __name__ == "__main__":
    unittest.main(verbosity=2)
