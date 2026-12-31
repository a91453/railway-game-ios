#!/usr/bin/env python3
"""The tests a pull request's changed files reach (decision 1012, CI-AFFECTED).

Reads the changed files on stdin (one path per line), run in the repository
root, and prints

    tests=<class> <class> ...
    weight=<seconds of tests, by CLASS_WEIGHTS and CLASS_WEIGHT_PREFIXES>
    broad=<seconds of tests the broad tier would run>

or exits 3 with the reason on stderr when the change cannot be narrowed (the
caller then runs the broad tier, swift-shards.sh plan, as before).

swift-shards.sh decide does not call it when the broad tier is full (GameCore,
the package, the CI scripts, a shared test file, two edited campaigns;
decision 1012's later note): those pull requests run every shard. Run by
hand, BROAD_TIER=full still weighs the selection against every class.

What a file reaches, read as text like swift-shards.sh does (a top-level
declaration starts in column 0, the style of every Swift file here):

- A Swift file under Sources/: the names it declares at the top level (types,
  functions, constants), the members it adds to a type from elsewhere, and
  the members of its own types that are not too common a word to follow
  (MEMBER_FILES_LIMIT). The test files whose code names one of them are
  reached. Only direct users among the tests: a source file that calls the
  changed one is not followed (the reverse closure over the sources reaches
  every test through the session and scene types; measured on 40 pull
  requests, 2026-11-26). The push run on main after the merge runs the
  broad tier, which catches what this leaves out, and the nightly run runs
  everything.
- A mesh pack, Sources/Map3DMeshData/Packs/<Enum>.m3mp (decision 2367): what
  <Enum>.swift beside it reached or would reach, by the enum's name, which
  the pack's reader names too (`Map3DMeshPack.named("<Enum>")`).
- A Swift file under Tests/: its own test classes, and what its names reach.
- A test file reached: its classes run, and the names it declares (helpers,
  a campaign's static generator) reach further test files, until nothing new
  is reached (the test side is followed all the way, as fixture_readers does).
- Any other file (bundled data, a text resource, a fixture, a tool's file a
  test reads): the Swift files that name it in a string, by its file name,
  its name without the extension, or else its nearest folder whose name they
  name; those files count as changed. Nothing names it: the broad tier.
- Any changed file: the test classes whose files spell its path, or a folder
  above it, in a string (`"Sources/GamePresentation"`: a test that scans
  every source file for a pattern) run too.
- A file of the app outside its bundled data (RailwayGameApp/App, Views,
  the Metal shaders, the Xcode project; decision 1269): the package does not
  build it, so only the tests that read it as text are reached: those whose
  code spells its path or a folder above it in a string (also as the start
  of an interpolated one, `"RailwayGameApp/AssetPacks/\\(part).json"`), or
  the end of its path, from the file name on (`"Map3DShaders.metal"`,
  `"App/CabAnnouncerSpeaker.swift"`). Nothing reads it: nothing runs for it.
- A list of landmarks to which the pull request only adds landmarks of its own
  (ADDED_LISTS; decision 2434): the tests that read the whole list, those
  that look up a landmark within NEAR_METRES of a new one, and those whose
  landmark cannot be told; not the ones that only look up a landmark of their
  own elsewhere, which a new line cannot change. A test file whose only
  change is lines added to its tests or its lists of names: its classes and
  what the changed members reach, not its other helpers' users. Both need
  the diff against the base (AFFECTED_BASE, or HEAD^1 of a merge commit); when
  there is none, or a line that was there is changed, removed or moved, the
  file is followed whole as above.
- A Japanese table, Translations/Japanese_*.swift: also the tests that read
  the whole table through TranslationTable (decision 2434).
- Package.swift, Package.resolved, the CI scripts, ci.yml, a deleted Swift
  file, a file whose declarations cannot be followed by name (a top-level
  operator, statements at the top level): the broad tier.

SMOKE always runs beside the reached tests: the golden scenarios, the saves
and replays every build must still read, the world's state machine, a new
game on every start map, the bundled data's loading and the pull request
timetable checkup: whether the change broke the main body of the game.

A narrowed selection is used only when it is at most NARROW_SHARE of what the
broad tier runs; otherwise the broad tier's even shards are no slower.
"""
import math
import os
import re
import subprocess
import sys

SMOKE = [
    "GoldenScenarioTests", "SavedGameTests", "ReplayFixtureTests",
    "WorldStateMachineTests", "Map3DOpenEveryStartTests",
    "RealWorldDataLoadTests", "TimetableCheckupTests",
    "TimetableCheckupTaiwanTests",
]
NARROW_SHARE = 0.5
TEST_METHOD = re.compile(r"^test[A-Z0-9_]")
# A member name declared in more files than this (id, name, count, body) is
# too common a word to say who uses the type; the type's own name still is.
MEMBER_FILES_LIMIT = 12
# Files a broad tier always runs everything for.
FULL_PATHS = re.compile(r"^(Package\.swift|Package\.resolved|\.github/scripts/|\.github/workflows/ci\.yml$)")
# Paths that can change what the package builds or tests (relevant_paths).
# A path in a test's string literal, as a test that reads files spells it.
PATH_LITERAL = re.compile(r'"((?:Sources|Tests|RailwayGameApp|GoldenScenarios|SaveFixtures|ReplayFixtures)(?:/[^"\\\s]*)?)"')
PACKAGE_PATHS = re.compile(r"^(Sources/|Tests/|GoldenScenarios/|SaveFixtures/|ReplayFixtures/|RailwayGameApp/Resources/)")
# The app's own files outside its bundled data (decision 1269): the package
# does not build them, but source scans read them as text.
APP_PATHS = re.compile(r"^RailwayGameApp/(?!Resources/)")
# The start of an interpolated path: "RailwayGameApp/AssetPacks/\(part).json".
PATH_PREFIX_LITERAL = re.compile(r'"((?:Sources|Tests|RailwayGameApp|GoldenScenarios|SaveFixtures|ReplayFixtures)(?:/[^"\\\s]*)?)/\\\(')
# The end of a path from its file name on, as a test that reads one file of
# a folder it already holds spells it: "Map3DShaders.metal".
TAIL_LITERAL = re.compile(r'"([^"\\\s]*\.[A-Za-z0-9]+)"')

