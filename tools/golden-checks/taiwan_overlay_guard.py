#!/usr/bin/env python3
"""Decision 1573: keeps the Taiwan overlay's data out of this public
repository.

The repository holds only the overlay's generic reader
(Sources/GamePresentation/TaiwanOverlay*.swift), the public keys it
trusts and tests on made-up boxes. A pack itself is built, signed and
uploaded elsewhere. This tool walks Sources/, RailwayGameApp/, docs/,
Tests/ and tools/ and reports:

- overlay-file: a `*.twx` file, a `pack.sig`, or anything under a
  `MapPacks/taiwan-plus/` folder;
- overlay-magic: any file whose first bytes are the container's magic
  (`TWX1`), whatever its name;
- oversize-bin: a `.bin` file over 8 MiB (the largest map data the game
  ships is about half that);
- never-word: a word that must appear in no file at all (a local home
  folder name), and every word of `--terms FILE` (one per line, `#`
  comments), a list kept outside the repository so the words themselves
  are never committed;
- own-file-word: one of the overlay's own files (its reader, tests, this
  tool, decision 1573) naming a private repository, a local path, an
  account or a bot mention.

The words are assembled from pieces below so this file does not trip its
own check. Only the Python standard library is used.

    python3 -I tools/golden-checks/taiwan_overlay_guard.py            # report, exit 0
    python3 -I tools/golden-checks/taiwan_overlay_guard.py --check    # exit 1 on any finding
    python3 -I tools/golden-checks/taiwan_overlay_guard.py --selftest # cases in a temporary tree
    python3 -I tools/golden-checks/taiwan_overlay_guard.py --terms <file> --check
"""

import argparse
import os
import sys
import tempfile

SCAN_DIRS = ("Sources", "RailwayGameApp", "docs", "Tests", "tools")
SKIP_DIRS = {".build", ".git", "__pycache__", "DerivedData", "node_modules"}
MAGIC = b"TWX" + b"1"
BIN_LIMIT = 8 * 1024 * 1024
TEXT_LIMIT = 4 * 1024 * 1024

NEVER_WORDS = ("chien" + "linyeh",)
OWN_FILE_WORDS = (
    "Swift" + "RailMac",
    "update" + "/",
    "/" + "Users" + "/",
    "chien" + "linyeh",
    "railway-assets-" + "private",
    "railway-reference-" + "private",
    "duet-" + "ultra",
    "@" + "claude",
)


def is_own_file(relative):
    name = os.path.basename(relative)
    return (name.startswith("TaiwanOverlay") or name.startswith("taiwan_overlay")
            or relative.replace(os.sep, "/") == "docs/decisions/1573.md")


def files_under(root):
    for top in SCAN_DIRS:
        base = os.path.join(root, top)
        if not os.path.isdir(base):
            continue
        for directory, subdirectories, names in os.walk(base):
            subdirectories[:] = sorted(d for d in subdirectories if d not in SKIP_DIRS)
            for name in sorted(names):
                path = os.path.join(directory, name)
                if os.path.isfile(path) and not os.path.islink(path):
                    yield os.path.relpath(path, root)


def read_terms(path):
    if not path:
        return ()
    with open(path, encoding="utf-8") as handle:
        return tuple(line.strip() for line in handle if line.strip() and not line.lstrip().startswith("#"))


def text_of(path, size):
    if size > TEXT_LIMIT:
        return None
    with open(path, "rb") as handle:
        data = handle.read()
    if b"\0" in data[:8192]:
        return None
    return data.decode("utf-8", errors="ignore")


def scan(root, extra_terms=()):
    """Every finding as (rule, path, detail)."""
    findings = []
    for relative in files_under(root):
        path = os.path.join(root, relative)
        posix = relative.replace(os.sep, "/")
        name = os.path.basename(posix)
        size = os.path.getsize(path)
        if name.lower().endswith(".twx") or name == "pack.sig" or "/MapPacks/taiwan-plus/" in "/" + posix:
            findings.append(("overlay-file", posix, "overlay pack files stay out of this repository"))
        with open(path, "rb") as handle:
            if handle.read(len(MAGIC)) == MAGIC:
                findings.append(("overlay-magic", posix, "starts with the container's magic"))
        if name.lower().endswith(".bin") and size > BIN_LIMIT:
            findings.append(("oversize-bin", posix, "%d bytes (limit %d)" % (size, BIN_LIMIT)))
        text = text_of(path, size)
        if text is None:
            continue
        for word in NEVER_WORDS + tuple(extra_terms):
            if word in text:
                findings.append(("never-word", posix, "a word from the never list (%d chars)" % len(word)))
        if is_own_file(posix):
            for word in OWN_FILE_WORDS:
                if word in text:
                    findings.append(("own-file-word", posix, "an overlay file names %r" % word))
    return findings


