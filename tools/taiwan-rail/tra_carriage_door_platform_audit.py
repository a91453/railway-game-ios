#!/usr/bin/env python3
"""Audit of decision 1529 (TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC).

Reads Sources/GamePresentation/TraCarriageDoorPlatformSpec.swift,
Sources/GamePresentation/TraCarriageDoorPlatformEngine.swift and
docs/decisions/1529.md, checks the vehicles, formations, platforms,
constants and scenarios against the decision's tables, and recomputes the
sixteen standard cases with the engine's integer formulas, comparing each
output string exactly with the registry and the decision.

  --check     run every check (the default)
  --selftest  tamper with in-memory copies in 49 ways; each must be caught
  --pending   list every value still marked gameDefault

Python standard library only.
"""

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/TraCarriageDoorPlatformSpec.swift",
    "engine": "Sources/GamePresentation/TraCarriageDoorPlatformEngine.swift",
    "decision": "docs/decisions/1529.md",
    "tests": "Tests/GamePresentationTests/TraCarriageDoorPlatformTests.swift",
    "tool": "tools/taiwan-rail/tra_carriage_door_platform_audit.py",
}
HEADING = (
    "### 1529. 台鐵區間快／EMU3000／普悠瑪／PP 推拉式編組車門對應、月台車廂引導牌與騰雲座艙停靠位置契約"
    "（TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC）"
)
FORMULA_VERSION = "tra-carriage-door-platform-v1"
SOURCES = {"exactMath", "publicRailwayFact", "gameDefault"}
FORMATION_ORDER = ["emu500Quad", "emu800Commuter", "emu900Commuter", "puyumaTilting", "emu3000Express", "ppChuKuang12"]
# (vehicles, declared length m, doors a side over the whole set)
FORMATION_FACTS = {
    "emu500Quad": (4, 80, 12),
    "emu800Commuter": (8, 160, 24),
    "emu900Commuter": (10, 200, 30),
    "puyumaTilting": (8, 162, 14),
    "emu3000Express": (12, 240, 24),
    "ppChuKuang12": (14, 276, 24),
}
EXACT_CONSTANTS = {
    "permilleDenominator": 1_000, "secondsPerMinute": 60, "centimetresPerMetre": 100,
    "loadScale": 1_000_000_000, "maxOverhangVehicles": 1,
}
GAME_DEFAULT_CONSTANTS = [
    "wideDoorFlowPerMinute", "narrowDoorFlowPerMinute", "wideDoorMinimumWidthCm", "nearCarsPerAccess",
    "unguidedConcentrationPermille", "guidedConcentrationPermille", "businessSharePermille",
    "doorCycleSec", "minimumDwellSec",
]
GRADE_ORDER = ["special", "first", "second", "third", "simple"]
REQUIRED_PREFIXES = [
    "allDoorsOpen", "selectiveDoorOperation", "rejected(overhang)", "rejected(overhang,accessibleOff)", "crowd",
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
        "constants": static_array(spec, "constants", "TraDoorConstant"),
        "carTypes": static_array(spec, "carTypes", "TraCarType"),
        "formations": static_array(spec, "formations", "TraFormation"),
        "grades": static_array(spec, "grades", "TraPlatformGradeRule"),
        "platforms": static_array(spec, "platforms", "TraPlatform"),
        "scenarios": static_array(spec, "scenarios", "TraDockingScenario"),
        "cases": static_array(spec, "standardCases", "TraDoorStandardCase"),
    }
    reg["const"] = {c["name"]: c["value"] for c in reg["constants"]}
    reg["carType"] = {c["id"]: c for c in reg["carTypes"]}
    reg["formation"] = {f["id"]: f for f in reg["formations"]}
    reg["grade"] = {g["grade"]: g for g in reg["grades"]}
    reg["platform"] = {p["id"]: p for p in reg["platforms"]}
    reg["scenario"] = {s["id"]: s for s in reg["scenarios"]}
    return reg


# ---------------------------------------------------------------- engine


def floor_div(a, b):
    return a // b


