#!/usr/bin/env python3
"""Android 16 KB page check of an APK, AAB or AAR (decisions 1704 and 2605).

    python3 -I tools/android-probe/check-apk-16kb.py [--no-require] [--require-debug-symbols] [--allow-x86-64] FILE...
    python3 -I tools/android-probe/check-apk-16kb.py --selftest

Reads every native library in the archive (`lib/<abi>/*.so` of an APK,
`base/lib/<abi>/*.so` of an App Bundle, `jni/<abi>/*.so` of an AAR) and its
ELF64 program headers, with Python's standard library only:

1. every PT_LOAD's p_align is a power of two of at least 0x4000 (16 KB; a
   64 KB 0x10000 passes too), and p_vaddr and p_offset agree modulo it;
2. PT_GNU_RELRO: Android's linker makes read-only every page the segment
   touches, its start rounded down and its end rounded up. With 16 KB pages,
   that range must hold no byte of a writable or executable PT_LOAD outside
   the RELRO itself (that byte would lose its write or execute permission).
   A RELRO end that is only 4 KB aligned passes when nothing else lies in
   its last 16 KB page: each is printed, with where it ends;
3. an APK only: every `.so` is stored, not deflated, and its data starts at
   a multiple of 16384 in the file (what `zipalign -c -P 16` checks);
4. an APK or AAB, unless --no-require: GameCore's `libGameCoreC.so`,
   Filament's `libfilament-jni.so` and MapLibre's `libmaplibre*.so` are
   there for both arm64-v8a and x86_64 in a debug APK, or for arm64-v8a only
   in a Google Play release AAB (decision 2605; x86_64 in an AAB fails unless
   --allow-x86-64 is given for an opt-in -PandroidIncludeX86InRelease=true
   build);
5. an AAB with --require-debug-symbols (decision 1739): it holds
   `BundleConfig.pb`, and its native debug symbols,
   `BUNDLE-METADATA/com.android.tools.build.debugsymbols/<abi>/`, hold a
   non-empty `libGameCoreC.so.sym` or `.so.dbg` for each required ABI
   (arm64-v8a by default; arm64-v8a and x86_64 with --allow-x86-64). Any
   other archive fails with the flag.

32-bit libraries (armeabi-v7a, x86) are listed and not judged: 16 KB page
devices run 64-bit code. Exits 1 when anything fails.
"""

import io
import re
import struct
import sys
import zipfile

PAGE = 0x4000
PT_LOAD = 1
PT_GNU_RELRO = 0x6474E552
PF_X = 1
PF_W = 2
APK_REQUIRED_ABIS = ("arm64-v8a", "x86_64")
AAB_REQUIRED_ABIS = ("arm64-v8a",)
REQUIRED_ABIS = APK_REQUIRED_ABIS
REQUIRED_LIBS = (
    ("libGameCoreC.so", re.compile(r"libGameCoreC\.so")),
    ("libfilament-jni.so", re.compile(r"libfilament-jni\.so")),
    ("libmaplibre*.so", re.compile(r"libmaplibre[^/]*\.so")),
)
LIBRARY = re.compile(r"^(?:base/)?(?:lib|jni)/([^/]+)/([^/]+\.so)$")
DEBUG_SYMBOLS = re.compile(r"^BUNDLE-METADATA/com\.android\.tools\.build\.debugsymbols/([^/]+)/([^/]+\.so)\.(?:sym|dbg)$")
REQUIRED_SYMBOLS = ("libGameCoreC.so",)


def page_down(value):
    return value & ~(PAGE - 1)


def page_up(value):
    return (value + PAGE - 1) & ~(PAGE - 1)


