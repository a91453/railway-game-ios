#!/usr/bin/env python3
"""Google Play size budget of an Android App Bundle (decisions 1758 and 2250).

    python3 -I tools/android-probe/check-aab-size.py [--warn-mb N] [--max-mb N] [--pack-warn-mb N] [--pack-max-mb N] FILE.aab
    python3 -I tools/android-probe/check-aab-size.py --selftest

Reads the bundle's ZIP central directory with Python's standard library only
(nothing is unpacked) and adds up every entry's compressed and uncompressed
size by module: `base/` and any other top-level module directory (an asset
pack or a feature module). `BUNDLE-METADATA/`, `META-INF/` and
`BundleConfig.pb` are tooling Play does not deliver and are listed apart.

The base module is broken down into dex, native libraries per ABI, assets,
resources (`res/` and `resources.pb`) and the rest (manifest, root files).
It also prints, per ABI, the base with only that ABI's libraries: roughly
what one device downloads after Play splits the bundle.

The budget is judged on the whole base's compressed size, every ABI
counted, which is never less than what one device gets:

- above --warn-mb (default 200, where Play asks before a download over a
  mobile connection) it prints a WARNING and still passes;
- above --max-mb (default 450, a margin under Play's 500 MB cap on a base
  module's compressed download) it FAILS.

Every other module, an on-demand asset pack since decision 2232, is judged by
itself on its compressed size, for Play takes no asset pack above 1.5 GB:

- above --pack-warn-mb (default 1024) it prints a WARNING and still passes:
  time to split that region before it grows further;
- above --pack-max-mb (default 1430) it FAILS. An MB here is 1024 * 1024
  bytes, so that is just under 1.5 GB counted in thousands, the smaller of
  the two ways Play may mean it.

Exits 0 on pass or warning, 1 on failure or an unreadable bundle, 2 on bad
arguments.
"""

import io
import re
import sys
import zipfile

MB = 1024 * 1024
DEFAULT_WARN_MB = 200.0
DEFAULT_MAX_MB = 450.0
DEFAULT_PACK_WARN_MB = 1024.0
DEFAULT_PACK_MAX_MB = 1430.0
VERDICTS = ("pass", "warn", "fail")
TOOLING = ("BUNDLE-METADATA", "META-INF", "BundleConfig.pb")
BASE_LIB = re.compile(r"^lib/([^/]+)/[^/]+$")


class Entry:
    def __init__(self, name, compressed, uncompressed):
        self.name = name
        self.compressed = compressed
        self.uncompressed = uncompressed


def entries_of(stream):
    """The (non-directory) entries of a ZIP, sizes from its central directory."""
    with zipfile.ZipFile(stream) as archive:
        return [Entry(i.filename, i.compress_size, i.file_size)
                for i in archive.infolist() if not i.is_dir()]


def category_of(path):
    """A base entry's category, `path` relative to `base/`."""
    if path.startswith("dex/"):
        return "dex"
    lib = BASE_LIB.match(path)
    if lib:
        return "lib/" + lib.group(1)
    if path.startswith("assets/"):
        return "assets"
    if path.startswith("res/") or path == "resources.pb":
        return "resources"
    return "other"


def summarize(entries):
    """Sizes by module, by base category and the per-ABI base estimate."""
    modules = {}
    base = {}
    tooling = [0, 0]
    for e in entries:
        top, _, rest = e.name.partition("/")
        if top in TOOLING or e.name in TOOLING:
            tooling[0] += e.compressed
            tooling[1] += e.uncompressed
            continue
        if not rest:
            # A file at the bundle's root that is not tooling: counted with base.
            top, rest = "base", e.name
        sizes = modules.setdefault(top, [0, 0])
        sizes[0] += e.compressed
        sizes[1] += e.uncompressed
        if top == "base":
            sizes = base.setdefault(category_of(rest), [0, 0])
            sizes[0] += e.compressed
            sizes[1] += e.uncompressed
    abis = sorted(k[4:] for k in base if k.startswith("lib/"))
    all_libs = sum(v[0] for k, v in base.items() if k.startswith("lib/"))
    base_total = modules.get("base", [0, 0])[0]
    per_abi = {abi: base_total - all_libs + base["lib/" + abi][0] for abi in abis}
    return modules, base, tooling, per_abi


def fmt(size):
    return f"{size / MB:10.2f} MB"


def judge_packs(modules, warn_mb, max_mb, out):
    """Judges each module but the base by itself; returns the worst verdict."""
    packs = {name: sizes[0] for name, sizes in modules.items() if name != "base"}
    verdict = "pass"
    for name, size in sorted(packs.items()):
        if size > max_mb * MB:
            out(f"FAIL: asset pack {name} {size / MB:.2f} MB compressed is over the {max_mb:g} MB limit;"
                " Play takes no asset pack above 1.5 GB")
            verdict = "fail"
        elif size > warn_mb * MB:
            out(f"WARNING: asset pack {name} {size / MB:.2f} MB compressed is over {warn_mb:g} MB;"
                " split it before it nears Play's 1.5 GB limit")
            verdict = max(verdict, "warn", key=VERDICTS.index)
    if packs and verdict == "pass":
        largest = max(packs, key=packs.get)
        out(f"PASS: {len(packs)} asset pack(s), the largest {largest} {packs[largest] / MB:.2f} MB compressed"
            f" (warn above {warn_mb:g} MB, fail above {max_mb:g} MB each)")
    return verdict


