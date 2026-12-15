#!/usr/bin/env python3
"""Decision 1513: App Store 1.0 Dynamic Type, tap target and trilingual
layout audit.

Reads `Sources/GamePresentation/AppStoreA11yTrilingualLayoutSpec.swift`,
`Sources/GamePresentation/AppStoreA11yTrilingualLayoutEngine.swift` and
`docs/decisions/1513.md`, recomputes every standard case and the whole
matrix with the same whole-number formulas, and compares the strings
character for character.

  --check     check the contract (exit 1 on any issue)
  --selftest  tamper with in-memory copies and prove each tamper is caught
  --pending   list every gameDefault number still to be measured on devices
  --emit      print the computed case strings and digest (for authors)

Python standard library only.
"""

from __future__ import annotations

import argparse
import re
import sys
from decimal import ROUND_HALF_UP, Decimal, getcontext
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/AppStoreA11yTrilingualLayoutSpec.swift"
ENGINE = "Sources/GamePresentation/AppStoreA11yTrilingualLayoutEngine.swift"
TEST = "Tests/GamePresentationTests/AppStoreA11yTrilingualLayoutTests.swift"
DOC = "docs/decisions/1513.md"
TOOL = "tools/ui-checks/a11y_trilingual_layout_audit.py"

HEADING = (
    "### 1513. App Store 1.0 無障礙動態字體（Dynamic Type）、觸控目標最小尺寸與"
    "繁中／日／英三語版面防截斷契約（APPSTORE-1-0-A11Y-TRILINGUAL-LAYOUT-SPEC）"
)

# Written backwards so that this file does not itself contain them.
FORBIDDEN_REVERSED = [
    "edualc@", "/sresU/", "hehnileihc", "etavirp-stessa-yawliar",
    "etavirp-ecnerefer-yawliar", "artlu-teud", "caMliaRtfiwS", "/etadpu",
    "tohspans_ecnerefer", "ecnerefer-liar", "naelc_evihcra_etis",
]

# Published values: a change here is not a game decision.
PUBLIC_VALUES = {
    "touch.minTouchTargetCPT": 4_400,
    "contrast.normalTextMinContrastX100": 450,
    "contrast.largeTextMinContrastX100": 300,
    "contrast.luminanceRedPermyriad": 2_126,
    "contrast.luminanceGreenPermyriad": 7_152,
    "contrast.luminanceBluePermyriad": 722,
    "contrast.flareOffsetScaled": 5_000_000,
    "dynamicType.defaultLarge": 1_000,
    "viewport.iphoneCompact": 37_500,
    "viewport.iphoneStandard": 39_300,
    "viewport.iphoneLarge": 43_000,
    "viewport.ipadSplitCompact": 32_000,
}
APPLE_TEXT_STYLE_SIZES = [1_100, 1_200, 1_300, 1_500, 1_600, 1_700, 2_000, 2_200, 2_800, 3_400]


def expected_tag(key: str) -> str:
    if key.startswith("math."):
        return "exactMath"
    if key.startswith(("viewport.", "contrast.")) or key in ("touch.minTouchTargetCPT", "dynamicType.defaultLarge"):
        return "publicStandard"
    return "gameDefault"


# Lines of the engine that state its formulas; the Python below does the same.
FORMULA_PINS = [
    "(a + b - 1) / b",
    "ceilDiv(base * level.scalePermille, 1_000)",
    "let row = viewport.widthCPT * slot.widthPermille / 1_000 - slot.horizontalInsetCPT",
    "let item = (row - (items - 1) * slot.itemGapCPT) / items",
    "horizontalLabelWidthCPT: item - 2 * slot.itemPaddingCPT",
    "stackedLabelWidthCPT: row - 2 * slot.itemPaddingCPT",
    "let stackForced = slot.stackable && level.scalePermille >= Registry.stackThresholdPermille",
    "let width = ceilDiv(measure.units * font, 1_000)",
    "let run = ceilDiv(measure.longestRunUnits * font, 1_000)",
    "let lines = max(1, ceilDiv(width, available))",
    "return Fit(fits: lines <= maxLines && run <= available, lines: lines, width: width)",
    "if scalar.value == 0x20 || isWide(scalar.value) {",
    "if widthCPT < Registry.minTouchTargetCPT || heightCPT < Registry.minTouchTargetCPT {",
    "if count > 1 && gapCPT < Registry.minTouchGapCPT {",
    "let stacked = slot.stackable",
    "&& layout(slot, language: language, viewport: viewport, level: level).disposition != .fitsSingleLine",
    "let ratio = (100 * (max(first, second) + flareOffsetScaled)) / (min(first, second) + flareOffsetScaled)",
    "if isLetter(next) || isDigit(next) || next == 0x40 || next == 0x24 { placeholder = true }",
    "if words.contains(where: { $0.count >= 2 && !Registry.latinAllowlist.contains(string($0)) }) {",
    "hash = hash &* digestPrime",
]


