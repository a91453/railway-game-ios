#!/usr/bin/env python3
"""Decision 1559 (DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC): an independent
audit of the degraded signalling and temporary single-track working contract.

It reads the two Swift files and docs/decisions/1559.md, checks the
constants, the regional sight speeds, the bus activation times, the
withdrawal order and the formulas against its own copy, checks the twelve
scenarios and sixteen cases, recomputes every case with the same whole-number
rules, and compares each line with the Swift `expected` string and with the
decision's `text` block.

  --check      run the audit (exit 1 on any difference)
  --selftest   the audit passes, then each of a list of tamperings fails it
  --pending    list every game default still to be checked

Python standard library only.
"""

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/DegradedSignalSingleTrackSpec.swift"
ENGINE = "Sources/GamePresentation/DegradedSignalSingleTrackEngine.swift"
DOC = "docs/decisions/1559.md"
HEADING = "### 1559. 號誌聯鎖故障降級行車（指導通信／代用閉塞）、複線暫改單線雙向調度與搶修封鎖安全契約（DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC）"

# The audit's own copy: (value, unit, status).
CONSTANTS = {
    "substituteBlockTrackCircuitThreshold": (3, "count", "gameDefault"),
    "substituteBlockFaultMin": (20, "min", "gameDefault"),
    "substituteBlockClearSightM": (400, "m", "gameDefault"),
    "substituteBlockClearSightKmh": (60, "km/h", "gameDefault"),
    "substituteBlockShortSightKmh": (45, "km/h", "gameDefault"),
    "restrictiveSightMarginSec": (60, "s", "gameDefault"),
    "substituteBlockMarginSec": (120, "s", "gameDefault"),
    "maxConvoyCount": (3, "count", "gameDefault"),
    "speedRestrictionOnlyPermille": (700, "permille", "gameDefault"),
    "shortRepairMin": (30, "min", "gameDefault"),
    "permilleDenominator": (1000, "permille", "exactMath"),
    "secondsPerHour": (3600, "s", "exactMath"),
    "minutesPerHour": (60, "min", "exactMath"),
    "metresPerKilometre": (1000, "m", "exactMath"),
    "maximumInputValue": (1000000000, "any", "exactMath"),
}
SIGHT_CAPS = {
    ("taiwan", "conventional"): 25,
    ("hongKong", "metro"): 22,
    ("japan", "conventional"): 25,
    ("japan", "shinkansen"): 30,
    ("finland", "conventional"): 35,
}
BUS_ACTIVATION = {"taiwan": 60, "hongKong": 30, "japan": 45, "finland": 60}
WITHDRAWAL_ORDER = ["local", "priority"]
FORMULAS = ["tokenUniqueness", "traverseSec", "phaseClearSec", "cycleSec", "pairsPerHour", "capacityTph", "busFleet"]
REGIONS = ["taiwan", "hongKong", "japan", "finland"]
PENDING_COUNT = sum(1 for _, _, status in CONSTANTS.values() if status == "gameDefault") + len(SIGHT_CAPS) + len(BUS_ACTIVATION) + 1

# Lines the engine must keep: each formula as the decision states it.
ENGINE_LINES = [
    "ceilDiv(distanceM * C.secondsPerHour, speedKmh * C.metresPerKilometre)",
    "(numerator + denominator - 1) / denominator",
    "let upClear = traverse + (section.upBatch - 1) * section.convoyFollowSec",
    "let downClear = traverse + (section.downBatch - 1) * section.convoyFollowSec",
    "let cycle = upClear + downClear + 2 * section.handoverSec",
    "pairsPerHour: min(section.upBatch, section.downBatch) * C.secondsPerHour / cycle",
    "let capacity = total * request.remainingCapacityPermille / C.permilleDenominator",
    "return ceilDiv(demandPph * cycleMin, C.minutesPerHour * capacity)",
    "if holder != direction { throw DegradedSignalSingleTrackError.opposingTokenConflict(trainID: trainID) }",
    "if state.issuedInBatch >= C.maxConvoyCount { throw DegradedSignalSingleTrackError.convoyLimitReached(trainID: trainID) }",
    "guard state.occupants.isEmpty else { throw DegradedSignalSingleTrackError.sectionOccupied }",
    "if directions.count > 1 { throw DegradedSignalSingleTrackError.opposingHoldersDetected }",
]
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float32|Float64|CGFloat|Decimal|NSNumber)\b")
# The sign is built from its code point so this file carries none of its own.
CURRENCY = re.compile(re.escape(chr(36)) + r"( |\\\(|\"|[0-9][0-9]|[0-9],[0-9]{3}|[0-9]+[kM]\b)")


