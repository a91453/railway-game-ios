#!/usr/bin/env python3
"""Audit of decision 1530 (MAP3D-VIADUCT-BARRIER-CATENARY-SPEC).

Reads Sources/GamePresentation/Map3DViaductBarrierCatenarySpec.swift,
Sources/GamePresentation/Map3DViaductBarrierCatenaryEngine.swift and
docs/decisions/1530.md, checks the constants, barriers, matrix, hood table,
span ladder and scenarios against the decision's tables, and recomputes the
sixteen standard cases with the engine's integer formulas, comparing each
output string exactly with the registry and the decision.

  --check     run every check (the default)
  --selftest  tamper with in-memory copies in 55 ways; each must be caught
  --pending   list every value still marked gameDefault

Python standard library only.
"""

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/Map3DViaductBarrierCatenarySpec.swift",
    "engine": "Sources/GamePresentation/Map3DViaductBarrierCatenaryEngine.swift",
    "decision": "docs/decisions/1530.md",
    "tests": "Tests/GamePresentationTests/Map3DViaductBarrierCatenaryTests.swift",
    "tool": "tools/map3d-preview/viaduct_barrier_catenary_audit.py",
}
HEADING = (
    "### 1530. 高架橋隔音牆、隧道洞門防微壓波緩衝罩與架空電車線柱自動間距／彎道加密佈設契約"
    "（MAP3D-VIADUCT-BARRIER-CATENARY-SPEC）"
)
FORMULA_VERSION = "viaduct-barrier-catenary-v1"
SOURCES = {"exactMath", "contractRule", "gameDefault"}
LINE_CLASSES = ["urbanConventional", "elevatedTrunk", "highSpeed"]
SENSITIVITIES = ["industrialOpen", "generalResidential", "hospitalSchoolDense"]
BARRIERS = ["none", "lowParapet110cm", "absorptiveWall240cm", "semiEnclosedHood360cm", "fullAcousticTube"]
NAMED_HEIGHTS = {"lowParapet110cm": 110, "absorptiveWall240cm": 240, "semiEnclosedHood360cm": 360}
EXPECTED_CONSTANTS = {
    "maxStaggerDevCm": ("cm", "contractRule", 30),
    "cmPerMetre": ("cm", "exactMath", 100),
    "sagittaDivisor": ("ratio", "exactMath", 8),
    "portalMinTracks": ("tracks", "contractRule", 2),
    "maxTracks": ("tracks", "contractRule", 4),
    "conventionalMaxKmh": ("kmh", "gameDefault", None),
    "fullTubeMinSpeedKmh": ("kmh", "gameDefault", None),
    "hoodTurnoutClearM": ("m", "gameDefault", None),
    "hoodPlatformClearM": ("m", "gameDefault", None),
}
REQUIRED_OUTPUTS = [
    "semiEnclosedHood360cm", "fullAcousticTube", "+steelTruss", "+airportCap", "none@0cm",
    "why=fit", "why=notRequired", "why=turnoutThroat", "why=platformEnd", "len=34m",
    "cantileverSingle", "portalGantry", "catenary(thirdRail", "radiusTooTight", "anchors=480m/520m",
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
    re.compile(r"^\s*import\s+(SwiftUI|UIKit|AppKit|Metal|SpriteKit|SceneKit|RealityKit|GameCore)\b", re.M),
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
        "constants": static_array(spec, "constants", "VBCConstant"),
        "lineClasses": static_array(spec, "lineClassRules", "VBCLineClassRule"),
        "barriers": static_array(spec, "barrierRules", "VBCBarrierRule"),
        "matrix": static_array(spec, "barrierMatrix", "VBCBarrierMatrixRow"),
        "hoodRows": static_array(spec, "hoodRows", "VBCHoodRow"),
        "hoodLadder": static_array(spec, "hoodLadderM", "Int"),
        "spanLadder": static_array(spec, "spanLadderM", "Int"),
        "scenarios": static_array(spec, "scenarios", "VBCScenario"),
        "cases": static_array(spec, "standardCases", "VBCStandardCase"),
    }
    reg["const"] = {c["name"]: c["value"] for c in reg["constants"]}
    reg["line"] = {r["lineClass"]: r for r in reg["lineClasses"]}
    reg["barrier"] = {b["type"]: b for b in reg["barriers"]}
    reg["cell"] = {(m["lineClass"], m["sensitivity"]): m["barrier"] for m in reg["matrix"]}
    reg["scenario"] = {s["id"]: s for s in reg["scenarios"]}
    return reg


