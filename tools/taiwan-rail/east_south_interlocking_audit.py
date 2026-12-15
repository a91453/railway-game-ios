#!/usr/bin/env python3
"""Audit of decision 1510 (TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC).

Reads Sources/GamePresentation/TaiwanEastSouthInterlockingSpec.swift,
Sources/GamePresentation/TaiwanEastSouthInterlockingEngine.swift and
docs/decisions/1510.md, checks the corridor, constants, classes, consists
and scenarios against the decision's tables, and recomputes the sixteen
standard cases with the engine's integer formulas, comparing each output
string exactly with the registry and the decision.

  --check     run every check (the default)
  --selftest  tamper with in-memory copies in 48 ways; each must be caught
  --pending   list every value still marked gameDefault

Python standard library only.
"""

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/TaiwanEastSouthInterlockingSpec.swift",
    "engine": "Sources/GamePresentation/TaiwanEastSouthInterlockingEngine.swift",
    "decision": "docs/decisions/1510.md",
    "tests": "Tests/GamePresentationTests/TaiwanEastSouthInterlockingTests.swift",
    "tool": "tools/taiwan-rail/east_south_interlocking_audit.py",
}
HEADING = (
    "### 1510. 台灣實景花東／南迴單線區間避讓、號誌聯鎖與交會移位調度規則驗證引擎契約"
    "（TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC）"
)
FORMULA_VERSION = "east-south-interlocking-v1"
SOURCES = {"exactMath", "publicRailwayFact", "gameDefault"}
TIER_ORDER = ["expressTilt", "limitedExpress", "semiExpress", "local"]
EXPECTED_WEIGHTS = {"expressTilt": 4, "limitedExpress": 3, "semiExpress": 2, "local": 1}
REQUIRED_KINDS = [
    "singleTrackOpposingOverlap", "sameDirectionHeadwayViolation", "sidingLengthExceeded",
    "stationCapacityExceeded", "terminalThroatOccupiedByIdleTrain",
]
REQUIRED_DECISIONS = ["keepOriginalMeet", "shiftMeetSouth", "shiftMeetNorth", "blockedNoPassingSiding"]
REQUIRED_NODES = [
    "花蓮", "吉安", "壽豐", "鳳林", "光復", "瑞穗", "玉里", "東竹", "富里", "池上", "關山", "鹿野",
    "臺東", "康樂", "知本", "太麻里", "金崙", "大武", "古莊號誌", "中央號誌", "枋山", "枋寮",
]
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
        "constants": static_array(spec, "constants", "EastSouthConstant"),
        "nodes": static_array(spec, "nodes", "EastSouthNode"),
        "segments": static_array(spec, "segments", "EastSouthSegment"),
        "tiers": static_array(spec, "tiers", "EastSouthTierRule"),
        "consists": static_array(spec, "consists", "EastSouthConsist"),
        "scenarios": static_array(spec, "scenarios", "EastSouthScenarioEntry"),
        "timetable": static_array(spec, "timetableScenarios", "EastSouthTimetableScenario"),
        "meet": static_array(spec, "meetShiftScenarios", "EastSouthMeetShiftScenario"),
        "overtake": static_array(spec, "overtakeScenarios", "EastSouthOvertakeScenario"),
        "cases": static_array(spec, "standardCases", "EastSouthStandardCase"),
    }
    reg["const"] = {c["name"]: c["value"] for c in reg["constants"]}
    reg["node"] = {n["name"]: n for n in reg["nodes"]}
    reg["consist"] = {c["id"]: c for c in reg["consists"]}
    reg["tier"] = {t["tier"]: t for t in reg["tiers"]}
    return reg


# ---------------------------------------------------------------- engine


def total_tracks(node):
    return node["mainTracks"] + node["sidingTracks"]


def run_sec(reg, local, tier):
    den = reg["const"].get("percentDenominator", 0)
    rule = reg["tier"].get(tier)
    pct = rule["runPercent"] if rule else den
    return (local * pct + den - 1) // den


def weight(reg, tier):
    rule = reg["tier"].get(tier)
    return rule["weight"] if rule else 0


def segment_between(reg, first, second):
    low = min(first, second)
    if abs(first - second) != 1 or low < 0 or low >= len(reg["segments"]):
        return None
    return reg["segments"][low]


def structural_issues(reg, run):
    if run["consist"] not in reg["consist"]:
        return [f"unknownConsist({run['train']},{run['consist']})"]
    stops = run["stops"]
    if len(stops) < 2:
        return [f"tooFewStops({run['train']})"]
    indices = []
    for stop in stops:
        node = reg["node"].get(stop["node"])
        if node is None:
            return [f"unknownNode({run['train']},{stop['node']})"]
        indices.append(node["index"])
    step = indices[1] - indices[0]
    issues = []
    for pos in range(1, len(indices)):
        if abs(step) != 1 or indices[pos] - indices[pos - 1] != step:
            issues.append(f"nonAdjacentStops({run['train']},{stops[pos - 1]['node']}-{stops[pos]['node']})")
    for pos, stop in enumerate(stops):
        late = pos > 0 and stop["arrSec"] < stops[pos - 1]["depSec"]
        if stop["depSec"] < stop["arrSec"] or late:
            issues.append(f"timeRunsBackwards({run['train']},{stop['node']})")
    return issues