def program_headers(data):
    """The program headers of an ELF64 file, or None for a 32-bit one."""
    if len(data) < 64 or data[:4] != b"\x7fELF":
        raise ValueError("not an ELF file")
    if data[4] == 1:
        return None
    if data[4] != 2:
        raise ValueError(f"unknown ELF class {data[4]}")
    order = {1: "<", 2: ">"}.get(data[5])
    if order is None:
        raise ValueError(f"unknown ELF byte order {data[5]}")
    phoff = struct.unpack_from(order + "Q", data, 0x20)[0]
    phentsize, phnum = struct.unpack_from(order + "HH", data, 0x36)
    if phnum and phentsize < 56:
        raise ValueError(f"program header entries of {phentsize} bytes")
    if phoff + phnum * phentsize > len(data):
        raise ValueError("program headers past the end of the file")
    headers = []
    for index in range(phnum):
        p_type, p_flags, p_offset, p_vaddr, _, p_filesz, p_memsz, p_align = struct.unpack_from(
            order + "IIQQQQQQ", data, phoff + index * phentsize
        )
        headers.append(
            {"type": p_type, "flags": p_flags, "offset": p_offset, "vaddr": p_vaddr,
             "filesz": p_filesz, "memsz": p_memsz, "align": p_align}
        )
    return headers


def check_elf(data):
    """(problems, summary) of one library's program headers."""
    headers = program_headers(data)
    if headers is None:
        return [], "32-bit, not judged (16 KB devices run 64-bit code)"
    problems = []
    loads = [h for h in headers if h["type"] == PT_LOAD]
    if not loads:
        problems.append("no PT_LOAD segment")
    for index, load in enumerate(loads):
        align = load["align"]
        if align < PAGE or align & (align - 1):
            problems.append(f"LOAD {index} aligned to {align:#x}, not a power of two of 0x4000 or more")
        elif load["vaddr"] % align != load["offset"] % align:
            problems.append(f"LOAD {index}: vaddr {load['vaddr']:#x} and offset {load['offset']:#x} differ modulo {align:#x}")
    aligns = sorted({h["align"] for h in loads})
    summary = f"{len(loads)} LOAD, align {'/'.join(f'{a:#x}' for a in aligns)}"

    for relro in (h for h in headers if h["type"] == PT_GNU_RELRO):
        start, end = relro["vaddr"], relro["vaddr"] + relro["memsz"]
        protected = (page_down(start), page_up(end))
        home = next((i for i, l in enumerate(loads) if l["vaddr"] <= start and end <= l["vaddr"] + l["memsz"]), None)
        clash = []
        for index, load in enumerate(loads):
            if not load["flags"] & (PF_W | PF_X):
                continue
            low, high = load["vaddr"], load["vaddr"] + load["memsz"]
            # The load's bytes outside the RELRO, inside the pages made read-only.
            for piece_low, piece_high in ((low, min(high, start)), (max(low, end), high)):
                if piece_low < piece_high and piece_low < protected[1] and protected[0] < piece_high:
                    clash.append(f"LOAD {index} at {max(piece_low, protected[0]):#x}")
        if home is None:
            where = "outside every LOAD"
            problems.append(f"GNU_RELRO {start:#x}-{end:#x} lies outside every LOAD")
        elif loads[home]["vaddr"] == start and loads[home]["memsz"] == relro["memsz"]:
            where = f"= LOAD {home}"
        else:
            where = f"in LOAD {home}"
        if end % PAGE == 0:
            tail = "end 16 KB aligned"
        else:
            following = [l["vaddr"] for l in loads if l["vaddr"] >= end]
            tail = f"end {end % PAGE:#x} into a 16 KB page, next LOAD at {min(following):#x}" if following else \
                f"end {end % PAGE:#x} into a 16 KB page, nothing after it"
        if clash:
            problems.append(
                f"GNU_RELRO {start:#x}-{end:#x} made read-only as {protected[0]:#x}-{protected[1]:#x} "
                f"with 16 KB pages takes in {', '.join(clash)}"
            )
        summary += f"; RELRO {start:#x}-{end:#x} {where}, {tail}, {'CLASH' if clash else 'clear'}"
    return problems, summary


def data_offset(stream, info):
    """Where an entry's data starts in the archive (after its local header)."""
    stream.seek(info.header_offset)
    header = stream.read(30)
    if header[:4] != b"PK\x03\x04":
        raise ValueError(f"no local header for {info.filename}")
    name_length, extra_length = struct.unpack_from("<HH", header, 26)
    return info.header_offset + 30 + name_length + extra_length