def ceil_div(a, b):
    return (a + b - 1) // b


# ---------------------------------------------------------------- recompute

def escalate(f):
    c = {k: v[0] for k, v in CONSTANTS.items()}
    if f["usableTracks"] == 0:
        return "fullClosureBusBridge", 0, None, None
    if f["failedTrackCircuits"] == 0 and not f["frozenSwitchAlarm"]:
        mode, cap, margin = "normal", f["lineSpeedKmh"], 0
    elif (f["failedTrackCircuits"] >= c["substituteBlockTrackCircuitThreshold"] or f["expectedFaultMin"] >= c["substituteBlockFaultMin"]) and f["dispatcherConfirmed"]:
        block = c["substituteBlockClearSightKmh"] if f["sightDistanceM"] >= c["substituteBlockClearSightM"] else c["substituteBlockShortSightKmh"]
        mode, cap, margin = "substituteBlock", min(f["lineSpeedKmh"], block), c["substituteBlockMarginSec"]
    else:
        key = (f["region"], f["lineClass"])
        if key not in SIGHT_CAPS:
            raise ValueError("noSightCap %s" % (key,))
        mode, cap, margin = "restrictiveSight", min(f["lineSpeedKmh"], SIGHT_CAPS[key]), c["restrictiveSightMarginSec"]
    run = ceil_div(f["sectionLengthM"] * 3600, cap * 1000)
    return mode, cap, run, margin


def single_track(s):
    m = CONSTANTS["maxConvoyCount"][0]
    for batch in (s["upBatch"], s["downBatch"]):
        if not 1 <= batch <= m:
            raise ValueError("convoyBatchOutOfRange %d" % batch)
    traverse = ceil_div(s["sectionLengthM"] * 3600, s["speedKmh"] * 1000) + s["marginSec"]
    up = traverse + (s["upBatch"] - 1) * s["convoyFollowSec"]
    down = traverse + (s["downBatch"] - 1) * s["convoyFollowSec"]
    cycle = up + down + 2 * s["handoverSec"]
    return traverse, up, down, cycle, min(s["upBatch"], s["downBatch"]) * 3600 // cycle, s["upBatch"] * 3600 // cycle, s["downBatch"] * 3600 // cycle


def run_token(events):
    limit = CONSTANTS["maxConvoyCount"][0]
    holder, issued, inside = None, 0, []
    trace = []
    for kind, train, direction in events:
        if kind == "enter":
            label = "enter %s %s" % (direction, train)
            if train in [t for t, _ in inside]:
                trace.append(label + " rejected=duplicateTrain")
            elif holder is not None and holder != direction:
                trace.append(label + " rejected=opposingTokenConflict")
            elif holder is not None and issued >= limit:
                trace.append(label + " rejected=convoyLimitReached")
            else:
                holder, issued = direction, issued + 1
                inside.append((train, direction))
                trace.append(label + " granted")
        elif kind == "clear":
            label = "clear " + train
            if train not in [t for t, _ in inside]:
                trace.append(label + " rejected=unknownTrain")
            else:
                inside = [(t, d) for t, d in inside if t != train]
                trace.append(label)
        else:
            if holder is None:
                trace.append("handBack rejected=tokenNotHeld")
            elif inside:
                trace.append("handBack rejected=sectionOccupied")
            else:
                holder, issued = None, 0
                trace.append("handBack")
        # The uniqueness invariant, checked after every event.
        if len({d for _, d in inside}) > 1 or len(inside) > issued or issued > limit:
            raise ValueError("token invariant broken")
    return trace, holder, issued, [t for t, _ in inside]