def occupancies(reg, runs):
    result = []
    for run in runs:
        stops = run["stops"]
        for pos in range(1, len(stops)):
            first = reg["node"][stops[pos - 1]["node"]]["index"]
            second = reg["node"][stops[pos]["node"]]["index"]
            result.append({
                "order": len(result), "train": run["train"],
                "dir": "towardFangliao" if second > first else "towardHualien",
                "segment": min(first, second), "enter": stops[pos - 1]["depSec"], "exit": stops[pos]["arrSec"],
            })
    return result


def block_issues(reg, runs):
    clearance = reg["const"]["opposingClearanceSec"]
    headway = reg["const"]["headwayBufferSec"]
    allocc = occupancies(reg, runs)
    issues = []
    for index, segment in enumerate(reg["segments"]):
        here = [o for o in allocc if o["segment"] == index]
        name = f"{segment['from']}-{segment['to']}"
        for i in range(len(here)):
            for j in range(i + 1, len(here)):
                a, b = here[i], here[j]
                if a["dir"] != b["dir"]:
                    if segment["kind"] != "singleTrack":
                        continue
                    if not (a["enter"] < b["exit"] + clearance and b["enter"] < a["exit"] + clearance):
                        continue
                    overlap = min(a["exit"], b["exit"]) + clearance - max(a["enter"], b["enter"])
                    south, north = (a, b) if a["dir"] == "towardFangliao" else (b, a)
                    issues.append(f"singleTrackOpposingOverlap({name},{south['train']},{north['train']},overlap={overlap})")
                else:
                    a_leads = (a["enter"], a["exit"], a["order"]) < (b["enter"], b["exit"], b["order"])
                    leader, follower = (a, b) if a_leads else (b, a)
                    gap = min(follower["enter"] - leader["enter"], follower["exit"] - leader["exit"])
                    if gap < headway:
                        issues.append(f"sameDirectionHeadwayViolation({name},{leader['train']},{follower['train']},gap={gap})")
    return issues


def siding_issues(reg, runs):
    margin = reg["const"]["berthSafetyMarginMM"]
    issues = []
    for run in runs:
        consist = reg["consist"][run["consist"]]
        for stop in run["stops"]:
            if stop["track"] != "siding":
                continue
            node = reg["node"][stop["node"]]
            need = consist["lengthMM"] + margin
            have = node["sidingEffectiveLengthMM"] if node["sidingTracks"] > 0 else 0
            if need > have:
                issues.append(f"sidingLengthExceeded({node['name']},{run['train']},need={need},have={have})")
    return issues


def stands_for_good(run):
    return run["isServiceEnded"] and not run["clearedToStabling"]


def capacity_issues(reg, runs):
    issues = []
    for node in reg["nodes"]:
        events = []
        for run in runs:
            for pos, stop in enumerate(run["stops"]):
                if stop["node"] != node["name"]:
                    continue
                events.append((stop["arrSec"], 1))
                if pos == len(run["stops"]) - 1 and stands_for_good(run):
                    continue
                events.append((max(stop["depSec"], stop["arrSec"] + 1), -1))
        events.sort()
        count = 0
        for time, delta in events:
            count += delta
            if count > total_tracks(node):
                issues.append(f"stationCapacityExceeded({node['name']},at={time},trains={count},tracks={total_tracks(node)})")
                break
    return issues


def clearance_target(reg, node):
    if node["isTerminalClearanceStation"]:
        return f"{node['clearanceTarget']}@{node['name']}"
    terminals = [n for n in reg["nodes"] if n["isTerminalClearanceStation"]]
    if not terminals:
        return "none"
    nearest = min(terminals, key=lambda n: (abs(n["index"] - node["index"]), n["index"]))
    return f"{nearest['clearanceTarget']}@{nearest['name']}"


def throat_issues(reg, runs):
    minimum = reg["const"]["minimumMeetTracks"]
    issues = []
    for idle_order, idle in enumerate(runs):
        if not stands_for_good(idle):
            continue
        last = idle["stops"][-1]
        node = reg["node"][last["node"]]
        found = False
        for order, other in enumerate(runs):
            if order == idle_order or found:
                continue
            for stop in other["stops"]:
                if stop["node"] != node["name"] or stop["arrSec"] < last["arrSec"]:
                    continue
                idle_count = sum(
                    1 for r in runs
                    if stands_for_good(r) and r["stops"][-1]["node"] == node["name"]
                    and r["stops"][-1]["arrSec"] <= stop["arrSec"])
                if node["isTerminalClearanceStation"] or total_tracks(node) - idle_count < minimum:
                    issues.append(
                        f"terminalThroatOccupiedByIdleTrain({node['name']},idle={idle['train']},"
                        f"blocked={other['train']},clearTo={clearance_target(reg, node)})")
                    found = True
                break
    return issues