# A pack of the meshes of one Map3DMeshData enum (decision 2367).
MESH_PACK = re.compile(r"^Sources/Map3DMeshData/Packs/([A-Za-z_]\w*)\.m3mp$")

# A test that spells a folder of tools/ (decision 2434): "tools/landmarks/locks".
TOOLS_LITERAL = re.compile(r'"(tools/[^"\\\s]*)"')


class AddedList:
    """A list a new landmark adds its line to (decision 2434)."""

    def __init__(self, opening, whole, guards=()):
        self.opening = opening          # the line the list starts at
        self.whole = re.compile(whole)  # what a test reading more than one landmark of its own spells
        self.guards = guards            # the classes that run whatever the reading finds


ADDED_LISTS = {
    "Sources/GamePresentation/Map3DLandmarkRegistryList.swift": AddedList(
        "    static let landmarks: [Map3DLandmarkRegistration] = [",
        # Anything but Map3DLandmarkRegistry.registration(id), or the same by
        # hand: .landmarks.filter { $0.id == id }.
        r"\bMap3DLandmarkRegistry\b(?!\.registration\(|\.landmarks\.filter \{ \$0\.id == [\w.]+ \})",
        ("Map3DLandmarkRegistryTests", "Map3DStationLandmarksTests", "Map3DLandmarkGroundTests",
         "AndroidScene3DRegionalPacksTests")),
    "Sources/GamePresentation/Map3DSurveyedGround.swift": AddedList(
        "    static let grounds: [Map3DSurveyedGround] = [", r"\bMap3DSurveyedGrounds\b", ("Map3DLandmarkGroundTests",)),
    "Sources/GamePresentation/Map3DNeighbourCuts.swift": AddedList(
        "    static let cuts: [Map3DNeighbourCut] = [", r"\bMap3DNeighbourCuts\.(?:cuts|applied)\b", ("Map3DLandmarkGroundTests",)),
}
LIST_ENTRY = re.compile(r"^        ([A-Z]\w*)\.[a-z]\w*,\s*(?://.*)?$")
# A new landmark can change what a scene draws round another one near it: the
# tests of the landmarks this close (edge to edge) stay. The tests that look a
# landmark up build 500 m to 2.5 km round it, in chunks of 512 m.
NEAR_METRES = 5000
REGISTRATION = re.compile(r"(?<![\w`/])Map3DLandmarkRegistration\(")
NUMBER = r"(-?[0-9][0-9_]*(?:\.[0-9_]+)?)"
# The tests that read the whole Japanese table, by its files, its rows or its
# lookups (swift-shards-selftest.sh finds the notes tier's the same way).
JAPANESE_TABLE = re.compile(r"^Sources/GamePresentation/Translations/Japanese\w*\.swift$")
TABLE_READERS = re.compile(r"GamePresentation/Translations|japaneseSource|(?:japanese|table)\.entries|\bTranslationTable\.japanese\b")

MODIFIERS = r"(?:(?:public|internal|open|final|nonisolated|private|fileprivate|package|indirect)\s+)*"
ATTRIBUTES = r"(?:@\w+(?:\([^)]*\))?\s+)*"
TOP = re.compile(r"^" + ATTRIBUTES + MODIFIERS + r"(struct|enum|class|actor|protocol|typealias|func|let|var|extension)\s+([A-Za-z_]\w*)?")
MEMBER = re.compile(
    r"^    " + ATTRIBUTES
    + r"(?:(?:public|internal|static|class|mutating|nonmutating|override|nonisolated|final|convenience|required|lazy|private|fileprivate|package|indirect)\s+)*"
    + r"(func|var|let|case|struct|enum|class|actor|typealias|init|subscript)\b\s*([A-Za-z_]\w*)?")
WORD = re.compile(r"[A-Za-z_]\w*")
DOTTED = re.compile(r"\b([A-Z]\w*)\.([A-Za-z_]\w*)")


def tokens(line):
    """The words of a line, and its Type.member pairs."""
    return set(WORD.findall(line)) | {f"{a}.{b}" for a, b in DOTTED.findall(line)}


# GamePresentation's test modules (decision 1967; swift-shards.sh names them too).
PRESENTATION_MODULES = ("GamePresentationStandaloneTests", "GamePresentationTests")


class Unfollowed(Exception):
    pass


MULTILINE_OPEN = re.compile(r'(#*)"""')