def respond(r):
    c = {k: v[0] for k, v in CONSTANTS.items()}
    total = r["priorityTph"] + r["localTph"]
    left = r["remainingCapacityPermille"]
    if left > 0 and (left >= c["speedRestrictionOnlyPermille"] or r["estimatedRepairMin"] <= c["shortRepairMin"]):
        return "speedRestrictionOnly", None, r["priorityTph"], r["localTph"], 0, 0, None
    if left > 0 and r["hasCrossoverBeforeFault"]:
        capacity = total * left // 1000
        room = capacity
        kept = {}
        for tier in reversed(WITHDRAWAL_ORDER):
            take = min(r[tier + "Tph"], room)
            kept[tier] = take
            room -= take
        return "shortTurn", capacity, kept["priority"], kept["local"], total - kept["priority"] - kept["local"], 0, None
    buses = ceil_div(r["affectedDemandPph"] * r["busCycleMin"], 60 * r["busCapacity"])
    return "busBridge", None, 0, 0, total, buses, BUS_ACTIVATION[r["region"]]


def format_case(case):
    cid, kind, data = case["id"], case["kind"], case["data"]
    if kind == "escalation":
        mode, cap, run, margin = escalate(data)
        run_s = "-" if run is None else "%ds" % run
        margin_s = "-" if margin is None else "%ds" % margin
        traverse_s = "closed" if run is None else "%ds" % (run + margin)
        return "%s escalation region=%s line=%s mode=%s cap=%dkm/h run=%s margin=%s traverse=%s" % (cid, data["region"], data["lineClass"], mode, cap, run_s, margin_s, traverse_s)
    if kind == "singleTrack":
        t, up, down, cycle, pairs, uph, dph = single_track(data)
        return "%s singleTrack length=%dm speed=%dkm/h up=%d down=%d traverse=%ds upClear=%ds downClear=%ds handover=%ds cycle=%ds pairsPerHour=%d upPerHour=%d downPerHour=%d" % (
            cid, data["sectionLengthM"], data["speedKmh"], data["upBatch"], data["downBatch"], t, up, down, data["handoverSec"], cycle, pairs, uph, dph)
    if kind == "token":
        trace, holder, issued, inside = run_token(data)
        return "%s token max=%d trace=[%s] final=holder:%s issued:%d occupants:[%s]" % (cid, CONSTANTS["maxConvoyCount"][0], "; ".join(trace), holder or "none", issued, ",".join(inside))
    decision, capacity, kp, kl, withdrawn, buses, activation = respond(data)
    return "%s response region=%s decision=%s capacity=%d‰ repair=%dmin capacityTph=%s kept=priority:%d local:%d withdrawn=%d buses=%d activation=%s" % (
        cid, data["region"], decision, data["remainingCapacityPermille"], data["estimatedRepairMin"], "-" if capacity is None else str(capacity), kp, kl, withdrawn, buses, "-" if activation is None else "%dmin" % activation)


# ---------------------------------------------------------------- parsing

def parse_value(raw):
    if raw in ("true", "false"):
        return raw == "true"
    if raw.startswith("."):
        return raw[1:]
    return int(raw.replace("_", ""))