def report(findings):
    if not findings:
        print("taiwan_overlay_guard: 0 findings")
        return
    print("taiwan_overlay_guard: %d finding(s)" % len(findings))
    for rule, path, detail in findings:
        print("- %s: %s (%s)" % (rule, path, detail))


def selftest():
    def tree(files):
        directory = tempfile.TemporaryDirectory()
        for relative, content in files.items():
            path = os.path.join(directory.name, relative)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as handle:
                if isinstance(content, int):
                    handle.truncate(content)
                else:
                    handle.write(content if isinstance(content, bytes) else content.encode("utf-8"))
        return directory

    clean = {
        "Sources/GamePresentation/TaiwanOverlayReader.swift": "// reader\n",
        "Tests/GamePresentationTests/TaiwanOverlayContainerTests.swift": "// boxes\n",
        "RailwayGameApp/Resources/MapPacks/hongkong/cab_stations.bin": 1024,
        "docs/decisions/1573.md": "### 1573. test\n",
        "docs/other.md": "railway-assets-" + "private is named in other docs\n",
    }
    cases = [
        ("clean tree", {}, None, []),
        ("a .twx file", {"RailwayGameApp/Resources/x.twx": b"\0\0"}, None, ["overlay-file"]),
        ("container magic under another name", {"Sources/data.dat": MAGIC + b"\1\0"}, None, ["overlay-magic"]),
        ("a pack signature", {"RailwayGameApp/pack.sig": b"\1" * 64}, None, ["overlay-file"]),
        ("a taiwan-plus pack folder", {"RailwayGameApp/Resources/MapPacks/taiwan-plus/pack.json": "{}"}, None,
         ["overlay-file"]),
        ("an oversize .bin", {"RailwayGameApp/Resources/big.bin": BIN_LIMIT + 1}, None, ["oversize-bin"]),
        ("a .bin at the limit", {"RailwayGameApp/Resources/edge.bin": BIN_LIMIT}, None, []),
        ("own file names a private repository",
         {"Sources/GamePresentation/TaiwanOverlayReader.swift": "// railway-reference-" + "private\n"}, None,
         ["own-file-word"]),
        ("own decision names a local path", {"docs/decisions/1573.md": "see /" + "Users/x\n"}, None, ["own-file-word"]),
        ("never word anywhere", {"docs/note.md": "chien" + "linyeh\n"}, None, ["never-word"]),
        ("a private term from --terms", {"tools/x/readme.md": "made-up-term-xyz here\n"}, "made-up-term-xyz",
         ["never-word"]),
        ("a term only in a binary is not text", {"tools/x/blob.dat": b"\0made-up-term-xyz"}, "made-up-term-xyz", []),
        ("build folders are skipped", {"Tests/.build/y.twx": b"\0"}, None, []),
    ]
    failures = 0
    for title, extra, term, expected in cases:
        files = dict(clean)
        files.update(extra)
        directory = tree(files)
        try:
            found = sorted(rule for rule, _, _ in scan(directory.name, (term,) if term else ()))
        finally:
            directory.cleanup()
        ok = found == sorted(expected)
        failures += 0 if ok else 1
        print("%s %s: expected %s, found %s" % ("ok  " if ok else "FAIL", title, expected, found))
    with tempfile.TemporaryDirectory() as directory:
        terms = os.path.join(directory, "terms.txt")
        with open(terms, "w", encoding="utf-8") as handle:
            handle.write("# comment\n\nalpha-term\n  beta-term  \n")
        ok = read_terms(terms) == ("alpha-term", "beta-term")
        failures += 0 if ok else 1
        print("%s --terms file read" % ("ok  " if ok else "FAIL"))
    print("selftest: %d case(s), %d failure(s)" % (len(cases) + 1, failures))
    return failures == 0


def main():
    parser = argparse.ArgumentParser(description="Keeps Taiwan overlay data out of the public repository (decision 1573).")
    parser.add_argument("--check", action="store_true", help="exit 1 on any finding")
    parser.add_argument("--selftest", action="store_true", help="run the cases in a temporary tree")
    parser.add_argument("--terms", help="a file of extra never-words, one per line, kept outside the repository")
    parser.add_argument("--root", default=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
    arguments = parser.parse_args()
    if arguments.selftest:
        return 0 if selftest() else 1
    findings = scan(arguments.root, read_terms(arguments.terms))
    report(findings)
    return 1 if arguments.check and findings else 0


if __name__ == "__main__":
    sys.exit(main())
