#!/usr/bin/env python3
"""Decision 1509 (MAP3D-COAST-UNDERPASS-ELEVATION-CONTRACT) checker.

Reads the two Swift files and the decision, then recomputes the 16
standard cases with the same integer formulas as
`Map3DCoastUnderpassEngine` and compares each digest line character for
character with the Swift registry, the decision's table and this file's
`EXPECTED_DIGESTS` (which `Map3DCoastUnderpassElevationTests` reads too).

    python3 -I tools/map3d-preview/coast_underpass_elevation_audit.py --check
    python3 -I tools/map3d-preview/coast_underpass_elevation_audit.py --selftest
    python3 -I tools/map3d-preview/coast_underpass_elevation_audit.py --pending
    python3 -I tools/map3d-preview/coast_underpass_elevation_audit.py --digests

Standard library only; reads nothing outside the repository and writes
nothing.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = "Sources/GamePresentation/Map3DCoastUnderpassElevationSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DCoastUnderpassElevationEngine.swift"
TEST = "Tests/GamePresentationTests/Map3DCoastUnderpassElevationTests.swift"
DOC = "docs/decisions/1509.md"
TOOL = "tools/map3d-preview/coast_underpass_elevation_audit.py"

HEADING = ("### 1509. Map3D 海岸水域與道路地下道統一高程基準、橋墩碰撞避讓及軌道雙向末站交接快查索引契約"
           "（MAP3D-COAST-UNDERPASS-ELEVATION-CONTRACT）")

# The 16 standard digests. Map3DCoastUnderpassElevationTests reads these
# lines (one quoted digest a line) and compares them with the Swift engine.
EXPECTED_DIGESTS = (
    "CU01|coastDatum|levelMM=0|faultCornersDropped=0|clampedToSea=false|tideSnapped=true|issues=none",
    "CU02|coastDatum|levelMM=1001|faultCornersDropped=0|clampedToSea=false|tideSnapped=false|issues=none",
    "CU03|coastDatum|levelMM=717000|faultCornersDropped=2|clampedToSea=false|tideSnapped=false|issues=none",
    "CU04|underpass|headroomMM=4500|requiredStackMM=5500|floodLineMM=none|steepestRampPermille=80|issues=none",
    "CU05|underpass|headroomMM=4700|requiredStackMM=5700|floodLineMM=1000|steepestRampPermille=80|issues=none",
    "CU06|underpass|headroomMM=4700|requiredStackMM=5700|floodLineMM=1000|steepestRampPermille=70|issues=floodRiskUnprotected",
    "CU07|underpass|headroomMM=4699|requiredStackMM=5700|floodLineMM=none|steepestRampPermille=81|issues=clearanceConflict+rampTooSteep",
    "CU08|underpass|headroomMM=3000|requiredStackMM=4000|floodLineMM=1000|steepestRampPermille=120|issues=freeboardViolation",
    "CU09|pierAvoidance|intrusionMM=2200|strategy=slideAlongSpan|slideMM=6000|offsetMM=0|portalSpanMM=0",
    "CU10|pierAvoidance|intrusionMM=2200|strategy=hammerheadAside|slideMM=0|offsetMM=2900|portalSpanMM=0",
    "CU11|pierAvoidance|intrusionMM=2200|strategy=portalFrame|slideMM=0|offsetMM=0|portalSpanMM=32000",
    "CU12|pierAvoidance|intrusionMM=2200|strategy=collisionBlocked|slideMM=0|offsetMM=0|portalSpanMM=0",
    "CU13|pierMerge|verdict=merge|spacingMM=8600|parallelPermille=950",
    "CU14|pierMerge|verdict=railwayAndRoadMergeForbidden|spacingMM=3000|parallelPermille=1000",
    "CU15|terminalIndex|entries=3|issues=none|lookup=deadEndTerminus/turnback=true/lock=1/effectiveMM=190000/overrunMM=10000",
    "CU16|terminalIndex|entries=3|issues=duplicateHandoffKey@jp-namba/downbound/1+turnbackOnUnidirectionalTrack@jp-namba/downbound/2+insufficientOverrunMargin@jp-namba/downbound/2+trainTooLongForPlatform@jp-namba/downbound/3|lookup=rejected/trainTooLongForPlatform",
)

# What is still to be measured or decided, beside every gameDefault constant.
PENDING_EXTRA = (
    ("scenarioInputs", "12 組情境與 16 個個案的輸入是示範規則的規劃值，不是各地實測的高程、淨空、跨距或股道長度"),
    ("mergeWindowRepoReach", "公路共墩在 main 的現行上限是 Map3DViaduct.neighbourReach 7 m；本契約上限 8.6 m 要不要回寫到 Map3DRoadBridgePiers 另案決定"),
    ("pumpCapacity", "抽水站的抽水量、集水井深度與停電備援沒有建模，只看有無宣告防洪閘與抽水"),
    ("sceneWiring", "本契約只是規格與檢查器；Map3DSceneBuilder、Map3DPierRoads、Map3DRoadBridgePiers 尚未呼叫它"),
    ("terminalIndexSource", "雙向末站索引的資料來源（哪一條線的哪一股道）尚未從遊戲的站場與股道資料產生"),
)

ENGINE_FUNCTIONS = (
    "func coastalDatum(", "func validateUnderpass(", "func classifyPier(", "func mergeVerdict(",
    "func lookupTerminalHandoff(", "func validateTerminalIndex(", "func rowIssues(", "func digest(",
)
ENGINE_GUARDS = (
    "if input.firstOwner != input.secondOwner { return .railwayAndRoadMergeForbidden }",
    "median - $0 <= R.shoreFaultThresholdMM",
    "sample.rawLevelMM <= R.seaDatumMM + R.tideBandMM",
    "input.floodGateCrestMM < line + R.coastalFreeboardMM",
    "slide * 1_000 <= input.spanMM * R.maxSlidePermille",
    "if trainLengthMM > entry.effectiveLengthMM { return .rejected(.trainTooLongForPlatform) }",
)
# Constants the engine must read by name (not the exact sums, not the cell count).
ENGINE_UNREAD = {"closedWaterMaxCells"}
EXACT_MATH = {
    "arterialStackMM": lambda c: c["pavementMM"] + c["arterialClearanceMM"] + c["deckSlabMM"],
    "urbanStackMM": lambda c: c["pavementMM"] + c["urbanClearanceMM"] + c["deckSlabMM"],
    "lightStackMM": lambda c: c["pavementMM"] + c["lightClearanceMM"] + c["deckSlabMM"],
    "portalMaxSpanMM": lambda c: 2 * c["portalHalfReachMM"],
    "floodSafetyLineAboveWaterMM": lambda c: c["tideBandMM"] + c["coastalFreeboardMM"],
}
BRIEF_VALUES = {
    "seaDatumMM": 0, "tideBandMM": 1_000, "coastalFreeboardMM": 1_200, "shoreFaultThresholdMM": 30_000,
    "arterialClearanceMM": 4_700, "urbanClearanceMM": 4_500, "lightClearanceMM": 3_000, "deckSlabMM": 800,
    "pavementMM": 200, "maxMotorRampPermille": 80, "carriagewayClearanceMM": 100, "maxSlidePermille": 300,
    "portalHalfReachMM": 16_000, "portalLegHalfMM": 800, "mergeWindowMinMM": 1_500, "mergeWindowMaxMM": 8_600,
}
RELATED_DECISIONS = ("611", "1052", "1057", "1417", "1507")


def forbidden_words():
    """The words no file of this decision may hold, built so this file does not hold them either."""
    return (
        "@" + "claude", "/" + "Users" + "/", "chien" + "linyeh", "railway-assets" + "-private",
        "railway-reference" + "-private", "duet" + "-ultra", "Swift" + "RailMac", "up" + "date/",
        "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean",
    )


# MARK: - A small reader of Swift literals


class Enum:
    def __init__(self, name):
        self.name = name

    def __eq__(self, other):
        return isinstance(other, Enum) and other.name == self.name

    def __repr__(self):
        return "." + self.name


TOKEN = re.compile(r'\s+|//[^\n]*|"(?:[^"\\]|\\.)*"|-?[0-9][0-9_]*|\.?[A-Za-z_][A-Za-z0-9_]*|[()\[\],:]')


def tokenize(text):
    tokens, at = [], 0
    while at < len(text):
        match = TOKEN.match(text, at)
        if not match:
            raise ValueError(f"cannot read Swift near {text[at:at + 30]!r}")
        token = match.group(0)
        at = match.end()
        if not token.strip() or token.startswith("//"):
            continue
        tokens.append(token)
    return tokens


class Reader:
    def __init__(self, tokens):
        self.tokens, self.at = tokens, 0

    def peek(self, ahead=0):
        return self.tokens[self.at + ahead] if self.at + ahead < len(self.tokens) else None

    def take(self, expected=None):
        token = self.peek()
        if token is None or (expected is not None and token != expected):
            raise ValueError(f"expected {expected!r}, found {token!r}")
        self.at += 1
        return token

    def arguments(self, closing):
        labelled, plain = {}, []
        while self.peek() != closing:
            if self.peek(1) == ":" and re.fullmatch(r"[A-Za-z_]\w*", self.peek() or ""):
                label = self.take()
                self.take(":")
                if label in labelled:
                    raise ValueError(f"label {label} twice")
                labelled[label] = self.value()
            else:
                plain.append(self.value())
            if self.peek() == ",":
                self.take(",")
        self.take(closing)
        return labelled, plain

    def value(self):
        token = self.take()
        if token == "[":
            _, items = self.arguments("]")
            return items
        if token.startswith('"'):
            return token[1:-1]
        if re.fullmatch(r"-?[0-9][0-9_]*", token):
            return int(token.replace("_", ""))
        if token in ("true", "false"):
            return token == "true"
        if token == "nil":
            return None
        if token.startswith("."):
            if self.peek() == "(":
                self.take("(")
                labelled, plain = self.arguments(")")
                return {"__case": token[1:], "payload": plain, **labelled}
            return Enum(token[1:])
        if self.peek() == "(":
            self.take("(")
            labelled, plain = self.arguments(")")
            if plain:
                raise ValueError(f"{token}( has an unlabelled argument")
            return {"__type": token, **labelled}
        raise ValueError(f"unexpected token {token!r}")


def swift_array(text, declaration):
    at = text.find(declaration)
    if at < 0:
        raise ValueError(f"missing {declaration!r}")
    start = at + len(declaration)
    if text[start:start + 1] != "[":
        raise ValueError(f"{declaration!r} is not followed by an array")
    depth, quoted, end = 0, False, None
    for n in range(start, len(text)):
        ch = text[n]
        if quoted:
            quoted = ch != '"'
        elif ch == '"':
            quoted = True
        elif ch == "[":
            depth += 1
        elif ch == "]":
            depth -= 1
            if depth == 0:
                end = n + 1
                break
    if end is None:
        raise ValueError(f"{declaration!r} never closes")
    reader = Reader(tokenize(text[start:end]))
    value = reader.value()
    if reader.peek() is not None:
        raise ValueError(f"{declaration!r} has text after its array")
    return value


def registry_lets(spec):
    body = spec.split("enum Map3DCoastUnderpassRegistry {", 1)
    if len(body) != 2:
        raise ValueError("missing enum Map3DCoastUnderpassRegistry")
    lets = {}
    for name, value in re.findall(r"^\s*static let (\w+) = (-?[0-9][0-9_]*)\s*$", body[1], re.M):
        if name in lets:
            raise ValueError(f"static let {name} twice")
        lets[name] = int(value.replace("_", ""))
    return lets


# MARK: - The same integer rules as Map3DCoastUnderpassEngine


def ceil_div(a, b):
    return (a + b - 1) // b


def joined(parts):
    return "+".join(parts) if parts else "none"


def swift_bool(value):
    return "true" if value else "false"


def coastal_datum(c, sample):
    kind = sample["kind"].name
    if kind in ("openSea", "tidalEstuary", "river"):
        snapped = sample["rawLevelMM"] <= c["seaDatumMM"] + c["tideBandMM"]
        return (c["seaDatumMM"] if snapped else sample["rawLevelMM"], 0, False, snapped, [])
    if kind != "closedLake":
        raise ValueError(f"unknown water kind {kind}")
    corners = sorted(sample["shoreCornersMM"])
    if not corners:
        return (c["seaDatumMM"], 0, False, False, ["emptyShore"])
    median = corners[(len(corners) - 1) // 2]
    kept = [x for x in corners if median - x <= c["shoreFaultThresholdMM"]]
    clamped = kept[0] < c["seaDatumMM"]
    return (c["seaDatumMM"] if clamped else kept[0], len(corners) - len(kept), clamped, False, [])


def clearance(c, road_class):
    return {"arterial": c["arterialClearanceMM"], "urban": c["urbanClearanceMM"], "light": c["lightClearanceMM"]}[road_class]


def validate_underpass(c, u):
    road_class = u["roadClass"].name
    issues = []
    headroom = u["overheadTopMM"] - c["deckSlabMM"] - (u["floorMM"] + c["pavementMM"])
    stack = c["pavementMM"] + clearance(c, road_class) + c["deckSlabMM"]
    steepest, bad = 0, not u["ramps"]
    for ramp in u["ramps"]:
        if ramp["runMM"] <= 0 or ramp["dropMM"] < 0:
            bad = True
            continue
        steepest = max(steepest, ceil_div(ramp["dropMM"] * 1000, ramp["runMM"]))
    if bad:
        issues.append("invalidGeometry")
    if headroom < clearance(c, road_class):
        issues.append("clearanceConflict")
    flood_line = None
    if u["localWaterLevelMM"] is not None:
        flood_line = u["localWaterLevelMM"] + c["tideBandMM"]
        if u["floorMM"] < flood_line:
            if not u["hasFloodGateAndPump"]:
                issues.append("floodRiskUnprotected")
            elif u["floodGateCrestMM"] < flood_line + c["coastalFreeboardMM"]:
                issues.append("freeboardViolation")
    limit = c["maxLightRampPermille"] if road_class == "light" else c["maxMotorRampPermille"]
    if steepest > limit:
        issues.append("rampTooSteep")
    return headroom, stack, flood_line, steepest, issues


def classify_pier(c, p):
    reach = p["footHalfAcrossMM"] + c["carriagewayClearanceMM"]
    intrusion = max(0, min(reach, p["roadRightMM"]) - max(-reach, p["roadLeftMM"]))
    if not (p["roadLeftMM"] < p["roadRightMM"] and p["footHalfAcrossMM"] > 0 and p["spanMM"] > 0):
        return intrusion, "collisionBlocked", 0, 0, 0
    if intrusion == 0:
        return 0, "keepInPlace", 0, 0, 0
    need = p["alongClearSlideMM"]
    if need is not None and need >= 0:
        slide = ceil_div(need, c["slideStepMM"]) * c["slideStepMM"]
        if slide * 1000 <= p["spanMM"] * c["maxSlidePermille"]:
            return intrusion, "slideAlongSpan", slide, 0, 0
    left_spot = p["roadLeftMM"] - c["carriagewayClearanceMM"] - p["footHalfAcrossMM"]
    right_spot = p["roadRightMM"] + c["carriagewayClearanceMM"] + p["footHalfAcrossMM"]
    spots = [abs(x) for x in (left_spot, right_spot) if abs(x) <= c["hammerheadReachMM"]]
    if spots:
        return intrusion, "hammerheadAside", 0, min(spots), 0
    left_leg = p["roadLeftMM"] - c["carriagewayClearanceMM"] - c["portalLegHalfMM"]
    right_leg = p["roadRightMM"] + c["carriagewayClearanceMM"] + c["portalLegHalfMM"]
    if -left_leg <= c["portalHalfReachMM"] and right_leg <= c["portalHalfReachMM"]:
        return intrusion, "portalFrame", 0, 0, right_leg - left_leg
    return intrusion, "collisionBlocked", 0, 0, 0


def merge_verdict(c, m):
    first, second = m["firstOwner"].name, m["secondOwner"].name
    if first != second:
        return "railwayAndRoadMergeForbidden"
    if first == "railway":
        return "railwayPairDeferredToDecision1417"
    if m["lateralSpacingMM"] < c["mergeWindowMinMM"]:
        return "tooClose"
    if m["lateralSpacingMM"] > c["mergeWindowMaxMM"]:
        return "tooFar"
    if m["parallelPermille"] < c["mergeParallelPermille"]:
        return "notParallel"
    return "merge"


DIRECTIONS = ("upbound", "downbound")


def key_of(k):
    direction = k["entryDirection"].name
    if direction not in DIRECTIONS:
        raise ValueError(f"unknown direction {direction}")
    return (k["stationID"], direction, k["trackEdgeID"])


def row_issues(c, e):
    issues = []
    if e["effectiveLengthMM"] <= 0 or e["plannedConsistLengthMM"] <= 0 or e["overrunMarginMM"] < 0:
        issues.append("invalidLength")
    if e["throatLockGroupID"] <= 0:
        issues.append("invalidThroatLockGroup")
    if e["supportsBidirectionalTurnback"] and not e["isBidirectionalTrack"]:
        issues.append("turnbackOnUnidirectionalTrack")
    dead_end = e["trackKind"].name == "deadEndTerminus"
    if dead_end and not e["supportsBidirectionalTurnback"]:
        issues.append("deadEndWithoutTurnback")
    if e["plannedConsistLengthMM"] > e["effectiveLengthMM"]:
        issues.append("trainTooLongForPlatform")
    margin = c["deadEndOverrunMarginMM"] if dead_end else c["throughOverrunMarginMM"]
    if e["overrunMarginMM"] < margin:
        issues.append("insufficientOverrunMargin")
    return issues


def terminal_index(c, t):
    rows, findings = {}, []
    for e in t["entries"]:
        key = key_of(e["key"])
        label = "/".join(str(x) for x in key)
        if key in rows:
            findings.append(f"duplicateHandoffKey@{label}")
            continue
        rows[key] = e
        findings.extend(f"{issue}@{label}" for issue in row_issues(c, e))
    e = rows.get(key_of(t["lookupKey"]))
    if e is None:
        lookup = "missing"
    elif t["lookupTrainLengthMM"] > e["effectiveLengthMM"]:
        lookup = "rejected/trainTooLongForPlatform"
    else:
        lookup = (f"{e['trackKind'].name}/turnback={swift_bool(e['supportsBidirectionalTurnback'])}/lock={e['throatLockGroupID']}"
                  f"/effectiveMM={e['effectiveLengthMM']}/overrunMM={e['overrunMarginMM']}")
    return len(rows), findings, lookup


def digest(c, case):
    cid, payload = case["id"], case["input"]
    kind, (value,) = payload["__case"], payload["payload"]
    if kind == "coastDatum":
        level, dropped, clamped, snapped, issues = coastal_datum(c, value)
        return (f"{cid}|coastDatum|levelMM={level}|faultCornersDropped={dropped}|clampedToSea={swift_bool(clamped)}"
                f"|tideSnapped={swift_bool(snapped)}|issues={joined(issues)}")
    if kind == "underpass":
        headroom, stack, flood, steepest, issues = validate_underpass(c, value)
        return (f"{cid}|underpass|headroomMM={headroom}|requiredStackMM={stack}"
                f"|floodLineMM={'none' if flood is None else flood}|steepestRampPermille={steepest}|issues={joined(issues)}")
    if kind == "pierAvoidance":
        intrusion, strategy, slide, offset, span = classify_pier(c, value)
        return (f"{cid}|pierAvoidance|intrusionMM={intrusion}|strategy={strategy}|slideMM={slide}"
                f"|offsetMM={offset}|portalSpanMM={span}")
    if kind == "pierMerge":
        return (f"{cid}|pierMerge|verdict={merge_verdict(c, value)}|spacingMM={value['lateralSpacingMM']}"
                f"|parallelPermille={value['parallelPermille']}")
    if kind == "terminalIndex":
        count, findings, lookup = terminal_index(c, value)
        return f"{cid}|terminalIndex|entries={count}|issues={joined(findings)}|lookup={lookup}"
    raise ValueError(f"unknown case kind {kind}")


# MARK: - The checks


def read_texts():
    texts = {}
    for name, path in (("spec", SPEC), ("engine", ENGINE), ("test", TEST), ("doc", DOC), ("tool", TOOL)):
        with open(os.path.join(ROOT, path), encoding="utf-8") as handle:
            texts[name] = handle.read()
    texts["expected"] = EXPECTED_DIGESTS
    return texts


def section(doc, title):
    match = re.search(rf"^## [^\n]*{re.escape(title)}[^\n]*\n(.*?)(?=^## |\Z)", doc, re.M | re.S)
    return match.group(1) if match else None


def check(texts):
    """Every difference found, as one line each; empty when all agree."""
    errors = []
    spec, engine, doc, test = texts["spec"], texts["engine"], texts["doc"], texts["test"]

    # Privacy and forbidden words, in all five files.
    for name in ("spec", "engine", "test", "doc", "tool"):
        for word in forbidden_words():
            if word in texts[name]:
                errors.append(f"{name}: holds a forbidden word ({len(word)} characters)")

    # Swift: imports, no floating point, the engine's functions and guards.
    for name in ("spec", "engine"):
        imports = re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", texts[name], re.M)
        if imports != ["Foundation"]:
            errors.append(f"{name}: imports {imports}, only Foundation is allowed")
        if re.search(r"\b(Double|Float|CGFloat|Float32|Float64)\b", texts[name]):
            errors.append(f"{name}: uses a floating-point type")
    for function in ENGINE_FUNCTIONS:
        if function not in engine:
            errors.append(f"engine: missing {function}")
    for guard in ENGINE_GUARDS:
        if guard not in engine:
            errors.append(f"engine: missing rule `{guard}`")

    try:
        lets = registry_lets(spec)
        table = swift_array(spec, "static let constants: [Map3DCoastUnderpassConstant] = ")
        scenarios = swift_array(spec, "static let scenarios: [Map3DCoastUnderpassScenario] = ")
        cases = swift_array(spec, "static let cases: [Map3DCoastUnderpassCase] = ")
    except ValueError as error:
        return errors + [f"spec: {error}"]

    # Constants: the static lets and the table agree, the brief's values hold, the sums are exact.
    keys = [row["key"] for row in table]
    if len(set(keys)) != len(keys):
        errors.append("spec: a constant key twice in the table")
    if set(keys) != set(lets):
        errors.append(f"spec: table keys and static lets differ: {sorted(set(keys) ^ set(lets))}")
    for row in table:
        if lets.get(row["key"]) != row["value"]:
            errors.append(f"spec: {row['key']} is {lets.get(row['key'])} as a static let and {row['value']} in the table")
    c = {row["key"]: row["value"] for row in table}
    for key, value in BRIEF_VALUES.items():
        if c.get(key) != value:
            errors.append(f"spec: {key} is {c.get(key)}, the decision says {value}")
    for key, formula in EXACT_MATH.items():
        try:
            if c.get(key) != formula(c):
                errors.append(f"spec: exactMath {key} is {c.get(key)}, its formula gives {formula(c)}")
        except (KeyError, TypeError):
            errors.append(f"spec: exactMath {key} cannot be computed")
        if next((row["basis"].name for row in table if row["key"] == key), None) != "exactMath":
            errors.append(f"spec: {key} is not marked exactMath")
    for row in table:
        if row["basis"].name == "exactMath" and row["key"] not in EXACT_MATH:
            errors.append(f"spec: {row['key']} is marked exactMath with no formula")
        if row["basis"].name not in ("inheritedDecision", "exactMath", "gameDefault"):
            errors.append(f"spec: {row['key']} has an unknown basis")
    for key in c:
        if key not in EXACT_MATH and key not in ENGINE_UNREAD and f"R.{key}" not in engine:
            errors.append(f"engine: never reads R.{key}")

    # Scenarios and cases.
    ids = [s["id"] for s in scenarios]
    if len(scenarios) != 12:
        errors.append(f"spec: {len(scenarios)} scenarios, the decision has 12")
    if len(set(ids)) != len(ids):
        errors.append("spec: a scenario id twice")
    if {s["region"].name for s in scenarios} != {"taiwan", "japan", "hongKong"}:
        errors.append("spec: the scenarios do not cover Taiwan, Japan and Hong Kong")
    case_ids = [x["id"] for x in cases]
    if case_ids != [f"CU{n:02d}" for n in range(1, 17)]:
        errors.append(f"spec: case ids are {case_ids}, not CU01 to CU16 in order")
    listed = [cid for s in scenarios for cid in s["caseIDs"]]
    if sorted(listed) != sorted(case_ids):
        errors.append("spec: the scenarios do not list every case exactly once")
    for s in scenarios:
        if not s["caseIDs"]:
            errors.append(f"spec: scenario {s['id']} has no case")
    for x in cases:
        owner = next((s for s in scenarios if s["id"] == x["scenarioID"]), None)
        if owner is None or x["id"] not in owner["caseIDs"]:
            errors.append(f"spec: case {x['id']} names scenario {x['scenarioID']}, which does not list it")
    kinds = {x["input"]["__case"] for x in cases}
    if kinds != {"coastDatum", "underpass", "pierAvoidance", "pierMerge", "terminalIndex"}:
        errors.append(f"spec: the cases cover {sorted(kinds)}")

    # The digests: recomputed = Swift expected = this file's = the decision's.
    try:
        computed = [digest(c, x) for x in cases]
    except (KeyError, ValueError, TypeError) as error:
        return errors + [f"spec: a case cannot be recomputed ({error})"]
    swift_expected = [x["expected"] for x in cases]
    tool_expected = list(texts["expected"])
    block = re.search(r"```text\n(.*?)```", doc, re.S)
    doc_expected = [line for line in (block.group(1).splitlines() if block else []) if line.startswith("CU")]
    for n, line in enumerate(computed):
        label = case_ids[n] if n < len(case_ids) else n
        if n >= len(swift_expected) or swift_expected[n] != line:
            errors.append(f"spec: {label} expects {swift_expected[n] if n < len(swift_expected) else None!r}, recomputed {line!r}")
        if n >= len(tool_expected) or tool_expected[n] != line:
            errors.append(f"tool: EXPECTED_DIGESTS for {label} differs from the recomputed line")
        if n >= len(doc_expected) or doc_expected[n] != line:
            errors.append(f"doc: the digest of {label} differs from the recomputed line")
    if len(tool_expected) != len(computed) or len(doc_expected) != len(computed):
        errors.append(f"digest counts differ: {len(computed)} recomputed, {len(tool_expected)} here, {len(doc_expected)} in the decision")

    # The decision.
    if doc.splitlines()[:1] != [HEADING]:
        errors.append("doc: the first line is not the decision's heading")
    for title in ("舊版功能與外部專案查核", "待定"):
        if section(doc, title) is None:
            errors.append(f"doc: no section {title}")
    for number in RELATED_DECISIONS:
        if f"決策 {number}" not in doc and f"[決策 {number}]" not in doc:
            errors.append(f"doc: never names decision {number}")
    for word in ("exactMath", "gameDefault", "inheritedDecision", "railwayAndRoadMergeForbidden", "O(1)"):
        if word not in doc:
            errors.append(f"doc: never says {word}")
    for row in table:
        pattern = rf"^\| `{re.escape(row['key'])}` \| {row['value']:_} \| [^|]+ \| {row['basis'].name} \|"
        if not re.search(pattern, doc, re.M):
            errors.append(f"doc: no table row `{row['key']}` | {row['value']} | … | {row['basis'].name}")
    pending = section(doc, "待定") or ""
    for row in table:
        if row["basis"].name == "gameDefault" and f"`{row['key']}`" not in pending:
            errors.append(f"doc: the pending list misses gameDefault {row['key']}")
    for key, _ in PENDING_EXTRA:
        if f"`{key}`" not in pending:
            errors.append(f"doc: the pending list misses {key}")

    # The XCTest reads this file's digests.
    if "EXPECTED_DIGESTS" not in test or "coast_underpass_elevation_audit.py" not in test:
        errors.append("test: does not read EXPECTED_DIGESTS from the checker")
    return errors


# MARK: - Self-test


def tamper(texts, name, old, new, count=1):
    if name == "expected":
        changed = list(texts["expected"])
        changed[old] = new
        return {**texts, "expected": tuple(changed)}
    if old not in texts[name]:
        raise AssertionError(f"self-test: {old!r} is not in {name}")
    return {**texts, name: texts[name].replace(old, new, count)}


def tampers(texts):
    spec = texts["spec"]
    found = []
    for name, value in re.findall(r"^\s*static let (\w+) = (-?[0-9][0-9_]*)\s*$", spec.split("enum Map3DCoastUnderpassRegistry {", 1)[1], re.M):
        old = f"static let {name} = {value}\n"
        found.append((f"static let {name} moved by 1", tamper(texts, "spec", old, f"static let {name} = {int(value.replace('_', '')) + 1}\n")))
    first = EXPECTED_DIGESTS[0]
    found += [
        ("a gameDefault constant marked inherited", tamper(texts, "spec", 'key: "coastalFreeboardMM", value: 1_200, unit: .millimetre, basis: .gameDefault',
                                                           'key: "coastalFreeboardMM", value: 1_200, unit: .millimetre, basis: .inheritedDecision')),
        ("an exact sum moved in both places", tamper(tamper(texts, "spec", "static let portalMaxSpanMM = 32_000\n", "static let portalMaxSpanMM = 32_001\n"),
                                                     "spec", 'key: "portalMaxSpanMM", value: 32_000', 'key: "portalMaxSpanMM", value: 32_001')),
        ("a brief value moved in both places", tamper(tamper(texts, "spec", "static let tideBandMM = 1_000\n", "static let tideBandMM = 900\n"),
                                                      "spec", 'key: "tideBandMM", value: 1_000', 'key: "tideBandMM", value: 900')),
        ("a Swift expected digest edited", tamper(texts, "spec", "issues=clearanceConflict+rampTooSteep\"", "issues=clearanceConflict\"")),
        ("this file's digest edited", tamper(texts, "expected", 0, first.replace("levelMM=0", "levelMM=1"))),
        ("the decision's digest edited", tamper(texts, "doc", "strategy=portalFrame|slideMM=0|offsetMM=0|portalSpanMM=32000", "strategy=portalFrame|slideMM=0|offsetMM=0|portalSpanMM=32001")),
        ("a case input changed", tamper(texts, "spec", "hasFloodGateAndPump: true, floodGateCrestMM: 2_200", "hasFloodGateAndPump: true, floodGateCrestMM: 2_199")),
        ("a ramp made steeper", tamper(texts, "spec", "Map3DUnderpassRamp(runMM: 70_000, dropMM: 5_600)", "Map3DUnderpassRamp(runMM: 70_000, dropMM: 5_601)")),
        ("a pier moved onto the road", tamper(texts, "spec", "roadLeftMM: -1_800, roadRightMM: 5_000", "roadLeftMM: -2_000, roadRightMM: 5_000")),
        ("a terminal key no longer duplicated", tamper(texts, "spec", 'trackEdgeID: 1), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 160_000, overrunMarginMM: 10_000, plannedConsistLengthMM: 120_000',
                                                       'trackEdgeID: 9), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 160_000, overrunMarginMM: 10_000, plannedConsistLengthMM: 120_000')),
        ("a lake corner moved past the fault line", tamper(texts, "spec", "717_000, 716_999, 0]", "716_999, 716_999, 0]")),
        ("a scenario id twice", tamper(texts, "spec", 'id: "tw-taitung-coast-viaduct-datum"', 'id: "tw-tainan-coast-viaduct-datum"')),
        ("a case names an unknown scenario", tamper(texts, "spec", 'id: "CU02", scenarioID: "tw-taitung-coast-viaduct-datum"', 'id: "CU02", scenarioID: "tw-nowhere"')),
        ("a case renumbered", tamper(texts, "spec", 'Map3DCoastUnderpassCase(id: "CU16"', 'Map3DCoastUnderpassCase(id: "CU17"')),
        ("a region dropped", tamper(tamper(texts, "spec", 'id: "hk-central-terminal-turnback", region: .hongKong', 'id: "hk-central-terminal-turnback", region: .japan'),
                "spec", 'id: "hk-hung-hom-waterfront-underpass", region: .hongKong', 'id: "hk-hung-hom-waterfront-underpass", region: .japan')),
        ("the engine imports SwiftUI", tamper(texts, "engine", "import Foundation\n", "import Foundation\nimport SwiftUI\n")),
        ("the engine uses Double", tamper(texts, "engine", "static func ceilDiv(_ a: Int, _ b: Int) -> Int {", "static func ceilDiv(_ a: Int, _ b: Int) -> Int {\n        _ = Double(a)")),
        ("the spec uses Float", tamper(texts, "spec", "let rawLevelMM: Int", "let rawLevelMM: Float")),
        ("an engine function renamed", tamper(texts, "engine", "func classifyPier(", "func placePier(")),
        ("the rail-road guard removed", tamper(texts, "engine", "if input.firstOwner != input.secondOwner { return .railwayAndRoadMergeForbidden }", "")),
        ("the freeboard rule weakened", tamper(texts, "engine", "input.floodGateCrestMM < line + R.coastalFreeboardMM", "input.floodGateCrestMM < line")),
        ("the decision's heading changed", tamper(texts, "doc", "### 1509. Map3D", "### 1510. Map3D")),
        ("the reuse section dropped", tamper(texts, "doc", "舊版功能與外部專案查核", "舊版查核")),
        ("a pending key dropped", tamper(texts, "doc", "- `pumpCapacity`", "- pumpCapacity")),
        ("a gameDefault key left out of pending", tamper(texts, "doc", "- `deckSlabMM`", "- deckSlab")),
        ("a decision table row changed", tamper(texts, "doc", "| `lightClearanceMM` | 3_000 |", "| `lightClearanceMM` | 3_100 |")),
        ("decision 1417 never named", tamper(texts, "doc", "決策 1417", "決策 14l7", count=-1)),
        ("a private path in the decision", tamper(texts, "doc", "## 10. 待定", "/" + "Users" + "/x\n\n## 10. 待定")),
        ("a mention in the spec", tamper(texts, "spec", "// Decision 1509", "// " + "@" + "claude" + " Decision 1509")),
        ("a private repository named in the engine", tamper(texts, "engine", "// MARK: - Results", "// " + "rail" + "-reference" + "\n// MARK: - Results")),
        ("the test stops reading the digests", tamper(texts, "test", "EXPECTED_DIGESTS", "DIGESTS", count=-1)),
    ]
    return found


def selftest():
    texts = read_texts()
    baseline = check(texts)
    if baseline:
        print("self-test: the files do not pass --check:\n  " + "\n  ".join(baseline))
        return 1
    found = tampers(texts)
    missed = [name for name, changed in found if not check(changed)]
    if len(found) < 32:
        print(f"self-test: only {len(found)} tampers, at least 32 are needed")
        return 1
    if missed:
        print("self-test: these tampers were not caught:\n  " + "\n  ".join(missed))
        return 1
    print(f"self-test: OK, {len(found)} tampers, every one caught")
    return 0


def pending():
    texts = read_texts()
    table = swift_array(texts["spec"], "static let constants: [Map3DCoastUnderpassConstant] = ")
    rows = [(row["key"], f"{row['value']} {row['unit'].name}：{row['source']}") for row in table if row["basis"].name == "gameDefault"]
    print(f"pending: {len(rows)} gameDefault constants, {len(PENDING_EXTRA)} other items")
    for key, text in rows:
        print(f"  gameDefault  {key}  {text}")
    for key, text in PENDING_EXTRA:
        print(f"  open         {key}  {text}")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--digests", action="store_true")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    texts = read_texts()
    if args.digests:
        table = swift_array(texts["spec"], "static let constants: [Map3DCoastUnderpassConstant] = ")
        c = {row["key"]: row["value"] for row in table}
        for case in swift_array(texts["spec"], "static let cases: [Map3DCoastUnderpassCase] = "):
            print(digest(c, case))
        return 0
    errors = check(texts)
    if errors:
        print(f"check: {len(errors)} differences\n  " + "\n  ".join(errors))
        return 1
    spec = texts["spec"]
    counts = [len(swift_array(spec, f"static let {name}: [{kind}] = ")) for name, kind in (
        ("constants", "Map3DCoastUnderpassConstant"), ("scenarios", "Map3DCoastUnderpassScenario"), ("cases", "Map3DCoastUnderpassCase"))]
    print(f"check: OK, {counts[0]} constants, {counts[1]} scenarios, {counts[2]} cases agree with the Swift engine's formulas and the decision")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
