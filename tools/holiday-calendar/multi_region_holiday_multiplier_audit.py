#!/usr/bin/env python3
"""Audit of decision 1527 (MULTI-REGION-HOLIDAY-TIMETABLE-MULTIPLIER-SPEC).

Reads Sources/GamePresentation/MultiRegionHolidayMultiplierSpec.swift,
Sources/GamePresentation/MultiRegionHolidayMultiplierEngine.swift,
Tests/GamePresentationTests/MultiRegionHolidayMultiplierTests.swift and
docs/decisions/1527.md, checks the constants, holiday modes, the ridership
matrix, the service classes and the scenarios against the decision's
tables, and recomputes the sixteen standard cases with the engine's integer
formulas, comparing each output string exactly with the registry, the
decision and the tests.

  --check     run every check (the default)
  --selftest  tamper with in-memory copies in 40 or more ways; each must be caught
  --pending   list every value still marked gameDefault

Python standard library only. Which calendar day is which holiday is not
this tool's: tools/holiday-calendar/build_taiwan_lunar_dates.py prints
Taiwan's lunar dates for GameCore's calendar.
"""

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/MultiRegionHolidayMultiplierSpec.swift",
    "engine": "Sources/GamePresentation/MultiRegionHolidayMultiplierEngine.swift",
    "decision": "docs/decisions/1527.md",
    "tests": "Tests/GamePresentationTests/MultiRegionHolidayMultiplierTests.swift",
    "tool": "tools/holiday-calendar/multi_region_holiday_multiplier_audit.py",
}
HEADING = (
    "### 1527. 台港日四大區域真實節慶與連假時刻表倍率、臨時加班車配額與運能折減契約"
    "（MULTI-REGION-HOLIDAY-TIMETABLE-MULTIPLIER-SPEC）"
)
FORMULA_VERSION = "multi-region-holiday-multiplier-v1"
SOURCES = {"exactMath", "gameDefault"}
REGIONS = ["taiwan", "hongKong", "tokyo", "kansai"]
MODES = [
    "weekdayNormal", "weekendRegular", "twLunarNewYear", "twThreeDayHoliday", "hkLunarNewYearOvernight",
    "hkTyphoonSignal8", "tokyoObonGoldenWeek", "tokyoMajorEventSurge", "kansaiShogatsuFestival",
]
MODE_REGION = {
    "weekdayNormal": None, "weekendRegular": None, "twLunarNewYear": "taiwan", "twThreeDayHoliday": "taiwan",
    "hkLunarNewYearOvernight": "hongKong", "hkTyphoonSignal8": "hongKong", "tokyoObonGoldenWeek": "tokyo",
    "tokyoMajorEventSurge": "tokyo", "kansaiShogatsuFestival": "kansai",
}
CLASSES = ["highSpeedRail", "conventionalLimitedExpress", "commuterLocal", "urbanMetro", "openAirLightRail", "ferry"]
POLICIES = {"regularClose", "extendLastTrain", "overnightLoop"}
BOTTLENECKS = ["demandMet", "blockHeadway", "turnbackSlots", "spareConsists"]
CONSTANT_UNITS = {
    "permilleDenominator": ("permille", "exactMath"),
    "doubleTrackMinHeadwaySec": ("s", "exactMath"),
    "singleTrackMinHeadwaySec": ("s", "exactMath"),
    "singleTrackCrossingClearanceSec": ("s", "gameDefault"),
    "dwellBloatStartPermille": ("permille", "exactMath"),
    "dwellBloatSaturationPermille": ("permille", "gameDefault"),
    "dwellBloatMinSec": ("s", "gameDefault"),
    "dwellBloatMaxSec": ("s", "gameDefault"),
    "minimumMaintenanceWindowMinutes": ("min", "gameDefault"),
    "secondsPerMinute": ("s", "exactMath"),
    "minutesPerDay": ("min", "exactMath"),
}
# Values the task fixes: hard limits, units and the named multipliers.
PINNED_CONSTANTS = {
    "permilleDenominator": 1000, "doubleTrackMinHeadwaySec": 120, "singleTrackMinHeadwaySec": 600,
    "dwellBloatStartPermille": 1000, "dwellBloatMinSec": 15, "dwellBloatMaxSec": 90,
    "secondsPerMinute": 60, "minutesPerDay": 1440,
}
PINNED_CELLS = {
    ("twLunarNewYear", "highSpeedRail"): 1650,
    ("twLunarNewYear", "conventionalLimitedExpress"): 1650,
    ("twLunarNewYear", "commuterLocal"): 820,
    ("hkTyphoonSignal8", "openAirLightRail"): 0,
    ("hkTyphoonSignal8", "ferry"): 0,
    ("tokyoMajorEventSurge", "urbanMetro"): 2200,
}
# Words no file of this decision may hold, kept hex-encoded so this file
# does not hold them either.
FORBIDDEN_HEX = [
    "40636c61756465", "2f55736572732f", "636869656e6c696e796568",
    "7261696c7761792d6173736574732d70726976617465", "7261696c7761792d7265666572656e63652d70726976617465",
    "647565742d756c747261", "53776966745261696c4d6163", "7570646174652f",
    "7265666572656e63655f736e617073686f74", "7261696c2d7265666572656e6365", "736974655f617263686976655f636c65616e",
]
FORBIDDEN = [bytes.fromhex(word).decode("utf-8") for word in FORBIDDEN_HEX]
BANNED_SWIFT = [
    re.compile(r"^\s*import\s+(SwiftUI|UIKit|AppKit|Metal|SpriteKit|SceneKit|GameCore)\b", re.M),
    re.compile(r"\b(Double|Float|CGFloat|Float32|Float64|Decimal)\b"),
    re.compile(r"\bDate\(\)|\.random|Random"),
]