# ---------------------------------------------------------------- engine


def rank(reg, barrier):
    return reg["barrier"].get(barrier, {}).get("rank", 0)


def height(reg, barrier):
    return reg["barrier"].get(barrier, {}).get("heightCm", 0)


def barrier_step_down(reg, barrier):
    below = rank(reg, barrier) - 1
    for b in reg["barriers"]:
        if b["rank"] == below:
            return b["type"]
    return None


def select_barriers(reg, line_class, speed, viaduct):
    cap = viaduct["airportHeightCapCm"]
    if cap is not None and cap < 0:
        return f"barrier(invalid,cap={cap})"
    rule = reg["line"][line_class]
    full_tube = (line_class == "highSpeed" and speed >= reg["const"]["fullTubeMinSpeedKmh"]
                 and viaduct["left"] == "hospitalSchoolDense" and viaduct["right"] == "hospitalSchoolDense")

    def side(sensitivity):
        barrier = "fullAcousticTube" if full_tube else reg["cell"].get((line_class, sensitivity), "none")
        reason = "fullTube" if full_tube else "matrix"
        if viaduct["structure"] == "steelTrussBridge" and rank(reg, barrier) > rank(reg, "lowParapet110cm"):
            barrier = "lowParapet110cm"
            reason += "+steelTruss"
        if cap is not None and height(reg, barrier) > cap:
            while height(reg, barrier) > cap:
                lower = barrier_step_down(reg, barrier)
                if lower is None:
                    break
                barrier = lower
            reason += "+airportCap"
        extra = reg["barrier"].get(barrier, {}).get("extraClearanceCm", 0)
        return f"{barrier}@{height(reg, barrier)}cm/clr{rule['deckClearanceCm'] + extra}/{reason}"

    return f"barrier(L={side(viaduct['left'])},R={side(viaduct['right'])})"


def hood_table(reg, speed, length):
    if speed <= reg["const"]["conventionalMaxKmh"]:
        return 0
    for row in reg["hoodRows"]:
        if speed >= row["minSpeedKmh"] and length >= row["minTunnelM"]:
            return row["hoodM"]
    return 0


def hood_step_down(reg, length):
    ladder = reg["hoodLadder"]
    if length not in ladder or ladder.index(length) + 1 >= len(ladder):
        return 0
    return ladder[ladder.index(length) + 1]


def turnout_clear(reg, length, tunnel):
    distance = tunnel["turnoutThroatDistanceM"]
    return length <= 0 or distance is None or length + reg["const"]["hoodTurnoutClearM"] <= distance


def platform_clear(reg, length, tunnel):
    distance = tunnel["platformEndDistanceM"]
    return length <= 0 or distance is None or length + reg["const"]["hoodPlatformClearM"] <= distance


def plan_hood(reg, speed, tunnel):
    table = hood_table(reg, speed, tunnel["tunnelLengthM"])
    want = hood_step_down(reg, table) if tunnel["trackBed"] == "ballast" else table
    if want == 0:
        return f"hood(len=0m,table={table}m,want=0m,why=notRequired)"
    length = 0
    for rung in reg["hoodLadder"]:
        if rung <= want and turnout_clear(reg, rung, tunnel) and platform_clear(reg, rung, tunnel):
            length = rung
            break
    if length == want:
        why = "fit"
    elif not turnout_clear(reg, want, tunnel):
        why = "turnoutThroat"
    else:
        why = "platformEnd"
    return f"hood(len={length}m,table={table}m,want={want}m,why={why})"


def sagitta_cm(reg, span, radius):
    if radius <= 0:
        return 0
    numerator = reg["const"]["cmPerMetre"] * span * span
    denominator = reg["const"]["sagittaDivisor"] * radius
    return (numerator + denominator - 1) // denominator


def span_ladder(reg, line_class):
    base = reg["line"][line_class]["baseSpanM"]
    return [s for s in reg["spanLadder"] if s <= base]


def mast_positions(length, span, neutral):
    breaks = [0] + ([neutral["startM"], neutral["endM"]] if neutral else []) + [length]
    result = []
    for start, end in zip(breaks, breaks[1:]):
        if end <= start:
            continue
        at = start
        while at < end:
            if not result or result[-1] != at:
                result.append(at)
            at += span
        if not result or result[-1] != end:
            result.append(end)
    return result


