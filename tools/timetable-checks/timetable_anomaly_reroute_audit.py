#!/usr/bin/env python3
"""Decision 1521 (TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC) audit.

Reads the two Swift files and the decision directly, then:

  --check     checks the constants, statuses, refund tiers, reputation rules,
              scenarios, cases, the engine's formula lines, that neither Swift
              file uses a floating-point type or imports anything but
              Foundation, the decision's tables, and recomputes the sixteen
              pinned cases with the same integer formulas, comparing each line
              word for word with the Swift `expected` and the decision's
              ```text block;
  --selftest  runs --check on the real files (it must pass) and on many
              tampered copies (each must fail);
  --pending   lists every `gameDefault` value still to be checked against
              each operator's terms.

Python standard library only. Run from anywhere: python3 -I <this file> --check
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/TimetableAnomalyRerouteSpec.swift"
ENGINE = "Sources/GamePresentation/TimetableAnomalyRerouteEngine.swift"
DOC = "docs/decisions/1521.md"
FILES = {"spec": SPEC, "engine": ENGINE, "doc": DOC}

DOC_HEADING = "### 1521. 多區實景時刻表異常偵測、替代轉乘路徑推薦與誤點補償評分契約（TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC）"

# name: (value, unit, status). The contract's pinned values.
PINNED_CONSTANTS = {
    "bunchingHeadwayPermille": (400, "permille", "gameDefault"),
    "bunchingMinimumScheduledHeadwaySec": (180, "s", "gameDefault"),
    "stallWarningSec": (360, "s", "gameDefault"),
    "deadlockRedLineSec": (600, "s", "gameDefault"),
    "warningImpactSec": (300, "s", "gameDefault"),
    "criticalImpactSec": (900, "s", "gameDefault"),
    "warningAnomalyCount": (2, "count", "gameDefault"),
    "criticalAnomalyCount": (3, "count", "gameDefault"),
    "rerouteTriggerDelaySec": (600, "s", "gameDefault"),
    "waitMinuteWeight": (2, "factor", "gameDefault"),
    "transferPenaltyMin": (6, "min", "gameDefault"),
    "fareExcessPenaltyMinPerFullFare": (30, "min", "gameDefault"),
    "maxTransfers": (3, "count", "gameDefault"),
    "maxDurationPermille": (2500, "permille", "gameDefault"),
    "maxPenaltyPerIncident": (25, "points", "gameDefault"),
    "permilleDenominator": (1000, "permille", "exactMath"),
    "maximumInputValue": (1000000000, "any", "exactMath"),
}

# (category, lowerMin, upperMinExclusive or None, refundPermille, base,
#  issuesCertificate, reputationBonusPoints, status)
PINNED_TIERS = [
    ("taiwanIntercity", 30, 60, 500, "wholeFare", False, 3, "gameDefault"),
    ("taiwanIntercity", 60, None, 1000, "wholeFare", False, 6, "gameDefault"),
    ("japanExpress", 120, None, 1000, "expressSurcharge", False, 8, "gameDefault"),
    ("urbanMetro", 20, None, 0, "none", True, 5, "gameDefault"),
    ("finlandRail", 60, 120, 250, "wholeFare", False, 2, "gameDefault"),
    ("finlandRail", 120, None, 500, "wholeFare", False, 4, "gameDefault"),
]

# category: (minutesPerPoint, status)
PINNED_RULES = {
    "taiwanIntercity": (5, "gameDefault"),
    "japanExpress": (10, "gameDefault"),
    "urbanMetro": (2, "gameDefault"),
    "finlandRail": (10, "gameDefault"),
}

CATEGORY_REGIONS = {
    "taiwanIntercity": ["taiwan"],
    "japanExpress": ["japan"],
    "urbanMetro": ["taiwan", "japan", "hongKong"],
    "finlandRail": ["finland"],
}
CURRENCY = {"taiwan": "TWD", "japan": "JPY", "hongKong": "HKD-cent", "finland": "EUR-cent"}

# The engine's formula lines, word for word.
FORMULA_LINES = [
    "observation.scheduledHeadwaySec >= C.bunchingMinimumScheduledHeadwaySec",
    "observation.measuredHeadwaySec * C.permilleDenominator < C.bunchingHeadwayPermille * observation.scheduledHeadwaySec",
    "observation.measuredHeadwaySec * C.permilleDenominator / observation.scheduledHeadwaySec",
    "observation.arrivalSec + observation.minimumTurnaroundSec - observation.nextDepartureSec",
    "observation.feederArrivalSec + observation.minimumWalkSec - (observation.connectingDepartureSec + observation.maximumWaitGraceSec)",
    "!observation.isInStation, observation.stallSec >= C.stallWarningSec",
    "max(0, C.deadlockRedLineSec - observation.stallSec)",
    "redLine || anomalies.count >= C.criticalAnomalyCount || maxImpact >= C.criticalImpactSec",
    "!stalls.isEmpty || anomalies.count >= C.warningAnomalyCount || maxImpact >= C.warningImpactSec",
    "request.isInterrupted || request.delaySec >= C.rerouteTriggerDelaySec",
    "extraFareMinor * C.fareExcessPenaltyMinPerFullFare / originalFareMinor",
    "candidate.inVehicleMin + candidate.waitMin * C.waitMinuteWeight + candidate.transferCount * C.transferPenaltyMin + penalty",
    "if candidate.transferCount > C.maxTransfers { return .transfers }",
    "total * C.permilleDenominator > originalTripMin * C.maxDurationPermille",
    "if lhs.generalizedMinutes != rhs.generalizedMinutes { return lhs.generalizedMinutes < rhs.generalizedMinutes }",
    "if lhs.transferCount != rhs.transferCount { return lhs.transferCount < rhs.transferCount }",
    "return lhs.routeID < rhs.routeID",
    "amountBase * refundPermille / C.permilleDenominator",
    "min(C.maxPenaltyPerIncident, incident.delayMin / rule.minutesPerPoint + (tier?.reputationBonusPoints ?? 0))",
]

DOC_MUST_MENTION = ["exactMath", "gameDefault", "舊版功能與外部專案查核", "TimetableCheckup", "ScheduledTraffic", "1488", "1511"]

FLOAT_TYPES = re.compile(r"\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal|NSDecimalNumber)\b")
NUM = r"(-?[0-9][0-9_]*)"


def number(text):
    return int(text.replace("_", ""))


def read_texts(root=ROOT):
    return {key: (root / path).read_text(encoding="utf-8") for key, path in FILES.items()}


# MARK: - Parsing the Swift spec


def parse_constants(spec):
    match = re.search(r"enum TimetableAnomalyRerouteConstants \{(.*?)\n\}\n", spec, re.S)
    if not match:
        return None
    return {name: number(value) for name, value in re.findall(r"static let (\w+) = " + NUM, match.group(1))}


def parse_constant_table(spec):
    rows = re.findall(r'TimetableAnomalyContractConstant\(name: "(\w+)", value: C\.(\w+), unit: "([^"]*)", status: \.(\w+),', spec)
    return [{"name": n, "ref": r, "unit": u, "status": s} for n, r, u, s in rows]


def parse_tiers(spec):
    pattern = (r"TimetableRefundTier\(category: \.(\w+), lowerMin: " + NUM + r", upperMinExclusive: (nil|[0-9_]+), "
               r"refundPermille: " + NUM + r", base: \.(\w+), issuesCertificate: (true|false), reputationBonusPoints: " + NUM +
               r", status: \.(\w+),")
    tiers = []
    for category, lower, upper, permille, base, certificate, bonus, status in re.findall(pattern, spec):
        tiers.append((category, number(lower), None if upper == "nil" else number(upper), number(permille), base,
                      certificate == "true", number(bonus), status))
    return tiers


def parse_rules(spec):
    rows = re.findall(r"TimetableReputationRule\(category: \.(\w+), minutesPerPoint: " + NUM + r", status: \.(\w+),", spec)
    return {category: (number(minutes), status) for category, minutes, status in rows}


def parse_scenarios(spec):
    rows = re.findall(r'TimetableAnomalyScenario\(id: "(\w+)", region: \.(\w+), title: "[^"]*", caseIDs: \[([^\]]*)\]\)', spec)
    return [{"id": i, "region": r, "caseIDs": re.findall(r'"(\w+)"', ids)} for i, r, ids in rows]


def parse_kwargs(text):
    values = {}
    for key, value in re.findall(r"(\w+): (true|false|-?[0-9][0-9_]*)", text):
        values[key] = value == "true" if value in ("true", "false") else number(value)
    return values


def parse_cases(spec):
    start = spec.find("static let cases: [TimetableAnomalyVerificationCase] = [")
    if start < 0:
        return None
    body = spec[start:]
    blocks = body.split("TimetableAnomalyVerificationCase(\n")[1:]
    cases = []
    for block in blocks:
        head = re.search(r'id: "(\w+)", scenarioID: "(\w+)"', block)
        expected = re.search(r'expected: "(.*)"\n', block)
        if not head or not expected:
            return None
        case = {"id": head.group(1), "scenarioID": head.group(2), "expected": expected.group(1)}
        if "input: .anomaly([" in block:
            case["type"] = "anomaly"
            case["observations"] = [
                {"factory": factory, "subject": subject, **parse_kwargs(args)}
                for factory, subject, args in re.findall(r'\.(bunching|turnaround|transfer|stall)\("([^"]+)", ([^)]*)\)', block)
            ]
        elif "input: .reroute(" in block:
            case["type"] = "reroute"
            header = re.search(r"originalTripMin: " + NUM + r", originalFareMinor: " + NUM + r", delaySec: " + NUM +
                               r", isInterrupted: (true|false)", block)
            if not header:
                return None
            case["originalTripMin"] = number(header.group(1))
            case["originalFareMinor"] = number(header.group(2))
            case["delaySec"] = number(header.group(3))
            case["isInterrupted"] = header.group(4) == "true"
            case["candidates"] = [
                {"routeID": rid, "kind": kind, "inVehicleMin": number(a), "waitMin": number(b), "transferCount": number(c), "extraFareMinor": number(d)}
                for rid, kind, a, b, c, d in re.findall(
                    r'TimetableDetourCandidate\(routeID: "([^"]*)", kind: \.(\w+), inVehicleMin: ' + NUM + r", waitMin: " + NUM +
                    r", transferCount: " + NUM + r", extraFareMinor: " + NUM + r"\)", block)
            ]
        elif "input: .refund(" in block:
            case["type"] = "refund"
            incident = re.search(r"TimetableDelayIncident\(region: \.(\w+), category: \.(\w+), delayMin: " + NUM +
                                 r", wholeFareMinor: " + NUM + r", expressSurchargeMinor: " + NUM + r"\)", block)
            if not incident:
                return None
            case.update(region=incident.group(1), category=incident.group(2), delayMin=number(incident.group(3)),
                        wholeFareMinor=number(incident.group(4)), expressSurchargeMinor=number(incident.group(5)))
        else:
            return None
        cases.append(case)
    return cases


# MARK: - The same integer formulas


class AuditError(Exception):
    pass


def in_range(value, k, field):
    if value < 0 or value > k["maximumInputValue"]:
        raise AuditError(f"{field} out of range")


def detect(o, k):
    for key, value in o.items():
        if isinstance(value, int) and not isinstance(value, bool):
            in_range(value, k, key)
    f = o["factory"]
    if f == "bunching":
        scheduled, measured = o["scheduledHeadwaySec"], o["measuredHeadwaySec"]
        if scheduled < k["bunchingMinimumScheduledHeadwaySec"]:
            return None
        if not measured * k["permilleDenominator"] < k["bunchingHeadwayPermille"] * scheduled:
            return None
        return {"kind": "headwayBunching", "subject": o["subject"], "impact": scheduled - measured,
                "headway": measured * k["permilleDenominator"] // scheduled, "lead": None}
    if f == "turnaround":
        shortfall = o["arrivalSec"] + o["minimumTurnaroundSec"] - o["nextDepartureSec"]
        if shortfall <= 0:
            return None
        return {"kind": "terminalTurnaroundShortfall", "subject": o["subject"], "impact": shortfall, "headway": None, "lead": None}
    if f == "transfer":
        missed = o["feederArrivalSec"] + o["minimumWalkSec"] - (o["connectingDepartureSec"] + o["maximumWaitGraceSec"])
        if missed <= 0:
            return None
        return {"kind": "missedTransferCascade", "subject": o["subject"], "impact": missed, "headway": None, "lead": None}
    if f == "stall":
        if o["isInStation"] or o["stallSec"] < k["stallWarningSec"]:
            return None
        return {"kind": "prolongedSectionStall", "subject": o["subject"], "impact": o["stallSec"], "headway": None,
                "lead": max(0, k["deadlockRedLineSec"] - o["stallSec"])}
    raise AuditError(f"unknown observation {f}")


def severity(found, k):
    if not found:
        return "normal"
    max_impact = max(a["impact"] for a in found)
    stalls = [a for a in found if a["kind"] == "prolongedSectionStall"]
    red_line = any(a["impact"] >= k["deadlockRedLineSec"] for a in stalls)
    if red_line or len(found) >= k["criticalAnomalyCount"] or max_impact >= k["criticalImpactSec"]:
        return "critical"
    if stalls or len(found) >= k["warningAnomalyCount"] or max_impact >= k["warningImpactSec"]:
        return "warning"
    return "advisory"


def rank(case, k):
    for field in ("originalTripMin", "originalFareMinor", "delaySec"):
        in_range(case[field], k, field)
    if case["originalTripMin"] <= 0 or case["originalFareMinor"] <= 0:
        raise AuditError("non-positive original")
    seen = set()
    for c in case["candidates"]:
        if not re.fullmatch(r"[a-z0-9-]+", c["routeID"]) or c["routeID"] in seen:
            raise AuditError(f"bad route id {c['routeID']!r}")
        seen.add(c["routeID"])
        for field in ("inVehicleMin", "waitMin", "transferCount", "extraFareMinor"):
            in_range(c[field], k, field)
    if not (case["isInterrupted"] or case["delaySec"] >= k["rerouteTriggerDelaySec"]):
        return "notTriggered", [], []
    ranked, unviable = [], []
    for c in case["candidates"]:
        if c["transferCount"] > k["maxTransfers"]:
            unviable.append((c["routeID"], "transfers"))
            continue
        if (c["inVehicleMin"] + c["waitMin"]) * k["permilleDenominator"] > case["originalTripMin"] * k["maxDurationPermille"]:
            unviable.append((c["routeID"], "duration"))
            continue
        penalty = c["extraFareMinor"] * k["fareExcessPenaltyMinPerFullFare"] // case["originalFareMinor"]
        gen = c["inVehicleMin"] + c["waitMin"] * k["waitMinuteWeight"] + c["transferCount"] * k["transferPenaltyMin"] + penalty
        ranked.append((gen, c["transferCount"], c["routeID"]))
    ranked.sort()
    return ("recommend" if ranked else "holdAndWaitOriginal"), ranked, unviable


def compensate(case, k, tiers, rules):
    for field in ("delayMin", "wholeFareMinor", "expressSurchargeMinor"):
        in_range(case[field], k, field)
    if case["region"] not in CATEGORY_REGIONS.get(case["category"], []):
        raise AuditError("region and category do not match")
    rule = rules.get(case["category"])
    if not rule or rule[0] <= 0:
        raise AuditError("no reputation rule")
    matching = [t for t in tiers if t[0] == case["category"] and case["delayMin"] >= t[1] and (t[2] is None or case["delayMin"] < t[2])]
    if len(matching) > 1:
        raise AuditError("overlapping tiers")
    tier = matching[0] if matching else None
    base = tier[4] if tier else "none"
    permille = tier[3] if tier else 0
    amount_base = {"none": 0, "wholeFare": case["wholeFareMinor"], "expressSurcharge": case["expressSurchargeMinor"]}[base]
    amount = amount_base * permille // k["permilleDenominator"]
    points = min(k["maxPenaltyPerIncident"], case["delayMin"] // rule[0] + (tier[6] if tier else 0))
    return permille, base, amount, bool(tier and tier[5]), points


def compute_line(case, k, tiers, rules):
    cid = case["id"]
    if case["type"] == "anomaly":
        found = [a for a in (detect(o, k) for o in case["observations"]) if a]
        items = []
        for a in found:
            text = f"{a['kind']} {a['subject']}"
            if a["headway"] is not None:
                text += f" headway={a['headway']}‰"
            text += f" impact={a['impact']}s"
            if a["lead"] is not None:
                text += f" lead={a['lead']}s"
            items.append(text)
        max_impact = max((a["impact"] for a in found), default=0)
        return f"{cid} anomaly severity={severity(found, k)} count={len(found)} maxImpact={max_impact}s [{'; '.join(items)}]"
    if case["type"] == "reroute":
        decision, ranked, unviable = rank(case, k)
        text = f"{cid} reroute delay={case['delaySec']}s interrupted={'yes' if case['isInterrupted'] else 'no'}"
        if decision == "recommend":
            gen, transfers, rid = ranked[0]
            text += f" decision=recommend route={rid} gen={gen}min transfers={transfers}"
        else:
            text += f" decision={decision}"
        ranked_text = ", ".join(f"{rid}:{gen}" for gen, _, rid in ranked)
        unviable_text = ", ".join(f"{rid}:{reason}" for rid, reason in unviable)
        return text + f" ranked=[{ranked_text}] unviable=[{unviable_text}]"
    permille, base, amount, certificate, points = compensate(case, k, tiers, rules)
    return (f"{cid} refund region={case['region']} category={case['category']} delay={case['delayMin']}min "
            f"tier={permille}‰ base={base} amount={amount} {CURRENCY[case['region']]} "
            f"certificate={'yes' if certificate else 'no'} reputation=-{points}")


# MARK: - Check


def pending_items():
    items = [(f"constant {name}", f"{value} {unit}") for name, (value, unit, status) in PINNED_CONSTANTS.items() if status == "gameDefault"]
    for category, lower, upper, permille, base, certificate, bonus, status in PINNED_TIERS:
        if status == "gameDefault":
            band = f"{lower}..<{upper}" if upper is not None else f">={lower}"
            items.append((f"refund tier {category} {band} min",
                          f"{permille} permille of {base}, certificate={'yes' if certificate else 'no'}, bonus={bonus}"))
    for category, (minutes, status) in PINNED_RULES.items():
        if status == "gameDefault":
            items.append((f"reputation {category}", f"1 point per {minutes} min, cap {PINNED_CONSTANTS['maxPenaltyPerIncident'][0]}"))
    return items


def check(texts):
    errors = []
    spec, engine, doc = texts["spec"], texts["engine"], texts["doc"]

    # Both Swift files: Foundation only, whole numbers only.
    for key in ("spec", "engine"):
        imports = re.findall(r"^\s*(?:@\w+\s+)?import\s+(\w+)", texts[key], re.M)
        if imports != ["Foundation"]:
            errors.append(f"{FILES[key]}: imports {imports}, want only Foundation")
        for match in FLOAT_TYPES.finditer(texts[key]):
            errors.append(f"{FILES[key]}: floating-point type {match.group(1)}")

    # Constants and their table.
    constants = parse_constants(spec)
    if constants is None:
        return errors + ["spec: no TimetableAnomalyRerouteConstants"]
    pinned_values = {name: value for name, (value, _, _) in PINNED_CONSTANTS.items()}
    if constants != pinned_values:
        for name in sorted(set(constants) | set(pinned_values)):
            if constants.get(name) != pinned_values.get(name):
                errors.append(f"constant {name}: spec {constants.get(name)}, pinned {pinned_values.get(name)}")
    table = parse_constant_table(spec)
    if [row["name"] for row in table] != list(PINNED_CONSTANTS):
        errors.append(f"constants table lists {[row['name'] for row in table]}")
    for row in table:
        pinned = PINNED_CONSTANTS.get(row["name"])
        if row["ref"] != row["name"]:
            errors.append(f"constants table {row['name']} reads C.{row['ref']}")
        if pinned and (row["unit"], row["status"]) != pinned[1:]:
            errors.append(f"constants table {row['name']}: {row['unit']}/{row['status']}, pinned {pinned[1]}/{pinned[2]}")

    tiers = parse_tiers(spec)
    if tiers != PINNED_TIERS:
        errors.append(f"refund tiers differ from the pinned ones: {tiers}")
    rules = parse_rules(spec)
    if rules != PINNED_RULES:
        errors.append(f"reputation rules differ from the pinned ones: {rules}")

    # Scenarios and cases.
    scenarios = parse_scenarios(spec)
    cases = parse_cases(spec)
    if cases is None:
        return errors + ["spec: the cases cannot be read"]
    if [s["id"] for s in scenarios] != [f"S{i:02d}" for i in range(1, 13)]:
        errors.append(f"scenarios are {[s['id'] for s in scenarios]}, want S01..S12")
    for region in CURRENCY:
        if sum(1 for s in scenarios if s["region"] == region) < 2:
            errors.append(f"region {region} has fewer than two scenarios")
    case_ids = [c["id"] for c in cases]
    if case_ids != [f"C{i:02d}" for i in range(1, 17)]:
        errors.append(f"cases are {case_ids}, want C01..C16")
    if sorted(cid for s in scenarios for cid in s["caseIDs"]) != sorted(case_ids) or len(set(case_ids)) != len(case_ids):
        errors.append("scenarios do not list every case exactly once")
    by_scenario = {s["id"]: s for s in scenarios}
    for c in cases:
        scenario = by_scenario.get(c["scenarioID"])
        if not scenario or c["id"] not in scenario["caseIDs"]:
            errors.append(f"{c['id']}: scenario {c['scenarioID']} does not list it")
    kinds = {o["factory"] for c in cases if c["type"] == "anomaly" for o in c["observations"]}
    if kinds != {"bunching", "turnaround", "transfer", "stall"}:
        errors.append(f"pinned anomalies cover only {sorted(kinds)}")

    # The engine's formula lines.
    for line in FORMULA_LINES:
        if line not in engine:
            errors.append(f"engine: formula line missing or changed: {line}")

    # Recompute every pinned case.
    computed = []
    for c in cases:
        try:
            line = compute_line(c, constants, tiers, rules)
        except (AuditError, KeyError, ZeroDivisionError) as error:
            errors.append(f"{c['id']}: cannot compute ({error})")
            continue
        computed.append(line)
        if line != c["expected"]:
            errors.append(f"{c['id']}: computed {line!r}, spec expects {c['expected']!r}")

    # The decision.
    if not doc.startswith(DOC_HEADING + "\n"):
        errors.append("decision: first line is not the decision heading")
    for word in DOC_MUST_MENTION:
        if word not in doc:
            errors.append(f"decision: does not mention {word}")
    blocks = re.findall(r"```text\n(.*?)\n```", doc, re.S)
    if len(blocks) != 1:
        errors.append(f"decision: {len(blocks)} text blocks, want 1")
    else:
        doc_lines = blocks[0].split("\n")
        if doc_lines != [c["expected"] for c in cases]:
            errors.append("decision: the text block differs from the spec's expected lines")
        if doc_lines != computed:
            errors.append("decision: the text block differs from the recomputed lines")
    doc_constants = {name: (int(value), unit, status) for name, value, unit, status in
                     re.findall(r"^\| `(\w+)` \| (\d+) \| (\w+) \| (exactMath|gameDefault) \|", doc, re.M)}
    if doc_constants != PINNED_CONSTANTS:
        errors.append("decision: the constants table differs from the pinned constants")
    doc_tiers = [(cat, int(lo), None if up == "-" else int(up), int(pm), base, cert == "yes", int(bonus), status)
                 for cat, lo, up, pm, base, cert, bonus, status in re.findall(
                     r"^\| (taiwanIntercity|japanExpress|urbanMetro|finlandRail) \| (\d+) \| (\d+|-) \| (\d+) \| (\w+) \| (yes|no) \| (\d+) \| (\w+) \|",
                     doc, re.M)]
    if doc_tiers != PINNED_TIERS:
        errors.append("decision: the refund tier table differs from the pinned tiers")
    if f"共 {len(pending_items())} 項" not in doc:
        errors.append(f"decision: does not give the pending count ({len(pending_items())})")
    if f"{len(MUTATIONS)} 種竄改" not in doc:
        errors.append(f"decision: does not give the selftest's tamper count ({len(MUTATIONS)})")
    return errors


# MARK: - Selftest

# (label, file, old, new): each must make --check fail.
MUTATIONS = [
    ("bunching threshold", "spec", "static let bunchingHeadwayPermille = 400", "static let bunchingHeadwayPermille = 401"),
    ("bunching minimum headway", "spec", "static let bunchingMinimumScheduledHeadwaySec = 180", "static let bunchingMinimumScheduledHeadwaySec = 240"),
    ("stall warning", "spec", "static let stallWarningSec = 360", "static let stallWarningSec = 361"),
    ("red line", "spec", "static let deadlockRedLineSec = 600", "static let deadlockRedLineSec = 601"),
    ("warning impact", "spec", "static let warningImpactSec = 300", "static let warningImpactSec = 310"),
    ("critical impact", "spec", "static let criticalImpactSec = 900", "static let criticalImpactSec = 600"),
    ("warning count", "spec", "static let warningAnomalyCount = 2", "static let warningAnomalyCount = 1"),
    ("critical count", "spec", "static let criticalAnomalyCount = 3", "static let criticalAnomalyCount = 4"),
    ("reroute trigger", "spec", "static let rerouteTriggerDelaySec = 600", "static let rerouteTriggerDelaySec = 601"),
    ("wait weight", "spec", "static let waitMinuteWeight = 2", "static let waitMinuteWeight = 3"),
    ("transfer penalty", "spec", "static let transferPenaltyMin = 6", "static let transferPenaltyMin = 5"),
    ("fare penalty", "spec", "static let fareExcessPenaltyMinPerFullFare = 30", "static let fareExcessPenaltyMinPerFullFare = 20"),
    ("max transfers", "spec", "static let maxTransfers = 3", "static let maxTransfers = 4"),
    ("max duration", "spec", "static let maxDurationPermille = 2_500", "static let maxDurationPermille = 2_000"),
    ("reputation cap", "spec", "static let maxPenaltyPerIncident = 25", "static let maxPenaltyPerIncident = 20"),
    ("permille denominator", "spec", "static let permilleDenominator = 1_000", "static let permilleDenominator = 100"),
    ("input ceiling", "spec", "static let maximumInputValue = 1_000_000_000", "static let maximumInputValue = 1_000_000"),
    ("status flipped", "spec", 'value: C.maxTransfers, unit: "count", status: .gameDefault', 'value: C.maxTransfers, unit: "count", status: .exactMath'),
    ("taiwan half refund", "spec", "lowerMin: 30, upperMinExclusive: 60, refundPermille: 500", "lowerMin: 30, upperMinExclusive: 60, refundPermille: 499"),
    ("japan refunds the fare", "spec", "base: .expressSurcharge, issuesCertificate", "base: .wholeFare, issuesCertificate"),
    ("metro without certificate", "spec", "base: .none, issuesCertificate: true", "base: .none, issuesCertificate: false"),
    ("finland band", "spec", "lowerMin: 60, upperMinExclusive: 120, refundPermille: 250", "lowerMin: 61, upperMinExclusive: 120, refundPermille: 250"),
    ("reputation rule", "spec", "category: .taiwanIntercity, minutesPerPoint: 5", "category: .taiwanIntercity, minutesPerPoint: 6"),
    ("case input headway", "spec", "scheduledHeadwaySec: 238, measuredHeadwaySec: 95", "scheduledHeadwaySec: 238, measuredHeadwaySec: 96"),
    ("case input transfers", "spec", "transferCount: 3, extraFareMinor: 520", "transferCount: 4, extraFareMinor: 520"),
    ("case input station", "spec", "stallSec: 900, isInStation: true", "stallSec: 900, isInStation: false"),
    ("expected generalized minutes", "spec", "gen=62min transfers=1 ranked", "gen=61min transfers=1 ranked"),
    ("expected decision", "spec", "C13 reroute delay=7200s interrupted=yes decision=holdAndWaitOriginal", "C13 reroute delay=7200s interrupted=yes decision=notTriggered"),
    ("duplicate case id", "spec", 'id: "C02", scenarioID: "S01"', 'id: "C01", scenarioID: "S01"'),
    ("scenario drops a case", "spec", 'caseIDs: ["C10", "C11"]', 'caseIDs: ["C10"]'),
    ("spec imports GameCore", "spec", "import Foundation", "import GameCore"),
    ("engine uses Double", "engine", "import Foundation\n", "import Foundation\n\nprivate let scale: Double = 1\n"),
    ("tie-break reversed", "engine", "return lhs.routeID < rhs.routeID", "return lhs.routeID > rhs.routeID"),
    ("four transfers allowed", "engine", "if candidate.transferCount > C.maxTransfers { return .transfers }", "if candidate.transferCount >= C.maxTransfers { return .transfers }"),
    ("critical count strict", "engine", "anomalies.count >= C.criticalAnomalyCount", "anomalies.count > C.criticalAnomalyCount"),
    ("doc line", "doc", "amount=747 TWD", "amount=748 TWD"),
    ("doc heading", "doc", "### 1521. ", "### 1520. "),
    ("doc constants table", "doc", "| `maxTransfers` | 3 |", "| `maxTransfers` | 4 |"),
    ("doc tier table", "doc", "| finlandRail | 60 | 120 | 250 |", "| finlandRail | 60 | 120 | 300 |"),
    ("doc audit section", "doc", "舊版功能與外部專案查核", "舊版功能"),
    ("doc pending count", "doc", "共 25 項", "共 24 項"),
]


def selftest(texts):
    failures = []
    baseline = check(texts)
    if baseline:
        failures.append("baseline fails: " + "; ".join(baseline))
    if len(MUTATIONS) < 36:
        failures.append(f"only {len(MUTATIONS)} tampered copies, want at least 36")
    caught = 0
    for label, key, old, new in MUTATIONS:
        if old not in texts[key]:
            failures.append(f"{label}: the text to tamper with is not in {FILES[key]}")
            continue
        tampered = dict(texts)
        tampered[key] = texts[key].replace(old, new, 1)
        if check(tampered):
            caught += 1
        else:
            failures.append(f"{label}: not caught")
    # The formulas on their own: boundaries the cases do not pin.
    k = {name: value for name, (value, _, _) in PINNED_CONSTANTS.items()}
    unit_checks = [
        (detect({"factory": "stall", "subject": "s", "stallSec": 359, "isInStation": False}, k), None),
        (detect({"factory": "bunching", "subject": "b", "scheduledHeadwaySec": 179, "measuredHeadwaySec": 1}, k), None),
        (severity([], k), "normal"),
        (rank({"originalTripMin": 40, "originalFareMinor": 400, "delaySec": 599, "isInterrupted": False, "candidates": []}, k)[0], "notTriggered"),
        (compensate({"region": "taiwan", "category": "taiwanIntercity", "delayMin": 29, "wholeFareMinor": 100, "expressSurchargeMinor": 0}, k, PINNED_TIERS, PINNED_RULES)[0], 0),
        (compensate({"region": "hongKong", "category": "urbanMetro", "delayMin": 600, "wholeFareMinor": 100, "expressSurchargeMinor": 0}, k, PINNED_TIERS, PINNED_RULES)[4], 25),
    ]
    for index, (got, want) in enumerate(unit_checks):
        if got != want:
            failures.append(f"formula check {index}: got {got!r}, want {want!r}")
    try:
        compensate({"region": "hongKong", "category": "taiwanIntercity", "delayMin": 30, "wholeFareMinor": 1, "expressSurchargeMinor": 0}, k, PINNED_TIERS, PINNED_RULES)
        failures.append("a category outside its region was accepted")
    except AuditError:
        pass
    return caught, failures


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true", help="check the spec, engine and decision")
    parser.add_argument("--selftest", action="store_true", help="check the audit catches tampered copies")
    parser.add_argument("--pending", action="store_true", help="list the gameDefault values still to be checked")
    args = parser.parse_args(argv)
    if not (args.check or args.selftest or args.pending):
        parser.print_help()
        return 2
    texts = read_texts()
    status = 0
    if args.check:
        errors = check(texts)
        if errors:
            for error in errors:
                print(f"FAIL {error}")
            status = 1
        else:
            print(f"OK: {len(PINNED_CONSTANTS)} constants, {len(PINNED_TIERS)} refund tiers, {len(PINNED_RULES)} reputation rules, "
                  f"12 scenarios, 16 cases recomputed word for word, {len(FORMULA_LINES)} formula lines")
    if args.selftest:
        caught, failures = selftest(texts)
        if failures:
            for failure in failures:
                print(f"FAIL {failure}")
            status = 1
        else:
            print(f"OK: selftest caught {caught}/{len(MUTATIONS)} tampered copies")
    if args.pending:
        items = pending_items()
        print(f"gameDefault values still to be checked against each operator's terms: {len(items)}")
        for name, value in items:
            print(f"- {name}: {value}")
    return status


if __name__ == "__main__":
    sys.exit(main())