def parse_spec(spec):
    errors = []
    block = re.search(r"enum DegradedSignalSingleTrackConstants \{(.*?)\n\}", spec, re.S)
    enum_values = {} if not block else {n: int(v.replace("_", "")) for n, v in re.findall(r"static let (\w+) = ([\d_]+)", block.group(1))}
    rows = {}
    for n, v, u, s in re.findall(r'DegradedSignalContractConstant\(name: "(\w+)", value: ([\d_]+), unit: "([^"]*)", status: \.(\w+),', spec):
        if n in rows:
            errors.append("constant %s listed twice" % n)
        rows[n] = (int(v.replace("_", "")), u, s)
    caps = {}
    for region, line, kmh, status in re.findall(r"DegradedSignalSightCap\(region: \.(\w+), lineClass: \.(\w+), kmh: (\d+), status: \.(\w+),", spec):
        caps[(region, line)] = int(kmh)
        if status != "gameDefault":
            errors.append("sight cap %s/%s is %s, not gameDefault" % (region, line, status))
    buses = {}
    for region, minutes, status in re.findall(r"DegradedSignalBusActivation\(region: \.(\w+), minutes: (\d+), status: \.(\w+),", spec):
        buses[region] = int(minutes)
        if status != "gameDefault":
            errors.append("bus activation %s is %s, not gameDefault" % (region, status))
    order = re.search(r"static let withdrawalOrder: \[DegradedSignalServiceTier\] = \[([^\]]*)\]", spec)
    withdrawal = [] if not order else re.findall(r"\.(\w+)", order.group(1))
    formulas = re.findall(r'DegradedSignalFormula\(id: "(\w+)", expression: "[^"]*", status: \.(\w+)\)', spec)
    scenarios = [(sid, region, re.findall(r'"(C\d\d)"', ids)) for sid, region, ids in re.findall(r'DegradedSignalScenario\(id: "(S\d\d)", region: \.(\w+), caseIDs: \[([^\]]*)\],', spec)]
    cases = []
    for cid, sid, kind, body, expected in re.findall(r'DegradedSignalAuditCase\(\s*id: "(C\d\d)", scenarioID: "(S\d\d)",\s*input: \.(\w+)\((.*?)\),\s*expected: "(.*?)"\s*\)', spec, re.S):
        if kind == "token":
            data = [(k, t or None, d or None) for k, t, d in re.findall(r'\.(enter|clear|handBack)(?:\("([\w-]+)"(?:, \.(up|down))?\))?', body)]
        else:
            data = {k: parse_value(v) for k, v in re.findall(r"(\w+): (\.\w+|true|false|[\d_]+)", body)}
        cases.append({"id": cid, "scenario": sid, "kind": kind, "data": data, "expected": expected})
    return enum_values, rows, caps, buses, withdrawal, formulas, scenarios, cases, errors


def doc_block(doc):
    for block in re.findall(r"```text\n(.*?)```", doc, re.S):
        lines = block.strip("\n").split("\n")
        if lines and lines[0].startswith("C01 "):
            return lines
    return []


# ---------------------------------------------------------------- the audit

