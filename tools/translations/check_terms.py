#!/usr/bin/env python3
"""Checks player-facing Swift string literals, String Catalog values, and
Android `values*/strings.xml` resources for prohibited Japanese / Traditional
Chinese railway terminology (decisions 1645, 1670 & 1888).

    python3 -I tools/translations/check_terms.py --check
    python3 -I tools/translations/check_terms.py --selftest

Scans all `.swift` files under `Sources/GamePresentation/` (including the
Japanese translation shards `Translations/Japanese_*.swift`) and
`RailwayGameApp/Views/`, skipping `TrilingualRailGlossarySpec.swift` which
holds the glossary's `prohibitedAliases` test fixtures, plus
`RailwayGameApp/Resources/Localizable.xcstrings` and
`Android/app/src/main/res/values*/strings.xml`. Only string contents are
checked; Swift `//` / nested `/* ... */` comments and XML `<!-- ... -->`
comments are ignored.

A rule marked `chinese_only` (空港, an everyday word in Japanese) reads only
the Chinese: `zh-Hant` in the catalog, `values-zh*` on Android, and in Swift a
literal with a Chinese label (`chinese:`, `zhHant:`, `nameZH:`, ...) or one that
directly follows an argument with no Chinese characters, as in
`text("English", "中文")`. A line with kana is Japanese and is left alone.
"""

import argparse
from dataclasses import dataclass
import json
import os
import re
import sys
import tempfile
from xml.parsers import expat


ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCAN_DIRS = ("Sources/GamePresentation", "RailwayGameApp/Views")
SCAN_CATALOGS = ("RailwayGameApp/Resources/Localizable.xcstrings",)
SCAN_ANDROID_RES_DIRS = ("Android/app/src/main/res",)
# Glossary contract file intentionally lists prohibited aliases as fixtures.
SKIP_FILES = frozenset({
    "Sources/GamePresentation/TrilingualRailGlossarySpec.swift",
})


@dataclass(frozen=True)
class TermRule:
    term: str
    pattern: re.Pattern
    preferred: str
    note: str
    # Only text known to be Chinese is checked.
    chinese_only: bool = False
    # Proper names that may hold the term.
    allowed: tuple[str, ...] = ()

    def matches(self, text: str, chinese: bool) -> bool:
        if self.chinese_only and (not chinese or KANA.search(text)):
            return False
        for name in self.allowed:
            text = text.replace(name, "\n")
        return bool(self.pattern.search(text))


KANA = re.compile(r"[\u3041-\u3096\u30a1-\u30fa]")
HAN = re.compile(r"[\u4e00-\u9fff]")
# The labels the sources give their Chinese: `chinese:`, `traditionalChinese:`,
# `zh:`, `zhHant:`, `zhName:`, `nameZH:`, `titleZh:`, `nameZhHant:`, ...
CHINESE_LABEL = re.compile(
    r"\b(?:zh|zh(?:Hant|Name|Alt|Override|Tw\w*|Hk\w*)|chinese|\w+(?:Chinese|ZH|Zh|ZhHant))\s*:\s*\Z"
)


# Private assets repository skill path must never leak into public player-facing
# text (decision 2465, P3-6). Assembled in pieces so this script never contains
# the literal path itself.
PRIVATE_STUDIO_SKILLS_PATH = "docs/" + "studio/" + "skills/"


