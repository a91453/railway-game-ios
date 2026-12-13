"""Tests of strip_cabx.py (decision 1420), on PNGs made here.

    python3 -m unittest tools/screenshots/test_strip_cabx.py
"""

from __future__ import annotations

import contextlib
import io
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import strip_cabx  # noqa: E402


def chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def png(*extra: bytes, colour_type: int = 2, width: int = 3, height: int = 2, split_idat: bool = False) -> bytes:
    """A small, valid PNG; `extra` chunks go between IHDR and IDAT."""
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[colour_type]
    rows = b"".join(b"\x00" + bytes((x * 40 + y * 7 + c) % 256 for x in range(width) for c in range(channels)) for y in range(height))
    compressed = zlib.compress(rows)
    idat = [compressed[:5], compressed[5:]] if split_idat else [compressed]
    ihdr = struct.pack(">IIBBBBB", width, height, 8, colour_type, 0, 0, 0)
    return (strip_cabx.SIGNATURE + chunk(b"IHDR", ihdr) + b"".join(extra)
            + b"".join(chunk(b"IDAT", part) for part in idat) + chunk(b"IEND", b""))


CABX = chunk(b"caBX", b"\x00\x00\x00\x10jumb" + b"c2pa manifest store" * 8)
TEXT = chunk(b"tEXt", b"Software\x00RailwayGame")
PHYS = chunk(b"pHYs", struct.pack(">IIB", 5669, 5669, 1))


def run(*argv: str) -> tuple[int, str, str]:
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        status = strip_cabx.main(list(argv))
    return status, out.getvalue(), err.getvalue()