class ParseError(Exception):
    pass


# ---------------------------------------------------------------- Swift parsing


class SwiftValueParser:
    """Parses the literal subset the spec uses: integers, strings, booleans,
    enum cases, calls with labelled arguments and arrays."""

    ident = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
    number = re.compile(r"-?(?:0x[0-9A-Fa-f_]+|[0-9][0-9_]*)")

    def __init__(self, text: str, pos: int):
        self.s = text
        self.i = pos

    def ws(self):
        while self.i < len(self.s):
            if self.s[self.i].isspace():
                self.i += 1
            elif self.s.startswith("//", self.i):
                end = self.s.find("\n", self.i)
                self.i = len(self.s) if end < 0 else end
            else:
                break

    def peek(self) -> str:
        self.ws()
        return self.s[self.i] if self.i < len(self.s) else ""

    def expect(self, ch: str):
        if self.peek() != ch:
            raise ParseError(f"expected {ch!r} at {self.i}: {self.s[self.i:self.i + 40]!r}")
        self.i += 1

    def string(self) -> str:
        self.expect('"')
        out = []
        while True:
            if self.i >= len(self.s):
                raise ParseError("unterminated string")
            ch = self.s[self.i]
            if ch == "\\":
                out.append(self.s[self.i + 1])
                self.i += 2
                continue
            self.i += 1
            if ch == '"':
                return "".join(out)
            out.append(ch)

    def args(self) -> dict:
        self.expect("(")
        result: dict = {}
        index = 0
        while self.peek() != ")":
            m = self.ident.match(self.s, self.i)
            label = None
            if m:
                after = m.end()
                j = after
                while j < len(self.s) and self.s[j] == " ":
                    j += 1
                if j < len(self.s) and self.s[j] == ":":
                    label = m.group(0)
                    self.i = j + 1
            value = self.value()
            result[label if label else f"_{index}"] = value
            index += 1
            if self.peek() == ",":
                self.i += 1
        self.expect(")")
        return result

    def value(self):
        ch = self.peek()
        if ch == '"':
            return self.string()
        if ch == "[":
            self.i += 1
            items = []
            while self.peek() != "]":
                items.append(self.value())
                if self.peek() == ",":
                    self.i += 1
            self.i += 1
            return items
        if ch == ".":
            self.i += 1
            m = self.ident.match(self.s, self.i)
            if not m:
                raise ParseError(f"bad enum case at {self.i}")
            self.i = m.end()
            if self.i < len(self.s) and self.s[self.i] == "(":
                return ("case", m.group(0), self.args())
            return ("enum", m.group(0))
        m = self.number.match(self.s, self.i)
        if m:
            self.i = m.end()
            return int(m.group(0).replace("_", ""), 0)
        m = self.ident.match(self.s, self.i)
        if m:
            self.i = m.end()
            name = m.group(0)
            if name in ("true", "false"):
                return name == "true"
            if self.i < len(self.s) and self.s[self.i] == "(":
                return ("call", name, self.args())
            return ("ident", name)
        raise ParseError(f"unexpected {self.s[self.i:self.i + 30]!r}")


def static_value(text: str, name: str):
    m = re.search(r"public static let " + re.escape(name) + r"(?:: [^=]+)? = ", text)
    if not m:
        raise ParseError(f"missing static {name}")
    return SwiftValueParser(text, m.end()).value()


def enum_block(text: str, name: str) -> str:
    start = text.find(f"public enum {name}:")
    if start < 0:
        raise ParseError(f"missing enum {name}")
    end = text.find("\n}\n", start)
    return text[start:end]


def enum_cases(block: str) -> list:
    return [m.group(1) for m in re.finditer(r"^    case (\w+)(?: = \"[^\"]*\")?$", block, re.M)]


def switch_values(block: str, prop: str) -> dict:
    start = block.find(f"public var {prop}: Int {{")
    if start < 0:
        raise ParseError(f"missing property {prop}")
    end = block.find("\n    }\n", start)
    return {m.group(1): int(m.group(2).replace("_", "")) for m in re.finditer(r"case \.(\w+): ([\d_]+)", block[start:end])}