def audit(texts):
    spec, engine, doc = texts["spec"], texts["engine"], texts["doc"]
    errors = []
    enum_values, rows, caps, buses, withdrawal, formulas, scenarios, cases, parse_errors = parse_spec(spec)
    errors += parse_errors

    # Constants: the enum, the table and the audit's copy agree.
    if set(enum_values) != set(CONSTANTS):
        errors.append("constants enum names differ: %s" % sorted(set(enum_values) ^ set(CONSTANTS)))
    if set(rows) != set(CONSTANTS):
        errors.append("constants table names differ: %s" % sorted(set(rows) ^ set(CONSTANTS)))
    for name, (value, unit, status) in CONSTANTS.items():
        if enum_values.get(name) != value:
            errors.append("constant %s is %s in the enum, %d here" % (name, enum_values.get(name), value))
        if rows.get(name) != (value, unit, status):
            errors.append("constant %s row is %s, expected %s" % (name, rows.get(name), (value, unit, status)))
    if caps != SIGHT_CAPS:
        errors.append("sight caps differ: %s" % caps)
    if buses != BUS_ACTIVATION:
        errors.append("bus activations differ: %s" % buses)
    if withdrawal != WITHDRAWAL_ORDER:
        errors.append("withdrawal order differs: %s" % withdrawal)
    if [f for f, _ in formulas] != FORMULAS or any(s != "exactMath" for _, s in formulas):
        errors.append("formulas differ: %s" % formulas)

    # Scenarios and cases.
    if [s for s, _, _ in scenarios] != ["S%02d" % i for i in range(1, 13)]:
        errors.append("scenarios are not S01 ... S12: %s" % [s for s, _, _ in scenarios])
    if [c["id"] for c in cases] != ["C%02d" % i for i in range(1, 17)]:
        errors.append("cases are not C01 ... C16: %s" % [c["id"] for c in cases])
    listed = sorted(cid for _, _, ids in scenarios for cid in ids)
    if listed != sorted(c["id"] for c in cases):
        errors.append("scenarios list the cases %s" % listed)
    by_scenario = {s: ids for s, _, ids in scenarios}
    for c in cases:
        if c["id"] not in by_scenario.get(c["scenario"], []):
            errors.append("%s is not listed by %s" % (c["id"], c["scenario"]))
    for region in REGIONS:
        if sum(1 for _, r, _ in scenarios if r == region) < 2:
            errors.append("region %s has fewer than two scenarios" % region)
    if {c["kind"] for c in cases} != {"escalation", "singleTrack", "token", "response"}:
        errors.append("case kinds are %s" % sorted({c["kind"] for c in cases}))

    # Recompute, then compare with Swift and with the decision.
    computed = []
    for c in cases:
        try:
            line = format_case(c)
        except (KeyError, ValueError, ZeroDivisionError) as error:
            errors.append("%s does not compute: %r" % (c["id"], error))
            continue
        computed.append(line)
        if line != c["expected"]:
            errors.append("%s Swift expects\n  %s\nrecomputed\n  %s" % (c["id"], c["expected"], line))
    block = doc_block(doc)
    if block != computed:
        errors.append("the decision's text block differs from the recomputed lines")
    modes = {re.search(r"mode=(\w+)", line).group(1) for line in computed if " escalation " in line}
    if modes != {"restrictiveSight", "substituteBlock", "fullClosureBusBridge"}:
        errors.append("escalation cases pin the modes %s" % sorted(modes))
    decisions = {re.search(r"decision=(\w+)", line).group(1) for line in computed if " response " in line}
    if decisions != {"speedRestrictionOnly", "shortTurn", "busBridge"}:
        errors.append("response cases pin the decisions %s" % sorted(decisions))
    rejections = set(re.findall(r"rejected=(\w+)", " ".join(computed)))
    for needed in ("opposingTokenConflict", "convoyLimitReached", "sectionOccupied", "unknownTrain"):
        if needed not in rejections:
            errors.append("no token case rejects %s" % needed)

    # The decision: heading, tables and the pending count.
    if not doc.startswith(HEADING + "\n"):
        errors.append("the decision does not open with its heading")
    doc_constants = {n: (int(v), u, s) for n, v, u, s in re.findall(r"^\| `(\w+)` \| (\d+) \| (\S+) \| (exactMath|gameDefault) \|", doc, re.M)}
    if doc_constants != CONSTANTS:
        errors.append("the decision's constants table differs: %s" % sorted(set(doc_constants.items()) ^ set(CONSTANTS.items())))
    doc_caps = {(r, l): int(k) for r, l, k in re.findall(r"^\| (taiwan|hongKong|japan|finland) \| (conventional|metro|shinkansen) \| (\d+) \| gameDefault \|", doc, re.M)}
    if doc_caps != SIGHT_CAPS:
        errors.append("the decision's sight speed table differs: %s" % doc_caps)
    doc_buses = {r: int(m) for r, m in re.findall(r"^\| (taiwan|hongKong|japan|finland) \| (\d+) \| gameDefault \|", doc, re.M)}
    if doc_buses != BUS_ACTIVATION:
        errors.append("the decision's bus activation table differs: %s" % doc_buses)
    count = re.search(r"`--pending` 共列 (\d+) 項", doc)
    if not count or int(count.group(1)) != PENDING_COUNT:
        errors.append("the decision's pending count is not %d" % PENDING_COUNT)

    # The Swift files: Foundation only, whole numbers only, no currency, the formulas kept.
    for name, text in (("spec", spec), ("engine", engine)):
        imports = re.findall(r"^import (\w+)", text, re.M)
        if imports != ["Foundation"]:
            errors.append("%s imports %s" % (name, imports))
        code = "\n".join(line for line in text.split("\n") if not line.strip().startswith("//"))
        if FLOAT_TYPES.search(code):
            errors.append("%s uses a floating-point type" % name)
        if CURRENCY.search(text):
            errors.append("%s writes a currency sign" % name)
    for line in ENGINE_LINES:
        if line not in engine:
            errors.append("the engine lost the line: %s" % line)
    return errors