def check_archive(stream, name, require=True, debug_symbols=False, allow_x86_64=False):
    """(problems, lines) of one APK, AAB or AAR read from a binary stream."""
    kind = name.lower().rsplit(".", 1)[-1]
    required_abis = APK_REQUIRED_ABIS if (kind == "apk" or allow_x86_64) else AAB_REQUIRED_ABIS
    problems, lines, found, symbols = [], [], set(), {}
    with zipfile.ZipFile(stream) as archive:
        names = set(archive.namelist())
        for info in archive.infolist():
            symbol = DEBUG_SYMBOLS.match(info.filename)
            if symbol and info.file_size > 0:
                symbols.setdefault(symbol.group(1), set()).add(symbol.group(2))
            match = LIBRARY.match(info.filename)
            if not match:
                continue
            abi, library = match.groups()
            found.add((abi, library))
            entry = []
            try:
                elf_problems, summary = check_elf(archive.read(info))
            except ValueError as error:
                elf_problems, summary = [str(error)], "unreadable"
            entry += elf_problems
            if kind == "apk":
                offset = data_offset(stream, info)
                if info.compress_type != zipfile.ZIP_STORED:
                    entry.append("compressed in the APK (useLegacyPackaging must stay false)")
                elif offset % PAGE:
                    entry.append(f"data at offset {offset:#x}, not a multiple of 16384")
                summary += f"; stored at {offset:#x}" if info.compress_type == zipfile.ZIP_STORED else "; deflated"
            lines.append(f"  {'FAIL' if entry else 'ok  '} {info.filename}: {summary}")
            problems += [f"{info.filename}: {p}" for p in entry]
    if not found:
        problems.append("no native library found")
    if require and kind in ("apk", "aab"):
        for abi in required_abis:
            for label, pattern in REQUIRED_LIBS:
                if not any(a == abi and pattern.fullmatch(lib) for a, lib in found):
                    problems.append(f"{abi}/{label} is missing")
        if kind == "aab" and not allow_x86_64 and any(a == "x86_64" for a, _ in found):
            problems.append("x86_64 native libraries must not be packaged in a release AAB (decision 2605)")
    if debug_symbols:
        if kind != "aab":
            problems.append("native debug symbols are only checked in an .aab")
        else:
            if "BundleConfig.pb" not in names:
                problems.append("no BundleConfig.pb: not an Android App Bundle")
            for abi in required_abis:
                for library in REQUIRED_SYMBOLS:
                    if library not in symbols.get(abi, set()):
                        problems.append(f"no debug symbols {abi}/{library}.sym or .dbg in BUNDLE-METADATA")
            count = sum(len(v) for v in symbols.values())
            lines.append(f"  {'ok  ' if count else 'FAIL'} debug symbols: {count} libraries "
                         f"({', '.join(f'{abi} {len(v)}' for abi, v in sorted(symbols.items())) or 'none'})")
    return problems, lines


def check_file(path, require=True, debug_symbols=False, allow_x86_64=False):
    with open(path, "rb") as stream:
        problems, lines = check_archive(stream, path, require, debug_symbols, allow_x86_64)
    print(f"{path}:")
    for line in lines:
        print(line)
    for problem in problems:
        print(f"  error: {problem}", file=sys.stderr)
    print(f"  {'FAILED' if problems else 'passed'}: {len(lines)} libraries, {len(problems)} problems")
    return not problems


# ---------------------------------------------------------------- self-test


