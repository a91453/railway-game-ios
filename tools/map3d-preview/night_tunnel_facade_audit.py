#!/usr/bin/env python3
"""Decision 1508 (MAP3D-NIGHT-TUNNEL-PROCEDURAL-FACADE-SPEC): offline audit.

Reads the two Swift files and docs/decisions/1508.md (standard library only,
nothing is written), recomputes the sixteen standard cases with the same
integer formulas and FNV-1a 64-bit hash as Map3DNightTunnelFacadeEngine, and
compares each canonical line character for character with the Swift
registry and with the decision's table.

    python3 -I tools/map3d-preview/night_tunnel_facade_audit.py --check
    python3 -I tools/map3d-preview/night_tunnel_facade_audit.py --selftest
    python3 -I tools/map3d-preview/night_tunnel_facade_audit.py --pending
    python3 -I tools/map3d-preview/night_tunnel_facade_audit.py --emit

--selftest tampers with in-memory copies of the three files and proves the
check catches every tampering. --pending lists the gameDefault numbers no
device has measured yet. --emit prints the lines the engine should give.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = "Sources/GamePresentation/Map3DNightTunnelFacadeSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DNightTunnelFacadeEngine.swift"
DECISION = "docs/decisions/1508.md"
HEADING = ("### 1508. Map3D 城市與列車夜景 3 級分級光照、隧道進出車窗連續光影曲線與穩定雜湊程序化住宅外觀選型契約"
           "（MAP3D-NIGHT-TUNNEL-PROCEDURAL-FACADE-SPEC）")

TIERS = ["day", "dusk", "night"]
REGIONS = ["taiwan", "japanKansai", "japanKanto", "hongKong"]
SLOTS = ["grid", "balconies", "hongKong", "walkupPlaster", "brickLowrise", "ribbon"]
PROFILE_FIELDS = ["lowerPermille", "upperExclusivePermille", "cityAmbientDimPermille", "residentialLitSharePermille",
                  "commercialLitSharePermille", "trainSaloonLightPermille", "headlampPermille", "taillampPermille",
                  "platformPoolPermille", "ballastLitPermille"]
SLOT_FIELDS = ["minFloors", "maxFloors", "baseStoreyMillimetres", "minBayPitchMillimetres", "maxBayPitchMillimetres",
               "vertexCost", "drawCost", "topWindowBandPermille"]
CONSTANTS = ["duskFromPermille", "nightFromPermille", "hysteresisPermille", "portalRampHalfSpanMillimetres",
             "portalRampSpanMillimetres", "portalSearchRadiusMillimetres", "tunnelFloorPermille", "lampThresholdPermille",
             "carBackWeightPermille", "carMidWeightPermille", "carFrontWeightPermille", "fnvOffsetBasis", "fnvPrime",
             "quantumMillimetres", "storeyJitterStepMillimetres", "storeyJitterSteps", "bayPitchStepMillimetres",
             "narrowSharePermille", "paletteCount", "litSampleWindows", "degradeVertexFloor", "degradeDrawFloor",
             "proxyVertexCost", "proxyDrawCost", "maxPathLengthMillimetres", "maxCars",
             "maxCoordinateMagnitudeMillimetres"]
RANGES = ["carLengthRangeMillimetres", "carGapRangeMillimetres", "floorsRange", "footprintRangeMillimetres"]

# The values the contract fixes: exact maths and those taken from decisions
# 721, 817 and 1096. A gameDefault may move after a device check, but then
# this table, the Swift registry and the decision move together.
PINNED = {
    "duskFromPermille": 200, "nightFromPermille": 700, "hysteresisPermille": 25,
    "portalRampHalfSpanMillimetres": 6000, "portalRampSpanMillimetres": 12000,
    "portalSearchRadiusMillimetres": 8000, "tunnelFloorPermille": 940, "lampThresholdPermille": 50,
    "carBackWeightPermille": 250, "carMidWeightPermille": 500, "carFrontWeightPermille": 250,
    "fnvOffsetBasis": 0xcbf29ce484222325, "fnvPrime": 0x100000001b3, "narrowSharePermille": 600,
}
ALIGNED_PROFILE = {("night", "cityAmbientDimPermille"): 420, ("night", "ballastLitPermille"): 300,
                   ("night", "platformPoolPermille"): 600}
ENGINE_SNIPPETS = [
    "hash ^= UInt64(byte)",
    "hash = hash &* Registry.fnvPrime",
    "let numerator = 1000 * u * u * (3 * span - 2 * u)",
    "let denominator = span * span * span",
    "return Int((2 * numerator + denominator) / (2 * denominator))",
    "let held = rawTier(ambient + Registry.hysteresisPermille)",
    "if raw.index > previous.index { return raw }",
    "return (weighted + 500) / 1000",
    "immersion * Registry.tunnelFloorPermille / 1000",
    "max(ambientFloorPermille, tunnelLightPermille(immersion: tunnelImmersionPermille))",
    "tunnel >= Registry.lampThresholdPermille ? tunnel : 0",
    "\"1508|\\(region.rawValue)|\\(quantizedX)|\\(quantizedZ)|\\(floors)|\\(aspectPermille)\"",
    "var pick = Int(hash % UInt64(total))",
    "(hash >> 16) % jitterChoices",
    "(hash >> 24) % UInt64(pitchSteps)",
    "(hash >> 40) % UInt64(multipliers.count)",
    "litSeed: UInt32(truncatingIfNeeded: hash >> 32)",
    "(hash >> 56) % UInt64(Registry.paletteCount)",
    "fnv1a64(\"lit|\\(seed)|\\($0)\") % 1000 < UInt64(max(0, sharePermille))",
    "remainingVertices < Registry.degradeVertexFloor + spec.vertexCost",
    "remainingDraws < Registry.degradeDrawFloor + spec.drawCost",
    "let aspect = shorter * 1000 / longer",
    "return floorDivide(millimetres + q / 2, q) * q",
]
# Built from pieces so this file does not itself hold the words it bans.
PRIVATE_WORDS = ["@" + "claude", "/" + "Users/"]
FORBIDDEN = ["import SwiftUI", "import UIKit", "import AppKit", "import Metal", "import GameCore", "Float", "Double",
             "random", "Date()"] + PRIVATE_WORDS


class Refused(Exception):
    pass


def read(root, rel):
    with open(os.path.join(root, rel), encoding="utf-8") as f:
        return f.read()


def to_int(text):
    text = text.replace("_", "").strip()
    return int(text, 16) if text.lower().startswith(("0x", "-0x")) else int(text)


def fields(text):
    return {k: v for k, v in re.findall(r"(\w+): (-?(?:0x)?[0-9a-fA-F_]+)(?=[,)])", text)}


class Contract:
    """The registry as read from Map3DNightTunnelFacadeSpec.swift."""

    def __init__(self, spec):
        self.problems = []
        self.constants = {}
        for name in CONSTANTS:
            m = re.search(r"public static let %s(?:: \w+)? = (-?(?:0x)?[0-9a-fA-F_]+)\s*$" % name, spec, re.M)
            if not m:
                self.problems.append("Spec：找不到常數 %s" % name)
                continue
            self.constants[name] = to_int(m.group(1))
        self.ranges = {}
        for name in RANGES:
            m = re.search(r"public static let %s = ([0-9_]+)\.\.\.([0-9_]+)\s*$" % name, spec, re.M)
            if not m:
                self.problems.append("Spec：找不到範圍 %s" % name)
                continue
            self.ranges[name] = (to_int(m.group(1)), to_int(m.group(2)))
        m = re.search(r"public static let sideBayMultipliersPermille = \[([0-9, ]+)\]", spec)
        self.side = [int(x) for x in m.group(1).split(",")] if m else []
        if not m:
            self.problems.append("Spec：找不到 sideBayMultipliersPermille")
        self.profiles = {}
        for tier, body in re.findall(r"Map3DNightTunnelFacadeTierProfile\(tier: \.(\w+), ([^\n]*)\),?\n", spec):
            values = fields("(" + body + ")")
            if tier in self.profiles:
                self.problems.append("Spec：光照檔位 %s 重複" % tier)
            self.profiles[tier] = {k: to_int(values[k]) for k in PROFILE_FIELDS if k in values}
        self.slots = {}
        for slot, body in re.findall(r"Map3DNightTunnelFacadeSlotSpec\(slot: \.(\w+), ([^\n]*)\),?\n", spec):
            values = fields("(" + body + ")")
            if slot in self.slots:
                self.problems.append("Spec：立面槽位 %s 重複" % slot)
            self.slots[slot] = {k: to_int(values[k]) for k in SLOT_FIELDS if k in values}
        self.slot_order = re.findall(r"Map3DNightTunnelFacadeSlotSpec\(slot: \.(\w+),", spec)
        self.regions = {}
        self.region_order = []
        for region, offset, weights in re.findall(
                r"Map3DNightTunnelFacadeRegionSpec\(region: \.(\w+), storeyOffsetMillimetres: (-?\d+), "
                r"weightsPermille: \[([-0-9, ]*)\]\)", spec):
            self.region_order.append(region)
            self.regions[region] = {"offset": int(offset),
                                    "weights": [int(x) for x in weights.split(",") if x.strip()]}
        self.scenarios = re.findall(
            r"Map3DNightTunnelFacadeScenario\(id: \"([^\"]+)\", region: \.(\w+), focus: \.(\w+), "
            r"ambientLightsPermille: (-?\d+), summary: \"([^\"]*)\"\)", spec)
        self.cases = [(cid, sid, kind, [int(x) for x in inputs.replace(" ", "").split(",") if x], expected)
                      for cid, sid, kind, inputs, expected in re.findall(
                          r"Map3DNightTunnelFacadeCase\(id: \"([^\"]+)\", scenarioID: \"([^\"]+)\", kind: \.(\w+), "
                          r"inputs: \[([-0-9, ]*)\], expected: \"([^\"]*)\"\)", spec)]
        self.basis = re.findall(
            r"Map3DNightTunnelFacadeBasisEntry\(key: \"([^\"]+)\", basis: \.(\w+), value: \"([^\"]*)\"\)", spec)

    def c(self, name):
        if name not in self.constants:
            raise Refused("missingConstant")
        return self.constants[name]


# ---------------------------------------------------------------- the engine

def fnv1a64(data, k):
    h = k.c("fnvOffsetBasis")
    for byte in data:
        h ^= byte
        h = (h * k.c("fnvPrime")) & 0xFFFFFFFFFFFFFFFF
    return h


def raw_tier(k, ambient):
    if ambient >= k.c("nightFromPermille"):
        return 2
    if ambient >= k.c("duskFromPermille"):
        return 1
    return 0


def tier(k, ambient, previous):
    if not 0 <= ambient <= 1000:
        raise Refused("ambientOutOfRange")
    raw = raw_tier(k, ambient)
    if previous is None:
        return raw
    if raw > previous:
        return raw
    held = raw_tier(k, ambient + k.c("hysteresisPermille"))
    return held if held < previous else previous


def previous_tier(index):
    if index == -1:
        return None
    if index not in (0, 1, 2):
        raise Refused("previousTierOutOfRange")
    return index


def profile(k, t):
    name = TIERS[t]
    if name not in k.profiles:
        raise Refused("missingProfile")
    return k.profiles[name]


def hermite(k, depth):
    span = k.c("portalRampSpanMillimetres")
    u = min(max(depth + k.c("portalRampHalfSpanMillimetres"), 0), span)
    numerator = 1000 * u * u * (3 * span - 2 * u)
    denominator = span ** 3
    return (2 * numerator + denominator) // (2 * denominator)


def make_path(k, length, start, end):
    if not 1 <= length <= k.c("maxPathLengthMillimetres"):
        raise Refused("pathLengthOutOfRange")
    if not (start >= 0 and start < end and end <= length):
        raise Refused("tunnelIntervalInvalid")
    portals = []
    if start > 0:
        portals.append((start, True))
    if end < length:
        portals.append((end, False))
    return (length, start, end, portals)


def point_immersion(k, s, path):
    length, start, end, portals = path
    if not 0 <= s <= length:
        raise Refused("positionOutOfRange")
    nearest = None
    for position, enters in portals:
        gap = abs(s - position)
        if gap > k.c("portalSearchRadiusMillimetres"):
            continue
        if nearest is None or gap < nearest[0]:
            nearest = (gap, position, enters)
    if nearest is None:
        return 1000 if start <= s < end else 0
    depth = s - nearest[1] if nearest[2] else nearest[1] - s
    return hermite(k, depth)


def car_immersion(k, back, mid, front, path):
    a, m, b = (point_immersion(k, x, path) for x in (back, mid, front))
    weighted = k.c("carBackWeightPermille") * a + k.c("carMidWeightPermille") * m + k.c("carFrontWeightPermille") * b
    return (weighted + 500) // 1000


def tunnel_light(k, immersion):
    return immersion * k.c("tunnelFloorPermille") // 1000


def lamp(k, tier_lamp, immersion):
    light = tunnel_light(k, immersion)
    return max(tier_lamp, light if light >= k.c("lampThresholdPermille") else 0)


def quantize(k, v):
    q = k.c("quantumMillimetres")
    return ((v + q // 2) // q) * q


def select_facade(k, region_index, x, z, floors, width, depth):
    if not 0 <= region_index < len(REGIONS):
        raise Refused("regionUnknown")
    limit = k.c("maxCoordinateMagnitudeMillimetres")
    if abs(x) > limit or abs(z) > limit:
        raise Refused("coordinateOutOfRange")
    lo, hi = k.ranges.get("floorsRange", (1, 0))
    if not lo <= floors <= hi:
        raise Refused("floorsOutOfRange")
    lo, hi = k.ranges.get("footprintRangeMillimetres", (1, 0))
    if not (lo <= width <= hi and lo <= depth <= hi):
        raise Refused("footprintOutOfRange")
    region = REGIONS[region_index]
    if region not in k.regions:
        raise Refused("missingRegion")
    qx, qz = quantize(k, x), quantize(k, z)
    aspect = min(width, depth) * 1000 // max(width, depth)
    key = "1508|%s|%d|%d|%d|%d" % (region, qx, qz, floors, aspect)
    h = fnv1a64(key.encode("utf-8"), k)
    weights = dict(zip(SLOTS, k.regions[region]["weights"]))
    eligible = [s for s in k.slot_order
                if weights.get(s, 0) > 0 and k.slots[s]["minFloors"] <= floors <= k.slots[s]["maxFloors"]]
    total = sum(weights[s] for s in eligible)
    if total <= 0:
        raise Refused("floorsOutOfRange")
    pick = h % total
    chosen = eligible[-1]
    for s in eligible:
        if pick < weights[s]:
            chosen = s
            break
        pick -= weights[s]
    spec = k.slots[chosen]
    steps = k.c("storeyJitterSteps")
    jitter = ((h >> 16) % (2 * steps + 1) - steps) * k.c("storeyJitterStepMillimetres")
    storey = spec["baseStoreyMillimetres"] + k.regions[region]["offset"] + jitter
    pitch_steps = (spec["maxBayPitchMillimetres"] - spec["minBayPitchMillimetres"]) // k.c("bayPitchStepMillimetres") + 1
    pitch = spec["minBayPitchMillimetres"] + ((h >> 24) % pitch_steps) * k.c("bayPitchStepMillimetres")
    side = k.side[(h >> 40) % len(k.side)] if aspect < k.c("narrowSharePermille") else k.side[0]
    return {
        "slot": chosen, "qx": qx, "qz": qz, "aspect": aspect, "hash": h, "storey": storey,
        "height": storey * floors, "pitch": pitch, "side": side, "seed": (h >> 32) & 0xFFFFFFFF,
        "color": (h >> 56) % k.c("paletteCount"), "band": spec["topWindowBandPermille"],
    }


def lit_count(k, seed, windows, share):
    return sum(1 for i in range(windows) if fnv1a64(("lit|%d|%d" % (seed, i)).encode("utf-8"), k) % 1000 < max(0, share))


def canonical(k, kind, inputs):
    if kind == "tier":
        if len(inputs) != 2:
            raise Refused("caseInputMalformed")
        p = profile(k, tier(k, inputs[0], previous_tier(inputs[1])))
        name = TIERS[tier(k, inputs[0], previous_tier(inputs[1]))]
        return ("tier=%s;dim=%d;residential=%d;commercial=%d;saloon=%d;headlamp=%d;taillamp=%d;platform=%d;ballast=%d"
                % (name, p["cityAmbientDimPermille"], p["residentialLitSharePermille"], p["commercialLitSharePermille"],
                   p["trainSaloonLightPermille"], p["headlampPermille"], p["taillampPermille"],
                   p["platformPoolPermille"], p["ballastLitPermille"]))
    if kind == "tierSequence":
        if not inputs:
            raise Refused("caseInputMalformed")
        out, previous = [], None
        for ambient in inputs:
            previous = tier(k, ambient, previous)
            out.append(TIERS[previous])
        return "tiers=" + ",".join(out)
    if kind == "point":
        if len(inputs) < 4:
            raise Refused("caseInputMalformed")
        path = make_path(k, inputs[0], inputs[1], inputs[2])
        return "immersion=" + ",".join(str(point_immersion(k, s, path)) for s in inputs[3:])
    if kind == "train":
        if len(inputs) != 9:
            raise Refused("caseInputMalformed")
        ambient, prev, length, start, end, head, cars, car_length, gap = inputs
        t = tier(k, ambient, previous_tier(prev))
        path = make_path(k, length, start, end)
        lo, hi = k.ranges.get("carLengthRangeMillimetres", (1, 0))
        glo, ghi = k.ranges.get("carGapRangeMillimetres", (1, 0))
        if not (1 <= cars <= k.c("maxCars") and lo <= car_length <= hi and glo <= gap <= ghi):
            raise Refused("consistInvalid")
        p = profile(k, t)
        immersions = []
        for car in range(cars):
            front = head - car * (car_length + gap)
            back = front - car_length
            if back < 0 or front > length:
                raise Refused("positionOutOfRange")
            immersions.append(car_immersion(k, back, back + car_length // 2, front, path))
        windows = [max(p["trainSaloonLightPermille"], tunnel_light(k, i)) for i in immersions]
        return "tier=%s;immersion=%s;window=%s;headlamp=%d;taillamp=%d" % (
            TIERS[t], ",".join(map(str, immersions)), ",".join(map(str, windows)),
            lamp(k, p["headlampPermille"], immersions[0]), lamp(k, p["taillampPermille"], immersions[-1]))
    if kind == "facade":
        if len(inputs) != 6:
            raise Refused("caseInputMalformed")
        s = select_facade(k, *inputs)
        lit = lit_count(k, s["seed"], k.c("litSampleWindows"), profile(k, 2)["residentialLitSharePermille"])
        return ("slot=%s;qx=%d;qz=%d;aspect=%d;hash=%016x;storey=%d;height=%d;pitch=%d;side=%d;seed=%d;color=%d;"
                "band=%d;lit=%d" % (s["slot"], s["qx"], s["qz"], s["aspect"], s["hash"], s["storey"], s["height"],
                                    s["pitch"], s["side"], s["seed"], s["color"], s["band"], lit))
    if kind == "budget":
        if len(inputs) != 8:
            raise Refused("caseInputMalformed")
        s = select_facade(k, *inputs[:6])
        vertices, draws = inputs[6], inputs[7]
        if vertices < 0 or draws < 0:
            raise Refused("budgetNegative")
        spec = k.slots[s["slot"]]
        degrade = (vertices < k.c("degradeVertexFloor") + spec["vertexCost"]
                   or draws < k.c("degradeDrawFloor") + spec["drawCost"])
        return "slot=%s;proxy=%d;vertices=%d;draws=%d;color=%d;band=%d" % (
            s["slot"], 1 if degrade else 0, k.c("proxyVertexCost") if degrade else spec["vertexCost"],
            k.c("proxyDrawCost") if degrade else spec["drawCost"], s["color"], s["band"])
    raise Refused("unknownKind")


def evaluate(k, kind, inputs):
    try:
        return canonical(k, kind, inputs)
    except Refused as refused:
        return "error=%s" % refused.args[0]
    except (KeyError, IndexError, ZeroDivisionError):
        return "error=registryBroken"


# ----------------------------------------------------------------- the check

def decision_tables(md):
    cases = re.findall(r"^\| (C\d\d) \| `([^`]+)` \| (\w+) \| `([^`]*)` \|$", md, re.M)
    pending = re.findall(r"^\| `([\w.]+)` \| gameDefault \| ([^|]+) \|$", md, re.M)
    return cases, pending


def check(spec, engine, md):
    k = Contract(spec)
    problems = list(k.problems)

    for name, value in PINNED.items():
        if k.constants.get(name) != value:
            problems.append("常數 %s 應為 %d，Spec 寫 %s" % (name, value, k.constants.get(name)))
    if k.constants.get("portalRampSpanMillimetres") != 2 * k.constants.get("portalRampHalfSpanMillimetres", 0):
        problems.append("隧道過渡總跨距應為半跨距的 2 倍")
    if k.constants.get("portalSearchRadiusMillimetres", 0) < k.constants.get("portalRampHalfSpanMillimetres", 1):
        problems.append("洞口搜尋半徑不得小於過渡半跨距")
    if (k.constants.get("carBackWeightPermille", 0) + k.constants.get("carMidWeightPermille", 0)
            + k.constants.get("carFrontWeightPermille", 0)) != 1000:
        problems.append("車廂前中後權重合計應為 1000")
    if k.side != [1000, 1500, 2000]:
        problems.append("側牆節距倍數應為 1000/1500/2000（決策 817）")

    # Tiers: three, contiguous, in order, covering 0...1000.
    if list(k.profiles) != TIERS:
        problems.append("光照檔位應依序為 day、dusk、night，實為 %s" % list(k.profiles))
    else:
        bounds = [(k.profiles[t].get("lowerPermille"), k.profiles[t].get("upperExclusivePermille")) for t in TIERS]
        expected = [(0, k.constants.get("duskFromPermille")), (k.constants.get("duskFromPermille"),
                    k.constants.get("nightFromPermille")), (k.constants.get("nightFromPermille"), 1001)]
        if bounds != expected:
            problems.append("光照檔位邊界 %s 與門檻 %s 不符" % (bounds, expected))
        for t in TIERS:
            for f in PROFILE_FIELDS:
                v = k.profiles[t].get(f)
                if v is None or not 0 <= v <= 1001:
                    problems.append("檔位 %s 的 %s 不在 0...1000：%s" % (t, f, v))
        for (t, f), v in ALIGNED_PROFILE.items():
            if k.profiles[t].get(f) != v:
                problems.append("檔位 %s 的 %s 應沿用 %d（決策 721）" % (t, f, v))
        for f in ["residentialLitSharePermille", "trainSaloonLightPermille", "headlampPermille", "taillampPermille",
                  "platformPoolPermille", "ballastLitPermille"]:
            seq = [k.profiles[t].get(f, 0) for t in TIERS]
            if seq != sorted(seq):
                problems.append("%s 應由 day 到 night 不減：%s" % (f, seq))
        dims = [k.profiles[t].get("cityAmbientDimPermille", 0) for t in TIERS]
        if dims != sorted(dims, reverse=True):
            problems.append("cityAmbientDimPermille 應由 day 到 night 不增：%s" % dims)
        if k.constants.get("hysteresisPermille", 0) * 2 >= k.constants.get("duskFromPermille", 0):
            problems.append("遲滯帶寬過大")

    # Slots and regions.
    if k.slot_order != SLOTS:
        problems.append("立面槽位應依序為 %s，實為 %s" % (SLOTS, k.slot_order))
    for s, spec_ in k.slots.items():
        if len(spec_) != len(SLOT_FIELDS):
            problems.append("槽位 %s 欄位不全" % s)
            continue
        if not 1 <= spec_["minFloors"] <= spec_["maxFloors"]:
            problems.append("槽位 %s 樓層範圍不合法" % s)
        step = k.constants.get("bayPitchStepMillimetres", 100)
        if spec_["minBayPitchMillimetres"] > spec_["maxBayPitchMillimetres"] or \
                (spec_["maxBayPitchMillimetres"] - spec_["minBayPitchMillimetres"]) % step:
            problems.append("槽位 %s 開窗節距範圍不是 %d mm 的整數步" % (s, step))
        if spec_["vertexCost"] <= k.constants.get("proxyVertexCost", 0) or spec_["drawCost"] < 1:
            problems.append("槽位 %s 的成本不得低於退盒代理" % s)
        if not 0 < spec_["topWindowBandPermille"] < 1000:
            problems.append("槽位 %s 頂層窗帶比例不合法" % s)
    if k.region_order != REGIONS:
        problems.append("區域應依序為 %s，實為 %s" % (REGIONS, k.region_order))
    floors_lo, floors_hi = k.ranges.get("floorsRange", (1, 0))
    for r, spec_ in k.regions.items():
        w = spec_["weights"]
        if len(w) != len(SLOTS) or any(x < 0 for x in w) or sum(w) != 1000:
            problems.append("區域 %s 的權重應為 6 個非負整數且合計 1000：%s" % (r, w))
            continue
        for floors in range(floors_lo, floors_hi + 1):
            if not any(w[i] > 0 and k.slots.get(s, {}).get("minFloors", 1) <= floors <= k.slots.get(s, {}).get("maxFloors", 0)
                       for i, s in enumerate(SLOTS)):
                problems.append("區域 %s 在 %d 層沒有可選的立面" % (r, floors))
                break
        for i, s in enumerate(SLOTS):
            if w[i] > 0 and s in k.slots:
                steps = k.constants.get("storeyJitterSteps", 0) * k.constants.get("storeyJitterStepMillimetres", 0)
                low = k.slots[s]["baseStoreyMillimetres"] + spec_["offset"] - steps
                high = k.slots[s]["baseStoreyMillimetres"] + spec_["offset"] + steps
                if low < 2700 or high > 4200:
                    problems.append("區域 %s 槽位 %s 的樓高 %d...%d 超出 2700...4200 mm" % (r, s, low, high))

    # Scenarios and cases.
    ids = [s[0] for s in k.scenarios]
    if len(ids) != 12 or len(set(ids)) != 12:
        problems.append("情境應為 12 組且 id 不重複，實為 %d 組" % len(ids))
    case_ids = [c[0] for c in k.cases]
    if case_ids != ["C%02d" % i for i in range(1, 17)]:
        problems.append("標準個案應為 C01…C16 依序，實為 %s" % case_ids)
    used = set()
    for cid, sid, kind, inputs, expected in k.cases:
        used.add(sid)
        if sid not in ids:
            problems.append("%s 指向不存在的情境 %s" % (cid, sid))
        got = evaluate(k, kind, inputs)
        if got != expected:
            problems.append("%s 重算為 %s，Swift 寫 %s" % (cid, got, expected))
    for sid in ids:
        if sid not in used:
            problems.append("情境 %s 沒有標準個案" % sid)
    kinds = {c[2] for c in k.cases}
    for needed in ["tier", "tierSequence", "point", "train", "facade", "budget"]:
        if needed not in kinds:
            problems.append("標準個案缺少 %s" % needed)
    if not any(c[4].startswith("error=") for c in k.cases):
        problems.append("標準個案缺少拒絕輸入的個案")
    if not any(c[2] == "budget" and ";proxy=1;" in c[4] for c in k.cases):
        problems.append("標準個案缺少退盒降級")

    # Basis.
    keys = [b[0] for b in k.basis]
    if len(keys) != len(set(keys)):
        problems.append("依據表有重複的 key")
    for key, basis, _ in k.basis:
        if basis not in ("exactMath", "alignedDecision", "gameDefault"):
            problems.append("依據 %s 的類別 %s 不合法" % (key, basis))
    for needed in ["tunnel.hermite", "facade.fnv1a64", "tier.hysteresisRule"]:
        if (needed, "exactMath") not in [(b[0], b[1]) for b in k.basis]:
            problems.append("%s 應標 exactMath" % needed)
    for needed in ["tier.thresholds", "tier.hysteresis", "tier.dusk.profile", "tier.night.litShares",
                   "facade.regionWeights", "budget.degradeFloors"]:
        if (needed, "gameDefault") not in [(b[0], b[1]) for b in k.basis]:
            problems.append("%s 應標 gameDefault 並列入 --pending" % needed)

    # Engine.
    for snippet in ENGINE_SNIPPETS:
        if snippet not in engine:
            problems.append("Engine 缺少公式片段：%s" % snippet)
    for text, name in ((spec, "Spec"), (engine, "Engine")):
        if not text.startswith("import Foundation\n"):
            problems.append("%s 應只 import Foundation" % name)
        for word in FORBIDDEN:
            if word in text:
                problems.append("%s 含禁止的字：%s" % (name, word))

    # Decision.
    if md.splitlines()[:1] != [HEADING]:
        problems.append("1508.md 第一行標題不符")
    md_cases, md_pending = decision_tables(md)
    swift_cases = [(c[0], c[1], c[2], c[4]) for c in k.cases]
    if md_cases != swift_cases:
        problems.append("1508.md 的標準個案表與 Swift 不一致")
    pending = [(b[0], b[2]) for b in k.basis if b[1] == "gameDefault"]
    if [(key, value.strip()) for key, value in md_pending] != pending:
        problems.append("1508.md 的 gameDefault 待定表與 Swift 不一致")
    md_profiles = {t: [int(x) for x in row.split(" | ")] for t, row in
                   re.findall(r"^\| (day|dusk|night) \| ([0-9 |]+) \|$", md, re.M)}
    swift_profiles = {t: [k.profiles[t].get(f) for f in PROFILE_FIELDS[2:]] for t in k.profiles}
    if md_profiles != swift_profiles:
        problems.append("1508.md 的光照檔位表與 Swift 不一致")
    md_slots = {}
    for slot, lo, hi, storey, pmin, pmax, vertices, draws, band in re.findall(
            r"^\| (\w+) \| (\d+)–(\d+) \| (\d+) \| (\d+)–(\d+) \| (\d+)／(\d+) \| (\d+) \|$", md, re.M):
        md_slots[slot] = dict(zip(SLOT_FIELDS, map(int, (lo, hi, storey, pmin, pmax, vertices, draws, band))))
    if md_slots != k.slots:
        problems.append("1508.md 的立面槽位表與 Swift 不一致")
    md_regions = {}
    for region, offset, weights in re.findall(r"^\| (taiwan|japanKansai|japanKanto|hongKong) \| ([+−0-9]+) \| ([0-9 |]+) \|$",
                                              md, re.M):
        md_regions[region] = {"offset": int(offset.replace("−", "-").replace("+", "")),
                              "weights": [int(x) for x in weights.split(" | ")]}
    if md_regions != k.regions:
        problems.append("1508.md 的區域權重表與 Swift 不一致")
    for word in ["exactMath", "gameDefault", "舊版功能與外部專案查核", "721", "817", "1096", "1299", "1506"]:
        if word not in md:
            problems.append("1508.md 缺少：%s" % word)
    for word in PRIVATE_WORDS:
        if word in md:
            problems.append("1508.md 含禁止的字：%s" % word)
    return problems, k


# -------------------------------------------------------------- the selftest

def mutations(spec, engine, md):
    """(name, file, old, new): each must turn the check red."""
    first_case = re.search(r"expected: \"(tier=day;dim=1000[^\"]*)\"", spec).group(1)
    return [
        ("hysteresis 25 → 30", "spec", "hysteresisPermille = 25", "hysteresisPermille = 30"),
        ("dusk threshold 200 → 210", "spec", "duskFromPermille = 200", "duskFromPermille = 210"),
        ("night threshold 700 → 650", "spec", "nightFromPermille = 700", "nightFromPermille = 650"),
        ("ramp half span 6000 → 5000", "spec", "portalRampHalfSpanMillimetres = 6_000", "portalRampHalfSpanMillimetres = 5_000"),
        ("ramp span 12000 → 10000", "spec", "portalRampSpanMillimetres = 12_000", "portalRampSpanMillimetres = 10_000"),
        ("tunnel floor 940 → 900", "spec", "tunnelFloorPermille = 940", "tunnelFloorPermille = 900"),
        ("lamp threshold 50 → 60", "spec", "lampThresholdPermille = 50", "lampThresholdPermille = 60"),
        ("car mid weight 500 → 400", "spec", "carMidWeightPermille = 500", "carMidWeightPermille = 400"),
        ("FNV prime changed", "spec", "fnvPrime: UInt64 = 0x0000_0100_0000_01b3", "fnvPrime: UInt64 = 0x0000_0100_0000_01b5"),
        ("FNV offset changed", "spec", "0xcbf2_9ce4_8422_2325", "0xcbf2_9ce4_8422_2324"),
        ("quantum 500 → 250", "spec", "quantumMillimetres = 500", "quantumMillimetres = 250"),
        ("narrow share 600 → 500", "spec", "narrowSharePermille = 600", "narrowSharePermille = 500"),
        ("side multipliers changed", "spec", "[1000, 1500, 2000]", "[1000, 1250, 2000]"),
        ("palette 8 → 6", "spec", "paletteCount = 8", "paletteCount = 6"),
        ("degrade vertex floor moved", "spec", "degradeVertexFloor = 4_096", "degradeVertexFloor = 2_048"),
        ("proxy vertex cost moved", "spec", "proxyVertexCost = 24", "proxyVertexCost = 36"),
        ("night dim 420 → 400", "spec", "cityAmbientDimPermille: 420", "cityAmbientDimPermille: 400"),
        ("dusk saloon 620 → 700", "spec", "trainSaloonLightPermille: 620", "trainSaloonLightPermille: 700"),
        ("dusk band edge 700 → 650", "spec", "lowerPermille: 200, upperExclusivePermille: 700", "lowerPermille: 200, upperExclusivePermille: 650"),
        ("Taiwan weights no longer sum 1000", "spec", "[220, 260, 0, 300, 120, 100]", "[220, 260, 0, 300, 120, 110]"),
        ("Hong Kong weight negative", "spec", "[150, 150, 550, 80, 0, 70]", "[150, 150, 630, 80, -80, 70]"),
        ("Kanto weights moved", "spec", "[280, 320, 0, 140, 40, 220]", "[300, 300, 0, 140, 40, 220]"),
        ("Taiwan storey offset moved", "spec", "region: .taiwan, storeyOffsetMillimetres: 50", "region: .taiwan, storeyOffsetMillimetres: 100"),
        ("grid pitch off step", "spec", "minBayPitchMillimetres: 2800, maxBayPitchMillimetres: 3600", "minBayPitchMillimetres: 2850, maxBayPitchMillimetres: 3600"),
        ("walk-up floors narrowed", "spec", "slot: .walkupPlaster, minFloors: 1, maxFloors: 7", "slot: .walkupPlaster, minFloors: 2, maxFloors: 7"),
        ("balconies vertex cost moved", "spec", "vertexCost: 192", "vertexCost: 200"),
        ("C01 expected edited", "spec", first_case, first_case.replace("dim=1000", "dim=999")),
        ("C05 expected edited", "spec", "day,dusk,dusk,dusk,dusk,dusk,day", "day,dusk,day,dusk,dusk,dusk,day"),
        ("C06 input moved", "spec", "40000, 43000, 46000]", "40000, 43500, 46000]"),
        ("C16 no longer rejected", "spec", "inputs: [0, 0, 0, -3, 12000, 12000]", "inputs: [0, 0, 0, 3, 12000, 12000]"),
        ("case renumbered", "spec", "id: \"C16\"", "id: \"C17\""),
        ("scenario dropped", "spec", "Map3DNightTunnelFacadeScenario(id: \"S12-reject-out-of-range-input\"", "Map3DNightTunnelFacadeScenarioX(id: \"S12-reject-out-of-range-input\""),
        ("pending item relabelled exactMath", "spec", "key: \"tier.hysteresis\", basis: .gameDefault", "key: \"tier.hysteresis\", basis: .exactMath"),
        ("hermite relabelled gameDefault", "spec", "key: \"tunnel.hermite\", basis: .exactMath", "key: \"tunnel.hermite\", basis: .gameDefault"),
        ("Float slipped in", "spec", "public static let paletteCount = 8", "public static let paletteCount = 8\n    static let x: Float = 0"),
        ("UIKit imported", "engine", "import Foundation\n", "import Foundation\nimport UIKit\n"),
        ("engine FNV xor dropped", "engine", "hash ^= UInt64(byte)", "hash |= UInt64(byte)"),
        ("engine Hermite numerator changed", "engine", "1000 * u * u * (3 * span - 2 * u)", "1000 * u * u * (3 * span - u)"),
        ("engine rounding changed", "engine", "(2 * numerator + denominator) / (2 * denominator)", "numerator / denominator"),
        ("engine hysteresis dropped", "engine", "rawTier(ambient + Registry.hysteresisPermille)", "rawTier(ambient)"),
        ("engine lamp threshold dropped", "engine", "tunnel >= Registry.lampThresholdPermille ? tunnel : 0", "tunnel"),
        ("engine hash key reordered", "engine", "|\\(quantizedX)|\\(quantizedZ)|", "|\\(quantizedZ)|\\(quantizedX)|"),
        ("engine budget rule changed", "engine", "remainingVertices < Registry.degradeVertexFloor + spec.vertexCost", "remainingVertices < Registry.degradeVertexFloor"),
        ("decision heading changed", "md", HEADING, HEADING.replace("3 級", "三級")),
        ("decision case table edited", "md", "| C03 |", "| C3 |"),
        ("decision pending row dropped", "md", "| `budget.proxyCost` | gameDefault |", "| `budget.proxyCost` | alignedDecision |"),
        ("decision tier table edited", "md", "| dusk | 720 | 380 |", "| dusk | 700 | 380 |"),
        ("decision slot table edited", "md", "| balconies | 6–60 | 3200 |", "| balconies | 6–60 | 3300 |"),
        ("decision region table edited", "md", "| japanKanto | 0 | 280 | 320 |", "| japanKanto | 0 | 300 | 300 |"),
        ("decision privacy word", "md", "## 1.", PRIVATE_WORDS[1] + "x\n\n## 1."),
    ]


def selftest(spec, engine, md):
    problems, _ = check(spec, engine, md)
    if problems:
        print("selftest：原檔本身就沒過 --check，先修：")
        for p in problems:
            print("  - " + p)
        return 1
    failed = 0
    cases = mutations(spec, engine, md)
    for name, which, old, new in cases:
        files = {"spec": spec, "engine": engine, "md": md}
        if old not in files[which]:
            print("  ✗ %s：找不到要竄改的原文" % name)
            failed += 1
            continue
        files[which] = files[which].replace(old, new, 1)
        caught, _ = check(files["spec"], files["engine"], files["md"])
        if caught:
            print("  ✓ %s（%s）" % (name, caught[0]))
        else:
            print("  ✗ %s：沒有被攔下" % name)
            failed += 1
    # The engine's own invariants, independent of the files.
    k = Contract(spec)
    for d in range(0, 6001):
        if hermite(k, d) + hermite(k, -d) != 1000:
            print("  ✗ Hermite 在 ±%d mm 不對稱" % d)
            failed += 1
            break
    print("selftest：%d 種竄改，%d 種沒攔下" % (len(cases), failed))
    if len(cases) < 32:
        print("selftest：竄改少於 32 種")
        return 1
    return 1 if failed else 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", default=ROOT)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--emit", action="store_true")
    args = parser.parse_args(argv)
    spec, engine, md = (read(args.root, p) for p in (SPEC, ENGINE, DECISION))
    status = 0
    if args.emit:
        k = Contract(spec)
        for cid, _, kind, inputs, _ in k.cases:
            print("%s %s" % (cid, evaluate(k, kind, inputs)))
    if args.check or not (args.selftest or args.pending or args.emit):
        problems, k = check(spec, engine, md)
        if problems:
            for p in problems:
                print("✗ " + p)
            status = 1
        else:
            print("決策 1508 --check：12 組情境、16 個標準個案逐字一致，%d 項依據、%d 項 gameDefault 待定" % (
                len(k.basis), sum(1 for b in k.basis if b[1] == "gameDefault")))
    if args.selftest:
        status = selftest(spec, engine, md) or status
    if args.pending:
        k = Contract(spec)
        rows = [b for b in k.basis if b[1] == "gameDefault"]
        print("決策 1508 gameDefault 待定（%d 項，尚未實機量測）：" % len(rows))
        for key, _, value in rows:
            print("  - %s：%s" % (key, value))
    return status


if __name__ == "__main__":
    sys.exit(main())
