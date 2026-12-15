#!/usr/bin/env python3
"""Decision 1562: audit of the freight tonnage-rating and siding-shunting contract.

Reads, as text and without building anything,

- `Sources/GamePresentation/RailFreightTonnageShuntingSpec.swift`
  (constants, the locomotive, wagon, corridor and siding tables, the
  pending assumptions, the 12 situations and the 16 reference cases),
- `Sources/GamePresentation/RailFreightTonnageShuntingEngine.swift`
  (only Foundation, no floating point, no hard-coded limits),
- `Tests/GamePresentationTests/RailFreightTonnageShuntingTests.swift`,
- `docs/decisions/1562.md` (heading, constants table, pending list,
  situations and the 16 canonical lines),

and recomputes the 16 reference cases with its own integer arithmetic,
line by line and character by character.

Python 3 standard library only:
    python3 -I tools/freight-study/rail_freight_tonnage_shunting_audit.py --check
    python3 -I tools/freight-study/rail_freight_tonnage_shunting_audit.py --selftest
    python3 -I tools/freight-study/rail_freight_tonnage_shunting_audit.py --pending
    python3 -I tools/freight-study/rail_freight_tonnage_shunting_audit.py --lines
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = "Sources/GamePresentation/RailFreightTonnageShuntingSpec.swift"
ENGINE = "Sources/GamePresentation/RailFreightTonnageShuntingEngine.swift"
TESTS = "Tests/GamePresentationTests/RailFreightTonnageShuntingTests.swift"
DOC = "docs/decisions/1562.md"
AUDIT = "tools/freight-study/rail_freight_tonnage_shunting_audit.py"
FILES = (SPEC, ENGINE, TESTS, DOC)
SWIFT_FILES = (SPEC, ENGINE, TESTS)

HEADING = (
    "### 1562. 多區鐵道貨運牽引定數（Ruling Grade Tonnage Rating）、補機推挽掛解與"
    "貨場專用側線調車安全契約（RAIL-FREIGHT-TONNAGE-RULING-GRADE-SHUNTING-SPEC）"
)

# Words that never appear in these files. Written in pieces so this file
# does not contain them either.
FORBIDDEN_WORDS = (
    "@" + "claude",
    "/Us" + "ers/",
    "chien" + "linyeh",
    "railway-assets-" + "private",
    "railway-reference-" + "private",
    "duet-" + "ultra",
    "SwiftRail" + "Mac",
    "upd" + "ate/",
    "reference_" + "snapshot",
    "rail-" + "reference",
    "site_archive_" + "clean",
)
DOLLAR = chr(36)

# The decision's pinned values: a change here is a change of the decision.
PINNED = {
    "gravityMicroNewtonPerTonnePerPermille": (9_806_650, "exactMath"),
    "microNewtonPerKiloNewton": (1_000_000_000, "exactMath"),
    "microNewtonPerMilliNewton": (1000, "exactMath"),
    "kilogramsPerTonne": (1000, "exactMath"),
    "permilleWhole": (1000, "exactMath"),
    "metresPerKilometre": (1000, "exactMath"),
    "secondsPerHour": (3600, "exactMath"),
    "adhesionDryPermille": (1000, "exactMath"),
    "davisAMilliNewtonPerTonne": (12_000, "gameDefault"),
    "davisBMilliNewtonPerTonnePerKmh": (100, "gameDefault"),
    "davisCMilliNewtonPerTonnePerKmhSquared": (2, "gameDefault"),
    "curveFactorNarrow762": (600, "gameDefault"),
    "curveFactorCape1067": (800, "gameDefault"),
    "curveFactorStandard1435": (700, "gameDefault"),
    "curveFactorBroad1524": (700, "gameDefault"),
    "adhesionTyphoonRainPermille": (850, "gameDefault"),
    "adhesionArcticSnowIcePermille": (800, "gameDefault"),
    "maxPushShuntSpeedKmh": (25, "gameDefault"),
    "maxYardEntrySpeedKmh": (15, "gameDefault"),
    "crossingOccupancyLimitSeconds": (120, "gameDefault"),
    "bufferMarginHazardousM": (20, "gameDefault"),
    "bufferMarginBulkM": (10, "gameDefault"),
    "bufferMarginContainerM": (0, "gameDefault"),
    "helperAttachSeconds": (420, "gameDefault"),
    "helperDetachSeconds": (300, "gameDefault"),
    "splitPartExtraSeconds": (1800, "gameDefault"),
    "sidingSpotSeconds": (900, "gameDefault"),
    "crossingCutExtraSeconds": (300, "gameDefault"),
    "gradeCeilingPermille": (100, "gameDefault"),
    "curveRadiusFloorM": (30, "gameDefault"),
    "tractiveEffortCeilingKN": (2000, "gameDefault"),
    "wagonCountCeiling": (120, "gameDefault"),
    "speedCeilingKmh": (160, "gameDefault"),
}
REGIONS = ("taiwan", "hongKong", "japan", "finland")
TRACTION_VERDICTS = (
    "axleLoadExceeded", "singleLocoWithinRating", "requireBankingHelper", "splitConsistRequired", "overRatingRejected",
)
SHUNTING_VERDICTS = (
    "clear", "notReached", "sidingAxleLoadExceeded", "consistTooLongForSiding", "bufferStopMarginShort",
    "pushSpeedTooHigh", "yardEntrySpeedTooHigh", "crossingCutRequired",
)
BOUNDARY_WORDS = ("FreightDeliveryForecast", "837", "1033", "1545", "Davis", "exactMath", "gameDefault")
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal)\b")
UI_IMPORTS = re.compile(r"^import (SwiftUI|UIKit|AppKit|CoreGraphics|SpriteKit|Metal|GameCore)\b", re.M)
ENGINE_MAGIC = re.compile(
    r"(?<![\w.])(9_?806_?650|1_?000_?000_?000|3_?600|1_?800|850|800|700|600|420|300|120|160|25|15)(?![\w.])"
)
ENGINE_SYMBOLS = (
    "func evaluate(", "func canonicalLine(", "func referenceLines(", "func auditStandardCases(",
    "func curveEquivalentPermille(", "func ratedTrailingTons(", "func adhesionAdjusted(", "func crossingOccupancySeconds(",
    "return (factor + radiusM - 1) / radiusM",
    "+ equivalentGradePermille * Registry.gravityMicroNewtonPerTonnePerPermille",
    "return max(0, train - locomotive.massTons)",
    "tons * adhesionPermille / Registry.permilleWhole",
    "grossTons * Registry.kilogramsPerTonne <= axles * limitKg",
    "} else if trailing <= effectiveSingle {",
    "} else if let helper, trailing <= combined {",
    "lengthM > siding.effectiveLengthM",
    "lengthM + bufferMarginM(wagon.cargo) > siding.effectiveLengthM",
    "request.pushSpeedKmh > Registry.maxPushShuntSpeedKmh",
    "request.yardEntrySpeedKmh > Registry.maxYardEntrySpeedKmh",
    "crossingSeconds > Registry.crossingOccupancyLimitSeconds",
)


# MARK: - Parsing the Swift literals


class ParseError(Exception):
    pass


class Literal:
    """A small reader for the Swift literal subset the spec uses: integers,
    strings, `.case`, `true`, `false`, `nil`, arrays and `Type(label: value)`."""

    def __init__(self, text: str, pos: int = 0):
        self.text = text
        self.pos = pos

    def skip(self) -> None:
        while self.pos < len(self.text) and self.text[self.pos] in " \t\r\n":
            self.pos += 1

    def expect(self, char: str) -> None:
        self.skip()
        if not self.text.startswith(char, self.pos):
            raise ParseError(f"expected {char!r} at {self.pos}: {self.text[self.pos:self.pos + 40]!r}")
        self.pos += len(char)

    def value(self):
        self.skip()
        char = self.text[self.pos]
        if char == '"':
            end = self.pos + 1
            out = []
            while self.text[end] != '"':
                if self.text[end] == "\\":
                    out.append(self.text[end + 1])
                    end += 2
                else:
                    out.append(self.text[end])
                    end += 1
            self.pos = end + 1
            return "".join(out)
        if char == "[":
            self.pos += 1
            items = []
            while True:
                self.skip()
                if self.text[self.pos] == "]":
                    self.pos += 1
                    return items
                items.append(self.value())
                self.skip()
                if self.text[self.pos] == ",":
                    self.pos += 1
        if char == ".":
            match = re.compile(r"\.([A-Za-z_]\w*)").match(self.text, self.pos)
            self.pos = match.end()
            return ("case", match.group(1))
        match = re.compile(r"-?[0-9][0-9_]*").match(self.text, self.pos)
        if match:
            self.pos = match.end()
            return int(match.group(0).replace("_", ""))
        match = re.compile(r"[A-Za-z_]\w*").match(self.text, self.pos)
        if not match:
            raise ParseError(f"unexpected {self.text[self.pos:self.pos + 40]!r}")
        word = match.group(0)
        self.pos = match.end()
        if word in ("true", "false"):
            return word == "true"
        if word == "nil":
            return None
        self.expect("(")
        fields = {"__type__": word}
        while True:
            self.skip()
            if self.text[self.pos] == ")":
                self.pos += 1
                return fields
            label = re.compile(r"([A-Za-z_]\w*)\s*:").match(self.text, self.pos)
            if not label:
                raise ParseError(f"expected a label at {self.text[self.pos:self.pos + 40]!r}")
            self.pos = label.end()
            fields[label.group(1)] = self.value()
            self.skip()
            if self.text[self.pos] == ",":
                self.pos += 1


def plain(value):
    """`.case` tuples become their names, recursively."""
    if isinstance(value, tuple) and value and value[0] == "case":
        return value[1]
    if isinstance(value, list):
        return [plain(item) for item in value]
    if isinstance(value, dict):
        return {key: plain(item) for key, item in value.items()}
    return value


def table(text: str, name: str, type_name: str) -> list:
    marker = f"static let {name}: [{type_name}] = "
    start = text.find(marker)
    if start < 0:
        raise ParseError(f"no table {name}")
    return plain(Literal(text, start + len(marker)).value())


def parse_spec(text: str) -> dict:
    statics = {m.group(1): int(m.group(2).replace("_", "")) for m in re.finditer(r"^    static let (\w+) = (-?[0-9_]+)\n", text, re.M)}
    return {
        "statics": statics,
        "constants": table(text, "constants", "FreightTonnageConstant"),
        "locomotives": table(text, "locomotives", "FreightTonnageLocomotive"),
        "wagons": table(text, "wagons", "FreightTonnageWagon"),
        "corridors": table(text, "corridors", "FreightTonnageCorridor"),
        "sidings": table(text, "sidings", "RailFreightShuntingSiding"),
        "pending": table(text, "pendingAssumptions", "FreightTonnagePendingAssumption"),
        "scenarios": table(text, "standardScenarios", "FreightTonnageScenario"),
        "cases": table(text, "standardAuditCases", "FreightTonnageAuditCase"),
    }


# MARK: - The arithmetic, written again


def ceil_div(numerator: int, denominator: int) -> int:
    return -(-numerator // denominator)


class Model:
    def __init__(self, spec: dict):
        self.c = {item["id"]: item["value"] for item in spec["constants"]}
        self.locos = {item["id"]: item for item in spec["locomotives"]}
        self.wagons = {item["id"]: item for item in spec["wagons"]}
        self.corridors = {item["id"]: item for item in spec["corridors"]}
        self.sidings = {item["id"]: item for item in spec["sidings"]}

    def curve_factor(self, gauge: str) -> int:
        return self.c["curveFactor" + gauge[0].upper() + gauge[1:]]

    def curve_permille(self, gauge: str, radius: int) -> int:
        if radius < self.c["curveRadiusFloorM"]:
            raise ValueError("radius")
        return ceil_div(self.curve_factor(gauge), radius)

    def equivalent_grade(self, corridor: dict) -> int:
        if not 0 <= corridor["maxGradePermille"] <= self.c["gradeCeilingPermille"]:
            raise ValueError("grade")
        return corridor["maxGradePermille"] + self.curve_permille(corridor["gauge"], corridor["minCurveRadiusM"])

    def resistance(self, grade: int, speed: int) -> int:
        c = self.c
        basic = c["davisAMilliNewtonPerTonne"] + c["davisBMilliNewtonPerTonnePerKmh"] * speed
        basic += c["davisCMilliNewtonPerTonnePerKmhSquared"] * speed * speed
        return basic * c["microNewtonPerMilliNewton"] + grade * c["gravityMicroNewtonPerTonnePerPermille"]

    def max_train(self, effort_kn: int, grade: int, speed: int) -> int:
        return effort_kn * self.c["microNewtonPerKiloNewton"] // self.resistance(grade, speed)

    def rated(self, loco: dict, grade: int, speed: int) -> int:
        return max(0, self.max_train(loco["tractiveEffortKN"], grade, speed) - loco["massTons"])

    def adhesion(self, weather: str) -> int:
        return {
            "dry": self.c["adhesionDryPermille"],
            "typhoonRain": self.c["adhesionTyphoonRainPermille"],
            "arcticSnowIce": self.c["adhesionArcticSnowIcePermille"],
        }[weather]

    def reduced(self, tons: int, permille: int) -> int:
        return tons * permille // self.c["permilleWhole"]

    def margin(self, cargo: str) -> int:
        if cargo == "hazardous":
            return self.c["bufferMarginHazardousM"]
        if cargo == "container":
            return self.c["bufferMarginContainerM"]
        return self.c["bufferMarginBulkM"]

    def axle_ok(self, gross: int, axles: int, limit: int) -> bool:
        return gross * self.c["kilogramsPerTonne"] <= axles * limit

    def crossing(self, length: int, width: int, speed: int) -> int:
        if width <= 0:
            return 0
        return ceil_div((length + width) * self.c["secondsPerHour"], speed * self.c["metresPerKilometre"])

    def line(self, case_id: str, request: dict) -> str:
        c = self.c
        corridor = self.corridors[request["corridorId"]]
        lead = self.locos[request["leadLocomotiveId"]]
        wagon = self.wagons[request["wagonId"]]
        siding = self.sidings[request["sidingId"]]
        helper = self.locos[corridor["helperLocomotiveId"]] if corridor["helperLocomotiveId"] else None
        if not 0 < request["wagonCount"] <= c["wagonCountCeiling"]:
            raise ValueError("wagonCount")
        if not 0 <= request["payloadTonsPerWagon"] <= wagon["payloadCapacityTons"]:
            raise ValueError("payload")
        for gauge in (lead["gauge"], wagon["gauge"], siding["gauge"], helper["gauge"] if helper else corridor["gauge"]):
            if gauge != corridor["gauge"]:
                raise ValueError("gauge")
        if siding["region"] != corridor["region"]:
            raise ValueError("region")

        grade = self.equivalent_grade(corridor)
        speed = corridor["rulingSpeedKmh"]
        adhesion = self.adhesion(request["weather"])
        rated = self.rated(lead, grade, speed)
        effective = self.reduced(rated, adhesion)
        combined = effective + (self.reduced(self.rated(helper, grade, speed), adhesion) if helper else 0)
        gross = wagon["tareTons"] + request["payloadTonsPerWagon"]
        count = request["wagonCount"]
        trailing = gross * count

        limit = corridor["axleLoadLimitKg"]
        axle = "ok"
        if not self.axle_ok(lead["massTons"], lead["axles"], limit):
            axle = "lead"
        elif helper and not self.axle_ok(helper["massTons"], helper["axles"], limit):
            axle = "helper"
        elif not self.axle_ok(gross, wagon["axles"], limit):
            axle = "wagon"

        used, parts = None, 1
        if axle != "ok":
            verdict, parts = "axleLoadExceeded", 0
        elif trailing <= effective:
            verdict = "singleLocoWithinRating"
        elif helper and trailing <= combined:
            verdict, used = "requireBankingHelper", helper["id"]
        elif corridor["splitAllowed"]:
            per_part = (combined if helper else effective) // gross
            if per_part == 0:
                verdict, parts = "overRatingRejected", 0
            else:
                verdict, used, parts = "splitConsistRequired", helper["id"] if helper else None, ceil_div(count, per_part)
        else:
            verdict, parts = "overRatingRejected", 0

        length, shunt, crossing, cuts, work = 0, "notReached", 0, 0, 0
        if parts > 0:
            length = lead["lengthM"] + ceil_div(count, parts) * wagon["lengthM"]
            crossing = self.crossing(length, siding["levelCrossingWidthM"], request["pushSpeedKmh"])
            cuts = 1
            if used:
                work += c["helperAttachSeconds"] + c["helperDetachSeconds"]
            work += (parts - 1) * c["splitPartExtraSeconds"]
            side_limit = siding["axleLoadLimitKg"]
            if not (self.axle_ok(lead["massTons"], lead["axles"], side_limit) and self.axle_ok(gross, wagon["axles"], side_limit)):
                shunt = "sidingAxleLoadExceeded"
            elif length > siding["effectiveLengthM"]:
                shunt = "consistTooLongForSiding"
            elif length + self.margin(wagon["cargo"]) > siding["effectiveLengthM"]:
                shunt = "bufferStopMarginShort"
            elif request["pushSpeedKmh"] > c["maxPushShuntSpeedKmh"]:
                shunt = "pushSpeedTooHigh"
            elif request["yardEntrySpeedKmh"] > c["maxYardEntrySpeedKmh"]:
                shunt = "yardEntrySpeedTooHigh"
            elif crossing > c["crossingOccupancyLimitSeconds"]:
                shunt = "crossingCutRequired"
                cuts = ceil_div(crossing, c["crossingOccupancyLimitSeconds"])
            else:
                shunt = "clear"
            if shunt in ("clear", "crossingCutRequired"):
                work += c["sidingSpotSeconds"] + (cuts - 1) * c["crossingCutExtraSeconds"]

        fields = [
            case_id,
            f"region={corridor['region']}",
            f"corridor={corridor['id']}",
            f"lead={lead['id']}",
            f"weather={request['weather']}",
            f"equivGrade={grade}",
            f"ratedSingle={rated}",
            f"adhesion={adhesion}",
            f"effectiveSingle={effective}",
            f"combined={combined}",
            f"trailing={trailing}",
            f"axle={axle}",
            f"verdict={verdict}",
            f"helper={used or 'none'}",
            f"parts={parts}",
            f"siding={siding['id']}",
            f"lengthM={length}",
            f"shunt={shunt}",
            f"crossingSec={crossing}",
            f"cuts={cuts}",
            f"workSec={work}",
        ]
        return " ".join(fields)


def field(line: str, key: str) -> str:
    for part in line.split(" "):
        if part.startswith(key + "="):
            return part.split("=", 1)[1]
    return ""


# MARK: - Checks


def read_texts(root: Path = ROOT) -> dict:
    texts = {}
    for name in FILES + (AUDIT,):
        path = root / name
        texts[name] = path.read_text(encoding="utf-8") if path.exists() else None
    return texts


def text_block(doc: str) -> list:
    parts = doc.split("```text\n", 1)
    if len(parts) < 2:
        return []
    return [line for line in parts[1].split("```", 1)[0].split("\n") if line]


def check(texts: dict) -> list:
    problems = []
    for name in FILES:
        if texts.get(name) is None:
            problems.append(f"{name}: missing")
    if problems:
        return problems
    spec_text, engine_text, tests_text, doc = (texts[name] for name in FILES)

    # Words, money signs, imports, floats.
    for name, text in texts.items():
        if text is None:
            continue
        for word in FORBIDDEN_WORDS:
            if word in text:
                problems.append(f"{name}: contains a forbidden word ({word[:3]}...)")
    for name in SWIFT_FILES:
        if DOLLAR in texts[name]:
            problems.append(f"{name}: contains a dollar sign; amounts are plain integers")
    for name in (SPEC, ENGINE):
        text = texts[name]
        imports = [line for line in text.split("\n") if line.startswith("import ")]
        if imports != ["import Foundation"]:
            problems.append(f"{name}: imports {imports}, only Foundation is allowed")
        if UI_IMPORTS.search(text):
            problems.append(f"{name}: imports a platform or GameCore module")
        if FLOAT_TYPES.search(text):
            problems.append(f"{name}: uses a floating-point type")
    for symbol in ENGINE_SYMBOLS:
        if symbol not in engine_text:
            problems.append(f"{ENGINE}: missing {symbol!r}")
    for number, line in enumerate(engine_text.split("\n"), 1):
        code = line.split("//", 1)[0]
        if line.strip().startswith("///"):
            continue
        match = ENGINE_MAGIC.search(code)
        if match:
            problems.append(f"{ENGINE}:{number}: hard-coded {match.group(1)}; use the registry")
    if "final class RailFreightTonnageShuntingTests: XCTestCase" not in tests_text:
        problems.append(f"{TESTS}: no RailFreightTonnageShuntingTests class")
    for needle in ("docs/decisions/1562.md", AUDIT, "--lines"):
        if needle not in tests_text:
            problems.append(f"{TESTS}: does not use {needle}")

    try:
        spec = parse_spec(spec_text)
    except (ParseError, IndexError, AttributeError) as error:
        return problems + [f"{SPEC}: cannot be read ({error})"]

    # Constants.
    table_ids = [item["id"] for item in spec["constants"]]
    if len(set(table_ids)) != len(table_ids):
        problems.append(f"{SPEC}: a constant is listed twice")
    if set(table_ids) != set(PINNED):
        problems.append(f"{SPEC}: constants {sorted(set(table_ids) ^ set(PINNED))} differ from the decision's")
    for item in spec["constants"]:
        pinned = PINNED.get(item["id"])
        if pinned and (item["value"], item["source"]) != pinned:
            problems.append(f"{SPEC}: {item['id']} is {item['value']} {item['source']}, the decision pins {pinned[0]} {pinned[1]}")
        if spec["statics"].get(item["id"]) != item["value"]:
            problems.append(f"{SPEC}: static let {item['id']} is {spec['statics'].get(item['id'])}, the table says {item['value']}")
    if set(spec["statics"]) != set(table_ids):
        problems.append(f"{SPEC}: static lets and the constants table differ: {sorted(set(spec['statics']) ^ set(table_ids))}")

    # Tables.
    model = Model(spec)
    for name in ("locomotives", "wagons", "corridors", "sidings"):
        ids = [item["id"] for item in spec[name]]
        if len(set(ids)) != len(ids):
            problems.append(f"{SPEC}: {name} has a repeated id")
        for item in spec[name]:
            if item["source"] != "gameDefault":
                problems.append(f"{SPEC}: {item['id']} should be gameDefault")
    for corridor in spec["corridors"]:
        helper = corridor["helperLocomotiveId"]
        if helper is not None and (helper not in model.locos or model.locos[helper]["gauge"] != corridor["gauge"]):
            problems.append(f"{SPEC}: corridor {corridor['id']} helper {helper} is unknown or of another gauge")
    if {item["region"] for item in spec["corridors"]} != set(REGIONS):
        problems.append(f"{SPEC}: the corridors do not cover the four regions")

    # Invariants of the arithmetic.
    for corridor in spec["corridors"]:
        try:
            grade = model.equivalent_grade(corridor)
        except ValueError:
            problems.append(f"{SPEC}: corridor {corridor['id']} has an invalid grade or radius")
            continue
        for loco in spec["locomotives"]:
            speed = corridor["rulingSpeedKmh"]
            total = model.max_train(loco["tractiveEffortKN"], grade, speed)
            if model.rated(loco, grade, speed) != max(0, total - loco["massTons"]):
                problems.append("total mass identity broken")
            if model.rated(loco, grade + 1, speed) > model.rated(loco, grade, speed):
                problems.append("rating rises with the grade")
            for weather in ("dry", "typhoonRain", "arcticSnowIce"):
                if model.reduced(model.rated(loco, grade, speed), model.adhesion(weather)) > model.rated(loco, grade, speed):
                    problems.append("adhesion raises the rating")
    for gauge in ("narrow762", "cape1067", "standard1435", "broad1524"):
        previous = None
        for radius in range(model.c["curveRadiusFloorM"], 2001):
            value = model.curve_permille(gauge, radius)
            if previous is not None and value > previous:
                problems.append(f"equivalent grade rises with the radius ({gauge} {radius})")
                break
            previous = value
    if model.resistance(1, 40) - model.resistance(0, 40) != 9_806_650:
        problems.append("the gravity term is not 9806650 micronewton per tonne per permille")

    # Pending assumptions.
    pending_ids = [item["id"] for item in spec["pending"]]
    if {item["source"] for item in spec["pending"]} != {"exactMath", "gameDefault"}:
        problems.append(f"{SPEC}: pending assumptions must hold both exactMath and gameDefault items")
    for item in spec["pending"]:
        level = {"X": "exactMath", "P": "gameDefault"}.get(item["id"][:1])
        if level != item["source"]:
            problems.append(f"{SPEC}: pending item {item['id']} is {item['source']}; X items are exactMath, P items gameDefault")
    for pid in pending_ids:
        if f"`{pid}`" not in doc:
            problems.append(f"{DOC}: pending item {pid} is not listed")

    # Scenarios and cases.
    scenarios, cases = spec["scenarios"], spec["cases"]
    if len(scenarios) != 12:
        problems.append(f"{SPEC}: {len(scenarios)} scenarios, the decision has 12")
    if len(cases) != 16:
        problems.append(f"{SPEC}: {len(cases)} cases, the decision has 16")
    case_ids = [item["id"] for item in cases]
    if [cid for scenario in scenarios for cid in scenario["caseIds"]] != case_ids:
        problems.append(f"{SPEC}: the scenarios do not list every case once, in order")
    scenario_of = {cid: scenario["id"] for scenario in scenarios for cid in scenario["caseIds"]}
    region_of = {scenario["id"]: scenario["region"] for scenario in scenarios}
    if set(region_of.values()) != set(REGIONS):
        problems.append(f"{SPEC}: the scenarios do not cover the four regions")
    for item in cases:
        if scenario_of.get(item["id"]) != item["scenarioId"]:
            problems.append(f"{SPEC}: case {item['id']} names scenario {item['scenarioId']}")
        corridor = model.corridors.get(item["request"]["corridorId"])
        if corridor and region_of.get(item["scenarioId"]) != corridor["region"]:
            problems.append(f"{SPEC}: case {item['id']} runs in another region than its scenario")
    for scenario in scenarios:
        if f"`{scenario['id']}`" not in doc:
            problems.append(f"{DOC}: scenario {scenario['id']} is not in the table")

    lines = []
    for item in cases:
        try:
            lines.append(model.line(item["id"], item["request"]))
        except (KeyError, ValueError, TypeError) as error:
            problems.append(f"case {item['id']}: cannot be computed ({error})")
            lines.append("")
    for item, line in zip(cases, lines):
        if item["expectedLine"] != line:
            problems.append(f"{SPEC}: {item['id']} expected line differs from the recomputed one:\n  spec  {item['expectedLine']}\n  audit {line}")
    if text_block(doc) != lines:
        problems.append(f"{DOC}: the text block differs from the 16 recomputed lines")
    verdicts = {field(line, "verdict") for line in lines}
    if verdicts != set(TRACTION_VERDICTS):
        problems.append(f"the cases cover traction verdicts {sorted(verdicts)}")
    shunts = {field(line, "shunt") for line in lines}
    if shunts != set(SHUNTING_VERDICTS) - {"sidingAxleLoadExceeded"}:
        problems.append(f"the cases cover siding verdicts {sorted(shunts)}")
    for line in lines:
        if field(line, "verdict") == "requireBankingHelper" and int(field(line, "trailing")) > int(field(line, "combined")):
            problems.append("a helper case is heavier than the combined rating")

    # The decision's text.
    if doc.split("\n", 1)[0] != HEADING:
        problems.append(f"{DOC}: first line is not the decision heading")
    if "舊版功能與外部專案查核" not in doc:
        problems.append(f"{DOC}: no 舊版功能與外部專案查核 section")
    for word in BOUNDARY_WORDS:
        if word not in doc:
            problems.append(f"{DOC}: does not mention {word}")
    rows = {
        m.group(1): (int(m.group(2).replace(",", "").replace("_", "")), m.group(3))
        for m in re.finditer(r"^\| `(\w+)` \| ([0-9][0-9,_]*) \| (exactMath|gameDefault) \|", doc, re.M)
    }
    for name, pinned in PINNED.items():
        if rows.get(name) != pinned:
            problems.append(f"{DOC}: constants table row {name} is {rows.get(name)}, the decision pins {pinned}")
    return problems


def computed_lines(texts: dict) -> list:
    spec = parse_spec(texts[SPEC])
    model = Model(spec)
    return [model.line(item["id"], item["request"]) for item in spec["cases"]]


# MARK: - Self-test


def selftest() -> int:
    texts = read_texts()
    base = check(texts)
    if base:
        print("selftest: the files themselves do not pass --check:")
        for problem in base:
            print("  " + problem)
        return 1

    model = Model(parse_spec(texts[SPEC]))
    assert model.curve_permille("cape1067", 400) == 2
    assert model.curve_permille("cape1067", 300) == 3
    assert model.curve_permille("narrow762", 40) == 15
    assert model.reduced(1949, 850) == 1656
    assert model.reduced(2057, 800) == 1645
    assert model.crossing(308, 12, 10) == 116
    assert model.crossing(308, 12, 9) == 128
    assert model.crossing(308, 0, 9) == 0
    assert model.axle_ok(60, 4, 15_000) and not model.axle_ok(61, 4, 15_000)
    assert model.resistance(0, 40) == (12_000 + 4000 + 3200) * 1000

    doc_line = text_block(texts[DOC])[0]
    mutations = [
        ("a pinned constant", SPEC, "static let maxPushShuntSpeedKmh = 25", "static let maxPushShuntSpeedKmh = 26"),
        ("a constant's source", SPEC, 'id: "davisAMilliNewtonPerTonne", value: 12_000, source: .gameDefault', 'id: "davisAMilliNewtonPerTonne", value: 12_000, source: .exactMath'),
        ("the table and the static let", SPEC, 'id: "adhesionTyphoonRainPermille", value: 850', 'id: "adhesionTyphoonRainPermille", value: 851'),
        ("a locomotive's effort", SPEC, 'massTons: 96, axles: 6, tractiveEffortKN: 280', 'massTons: 96, axles: 6, tractiveEffortKN: 281'),
        ("a siding's length", SPEC, 'effectiveLengthM: 540, axleLoadLimitKg: 16_800', 'effectiveLengthM: 545, axleLoadLimitKg: 16_800'),
        ("a pinned line", SPEC, "cuts=1 workSec=900\"", "cuts=1 workSec=901\""),
        ("a case's request", SPEC, "wagonCount: 70,", "wagonCount: 71,"),
        ("a case's scenario", SPEC, 'scenarioId: "s11-senohachi-banker"', 'scenarioId: "s10-tokaido-siding-boundary"'),
        ("a scenario's cases", SPEC, 'caseIds: ["ft-15-senohachi-ef210-banker"]', "caseIds: []"),
        ("a helper of another gauge", SPEC, 'helperLocomotiveId: "traE500"', 'helperLocomotiveId: "afrDiesel"'),
        ("a table entry's source", SPEC, 'lengthM: 25, source: .gameDefault', 'lengthM: 25, source: .exactMath'),
        ("the pending list's levels", SPEC, 'id: "X1-total-mass", source: .exactMath', 'id: "X1-total-mass", source: .gameDefault'),
        ("a money sign", SPEC, 'nameZh: "西部幹線貨場"', 'nameZh: "西部幹線貨場 ' + DOLLAR + ' 12"'),
        ("a floating-point type", ENGINE, "enum RailFreightShuntingEngine {", "enum RailFreightShuntingEngine {\n    static let ratio: Double = 0"),
        ("a platform import", ENGINE, "import Foundation", "import Foundation\nimport SwiftUI"),
        ("a hard-coded limit", ENGINE, "request.pushSpeedKmh > Registry.maxPushShuntSpeedKmh", "request.pushSpeedKmh > 25"),
        ("a rounded-up adhesion", ENGINE, "tons * adhesionPermille / Registry.permilleWhole", "(tons * adhesionPermille + 999) / Registry.permilleWhole"),
        ("the decision's heading", DOC, "### 1562. ", "### 1563. "),
        ("a decision line", DOC, doc_line, doc_line.replace("workSec=900", "workSec=901")),
        ("a decision constant row", DOC, "| `crossingOccupancyLimitSeconds` | 120 |", "| `crossingOccupancyLimitSeconds` | 150 |"),
        ("a pending item", DOC, "`P7-adhesion-factors`", "`P7-adhesion`"),
        ("the boundary section", DOC, "舊版功能與外部專案查核", "舊版功能"),
        ("a forbidden word", DOC, "## 1.", "railway-reference-" + "private\n\n## 1."),
        ("the test class", TESTS, "final class RailFreightTonnageShuntingTests: XCTestCase", "final class FreightTests: XCTestCase"),
        ("a dollar in a test", TESTS, '"ghost"', '"' + DOLLAR + '12"'),
    ]
    failures = 0
    for name, path, old, new in mutations:
        if texts[path].count(old) < 1:
            print(f"selftest: mutation {name!r} does not apply")
            failures += 1
            continue
        changed = dict(texts)
        changed[path] = texts[path].replace(old, new, 1)
        if not check(changed):
            print(f"selftest: mutation {name!r} was not caught")
            failures += 1
    missing = dict(texts)
    missing[ENGINE] = None
    if not check(missing):
        print("selftest: a missing file was not caught")
        failures += 1
    if failures:
        return 1
    print(f"selftest: ok ({len(mutations) + 1} tamperings caught, arithmetic spot checks passed)")
    return 0


# MARK: - Pending


def pending() -> int:
    spec = parse_spec(read_texts()[SPEC])
    print("Decision 1562 assumptions (exactMath = invariant, gameDefault = pending calibration):")
    for item in spec["pending"]:
        print(f"  [{item['source']}] {item['id']}: {item['summary']}")
    print("gameDefault constants:")
    for item in spec["constants"]:
        if item["source"] == "gameDefault":
            print(f"  {item['id']} = {item['value']} ({item['note']})")
    print("gameDefault tables:")
    for loco in spec["locomotives"]:
        print(f"  locomotive {loco['id']}: {loco['massTons']} t, {loco['axles']} axles, {loco['tractiveEffortKN']} kN, {loco['lengthM']} m")
    for wagon in spec["wagons"]:
        print(f"  wagon {wagon['id']}: {wagon['cargo']}, tare {wagon['tareTons']} t, payload {wagon['payloadCapacityTons']} t, {wagon['lengthM']} m")
    for corridor in spec["corridors"]:
        print(
            f"  corridor {corridor['id']}: {corridor['maxGradePermille']} permille, R{corridor['minCurveRadiusM']} m, "
            f"{corridor['rulingSpeedKmh']} km/h, axle {corridor['axleLoadLimitKg']} kg, helper {corridor['helperLocomotiveId'] or 'none'}, "
            f"split {'yes' if corridor['splitAllowed'] else 'no'}"
        )
    for siding in spec["sidings"]:
        print(f"  siding {siding['id']}: {siding['effectiveLengthM']} m, axle {siding['axleLoadLimitKg']} kg, crossing {siding['levelCrossingWidthM']} m")
    count = sum(1 for item in spec["constants"] if item["source"] == "gameDefault")
    print(f"{len(spec['pending'])} assumptions, {count} gameDefault constants")
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="recompute the 16 cases and compare every file")
    group.add_argument("--selftest", action="store_true", help="tamper with the files in memory and make sure --check notices")
    group.add_argument("--pending", action="store_true", help="list the assumptions and every gameDefault value")
    group.add_argument("--lines", action="store_true", help="print the 16 recomputed lines")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    texts = read_texts()
    if args.lines:
        for line in computed_lines(texts):
            print(line)
        return 0
    problems = check(texts)
    if problems:
        for problem in problems:
            print(problem)
        print(f"check: {len(problems)} problem(s)")
        return 1
    print("check: ok (16 cases recomputed, 12 scenarios, every file agrees)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