def code_lines(text):
    """The lines without comments or multi-line string literal bodies.

    Differs from swift-shards.sh's bash code_lines (which only scans test files
    for XCTest class declarations): source files such as Translations/Japanese_*.swift
    embed #\"\"\"...\"\"\"# tables whose rows start at column 0 and would otherwise be
    misclassified as opaque top-level declarations (decision 1877, CIOPT-42).
    """
    out = []
    closing = None  # closing delimiter (e.g. '"""' or '"""#') while inside a multi-line string
    for line in text.splitlines():
        if closing is not None:
            idx = line.find(closing)
            if idx != -1:
                rest = line[idx + len(closing):]
                closing = None
                if rest.strip() and not re.match(r"\s*(//|/\*|\*)", rest):
                    out.append(re.sub(r"\s//.*$", "", rest))
            continue
        if re.match(r"\s*(//|/\*|\*)", line):
            continue
        stripped = re.sub(r"\s//.*$", "", line)
        match = MULTILINE_OPEN.search(stripped)
        if match:
            close_delim = '"""' + match.group(1)
            after_open = stripped[match.end():]
            # Keep the code before the opening delimiter (e.g. `static let ... =`).
            prefix = stripped[:match.start()]
            if close_delim in after_open:
                # Single-line triple-quoted string; keep prefix + trailing code after close.
                tail = after_open.split(close_delim, 1)[1]
                combined = prefix + tail
                if combined.strip():
                    out.append(combined)
            else:
                if prefix.strip():
                    out.append(prefix)
                closing = close_delim
            continue
        out.append(stripped)
    return out


def followable(name):
    """A name specific enough to say who uses it: a type's (capitalised) or a
    camel-case one. A one-word lower-case name (place, track, height, sets)
    is also every other file's local variable."""
    return len(name) >= 3 and any(c.isupper() for c in name)


class Block:
    """A top-level declaration and the lines up to the next one."""

    def __init__(self):
        self.declared = set()   # every name it declares, private ones too
        self.exported = set()   # the names another file can use
        self.owner = None       # the type it declares or extends in this file
        self.words = set()


class SwiftFile:
    def __init__(self, path):
        self.path = path
        self.module = path.split("/")[1]
        with open(path, encoding="utf-8", errors="replace") as handle:
            self.text = handle.read()
        lines = code_lines(self.text)
        self.code = "\n".join(lines)
        self.words = set(WORD.findall(self.code))
        self.opaque = None      # why the declarations cannot be followed
        self.classes = {}       # class name -> superclass (first inherited name)
        self.members = set()    # members of the file's own types
        self.blocks = []
        own = set()
        for line in lines:
            match = TOP.match(line)
            if match and match.group(1) != "extension" and match.group(2):
                own.add(match.group(2))
        top = None              # the current top-level declaration's first block
        block = None            # the block the lines go to: top, or one member
        extending = None        # the type an extension of another file's type extends
        inside_own = False
        private = False
        for line in lines:
            if re.match(r"^[A-Za-z@]", line) and not re.match(r"^@\w+(\([^)]*\))?\s*$", line):
                extending, inside_own = None, False
                if re.match(r"^(@testable\s+)?import\s", line):
                    continue
                top = block = Block()
                self.blocks.append(block)
                private = bool(re.match(r"^" + ATTRIBUTES + r"(private|fileprivate)\s", line))
                match = TOP.match(line)
                if not match or not match.group(2):
                    if not private:
                        self.opaque = self.opaque or f"a top-level line: {line.strip()[:60]}"
                    block.words |= tokens(line)
                    continue
                kind, name = match.groups()
                rest = line[match.end():]
                if kind == "extension":
                    # An extension of a test class from another file holds
                    # that class's tests.
                    block.owner = name
                    if name in own:
                        inside_own = True
                    else:
                        extending = name
                        # A conformance added to a type from elsewhere is
                        # used through that type.
                        if re.match(r"\s*[:<]", rest) or " where " in rest:
                            block.exported.add(name)
                else:
                    block.declared.add(name)
                    block.owner = name
                    if not private:
                        block.exported.add(name)
                    inside_own = kind in ("struct", "enum", "class", "actor", "protocol")
                    if kind == "class":
                        parent = re.match(r"\s*(?:<[^>]*>)?\s*:\s*([A-Za-z_]\w*)", rest)
                        self.classes[name] = parent.group(1) if parent else None
                block.words |= tokens(rest)
                continue
            if top is None:
                continue
            match = MEMBER.match(line) if (extending or inside_own) else None
            if not match:
                block.words |= tokens(line)
                continue
            # Each member of a type is a block of its own: a test reaches the
            # helper it calls, not every helper beside it.
            kind, name = match.groups()
            block = Block()
            block.owner = top.owner
            self.blocks.append(block)
            block.words |= tokens(line[match.end():])
            if name:
                block.declared.add(name)
            if private or re.match(r"^    " + ATTRIBUTES + r"(private|fileprivate)\s", line):
                continue
            if extending:
                # An init, subscript or operator is used through the type.
                if kind in ("init", "subscript") or not name:
                    block.exported.add(extending)
                else:
                    block.exported.add(name)
            elif name and kind not in ("init", "subscript"):
                self.members.add(name)
                if path.startswith("Tests/"):
                    # A test file's own type is used through its name
                    # (SavedGameTests.fixtures); its other members are tests.
                    block.exported.add(f"{top.owner}.{name}")
                else:
                    # A source type's members name it for the tests that
                    # reach it through an instance.
                    block.exported.add(name)
        for block in self.blocks:
            block.exported = {n for n in block.exported if followable(n)}
        # A file that only adds what no test can name to another file's type
        # (a model's encoded mesh) is reached through that type.
        if not any(b.exported for b in self.blocks):
            for block in self.blocks:
                if block.owner and block.owner not in own and followable(block.owner):
                    block.exported.add(block.owner)
        self.names = set().union(*(b.exported for b in self.blocks)) if self.blocks else set()


