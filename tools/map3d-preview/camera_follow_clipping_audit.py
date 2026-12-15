#!/usr/bin/env python3
"""Decision 1514: audit of the 3D camera's follow and clipping guard contract.

Reads, as text and without building anything:

- `Sources/GamePresentation/Map3DCameraFollowClippingSpec.swift` (the
  constants, the twelve situations and the sixteen worked cases);
- `Sources/GamePresentation/Map3DCameraFollowClippingEngine.swift` (its
  imports, that it has no floating point, and the formulas it must keep);
- `docs/decisions/1514.md` (its heading, its constant table, the sixteen
  lines and the sections the decision must have);

then recomputes every worked case with the same integer formulas (division
truncating toward zero, as Swift's `/`) and compares the lines word for
word with the Swift registry and the decision.

Usage:
    python3 -I tools/map3d-preview/camera_follow_clipping_audit.py --check
    python3 -I tools/map3d-preview/camera_follow_clipping_audit.py --selftest
    python3 -I tools/map3d-preview/camera_follow_clipping_audit.py --pending
    python3 -I tools/map3d-preview/camera_follow_clipping_audit.py --lines

Only the Python standard library.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = ROOT / "Sources/GamePresentation/Map3DCameraFollowClippingSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/Map3DCameraFollowClippingEngine.swift"
DECISION = ROOT / "docs/decisions/1514.md"

HEADING = (
    "### 1514. Map3D 實機 3D 鏡頭跟車路徑、地形／隧道／高架防穿模安全包絡與轉場阻尼契約"
    "（MAP3D-CAMERA-FOLLOW-CLIPPING-GUARD-SPEC）"
)

# name: (value, unit, provenance). The audit's own copy: a value changed in
# the Swift registry alone is a difference, not a new truth.
CONSTANTS = {
    "minGroundClearanceMm": (2_500, "mm", "gameDefault"),
    "nearClipGuardRadiusMm": (800, "mm", "gameDefault"),
    "surfaceFloorOffsetMm": (3_300, "mm", "exactMath"),
    "overheadClearanceMm": (1_800, "mm", "gameDefault"),
    "minSandwichGapMm": (5_100, "mm", "exactMath"),
    "approachWindowMm": (45_000, "mm", "gameDefault"),
    "exitWindowMm": (35_000, "mm", "gameDefault"),
    "tunnelOverlookClearanceMm": (12_000, "mm", "gameDefault"),
    "tunnelBoomFloorPermille": (450, "permille", "gameDefault"),
    "tunnelPitchBoostDecideg": (200, "decideg", "gameDefault"),
    "tunnelOverlookPitchDecideg": (750, "decideg", "gameDefault"),
    "buildingMarginMm": (1_500, "mm", "gameDefault"),
    "minSafeBoomMm": (6_000, "mm", "gameDefault"),
    "canyonOverridePitchDecideg": (420, "decideg", "gameDefault"),
    "minFollowBoomMm": (18_000, "mm", "gameDefault"),
    "maxFollowBoomMm": (120_000, "mm", "gameDefault"),
    "minDtMs": (1, "ms", "exactMath"),
    "maxDtMs": (100, "ms", "gameDefault"),
    "freeOrbitDampingGainPermille": (6_000, "permille", "gameDefault"),
    "trainFollowDampingGainPermille": (4_000, "permille", "gameDefault"),
    "cabOverlookDampingGainPermille": (8_000, "permille", "gameDefault"),
    "glideDampingGainPermille": (2_500, "permille", "gameDefault"),
    "maxYawRateDecidegPerSec": (900, "decidegPerSecond", "gameDefault"),
    "snapTeleportThresholdMm": (500_000, "mm", "gameDefault"),
    "cutWithFadeThresholdMm": (5_000_000, "mm", "gameDefault"),
    "cutFadeDurationMs": (400, "ms", "gameDefault"),
    "permilleScale": (1_000, "permille", "exactMath"),
    "msPerSecond": (1_000, "ms", "exactMath"),
    "fullCircleDecideg": (3_600, "decideg", "exactMath"),
    "halfCircleDecideg": (1_800, "decideg", "exactMath"),
    "straightDownPitchDecideg": (900, "decideg", "exactMath"),
}

MODES = ("freeOrbit", "trainFollow", "cabOverlook")
GAIN_OF_MODE = {
    "freeOrbit": "freeOrbitDampingGainPermille",
    "trainFollow": "trainFollowDampingGainPermille",
    "cabOverlook": "cabOverlookDampingGainPermille",
}
FOCUS_OF_KIND = {"ground": "groundClearance", "tunnel": "tunnelPortal", "boom": "boomPullback", "damping": "damping"}
REGIONS = {"taiwan", "japan", "hongKong"}

# Formulas the engine must keep, as written there.
ENGINE_FORMULAS = [
    "let floor = surface + Spec.surfaceFloorOffsetMm",
    "guard let bottom = input.overheadDeckBottomMm, bottom > surface else",
    "if gap < Spec.minSandwichGapMm {",
    "let ceiling = bottom - Spec.overheadClearanceMm",
    "let overDeck = top + Spec.surfaceFloorOffsetMm",
    "if input.isInsideTunnel || input.distanceToPortalMm < 0 { return .insideTunnelOverlook }",
    "input.distanceToPortalMm < Spec.approachWindowMm ? .approachingPortal : .outsideOpenAir",
    "input.distanceToPortalMm < Spec.exitWindowMm ? .exitingPortal : .outsideOpenAir",
    "if let ridge = input.ridgeHeightMm, ridge >= input.trackHeightMm {",
    "minAltitudeMm: baseHeight + Spec.tunnelOverlookClearanceMm",
    "obstacle < input.desiredBoomMm + Spec.buildingMarginMm",
    "let canyon = candidate < Spec.minSafeBoomMm",
    "min(Spec.permilleScale, clampDt(dtMs) * gainPermille / Spec.permilleScale)",
    "return delta > Spec.halfCircleDecideg ? delta - Spec.fullCircleDecideg : delta",
    "Spec.maxYawRateDecidegPerSec * clampDt(dtMs) / Spec.msPerSecond",
    "return delta > 0 ? 1 : -1",
    "if squared > Spec.snapTeleportThresholdMm * Spec.snapTeleportThresholdMm { return .glideTransition }",
    "if abs(dxMm) > cut || abs(dyMm) > cut || abs(dzMm) > cut { return .cutWithFade }",
]

# Phrases the decision must have.
DECISION_PHRASES = [
    "舊版功能與外部專案查核",
    "`Map3DCamera`",
    "`Map3DFollow`",
    "決策 314",
    "決策 333",
    "決策 334",
    "1507",
    "1508",
    "1509",
    "exactMath",
    "gameDefault",
    "escapeAboveViaduct",
    "clampedAboveSurface",
    "approachingPortal",
    "insideTunnelOverlook",
    "exitingPortal",
    "pullbackTriggered",
    "elevatePitchOverride",
    "glideTransition",
    "cutWithFade",
    "Python 標準庫",
]


# MARK: - Integer arithmetic (the engine's, in Python)


def tdiv(a: int, b: int) -> int:
    """Division truncating toward zero, as Swift's `/` on `Int`."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b > 0) else -q