def validate(reg, runs):
    issues, good = [], []
    for run in runs:
        own = structural_issues(reg, run)
        issues += own
        if not own:
            good.append(run)
    issues += block_issues(reg, good)
    issues += siding_issues(reg, good)
    issues += capacity_issues(reg, good)
    issues += throat_issues(reg, good)
    return "OK" if not issues else "; ".join(issues)


def free_schedule(reg, path, departure, tier):
    dwell = reg["const"]["stationDwellSec"]
    arr, dep = [departure], [departure]
    for pos in range(1, len(path)):
        seg = segment_between(reg, path[pos - 1]["index"], path[pos]["index"])
        arrival = dep[pos - 1] + run_sec(reg, seg["localRunSec"] if seg else 0, tier)
        arr.append(arrival)
        dep.append(arrival + dwell)
    return arr, dep


def judge(reg, sc):
    nodes = [reg["node"][n] for n in sc["path"] if n in reg["node"]]
    leader_c = reg["consist"].get(sc["leader"]["consist"])
    follower_c = reg["consist"].get(sc["follower"]["consist"])
    if len(nodes) != len(sc["path"]) or len(nodes) < 2 or not leader_c or not follower_c:
        return "invalidPath"
    step = nodes[1]["index"] - nodes[0]["index"]
    for pos in range(1, len(nodes)):
        if abs(step) != 1 or nodes[pos]["index"] - nodes[pos - 1]["index"] != step:
            return "invalidPath"
    headway = reg["const"]["headwayBufferSec"]
    if sc["follower"]["departureSec"] - sc["leader"]["departureSec"] < headway:
        return "invalidStartHeadway"
    l_arr, l_dep = free_schedule(reg, nodes, sc["leader"]["departureSec"], leader_c["tier"])
    f_arr, f_dep = free_schedule(reg, nodes, sc["follower"]["departureSec"], follower_c["tier"])
    conflict, follow_delay = None, 0
    for pos in range(1, len(nodes)):
        shortfall = l_arr[pos] + headway - f_arr[pos]
        if shortfall > 0:
            if conflict is None:
                conflict = pos - 1
            follow_delay = max(follow_delay, shortfall)
    if conflict is None:
        return "noConflict"
    if weight(reg, follower_c["tier"]) <= weight(reg, leader_c["tier"]):
        return f"followBehind delay={follow_delay}"
    need = leader_c["lengthMM"] + reg["const"]["berthSafetyMarginMM"]
    for pos in range(conflict, -1, -1):
        node = nodes[pos]
        if node["sidingTracks"] > 0 and need <= node["sidingEffectiveLengthMM"]:
            hold = f_dep[pos] + headway - l_dep[pos]
            return f"overtakeAt station={node['name']} hold={max(0, hold)}"
    return f"noSidingAvailable delay={follow_delay}"


def timing(reg, train, tier, direction, meet_index, offset):
    dwell = reg["const"]["stationDwellSec"]
    if offset == 0:
        return train["plannedArrivalSec"], train["plannedDepartureSec"], train["plannedArrivalSec"]
    seg = segment_between(reg, meet_index, meet_index + offset)
    run = run_sec(reg, seg["localRunSec"] if seg else 0, tier)
    forward = 1 if direction == "towardFangliao" else -1
    if offset == -forward:
        departure = train["plannedArrivalSec"] - run
        return departure - dwell, departure, departure - dwell
    arrival = train["plannedDepartureSec"] + run
    return arrival, arrival + dwell, train["plannedArrivalSec"] + dwell + run


def can_host_meet(reg, node, fangliao, hualien):
    minimum = reg["const"]["minimumMeetTracks"]
    if total_tracks(node) < minimum:
        return False
    if node["sidingTracks"] == 0:
        return node["mainTracks"] >= minimum
    wf, wh = weight(reg, fangliao["tier"]), weight(reg, hualien["tier"])
    if wf != wh:
        siding = fangliao if wf < wh else hualien
    else:
        siding = fangliao if fangliao["lengthMM"] < hualien["lengthMM"] else hualien
    return siding["lengthMM"] + reg["const"]["berthSafetyMarginMM"] <= node["sidingEffectiveLengthMM"]


