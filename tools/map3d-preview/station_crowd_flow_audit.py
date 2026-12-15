#!/usr/bin/env python3
"""Decision 1518: audit of the Map3D station crowd flow contract.

Reads, as text and without building anything:

- `Sources/GamePresentation/Map3DStationCrowdFlowSpec.swift` (the registry:
  constants, density thresholds, device budgets, 12 scenarios, 16 cases with
  their expected lines, tunables and formulas);
- `Sources/GamePresentation/Map3DStationCrowdFlowEngine.swift` (integer only,
  Foundation only, the engine's entry points present);
- `docs/decisions/1518.md` (its heading, the 16 expected lines in the
  `crowd-cases` block, the pending list and the exactMath formulas);

then recomputes every case with the same integer formulas, written again
here, and compares each line character by character with the Swift registry
and the decision.

Usage:
    python3 -I tools/map3d-preview/station_crowd_flow_audit.py --check
    python3 -I tools/map3d-preview/station_crowd_flow_audit.py --selftest
    python3 -I tools/map3d-preview/station_crowd_flow_audit.py --pending
    python3 -I tools/map3d-preview/station_crowd_flow_audit.py --cases

Python standard library only.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = "Sources/GamePresentation/Map3DStationCrowdFlowSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DStationCrowdFlowEngine.swift"
DECISION = "docs/decisions/1518.md"
TESTS = "Tests/GamePresentationTests/Map3DStationCrowdFlowTests.swift"
TOOL = "tools/map3d-preview/station_crowd_flow_audit.py"

HEADING = (
    "### 1518. Map3D 月台人潮熱度分佈、排隊分流視覺化與 4 級裝置行人實例上限契約"
    "（MAP3D-STATION-CROWD-FLOW-VISUAL-SPEC）"
)

# The contract's numbers, written again here on purpose: a change on the
# Swift side alone is caught.
CONSTANTS = {
    "maxPlatformActors": 96,
    "compressionPassThrough": 20,
    "compressionDivisor": 4,
    "yellowLineSetbackMm": 800,
    "minSafeQueueDepthMm": 1200,
    "queueSpacingMm": 550,
    "baseZoneWeightPermille": 1000,
    "hotZoneBonusPermille": 250,
    "coldZonePenaltyPermille": 200,
    "minFocusedStationSharePermille": 400,
    "animatedFullBelowM": 140,
    "staticBelowM": 380,
}
MAX_PLATFORM_ACTORS = CONSTANTS["maxPlatformActors"]
THRESHOLDS = [("sparse", 0), ("comfortable", 25), ("busy", 80), ("crowded", 160), ("crushWarning", 280)]
BUDGETS = {"gb4": 240, "gb6": 420, "gb8": 720, "gb12Plus": 1200}

# id: (nameZh, region, waiting, areaSqm, widthMm, island, cars, doors)
SCENARIOS = {
    "shinjuku-chuo-rapid-am-peak": ("新宿 中央線快速 早尖峰", "japan", 1200, 400, 9000, True, 10, 4),
    "taipei-main-bannan-transfer": ("台北車站 板南線轉乘", "taiwan", 300, 300, 10000, True, 6, 4),
    "taipei-main-tra-transfer": ("台北車站 台鐵轉乘", "taiwan", 280, 170, 8000, True, 10, 3),
    "admiralty-island-line-peak": ("金鐘 島式月台 尖峰", "hongKong", 840, 300, 11000, True, 8, 4),
    "guanshan-offpeak": ("關山 離峰", "taiwan", 6, 420, 4500, False, 4, 2),
    "fuli-offpeak": ("富里 離峰", "taiwan", 3, 300, 4000, False, 3, 2),
    "kaohsiung-formosa-boulevard": ("高雄 美麗島 轉乘", "taiwan", 150, 400, 9000, True, 3, 4),
    "umeda-midosuji-peak": ("梅田 御堂筋線 尖峰", "japan", 600, 350, 8500, False, 10, 4),
    "legacy-narrow-island": ("老式窄島式月台（泛例）", "japan", 40, 120, 2700, True, 4, 3),
    "helsinki-central-commuter": ("赫爾辛基中央車站 通勤月台", "finland", 120, 700, 7000, False, 8, 2),
    "helsinki-kamppi-metro": ("赫爾辛基 坎皮 地鐵", "finland", 90, 260, 9000, True, 4, 3),
    "mong-kok-cross-platform": ("旺角 同月台轉乘", "hongKong", 700, 320, 12000, True, 8, 4),
}

# Platform cases: id -> (scenario or None, waiting, areaSqm, widthMm, island, cars, doors)
PLATFORM_CASES = {
    "C01": ("shinjuku-chuo-rapid-am-peak", 1200, 400, 9000, True, 10, 4),
    "C02": ("taipei-main-bannan-transfer", 300, 300, 10000, True, 6, 4),
    "C03": ("taipei-main-tra-transfer", 280, 170, 8000, True, 10, 3),
    "C04": ("admiralty-island-line-peak", 840, 300, 11000, True, 8, 4),
    "C05": ("guanshan-offpeak", 6, 420, 4500, False, 4, 2),
    "C06": ("legacy-narrow-island", 40, 120, 2700, True, 4, 3),
    "C07": (None, 24, 100, 2799, True, 2, 2),
    "C08": (None, 25, 100, 2000, False, 1, 3),
    "C09": (None, 0, 500, 9000, True, 16, 4),
    "C10": (None, 324, 1000, 3500, False, 12, 4),
}
# Scene cases: id -> (tier, [(stationID, desiredActors, distanceM, focused)])
SCENE_CASES = {
    "C11": ("gb4", [
        ("jp-shinjuku", 96, 60, True),
        ("jp-yoyogi", 96, 100, False),
        ("jp-shin-okubo", 96, 200, False),
        ("jp-minami-shinjuku", 96, 300, False),
        ("jp-harajuku", 96, 400, False),
    ]),
    "C12": ("gb6", [
        ("tw-taipei-main", 96, 45, True),
        ("tw-ximen", 96, 150, False),
        ("tw-beimen", 80, 90, False),
        ("tw-shandao-temple", 96, 260, False),
        ("tw-zhongshan", 96, 139, False),
    ]),
}
LOD_CASES = {"C13": 139, "C14": 140, "C15": 379, "C16": 380}
CASE_IDS = [f"C{n:02d}" for n in range(1, 17)]

GAME_DEFAULTS = [
    "maxPlatformActors", "compressionPassThrough", "compressionDivisor",
    "densityComfortableFrom", "densityBusyFrom", "densityCrowdedFrom", "densityCrushWarningFrom",
    "yellowLineSetbackMm", "minSafeQueueDepthMm", "queueSpacingMm",
    "hotZoneBonusPermille", "coldZonePenaltyPermille",
    "gb4MaxScenePedestrians", "gb6MaxScenePedestrians", "gb8MaxScenePedestrians", "gb12PlusMaxScenePedestrians",
    "animatedFullBelowM", "staticBelowM", "minFocusedStationSharePermille", "scenarioInputs",
]
TUNABLE_VALUES = {
    "maxPlatformActors": 96, "compressionPassThrough": 20, "compressionDivisor": 4,
    "densityComfortableFrom": 25, "densityBusyFrom": 80, "densityCrowdedFrom": 160, "densityCrushWarningFrom": 280,
    "yellowLineSetbackMm": 800, "minSafeQueueDepthMm": 1200, "queueSpacingMm": 550,
    "hotZoneBonusPermille": 250, "coldZonePenaltyPermille": 200,
    "gb4MaxScenePedestrians": 240, "gb6MaxScenePedestrians": 420, "gb8MaxScenePedestrians": 720,
    "gb12PlusMaxScenePedestrians": 1200,
    "animatedFullBelowM": 140, "staticBelowM": 380, "minFocusedStationSharePermille": 400, "scenarioInputs": 12,
}
EXACT_MATH = [
    "densityPer100Sqm", "desiredActors", "queueDepthMm", "laneCenterOffsetsMm",
    "doorZoneLargestRemainder", "sceneFocusFloor", "sceneProportionalRemainder",
]
ENGINE_FUNCTIONS = [
    "densityPer100Sqm", "densityLevel", "desiredActors", "evaluatePlatform", "doorZoneWeightsPermille",
    "partition", "lod", "allocateScene", "format", "selfCheck",
]
# Built from pieces so that this file does not itself hold them.
FORBIDDEN = [
    "@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets-" + "private",
    "railway-reference-" + "private", "duet-" + "ultra", "Swift" + "RailMac", "upd" + "ate/",
    "reference_" + "snapshot", "rail-" + "reference", "site_archive_" + "clean",
]


class AuditError(Exception):
    pass


# ---------------------------------------------------------------- formulas

def density_per_100(waiting: int, area: int) -> int:
    return (waiting * 100) // area


def density_level(density: int) -> str:
    level = THRESHOLDS[0][0]
    for name, lower in THRESHOLDS:
        if density >= lower:
            level = name
    return level


def desired_actors(waiting: int) -> int:
    c = CONSTANTS
    if waiting == 0:
        return 0
    if waiting <= c["compressionPassThrough"]:
        raw = waiting
    else:
        raw = c["compressionPassThrough"] + (waiting - c["compressionPassThrough"]) // c["compressionDivisor"]
    return min(c["maxPlatformActors"], raw)


def door_weights(cars: int, doors: int) -> list[int]:
    c = CONSTANTS
    centre = {(cars - 1) // 2, cars // 2}
    ends = {0, cars - 1} if cars >= 3 else set()
    weights = []
    for car in range(cars):
        if car in centre:
            w = c["baseZoneWeightPermille"] + c["hotZoneBonusPermille"]
        elif car in ends:
            w = c["baseZoneWeightPermille"] - c["coldZonePenaltyPermille"]
        else:
            w = c["baseZoneWeightPermille"]
        weights.extend([w] * doors)
    return weights


def partition(total: int, weights: list[int]) -> list[int]:
    whole = sum(weights)
    shares = [total * w // whole for w in weights]
    rests = [total * w % whole for w in weights]
    left = total - sum(shares)
    order = sorted(range(len(weights)), key=lambda i: (-rests[i], i))
    for i in order[:left]:
        shares[i] += 1
    return shares


def lod(distance: int) -> str:
    if distance < CONSTANTS["animatedFullBelowM"]:
        return "animatedFull"
    if distance < CONSTANTS["staticBelowM"]:
        return "staticBillboardOrLowPoly"
    return "culled"


def platform(waiting, area, width, island, cars, doors) -> dict:
    c = CONSTANTS
    if not (0 <= waiting <= 1_000_000 and 1 <= area <= 1_000_000 and 1 <= width <= 50_000):
        raise AuditError("platform input out of range")
    if not (1 <= cars <= 16 and 2 <= doors <= 4):
        raise AuditError("formation out of range")
    density = density_per_100(waiting, area)
    level = density_level(density)
    actors = desired_actors(waiting)
    depth = width - (2 * c["yellowLineSetbackMm"] if island else c["yellowLineSetbackMm"])
    if depth < c["queueSpacingMm"]:
        raise AuditError("platform too narrow for a queue")
    single = depth < c["minSafeQueueDepthMm"]
    lanes = 1 if single else 2
    offsets = [c["yellowLineSetbackMm"] + c["queueSpacingMm"] // 2 + k * c["queueSpacingMm"] for k in range(lanes)]
    if offsets[-1] + c["queueSpacingMm"] // 2 > c["yellowLineSetbackMm"] + depth:
        raise AuditError("a lane crosses the yellow line")
    shares = partition(actors, door_weights(cars, doors))
    rows = (max(shares) + lanes - 1) // lanes if shares else 0
    return {
        "density": density, "level": level, "overcrowded": level == "crushWarning", "actors": actors,
        "depth": depth, "file": "narrowPlatformSingleFile" if single else "doubleFile", "offsets": offsets,
        "shares": shares, "cars": cars, "doors": doors, "rows": rows,
    }


def platform_line(cid: str, waiting, area, width, island, cars, doors) -> str:
    r = platform(waiting, area, width, island, cars, doors)
    groups = [r["shares"][i * doors:(i + 1) * doors] for i in range(cars)]
    door_text = "/".join(",".join(str(x) for x in g) for g in groups)
    return (
        f"{cid} platform waiting={waiting} area={area} density={r['density']} level={r['level']} "
        f"overcrowded={'true' if r['overcrowded'] else 'false'} actors={r['actors']} depth={r['depth']} "
        f"file={r['file']} lanes={','.join(str(o) for o in r['offsets'])} zones={cars * doors} "
        f"doors={door_text} sum={sum(r['shares'])} maxRows={r['rows']}"
    )


def scene(tier: str, stations) -> dict:
    cap = BUDGETS[tier]
    ids = [s[0] for s in stations]
    if len(set(ids)) != len(ids) or any(not i for i in ids):
        raise AuditError("station ids must be unique and non-empty")
    if sum(1 for s in stations if s[3]) > 1:
        raise AuditError("at most one focused station")
    order = sorted(stations, key=lambda s: (0 if s[3] else 1, s[2], s[0]))
    levels = {s[0]: lod(s[2]) for s in order}
    demand = {s[0]: (0 if levels[s[0]] == "culled" else s[1]) for s in order}
    total = sum(demand.values())
    focus = next((s[0] for s in order if s[3]), None)
    floor = min(demand[focus], cap * CONSTANTS["minFocusedStationSharePermille"] // 1000) if focus else 0
    if total <= cap:
        alloc = dict(demand)
    else:
        alloc = {s[0]: 0 for s in order}
        rest = dict(demand)
        if focus:
            alloc[focus] = floor
            rest[focus] -= floor
        room = cap - floor
        whole = sum(rest.values())
        frac = {}
        for s in order:
            alloc[s[0]] += room * rest[s[0]] // whole
            frac[s[0]] = room * rest[s[0]] % whole
        left = cap - sum(alloc.values())
        for s in order:
            if left == 0:
                break
            if frac[s[0]] > 0:
                alloc[s[0]] += 1
                left -= 1
    drawn = sum(alloc.values())
    if drawn > cap:
        raise AuditError("scene over budget")
    return {
        "cap": cap, "demand": total, "drawn": drawn, "floor": floor, "focus": alloc[focus] if focus else 0,
        "animated": sum(alloc[s[0]] for s in order if levels[s[0]] == "animatedFull"),
        "static": sum(alloc[s[0]] for s in order if levels[s[0]] == "staticBillboardOrLowPoly"),
        "order": [(s[0], alloc[s[0]], s[1], levels[s[0]]) for s in order],
    }


def scene_line(cid: str, tier: str, stations) -> str:
    r = scene(tier, stations)
    entries = ",".join(f"{i}:{a}/{d}:{lv}" for i, a, d, lv in r["order"])
    return (
        f"{cid} scene tier={tier} cap={r['cap']} demand={r['demand']} drawn={r['drawn']} "
        f"focusFloor={r['floor']} focus={r['focus']} animated={r['animated']} static={r['static']} alloc={entries}"
    )


def lod_line(cid: str, distance: int) -> str:
    return f"{cid} lod distance={distance} level={lod(distance)}"


def computed_lines() -> dict[str, str]:
    lines = {}
    for cid, (_, *args) in PLATFORM_CASES.items():
        lines[cid] = platform_line(cid, *args)
    for cid, (tier, stations) in SCENE_CASES.items():
        lines[cid] = scene_line(cid, tier, stations)
    for cid, distance in LOD_CASES.items():
        lines[cid] = lod_line(cid, distance)
    return {cid: lines[cid] for cid in CASE_IDS}


# ---------------------------------------------------------------- parsing

def number(text: str) -> int:
    return int(text.replace("_", ""))


CONSTANT = re.compile(r"public static let (\w+)(?:: Int)? = ([0-9_]+)\s*$", re.MULTILINE)
THRESHOLD = re.compile(r"threshold\(\.(\w+), from: ([0-9_]+)\)")
BUDGET = re.compile(r"budget\(\.(\w+), maxScenePedestrians: ([0-9_]+)\)")
SCENARIO = re.compile(
    r'scenario\("([^"]+)", "([^"]+)", \.(\w+), waiting: ([0-9_]+), areaSqm: ([0-9_]+), '
    r'widthMm: ([0-9_]+), island: (true|false), cars: (\d+), doors: (\d+)\)'
)
PLATFORM_CASE = re.compile(
    r'platformCase\(\s*"(C\d\d)", scenario: (nil|"[^"]+"), waiting: ([0-9_]+), areaSqm: ([0-9_]+), '
    r'widthMm: ([0-9_]+), island: (true|false), cars: (\d+), doors: (\d+),\s*expected: "([^"]*)"\s*\)'
)
SCENE_CASE = re.compile(r'sceneCase\(\s*"(C\d\d)", tier: \.(\w+), stations: \[(.*?)\],\s*expected: "([^"]*)"\s*\)', re.DOTALL)
STATION = re.compile(r'station\("([^"]+)", actors: ([0-9_]+), distanceM: ([0-9_]+), focused: (true|false)\)')
LOD_CASE = re.compile(r'lodCase\(\s*"(C\d\d)", distanceM: ([0-9_]+),\s*expected: "([^"]*)"\s*\)')
TUNABLE = re.compile(r'tunable\("(\w+)", ([0-9_]+), unit: "([^"]*)", \.(\w+)\)')
FORMULA = re.compile(r'formula\("(\w+)", "([^"]*)", \.(\w+)\)')
CASE_ID = re.compile(r'"(C\d\d)"')
STRUCT = re.compile(r"public (?:struct|enum) (\w+)(?::\s*([^{]*))?\{")


def parse_spec(text: str) -> dict:
    spec = {
        "constants": {k: number(v) for k, v in CONSTANT.findall(text)},
        "thresholds": [(k, number(v)) for k, v in THRESHOLD.findall(text)],
        "budgets": {k: number(v) for k, v in BUDGET.findall(text)},
        "scenarios": [],
        "cases": {},
        "case_order": [],
        "tunables": [(k, number(v), u, s) for k, v, u, s in TUNABLE.findall(text)],
        "formulas": [(k, f, s) for k, f, s in FORMULA.findall(text)],
    }
    for sid, name, region, w, a, wd, isl, cars, doors in SCENARIO.findall(text):
        spec["scenarios"].append((sid, name, region, number(w), number(a), number(wd), isl == "true", int(cars), int(doors)))
    for m in PLATFORM_CASE.finditer(text):
        cid, scen, w, a, wd, isl, cars, doors, expected = m.groups()
        spec["cases"].setdefault(cid, []).append(("platform", (
            None if scen == "nil" else scen.strip('"'), number(w), number(a), number(wd), isl == "true", int(cars), int(doors)
        ), expected))
    for m in SCENE_CASE.finditer(text):
        cid, tier, body, expected = m.groups()
        stations = [(i, number(a), number(d), f == "true") for i, a, d, f in STATION.findall(body)]
        spec["cases"].setdefault(cid, []).append(("scene", (tier, stations), expected))
    for m in LOD_CASE.finditer(text):
        cid, d, expected = m.groups()
        spec["cases"].setdefault(cid, []).append(("lod", number(d), expected))
    block = text.split("static let cases", 1)
    if len(block) == 2:
        spec["case_order"] = re.findall(r'(?:platformCase|sceneCase|lodCase)\(\s*"(C\d\d)"', block[1])
    return spec


def md_case_lines(text: str) -> list[str]:
    m = re.search(r"<!-- crowd-cases:begin -->\s*```text\n(.*?)```\s*<!-- crowd-cases:end -->", text, re.DOTALL)
    if not m:
        return []
    return [line for line in m.group(1).splitlines() if line.strip()]


def md_pending(text: str) -> list[tuple[str, str]]:
    m = re.search(r"<!-- crowd-pending:begin -->(.*?)<!-- crowd-pending:end -->", text, re.DOTALL)
    if not m:
        return []
    return re.findall(r"^- `(\w+)` = ([^：\s]+)", m.group(1), re.MULTILINE)


def md_exact(text: str) -> list[str]:
    m = re.search(r"<!-- crowd-exact:begin -->(.*?)<!-- crowd-exact:end -->", text, re.DOTALL)
    if not m:
        return []
    return re.findall(r"^- `(\w+)`（exactMath）", m.group(1), re.MULTILINE)


# ---------------------------------------------------------------- checks

def problems(texts: dict[str, str]) -> list[str]:
    out: list[str] = []
    spec_text, engine_text, md_text = texts[SPEC], texts[ENGINE], texts[DECISION]
    spec = parse_spec(spec_text)

    for key, value in CONSTANTS.items():
        if spec["constants"].get(key) != value:
            out.append(f"spec constant {key} is {spec['constants'].get(key)}, contract {value}")
    if spec["thresholds"] != THRESHOLDS:
        out.append(f"density thresholds {spec['thresholds']} != {THRESHOLDS}")
    if spec["budgets"] != BUDGETS or list(spec["budgets"]) != list(BUDGETS):
        out.append(f"device budgets {spec['budgets']} != {BUDGETS}")

    ids = [s[0] for s in spec["scenarios"]]
    if len(ids) != 12 or len(set(ids)) != 12:
        out.append(f"scenarios: {len(ids)} rows, {len(set(ids))} unique (12 wanted)")
    for row in spec["scenarios"]:
        want = SCENARIOS.get(row[0])
        if want is None:
            out.append(f"scenario {row[0]} is not in the contract")
        elif tuple(row[1:]) != want:
            out.append(f"scenario {row[0]} is {row[1:]}, contract {want}")
        else:
            try:
                r = platform(*row[3:])
                if sum(r["shares"]) != r["actors"] or min(r["shares"]) < 0:
                    out.append(f"scenario {row[0]} does not conserve actors")
            except AuditError as error:
                out.append(f"scenario {row[0]}: {error}")
    if {s[2] for s in spec["scenarios"]} != {"taiwan", "japan", "hongKong", "finland"}:
        out.append("scenarios do not cover Taiwan, Japan, Hong Kong and Finland")
    for sid in SCENARIOS:
        if sid not in ids:
            out.append(f"scenario {sid} is missing")

    if spec["case_order"] != CASE_IDS:
        out.append(f"case order {spec['case_order']} != C01..C16")
    expected = computed_lines()
    for cid in CASE_IDS:
        rows = spec["cases"].get(cid, [])
        if len(rows) != 1:
            out.append(f"case {cid} appears {len(rows)} times in the spec")
            continue
        kind, inputs, line = rows[0]
        if cid in PLATFORM_CASES:
            if kind != "platform" or inputs != PLATFORM_CASES[cid]:
                out.append(f"case {cid} inputs {inputs} != contract {PLATFORM_CASES[cid]}")
            scen = PLATFORM_CASES[cid][0]
            if scen is not None and SCENARIOS[scen][2:] != PLATFORM_CASES[cid][1:]:
                out.append(f"case {cid} does not match scenario {scen}")
            if kind == "platform" and inputs[0] is not None:
                row = next((s for s in spec["scenarios"] if s[0] == inputs[0]), None)
                if row is None or tuple(row[3:]) != tuple(inputs[1:]):
                    out.append(f"case {cid} inputs differ from its scenario {inputs[0]}")
        elif cid in SCENE_CASES:
            if kind != "scene" or inputs != SCENE_CASES[cid]:
                out.append(f"case {cid} inputs {inputs} != contract {SCENE_CASES[cid]}")
        elif kind != "lod" or inputs != LOD_CASES[cid]:
            out.append(f"case {cid} inputs {inputs} != contract {LOD_CASES[cid]}")
        if line != expected[cid]:
            out.append(f"spec expected line of {cid} differs:\n  spec:     {line}\n  computed: {expected[cid]}")

    # The cases the decision promises.
    c01 = platform(*PLATFORM_CASES["C01"][1:])
    if not (c01["level"] == "crushWarning" and c01["actors"] == 96 and c01["cars"] * c01["doors"] == 40):
        out.append("C01 is not a 10 x 4 crushWarning at 96 actors")
    if platform(*PLATFORM_CASES["C05"][1:])["actors"] != 6:
        out.append("C05 does not show its 6 passengers one to one")
    if platform(*PLATFORM_CASES["C06"][1:])["file"] != "narrowPlatformSingleFile":
        out.append("C06 is not a single file")
    if platform(*PLATFORM_CASES["C09"][1:])["actors"] != 0:
        out.append("C09 does not draw nobody")
    c11 = scene(*SCENE_CASES["C11"])
    if not (SCENE_CASES["C11"][0] == "gb4" and c11["demand"] > 240 >= c11["drawn"] and c11["focus"] * 1000 >= 400 * 240):
        out.append("C11 is not a trimmed 4 GB scene with its focus floor")
    if sorted(LOD_CASES.values()) != [139, 140, 379, 380]:
        out.append("LOD cases are not 139, 140, 379 and 380 m")

    tunables = {k: (v, u, s) for k, v, u, s in spec["tunables"]}
    for key in GAME_DEFAULTS:
        if key not in tunables:
            out.append(f"tunable {key} is missing")
        elif tunables[key][2] != "gameDefault":
            out.append(f"tunable {key} is {tunables[key][2]}, not gameDefault")
        elif tunables[key][0] != TUNABLE_VALUES[key]:
            out.append(f"tunable {key} = {tunables[key][0]}, contract {TUNABLE_VALUES[key]}")
    formulas = {k: s for k, _, s in spec["formulas"]}
    for key in EXACT_MATH:
        if formulas.get(key) != "exactMath":
            out.append(f"formula {key} is {formulas.get(key)}, not exactMath")

    for name, text in ((SPEC, spec_text), (ENGINE, engine_text)):
        imports = re.findall(r"^\s*(?:@\w+\s+)?import\s+(\w+)", text, re.MULTILINE)
        if imports != ["Foundation"]:
            out.append(f"{name} imports {imports}, only Foundation allowed")
        if re.search(r"\b(Double|Float|CGFloat|Decimal|Float32|Float64)\b", text):
            out.append(f"{name} uses a floating point or decimal type")
        for type_name, conformances in STRUCT.findall(text):
            if "Sendable" not in (conformances or ""):
                out.append(f"{name}: {type_name} is not Sendable")
    for function in ENGINE_FUNCTIONS:
        if not re.search(rf"public static func {function}\(", engine_text):
            out.append(f"engine has no public static func {function}(")

    if not md_text.startswith(HEADING + "\n"):
        out.append("decision 1518 does not start with its heading")
    md_lines = md_case_lines(md_text)
    if md_lines != [expected[c] for c in CASE_IDS]:
        out.append("decision 1518's crowd-cases block differs from the computed lines")
    pending = dict(md_pending(md_text))
    for key in GAME_DEFAULTS:
        if key not in pending:
            out.append(f"decision 1518's pending list has no {key}")
        elif number(pending[key]) != TUNABLE_VALUES[key]:
            out.append(f"decision 1518 lists {key} = {pending[key]}, contract {TUNABLE_VALUES[key]}")
    if sorted(md_exact(md_text)) != sorted(EXACT_MATH):
        out.append("decision 1518's exactMath list differs from the formulas")
    if "舊版功能與外部專案查核" not in md_text:
        out.append("decision 1518 has no 舊版功能與外部專案查核 section")

    for name, text in texts.items():
        for word in FORBIDDEN:
            if word in text:
                out.append(f"{name} holds a forbidden word")
    return out


def read_texts(root: Path) -> dict[str, str]:
    texts = {}
    for name in (SPEC, ENGINE, DECISION, TESTS, TOOL):
        path = root / name
        texts[name] = path.read_text(encoding="utf-8") if path.exists() else ""
    return texts


# ---------------------------------------------------------------- selftest

def mutations(texts: dict[str, str]) -> list[tuple[str, str, str, str]]:
    """(label, file, old, new): each must make the audit red."""
    c01 = computed_lines()["C01"]
    c11 = computed_lines()["C11"]
    forbidden = FORBIDDEN[3]
    return [
        ("maxPlatformActors", SPEC, "maxPlatformActors = 96", "maxPlatformActors = 95"),
        ("pass-through", SPEC, "compressionPassThrough = 20", "compressionPassThrough = 21"),
        ("divisor", SPEC, "compressionDivisor = 4", "compressionDivisor = 3"),
        ("setback", SPEC, "yellowLineSetbackMm = 800", "yellowLineSetbackMm = 750"),
        ("min depth", SPEC, "minSafeQueueDepthMm = 1_200", "minSafeQueueDepthMm = 1_100"),
        ("spacing", SPEC, "queueSpacingMm = 550", "queueSpacingMm = 500"),
        ("hot zone", SPEC, "hotZoneBonusPermille = 250", "hotZoneBonusPermille = 300"),
        ("cold zone", SPEC, "coldZonePenaltyPermille = 200", "coldZonePenaltyPermille = 150"),
        ("focus share", SPEC, "minFocusedStationSharePermille = 400", "minFocusedStationSharePermille = 350"),
        ("animated distance", SPEC, "animatedFullBelowM = 140", "animatedFullBelowM = 150"),
        ("static distance", SPEC, "staticBelowM = 380", "staticBelowM = 400"),
        ("comfortable", SPEC, "threshold(.comfortable, from: 25)", "threshold(.comfortable, from: 26)"),
        ("busy", SPEC, "threshold(.busy, from: 80)", "threshold(.busy, from: 81)"),
        ("crowded", SPEC, "threshold(.crowded, from: 160)", "threshold(.crowded, from: 150)"),
        ("crush", SPEC, "threshold(.crushWarning, from: 280)", "threshold(.crushWarning, from: 300)"),
        ("gb4", SPEC, "budget(.gb4, maxScenePedestrians: 240)", "budget(.gb4, maxScenePedestrians: 250)"),
        ("gb6", SPEC, "budget(.gb6, maxScenePedestrians: 420)", "budget(.gb6, maxScenePedestrians: 400)"),
        ("gb8", SPEC, "budget(.gb8, maxScenePedestrians: 720)", "budget(.gb8, maxScenePedestrians: 700)"),
        ("gb12Plus", SPEC, "budget(.gb12Plus, maxScenePedestrians: 1_200)", "budget(.gb12Plus, maxScenePedestrians: 1_000)"),
        ("scenario dropped", SPEC, 'scenario("fuli-offpeak"', 'dropped("fuli-offpeak"'),
        ("scenario duplicated", SPEC, 'scenario("fuli-offpeak", "富里 離峰"', 'scenario("guanshan-offpeak", "富里 離峰"'),
        ("scenario region", SPEC, '"赫爾辛基 坎皮 地鐵", .finland', '"赫爾辛基 坎皮 地鐵", .japan'),
        ("scenario waiting", SPEC, '"關山 離峰", .taiwan, waiting: 6,', '"關山 離峰", .taiwan, waiting: 7,'),
        ("C01 expected", SPEC, c01, c01.replace("density=300", "density=299")),
        ("C11 expected", SPEC, c11, c11.replace("drawn=240", "drawn=241")),
        ("C05 input", SPEC, 'scenario: "guanshan-offpeak", waiting: 6,', 'scenario: "guanshan-offpeak", waiting: 7,'),
        ("C16 dropped", SPEC, 'lodCase("C16"', 'lodGone("C16"'),
        ("C13 distance", SPEC, 'lodCase("C13", distanceM: 139', 'lodCase("C13", distanceM: 138'),
        ("C02 scenario", SPEC, 'scenario: "taipei-main-bannan-transfer"', 'scenario: "taipei-main-tra-transfer"'),
        ("C11 focus flag", SPEC, 'station("jp-shinjuku", actors: 96, distanceM: 60, focused: true)',
         'station("jp-shinjuku", actors: 96, distanceM: 60, focused: false)'),
        ("tunable status", SPEC, 'tunable("maxPlatformActors", 96, unit: "actors", .gameDefault)',
         'tunable("maxPlatformActors", 96, unit: "actors", .exactMath)'),
        ("formula status", SPEC, 'formula("desiredActors",', 'formula("desiredActorsX",'),
        ("spec not Sendable", SPEC, "public struct Map3DStationCrowdScenario: Sendable,", "public struct Map3DStationCrowdScenario:"),
        ("spec imports SwiftUI", SPEC, "import Foundation\n", "import Foundation\nimport SwiftUI\n"),
        ("engine Double", ENGINE, "public enum Map3DStationCrowdFlowEngine", "let crowdScale: Double = 1\npublic enum Map3DStationCrowdFlowEngine"),
        ("engine UIKit", ENGINE, "import Foundation\n", "import Foundation\nimport UIKit\n"),
        ("engine function", ENGINE, "public static func allocateScene(", "public static func allocateSceneX("),
        ("md heading", DECISION, "（MAP3D-STATION-CROWD-FLOW-VISUAL-SPEC）", "（MAP3D-CROWD-SPEC）"),
        ("md case line", DECISION, c01, c01.replace("actors=96", "actors=95")),
        ("md pending key", DECISION, "- `yellowLineSetbackMm` = 800", "- `yellowLineSetback` = 800"),
        ("md pending value", DECISION, "- `gb4MaxScenePedestrians` = 240", "- `gb4MaxScenePedestrians` = 250"),
        ("md exactMath", DECISION, "- `sceneFocusFloor`（exactMath）", "- `sceneFocusFloor`（gameDefault）"),
        ("md audit section", DECISION, "舊版功能與外部專案查核", "舊版功能查核"),
        ("md forbidden word", DECISION, "\n## 1.", f"\n{forbidden}\n## 1."),
        ("tests forbidden word", TESTS, "import XCTest", f"import XCTest // {FORBIDDEN[1]}"),
    ]


def selftest(root: Path) -> int:
    texts = read_texts(root)
    base = problems(texts)
    if base:
        print("selftest: the repository itself is not clean:")
        for p in base:
            print("  " + p)
        return 1
    failures = 0
    cases = mutations(texts)
    for label, name, old, new in cases:
        if old not in texts[name]:
            print(f"selftest: {label}: the text to tamper with was not found")
            failures += 1
            continue
        tampered = dict(texts)
        tampered[name] = texts[name].replace(old, new, 1)
        if not problems(tampered):
            print(f"selftest: {label}: tampering was not caught")
            failures += 1
    # The formulas' own edges, independent of the files.
    checks = [
        (density_level(24), "sparse"), (density_level(25), "comfortable"), (density_level(79), "comfortable"),
        (density_level(80), "busy"), (density_level(159), "busy"), (density_level(160), "crowded"),
        (density_level(279), "crowded"), (density_level(280), "crushWarning"),
        (desired_actors(0), 0), (desired_actors(20), 20), (desired_actors(21), 20), (desired_actors(24), 21),
        (desired_actors(324), 96), (desired_actors(1_000_000), 96),
        (lod(139), "animatedFull"), (lod(140), "staticBillboardOrLowPoly"), (lod(379), "staticBillboardOrLowPoly"),
        (lod(380), "culled"),
        (platform(10, 100, 2799, True, 1, 2)["file"], "narrowPlatformSingleFile"),
        (platform(10, 100, 2800, True, 1, 2)["file"], "doubleFile"),
        (platform(10, 100, 1999, False, 1, 2)["file"], "narrowPlatformSingleFile"),
        (platform(10, 100, 2000, False, 1, 2)["file"], "doubleFile"),
    ]
    for index, (got, want) in enumerate(checks):
        if got != want:
            print(f"selftest: formula check {index}: {got} != {want}")
            failures += 1
    for waiting in range(0, 1200, 7):
        for cars in range(1, 17):
            for doors in (2, 3, 4):
                shares = partition(desired_actors(waiting), door_weights(cars, doors))
                if sum(shares) != desired_actors(waiting) or min(shares) < 0:
                    print(f"selftest: partition leaks at {waiting}, {cars} x {doors}")
                    failures += 1
    for raises in (lambda: platform(10, 100, 2149, True, 1, 2), lambda: platform(10, 0, 3000, True, 1, 2),
                   lambda: platform(10, 100, 3000, True, 17, 2), lambda: platform(10, 100, 3000, True, 1, 5),
                   lambda: scene("gb4", [("a", 1, 1, True), ("b", 1, 1, True)]),
                   lambda: scene("gb4", [("a", 1, 1, False), ("a", 1, 2, False)])):
        try:
            raises()
            print("selftest: an invalid input was accepted")
            failures += 1
        except AuditError:
            pass
    print(f"selftest: {len(cases)} tamperings, {len(checks)} formula edges; {failures} failures")
    return 1 if failures or len(cases) < 36 else 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Decision 1518 station crowd flow audit")
    parser.add_argument("--check", action="store_true", help="exit 1 when anything differs")
    parser.add_argument("--selftest", action="store_true", help="tamper with the files in memory; every change must be caught")
    parser.add_argument("--pending", action="store_true", help="print the gameDefault values still to be tuned on a device")
    parser.add_argument("--cases", action="store_true", help="print the 16 computed lines")
    parser.add_argument("--root", default=str(ROOT))
    args = parser.parse_args(argv)
    root = Path(args.root)
    status = 0
    if args.cases:
        for line in computed_lines().values():
            print(line)
    if args.pending:
        print("gameDefault values awaiting on-device tuning (decision 1518):")
        for key in GAME_DEFAULTS:
            print(f"  {key} = {TUNABLE_VALUES[key]}")
    if args.check:
        found = problems(read_texts(root))
        for p in found:
            print(p)
        print(f"check: {len(found)} problems; 12 scenarios, 16 cases recomputed")
        status |= 1 if found else 0
    if args.selftest:
        status |= selftest(root)
    if not (args.check or args.selftest or args.pending or args.cases):
        parser.print_help()
    return status


if __name__ == "__main__":
    sys.exit(main())