class ReadChunksTests(unittest.TestCase):
    def test_a_valid_png_reads(self):
        chunks = strip_cabx.read_chunks(png(TEXT, CABX))
        self.assertEqual([c.type for c in chunks], [b"IHDR", b"tEXt", b"caBX", b"IDAT", b"IEND"])
        self.assertTrue(strip_cabx.has_cabx(chunks))
        self.assertFalse(strip_cabx.has_cabx(strip_cabx.read_chunks(png(TEXT))))

    def test_damage_is_refused(self):
        good = png(CABX)
        damaged = {
            "signature": b"\x88" + good[1:],
            "truncated": good[:-6],
            "trailing bytes": good + b"junk",
            "crc": good[:45] + bytes([good[45] ^ 0xFF]) + good[46:],
            "no IEND": good[:-12],
            "first chunk not IHDR": strip_cabx.SIGNATURE + TEXT + good[8:],
            "chunk type not letters": strip_cabx.SIGNATURE + chunk(b"IH1R", b"x" * 13) + good[8 + 25:],
            "no IDAT": strip_cabx.SIGNATURE + good[8:8 + 25] + chunk(b"IEND", b""),
            "empty": b"",
        }
        for name, blob in damaged.items():
            with self.subTest(name), self.assertRaises(strip_cabx.PNGError):
                strip_cabx.pixels(strip_cabx.read_chunks(blob))

    def test_an_idat_that_does_not_decompress_is_refused(self):
        blob = (strip_cabx.SIGNATURE + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", b"not zlib") + chunk(b"IEND", b""))
        with self.assertRaises(strip_cabx.PNGError):
            strip_cabx.pixels(strip_cabx.read_chunks(blob))


class StrippedTests(unittest.TestCase):
    def test_only_cabx_goes(self):
        for split in (False, True):
            with self.subTest(split_idat=split):
                before = png(TEXT, CABX, PHYS, split_idat=split)
                after = strip_cabx.stripped(before)
                self.assertEqual(after, png(TEXT, PHYS, split_idat=split), "every other byte as it was")
                kept = [c.raw for c in strip_cabx.read_chunks(before) if c.type != b"caBX"]
                self.assertEqual([c.raw for c in strip_cabx.read_chunks(after)], kept)
                self.assertEqual(strip_cabx.pixels(strip_cabx.read_chunks(after)), strip_cabx.pixels(strip_cabx.read_chunks(before)))

    def test_every_cabx_goes(self):
        self.assertEqual(strip_cabx.stripped(png(CABX, TEXT, CABX)), png(TEXT))

    def test_a_png_without_cabx_comes_out_the_same(self):
        blob = png(TEXT)
        self.assertEqual(strip_cabx.stripped(blob), blob)

    def test_alpha_and_trns_are_warned_of(self):
        self.assertEqual(strip_cabx.alpha_warnings(strip_cabx.read_chunks(png())), [])
        for colour_type in (4, 6):
            warnings = strip_cabx.alpha_warnings(strip_cabx.read_chunks(png(colour_type=colour_type)))
            self.assertEqual(len(warnings), 1, colour_type)
            self.assertIn("alpha", warnings[0])
        trns = strip_cabx.alpha_warnings(strip_cabx.read_chunks(png(chunk(b"tRNS", b"\x00\x00\x00\x00\x00\x00"))))
        self.assertEqual(len(trns), 1)
        self.assertIn("tRNS", trns[0])


class CommandTests(unittest.TestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: __import__("shutil").rmtree(self.folder))
        (self.folder / "deep").mkdir()
        self.signed = self.folder / "signed.png"
        self.deep = self.folder / "deep" / "SIGNED-TOO.PNG"
        self.clean = self.folder / "clean.png"
        self.signed.write_bytes(png(TEXT, CABX))
        self.deep.write_bytes(png(CABX, PHYS, CABX))
        self.clean.write_bytes(png(TEXT))
        (self.folder / "notes.txt").write_bytes(b"caBX is not a PNG here")

    def test_check_lists_the_signed_ones(self):
        status, out, err = run("--check", str(self.folder))
        self.assertEqual(status, 1)
        self.assertIn(f"caBX: {self.signed} (1 chunk,", out)
        self.assertIn(f"caBX: {self.deep} (2 chunks,", out)
        self.assertNotIn(str(self.clean), out)
        self.assertIn("3 PNG(s), 2 with caBX, 0 damaged", out)
        self.assertEqual(err, "")
        self.assertEqual(self.signed.read_bytes(), png(TEXT, CABX), "--check changes nothing")

    def test_check_of_clean_ones_is_zero(self):
        status, out, _ = run("--check", str(self.clean))
        self.assertEqual(status, 0)
        self.assertIn("1 PNG(s), 0 with caBX", out)

    def test_strip_then_strip_again(self):
        clean_before = self.clean.stat()
        status, out, _ = run("--strip", str(self.folder))
        self.assertEqual(status, 0)
        self.assertIn("3 PNG(s), 2 stripped, 0 damaged", out)
        self.assertEqual(self.signed.read_bytes(), png(TEXT))
        self.assertEqual(self.deep.read_bytes(), png(PHYS))
        self.assertEqual(self.clean.stat().st_mtime_ns, clean_before.st_mtime_ns, "a PNG without caBX is not rewritten")
        self.assertEqual(run("--check", str(self.folder))[0], 0)
        # Once more: nothing to do, nothing changed.
        signed_after = self.signed.stat()
        status, out, _ = run("--strip", str(self.folder))
        self.assertEqual(status, 0)
        self.assertIn("0 stripped", out)
        self.assertEqual(self.signed.stat().st_mtime_ns, signed_after.st_mtime_ns)
        self.assertEqual(sorted(p.name for p in self.folder.iterdir()), ["clean.png", "deep", "notes.txt", "signed.png"],
                         "no temporary file left")

    def test_strip_keeps_the_files_mode(self):
        self.signed.chmod(0o640)
        run("--strip", str(self.signed))
        self.assertEqual(self.signed.stat().st_mode & 0o777, 0o640)

    def test_a_damaged_file_is_refused_and_left_alone(self):
        good = png(CABX)
        broken = good[:45] + bytes([good[45] ^ 0xFF]) + good[46:]
        target = self.folder / "broken.png"
        target.write_bytes(broken)
        for action in ("--check", "--strip"):
            with self.subTest(action):
                status, _, err = run(action, str(target))
                self.assertEqual(status, 2)
                self.assertIn("damaged:", err)
                self.assertEqual(target.read_bytes(), broken)
        # The others in the folder are still stripped; the run says it was not clean.
        status, out, _ = run("--strip", str(self.folder))
        self.assertEqual(status, 2)
        self.assertIn("2 stripped, 1 damaged", out)
        self.assertEqual(self.signed.read_bytes(), png(TEXT))
        self.assertEqual(target.read_bytes(), broken)

    def test_alpha_is_warned_of_not_changed(self):
        rgba = self.folder / "rgba.png"
        blob = png(CABX, colour_type=6)
        rgba.write_bytes(blob)
        status, out, err = run("--strip", str(rgba))
        self.assertEqual(status, 0)
        self.assertIn("alpha channel", err)
        self.assertEqual(rgba.read_bytes(), png(colour_type=6), "only caBX goes; the alpha stays")

    def test_a_missing_path_is_an_error(self):
        status, _, err = run("--check", str(self.folder / "nowhere"))
        self.assertEqual(status, 2)
        self.assertIn("no such file", err)

    def test_one_action_is_required(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            strip_cabx.main([str(self.folder)])
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            strip_cabx.main(["--check", "--strip", str(self.folder)])


if __name__ == "__main__":
    unittest.main()