def plan_catenary(reg, line_class, traction, tracks, radius, length, neutral):
    if traction == "thirdRail":
        return "catenary(thirdRail,masts=0,posts=0,anchors=none)"
    if tracks < 1 or tracks > reg["const"]["maxTracks"]:
        return f"catenary(invalid,tracks={tracks})"
    if radius < 0:
        return f"catenary(invalid,R={radius})"
    if length <= 0:
        return f"catenary(invalid,section={length})"
    if neutral and not 0 <= neutral["startM"] < neutral["endM"] <= length:
        return f"catenary(invalid,neutral={neutral['startM']}-{neutral['endM']})"
    limit = reg["const"]["maxStaggerDevCm"]
    ladder = span_ladder(reg, line_class)
    fits = [s for s in ladder if sagitta_cm(reg, s, radius) <= limit]
    if not fits:
        shortest = ladder[-1] if ladder else 0
        return f"catenary(radiusTooTight,R={radius}m,sag{shortest}={sagitta_cm(reg, shortest, radius)}cm,masts=0)"
    span = fits[0]
    kind = "portalGantry" if tracks >= reg["const"]["portalMinTracks"] else "cantileverSingle"
    masts = mast_positions(length, span, neutral)
    posts = len(masts) * (2 if kind == "portalGantry" else 1)
    anchors = f"{neutral['startM']}m/{neutral['endM']}m" if neutral else "none"
    return (f"catenary({kind},span={span}m,sag={sagitta_cm(reg, span, radius)}cm,"
            f"masts={len(masts)},posts={posts},anchors={anchors})")


def pick(override, value):
    return value if override is None else override


def case_output(reg, case):
    sc = reg["scenario"].get(case["scenario"])
    if sc is None:
        return f"unknownScenario({case['scenario']})"
    speed = pick(case["speedOverrideKmh"], sc["designSpeedKmh"])
    radius = pick(case["radiusOverrideM"], sc["curveRadiusM"])
    if sc["viaduct"] is None:
        barrier = "barrier(n/a)"
    else:
        viaduct = dict(sc["viaduct"])
        viaduct["airportHeightCapCm"] = pick(case["heightCapOverrideCm"], viaduct["airportHeightCapCm"])
        barrier = select_barriers(reg, sc["lineClass"], speed, viaduct)
    if sc["tunnel"] is None:
        hood = "hood(n/a)"
    else:
        tunnel = dict(sc["tunnel"])
        tunnel["turnoutThroatDistanceM"] = pick(case["turnoutOverrideM"], tunnel["turnoutThroatDistanceM"])
        hood = plan_hood(reg, speed, tunnel)
    catenary = plan_catenary(reg, sc["lineClass"], sc["traction"], sc["tracks"], radius,
                             sc["sectionLengthM"], sc["neutralSection"])
    return f"{barrier} ; {hood} ; {catenary}"


# ----------------------------------------------------------------- check


def number(text):
    return int(text.replace("_", "").replace(",", ""))


def parse_decision(md):
    out = {"constants": {}, "lineClasses": {}, "barriers": {}, "matrix": {}, "hoodRows": [], "hoodLadder": None,
           "spanLadder": None, "scenarios": {}, "cases": {}, "pending": []}
    for line in md.splitlines():
        m = re.match(r"^\| `(\w+)` \| (-?[\d_,]+) \| (cm|m|kmh|ratio|tracks) \| (\w+) \|", line)
        if m:
            out["constants"][m.group(1)] = (number(m.group(2)), m.group(3), m.group(4))
            continue
        m = re.match(r"^\| (urbanConventional|elevatedTrunk|highSpeed) \| (\d+) \| (\d+) \| (\w+) \|", line)
        if m:
            out["lineClasses"][m.group(1)] = (int(m.group(2)), int(m.group(3)), m.group(4))
            continue
        m = re.match(r"^\| (urbanConventional|elevatedTrunk|highSpeed) \| `(\w+)` \| `(\w+)` \| `(\w+)` \|", line)
        if m:
            out["matrix"][m.group(1)] = (m.group(2), m.group(3), m.group(4))
            continue
        m = re.match(r"^\| `(\w+)` \| (\d) \| (\d+) \| (\d+) \| (是|否) \| (\w+) \|", line)
        if m:
            out["barriers"][m.group(1)] = (int(m.group(2)), int(m.group(3)), int(m.group(4)), m.group(5) == "是",
                                           m.group(6))
            continue
        m = re.match(r"^\| 洞門 (\d+) \| ([\d_,]+) \| (\d+) \|", line)
        if m:
            out["hoodRows"].append((int(m.group(1)), number(m.group(2)), int(m.group(3))))
            continue
        m = re.match(r"^- (hoodLadderM|spanLadderM): `([\d, ]+)`", line)
        if m:
            key = "hoodLadder" if m.group(1) == "hoodLadderM" else "spanLadder"
            out[key] = [int(v) for v in m.group(2).split(",")]
            continue
        m = re.match(r"^\| (S\d\d) \| ([^|]+?) \|", line)
        if m:
            out["scenarios"][m.group(1)] = m.group(2).strip()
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
    return out