def c(name: str) -> int:
    return CONSTANTS[name][0]


def clamp_pitch(v: int) -> int:
    return min(max(v, 0), c("straightDownPitchDecideg"))


def resolve_ground(i: dict) -> dict:
    surface = i["terrainHeightMm"]
    if i["waterSurfaceMm"] is not None:
        surface = max(surface, i["waterSurfaceMm"])
    if i["viaductDeckMm"] is not None:
        surface = max(surface, i["viaductDeckMm"])
    floor = surface + c("surfaceFloorOffsetMm")
    desired = i["desiredAltitudeMm"]

    def result(gap, outcome, altitude):
        return {"surface": surface, "floor": floor, "gap": gap, "outcome": outcome,
                "altitude": altitude, "lift": altitude - desired}

    bottom = i["overheadDeckBottomMm"]
    if bottom is None or bottom <= surface:
        return result(None, "clampedAboveSurface", floor) if desired < floor else result(None, "clear", desired)
    top = max(bottom, i["overheadDeckTopMm"] if i["overheadDeckTopMm"] is not None else bottom)
    gap = bottom - surface
    over_deck = top + c("surfaceFloorOffsetMm")
    if desired >= bottom:
        return result(gap, "escapeAboveViaduct", over_deck) if desired < over_deck else result(gap, "clear", desired)
    if gap < c("minSandwichGapMm"):
        return result(gap, "escapeAboveViaduct", max(desired, over_deck))
    ceiling = bottom - c("overheadClearanceMm")
    if desired < floor:
        return result(gap, "clampedAboveSurface", floor)
    if desired > ceiling:
        return result(gap, "clampedBelowDeck", ceiling)
    return result(gap, "clear", desired)


