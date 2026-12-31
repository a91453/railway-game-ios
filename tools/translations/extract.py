#!/usr/bin/env python3
"""Lists every sentence the game writes with `DisplayLanguage.text(english,
chinese)` (decision 1034), keyed the way the game looks up the other
languages (Japanese first, `TranslationTable`):
the English literal with each `\\(...)` replaced by `{0}`, `{1}`, ... in order
(`DisplayTextTemplate` in Sources/GamePresentation/Translations/DisplayLanguage.swift
builds the same key at run time).

    python3 -I tools/translations/extract.py strings.json      # every sentence
    python3 -I tools/translations/extract.py --coverage ja     # how many have Japanese

`strings.json` is a list of {key, english, chinese, args, file, line}: `args`
names what each `{n}` stands for (the source of the interpolation), so a
translator knows that `{0}` is a station name or an amount of money.

Only calls whose English is a string literal are listed: a call that passes a
variable (a place's name, a sentence built elsewhere) is looked up by the
finished English text, and its words come from data, not from this list.
The exceptions are sentences kept in a value and shown later: the steps of
the tutorial and the lessons and the first line's hints (`kept_sentences`,
decision 1332), and, anywhere in the sources, a challenge's card
(`titles:`/`stories:`), a story beat's line (`StoryBeat(id, moment,
speaker, english, chinese`) and the help guide's questions and answers
(`more_kept_sentences`, decision 1416), and the garage's train names
(`Map3DShowcase.Entry(key, english, chinese, ...)`, `showcase_names`,
decision 1749).

A `.text(...)` argument that joins its words with `+` ("Every " + n) is an
error (decision 1830): it has no key to look up, so its Japanese would be
missing without anyone being told. The tool names each file and line, writes
nothing and exits 1, and so do batches.py and merge.py, which read the same
list. Write the sentence as one literal with `\\(...)` instead.
"""

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCES = ["Sources/GamePresentation", "RailwayGameApp/App", "RailwayGameApp/Views", "RailwayGameApp/MapPackDownloader"]

ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}


class ParseError(Exception):
    pass


def skip_space(src, i):
    while i < len(src):
        if src[i].isspace():
            i += 1
        elif src.startswith("//", i):
            j = src.find("\n", i)
            i = len(src) if j < 0 else j + 1
        elif src.startswith("/*", i):
            j = src.find("*/", i)
            i = len(src) if j < 0 else j + 2
        else:
            break
    return i


def skip_balanced(src, i, close):
    """From just after an opening bracket, returns the index just after its
    matching `close`, skipping nested brackets, strings and comments."""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = [close]
    while i < len(src):
        c = src[i]
        if c == '"' or (c == "#" and re.match(r'#+"', src[i:])):
            _, i = parse_literal(src, i)
            continue
        if src.startswith("//", i) or src.startswith("/*", i):
            i = skip_space(src, i)
            continue
        if c in pairs:
            stack.append(pairs[c])
        elif c == stack[-1]:
            stack.pop()
            if not stack:
                return i + 1
        i += 1
    raise ParseError("unbalanced")


def parse_literal(src, i):
    """Parses the string literal at `i`. Returns ((segments, args), end):
    segments are the literal pieces between interpolations (one more than
    args), args the interpolations' source text."""
    hashes = 0
    while src[i] == "#":
        hashes += 1
        i += 1
    multiline = src.startswith('"""', i)
    i += 3 if multiline else 1
    closer = ('"""' if multiline else '"') + "#" * hashes
    escape = "\\" + "#" * hashes
    segments, args, cur = [], [], []
    raw_lines_start = i
    while True:
        if i >= len(src):
            raise ParseError("unterminated string")
        if src.startswith(closer, i):
            end = i + len(closer)
            break
        if src.startswith(escape, i):
            j = i + len(escape)
            c = src[j]
            if c == "(":
                close = skip_balanced(src, j + 1, ")")
                segments.append("".join(cur))
                cur = []
                args.append(" ".join(src[j + 1:close - 1].split()))
                i = close
                continue
            if c == "u" and src[j + 1] == "{":
                k = src.index("}", j)
                cur.append(chr(int(src[j + 2:k], 16)))
                i = k + 1
                continue
            if multiline and c == "\n":
                cur.append("\x00CONT")
                i = j + 1
                continue
            if c in ESCAPES:
                cur.append(ESCAPES[c])
                i = j + 1
                continue
            raise ParseError("unknown escape \\" + c)
        if not multiline and src[i] == "\n":
            raise ParseError("newline in string")
        cur.append(src[i])
        i += 1
    segments.append("".join(cur))
    if multiline:
        segments = strip_multiline(segments, src, raw_lines_start, end - len(closer))
    return (segments, args), end