def pending_items(reg):
    items = [c["name"] for c in reg["constants"] if c["source"] == "gameDefault"]
    items += [f"lineClass.{r['lineClass']}" for r in reg["lineClasses"] if r["source"] == "gameDefault"]
    items += [f"barrier.{b['type']}" for b in reg["barriers"] if b["source"] == "gameDefault"]
    items += [f"matrix.{m['lineClass']}.{m['sensitivity']}" for m in reg["matrix"] if m["source"] == "gameDefault"]
    items += [f"hood.{r['minSpeedKmh']}.{r['minTunnelM']}" for r in reg["hoodRows"] if r["source"] == "gameDefault"]
    items += ["hoodLadderM", "spanLadderM"]
    return items


def check_registry(reg, errors):
    names = [c["name"] for c in reg["constants"]]
    if len(names) != len(set(names)):
        errors.append("duplicate constant name")
    if set(names) != set(EXPECTED_CONSTANTS):
        errors.append(f"constants are {sorted(names)}")
    for c in reg["constants"]:
        want = EXPECTED_CONSTANTS.get(c["name"])
        if c["source"] not in SOURCES:
            errors.append(f"constant {c['name']} has unknown source {c['source']}")
        if c["value"] <= 0:
            errors.append(f"constant {c['name']} must be positive")
        if want is None:
            continue
        unit, source, value = want
        if c["unit"] != unit:
            errors.append(f"constant {c['name']} unit {c['unit']} != {unit}")
        if c["source"] != source:
            errors.append(f"constant {c['name']} source {c['source']} != {source}")
        if value is not None and c["value"] != value:
            errors.append(f"constant {c['name']} must stay {value}")

    if [r["lineClass"] for r in reg["lineClasses"]] != LINE_CLASSES:
        errors.append("line class rules are not urbanConventional, elevatedTrunk, highSpeed")
    spans = {r["lineClass"]: r["baseSpanM"] for r in reg["lineClasses"]}
    if spans != {"urbanConventional": 50, "elevatedTrunk": 50, "highSpeed": 55}:
        errors.append(f"base spans are {spans} (conventional 50 m, high speed 55 m)")
    for r in reg["lineClasses"]:
        if r["source"] not in SOURCES or r["deckClearanceCm"] <= 0:
            errors.append(f"line class {r['lineClass']} invalid")
        if r["baseSpanM"] not in reg["spanLadder"]:
            errors.append(f"line class {r['lineClass']} base span not on the ladder")

    if [b["type"] for b in reg["barriers"]] != BARRIERS:
        errors.append("barrier rules are not none..fullAcousticTube in order")
    if [b["rank"] for b in reg["barriers"]] != list(range(len(reg["barriers"]))):
        errors.append("barrier ranks are not 0..4 in order")
    heights = [b["heightCm"] for b in reg["barriers"]]
    if heights != sorted(heights) or len(set(heights)) != len(heights):
        errors.append("barrier heights do not rise strictly with rank")
    for name, value in NAMED_HEIGHTS.items():
        if reg["barrier"].get(name, {}).get("heightCm") != value:
            errors.append(f"barrier {name} height is not the {value} cm its name says")
    for b in reg["barriers"]:
        if b["source"] not in SOURCES:
            errors.append(f"barrier {b['type']} has unknown source")
        if b["outwardHood"] != (b["rank"] >= 3):
            errors.append(f"barrier {b['type']} outward hood flag wrong (only the hood and the tube hang outward)")
        if b["outwardHood"] != (b["extraClearanceCm"] > 0):
            errors.append(f"barrier {b['type']} extra clearance and outward hood disagree")
    if reg["barrier"].get("none", {}).get("heightCm") != 0:
        errors.append("barrier none must be 0 cm")

    cells = [(m["lineClass"], m["sensitivity"]) for m in reg["matrix"]]
    if cells != [(l, s) for l in LINE_CLASSES for s in SENSITIVITIES]:
        errors.append("barrier matrix is not the 3 × 3 cells in order")
    for line_class in LINE_CLASSES:
        ranks = [rank(reg, reg["cell"].get((line_class, s), "none")) for s in SENSITIVITIES]
        if ranks != sorted(ranks):
            errors.append(f"matrix row {line_class} does not rise with sensitivity")
        if min(ranks) < 1:
            errors.append(f"matrix row {line_class} leaves a viaduct side without a parapet")
    for s in SENSITIVITIES:
        ranks = [rank(reg, reg["cell"].get((l, s), "none")) for l in LINE_CLASSES]
        if ranks != sorted(ranks):
            errors.append(f"matrix column {s} does not rise with line class")
    if any(m["barrier"] == "fullAcousticTube" for m in reg["matrix"]):
        errors.append("the full tube is a both-sides rule, not a matrix cell")

    ladder = reg["hoodLadder"]
    if ladder != sorted(ladder, reverse=True) or ladder[-1:] != [0] or len(set(ladder)) != len(ladder):
        errors.append("hood ladder must fall strictly to 0")
    if ladder[:3] != [34, 22, 12]:
        errors.append("hood ladder must be 34, 22, 12, 0 m")
    conventional = reg["const"].get("conventionalMaxKmh", 0)
    for r in reg["hoodRows"]:
        if r["hoodM"] not in ladder or r["hoodM"] == 0:
            errors.append(f"hood row {r['minSpeedKmh']}/{r['minTunnelM']} length not on the ladder")
        if r["minSpeedKmh"] <= conventional:
            errors.append(f"hood row {r['minSpeedKmh']} km/h reaches a conventional line")
        if r["source"] not in SOURCES:
            errors.append("hood row has unknown source")
    if [r["minSpeedKmh"] for r in reg["hoodRows"]] != sorted([r["minSpeedKmh"] for r in reg["hoodRows"]], reverse=True):
        errors.append("hood rows are not fastest first")
    if hood_table(reg, 300, 5000) != 34 or hood_table(reg, 260, 1000) != 22 or hood_table(reg, 200, 999) != 0:
        errors.append("hood table: 300 km/h × 5 km must be 34 m, 260 × 1 km 22 m, 200 × 999 m none")

    spans = reg["spanLadder"]
    if spans != sorted(spans, reverse=True) or len(set(spans)) != len(spans):
        errors.append("span ladder must fall strictly")
    if not {25, 30, 35, 40, 50, 55} <= set(spans) or min(spans) != 25:
        errors.append("span ladder must hold 55, 50, 40, 35, 30 and end at 25 m")

    ids = [s["id"] for s in reg["scenarios"]]
    if ids != [f"S{i:02d}" for i in range(1, 13)]:
        errors.append("scenarios are not S01..S12")
    for s in reg["scenarios"]:
        if s["lineClass"] not in LINE_CLASSES or s["traction"] not in ("overheadCatenary", "thirdRail"):
            errors.append(f"scenario {s['id']} line class or traction unknown")
        if s["sectionLengthM"] <= 0 or s["designSpeedKmh"] <= 0:
            errors.append(f"scenario {s['id']} has no length or speed")
    third = [s["id"] for s in reg["scenarios"] if s["traction"] == "thirdRail"]
    if third != ["S03"]:
        errors.append(f"the third-rail scenario must be S03 alone, is {third}")

    case_ids = [c["id"] for c in reg["cases"]]
    if case_ids != [f"C{i:02d}" for i in range(1, 17)]:
        errors.append("standard cases are not C01..C16")
    for c in reg["cases"]:
        if c["scenario"] not in reg["scenario"]:
            errors.append(f"case {c['id']} names unknown scenario {c['scenario']}")
    if set(reg["scenario"]) - {c["scenario"] for c in reg["cases"]}:
        errors.append("a scenario has no standard case")
    for word in REQUIRED_OUTPUTS:
        if not any(word in c["expected"] for c in reg["cases"]):
            errors.append(f"no standard case covers {word}")