def evaluate_meet(reg, sc, delay_override):
    meet = reg["node"].get(sc["originalMeet"])
    fangliao = reg["consist"].get(sc["towardFangliao"]["consist"])
    hualien = reg["consist"].get(sc["towardHualien"]["consist"])
    if meet is None or fangliao is None or hualien is None:
        return "blockedNoPassingSiding meet=none score=none keep=none north=none south=none"
    delay = sc["delaySec"] if delay_override is None else delay_override
    fd = delay if sc["delayedTrain"] == "towardFangliao" else 0
    hd = delay if sc["delayedTrain"] == "towardHualien" else 0
    dwell = reg["const"]["stationDwellSec"]
    clearance = reg["const"]["opposingClearanceSec"]
    wf, wh = weight(reg, fangliao["tier"]), weight(reg, hualien["tier"])
    by_index = {n["index"]: n for n in reg["nodes"]}

    def candidate(offset):
        node = by_index.get(meet["index"] + offset)
        if node is None:
            return "none"
        if not can_host_meet(reg, node, fangliao, hualien):
            return "blocked"
        _, fp, ff = timing(reg, sc["towardFangliao"], fangliao["tier"], "towardFangliao", meet["index"], offset)
        _, hp, hf = timing(reg, sc["towardHualien"], hualien["tier"], "towardHualien", meet["index"], offset)
        fa, ha = ff + fd, hf + hd
        f_dep = max(fp, fa + dwell, ha + clearance)
        h_dep = max(hp, ha + dwell, fa + clearance)
        penalty = 0 if offset == 0 else reg["const"]["meetShiftPenaltyScore"]
        return wf * (f_dep - fp) + wh * (h_dep - hp) + penalty

    keep, north, south = candidate(0), candidate(-1), candidate(1)
    decision, station, best = "blockedNoPassingSiding", None, None
    for option, outcome, offset in (("keepOriginalMeet", keep, 0), ("shiftMeetNorth", north, -1), ("shiftMeetSouth", south, 1)):
        if not isinstance(outcome, int):
            continue
        if best is None or outcome < best:
            best, decision = outcome, option
            station = by_index[meet["index"] + offset]["name"]
    score = "none" if best is None else str(best)
    return (f"{decision} meet={station or 'none'} score={score} keep={keep} north={north} south={south}")


def case_output(reg, case):
    for sc in reg["timetable"]:
        if sc["id"] == case["scenario"]:
            runs = []
            for pos, run in enumerate(sc["runs"]):
                shift = case["timeShiftLastRunSec"] if pos == len(sc["runs"]) - 1 else 0
                runs.append({
                    **run,
                    "stops": [{**s, "arrSec": s["arrSec"] + shift, "depSec": s["depSec"] + shift} for s in run["stops"]],
                    "clearedToStabling": run["clearedToStabling"] or (case["clearIdleTrains"] and run["isServiceEnded"]),
                })
            return validate(reg, runs)
    for sc in reg["meet"]:
        if sc["id"] == case["scenario"]:
            return evaluate_meet(reg, sc, case["delaySecOverride"])
    for sc in reg["overtake"]:
        if sc["id"] == case["scenario"]:
            return judge(reg, sc)
    return f"unknownScenario({case['scenario']})"


# ----------------------------------------------------------------- check


def number(text):
    return int(text.replace("_", "").replace(",", ""))


def parse_decision(md):
    out = {"constants": {}, "nodes": [], "segments": [], "tiers": {}, "consists": {}, "scenarios": {}, "cases": {},
           "pending": [], "pendingTopology": None}
    for line in md.splitlines():
        m = re.match(r"^\| `(\w+)` \| (-?[\d_,]+) \| (s|mm|score|tracks|percent) \| (\w+) \|", line)
        if m:
            out["constants"][m.group(1)] = (number(m.group(2)), m.group(3), m.group(4))
            continue
        m = re.match(r"^\| `(\w+)` \| (expressTilt|limitedExpress|semiExpress|local) \| (\d+) \| ([\d_,]+) \|", line)
        if m:
            out["consists"][m.group(1)] = (m.group(2), int(m.group(3)), number(m.group(4)))
            continue
        m = re.match(r"^\| (\d+) \| (\S+) \| (taitungLine|southLinkLine) \| (是|否) \| (\d+) \| (\d+) \| ([\d_,]+) \| (是|否) \| (\w+) \|", line)
        if m:
            out["nodes"].append((int(m.group(1)), m.group(2), m.group(3), m.group(4) == "是", int(m.group(5)),
                                 int(m.group(6)), number(m.group(7)), m.group(8) == "是", m.group(9)))
            continue
        m = re.match(r"^\| (\S+)–(\S+) \| (singleTrack|doubleTrack) \| ([\d_,]+) \| (\w+) \|", line)
        if m:
            out["segments"].append((m.group(1), m.group(2), m.group(3), number(m.group(4)), m.group(5)))
            continue
        m = re.match(r"^\| (expressTilt|limitedExpress|semiExpress|local) \| (\d+) \| (\d+) \|", line)
        if m:
            out["tiers"][m.group(1)] = (int(m.group(2)), int(m.group(3)))
            continue
        m = re.match(r"^\| (S\d\d) \| ([^|]+?) \| (timetable|meetShift|overtake) \|", line)
        if m:
            out["scenarios"][m.group(1)] = (m.group(2).strip(), m.group(3))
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
        m = re.match(r"^- pending-topology: nodes=(\d+) segmentKinds=(\d+) segmentRuns=(\d+)", line)
        if m:
            out["pendingTopology"] = tuple(int(g) for g in m.groups())
    return out