def strip_multiline(segments, src, start, close):
    """Applies a multi-line literal's rules: drop the first line break, strip
    the closing delimiter's indentation from every line, drop the last line
    break, and join lines continued with a backslash."""
    line_start = src.rfind("\n", 0, close) + 1
    indent = src[line_start:close]
    joined = "\x01".join(segments)
    if joined.startswith("\n"):
        joined = joined[1:]
    lines = joined.split("\n")
    lines = [l[len(indent):] if l.startswith(indent) else l.lstrip(" \t") if l.strip() == "" else l for l in lines]
    text = "\n".join(lines)
    if text.endswith("\n"):
        text = text[:-1]
    text = re.sub(r"[ \t]*\x00CONT\n", "", text)
    return text.split("\x01")


def parse_argument(src, i):
    """Parses one argument expression at `i`: a literal (possibly joined with
    `+` to other literals) or anything else. Returns (literal or None, source,
    end)."""
    start = i
    pieces = None
    if src[i] == '"' or re.match(r'#+"', src[i:]):
        (segments, args), j = parse_literal(src, i)
        pieces = (segments, args)
        k = skip_space(src, j)
        # An explicit template preserves adjacent arguments at runtime.
        if src.startswith("as DisplayTextTemplate", k):
            j = k + len("as DisplayTextTemplate")
            k = skip_space(src, j)
        if src[k] in ",)":
            return pieces, src[start:j], j
        i = j
    # Not a lone literal: skip to the comma or parenthesis that ends it.
    depth_pairs = {"(": ")", "[": "]", "{": "}"}
    while i < len(src):
        c = src[i]
        if c == '"' or (c == "#" and re.match(r'#+"', src[i:])):
            _, i = parse_literal(src, i)
            continue
        if c in depth_pairs:
            i = skip_balanced(src, i + 1, depth_pairs[c])
            continue
        if c in ",)":
            break
        i += 1
    return None, " ".join(src[start:i].split()), i


def joined_operands(src, i):
    """The operands of the argument expression at `i` split at its own `+`
    (one operand when it joins nothing), looking inside parentheses that
    wrap the whole of it. Returns (operand sources, end)."""
    closers = {"(": ")", "[": "]", "{": "}"}
    operands, start, first = [], i, i
    wrapped = None
    while i < len(src):
        c = src[i]
        if is_literal(src, i):
            _, i = parse_literal(src, i)
        elif src.startswith("//", i) or src.startswith("/*", i):
            i = skip_space(src, i)
        elif c in closers:
            end = skip_balanced(src, i + 1, closers[c])
            if c == "(" and i == first:
                wrapped = (i + 1, end)
            i = end
        elif c in ",)]}":
            break
        elif c == "+":
            operands.append(src[start:i].strip())
            i += 1
            start = i
        else:
            i += 1
    if not operands and wrapped and skip_space(src, wrapped[1]) == i:
        return joined_operands(src, skip_space(src, wrapped[0]))[0], i
    return operands + [src[start:i].strip()], i


def has_words(operand):
    """Whether a string literal anywhere in `operand` holds a letter."""
    i = 0
    while i < len(operand):
        if is_literal(operand, i):
            (segments, _), i = parse_literal(operand, i)
            if any(c.isalpha() for c in "".join(segments)):
                return True
        else:
            i += 1
    return False