def tunnel_phase(i: dict) -> str:
    d = i["distanceToPortalMm"]
    if i["isInsideTunnel"] or d < 0:
        return "insideTunnelOverlook"
    if i["portalAhead"]:
        return "approachingPortal" if d < c("approachWindowMm") else "outsideOpenAir"
    return "exitingPortal" if d < c("exitWindowMm") else "outsideOpenAir"


def resolve_tunnel(i: dict) -> dict:
    base = clamp_pitch(i["basePitchDecideg"])
    phase = tunnel_phase(i)
    k = c("permilleScale")
    d = i["distanceToPortalMm"]
    if phase == "outsideOpenAir":
        progress = 0
    elif phase == "approachingPortal":
        progress = tdiv((c("approachWindowMm") - d) * k, c("approachWindowMm"))
    elif phase == "exitingPortal":
        progress = tdiv((c("exitWindowMm") - d) * k, c("exitWindowMm"))
    else:
        progress = k
    boom = k - tdiv(progress * (k - c("tunnelBoomFloorPermille")), k)
    if phase != "insideTunnelOverlook":
        pitch = clamp_pitch(base + tdiv(progress * c("tunnelPitchBoostDecideg"), k))
        return {"phase": phase, "progress": progress, "boom": boom, "pitch": pitch, "minAltitude": None, "base": None}
    ridge = i["ridgeHeightMm"]
    if ridge is not None and ridge >= i["trackHeightMm"]:
        source, height = "ridge", ridge
    else:
        source, height = "track", i["trackHeightMm"]
    return {"phase": phase, "progress": progress, "boom": boom,
            "pitch": max(base, c("tunnelOverlookPitchDecideg")),
            "minAltitude": height + c("tunnelOverlookClearanceMm"), "base": source}


def resolve_boom(i: dict) -> dict:
    base = clamp_pitch(i["basePitchDecideg"])
    desired = i["desiredBoomMm"]
    obstacle = i["nearestObstacleMm"]
    if obstacle is None or obstacle >= desired + c("buildingMarginMm"):
        return {"boom": desired, "pullback": False, "delta": 0, "override": False, "pitch": base}
    candidate = obstacle - c("buildingMarginMm")
    boom = min(desired, max(c("minSafeBoomMm"), candidate))
    canyon = candidate < c("minSafeBoomMm")
    return {"boom": boom, "pullback": True, "delta": desired - boom, "override": canyon,
            "pitch": max(base, c("canyonOverridePitchDecideg")) if canyon else base}


def clamp_dt(dt: int) -> int:
    return min(max(dt, c("minDtMs")), c("maxDtMs"))


def alpha_permille(dt: int, gain: int) -> int:
    return min(c("permilleScale"), tdiv(clamp_dt(dt) * gain, c("permilleScale")))