def load():
    return {key: (ROOT / path).read_text(encoding="utf-8") for key, path in (("spec", SPEC), ("engine", ENGINE), ("doc", DOC))}


def pending_items(texts):
    _, rows, caps, buses, withdrawal, _, _, _, _ = parse_spec(texts["spec"])
    items = ["constant.%s = %d %s" % (n, v, u) for n, (v, u, s) in rows.items() if s == "gameDefault"]
    items += ["sightCap.%s.%s = %d km/h" % (r, l, k) for (r, l), k in caps.items()]
    items += ["busActivation.%s = %d min" % (r, m) for r, m in buses.items()]
    items.append("withdrawalOrder = %s" % ">".join(withdrawal))
    return items


def tamperings():
    """(name, file, old, new): each must make the audit fail."""
    return [
        ("enum constant", "spec", "static let maxConvoyCount = 3", "static let maxConvoyCount = 4"),
        ("table constant", "spec", 'name: "shortRepairMin", value: 30,', 'name: "shortRepairMin", value: 31,'),
        ("both constant copies", "spec", "static let substituteBlockFaultMin = 20", "static let substituteBlockFaultMin = 25"),
        ("constant status", "spec", 'name: "secondsPerHour", value: 3_600, unit: "s", status: .exactMath', 'name: "secondsPerHour", value: 3_600, unit: "s", status: .gameDefault'),
        ("sight cap", "spec", "region: .hongKong, lineClass: .metro, kmh: 22", "region: .hongKong, lineClass: .metro, kmh: 25"),
        ("sight cap status", "spec", "lineClass: .shinkansen, kmh: 30, status: .gameDefault", "lineClass: .shinkansen, kmh: 30, status: .exactMath"),
        ("bus activation", "spec", "region: .japan, minutes: 45", "region: .japan, minutes: 40"),
        ("withdrawal order", "spec", "= [.local, .priority]", "= [.priority, .local]"),
        ("formula status", "spec", 'expression: "ceil(affectedDemandPph * busCycleMin / (60 * busCapacity))", status: .exactMath', 'expression: "ceil(affectedDemandPph * busCycleMin / (60 * busCapacity))", status: .gameDefault'),
        ("case input", "spec", "sightDistanceM: 450, sectionLengthM: 5_400)),\n            expected: \"C01", "sightDistanceM: 450, sectionLengthM: 5_500)),\n            expected: \"C01"),
        ("case confirmation", "spec", "dispatcherConfirmed: false, sightDistanceM: 450", "dispatcherConfirmed: true, sightDistanceM: 450"),
        ("case crossover", "spec", "estimatedRepairMin: 90, hasCrossoverBeforeFault: true", "estimatedRepairMin: 90, hasCrossoverBeforeFault: false"),
        ("case token event", "spec", '.enter("A1", .up), .enter("B1", .down)', '.enter("A1", .up), .enter("B1", .up)'),
        ("case batch", "spec", "upBatch: 2, downBatch: 1", "upBatch: 2, downBatch: 2"),
        ("expected line", "spec", "buses=132 activation=45min", "buses=131 activation=45min"),
        ("duplicate case id", "spec", 'id: "C16", scenarioID: "S12"', 'id: "C15", scenarioID: "S12"'),
        ("scenario misses a case", "spec", 'caseIDs: ["C15", "C16"]', 'caseIDs: ["C15"]'),
        ("region with one scenario", "spec", 'id: "S10", region: .finland', 'id: "S10", region: .japan'),
        ("currency in Swift", "spec", 'note: "unit"),', 'note: "' + chr(36) + ' unit"),'),
        ("float in engine", "engine", "static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {", "static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {\n        let ignored: Double = 0; _ = ignored"),
        ("extra import", "engine", "import Foundation", "import Foundation\nimport SwiftUI"),
        ("traverse rounds down", "engine", "(numerator + denominator - 1) / denominator", "numerator / denominator"),
        ("one handover a cycle", "engine", "let cycle = upClear + downClear + 2 * section.handoverSec", "let cycle = upClear + downClear + section.handoverSec"),
        ("opposing check removed", "engine", "if holder != direction { throw DegradedSignalSingleTrackError.opposingTokenConflict(trainID: trainID) }", ""),
        ("convoy check removed", "engine", "if state.issuedInBatch >= C.maxConvoyCount { throw DegradedSignalSingleTrackError.convoyLimitReached(trainID: trainID) }", ""),
        ("bus fleet rounds down", "engine", "return ceilDiv(demandPph * cycleMin, C.minutesPerHour * capacity)", "return demandPph * cycleMin / (C.minutesPerHour * capacity)"),
        ("doc heading", "doc", "### 1559. 號誌聯鎖故障降級行車", "### 1559. 號誌故障降級行車"),
        ("doc text line", "doc", "C13 singleTrack length=6000m", "C13 singleTrack length=6001m"),
        ("doc constant", "doc", "| `maxConvoyCount` | 3 |", "| `maxConvoyCount` | 4 |"),
        ("doc sight cap", "doc", "| finland | conventional | 35 |", "| finland | conventional | 40 |"),
        ("doc bus activation", "doc", "| hongKong | 30 | gameDefault |", "| hongKong | 20 | gameDefault |"),
        ("doc pending count", "doc", "`--pending` 共列 %d 項" % PENDING_COUNT, "`--pending` 共列 %d 項" % (PENDING_COUNT + 1)),
    ]