# Prohibited terms audited in App Store 1.0 l10n review (decisions 1641, 1645 & 1670).
RULES: tuple[TermRule, ...] = (
    TermRule("台湾鉄道", re.compile(r"台湾鉄道"), "台鉄", "Unify TRA Japanese name with translation table"),
    TermRule("台北メトロ", re.compile(r"台北メトロ"), "台北MRT", "Unify Taipei Metro Japanese name"),
    TermRule("桃園メトロ", re.compile(r"桃園メトロ"), "桃園空港MRT", "Unify Taoyuan Airport MRT Japanese name"),
    TermRule("桃園空港メトロ", re.compile(r"桃園空港メトロ"), "桃園空港MRT", "Unify Taoyuan Airport MRT Japanese name"),
    TermRule("新北メトロ", re.compile(r"新北メトロ"), "新北MRT", "Unify New Taipei Metro Japanese name"),
    TermRule("台中メトロ", re.compile(r"台中メトロ"), "台中MRT", "Unify Taichung Metro Japanese name"),
    TermRule("高雄メトロ", re.compile(r"高雄メトロ"), "高雄MRT", "Unify Kaohsiung Metro Japanese name"),
    TermRule("香港鉄路", re.compile(r"香港鉄路"), "MTR / 香港MTR", "Unify MTR Japanese name"),
    TermRule("軽鉄", re.compile(r"軽鉄"), "ライトレール", "Unify Hong Kong Light Rail Japanese name"),
    TermRule("折返し", re.compile(r"折返し"), "折り返し", "Unify okurigana for turnaround"),
    TermRule("閉そく", re.compile(r"閉そく"), "閉塞", "Unify kanji for block signalling"),
    TermRule("区間閉鎖", re.compile(r"区間閉鎖"), "運転見合わせ", "Use standard Japanese railway operations phrasing"),
    # Allow standard Chinese railway term 頭端站 (stub-end terminal station).
    TermRule("端站", re.compile(r"(?<!頭)端站"), "終點站", "Avoid abbreviated 端站 (頭端站 is allowed)"),
    # Real-world map terminology guardrails across all three languages (decision 1818, L2-07 & L2-08).
    TermRule("真實地圖", re.compile(r"真實地圖"), "實景地圖", "Use 實景地圖 instead of 真實地圖"),
    TermRule("真实地图", re.compile(r"真实地图"), "實景地圖", "Use 實景地圖 instead of 真实地图"),
    TermRule("real map", re.compile(r"\breal maps?\b", re.IGNORECASE), "real-world map", "Use real-world map(s) instead of real map(s)"),
    TermRule("実景マップ", re.compile(r"実景マップ"), "実在の地図", "Unify Japanese term for real-world map"),
    TermRule("実在マップ", re.compile(r"実在マップ"), "実在の地図", "Unify Japanese term for real-world map"),
    # Taiwan's Chinese railway wording (decision 1888).
    TermRule("換乘", re.compile(r"換乘"), "轉乘", "Use Taiwan's word for changing trains"),
    TermRule("發車間隔", re.compile(r"發車間隔"), "班距", "Use the game's one word for headway"),
    TermRule(
        "空港", re.compile(r"空港"), "機場", "Use 機場 in Chinese; names of lines, airports and documents keep 空港",
        chinese_only=True,
        allowed=(
            "空港線",  # 福岡市地鐵空港線, 關西空港線, 南海空港線, 名鐵空港線
            "筑肥・空港直通",  # through trains of the 筑肥線 and the 空港線
            "關西國際空港",
            "中部國際空港",
            "空港管理狀況",  # the Japanese ministry's 空港管理狀況調書
        ),
    ),
    # Private assets repository skill path guardrail (decision 2465, P3-6).
    TermRule(
        PRIVATE_STUDIO_SKILLS_PATH,
        re.compile(re.escape(PRIVATE_STUDIO_SKILLS_PATH), re.IGNORECASE),
        "the private assets repository",
        "Never expose private studio skill paths in public player-facing strings",
    ),
)


@dataclass(frozen=True)
class Violation:
    path: str
    line: int
    term: str
    preferred: str
    snippet: str


def extract_swift_string_segments(source: str, filename: str = "<input>") -> list[tuple[int, str]]:
    """The `(start_line, text)` chunks of `extract_swift_literals`."""
    return [(start_line, text) for start_line, text, _ in extract_swift_literals(source, filename)]


def is_chinese_literal(source: str, start: int, previous: tuple[int, bool, bool] | None) -> bool:
    """Whether the literal at `start` is written as Chinese: by its label, or
    because it directly follows the literal `previous` (its end, whether it has
    Chinese characters, whether it is Chinese) as `"English", "中文"`, or
    continues a Chinese one with `+`."""
    if CHINESE_LABEL.search(source, max(0, start - 80), start):
        return True
    if previous is None:
        return False
    end, has_han, chinese = previous
    between = source[end:start].strip()
    return (between == "," and not has_han) or (between == "+" and chinese)


