#!/usr/bin/env python3
"""Find and remove C2PA `caBX` chunks from PNG screenshots (decision 1420).

A screenshot that passed through a tool which signs its output with C2PA
content credentials carries them in a `caBX` chunk. The App Store's
screenshots need none of it, so this removes that chunk and nothing else:

    python3 -I tools/screenshots/strip_cabx.py --check <dir or file>...
    python3 -I tools/screenshots/strip_cabx.py --strip <dir or file>...

`--check` lists every PNG that has a `caBX` chunk (exit 1 when any does,
0 when none does). `--strip` rewrites each such PNG without its `caBX`
chunks, after checking that every other chunk, and so every pixel, comes
out byte for byte as it was, each with a correct CRC; a PNG with none is
not touched. Both read every chunk's CRC first and refuse a damaged file
(exit 2, the file left as it is). Both warn about a PNG with an alpha
channel or a `tRNS` chunk, which the App Store does not take for a
screenshot; they do not change it.

Only the Python standard library.
"""

from __future__ import annotations

import argparse
import os
import struct
import sys
import tempfile
import zlib
from dataclasses import dataclass
from pathlib import Path

SIGNATURE = b"\x89PNG\r\n\x1a\n"
CABX = b"caBX"
# IHDR colour types with an alpha channel: greyscale with alpha, RGBA.
ALPHA_COLOUR_TYPES = {4, 6}


class PNGError(ValueError):
    """A file that is not a whole, undamaged PNG."""


@dataclass(frozen=True)
class Chunk:
    type: bytes
    data: bytes
    raw: bytes  # length, type, data and CRC, as in the file


def read_chunks(blob: bytes) -> list[Chunk]:
    """Every chunk of a PNG, each CRC checked; PNGError when it is not one."""
    if not blob.startswith(SIGNATURE):
        raise PNGError("not a PNG signature")
    chunks: list[Chunk] = []
    at = len(SIGNATURE)
    while at < len(blob):
        if at + 8 > len(blob):
            raise PNGError(f"a chunk header cut short at byte {at}")
        (length,) = struct.unpack(">I", blob[at:at + 4])
        kind = blob[at + 4:at + 8]
        if length > 0x7FFFFFFF:
            raise PNGError(f"chunk length {length} too large at byte {at}")
        if not all(65 <= c <= 90 or 97 <= c <= 122 for c in kind):
            raise PNGError(f"chunk type {kind!r} is not four letters at byte {at}")
        end = at + 12 + length
        if end > len(blob):
            raise PNGError(f"{kind.decode()} chunk cut short at byte {at}")
        data = blob[at + 8:at + 8 + length]
        (crc,) = struct.unpack(">I", blob[end - 4:end])
        if zlib.crc32(kind + data) & 0xFFFFFFFF != crc:
            raise PNGError(f"{kind.decode()} chunk's CRC is wrong at byte {at}")
        chunks.append(Chunk(kind, data, blob[at:end]))
        at = end
        if kind == b"IEND":
            break
    if not chunks or chunks[0].type != b"IHDR" or len(chunks[0].data) != 13:
        raise PNGError("the first chunk is not IHDR")
    if chunks[-1].type != b"IEND":
        raise PNGError("no IEND chunk")
    if at != len(blob):
        raise PNGError(f"{len(blob) - at} bytes after IEND")
    if not any(chunk.type == b"IDAT" for chunk in chunks):
        raise PNGError("no IDAT chunk")
    return chunks


def pixels(chunks: list[Chunk]) -> bytes:
    """The image's filtered scanlines: its IDAT chunks decompressed."""
    try:
        return zlib.decompress(b"".join(chunk.data for chunk in chunks if chunk.type == b"IDAT"))
    except zlib.error as error:
        raise PNGError(f"IDAT does not decompress: {error}") from error


def has_cabx(chunks: list[Chunk]) -> bool:
    return any(chunk.type == CABX for chunk in chunks)


def alpha_warnings(chunks: list[Chunk]) -> list[str]:
    """What would keep the App Store from taking it: alpha or tRNS."""
    warnings = []
    colour_type = chunks[0].data[9]
    if colour_type in ALPHA_COLOUR_TYPES:
        warnings.append(f"has an alpha channel (IHDR colour type {colour_type})")
    if any(chunk.type == b"tRNS" for chunk in chunks):
        warnings.append("has a tRNS chunk (transparency)")
    return warnings


def stripped(blob: bytes) -> bytes:
    """The PNG without its caBX chunks, checked: every other chunk byte for
    byte as it was, in the same order, every CRC right, the same pixels."""
    before = read_chunks(blob)
    kept = [chunk for chunk in before if chunk.type != CABX]
    out = SIGNATURE + b"".join(chunk.raw for chunk in kept)
    after = read_chunks(out)
    if [chunk.raw for chunk in after] != [chunk.raw for chunk in kept]:
        raise PNGError("the other chunks did not come out as they were")
    if has_cabx(after):
        raise PNGError("a caBX chunk is left")
    if pixels(after) != pixels(before):
        raise PNGError("the pixels changed")
    return out


def png_files(paths: list[str]) -> list[Path]:
    """The PNGs named, and those under the directories named, sorted."""
    found: list[Path] = []
    for name in paths:
        path = Path(name)
        if path.is_dir():
            found.extend(p for p in path.rglob("*") if p.is_file() and p.suffix.lower() == ".png")
        elif path.is_file():
            found.append(path)
        else:
            raise FileNotFoundError(name)
    return sorted(set(found))


def write_atomically(path: Path, blob: bytes) -> None:
    mode = path.stat().st_mode & 0o7777
    handle, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(handle, "wb") as out:
            out.write(blob)
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    except BaseException:
        if os.path.exists(temporary):
            os.unlink(temporary)
        raise


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--check", action="store_true", help="list the PNGs that have a caBX chunk (exit 1 when any does)")
    action.add_argument("--strip", action="store_true", help="remove the caBX chunks, nothing else")
    parser.add_argument("paths", nargs="+", help="PNG files or directories (searched recursively)")
    args = parser.parse_args(argv)

    try:
        files = png_files(args.paths)
    except FileNotFoundError as error:
        print(f"error: no such file or directory: {error}", file=sys.stderr)
        return 2

    damaged = with_cabx = stripped_count = 0
    for path in files:
        blob = path.read_bytes()
        try:
            chunks = read_chunks(blob)
            pixels(chunks)
        except PNGError as error:
            damaged += 1
            print(f"damaged: {path}: {error}", file=sys.stderr)
            continue
        for warning in alpha_warnings(chunks):
            print(f"warning: {path}: {warning}", file=sys.stderr)
        if not has_cabx(chunks):
            continue
        with_cabx += 1
        count = sum(chunk.type == CABX for chunk in chunks)
        size = sum(len(chunk.raw) for chunk in chunks if chunk.type == CABX)
        if args.check:
            print(f"caBX: {path} ({count} chunk{'s' if count != 1 else ''}, {size} bytes)")
            continue
        try:
            out = stripped(blob)
        except PNGError as error:
            damaged += 1
            print(f"not stripped: {path}: {error}", file=sys.stderr)
            continue
        write_atomically(path, out)
        stripped_count += 1
        print(f"stripped: {path} ({size} bytes of caBX removed)")

    if args.check:
        print(f"{len(files)} PNG(s), {with_cabx} with caBX, {damaged} damaged")
        return 2 if damaged else (1 if with_cabx else 0)
    print(f"{len(files)} PNG(s), {stripped_count} stripped, {damaged} damaged")
    return 2 if damaged else 0


if __name__ == "__main__":
    sys.exit(main())