def selftest():
    texts = load()
    base = audit(texts)
    if base:
        print("selftest: the untouched files fail the audit:\n" + "\n".join(base))
        return 1
    missed = []
    for name, key, old, new in tamperings():
        if old not in texts[key]:
            missed.append("%s: the text to tamper with is gone" % name)
            continue
        changed = dict(texts)
        changed[key] = texts[key].replace(old, new, 1)
        if not audit(changed):
            missed.append("%s: not caught" % name)
    # The recomputation itself: the uniqueness invariant must hold on every token case,
    # and a hand-made opposing entry must be refused.
    trace, _, _, _ = run_token([("enter", "X1", "up"), ("enter", "Y1", "down")])
    if trace[-1] != "enter down Y1 rejected=opposingTokenConflict":
        missed.append("the Python token run admits an opposing train")
    if ceil_div(10, 5) != 2 or ceil_div(11, 5) != 3 or ceil_div(0, 5) != 0:
        missed.append("ceil_div is wrong")
    if missed:
        print("selftest: FAILED\n" + "\n".join(missed))
        return 1
    print("selftest: OK (%d tamperings all caught)" % len(tamperings()))
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    args = parser.parse_args(argv)
    if not (args.check or args.selftest or args.pending):
        parser.error("give --check, --selftest or --pending")
    status = 0
    if args.check:
        errors = audit(load())
        if errors:
            print("check: FAILED\n" + "\n".join(errors))
            status = 1
        else:
            print("check: OK (%d constants, %d sight speeds, %d bus activations, 12 scenarios, 16 cases recomputed)" % (len(CONSTANTS), len(SIGHT_CAPS), len(BUS_ACTIVATION)))
    if args.selftest:
        status = max(status, selftest())
    if args.pending:
        items = pending_items(load())
        print("pending: %d gameDefault items to check against each operator's rules" % len(items))
        for item in items:
            print("  " + item)
        if len(items) != PENDING_COUNT:
            print("pending: expected %d" % PENDING_COUNT)
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
