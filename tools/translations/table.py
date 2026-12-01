"""Reads and writes a language's table in Sources/GamePresentation/Translations/
(decision 1034): sharded into 6 alphabetical bucket files (`<Name>_<Shard>.swift`)
plus an aggregator `<Name>.swift`. Each shard holds one `key<TAB>sentence` line
per sentence inside a raw string, with a backslash, a tab and a line break
written as \\\\, \\t and \\n."""

import os

# Each language the tables hold: its code, the file's base name, the static
# property prefix TranslationTable reads.
LANGUAGES = {"ja": ("Japanese", "japaneseSource")}

# Deterministic 6-bucket alphabetical shard layout (case-insensitive first
# ASCII letter; anything else — digits, spaces, punctuation, `{0}` — goes in
# `Other`).
SHARDS = (
    ("Other", None, None),
    ("A_C", "A", "C"),
    ("D_K", "D", "K"),
    ("L_O", "L", "O"),
    ("P_S", "P", "S"),
    ("T_Z", "T", "Z"),
)

SHARD_HEAD = r'''// The game's {name} ({bucket_desc}; decision 1034), written by
// tools/translations/merge.py from the translators' answers; add to it with
// that tool rather than by hand. One line per sentence: the English key
// (`DisplayTextTemplate.key`), a tab, the {name}; `\\`, `\t` and `\n` stand
// for a backslash, a tab and a line break.

extension TranslationTable {{
    static let {property} = #"""
'''
SHARD_TAIL = '''"""#
}
'''

AGGREGATOR_TEMPLATE = '''// The game's {name} (decision 1034), sharded into alphabetical bucket files
// written by tools/translations/merge.py from the translators' answers; add to
// them with that tool rather than by hand.

extension TranslationTable {{
    static let {property}s: [String] = [
{shard_list}
    ]

    static var {property}: String {{
        {property}s.filter {{ !$0.isEmpty }}.joined(separator: "\\n")
    }}
}}
'''


def escape(text):
    return text.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n")


def unescape(text):
    out, i = [], 0
    while i < len(text):
        c = text[i]
        if c == "\\" and i + 1 < len(text):
            n = text[i + 1]
            out.append({"\\": "\\", "t": "\t", "n": "\n"}.get(n, "\\" + n))
            i += 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def shard_of(key):
    """Returns the shard suffix for `key` based on its leading ASCII letter."""
    if key:
        ch = key[0].upper()
        if "A" <= ch <= "Z":
            for suffix, lo, hi in SHARDS:
                if lo is not None and lo <= ch <= hi:
                    return suffix
    return "Other"


def shard_path(path, suffix):
    base, ext = os.path.splitext(os.fspath(path))
    return f"{base}_{suffix}{ext}"


def shard_paths(path):
    return [(suffix, shard_path(path, suffix)) for suffix, _, _ in SHARDS]


def _read_single(path, rows):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if '#"""\n' not in text:
        return False
    body = text.split('#"""\n', 1)[1].rsplit('"""#', 1)[0]
    for line in body.split("\n"):
        if not line:
            continue
        key, _, value = line.partition("\t")
        rows[unescape(key)] = unescape(value)
    return True


def read(path):
    """Reads all translations for `path`, supporting both a single table/shard
    file and a sharded aggregator file (`<Name>.swift` + `<Name>_<Shard>.swift`)."""
    path = os.fspath(path)
    rows = {}
    if os.path.exists(path) and _read_single(path, rows):
        return rows
    found_shard = False
    for _, spath in shard_paths(path):
        if os.path.exists(spath):
            found_shard = True
            _read_single(spath, rows)
    if not found_shard and not os.path.exists(path):
        raise FileNotFoundError(path)
    return rows


def read_language(root, language):
    return read(path_of(root, language))


def path_of(root, language):
    return os.path.join(root, "Sources/GamePresentation/Translations", LANGUAGES[language][0] + ".swift")


def _bucket_description(suffix, lo, hi):
    if lo is None:
        return "keys not starting with an ASCII letter"
    return f"keys starting with {lo}-{hi}"


def write(path, rows, language="ja"):
    path = os.fspath(path)
    name, prop = LANGUAGES[language]
    buckets = {suffix: {} for suffix, _, _ in SHARDS}
    for key, value in rows.items():
        buckets[shard_of(key)][key] = value
    for suffix, lo, hi in SHARDS:
        spath = shard_path(path, suffix)
        shard_rows = buckets[suffix]
        with open(spath, "w", encoding="utf-8") as f:
            f.write(SHARD_HEAD.format(
                name=name,
                bucket_desc=_bucket_description(suffix, lo, hi),
                property=f"{prop}_{suffix}",
            ))
            for key in sorted(shard_rows):
                f.write(escape(key) + "\t" + escape(shard_rows[key]) + "\n")
            f.write(SHARD_TAIL)
    shard_list = "\n".join(f"        {prop}_{suffix}," for suffix, _, _ in SHARDS)
    with open(path, "w", encoding="utf-8") as f:
        f.write(AGGREGATOR_TEMPLATE.format(name=name, property=prop, shard_list=shard_list))