def pending_items(reg):
    items = [c["name"] for c in reg["constants"] if c["source"] == "gameDefault"]
    items += [f"tier.{t['tier']}" for t in reg["tiers"] if t["source"] == "gameDefault"]
    return items


def pending_topology(reg):
    return (
        sum(1 for n in reg["nodes"] if n["source"] == "gameDefault"),
        sum(1 for s in reg["segments"] if s["kindSource"] == "gameDefault"),
        sum(1 for s in reg["segments"] if s["runSource"] == "gameDefault"),
    )


def check_registry(reg, errors):
    names = [c["name"] for c in reg["constants"]]
    if len(names) != len(set(names)):
        errors.append("duplicate constant name")
    expected_constants = {
        "headwayBufferSec": "s", "opposingClearanceSec": "s", "berthSafetyMarginMM": "mm",
        "meetShiftPenaltyScore": "score", "stationDwellSec": "s", "nominalCarLengthMM": "mm",
        "minimumMeetTracks": "tracks", "percentDenominator": "percent",
    }
    for name, unit in expected_constants.items():
        found = [c for c in reg["constants"] if c["name"] == name]
        if not found:
            errors.append(f"constant {name} missing")
        elif found[0]["unit"] != unit:
            errors.append(f"constant {name} unit {found[0]['unit']} != {unit}")
    for c in reg["constants"]:
        if c["source"] not in SOURCES:
            errors.append(f"constant {c['name']} has unknown source {c['source']}")
        if c["value"] <= 0:
            errors.append(f"constant {c['name']} must be positive")
    for name in ("minimumMeetTracks", "percentDenominator"):
        found = [c for c in reg["constants"] if c["name"] == name]
        if found and found[0]["source"] != "exactMath":
            errors.append(f"constant {name} must be exactMath")
    if reg["const"].get("minimumMeetTracks") != 2 or reg["const"].get("percentDenominator") != 100:
        errors.append("exact constants changed (minimumMeetTracks 2, percentDenominator 100)")
    if reg["const"].get("berthSafetyMarginMM") != 10_000:
        errors.append("berthSafetyMarginMM must stay 10_000 mm")

    nodes = reg["nodes"]
    if len(nodes) < 14:
        errors.append("fewer than 14 nodes")
    if [n["index"] for n in nodes] != list(range(len(nodes))):
        errors.append("node indices are not 0..n-1 in order")
    if len({n["name"] for n in nodes}) != len(nodes):
        errors.append("duplicate node name")
    order = [n["name"] for n in nodes]
    present = [name for name in order if name in REQUIRED_NODES]
    if present != REQUIRED_NODES:
        errors.append("required nodes missing or out of corridor order")
    for n in nodes:
        if n["source"] not in SOURCES:
            errors.append(f"node {n['name']} has unknown source")
        if n["mainTracks"] < 1 or n["sidingTracks"] < 0:
            errors.append(f"node {n['name']} track counts invalid")
        if n["sidingTracks"] == 0 and n["sidingEffectiveLengthMM"] != 0:
            errors.append(f"node {n['name']} has a length but no siding")
        if n["sidingTracks"] > 0 and not 200_000 <= n["sidingEffectiveLengthMM"] <= 360_000:
            errors.append(f"node {n['name']} siding length outside 200_000..360_000 mm")
        if n["isTerminalClearanceStation"] != (n["clearanceTarget"] != "none"):
            errors.append(f"node {n['name']} terminal flag and clearance target disagree")
        if n["isSignalPost"] and n["isTerminalClearanceStation"]:
            errors.append(f"node {n['name']} is a signal post and a terminal")
    terminals = sorted(n["name"] for n in nodes if n["isTerminalClearanceStation"])
    if terminals != sorted(["花蓮", "玉里", "臺東", "枋寮"]):
        errors.append(f"terminal clearance stations are {terminals}")

    segs = reg["segments"]
    if len(segs) != len(nodes) - 1:
        errors.append("segment count is not node count - 1")
    for i, s in enumerate(segs):
        if i + 1 < len(nodes) and (s["from"], s["to"]) != (nodes[i]["name"], nodes[i + 1]["name"]):
            errors.append(f"segment {i} does not join neighbouring nodes")
        if s["localRunSec"] <= 0:
            errors.append(f"segment {s['from']}-{s['to']} run must be positive")
        if s["kindSource"] not in SOURCES or s["runSource"] not in SOURCES:
            errors.append(f"segment {s['from']}-{s['to']} has unknown source")
    doubles = [(s["from"], s["to"]) for s in segs if s["kind"] == "doubleTrack"]
    if doubles != [("花蓮", "吉安"), ("古莊號誌", "中央號誌")]:
        errors.append(f"double-track segments are {doubles}")

    if [t["tier"] for t in reg["tiers"]] != TIER_ORDER:
        errors.append("tiers out of order")
    for t in reg["tiers"]:
        if EXPECTED_WEIGHTS.get(t["tier"]) != t["weight"]:
            errors.append(f"tier {t['tier']} weight {t['weight']}")
        if not 1 <= t["runPercent"] <= 100:
            errors.append(f"tier {t['tier']} run percent out of range")
    percents = [t["runPercent"] for t in reg["tiers"]]
    if percents != sorted(percents):
        errors.append("higher classes must not run slower")

    car = reg["const"].get("nominalCarLengthMM", 0)
    for c in reg["consists"]:
        if c["lengthMM"] != c["cars"] * car:
            errors.append(f"consist {c['id']} length is not cars × nominalCarLengthMM")
        if c["tier"] not in TIER_ORDER:
            errors.append(f"consist {c['id']} unknown tier")
        if c["source"] != "exactMath":
            errors.append(f"consist {c['id']} length must be exactMath (derived)")
    for cid, cars in (("emu3000x12", 12), ("temu2000x8", 8), ("localx5", 5)):
        if reg["consist"].get(cid, {}).get("cars") != cars:
            errors.append(f"consist {cid} must have {cars} cars")

    ids = [s["id"] for s in reg["scenarios"]]
    if ids != [f"S{i:02d}" for i in range(1, 13)]:
        errors.append("scenarios are not S01..S12")
    holders = {}
    for kind, key in (("timetable", "timetable"), ("meetShift", "meet"), ("overtake", "overtake")):
        for sc in reg[key]:
            if sc["id"] in holders:
                errors.append(f"scenario {sc['id']} defined twice")
            holders[sc["id"]] = (kind, sc["title"])
    for entry in reg["scenarios"]:
        held = holders.get(entry["id"])
        if held is None:
            errors.append(f"scenario {entry['id']} has no input")
        elif held != (entry["kind"], entry["title"]):
            errors.append(f"scenario {entry['id']} kind or title disagrees with its input")
    if set(holders) - set(ids):
        errors.append("an input has no scenario entry")

    case_ids = [c["id"] for c in reg["cases"]]
    if case_ids != [f"C{i:02d}" for i in range(1, 17)]:
        errors.append("standard cases are not C01..C16")
    for c in reg["cases"]:
        if c["scenario"] not in holders:
            errors.append(f"case {c['id']} names unknown scenario {c['scenario']}")
    for kind in REQUIRED_KINDS + ["keepOriginalMeet", "shiftMeetNorth", "blockedNoPassingSiding", "overtakeAt", "OK"]:
        if not any(c["expected"].startswith(kind) for c in reg["cases"]):
            errors.append(f"no standard case covers {kind}")