class Enum(str):
    """A Swift `.case` value."""


class SwiftLiteralError(Exception):
    pass


class LiteralParser:
    """Parses the literal subset the registry uses: integers, strings,
    booleans, nil, `.case`, arrays and labelled constructor calls."""

    def __init__(self, text, pos):
        self.text = text
        self.pos = pos

    def skip(self):
        while self.pos < len(self.text):
            if self.text[self.pos].isspace():
                self.pos += 1
            elif self.text.startswith("//", self.pos):
                end = self.text.find("\n", self.pos)
                self.pos = len(self.text) if end < 0 else end
            else:
                return

    def peek(self):
        self.skip()
        if self.pos >= len(self.text):
            raise SwiftLiteralError("unexpected end")
        return self.text[self.pos]

    def expect(self, char):
        if self.peek() != char:
            raise SwiftLiteralError(f"expected {char!r} at {self.pos}, found {self.text[self.pos:self.pos + 20]!r}")
        self.pos += 1

    def value(self):
        char = self.peek()
        if char == '"':
            return self.string()
        if char == "[":
            return self.array()
        if char == ".":
            self.pos += 1
            return Enum(self.identifier())
        if char == "-" or char.isdigit():
            match = re.compile(r"-?\d[\d_]*").match(self.text, self.pos)
            self.pos = match.end()
            return int(match.group(0).replace("_", ""))
        name = self.identifier()
        if name == "true":
            return True
        if name == "false":
            return False
        if name == "nil":
            return None
        return self.call(name)

    def identifier(self):
        match = re.compile(r"[A-Za-z_][A-Za-z0-9_]*").match(self.text, self.pos)
        if not match:
            raise SwiftLiteralError(f"identifier expected at {self.pos}")
        self.pos = match.end()
        return match.group(0)

    def string(self):
        self.pos += 1
        out = []
        while self.text[self.pos] != '"':
            if self.text[self.pos] == "\\":
                self.pos += 1
            out.append(self.text[self.pos])
            self.pos += 1
        self.pos += 1
        return "".join(out)

    def array(self):
        self.expect("[")
        items = []
        while self.peek() != "]":
            items.append(self.value())
            if self.peek() == ",":
                self.pos += 1
        self.pos += 1
        return items

    def call(self, name):
        self.expect("(")
        fields = {"__type__": name}
        while self.peek() != ")":
            label = self.identifier()
            self.expect(":")
            if label in fields:
                raise SwiftLiteralError(f"duplicate label {label} in {name}")
            fields[label] = self.value()
            if self.peek() == ",":
                self.pos += 1
        self.pos += 1
        return fields


def static_array(text, name, element):
    match = re.search(rf"static let {name}: \[{element}\] = (\[)", text)
    if not match:
        raise SwiftLiteralError(f"static let {name}: [{element}] not found")
    return LiteralParser(text, match.start(1)).value()


def parse_registry(spec):
    reg = {
        "constants": static_array(spec, "constants", "MultiRegionHolidayConstant"),
        "modes": static_array(spec, "modes", "MultiRegionHolidayModeRule"),
        "classes": static_array(spec, "classes", "MultiRegionHolidayClassRule"),
        "cells": static_array(spec, "cells", "MultiRegionHolidayCell"),
        "scenarios": static_array(spec, "scenarios", "MultiRegionHolidayScenario"),
        "cases": static_array(spec, "standardCases", "MultiRegionHolidayStandardCase"),
    }
    match = re.search(r"static let eastCorridorSingleSectionsSec = (\[)", spec)
    reg["eastSections"] = LiteralParser(spec, match.start(1)).value() if match else None
    match = re.search(r'static let formulaVersion = "([^"]*)"', spec)
    reg["formulaVersion"] = match.group(1) if match else None
    reg["const"] = {c["name"]: c["value"] for c in reg["constants"]}
    reg["mode"] = {m["mode"]: m for m in reg["modes"]}
    reg["class"] = {c["serviceClass"]: c for c in reg["classes"]}
    reg["cell"] = {(c["mode"], c["serviceClass"]): c for c in reg["cells"]}
    return reg


# ---------------------------------------------------------------- engine


def ceil_div(numerator, denominator):
    return (numerator + denominator - 1) // denominator


def mode_applies(reg, mode, region):
    rule = reg["mode"].get(mode)
    return rule is not None and (rule["region"] is None or rule["region"] == region)


def service_plan(reg, base, cell, quota):
    den = reg["const"]["permilleDenominator"]
    demand = ceil_div(base * cell["ridershipPermille"], den)
    floor = ceil_div(base * cell["serviceFloorPermille"], den)
    planned = min(base, max(demand, floor))
    surplus = max(0, demand - base)
    requested = ceil_div(surplus * quota, den)
    return demand, planned, requested


def effective_headway(reg, inp):
    if inp["trackKind"] == "doubleTrack":
        return max(reg["const"]["doubleTrackMinHeadwaySec"], inp["signalledHeadwaySec"])
    critical = max(inp["singleTrackSectionRunSec"]) if inp["singleTrackSectionRunSec"] else 0
    clearance = reg["const"]["singleTrackCrossingClearanceSec"]
    return max(reg["const"]["singleTrackMinHeadwaySec"], 2 * (critical + clearance))