def joins_words(operands):
    """Whether the operands join a sentence's words with `+`: one of them
    has words of its own, or the first is a literal (", " + names). Finished
    sentences joined by a space (`body + " " + note`) are not: each is
    listed where it is written (`kept_sentences`)."""
    return len(operands) > 1 and (is_literal(operands[0], 0) or any(map(has_words, operands)))


def joined_key(operands):
    """The key the joined sentence has once finished: its literals' words,
    and `{n}` for each other operand and each interpolation."""
    segments, args = [""], []
    for operand in operands:
        if is_literal(operand, 0):
            (more, inner), end = parse_literal(operand, 0)
            if end == len(operand):
                segments[-1] += more[0]
                segments += more[1:]
                args += inner
                continue
        segments.append("")
        args.append(operand)
    return key_of(segments), args


# Joined sentences left as they are, by file and key: a list from data
# begins them, and the table finds the finished sentence by its words
# (`TranslationTable.translate(String)`), so their Japanese is listed and
# counted like any other. Not a way round the check: a new sentence is
# written as one literal.
JOINED_FROM_DATA = {
    ("Sources/GamePresentation/DataSourceCredits+CityViewAndSounds.swift",
     "{0}, all by Wu, Tsan-Cheng, under CC BY 3.0, on radio aporee ::: maps. "
     "The game plays none of the recordings themselves: its sounds are made after them."),
}


def joined_calls(path, rel):
    """The `.text(english, chinese)` calls of a file that join either one's
    words with `+`: (rows of those in JOINED_FROM_DATA, [(line, source)] of
    the others)."""
    src = open(path, encoding="utf-8").read()
    rows, refused = [], []
    for m in CALL.finditer(src):
        line = src.count("\n", 0, m.start()) + 1
        try:
            english, i = joined_operands(src, skip_space(src, m.end()))
            if src[i] != ",":
                continue
            i = skip_space(src, i + 1)
            if re.match(r"[A-Za-z_]+:", src[i:]):
                continue
            chinese, _ = joined_operands(src, i)
            if not (joins_words(english) or joins_words(chinese)):
                continue
            key, args = joined_key(english)
        except (ParseError, IndexError, ValueError) as error:
            print(f"{path}:{line}: skipped ({error})", file=sys.stderr)
            continue
        if (rel, key) not in JOINED_FROM_DATA:
            shown = english if joins_words(english) else chinese
            refused.append((line, " ".join(" + ".join(shown).split())))
            continue
        rows.append({
            "key": key,
            "english": " + ".join(english),
            "chinese": " + ".join(chinese),
            "args": args,
            "file": rel,
            "line": line,
        })
    return rows, refused


class JoinedSentences(SystemExit):
    """Sentences joined with `+`, which no key can name: the tool that meets
    them prints each file and line and exits 1."""

    def __init__(self, refused):
        self.refused = refused
        super().__init__("\n".join(
            [f"{rel}:{line}: error: joined with +, so it has no key and no Japanese: {shown[:120]}" for rel, line, shown in refused]
            + [f"{len(refused)} joined: write each sentence as one literal with \\(...) (decision 1830)"]))


def key_of(segments):
    out = []
    for n, seg in enumerate(segments):
        out.append(seg)
        if n < len(segments) - 1:
            out.append("{%d}" % n)
    return "".join(out)


def render(segments, args):
    out = []
    for n, seg in enumerate(segments):
        out.append(seg)
        if n < len(args):
            out.append("\\(" + args[n] + ")")
    return "".join(out)


CALL = re.compile(r"\.text\(")