def extract_swift_literals(source: str, filename: str = "<input>") -> list[tuple[int, str, bool]]:
    """Extracts `(start_line, text, is_chinese)` chunks from every Swift string
    literal in `source`, skipping `//` and nested `/* ... */` comments, while
    descending into `\\(...)` interpolations so nested string literals are also
    checked.
    """
    segments: list[tuple[int, str, bool]] = []
    # Stack frames:
    #   ["code", paren_depth, is_interpolation, last_literal]
    #   ["string", hashes, multiline, is_chinese, has_han]
    stack: list[list] = [["code", 0, False, None]]
    n = len(source)
    i = 0
    line = 1
    buf: list[str] = []
    buf_line = 1

    def flush() -> None:
        if buf:
            text = "".join(buf)
            stack[-1][4] = stack[-1][4] or bool(HAN.search(text))
            segments.append((buf_line, text, stack[-1][3]))
            buf.clear()

    while i < n:
        frame = stack[-1]
        if frame[0] == "code":
            c = source[i]
            if c == "\n":
                line += 1
                i += 1
                continue
            if c == "/" and i + 1 < n and source[i + 1] == "/":
                j = source.find("\n", i + 2)
                if j < 0:
                    break
                line += 1
                i = j + 1
                continue
            if c == "/" and i + 1 < n and source[i + 1] == "*":
                depth = 1
                i += 2
                while i < n and depth > 0:
                    if source[i] == "\n":
                        line += 1
                        i += 1
                    elif source[i] == "/" and i + 1 < n and source[i + 1] == "*":
                        depth += 1
                        i += 2
                    elif source[i] == "*" and i + 1 < n and source[i + 1] == "/":
                        depth -= 1
                        i += 2
                    else:
                        i += 1
                continue
            if c == "#" or c == '"':
                j = i
                while j < n and source[j] == "#":
                    j += 1
                if j < n and source[j] == '"':
                    hashes = j - i
                    multiline = source.startswith('"""', j)
                    outer_chinese = len(stack) > 1 and stack[-2][3]
                    chinese = outer_chinese or is_chinese_literal(source, i, frame[3])
                    i = j + (3 if multiline else 1)
                    stack.append(["string", hashes, multiline, chinese, False])
                    buf_line = line
                    continue
                i = j if j > i else i + 1
                continue
            if frame[2]:
                if c == "(":
                    frame[1] += 1
                elif c == ")":
                    if frame[1] == 0:
                        stack.pop()
                        buf_line = line
                        i += 1
                        continue
                    frame[1] -= 1
            i += 1
        else:
            hashes, multiline = frame[1], frame[2]
            closer = ('"""' if multiline else '"') + "#" * hashes
            if source.startswith(closer, i):
                flush()
                stack.pop()
                i += len(closer)
                stack[-1][3] = (i, frame[4], frame[3])
                continue
            escape = "\\" + "#" * hashes
            if source.startswith(escape, i):
                after = i + len(escape)
                if after < n and source[after] == "(":
                    flush()
                    stack.append(["code", 0, True, None])
                    i = after + 1
                    continue
                if after < n:
                    escaped = source[after]
                    if escaped == "\n":
                        line += 1
                    elif escaped == "n":
                        buf.append("\n")
                    elif escaped == "t":
                        buf.append("\t")
                    elif escaped == "r":
                        buf.append("\r")
                    else:
                        buf.append(escaped)
                    i = after + 1
                    continue
            c = source[i]
            if not buf:
                buf_line = line
            if c == "\n":
                flush()
                line += 1
                buf_line = line
                i += 1
                continue
            buf.append(c)
            i += 1

    if len(stack) != 1:
        raise ValueError(f"{filename}: unterminated Swift string literal (stack depth {len(stack)})")
    return segments


def scan_text_line(
    path: str, line_no: int, text: str, rules: tuple[TermRule, ...] = RULES, chinese: bool = False
) -> list[Violation]:
    hits: list[Violation] = []
    for rule in rules:
        if rule.matches(text, chinese):
            snippet = text.strip()
            if len(snippet) > 120:
                snippet = snippet[:117] + "..."
            hits.append(Violation(path=path, line=line_no, term=rule.term, preferred=rule.preferred, snippet=snippet))
    return hits


def scan_swift_file(abs_path: str, rel_path: str, rules: tuple[TermRule, ...] = RULES) -> list[Violation]:
    with open(abs_path, encoding="utf-8") as f:
        source = f.read()
    violations: list[Violation] = []
    for start_line, chunk, chinese in extract_swift_literals(source, rel_path):
        for offset, subline in enumerate(chunk.split("\n")):
            if subline:
                violations.extend(scan_text_line(rel_path, start_line + offset, subline, rules, chinese))
    return violations


