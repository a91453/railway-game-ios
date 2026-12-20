"""Decision 1422: tests of make_game_audio.py's layered check.

    python3 -m unittest tools/audio/test_make_game_audio.py

Needs numpy and ffmpeg (layer S is made again); not Node, nor the sound
banks (layer P is never rendered here). Every test works on a copy of
RailwayGameApp/Resources/Audio and never writes to the committed files.
"""

import contextlib
import copy
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)

import make_game_audio as audio  # noqa: E402

AUDIO_DIR = audio.AUDIO_DIR
SCRIPT = os.path.join(HERE, "make_game_audio.py")


def run_check(out_dir, layers, **options):
    """`check`'s exit status, what it printed and what it printed as errors."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        status = audio.check(out_dir, layers, **options)
    return status, out.getvalue(), err.getvalue()


class LayeredCheckTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.audio = os.path.join(self.tmp.name, "Audio")
        shutil.copytree(AUDIO_DIR, self.audio)

    def tearDown(self):
        self.tmp.cleanup()

    def flip_last_byte(self, file):
        path = os.path.join(self.audio, file)
        with open(path, "r+b") as f:
            f.seek(-1, os.SEEK_END)
            last = f.read(1)
            f.seek(-1, os.SEEK_END)
            f.write(bytes([last[0] ^ 0x01]))

    def placed_with(self, change):
        """A copy of placed.json changed by `change(data)`, its path."""
        with open(audio.PLACED_JSON, encoding="utf-8") as f:
            data = json.load(f)
        change(data)
        path = os.path.join(self.tmp.name, "placed.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
        return path

    def test_synthesized_and_placed_layers_pass(self):
        status, out, err = run_check(self.audio, ["S", "H"])
        self.assertEqual(status, 0, err)
        self.assertIn("files: 129 committed, 129 in the layers (S 56 + P 18 + H 55)", out)
        self.assertIn("S (synthesized): 56/56 made again byte for byte, 56/56 manifest entries the same", out)
        self.assertIn("H (placed): 55/55 SHA-256 as placed.json registers, 55/55 manifest entries the same", out)
        self.assertIn("P (sampled): not checked (not in --layers)", out)

    def test_a_placed_file_changed_by_one_byte_fails(self):
        self.flip_last_byte("env-bird-01.m4a")
        status, _, err = run_check(self.audio, ["H"])
        self.assertEqual(status, 1)
        self.assertIn("H: env-bird-01.m4a has SHA-256", err)

    def test_a_placed_mood_tune_changed_by_one_byte_fails(self):
        self.flip_last_byte("music-mood-metro.m4a")
        status, _, err = run_check(self.audio, ["H"])
        self.assertEqual(status, 1)
        self.assertIn("H: music-mood-metro.m4a has SHA-256", err)

    def test_a_synthesized_file_changed_by_one_byte_fails(self):
        self.flip_last_byte("coins.wav")
        status, _, err = run_check(self.audio, ["S"])
        self.assertEqual(status, 1)
        self.assertIn("S: coins.wav is not what the script makes", err)

    def test_an_unregistered_file_fails(self):
        shutil.copyfile(os.path.join(self.audio, "coins.wav"), os.path.join(self.audio, "stray.wav"))
        status, _, err = run_check(self.audio, ["S", "H"])
        self.assertEqual(status, 1)
        self.assertIn("in no layer", err)
        self.assertIn("stray.wav", err)

    def test_a_missing_file_fails(self):
        for file in ("rail-turnout-01.m4a", "whoosh.wav"):
            os.remove(os.path.join(self.audio, file))
            status, _, err = run_check(self.audio, ["S", "H"])
            self.assertEqual(status, 1, file)
            self.assertIn("missing from", err)
            self.assertIn(file, err)
            shutil.copyfile(os.path.join(AUDIO_DIR, file), os.path.join(self.audio, file))

    def test_missing_provenance_warns_and_fails_only_a_release(self):
        def fill_all_but_one(data):
            for record in data["files"]:
                for key in audio.PROVENANCE_FIELDS:
                    record["provenance"][key] = record["provenance"][key] or "filled for the test"
            data["files"][0]["provenance"]["by"] = ""

        placed = self.placed_with(fill_all_but_one)
        with open(placed, encoding="utf-8") as f:
            first = json.load(f)["files"][0]["file"]
        status, _, err = run_check(self.audio, ["H"], placed_path=placed)
        self.assertEqual(status, 0, err)
        self.assertIn("warning: provenance missing for 1 placed files", err)
        self.assertIn(f"{first}: by", err)
        status, _, err = run_check(self.audio, ["H"], release=True, placed_path=placed)
        self.assertEqual(status, 1)
        self.assertIn("--release: provenance missing for 1 placed files", err)
        self.assertIn(f"{first}: by", err)

    def test_a_release_passes_once_every_provenance_is_filled(self):
        def fill_all(data):
            for record in data["files"]:
                for key in audio.PROVENANCE_FIELDS:
                    record["provenance"][key] = record["provenance"][key] or "filled for the test"

        status, _, err = run_check(self.audio, ["H"], release=True, placed_path=self.placed_with(fill_all))
        self.assertEqual(status, 0, err)

    def test_a_release_fails_on_apples_encoder_tag_in_the_sampled_layer(self):
        def unplace_the_moods(data):
            for record in data["files"]:
                for key in audio.PROVENANCE_FIELDS:
                    record["provenance"][key] = record["provenance"][key] or "filled for the test"
            data["files"] = [r for r in data["files"] if not r["file"].startswith("music-mood-")]

        status, _, err = run_check(self.audio, ["H"], release=True, placed_path=self.placed_with(unplace_the_moods))
        self.assertEqual(status, 1)
        self.assertIn("iTunSMPB", err)
        self.assertIn("music-mood-coastal.m4a", err)

    def test_a_placed_entry_unlike_the_manifest_fails(self):
        def change_an_entry(data):
            data["files"][0]["entry"]["rmsDbfs"] = 0.0

        status, _, err = run_check(self.audio, ["H"], placed_path=self.placed_with(change_an_entry))
        self.assertEqual(status, 1)
        self.assertIn("is not placed.json's", err)


class RegistryTests(unittest.TestCase):
    """placed.json, the committed files and manifest.json agree."""

    @classmethod
    def setUpClass(cls):
        cls.placed = audio.load_placed()
        with open(audio.MANIFEST, encoding="utf-8") as f:
            cls.manifest = {entry["file"]: entry for entry in json.load(f)["files"]}

    def test_every_placed_record_is_the_committed_file_and_manifest_entry(self):
        self.assertEqual(len(self.placed), 55)
        for file, record in self.placed.items():
            self.assertEqual(audio.sha256(os.path.join(AUDIO_DIR, file)), record["sha256"], file)
            self.assertEqual(record["entry"]["sha256"], record["sha256"], file)
            self.assertEqual(audio.entry_text(record["entry"]), audio.entry_text(self.manifest[file]), file)
            self.assertEqual(set(record["provenance"]), set(audio.PROVENANCE_FIELDS), file)

    def test_the_placed_files_are_authored_decisions_and_three_mood_tunes(self):
        authored_1243 = {f for f, r in self.placed.items() if r["decision"] == 1243}
        authored_1652 = {f for f, r in self.placed.items() if r["decision"] == 1652}
        moods = {f for f, r in self.placed.items() if r["decision"] == 1088}
        self.assertEqual(len(authored_1243), 44)
        self.assertEqual(len(authored_1652), 8)
        for file in authored_1243 | authored_1652:
            self.assertTrue(self.placed[file]["entry"]["authored"].startswith("Author-owned original audio asset"), file)
        for file in authored_1652:
            for key in ("made", "by", "date", "license"):
                self.assertTrue(self.placed[file]["provenance"][key], f"{file}: {key}")
        self.assertEqual(moods, {"music-mood-coastal.m4a", "music-mood-countryside.m4a", "music-mood-metro.m4a"})
        for file in moods:
            self.assertEqual(self.placed[file]["provenance"]["made"], "Apple AAC encoder, re-encode pending")
        self.assertEqual(authored_1243 | authored_1652 | moods, set(self.placed))

    def test_the_layers_partition_the_committed_files(self):
        s, p, h = audio.synth_names(), audio.sampled_names(self.placed), set(self.placed)
        self.assertEqual((len(s), len(p), len(h)), (56, 18, 55))
        self.assertFalse(s & p)
        self.assertFalse(s & h)
        self.assertFalse(p & h)
        committed = set(os.listdir(AUDIO_DIR))
        self.assertEqual(len(committed), 129)
        self.assertEqual(s | p | h, committed)
        self.assertEqual(set(self.manifest), committed)

    def test_writing_the_manifest_copies_a_placed_entry_only_when_its_file_matches(self):
        file = "rail-compressor.m4a"
        with tempfile.TemporaryDirectory() as tmp:
            shutil.copyfile(os.path.join(AUDIO_DIR, file), os.path.join(tmp, file))
            entry = audio.manifest_entry(tmp, file, {}, self.placed)
            self.assertEqual(audio.entry_text(entry), audio.entry_text(self.manifest[file]))
            entry["frames"] = -1
            self.assertNotEqual(self.placed[file]["entry"]["frames"], -1, "a copy, not placed.json's own")
            with open(os.path.join(tmp, file), "ab") as f:
                f.write(b"\0")
            with self.assertRaises(SystemExit):
                audio.manifest_entry(tmp, file, {}, self.placed)

    def test_placing_copies_only_registered_bytes(self):
        placed = {file: copy.deepcopy(self.placed[file]) for file in ("thunder-02.m4a",)}
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "out")
            audio.place_registered(out, placed)
            self.assertEqual(os.listdir(out), ["thunder-02.m4a"])
            placed["thunder-02.m4a"]["sha256"] = "0" * 64
            with self.assertRaises(SystemExit):
                audio.place_registered(os.path.join(tmp, "again"), placed)


class CommandLineTests(unittest.TestCase):
    def run_script(self, *args):
        return subprocess.run([sys.executable, SCRIPT, *args], capture_output=True, text=True)

    def test_the_placed_layer_passes_and_a_release_does_not_yet(self):
        done = self.run_script("--check", "--layers", "H", AUDIO_DIR)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("passed: layers H", done.stdout)
        done = self.run_script("--check", "--release", "--layers", "H", AUDIO_DIR)
        self.assertEqual(done.returncode, 1)
        self.assertIn("--release: provenance missing", done.stderr)

    def test_unknown_layers_and_check_flags_without_check_are_refused(self):
        self.assertEqual(self.run_script("--check", "--layers", "S,X", AUDIO_DIR).returncode, 2)
        self.assertEqual(self.run_script("--strict", AUDIO_DIR).returncode, 2)


if __name__ == "__main__":
    unittest.main()