def synthetic_elf(segments):
    """An ELF64 little-endian file holding only these program headers."""
    header = bytearray(64)
    header[:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<Q", header, 0x20, 64)
    struct.pack_into("<HH", header, 0x36, 56, len(segments))
    table = b"".join(
        struct.pack("<IIQQQQQQ", kind, flags, offset, vaddr, vaddr, filesz, memsz, align)
        for kind, flags, offset, vaddr, filesz, memsz, align in segments
    )
    return bytes(header) + table


def library(align=PAGE, relro_size=0x4CE0, data_vaddr=None):
    """Code, then RELRO as a LOAD of its own, then .data, as lld lays them out:
    each LOAD one alignment further on in memory than in the file."""
    relro_vaddr = 0x3320 + align
    relro_end = relro_vaddr + relro_size
    data_offset = 0x3320 + relro_size
    data_vaddr = data_vaddr if data_vaddr is not None else relro_end + align
    return synthetic_elf([
        (PT_LOAD, 5, 0, 0, 0x3320, 0x3320, align),
        (PT_LOAD, 6, 0x3320, relro_vaddr, relro_size, relro_size, align),
        (PT_LOAD, 6, data_offset, data_vaddr, 0xF8, 0x2D70, align),
        (PT_GNU_RELRO, 4, 0x3320, relro_vaddr, relro_size, relro_size, 1),
    ])


def synthetic_archive(entries):
    """A ZIP of (name, data, stored, aligned) entries, padded as zipalign would."""
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as archive:
        for name, data, stored, aligned in entries:
            info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_STORED if stored else zipfile.ZIP_DEFLATED
            start = stream.tell() + 30 + len(name.encode()) + 4
            padding = (-start) % PAGE + (0 if aligned else 8)
            info.extra = struct.pack("<HH", 0xD935, padding) + bytes(padding)
            archive.writestr(info, data)
    stream.seek(0)
    return stream


def selftest():
    cases = [
        ("16 KB LOAD, RELRO ending on a 16 KB page", library(), True),
        ("64 KB LOAD", library(align=0x10000, relro_size=0xCCE0), True),
        ("RELRO ending 4 KB into a page, next LOAD in the next page", library(relro_size=0x5CE0), True),
        ("4 KB LOAD", library(align=0x1000), False),
        ("LOAD aligned to 0x6000", library(align=0x6000), False),
        ("RELRO's last 16 KB page shared with .data", library(relro_size=0x5CE0, data_vaddr=0xD000), False),
        ("vaddr and offset disagree", synthetic_elf([(PT_LOAD, 5, 0x100, 0x200, 0x10, 0x10, PAGE)]), False),
        ("no LOAD", synthetic_elf([]), False),
    ]
    failures = 0
    for label, data, expected in cases:
        problems, summary = check_elf(data)
        if (not problems) != expected:
            failures += 1
            print(f"selftest FAIL: {label}: expected {'pass' if expected else 'fail'}, got {problems or summary}")
    elf32 = bytearray(library())
    elf32[4] = 1
    if check_elf(bytes(elf32))[0]:
        failures += 1
        print("selftest FAIL: a 32-bit library was judged")

    good = library()
    full = [(f"lib/{abi}/{lib}", good, True, True) for abi in APK_REQUIRED_ABIS
            for lib in ("libGameCoreC.so", "libfilament-jni.so", "libmaplibre.so")]
    arm64_only = [(f"lib/arm64-v8a/{lib}", good, True, True)
                  for lib in ("libGameCoreC.so", "libfilament-jni.so", "libmaplibre.so")]
    archives = [
        ("APK, every library stored and aligned", "app.apk", full, True, False, True),
        ("APK, one library 8 bytes off 16 KB", "app.apk", full[:-1] + [(full[-1][0], good, True, False)], True, False, False),
        ("APK, one library deflated", "app.apk", full[:-1] + [(full[-1][0], good, False, True)], True, False, False),
        ("APK, one library 4 KB aligned", "app.apk", full[:-1] + [(full[-1][0], library(align=0x1000), True, True)], True, False, False),
        ("APK, x86_64 MapLibre missing", "app.apk", full[:-1], True, False, False),
        ("APK, x86_64 MapLibre missing, --no-require", "app.apk", full[:-1], False, False, True),
        ("AAB, arm64-v8a only (decision 2605), offsets not judged", "app.aab",
         [("base/" + n, d, False, False) for n, d, _, _ in arm64_only], True, False, True),
        ("AAB, leaked x86_64 rejected by default (decision 2605)", "app.aab",
         [("base/" + n, d, False, False) for n, d, _, _ in full], True, False, False),
        ("AAB, both ABIs accepted with --allow-x86-64", "app.aab",
         [("base/" + n, d, False, False) for n, d, _, _ in full], True, True, True),
        ("AAR, jni, 32-bit ABI listed", "lib.aar",
         [("jni/arm64-v8a/libx.so", good, False, False), ("jni/x86/libx.so", bytes(elf32), False, False)], True, False, True),
        ("APK, no library", "app.apk", [("classes.dex", b"dex", True, True)], False, False, False),
    ]
    for label, name, entries, require, allow_x86_64, expected in archives:
        problems, _ = check_archive(synthetic_archive(entries), name, require, allow_x86_64=allow_x86_64)
        if (not problems) != expected:
            failures += 1
            print(f"selftest FAIL: {label}: expected {'pass' if expected else 'fail'}, got {problems}")

    # Decision 1739 & 2605: --require-debug-symbols on an App Bundle (arm64-v8a by default).
    bundle_arm64 = [("base/" + n, d, False, False) for n, d, _, _ in arm64_only] + [("BundleConfig.pb", b"\x0a\x00", False, False)]
    bundle_both = [("base/" + n, d, False, False) for n, d, _, _ in full] + [("BundleConfig.pb", b"\x0a\x00", False, False)]
    sym = "BUNDLE-METADATA/com.android.tools.build.debugsymbols/{}/{}"
    sym_arm64 = [(sym.format("arm64-v8a", "libGameCoreC.so.sym"), b"sym", False, False)]
    symbols_both = [(sym.format(abi, "libGameCoreC.so.sym"), b"sym", False, False) for abi in APK_REQUIRED_ABIS]
    bundles = [
        ("AAB, arm64-v8a symbols only (default)", "app.aab", bundle_arm64 + sym_arm64, False, True),
        ("AAB, arm64-v8a .dbg symbols", "app.aab",
         bundle_arm64 + [(sym.format("arm64-v8a", "libGameCoreC.so.dbg"), b"dbg", False, False)], False, True),
        ("AAB, no symbols", "app.aab", bundle_arm64, False, False),
        ("AAB, arm64-v8a symbols empty", "app.aab",
         bundle_arm64 + [(sym.format("arm64-v8a", "libGameCoreC.so.sym"), b"", False, False)], False, False),
        ("AAB, only another library's symbols", "app.aab",
         bundle_arm64 + [(sym.format("arm64-v8a", "libmaplibre.so.sym"), b"sym", False, False)], False, False),
        ("AAB, no BundleConfig.pb", "app.aab", bundle_arm64[:-1] + sym_arm64, False, False),
        ("AAB, both ABIs with --allow-x86-64", "app.aab", bundle_both + symbols_both, True, True),
        ("AAB, x86_64 symbols missing with --allow-x86-64", "app.aab", bundle_both + sym_arm64, True, False),
        ("AAB, x86_64 symbols empty with --allow-x86-64", "app.aab",
         bundle_both + sym_arm64 + [(symbols_both[1][0], b"", False, False)], True, False),
        ("APK with --require-debug-symbols", "app.apk", full, False, False),
    ]
    for label, name, entries, allow_x86_64, expected in bundles:
        problems, _ = check_archive(synthetic_archive(entries), name, True, True, allow_x86_64)
        if (not problems) != expected:
            failures += 1
            print(f"selftest FAIL: {label}: expected {'pass' if expected else 'fail'}, got {problems}")
    # Without the flag, an AAB with no symbols and no BundleConfig.pb still passes.
    if check_archive(synthetic_archive(bundle_arm64[:-1]), "app.aab", True, False)[0]:
        failures += 1
        print("selftest FAIL: an AAB was judged on its symbols without --require-debug-symbols")
    total = len(cases) + 1 + len(archives) + len(bundles) + 1
    print(f"selftest: {total - failures} of {total} cases as expected")
    return failures == 0


def main(argv):
    if argv == ["--selftest"]:
        return 0 if selftest() else 1
    flags = {"--no-require", "--require-debug-symbols", "--allow-x86-64"}
    require = "--no-require" not in argv
    debug_symbols = "--require-debug-symbols" in argv
    allow_x86_64 = "--allow-x86-64" in argv
    paths = [a for a in argv if a not in flags]
    if not paths or any(p.startswith("-") for p in paths):
        print("\n".join(__doc__.strip().splitlines()[2:4]), file=sys.stderr)
        return 2
    results = [check_file(path, require, debug_symbols, allow_x86_64) for path in paths]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