def _iter_catalog_values(node, lang: str | None = None):
    if isinstance(node, dict):
        if "stringUnit" in node and isinstance(node["stringUnit"], dict):
            val = node["stringUnit"].get("value")
            if isinstance(val, str):
                yield lang or "", val
        for k, v in node.items():
            if k == "localizations" and isinstance(v, dict):
                for loc_lang, loc_node in v.items():
                    yield from _iter_catalog_values(loc_node, loc_lang)
            elif k != "stringUnit":
                yield from _iter_catalog_values(v, lang)
    elif isinstance(node, list):
        for item in node:
            yield from _iter_catalog_values(item, lang)


def scan_xcstrings_file(abs_path: str, rel_path: str, rules: tuple[TermRule, ...] = RULES) -> list[Violation]:
    with open(abs_path, encoding="utf-8") as f:
        raw_lines = f.readlines()
    data = json.loads("".join(raw_lines))
    violations: list[Violation] = []
    strings = data.get("strings", {})
    for key, entry in sorted(strings.items()):
        for loc_lang, value in _iter_catalog_values(entry):
            for rule in rules:
                if rule.matches(value, loc_lang.startswith("zh")):
                    # Locate best-effort 1-based line number in the JSON file.
                    line_no = 1
                    needle = json.dumps(value, ensure_ascii=False)
                    for idx, raw in enumerate(raw_lines, 1):
                        if needle in raw:
                            line_no = idx
                            break
                    snippet = f"[{loc_lang}] {key}: {value}"
                    if len(snippet) > 120:
                        snippet = snippet[:117] + "..."
                    violations.append(
                        Violation(path=rel_path, line=line_no, term=rule.term, preferred=rule.preferred, snippet=snippet)
                    )
    return violations


def scan_android_strings_xml(abs_path: str, rel_path: str, rules: tuple[TermRule, ...] = RULES) -> list[Violation]:
    """Scans `<string>` and `<item>` values in an Android `strings.xml` file,
    ignoring XML comments and reporting exact 1-based line numbers.
    """
    chinese = os.path.basename(os.path.dirname(abs_path)).startswith("values-zh")
    with open(abs_path, "rb") as f:
        raw_bytes = f.read()

    parser = expat.ParserCreate()
    violations: list[Violation] = []
    # Active entry being collected: [tag_name, entry_label, chunks_of_(line, text)]
    active: list | None = None
    active_depth = 0
    container_name = ""

    def start_element(name: str, attrs: dict[str, str]) -> None:
        nonlocal active, active_depth, container_name
        if active is not None:
            active_depth += 1
            return
        if name in ("string-array", "plurals"):
            container_name = attrs.get("name", "")
        elif name == "string":
            active = ["string", attrs.get("name", ""), []]
            active_depth = 1
        elif name == "item":
            quantity = attrs.get("quantity", "")
            label = f"{container_name}[{quantity}]" if quantity else (container_name or "item")
            active = ["item", label, []]
            active_depth = 1

    def char_data(data: str) -> None:
        if active is not None:
            active[2].append((parser.CurrentLineNumber, data))

    def end_element(name: str) -> None:
        nonlocal active, active_depth, container_name
        if active is not None:
            active_depth -= 1
            if active_depth == 0:
                _, label, chunks = active
                active = None
                if not chunks:
                    return
                # Reconstruct per-line text segments with exact 1-based line numbers.
                line_bufs: dict[int, list[str]] = {}
                for chunk_line, text in chunks:
                    parts = text.split("\n")
                    # Expat's CurrentLineNumber for multiline data can point at the
                    # start of the chunk; advance line number per embedded newline.
                    for offset, part in enumerate(parts):
                        if part:
                            line_bufs.setdefault(chunk_line + offset, []).append(part)
                for line_no in sorted(line_bufs):
                    line_text = "".join(line_bufs[line_no])
                    for rule in rules:
                        if rule.matches(line_text, chinese):
                            snippet = f"{label}: {line_text.strip()}" if label else line_text.strip()
                            if len(snippet) > 120:
                                snippet = snippet[:117] + "..."
                            violations.append(
                                Violation(
                                    path=rel_path,
                                    line=line_no,
                                    term=rule.term,
                                    preferred=rule.preferred,
                                    snippet=snippet,
                                )
                            )
            return
        if name in ("string-array", "plurals"):
            container_name = ""

    parser.StartElementHandler = start_element
    parser.CharacterDataHandler = char_data
    parser.EndElementHandler = end_element
    parser.Parse(raw_bytes, True)
    return violations