def normalize_yaw(v: int) -> int:
    # Swift's % keeps the dividend's sign; Python's % is already 0 ..< 3600.
    return v % c("fullCircleDecideg")


def shortest_yaw_delta(frm: int, to: int) -> int:
    d = normalize_yaw(to - frm)
    return d - c("fullCircleDecideg") if d > c("halfCircleDecideg") else d


def max_yaw_step(dt: int) -> int:
    return tdiv(c("maxYawRateDecidegPerSec") * clamp_dt(dt), c("msPerSecond"))


def damped_step(delta: int, alpha: int) -> int:
    if delta == 0:
        return 0
    s = tdiv(delta * alpha, c("permilleScale"))
    if s != 0:
        return s
    return 1 if delta > 0 else -1


def classify_jump(dx: int, dy: int, dz: int) -> str:
    cut = c("cutWithFadeThresholdMm")
    if abs(dx) > cut or abs(dy) > cut or abs(dz) > cut:
        return "cutWithFade"
    sq = dx * dx + dy * dy + dz * dz
    if sq > cut * cut:
        return "cutWithFade"
    if sq > c("snapTeleportThresholdMm") ** 2:
        return "glideTransition"
    return "continuousDamp"


def damping_step(i: dict) -> dict:
    dt = clamp_dt(i["dtMs"])
    dx = i["targetXMm"] - i["focusXMm"]
    dy = i["targetYMm"] - i["focusYMm"]
    dz = i["targetZMm"] - i["focusZMm"]
    yaw = normalize_yaw(i["yawDecideg"])
    target_yaw = normalize_yaw(i["targetYawDecideg"])
    yaw_delta = shortest_yaw_delta(yaw, target_yaw)
    transition = classify_jump(dx, dy, dz)
    if transition == "cutWithFade":
        return {"dt": dt, "transition": transition, "alpha": c("permilleScale"),
                "focus": (i["targetXMm"], i["targetYMm"], i["targetZMm"]), "yawDelta": yaw_delta,
                "yawStep": yaw_delta, "yawClamped": False, "yaw": target_yaw, "fade": c("cutFadeDurationMs")}
    gain = c("glideDampingGainPermille") if transition == "glideTransition" else c(GAIN_OF_MODE[i["mode"]])
    alpha = alpha_permille(dt, gain)
    wanted = damped_step(yaw_delta, alpha)
    limit = max_yaw_step(dt)
    step = min(max(wanted, -limit), limit)
    return {"dt": dt, "transition": transition, "alpha": alpha,
            "focus": (i["focusXMm"] + damped_step(dx, alpha), i["focusYMm"] + damped_step(dy, alpha),
                      i["focusZMm"] + damped_step(dz, alpha)),
            "yawDelta": yaw_delta, "yawStep": step, "yawClamped": step != wanted,
            "yaw": normalize_yaw(yaw + step), "fade": 0}


def text(v) -> str:
    if v is None:
        return "-"
    if isinstance(v, bool):
        return "true" if v else "false"
    return str(v)


def case_line(case_id: str, kind: str, i: dict) -> str:
    if kind == "ground":
        r = resolve_ground(i)
        return (f"{case_id} ground mode={i['mode']} surface={r['surface']} floor={r['floor']} gap={text(r['gap'])} "
                f"outcome={r['outcome']} altitude={r['altitude']} lift={r['lift']}")
    if kind == "tunnel":
        r = resolve_tunnel(i)
        return (f"{case_id} tunnel phase={r['phase']} progress={r['progress']} boom={r['boom']} pitch={r['pitch']} "
                f"minAltitude={text(r['minAltitude'])} base={text(r['base'])}")
    if kind == "boom":
        r = resolve_boom(i)
        return (f"{case_id} boom boom={r['boom']} pullback={text(r['pullback'])} delta={r['delta']} "
                f"override={text(r['override'])} pitch={r['pitch']}")
    if kind == "damping":
        r = damping_step(i)
        x, y, z = r["focus"]
        return (f"{case_id} damping mode={i['mode']} dt={r['dt']} transition={r['transition']} alpha={r['alpha']} "
                f"focus={x},{y},{z} yawDelta={r['yawDelta']} yawStep={r['yawStep']} "
                f"yawClamped={text(r['yawClamped'])} yaw={r['yaw']} fade={r['fade']}")
    raise ValueError(f"unknown kind {kind}")