def judge(entries, warn_mb=DEFAULT_WARN_MB, max_mb=DEFAULT_MAX_MB, out=print,
          pack_warn_mb=DEFAULT_PACK_WARN_MB, pack_max_mb=DEFAULT_PACK_MAX_MB):
    """Prints the breakdown; returns the worst of "pass", "warn" and "fail"."""
    modules, base, tooling, per_abi = summarize(entries)
    if "base" not in modules:
        out("FAIL: no base/ module in the bundle")
        return "fail"
    out(f"{'base module':<28}{'compressed':>14}{'uncompressed':>14}")
    order = ["dex"] + sorted(k for k in base if k.startswith("lib/")) + ["assets", "resources", "other"]
    for key in order:
        if key in base:
            label = "native libs " + key[4:] if key.startswith("lib/") else key
            out(f"  {label:<26}{fmt(base[key][0])}{fmt(base[key][1])}")
    total = modules["base"][0]
    out(f"  {'total base':<26}{fmt(total)}{fmt(modules['base'][1])}")
    for abi, size in per_abi.items():
        out(f"  {'base for ' + abi + ' only':<26}{fmt(size)}")
    others = sorted(k for k in modules if k != "base")
    if others:
        out("other modules (asset packs, feature modules)")
        for name in others:
            out(f"  {name + '/':<26}{fmt(modules[name][0])}{fmt(modules[name][1])}")
    if tooling[0] or tooling[1]:
        out(f"{'tooling (not delivered)':<28}{fmt(tooling[0])}{fmt(tooling[1])}")
    packs = judge_packs(modules, pack_warn_mb, pack_max_mb, out)
    if total > max_mb * MB:
        out(f"FAIL: base module {total / MB:.2f} MB compressed is over the {max_mb:g} MB limit")
        return "fail"
    if total > warn_mb * MB:
        out(f"WARNING: base module {total / MB:.2f} MB compressed is over {warn_mb:g} MB;"
            " Play asks before downloading it over a mobile connection")
        return max(packs, "warn", key=VERDICTS.index)
    out(f"PASS: base module {total / MB:.2f} MB compressed (warn above {warn_mb:g} MB, fail above {max_mb:g} MB)")
    return packs


def check_file(path, limits):
    print(path)
    try:
        with open(path, "rb") as f:
            entries = entries_of(f)
    except (OSError, zipfile.BadZipFile, ValueError) as e:
        print(f"FAIL: cannot read the bundle: {e}")
        return False
    return judge(entries, limits["--warn-mb"], limits["--max-mb"], pack_warn_mb=limits["--pack-warn-mb"],
                 pack_max_mb=limits["--pack-max-mb"]) != "fail"


def synthetic_bundle(files):
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in files:
            archive.writestr(zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0)), data)
    stream.seek(0)
    return stream


