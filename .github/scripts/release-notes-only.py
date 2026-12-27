#!/usr/bin/env python3
"""Does a pull request change only the release notes? (decision 1017)

    release-notes-only.py --base REV [--head REV]   prints notes=true or notes=false
    release-notes-only.py --selftest

The release pull request (decision 415) moves the next build's lines from
`Sources/GamePresentation/WhatsNewNext/` into `WhatsNew.entries` and
rewrites `.github/testflight-whats-new.md`. Because `WhatsNew.swift` is in
the app, every push of it rebuilt the app on a macOS runner (29.9 minutes
of a 31-minute run, CIOPT-17, 0.6.0's release pull request was pushed 8
times) and ran the GamePresentation tests its names reach. Nothing in those
lines can change what the app does but the text of the What's New card, so
such a pull request runs only the tests that read the entries (ci.yml's
`notes` tier) and no iOS job (ios-build.yml's changes job).

notes=true only when all of these hold; anything else, or anything that
cannot be read, is notes=false and the usual checks run:

- Every changed file (base..head, renames as a delete and an add) is one of
  - `Sources/GamePresentation/WhatsNew.swift`, changed (not added or
    deleted), and only inside the `entries` array: the file with the
    array's body taken out is the same before and after, and every line
    of the new body is one of the literal forms the entries are written in
    (BODY_LINES): an `Entry(`, its `id`, `items: [`, `fixes: [`, a
    `Line(` with its `english:` and `chinese:` string, the closers, a
    `//` comment or a blank line. A string with an interpolation (`\\(`)
    or a multi-line string is not a literal form.
  - `Sources/GamePresentation/Translations/Japanese_*.swift`, changed (not
    added or deleted), when only the Japanese of release-notes lines did
    (decision 2307; since decision 2284 every such line has one): the
    code around the table is the same before and after, every row is
    `English<TAB>Japanese` with nothing that ends the raw string or is an
    interpolation in it, no row is gone, and the English of every row
    added or changed is a line of `WhatsNew.entries` or `WhatsNewNext/`
    after the change, without a `{n}`. A row is then looked up by exactly
    that line, so no other screen's text can change. Any other sentence's
    row is notes=false: tests all over the package read those.
  - a `.txt` file in `Sources/GamePresentation/WhatsNewNext/new/` or
    `.../fixed/` (excluded from the package's target in Package.swift, so
    no build reads them; WhatsNewTests does),
  - `.github/testflight-whats-new.md` (read only by testflight.yml),
  - a Markdown file at the top level or anything under `docs/` (neither
    the app nor the package builds them; ci.yml's number check still runs
    for docs).
- At least one of the changed files is in `Sources/GamePresentation/`: a
  pull request of docs and the What to Test text alone is not one the
  Swift or iOS jobs run for anyway.

The Linux build (`swift build --build-tests -Xswiftc -warnings-as-errors`)
still compiles the new entries, so a typo in them is still red.
"""
import os
import re
import subprocess
import sys
import tempfile

WHATS_NEW = "Sources/GamePresentation/WhatsNew.swift"
NEXT_LINE = re.compile(r"Sources/GamePresentation/WhatsNewNext/(new|fixed)/[^/]+\.txt")
CURATED = ".github/testflight-whats-new.md"
JAPANESE = re.compile(r"Sources/GamePresentation/Translations/Japanese_(Other|A_C|D_K|L_O|P_S|T_Z)\.swift")
NEXT_FOLDER = "Sources/GamePresentation/WhatsNewNext"
ARRAY_START = "    public static let entries: [Entry] = ["
ARRAY_END = "    ]"

# A Swift string literal on one line with no interpolation: any character
# but a quote or a backslash, or a backslash and anything but `(`.
STRING = r'"(?:[^"\\]|\\[^(])*"'
BODY_LINES = [re.compile(pattern) for pattern in (
    r"",
    r"//.*",
    r"Entry\(",
    r"Line\(",
    r"\),?",
    r"id: " + STRING + ",",
    r"(items|fixes): \[",
    r"(items|fixes): \[\],?",
    r"\],?",
    r"english: " + STRING + ",",
    r"chinese: " + STRING + ",?",
)]
ENGLISH = re.compile(r"english: (" + STRING + r"),")