def ceil_div(a, b):
    return -((-a) // b)


def layout(reg, formation, head):
    """Each vehicle as (number, car type, start cm, end cm, [door centres cm])."""
    cars = []
    pos = head
    for number, type_id in enumerate(formation["cars"], 1):
        ct = reg["carType"][type_id]
        start = pos
        pos += ct["lengthCm"]
        cars.append((number, ct, start, pos, [start + off for off in ct["doorOffsetsCm"]]))
    return cars


def formation_length(reg, formation):
    return sum(reg["carType"][t]["lengthCm"] for t in formation["cars"])


def door_within(centre, width, low, high):
    half = width // 2
    return centre - half >= low and centre + half <= high


def stop_check(reg, formation, platform, length, policy, head_cm):
    total = formation_length(reg, formation)
    head = floor_div(length - total, 2) if policy == "centered" else head_cm
    cars = layout(reg, formation, head)
    front = max(0, -head)
    rear = max(0, head + total - length)
    limit = reg["const"]["maxOverhangVehicles"]
    first_len = sum(c[1]["lengthCm"] for c in cars[:limit])
    last_len = sum(c[1]["lengthCm"] for c in cars[len(cars) - limit:])
    passenger = [c for c in cars if c[4]]
    open_numbers = [c[0] for c in passenger if all(door_within(d, c[1]["doorWidthCm"], 0, length) for d in c[4])]
    acc = cars[formation["accessibleCar"] - 1]
    acc_door = acc[4][formation["accessibleDoorIndex"]]
    acc_width = acc[1]["doorWidthCm"]
    if acc[0] not in open_numbers:
        acc_state = "off"
    elif door_within(acc_door, acc_width, platform["rampStartCm"], platform["rampEndCm"]):
        acc_state = "ramp"
    else:
        acc_state = "level"
    elevators = [a["positionCm"] for a in platform["accessPoints"] if a["kind"] == "elevator"]
    gap = min(abs(acc_door - e) for e in elevators) if elevators else None
    reasons = []
    if front > first_len or rear > last_len:
        reasons.append("overhang")
    if acc_state == "off":
        reasons.append("accessibleOff")
    business = formation["businessCar"]
    business_state = None
    if business:
        business_state = "on" if business in open_numbers and not reasons else "off"
    total_doors = sum(len(c[4]) for c in passenger)
    if reasons:
        verdict = "rejected(" + ",".join(reasons) + ")"
        open_cars, closed = [], "all"
    else:
        open_cars = open_numbers
        verdict = "allDoorsOpen" if len(open_cars) == len(passenger) else "selectiveDoorOperation"
        locked = [c[0] for c in passenger if c[0] not in open_cars]
        closed = ",".join(str(n) for n in locked) if locked else "-"
    open_doors = sum(len(c[4]) for c in passenger if c[0] in open_cars)
    return {
        "verdict": verdict, "reasons": reasons, "head": head, "cars": cars, "openCars": open_cars,
        "passengerCars": len(passenger), "vehicles": len(cars), "openDoors": open_doors, "totalDoors": total_doors,
        "closed": closed, "front": front, "rear": rear, "accessibleState": acc_state, "gap": gap,
        "businessState": business_state,
    }


def format_stop(formation, result):
    gap = "-" if result["gap"] is None else str(result["gap"])
    business = "-" if result["businessState"] is None else f"{formation['businessCar']}:{result['businessState']}"
    return (f"{result['verdict']} vehicles={result['vehicles']} openCars={len(result['openCars'])}/{result['passengerCars']} "
            f"doors={result['openDoors']}/{result['totalDoors']} closed={result['closed']} "
            f"overhang={result['front']}/{result['rear']} accessible={formation['accessibleCar']}:{result['accessibleState']} "
            f"gap={gap} business={business}")


def door_loads(reg, formation, platform, stop, boarding, alighting, concentration):
    """Per open door (car, centre, width) its load in nano-passengers."""
    k = reg["const"]
    scale, per = k["loadScale"], k["permilleDenominator"]
    open_cars = [c for c in stop["cars"] if c[0] in stop["openCars"]]
    business = formation["businessCar"]
    doors = [(c[0], d, c[1]["doorWidthCm"]) for c in open_cars for d in c[4]]
    business_doors = [i for i, d in enumerate(doors) if d[0] == business]
    regular_doors = [i for i, d in enumerate(doors) if d[0] != business]
    regular_cars = [c for c in open_cars if c[0] != business]
    share = k["businessSharePermille"] if business_doors else 0
    loads = [0] * len(doors)
    pool = boarding * (per - share)
    for access in platform["accessPoints"]:
        base = pool * access["sharePermille"]
        near = sorted(regular_cars, key=lambda c: (abs((c[2] + c[3]) // 2 - access["positionCm"]), c[0]))
        near_numbers = {c[0] for c in near[:k["nearCarsPerAccess"]]}
        near_doors = [i for i in regular_doors if doors[i][0] in near_numbers]
        for i in near_doors:
            loads[i] += base * concentration // len(near_doors)
        for i in regular_doors:
            loads[i] += base * (per - concentration) // len(regular_doors)
    for i in business_doors:
        loads[i] += boarding * share * (scale // per) // len(business_doors)
    for i in range(len(doors)):
        loads[i] += alighting * scale // len(doors)
    return doors, loads


def door_seconds(reg, width, load):
    k = reg["const"]
    flow = k["wideDoorFlowPerMinute"] if width >= k["wideDoorMinimumWidthCm"] else k["narrowDoorFlowPerMinute"]
    return ceil_div(load * k["secondsPerMinute"], flow * k["loadScale"])


def crowd_pass(reg, formation, platform, stop, boarding, alighting, concentration):
    k = reg["const"]
    doors, loads = door_loads(reg, formation, platform, stop, boarding, alighting, concentration)
    seconds = [door_seconds(reg, doors[i][2], loads[i]) for i in range(len(doors))]
    worst = max(seconds)
    car = doors[seconds.index(worst)][0]
    dwell = max(k["minimumDwellSec"], worst + k["doorCycleSec"])
    total = sum(loads)
    overload = max(loads) * len(doors) * k["permilleDenominator"] // total if total else 0
    return {"seconds": worst, "car": car, "dwell": dwell, "overload": overload, "doors": len(doors)}


def crowd_check(reg, formation, platform, stop, boarding, alighting):
    k = reg["const"]
    if stop["reasons"]:
        return f"crowd {stop['verdict']}"
    plain = crowd_pass(reg, formation, platform, stop, boarding, alighting, k["unguidedConcentrationPermille"])
    guided = crowd_pass(reg, formation, platform, stop, boarding, alighting, k["guidedConcentrationPermille"])
    saved = plain["dwell"] - guided["dwell"]
    improve = (plain["seconds"] - guided["seconds"]) * k["permilleDenominator"] // plain["seconds"] if plain["seconds"] else 0
    return (f"crowd doors={plain['doors']} unguided={plain['seconds']}s@car{plain['car']} "
            f"guided={guided['seconds']}s@car{guided['car']} dwell={plain['dwell']}/{guided['dwell']} "
            f"saved={saved}s improve={improve}‰ overload={plain['overload']}/{guided['overload']}‰")


def case_output(reg, case):
    sc = reg["scenario"][case["scenario"]]
    formation = reg["formation"][sc["formation"]]
    platform = reg["platform"][sc["platform"]]
    length = case["platformLengthOverrideCm"]
    if length is None:
        length = platform["effectiveLengthCm"]
    stop = stop_check(reg, formation, platform, length, sc["stopPolicy"], sc["headCm"])
    if sc["kind"] == "stop":
        return format_stop(formation, stop)
    boarding = case["boardingOverride"]
    if boarding is None:
        boarding = sc["boardingPassengers"]
    return crowd_check(reg, formation, platform, stop, boarding, sc["alightingPassengers"])


# ---------------------------------------------------------------- decision tables


def md_table(md, first_header):
    """The body rows (cells stripped, backticks removed) of the table whose
    header row starts with `| <first_header> |`."""
    lines = md.splitlines()
    for i, line in enumerate(lines):
        if line.startswith(f"| {first_header} |"):
            rows = []
            for row in lines[i + 2:]:
                if not row.startswith("|"):
                    break
                rows.append([cell.strip().strip("`") for cell in row.strip().strip("|").split("|")])
            return rows
    return []


def as_int(text):
    return int(text.replace(",", "").replace("_", ""))


def parse_decision(md):
    doc = {}
    doc["constants"] = {r[0]: (as_int(r[1]), r[2], r[3]) for r in md_table(md, "常數")}
    doc["carTypes"] = {
        r[0]: (as_int(r[1]), [] if r[2] == "—" else [as_int(x) for x in r[2].split("、")], as_int(r[3]), r[4] == "是", r[5])
        for r in md_table(md, "車型")
    }
    doc["formations"] = {
        r[0]: (as_int(r[1]), as_int(r[2]), as_int(r[3]), as_int(r[4]), r[5], r[6], r[7])
        for r in md_table(md, "編組")
    }
    doc["grades"] = {r[0]: (r[1], as_int(r[2])) for r in md_table(md, "等級")}
    doc["platforms"] = {
        r[0]: (r[1], as_int(r[2]), r[3], r[4]) for r in md_table(md, "月台")
    }
    doc["scenarios"] = {
        r[0]: (r[1], r[2], r[3], r[4], r[5], as_int(r[6]), as_int(r[7])) for r in md_table(md, "情境")
    }
    doc["cases"] = {r[0]: (r[1], r[2], r[3], r[4]) for r in md_table(md, "個案")}
    doc["pending"] = re.findall(r"^- pending: `([^`]+)`$", md, re.M)
    match = re.search(r"^- pending-geometry: carTypes=(\d+) formations=(\d+) grades=(\d+) platforms=(\d+)$", md, re.M)
    doc["pendingGeometry"] = tuple(int(g) for g in match.groups()) if match else None
    return doc


def pending_items(reg):
    return [c["name"] for c in reg["constants"] if c["source"] == "gameDefault"]


def pending_geometry(reg):
    return (
        sum(1 for c in reg["carTypes"] if c["source"] == "gameDefault"),
        sum(1 for f in reg["formations"] if f["layoutSource"] == "gameDefault"),
        sum(1 for g in reg["grades"] if g["source"] == "gameDefault"),
        sum(1 for p in reg["platforms"] if p["source"] == "gameDefault"),
    )


def access_text(platform):
    return "；".join(f"{a['name']} {a['kind']} {a['positionCm']} {a['sharePermille']}" for a in platform["accessPoints"])


def optional_text(value):
    return "-" if value is None else str(value)


# ---------------------------------------------------------------- checks


def check_registry(reg, errors):
    for c in reg["constants"]:
        if c["source"] not in SOURCES:
            errors.append(f"constant {c['name']} has unknown source")
        if c["value"] <= 0:
            errors.append(f"constant {c['name']} must be positive")
    for name, value in EXACT_CONSTANTS.items():
        found = [c for c in reg["constants"] if c["name"] == name]
        if not found or found[0]["value"] != value or found[0]["source"] != "exactMath":
            errors.append(f"exact constant {name} must be {value} and exactMath")
    for name in GAME_DEFAULT_CONSTANTS:
        found = [c for c in reg["constants"] if c["name"] == name]
        if not found or found[0]["source"] != "gameDefault":
            errors.append(f"constant {name} must exist and be gameDefault")
    if len(reg["const"]) != len(reg["constants"]):
        errors.append("duplicate constant name")
    k = reg["const"]
    if not 0 <= k.get("guidedConcentrationPermille", 0) < k.get("unguidedConcentrationPermille", 0) <= 1_000:
        errors.append("guidance must lower the concentration (0 ≤ guided < unguided ≤ 1000)")
    if not 0 < k.get("businessSharePermille", 0) < 1_000:
        errors.append("business share out of range")
    if k.get("narrowDoorFlowPerMinute", 0) > k.get("wideDoorFlowPerMinute", 0):
        errors.append("a narrow door must not flow faster than a wide one")

    if len(reg["carType"]) != len(reg["carTypes"]):
        errors.append("duplicate car type id")
    for ct in reg["carTypes"]:
        if ct["source"] not in SOURCES:
            errors.append(f"car type {ct['id']} has unknown source")
        offsets = ct["doorOffsetsCm"]
        if ct["isLocomotive"]:
            if offsets or ct["doorWidthCm"] != 0:
                errors.append(f"locomotive {ct['id']} must have no passenger door")
            continue
        if not offsets:
            errors.append(f"car type {ct['id']} has no passenger door")
        if ct["doorWidthCm"] <= 0 or ct["doorWidthCm"] % 2:
            errors.append(f"car type {ct['id']} door width must be positive and even")
        if offsets != sorted(offsets) or len(set(offsets)) != len(offsets):
            errors.append(f"car type {ct['id']} doors not front to back")
        half = ct["doorWidthCm"] // 2
        if any(o - half < 0 or o + half > ct["lengthCm"] for o in offsets):
            errors.append(f"car type {ct['id']} has a door outside its body")
    if reg["carType"].get("e1000PowerCar", {}).get("isLocomotive") is not True:
        errors.append("e1000PowerCar must be a locomotive")

    if [f["id"] for f in reg["formations"]] != FORMATION_ORDER:
        errors.append("formations are not the six in order")
    for f in reg["formations"]:
        if any(t not in reg["carType"] for t in f["cars"]):
            errors.append(f"formation {f['id']} names an unknown car type")
            continue
        vehicles, metres, doors = FORMATION_FACTS.get(f["id"], (None, None, None))
        if len(f["cars"]) != vehicles:
            errors.append(f"formation {f['id']} must have {vehicles} vehicles")
        if f["declaredLengthM"] != metres:
            errors.append(f"formation {f['id']} declared length must be {metres} m")
        if formation_length(reg, f) != f["declaredLengthM"] * k.get("centimetresPerMetre", 100):
            errors.append(f"formation {f['id']} vehicles do not add up to its declared length")
        if sum(len(reg["carType"][t]["doorOffsetsCm"]) for t in f["cars"]) != doors:
            errors.append(f"formation {f['id']} must have {doors} doors a side")
        if not 1 <= f["accessibleCar"] <= len(f["cars"]):
            errors.append(f"formation {f['id']} accessible car out of range")
        else:
            acc = reg["carType"][f["cars"][f["accessibleCar"] - 1]]
            if not 0 <= f["accessibleDoorIndex"] < len(acc["doorOffsetsCm"]):
                errors.append(f"formation {f['id']} accessible door does not exist")
        if f["businessCar"] and (f["businessCar"] == f["accessibleCar"] or not 1 <= f["businessCar"] <= len(f["cars"])):
            errors.append(f"formation {f['id']} business car invalid")
        if f["compositionSource"] not in SOURCES or f["layoutSource"] not in SOURCES:
            errors.append(f"formation {f['id']} has unknown source")
    emu3000 = reg["formation"].get("emu3000Express", {})
    if (emu3000.get("businessCar"), emu3000.get("accessibleCar")) != (6, 7):
        errors.append("EMU3000 must keep 騰雲座艙 in car 6 and the accessible car in car 7")
    if any(f["businessCar"] for f in reg["formations"] if f["id"] != "emu3000Express"):
        errors.append("only the EMU3000 has a business car")
    pp = reg["formation"].get("ppChuKuang12", {}).get("cars", [])
    if not pp or pp[0] != "e1000PowerCar" or pp[-1] != "e1000PowerCar" or pp.count("e1000PowerCar") != 2:
        errors.append("ppChuKuang12 must have a power car at each end only")
    puyuma = reg["formation"].get("puyumaTilting", {}).get("cars", [])
    if len(puyuma) == 8 and all(t in reg["carType"] for t in puyuma):
        front, rear = reg["carType"][puyuma[0]], reg["carType"][puyuma[-1]]
        mirrored = [rear["lengthCm"] - o for o in reversed(rear["doorOffsetsCm"])]
        if front["lengthCm"] != rear["lengthCm"] or front["doorOffsetsCm"] != mirrored:
            errors.append("puyuma cars 1 and 8 are not mirror images")

    if [g["grade"] for g in reg["grades"]] != GRADE_ORDER:
        errors.append("grades out of order")
    lengths = [g["minimumEffectiveLengthM"] for g in reg["grades"]]
    if lengths != sorted(lengths, reverse=True):
        errors.append("a higher grade must not have a shorter platform")

    if len(reg["platform"]) != len(reg["platforms"]):
        errors.append("duplicate platform id")
    for p in reg["platforms"]:
        length = p["effectiveLengthCm"]
        if p["grade"] not in reg["grade"]:
            errors.append(f"platform {p['id']} unknown grade")
        elif length < reg["grade"][p["grade"]]["minimumEffectiveLengthM"] * k.get("centimetresPerMetre", 100):
            errors.append(f"platform {p['id']} shorter than its grade")
        if not 0 <= p["rampStartCm"] < p["rampEndCm"] <= length:
            errors.append(f"platform {p['id']} ramp zone outside the platform")
        if sum(a["sharePermille"] for a in p["accessPoints"]) != 1_000:
            errors.append(f"platform {p['id']} access shares do not add up to 1000")
        if any(not 0 <= a["positionCm"] <= length for a in p["accessPoints"]):
            errors.append(f"platform {p['id']} access point off the platform")

    ids = [s["id"] for s in reg["scenarios"]]
    if ids != [f"S{i:02d}" for i in range(1, 13)]:
        errors.append("scenarios are not S01..S12")
    for s in reg["scenarios"]:
        if s["formation"] not in reg["formation"] or s["platform"] not in reg["platform"]:
            errors.append(f"scenario {s['id']} names an unknown formation or platform")
        if s["kind"] == "stop" and (s["boardingPassengers"] or s["alightingPassengers"]):
            errors.append(f"stop scenario {s['id']} carries passengers")
        if s["kind"] == "crowd" and s["boardingPassengers"] <= 0:
            errors.append(f"crowd scenario {s['id']} has no boarding passengers")
        if s["stopPolicy"] == "centered" and s["headCm"] != 0:
            errors.append(f"centred scenario {s['id']} sets headCm")
    case_ids = [c["id"] for c in reg["cases"]]
    if case_ids != [f"C{i:02d}" for i in range(1, 17)]:
        errors.append("standard cases are not C01..C16")
    for c in reg["cases"]:
        if c["scenario"] not in reg["scenario"]:
            errors.append(f"case {c['id']} names unknown scenario {c['scenario']}")
    for prefix in REQUIRED_PREFIXES:
        if not any(c["expected"].startswith(prefix) for c in reg["cases"]):
            errors.append(f"no standard case covers {prefix}")


def check_decision(reg, md, errors):
    lines = md.splitlines()
    if not lines or lines[0] != HEADING:
        errors.append("decision heading differs")
    doc = parse_decision(md)
    want = {c["name"]: (c["value"], c["unit"], c["source"]) for c in reg["constants"]}
    if doc["constants"] != want:
        errors.append("decision constant table differs from the registry")
    want = {ct["id"]: (ct["lengthCm"], ct["doorOffsetsCm"], ct["doorWidthCm"], ct["isLocomotive"], ct["source"])
            for ct in reg["carTypes"]}
    if doc["carTypes"] != want:
        errors.append("decision car type table differs from the registry")
    want = {}
    for f in reg["formations"]:
        business = f["businessCar"] if f["businessCar"] else "-"
        want[f["id"]] = (len(f["cars"]), f["declaredLengthM"], formation_length(reg, f),
                         sum(len(reg["carType"][t]["doorOffsetsCm"]) for t in f["cars"] if t in reg["carType"]),
                         f"{f['accessibleCar']}/{f['accessibleDoorIndex']}", str(business), f["layoutSource"])
    if doc["formations"] != want:
        errors.append("decision formation table differs from the registry")
    if doc["grades"] != {g["grade"]: (g["displayName"], g["minimumEffectiveLengthM"]) for g in reg["grades"]}:
        errors.append("decision grade table differs from the registry")
    want = {p["id"]: (p["grade"], p["effectiveLengthCm"], f"{p['rampStartCm']}–{p['rampEndCm']}", access_text(p))
            for p in reg["platforms"]}
    if doc["platforms"] != want:
        errors.append("decision platform table differs from the registry")
    want = {s["id"]: (s["title"], s["kind"], s["formation"], s["platform"], s["stopPolicy"],
                      s["boardingPassengers"], s["alightingPassengers"]) for s in reg["scenarios"]}
    if doc["scenarios"] != want:
        errors.append("decision scenario table differs from the registry")
    want = {c["id"]: (c["scenario"], optional_text(c["platformLengthOverrideCm"]), optional_text(c["boardingOverride"]),
                      c["expected"]) for c in reg["cases"]}
    if doc["cases"] != want:
        errors.append("decision case table differs from the registry")
    if sorted(doc["pending"]) != sorted(pending_items(reg)) or len(doc["pending"]) != len(set(doc["pending"])):
        errors.append("decision pending list differs from the gameDefault constants")
    if doc["pendingGeometry"] != pending_geometry(reg):
        errors.append(f"decision pending-geometry line differs: want {pending_geometry(reg)}")
    for word in ("exactMath", "publicRailwayFact", "gameDefault", "舊版功能與外部專案查核",
                 "Map3DStationCrowdFlowVisual", "TraPassengerCoach", "Map3DEMU800", "Map3DEMU3000",
                 "Map3DTrainDoors", "Map3DTrainDoorTable"):
        if word not in md:
            errors.append(f"decision does not mention {word}")


def check_engine(engine, errors):
    if f'static let formulaVersion = "{FORMULA_VERSION}"' not in engine:
        errors.append("engine formulaVersion differs")
    for kind in ("allDoorsOpen", "selectiveDoorOperation", "rejected", "overhang", "accessibleOff",
                 "ramp", "level", "off"):
        if not re.search(rf"^\s*case {kind}\b", engine, re.M):
            errors.append(f"engine lacks case {kind}")
    for needle in ("centre - half >= low && centre + half <= high",
                   "front > firstLength || rear > lastLength",
                   "base * concentration / nearDoors.count",
                   "base * (per - concentration) / regularDoors.count",
                   "ceilDiv(load * Registry.secondsPerMinute, flow * Registry.loadScale)",
                   "max(Registry.minimumDwellSec, worst + Registry.doorCycleSec)"):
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
    except (KeyError, IndexError, TypeError, ValueError, ZeroDivisionError) as exc:
        errors.append(f"registry is malformed: {exc!r}")
    tests = texts.get("tests", "")
    if "final class TraCarriageDoorPlatformTests" not in tests:
        errors.append("test class missing")
    else:
        for case in reg["cases"]:
            if f'"{case["id"]}": "{case["expected"]}"' not in tests:
                errors.append(f"tests do not pin {case['id']} to the audit's output")
    return errors


def load_texts():
    return {key: (ROOT / rel).read_text(encoding="utf-8") for key, rel in PATHS.items()}


TAMPERS = [
    ("wide door flow 40→45", "spec", 'name: "wideDoorFlowPerMinute", value: 40', 'name: "wideDoorFlowPerMinute", value: 45'),
    ("narrow door flow 30→36", "spec", 'name: "narrowDoorFlowPerMinute", value: 30', 'name: "narrowDoorFlowPerMinute", value: 36'),
    ("business share 60→80", "spec", 'name: "businessSharePermille", value: 60', 'name: "businessSharePermille", value: 80'),
    ("guided concentration 250→700", "spec", 'name: "guidedConcentrationPermille", value: 250', 'name: "guidedConcentrationPermille", value: 700'),
    ("unguided concentration 700→600", "spec", 'name: "unguidedConcentrationPermille", value: 700', 'name: "unguidedConcentrationPermille", value: 600'),
    ("near cars 3→2", "spec", 'name: "nearCarsPerAccess", value: 3', 'name: "nearCarsPerAccess", value: 2'),
    ("door cycle 8→10", "spec", 'name: "doorCycleSec", value: 8', 'name: "doorCycleSec", value: 10'),
    ("minimum dwell 20→25", "spec", 'name: "minimumDwellSec", value: 20', 'name: "minimumDwellSec", value: 25'),
    ("overhang rule 1→2 vehicles", "spec", 'name: "maxOverhangVehicles", value: 1', 'name: "maxOverhangVehicles", value: 2'),
    ("flow rate relabelled exact", "spec", 'value: 40, unit: "passengers/min", source: .gameDefault', 'value: 40, unit: "passengers/min", source: .exactMath'),
    ("business share relabelled public", "spec", 'value: 60, unit: "permille", source: .gameDefault', 'value: 60, unit: "permille", source: .publicRailwayFact'),
    ("overhang rule relabelled default", "spec", 'value: 1, unit: "vehicles", source: .exactMath', 'value: 1, unit: "vehicles", source: .gameDefault'),
    ("power car gets a door", "spec", 'lengthCm: 1_800, doorOffsetsCm: [], doorWidthCm: 0', 'lengthCm: 1_800, doorOffsetsCm: [900], doorWidthCm: 100'),
    ("EMU800 car loses a door", "spec", 'id: "emu800Car", displayName: "EMU800 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_000, 1_650]', 'id: "emu800Car", displayName: "EMU800 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_650]'),
    ("EMU3000 car 20→21 m", "spec", 'id: "emu3000Car", displayName: "EMU3000 車廂", lengthCm: 2_000', 'id: "emu3000Car", displayName: "EMU3000 車廂", lengthCm: 2_100'),
    ("EMU3000 door moved", "spec", 'id: "emu3000Car", displayName: "EMU3000 車廂", lengthCm: 2_000, doorOffsetsCm: [150, 1_850]', 'id: "emu3000Car", displayName: "EMU3000 車廂", lengthCm: 2_000, doorOffsetsCm: [300, 1_850]'),
    ("puyuma rear cab not mirrored", "spec", 'doorOffsetsCm: [250], doorWidthCm: 100', 'doorOffsetsCm: [1_850], doorWidthCm: 100'),
    ("EMU900 door width 130→120", "spec", 'id: "emu900Car", displayName: "EMU900 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_000, 1_650], doorWidthCm: 130', 'id: "emu900Car", displayName: "EMU900 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_000, 1_650], doorWidthCm: 120'),
    ("EMU3000 business car 6→5", "spec", "accessibleCar: 7, accessibleDoorIndex: 0, businessCar: 6", "accessibleCar: 7, accessibleDoorIndex: 0, businessCar: 5"),
    ("EMU3000 accessible car 7→8", "spec", "accessibleCar: 7, accessibleDoorIndex: 0, businessCar: 6", "accessibleCar: 8, accessibleDoorIndex: 0, businessCar: 6"),
    ("PP accessible coach 13→7", "spec", "accessibleCar: 13, accessibleDoorIndex: 0", "accessibleCar: 7, accessibleDoorIndex: 0"),
    ("EMU500 declared 80→82 m", "spec", "declaredLengthM: 80,", "declaredLengthM: 82,"),
    ("PP loses a power car", "spec", '"ppCoach", "e1000PowerCar"]', '"ppCoach", "ppCoach"]'),
    ("grade length reordered", "spec", 'displayName: "三等站", minimumEffectiveLengthM: 120', 'displayName: "三等站", minimumEffectiveLengthM: 160'),
    ("big station ramp moved", "spec", "effectiveLengthCm: 26_000, rampStartCm: 12_000, rampEndCm: 14_000", "effectiveLengthCm: 26_000, rampStartCm: 13_200, rampEndCm: 15_000"),
    ("central elevator moved", "spec", 'name: "中央電梯", kind: .elevator, positionCm: 13_000', 'name: "中央電梯", kind: .elevator, positionCm: 12_000'),
    ("Taipei stair share 750→700", "spec", 'name: "中央樓梯", kind: .stair, positionCm: 11_000, sharePermille: 750', 'name: "中央樓梯", kind: .stair, positionCm: 11_000, sharePermille: 700'),
    ("small station 200→210 m", "spec", 'grade: .second, effectiveLengthCm: 20_000', 'grade: .second, effectiveLengthCm: 21_000'),
    ("S08 head moved", "spec", "stopPolicy: .headAt, headCm: 0", "stopPolicy: .headAt, headCm: 10"),
    ("S09 boarding 900→800", "spec", "boardingPassengers: 900, alightingPassengers: 300", "boardingPassengers: 800, alightingPassengers: 300"),
    ("S04 sent to the long platform", "spec", 'formation: .ppChuKuang12, platform: "thirdClass150"', 'formation: .ppChuKuang12, platform: "ppLong300"'),
    ("C01 expected", "spec", 'id: "C01", scenario: "S01", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "allDoorsOpen', 'id: "C01", scenario: "S01", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "selectiveDoorOperation'),
    ("C13 boundary 19998→20000", "spec", "platformLengthOverrideCm: 19_998", "platformLengthOverrideCm: 20_000"),
    ("C16 floor 14999→15000", "spec", "platformLengthOverrideCm: 14_999", "platformLengthOverrideCm: 15_000"),
    ("case id duplicated", "spec", 'id: "C16"', 'id: "C15"'),
    ("float in spec", "spec", "static let decision = 1529", "static let decision = 1529\n    static let scale: Double = 1"),
    ("engine imports SwiftUI", "engine", "import Foundation", "import Foundation\nimport SwiftUI"),
    ("engine formula version", "engine", FORMULA_VERSION, "tra-carriage-door-platform-v2"),
    ("engine overhang rule", "engine", "front > firstLength || rear > lastLength", "front >= firstLength || rear >= lastLength"),
    ("engine drops a reason", "engine", "    case accessibleOff\n", ""),
    ("decision heading", "decision", "（TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC）", "（TRA-DOOR-SPEC）"),
    ("decision case row", "decision", "| C14 | S09 |", "| C14 | S10 |"),
    ("decision constant row", "decision", "| `doorCycleSec` | 8 |", "| `doorCycleSec` | 9 |"),
    ("decision formation row", "decision", "| `emu3000Express` | 12 | 240 | 24000 | 24 | 7/0 | 6 |", "| `emu3000Express` | 12 | 240 | 24000 | 24 | 7/0 | 5 |"),
    ("decision pending dropped", "decision", "- pending: `businessSharePermille`\n", ""),
    ("decision pending geometry", "decision", "- pending-geometry: carTypes=8", "- pending-geometry: carTypes=9"),
    ("decision forbidden word", "decision", "## 舊版功能與外部專案查核", "## 舊版功能與外部專案查核 " + FORBIDDEN[7]),
    ("tests forbidden path", "tests", "import XCTest", "import XCTest\n// " + FORBIDDEN[1]),
    ("tests pin a wrong C05", "tests", '"C05": "selectiveDoorOperation', '"C05": "allDoorsOpen'),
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
    print("gameDefault values of decision 1529 (to be tuned against measured data):")
    for c in reg["constants"]:
        if c["source"] == "gameDefault":
            print(f"  pending: {c['name']} = {c['value']} {c['unit']}")
    for ct in reg["carTypes"]:
        if ct["source"] == "gameDefault":
            print(f"  car type {ct['id']} length={ct['lengthCm']} cm doors={ct['doorOffsetsCm']} width={ct['doorWidthCm']} cm")
    for f in reg["formations"]:
        if f["layoutSource"] == "gameDefault":
            print(f"  formation {f['id']} accessible={f['accessibleCar']}/{f['accessibleDoorIndex']} business={f['businessCar']}")
    for g in reg["grades"]:
        if g["source"] == "gameDefault":
            print(f"  grade {g['grade']} minimum={g['minimumEffectiveLengthM']} m")
    for p in reg["platforms"]:
        if p["source"] == "gameDefault":
            print(f"  platform {p['id']} length={p['effectiveLengthCm']} cm ramp={p['rampStartCm']}–{p['rampEndCm']} access={access_text(p)}")
    cars, formations, grades, platforms = pending_geometry(reg)
    print(f"total: {len(pending_items(reg))} constants, {cars} car types, {formations} formation layouts, "
          f"{grades} grades, {platforms} platforms")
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
    print(f"check: OK ({len(reg['carTypes'])} car types, {len(reg['formations'])} formations, "
          f"{len(reg['platforms'])} platforms, {len(reg['scenarios'])} scenarios, {len(reg['cases'])} cases match)")
    return 0


def dump():
    """Prints each case's recomputed output (for writing the registry)."""
    reg = parse_registry((ROOT / PATHS["spec"]).read_text(encoding="utf-8"))
    for case in reg["cases"]:
        print(f"{case['id']}\t{case_output(reg, case)}")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--dump", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    if args.dump:
        return dump()
    return check()


if __name__ == "__main__":
    sys.exit(main())
