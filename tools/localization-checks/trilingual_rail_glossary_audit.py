#!/usr/bin/env python3
"""Decision 1524 (TRILINGUAL-RAIL-GLOSSARY-HYGIENE-CONTRACT): audit of the
trilingual railway glossary and the static UI language hygiene rules.

    python3 -I tools/localization-checks/trilingual_rail_glossary_audit.py --check
    python3 -I tools/localization-checks/trilingual_rail_glossary_audit.py --selftest

--check reads the tables of Sources/GamePresentation/TrilingualRailGlossarySpec.swift
(the glossary, the Simplified and non-local word lists, the developer words,
the width ranges, the slot budgets, the rule list and the reference cases),
compares the tables this script keeps of its own with them, checks the
glossary with the same rules as TrilingualRailGlossaryValidator.swift,
computes every reference case in Python and compares it with the findings
written beside it, and checks that the validator, its tests and
docs/decisions/1524.md still name every rule and function of the contract
and carry no private words or leftovers.

--selftest checks the Python copy of the rules (width, placeholders,
Simplified and non-local words, aliases, brackets, spacing, the catalog
checker, the batch report and its release gate) on strings of its own.

Standard library only.
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/TrilingualRailGlossarySpec.swift"
VALIDATOR = "Sources/GamePresentation/TrilingualRailGlossaryValidator.swift"
TESTS = "Tests/GamePresentationTests/TrilingualRailGlossaryTests.swift"
DECISION = "docs/decisions/1524.md"
TOOL = "tools/localization-checks/trilingual_rail_glossary_audit.py"
CONTRACT = "TRILINGUAL-RAIL-GLOSSARY-HYGIENE-CONTRACT"
MINIMUM_TESTS = 22

# The script's own copies of the tables; --check holds the Swift file to them.
LANGUAGES = ["zhHant", "ja", "en"]
REGIONS = ["taiwan", "japan", "hongKong", "finland", "universal"]
CATEGORIES = ["trainService", "infrastructure", "operations", "ticketing", "stationFacility"]
ID_PREFIX = {"taiwan": "tw_", "japan": "jp_", "hongKong": "hk_", "finland": "fi_", "universal": ""}
SLOT_BUDGET = {"compactBadge": 10, "tabLabel": 16, "hudPill": 24, "sheetTitle": 36, "alertBody": 240}
CATALOG_RULES = ["malformedEntryId", "duplicateEntryId", "emptyCanonicalTerm", "aliasConflict",
                 "canonicalHygiene", "entryWidthOverflow", "coverageGap"]
BATCH_RULES = ["duplicateCopyKey"]
COPY_RULES = ["emptyText", "controlCharacter", "debugToken", "simplifiedChinese", "nonLocalTerm",
              "prohibitedAlias", "untranslatedScript", "untranslatedKana", "unbalancedBracket",
              "edgeWhitespace", "doubleSpace", "halfWidthPunctuation", "fullWidthAlphanumeric",
              "numberUnitSpacing", "displayWidthOverflow", "nearWidthBudget", "placeholderMismatch"]
RULES = CATALOG_RULES + BATCH_RULES + COPY_RULES
WARNING_RULES = {"untranslatedKana", "edgeWhitespace", "doubleSpace", "halfWidthPunctuation",
                 "fullWidthAlphanumeric", "numberUnitSpacing", "nearWidthBudget"}
WIDE_RANGES = [(0x1100, 0x115F), (0x2E80, 0x303E), (0x3041, 0x33FF), (0x3400, 0x4DBF),
               (0x4E00, 0x9FFF), (0xA000, 0xA4CF), (0xAC00, 0xD7A3), (0xF900, 0xFAFF),
               (0xFE30, 0xFE4F), (0xFF00, 0xFF60), (0xFFE0, 0xFFE6), (0x1F300, 0x1F64F),
               (0x1F900, 0x1F9FF), (0x20000, 0x2FFFD), (0x30000, 0x3FFFD)]
ZERO_RANGES = [(0x0300, 0x036F), (0x1AB0, 0x1AFF), (0x1DC0, 0x1DFF), (0x200B, 0x200F),
               (0x20D0, 0x20FF), (0x2060, 0x2064), (0x3099, 0x309A), (0xFE00, 0xFE0F),
               (0xFE20, 0xFE2F), (0xFEFF, 0xFEFF)]
KANA_RANGES = [(0x3041, 0x309F), (0x30A0, 0x30FF), (0x31F0, 0x31FF), (0xFF66, 0xFF9F)]
WHITESPACE = [0x20, 0x09, 0x0A, 0x0D, 0xA0, 0x3000]
BRACKET_PAIRS = "()（）[]［］{}「」『』【】《》〈〉"
ZH_PUNCTUATION = ",，;；:：!！?？.。"
JA_PUNCTUATION = ",、;；:：!！?？.。"
CONVERSIONS = set("@dDiuUxXoOfFeEgGaAcCsSp")
NUMERIC_CONVERSIONS = set("dDiuUxXoOfFeEgGaA")
MASK = "□"
VALIDATOR_FUNCTIONS = ["validateGlossaryCatalog(", "validateCopyBundle(", "validateBatch(",
                       "lookupCanonicalTerm(", "suggestReplacement(", "displayWidthUnits(of"]
VALIDATOR_TYPES = ["struct TrilingualCopyBundle", "struct HygieneFinding", "struct HygieneAuditReport"]

# Words that must not appear in any file of the contract, assembled so that
# this file does not hold them either.
PRIVATE_WORDS = ["@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets-" + "private",
                 "railway-reference-" + "private", "duet" + "-ultra", "Swift" + "RailMac", "update" + "/",
                 "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean"]
LEFTOVER_MARKERS = ["TO" + "DO", "FIX" + "ME", "X" + "XX"]


# MARK: Reading the Swift file

def unescape(literal):
    """The value of a Swift string literal's body."""
    out = []
    i = 0
    while i < len(literal):
        c = literal[i]
        if c != "\\":
            out.append(c)
            i += 1
            continue
        nxt = literal[i + 1]
        if nxt == "u":
            end = literal.index("}", i)
            out.append(chr(int(literal[i + 3:end], 16)))
            i = end + 1
            continue
        out.append({"n": "\n", "t": "\t", "r": "\r", "0": "\0", "\\": "\\", '"': '"'}[nxt])
        i += 2
    return "".join(out)