def check_decision(reg, md, errors):
    lines = md.splitlines()
    if not lines or lines[0] != HEADING:
        errors.append("decision heading differs")
    doc = parse_decision(md)
    if doc["constants"] != {c["name"]: (c["value"], c["unit"], c["source"]) for c in reg["constants"]}:
        errors.append("decision constant table differs from the registry")
    if doc["lineClasses"] != {r["lineClass"]: (r["baseSpanM"], r["deckClearanceCm"], r["source"]) for r in reg["lineClasses"]}:
        errors.append("decision line class table differs from the registry")
    if doc["barriers"] != {b["type"]: (b["rank"], b["heightCm"], b["extraClearanceCm"], b["outwardHood"], b["source"])
                           for b in reg["barriers"]}:
        errors.append("decision barrier table differs from the registry")
    want_matrix = {l: tuple(reg["cell"].get((l, s)) for s in SENSITIVITIES) for l in LINE_CLASSES}
    if doc["matrix"] != want_matrix:
        errors.append("decision matrix differs from the registry")
    if doc["hoodRows"] != [(r["minSpeedKmh"], r["minTunnelM"], r["hoodM"]) for r in reg["hoodRows"]]:
        errors.append("decision hood table differs from the registry")
    if doc["hoodLadder"] != reg["hoodLadder"] or doc["spanLadder"] != reg["spanLadder"]:
        errors.append("decision ladders differ from the registry")
    if doc["scenarios"] != {s["id"]: s["title"] for s in reg["scenarios"]}:
        errors.append("decision scenario table differs from the registry")
    if doc["cases"] != {c["id"]: (c["scenario"], c["expected"]) for c in reg["cases"]}:
        errors.append("decision case table differs from the registry")
    if sorted(doc["pending"]) != sorted(pending_items(reg)) or len(doc["pending"]) != len(set(doc["pending"])):
        errors.append("decision pending list differs from the gameDefault values")
    for word in ("exactMath", "contractRule", "gameDefault", "舊版功能與外部專案查核", "Map3DViaducts",
                 "Map3DRoadTunnelTests", "Map3DTrackLayoutTests", "TractionPowerNeutralSection",
                 "TunnelAerodynamicsSafety", ".glb"):
        if word not in md:
            errors.append(f"decision does not mention {word}")