def check_decision(reg, md, errors):
    lines = md.splitlines()
    if not lines or lines[0] != HEADING:
        errors.append("decision heading differs")
    doc = parse_decision(md)
    for c in reg["constants"]:
        if doc["constants"].get(c["name"]) != (c["value"], c["unit"], c["source"]):
            errors.append(f"decision constant row for {c['name']} differs")
    if set(doc["constants"]) != set(reg["const"]):
        errors.append("decision constant rows differ from the registry")
    want_nodes = [(n["index"], n["name"], n["line"], n["isSignalPost"], n["mainTracks"], n["sidingTracks"],
                   n["sidingEffectiveLengthMM"], n["isTerminalClearanceStation"], n["clearanceTarget"]) for n in reg["nodes"]]
    if doc["nodes"] != want_nodes:
        errors.append("decision node table differs from the registry")
    want_segs = [(s["from"], s["to"], s["kind"], s["localRunSec"], s["kindSource"]) for s in reg["segments"]]
    if doc["segments"] != want_segs:
        errors.append("decision segment table differs from the registry")
    if doc["tiers"] != {t["tier"]: (t["weight"], t["runPercent"]) for t in reg["tiers"]}:
        errors.append("decision tier table differs from the registry")
    if doc["consists"] != {c["id"]: (c["tier"], c["cars"], c["lengthMM"]) for c in reg["consists"]}:
        errors.append("decision consist table differs from the registry")
    if doc["scenarios"] != {s["id"]: (s["title"], s["kind"]) for s in reg["scenarios"]}:
        errors.append("decision scenario table differs from the registry")
    if doc["cases"] != {c["id"]: (c["scenario"], c["expected"]) for c in reg["cases"]}:
        errors.append("decision case table differs from the registry")
    if sorted(doc["pending"]) != sorted(pending_items(reg)) or len(doc["pending"]) != len(set(doc["pending"])):
        errors.append("decision pending list differs from the gameDefault values")
    if doc["pendingTopology"] != pending_topology(reg):
        errors.append(f"decision pending-topology line differs: want {pending_topology(reg)}")
    for word in ("exactMath", "publicRailwayFact", "gameDefault", "舊版功能與外部專案查核",
                 "ScheduledTraffic.swift", "Deadlock.swift", "TaiwanSouthLinkSpec"):
        if word not in md:
            errors.append(f"decision does not mention {word}")