def parse_spec(text: str) -> dict:
    vp_block = enum_block(text, "AppStoreViewportTier")
    dt_block = enum_block(text, "AppStoreDynamicTypeLevel")
    lang_block = enum_block(text, "AppStoreLayoutLanguage")
    viewports = enum_cases(vp_block)
    widths = switch_values(vp_block, "widthCPT")
    levels = enum_cases(dt_block)
    scales = switch_values(dt_block, "scalePermille")
    if list(widths) != viewports or list(scales) != levels:
        raise ParseError("enum declaration order differs from its switch")
    languages = []
    for m in re.finditer(r"^    case (\w+)(?: = \"([^\"]*)\")?$", lang_block, re.M):
        languages.append((m.group(1), m.group(2) or m.group(1)))
    statics = {}
    for name in ["minTouchTargetCPT", "minTouchGapCPT", "cjkCharWidthPermille", "latinCharWidthPermille",
                 "spaceWidthPermille", "stackThresholdPermille", "normalTextMinContrastX100",
                 "largeTextMinContrastX100", "matrixDigest", "appleTextStyleSizesCPT", "latinAllowlist",
                 "placeholderMarkers", "sRGBLinearPermyriad"]:
        statics[name] = static_value(text, name)
    constants = []
    for item in static_value(text, "constants"):
        args = item[2]
        constants.append({"key": args["key"], "value": args["value"], "provenance": args["provenance"][1]})
    slots = []
    for item in static_value(text, "slots"):
        a = dict(item[2])
        for key in ("light", "dark", "zhHant", "ja", "en"):
            a[key] = a[key][2]
        a["contrastClass"] = a["contrastClass"][1]
        slots.append(a)
    cases = []
    for item in static_value(text, "standardCases"):
        args = item[2]
        kind, name, inputs = args["input"]
        if kind != "case":
            raise ParseError("case input is not an enum case")
        flat = {k: (v[1] if isinstance(v, tuple) and v[0] == "enum" else v) for k, v in inputs.items()}
        cases.append({"id": args["id"], "kind": name, "input": flat, "expected": args["expected"]})
    return {"viewports": [(v, widths[v]) for v in viewports], "levels": [(l, scales[l]) for l in levels],
            "languages": languages, "statics": statics, "constants": constants, "slots": slots, "cases": cases}


def parse_engine(text: str) -> dict:
    values = {}
    for name in ["luminanceRedPermyriad", "luminanceGreenPermyriad", "luminanceBluePermyriad", "flareOffsetScaled",
                 "digestOffsetBasis", "digestPrime"]:
        values[name] = static_value(text, name)
    return values


# ---------------------------------------------------------------- the engine, again


def ceil_div(a: int, b: int) -> int:
    return tdiv(a + b - 1, b)