STRING = r'"((?:[^"\\]|\\.)*)"'


def strings(text):
    return [unescape(s) for s in re.findall(STRING, text)]


def block(source, start_marker):
    start = source.index(start_marker)
    end = source.index("\n}\n", start)
    return source[start:end]


def enum_cases(source, name):
    body = block(source, f"public enum {name}:")
    return re.findall(r"^\s*case (\w+)\s*$", body, re.M)


def parse_spec(source):
    spec = {}
    for name in ("AppLanguage", "RailRegion", "GlossaryCategory", "SlotBudget"):
        spec[name] = enum_cases(source, name)
    rules_body = source[source.index("public enum LanguageHygieneRule:"):source.index("public enum Scope")]
    spec["rules"] = re.findall(r"^\s*case (\w+)\s*$", rules_body, re.M)
    warnings = re.search(r"warningRules: Set<LanguageHygieneRule> = \[(.*?)\]", source, re.S).group(1)
    spec["warningRules"] = set(re.findall(r"\.(\w+)", warnings))
    spec["idPrefix"] = dict(re.findall(r'case \.(\w+): "(\w*)"', block(source, "public enum RailRegion:")))
    spec["budgets"] = {k: int(v) for k, v in re.findall(r"case \.(\w+): (\d+)", block(source, "public enum SlotBudget:"))}

    def ranges(name):
        body = re.search(name + r": \[ClosedRange<UInt32>\] = \[(.*?)\]", source, re.S).group(1)
        return [(int(a, 16), int(b, 16)) for a, b in re.findall(r"0x([0-9A-F]+)\.\.\.0x([0-9A-F]+)", body)]

    spec["wide"] = ranges("wideRanges")
    spec["zero"] = ranges("zeroWidthRanges")
    spec["kana"] = ranges("kanaRanges")
    body = re.search(r"whitespaceScalars: \[UInt32\] = \[(.*?)\]", source).group(1)
    spec["whitespace"] = [int(v, 16) for v in re.findall(r"0x([0-9A-F]+)", body)]
    for key, name in (("brackets", "bracketPairs"), ("zhPunctuation", "zhHantPunctuationPairs"),
                      ("jaPunctuation", "jaPunctuationPairs")):
        spec[key] = unescape(re.search(r"static let " + name + r" = " + STRING, source).group(1))
    pairs = re.search(r"simplifiedCharacterPairs =\s*((?:" + STRING + r"\s*\+?\s*)+)", source).group(1)
    spec["simplifiedPairs"] = "".join(strings(pairs))
    spec["simplifiedTerms"] = [(a, b) for a, b in re.findall(r'SimplifiedTerm\("([^"]+)", "([^"]+)"\)', source)]
    spec["nonLocal"] = []
    for language, token, suggestion, regions in re.findall(
            r'NonLocalTerm\(\.(\w+), "([^"]+)", "([^"]+)", (RailRegion\.allCases|\[[^\]]*\])\)', source):
        flagged = list(REGIONS) if regions == "RailRegion.allCases" else re.findall(r"\.(\w+)", regions)
        spec["nonLocal"].append((language, token, suggestion, flagged))
    spec["debugTokens"] = [(unescape(t), c == "false") for t, c in
                           re.findall(r"DebugToken\(" + STRING + r", caseSensitive: (true|false)\)", source)]
    spec["minimumEntryCount"] = int(re.search(r"minimumEntryCount = (\d+)", source).group(1))
    spec["entries"] = []
    entry_pattern = (r"GlossaryEntry\(\s*id: " + STRING + r",\s*region: \.(\w+),\s*category: \.(\w+),\s*"
                     r"zhHant: " + STRING + r",\s*ja: " + STRING + r",\s*en: " + STRING + r",\s*"
                     r"prohibitedAliases: TrilingualAliases\(zhHant: \[(.*?)\], ja: \[(.*?)\], en: \[(.*?)\]\),\s*"
                     r"maxDisplayWidthUnits: (\d+),\s*notes: " + STRING + r"\)")
    for m in re.finditer(entry_pattern, source, re.S):
        spec["entries"].append({
            "id": unescape(m.group(1)), "region": m.group(2), "category": m.group(3),
            "zhHant": unescape(m.group(4)), "ja": unescape(m.group(5)), "en": unescape(m.group(6)),
            "aliases": {"zhHant": strings(m.group(7)), "ja": strings(m.group(8)), "en": strings(m.group(9))},
            "max": int(m.group(10)), "notes": unescape(m.group(11)),
        })
    spec["entryCalls"] = len(re.findall(r"^\s*GlossaryEntry\($", source, re.M))
    spec["cases"] = []
    case_pattern = (r"ReferenceCase\(\s*bundle: TrilingualCopyBundle\(\s*key: " + STRING + r", region: \.(\w+), "
                    r"slot: \.(\w+),\s*zhHant: " + STRING + r", ja: " + STRING + r", en: " + STRING + r"\),\s*"
                    r"expected: \[(.*?)\]\)")
    for m in re.finditer(case_pattern, source, re.S):
        spec["cases"].append({
            "bundle": {"key": unescape(m.group(1)), "region": m.group(2), "slot": m.group(3),
                       "zhHant": unescape(m.group(4)), "ja": unescape(m.group(5)), "en": unescape(m.group(6))},
            "expected": strings(m.group(7)),
        })
    spec["caseCalls"] = len(re.findall(r"^\s*ReferenceCase\($", source, re.M))
    return spec