# A translation table's rows stand between these two lines, in a raw string
# (tools/translations/table.py): `\\`, `\t` and `\n` are the table's own
# escapes, `\#` is Swift's.
TABLE_START = re.compile(r'    static let japaneseSource_\w+ = #"""')
TABLE_END = '"""#'
ROW = re.compile(r"([^\x00-\x1f\x7f\\]|\\[\\tn])+\t([^\x00-\x1f\x7f\\]|\\[\\tn])+")


QUIET = False


def say(text):
    if not QUIET:
        print(text, file=sys.stderr)


def allowed_path(path):
    """Whether `path` is one of the files a release-notes change may touch."""
    if path == WHATS_NEW or path == CURATED or NEXT_LINE.fullmatch(path) or JAPANESE.fullmatch(path):
        return True
    if path.startswith("docs/"):
        return True
    return "/" not in path and path.endswith(".md")


def split_entries(text):
    """(before, body, after) of the entries array, or None when the file
    has not exactly one such array closed by a line of its own."""
    lines = text.split("\n")
    starts = [k for k, line in enumerate(lines) if line == ARRAY_START]
    if len(starts) != 1:
        return None
    start = starts[0]
    for end in range(start + 1, len(lines)):
        if lines[end] == ARRAY_END:
            return lines[:start + 1], lines[start + 1:end], lines[end:]
    return None


def entries_only(old, new):
    """Whether `new` differs from `old` only inside the entries array, and
    the new array holds only literal forms. Says why not on stderr."""
    old_parts, new_parts = split_entries(old), split_entries(new)
    if old_parts is None or new_parts is None:
        say(f"  {WHATS_NEW}: the entries array cannot be found.")
        return False
    if old_parts[0] != new_parts[0] or old_parts[2] != new_parts[2]:
        say(f"  {WHATS_NEW}: code outside the entries array changed.")
        return False
    for number, line in enumerate(new_parts[1], start=len(new_parts[0]) + 1):
        if not any(form.fullmatch(line.strip()) for form in BODY_LINES):
            say(f"  {WHATS_NEW}:{number}: not a literal entry line: {line.strip()}")
            return False
    return True


def split_table(text):
    """(the lines before the rows, the rows, the lines after them) of a
    translation table, or None when the file has not exactly one."""
    lines = text.split("\n")
    starts = [k for k, line in enumerate(lines) if TABLE_START.fullmatch(line)]
    if len(starts) != 1 or TABLE_END not in lines[starts[0]:]:
        return None
    start, end = starts[0] + 1, lines.index(TABLE_END, starts[0])
    return lines[:start], lines[start:end], lines[end:]


def unescape(text, escapes):
    """`text` with each backslash pair replaced as `escapes` says."""
    return re.sub(r"\\(.)", lambda pair: escapes.get(pair.group(1), pair.group(0)), text)


def table_rows(path, lines, first):
    """{English: Japanese} of a table's rows, or None (saying why) when a
    line is not one row of plain text or an English stands twice."""
    rows = {}
    for number, line in enumerate(lines, start=first):
        # `\\#(` passes ROW as an escaped backslash, but Swift reads the
        # second backslash with the `#(` as an interpolation.
        if not ROW.fullmatch(line) or '"""' in line or "\\#" in line:
            say(f"  {path}:{number}: not a plain row: {line}")
            return None
        english, japanese = (unescape(part, {"\\": "\\", "t": "\t", "n": "\n"}) for part in line.split("\t"))
        if english in rows:
            say(f"  {path}:{number}: a second row for: {english}")
            return None
        rows[english] = japanese
    return rows


