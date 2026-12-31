#!/usr/bin/env python3
"""Read and write M3MP v1, the packed form of the 3D map's meshes (decision
2367; the format's tables are in docs/decisions/2367.md). Standard library only.

    python3 -I tools/meshpack/meshpack.py pack --out DIR Map3DBicycleMesh ...
    python3 -I tools/meshpack/meshpack.py list FILE.m3mp
    python3 -I tools/meshpack/meshpack.py move Sources/Map3DMeshData/Map3DBicycleMesh.swift ...

As a module:

    write_pack(path, entries)          name -> bytes, equal contents stored once
    read_pack(path)                    name -> bytes, every checksum verified
    load_mesh_enum(root, enum_name)    name -> bytes, from the enum's pack when
                                       Sources/Map3DMeshData/Packs has one, else
                                       from its Base64 Swift file
    load_mesh_file(path)               the same, by the path of the Swift file
    write_mesh_source(path, source)    what a tool that makes meshes writes: the
                                       Swift file, or its pack and a Swift file
                                       that names it (decision 2374)

`Sources/Map3DMeshData/Map3DMeshPack.swift` is the game's reader. Both are held
to the same file, fixtures/interop-v1.m3mp.
"""
from __future__ import annotations

import argparse
import base64
import binascii
import hashlib
import mmap
import os
import re
import struct
import sys
import tempfile

MAGIC = b"M3MP"
VERSION = 1
CODEC_RAW = 0
CODEC_DEFLATE = 1  # reserved by the format; v1 neither writes nor reads it
ALIGNMENT = 8

# magic, version, header_size, count, flags, index_off, names_off, data_off,
# file_length, meta_fnv, payload_sha256, eight zero bytes
HEADER = struct.Struct("<4sHHIIQQQQQ16s8x")
# name_hash, name_off, name_len, codec, reserved, data_off, stored_len, raw_len, raw_fnv
ENTRY = struct.Struct("<QIHBBQIIQ")
assert HEADER.size == 80 and ENTRY.size == 40

U16_MAX = 0xFFFF
U32_MAX = 0xFFFF_FFFF

MESH_DATA = os.path.join("Sources", "Map3DMeshData")


class MeshPackError(ValueError):
    """A pack or a mesh source that cannot be read or written."""


def fnv1a64(data: bytes) -> int:
    """FNV-1a, 64 bits."""
    value = 0xCBF2_9CE4_8422_2325
    for byte in data:
        value = ((value ^ byte) * 0x0000_0100_0000_01B3) & 0xFFFF_FFFF_FFFF_FFFF
    return value