def git(*arguments):
    """What a git command prints, or None when it fails."""
    try:
        result = subprocess.run(["git", "-c", "core.quotePath=false", *arguments],
                                capture_output=True, timeout=60, check=True)
    except (OSError, subprocess.SubprocessError):
        return None
    return result.stdout.decode("utf-8", errors="replace")


class Change:
    """What the change does to a file, read against its base (decision 2434).

    `base` is None, and nothing is known, when there is no base to read: no
    git, a checkout that is not a merge commit and no AFFECTED_BASE (HEAD^1 of
    a plain commit is only the last of a branch's changes), or a changed file
    the comparison with the base does not show."""

    def __init__(self, paths):
        self.base = os.environ.get("AFFECTED_BASE") or None
        if self.base is None:
            parents = (git("rev-list", "--parents", "-n", "1", "HEAD") or "").split()
            if len(parents) >= 3:
                self.base = parents[1]
        if self.base is not None:
            shown = git("diff", "--name-only", "--no-renames", "--no-ext-diff", "-z", "--end-of-options", self.base)
            if shown is None or not set(paths) <= set(shown.split("\0")):
                self.base = None

    def before(self, path):
        """The file's text at the base, or None."""
        return git("show", "--end-of-options", f"{self.base}:{path}") if self.base else None

    def added_lines(self, path):
        """The numbers of the lines added to a file (from 1), when lines were
        added and no line that was there is changed or removed; else None."""
        if not self.base or self.before(path) is None:
            return None
        diff = git("diff", "-U0", "--no-color", "--no-renames", "--no-ext-diff", "--no-textconv",
                   "--end-of-options", self.base, "--", path)
        added = []
        for old, first, count in re.findall(r"^@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", diff or "", re.M):
            if old != "0":
                return None
            added.extend(range(int(first), int(first) + int(count or 1)))
        return added or None


def split_list(text, opening):
    """The lines before a list's elements, the elements and the lines after,
    or None when the list does not read as one element a line."""
    lines = text.split("\n")
    if lines.count(opening) != 1:
        return None
    start = lines.index(opening) + 1
    end = next((i for i in range(start, len(lines)) if lines[i] == "    ]"), None)
    return None if end is None else (lines[:start], lines[start:end], lines[end:])


def listed_types_added(before, after, opening):
    """The types whose members were added to a list as whole lines (comments
    and blank lines may be too), when that is all that changed between two
    texts of its file: the lines outside the list are the same, and the old
    ones inside are all there in their order. None otherwise."""
    old, new = split_list(before, opening), split_list(after, opening)
    if old is None or new is None or old[0] != new[0] or old[2] != new[2]:
        return None
    waiting = iter(old[1])
    expected = next(waiting, None)
    types = set()
    for line in new[1]:
        if line == expected:
            expected = next(waiting, None)
            continue
        entry = LIST_ENTRY.match(line)
        if entry:
            types.add(entry.group(1))
        elif line.strip() and not line.strip().startswith("//"):
            return None
    return types if expected is None and types else None


class Place:
    """Where a registered landmark stands, and how far it reaches."""

    def __init__(self, name, latitude, longitude, reach):
        self.name = name
        self.latitude, self.longitude, self.reach = latitude, longitude, reach

    def near(self, other):
        north = math.radians(self.latitude - other.latitude)
        east = math.radians(self.longitude - other.longitude) * math.cos(math.radians((self.latitude + other.latitude) / 2))
        return math.hypot(north, east) * 6_371_000 <= NEAR_METRES + self.reach + other.reach


def registered_place(text, start, constants):
    """(id, Place) of the registration whose arguments start at `start`; the
    place is None when its numbers are not written out, there or in the
    `latitude` and `longitude` its type declares once (`constants`, the
    type's text), and the id too when it is not."""
    arguments = re.sub(r"//[^\n]*", "", text[start:start + 100_000])
    depth, end = 1, 0
    for end, character in enumerate(arguments):
        depth += (character == "(") - (character == ")")
        if depth == 0:
            break
    arguments = arguments[:end]
    name = re.match(r'\s*id: "([^"\\]+)"', arguments)
    at = []
    for axis in ("latitude", "longitude"):
        value = re.search(rf"\b{axis}: (?:{NUMBER}|{axis})\s*,", arguments)
        numbers = [value.group(1)] if value and value.group(1) else re.findall(
            rf"^    (?:private )?static let (?:latitude = [^,\n]+, )?{axis}(?:: Double)? = {NUMBER}\s*(?:,|$|//)", constants, re.M)
        if value and len(numbers) == 1:
            at.append(float(numbers[0]))
    size = re.search(r"\bsize: \(" + NUMBER + r",\s*" + NUMBER + r",\s*" + NUMBER + r"\)", arguments)
    if not name:
        return None, None
    if len(at) != 2 or not size:
        return name.group(1), None
    # Half its diagonal: however it is turned, no part lies further out.
    reach = math.hypot(float(size.group(1)), float(size.group(2))) / 2
    return name.group(1), Place(name.group(1), *at, reach)