def japanese_only(path, old, new, news):
    """Whether `new` differs from `old` only in the Japanese of `news`, the
    release notes' English lines. Says why not on stderr."""
    old_parts, new_parts = split_table(old), split_table(new)
    if old_parts is None or new_parts is None:
        say(f"  {path}: the table cannot be found.")
        return False
    if old_parts[0] != new_parts[0] or old_parts[2] != new_parts[2]:
        say(f"  {path}: code around the table changed.")
        return False
    old_rows = table_rows(path, old_parts[1], len(old_parts[0]) + 1)
    new_rows = table_rows(path, new_parts[1], len(new_parts[0]) + 1)
    if old_rows is None or new_rows is None:
        return False
    for english in old_rows:
        if english not in new_rows:
            say(f"  {path}: a row is gone: {english}")
            return False
    for english, japanese in new_rows.items():
        if old_rows.get(english) != japanese and ("{" in english or english not in news):
            say(f"  {path}: not a release-notes line: {english}")
            return False
    return True


def news_lines(revision, cwd=None):
    """The English of every line of WhatsNew.entries and WhatsNewNext/."""
    news = set()
    parts = split_entries(git("show", f"{revision}:{WHATS_NEW}", cwd=cwd))
    for line in parts[1] if parts else []:
        if found := ENGLISH.fullmatch(line.strip()):
            news.add(unescape(found.group(1)[1:-1], {'"': '"', "\\": "\\"}))
    for path in git("ls-tree", "-r", "--name-only", revision, NEXT_FOLDER, cwd=cwd).splitlines():
        if NEXT_LINE.fullmatch(path):
            for line in git("show", f"{revision}:{path}", cwd=cwd).split("\n"):
                if line.startswith("en: "):
                    news.add(line[len("en: "):])
    return news


def git(*args, cwd=None):
    # Not text=True, which would turn a carriage return into a line break.
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True).stdout.decode("utf-8")


def notes_only(base, head, cwd=None):
    """Whether base..head changes only the release notes (the module's
    docstring). Says each file's verdict on stderr."""
    changed = []
    for line in git("diff", "--no-renames", "--name-status", base, head, cwd=cwd).splitlines():
        status, _, path = line.partition("\t")
        if path:
            changed.append((status[:1], path))
    if not changed:
        say("No changed files.")
        return False
    for status, path in changed:
        if not allowed_path(path):
            say(f"  {path}: not a release-notes file.")
            return False
        if path == WHATS_NEW:
            if status != "M":
                say(f"  {path}: added or deleted ({status}).")
                return False
            old = git("show", f"{base}:{path}", cwd=cwd)
            new = git("show", f"{head}:{path}", cwd=cwd)
            if not entries_only(old, new):
                return False
        if JAPANESE.fullmatch(path):
            if status != "M":
                say(f"  {path}: added or deleted ({status}).")
                return False
            old = git("show", f"{base}:{path}", cwd=cwd)
            new = git("show", f"{head}:{path}", cwd=cwd)
            if not japanese_only(path, old, new, news_lines(head, cwd=cwd)):
                return False
        say(f"  {path}: release notes.")
    if not any(path.startswith("Sources/GamePresentation/") for _, path in changed):
        say("Nothing in Sources/GamePresentation/ changed.")
        return False
    return True


# Self-test -----------------------------------------------------------------

FILE = """public enum WhatsNew {{
    public static let entries: [Entry] = [
{body}
    ]

    public static var edition: String? {{ entries.first?.id }}
}}
"""
OLD_BODY = """        // 1.
        Entry(
            id: "one",
            items: [
                Line(
                    english: "A line.",
                    chinese: "一行。"
                ),
            ],
            fixes: []
        ),"""
NEW_ENTRY = """        // 2.
        Entry(
            id: "two",
            items: [
                Line(
                    english: "Trains \\"run\\" faster.",
                    chinese: "列車跑得更快。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed.",
                    chinese: "修好了。"
                ),
            ]
        ),
"""
TABLE = """// The game's Japanese.

extension TranslationTable {{
    static let japaneseSource_{shard} = #\"\"\"
{rows}
\"\"\"#
}}
"""
A_C = "Sources/GamePresentation/Translations/Japanese_A_C.swift"
T_Z = "Sources/GamePresentation/Translations/Japanese_T_Z.swift"
A_C_ROWS = "A line.\t一行。\nBuild\t建設"
T_Z_ROWS = "Trains\t列車\n{0} trains at {1}\t{1}の列車{0}本\nTwo\\nlines\t二\\n行"