def calls(path):
    src = open(path, encoding="utf-8").read()
    for m in CALL.finditer(src):
        i = skip_space(src, m.end())
        if not (src[i] == '"' or re.match(r'#+"', src[i:])):
            continue
        line = src.count("\n", 0, m.start()) + 1
        try:
            english, _, j = parse_argument(src, i)
            if english is None:
                continue
            j = skip_space(src, j)
            if src[j] != ",":
                continue
            k = skip_space(src, j + 1)
            if src.startswith("in:", k) or re.match(r"[A-Za-z_]+:", src[k:]):
                continue
            chinese, chinese_src, end = parse_argument(src, k)
            if src[skip_space(src, end)] != ")":
                continue
        except (ParseError, IndexError, ValueError) as error:
            print(f"{path}:{line}: skipped ({error})", file=sys.stderr)
            continue
        segments, args = english
        yield {
            "key": key_of(segments),
            "english": render(segments, args),
            "chinese": render(*chinese) if chinese else chinese_src,
            "args": args,
            "file": os.path.relpath(path, ROOT),
            "line": line,
        }


# Sentences kept in a value and shown later with `language.text(english,
# chinese)` (the tutorial's and the lessons' steps, the first line's hints):
# the call passes a variable, so `calls` cannot see them. Listed by file so
# that other files' `english:` data (names, liveries) stay out.
TUPLE_FILES = ["Sources/GamePresentation/Tutorial.swift", "Sources/GamePresentation/Lessons.swift"]
PAIR_FILES = ["Sources/GamePresentation/FirstLineGuide.swift"]
TUPLE = re.compile(r"\b(title|body|distanceNote):\s*\(")
PAIR = re.compile(r"\benglish:\s*")


def literal_chain(src, i):
    """Literals joined with `+`, as one: ((segments, args), end)."""
    segments, args = [""], []
    while True:
        i = skip_space(src, i)
        (seg, arg), i = parse_literal(src, i)
        segments[-1] += seg[0]
        segments.extend(seg[1:])
        args.extend(arg)
        j = skip_space(src, i)
        if src[j] != "+":
            return (segments, args), i
        i = j + 1


def is_literal(src, i):
    return src[i] == '"' or bool(re.match(r'#+"', src[i:]))


def kept_sentences(path, rel):
    """The `title: (english, chinese)`, `body: (...)` and `distanceNote: (...)`
    tuples of TUPLE_FILES, a body with its note joined as
    `TutorialStep.body(in:)` joins them, and the `english:`/`chinese:` pairs
    of PAIR_FILES."""
    src = open(path, encoding="utf-8").read()
    found = []
    pattern = TUPLE if rel in TUPLE_FILES else PAIR
    for m in pattern.finditer(src):
        i = skip_space(src, m.end())
        if not is_literal(src, i):
            continue
        line = src.count("\n", 0, i) + 1
        try:
            english, j = literal_chain(src, i)
            if pattern is TUPLE:
                k = skip_space(src, j)
                if src[k] != ",":
                    continue
                chinese, _ = literal_chain(src, k + 1)
            else:
                c = re.compile(r"\s*,\s*chinese:\s*").match(src, j)
                if not c:
                    continue
                chinese, _ = literal_chain(src, c.end())
        except (ParseError, IndexError, ValueError) as error:
            print(f"{path}:{line}: skipped ({error})", file=sys.stderr)
            continue
        kind = m.group(1) if pattern is TUPLE else "english"
        found.append((kind, english, chinese, line))
    rows = []
    for n, (kind, english, chinese, line) in enumerate(found):
        if kind == "distanceNote":
            body = next(f for f in reversed(found[:n]) if f[0] == "body")
            (bs, ba), (bz, bza) = body[1], body[2]
            (ns, na), (nz, nza) = english, chinese
            english = (bs[:-1] + [bs[-1] + " " + ns[0]] + ns[1:], ba + na)
            chinese = (bz[:-1] + [bz[-1] + nz[0]] + nz[1:], bza + nza)
            line = body[3]
        segments, args = english
        rows.append({
            "key": key_of(segments),
            "english": render(segments, args),
            "chinese": render(*chinese),
            "args": args,
            "file": rel,
            "line": line,
        })
    return rows


# Decision 1416: more sentences kept in a value. A challenge's card, the
# lessons' too (`Challenge(titles: (english, chinese), stories: (...))`) and
# a story beat's line (`StoryBeat(id, moment, speaker, english, chinese`)
# are read in every source file, so a new challenge or story is counted
# without a change here; the help guide's `question:`/`answer:` pairs only
# in HELP_FILES, where the labels mean that.
CARD = re.compile(r"\b(titles|stories):\s*\(")
BEAT = re.compile(r"\bStoryBeat\(")
HELP_FILES = ["Sources/GamePresentation/HelpGuide.swift"]
HELP = re.compile(r"\b(question|answer):\s*\(")