def _padded(length: int) -> int:
    return -(-length // ALIGNMENT) * ALIGNMENT


# Writing ---------------------------------------------------------------------


def pack_bytes(entries: dict[str, bytes], dedup: bool = True) -> bytes:
    """The pack holding `entries`. The same entries give the same bytes,
    whatever order the dictionary has them in."""
    keyed = []
    for name, raw in entries.items():
        encoded = name.encode("utf-8")
        if not 1 <= len(encoded) <= U16_MAX:
            raise MeshPackError(f"a name must be 1 to {U16_MAX} bytes of UTF-8, not {len(encoded)}")
        if len(raw) > U32_MAX:
            raise MeshPackError(f"{name}: {len(raw)} bytes do not fit an entry")
        keyed.append((fnv1a64(encoded), encoded, bytes(raw)))
    keyed.sort(key=lambda item: item[:2])

    names_off = HEADER.size + ENTRY.size * len(keyed)
    names_length = sum(len(encoded) for _, encoded, _ in keyed)
    if len(keyed) > U32_MAX or names_length > U32_MAX:
        raise MeshPackError("too many names")
    data_off = names_off + _padded(names_length)

    index, names, payload = bytearray(), bytearray(), bytearray()
    placed: dict[bytes, int] = {}
    for name_hash, encoded, raw in keyed:
        offset = placed.get(raw) if dedup else None
        if offset is None:
            offset = data_off + len(payload)
            placed[raw] = offset
            payload += raw
            payload += bytes(_padded(len(payload)) - len(payload))
        index += ENTRY.pack(name_hash, len(names), len(encoded), CODEC_RAW, 0,
                            offset, len(raw), len(raw), fnv1a64(raw))
        names += encoded
    names += bytes(_padded(len(names)) - len(names))

    meta = bytes(index + names)
    header = HEADER.pack(MAGIC, VERSION, HEADER.size, len(keyed), 0, HEADER.size, names_off, data_off,
                         data_off + len(payload), fnv1a64(meta), hashlib.sha256(payload).digest()[:16])
    return header + meta + bytes(payload)


def write_pack(path: str | os.PathLike, entries: dict[str, bytes], dedup: bool = True) -> None:
    """Writes `entries` to `path`, replacing the file in one step, so a process
    that has the old one mapped keeps reading the old one."""
    contents = pack_bytes(entries, dedup=dedup)
    path = os.fspath(path)
    handle, temporary = tempfile.mkstemp(dir=os.path.dirname(path) or ".", prefix=".meshpack-")
    try:
        with os.fdopen(handle, "wb") as file:
            file.write(contents)
        os.chmod(temporary, 0o644)
        os.replace(temporary, path)
    except BaseException:
        os.unlink(temporary)
        raise


# Reading ---------------------------------------------------------------------


def read_pack(path: str | os.PathLike, verify: bool = True) -> dict[str, bytes]:
    """The pack's entries in the index's order. The header, the index and the
    names are always checked; `verify` also checks the payload's SHA-256 and
    each entry's FNV-1a."""
    with open(path, "rb") as file:
        if os.fstat(file.fileno()).st_size < HEADER.size:
            raise MeshPackError(f"{path}: shorter than a header")
        with mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as mapped:
            try:
                return _entries(mapped, verify)
            except MeshPackError as error:
                raise MeshPackError(f"{path}: {error}") from None


def _entries(data: mmap.mmap, verify: bool) -> dict[str, bytes]:
    def require(condition: bool, reason: str) -> None:
        if not condition:
            raise MeshPackError(reason)

    length = len(data)
    (magic, version, header_size, count, flags, index_off, names_off, data_off,
     file_length, meta_fnv, payload_sha256) = HEADER.unpack_from(data, 0)
    require(magic == MAGIC, "not an M3MP file")
    require(version == VERSION, f"version {version}")
    require(header_size == HEADER.size and flags == 0 and index_off == HEADER.size
            and data[72:80] == bytes(8), "a header field v1 does not allow")
    require(file_length == length, f"{length} bytes, not the {file_length} it was written with")
    require(names_off == index_off + ENTRY.size * count and names_off <= data_off <= length
            and data_off % ALIGNMENT == 0, "sections out of bounds")
    require(fnv1a64(data[index_off:data_off]) == meta_fnv, "the index or the names are damaged")
    if verify:
        require(hashlib.sha256(data[data_off:length]).digest()[:16] == payload_sha256, "the payload is damaged")

    result: dict[str, bytes] = {}
    previous = None
    for i in range(count):
        (name_hash, name_off, name_len, codec, reserved, offset, stored_len, raw_len,
         raw_fnv) = ENTRY.unpack_from(data, index_off + ENTRY.size * i)
        require(name_len > 0 and name_off + name_len <= data_off - names_off, f"entry {i}: name out of bounds")
        encoded = data[names_off + name_off:names_off + name_off + name_len]
        require(fnv1a64(encoded) == name_hash, f"entry {i}: name hash")
        require(previous is None or previous < (name_hash, encoded), f"entry {i}: repeated or out of order")
        previous = (name_hash, encoded)
        try:
            name = encoded.decode("utf-8")
        except UnicodeDecodeError:
            raise MeshPackError(f"entry {i}: name is not UTF-8") from None
        require(codec == CODEC_RAW, f"{name}: codec {codec}")
        require(reserved == 0 and stored_len == raw_len, f"{name}: a field v1 does not allow")
        require(offset % ALIGNMENT == 0 and data_off <= offset and offset + stored_len <= length,
                f"{name}: payload out of bounds")
        raw = data[offset:offset + stored_len]
        require(not verify or fnv1a64(raw) == raw_fnv, f"{name}: contents are damaged")
        result[name] = raw
    return result


# The Base64 Swift files ------------------------------------------------------

TOKEN = re.compile(
    r'//[^\n]*|/\*.*?\*/|(?P<open>#*""")|(?P<text>"(?:[^"\\\n]|\\.)*")|(?P<word>[A-Za-z_]\w*)'
    r'|(?P<number>\d[\w.]*)|(?P<mark>[^\s\w])',
    re.DOTALL)


def _tokens(source: str):
    """The file's strings, words and punctuation, without comments."""
    position = 0
    while match := TOKEN.search(source, position):
        position = match.end()
        if match["open"]:
            if match["open"] != '"""':
                raise MeshPackError("a raw string")
            end = source.find('"""', position)
            if end < 0:
                raise MeshPackError("an unclosed string")
            yield "string", source[position:end]
            position = end + 3
        elif match["text"]:
            yield "string", match["text"][1:-1]
        elif match["word"]:
            yield "word", match["word"]
        elif match["number"]:
            yield "number", match["number"]
        elif match["mark"]:
            yield match["mark"], match["mark"]


def parse_swift_meshes(source: str) -> dict[str, bytes]:
    """Every Base64 mesh of a generated Swift file, decoded: the pairs of a
    dictionary (`"name": \"\"\"…\"\"\"`) or of a list of tuples
    (`("name", \"\"\"…\"\"\")`) by their names, a constant of its own
    (`static let farStand = \"\"\"…\"\"\"`) by the constant's. A tuple of a string
    and numbers (where each cabin of the Ferris wheel hangs) is no mesh and is
    left out: it stays in Swift."""
    tokens = list(_tokens(source))
    meshes: dict[str, bytes] = {}
    names = set()  # the strings that are names, by position
    for i, (kind, text) in enumerate(tokens):
        if kind != "string" or i in names:
            continue
        after = [k for k, _ in tokens[i + 1:i + 3]]
        before = [k for k, _ in tokens[max(0, i - 3):i]]
        if after == [":", "string"] or (after == [",", "string"] and before[-1:] == ["("]):
            name, encoded = text, tokens[i + 2][1]
            names.add(i + 2)
        elif before == ["word", "word", "="] and tokens[i - 3][1] == "let":
            name, encoded = tokens[i - 2][1], text
        elif before[-1:] == ["("] and after in ([",", "number"], [",", "-"]):
            continue
        else:
            raise MeshPackError(f"a string that is neither a name nor a mesh: {text[:40]!r}")
        if "\\" in name or "\\" in encoded:
            raise MeshPackError(f"{name}: an escape in a string")
        if name in meshes:
            raise MeshPackError(f"{name}: twice in one file")
        try:
            meshes[name] = base64.b64decode("".join(encoded.split()), validate=True)
        except binascii.Error as error:
            raise MeshPackError(f"{name}: not Base64 ({error})") from None
    if not meshes:
        raise MeshPackError("no mesh in it")
    return meshes


ENUM_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def pack_path(swift_path: str | os.PathLike) -> str:
    """Where the pack of the enum in the Swift file `swift_path` is."""
    folder, file = os.path.split(os.fspath(swift_path))
    return os.path.join(folder, "Packs", os.path.splitext(file)[0] + ".m3mp")


def load_mesh_file(swift_path: str | os.PathLike) -> dict[str, bytes]:
    """The decoded meshes of the enum whose Swift file is `swift_path`, from
    its pack when there is one, else from the file. A pack has them in its
    index's order, not the order they were written in."""
    path = os.fspath(swift_path)
    stem, extension = os.path.splitext(os.path.basename(path))
    if extension != ".swift" or not ENUM_NAME.fullmatch(stem):
        raise MeshPackError(f"not an enum's Swift file: {path!r}")
    if os.path.exists(pack_path(path)):
        return read_pack(pack_path(path))
    with open(path, encoding="utf-8") as file:
        source = file.read()
    try:
        return parse_swift_meshes(source)
    except MeshPackError as error:
        raise MeshPackError(f"{path}: {error}") from None


def load_mesh_enum(repo_root: str | os.PathLike, enum_name: str) -> dict[str, bytes]:
    """The decoded meshes of one `Map3DMeshData` enum, from its pack when there
    is one, else from its Swift file."""
    if not ENUM_NAME.fullmatch(enum_name):
        raise MeshPackError(f"not an enum's name: {enum_name!r}")
    return load_mesh_file(os.path.join(os.fspath(repo_root), MESH_DATA, enum_name + ".swift"))


# What the tools that make meshes write ---------------------------------------

PACK_HELP = ("write the meshes to Packs/<enum>.m3mp beside --out, which then only names them (decision 2374); "
             "done without asking when that pack is already there")


def packed_shell(source: str, enum: str, members: str = "") -> str:
    """The Swift file left beside the pack: the opening comments of the
    generated `source` and the enum, reading its pack (`Map3DPackedMeshes`,
    which gives it `encoded`). `members` is Swift for whatever else the enum
    offers; leaving out a property the game may read is an error."""
    head, found, _ = source.partition(f"public enum {enum} {{")
    if not found:
        raise MeshPackError(f"no `public enum {enum}` in what was to be packed")
    offered = set(re.findall(r"\bstatic (?:let|var) (\w+)", source)) - {"encoded"}
    missing = offered - set(re.findall(r"\bstatic (?:let|var) (\w+)", members))
    if missing:
        raise MeshPackError(f"{enum}: {', '.join(sorted(missing))} would be lost with the meshes moved to a pack")
    body = "{\n" + members.strip("\n") + "\n}" if members else "{}"
    return f"{head.rstrip()}\n// Its meshes are in Packs/{enum}.m3mp (decision 2374).\n\npublic enum {enum}: Map3DPackedMeshes {body}\n"


def write_mesh_source(path: str | os.PathLike, source: str, pack: bool = False, members: str = "") -> None:
    """Writes the generated Swift file `source` to `path`. With `pack`, or when
    the enum already has a pack (the game would go on drawing the old one),
    its meshes go to the pack and `path` gets `packed_shell`."""
    path = os.fspath(path)
    packed = pack_path(path)
    if pack or os.path.exists(packed):
        meshes = parse_swift_meshes(source)
        source = packed_shell(source, os.path.splitext(os.path.basename(path))[0], members)
        os.makedirs(os.path.dirname(packed), exist_ok=True)
        write_pack(packed, meshes)
        print(f"{packed}: {len(meshes)} meshes, {os.path.getsize(packed)} bytes")
    with open(path, "w", encoding="utf-8") as file:
        file.write(source)


def constants(*names: str) -> str:
    """`members` for meshes the enum offers as constants of their own.
    `#function` is the property's name: a string here would read as a mesh
    left in the Swift file (`parse_swift_meshes`)."""
    return "\n".join(f"    public static var {name}: String {{ encoded[#function] ?? String() }}" for name in names)


def take_pack_flag(arguments: list[str]) -> tuple[list[str], bool]:
    """`arguments` without `--pack`, and whether it was there: for the tools
    that take their arguments by position."""
    return [argument for argument in arguments if argument != "--pack"], "--pack" in arguments


# Command line ----------------------------------------------------------------


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Read and write M3MP v1 mesh packs (decision 2367).")
    commands = parser.add_subparsers(dest="command", required=True)
    pack = commands.add_parser("pack", help="write <enum>.m3mp for each enum")
    pack.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    pack.add_argument("--out", required=True, help="the folder the packs go to")
    pack.add_argument("enums", nargs="+", metavar="ENUM")
    listing = commands.add_parser("list", help="verify a pack and list what it holds")
    listing.add_argument("file")
    move = commands.add_parser("move", help="move the meshes of generated Swift files into their packs")
    move.add_argument("files", nargs="+", metavar="FILE.swift")
    arguments = parser.parse_args(argv)
    try:
        if arguments.command == "pack":
            for name in arguments.enums:
                entries = load_mesh_enum(arguments.root, name)
                path = os.path.join(arguments.out, name + ".m3mp")
                write_pack(path, entries)
                print(f"{path}: {len(entries)} meshes, {os.path.getsize(path)} bytes")
        elif arguments.command == "move":
            for path in arguments.files:
                with open(path, encoding="utf-8") as file:
                    source = file.read()
                write_mesh_source(path, source, pack=True)
        else:
            for name, raw in read_pack(arguments.file).items():
                print(f"{len(raw):>10}  {name}")
    except (MeshPackError, OSError) as error:
        print(f"meshpack: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