def own_tables():
    """The tables this script keeps, in the form parse_spec gives."""
    return {
        "AppLanguage": LANGUAGES, "RailRegion": REGIONS, "GlossaryCategory": CATEGORIES,
        "SlotBudget": list(SLOT_BUDGET), "rules": RULES, "warningRules": WARNING_RULES,
        "idPrefix": ID_PREFIX, "budgets": SLOT_BUDGET, "wide": WIDE_RANGES, "zero": ZERO_RANGES,
        "kana": KANA_RANGES, "whitespace": WHITESPACE, "brackets": BRACKET_PAIRS,
        "zhPunctuation": ZH_PUNCTUATION, "jaPunctuation": JA_PUNCTUATION,
    }


# MARK: The rules, as TrilingualRailGlossaryValidator.swift has them

class Rules:
    def __init__(self, spec):
        self.spec = spec
        pairs = spec["simplifiedPairs"]
        self.simplified = {pairs[i]: pairs[i + 1] for i in range(0, len(pairs) - 1, 2)}
        self.closing = {BRACKET_PAIRS[i]: BRACKET_PAIRS[i + 1] for i in range(0, len(BRACKET_PAIRS), 2)}
        self.punctuation = {
            "zhHant": {ZH_PUNCTUATION[i]: ZH_PUNCTUATION[i + 1] for i in range(0, len(ZH_PUNCTUATION), 2)},
            "ja": {JA_PUNCTUATION[i]: JA_PUNCTUATION[i + 1] for i in range(0, len(JA_PUNCTUATION), 2)},
        }


def is_control(cp):
    return cp < 0x20 or 0x7F <= cp <= 0x9F


def in_ranges(cp, ranges):
    return any(a <= cp <= b for a, b in ranges)


def char_width(ch):
    cp = ord(ch)
    if is_control(cp) or in_ranges(cp, ZERO_RANGES):
        return 0
    return 2 if in_ranges(cp, WIDE_RANGES) else 1


def display_width(text):
    return sum(char_width(ch) for ch in text)


def is_digit(ch):
    return "0" <= ch <= "9"


def is_alnum(ch):
    return is_digit(ch) or "a" <= ch <= "z" or "A" <= ch <= "Z"


def fold(text):
    return "".join(chr(ord(c) + 0x20) if "A" <= c <= "Z" else c for c in text)


def occurrences(token, text, case_sensitive):
    if not token or len(token) > len(text):
        return []
    needle = token if case_sensitive else fold(token)
    hay = text if case_sensitive else fold(text)
    check_start, check_end = is_alnum(needle[0]), is_alnum(needle[-1])
    starts = []
    for start in range(len(hay) - len(needle) + 1):
        if hay[start:start + len(needle)] != needle:
            continue
        if check_start and start > 0 and is_alnum(hay[start - 1]):
            continue
        after = start + len(needle)
        if check_end and after < len(hay) and is_alnum(hay[after]):
            continue
        starts.append(start)
    return starts


def is_blank(text):
    return all(ord(c) in WHITESPACE for c in text)


def parse_placeholders(text):
    printf, named, numeric = [], [], []
    n = len(text)
    i = 0
    while i < n:
        c = text[i]
        if c == "%":
            if i + 1 < n and text[i + 1] == "%":
                i += 2
                continue
            cursor = i + 1
            position = None
            probe = cursor
            number = 0
            while probe < n and probe - cursor < 3 and is_digit(text[probe]):
                number = number * 10 + int(text[probe])
                probe += 1
            if probe > cursor and probe < n and text[probe] == "$":
                position = number
                cursor = probe + 1
            while cursor < n and text[cursor] in "-+0#":
                cursor += 1
            while cursor < n and is_digit(text[cursor]):
                cursor += 1
            if cursor < n and text[cursor] == ".":
                cursor += 1
                while cursor < n and is_digit(text[cursor]):
                    cursor += 1
            if cursor + 1 < n and text[cursor:cursor + 2] in ("ll", "hh"):
                cursor += 2
            elif cursor < n and text[cursor] in "hlqztjL":
                cursor += 1
            if cursor < n and text[cursor] in CONVERSIONS:
                printf.append({"token": text[i:cursor + 1], "end": cursor + 1, "position": position,
                               "conversion": text[cursor]})
                i = cursor + 1
                continue
            i += 1
            continue
        if c == "{":
            cursor = i + 1
            if cursor < n and (text[cursor].isascii() and (text[cursor].isalpha() or text[cursor] == "_")):
                cursor += 1
                while cursor < n and text[cursor].isascii() and (text[cursor].isalnum() or text[cursor] == "_"):
                    cursor += 1
                if cursor < n and text[cursor] == "}":
                    named.append(text[i:cursor + 1])
                    i = cursor + 1
                    continue
            elif cursor < n and is_digit(text[cursor]):
                while cursor < n and is_digit(text[cursor]):
                    cursor += 1
                if cursor < n and text[cursor] == "}":
                    numeric.append(text[i:cursor + 1])
                    i = cursor + 1
                    continue
        i += 1
    return {"printf": printf, "named": named, "numeric": numeric}