def check_engine(engine, errors):
    if f'static let formulaVersion = "{FORMULA_VERSION}"' not in engine:
        errors.append("engine formulaVersion differs")
    for kind in REQUIRED_KINDS + REQUIRED_DECISIONS:
        if not re.search(rf"^\s*case {kind}\b", engine, re.M):
            errors.append(f"engine lacks case {kind}")
    for needle in ("a.enterSec < b.exitSec + clearance && b.enterSec < a.exitSec + clearance",
                   "(localRunSec * percent + denominator - 1) / denominator",
                   "consist.lengthMM + margin",
                   "fangliaoWeight * (fDeparture - f.plannedDepartureSec)"):
        if needle not in engine:
            errors.append(f"engine formula missing: {needle}")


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
    except (SwiftLiteralError, KeyError, IndexError, TypeError) as exc:
        return errors + [f"registry does not parse: {exc}"]
    try:
        check_registry(reg, errors)
        check_decision(reg, texts["decision"], errors)
        check_engine(texts["engine"], errors)
        for case in reg["cases"]:
            actual = case_output(reg, case)
            if actual != case["expected"]:
                errors.append(f"{case['id']}: recomputed {actual!r} != registry {case['expected']!r}")
    except (KeyError, IndexError, TypeError) as exc:
        errors.append(f"registry is malformed: {exc!r}")
    if "class TaiwanEastSouthInterlockingTests" not in texts.get("tests", ""):
        errors.append("test class missing")
    return errors


def load_texts():
    return {key: (ROOT / rel).read_text(encoding="utf-8") for key, rel in PATHS.items()}


