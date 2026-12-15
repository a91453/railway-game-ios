#!/usr/bin/env python3
"""Decision 1561: App Store 1.0 Dynamic Type (XS to AX5) text expansion and
narrow window line budget audit.

Reads `Sources/GamePresentation/AppStoreDynamicTypeOverflowSpec.swift`, the
engine, the XCTest file and `docs/decisions/1561.md`, recomputes every
standard scenario, audit case, the trilingual expansion table and the whole
matrix (10 terms x 4 windows x 12 sizes x 3 languages) with its own copy of
the whole-number formulas, and compares them character for character.

  --check     check the contract (exit 1 on any issue)
  --selftest  tamper with in-memory copies and prove each tamper is caught
  --pending   list every gameDefault number still to be measured on devices
  --emit      print the computed results and digest (for authors)

Python standard library only.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/AppStoreDynamicTypeOverflowSpec.swift"
ENGINE = "Sources/GamePresentation/AppStoreDynamicTypeOverflowEngine.swift"
TEST = "Tests/GamePresentationTests/AppStoreDynamicTypeOverflowTests.swift"
DOC = "docs/decisions/1561.md"
TOOL = "tools/ui-checks/appstore_dynamic_type_overflow_audit.py"
FILES = [SPEC, ENGINE, TEST, DOC, TOOL]
SWIFT_FILES = [SPEC, ENGINE, TEST]

HEADING = (
    "### 1561. App Store 1.0 多語動態字體（Dynamic Type XS–AX5）文字擴張防截斷"
    "與極窄螢幕折行預算契約（APPSTORE-DYNAMIC-TYPE-TEXT-OVERFLOW-SPEC）"
)

# Written backwards so that this file does not itself contain them.
FORBIDDEN_REVERSED = [
    "edualc@", "/sresU/", "hehnileihc", "etavirp-stessa-yawliar",
    "etavirp-ecnerefer-yawliar", "artlu-teud", "caMliaRtfiwS", "/etadpu",
    "tohspans_ecnerefer", "ecnerefer-liar", "naelc_evihcra_etis",
]
FORBIDDEN = [word[::-1] for word in FORBIDDEN_REVERSED]

# The dollar sign (U+0024), built from its code so that this file does not
# contain it: MoneyTextSourceTests rejects currency signs in Swift, and this
# contract writes none at all, not even a closure shorthand.
DOLLAR = chr(0x24)
CURRENCY = re.compile(re.escape(DOLLAR))

# Values the owner's brief fixes; a change is a decision change, not a tune.
FIXED_VALUES = {
    "dynamicType.extraSmall": 820,
    "dynamicType.large": 1_000,
    "dynamicType.accessibility1": 1_650,
    "dynamicType.accessibility5": 3_100,
    "viewport.iphoneSE375": 375,
    "viewport.iphonePro393": 393,
    "viewport.ipadMini744": 744,
    "viewport.splitThird320": 320,
    "width.cjkFullWidth": 1_000,
}

# The kinsoku marks and CJK blocks the three languages cannot do without.
REQUIRED_NO_BREAK_BEFORE = "、。」ーっゃゅょッャュョ"
REQUIRED_CJK_RANGES = [(0x3000, 0x303F), (0x3040, 0x30FF), (0x4E00, 0x9FFF), (0xFF01, 0xFF60)]

SIZES = [
    "extraSmall", "small", "medium", "large", "extraLarge", "extraExtraLarge",
    "extraExtraExtraLarge", "accessibility1", "accessibility2", "accessibility3",
    "accessibility4", "accessibility5",
]
VIEWPORTS = ["iphoneSE375", "iphonePro393", "ipadMini744", "splitThird320"]
LANGUAGES = [("zhHant", "zh-Hant"), ("ja", "ja"), ("en", "en")]
KINDS = ["hudButtonLabel", "trainServiceRow", "acquisitionCard"]
DISPOSITIONS = ["fitsSingleLine", "wrapWithinBudget", "switchToVerticalStack", "overflowTruncationViolation"]


# ---------------------------------------------------------------- parsing

def load(root: Path) -> dict:
    """Every contract file; a missing one reads as empty and fails --check."""
    return {name: (root / name).read_text(encoding="utf-8") if (root / name).is_file() else "" for name in FILES}


def swift_string(raw: str) -> str:
    return raw.replace('\\"', '"').replace("\\\\", "\\")


def block(text: str, name: str) -> str:
    match = re.search(r"public static let " + name + r"\b[^=]*= \[(.*?)\n    \]", text, re.S)
    if not match:
        raise ValueError(f"spec: no `{name}` array")
    return match.group(1)


STR = r'"((?:[^"\\]|\\.)*)"'

CONSTANT = re.compile(
    r'DynamicTypeOverflowConstant\(key: ' + STR + r', value: (-?\d+), provenance: \.(\w+), note: ' + STR + r'\)'
)
COMPONENT = re.compile(
    r'DynamicTypeOverflowComponent\(id: ' + STR + r', title: ' + STR + r', kind: \.(\w+), '
    r'widthPermille: (-?\d+), horizontalInsetPt: (-?\d+), itemsPerRow: (-?\d+), itemGapPt: (-?\d+), '
    r'itemPaddingPt: (-?\d+), leadingAccessoryPt: (-?\d+), trailingAccessoryPt: (-?\d+), '
    r'accessoryScales: (true|false), basePt: (-?\d+), stackable: (true|false)\)'
)
TERM = re.compile(
    r'DynamicTypeOverflowTerm\(id: ' + STR + r', componentID: ' + STR + r', zhHant: ' + STR
    + r', ja: ' + STR + r', en: ' + STR + r'\)'
)
SCENARIO = re.compile(
    r'DynamicTypeOverflowScenario\(id: ' + STR + r', title: ' + STR + r', componentID: ' + STR
    + r', viewport: \.(\w+), size: \.(\w+), zhHant: ' + STR + r', ja: ' + STR + r', en: ' + STR
    + r', expectedZhHant: \.(\w+), expectedJa: \.(\w+), expectedEn: \.(\w+)\)'
)
CASE = re.compile(
    r'DynamicTypeOverflowAuditCase\(id: ' + STR + r', title: ' + STR + r', input: (\.(?:term|custom)\(.*?\)), expected: ' + STR + r'\)'
)
TERM_INPUT = re.compile(r'\.term\(id: ' + STR + r', language: \.(\w+), viewport: \.(\w+), size: \.(\w+)\)')
CUSTOM_INPUT = re.compile(
    r'\.custom\(componentID: ' + STR + r', text: ' + STR + r', viewportPt: (-?\d+), size: \.(\w+), maxLines: (-?\d+)\)'
)


def parse_spec(text: str) -> dict:
    constants = [
        {"key": swift_string(m.group(1)), "value": int(m.group(2)), "provenance": m.group(3), "note": swift_string(m.group(4))}
        for m in CONSTANT.finditer(block(text, "constants"))
    ]
    components = []
    for m in COMPONENT.finditer(block(text, "components")):
        g = m.groups()
        components.append({
            "id": swift_string(g[0]), "title": swift_string(g[1]), "kind": g[2],
            "widthPermille": int(g[3]), "inset": int(g[4]), "items": int(g[5]), "gap": int(g[6]),
            "padding": int(g[7]), "leading": int(g[8]), "trailing": int(g[9]),
            "accessoryScales": g[10] == "true", "basePt": int(g[11]), "stackable": g[12] == "true",
        })
    terms = [
        {"id": swift_string(m.group(1)), "component": swift_string(m.group(2)),
         "zhHant": swift_string(m.group(3)), "ja": swift_string(m.group(4)), "en": swift_string(m.group(5))}
        for m in TERM.finditer(block(text, "terms"))
    ]
    scenarios = []
    for m in SCENARIO.finditer(block(text, "standardScenarios")):
        g = m.groups()
        scenarios.append({
            "id": swift_string(g[0]), "title": swift_string(g[1]), "component": swift_string(g[2]),
            "viewport": g[3], "size": g[4], "zhHant": swift_string(g[5]), "ja": swift_string(g[6]),
            "en": swift_string(g[7]), "expected": {"zhHant": g[8], "ja": g[9], "en": g[10]},
        })
    cases = []
    for m in CASE.finditer(block(text, "standardAuditCases")):
        raw_input = m.group(3)
        term = TERM_INPUT.fullmatch(raw_input)
        custom = CUSTOM_INPUT.fullmatch(raw_input)
        if term:
            case_input = {"type": "term", "term": swift_string(term.group(1)), "language": term.group(2),
                          "viewport": term.group(3), "size": term.group(4)}
        elif custom:
            case_input = {"type": "custom", "component": swift_string(custom.group(1)),
                          "text": swift_string(custom.group(2)), "viewportPt": int(custom.group(3)),
                          "size": custom.group(4), "maxLines": int(custom.group(5))}
        else:
            raise ValueError(f"spec: cannot read the input of case {m.group(1)}")
        cases.append({"id": swift_string(m.group(1)), "title": swift_string(m.group(2)),
                      "input": case_input, "expected": swift_string(m.group(4))})

    def scalar_string(name: str) -> str:
        match = re.search(r"public static let " + name + r' = ' + STR, text)
        if not match:
            raise ValueError(f"spec: no `{name}`")
        return swift_string(match.group(1))

    ranges_match = re.search(r"public static let cjkScalarRanges: \[ClosedRange<UInt32>\] = \[([^\]]*)\]", text)
    if not ranges_match:
        raise ValueError("spec: no `cjkScalarRanges`")
    ranges = [(int(a, 16), int(b, 16)) for a, b in re.findall(r"0x([0-9A-Fa-f_]+)\.\.\.0x([0-9A-Fa-f_]+)",
                                                               ranges_match.group(1).replace("_", ""))]
    digest = re.search(r"public static let matrixDigest: UInt64 = 0x([0-9A-Fa-f_]+)", text)
    if not digest:
        raise ValueError("spec: no `matrixDigest`")
    return {
        "constants": constants, "components": components, "terms": terms,
        "scenarios": scenarios, "cases": cases,
        "noBreakBefore": scalar_string("noBreakBeforeScalars"),
        "narrow": scalar_string("latinNarrowScalars"),
        "wide": scalar_string("latinWideScalars"),
        "cjkRanges": ranges,
        "digest": int(digest.group(1).replace("_", ""), 16),
    }


# ---------------------------------------------------------------- engine

class Rejected(Exception):
    pass


def ceil_div(a: int, b: int) -> int:
    return -((-a) // b)


class Engine:
    def __init__(self, spec: dict):
        self.spec = spec
        self.values = {}
        for c in spec["constants"]:
            self.values.setdefault(c["key"], c["value"])
        self.components = {c["id"]: c for c in spec["components"]}
        self.terms = {t["id"]: t for t in spec["terms"]}

    def v(self, key: str) -> int:
        return self.values.get(key, 0)

    def scale(self, size: str) -> int:
        return self.v(f"dynamicType.{size}")

    # glyph widths, thousandths of an em
    def glyph_em(self, ch: str) -> int:
        cp = ord(ch)
        if ch == " ":
            return self.v("width.space")
        if any(lo <= cp <= hi for lo, hi in self.spec["cjkRanges"]):
            return self.v("width.cjkFullWidth")
        if ch in self.spec["narrow"]:
            return self.v("width.latinNarrow")
        if ch in self.spec["wide"]:
            return self.v("width.latinWide")
        if "0" <= ch <= "9":
            return self.v("width.digit")
        if "A" <= ch <= "Z":
            return self.v("width.latinUpper")
        if "a" <= ch <= "z":
            return self.v("width.latinLower")
        return self.v("width.other")

    def is_cjk(self, ch: str) -> bool:
        cp = ord(ch)
        return any(lo <= cp <= hi for lo, hi in self.spec["cjkRanges"])

    def units(self, text: str) -> list:
        """Break units: [space before (em), [glyph em], is CJK]."""
        units = []
        pending_space = 0
        current = None
        for ch in text:
            em = self.glyph_em(ch)
            if ch == " ":
                current = None
                pending_space += em
                continue
            if self.is_cjk(ch):
                if ch in self.spec["noBreakBefore"] and current is not None:
                    current[1].append(em)
                    continue
                current = [pending_space, [em], True]
                units.append(current)
                pending_space = 0
                continue
            if current is not None and not current[2]:
                current[1].append(em)
                continue
            current = [pending_space, [em], False]
            units.append(current)
            pending_space = 0
        return units

    def natural_em(self, units: list) -> int:
        total = 0
        for index, unit in enumerate(units):
            if index > 0:
                total += unit[0]
            total += sum(unit[1])
        return total

    @staticmethod
    def wrap(units: list, font_milli: int, avail_micro: int):
        """Greedy line count and whether a unit had to be split."""
        lines = 0
        current = 0
        open_line = False
        overflow = False
        for space, glyphs, _ in units:
            width = sum(glyphs) * font_milli
            if open_line and current + space * font_milli + width <= avail_micro:
                current += space * font_milli + width
                continue
            if width <= avail_micro:
                lines += 1
                current = width
                open_line = True
                continue
            overflow = True
            lines += 1
            current = 0
            for glyph in glyphs:
                w = glyph * font_milli
                if current > 0 and current + w > avail_micro:
                    lines += 1
                    current = w
                else:
                    current += w
            open_line = True
        return lines, overflow

    def avail_milli(self, comp: dict, viewport_pt: int, scale: int, stacked: bool) -> int:
        row = viewport_pt * comp["widthPermille"] - 2 * comp["inset"] * 1000
        if stacked:
            return max(0, row - 2 * comp["padding"] * 1000)
        accessory_scale = scale if comp["accessoryScales"] else 1000
        accessories = (comp["leading"] + comp["trailing"]) * accessory_scale
        gaps = (comp["items"] - 1) + (1 if comp["leading"] > 0 else 0) + (1 if comp["trailing"] > 0 else 0)
        free = row - accessories - gaps * comp["gap"] * 1000
        if free <= 0:
            return 0
        return max(0, free // comp["items"] - 2 * comp["padding"] * 1000)

    def layout(self, component_id: str, text: str, viewport_pt: int, size: str, max_lines: int) -> dict:
        comp = self.components.get(component_id)
        if comp is None:
            raise Rejected("unknownComponent")
        if viewport_pt <= 0:
            raise Rejected("nonPositiveViewportWidth")
        if max_lines < 1:
            raise Rejected("invalidMaxLines")
        if text.strip(" ") == "":
            raise Rejected("emptyText")
        scale = self.scale(size)
        font_milli = comp["basePt"] * scale
        units = self.units(text)
        text_micro = self.natural_em(units) * font_milli
        force_stack = comp["stackable"] and scale >= self.v("layout.forceStackFromPermille")

        def attempt(stacked: bool):
            avail = self.avail_milli(comp, viewport_pt, scale, stacked)
            if avail <= 0:
                return avail, 0, True
            lines, overflow = self.wrap(units, font_milli, avail * 1000)
            return avail, lines, overflow

        outcome = None
        if not force_stack:
            avail, lines, overflow = attempt(False)
            if avail > 0 and lines == 1 and not overflow:
                outcome = ("fitsSingleLine", avail, lines)
            elif avail > 0 and lines <= max_lines and not overflow:
                outcome = ("wrapWithinBudget", avail, lines)
        if outcome is None and comp["stackable"]:
            avail, lines, overflow = attempt(True)
            if avail > 0 and lines <= max_lines and not overflow:
                outcome = ("switchToVerticalStack", avail, lines)
        if outcome is None:
            avail, lines, _ = attempt(comp["stackable"])
            outcome = ("overflowTruncationViolation", avail, lines)
        disposition, avail, lines = outcome
        line_height = ceil_div(font_milli * self.v("metrics.lineHeightPermille"), 1000)
        height = lines * line_height + 2 * self.v("metrics.verticalPaddingPt") * 1000
        cap = self.v("math.riskCapPermille")
        risk = cap if avail <= 0 else min(cap, ceil_div(text_micro, avail * max_lines))
        return {
            "disposition": disposition, "lines": lines, "text": ceil_div(text_micro, 1000),
            "avail": avail, "height": height, "risk": risk,
        }

    @staticmethod
    def summary(result: dict) -> str:
        return (f"{result['disposition']};lines={result['lines']};text={result['text']};"
                f"avail={result['avail']};height={result['height']};risk={result['risk']}")

    def evaluate_text(self, component_id: str, text: str, viewport_pt: int, size: str, max_lines: int) -> str:
        try:
            return self.summary(self.layout(component_id, text, viewport_pt, size, max_lines))
        except Rejected as error:
            return f"rejected;{error}"

    def kind_max_lines(self, component_id: str) -> int:
        comp = self.components.get(component_id)
        return self.v(f"container.{comp['kind']}.maxLines") if comp else 0

    def term_result(self, term: dict, language: str, viewport: str, size: str) -> str:
        return self.evaluate_text(term["component"], term[language], self.v(f"viewport.{viewport}"), size,
                                  self.kind_max_lines(term["component"]))

    def evaluate_case(self, case: dict) -> str:
        data = case["input"]
        if data["type"] == "term":
            term = self.terms.get(data["term"])
            if term is None:
                return "rejected;unknownTerm"
            return self.term_result(term, data["language"], data["viewport"], data["size"])
        return self.evaluate_text(data["component"], data["text"], data["viewportPt"], data["size"], data["maxLines"])

    def scenario_dispositions(self, scenario: dict) -> dict:
        out = {}
        for language, _ in LANGUAGES:
            summary = self.evaluate_text(scenario["component"], scenario[language], self.v(f"viewport.{scenario['viewport']}"),
                                         scenario["size"], self.kind_max_lines(scenario["component"]))
            out[language] = summary.split(";")[0]
        return out

    def matrix_lines(self) -> list:
        lines = []
        for term in self.spec["terms"]:
            for viewport in VIEWPORTS:
                for size in SIZES:
                    for language, code in LANGUAGES:
                        lines.append(f"{term['id']}|{viewport}|{size}|{code}|{self.term_result(term, language, viewport, size)}")
        return lines

    @staticmethod
    def digest(lines: list) -> int:
        value = 0xCBF29CE484222325
        for byte in "\n".join(lines).encode("utf-8"):
            value ^= byte
            value = (value * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
        return value

    def expansion_rows(self) -> list:
        """Each term at iPhone Pro 393 pt, large: widths in mpt and expansion against zh-Hant."""
        rows = []
        for term in self.spec["terms"]:
            widths = {}
            for language, _ in LANGUAGES:
                try:
                    result = self.layout(term["component"], term[language], self.v("viewport.iphonePro393"), "large",
                                         self.kind_max_lines(term["component"]))
                    widths[language] = result["text"]
                except Rejected:
                    widths[language] = 0
            widest = max(LANGUAGES, key=lambda pair: (widths[pair[0]], -LANGUAGES.index(pair)))[1]
            zh = max(1, widths["zhHant"])
            ja = ceil_div(widths["ja"] * 1000, zh)
            en = ceil_div(widths["en"] * 1000, zh)
            rows.append(f"{term['id']}|zh={zh}|ja={widths['ja']}|en={widths['en']}|"
                        f"jaPermille={ja}|enPermille={en}|widest={widest}")
        return rows

    def trilingual_violations(self) -> list:
        return [line for line in self.matrix_lines() if "|overflowTruncationViolation;" in line or "|rejected;" in line]


# ---------------------------------------------------------------- checks

def registry_issues(spec: dict) -> list:
    issues = []
    keys = [c["key"] for c in spec["constants"]]
    for key in sorted({k for k in keys if keys.count(k) > 1}):
        issues.append(f"spec: constant {key} appears more than once")
    values = {c["key"]: c for c in spec["constants"]}
    for size in SIZES:
        if f"dynamicType.{size}" not in values:
            issues.append(f"spec: no scale for {size}")
    scales = [values.get(f"dynamicType.{size}", {"value": 0})["value"] for size in SIZES]
    if any(b <= a for a, b in zip(scales, scales[1:])):
        issues.append(f"spec: Dynamic Type scales are not strictly increasing: {scales}")
    for viewport in VIEWPORTS:
        if f"viewport.{viewport}" not in values:
            issues.append(f"spec: no width for {viewport}")
    for kind in KINDS:
        entry = values.get(f"container.{kind}.maxLines")
        if entry is None or entry["value"] < 1:
            issues.append(f"spec: container {kind} needs a line budget of at least 1")
    for key, value in FIXED_VALUES.items():
        if key in values and values[key]["value"] != value:
            issues.append(f"spec: {key} is {values[key]['value']}, the brief fixes {value}")
    for key in ["dynamicType.large"]:
        if key in values and values[key]["provenance"] != "publicStandard":
            issues.append(f"spec: {key} must be publicStandard")
    for c in spec["constants"]:
        if c["key"].startswith("math.") and c["provenance"] != "exactMath":
            issues.append(f"spec: {c['key']} must be exactMath")
        if c["key"].split(".")[0] in ("viewport", "container", "width", "metrics", "layout") and c["provenance"] != "gameDefault":
            issues.append(f"spec: {c['key']} must be gameDefault")
        if c["key"].startswith("dynamicType.") and c["key"] != "dynamicType.large" and c["provenance"] != "gameDefault":
            issues.append(f"spec: {c['key']} must be gameDefault")
    ids = [c["id"] for c in spec["components"]]
    if len(ids) != len(set(ids)):
        issues.append("spec: duplicate component id")
    for comp in spec["components"]:
        if comp["kind"] not in KINDS:
            issues.append(f"spec: component {comp['id']} has unknown kind {comp['kind']}")
        if comp["items"] < 1 or comp["basePt"] < 1 or not (1 <= comp["widthPermille"] <= 1000):
            issues.append(f"spec: component {comp['id']} has invalid geometry")
        if min(comp["inset"], comp["gap"], comp["padding"], comp["leading"], comp["trailing"]) < 0:
            issues.append(f"spec: component {comp['id']} has a negative length")
    required = {"buildToolbarCapsule", "routePurchaseCardTitle", "stationBilingualTitleRow", "settingsToggleRow", "fareAmountColumn"}
    for missing in sorted(required - set(ids)):
        issues.append(f"spec: high-risk component {missing} is missing")
    term_ids = [t["id"] for t in spec["terms"]]
    if not (8 <= len(term_ids) <= 10):
        issues.append(f"spec: {len(term_ids)} terms, the brief asks for 8 to 10")
    if len(term_ids) != len(set(term_ids)):
        issues.append("spec: duplicate term id")
    for term in spec["terms"]:
        if term["component"] not in ids:
            issues.append(f"spec: term {term['id']} names unknown component {term['component']}")
        for language, _ in LANGUAGES:
            if term[language].strip() == "":
                issues.append(f"spec: term {term['id']} has no {language} text")
    for mark in REQUIRED_NO_BREAK_BEFORE:
        if mark not in spec["noBreakBefore"]:
            issues.append(f"spec: kinsoku mark {mark} may start a line")
    for low, high in REQUIRED_CJK_RANGES:
        if not any(lo <= low and high <= hi for lo, hi in spec["cjkRanges"]):
            issues.append(f"spec: U+{low:04X}..U+{high:04X} is not measured as CJK")
    if len(spec["scenarios"]) != 12:
        issues.append(f"spec: {len(spec['scenarios'])} scenarios, the contract has 12")
    if len(spec["cases"]) != 16:
        issues.append(f"spec: {len(spec['cases'])} audit cases, the contract has 16")
    for name, items in (("scenario", spec["scenarios"]), ("case", spec["cases"])):
        item_ids = [item["id"] for item in items]
        if len(item_ids) != len(set(item_ids)):
            issues.append(f"spec: duplicate {name} id")
    return issues


def doc_section(doc: str, prefix: str) -> str:
    match = re.search(r"^" + re.escape(prefix) + r"[^\n]*\n(.*?)(?=^## |\Z)", doc, re.S | re.M)
    return match.group(1) if match else ""


def table_rows(section: str) -> list:
    rows = []
    for line in section.splitlines():
        if line.startswith("|") and not re.fullmatch(r"\|[\s|:-]+\|", line):
            rows.append([cell.strip() for cell in line.strip().strip("|").split("|")])
    return rows[1:] if rows else []


def pending_keys(spec: dict) -> list:
    return [c["key"] for c in spec["constants"] if c["provenance"] == "gameDefault"] + \
        [f"component.{c['id']}.geometry" for c in spec["components"]]


def check(texts: dict) -> list:
    issues = [f"{name}: missing or empty" for name in FILES if not texts[name].strip()]
    for name in FILES:
        for word in FORBIDDEN:
            if word in texts[name]:
                issues.append(f"{name}: contains a forbidden word ({word[::-1]} reversed)")
    for name in SWIFT_FILES:
        for number, line in enumerate(texts[name].splitlines(), 1):
            if CURRENCY.search(line):
                issues.append(f"{name}:{number}: has a dollar sign; this contract writes no currency signs")
        if re.search(r"^import (SwiftUI|UIKit|AppKit|CoreGraphics|SpriteKit|Metal)\b", texts[name], re.M):
            issues.append(f"{name}: imports a UI framework; only Foundation (and XCTest in tests)")
        if re.search(r"\b(Double|Float|CGFloat)\b", texts[name]):
            issues.append(f"{name}: uses a floating-point type; this contract is whole numbers only")
    swift = texts[SPEC] + texts[ENGINE] + texts[TEST]
    if re.search(r"\b(IPadSplitSafeAreaHud\w*|AppStoreA11yPalette\w*|AppStoreDynamicTypeLevel|AppStoreViewportTier)\b", swift):
        issues.append("swift: reuses a type name of decision 1513, 1528 or 1548")
    doc = texts[DOC]
    if not doc.startswith(HEADING + "\n"):
        issues.append("doc: the first line is not the decision heading")
    if len(re.findall(r"^### \d+\.", doc, re.M)) != 1:
        issues.append("doc: one decision heading per file")
    try:
        spec = parse_spec(texts[SPEC])
    except ValueError as error:
        return issues + [str(error)]
    issues += registry_issues(spec)
    engine = Engine(spec)

    # constants table
    table = {row[0].strip("`"): row for row in table_rows(doc_section(doc, "## 4. 常數表")) if len(row) >= 3}
    for c in spec["constants"]:
        row = table.get(c["key"])
        if row is None:
            issues.append(f"doc: constant {c['key']} is not in §4")
            continue
        if row[1].replace(",", "") != str(c["value"]) or row[2].strip("`") != c["provenance"]:
            issues.append(f"doc: constant {c['key']} reads {row[1]} {row[2]}, the spec has {c['value']} {c['provenance']}")
    for key in table:
        if key not in {c["key"] for c in spec["constants"]}:
            issues.append(f"doc: §4 lists {key}, which the spec does not have")

    # audit cases
    doc_cases = {row[0].strip("`"): row[-1].strip("`") for row in table_rows(doc_section(doc, "## 7. 十六個標準驗算個案")) if row}
    for case in spec["cases"]:
        got = engine.evaluate_case(case)
        if got != case["expected"]:
            issues.append(f"case {case['id']}: computed {got}, the spec expects {case['expected']}")
        if doc_cases.get(case["id"]) != case["expected"]:
            issues.append(f"case {case['id']}: the decision has {doc_cases.get(case['id'])}, the spec {case['expected']}")
    for extra in sorted(set(doc_cases) - {c["id"] for c in spec["cases"]}):
        issues.append(f"doc: case {extra} is not in the spec")

    # scenarios
    doc_scenarios = {row[0].strip("`"): row[-1] for row in table_rows(doc_section(doc, "## 6. 十二組實戰情境")) if row}
    for scenario in spec["scenarios"]:
        got = engine.scenario_dispositions(scenario)
        if got != scenario["expected"]:
            issues.append(f"scenario {scenario['id']}: computed {got}, the spec expects {scenario['expected']}")
        written = f"zh-Hant `{scenario['expected']['zhHant']}`／ja `{scenario['expected']['ja']}`／en `{scenario['expected']['en']}`"
        if doc_scenarios.get(scenario["id"]) != written:
            issues.append(f"scenario {scenario['id']}: the decision has {doc_scenarios.get(scenario['id'])}, the spec {written}")
    for extra in sorted(set(doc_scenarios) - {s["id"] for s in spec["scenarios"]}):
        issues.append(f"doc: scenario {extra} is not in the spec")

    # expansion table
    doc_expansion = [row for row in table_rows(doc_section(doc, "## 5. 三語擴張率比較矩陣")) if row]
    written_rows = []
    for row in doc_expansion:
        if len(row) == 7:
            written_rows.append(f"{row[0].strip('`')}|zh={row[1]}|ja={row[2]}|en={row[3]}|jaPermille={row[4]}|enPermille={row[5]}|widest={row[6].strip('`')}")
    computed = engine.expansion_rows()
    if written_rows != computed:
        issues.append("doc: §5 expansion table differs from the computed one:\n  " + "\n  ".join(computed))

    # matrix
    lines = engine.matrix_lines()
    digest = engine.digest(lines)
    if digest != spec["digest"]:
        issues.append(f"matrix: digest 0x{digest:016X}, the spec has 0x{spec['digest']:016X}")
    if f"`0x{digest:016X}`" not in doc:
        issues.append(f"doc: the matrix digest 0x{digest:016X} is not written in the decision")
    count = len(spec["terms"]) * len(VIEWPORTS) * len(SIZES) * len(LANGUAGES)
    if f"{count} 列" not in doc:
        issues.append(f"doc: the matrix row count {count} 列 is not written in the decision")
    for line in engine.trilingual_violations():
        issues.append(f"matrix: a registry term is cut off: {line}")

    # pending
    keys = pending_keys(spec)
    noted = re.findall(r"^- `([^`]+)`：", doc_section(doc, "## 9. 待定"), re.M)
    if noted != keys:
        missing = [k for k in keys if k not in noted]
        extra = [k for k in noted if k not in keys]
        issues.append(f"doc: §9 pending list differs (missing {missing}, extra {extra})")

    # the tests name every case and scenario through the registry, and run the engine
    test = texts[TEST]
    for needle in ("standardAuditCases", "standardScenarios", "auditStandardCases", "matrixDigest"):
        if needle not in test:
            issues.append(f"tests: never use {needle}")
    if "auditStandardCases" not in texts[ENGINE]:
        issues.append("engine: no auditStandardCases()")
    return issues


# ---------------------------------------------------------------- selftest

def engine_selftest() -> list:
    """Hand-computed boundaries of the line breaker, independent of the spec's cases."""
    failures = []
    spec = {
        "constants": [
            {"key": "width.cjkFullWidth", "value": 1000, "provenance": "gameDefault", "note": ""},
            {"key": "width.latinLower", "value": 500, "provenance": "gameDefault", "note": ""},
            {"key": "width.space", "value": 250, "provenance": "gameDefault", "note": ""},
        ],
        "components": [], "terms": [], "noBreakBefore": "、ー", "narrow": "", "wide": "",
        "cjkRanges": [(0x3000, 0x30FF), (0x4E00, 0x9FFF)],
    }
    engine = Engine(spec)

    def lines_of(text: str, avail_em: int):
        return Engine.wrap(engine.units(text), 1000, avail_em * 1000)

    expectations = [
        ("四個漢字", 4000, (1, False)),        # exactly fits
        ("四個漢字", 3999, (2, False)),        # one micro-point short
        ("五個漢字字", 2000, (3, False)),      # 2 + 2 + 1
        ("ab cd", 2250, (1, False)),          # 1000 + 250 + 1000
        ("ab cd", 2249, (2, False)),          # breaks at the space
        ("abcdef", 2000, (2, True)),          # an unbreakable word split by glyph
        ("東京、大阪", 2000, (3, False)),       # 、 sticks to 京: 東 | 京、 | 大阪? see below
        ("ラーメン", 1000, (3, False)),         # ー may not start a line
    ]
    # 東京、大阪 at 2 em: units 東(1) 京、(2) 大(1) 阪(1): 東 | 京、 | 大阪 -> 3 lines.
    # ラーメン at 1 em: ラー(2) is split by glyph -> overflow; fix the expectation below.
    expectations[-1] = ("ラーメン", 1000, (4, True))
    for text, avail, expected in expectations:
        got = lines_of(text, avail)
        if got != expected:
            failures.append(f"engine selftest: {text!r} at {avail} em-milli gave {got}, expected {expected}")
    return failures