# MARK: - Parsing


INT = r"-?[0-9][0-9_]*"
INPUT_FIELDS = {
    "ground": ["mode", "desiredAltitudeMm", "terrainHeightMm", "waterSurfaceMm", "viaductDeckMm",
               "overheadDeckBottomMm", "overheadDeckTopMm"],
    "tunnel": ["distanceToPortalMm", "isInsideTunnel", "portalAhead", "trackHeightMm", "ridgeHeightMm",
               "basePitchDecideg"],
    "boom": ["desiredBoomMm", "nearestObstacleMm", "basePitchDecideg"],
    "damping": ["mode", "dtMs", "focusXMm", "focusYMm", "focusZMm", "yawDecideg", "targetXMm", "targetYMm",
                "targetZMm", "targetYawDecideg"],
}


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


def parse_scenarios(spec: str) -> list:
    pattern = (r'\.init\(id: "(S\d\d)", region: \.(\w+), titleZh: "([^"]*)", titleEn: "([^"]*)",\s*'
               r'mode: \.(\w+), focus: \.(\w+), caseIDs: \[([^\]]*)\]\)')
    out = []
    for m in re.finditer(pattern, spec):
        ids = re.findall(r'"(V\d\d)"', m.group(7))
        out.append({"id": m.group(1), "region": m.group(2), "titleZh": m.group(3), "titleEn": m.group(4),
                    "mode": m.group(5), "focus": m.group(6), "caseIDs": ids})
    return out


def parse_cases(spec: str) -> list:
    pattern = (r'id: "(V\d\d)", scenarioID: "(S\d\d)",\s*input: \.(\w+)\(\.init\((.*?)\)\),\s*'
               r'expectedLine: "([^"]*)"')
    out = []
    for m in re.finditer(pattern, spec, re.S):
        args = {}
        for arg in re.finditer(r"(\w+): ([^,()]+)", m.group(4)):
            args[arg.group(1)] = parse_value(arg.group(2))
        out.append({"id": m.group(1), "scenario": m.group(2), "kind": m.group(3), "input": args,
                    "expected": m.group(5)})
    return out


def parse_decision_table(md: str) -> dict:
    rows = {}
    for m in re.finditer(rf"^\| `(\w+)` \| ({INT}) \| (\w+) \| (exactMath|gameDefault) \|", md, re.M):
        rows[m.group(1)] = (int(m.group(2).replace("_", "")), m.group(3), m.group(4))
    return rows


def parse_decision_lines(md: str) -> list:
    lines = []
    inside = False
    for line in md.splitlines():
        if line.startswith("```"):
            inside = not inside
            continue
        if inside and re.match(r"V\d\d ", line):
            lines.append(line)
    return lines


# MARK: - The check


def read_texts() -> dict:
    def read(path: Path) -> str:
        return path.read_text(encoding="utf-8") if path.exists() else ""

    return {"spec": read(SPEC), "engine": read(ENGINE), "md": read(DECISION)}


