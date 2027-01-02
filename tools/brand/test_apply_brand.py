#!/usr/bin/env python3
"""Tests of apply_brand.py's iosBundleId (decision 2555), with made-up brands only.

Each test runs the real script on a copy of the files it writes, in a throwaway
git repository. The Android half is tested by ClosedBetaPreflightTest.

  python3 -I -m unittest discover -s tools/brand
"""

import json
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCRIPT = "tools/brand/apply_brand.py"
README = "tools/brand/README.md"
NEUTRAL = "io.github.a91453.RailwayGame"
FAKE = "com.example.railwaygame"
BRAND = {"english": "Rail Test", "chinese": "測試鐵道", "saveExtension": "railtest"}
GAME_BRAND = "RailwayGameApp/Resources/GameBrand.json"
PROJECT = "RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"
SPEC = "RailwayGameApp/project.yml"
APP_ENTITLEMENTS = "RailwayGameApp/App/RailwayGame.entitlements"
PACK_ENTITLEMENTS = "RailwayGameApp/MapPackDownloader/MapPackDownloader.entitlements"
INFO = "RailwayGameApp/Info.plist"
# How often each file names the bundle ID.
IOS_FILES = {SPEC: 7, PROJECT: 6, APP_ENTITLEMENTS: 3, PACK_ENTITLEMENTS: 1, INFO: 3}
FILES = [
    *IOS_FILES,
    GAME_BRAND,
    "RailwayGameApp/Resources/en.lproj/InfoPlist.strings",
    "RailwayGameApp/Resources/zh-Hant.lproj/InfoPlist.strings",
    "RailwayGameApp/Resources/ja.lproj/InfoPlist.strings",
    "Android/app/src/main/res/values/strings.xml",
    "Android/app/src/main/res/values-zh-rTW/strings.xml",
    "Android/app/src/main/res/values-ja/strings.xml",
    "Android/app/build.gradle.kts",
]


def undo_command(guide):
    """The `git checkout -- …` command the file `guide` gives, as a shell reads it."""
    text = (ROOT / guide).read_text(encoding="utf-8").replace("\\\\\n", "\\\n")
    return re.search(r"git checkout -- (?:.*\\\n)*.*", text).group(0)


class ApplyBrandTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.tree = pathlib.Path(folder.name) / "tree"
        self.brand_file = pathlib.Path(folder.name) / "brand.json"
        for path in [*FILES, SCRIPT]:
            (self.tree / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / path, self.tree / path)
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("-c", "user.name=test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
                 "commit", "-q", "-m", "neutral")

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.tree), *args], check=True, capture_output=True, text=True).stdout

    def apply(self, *options, **fields):
        self.brand_file.write_text(json.dumps({**BRAND, **fields}), encoding="utf-8")
        return subprocess.run([sys.executable, "-I", str(self.tree / SCRIPT), str(self.brand_file), *options],
                              capture_output=True, text=True)

    def text(self, path):
        return (self.tree / path).read_text(encoding="utf-8")

    def contents(self):
        return {path: self.text(path) for path in FILES}

    def test_the_committed_files_are_the_neutral_ones(self):
        for path, count in IOS_FILES.items():
            self.assertEqual(self.text(path).count(NEUTRAL), count, path)

    def test_without_the_field_no_ios_identifier_changes(self):
        for fields in ({}, {"iosBundleId": None}):
            before = self.contents()
            result = self.apply("--github-mask", **fields)
            self.assertEqual(result.returncode, 0, result.stderr)
            after = self.contents()
            for path in (SPEC, PROJECT, APP_ENTITLEMENTS, PACK_ENTITLEMENTS):
                self.assertEqual(after[path], before[path], path)
            self.assertEqual(after[INFO].count(NEUTRAL), IOS_FILES[INFO])
            self.assertIn("Rail Test Save", after[INFO])
            self.assertNotIn("group.", result.stdout)
            self.git("checkout", "--", ".")

    def test_the_bundle_id_goes_into_every_ios_file_and_nowhere_else(self):
        before = self.contents()
        result = self.apply(iosBundleId=FAKE)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn(FAKE, result.stdout + result.stderr)
        after = self.contents()
        for path in (SPEC, PROJECT, APP_ENTITLEMENTS, PACK_ENTITLEMENTS):
            self.assertEqual(after[path], before[path].replace(NEUTRAL, FAKE), path)
        for path, count in IOS_FILES.items():
            self.assertNotIn(NEUTRAL, after[path], path)
            self.assertEqual(after[path].count(FAKE), count, path)
        self.assertEqual({path for path in FILES if FAKE in after[path]}, set(IOS_FILES))
        self.assertEqual(json.loads(after[GAME_BRAND]), BRAND)
        # What the files mean to Xcode and iOS, read back.
        for target in (FAKE, FAKE + ".MapPackDownloader", FAKE + "UITests"):
            self.assertEqual(after[PROJECT].count(f"PRODUCT_BUNDLE_IDENTIFIER = {target};"), 2, target)
            self.assertEqual(after[SPEC].count(f"PRODUCT_BUNDLE_IDENTIFIER: {target}\n"), 1, target)
        app = plistlib.loads(after[APP_ENTITLEMENTS].encode())
        self.assertEqual(app["com.apple.developer.icloud-container-identifiers"], ["iCloud." + FAKE])
        self.assertEqual(app["com.apple.developer.ubiquity-container-identifiers"], ["iCloud." + FAKE])
        self.assertEqual(app["com.apple.security.application-groups"], ["group." + FAKE])
        packs = plistlib.loads(after[PACK_ENTITLEMENTS].encode())
        self.assertEqual(packs["com.apple.security.application-groups"], ["group." + FAKE])
        info = plistlib.loads(after[INFO].encode())
        self.assertEqual(info["BAAppGroupID"], "group." + FAKE)
        self.assertEqual(info["CFBundleDocumentTypes"][0]["LSItemContentTypes"], [FAKE + ".save"])
        self.assertEqual(info["UTExportedTypeDeclarations"][0]["UTTypeIdentifier"], FAKE + ".save")

    def test_the_mask_covers_the_identifiers_made_from_it(self):
        result = self.apply("--github-mask", iosBundleId=FAKE)
        self.assertEqual(result.returncode, 0, result.stderr)
        for value in (FAKE, "group." + FAKE, "iCloud." + FAKE):
            self.assertIn(f"::add-mask::{value}", result.stdout.splitlines())

    def test_a_public_artifacts_build_masks_it_but_stays_neutral(self):
        result = self.apply("--github-mask", "--skip-ios-bundle-id", iosBundleId=FAKE)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"::add-mask::{FAKE}", result.stdout.splitlines())
        for path, text in self.contents().items():
            self.assertNotIn(FAKE, text, path)
        self.assertIn("Rail Test", self.text(GAME_BRAND))

    def test_a_malformed_id_is_refused_before_anything_is_written(self):
        for bad in ("", "railtest", "com.", ".com.example", "com..example", "com.example.", "com.1example", "com.-example",
                    "com.example.rail_test", "com.example rail", " com.example", "com.example ", "com.example\n",
                    "com.example\"", "com.example$", "com.example/railtest", "com.鐵道.railtest", 7):
            with self.subTest(bad=bad):
                result = self.apply("--github-mask", iosBundleId=bad)
                self.assertEqual(result.returncode, 1)
                self.assertTrue(result.stderr.startswith("apply_brand: iosBundleId must be"), result.stderr)
                self.assertEqual(result.stdout, "")
                self.assertEqual(self.git("status", "--porcelain"), "")

    def test_well_formed_ids_are_taken(self):
        for good in ("a.b", "com.example", "com.Example.Rail-Test2", NEUTRAL, NEUTRAL + ".beta"):
            with self.subTest(good=good):
                result = self.apply(iosBundleId=good)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.text(PROJECT).count(f"PRODUCT_BUNDLE_IDENTIFIER = {good};"), 2)
                self.git("checkout", "--", ".")

    def test_a_file_with_another_count_stops_it_before_anything_is_written(self):
        for path in IOS_FILES:
            with self.subTest(path=path):
                neutral = self.text(path)
                changed = neutral + f"\n# {NEUTRAL}\n"
                (self.tree / path).write_text(changed, encoding="utf-8")
                before = self.contents()
                result = self.apply(iosBundleId=FAKE)
                self.assertEqual(result.returncode, 1)
                self.assertNotIn(FAKE, result.stderr)
                self.assertEqual(self.contents(), before)
                (self.tree / path).write_text(neutral, encoding="utf-8")

    def test_applied_twice_it_stops_and_the_undo_commands_put_everything_back(self):
        for guide in (SCRIPT, README):
            with self.subTest(guide=guide):
                self.assertEqual(self.apply(iosBundleId=FAKE, androidApplicationId=FAKE).returncode, 0)
                applied = self.contents()
                self.assertNotEqual(self.apply(iosBundleId=FAKE, androidApplicationId=FAKE).returncode, 0)
                self.assertEqual(self.contents(), applied)
                subprocess.run(["bash", "-c", undo_command(guide)], cwd=self.tree, check=True, capture_output=True)
                self.assertEqual(self.git("status", "--porcelain"), "")


if __name__ == "__main__":
    unittest.main(verbosity=2)