def printf_signature(parsed):
    positional = [p for p in parsed["printf"] if p["position"] is not None]
    positional = sorted(positional, key=lambda p: p["position"])  # sorted() is stable
    return [p["token"] for p in positional] + [p["token"] for p in parsed["printf"] if p["position"] is None]


def first_run(text, predicate):
    for start, ch in enumerate(text):
        if predicate(ch):
            end = start
            while end < len(text) and predicate(text[end]):
                end += 1
            return text[start:end]
    return None


def bracket_problem(rules, text):
    openers = set(rules.closing)
    closers = set(rules.closing.values())
    stack = []
    for ch in text:
        if ch in openers:
            stack.append(ch)
        elif ch in closers:
            if not stack or rules.closing[stack[-1]] != ch:
                return ch
            stack.pop()
    return stack[-1] if stack else None


def finding(rule, language, key, token, suggestion=None):
    return {"rule": rule, "language": language, "key": key, "token": token, "suggestion": suggestion,
            "severity": "warning" if rule in WARNING_RULES else "error"}


def signature(f):
    return f"{f['rule']}@{f['language'] or '-'}:{f['token']}"


def distinct(items):
    out = []
    for item in items:
        if item not in out:
            out.append(item)
    return out


def text_findings(rules, text, language, region, allows_breaks, key):
    spec = rules.spec
    found = []
    parsed = parse_placeholders(text)
    for ch in distinct(c for c in text if is_control(ord(c)) and not (allows_breaks and c == "\n")):
        found.append(finding("controlCharacter", language, key, f"U+{ord(ch):04X}"))
    for token, insensitive in spec["debugTokens"]:
        if occurrences(token, text, not insensitive):
            found.append(finding("debugToken", language, key, token))
    for p in parsed["printf"]:
        if p["conversion"] in "sS":
            found.append(finding("debugToken", language, key, p["token"], "%@"))
    for token in parsed["numeric"]:
        found.append(finding("debugToken", language, key, token))
    if language == "zhHant":
        masked = list(text)
        for token, suggestion in spec["simplifiedTerms"]:
            starts = occurrences(token, "".join(masked), True)
            if not starts:
                continue
            found.append(finding("simplifiedChinese", language, key, token, suggestion))
            for start in starts:
                for offset in range(len(token)):
                    masked[start + offset] = MASK
        for ch in distinct(c for c in masked if c in rules.simplified):
            found.append(finding("simplifiedChinese", language, key, ch, rules.simplified[ch]))
    for lang, token, suggestion, flagged in spec["nonLocal"]:
        if lang == language and region in flagged and occurrences(token, text, True):
            found.append(finding("nonLocalTerm", language, key, token, suggestion))
    if language == "en":
        run = first_run(text, lambda c: char_width(c) == 2)
        if run:
            found.append(finding("untranslatedScript", language, key, run))
    if language == "zhHant":
        run = first_run(text, lambda c: in_ranges(ord(c), KANA_RANGES))
        if run:
            found.append(finding("untranslatedKana", language, key, run))
    problem = bracket_problem(rules, text)
    if problem:
        found.append(finding("unbalancedBracket", language, key, problem))
    if text and ord(text[0]) in WHITESPACE:
        found.append(finding("edgeWhitespace", language, key, text[0]))
    if text and ord(text[-1]) in WHITESPACE:
        found.append(finding("edgeWhitespace", language, key, text[-1]))
    if "  " in text:
        found.append(finding("doubleSpace", language, key, "  ", " "))
    if language != "en":
        pairs = rules.punctuation[language]
        for ch in distinct(text[i] for i in range(1, len(text)) if text[i] in pairs and char_width(text[i - 1]) == 2):
            found.append(finding("halfWidthPunctuation", language, key, ch, pairs[ch]))
        for ch in distinct(c for c in text if 0xFF10 <= ord(c) <= 0xFF19 or 0xFF21 <= ord(c) <= 0xFF3A
                           or 0xFF41 <= ord(c) <= 0xFF5A):
            found.append(finding("fullWidthAlphanumeric", language, key, ch, chr(ord(ch) - 0xFEE0)))
    if language == "ja":
        numeric_ends = {}
        for p in parsed["printf"]:
            if p["conversion"] in NUMERIC_CONVERSIONS:
                numeric_ends.setdefault(p["end"], p["token"])
        tokens = []
        for i, ch in enumerate(text):
            if ch != " " or i == 0 or i + 1 >= len(text) or char_width(text[i + 1]) != 2:
                continue
            before = numeric_ends.get(i)
            if before is None and is_digit(text[i - 1]):
                start = i - 1
                while start > 0 and is_digit(text[start - 1]):
                    start -= 1
                before = text[start:i]
            if before is not None:
                tokens.append(f"{before} {text[i + 1]}")
        for token in distinct(tokens):
            found.append(finding("numberUnitSpacing", language, key, token, token.replace(" ", "")))
    return found


def applies(entry, region):
    return entry["region"] in ("universal", region)


def covered_by_script_rules(rules, alias, language, region):
    if language == "zhHant" and any(c in rules.simplified for c in alias):
        return True
    return any(lang == language and region in flagged and occurrences(token, alias, True)
               for lang, token, _, flagged in rules.spec["nonLocal"])