def check_engine(engine, errors):
    if f'static let formulaVersion = "{FORMULA_VERSION}"' not in engine:
        errors.append("engine formulaVersion differs")
    for kind in ("cantileverSingle", "portalGantry", "thirdRail", "radiusTooTight", "invalid",
                 "notRequired", "fit", "turnoutThroat", "platformEnd"):
        if not re.search(rf"^\s*case {kind}\b", engine, re.M):
            errors.append(f"engine lacks case {kind}")
    for needle in ("(numerator + denominator - 1) / denominator",
                   'Registry.constant("cmPerMetre") * spanM * spanM',
                   'Registry.constant("sagittaDivisor") * radiusM',
                   "if traction == .thirdRail {",
                   "lengthM + Registry.constant(\"hoodTurnoutClearM\") <= distance",
                   "tunnel.trackBed == .ballast ? stepDown(table) : table",
                   "rank(type) > rank(.lowParapet110cm)"):
        if needle not in engine:
            errors.append(f"engine formula missing: {needle}")
    third = engine.find("if traction == .thirdRail {")
    tracks = engine.find("if tracks < 1 ||")
    if third < 0 or tracks < 0 or third > tracks:
        errors.append("engine must refuse a third rail before any other check")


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
    tests = texts.get("tests", "")
    if "final class Map3DViaductBarrierCatenaryTests" not in tests:
        errors.append("test class missing")
    else:
        try:
            for case in reg["cases"]:
                if f'"{case["id"]}": "{case["expected"]}"' not in tests:
                    errors.append(f"tests' Python output for {case['id']} differs")
        except (KeyError, TypeError):
            pass
    return errors


def load_texts():
    return {key: (ROOT / rel).read_text(encoding="utf-8") for key, rel in PATHS.items()}


