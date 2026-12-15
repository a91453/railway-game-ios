#!/usr/bin/env python3
"""Decision 1543: audit of the terminus turnaround and crew contract.

Reads, as text and without building anything:

- `Sources/GamePresentation/TerminusTurnaroundCrewSpec.swift` (the
  constants, the assumptions, the twelve situations and the sixteen worked
  cases);
- `Sources/GamePresentation/TerminusTurnaroundCrewEngine.swift` (its
  imports, that it has no floating point, and the formulas it must keep);
- `docs/decisions/1543.md` (its heading, its constant table, the sixteen
  lines, the situations and the sections the decision must have);

then recomputes every worked case with its own copy of the integer rules
and compares the lines word for word with the Swift registry and the
decision.

Usage:
    python3 -I tools/real-timetables/terminus_turnaround_crew_audit.py --check
    python3 -I tools/real-timetables/terminus_turnaround_crew_audit.py --selftest
    python3 -I tools/real-timetables/terminus_turnaround_crew_audit.py --pending
    python3 -I tools/real-timetables/terminus_turnaround_crew_audit.py --lines

Only the Python standard library.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = ROOT / "Sources/GamePresentation/TerminusTurnaroundCrewSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/TerminusTurnaroundCrewEngine.swift"
DECISION = ROOT / "docs/decisions/1543.md"

HEADING = (
    "### 1543. 終點站折返乘務員交班、車內清潔整備與調車入庫週轉契約"
    "（TERMINUS-TURNAROUND-CREW-SPEC）"
)

# name: (value, unit, provenance). The audit's own copy: a value changed in
# the Swift registry alone is a difference, not a new truth.
CONSTANTS = {
    "crewWalkSpeedPermilleMps": (1_250, "permille", "gameDefault"),
    "cabLockSetupSec": (60, "s", "gameDefault"),
    "relayHandoffSec": (30, "s", "gameDefault"),
    "cleaningSkipDelayCapSec": (900, "s", "gameDefault"),
    "pocketShuntSec": (180, "s", "gameDefault"),
    "reserveEntrySec": (420, "s", "gameDefault"),
    "minReserveFormationPermille": (500, "permille", "gameDefault"),
    "permilleScale": (1_000, "permille", "exactMath"),
}
CLASSES = ("urbanCommuter", "traLocal", "traReserved", "limitedExpress")
CLASS_FIELDS = ("CarLengthM", "DeboardClearanceSec", "CabinFullSec", "CabinMinorSec", "MaxContinuousDutySec")
CLASS_VALUES = {
    "urbanCommuter": (20, 30, 60, 0, 10_800),
    "traLocal": (20, 60, 180, 60, 14_400),
    "traReserved": (20, 120, 900, 300, 14_400),
    "limitedExpress": (21, 90, 420, 120, 14_400),
}
for _cls in CLASSES:
    for _field, _value in zip(CLASS_FIELDS, CLASS_VALUES[_cls]):
        CONSTANTS[_cls + _field] = (_value, "m" if _field == "CarLengthM" else "s", "gameDefault")

EXACT_ASSUMPTIONS = {
    "trainLengthM", "crewWalkSec", "sameDriverEndChangeSec", "relaySavingSec", "requiredTurnaroundSec",
    "availableBufferSec", "recoveredSec", "outboundDelaySec", "reserveOutboundDelaySec", "crewDutyCheck",
    "reserveFormationCheck", "permilleScale",
}

FLAGS = (
    "invalidCars", "invalidTime", "invalidCount", "invalidHoldLimit", "noPlatform", "trainLongerThanPlatform",
    "crewDutyLimit", "crewReliefAssigned", "reliefCrewCalled", "noReliefCrew", "crewRelaySwap",
    "minorCleaningSkipped", "cleaningSkipCapExceeded", "faultHold", "holdLimitExceeded", "shuntedToPocket",
    "deadheadToDepot", "reducedFormation", "reserveTooShort", "reserveTooLong",
)
STATUSES = ("onTime", "recovered", "delayedOutbound", "reserveSubstituted", "returnRunCancelled", "rejected")
REGIONS = {"tokyo", "kansai", "taiwan", "helsinki"}
FOCUSES = {"turnaroundBreakdown", "delayCompression", "crewDuty", "platformHold", "inputValidation"}

INPUT_FIELDS = [
    "stockClass", "cars", "platformLengthM", "scheduledTurnaroundSec", "arrivalDelaySec", "endChangePlan",
    "standbyRelayCrew", "crewOnDutySec", "returnRunSec", "reliefCrewEtaSec", "faultHoldSec",
    "platformHoldLimitSec", "pocketSidingFree", "reserveCars",
]

# Formulas the engine must keep, as written there.
ENGINE_FORMULAS = [
    "cars * Spec.profile(for: stockClass).carLengthM",
    "(trainLengthM * Spec.permilleScale + Spec.crewWalkSpeedPermilleMps - 1) / Spec.crewWalkSpeedPermilleMps",
    "crewWalkSec(trainLengthM: trainLengthM) + Spec.cabLockSetupSec",
    "sameDriverEndChangeSec(trainLengthM: trainLengthM) - Spec.relayHandoffSec",
    "deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)",
    "let buffer = input.scheduledTurnaroundSec - input.arrivalDelaySec",
    "input.crewOnDutySec + max(planned, buffer) + input.returnRunSec > profile.maxContinuousDutySec",
    "endChange = eta + Spec.relayHandoffSec",
    "if input.arrivalDelaySec <= Spec.cleaningSkipDelayCapSec {",
    "min(cabinFull, max(profile.cabinEssentialSec, endChange, buffer - deboard))",
    "let ready = required + input.faultHoldSec",
    "hold = max(ready, buffer)",
    "if hold <= input.platformHoldLimitSec {",
    "outbound = max(0, ready - buffer)",
    "return deboard + Spec.pocketShuntSec",
    "return deboard + endChange",
    "input.reserveCars * Spec.permilleScale < input.cars * Spec.minReserveFormationPermille",
    "input.reserveCars * profile.carLengthM > input.platformLengthM",
    "outbound = max(0, deboard + Spec.pocketShuntSec + Spec.reserveEntrySec - buffer)",
    "recoveredSec: base - required",
    "TurnaroundFlag.allCases.filter { flags.contains($0) }",
]

# Phrases the decision must have.
DECISION_PHRASES = [
    "舊版功能與外部專案查核",
    "1497",
    "1499",
    "1515",
    "1536",
    "決策 1488",
    "`TurnaroundPolicy`",
    "exactMath",
    "gameDefault",
    "Python 標準庫",
    "XCTest",
    "`deboardClearanceSec`",
    "`relayHandoffSec`",
    "`crewRelaySwap`",
    "`outboundDelaySec`",
    "`maxTerminusPlatformHoldSec`",
    "`turnbackInPlace`",
    "`shuntToPocketAndDispatchReserve`",
    "`cancelReturnRunWithNotice`",
    "`availableBufferSec`",
    "`requiredTurnaroundSec`",
]


# MARK: - The rules, in Python


def c(name: str) -> int:
    return CONSTANTS[name][0]


def profile(stock_class: str) -> dict:
    values = dict(zip(CLASS_FIELDS, (c(stock_class + f) for f in CLASS_FIELDS)))
    values["Essential"] = values["CabinFullSec"] - values["CabinMinorSec"]
    return values


def ceil_div(a: int, b: int) -> int:
    """Ceiling of a / b for a >= 0, b > 0, written as the Swift engine does."""
    return (a + b - 1) // b


def train_length(cars: int, stock_class: str) -> int:
    return cars * profile(stock_class)["CarLengthM"]


def crew_walk(length: int) -> int:
    return ceil_div(length * c("permilleScale"), c("crewWalkSpeedPermilleMps"))


def same_driver_end_change(length: int) -> int:
    return crew_walk(length) + c("cabLockSetupSec")


def relay_saving(length: int) -> int:
    return same_driver_end_change(length) - c("relayHandoffSec")


def validation(i: dict) -> list:
    flags = []
    if i["cars"] <= 0:
        flags.append("invalidCars")
    times = [i["scheduledTurnaroundSec"], i["crewOnDutySec"], i["returnRunSec"], i["faultHoldSec"],
             i["reliefCrewEtaSec"] if i["reliefCrewEtaSec"] is not None else 0]
    if any(t < 0 for t in times):
        flags.append("invalidTime")
    if i["standbyRelayCrew"] < 0 or i["reserveCars"] < 0:
        flags.append("invalidCount")
    if i["platformHoldLimitSec"] <= 0:
        flags.append("invalidHoldLimit")
    if i["platformLengthM"] <= 0:
        flags.append("noPlatform")
    elif i["cars"] > 0 and train_length(i["cars"], i["stockClass"]) > i["platformLengthM"]:
        flags.append("trainLongerThanPlatform")
    return flags


def ordered(flags: list) -> list:
    return [f for f in FLAGS if f in flags]


def evaluate(i: dict) -> dict:
    invalid = validation(i)
    if invalid:
        return {"status": "rejected", "action": None, "length": 0, "deboard": 0, "endChange": 0, "cabin": 0,
                "required": 0, "buffer": 0, "recovered": 0, "outbound": 0, "hold": 0, "flags": ordered(invalid)}
    p = profile(i["stockClass"])
    length = train_length(i["cars"], i["stockClass"])
    walk = same_driver_end_change(length)
    deboard, full = p["DeboardClearanceSec"], p["CabinFullSec"]
    buffer = i["scheduledTurnaroundSec"] - i["arrivalDelaySec"]
    same = i["endChangePlan"] == "sameDriverWalk"
    flags = []
    end = walk if same else c("relayHandoffSec")
    planned = deboard + max(end, full)
    relayed, crew = not same, True
    if same and i["crewOnDutySec"] + max(planned, buffer) + i["returnRunSec"] > p["MaxContinuousDutySec"]:
        flags.append("crewDutyLimit")
        if i["standbyRelayCrew"] >= 1:
            end, relayed = c("relayHandoffSec"), True
            flags.append("crewReliefAssigned")
        elif i["reliefCrewEtaSec"] is not None:
            end, relayed = i["reliefCrewEtaSec"] + c("relayHandoffSec"), True
            flags.append("reliefCrewCalled")
        else:
            crew = False
            flags.append("noReliefCrew")
    cabin = full
    base = deboard + max(end, cabin)
    measures = False
    if crew:
        if (base > buffer and not relayed and i["standbyRelayCrew"] >= 1
                and deboard + max(c("relayHandoffSec"), cabin) < base):
            end = c("relayHandoffSec")
            flags.append("crewRelaySwap")
            measures = True
        if deboard + max(end, cabin) > buffer and p["CabinMinorSec"] > 0:
            if i["arrivalDelaySec"] <= c("cleaningSkipDelayCapSec"):
                shortened = min(full, max(p["Essential"], end, buffer - deboard))
                if shortened < full:
                    cabin = shortened
                    flags.append("minorCleaningSkipped")
                    measures = True
            else:
                flags.append("cleaningSkipCapExceeded")
    required = deboard + max(end, cabin)
    if i["faultHoldSec"] > 0:
        flags.append("faultHold")
    ready = required + i["faultHoldSec"]

    def clear_platform() -> int:
        if i["pocketSidingFree"]:
            flags.append("shuntedToPocket")
            return deboard + c("pocketShuntSec")
        flags.append("deadheadToDepot")
        return deboard + end

    outbound = 0
    if not crew:
        hold = clear_platform()
        status, action = "returnRunCancelled", "cancelReturnRunWithNotice"
    else:
        hold = max(ready, buffer)
        if hold <= i["platformHoldLimitSec"]:
            action = "turnbackInPlace"
            outbound = max(0, ready - buffer)
            status = "delayedOutbound" if outbound > 0 else ("recovered" if measures else "onTime")
        else:
            flags.append("holdLimitExceeded")
            fits = False
            if i["pocketSidingFree"] and i["reserveCars"] > 0:
                if i["reserveCars"] * c("permilleScale") < i["cars"] * c("minReserveFormationPermille"):
                    flags.append("reserveTooShort")
                elif i["reserveCars"] * p["CarLengthM"] > i["platformLengthM"]:
                    flags.append("reserveTooLong")
                else:
                    fits = True
            hold = clear_platform()
            if fits:
                if i["reserveCars"] < i["cars"]:
                    flags.append("reducedFormation")
                status, action = "reserveSubstituted", "shuntToPocketAndDispatchReserve"
                outbound = max(0, deboard + c("pocketShuntSec") + c("reserveEntrySec") - buffer)
            else:
                status, action = "returnRunCancelled", "cancelReturnRunWithNotice"
    return {"status": status, "action": action, "length": length, "deboard": deboard, "endChange": end,
            "cabin": cabin, "required": required, "buffer": buffer, "recovered": base - required,
            "outbound": outbound, "hold": hold, "flags": ordered(flags)}


def case_line(case_id: str, i: dict) -> str:
    r = evaluate(i)
    return (f"{case_id} status={r['status']} action={r['action'] or '-'} length={r['length']} "
            f"deboard={r['deboard']} endChange={r['endChange']} cabin={r['cabin']} required={r['required']} "
            f"buffer={r['buffer']} recovered={r['recovered']} outbound={r['outbound']} hold={r['hold']} "
            f"flags={','.join(r['flags']) or '-'}")


# MARK: - Parsing


INT = r"-?[0-9][0-9_]*"


def parse_value(raw: str):
    raw = raw.strip()
    if raw == "nil":
        return None
    if raw in ("true", "false"):
        return raw == "true"
    if raw.startswith("."):
        return raw[1:]
    if re.fullmatch(INT, raw):
        return int(raw.replace("_", ""))
    raise ValueError(f"cannot read value {raw!r}")


def parse_static_lets(spec: str) -> dict:
    return {m.group(1): int(m.group(2).replace("_", ""))
            for m in re.finditer(rf"^\s*public static let (\w+) = ({INT})\s*$", spec, re.M)}


def parse_constant_table(spec: str) -> list:
    return re.findall(r'\.init\(name: "(\w+)", value: (\w+), unit: \.(\w+), provenance: \.(\w+)\)', spec)


def parse_assumptions(spec: str) -> list:
    return re.findall(r'\(key: "(\w+)", classification: "(\w+)", note: "([^"]*)"\)', spec)


def parse_scenarios(spec: str) -> list:
    pattern = (r'\.init\(id: "(S\d\d)", region: \.(\w+), titleZh: "([^"]*)", titleEn: "([^"]*)",\s*'
               r'focus: \.(\w+), caseIDs: \[([^\]]*)\]\)')
    return [{"id": m.group(1), "region": m.group(2), "titleZh": m.group(3), "titleEn": m.group(4),
             "focus": m.group(5), "caseIDs": re.findall(r'"(C\d\d)"', m.group(6))}
            for m in re.finditer(pattern, spec)]


def parse_cases(spec: str) -> list:
    pattern = r'id: "(C\d\d)", scenarioID: "(S\d\d)",\s*input: \.init\((.*?)\),\s*expectedLine: "([^"]*)"'
    out = []
    for m in re.finditer(pattern, spec, re.S):
        args = {}
        for arg in re.finditer(r"(\w+): ([^,()]+)", m.group(3)):
            args[arg.group(1)] = parse_value(arg.group(2))
        out.append({"id": m.group(1), "scenario": m.group(2), "input": args, "expected": m.group(4)})
    return out


def parse_decision_table(md: str) -> dict:
    rows = {}
    for m in re.finditer(rf"^\| `(\w+)` \| ({INT}) \| (\w+) \| (exactMath|gameDefault) \|", md, re.M):
        rows[m.group(1)] = (int(m.group(2).replace("_", "")), m.group(3), m.group(4))
    return rows


def parse_decision_lines(md: str) -> list:
    lines, inside = [], False
    for line in md.splitlines():
        if line.startswith("```"):
            inside = not inside
            continue
        if inside and re.match(r"C\d\d ", line):
            lines.append(line)
    return lines


def pending_section(md: str) -> str:
    m = re.search(r"^## \d+\. 待實機微調（--pending）$(.*?)(?=^## |\Z)", md, re.M | re.S)
    return m.group(1) if m else ""


# MARK: - The check


def focus_holds(focus: str, i: dict, r: dict) -> bool:
    """Whether a case exercises the rule its scenario is filed under."""
    rejected = r["status"] == "rejected"
    if focus == "inputValidation":
        return rejected
    if rejected:
        return False
    if focus == "delayCompression":
        return i["arrivalDelaySec"] > 0 and "crewDutyLimit" not in r["flags"] and "holdLimitExceeded" not in r["flags"]
    if focus == "crewDuty":
        return "crewDutyLimit" in r["flags"]
    if focus == "platformHold":
        return "holdLimitExceeded" in r["flags"]
    return focus == "turnaroundBreakdown" and "crewDutyLimit" not in r["flags"] and "holdLimitExceeded" not in r["flags"]


def read_texts() -> dict:
    def read(path: Path) -> str:
        return path.read_text(encoding="utf-8") if path.exists() else ""

    return {"spec": read(SPEC), "engine": read(ENGINE), "md": read(DECISION)}


def swift_problems(name: str, source: str) -> list:
    problems = []
    imports = re.findall(r"^\s*(?:@\w+\s+)?import\s+(\w+)", source, re.M)
    if imports != ["Foundation"]:
        problems.append(f"{name}: imports {imports}, not only Foundation")
    if re.search(r"\b(Double|Float|CGFloat|Float32|Float64|Decimal)\b", source):
        problems.append(f"{name}: has a floating-point type")
    if re.search(r"\b[0-9]+\.[0-9]+\b", re.sub(r"//.*|\"[^\"\n]*\"", "", source)):
        problems.append(f"{name}: has a decimal literal outside comments and strings")
    return problems


def check(texts: dict) -> list:
    problems = []
    spec, engine, md = texts["spec"], texts["engine"], texts["md"]
    problems += swift_problems("spec", spec)
    problems += swift_problems("engine", engine)

    # Constants: the Swift lets, the Swift table and the decision's table.
    lets = parse_static_lets(spec)
    if set(lets) != set(CONSTANTS):
        problems.append(f"spec constants differ: extra {sorted(set(lets) - set(CONSTANTS))}, "
                        f"missing {sorted(set(CONSTANTS) - set(lets))}")
    for name, (value, _, _) in CONSTANTS.items():
        if name in lets and lets[name] != value:
            problems.append(f"spec {name} = {lets[name]}, audit {value}")
    seen = set()
    for name, symbol, unit, provenance in parse_constant_table(spec):
        if name in seen:
            problems.append(f"spec table lists {name} twice")
        seen.add(name)
        if symbol != name:
            problems.append(f"spec table row {name} takes value {symbol}")
        if name not in CONSTANTS:
            problems.append(f"spec table has unknown {name}")
        elif (unit, provenance) != CONSTANTS[name][1:]:
            problems.append(f"spec table {name} is {unit}/{provenance}, audit {CONSTANTS[name][1]}/{CONSTANTS[name][2]}")
    if seen != set(CONSTANTS):
        problems.append(f"spec table misses {sorted(set(CONSTANTS) - seen)}")
    rows = parse_decision_table(md)
    for name, expected in CONSTANTS.items():
        if rows.get(name) != expected:
            problems.append(f"decision table {name} is {rows.get(name)}, audit {expected}")
    for name in set(rows) - set(CONSTANTS):
        problems.append(f"decision table has unknown {name}")

    # Invariants of the values themselves (the Swift ones, as read).
    def let(name):
        return lets.get(name, 0)

    if let("permilleScale") != 1_000:
        problems.append("invariant: permilleScale is not 1000")
    if not let("crewWalkSpeedPermilleMps") > 0:
        problems.append("invariant: walking speed is not positive")
    if not let("relayHandoffSec") < let("cabLockSetupSec"):
        problems.append("invariant: a relay handoff is not quicker than setting up a cab")
    if not 0 < let("minReserveFormationPermille") <= 1_000:
        problems.append("invariant: minReserveFormationPermille outside 1 ... 1000")
    for cls in CLASSES:
        if not 0 <= let(cls + "CabinMinorSec") <= let(cls + "CabinFullSec"):
            problems.append(f"invariant: {cls} minor cleaning outside 0 ... full")
        if let(cls + "CarLengthM") <= 0 or let(cls + "DeboardClearanceSec") <= 0:
            problems.append(f"invariant: {cls} car length or clearance not positive")
    if let("urbanCommuterCabinFullSec") != 60:
        problems.append("invariant: the commuter turnaround clean is not 60 s")
    if not (let("urbanCommuterCabinFullSec") < let("limitedExpressCabinFullSec") < let("traReservedCabinFullSec")):
        problems.append("invariant: cleaning does not grow commuter < limited express < reserved seats")

    # Assumptions: every gameDefault constant and the exactMath formulas.
    assumptions = parse_assumptions(spec)
    keys = [k for k, _, _ in assumptions]
    if len(keys) != len(set(keys)):
        problems.append("pendingAssumptions lists a key twice")
    for key, classification, note in assumptions:
        if classification not in ("gameDefault", "exactMath"):
            problems.append(f"assumption {key} is classified {classification}")
        if not note:
            problems.append(f"assumption {key} has no note")
        if classification == "gameDefault" and CONSTANTS.get(key, (0, "", ""))[2] != "gameDefault":
            problems.append(f"assumption {key} is gameDefault but not a gameDefault constant")
    game_defaults = {n for n, (_, _, p) in CONSTANTS.items() if p == "gameDefault"}
    if {k for k, cl, _ in assumptions if cl == "gameDefault"} != game_defaults:
        problems.append("pendingAssumptions do not list exactly the gameDefault constants")
    if {k for k, cl, _ in assumptions if cl == "exactMath"} != EXACT_ASSUMPTIONS:
        problems.append("pendingAssumptions do not list exactly the exactMath formulas")

    # Scenarios.
    scenarios = parse_scenarios(spec)
    ids = [s["id"] for s in scenarios]
    if ids != [f"S{n:02d}" for n in range(1, 13)]:
        problems.append(f"scenarios are {ids}, not S01..S12")
    if {s["region"] for s in scenarios} != REGIONS:
        problems.append("the scenarios do not cover Tokyo, Kansai, Taiwan and Helsinki")
    if {s["focus"] for s in scenarios} != FOCUSES:
        problems.append("the scenarios do not cover every rule")
    for s in scenarios:
        if not s["caseIDs"]:
            problems.append(f"{s['id']} has no case")
        if not s["titleZh"] or not s["titleEn"]:
            problems.append(f"{s['id']} has an empty title")
        if f"| {s['id']} |" not in md:
            problems.append(f"decision does not list {s['id']}")

    # Cases.
    cases = parse_cases(spec)
    if [x["id"] for x in cases] != [f"C{n:02d}" for n in range(1, 17)]:
        problems.append(f"cases are {[x['id'] for x in cases]}, not C01..C16")
    by_scenario = {s["id"]: s for s in scenarios}
    computed, statuses = [], set()
    for x in cases:
        if list(x["input"]) != INPUT_FIELDS:
            problems.append(f"{x['id']} input fields {list(x['input'])}, not {INPUT_FIELDS}")
            continue
        if x["input"]["stockClass"] not in CLASSES:
            problems.append(f"{x['id']} has unknown class {x['input']['stockClass']}")
            continue
        s = by_scenario.get(x["scenario"])
        if s is None:
            problems.append(f"{x['id']} names unknown scenario {x['scenario']}")
        elif x["id"] not in s["caseIDs"]:
            problems.append(f"{s['id']} does not list {x['id']}")
        line = case_line(x["id"], x["input"])
        statuses.add(evaluate(x["input"])["status"])
        if s is not None and not focus_holds(s["focus"], x["input"], evaluate(x["input"])):
            problems.append(f"{x['id']} does not exercise its scenario's rule {s['focus']}")
        computed.append(line)
        if line != x["expected"]:
            problems.append(f"{x['id']} swift line differs:\n  swift  {x['expected']}\n  python {line}")
    if cases and statuses != set(STATUSES):
        problems.append(f"the cases reach {sorted(statuses)}, not every status")
    for s in scenarios:
        for cid in s["caseIDs"]:
            if not any(x["id"] == cid and x["scenario"] == s["id"] for x in cases):
                problems.append(f"{s['id']} lists {cid}, which is not its case")

    # The decision.
    first = md.splitlines()[0] if md else ""
    if first != HEADING:
        problems.append("decision heading differs")
    for phrase in DECISION_PHRASES:
        if phrase not in md:
            problems.append(f"decision lacks {phrase!r}")
    md_lines = parse_decision_lines(md)
    if md_lines != computed:
        missing = [line for line in computed if line not in md_lines]
        extra = [line for line in md_lines if line not in computed]
        problems.append(f"decision lines differ: missing {missing}, extra {extra}")
    pending = pending_section(md)
    for name in game_defaults:
        if f"`{name}`" not in pending:
            problems.append(f"decision pending list lacks {name}")

    # The engine's formulas.
    for formula in ENGINE_FORMULAS:
        if formula not in engine:
            problems.append(f"engine lacks formula {formula!r}")
    return problems


# MARK: - Selftest


def sample(**changes) -> dict:
    base = {"stockClass": "urbanCommuter", "cars": 10, "platformLengthM": 220, "scheduledTurnaroundSec": 600,
            "arrivalDelaySec": 0, "endChangePlan": "sameDriverWalk", "standbyRelayCrew": 0, "crewOnDutySec": 0,
            "returnRunSec": 1_800, "reliefCrewEtaSec": None, "faultHoldSec": 0, "platformHoldLimitSec": 1_200,
            "pocketSidingFree": False, "reserveCars": 0}
    base.update(changes)
    return base


def selftest() -> int:
    texts = read_texts()
    failures = []

    def expect(name, cond):
        if not cond:
            failures.append(name)

    # Invariants of the rules (more than fifteen).
    invariants = [
        ("walk is a ceiling", crew_walk(189) == 152 and crew_walk(125) == 100 and crew_walk(1) == 1),
        ("walk of nothing is nothing", crew_walk(0) == 0),
        ("end change adds the cab setup", same_driver_end_change(220) == 236),
        ("relay saving", relay_saving(220) == 206 and relay_saving(0) == 30),
        ("required takes the longer of driver and cabin", evaluate(sample(cars=11))["required"] == 266
         and evaluate(sample(stockClass="traReserved", cars=12, platformLengthM=260, scheduledTurnaroundSec=1_800,
                             platformHoldLimitSec=3_000))["required"] == 1_020),
        ("buffer is exact", evaluate(sample(cars=11, scheduledTurnaroundSec=266))["status"] == "onTime"
         and evaluate(sample(cars=11, scheduledTurnaroundSec=266, arrivalDelaySec=1))["outbound"] == 1),
        ("early arrival widens the buffer", evaluate(sample(scheduledTurnaroundSec=200, arrivalDelaySec=-100))["buffer"] == 300),
        ("relay only when needed", evaluate(sample(cars=11, standbyRelayCrew=1))["flags"] == []),
        ("relay wins the walk", evaluate(sample(cars=11, scheduledTurnaroundSec=360, arrivalDelaySec=150,
                                                standbyRelayCrew=1))["recovered"] == 176),
        ("relay not spent when the clean is longer",
         "crewRelaySwap" not in evaluate(sample(stockClass="traReserved", cars=12, platformLengthM=260,
                                                scheduledTurnaroundSec=1_000, standbyRelayCrew=1))["flags"]),
        ("clean cut only as far as needed",
         evaluate(sample(stockClass="limitedExpress", cars=9, platformLengthM=200, scheduledTurnaroundSec=540,
                         arrivalDelaySec=90))["cabin"] == 360),
        ("clean never below the essential part",
         evaluate(sample(stockClass="limitedExpress", cars=9, platformLengthM=200, scheduledTurnaroundSec=540,
                         arrivalDelaySec=500))["cabin"] == 300),
        ("cleaning cap boundary",
         "minorCleaningSkipped" in evaluate(sample(stockClass="traReserved", cars=8, platformLengthM=200,
                                                   scheduledTurnaroundSec=1_800, arrivalDelaySec=900,
                                                   platformHoldLimitSec=3_000))["flags"]
         and "cleaningSkipCapExceeded" in evaluate(sample(stockClass="traReserved", cars=8, platformLengthM=200,
                                                          scheduledTurnaroundSec=1_800, arrivalDelaySec=901,
                                                          platformHoldLimitSec=3_000))["flags"]),
        ("duty limit boundary", "crewDutyLimit" not in evaluate(sample(crewOnDutySec=8_400))["flags"]
         and "crewDutyLimit" in evaluate(sample(crewOnDutySec=8_401, standbyRelayCrew=1))["flags"]),
        ("no relief cancels", evaluate(sample(crewOnDutySec=9_000))["status"] == "returnRunCancelled"),
        ("hold limit boundary", evaluate(sample(faultHoldSec=950, pocketSidingFree=True, reserveCars=10))["action"]
         == "turnbackInPlace"
         and evaluate(sample(faultHoldSec=951, pocketSidingFree=True, reserveCars=10))["action"]
         == "shuntToPocketAndDispatchReserve"),
        ("half a formation is enough",
         evaluate(sample(cars=8, scheduledTurnaroundSec=420, faultHoldSec=1_800, platformHoldLimitSec=900,
                         pocketSidingFree=True, reserveCars=4))["status"] == "reserveSubstituted"
         and evaluate(sample(cars=8, scheduledTurnaroundSec=420, faultHoldSec=1_800, platformHoldLimitSec=900,
                             pocketSidingFree=True, reserveCars=3))["status"] == "returnRunCancelled"),
        ("no pocket deadheads", "deadheadToDepot" in evaluate(sample(faultHoldSec=2_000))["flags"]),
        ("outbound never negative", all(evaluate(sample(scheduledTurnaroundSec=s))["outbound"] >= 0
                                        for s in range(0, 1_200, 37))),
        ("pocket clears the platform faster than turning",
         evaluate(sample(faultHoldSec=2_000, pocketSidingFree=True))["hold"] == 30 + c("pocketShuntSec")),
        ("rejections are listed together",
         evaluate(sample(cars=-1, platformLengthM=0, platformHoldLimitSec=0))["flags"]
         == ["invalidCars", "invalidHoldLimit", "noPlatform"]),
        ("train longer than platform", evaluate(sample(cars=11, platformLengthM=219))["flags"]
         == ["trainLongerThanPlatform"]),
        ("deterministic", evaluate(sample(cars=7)) == evaluate(sample(cars=7))),
        ("pristine sources pass", check(texts) == []),
    ]
    for name, ok in invariants:
        expect(f"invariant {name}", ok)

    # Tampering: each must be caught.
    tampers = []

    def tamper(name, key, old, new, count=1):
        tampers.append((name, key, old, new, count))

    for name, (value, _, _) in CONSTANTS.items():
        literal = f"{value:_}"
        tamper(f"spec constant {name}", "spec", f"public static let {name} = {literal}\n",
               f"public static let {name} = {value + 1}\n")
    for x in parse_cases(texts["spec"]):
        bumped = re.sub(r"required=(\d+)", lambda m: f"required={int(m.group(1)) + 1}", x["expected"], count=1)
        tamper(f"spec line {x['id']}", "spec", f'"{x["expected"]}"', f'"{bumped}"')
        tamper(f"decision line {x['id']}", "md", f"\n{x['expected']}\n", f"\n{bumped}\n")
    tamper("spec input C01 delay", "spec", "arrivalDelaySec: 0, endChangePlan: .rosteredRelay, standbyRelayCrew: 0, crewOnDutySec: 7_200",
           "arrivalDelaySec: 30, endChangePlan: .rosteredRelay, standbyRelayCrew: 0, crewOnDutySec: 7_200")
    tamper("spec input C03 standby", "spec", "arrivalDelaySec: 150, endChangePlan: .sameDriverWalk, standbyRelayCrew: 1",
           "arrivalDelaySec: 150, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0")
    tamper("spec input C07 reserve", "spec", "pocketSidingFree: true, reserveCars: 12)",
           "pocketSidingFree: true, reserveCars: 5)")
    tamper("spec input C13 eta", "spec", "reliefCrewEtaSec: 300,", "reliefCrewEtaSec: nil,")
    tamper("spec input C16 platform", "spec", "cars: 4, platformLengthM: 0,", "cars: 4, platformLengthM: 100,")
    tamper("spec input field renamed", "spec", "returnRunSec: 4_500,", "runBackSec: 4_500,")
    tamper("spec provenance flip", "spec",
           'name: "cabLockSetupSec", value: cabLockSetupSec, unit: .s, provenance: .gameDefault',
           'name: "cabLockSetupSec", value: cabLockSetupSec, unit: .s, provenance: .exactMath')
    tamper("spec unit flip", "spec",
           'name: "traLocalCarLengthM", value: traLocalCarLengthM, unit: .m,',
           'name: "traLocalCarLengthM", value: traLocalCarLengthM, unit: .s,')
    tamper("spec table row dropped", "spec",
           '        .init(name: "reserveEntrySec", value: reserveEntrySec, unit: .s, provenance: .gameDefault),\n', "")
    tamper("spec assumption dropped", "spec",
           '        (key: "pocketShuntSec", classification: "gameDefault", note: "driving forward into the pocket at shunting speed"),\n', "")
    tamper("spec assumption misclassified", "spec",
           '(key: "crewWalkSec", classification: "exactMath"', '(key: "crewWalkSec", classification: "gameDefault"')
    tamper("spec assumption unknown class", "spec",
           '(key: "trainLengthM", classification: "exactMath"', '(key: "trainLengthM", classification: "measured"')
    tamper("spec scenario renumbered", "spec", '.init(id: "S12", region: .taiwan,', '.init(id: "S13", region: .taiwan,')
    tamper("spec scenario loses its case", "spec", 'caseIDs: ["C09"]', "caseIDs: []")
    tamper("spec case scenario swapped", "spec", 'id: "C12", scenarioID: "S08"', 'id: "C12", scenarioID: "S01"')
    tamper("spec case id duplicated", "spec", 'id: "C16", scenarioID: "S12"', 'id: "C15", scenarioID: "S12"')
    tamper("spec region lost", "spec", 'id: "S07", region: .helsinki', 'id: "S07", region: .taiwan')
    tamper("spec focus lost", "spec", "focus: .crewDuty, caseIDs: [\"C13\"]", "focus: .platformHold, caseIDs: [\"C13\"]")
    tamper("spec floating point", "spec", "public static let permilleScale = 1_000",
           "public static let permilleScale = 1_000\n    public static let scale: Double = 1")
    tamper("spec imports SwiftUI", "spec", "import Foundation\n", "import Foundation\nimport SwiftUI\n")
    tamper("engine imports UIKit", "engine", "import Foundation\n", "import Foundation\nimport UIKit\n")
    tamper("engine decimal literal", "engine", "var outbound = 0", "var outbound = Int(0.0)")
    for formula in ENGINE_FORMULAS:
        tamper(f"engine formula {formula[:40]}", "engine", formula, formula.replace(" ", "  ", 1), count=-1)
    tamper("decision heading", "md", HEADING, HEADING.replace("調車入庫", "調車"))
    tamper("decision table value", "md", "| `relayHandoffSec` | 30 |", "| `relayHandoffSec` | 20 |")
    tamper("decision table provenance", "md", "| `pocketShuntSec` | 180 | s | gameDefault |",
           "| `pocketShuntSec` | 180 | s | exactMath |")
    tamper("decision lacks review section", "md", "舊版功能與外部專案查核", "舊版功能查核")
    for number in ("1497", "1499", "1515", "1536"):
        tamper(f"decision lacks {number}", "md", number, number[:2] + "O" + number[3:], count=-1)
    tamper("decision scenario row", "md", "| S05 |", "| S5 |")
    tamper("decision pending loses a name", "md", "`crewWalkSpeedPermilleMps`、`cabLockSetupSec`、",
           "`crewWalkSpeedPermilleMps`、")
    tamper("decision pending heading", "md", "## 8. 待實機微調（--pending）", "## 8. 待實機微調")

    caught = 0
    for name, key, old, new, count in tampers:
        if old not in texts[key]:
            failures.append(f"tamper {name}: its text is not in the source")
            continue
        changed = dict(texts)
        changed[key] = texts[key].replace(old, new, count)
        if check(changed):
            caught += 1
        else:
            failures.append(f"tamper {name}: not caught")
    if len(tampers) < 40:
        failures.append(f"only {len(tampers)} tampers, want at least 40")
    print(f"invariants: {sum(1 for _, ok in invariants if ok)}/{len(invariants)}")
    print(f"tampers caught: {caught}/{len(tampers)}")
    for failure in failures:
        print(f"FAIL {failure}")
    print("selftest ok" if not failures else f"selftest: {len(failures)} failure(s)")
    return 0 if not failures else 1


# MARK: - Main


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="check the registry, engine and decision")
    group.add_argument("--selftest", action="store_true", help="run the audit's own invariants and tampering")
    group.add_argument("--pending", action="store_true", help="list the gameDefault values still to tune")
    group.add_argument("--lines", action="store_true", help="print the sixteen lines as recomputed here")
    args = parser.parse_args(argv)
    texts = read_texts()
    if args.selftest:
        return selftest()
    if args.lines:
        for x in parse_cases(texts["spec"]):
            print(case_line(x["id"], x["input"]))
        return 0
    if args.pending:
        lets = parse_static_lets(texts["spec"])
        notes = {k: n for k, cl, n in parse_assumptions(texts["spec"]) if cl == "gameDefault"}
        rows = [(n, lets.get(n), u) for n, (_, u, p) in CONSTANTS.items() if p == "gameDefault"]
        print(f"gameDefault values still to tune: {len(rows)}")
        for name, value, unit in rows:
            print(f"- {name} = {value} {unit}: {notes.get(name, '(no note)')}")
        exact = [k for k, cl, _ in parse_assumptions(texts["spec"]) if cl == "exactMath"]
        print(f"exactMath formulas (not tuned): {len(exact)}: {', '.join(exact)}")
        return 0
    problems = check(texts)
    print(f"constants {len(CONSTANTS)}, scenarios {len(parse_scenarios(texts['spec']))}, "
          f"cases {len(parse_cases(texts['spec']))}")
    for problem in problems:
        print(f"PROBLEM {problem}")
    print(f"{len(problems)} problem(s)")
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