def selftest(texts: dict) -> int:
    baseline = check(texts)
    if baseline:
        print("selftest: the real files already fail --check; fix them first")
        for issue in baseline:
            print(f"  {issue}")
        return 1
    failures = engine_selftest()
    spec = parse_spec(texts[SPEC])
    first_case = spec["cases"][0]
    first_scenario = spec["scenarios"][0]
    first_term = spec["terms"][0]
    tampers = []

    def replace(name: str, old: str, new: str, label: str, count: int = 1):
        tampers.append((label, name, old, new, count))

    replace(SPEC, f'expected: "{first_case["expected"]}"', f'expected: "{first_case["expected"]}0"', "spec case expected changed")
    replace(DOC, f'`{first_case["expected"]}`', f'`{first_case["expected"]}0`', "doc case expected changed")
    replace(SPEC, 'key: "dynamicType.accessibility3", value: 2350', 'key: "dynamicType.accessibility3", value: 2340', "scale moved")
    replace(SPEC, 'key: "dynamicType.small", value: 880', 'key: "dynamicType.small", value: 1880', "scales not increasing")
    replace(SPEC, 'key: "dynamicType.accessibility5", value: 3100', 'key: "dynamicType.accessibility5", value: 3120', "fixed AX5 moved")
    replace(SPEC, 'key: "width.latinUpper", value: 680', 'key: "width.latinUpper", value: 690', "glyph width moved")
    replace(SPEC, 'key: "width.latinLower", value: 560, provenance: .gameDefault', 'key: "width.latinLower", value: 560, provenance: .exactMath', "provenance changed")
    replace(SPEC, "public static let matrixDigest: UInt64 = 0x", "public static let matrixDigest: UInt64 = 0x1", "spec digest changed")
    replace(DOC, f"`0x{spec['digest']:016X}`", "`0x0000000000000000`", "doc digest changed")
    replace(SPEC, f'en: "{first_term["en"]}"', f'en: "{first_term["en"]}s"', "term text changed")
    replace(SPEC, f'expectedZhHant: .{first_scenario["expected"]["zhHant"]}', "expectedZhHant: .overflowTruncationViolation", "scenario expectation changed")
    replace(SPEC, 'itemsPerRow: 4, itemGapPt: 8', 'itemsPerRow: 5, itemGapPt: 8', "component geometry changed")
    replace(SPEC, 'public static let noBreakBeforeScalars = "、', 'public static let noBreakBeforeScalars = "', "kinsoku list changed")
    replace(SPEC, "0x4E00...0x9FFF", "0x4E00...0x9000", "CJK range narrowed")
    replace(SPEC, 'key: "container.acquisitionCard.maxLines", value: 3', 'key: "container.acquisitionCard.maxLines", value: 0', "line budget zero")
    replace(DOC, HEADING, HEADING.replace("1561", "1562", 1), "heading changed")
    pending = pending_keys(spec)
    replace(DOC, f"- `{pending[-1]}`：", f"- `{pending[-1]}x`：", "pending note renamed")
    for name in FILES:
        anchor = texts[name].splitlines()[0]
        for word in (FORBIDDEN[0], FORBIDDEN[1], FORBIDDEN[5]):
            replace(name, anchor, anchor + " " + word, f"forbidden word in {name}")
    for name in SWIFT_FILES:
        anchor = texts[name].splitlines()[0]
        replace(name, anchor, anchor + '\nlet price = "' + DOLLAR + '12"', f"currency sign in {name}")
        replace(name, anchor, anchor + "\nlet ratio: Double = 0", f"floating point in {name}")
    replace(ENGINE, "import Foundation", "import Foundation\nimport SwiftUI", "UI import")

    caught = 0
    for label, name, old, new, count in tampers:
        if old not in texts[name]:
            failures.append(f"selftest: cannot apply tamper '{label}' (anchor missing)")
            continue
        tampered = dict(texts)
        tampered[name] = texts[name].replace(old, new, count)
        if check(tampered):
            caught += 1
        else:
            failures.append(f"selftest: tamper '{label}' was not caught")
    for failure in failures:
        print(failure)
    print(f"selftest: {caught}/{len(tampers)} tampers caught, {len(engine_selftest()) == 0 and 'line breaker boundaries hold' or 'line breaker boundaries FAIL'}")
    return 1 if failures else 0