def labelled_pairs(src, pattern, start=0):
    """`label: ("english", "chinese")` for each match of `pattern`, as
    ((english segments, args), (chinese segments, args), line); a label
    whose value is not two literals (a type, a variable) is passed by."""
    for m in pattern.finditer(src, start):
        i = skip_space(src, m.end())
        if not is_literal(src, i):
            continue
        english, j = literal_chain(src, i)
        k = skip_space(src, j)
        if src[k] != ",":
            continue
        k = skip_space(src, k + 1)
        if not is_literal(src, k):
            continue
        chinese, _ = literal_chain(src, k)
        yield english, chinese, src.count("\n", 0, i) + 1


def beat_pairs(src):
    """The English and Chinese of each `StoryBeat(id, moment, speaker,
    english, chinese, ...)` whose two are literals."""
    for m in BEAT.finditer(src):
        i = m.end()
        for _ in range(3):
            _, _, i = parse_argument(src, skip_space(src, i))
            i = skip_space(src, i)
            if src[i] != ",":
                break
            i += 1
        else:
            i = skip_space(src, i)
            if not is_literal(src, i):
                continue
            english, j = literal_chain(src, i)
            k = skip_space(src, j)
            if src[k] != ",":
                continue
            k = skip_space(src, k + 1)
            if not is_literal(src, k):
                continue
            chinese, _ = literal_chain(src, k)
            yield english, chinese, src.count("\n", 0, i) + 1


def more_kept_sentences(path, rel):
    """Challenge cards and story beats in any file, and the help guide's
    questions and answers in HELP_FILES (decision 1416)."""
    src = open(path, encoding="utf-8").read()
    if not (CARD.search(src) or BEAT.search(src) or rel in HELP_FILES):
        return []
    rows = []
    try:
        pairs = list(labelled_pairs(src, CARD)) + list(beat_pairs(src))
        if rel in HELP_FILES:
            pairs += list(labelled_pairs(src, HELP))
    except (ParseError, IndexError, ValueError) as error:
        print(f"{path}: skipped kept sentences ({error})", file=sys.stderr)
        return []
    for (segments, args), chinese, line in pairs:
        rows.append({
            "key": key_of(segments),
            "english": render(segments, args),
            "chinese": render(*chinese),
            "args": args,
            "file": rel,
            "line": line,
        })
    return rows


# A garage train's name (`Map3DShowcase.Entry(key, english, chinese, ...)`)
# is kept in the entry and shown with `language.text(english, chinese)` by
# `Entry.name(in:)`, so `calls` cannot see it. Read in every source file;
# inside Map3DShowcase.swift itself the type is written as plain `Entry(`,
# and a registration's `showcase: [...]` list may write it `.init(`.
# An entry built from a unit's `names` (`$0.names.0, $0.names.1`) takes the
# `case .x: ("english", "chinese")` pairs of that file's `var names` switch.
SHOWCASE = re.compile(r"\bMap3DShowcase\.Entry\(")
SHOWCASE_FILE = "Sources/GamePresentation/Map3DShowcase.swift"
SHOWCASE_LOCAL = re.compile(r"(?<![.\w])Entry\(")
SHOWCASE_LIST = re.compile(r"\bshowcase:\s*\[")
SHOWCASE_INIT = re.compile(r"(?<![\w)\]])\.init\(")
NAMES = re.compile(r"\bvar\s+names\s*:\s*\(\s*String\s*,\s*String\s*\)\s*\{")
NAME_CASE = re.compile(r"\bcase\s+\.\w+\s*:\s*\(")