def validate_copy(rules, bundle, glossary):
    found = []
    parsed = {}
    for language in LANGUAGES:
        text = bundle[language]
        if is_blank(text):
            found.append(finding("emptyText", language, bundle["key"], ""))
            continue
        parsed[language] = parse_placeholders(text)
        found += text_findings(rules, text, language, bundle["region"], bundle["slot"] == "alertBody", bundle["key"])
        for entry in glossary:
            if not applies(entry, bundle["region"]):
                continue
            for alias in entry["aliases"][language]:
                if covered_by_script_rules(rules, alias, language, bundle["region"]):
                    continue
                if alias and occurrences(alias, text, False):
                    found.append(finding("prohibitedAlias", language, bundle["key"], alias, entry[language]))
        units, budget = display_width(text), SLOT_BUDGET[bundle["slot"]]
        if units > budget:
            found.append(finding("displayWidthOverflow", language, bundle["key"], f"{units}/{budget}"))
        elif units * 10 > budget * 9:
            found.append(finding("nearWidthBudget", language, bundle["key"], f"{units}/{budget}"))
    reference = parsed.get("zhHant")
    if reference is not None:
        for language in ("ja", "en"):
            target = parsed.get(language)
            if target is None:
                continue
            wanted, got = printf_signature(reference), printf_signature(target)
            if wanted != got:
                remaining = list(got)
                missing = []
                for token in wanted:
                    if token in remaining:
                        remaining.remove(token)
                    else:
                        missing.append(token)
                for token in missing + remaining:
                    found.append(finding("placeholderMismatch", language, bundle["key"], token))
                if not missing and not remaining:
                    found.append(finding("placeholderMismatch", language, bundle["key"], " ".join(got)))
            wanted_names, got_names = set(reference["named"]), set(target["named"])
            for token in sorted(wanted_names - got_names) + sorted(got_names - wanted_names):
                found.append(finding("placeholderMismatch", language, bundle["key"], token))
    return found


def well_formed_id(entry_id, region):
    if not re.fullmatch(r"[a-z][a-z0-9]*(_[a-z0-9]+)*", entry_id):
        return False
    prefixes = [p for p in ID_PREFIX.values() if p]
    if region == "universal":
        return not any(entry_id.startswith(p) for p in prefixes)
    return entry_id.startswith(ID_PREFIX[region]) and len(entry_id) > len(ID_PREFIX[region])


def validate_catalog(rules, glossary):
    found = []
    seen = set()
    for entry in glossary:
        key = entry["id"]
        if not well_formed_id(key, entry["region"]):
            found.append(finding("malformedEntryId", None, key, key))
        if key in seen:
            found.append(finding("duplicateEntryId", None, key, key))
        seen.add(key)
        regions = list(REGIONS) if entry["region"] == "universal" else [entry["region"]]
        for language in LANGUAGES:
            term = entry[language]
            if is_blank(term):
                found.append(finding("emptyCanonicalTerm", language, key, ""))
            width = display_width(term)
            if entry["max"] <= 0 or width > entry["max"]:
                found.append(finding("entryWidthOverflow", language, key, f"{width}/{entry['max']}"))
            folded = set()
            for alias in entry["aliases"][language]:
                if is_blank(alias):
                    found.append(finding("aliasConflict", language, key, alias))
                    continue
                if fold(alias) in folded:
                    found.append(finding("aliasConflict", language, key, alias))
                    continue
                folded.add(fold(alias))
                if any(any(applies(other, r) for r in regions) and occurrences(alias, other[language], False)
                       for other in glossary):
                    found.append(finding("aliasConflict", language, key, alias))
            if is_blank(term):
                continue
            reported = set()
            for region in regions:
                for f in text_findings(rules, term, language, region, False, key):
                    if signature(f) not in reported:
                        reported.add(signature(f))
                        found.append(finding("canonicalHygiene", language, key, f"{f['rule']}:{f['token']}"))
    for region in REGIONS:
        if not any(e["region"] == region for e in glossary):
            found.append(finding("coverageGap", None, "glossary", region))
    for category in CATEGORIES:
        if not any(e["category"] == category for e in glossary):
            found.append(finding("coverageGap", None, "glossary", category))
    minimum = rules.spec["minimumEntryCount"]
    if len(glossary) < minimum:
        found.append(finding("coverageGap", None, "glossary", f"entries:{len(glossary)}/{minimum}"))
    return found


def validate_batch(rules, bundles, glossary):
    found = validate_catalog(rules, glossary)
    compliant = 0
    keys = set()
    for bundle in bundles:
        own = validate_copy(rules, bundle, glossary)
        if bundle["key"] in keys:
            own.append(finding("duplicateCopyKey", None, bundle["key"], bundle["key"]))
        keys.add(bundle["key"])
        if not any(f["severity"] == "error" for f in own):
            compliant += 1
        found += own
    by_rule, by_language = {}, {}
    for f in found:
        by_rule[f["rule"]] = by_rule.get(f["rule"], 0) + 1
        lang = f["language"] or "-"
        by_language[lang] = by_language.get(lang, 0) + 1
    errors = sum(1 for f in found if f["severity"] == "error")
    return {
        "totalBundles": len(bundles), "compliantBundles": compliant, "errorCount": errors,
        "warningCount": len(found) - errors, "countsByRule": by_rule, "countsByLanguage": by_language,
        "complianceBasisPoints": compliant * 10000 // len(bundles) if bundles else 0,
        "isReleaseReady": bool(bundles) and errors == 0, "findings": found,
    }