class Repository:
    def __init__(self):
        self.files = {}
        for root in ("Sources", "Tests"):
            for directory, _, names in os.walk(root):
                for name in sorted(names):
                    if name.endswith(".swift"):
                        path = os.path.join(directory, name)
                        self.files[path] = SwiftFile(path)
        self.literals = None
        self._naming_index = None
        self._places = None
        self.sources = [f for p, f in sorted(self.files.items()) if p.startswith("Sources/")]
        self.tests = [f for p, f in sorted(self.files.items()) if p.startswith("Tests/")]
        member_files = {}
        for f in self.sources:
            for name in f.members:
                member_files[name] = member_files.get(name, 0) + 1
        self.common = {n for n, k in member_files.items() if k > MEMBER_FILES_LIMIT}
        # Test classes: directly, or through another test class, an XCTestCase.
        parents = {}
        for f in self.tests:
            parents.update(f.classes)
        tested = {}

        def is_test(name, depth=0):
            if name == "XCTestCase":
                return True
            if name not in parents or depth > 20:
                return False
            if name not in tested:
                tested[name] = parents[name] is not None and is_test(parents[name], depth + 1)
            return tested[name]

        for f in self.tests:
            f.test_classes = {c for c in f.classes if is_test(c)}
        # A test class other test classes inherit from (SaveMutationChecks)
        # runs its checks under its subclasses' names; with no test of its
        # own, swift test lists nothing under it, so it stands for them.
        children = {}
        for f in self.tests:
            for c in f.test_classes:
                if parents[c] in parents:
                    children.setdefault(parents[c], set()).add(c)
        own_tests = {
            b.owner for f in self.tests for b in f.blocks
            if any(TEST_METHOD.match(n) for n in b.declared)
        }
        self.subclasses = {}
        for base in children:
            if base in own_tests:
                continue
            found, stack = set(), [base]
            while stack:
                for c in children.get(stack.pop(), ()):
                    if c not in found:
                        found.add(c)
                        stack.append(c)
            self.subclasses[base] = found
        for f in self.tests:
            f.test_classes = set().union(*(self.listed(c) for c in f.test_classes)) if f.test_classes else set()
        self.all_classes = {}
        for f in self.tests:
            for c in f.classes:
                if c in self.subclasses or not is_test(c):
                    continue
                self.all_classes[c] = f
        # Which test declarations name a word.
        self.index = {}
        for f in self.tests:
            for block in f.blocks:
                block.file = f
                for word in block.words:
                    self.index.setdefault(word, []).append(block)

    def listed(self, name):
        """The classes swift test lists for a test class: its subclasses for
        a base class with no test of its own, else the class."""
        return self.subclasses.get(name, {name})

    def path_readers(self, path):
        """The test files that read the file or a folder above it by its path
        (a test that scans every source file of a module for a pattern)."""
        if self.literals is None:
            self.literals = {
                f: (set(PATH_LITERAL.findall(f.text)), set(PATH_PREFIX_LITERAL.findall(f.text)),
                    set(TAIL_LITERAL.findall(f.text)))
                for f in self.tests
            }
        app = bool(APP_PATHS.match(path))
        return [
            f for f, (found, prefixes, tails) in self.literals.items()
            if any(path == lit or path.startswith(lit.rstrip("/") + "/") for lit in found)
            or any(path.startswith(lit + "/") for lit in prefixes)
            or (app and any(path.endswith("/" + tail.lstrip("/")) for tail in tails))
        ]

    def followed_names(self, f):
        if f.opaque:
            raise Unfollowed(f"{f.path}: {f.opaque}")
        names = f.names - (self.common & f.members)
        if not names:
            raise Unfollowed(f"{f.path}: declares nothing a test can name")
        return names

    def mesh_owners(self, enums):
        """The names of the GamePresentation files that name one of the mesh
        enums, and those files as text for the log."""
        refs = [f for f in self.sources if f.module == "GamePresentation" and (enums & f.words)]
        names = set().union(*(self.followed_names(f) for f in refs))
        return names, ", ".join(f.path for f in refs) or "no GamePresentation owner"

    def places(self):
        """The registered landmarks' places, by the type that registers them
        and by id; a landmark whose place cannot be read is None there."""
        if self._places is None:
            by_type, by_id = {}, {}
            for f in self.sources:
                if f.module != "GamePresentation" or "Map3DLandmarkRegistration(" not in f.text:
                    continue
                owners = [(m.start(), m.group(2)) for m in
                          re.finditer(r"^(?:public )?(?:final )?(enum|struct|class|extension) (\w+)", f.text, re.M)]
                for found in REGISTRATION.finditer(f.text):
                    begin, owner = next(((at, name) for at, name in reversed(owners) if at < found.start()), (0, None))
                    end = next((at for at, _ in owners if at > found.start()), len(f.text))
                    name, place = registered_place(f.text, found.end(), f.text[begin:end])
                    by_type.setdefault(owner, []).append(place)
                    if name:
                        by_id[name] = place
            self._places = by_type, by_id
        return self._places

    def spelled_places(self, f):
        """The places of the registered landmarks a test file spells, by type
        or by id (None for one whose place cannot be read)."""
        by_type, by_id = self.places()
        spelled = [place for name in f.words & by_type.keys() for place in by_type[name]]
        return spelled + [by_id[name] for name in re.findall(r'"([^"\\\s]+)"', f.code) if name in by_id]

    def added_to_list(self, path, paths, change):
        """The places of the landmarks a pull request adds to one of
        ADDED_LISTS, or None unless adding them is all it does to the file:
        each is a type one of the changed files declares, at a place that
        can be read."""
        before = change.before(path)
        if before is None:
            return None
        types = listed_types_added(before, self.files[path].text, ADDED_LISTS[path].opening)
        if types is None:
            return None
        declared = set().union(*(b.declared for p in paths if p.startswith("Sources/GamePresentation/") and p in self.files
                                 for b in self.files[p].blocks))
        by_type, _ = self.places()
        places = [place for name in types for place in by_type.get(name) or [None]]
        return places if types <= declared and None not in places else None

    def users_of_added(self, path, new):
        """The test files that name what a list's file declares, those a
        landmark added at `new` can reach and how many it cannot: a file is
        left out only when it never reads the whole list and every landmark
        it spells, one at least, stands further than NEAR_METRES away."""
        names, whole = self.followed_names(self.files[path]), ADDED_LISTS[path].whole
        _, by_id = self.places()
        reached, left = [], 0
        for f in self.tests:
            if not f.words & names:
                continue
            spelled = self.spelled_places(f)
            looked_up = re.findall(r'\bMap3DLandmarkRegistry\.registration\(\s*"([^"]*)"', f.code)
            if (whole.search(f.code) or not spelled or None in spelled or any(name not in by_id for name in looked_up)
                    or any(place.near(other) for place in spelled for other in new)):
                reached.append(f)
            else:
                left += 1
        return names, reached, left

    def member_at(self, f, number):
        """The blocks of the member of a test file's type that line `number`
        is inside, or None: read back to the nearest line indented like a
        member, which must open one."""
        lines = f.text.split("\n")
        at = number - 1
        while at >= 0 and (not lines[at].strip() or lines[at].startswith("     ")
                           or re.match(r"\s*(//|/\*|\*)", lines[at])):
            at -= 1
        opened = MEMBER.match(lines[at]) if at >= 0 else None
        if at == number - 1 or not opened or not opened.group(2):
            return None
        return opened.group(2), [b for b in f.blocks if opened.group(2) in b.declared]

    def changed_members(self, path, change):
        """The names that reach the users of the members a test file's change
        adds lines to, as (the names others use, the names used in the file),
        or None when the file must be followed whole. In a test any added line
        will do, for nothing calls a test; in anything else (a list of ids)
        only lines of plain strings and comments."""
        added = change.added_lines(path)
        f = self.files[path]
        if not added or f.opaque:
            return None
        # A class of another file that inherits one of these runs its tests.
        if any(parent in f.classes for other in self.tests if other is not f for parent in other.classes.values()):
            return None
        lines = f.text.split("\n")
        exported, inside = set(), set()
        for number in added:
            member = self.member_at(f, number)
            if member is None or not member[1]:
                return None
            name, blocks = member
            if not TEST_METHOD.match(name):
                if name in self.common or not re.match(r'^\s*(?:"[^"\\]*",?\s*)*(?://.*)?$', lines[number - 1]):
                    return None
            for block in blocks:
                exported |= block.exported
                inside |= block.declared - block.exported
        return exported, inside

    def _build_naming_index(self):
        """One-pass index of every path-component token matching ["/]TOKEN["/.]."""
        # Any token without ", /, or \n that matches ["/]TOKEN["/.] starts right
        # after " or / and ends right before ", /, or . on the same line.
        index = {}
        segment = re.compile(r'["/]([^"/\n]+)')
        for f in self.files.values():
            seen = set()
            text = f.text
            n = len(text)
            for m in segment.finditer(text):
                body = m.group(1)
                end_pos = m.end()
                if end_pos < n and text[end_pos] in ('"', "/"):
                    seen.add(body)
                if "." in body:
                    pos = body.find(".")
                    while pos != -1:
                        if pos > 0:
                            seen.add(body[:pos])
                        pos = body.find(".", pos + 1)
            for tok in seen:
                index.setdefault(tok, []).append(f)
        self._naming_index = index

    def naming(self, component):
        """The Swift files that name a path component in a string."""
        if not component or '"' in component or "/" in component or "\n" in component:
            pattern = re.compile(r'["/]' + re.escape(component) + r'["/.]')
            return [f for f in self.files.values() if pattern.search(f.text)]
        if self._naming_index is None:
            self._build_naming_index()
        return list(self._naming_index.get(component, ()))

    def reached_by_data(self, path):
        parts = path.split("/")
        if parts[0] in ("Sources", "Tests"):
            parts = parts[2:]
        elif parts[:2] == ["RailwayGameApp", "Resources"]:
            parts = parts[2:]
        base = parts[-1]
        stem = base.rsplit(".", 1)[0]
        candidates = [base] + ([stem] if stem != base and len(stem) >= 4 else [])
        candidates += [p for p in reversed(parts[:-1]) if len(p) >= 4]
        for component in candidates:
            hits = self.naming(component)
            if hits:
                return component, hits
        raise Unfollowed(f"{path}: no Swift file names it or its folders")