def swift_problems(name: str, source: str) -> list:
    problems = []
    imports = re.findall(r"^\s*(?:@\w+\s+)?import\s+(\w+)", source, re.M)
    if imports != ["Foundation"]:
        problems.append(f"{name}: imports {imports}, not only Foundation")
    if re.search(r"\b(Double|Float|CGFloat|Float32|Float64)\b", source):
        problems.append(f"{name}: has a floating-point type")
    if re.search(r"\b[0-9]+\.[0-9]+\b", re.sub(r"//.*", "", source)):
        problems.append(f"{name}: has a decimal literal outside comments")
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
    for name, (value, unit, provenance) in CONSTANTS.items():
        if name in lets and lets[name] != value:
            problems.append(f"spec {name} = {lets[name]}, audit {value}")
    table = parse_constant_table(spec)
    seen = set()
    for name, symbol, unit, provenance in table:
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
    if c("surfaceFloorOffsetMm") != c("minGroundClearanceMm") + c("nearClipGuardRadiusMm"):
        problems.append("audit: floor offset is not clearance + guard radius")
    if c("minSandwichGapMm") != c("surfaceFloorOffsetMm") + c("overheadClearanceMm"):
        problems.append("audit: sandwich gap is not floor offset + overhead clearance")
    if lets.get("surfaceFloorOffsetMm") != lets.get("minGroundClearanceMm", 0) + lets.get("nearClipGuardRadiusMm", 0):
        problems.append("spec: surfaceFloorOffsetMm is not the sum of its parts")
    if lets.get("minSandwichGapMm") != lets.get("surfaceFloorOffsetMm", 0) + lets.get("overheadClearanceMm", 0):
        problems.append("spec: minSandwichGapMm is not the sum of its parts")
    rows = parse_decision_table(md)
    for name, expected in CONSTANTS.items():
        if rows.get(name) != expected:
            problems.append(f"decision table {name} is {rows.get(name)}, audit {expected}")
    for name in set(rows) - set(CONSTANTS):
        problems.append(f"decision table has unknown {name}")

    # Scenarios.
    scenarios = parse_scenarios(spec)
    ids = [s["id"] for s in scenarios]
    if ids != [f"S{n:02d}" for n in range(1, 13)]:
        problems.append(f"scenarios are {ids}, not S01..S12")
    if {s["region"] for s in scenarios} != REGIONS:
        problems.append("the scenarios do not cover Taiwan, Japan and Hong Kong")
    for s in scenarios:
        if s["mode"] not in MODES:
            problems.append(f"{s['id']} has unknown mode {s['mode']}")
        if not s["caseIDs"]:
            problems.append(f"{s['id']} has no case")
        if not s["titleZh"] or not s["titleEn"]:
            problems.append(f"{s['id']} has an empty title")
        if f"| {s['id']} |" not in md:
            problems.append(f"decision does not list {s['id']}")

    # Cases.
    cases = parse_cases(spec)
    case_ids = [x["id"] for x in cases]
    if case_ids != [f"V{n:02d}" for n in range(1, 17)]:
        problems.append(f"cases are {case_ids}, not V01..V16")
    by_scenario = {s["id"]: s for s in scenarios}
    computed = []
    for x in cases:
        fields = INPUT_FIELDS.get(x["kind"])
        if fields is None:
            problems.append(f"{x['id']} has unknown kind {x['kind']}")
            continue
        if list(x["input"]) != fields:
            problems.append(f"{x['id']} input fields {list(x['input'])}, not {fields}")
            continue
        s = by_scenario.get(x["scenario"])
        if s is None:
            problems.append(f"{x['id']} names unknown scenario {x['scenario']}")
        else:
            if x["id"] not in s["caseIDs"]:
                problems.append(f"{s['id']} does not list {x['id']}")
            if s["focus"] != FOCUS_OF_KIND[x["kind"]]:
                problems.append(f"{x['id']} runs {x['kind']} under a {s['focus']} scenario")
        if x["kind"] == "boom" and not (c("minFollowBoomMm") <= x["input"]["desiredBoomMm"] < c("maxFollowBoomMm")):
            problems.append(f"{x['id']} boom outside the follow range")
        line = case_line(x["id"], x["kind"], x["input"])
        computed.append(line)
        if line != x["expected"]:
            problems.append(f"{x['id']} swift line differs:\n  swift  {x['expected']}\n  python {line}")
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
    for name, (_, _, provenance) in CONSTANTS.items():
        if provenance == "gameDefault" and f"`{name}`" not in pending_section(md):
            problems.append(f"decision pending list lacks {name}")

    # The engine's formulas.
    for formula in ENGINE_FORMULAS:
        if formula not in engine:
            problems.append(f"engine lacks formula {formula!r}")
    return problems