TAMPERS = [
    ("stagger limit 30→35 cm", "spec", 'name: "maxStaggerDevCm", value: 30', 'name: "maxStaggerDevCm", value: 35'),
    ("stagger relabelled gameDefault", "spec", 'value: 30, unit: "cm", source: .contractRule', 'value: 30, unit: "cm", source: .gameDefault'),
    ("sagitta divisor 8→6", "spec", 'name: "sagittaDivisor", value: 8', 'name: "sagittaDivisor", value: 6'),
    ("cm per metre 100→10", "spec", 'name: "cmPerMetre", value: 100', 'name: "cmPerMetre", value: 10'),
    ("portal from 3 tracks", "spec", 'name: "portalMinTracks", value: 2', 'name: "portalMinTracks", value: 3'),
    ("five tracks allowed", "spec", 'name: "maxTracks", value: 4', 'name: "maxTracks", value: 5'),
    ("conventional limit 130→200", "spec", 'name: "conventionalMaxKmh", value: 130', 'name: "conventionalMaxKmh", value: 200'),
    ("full tube from 280", "spec", 'name: "fullTubeMinSpeedKmh", value: 300', 'name: "fullTubeMinSpeedKmh", value: 280'),
    ("turnout clearance 20→15", "spec", 'name: "hoodTurnoutClearM", value: 20', 'name: "hoodTurnoutClearM", value: 15'),
    ("platform clearance 10→5", "spec", 'name: "hoodPlatformClearM", value: 10', 'name: "hoodPlatformClearM", value: 5'),
    ("high-speed span 55→50", "spec", "lineClass: .highSpeed, baseSpanM: 55", "lineClass: .highSpeed, baseSpanM: 50"),
    ("urban span 50→55", "spec", "lineClass: .urbanConventional, baseSpanM: 50", "lineClass: .urbanConventional, baseSpanM: 55"),
    ("trunk clearance 280→300", "spec", "baseSpanM: 50, deckClearanceCm: 280", "baseSpanM: 50, deckClearanceCm: 300"),
    ("absorptive wall 240→250", "spec", "rank: 2, heightCm: 240", "rank: 2, heightCm: 250"),
    ("hood 360 loses its overhang", "spec", "heightCm: 360, extraClearanceCm: 120, outwardHood: true", "heightCm: 360, extraClearanceCm: 0, outwardHood: false"),
    ("tube 820→700", "spec", "heightCm: 820", "heightCm: 700"),
    ("ranks swapped", "spec", "type: .semiEnclosedHood360cm, rank: 3", "type: .semiEnclosedHood360cm, rank: 4"),
    ("matrix hospital trunk → wall", "spec", "lineClass: .elevatedTrunk, sensitivity: .hospitalSchoolDense, barrier: .semiEnclosedHood360cm", "lineClass: .elevatedTrunk, sensitivity: .hospitalSchoolDense, barrier: .absorptiveWall240cm"),
    ("matrix industrial → none", "spec", "lineClass: .urbanConventional, sensitivity: .industrialOpen, barrier: .lowParapet110cm", "lineClass: .urbanConventional, sensitivity: .industrialOpen, barrier: .none"),
    ("matrix gets a tube", "spec", "lineClass: .highSpeed, sensitivity: .hospitalSchoolDense, barrier: .semiEnclosedHood360cm", "lineClass: .highSpeed, sensitivity: .hospitalSchoolDense, barrier: .fullAcousticTube"),
    ("hood 34 m → 30 m", "spec", "minTunnelM: 5_000, hoodM: 34", "minTunnelM: 5_000, hoodM: 30"),
    ("hood row from 1 km → 2 km", "spec", "minSpeedKmh: 260, minTunnelM: 1_000", "minSpeedKmh: 260, minTunnelM: 2_000"),
    ("hood row reaches 120 km/h", "spec", "minSpeedKmh: 200, minTunnelM: 1_000", "minSpeedKmh: 120, minTunnelM: 1_000"),
    ("hood ladder loses 12 m", "spec", "hoodLadderM: [Int] = [34, 22, 12, 0]", "hoodLadderM: [Int] = [34, 22, 0]"),
    ("span ladder gains 45 m", "spec", "spanLadderM: [Int] = [55, 50, 40, 35, 30, 25]", "spanLadderM: [Int] = [55, 50, 45, 40, 35, 30, 25]"),
    ("span ladder loses 25 m", "spec", "spanLadderM: [Int] = [55, 50, 40, 35, 30, 25]", "spanLadderM: [Int] = [55, 50, 40, 35, 30]"),
    ("Ginza on catenary", "spec", 'lineClass: .urbanConventional, traction: .thirdRail', 'lineClass: .urbanConventional, traction: .overheadCatenary'),
    ("S04 radius 300→400", "spec", "curveRadiusM: 300, sectionLengthM: 300", "curveRadiusM: 400, sectionLengthM: 300"),
    ("S06 turnout 30→45", "spec", "turnoutThroatDistanceM: 30", "turnoutThroatDistanceM: 45"),
    ("S12 slab", "spec", "tunnelLengthM: 6_000, trackBed: .ballast", "tunnelLengthM: 6_000, trackBed: .slab"),
    ("S05 concrete", "spec", "structure: .steelTrussBridge", "structure: .concreteViaduct"),
    ("S07 cap 300→400", "spec", "airportHeightCapCm: 300", "airportHeightCapCm: 400"),
    ("S08 neutral moved", "spec", "VBCNeutralSection(startM: 480, endM: 520)", "VBCNeutralSection(startM: 470, endM: 520)"),
    ("S10 single track", "spec", "tracks: 4, designSpeedKmh: 100", "tracks: 1, designSpeedKmh: 100"),
    ("C01 expected", "spec", "masts=21,posts=42", "masts=20,posts=40"),
    ("C14 radius 261→260", "spec", "radiusOverrideM: 261", "radiusOverrideM: 260"),
    ("C07 turnout 32→31", "spec", "turnoutOverrideM: 32", "turnoutOverrideM: 31"),
    ("C15 speed 250→190", "spec", "speedOverrideKmh: 250", "speedOverrideKmh: 190"),
    ("case scenario swapped", "spec", 'id: "C10", scenario: "S08"', 'id: "C10", scenario: "S05"'),
    ("case id duplicated", "spec", 'id: "C16"', 'id: "C15"'),
    ("float in spec", "spec", "static let decision = 1530", "static let decision = 1530\n    static let scale: Double = 1"),
    ("engine imports SceneKit", "engine", "import Foundation", "import Foundation\nimport SceneKit"),
    ("engine formula version", "engine", FORMULA_VERSION, "viaduct-barrier-catenary-v2"),
    ("engine rounds sagitta down", "engine", "(numerator + denominator - 1) / denominator", "numerator / denominator"),
    ("engine third rail checked late", "engine", "        // A third rail comes first: whatever else the input says, no mast.\n        if traction == .thirdRail {\n            return refused(.thirdRail, \"\")\n        }\n", ""),
    ("engine drops truss rule", "engine", "rank(type) > rank(.lowParapet110cm)", "rank(type) > rank(.fullAcousticTube)"),
    ("decision heading", "decision", "（MAP3D-VIADUCT-BARRIER-CATENARY-SPEC）", "（MAP3D-SPEC）"),
    ("decision case row", "decision", "| C08 | S07 |", "| C08 | S06 |"),
    ("decision constant row", "decision", "| `hoodTurnoutClearM` | 20 |", "| `hoodTurnoutClearM` | 25 |"),
    ("decision matrix row", "decision", "| highSpeed | `absorptiveWall240cm` | `absorptiveWall240cm` | `semiEnclosedHood360cm` |", "| highSpeed | `absorptiveWall240cm` | `semiEnclosedHood360cm` | `semiEnclosedHood360cm` |"),
    ("decision hood row", "decision", "| 洞門 260 | 5000 | 34 |", "| 洞門 260 | 5000 | 30 |"),
    ("decision pending dropped", "decision", "- pending: `hoodPlatformClearM`\n", ""),
    ("decision forbidden word", "decision", "## 舊版功能與外部專案查核", "## 舊版功能與外部專案查核 " + FORBIDDEN[7]),
    ("tests forbidden path", "tests", "import XCTest", "import XCTest\n// " + FORBIDDEN[1]),
    ("tests Python output", "tests", '"C13": "barrier(n/a) ; hood(n/a) ; catenary(radiusTooTight,R=250m,sag25=32cm,masts=0)"', '"C13": "barrier(n/a) ; hood(n/a) ; catenary(radiusTooTight,R=250m,sag25=31cm,masts=0)"'),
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
    print("gameDefault values of decision 1530 (to be tuned against measured data):")
    for c in reg["constants"]:
        if c["source"] == "gameDefault":
            print(f"  constant {c['name']} = {c['value']} {c['unit']}")
    for r in reg["lineClasses"]:
        if r["source"] == "gameDefault":
            print(f"  lineClass.{r['lineClass']} baseSpan={r['baseSpanM']} m deckClearance={r['deckClearanceCm']} cm")
    for b in reg["barriers"]:
        if b["source"] == "gameDefault":
            print(f"  barrier.{b['type']} height={b['heightCm']} cm extraClearance={b['extraClearanceCm']} cm")
    for m in reg["matrix"]:
        if m["source"] == "gameDefault":
            print(f"  matrix.{m['lineClass']}.{m['sensitivity']} = {m['barrier']}")
    for r in reg["hoodRows"]:
        if r["source"] == "gameDefault":
            print(f"  hood.{r['minSpeedKmh']}.{r['minTunnelM']} = {r['hoodM']} m")
    print(f"  hoodLadderM = {reg['hoodLadder']} m")
    print(f"  spanLadderM = {reg['spanLadder']} m")
    print(f"total: {len(pending_items(reg))} pending items")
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
    print(f"check: OK ({len(reg['barriers'])} barriers, {len(reg['matrix'])} matrix cells, "
          f"{len(reg['hoodRows'])} hood rows, {len(reg['scenarios'])} scenarios, {len(reg['cases'])} cases match)")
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