TAMPERS = [
    ("headway 180→120", "spec", 'name: "headwayBufferSec", value: 180', 'name: "headwayBufferSec", value: 120'),
    ("opposing clearance 60→30", "spec", 'name: "opposingClearanceSec", value: 60', 'name: "opposingClearanceSec", value: 30'),
    ("berth margin 10 m→5 m", "spec", 'name: "berthSafetyMarginMM", value: 10_000', 'name: "berthSafetyMarginMM", value: 5_000'),
    ("shift penalty 240→100", "spec", 'name: "meetShiftPenaltyScore", value: 240', 'name: "meetShiftPenaltyScore", value: 100'),
    ("dwell 30→45", "spec", 'name: "stationDwellSec", value: 30', 'name: "stationDwellSec", value: 45'),
    ("car length 20 m→21 m", "spec", 'name: "nominalCarLengthMM", value: 20_000', 'name: "nominalCarLengthMM", value: 21_000'),
    ("exact constant relabelled", "spec", 'value: 2, unit: "tracks", source: .exactMath', 'value: 2, unit: "tracks", source: .gameDefault'),
    ("headway relabelled public", "spec", 'value: 180, unit: "s", source: .gameDefault', 'value: 180, unit: "s", source: .publicRailwayFact'),
    ("express weight 4→5", "spec", "tier: .expressTilt, weight: 4", "tier: .expressTilt, weight: 5"),
    ("local weight 1→2", "spec", "tier: .local, weight: 1", "tier: .local, weight: 2"),
    ("express run 80→75 %", "spec", "weight: 4, runPercent: 80", "weight: 4, runPercent: 75"),
    ("東竹 siding 220→250 m", "spec", 'name: "東竹", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 220_000', 'name: "東竹", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 250_000'),
    ("富里 gains a siding", "spec", 'name: "富里", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1', 'name: "富里", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2'),
    ("臺東 no longer terminal", "spec", 'sidingEffectiveLengthMM: 340_000, isTerminalClearanceStation: true, clearanceTarget: .depotSection, source: .gameDefault),\n        EastSouthNode(index: 13', 'sidingEffectiveLengthMM: 340_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),\n        EastSouthNode(index: 13'),
    ("古莊–中央 made single", "spec", 'to: "中央號誌", kind: .doubleTrack', 'to: "中央號誌", kind: .singleTrack'),
    ("花蓮–吉安 made single", "spec", 'to: "吉安", kind: .doubleTrack', 'to: "吉安", kind: .singleTrack'),
    ("池上–關山 run 600→480", "spec", 'to: "關山", kind: .singleTrack, localRunSec: 600', 'to: "關山", kind: .singleTrack, localRunSec: 480'),
    ("node removed", "spec", '        EastSouthNode(index: 21, name: "枋山", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 280_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),\n', ""),
    ("node order swapped", "spec", 'index: 9, name: "池上"', 'index: 9, name: "關山X"'),
    ("EMU3000 length 240→230 m", "spec", "cars: 12, lengthMM: 240_000", "cars: 12, lengthMM: 230_000"),
    ("EMU3000 cars 12→11", "spec", 'tier: .expressTilt, cars: 12, lengthMM: 240_000', 'tier: .expressTilt, cars: 11, lengthMM: 220_000'),
    ("PP retiered", "spec", 'tier: .limitedExpress, cars: 14', 'tier: .semiExpress, cars: 14'),
    ("C01 expected", "spec", 'scenario: "S01", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "OK"', 'scenario: "S01", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "FAIL"'),
    ("C04 overlap", "spec", "overlap=280)\")", "overlap=281)\")"),
    ("C07 score", "spec", "score=2160 keep=2400", "score=2161 keep=2400"),
    ("C13 delay", "spec", "delaySecOverride: 264", "delaySecOverride: 266"),
    ("C15 shift", "spec", "timeShiftLastRunSec: 280", "timeShiftLastRunSec: 279"),
    ("C16 clearing off", "spec", "timeShiftLastRunSec: 0, clearIdleTrains: true", "timeShiftLastRunSec: 0, clearIdleTrains: false"),
    ("case scenario swapped", "spec", 'id: "C10", scenario: "S10"', 'id: "C10", scenario: "S03"'),
    ("case id duplicated", "spec", 'id: "C16"', 'id: "C15"'),
    ("S04 time moved", "spec", 'EastSouthStop(node: "太麻里", arrSec: 40_500, depSec: 40_500', 'EastSouthStop(node: "太麻里", arrSec: 40_600, depSec: 40_600'),
    ("S09 not ended", "spec", "], isServiceEnded: true, clearedToStabling: false)", "], isServiceEnded: false, clearedToStabling: false)"),
    ("S07 delay", "spec", "delayedTrain: .towardFangliao, delaySec: 480", "delayedTrain: .towardFangliao, delaySec: 300"),
    ("S06 follower start", "spec", 'consist: "temu1000x8", departureSec: 32_880', 'consist: "temu1000x8", departureSec: 32_700'),
    ("scenario title", "spec", 'EastSouthScenarioEntry(id: "S11", title: "富里股道全滿溢位"', 'EastSouthScenarioEntry(id: "S11", title: "富里"'),
    ("float in spec", "spec", "static let decision = 1510", "static let decision = 1510\n    static let scale: Double = 1"),
    ("engine imports SwiftUI", "engine", "import Foundation", "import Foundation\nimport SwiftUI"),
    ("engine formula version", "engine", FORMULA_VERSION, "east-south-interlocking-v2"),
    ("engine drops an issue kind", "engine", "    case stationCapacityExceeded\n", ""),
    ("engine overlap formula", "engine", "a.enterSec < b.exitSec + clearance && b.enterSec < a.exitSec + clearance", "a.enterSec < b.exitSec && b.enterSec < a.exitSec"),
    ("decision heading", "decision", "（TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC）", "（TAIWAN-EAST-SOUTH-SPEC）"),
    ("decision case row", "decision", "| C08 | S08 |", "| C08 | S07 |"),
    ("decision constant row", "decision", "| `headwayBufferSec` | 180 |", "| `headwayBufferSec` | 150 |"),
    ("decision node row", "decision", "| 7 | 東竹 | taitungLine | 否 | 1 | 1 | 220000 |", "| 7 | 東竹 | taitungLine | 否 | 1 | 1 | 260000 |"),
    ("decision pending dropped", "decision", "- pending: `meetShiftPenaltyScore`\n", ""),
    ("decision pending topology", "decision", "- pending-topology: nodes=23", "- pending-topology: nodes=22"),
    ("decision forbidden word", "decision", "## 舊版功能與外部專案查核", "## 舊版功能與外部專案查核 " + FORBIDDEN[7]),
    ("tests forbidden path", "tests", "import XCTest", "import XCTest\n// " + FORBIDDEN[1]),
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
    return 0 if failures == 0 and len(TAMPERS) >= 32 else 1


def pending():
    reg = parse_registry(load_texts()["spec"])
    print("gameDefault values of decision 1510 (to be tuned against measured data):")
    for c in reg["constants"]:
        if c["source"] == "gameDefault":
            print(f"  constant {c['name']} = {c['value']} {c['unit']}")
    for t in reg["tiers"]:
        if t["source"] == "gameDefault":
            print(f"  tier.{t['tier']} weight={t['weight']} runPercent={t['runPercent']}")
    for n in reg["nodes"]:
        if n["source"] == "gameDefault":
            print(f"  node {n['name']} main={n['mainTracks']} siding={n['sidingTracks']} "
                  f"length={n['sidingEffectiveLengthMM']} mm")
    for s in reg["segments"]:
        if s["kindSource"] == "gameDefault":
            print(f"  segment {s['from']}-{s['to']} kind={s['kind']}")
        if s["runSource"] == "gameDefault":
            print(f"  segment {s['from']}-{s['to']} localRunSec={s['localRunSec']}")
    nodes, kinds, runs = pending_topology(reg)
    print(f"total: {len(pending_items(reg))} constants and tiers, {nodes} nodes, {kinds} segment kinds, {runs} segment runs")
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
        print(f"  {case['id']} {case['scenario']} {case_output(reg, case)}")
    print(f"check: OK ({len(reg['nodes'])} nodes, {len(reg['segments'])} segments, "
          f"{len(reg['scenarios'])} scenarios, {len(reg['cases'])} cases match)")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    return check()


if __name__ == "__main__":
    sys.exit(main())