def weights_from(text):
    weights = {}
    for pair in text.split():
        if ":" in pair:
            name, value = pair.split(":", 1)
            try:
                weights[name] = int(value)
            except ValueError:
                pass
    return weights


def prefix_weights_from(text):
    prefixes = []
    for pair in text.split():
        if ":" in pair:
            prefix, value = pair.split(":", 1)
            if not prefix:
                continue
            try:
                prefixes.append((prefix, int(value)))
            except ValueError:
                pass
    return prefixes


def class_weight(name, weights, prefixes, default):
    if name in weights:
        return weights[name]
    for prefix, value in prefixes:
        if name.startswith(prefix):
            return value
    return default


def plan(paths, repo, log):
    names = set()
    classes = set()
    test_files = set()
    readers_of = {}
    change = Change(paths)
    # Names followed only inside one test file (decision 2434).
    within = []
    for path in paths:
        if FULL_PATHS.match(path):
            raise Unfollowed(f"{path}: the package or the CI scripts")
        if path.startswith("tools/"):
            hits = [f for f in repo.tests if path in f.text]
            if hits:
                test_files.update(f.path for f in hits)
                log(f"  {path}: read by {', '.join(f.path for f in hits)}")
            # Decision 2434: a test that reads a folder it is in (the lock
            # files, "tools/landmarks/locks"), through the member that
            # spells the folder.
            for f in repo.tests:
                if f in hits or '"tools/' not in f.code:
                    continue
                for number, line in enumerate(f.text.split("\n"), 1):
                    if not any(path.startswith(lit.rstrip("/") + "/") for lit in TOOLS_LITERAL.findall(line)):
                        continue
                    for c in f.test_classes:
                        readers_of.setdefault(c, path)
                    opened = MEMBER.match(line)
                    member = [b for b in f.blocks if opened and opened.group(2) in b.declared]
                    for block in member or f.blocks:
                        names |= block.exported
                    log(f"  {path}: its folder is read by {f.path}")
            continue
        if APP_PATHS.match(path):
            # Decision 1269: the tests that read it as text, and what their
            # names reach; nothing else of the package can see it.
            readers = repo.path_readers(path)
            test_files.update(f.path for f in readers)
            log(f"  {path}: read as text by {', '.join(f.path for f in readers) or 'no test'}")
            continue
        if not PACKAGE_PATHS.match(path):
            continue
        readers = [f for f in repo.path_readers(path) if f.path != path]
        if readers:
            for f in readers:
                for c in f.test_classes:
                    readers_of.setdefault(c, path)
            log(f"  {path}: its path is read by {', '.join(f.path for f in readers)}")
        if path.endswith(".swift") and path.startswith(("Sources/", "Tests/")):
            f = repo.files.get(path)
            if f is None:
                raise Unfollowed(f"{path}: deleted or renamed")
            if path.startswith("Sources/") and f.module not in ("GameCore", "GamePresentation", "Map3DMeshData"):
                raise Unfollowed(f"{path}: module {f.module}")
            added = repo.added_to_list(path, paths, change) if path in ADDED_LISTS else None
            if path.startswith("Tests/"):
                members = repo.changed_members(path, change)
                if members is None:
                    test_files.add(path)
                    log(f"  {path}: its own classes and what its names reach")
                else:
                    for c in f.test_classes:
                        readers_of.setdefault(c, path)
                    names |= members[0]
                    within += [(name, f) for name in members[1] - repo.common]
                    log(f"  {path}: its own classes and what the members with added lines reach")
            elif added is not None:
                found, reached, left = repo.users_of_added(path, added)
                within += [(name, user) for name in found for user in reached]
                for user in repo.tests:
                    if any(place and place.near(other) for place in repo.spelled_places(user) for other in added):
                        for c in user.test_classes:
                            readers_of.setdefault(c, f"{path} (a landmark near a new one)")
                for guard in ADDED_LISTS[path].guards:
                    if guard in repo.all_classes:
                        readers_of.setdefault(guard, path)
                log(f"  {path}: only adds {', '.join(sorted(place.name for place in added))}; "
                    f"{len(reached)} test files read the whole list or a landmark near them, "
                    f"{left} look up only landmarks elsewhere")
            else:
                if path in ADDED_LISTS:
                    log(f"  {path}: not only landmarks of this change added (or no base to tell by); followed whole")
                found = repo.followed_names(f)
                names |= found
                if f.module == "Map3DMeshData":
                    # Decision 1220: generated Base64 mesh files live in
                    # Map3DMeshData and are forwarded by their owner in
                    # GamePresentation. Follow 1 hop to the owner(s) naming
                    # this file's top-level enum(s) so narrowing stays exact.
                    owners = {b.owner for b in f.blocks if b.owner} or found
                    forwarded, via = repo.mesh_owners(owners)
                    names |= forwarded
                    log(f"  {path}: {len(found)} names (via {via})")
                else:
                    log(f"  {path}: {len(found)} names")
                if JAPANESE_TABLE.match(path):
                    for reader in repo.tests:
                        if TABLE_READERS.search(reader.code):
                            for c in reader.test_classes:
                                readers_of.setdefault(c, path)
            continue
        pack = MESH_PACK.match(path)
        if pack:
            if not os.path.exists(path):
                raise Unfollowed(f"{path}: deleted or renamed")
            # Decision 2367: by the enum's name, not by its folder's, which
            # only the reader (Map3DMeshPack.swift) names.
            enum = pack.group(1)
            forwarded, via = repo.mesh_owners({enum})
            if not forwarded and enum not in repo.index:
                raise Unfollowed(f"{path}: no Swift file names {enum}")
            names |= forwarded | {enum}
            beside = repo.files.get(f"Sources/Map3DMeshData/{enum}.swift")
            if beside:
                names |= repo.followed_names(beside)
            log(f"  {path}: the meshes of {enum} (via {via})")
            continue
        component, hits = repo.reached_by_data(path)
        for f in hits:
            if f.path.startswith("Tests/"):
                test_files.add(f.path)
            else:
                names |= repo.followed_names(f)
        log(f"  {path}: named as '{component}' by {len(hits)} Swift files")
    # The test side, followed to the end: a changed test file's classes, and
    # the declarations the names reach, through the names those declare
    # (a private helper only inside its own file).
    for path in test_files:
        f = repo.files[path]
        if f.opaque:
            raise Unfollowed(f"{f.path}: {f.opaque}")
        classes |= f.test_classes
        names |= f.names
    reason = {}
    queue = [(name, f, "changed") for name, f in within] + [(name, None, "changed") for name in sorted(names)]
    seen = set()
    hit = set()
    while queue:
        name, inside, why = queue.pop()
        if (name, inside) in seen:
            continue
        seen.add((name, inside))
        for block in repo.index.get(name, ()):
            if id(block) in hit or (inside is not None and block.file is not inside):
                continue
            hit.add(id(block))
            for owner in repo.listed(block.owner) if block.owner else ():
                if owner in repo.all_classes and owner not in classes:
                    classes.add(owner)
                    via = name if why == "changed" else f"{name} <- {why}"
                    reason[owner] = via if owner == block.owner else f"{via} (in {block.owner})"
            for other in block.exported:
                queue.append((other, None, name))
            for other in block.declared - block.exported - repo.common:
                queue.append((other, block.file, name))
    for c, path in readers_of.items():
        if c not in classes:
            classes.add(c)
            reason[c] = f"reads {path} by its path"
    plan.reason = reason
    return classes