def selftest():
    quiet = lambda *_: None
    failures = 0
    total = 0

    def expect(label, got, want):
        nonlocal failures, total
        total += 1
        if got != want:
            failures += 1
            print(f"selftest FAIL: {label}: expected {want!r}, got {got!r}")

    small = [
        ("base/manifest/AndroidManifest.xml", b"m" * 100),
        ("base/dex/classes.dex", bytes(range(256)) * 40),
        ("base/lib/arm64-v8a/libGameCoreC.so", bytes(range(256)) * 400),
        ("base/lib/x86_64/libGameCoreC.so", bytes(range(256)) * 300),
        ("base/assets/scene3d/taipei_pack.m3da", bytes(range(256)) * 100),
        ("base/res/values/strings.xml", b"s" * 500),
        ("base/resources.pb", b"r" * 50),
        ("regionpack/assets/scene3d/kansai_pack.m3da", bytes(range(256)) * 900),
        ("BundleConfig.pb", b"\x0a\x00"),
        ("BUNDLE-METADATA/com.android.tools.build.debugsymbols/arm64-v8a/libGameCoreC.so.sym", b"y" * 9000),
    ]
    entries = entries_of(synthetic_bundle(small))
    modules, base, tooling, per_abi = summarize(entries)
    expect("modules", sorted(modules), ["base", "regionpack"])
    expect("base categories", sorted(base),
           ["assets", "dex", "lib/arm64-v8a", "lib/x86_64", "other", "resources"])
    expect("tooling uncompressed", tooling[1], 2 + 9000)
    expect("asset pack kept out of base", modules["base"][1], 100 + 10240 + 102400 + 76800 + 25600 + 500 + 50)
    expect("per-ABI estimate drops the other ABI",
           per_abi["arm64-v8a"], modules["base"][0] - base["lib/x86_64"][0])
    expect("real small bundle passes", judge(entries, out=quiet), "pass")
    # The same bundle against thresholds below its size, end to end.
    expect("small bundle over a tiny warn", judge(entries, warn_mb=0.0001, max_mb=10, out=quiet), "warn")
    expect("small bundle over a tiny max", judge(entries, warn_mb=0.00001, max_mb=0.0001, out=quiet), "fail")

    # Synthetic central-directory sizes: no 200 MB file is written.
    def sized(base_mb, pack_mb=0):
        listed = [Entry("base/manifest/AndroidManifest.xml", 1000, 3000),
                  Entry("base/assets/big.bin", int(base_mb * MB), int(base_mb * MB))]
        if pack_mb:
            listed.append(Entry("regionpack/assets/huge.bin", int(pack_mb * MB), int(pack_mb * MB)))
        return listed

    expect("199 MB base passes", judge(sized(199), out=quiet), "pass")
    expect("210 MB base warns", judge(sized(210), out=quiet), "warn")
    expect("460 MB base fails", judge(sized(460), out=quiet), "fail")
    expect("asset pack does not count against base", judge(sized(10, pack_mb=900), out=quiet), "pass")
    expect("--max-mb moves the limit", judge(sized(210), warn_mb=100, max_mb=150, out=quiet), "fail")
    expect("--warn-mb moves the warning", judge(sized(150), warn_mb=100, out=quiet), "warn")

    # Decision 2250: each asset pack by itself, against Play's 1.5 GB.
    def packed(base_mb, *pack_mbs):
        return sized(base_mb) + [Entry(f"pack_{i}/assets/part{j}.bin", int(mb * MB / 2), int(mb * MB / 2))
                                 for i, mb in enumerate(pack_mbs) for j in range(2)]

    expect("a pack at the warning line passes", judge(packed(10, 1024), out=quiet), "pass")
    expect("a pack past the warning line warns", judge(packed(10, 1025), out=quiet), "warn")
    expect("a pack at the limit only warns", judge(packed(10, 1430), out=quiet), "warn")
    expect("a pack past the limit fails", judge(packed(10, 1431), out=quiet), "fail")
    expect("the limit is no more than 1.5 GB", DEFAULT_PACK_MAX_MB * MB <= 1.5e9, True)
    expect("packs are not added together", judge(packed(10, 900, 900, 900), out=quiet), "pass")
    expect("one large pack among small ones fails", judge(packed(10, 5, 1500, 1100, 5), out=quiet), "fail")
    expect("a small pack does not excuse the base", judge(packed(460, 5), out=quiet), "fail")
    expect("a base warning stays with small packs", judge(packed(210, 5), out=quiet), "warn")
    expect("a base warning does not hide a large pack", judge(packed(210, 1500), out=quiet), "fail")
    expect("--pack-max-mb moves the limit", judge(packed(10, 60), pack_warn_mb=40, pack_max_mb=50, out=quiet), "fail")
    expect("--pack-warn-mb moves the warning", judge(packed(10, 60), pack_warn_mb=40, out=quiet), "warn")
    said = []
    judge(packed(10, 5, 1500), out=said.append)
    expect("the failure names the pack", [line for line in said if line.startswith("FAIL")][0].split()[3], "pack_1")
    expect("the real small bundle's pack over a tiny limit",
           judge(entries, pack_warn_mb=0.00001, pack_max_mb=0.0001, out=quiet), "fail")

    expect("no base module fails", judge([Entry("regionpack/a", 1, 1)], out=quiet), "fail")

    # Malformed archives fail to read, cleanly.
    for label, data in (("not a ZIP", b"PK\x03\x04 not really a zip"), ("empty file", b""),
                        ("cut ZIP", synthetic_bundle(small).getvalue()[:-30])):
        try:
            entries_of(io.BytesIO(data))
            got = "read"
        except (zipfile.BadZipFile, ValueError, OSError):
            got = "rejected"
        expect(f"malformed: {label}", got, "rejected")

    print(f"selftest: {total - failures} of {total} cases as expected")
    return failures == 0


def main(argv):
    if argv == ["--selftest"]:
        return 0 if selftest() else 1
    limits = {"--warn-mb": DEFAULT_WARN_MB, "--max-mb": DEFAULT_MAX_MB,
              "--pack-warn-mb": DEFAULT_PACK_WARN_MB, "--pack-max-mb": DEFAULT_PACK_MAX_MB}
    paths = []
    args = iter(argv)
    try:
        for arg in args:
            if arg in limits:
                limits[arg] = float(next(args))
            elif arg.startswith("-"):
                raise ValueError(arg)
            else:
                paths.append(arg)
    except (StopIteration, ValueError):
        paths = []
    if (not paths or not all(limit > 0 for limit in limits.values())
            or limits["--warn-mb"] > limits["--max-mb"] or limits["--pack-warn-mb"] > limits["--pack-max-mb"]):
        print("\n".join(__doc__.strip().splitlines()[2:4]), file=sys.stderr)
        return 2
    results = [check_file(path, limits) for path in paths]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