# ---------------------------------------------------------------- main

def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--emit", action="store_true")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args(argv)
    texts = load(args.root)
    status = 0
    if args.emit:
        spec = parse_spec(texts[SPEC])
        engine = Engine(spec)
        for scenario in spec["scenarios"]:
            print(f"{scenario['id']}\t{engine.scenario_dispositions(scenario)}")
        for case in spec["cases"]:
            print(f"{case['id']}\t{engine.evaluate_case(case)}")
        for row in engine.expansion_rows():
            print(f"expansion\t{row}")
        for line in engine.trilingual_violations():
            print(f"violation\t{line}")
        lines = engine.matrix_lines()
        print(f"rows\t{len(lines)}")
        print(f"digest\t0x{engine.digest(lines):016X}")
    if args.check:
        issues = check(texts)
        if issues:
            for issue in issues:
                print(issue)
            status = 1
        else:
            spec = parse_spec(texts[SPEC])
            print(f"check: OK, {len(spec['terms'])} terms x 4 windows x 12 sizes x 3 languages, "
                  f"{len(spec['scenarios'])} scenarios and {len(spec['cases'])} cases match the spec and the decision")
    if args.selftest:
        status = max(status, selftest(texts))
    if args.pending:
        spec = parse_spec(texts[SPEC])
        section = doc_section(texts[DOC], "## 9. 待定")
        notes = {m.group(1): m.group(2) for m in re.finditer(r"^- `([^`]+)`：(.*)", section, re.M)}
        keys = pending_keys(spec)
        print(f"pending: {len(keys)} gameDefault numbers to measure on devices")
        for key in keys:
            print(f"  {key}: {notes.get(key, '(no note in the decision)')}")
    if not (args.check or args.selftest or args.pending or args.emit):
        parser.print_help()
        return 2
    return status


if __name__ == "__main__":
    sys.exit(main())