def app_plans(paths, repo):
    """swift-shards.sh path_plan's line for each app file (decision 1269),
    as "<path>\t<tier>[ <test>...]": the GamePresentation test classes that
    read it (presentation), full when a test of another module does, none
    when no test does, and every GamePresentation test (both modules) when
    its readers cannot be followed."""
    def quiet(message):
        pass

    for path in paths:
        if not APP_PATHS.match(path):
            continue
        try:
            classes = plan([path], repo, quiet)
        except Unfollowed:
            line = "presentation " + " ".join(f"{m}.*" for m in PRESENTATION_MODULES)
        else:
            modules = {repo.all_classes[c].module for c in classes if c in repo.all_classes}
            if modules - set(PRESENTATION_MODULES):
                line = "full"
            elif classes:
                line = "presentation " + " ".join(sorted(classes))
            else:
                line = "none"
        print(f"{path}\t{line}")
    return 0


def main():
    paths = [line.strip() for line in sys.stdin if line.strip()]
    if sys.argv[1:] == ["--app-plans"]:
        return app_plans(paths, Repository())
    weights = weights_from(os.environ.get("CLASS_WEIGHTS", ""))
    prefixes = prefix_weights_from(os.environ.get("CLASS_WEIGHT_PREFIXES", ""))
    default = int(os.environ.get("CLASS_WEIGHT_DEFAULT", "1"))
    broad_tier = os.environ.get("BROAD_TIER", "full")
    broad_tests = os.environ.get("BROAD_TESTS", "").split()

    def log(message):
        print(message, file=sys.stderr)

    def weight(names):
        return sum(class_weight(c, weights, prefixes, default) for c in names)

    repo = Repository()
    try:
        reached = plan(paths, repo, log)
    except Unfollowed as reason:
        log(f"Narrowing: not possible ({reason}); the broad tier runs.")
        return 3
    if broad_tier == "full":
        broad = set(repo.all_classes)
    else:
        broad = set()
        for word in broad_tests:
            if word.endswith(".*"):
                module = word[:-2]
                broad |= {c for c, f in repo.all_classes.items() if f.module == module}
            else:
                broad.add(word)
    selected = (reached | set(SMOKE)) & set(repo.all_classes)
    narrow, wide = weight(selected), weight(broad)
    log(f"Narrowing: {len(reached)} classes reached and {len(SMOKE)} smoke classes, "
        f"{narrow} s of tests against the broad tier's {wide} s ({broad_tier}).")
    if wide and narrow > NARROW_SHARE * wide:
        log(f"Narrowing: more than {NARROW_SHARE:.0%} of the broad tier; the broad tier runs.")
        return 3
    for name in sorted(selected):
        log(f"  {name}: {plan.reason.get(name, 'smoke' if name in SMOKE else 'a changed test file')}")
    print("tests=" + " ".join(sorted(selected)))
    print(f"weight={narrow}")
    print(f"broad={wide}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