def selftest():
    global QUIET
    QUIET = True
    failures = 0

    def check(what, want, files, base_files=None):
        nonlocal failures
        with tempfile.TemporaryDirectory() as repo:
            def commit(contents):
                for path, text in contents.items():
                    full = os.path.join(repo, path)
                    if text is None:
                        os.remove(full)
                        continue
                    os.makedirs(os.path.dirname(full) or repo, exist_ok=True)
                    with open(full, "w", encoding="utf-8") as handle:
                        handle.write(text)
                git("add", "-A", cwd=repo)
                git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "c", cwd=repo)
            git("init", "-q", cwd=repo)
            commit(base_files or {
                WHATS_NEW: FILE.format(body=OLD_BODY),
                "Sources/GamePresentation/WhatsNewNext/new/2026-11-26-a.txt": "en: A.\nzh: 甲。\n",
                CURATED: "old\n",
                "Sources/GamePresentation/GameSession.swift": "let a = 1\n",
                "README.md": "readme\n",
                A_C: TABLE.format(shard="A_C", rows=A_C_ROWS),
                T_Z: TABLE.format(shard="T_Z", rows=T_Z_ROWS),
            })
            commit(files)
            try:
                got = notes_only("HEAD^", "HEAD", cwd=repo)
            except subprocess.CalledProcessError as error:
                got = f"error {error}"
        if got == want:
            print(f"ok   pass  release notes: {what} -> {want}")
        else:
            print(f"FAIL release notes: {what}: expected {want}, got {got}")
            failures += 1

    release = {
        WHATS_NEW: FILE.format(body=NEW_ENTRY + OLD_BODY),
        "Sources/GamePresentation/WhatsNewNext/new/2026-11-26-a.txt": None,
        CURATED: "new\n",
    }
    check("the release pull request (entries, the next lines, What to Test)", True, release)
    check("the release pull request with a doc", True, {**release, "docs/handoff/X.md": "x\n", "README.md": "more\n"})
    check("a pull request that only adds a next line", True,
          {"Sources/GamePresentation/WhatsNewNext/fixed/2026-11-27-b.txt": "en: B.\nzh: 乙。\n"})
    check("only the What to Test text", False, {CURATED: "new\n"})
    check("an entry beside another source file", False,
          {**release, "Sources/GamePresentation/GameSession.swift": "let a = 2\n"})
    check("an entry beside a test", False, {**release, "Tests/GamePresentationTests/WhatsNewTests.swift": "x\n"})
    check("code outside the entries array", False,
          {WHATS_NEW: FILE.format(body=OLD_BODY).replace("entries.first?.id", "entries.last?.id")})
    check("code inside the entries array", False,
          {WHATS_NEW: FILE.format(body=OLD_BODY.replace('id: "one",', 'id: makeID(),'))})
    check("an interpolation in a line", False,
          {WHATS_NEW: FILE.format(body=OLD_BODY.replace('"A line."', '"A \\(line)."'))})
    check("a multi-line string", False,
          {WHATS_NEW: FILE.format(body=OLD_BODY.replace('"A line."', '"""\n                    A line.\n                    """'))})
    check("a second array closed early", False,
          {WHATS_NEW: FILE.format(body=OLD_BODY + "\n    ]\n    static let x = 1\n    static let y: [Int] = [")})
    check("the file deleted", False, {WHATS_NEW: None})
    check("a next line outside new/ and fixed/", False,
          {"Sources/GamePresentation/WhatsNewNext/README.md": "x\n"})
    check("a Swift file in WhatsNewNext", False,
          {"Sources/GamePresentation/WhatsNewNext/new/x.swift": "let a = 1\n"})
    check("no change", False, {})

    # Decision 2307: the Japanese of the lines, in the translation tables.
    def table(rows, path=T_Z):
        return {path: TABLE.format(shard=JAPANESE.fullmatch(path).group(1), rows=rows)}
    trains = 'Trains "run" faster.\t列車が速くなりました。'
    added = table(trains + "\n" + T_Z_ROWS)
    check("the release pull request with its Japanese", True, {**release, **added})
    check("a next line with its Japanese", True, {
        "Sources/GamePresentation/WhatsNewNext/fixed/2026-11-27-b.txt": "en: Trams: 100% on time.\nzh: 乙。\n",
        **table(T_Z_ROWS + "\nTrams: 100% on time.\t路面電車は定刻です。")})
    check("the Japanese of a line already there reworded", True, table(A_C_ROWS.replace("一行。", "1行です。"), A_C))
    check("the rows in another order", True, {**release, **table("\n".join(reversed(T_Z_ROWS.split("\n"))))})
    check("the Japanese of a sentence that is no release-notes line", False, {**release, **table(T_Z_ROWS + "\nTurn\t曲がる")})
    check("another sentence's Japanese changed", False, {**release, **table(trains + "\n" + T_Z_ROWS.replace("列車\n", "電車\n"))})
    check("a row taken out", False, {**release, **table(trains + "\n" + T_Z_ROWS.replace("Trains\t列車\n", ""))})
    check("the Japanese alone, its line in no list", False, table(T_Z_ROWS + "\nTrams\t路面電車"))
    check("a line with an interpolation of its own", False, {
        "Sources/GamePresentation/WhatsNewNext/new/2026-11-27-b.txt": "en: {0} more.\nzh: 乙。\n",
        **table(T_Z_ROWS + "\n{0} more.\t{0}以外も。")})
    for what, row in (
        ("a Swift interpolation in a row", 'Trains "run" faster.\t\\#(makeText())'),
        ("a Swift interpolation behind a backslash", 'Trains "run" faster.\t速く\\\\#(makeText())'),
        ("a row that ends the string", trains + '\n"""# + makeText() + #"""'),
        ("a row that ends the string and declares more", trains + '\n"""#\n    static let x = #"""\nA\tB'),
        ("a string end inside a row", trains + '"""# + makeText() + #"""'),
        ("a line of code among the rows", trains + "\nstatic let x = 1"),
        ("a row with two tabs", trains + "\t二つ"),
        ("a row without its Japanese", 'Trains "run" faster.\t'),
        ("a carriage return in a row", trains + "\r"),
        ("a row twice", trains + "\n" + trains),
    ):
        check(what, False, {**release, **table(T_Z_ROWS + "\n" + row)})
    check("code before the table", False,
          {**release, T_Z: added[T_Z].replace("extension", "let x = 1\nextension")})
    check("code after the table", False, {**release, T_Z: added[T_Z] + "let x = 1\n"})
    check("the raw string made a plain one", False, {**release, T_Z: added[T_Z].replace("#", "")})
    check("a table deleted", False, {**release, T_Z: None})
    check("a new table", False, {**release, "Sources/GamePresentation/Translations/Japanese_X.swift": added[T_Z]})
    check("the tables' reader changed beside the Japanese", False,
          {**release, **added, "Sources/GamePresentation/Translations/TranslationTable.swift": "let a = 1\n"})
    return failures


def main(argv):
    if argv == ["--selftest"]:
        failures = selftest()
        print(f"release-notes-only.py self-test: {failures} failure(s)")
        return 1 if failures else 0
    base = head = None
    args = list(argv)
    while args:
        flag = args.pop(0)
        if flag == "--base" and args:
            base = args.pop(0)
        elif flag == "--head" and args:
            head = args.pop(0)
        else:
            say(__doc__)
            return 2
    if not base:
        say(__doc__)
        return 2
    try:
        only = notes_only(base, head or "HEAD")
    except (subprocess.CalledProcessError, OSError, UnicodeDecodeError) as error:
        say(f"Could not read the change ({error}); the usual checks run.")
        only = False
    print(f"notes={'true' if only else 'false'}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