def relief_decision(reg, inp, planned, requested):
    headway = effective_headway(reg, inp)
    headway_cap = max(0, inp["windowSec"] // headway - planned)
    turnback_cap = inp["terminalTurnbackSlots"]
    spare_cap = inp["spareConsistsAvailable"] + inp["neighborLoanConsists"]
    granted = min(requested, headway_cap, turnback_cap, spare_cap)
    if granted == requested:
        bottleneck = "demandMet"
    elif granted == headway_cap:
        bottleneck = "blockHeadway"
    elif granted == turnback_cap:
        bottleneck = "turnbackSlots"
    else:
        bottleneck = "spareConsists"
    return {
        "headway": headway, "headwayCap": headway_cap, "turnbackCap": turnback_cap, "spareCap": spare_cap,
        "granted": granted, "borrowed": max(0, granted - inp["spareConsistsAvailable"]),
        "unmet": requested - granted, "bottleneck": bottleneck,
    }


def load_permille(reg, base, base_load, ridership, running):
    if running <= 0:
        return 0
    return ceil_div(base * base_load * ridership, running * reg["const"]["permilleDenominator"])


def extra_dwell(reg, load):
    c = reg["const"]
    start = c["dwellBloatStartPermille"]
    if load <= start:
        return 0
    low, high = c["dwellBloatMinSec"], c["dwellBloatMaxSec"]
    return min(high, low + (load - start) * (high - low) // (c["dwellBloatSaturationPermille"] - start))


def recovery_buffer(reg, dwell, stops, service_class):
    rule = reg["class"].get(service_class)
    factor = rule["recoveryFactorPermille"] if rule else 0
    per_minute = reg["const"]["secondsPerMinute"] * reg["const"]["permilleDenominator"]
    return ceil_div(dwell * stops * factor, per_minute)


def clock(minute):
    return f"{minute // 60:02d}:{minute % 60:02d}"


def close_verdict(reg, inp, rule, buffer):
    next_first = reg["const"]["minutesPerDay"] + inp["firstTrainMinute"]
    if rule["overnightPolicy"] == "overnightLoop":
        return next_first, 0, f"overnightLoop@{clock(next_first)}"
    extension = rule["lastTrainExtensionMinutes"] if rule["overnightPolicy"] == "extendLastTrain" else 0
    wanted = extension + buffer
    latest = next_first - reg["const"]["minimumMaintenanceWindowMinutes"]
    last = inp["lastTrainMinute"]
    close = min(last + wanted, max(last, latest))
    applied = close - last
    if wanted == 0:
        text = f"regularClose@{clock(close)}"
    elif applied == wanted:
        text = f"lateClose@{clock(close)}(+{applied})"
    else:
        text = f"lateCloseCapped@{clock(close)}(+{applied}/{wanted})"
    return close, next_first - close, text


def input_issue(reg, inp):
    if inp["baseTrains"] <= 0:
        return "baseTrains"
    if inp["windowSec"] <= 0:
        return "windowSec"
    if inp["baseLoadPermille"] < 0:
        return "baseLoadPermille"
    if inp["spareConsistsAvailable"] < 0 or inp["neighborLoanConsists"] < 0:
        return "spareConsists"
    if inp["terminalTurnbackSlots"] < 0:
        return "terminalTurnbackSlots"
    if inp["affectedStops"] < 0:
        return "affectedStops"
    sections = inp["singleTrackSectionRunSec"]
    if inp["trackKind"] == "doubleTrack":
        if inp["signalledHeadwaySec"] <= 0 or sections:
            return "trackKind"
    elif not sections or any(s <= 0 for s in sections):
        return "trackKind"
    day = reg["const"]["minutesPerDay"]
    if not 0 <= inp["lastTrainMinute"] < 2 * day:
        return "lastTrainMinute"
    if not 0 <= inp["firstTrainMinute"] < day:
        return "firstTrainMinute"
    return None


def evaluate(reg, inp):
    head = f"{inp['mode']}/{inp['serviceClass']}"
    issue = input_issue(reg, inp)
    if issue:
        return f"invalidInput({issue})"
    rule = reg["mode"].get(inp["mode"])
    cell = reg["cell"].get((inp["mode"], inp["serviceClass"]))
    if not mode_applies(reg, inp["mode"], inp["region"]) or rule is None or cell is None:
        return f"regionMismatch({inp['mode']}@{inp['region']})"
    if cell["ridershipPermille"] == 0:
        return f"{head} suspended ridership=0 planned=0 granted=0 close=suspended"
    _, planned, requested = service_plan(reg, inp["baseTrains"], cell, rule["reliefQuotaPermille"])
    relief = relief_decision(reg, inp, planned, requested)
    load = load_permille(reg, inp["baseTrains"], inp["baseLoadPermille"], cell["ridershipPermille"],
                         planned + relief["granted"])
    dwell = extra_dwell(reg, load)
    buffer = recovery_buffer(reg, dwell, inp["affectedStops"], inp["serviceClass"])
    _, window, text = close_verdict(reg, inp, rule, buffer)
    return " ".join([
        head,
        f"ridership={cell['ridershipPermille']}",
        f"planned={planned}",
        f"requested={requested}",
        f"granted={relief['granted']}",
        f"bottleneck={relief['bottleneck']}",
        f"headwayCap={relief['headwayCap']}@{relief['headway']}s",
        f"turnback={relief['turnbackCap']}",
        f"spare={inp['spareConsistsAvailable']}+{inp['neighborLoanConsists']}",
        f"borrowed={relief['borrowed']}",
        f"unmet={relief['unmet']}",
        f"load={load}",
        f"dwell=+{dwell}s",
        f"buffer={buffer}min",
        f"close={text}",
        f"window={window}",
    ])


# ---------------------------------------------------------------- checks


def pending_items(reg):
    items = [c["name"] for c in reg["constants"] if c["source"] == "gameDefault"]
    items += [f"mode.{m['mode']}" for m in reg["modes"] if m["source"] == "gameDefault"]
    items += [f"class.{c['serviceClass']}" for c in reg["classes"] if c["source"] == "gameDefault"]
    return items


def pending_matrix(reg):
    return len(reg["cells"]), sum(1 for c in reg["cells"] if c["source"] == "gameDefault")


def check_registry(reg, errors):
    if reg["formulaVersion"] != FORMULA_VERSION:
        errors.append("registry formulaVersion differs")
    names = [c["name"] for c in reg["constants"]]
    if len(names) != len(set(names)):
        errors.append("duplicate constant name")
    if set(names) != set(CONSTANT_UNITS):
        errors.append(f"constants differ: {sorted(set(names) ^ set(CONSTANT_UNITS))}")
    for c in reg["constants"]:
        want = CONSTANT_UNITS.get(c["name"])
        if want and (c["unit"], c["source"]) != want:
            errors.append(f"constant {c['name']} unit/source {c['unit']}/{c['source']} != {want[0]}/{want[1]}")
        if c["value"] <= 0:
            errors.append(f"constant {c['name']} must be positive")
    for name, value in PINNED_CONSTANTS.items():
        if reg["const"].get(name) != value:
            errors.append(f"constant {name} must stay {value}")
    c = reg["const"]
    if c.get("dwellBloatSaturationPermille", 0) <= c.get("dwellBloatStartPermille", 0):
        errors.append("dwell bloat saturation must be above its start")

    if [m["mode"] for m in reg["modes"]] != MODES:
        errors.append("modes missing or out of order")
    for m in reg["modes"]:
        if m["region"] != MODE_REGION.get(m["mode"], "?"):
            errors.append(f"mode {m['mode']} region {m['region']} != {MODE_REGION.get(m['mode'])}")
        if m["overnightPolicy"] not in POLICIES:
            errors.append(f"mode {m['mode']} unknown policy")
        if (m["overnightPolicy"] == "extendLastTrain") != (m["lastTrainExtensionMinutes"] > 0):
            errors.append(f"mode {m['mode']} extension minutes disagree with its policy")
        if not 0 <= m["reliefQuotaPermille"] <= c.get("permilleDenominator", 1000):
            errors.append(f"mode {m['mode']} quota out of 0...1000")
        if m["source"] not in SOURCES:
            errors.append(f"mode {m['mode']} unknown source")
        if m["source"] == "exactMath" and m["mode"] != "weekdayNormal":
            errors.append(f"mode {m['mode']} cannot be exactMath")
    overnight = [m["mode"] for m in reg["modes"] if m["overnightPolicy"] == "overnightLoop"]
    if overnight != ["hkLunarNewYearOvernight", "kansaiShogatsuFestival"]:
        errors.append(f"overnight modes {overnight} differ")
    for region in REGIONS:
        if not any(MODE_REGION[m] == region for m in MODES):
            errors.append(f"region {region} has no mode of its own")

    if [k["serviceClass"] for k in reg["classes"]] != CLASSES:
        errors.append("service classes missing or out of order")
    for k in reg["classes"]:
        if k["recoveryFactorPermille"] <= 0 or k["source"] not in SOURCES:
            errors.append(f"class {k['serviceClass']} invalid")

    want_cells = [(m, k) for m in MODES for k in CLASSES]
    if [(x["mode"], x["serviceClass"]) for x in reg["cells"]] != want_cells:
        errors.append("ridership matrix is not nine modes by six classes in order")
    for x in reg["cells"]:
        key = f"{x['mode']}/{x['serviceClass']}"
        r, f = x["ridershipPermille"], x["serviceFloorPermille"]
        if r < 0 or f < 0 or f > c.get("permilleDenominator", 1000):
            errors.append(f"cell {key} out of range")
        if (r == 0) != (f == 0):
            errors.append(f"cell {key}: a suspended service has no floor, a running one has one")
        if x["mode"] == "weekdayNormal":
            if (r, f, x["source"]) != (1000, 1000, "exactMath"):
                errors.append(f"cell {key} must be the 1000/1000 exactMath baseline")
        elif x["source"] != "gameDefault":
            errors.append(f"cell {key} must be gameDefault")
    for (mode, k), value in PINNED_CELLS.items():
        cell = reg["cell"].get((mode, k))
        if cell is None or cell["ridershipPermille"] != value:
            errors.append(f"cell {mode}/{k} must be {value}")
    suspended = sorted(f"{x['mode']}/{x['serviceClass']}" for x in reg["cells"] if x["ridershipPermille"] == 0)
    if suspended != ["hkTyphoonSignal8/ferry", "hkTyphoonSignal8/openAirLightRail"]:
        errors.append(f"suspended cells {suspended} differ")
    typhoon_metro = reg["cell"].get(("hkTyphoonSignal8", "urbanMetro"))
    if not typhoon_metro or typhoon_metro["serviceFloorPermille"] <= typhoon_metro["ridershipPermille"]:
        errors.append("the typhoon metro must keep a floor above its ridership (縮班保底)")

    scenarios = reg["scenarios"]
    if [s["id"] for s in scenarios] != [f"S{i:02d}" for i in range(1, 13)]:
        errors.append("scenarios are not S01..S12")
    scenario = {s["id"]: s for s in scenarios}
    for s in scenarios:
        if (s["mode"] is None) != (s["region"] is None):
            errors.append(f"scenario {s['id']} region and mode must both be set or both nil")
        if s["mode"] is not None and MODE_REGION.get(s["mode"]) not in (None, s["region"]):
            errors.append(f"scenario {s['id']} mode is not of its region")
    if {s["region"] for s in scenarios if s["region"]} != set(REGIONS):
        errors.append("scenarios do not cover the four regions")
    cases = reg["cases"]
    if [x["id"] for x in cases] != [f"C{i:02d}" for i in range(1, 17)]:
        errors.append("standard cases are not C01..C16")
    for x in cases:
        s = scenario.get(x["scenario"])
        inp = x["input"]
        if s is None:
            errors.append(f"{x['id']} names an unknown scenario")
            continue
        if s["mode"] is not None and (inp["mode"], inp["region"]) != (s["mode"], s["region"]):
            errors.append(f"{x['id']} runs outside its scenario's region or mode")
        if s["mode"] is None and MODE_REGION.get(inp["mode"], "?") is not None:
            errors.append(f"{x['id']} baseline case uses a regional mode")
        if inp["trackKind"] == "singleTrack" and inp["singleTrackSectionRunSec"] != reg["eastSections"]:
            errors.append(f"{x['id']} single-track sections differ from the east corridor's")
        if input_issue(reg, inp) is None:
            next_first = c["minutesPerDay"] + inp["firstTrainMinute"]
            if next_first - inp["lastTrainMinute"] < c["minimumMaintenanceWindowMinutes"]:
                errors.append(f"{x['id']} weekday night is shorter than the maintenance window")
    if {x["scenario"] for x in cases} != set(scenario):
        errors.append("a scenario has no standard case")
    if {x["input"]["mode"] for x in cases} != set(MODES):
        errors.append("the standard cases do not cover every mode")
    outputs = [x["expected"] for x in cases]
    for b in BOTTLENECKS:
        if not any(f"bottleneck={b}" in o for o in outputs):
            errors.append(f"no standard case ends at {b}")
    for verdict in ("regularClose@", "lateClose@", "lateCloseCapped@", "overnightLoop@", "close=suspended"):
        if not any(verdict in o for o in outputs):
            errors.append(f"no standard case closes with {verdict}")


def number(text):
    return int(text.replace(",", "").replace("_", ""))


def parse_decision(md):
    out = {"constants": {}, "modes": {}, "classes": {}, "cells": {}, "scenarios": {}, "cases": {},
           "pending": [], "pendingMatrix": None}
    mode_alt = "|".join(MODES)
    class_alt = "|".join(CLASSES)
    for line in md.splitlines():
        m = re.match(r"^\| `(\w+)` \| (-?[\d_,]+) \| (s|min|permille) \| (exactMath|gameDefault) \|", line)
        if m:
            out["constants"][m.group(1)] = (number(m.group(2)), m.group(3), m.group(4))
            continue
        m = re.match(rf"^\| `({mode_alt})` \| (\w+|全區) \| ([\d,]+) \| (\w+) \| (\d+) \| (exactMath|gameDefault) \|", line)
        if m:
            region = None if m.group(2) == "全區" else m.group(2)
            out["modes"][m.group(1)] = (region, number(m.group(3)), m.group(4), int(m.group(5)), m.group(6))
            continue
        m = re.match(rf"^\| ({mode_alt}) \|((?: [\d,]+/[\d,]+ \|){{6}})$", line)
        if m:
            pairs = re.findall(r"([\d,]+)/([\d,]+)", m.group(2))
            out["cells"][m.group(1)] = [(number(a), number(b)) for a, b in pairs]
            continue
        m = re.match(rf"^\| `({class_alt})` \| [^|]+ \| ([\d,]+) \| (exactMath|gameDefault) \|", line)
        if m:
            out["classes"][m.group(1)] = (number(m.group(2)), m.group(3))
            continue
        m = re.match(r"^\| (S\d\d) \| ([^|]+?) \| (\w+|—) \| (\w+|—) \|", line)
        if m:
            region = None if m.group(3) == "—" else m.group(3)
            mode = None if m.group(4) == "—" else m.group(4)
            out["scenarios"][m.group(1)] = (m.group(2).strip(), region, mode)
            continue
        m = re.match(r"^\| (C\d\d) \| (S\d\d) \| `([^`]*)` \|", line)
        if m:
            if m.group(1) in out["cases"]:
                out["cases"][m.group(1) + "#dup"] = (m.group(2), m.group(3))
            out["cases"][m.group(1)] = (m.group(2), m.group(3))
            continue
        m = re.match(r"^- pending: `([\w.]+)`", line)
        if m:
            out["pending"].append(m.group(1))
            continue
        m = re.match(r"^- pending-matrix: cells=(\d+) gameDefault=(\d+)", line)
        if m:
            out["pendingMatrix"] = (int(m.group(1)), int(m.group(2)))
    return out


def check_decision(reg, md, errors):
    lines = md.splitlines()
    if not lines or lines[0] != HEADING:
        errors.append("decision heading differs")
    doc = parse_decision(md)
    if doc["constants"] != {x["name"]: (x["value"], x["unit"], x["source"]) for x in reg["constants"]}:
        errors.append("decision constant table differs from the registry")
    want_modes = {x["mode"]: (x["region"], x["reliefQuotaPermille"], x["overnightPolicy"],
                              x["lastTrainExtensionMinutes"], x["source"]) for x in reg["modes"]}
    if doc["modes"] != want_modes:
        errors.append("decision mode table differs from the registry")
    want_cells = {mode: [(reg["cell"][(mode, k)]["ridershipPermille"], reg["cell"][(mode, k)]["serviceFloorPermille"])
                         for k in CLASSES if (mode, k) in reg["cell"]] for mode in MODES}
    if doc["cells"] != want_cells:
        errors.append("decision ridership matrix differs from the registry")
    if doc["classes"] != {x["serviceClass"]: (x["recoveryFactorPermille"], x["source"]) for x in reg["classes"]}:
        errors.append("decision class table differs from the registry")
    if doc["scenarios"] != {s["id"]: (s["title"], s["region"], s["mode"]) for s in reg["scenarios"]}:
        errors.append("decision scenario table differs from the registry")
    if doc["cases"] != {x["id"]: (x["scenario"], x["expected"]) for x in reg["cases"]}:
        errors.append("decision case table differs from the registry")
    if sorted(doc["pending"]) != sorted(pending_items(reg)) or len(doc["pending"]) != len(set(doc["pending"])):
        errors.append("decision pending list differs from the gameDefault values")
    if doc["pendingMatrix"] != pending_matrix(reg):
        errors.append(f"decision pending-matrix line differs: want {pending_matrix(reg)}")
    for word in ("exactMath", "gameDefault", "舊版功能與外部專案查核", "XCTest", "Python 標準庫"):
        if word not in md:
            errors.append(f"decision does not mention {word}")
    section = re.search(r"^## 舊版功能與外部專案查核\n(.*?)(?=^## )", md, re.M | re.S)
    rows = [line for line in section.group(1).splitlines() if line.startswith("| ")] if section else []
    for word in ("build_taiwan_lunar_dates.py", "MultiRegionDemandOD", "TimetableAnomalyReroute", "Holidays.swift",
                 "外部開源專案"):
        if not any(word in row for row in rows):
            errors.append(f"the legacy and outside-project table has no row for {word}")


def check_engine(engine, errors):
    if f'static let formulaVersion = "{FORMULA_VERSION}"' not in engine:
        errors.append("engine formulaVersion differs")
    for case in BOTTLENECKS:
        if not re.search(rf"^\s*case {case}\b", engine, re.M):
            errors.append(f"engine lacks case {case}")
    for needle in (
        "let planned = min(baseTrains, max(demand, floor))",
        "let requested = ceilDiv(surplus * quotaPermille, denominator)",
        "return max(Registry.constant(\"doubleTrackMinHeadwaySec\"), input.signalledHeadwaySec)",
        "return max(Registry.constant(\"singleTrackMinHeadwaySec\"), 2 * (critical + clearance))",
        "let headwayCap = max(0, input.windowSec / headway - plannedTrains)",
        "let granted = min(requested, headwayCap, turnbackCap, spareCap)",
        "} else if granted == headwayCap {\n            bottleneck = .blockHeadway\n        } else if granted == turnbackCap {",
        "return min(high, low + (loadPermille - start) * (high - low) / (saturation - start))",
        "return ceilDiv(extraDwellSec * affectedStops * factor, perMinute)",
        "let close = min(input.lastTrainMinute + wanted, max(input.lastTrainMinute, latest))",
        "if cell.ridershipPermille == 0 {",
        "(numerator + denominator - 1) / denominator",
    ):
        if needle not in engine:
            errors.append(f"engine formula missing: {needle.splitlines()[0]}")


def parse_test_outputs(tests):
    block = re.search(r"pythonOutputs: \[String: String\] = \[(.*?)\n    \]", tests, re.S)
    if not block:
        return None
    return dict(re.findall(r'"(C\d\d)": "([^"]*)"', block.group(1)))


def check_texts(texts):
    errors = []
    for key, text in texts.items():
        for word in FORBIDDEN:
            if word in text:
                errors.append(f"{PATHS[key]} holds a forbidden word")
        if key in ("spec", "engine", "tests"):
            for pattern in BANNED_SWIFT:
                if pattern.search(text):
                    errors.append(f"{PATHS[key]} matches banned pattern {pattern.pattern}")
            imports = re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", text, re.M)
            allowed = {"Foundation"} | ({"XCTest", "GamePresentation"} if key == "tests" else set())
            if set(imports) - allowed:
                errors.append(f"{PATHS[key]} imports {sorted(set(imports) - allowed)}")
    try:
        reg = parse_registry(texts["spec"])
    except (SwiftLiteralError, KeyError, IndexError, TypeError, AttributeError) as exc:
        return errors + [f"registry does not parse: {exc}"]
    try:
        check_registry(reg, errors)
        check_decision(reg, texts["decision"], errors)
        check_engine(texts["engine"], errors)
        for case in reg["cases"]:
            actual = evaluate(reg, case["input"])
            if actual != case["expected"]:
                errors.append(f"{case['id']}: recomputed {actual!r} != registry {case['expected']!r}")
        outputs = parse_test_outputs(texts.get("tests", ""))
        if outputs != {x["id"]: x["expected"] for x in reg["cases"]}:
            errors.append("the tests' pythonOutputs differ from the registry")
    except (KeyError, IndexError, TypeError, ValueError, ZeroDivisionError) as exc:
        errors.append(f"registry is malformed: {exc!r}")
    if "final class MultiRegionHolidayMultiplierTests: XCTestCase" not in texts.get("tests", ""):
        errors.append("test class missing")
    return errors


def load_texts():
    return {key: (ROOT / rel).read_text(encoding="utf-8") for key, rel in PATHS.items()}


TAMPERS = [
    # constants
    ("double-track headway 120→90", "spec", 'name: "doubleTrackMinHeadwaySec", value: 120', 'name: "doubleTrackMinHeadwaySec", value: 90'),
    ("single-track headway 600→300", "spec", 'name: "singleTrackMinHeadwaySec", value: 600', 'name: "singleTrackMinHeadwaySec", value: 300'),
    ("hard headway relabelled", "spec", 'value: 600, unit: "s", source: .exactMath', 'value: 600, unit: "s", source: .gameDefault'),
    ("crossing clearance 60→30", "spec", 'name: "singleTrackCrossingClearanceSec", value: 60', 'name: "singleTrackCrossingClearanceSec", value: 30'),
    ("clearance relabelled exact", "spec", 'value: 60, unit: "s", source: .gameDefault', 'value: 60, unit: "s", source: .exactMath'),
    ("dwell saturation 2200→2000", "spec", 'name: "dwellBloatSaturationPermille", value: 2_200', 'name: "dwellBloatSaturationPermille", value: 2_000'),
    ("dwell minimum 15→20", "spec", 'name: "dwellBloatMinSec", value: 15', 'name: "dwellBloatMinSec", value: 20'),
    ("dwell maximum 90→120", "spec", 'name: "dwellBloatMaxSec", value: 90', 'name: "dwellBloatMaxSec", value: 120'),
    ("maintenance window 240→180", "spec", 'name: "minimumMaintenanceWindowMinutes", value: 240', 'name: "minimumMaintenanceWindowMinutes", value: 180'),
    ("permille 1000→100", "spec", 'name: "permilleDenominator", value: 1_000', 'name: "permilleDenominator", value: 100'),
    # modes
    ("LNY quota 1000→900", "spec", "mode: .twLunarNewYear, region: .taiwan, title: \"台灣春節返鄉尖峰\", reliefQuotaPermille: 1_000", "mode: .twLunarNewYear, region: .taiwan, title: \"台灣春節返鄉尖峰\", reliefQuotaPermille: 900"),
    ("typhoon gains relief quota", "spec", "title: \"香港八號風球\", reliefQuotaPermille: 0", "title: \"香港八號風球\", reliefQuotaPermille: 500"),
    ("event extension 45→60", "spec", "lastTrainExtensionMinutes: 45", "lastTrainExtensionMinutes: 60"),
    ("HK overnight dropped", "spec", "reliefQuotaPermille: 800, overnightPolicy: .overnightLoop", "reliefQuotaPermille: 800, overnightPolicy: .regularClose"),
    ("Kansai mode moved to Tokyo", "spec", "mode: .kansaiShogatsuFestival, region: .kansai", "mode: .kansaiShogatsuFestival, region: .tokyo"),
    ("weekend made regional", "spec", "mode: .weekendRegular, region: nil", "mode: .weekendRegular, region: .taiwan"),
    # matrix
    ("LNY trunk 1650→1600", "spec", "mode: .twLunarNewYear, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_650", "mode: .twLunarNewYear, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_600"),
    ("LNY commuter 820→850", "spec", "mode: .twLunarNewYear, serviceClass: .commuterLocal, ridershipPermille: 820", "mode: .twLunarNewYear, serviceClass: .commuterLocal, ridershipPermille: 850"),
    ("typhoon light rail runs", "spec", "serviceClass: .openAirLightRail, ridershipPermille: 0, serviceFloorPermille: 0", "serviceClass: .openAirLightRail, ridershipPermille: 300, serviceFloorPermille: 300"),
    ("typhoon ferry floor kept", "spec", "serviceClass: .ferry, ridershipPermille: 0, serviceFloorPermille: 0", "serviceClass: .ferry, ridershipPermille: 0, serviceFloorPermille: 200"),
    ("typhoon metro floor 600→400", "spec", "serviceClass: .urbanMetro, ridershipPermille: 450, serviceFloorPermille: 600", "serviceClass: .urbanMetro, ridershipPermille: 450, serviceFloorPermille: 400"),
    ("event surge 2200→2000", "spec", "ridershipPermille: 2_200", "ridershipPermille: 2_000"),
    ("weekday baseline moved", "spec", "mode: .weekdayNormal, serviceClass: .ferry, ridershipPermille: 1_000", "mode: .weekdayNormal, serviceClass: .ferry, ridershipPermille: 1_010"),
    ("cell dropped", "spec", "        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .ferry, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),\n", ""),
    # classes
    ("HSR recovery 1200→1000", "spec", "recoveryFactorPermille: 1_200", "recoveryFactorPermille: 1_000"),
    ("metro recovery 700→800", "spec", "recoveryFactorPermille: 700", "recoveryFactorPermille: 800"),
    # scenarios and cases
    ("scenario title", "spec", 'id: "S05", title: "香港八號風球露天輕鐵與渡輪停駛"', 'id: "S05", title: "香港颱風"'),
    ("scenario region", "spec", 'id: "S09", title: "東京黃金週新幹線加班受閉塞間隔封頂", region: .tokyo', 'id: "S09", title: "東京黃金週新幹線加班受閉塞間隔封頂", region: .kansai'),
    ("case scenario swapped", "spec", 'id: "C10", scenario: "S06"', 'id: "C10", scenario: "S05"'),
    ("case id duplicated", "spec", 'id: "C16"', 'id: "C15"'),
    ("C04 spare 1→2", "spec", "baseLoadPermille: 950, spareConsistsAvailable: 1, neighborLoanConsists: 0, terminalTurnbackSlots: 4, affectedStops: 8", "baseLoadPermille: 950, spareConsistsAvailable: 2, neighborLoanConsists: 0, terminalTurnbackSlots: 4, affectedStops: 8"),
    ("C12 turnback 3→4", "spec", "spareConsistsAvailable: 10, neighborLoanConsists: 0, terminalTurnbackSlots: 3", "spareConsistsAvailable: 10, neighborLoanConsists: 0, terminalTurnbackSlots: 4"),
    ("C13 headway 210→180", "spec", "signalledHeadwaySec: 210", "signalledHeadwaySec: 180"),
    ("C14 loan 2→1", "spec", "spareConsistsAvailable: 1, neighborLoanConsists: 2", "spareConsistsAvailable: 1, neighborLoanConsists: 1"),
    ("east section 1440→1500", "spec", "static let eastCorridorSingleSectionsSec = [1_080, 1_200, 720, 1_320, 1_440, 900]", "static let eastCorridorSingleSectionsSec = [1_080, 1_200, 720, 1_320, 1_500, 900]"),
    ("C08 expected", "spec", 'expected: "hkTyphoonSignal8/openAirLightRail suspended', 'expected: "hkTyphoonSignal8/openAirLightRail running'),
    ("float in spec", "spec", "static let decision = 1527", "static let decision = 1527\n    static let scale: Double = 1"),
    # engine
    ("engine imports SwiftUI", "engine", "import Foundation", "import Foundation\nimport SwiftUI"),
    ("engine formula version", "engine", 'static let formulaVersion = "multi-region-holiday-multiplier-v1"', 'static let formulaVersion = "multi-region-holiday-multiplier-v2"'),
    ("engine ignores the turnback cap", "engine", "let granted = min(requested, headwayCap, turnbackCap, spareCap)", "let granted = min(requested, headwayCap, spareCap)"),
    ("engine single-track floor dropped", "engine", "return max(Registry.constant(\"singleTrackMinHeadwaySec\"), 2 * (critical + clearance))", "return 2 * (critical + clearance)"),
    ("engine tie order swapped", "engine", "} else if granted == headwayCap {\n            bottleneck = .blockHeadway\n        } else if granted == turnbackCap {\n            bottleneck = .turnbackSlots", "} else if granted == turnbackCap {\n            bottleneck = .turnbackSlots\n        } else if granted == headwayCap {\n            bottleneck = .blockHeadway"),
    ("engine drops a bottleneck", "engine", "    case turnbackSlots\n", ""),
    ("engine suspension guard removed", "engine", "if cell.ridershipPermille == 0 {", "if cell.ridershipPermille < 0 {"),
    # decision
    ("decision heading", "decision", "（MULTI-REGION-HOLIDAY-TIMETABLE-MULTIPLIER-SPEC）", "（HOLIDAY-SPEC）"),
    ("decision case row", "decision", "| C07 | S04 |", "| C07 | S03 |"),
    ("decision constant row", "decision", "| `singleTrackMinHeadwaySec` | 600 |", "| `singleTrackMinHeadwaySec` | 480 |"),
    ("decision matrix row", "decision", "| twLunarNewYear | 1,650/1,000 |", "| twLunarNewYear | 1,600/1,000 |"),
    ("decision pending dropped", "decision", "- pending: `dwellBloatMaxSec`\n", ""),
    ("decision pending matrix", "decision", "- pending-matrix: cells=54", "- pending-matrix: cells=48"),
    ("decision drops the lunar tool row", "decision", "| 決策 211、`TaiwanHolidays.swift`、`tools/holiday-calendar/build_taiwan_lunar_dates.py` |", "| 決策 211、`TaiwanHolidays.swift` |"),
    ("decision drops the reroute row", "decision", "| `TimetableAnomalyReroute`（並行契約） |", "| 並行的異常改道契約 |"),
    ("decision forbidden word", "decision", "## 舊版功能與外部專案查核", "## 舊版功能與外部專案查核 " + FORBIDDEN[7]),
    # tests
    ("tests output differs", "tests", '"C01": "weekdayNormal/commuterLocal', '"C01": "weekdayNormal/ferry'),
    ("tests forbidden path", "tests", "import XCTest", "import XCTest\n// " + FORBIDDEN[1]),
    ("tests import GameCore", "tests", "import XCTest", "import XCTest\nimport GameCore"),
]


def selftest():
    base = load_texts()
    baseline = check_texts(base)
    if baseline:
        print("selftest: the unmodified files already fail:")
        for e in baseline:
            print("  -", e)
        return 1
    failures = 0
    for label, key, old, new in TAMPERS:
        if old not in base[key]:
            print(f"selftest: tamper '{label}' does not apply (text not found)")
            failures += 1
            continue
        texts = dict(base)
        texts[key] = base[key].replace(old, new, 1)
        errors = check_texts(texts)
        if not errors:
            print(f"selftest: tamper '{label}' was NOT caught")
            failures += 1
        else:
            print(f"  caught: {label} — {errors[0]}")
    print(f"selftest: {len(TAMPERS) - failures}/{len(TAMPERS)} tampers caught")
    return 0 if failures == 0 and len(TAMPERS) >= 38 else 1


def pending():
    reg = parse_registry(load_texts()["spec"])
    print("gameDefault values of decision 1527 (to be tuned against measured data):")
    for c in reg["constants"]:
        if c["source"] == "gameDefault":
            print(f"  constant {c['name']} = {c['value']} {c['unit']}")
    for m in reg["modes"]:
        if m["source"] == "gameDefault":
            print(f"  mode.{m['mode']} quota={m['reliefQuotaPermille']}‰ policy={m['overnightPolicy']} "
                  f"extension={m['lastTrainExtensionMinutes']} min")
    for k in reg["classes"]:
        if k["source"] == "gameDefault":
            print(f"  class.{k['serviceClass']} recoveryFactor={k['recoveryFactorPermille']}‰")
    for x in reg["cells"]:
        if x["source"] == "gameDefault":
            print(f"  cell {x['mode']}/{x['serviceClass']} ridership={x['ridershipPermille']}‰ "
                  f"floor={x['serviceFloorPermille']}‰")
    cells, defaults = pending_matrix(reg)
    print(f"total: {len(pending_items(reg))} constants, modes and classes; {defaults} of {cells} matrix cells")
    return 0


def check():
    texts = load_texts()
    errors = check_texts(texts)
    if errors:
        for e in errors:
            print("FAIL", e)
        return 1
    reg = parse_registry(texts["spec"])
    for case in reg["cases"]:
        print(f"  {case['id']} {case['scenario']} {evaluate(reg, case['input'])}")
    print(f"check: OK ({len(reg['modes'])} modes, {len(reg['cells'])} cells, "
          f"{len(reg['scenarios'])} scenarios, {len(reg['cases'])} cases match)")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    parser.add_argument("--print-outputs", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.print_outputs:
        reg = parse_registry(load_texts()["spec"])
        for case in reg["cases"]:
            print(f"{case['id']}\t{evaluate(reg, case['input'])}")
        return 0
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    return check()


if __name__ == "__main__":
    sys.exit(main())