def suggest_replacement(rules, term, language, region, glossary):
    for entry in glossary:
        if applies(entry, region) and any(fold(a) == fold(term) for a in entry["aliases"][language]):
            return entry[language]
    if language == "zhHant":
        for token, suggestion in rules.spec["simplifiedTerms"]:
            if token == term:
                return suggestion
    for lang, token, suggestion, flagged in rules.spec["nonLocal"]:
        if lang == language and token == term and region in flagged:
            return suggestion
    if language == "zhHant":
        converted = "".join(rules.simplified.get(c, c) for c in term)
        if converted != term:
            return converted
    return None


# MARK: --check

def private_problems(text):
    return [word for word in PRIVATE_WORDS if word in text]


def leftover_problems(path, text):
    """Leftover markers in code comments."""
    comment = "#" if path.endswith(".py") else "//"
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        if comment not in line:
            continue
        tail = line.split(comment, 1)[1]
        for marker in LEFTOVER_MARKERS:
            if re.search(r"\b" + marker + r"\b", tail):
                found.append(f"{path}:{number}: leftover marker in a comment")
    if path.startswith("Sources/") and re.search(r"^\s*print\(", text, re.M):
        found.append(f"{path}: print() in a source file")
    return found


def check(root):
    problems = []
    texts = {}
    for path in (SPEC, VALIDATOR, TESTS, DECISION, TOOL):
        try:
            texts[path] = (root / path).read_text(encoding="utf-8")
        except OSError as error:
            problems.append(f"{path}: cannot read ({error.strerror})")
    if problems:
        return problems, {}
    spec = parse_spec(texts[SPEC])
    for name, ours in own_tables().items():
        if spec[name] != ours:
            problems.append(f"{SPEC}: {name} differs from the audit's copy")
    if len(spec["entries"]) != spec["entryCalls"]:
        problems.append(f"{SPEC}: read {len(spec['entries'])} of {spec['entryCalls']} glossary entries")
    if len(spec["cases"]) != spec["caseCalls"]:
        problems.append(f"{SPEC}: read {len(spec['cases'])} of {spec['caseCalls']} reference cases")
    ids = [e["id"] for e in spec["entries"]]
    if len(set(ids)) != len(ids):
        problems.append(f"{SPEC}: glossary ids are not unique")
    if len(ids) < max(40, spec["minimumEntryCount"]):
        problems.append(f"{SPEC}: {len(ids)} glossary entries, fewer than {max(40, spec['minimumEntryCount'])}")
    rules = Rules(spec)
    simplified_keys = spec["simplifiedPairs"][0::2]
    if len(spec["simplifiedPairs"]) % 2 or len(set(simplified_keys)) != len(simplified_keys):
        problems.append(f"{SPEC}: simplified character pairs are not unique pairs")
    for token, _ in spec["simplifiedTerms"]:
        if not any(c in rules.simplified for c in token):
            problems.append(f"{SPEC}: simplified term {token} has no simplified character")
    for f in validate_catalog(rules, spec["entries"]):
        problems.append(f"{SPEC}: glossary finding {signature(f)} ({f['key']})")
    covered = set()
    for case in spec["cases"]:
        got = sorted(signature(f) for f in validate_copy(rules, case["bundle"], spec["entries"]))
        covered |= {f.split("@")[0] for f in got}
        if got != sorted(case["expected"]):
            problems.append(f"{SPEC}: reference case {case['bundle']['key']}: Python gives {got}, "
                            f"expected {sorted(case['expected'])}")
    for rule in COPY_RULES:
        if rule not in covered:
            problems.append(f"{SPEC}: no reference case reaches {rule}")
    validator = texts[VALIDATOR]
    for name in VALIDATOR_FUNCTIONS:
        if f"public static func {name}" not in validator:
            problems.append(f"{VALIDATOR}: public function {name} is missing")
    for name in VALIDATOR_TYPES:
        if f"public {name}" not in validator:
            problems.append(f"{VALIDATOR}: {name} is missing")
    tests = texts[TESTS]
    test_count = len(re.findall(r"^\s*func test\w+\(", tests, re.M))
    if test_count < MINIMUM_TESTS:
        problems.append(f"{TESTS}: {test_count} tests, fewer than {MINIMUM_TESTS}")
    if "final class TrilingualRailGlossaryTests: XCTestCase" not in tests:
        problems.append(f"{TESTS}: test class is missing")
    for rule in CATALOG_RULES + BATCH_RULES:
        if rule not in tests:
            problems.append(f"{TESTS}: no test names {rule}")
    decision = texts[DECISION]
    if not decision.startswith("### 1524. "):
        problems.append(f"{DECISION}: first heading is not ### 1524.")
    if CONTRACT not in decision:
        problems.append(f"{DECISION}: does not name {CONTRACT}")
    for name in RULES:
        if f"`{name}`" not in decision:
            problems.append(f"{DECISION}: does not name rule {name}")
    for path in (SPEC, VALIDATOR, TESTS, TOOL):
        if f"`{path}`" not in decision:
            problems.append(f"{DECISION}: does not name {path}")
    for path, text in texts.items():
        for word in private_problems(text):
            problems.append(f"{path}: contains a private word")
        problems += leftover_problems(path, text)
    summary = {"entries": len(ids), "cases": len(spec["cases"]), "tests": test_count,
               "rules": len(spec["rules"]), "simplified": len(simplified_keys),
               "nonLocal": len(spec["nonLocal"]), "debugTokens": len(spec["debugTokens"])}
    return problems, summary


# MARK: --selftest

class Bag(list):
    """Findings compared in any order, as the reference cases are."""

    def __eq__(self, other):
        return sorted(self) == sorted(other)

    def __ne__(self, other):
        return not self == other

    __hash__ = None