def scan_repo(root: str = ROOT, rules: tuple[TermRule, ...] = RULES) -> tuple[int, list[Violation]]:
    files_scanned = 0
    violations: list[Violation] = []
    for rel_dir in SCAN_DIRS:
        base = os.path.join(root, rel_dir)
        if not os.path.isdir(base):
            continue
        for dirpath, _, filenames in os.walk(base):
            for fn in sorted(filenames):
                if not fn.endswith(".swift"):
                    continue
                abs_path = os.path.join(dirpath, fn)
                rel_path = os.path.relpath(abs_path, root).replace(os.sep, "/")
                if rel_path in SKIP_FILES:
                    continue
                files_scanned += 1
                violations.extend(scan_swift_file(abs_path, rel_path, rules))
    for rel_cat in SCAN_CATALOGS:
        abs_path = os.path.join(root, rel_cat)
        if os.path.isfile(abs_path):
            files_scanned += 1
            violations.extend(scan_xcstrings_file(abs_path, rel_cat, rules))
    for rel_res in SCAN_ANDROID_RES_DIRS:
        res_base = os.path.join(root, rel_res)
        if not os.path.isdir(res_base):
            continue
        for bucket in sorted(os.listdir(res_base)):
            if bucket != "values" and not bucket.startswith("values-"):
                continue
            abs_path = os.path.join(res_base, bucket, "strings.xml")
            if os.path.isfile(abs_path):
                rel_path = os.path.relpath(abs_path, root).replace(os.sep, "/")
                files_scanned += 1
                violations.extend(scan_android_strings_xml(abs_path, rel_path, rules))
    return files_scanned, violations


