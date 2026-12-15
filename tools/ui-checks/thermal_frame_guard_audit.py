#!/usr/bin/env python3
"""Decision 1520 audit (APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC).

Reads `Sources/GamePresentation/AppStoreThermalFrameGuardSpec.swift`,
`Sources/GamePresentation/AppStoreThermalFrameGuardEngine.swift` and
`docs/decisions/1520.md` as text, holds their tables to this file's
canonical values, recomputes the sixteen standard cases with the same
whole-number formulas the Swift engine uses (written again here, not
shared), and compares every line with the Swift registry and the decision.

Standard library only. Usage:

    python3 -I tools/ui-checks/thermal_frame_guard_audit.py --check
    python3 -I tools/ui-checks/thermal_frame_guard_audit.py --selftest
    python3 -I tools/ui-checks/thermal_frame_guard_audit.py --pending
    python3 -I tools/ui-checks/thermal_frame_guard_audit.py --lines
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC_PATH = "Sources/GamePresentation/AppStoreThermalFrameGuardSpec.swift"
ENGINE_PATH = "Sources/GamePresentation/AppStoreThermalFrameGuardEngine.swift"
DECISION_PATH = "docs/decisions/1520.md"

HEADING = (
    "### 1520. App Store 1.0 零個人資料診斷指標、掉幀監控與熱節流降載契約"
    "（APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC）"
)

# id -> (value, unit, source)
CANON_THRESHOLDS = {
    "microsecondsPerSecond": (1_000_000, "us", "exactMath"),
    "permilleWhole": (1_000, "permille", "exactMath"),
    "budget60HzUs": (16_667, "us", "publicStandard"),
    "budget120HzUs": (8_333, "us", "publicStandard"),
    "smoothP95Permille": (1_050, "permille", "gameDefault"),
    "smoothMaxUs": (50_000, "us", "gameDefault"),
    "minorJankP95Permille": (1_350, "permille", "gameDefault"),
    "hitchFrameUs": (100_000, "us", "gameDefault"),
    "hangFrameUs": (250_000, "us", "publicStandard"),
    "windowCapacity": (240, "frames", "gameDefault"),
    "maxSampleUs": (10_000_000, "us", "gameDefault"),
    "memoryTier1Permille": (800, "permille", "gameDefault"),
    "memoryTier2Permille": (900, "permille", "gameDefault"),
    "memoryTier3Permille": (1_000, "permille", "gameDefault"),
    "hitchTier1Count": (1, "frames", "gameDefault"),
    "hitchTier2Count": (3, "frames", "gameDefault"),
    "escalationDelaySec": (0, "s", "gameDefault"),
    "recoveryCooldownSec": (45, "s", "gameDefault"),
}
# Static lets that are not thresholds but still fixed.
CANON_OTHER_LETS = {
    "decision": 1520,
    "coordinateFractionDigits": 3,
    "identifierHexDigits": 32,
}
CANON_RED_LINES = {
    "gb4": (1_400, "gameDefault"),
    "gb6": (2_200, "gameDefault"),
    "gb8": (3_200, "gameDefault"),
    "gb12Plus": (4_800, "gameDefault"),
}
TIER_NAMES = [
    "tier0Full",
    "tier1Cap60HzTrimParticles",
    "tier2ReduceLodAndShadows",
    "tier3EmergencyLowMemoryBoxMode",
]
HEAT_NAMES = ["nominal", "fair", "serious", "critical"]
CANON_HEAT_RULES = {
    "nominal": ("tier0Full", "gameDefault"),
    "fair": ("tier0Full", "gameDefault"),
    "serious": ("tier2ReduceLodAndShadows", "gameDefault"),
    "critical": ("tier3EmergencyLowMemoryBoxMode", "gameDefault"),
}
# tier -> (level, frameCapFps, particleKeepPermille, lodStepDown, shadows, boxModeBuildings)
CANON_TIERS = {
    "tier0Full": (0, 120, 1_000, 0, True, False),
    "tier1Cap60HzTrimParticles": (1, 60, 500, 0, True, False),
    "tier2ReduceLodAndShadows": (2, 60, 250, 1, False, False),
    "tier3EmergencyLowMemoryBoxMode": (3, 30, 0, 2, False, True),
}
# key -> (allowed words, minimum, maximum)
CANON_FIELDS = {
    "deviceClass": (["gb4", "gb6", "gb8", "gb12Plus"], 0, 0),
    "osMajorVersion": ([], 15, 99),
    "regionCode": (["taiwan", "japan", "korea", "hongKong", "singapore", "europe", "northAmerica", "other"], 0, 0),
    "currentFps": ([], 0, 240),
    "p95FrameTimeUs": ([], 0, 10_000_000),
    "memoryFootprintMiB": ([], 0, 65_536),
    "thermalState": (HEAT_NAMES, 0, 0),
    "qualityTier": (TIER_NAMES, 0, 0),
    "activeTrainCount": ([], 0, 100_000),
    "hitchCountInWindow": ([], 0, 240),
}
CANON_PATTERN_ORDER = ["email", "ipAddress", "deviceIdentifier", "absolutePath", "preciseCoordinate"]
CANON_SEPARATORS = [" ", "\t", "\n", "\r", ",", ";", "=", "&", '"', "'", "(", ")", "[", "]", "<", ">", "|"]
# Words a whitelisted key must never carry: they name personal data.
SENSITIVE_KEY_WORDS = ["email", "mail", "name", "phone", "uuid", "idfa", "idfv", "ip", "lat", "lon", "path", "address", "user", "account", "note", "text"]
SCENARIO_COUNT = 12
CASE_COUNT = 16

PENDING_NOTES = {
    "smoothP95Permille": "流暢的 P95 上限 1_050‰ 預算，待實機分布確認",
    "smoothMaxUs": "流暢的單幀上限 50 ms，待實機確認",
    "minorJankP95Permille": "輕微抖動的 P95 上限 1_350‰ 預算，待實機分布確認",
    "hitchFrameUs": "單幀卡頓門檻 100 ms，遊戲自訂，待實機確認",
    "windowCapacity": "滑動視窗 240 幀（60 Hz 4 s、120 Hz 2 s），待實機確認",
    "maxSampleUs": "超過 10 s 的樣本視為背景或暫停，不算一幀",
    "memoryTier1Permille": "記憶體達紅線 800‰ 降 tier1，亦是回升門檻",
    "memoryTier2Permille": "記憶體達紅線 900‰ 降 tier2",
    "memoryTier3Permille": "記憶體達紅線 1_000‰ 降 tier3",
    "hitchTier1Count": "視窗內 1 次卡頓降 tier1",
    "hitchTier2Count": "視窗內 3 次卡頓降 tier2",
    "escalationDelaySec": "降畫質 0 s 立即生效",
    "recoveryCooldownSec": "每升一階前須連續平穩 45 s，待實機溫控曲線確認",
    "redLine.gb4": "4 GB 裝置紅線 1_400 MiB",
    "redLine.gb6": "6 GB 裝置紅線 2_200 MiB",
    "redLine.gb8": "8 GB 裝置紅線 3_200 MiB",
    "redLine.gb12Plus": "12 GB 以上裝置紅線 4_800 MiB",
    "heat.nominal": "nominal 不要求保護",
    "heat.fair": "fair 不要求保護，也允許回升",
    "heat.serious": "serious 立即降 tier2",
    "heat.critical": "critical 立即降 tier3",
    "tier.tier0Full": "120 fps、粒子 1_000‰、LOD 不降、有陰影",
    "tier.tier1Cap60HzTrimParticles": "60 fps、粒子 500‰、LOD 不降、有陰影",
    "tier.tier2ReduceLodAndShadows": "60 fps、粒子 250‰、LOD 降 1 階、關陰影",
    "tier.tier3EmergencyLowMemoryBoxMode": "30 fps、無粒子、LOD 降 2 階、關陰影、建築盒狀",
}

ENGINE_SYMBOLS = [
    "static func validateDiagnosticPayload(",
    "static func sensitivePattern(in text: String)",
    "static func percentile(",
    "static func grade(",
    "static func classify(",
    "static func memoryTier(",
    "static func requiredTier(",
    "static func isCalm(",
    "static func step(",
    "static func line(for standardCase: ThermalFrameStandardCase)",
    "static func standardLines()",
    "static func selfCheck()",
    "Registry.recoveryCooldownSec",
    "Registry.escalationDelaySec",
    "Registry.hangFrameUs",
    "Registry.hitchFrameUs",
]
# The engine's formula lines, which must be the same integer formulas this
# audit uses below.
ENGINE_FORMULAS = [
    "let rank = max(1, (percent * sortedUs.count + 99) / 100)",
    "let p95Scaled = p95Us * Registry.permilleWhole",
    "if maxUs >= Registry.hangFrameUs { return .hangAlert }",
    "if maxUs >= Registry.hitchFrameUs || p95Scaled > Registry.minorJankP95Permille * budgetUs { return .hitchDetected }",
    "if p95Scaled <= Registry.smoothP95Permille * budgetUs && maxUs < Registry.smoothMaxUs { return .smooth }",
    "if scaled >= Registry.memoryTier3Permille * redLine { return .tier3EmergencyLowMemoryBoxMode }",
    "if scaled >= Registry.memoryTier2Permille * redLine { return .tier2ReduceLodAndShadows }",
    "if scaled >= Registry.memoryTier1Permille * redLine { return .tier1Cap60HzTrimParticles }",
    "if hitches >= Registry.hitchTier2Count { return .tier2ReduceLodAndShadows }",
    "if hitches >= Registry.hitchTier1Count { return .tier1Cap60HzTrimParticles }",
    "tick.heat <= .fair",
    "&& tick.memoryMiB * Registry.permilleWhole < Registry.memoryTier1Permille * Registry.redLineMiB(for: device)",
    "&& tick.hitches == 0",
    "if required > state.tier {",
    "if calmFor >= Registry.recoveryCooldownSec {",
    "state.tier = QualityProtectionTier(level: state.tier.level - 1) ?? .tier0Full",
    "remainingSec: Registry.recoveryCooldownSec - calmFor",
    "p95Permille: p95 * Registry.permilleWhole / budget",
    "if text.utf8.contains(UInt8(ascii: \"@\")) { return reason }",
    "text.unicodeScalars.split(whereSeparator: { Registry.tokenSeparators.contains($0) })",
]
NON_INTEGER = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal|NSNumber|TimeInterval)\b")
NONDETERMINISTIC = re.compile(r"\b(random|Random|Date\(\)|DispatchTime|ProcessInfo|UUID\(\)|arc4random)\b|\.random\(")
DECISION_MENTIONS = ["舊版功能與外部專案查核", "PrivacyInfo.xcprivacy", "DeviceDiagnostics", "exactMath", "publicStandard", "gameDefault"]
# What the 查核 section must name: the privacy rules and diagnostics it
# borders on, the parallel budgets it leaves alone, and the only outside
# code it uses.
AUDIT_SECTION_MENTIONS = ["PrivacyInfo.xcprivacy", "DeviceDiagnostics", "決策 1512", "1516", "1518", "Map3DQuality", "外部專案：只用 Swift／Foundation／XCTest 與 Python 標準庫"]

STRING = r'"((?:\\.|[^"\\])*)"'


def num(text):
    return int(text.replace("_", ""))


def unescape(text):
    out = []
    i = 0
    escapes = {"t": "\t", "n": "\n", "r": "\r", '"': '"', "'": "'", "\\": "\\", "0": "\0"}
    while i < len(text):
        ch = text[i]
        if ch == "\\" and i + 1 < len(text):
            out.append(escapes.get(text[i + 1], text[i + 1]))
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def strings(text):
    return [unescape(s) for s in re.findall(STRING, text)]


# ---------------------------------------------------------------- parsing


def parse_spec(text):
    spec = {"problems": []}
    spec["lets"] = {m.group(1): num(m.group(2)) for m in re.finditer(r"static let (\w+) = ([\d_]+)\s*$", text, re.M)}
    spec["thresholds"] = [
        (m.group(1), m.group(2), m.group(3), m.group(4))
        for m in re.finditer(r'ThermalFrameThreshold\(id: "(\w+)", value: (\w+), unit: "(\w+)", source: \.(\w+)\)', text)
    ]
    spec["red_lines"] = [
        (m.group(1), num(m.group(2)), m.group(3))
        for m in re.finditer(r"ThermalFrameMemoryRedLine\(device: \.(\w+), redLineMiB: ([\d_]+), source: \.(\w+)\)", text)
    ]
    spec["heat_rules"] = [
        (m.group(1), m.group(2), m.group(3))
        for m in re.finditer(r"ThermalFrameHeatRule\(heat: \.(\w+), requiredTier: \.(\w+), source: \.(\w+)\)", text)
    ]
    spec["tiers"] = [
        (m.group(1), (int(m.group(2)), num(m.group(3)), num(m.group(4)), int(m.group(5)), m.group(6) == "true", m.group(7) == "true"))
        for m in re.finditer(
            r"ThermalFrameTierSpec\(tier: \.(\w+), level: (\d+), frameCapFps: ([\d_]+), particleKeepPermille: ([\d_]+), "
            r"lodStepDown: (\d+), shadows: (true|false), boxModeBuildings: (true|false)\)",
            text,
        )
    ]
    spec["fields"] = [
        (unescape(m.group(1)), strings(m.group(2)), num(m.group(3)), num(m.group(4)))
        for m in re.finditer(
            r"ThermalFrameDiagnosticField\(key: " + STRING + r", allowedWords: \[(.*?)\], minimum: ([\d_]+), maximum: ([\d_]+)\)", text
        )
    ]
    m = re.search(r"static let sensitivePatternOrder: \[ThermalFramePrivacyReason\] = \[(.*?)\]", text, re.S)
    spec["pattern_order"] = re.findall(r"\.(\w+)", m.group(1)) if m else []
    m = re.search(r"static let tokenSeparators: \[Unicode\.Scalar\] = \[(.*?)\]\n", text)
    spec["separators"] = strings(m.group(1)) if m else []
    spec["scenarios"] = [
        (m.group(1), unescape(m.group(2)), strings(m.group(3)))
        for m in re.finditer(r'ThermalFrameScenario\(id: "(\w+)", title: ' + STRING + r", caseIDs: \[(.*?)\]\)", text)
    ]
    cases = []
    start = text.find("static let standardCases")
    end = text.find("// MARK: Lookups")
    block = text[start:end] if start >= 0 and end > start else ""
    for m in re.finditer(
        r'ThermalFrameStandardCase\(\s*id: "(\w+)",\s*input: \.(frame|guardRun|privacy)\((.*?)\),\s*expectedLine: ' + STRING + r"\s*\)",
        block,
        re.S,
    ):
        case_id, kind, body, expected = m.group(1), m.group(2), m.group(3), unescape(m.group(4))
        case = {"id": case_id, "kind": kind, "expected": expected}
        if kind == "frame":
            fm = re.search(r"refresh: \.hz(\d+), samplesUs: \[(.*?)\]", body, re.S)
            if not fm:
                spec["problems"].append(f"{case_id}: frame input does not parse")
                continue
            case["hz"] = int(fm.group(1))
            case["samples"] = [num(x) for x in re.findall(r"-?[\d_]+", fm.group(2))]
        elif kind == "guardRun":
            dm = re.search(r"device: \.(\w+), ticks: \[", body)
            if not dm:
                spec["problems"].append(f"{case_id}: guard input does not parse")
                continue
            case["device"] = dm.group(1)
            case["ticks"] = [
                (num(t.group(1)), t.group(2), num(t.group(3)), num(t.group(4)))
                for t in re.finditer(
                    r"ThermalFrameGuardTick\(sec: (-?[\d_]+), heat: \.(\w+), memoryMiB: (-?[\d_]+), hitches: (-?[\d_]+)\)", body
                )
            ]
        else:
            case["entries"] = [
                (unescape(e.group(1)), unescape(e.group(2)))
                for e in re.finditer(r"ThermalFrameDiagnosticEntry\(key: " + STRING + r", value: " + STRING + r"\)", body)
            ]
        cases.append(case)
    spec["cases"] = cases
    return spec


def constants(spec):
    """The values the recomputation uses, read from the Swift file."""
    lets = spec["lets"]
    c = dict(lets)
    c["red_lines"] = {d: v for d, v, _ in spec["red_lines"]}
    c["heat_rules"] = {h: TIER_NAMES.index(t) if t in TIER_NAMES else 3 for h, t, _ in spec["heat_rules"]}
    c["fields"] = {k: (w, lo, hi) for k, w, lo, hi in spec["fields"]}
    c["pattern_order"] = spec["pattern_order"]
    c["separators"] = set(spec["separators"])
    return c


# ---------------------------------------------------------------- the rules, again


def ascii_digit(ch):
    return "0" <= ch <= "9"


def ascii_hex(ch):
    return ascii_digit(ch) or "a" <= ch <= "f" or "A" <= ch <= "F"


def ascii_lower(ch):
    return chr(ord(ch) + 32) if "A" <= ch <= "Z" else ch


def tokens(text, c):
    out, cur = [], []
    for ch in text:
        if ch in c["separators"]:
            if cur:
                out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    if cur:
        out.append("".join(cur))
    return out


def is_ipv4(tok):
    parts = tok.split(".")
    if len(parts) != 4:
        return False
    for part in parts:
        if not 1 <= len(part) <= 3 or not all(ascii_digit(ch) for ch in part):
            return False
        if int(part) > 255:
            return False
    return True


def is_ipv6(tok):
    if tok.count(":") < 2:
        return False
    if not all(ascii_hex(ch) or ch == ":" for ch in tok):
        return False
    return any(ascii_hex(ch) for ch in tok)


def is_device_identifier(tok, c):
    if len(tok) == 36 and all((ch == "-") if i in (8, 13, 18, 23) else ascii_hex(ch) for i, ch in enumerate(tok)):
        return True
    return len(tok) >= c["identifierHexDigits"] and all(ascii_hex(ch) for ch in tok)


def is_absolute_path(tok):
    if not tok:
        return False
    if tok[0] == "/" and len(tok.encode("utf-8")) >= 2:
        return True
    if tok.startswith("~/"):
        return True
    if len(tok) >= 5 and "".join(ascii_lower(ch) for ch in tok[:5]) == "file:":
        return True
    if len(tok) >= 3 and tok[0].isascii() and tok[0].isalpha() and tok[1] == ":" and tok[2] == "\\":
        return True
    return False


def is_precise_coordinate(tok, c):
    if tok[:1] in ("-", "+"):
        tok = tok[1:]
    if "." not in tok:
        return False
    whole, fraction = tok.split(".", 1)
    return (
        bool(whole)
        and all(ascii_digit(ch) for ch in whole)
        and len(fraction) >= c["coordinateFractionDigits"]
        and all(ascii_digit(ch) for ch in fraction)
    )


def sensitive_pattern(text, c):
    toks = tokens(text, c)
    for reason in c["pattern_order"]:
        if reason == "email" and "@" in text:
            return reason
        if reason == "ipAddress" and any(is_ipv4(t) or is_ipv6(t) for t in toks):
            return reason
        if reason == "deviceIdentifier" and any(is_device_identifier(t, c) for t in toks):
            return reason
        if reason == "absolutePath" and any(is_absolute_path(t) for t in toks):
            return reason
        if reason == "preciseCoordinate" and any(is_precise_coordinate(t, c) for t in toks):
            return reason
    return None


def plain_integer(text):
    if not text or len(text.encode("utf-8")) > 12:
        return None
    if len(text) > 1 and text[0] == "0":
        return None
    if not all(ascii_digit(ch) for ch in text):
        return None
    return int(text)


def allows(field, value):
    words, lo, hi = field
    if words:
        return value in words
    n = plain_integer(value)
    return n is not None and lo <= n <= hi


def validate_payload(entries, c):
    seen, keys, violations = set(), [], []
    for key, value in entries:
        reason = sensitive_pattern(key, c) or sensitive_pattern(value, c)
        if reason is None:
            field = c["fields"].get(key)
            if field is None:
                reason = "unlistedKey"
            elif not allows(field, value):
                reason = "invalidValue"
            elif key in seen:
                reason = "duplicateKey"
        if reason:
            violations.append((key, reason))
            if key not in keys:
                keys.append(key)
        seen.add(key)
    return keys, violations


def percentile(sorted_us, percent):
    rank = max(1, (percent * len(sorted_us) + 99) // 100)
    return sorted_us[min(rank, len(sorted_us)) - 1]


def budget(hz, c):
    return {60: c["budget60HzUs"], 120: c["budget120HzUs"]}[hz]


def classify(p95, longest, budget_us, c):
    scaled = p95 * c["permilleWhole"]
    if longest >= c["hangFrameUs"]:
        return "hangAlert"
    if longest >= c["hitchFrameUs"] or scaled > c["minorJankP95Permille"] * budget_us:
        return "hitchDetected"
    if scaled <= c["smoothP95Permille"] * budget_us and longest < c["smoothMaxUs"]:
        return "smooth"
    return "minorJank"


def memory_tier(memory, device, c):
    scaled = memory * c["permilleWhole"]
    red = c["red_lines"].get(device, 0)
    if scaled >= c["memoryTier3Permille"] * red:
        return 3
    if scaled >= c["memoryTier2Permille"] * red:
        return 2
    if scaled >= c["memoryTier1Permille"] * red:
        return 1
    return 0


def hitch_tier(hitches, c):
    if hitches >= c["hitchTier2Count"]:
        return 2
    if hitches >= c["hitchTier1Count"]:
        return 1
    return 0


def run_guard(device, ticks, c):
    """Returns (trace, final tier, action, remaining) or an error string."""
    tier, calm_since, last_sec = 0, None, None
    trace, action, remaining = [], None, None
    for sec, heat, memory, hitches in ticks:
        if sec < 0 or (last_sec is not None and sec < last_sec) or memory < 0 or not 0 <= hitches <= c["windowCapacity"]:
            return "error"
        last_sec = sec
        required = max(c["heat_rules"].get(heat, 3), memory_tier(memory, device, c), hitch_tier(hitches, c))
        remaining = None
        calm = (
            HEAT_NAMES.index(heat) <= HEAT_NAMES.index("fair")
            and memory * c["permilleWhole"] < c["memoryTier1Permille"] * c["red_lines"].get(device, 0)
            and hitches == 0
        )
        if required > tier:
            tier, calm_since, action = required, None, "escalated"
        elif not calm:
            calm_since = None
            action = "steady" if tier == 0 else "held"
        elif tier == 0:
            calm_since, action = None, "steady"
        else:
            since = calm_since if calm_since is not None else sec
            calm_for = sec - since
            if calm_for >= c["recoveryCooldownSec"]:
                tier -= 1
                calm_since = None if tier == 0 else sec
                action = "recovered"
            else:
                calm_since = since
                action = "cooling"
                remaining = c["recoveryCooldownSec"] - calm_for
        trace.append(tier)
    if not trace:
        return "error"
    return trace, tier, action, remaining


def case_line(case, c):
    cid = case["id"]
    if case["kind"] == "frame":
        samples = case["samples"]
        if not samples or any(s <= 0 or s > c["maxSampleUs"] for s in samples):
            return f"{cid} frame error"
        b = budget(case["hz"], c)
        s = sorted(samples)
        p50, p95, longest = percentile(s, 50), percentile(s, 95), s[-1]
        hitches = sum(1 for x in samples if x >= c["hitchFrameUs"])
        hangs = sum(1 for x in samples if x >= c["hangFrameUs"])
        grade = classify(p95, longest, b, c)
        return (
            f"{cid} frame hz={case['hz']} budgetUs={b} n={len(s)} p50Us={p50} p95Us={p95} maxUs={longest} "
            f"p95Permille={p95 * c['permilleWhole'] // b} hitches={hitches} hangs={hangs} class={grade}"
        )
    if case["kind"] == "guardRun":
        result = run_guard(case["device"], case["ticks"], c)
        if result == "error":
            return f"{cid} guard error"
        trace, tier, action, remaining = result
        text = (
            f"{cid} guard device={case['device']} redLineMiB={c['red_lines'].get(case['device'], 0)} "
            f"trace={','.join(str(t) for t in trace)} final={TIER_NAMES[tier]} action={action}"
        )
        if action == "escalated":
            text += f" delaySec={c['escalationDelaySec']}"
        if remaining is not None:
            text += f" remainingSec={remaining}"
        return text
    entries = case["entries"]
    keys, violations = validate_payload(entries, c)
    if not violations:
        return f"{cid} privacy fields={len(entries)} result=accepted"
    reasons = ",".join(f"{k}:{r}" for k, r in violations)
    return f"{cid} privacy fields={len(entries)} result=rejectedPrivacyViolation keys={','.join(keys)} reasons={reasons}"


# ---------------------------------------------------------------- checks


def md_section(text, title):
    m = re.search(r"^## [^\n]*" + re.escape(title) + r"[^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    return m.group(1) if m else ""


def pending_ids(spec):
    ids = [t[0] for t in spec["thresholds"] if t[3] == "gameDefault"]
    ids += [f"redLine.{d}" for d, _, s in spec["red_lines"] if s == "gameDefault"]
    ids += [f"heat.{h}" for h, _, s in spec["heat_rules"] if s == "gameDefault"]
    ids += [f"tier.{t}" for t, _ in spec["tiers"]]
    return ids


def check_texts(spec_text, engine_text, decision_text):
    problems = []
    spec = parse_spec(spec_text)
    problems += spec["problems"]
    lets = spec["lets"]

    # thresholds and lets
    table = {t[0]: t for t in spec["thresholds"]}
    if len(table) != len(spec["thresholds"]):
        problems.append("threshold ids repeat")
    for tid, (value, unit, source) in CANON_THRESHOLDS.items():
        row = table.get(tid)
        if row is None:
            problems.append(f"threshold {tid} missing")
            continue
        if row[1] != tid:
            problems.append(f"threshold {tid} does not read its own static let")
        if lets.get(tid) != value:
            problems.append(f"{tid} = {lets.get(tid)}, want {value}")
        if row[2] != unit:
            problems.append(f"{tid} unit {row[2]}, want {unit}")
        if row[3] != source:
            problems.append(f"{tid} source {row[3]}, want {source}")
    for tid in table:
        if tid not in CANON_THRESHOLDS:
            problems.append(f"threshold {tid} is not in the contract")
    for name, value in CANON_OTHER_LETS.items():
        if lets.get(name) != value:
            problems.append(f"{name} = {lets.get(name)}, want {value}")
    us = lets.get("microsecondsPerSecond", 0)
    for hz, name in ((60, "budget60HzUs"), (120, "budget120HzUs")):
        if us and lets.get(name) != (us + hz // 2) // hz:
            problems.append(f"{name} is not 1_000_000 / {hz} rounded half up")
    if lets.get("smoothP95Permille", 0) >= lets.get("minorJankP95Permille", 0):
        problems.append("smooth P95 limit must be below the minor-jank limit")
    if not lets.get("smoothMaxUs", 0) < lets.get("hitchFrameUs", 0) < lets.get("hangFrameUs", 0):
        problems.append("frame limits must rise smooth < hitch < hang")
    if not lets.get("memoryTier1Permille", 0) < lets.get("memoryTier2Permille", 0) < lets.get("memoryTier3Permille", 0):
        problems.append("memory tiers must rise")

    # red lines, heat, tiers
    red = {d: (v, s) for d, v, s in spec["red_lines"]}
    if red != CANON_RED_LINES or len(spec["red_lines"]) != 4:
        problems.append(f"memory red lines {red}, want {CANON_RED_LINES}")
    heat = {h: (t, s) for h, t, s in spec["heat_rules"]}
    if heat != CANON_HEAT_RULES or len(spec["heat_rules"]) != 4:
        problems.append(f"heat rules {heat}, want {CANON_HEAT_RULES}")
    tiers = dict(spec["tiers"])
    if tiers != CANON_TIERS or [t for t, _ in spec["tiers"]] != TIER_NAMES:
        problems.append(f"tier table {tiers}, want {CANON_TIERS}")
    for name in TIER_NAMES:
        if not re.search(r"case " + name + r"\b", spec_text):
            problems.append(f"QualityProtectionTier lacks case {name}")

    # whitelist
    fields = {k: (w, lo, hi) for k, w, lo, hi in spec["fields"]}
    if len(fields) != len(spec["fields"]):
        problems.append("a diagnostics key repeats")
    if fields != CANON_FIELDS:
        problems.append(f"diagnostics whitelist differs: {sorted(set(fields) ^ set(CANON_FIELDS)) or 'values'}")
    for key in fields:
        lowered = key.lower()
        for word in SENSITIVE_KEY_WORDS:
            parts = re.findall(r"[A-Z]?[a-z]+|\d+", key)
            if word in (p.lower() for p in parts):
                problems.append(f"whitelisted key {key} names personal data ({word})")
        if not lowered.isascii():
            problems.append(f"whitelisted key {key} is not ASCII")
    if spec["pattern_order"] != CANON_PATTERN_ORDER:
        problems.append(f"sensitive pattern order {spec['pattern_order']}, want {CANON_PATTERN_ORDER}")
    if spec["separators"] != CANON_SEPARATORS:
        problems.append("token separators differ")

    # scenarios and cases
    case_ids = [c["id"] for c in spec["cases"]]
    if len(case_ids) != CASE_COUNT:
        problems.append(f"standard cases: {len(case_ids)}, want {CASE_COUNT}")
    if len(set(case_ids)) != len(case_ids):
        problems.append("standard case ids repeat")
    if case_ids != [f"C{i:02d}" for i in range(1, len(case_ids) + 1)]:
        problems.append("standard case ids are not C01, C02, ... in order")
    scenario_ids = [sid for sid, _, _ in spec["scenarios"]]
    if scenario_ids != [f"S{i:02d}" for i in range(1, len(scenario_ids) + 1)]:
        problems.append("scenario ids are not S01, S02, ... in order")
    if len(spec["scenarios"]) != SCENARIO_COUNT:
        problems.append(f"scenarios: {len(spec['scenarios'])}, want {SCENARIO_COUNT}")
    covered = [cid for _, _, ids in spec["scenarios"] for cid in ids]
    for cid in covered:
        if cid not in case_ids:
            problems.append(f"a scenario names unknown case {cid}")
    for cid in case_ids:
        if covered.count(cid) != 1:
            problems.append(f"case {cid} is in {covered.count(cid)} scenarios, want 1")
    kinds = [c["kind"] for c in spec["cases"]]
    if kinds.count("frame") != 7 or kinds.count("guardRun") != 6 or kinds.count("privacy") != 3:
        problems.append("standard cases must be 7 frame, 6 guard, 3 privacy")

    c = constants(spec)
    lines = []
    try:
        for case in spec["cases"]:
            line = case_line(case, c)
            lines.append(line)
            if line != case["expected"]:
                problems.append(f"{case['id']}: recomputed {line!r}, Swift expects {case['expected']!r}")
            if not line.startswith(case["id"] + " "):
                problems.append(f"{case['id']}: line does not start with its id")
    except (KeyError, IndexError, ValueError) as error:
        problems.append(f"recomputation failed: {error!r}")
    # The edges the contract promises.
    try:
        b60 = budget(60, c)
        b120 = budget(120, c)
        edges = [
            (classify(b60, 99_999, b60, c), "minorJank"),
            (classify(b60, 100_000, b60, c), "hitchDetected"),
            (classify(b60, 249_999, b60, c), "hitchDetected"),
            (classify(b60, 250_000, b60, c), "hangAlert"),
            (classify(11_249, 12_000, b120, c), "minorJank"),
            (classify(11_250, 12_000, b120, c), "hitchDetected"),
            (classify(8_749, 49_999, b120, c), "smooth"),
            (classify(8_750, 49_999, b120, c), "minorJank"),
        ]
        for got, want in edges:
            if got != want:
                problems.append(f"edge grade {got}, want {want}")
        cool44 = run_guard("gb6", [(0, "serious", 900, 0), (1, "fair", 900, 0), (45, "fair", 900, 0)], c)
        cool45 = run_guard("gb6", [(0, "serious", 900, 0), (1, "fair", 900, 0), (46, "fair", 900, 0)], c)
        if cool44 == "error" or cool44[1] != 2 or cool44[3] != 1:
            problems.append("44 s of calm must still hold tier2")
        if cool45 == "error" or cool45[1] != 1 or cool45[2] != "recovered":
            problems.append("45 s of calm must climb one tier")
    except (KeyError, IndexError, ValueError, TypeError) as error:
        problems.append(f"edge checks failed: {error!r}")

    # the engine
    for path_name, text in (("spec", spec_text), ("engine", engine_text)):
        imports = re.findall(r"^\s*(?:@\w+\s+)?import\s+(\w+)", text, re.M)
        if imports != ["Foundation"]:
            problems.append(f"{path_name} imports {imports}, want only Foundation")
        code = "\n".join(line.split("//")[0] for line in text.splitlines())
        if NON_INTEGER.search(code):
            problems.append(f"{path_name} uses a non-integer type: {NON_INTEGER.search(code).group(0)}")
        if NONDETERMINISTIC.search(code):
            problems.append(f"{path_name} uses something non-deterministic: {NONDETERMINISTIC.search(code).group(0)}")
        for line in text.splitlines():
            if re.match(r"\s*(final )?class ", line):
                problems.append(f"{path_name} declares a class: {line.strip()}")
    for symbol in ENGINE_SYMBOLS:
        if symbol not in engine_text:
            problems.append(f"engine lacks {symbol}")
    engine_lines = {line.strip() for line in engine_text.splitlines()}
    for formula in ENGINE_FORMULAS:
        if not any(formula in line for line in engine_lines):
            problems.append(f"engine formula differs from the audit's: {formula}")

    # the decision
    first = decision_text.splitlines()[0] if decision_text else ""
    if first != HEADING:
        problems.append("decision heading differs")
    for mention in DECISION_MENTIONS:
        if mention not in decision_text:
            problems.append(f"decision does not mention {mention}")
    audit_section = md_section(decision_text, "舊版功能與外部專案查核")
    for mention in AUDIT_SECTION_MENTIONS:
        if mention not in audit_section:
            problems.append(f"decision's 查核 section does not name {mention}")
    md_lines = [line.strip() for line in decision_text.splitlines()]
    md_case_lines = [line for line in md_lines if re.match(r"C\d\d (frame|guard|privacy) ", line)]
    expected = [case["expected"] for case in spec["cases"]]
    if md_case_lines != expected:
        missing = [line for line in expected if line not in md_case_lines]
        extra = [line for line in md_case_lines if line not in expected]
        problems.append(f"decision's standard lines differ (missing {len(missing)}, extra {len(extra)})")
    rows = {
        m.group(1): (num(m.group(2)), m.group(3), m.group(4))
        for m in re.finditer(r"^\| `([\w.]+)` \| ([\d_]+) \| (\w+) \| (\w+) \|", decision_text, re.M)
    }
    for tid, (value, unit, source) in CANON_THRESHOLDS.items():
        if rows.get(tid) != (lets.get(tid), unit, source):
            problems.append(f"decision's row for {tid} is {rows.get(tid)}, want {(lets.get(tid), unit, source)}")
    for device, (value, source) in CANON_RED_LINES.items():
        got = red.get(device, (None, None))
        if rows.get(f"redLine.{device}") != (got[0], "MiB", got[1]):
            problems.append(f"decision's row for redLine.{device} is {rows.get(f'redLine.{device}')}")
    pending = md_section(decision_text, "待定")
    if not pending:
        problems.append("decision has no 待定 section")
    for pid in pending_ids(spec):
        if f"`{pid}`" not in pending:
            problems.append(f"decision's 待定 section lacks {pid}")
    for pid in pending_ids(spec):
        if pid not in PENDING_NOTES:
            problems.append(f"pending {pid} has no note in this audit")
    if len(pending_ids(spec)) != len(PENDING_NOTES):
        problems.append(f"pending items: {len(pending_ids(spec))}, want {len(PENDING_NOTES)}")
    return problems, lines


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def check():
    return check_texts(read(SPEC_PATH), read(ENGINE_PATH), read(DECISION_PATH))


# ---------------------------------------------------------------- selftest

TAMPERS = [
    ("spec", "budget60HzUs = 16_667", "budget60HzUs = 16_666"),
    ("spec", "budget120HzUs = 8_333", "budget120HzUs = 8_334"),
    ("spec", "smoothP95Permille = 1_050", "smoothP95Permille = 1_100"),
    ("spec", "smoothMaxUs = 50_000", "smoothMaxUs = 60_000"),
    ("spec", "minorJankP95Permille = 1_350", "minorJankP95Permille = 1_400"),
    ("spec", "hitchFrameUs = 100_000", "hitchFrameUs = 99_000"),
    ("spec", "hangFrameUs = 250_000", "hangFrameUs = 200_000"),
    ("spec", "recoveryCooldownSec = 45", "recoveryCooldownSec = 30"),
    ("spec", "escalationDelaySec = 0", "escalationDelaySec = 5"),
    ("spec", "windowCapacity = 240", "windowCapacity = 120"),
    ("spec", "memoryTier1Permille = 800", "memoryTier1Permille = 850"),
    ("spec", "memoryTier2Permille = 900", "memoryTier2Permille = 950"),
    ("spec", "hitchTier1Count = 1", "hitchTier1Count = 2"),
    ("spec", "hitchTier2Count = 3", "hitchTier2Count = 4"),
    ("spec", "device: .gb4, redLineMiB: 1_400", "device: .gb4, redLineMiB: 1_500"),
    ("spec", "device: .gb6, redLineMiB: 2_200", "device: .gb6, redLineMiB: 2_000"),
    ("spec", "device: .gb8, redLineMiB: 3_200", "device: .gb8, redLineMiB: 3_000"),
    ("spec", "device: .gb12Plus, redLineMiB: 4_800", "device: .gb12Plus, redLineMiB: 5_000"),
    ("spec", "heat: .serious, requiredTier: .tier2ReduceLodAndShadows", "heat: .serious, requiredTier: .tier1Cap60HzTrimParticles"),
    ("spec", "heat: .critical, requiredTier: .tier3EmergencyLowMemoryBoxMode", "heat: .critical, requiredTier: .tier2ReduceLodAndShadows"),
    ("spec", 'id: "recoveryCooldownSec", value: recoveryCooldownSec, unit: "s", source: .gameDefault', 'id: "recoveryCooldownSec", value: recoveryCooldownSec, unit: "s", source: .publicStandard'),
    ("spec", 'id: "budget60HzUs", value: budget60HzUs, unit: "us", source: .publicStandard', 'id: "budget60HzUs", value: budget60HzUs, unit: "us", source: .gameDefault'),
    ("spec", 'ThermalFrameDiagnosticField(key: "activeTrainCount", allowedWords: [], minimum: 0, maximum: 100_000),\n', ""),
    ("spec", 'ThermalFrameDiagnosticField(key: "currentFps", allowedWords: [], minimum: 0, maximum: 240)', 'ThermalFrameDiagnosticField(key: "currentFps", allowedWords: [], minimum: 0, maximum: 1_000)'),
    ("spec", '        ThermalFrameDiagnosticField(key: "hitchCountInWindow"', '        ThermalFrameDiagnosticField(key: "playerName", allowedWords: [], minimum: 0, maximum: 9),\n        ThermalFrameDiagnosticField(key: "hitchCountInWindow"'),
    ("spec", ".email, .ipAddress, .deviceIdentifier", ".ipAddress, .email, .deviceIdentifier"),
    ("spec", 'frameCapFps: 30, particleKeepPermille: 0', 'frameCapFps: 60, particleKeepPermille: 0'),
    ("spec", "case tier1Cap60HzTrimParticles\n", "case tier1Cap60Hz\n"),
    ("spec", "p95Permille=1000 hitches=0 hangs=0 class=smooth", "p95Permille=1000 hitches=0 hangs=0 class=minorJank"),
    ("spec", "samplesUs: [16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 100_000]", "samplesUs: [16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 99_999]"),
    ("spec", "ThermalFrameGuardTick(sec: 64,", "ThermalFrameGuardTick(sec: 65,"),
    ("spec", "homeSpot:preciseCoordinate", "homeSpot:unlistedKey"),
    ("spec", 'ThermalFrameDiagnosticEntry(key: "contactEmail", value: "player@example.com")', 'ThermalFrameDiagnosticEntry(key: "contactEmail", value: "player example.com")'),
    ("spec", 'ThermalFrameScenario(id: "S12"', 'ThermalFrameScenario(id: "S12x"'),
    ("spec", 'caseIDs: ["C14", "C15", "C16"]', 'caseIDs: ["C14", "C15"]'),
    ("spec", 'caseIDs: ["C01"]', 'caseIDs: ["C99"]'),
    ("spec", '            id: "C02",', '            id: "C01",'),
    ("spec", "memoryMiB: 1_700, hitches: 0),\n                ThermalFrameGuardTick(sec: 110", "memoryMiB: 1_760, hitches: 0),\n                ThermalFrameGuardTick(sec: 110"),
    ("spec", "import Foundation", "import Foundation\nimport UIKit"),
    ("engine", "static func step(", "static func advance("),
    ("engine", "if calmFor >= Registry.recoveryCooldownSec {", "if calmFor > Registry.recoveryCooldownSec {"),
    ("engine", "if maxUs >= Registry.hitchFrameUs ||", "if maxUs > Registry.hitchFrameUs ||"),
    ("engine", "let rank = max(1, (percent * sortedUs.count + 99) / 100)", "let rank = max(1, (percent * sortedUs.count) / 100)"),
    ("engine", "&& tick.hitches == 0", "&& tick.hitches <= 1"),
    ("engine", "    static func percentile(", "    static let scale: Double = 1\n    static func percentile("),
    ("engine", "    static func tokens(", "    static let jitter = Int.random(in: 0...1)\n    static func tokens("),
    ("engine", "enum AppStoreThermalFrameGuardEngine {", "final class Holder {}\nenum AppStoreThermalFrameGuardEngine {"),
    ("decision", HEADING, HEADING.replace("熱節流", "熱管理")),
    ("decision", "舊版功能與外部專案查核", "舊版功能查核"),
    ("decision", "C07 frame hz=120", "C07 frame hz=60"),
    ("decision", "C16 privacy fields=7", "C16 privacy fields=6"),
    ("decision", "| `redLine.gb4` | 1_400 |", "| `redLine.gb4` | 1_500 |"),
    ("decision", "| `recoveryCooldownSec` | 45 |", "| `recoveryCooldownSec` | 30 |"),
    ("decision", "| `hangFrameUs` | 250_000 | us | publicStandard |", "| `hangFrameUs` | 250_000 | us | gameDefault |"),
    ("decision", "`tier.tier3EmergencyLowMemoryBoxMode`：", "tier3："),
    ("decision", "`heat.serious`、", "serious、"),
    ("decision", "1516（雨霧預算）、1518（行人預算）", "1516（雨霧預算）"),
    ("decision", "外部專案：只用", "外部專案：另用 GitHub 專案，並用"),
]


def selftest():
    base = {"spec": read(SPEC_PATH), "engine": read(ENGINE_PATH), "decision": read(DECISION_PATH)}
    problems, _ = check_texts(base["spec"], base["engine"], base["decision"])
    failures = []
    if problems:
        failures.append(f"the untouched files do not pass: {problems[:3]}")
    caught = 0
    for index, (target, old, new) in enumerate(TAMPERS, 1):
        if old not in base[target]:
            failures.append(f"tamper {index} ({target}): text to change not found: {old[:60]!r}")
            continue
        texts = dict(base)
        texts[target] = texts[target].replace(old, new, 1)
        found, _ = check_texts(texts["spec"], texts["engine"], texts["decision"])
        if found:
            caught += 1
        else:
            failures.append(f"tamper {index} ({target}) was not caught: {old[:60]!r}")
    # The pattern helpers on their own.
    c = constants(parse_spec(base["spec"]))
    unit_cases = [
        (sensitive_pattern("player@example.com", c), "email"),
        (sensitive_pattern("@\u0301x", c), "email"),
        (sensitive_pattern("10.0.0.1", c), "ipAddress"),
        (sensitive_pattern("fe80::1", c), "ipAddress"),
        (sensitive_pattern("256.1.1.1", c), None),
        (sensitive_pattern("3f2504e0-4f89-11d3-9a0c-0305e82c3301", c), "deviceIdentifier"),
        (sensitive_pattern("0123456789abcdef0123456789abcdef", c), "deviceIdentifier"),
        (sensitive_pattern("/var/mobile", c), "absolutePath"),
        (sensitive_pattern("~/Documents", c), "absolutePath"),
        (sensitive_pattern("FILE:///x", c), "absolutePath"),
        (sensitive_pattern("C:\\Saves", c), "absolutePath"),
        (sensitive_pattern("-33.865", c), "preciseCoordinate"),
        (sensitive_pattern("25.03", c), None),
        (sensitive_pattern("gb12Plus", c), None),
        (plain_integer("007"), None),
        (plain_integer("0"), 0),
        (plain_integer("\u0661"), None),
    ]
    for index, (got, want) in enumerate(unit_cases, 1):
        if got != want:
            failures.append(f"helper case {index}: {got!r}, want {want!r}")
    return caught, len(TAMPERS), failures


# ---------------------------------------------------------------- main


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="check the contract (default)")
    parser.add_argument("--selftest", action="store_true", help="tamper with copies and require every change to be caught")
    parser.add_argument("--pending", action="store_true", help="list the gameDefault values still to measure on a device")
    parser.add_argument("--lines", action="store_true", help="print the recomputed standard lines")
    args = parser.parse_args(argv)
    status = 0
    if args.selftest:
        caught, total, failures = selftest()
        for failure in failures:
            print(f"FAIL {failure}")
        print(f"selftest: {caught}/{total} tampers caught, {len(failures)} failures")
        status |= 1 if failures or caught != total or total < 36 else 0
    if args.pending:
        spec = parse_spec(read(SPEC_PATH))
        ids = pending_ids(spec)
        values = {t[0]: spec["lets"].get(t[1]) for t in spec["thresholds"]}
        values.update({f"redLine.{d}": v for d, v, _ in spec["red_lines"]})
        values.update({f"heat.{h}": t for h, t, _ in spec["heat_rules"]})
        for pid in ids:
            value = values.get(pid, "")
            print(f"PENDING gameDefault {pid} = {value}: {PENDING_NOTES.get(pid, '')}")
        print(f"pending: {len(ids)} gameDefault values to measure on a device")
    if args.lines:
        _, lines = check()
        for line in lines:
            print(line)
    if args.check or not (args.selftest or args.pending or args.lines):
        problems, lines = check()
        for problem in problems:
            print(f"FAIL {problem}")
        if problems:
            print(f"check: {len(problems)} problems")
            status |= 1
        else:
            print(f"check: OK ({len(lines)} standard lines recomputed and matched, decision 1520)")
    return status


if __name__ == "__main__":
    sys.exit(main())