def selftest():
    spec = parse_spec((ROOT / SPEC).read_text(encoding="utf-8"))
    rules = Rules(spec)
    glossary = spec["entries"]
    results = []

    def expect(name, condition):
        results.append((name, bool(condition)))

    def sigs(zh="月台", ja="ホーム", en="Platform", region="taiwan", slot="alertBody", key="k"):
        bundle = {"key": key, "region": region, "slot": slot, "zhHant": zh, "ja": ja, "en": en}
        return Bag(signature(f) for f in validate_copy(rules, bundle, glossary))

    # Width.
    expect("ASCII is one unit", display_width("Platform") == 8)
    expect("CJK is two units", display_width("月台") == 4)
    expect("kana is two units", display_width("ホーム") == 6)
    expect("mixed width", display_width("IC 交通卡") == 9)
    expect("half-width katakana is one unit", display_width("ｶﾀｶﾅ") == 4)
    expect("combining accent is zero", display_width("é") == 1)
    expect("kana voicing mark is zero", display_width("が") == 2)
    expect("zero-width space is zero", display_width("a\u200bb") == 2)
    expect("ideographic space is two", display_width("　") == 2)
    expect("supplementary ideograph is two", display_width("𠮷") == 2)
    expect("control is zero", display_width("a\nb") == 2)

    # Placeholders.
    parsed = parse_placeholders("%1$@ 往 %2$lld 站 %.1f {station} {0} 100%% 50% off")
    expect("printf tokens", [p["token"] for p in parsed["printf"]] == ["%1$@", "%2$lld", "%.1f"])
    expect("positions", [p["position"] for p in parsed["printf"]] == [1, 2, None])
    expect("named", parsed["named"] == ["{station}"])
    expect("numbered braces", parsed["numeric"] == ["{0}"])
    expect("positional signature sorts", printf_signature(parse_placeholders("%2$d %1$@")) == ["%1$@", "%2$d"])
    expect("missing and extra", sigs(zh="%@ 誤點 %lld 分", ja="%@ 遅延", en="%@ delayed %lld %@")
           == ["placeholderMismatch@ja:%lld", "placeholderMismatch@en:%@"])
    expect("type mismatch", sorted(sigs(zh="第 %lld 月台", ja="%@番線", en="Platform %lld"))
           == ["placeholderMismatch@ja:%@", "placeholderMismatch@ja:%lld"])
    expect("order mismatch", sigs(zh="%@ 剩 %lld 站", ja="%@まであと%lld駅", en="%lld stops to %@")
           == ["placeholderMismatch@en:%lld %@"])
    expect("named mismatch", sigs(zh="{station} 到了", ja="{station}", en="{stop} arrived")
           == ["placeholderMismatch@en:{station}", "placeholderMismatch@en:{stop}"])
    expect("positional reorder is fine", sigs(zh="%1$@ 往 %2$@", ja="%2$@行き%1$@発", en="%1$@ to %2$@") == [])

    # Simplified and non-local words.
    expect("simplified word then characters", sigs(zh="这列车厢没有座位")
           == ["simplifiedChinese@zhHant:车厢", "simplifiedChinese@zhHant:这", "simplifiedChinese@zhHant:没"])
    expect("simplified alias left to the script rule", sigs(zh="请往检票口")
           == ["simplifiedChinese@zhHant:检票", "simplifiedChinese@zhHant:请"])
    expect("traditional text is clean", sigs(zh="台灣高鐵往左營的列車即將進站，請至第 2 月台候車。") == [])
    expect("shared characters are clean", sigs(zh="里程 12 公里，系統維修干擾已排除，准點率提升。") == [])
    expect("地鐵 flagged in Taiwan", sigs(zh="搭地鐵") == ["nonLocalTerm@zhHant:地鐵"])
    expect("地鐵 fine in Hong Kong", sigs(zh="搭地鐵", region="hongKong") == [])
    expect("綫 flagged outside Hong Kong", sigs(zh="東鐵綫", region="japan") == ["nonLocalTerm@zhHant:綫"])
    expect("Chinese form in Japanese", sigs(ja="東京驛") == ["nonLocalTerm@ja:驛"])

    # Aliases and replacements.
    expect("alias with canonical", [f["suggestion"] for f in validate_copy(rules, {
        "key": "k", "region": "hongKong", "slot": "alertBody", "zhHant": "搭機場快線", "ja": "ホーム", "en": "AEL"},
        glossary)] == ["機場快綫", "Airport Express"])
    expect("English alias is a whole word", sigs(en="SMRTX", region="hongKong") == [])
    expect("English alias folds case", sigs(en="the mrt", region="hongKong") == ["prohibitedAlias@en:MRT"])
    expect("alias scoped to its region", sigs(en="the MRT", region="taiwan") == [])
    expect("replacement from alias", suggest_replacement(rules, "台北地鐵", "zhHant", "taiwan", glossary) == "台北捷運")
    expect("replacement from simplified word", suggest_replacement(rules, "高铁", "zhHant", "taiwan", glossary) == "高鐵")
    expect("replacement by characters", suggest_replacement(rules, "自强号", "zhHant", "taiwan", glossary) == "自強號")
    expect("no replacement for canonical", suggest_replacement(rules, "台灣高鐵", "zhHant", "taiwan", glossary) is None)
    expect("replacement in Finland", suggest_replacement(rules, "Inter City", "en", "finland", glossary) == "InterCity")

    # Developer words, brackets, spacing.
    expect("debug tokens", sigs(zh="TBD 站名", en="Fare: nil") == ["debugToken@zhHant:TBD", "debugToken@en:nil"])
    expect("C string specifier", sigs(zh="%s 站", ja="%s駅", en="%s station")
           == ["debugToken@zhHant:%s", "debugToken@ja:%s", "debugToken@en:%s"])
    expect("station names are not NaN", sigs(en="Nangang to Nan'ao") == [])
    expect("mismatched bracket", sigs(zh="月台（2)") == ["unbalancedBracket@zhHant:)"])
    expect("unclosed bracket", sigs(en="Platform (2") == ["unbalancedBracket@en:("])
    expect("spacing", sigs(en="Platform  2 ") == ["edgeWhitespace@en: ", "doubleSpace@en:  "])
    expect("half-width punctuation", sigs(zh="抵達:請下車?")
           == ["halfWidthPunctuation@zhHant::", "halfWidthPunctuation@zhHant:?"])
    expect("full-width digit", sigs(zh="第２月台") == ["fullWidthAlphanumeric@zhHant:２"])
    expect("Japanese number spacing", sigs(zh="%lld 分", ja="%lld 分", en="%lld min")
           == ["numberUnitSpacing@ja:%lld 分"])
    expect("line break only in alert body", sigs(en="A\nB", slot="sheetTitle") == ["controlCharacter@en:U+000A"]
           and sigs(en="A\nB") == [])
    expect("untranslated", sigs(zh="ホーム", en="Platform 月台")
           == ["untranslatedScript@en:月台", "untranslatedKana@zhHant:ホーム"])

    # Width budgets.
    expect("badge fits", sigs(zh="區間快車", ja="快速", en="Rapid", slot="compactBadge") == [])
    expect("badge near", sigs(zh="區間快車站", ja="快速", en="Rapid", slot="compactBadge")
           == ["nearWidthBudget@zhHant:10/10"])
    expect("badge overflow", sigs(zh="區間快車列車", ja="快速", en="Rapid", slot="compactBadge")
           == ["displayWidthOverflow@zhHant:12/10"])

    # The catalog checker.
    expect("built-in glossary is clean", validate_catalog(rules, glossary) == [])
    broken = [dict(glossary[0]), dict(glossary[0]),
              dict(glossary[0], id="Bad-Id"), dict(glossary[0], id="jp_x", zhHant="换乘", max=2)]
    broken[3]["aliases"] = {"zhHant": [], "ja": [], "en": ["Tze-Chiang", "x", "X"]}
    kinds = {f["rule"] for f in validate_catalog(rules, broken)}
    expect("catalog checker finds every kind", kinds >= {"duplicateEntryId", "malformedEntryId", "entryWidthOverflow",
                                                         "aliasConflict", "canonicalHygiene", "coverageGap"})
    expect("empty canonical", any(f["rule"] == "emptyCanonicalTerm"
                                  for f in validate_catalog(rules, [dict(glossary[0], en="  ")])))

    # The batch report.
    batch = [{"key": "a", "region": "taiwan", "slot": "alertBody", "zhHant": "月台", "ja": "ホーム", "en": "Platform"},
             {"key": "b", "region": "taiwan", "slot": "alertBody", "zhHant": "地铁", "ja": "ホーム", "en": "Platform "},
             {"key": "a", "region": "taiwan", "slot": "alertBody", "zhHant": "月台", "ja": "ホーム", "en": "Platform"}]
    report = validate_batch(rules, batch, glossary)
    expect("batch counts", (report["totalBundles"], report["compliantBundles"], report["errorCount"],
                            report["warningCount"]) == (3, 1, 2, 1))
    expect("batch by rule", report["countsByRule"] == {"simplifiedChinese": 1, "edgeWhitespace": 1,
                                                       "duplicateCopyKey": 1})
    expect("batch basis points", report["complianceBasisPoints"] == 3333)
    expect("errors block the release", not report["isReleaseReady"])
    expect("warnings do not block", validate_batch(rules, [dict(batch[1], zhHant="月台")], glossary)["isReleaseReady"])
    expect("empty batch is not ready", not validate_batch(rules, [], glossary)["isReleaseReady"])
    expect("reports are deterministic", validate_batch(rules, batch, glossary) == validate_batch(rules, batch, glossary))

    # The scans.
    expect("private scan finds a planted word", private_problems("x " + PRIVATE_WORDS[1] + "y") != [])
    expect("private scan passes clean text", private_problems("Platform 月台") == [])
    expect("leftover scan finds a comment marker", leftover_problems("a.swift", "let a = 1 // " + LEFTOVER_MARKERS[0]) != [])
    expect("leftover scan ignores strings", leftover_problems("a.swift", 'DebugToken("' + LEFTOVER_MARKERS[0] + '")') == [])
    expect("unescape", unescape("a\\u{0007}b\\n\\\"") == "a\u0007b\n\"")

    failed = [name for name, ok in results if not ok]
    for name in failed:
        print(f"FAIL {name}")
    print(f"PASS {len(results) - len(failed)}/{len(results)}")
    return not failed


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--check", action="store_true", help="check the contract's files")
    parser.add_argument("--selftest", action="store_true", help="check the Python copy of the rules")
    parser.add_argument("--root", default=str(ROOT), help="repository root (default: this checkout)")
    args = parser.parse_args(argv)
    if not args.check and not args.selftest:
        parser.error("give --check or --selftest")
    ok = True
    if args.selftest:
        ok = selftest() and ok
    if args.check:
        problems, summary = check(Path(args.root))
        for problem in problems:
            print(problem)
        if problems:
            print(f"FAILED: {len(problems)} problem(s)")
            ok = False
        else:
            print("OK: " + ", ".join(f"{k} {v}" for k, v in summary.items()))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