def run_selftest() -> int:
    # 1. Every rule catches its own prohibited term inside a Swift string literal.
    for rule in RULES:
        sample = f'let s = "prefix {rule.term} suffix"\n'
        segs = extract_swift_string_segments(sample)
        hits = []
        for ln, chunk in segs:
            hits.extend(scan_text_line("sample.swift", ln, chunk, chinese=rule.chinese_only))
        assert any(h.term == rule.term and h.line == 1 for h in hits), f"Rule {rule.term} failed to match"

    # 2. Comments (single-line and nested block) are ignored.
    comment_src = """\
// 台湾鉄道 台北メトロ 桃園空港メトロ 新北メトロ 折返し 閉そく 端站
/* outer 桃園メトロ
   /* nested 台中メトロ 高雄メトロ */
   香港鉄路 軽鉄 区間閉鎖 */
let ok = "台鉄・台北MRT・桃園空港MRT・新北MRT・台中MRT・高雄MRT・香港MTR・ライトレール・折り返し・閉塞・運転見合わせ・終點站"
"""
    hits = []
    for ln, chunk in extract_swift_string_segments(comment_src):
        hits.extend(scan_text_line("comments.swift", ln, chunk))
    assert hits == [], f"Unexpected comment/clean hits: {hits}"

    # 3. Raw multiline strings (translation table format) report exact 1-based line numbers.
    raw_src = '#"""\nGood key\t台鉄\nBad key\t台湾鉄道の支線\nAlso bad\t自動閉そく\n"""#\n'
    hits = []
    for ln, chunk in extract_swift_string_segments(raw_src):
        hits.extend(scan_text_line("Japanese_Test.swift", ln, chunk))
    assert [(h.line, h.term) for h in hits] == [(3, "台湾鉄道"), (4, "閉そく")], f"Bad raw multiline hits: {hits}"

    # 4. Nested string literals inside string interpolations and escaped quotes work.
    interp_src = r'''let x = "ok \"quote\" \(flag ? "折返し可能" : "折り返し可能")"''' + "\n"
    hits = []
    for ln, chunk in extract_swift_string_segments(interp_src):
        hits.extend(scan_text_line("interp.swift", ln, chunk))
    assert [(h.line, h.term) for h in hits] == [(1, "折返し")], f"Bad interp hits: {hits}"

    # 5. 頭端站 (stub-end terminal station) is allowed; standalone 端站 is caught.
    terminal_src = 'let a = "圓頂頭端站大廳"\nlet b = "端站折返時間估計不足"\n'
    hits = []
    for ln, chunk in extract_swift_string_segments(terminal_src):
        hits.extend(scan_text_line("terminal.swift", ln, chunk))
    assert [(h.line, h.term) for h in hits] == [(2, "端站")], f"Bad 端站 hits: {hits}"

    # 5b. Real-world map terminology rules catch variants and allow preferred forms.
    map_src = (
        'let ok1 = "實景地圖 / real-world map / real-world maps / 実在の地図"\n'
        'let bad1 = "Open the Real Maps view"\n'
        'let bad2 = "切換到真實地圖與真实地图"\n'
        'let bad3 = "実景マップと実在マップ"\n'
    )
    hits = []
    for ln, chunk in extract_swift_string_segments(map_src):
        hits.extend(scan_text_line("map_terms.swift", ln, chunk))
    assert [(h.line, h.term) for h in hits] == [
        (2, "real map"),
        (3, "真實地圖"),
        (3, "真实地图"),
        (4, "実景マップ"),
        (4, "実在マップ"),
    ], f"Bad real-world map hits: {hits}"

    # 5c. Taiwan's Chinese railway wording (decision 1888): 空港 is caught in
    # Chinese only, and names that hold it are allowed.
    chinese_src = (
        'language.text("Across the platform, \\(m) min", "對面換乘 \\(m) 分")\n'
        'Row(label: "發車間隔")\n'
        'Title(english: "Airport Express", traditionalChinese: "281 系空港特急", japanese: "空港特急電車")\n'
        'Trilingual("Airport", "往空港的列車", "空港連絡")\n'
        'language.text("To \\(name)", "\\(late ? "誤點的" : "")空港列車")\n'
        'Stop(nameZH: "福岡" +\n    "空港", nameJA: "福岡空港")\n'
        'Station("KK16", "羽田空港第3ターミナル")\n'
        'language.text("Airport Line", "福岡市地鐵空港線與關西空港線")\n'
        'Stop(zhAlt: "中部國際空港", zh: "關西國際空港", jaName: "空港")\n'
        'language.text("MLIT", "日本國土交通省《令和 7 年空港管理狀況調書》")\n'
        'let ok = "轉乘／班距／機場"\n'
    )
    hits = []
    for ln, chunk, chinese in extract_swift_literals(chinese_src):
        hits.extend(scan_text_line("chinese.swift", ln, chunk, chinese=chinese))
    assert [(h.line, h.term) for h in hits] == [
        (1, "換乘"), (2, "發車間隔"), (3, "空港"), (4, "空港"), (5, "空港"), (7, "空港"),
    ], f"Bad Chinese wording hits: {hits}"

    # 5d. Private studio skill path guardrail (decision 2465, P3-6): caught
    # case-insensitively and never present literally in this script itself.
    private_src = (
        f'let leak1 = "See {PRIVATE_STUDIO_SKILLS_PATH}ui-review.md"\n'
        f'let leak2 = "See {PRIVATE_STUDIO_SKILLS_PATH.upper()}model-look/"\n'
        'let ok = "See the private assets repository"\n'
    )
    hits = []
    for ln, chunk in extract_swift_string_segments(private_src):
        hits.extend(scan_text_line("private_path.swift", ln, chunk))
    assert [(h.line, h.term) for h in hits] == [
        (1, PRIVATE_STUDIO_SKILLS_PATH),
        (2, PRIVATE_STUDIO_SKILLS_PATH),
    ], f"Bad private path hits: {hits}"
    with open(os.path.abspath(__file__), encoding="utf-8") as self_file:
        assert PRIVATE_STUDIO_SKILLS_PATH not in self_file.read(), "check_terms.py must not contain the literal path"

    # 6. Repo scan skips TrilingualRailGlossarySpec.swift and catches xcstrings violations.
    with tempfile.TemporaryDirectory() as tmp:
        gp = os.path.join(tmp, "Sources/GamePresentation")
        vw = os.path.join(tmp, "RailwayGameApp/Views")
        rs = os.path.join(tmp, "RailwayGameApp/Resources")
        os.makedirs(gp)
        os.makedirs(vw)
        os.makedirs(rs)
        with open(os.path.join(gp, "TrilingualRailGlossarySpec.swift"), "w", encoding="utf-8") as f:
            f.write('let fixture = "軽鉄"\n')
        with open(os.path.join(vw, "DemoView.swift"), "w", encoding="utf-8") as f:
            f.write('let title = "区間閉鎖中"\n')
        with open(os.path.join(rs, "Localizable.xcstrings"), "w", encoding="utf-8") as f:
            json.dump({
                "sourceLanguage": "en",
                "strings": {
                    "Line": {
                        "localizations": {
                            "ja": {"stringUnit": {"state": "translated", "value": "高雄メトロレッドライン"}}
                        }
                    },
                    "Airport": {
                        "localizations": {
                            "ja": {"stringUnit": {"state": "translated", "value": "空港"}},
                            "zh-Hant": {"stringUnit": {"state": "translated", "value": "空港"}}
                        }
                    }
                }
            }, f, ensure_ascii=False, indent=2)
        count, repo_hits = scan_repo(tmp)
        assert count == 2, f"Expected 2 scanned files (skipping glossary spec), got {count}"
        assert {(h.path, h.term) for h in repo_hits} == {
            ("RailwayGameApp/Views/DemoView.swift", "区間閉鎖"),
            ("RailwayGameApp/Resources/Localizable.xcstrings", "高雄メトロ"),
            ("RailwayGameApp/Resources/Localizable.xcstrings", "空港"),
        }, f"Bad repo hits: {repo_hits}"

    # 7. Android values*/strings.xml scanning catches prohibited terms with exact
    # line numbers, ignores XML comments, and allows 頭端站.
    with tempfile.TemporaryDirectory() as tmp:
        res = os.path.join(tmp, "Android/app/src/main/res")
        for bucket in ("values", "values-ja", "values-zh-rTW"):
            os.makedirs(os.path.join(res, bucket))
        with open(os.path.join(res, "values/strings.xml"), "w", encoding="utf-8") as f:
            f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <string name="app_name">Railway Game</string>\n</resources>\n')
        with open(os.path.join(res, "values-ja/strings.xml"), "w", encoding="utf-8") as f:
            f.write(
                '<?xml version="1.0" encoding="utf-8"?>\n'
                '<resources>\n'
                '    <!-- 台北メトロ 桃園空港メトロ 新北メトロ -->\n'
                '    <string name="ok_line">台北MRT 板南線 空港</string>\n'
                '    <string name="bad_tymc">桃園空港メトロ</string>\n'
                '    <string name="bad_ntmc">新北メトロ 環状線</string>\n'
                '    <string name="bad_trtc">台北メトロ 文湖線</string>\n'
                '</resources>\n'
            )
        with open(os.path.join(res, "values-zh-rTW/strings.xml"), "w", encoding="utf-8") as f:
            f.write(
                '<?xml version="1.0" encoding="utf-8"?>\n'
                '<resources>\n'
                '    <string name="stub_ok">圓頂頭端站大廳</string>\n'
                '    <string name="bad_term">端站折返時間不足</string>\n'
                '    <string name="bad_airport">空港</string>\n'
                '</resources>\n'
            )
        count, android_hits = scan_repo(tmp)
        assert count == 3, f"Expected 3 Android XML files, got {count}"
        assert [(h.path, h.line, h.term) for h in android_hits] == [
            ("Android/app/src/main/res/values-ja/strings.xml", 5, "桃園空港メトロ"),
            ("Android/app/src/main/res/values-ja/strings.xml", 6, "新北メトロ"),
            ("Android/app/src/main/res/values-ja/strings.xml", 7, "台北メトロ"),
            ("Android/app/src/main/res/values-zh-rTW/strings.xml", 4, "端站"),
            ("Android/app/src/main/res/values-zh-rTW/strings.xml", 5, "空港"),
        ], f"Bad Android XML hits: {android_hits}"

    print(f"selftest passed ({len(RULES)} rules, 8 test groups)")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        description="Check Swift string literals, String Catalogs, and Android strings.xml for prohibited railway terminology."
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="Scan the repository and exit non-zero on violations.")
    mode.add_argument("--selftest", action="store_true", help="Run built-in unit tests.")
    parser.add_argument("--root", default=ROOT, help="Repository root (defaults to this checkout).")
    args = parser.parse_args(argv[1:])

    if args.selftest:
        return run_selftest()

    files_scanned, violations = scan_repo(args.root)
    if violations:
        for v in violations:
            print(f"{v.path}:{v.line}: prohibited term '{v.term}' (prefer '{v.preferred}'): {v.snippet}")
        print(f"FAILED: {len(violations)} prohibited term(s) across {files_scanned} scanned files.", file=sys.stderr)
        return 1
    print(f"OK: 0 prohibited terms across {files_scanned} scanned files ({len(RULES)} rules).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