def tdiv(a: int, b: int) -> int:
    """Swift's integer division, which truncates toward zero."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


def is_wide(o: int) -> bool:
    return (0x2E80 <= o <= 0x9FFF or 0xAC00 <= o <= 0xD7AF or 0xF900 <= o <= 0xFAFF
            or 0xFE30 <= o <= 0xFE4F or 0xFF00 <= o <= 0xFF60 or 0xFFE0 <= o <= 0xFFE6)


def is_narrow(o: int) -> bool:
    return 0x20 <= o <= 0x2F or 0x3A <= o <= 0x40 or 0x5B <= o <= 0x60 or 0x7B <= o <= 0x7E


class Engine:
    def __init__(self, spec: dict, engine: dict):
        self.spec = spec
        st = spec["statics"]
        self.cjk = st["cjkCharWidthPermille"]
        self.latin = st["latinCharWidthPermille"]
        self.space = st["spaceWidthPermille"]
        self.stack = st["stackThresholdPermille"]
        self.min_touch = st["minTouchTargetCPT"]
        self.min_gap = st["minTouchGapCPT"]
        self.normal = st["normalTextMinContrastX100"]
        self.large = st["largeTextMinContrastX100"]
        self.table = st["sRGBLinearPermyriad"]
        self.allow = st["latinAllowlist"]
        self.markers = st["placeholderMarkers"]
        self.eng = engine
        self.widths = dict(spec["viewports"])
        self.scales = dict(spec["levels"])
        self.lang_raw = dict(spec["languages"])
        self.slots = {s["id"]: s for s in spec["slots"]}

    def width_permille(self, o: int) -> int:
        if is_wide(o):
            return self.cjk
        if is_narrow(o):
            return self.space
        return self.latin

    def measure(self, text: str):
        units = run = longest = 0
        for ch in text:
            o = ord(ch)
            w = self.width_permille(o)
            units += w
            if o == 0x20 or is_wide(o):
                run = 0
            else:
                run += w
                longest = max(longest, run)
        return units, longest

    def geometry(self, slot: dict, viewport: str):
        row = tdiv(self.widths[viewport] * slot["widthPermille"], 1000) - slot["horizontalInsetCPT"]
        items = max(1, slot["itemsPerRow"])
        item = tdiv(row - (items - 1) * slot["itemGapCPT"], items)
        return row, item, item - 2 * slot["itemPaddingCPT"], row - 2 * slot["itemPaddingCPT"]

    def fit(self, text: str, font: int, available: int, max_lines: int):
        units, longest = self.measure(text)
        width = ceil_div(units * font, 1000)
        run = ceil_div(longest * font, 1000)
        if available <= 0:
            return False, 0, width
        lines = max(1, ceil_div(width, available))
        return lines <= max_lines and run <= available, lines, width

    def layout_raw(self, slot: dict, full: str, short: str, viewport: str, level: str):
        font = ceil_div(slot["baseFontSizeCPT"] * self.scales[level], 1000)
        _, _, horizontal, stacked_width = self.geometry(slot, viewport)
        forced = slot["stackable"] and self.scales[level] >= self.stack
        if not forced:
            ok, lines, width = self.fit(full, font, horizontal, 1)
            if ok:
                return "fitsSingleLine", lines, width, horizontal
            if not slot["stackable"]:
                ok, lines, width = self.fit(full, font, horizontal, slot["maxLines"])
                if ok:
                    return "wrapsWithinLineLimit", lines, width, horizontal
        available = horizontal
        if slot["stackable"]:
            available = stacked_width
            ok, lines, width = self.fit(full, font, available, slot["maxLines"])
            if ok:
                return "switchToVerticalStack", lines, width, available
        ok, lines, width = self.fit(short, font, available, slot["maxLines"])
        return ("useShortLabelFallback" if ok else "truncatedViolation"), lines, width, available

    def label(self, slot: dict, language: str):
        return slot[language]["full"], slot[language]["short"]

    def layout(self, slot, full, short, viewport, level) -> str:
        d, lines, width, avail = self.layout_raw(slot, full, short, viewport, level)
        return f"{d};lines={lines};text={width};avail={avail}"

    def touch_frame(self, width: int, height: int, count: int, gap: int) -> str:
        v = []
        if width < self.min_touch or height < self.min_touch:
            v.append("touchTargetTooSmall")
        if count > 1 and gap < self.min_gap:
            v.append("touchGapTooSmall")
        verdict = "+".join(v) if v else "touchPass"
        return f"{verdict};width={width};height={height};gap={gap if count > 1 else 0}"

    def touch_row(self, slot, viewport, level, language) -> str:
        row, item, _, _ = self.geometry(slot, viewport)
        full, short = self.label(slot, language)
        stacked = slot["stackable"] and self.layout_raw(slot, full, short, viewport, level)[0] != "fitsSingleLine"
        return self.touch_frame(row if stacked else item, slot["controlHeightCPT"], slot["itemsPerRow"], slot["itemGapCPT"])

    def luminance(self, rgb: int) -> int:
        t = self.table
        return (self.eng["luminanceRedPermyriad"] * t[(rgb >> 16) & 0xFF]
                + self.eng["luminanceGreenPermyriad"] * t[(rgb >> 8) & 0xFF]
                + self.eng["luminanceBluePermyriad"] * t[rgb & 0xFF])

    def contrast(self, fg: int, bg: int, text_class: str) -> str:
        a, b = self.luminance(fg), self.luminance(bg)
        flare = self.eng["flareOffsetScaled"]
        ratio = tdiv(100 * (max(a, b) + flare), min(a, b) + flare)
        minimum = self.normal if text_class == "normalText" else self.large
        return f"{'contrastPass' if ratio >= minimum else 'contrastViolation'};ratio={ratio};min={minimum}"

    def hygiene(self, language_raw: str, text: str) -> str:
        if text == "":
            return "missingTranslation"
        s = [ord(c) for c in text]
        letter = lambda o: 0x41 <= o <= 0x5A or 0x61 <= o <= 0x7A  # noqa: E731
        digit = lambda o: 0x30 <= o <= 0x39  # noqa: E731
        v = []
        placeholder = any(m in text for m in self.markers) or 0x7B in s or 0x7D in s
        for i, o in enumerate(s):
            if o == 0x25 and i + 1 < len(s):
                n = s[i + 1]
                if letter(n) or digit(n) or n in (0x40, 0x24):
                    placeholder = True
        if placeholder:
            v.append("placeholderLeak")
        tokens = re.findall(r"[A-Za-z0-9_.]+", text)
        internal = False
        for t in tokens:
            if t in self.allow:
                continue
            if "_" in t or re.search(r"[a-z][A-Z]", t) or re.search(r"[A-Za-z]\.[A-Za-z]", t):
                internal = True
        if internal:
            v.append("internalIdentifier")
        if language_raw != "en":
            if any(len(w) >= 2 and w not in self.allow for w in re.findall(r"[A-Za-z]+", text)):
                v.append("untranslatedLatin")
        return "+".join(v) if v else "hygienePass"

    def evaluate(self, case: dict) -> str:
        kind, a = case["kind"], case["input"]
        if kind in ("layout", "layoutOverride", "touchRow"):
            slot = self.slots.get(a["slot"])
            if slot is None:
                return f"unknownSlot;{a['slot']}"
            if kind == "layout":
                full, short = self.label(slot, a["language"])
                return self.layout(slot, full, short, a["viewport"], a["level"])
            if kind == "layoutOverride":
                return self.layout(slot, a["full"], a["short"], a["viewport"], a["level"])
            return self.touch_row(slot, a["viewport"], a["level"], a["language"])
        if kind == "touchFrame":
            return self.touch_frame(a["widthCPT"], a["heightCPT"], a["count"], a["gapCPT"])
        if kind == "contrast":
            return self.contrast(a["foregroundRGB"], a["backgroundRGB"], a["textClass"])
        if kind == "hygiene":
            return self.hygiene(self.lang_raw[a["language"]], a["text"])
        raise ParseError(f"unknown case kind {kind}")

    def matrix_lines(self) -> list:
        lines = []
        for slot in self.spec["slots"]:
            for viewport, _ in self.spec["viewports"]:
                for level, _ in self.spec["levels"]:
                    for lang, raw in self.spec["languages"]:
                        full, short = self.label(slot, lang)
                        placed = self.layout(slot, full, short, viewport, level)
                        tap = self.touch_row(slot, viewport, level, lang) if slot["tappable"] else "notTappable"
                        lines.append(f"{slot['id']};{viewport};{level};{raw};{placed};{tap}")
            for mode in ("light", "dark"):
                pair = slot[mode]
                lines.append(f"{slot['id']};{mode};"
                             + self.contrast(pair["foregroundRGB"], pair["backgroundRGB"], slot["contrastClass"]))
            for lang, raw in self.spec["languages"]:
                full, short = self.label(slot, lang)
                lines.append(f"{slot['id']};{raw};full;{self.hygiene(raw, full)}")
                lines.append(f"{slot['id']};{raw};short;{self.hygiene(raw, short)}")
        return lines

    def digest(self, lines: list) -> int:
        h = self.eng["digestOffsetBasis"]
        for byte in "\n".join(lines).encode("utf-8"):
            h ^= byte
            h = (h * self.eng["digestPrime"]) & 0xFFFFFFFFFFFFFFFF
        return h


def srgb_table() -> list:
    getcontext().prec = 50
    out = []
    for c in range(256):
        s = Decimal(c) / Decimal(255)
        if s <= Decimal("0.04045"):
            v = s / Decimal("12.92")
        else:
            v = ((s + Decimal("0.055")) / Decimal("1.055")) ** Decimal("2.4")
        out.append(int((v * 10000).quantize(Decimal(1), rounding=ROUND_HALF_UP)))
    return out


# ---------------------------------------------------------------- the decision


def doc_section(doc: str, marker: str) -> str:
    start = doc.find(marker)
    if start < 0:
        return ""
    end = doc.find("\n## ", start + len(marker))
    return doc[start:] if end < 0 else doc[start:end]


def pending_keys(spec: dict) -> list:
    keys = [c["key"] for c in spec["constants"] if c["provenance"] == "gameDefault"]
    for slot in spec["slots"]:
        keys += [f"slot.{slot['id']}.geometry", f"slot.{slot['id']}.maxLines"]
    return keys


KEY_PATTERN = re.compile(r"`((?:viewport|dynamicType|touch|width|layout|contrast|math|slot)\.[A-Za-z0-9_.]+)`")


# ---------------------------------------------------------------- the check


def check(texts: dict) -> list:
    issues: list = []
    try:
        spec = parse_spec(texts[SPEC])
        eng_values = parse_engine(texts[ENGINE])
    except (ParseError, KeyError, IndexError, TypeError, ValueError) as error:
        return [f"parse: {error}"]
    engine = Engine(spec, eng_values)
    st = spec["statics"]
    doc = texts[DOC]

    # Privacy and forbidden words in every file of the decision.
    for name, body in texts.items():
        for word in FORBIDDEN_REVERSED:
            if word[::-1] in body:
                issues.append(f"{name}: contains a forbidden word")

    # Engine formulas.
    for pin in FORMULA_PINS:
        if pin not in texts[ENGINE]:
            issues.append(f"engine: formula changed: {pin}")

    # Constants: keys, tags, values.
    consts = {c["key"]: c for c in spec["constants"]}
    if len(consts) != len(spec["constants"]):
        issues.append("constants: duplicate key")
    actual = {f"viewport.{k}": v for k, v in spec["viewports"]}
    actual.update({f"dynamicType.{k}": v for k, v in spec["levels"]})
    actual.update({
        "touch.minTouchTargetCPT": st["minTouchTargetCPT"], "touch.minTouchGapCPT": st["minTouchGapCPT"],
        "width.cjkCharWidthPermille": st["cjkCharWidthPermille"],
        "width.latinCharWidthPermille": st["latinCharWidthPermille"],
        "width.spaceWidthPermille": st["spaceWidthPermille"],
        "layout.stackThresholdPermille": st["stackThresholdPermille"],
        "contrast.normalTextMinContrastX100": st["normalTextMinContrastX100"],
        "contrast.largeTextMinContrastX100": st["largeTextMinContrastX100"],
        "contrast.luminanceRedPermyriad": eng_values["luminanceRedPermyriad"],
        "contrast.luminanceGreenPermyriad": eng_values["luminanceGreenPermyriad"],
        "contrast.luminanceBluePermyriad": eng_values["luminanceBluePermyriad"],
        "contrast.flareOffsetScaled": eng_values["flareOffsetScaled"],
        "math.sRGBLinearTableEntries": len(st["sRGBLinearPermyriad"]),
        "math.textWidthCeilingDivisor": 1000, "math.contrastFloorScale": 100,
        "math.matrixDigestBits": 64,
    })
    if set(actual) != set(consts):
        issues.append(f"constants: keys differ: {sorted(set(actual) ^ set(consts))}")
    for key, value in actual.items():
        c = consts.get(key)
        if c is None:
            continue
        if c["value"] != value:
            issues.append(f"constants: {key} is {c['value']} in the list but {value} in use")
        if c["provenance"] != expected_tag(key):
            issues.append(f"constants: {key} is {c['provenance']}, should be {expected_tag(key)}")
    for key, value in PUBLIC_VALUES.items():
        if actual.get(key) != value:
            issues.append(f"public standard: {key} is {actual.get(key)}, the standard says {value}")
    if eng_values["digestOffsetBasis"] != 0xCBF29CE484222325 or eng_values["digestPrime"] != 0x100000001B3:
        issues.append("engine: FNV-1a 64 constants changed")
    if st["appleTextStyleSizesCPT"] != APPLE_TEXT_STYLE_SIZES:
        issues.append("appleTextStyleSizesCPT: differs from Apple's Large sizes")

    # Viewports, Dynamic Type, table.
    if [k for k, _ in spec["viewports"]] != ["iphoneCompact", "iphoneStandard", "iphoneLarge", "ipadSplitCompact"]:
        issues.append("viewports: not the four tiers")
    scales = [v for _, v in spec["levels"]]
    if len(scales) != 7 or scales[0] != 1000 or any(a >= b for a, b in zip(scales, scales[1:])):
        issues.append("dynamicType: not seven strictly increasing sizes from 1000")
    if [raw for _, raw in spec["languages"]] != ["zh-Hant", "ja", "en"]:
        issues.append("languages: not zh-Hant, ja, en")
    if st["sRGBLinearPermyriad"] != srgb_table():
        issues.append("sRGB: table differs from IEC 61966-2-1 rounded half up")

    # Slots.
    ids = [s["id"] for s in spec["slots"]]
    if len(ids) != 12 or len(set(ids)) != 12:
        issues.append("slots: not 12 distinct controls")
    for slot in spec["slots"]:
        if slot["baseFontSizeCPT"] not in APPLE_TEXT_STYLE_SIZES:
            issues.append(f"{slot['id']}: font size is no Apple text style")
        if slot["maxLines"] < 1 or slot["itemsPerRow"] < 1 or not 1 <= slot["widthPermille"] <= 1000:
            issues.append(f"{slot['id']}: geometry out of range")
        for lang, raw in spec["languages"]:
            full, short = engine.label(slot, lang)
            if engine.measure(short)[0] > engine.measure(full)[0]:
                issues.append(f"{slot['id']} {raw}: short label is longer than the full one")

    # Matrix.
    lines = engine.matrix_lines()
    bad_words = ("truncatedViolation", "contrastViolation", "touchTargetTooSmall", "touchGapTooSmall",
                 "missingTranslation", "placeholderLeak", "internalIdentifier", "untranslatedLatin")
    for line in lines:
        if any(w in line for w in bad_words):
            issues.append(f"matrix: {line}")
    digest = engine.digest(lines)
    if digest != st["matrixDigest"]:
        issues.append(f"matrix: digest 0x{digest:016X} differs from the spec's 0x{st['matrixDigest']:016X}")
    if f"0x{st['matrixDigest']:016X}" not in doc:
        issues.append("doc: does not state the matrix digest")

    # Standard cases.
    case_ids = [c["id"] for c in spec["cases"]]
    if len(case_ids) != 16 or len(set(case_ids)) != 16:
        issues.append("cases: not 16 distinct cases")
    verdicts = set()
    for case in spec["cases"]:
        got = engine.evaluate(case)
        verdicts.update(got.split(";")[0].split("+"))
        if got != case["expected"]:
            issues.append(f"case {case['id']}: spec expects {case['expected']}, computed {got}")
    needed = {"fitsSingleLine", "wrapsWithinLineLimit", "switchToVerticalStack", "useShortLabelFallback",
              "truncatedViolation", "touchPass", "touchTargetTooSmall", "touchGapTooSmall", "contrastPass",
              "contrastViolation", "placeholderLeak"}
    if not needed <= verdicts:
        issues.append(f"cases: no case shows {sorted(needed - verdicts)}")

    # The decision.
    if doc.split("\n", 1)[0] != HEADING:
        issues.append("doc: first line is not the decision's heading")
    doc_cases = dict(re.findall(r"^\| `(C\d\d-[a-z0-9-]+)` \|.*\| `([^`]+)` \|$", doc, re.M))
    for case in spec["cases"]:
        if doc_cases.get(case["id"]) != case["expected"]:
            issues.append(f"doc: case {case['id']} reads {doc_cases.get(case['id'])}, spec {case['expected']}")
    if set(doc_cases) != set(case_ids):
        issues.append("doc: case table has other cases than the spec")
    doc_consts = {m.group(1): (int(m.group(2).replace("_", "").replace(",", "")), m.group(3)) for m in re.finditer(
        r"^\| `([A-Za-z]+\.[A-Za-z0-9]+)` \| ([\d_,]+) \| `(publicStandard|exactMath|gameDefault)` \|", doc, re.M)}
    for c in spec["constants"]:
        if doc_consts.get(c["key"]) != (c["value"], c["provenance"]):
            issues.append(f"doc: constant {c['key']} reads {doc_consts.get(c['key'])}")
    if set(doc_consts) != set(consts):
        issues.append("doc: constant table has other keys than the spec")
    pending_doc = set(KEY_PATTERN.findall(doc_section(doc, "## 7. 待定")))
    if pending_doc != set(pending_keys(spec)):
        issues.append(f"doc: pending list differs: {sorted(pending_doc ^ set(pending_keys(spec)))}")
    return issues


# ---------------------------------------------------------------- self-test


TAMPERS = [
    (SPEC, "public static let minTouchTargetCPT = 4_400", "public static let minTouchTargetCPT = 4_000"),
    (SPEC, "public static let minTouchGapCPT = 800", "public static let minTouchGapCPT = 400"),
    (SPEC, "public static let cjkCharWidthPermille = 1_000", "public static let cjkCharWidthPermille = 900"),
    (SPEC, "public static let latinCharWidthPermille = 580", "public static let latinCharWidthPermille = 500"),
    (SPEC, "public static let spaceWidthPermille = 320", "public static let spaceWidthPermille = 250"),
    (SPEC, "public static let stackThresholdPermille = 1_600", "public static let stackThresholdPermille = 1_900"),
    (SPEC, "public static let normalTextMinContrastX100 = 450", "public static let normalTextMinContrastX100 = 440"),
    (SPEC, "public static let largeTextMinContrastX100 = 300", "public static let largeTextMinContrastX100 = 290"),
    (SPEC, "case .iphoneCompact: 37_500", "case .iphoneCompact: 36_000"),
    (SPEC, "case .ipadSplitCompact: 32_000", "case .ipadSplitCompact: 33_000"),
    (SPEC, "case .xxLarge: 1_240", "case .xxLarge: 1_100"),
    (SPEC, "case .accessibility3: 2_250", "case .accessibility3: 2_000"),
    (SPEC, "        0, 3, 6, 9, 12,", "        0, 3, 7, 9, 12,"),
    (SPEC, 'key: "touch.minTouchTargetCPT", value: 4_400, provenance: .publicStandard',
     'key: "touch.minTouchTargetCPT", value: 4_400, provenance: .gameDefault'),
    (SPEC, 'key: "width.latinCharWidthPermille", value: 580, provenance: .gameDefault',
     'key: "width.latinCharWidthPermille", value: 580, provenance: .publicStandard'),
    (SPEC, 'key: "touch.minTouchGapCPT", value: 800,', 'key: "touch.minTouchGapCPT", value: 900,'),
    (SPEC, "baseFontSizeCPT: 1_100, maxLines: 1", "baseFontSizeCPT: 1_400, maxLines: 1"),
    (SPEC, 'short: "延誤"', 'short: "TODO"'),
    (SPEC, 'full: "Operating profit"', 'full: "operating_profit"'),
    (SPEC, 'full: "財務報表"', 'full: "Finance報表"'),
    (SPEC, "widthPermille: 600,", "widthPermille: 400,"),
    (SPEC, "foregroundRGB: 0x6C6C70", "foregroundRGB: 0xC7C7CC"),
    (SPEC, 'expected: "fitsSingleLine;lines=1;text=5742;avail=5820"',
     'expected: "fitsSingleLine;lines=1;text=5742;avail=5821"'),
    (SPEC, 'input: .layout(slot: "lineNameNarrowCard", language: .ja, viewport: .iphoneCompact, level: .xxxLarge)',
     'input: .layout(slot: "lineNameNarrowCard", language: .ja, viewport: .iphoneCompact, level: .xLarge)'),
    (SPEC, 'id: "C16-ja-placeholder-leak"', 'id: "C15-gray-767676-threshold"'),
    (SPEC, "public static let matrixDigest: UInt64 = 0x", "public static let matrixDigest: UInt64 = 0x1"),
    (SPEC, 'zhHant: AppStoreTrilingualLabel(full: "運轉延誤", short: "延誤")',
     'zhHant: AppStoreTrilingualLabel(full: "運轉延誤", short: "運轉延誤嚴重")'),
    (SPEC, 'id: "toolbarDock", nameZhHant:', 'id: "segmentedTabCapsule", nameZhHant:'),
    (SPEC, 'case zhHant = "zh-Hant"', 'case zhHant = "zh-TW"'),
    (ENGINE, "public static let luminanceRedPermyriad = 2_126", "public static let luminanceRedPermyriad = 2_000"),
    (ENGINE, "public static let flareOffsetScaled = 5_000_000", "public static let flareOffsetScaled = 4_000_000"),
    (ENGINE, "level.scalePermille >= Registry.stackThresholdPermille",
     "level.scalePermille > Registry.stackThresholdPermille"),
    (ENGINE, "(a + b - 1) / b", "a / b"),
    (ENGINE, "public static let digestPrime: UInt64 = 0x0000_0100_0000_01B3",
     "public static let digestPrime: UInt64 = 0x0000_0100_0000_01B5"),
    (ENGINE, "if count > 1 && gapCPT < Registry.minTouchGapCPT {", "if count > 2 && gapCPT < Registry.minTouchGapCPT {"),
    (DOC, "### 1513. App Store 1.0", "### 1514. App Store 1.0"),
    (DOC, "`touchGapTooSmall;width=4400;height=4400;gap=400`", "`touchGapTooSmall;width=4400;height=4400;gap=500`"),
    (DOC, "- `slot.toolbarDock.maxLines`", "- toolbarDock maxLines"),
    (DOC, "| `touch.minTouchTargetCPT` | 4400 | `publicStandard` |", "| `touch.minTouchTargetCPT` | 4400 | `gameDefault` |"),
    (DOC, "矩陣摘要", "矩陣摘要 " + "/sresU/"[::-1]),
]


def selftest(texts: dict) -> int:
    baseline = check(texts)
    if baseline:
        print("selftest: the untouched files do not pass --check:")
        for issue in baseline:
            print("  " + issue)
        return 1
    digest_line = re.search(r"0x[0-9A-F]{16}", texts[DOC])
    tampers = list(TAMPERS)
    if digest_line:
        flipped = digest_line.group(0)[:-1] + ("0" if digest_line.group(0)[-1] != "0" else "1")
        tampers.append((DOC, digest_line.group(0), flipped))
    caught = 0
    for number, (name, old, new) in enumerate(tampers, 1):
        if old not in texts[name]:
            print(f"selftest #{number}: the text to tamper with is gone from {name}: {old!r}")
            return 1
        changed = dict(texts)
        changed[name] = texts[name].replace(old, new, 1)
        issues = check(changed)
        if not issues:
            print(f"selftest #{number}: NOT caught: {name}: {old!r} -> {new!r}")
            return 1
        caught += 1
    if caught < 32:
        print(f"selftest: only {caught} tampers")
        return 1
    print(f"selftest: OK, {caught} tampers, every one caught")
    return 0


# ---------------------------------------------------------------- main


def load(root: Path) -> dict:
    return {name: (root / name).read_text(encoding="utf-8") for name in (SPEC, ENGINE, TEST, DOC, TOOL)}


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
        engine = Engine(spec, parse_engine(texts[ENGINE]))
        for case in spec["cases"]:
            print(f"{case['id']}\t{engine.evaluate(case)}")
        print(f"digest\t0x{engine.digest(engine.matrix_lines()):016X}")
    if args.check:
        issues = check(texts)
        if issues:
            for issue in issues:
                print(issue)
            status = 1
        else:
            spec = parse_spec(texts[SPEC])
            print(f"check: OK, {len(spec['slots'])} controls × 4 windows × 7 sizes × 3 languages, "
                  f"{len(spec['cases'])} cases match the spec and the decision")
    if args.selftest:
        status = max(status, selftest(texts))
    if args.pending:
        spec = parse_spec(texts[SPEC])
        section = doc_section(texts[DOC], "## 7. 待定")
        notes = {m.group(1): m.group(2) for m in re.finditer(r"^- `([^`]+)`：(.*)$", section, re.M)}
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