def pending_section(md: str) -> str:
    m = re.search(r"^## \d+\. 待實機微調（--pending）$(.*?)(?=^## |\Z)", md, re.M | re.S)
    return m.group(1) if m else ""


# MARK: - Selftest


def selftest() -> int:
    texts = read_texts()
    failures = []

    def expect(name, cond):
        if not cond:
            failures.append(name)

    # Arithmetic.
    expect("tdiv truncates toward zero", tdiv(-7, 2) == -3 and tdiv(7, 2) == 3 and tdiv(-7, -2) == 3)
    expect("shortest delta crosses 0/360", shortest_yaw_delta(3_550, 50) == 100)
    expect("shortest delta backwards", shortest_yaw_delta(50, 3_550) == -100)
    expect("half turn goes positive", shortest_yaw_delta(0, 1_800) == 1_800 and shortest_yaw_delta(1_800, 0) == 1_800)
    expect("max step at 60 fps", max_yaw_step(16) == 14 and max_yaw_step(8) == 7 and max_yaw_step(1) == 0)
    expect("dt clamp", clamp_dt(0) == 1 and clamp_dt(250) == 100)
    expect("glide boundary", classify_jump(500_000, 0, 0) == "continuousDamp"
           and classify_jump(500_001, 0, 0) == "glideTransition")
    expect("cut boundary", classify_jump(5_000_000, 0, 0) == "glideTransition"
           and classify_jump(5_000_001, 0, 0) == "cutWithFade")
    sandwich = {"mode": "trainFollow", "desiredAltitudeMm": 3_000, "terrainHeightMm": 0, "waterSurfaceMm": None,
                "viaductDeckMm": None, "overheadDeckBottomMm": 5_100, "overheadDeckTopMm": 7_000}
    expect("gap 5100 fits", resolve_ground(sandwich)["outcome"] == "clampedAboveSurface")
    expect("gap 5099 escapes", resolve_ground(dict(sandwich, overheadDeckBottomMm=5_099))["outcome"] == "escapeAboveViaduct")
    expect("pristine sources pass", check(texts) == [])

    # Tampering: each must be caught.
    tampers = []

    def tamper(name, key, old, new, count=1):
        tampers.append((name, key, old, new, count))

    for name, (value, _, _) in CONSTANTS.items():
        literal = f"{value:_}"
        tamper(f"spec constant {name}", "spec", f"public static let {name} = {literal}\n",
               f"public static let {name} = {value + 1:_}\n")
    for x in parse_cases(texts["spec"]):
        bumped = re.sub(r"=(-?\d)", r"=9\1", x["expected"], count=1)
        tamper(f"spec line {x['id']}", "spec", f'"{x["expected"]}"', f'"{bumped}"')
        tamper(f"decision line {x['id']}", "md", f"\n{x['expected']}\n", f"\n{bumped}\n")
    tamper("spec input V01", "spec", "desiredAltitudeMm: 5_000,", "desiredAltitudeMm: 5_200,")
    tamper("spec input V13 yaw", "spec", "yawDecideg: 3_550,", "yawDecideg: 3_540,")
    tamper("spec input V07 inside", "spec", "distanceToPortalMm: 0, isInsideTunnel: false",
           "distanceToPortalMm: 0, isInsideTunnel: true")
    tamper("spec input V12 obstacle", "spec", "nearestObstacleMm: 5_000,", "nearestObstacleMm: 7_500,")
    tamper("spec provenance flip", "spec",
           'name: "minGroundClearanceMm", value: minGroundClearanceMm, unit: .mm, provenance: .gameDefault',
           'name: "minGroundClearanceMm", value: minGroundClearanceMm, unit: .mm, provenance: .exactMath')
    tamper("spec table row dropped", "spec",
           '        .init(name: "cutFadeDurationMs", value: cutFadeDurationMs, unit: .ms, provenance: .gameDefault),\n', "")
    tamper("spec scenario dropped", "spec", '        .init(id: "S12", region: .taiwan,', '        .init(id: "S13", region: .taiwan,')
    tamper("spec scenario loses its case", "spec", 'caseIDs: ["V09"]', "caseIDs: []")
    tamper("spec case scenario swapped", "spec", 'id: "V11", scenarioID: "S11"', 'id: "V11", scenarioID: "S05"')
    tamper("spec case id duplicated", "spec", 'id: "V16", scenarioID: "S10"', 'id: "V15", scenarioID: "S10"')
    tamper("spec region lost", "spec", 'id: "S08", region: .hongKong', 'id: "S08", region: .japan')
    tamper("spec unknown mode", "spec", 'mode: .cabOverlook, focus: .damping', 'mode: .cabView, focus: .damping')
    tamper("spec floating point", "spec", "public static let permilleScale = 1_000",
           "public static let permilleScale = 1_000\n    public static let scale: Double = 1")
    tamper("engine imports UIKit", "engine", "import Foundation\n", "import Foundation\nimport UIKit\n")
    tamper("engine floating point", "engine", "let dt = clampDt(input.dtMs)", "let dt = clampDt(input.dtMs) + Int(0.5)")
    for formula in ENGINE_FORMULAS:
        tamper(f"engine formula {formula[:40]}", "engine", formula, formula.replace(" ", "  ", 1))
    tamper("decision heading", "md", HEADING, HEADING.replace("轉場阻尼", "轉場"))
    tamper("decision table value", "md", "| `minGroundClearanceMm` | 2_500 |", "| `minGroundClearanceMm` | 2_000 |")
    tamper("decision table provenance", "md", "| `maxDtMs` | 100 | ms | gameDefault |", "| `maxDtMs` | 100 | ms | exactMath |")
    tamper("decision lacks review section", "md", "舊版功能與外部專案查核", "舊版功能查核")
    tamper("decision lacks 1509", "md", "1509", "15O9", count=-1)
    tamper("decision scenario row", "md", "| S07 |", "| S7 |")
    tamper("decision pending loses a name", "md", "、`glideDampingGainPermille`：", "：")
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
    if len(tampers) < 36:
        failures.append(f"only {len(tampers)} tampers, want at least 36")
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
    group.add_argument("--selftest", action="store_true", help="run the audit's own tests and tampering")
    group.add_argument("--pending", action="store_true", help="list the gameDefault values still to tune on a device")
    group.add_argument("--lines", action="store_true", help="print the sixteen lines as recomputed here")
    args = parser.parse_args(argv)
    texts = read_texts()
    if args.selftest:
        return selftest()
    if args.lines:
        for x in parse_cases(texts["spec"]):
            print(case_line(x["id"], x["kind"], x["input"]))
        return 0
    if args.pending:
        lets = parse_static_lets(texts["spec"])
        rows = [(n, lets.get(n), u) for n, (_, u, p) in CONSTANTS.items() if p == "gameDefault"]
        print(f"gameDefault values still to tune on a device: {len(rows)}")
        for name, value, unit in rows:
            print(f"- {name} = {value} {unit}")
        return 0
    problems = check(texts)
    cases = parse_cases(texts["spec"])
    print(f"constants {len(CONSTANTS)}, scenarios {len(parse_scenarios(texts['spec']))}, cases {len(cases)}")
    for problem in problems:
        print(f"PROBLEM {problem}")
    print(f"{len(problems)} problem(s)")
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