def showcase_starts(src, pattern):
    """Where each showcase entry's arguments begin: each match of
    `pattern`, and each `.init(` inside a `showcase: [...]` list."""
    starts = [m.end() for m in pattern.finditer(src)]
    for m in SHOWCASE_LIST.finditer(src):
        end = skip_balanced(src, m.end(), "]")
        starts += [n.end() for n in SHOWCASE_INIT.finditer(src, m.end(), end)]
    return sorted(set(starts))


def showcase_pairs(src, pattern):
    """The English and Chinese of each showcase entry matched by
    `pattern`: literals, or a unit's `names` pairs."""
    names_used = False
    for i in showcase_starts(src, pattern):
        _, _, i = parse_argument(src, skip_space(src, i))
        i = skip_space(src, i)
        if src[i] != ",":
            continue
        i = skip_space(src, i + 1)
        if not is_literal(src, i):
            if re.match(r"[$\w.]*\bnames\.0\b", src[i:]):
                names_used = True
            continue
        english, j = literal_chain(src, i)
        k = skip_space(src, j)
        if src[k] != ",":
            continue
        k = skip_space(src, k + 1)
        if not is_literal(src, k):
            continue
        chinese, _ = literal_chain(src, k)
        yield english, chinese, src.count("\n", 0, i) + 1
    if names_used:
        for block in NAMES.finditer(src):
            end = skip_balanced(src, block.end(), "}")
            yield from labelled_pairs(src[:end], NAME_CASE, start=block.end())


def showcase_names(path, rel):
    """The garage's train names (`Map3DShowcase.Entry`) in one file."""
    src = open(path, encoding="utf-8").read()
    pattern = SHOWCASE_LOCAL if rel == SHOWCASE_FILE else SHOWCASE
    if not (pattern.search(src) or SHOWCASE_LIST.search(src)):
        return []
    try:
        pairs = list(showcase_pairs(src, pattern))
    except (ParseError, IndexError, ValueError) as error:
        print(f"{path}: skipped showcase names ({error})", file=sys.stderr)
        return []
    return [{
        "key": key_of(segments),
        "english": render(segments, args),
        "chinese": render(*chinese),
        "args": args,
        "file": rel,
        "line": line,
    } for (segments, args), chinese, line in pairs]


def all_calls():
    """Every sentence; raises `JoinedSentences` when a call joins one."""
    found, refused = [], []
    for folder in SOURCES:
        base = os.path.join(ROOT, folder)
        for dirpath, _, files in os.walk(base):
            for name in sorted(files):
                if name.endswith(".swift"):
                    path = os.path.join(dirpath, name)
                    rel = os.path.relpath(path, ROOT)
                    found.extend(calls(path))
                    found.extend(more_kept_sentences(path, rel))
                    found.extend(showcase_names(path, rel))
                    rows, joined = joined_calls(path, rel)
                    found.extend(rows)
                    refused.extend((rel, line, shown) for line, shown in joined)
    if refused:
        raise JoinedSentences(refused)
    for rel in TUPLE_FILES + PAIR_FILES:
        found.extend(kept_sentences(os.path.join(ROOT, rel), rel))
    found.sort(key=lambda c: (c["file"], c["line"]))
    return found


def unique(found):
    seen = {}
    for c in found:
        if c["key"] not in seen:
            seen[c["key"]] = dict(c, uses=1)
        else:
            seen[c["key"]]["uses"] += 1
    return list(seen.values())


def table_keys(language):
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import table  # noqa: E402
    return table.read(table.path_of(ROOT, language))


def main(argv):
    found = all_calls()
    rows = unique(found)
    if argv[1:2] == ["--coverage"]:
        have = table_keys(argv[2] if len(argv) > 2 else "ja")
        done = sum(1 for r in rows if r["key"] in have)
        print(f"{len(found)} calls, {len(rows)} different sentences, {done} with Japanese, {len(rows) - done} fall back to English")
        return 0
    if len(argv) != 2:
        print(__doc__)
        return 2
    with open(argv[1], "w", encoding="utf-8") as out:
        json.dump(rows, out, ensure_ascii=False, indent=1)
    print(f"{len(found)} calls, {len(rows)} different sentences → {argv[1]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
