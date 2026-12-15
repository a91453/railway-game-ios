#!/usr/bin/env python3
"""Audit decision 1512: the dense city LOD and GPU instance batching contract.

Reads `Sources/GamePresentation/Map3DCityDenseLODBatchSpec.swift`,
`Sources/GamePresentation/Map3DCityDenseLODBatchEngine.swift` and
`docs/decisions/1512.md` as text, recomputes the 12 view scenarios and the
16 standard cases with the same integer formulas, and compares every result
verbatim with the strings the Swift registry and the decision write.

    python3 -I tools/map3d-preview/city_dense_lod_batch_audit.py --check
    python3 -I tools/map3d-preview/city_dense_lod_batch_audit.py --selftest
    python3 -I tools/map3d-preview/city_dense_lod_batch_audit.py --pending

Standard library only. Every number is an integer.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GamePresentation/Map3DCityDenseLODBatchSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/Map3DCityDenseLODBatchEngine.swift"
DECISION = ROOT / "docs/decisions/1512.md"

HEADING = (
    "### 1512. Map3D 多城市高密建物 LOD 視距分級、GPU 實例批次合併與 Draw Call 預算契約"
    "（MAP3D-CITY-DENSE-LOD-GPU-BATCH-SPEC）"
)

TIERS = ["nearDetailed", "midSimplified", "farMassingBox", "culled"]
PASSES = ["opaqueStructure", "rollingStock", "transparentGlass"]
DEVICES = ["gb4", "gb6", "gb8", "gb12Plus"]
STEPS = ["demoteMidToFarMassing", "shrinkNearRadius", "forceBoxFallback"]
KINDS = ["lodTier", "batchSplit", "ringBytes", "crossPassMix", "budgetGate"]

# The contract the ticket set: (value, kind). A change here is a decision change.
CONTRACT = {
    "nearDetailedMaxMeters": (350, "gameDefault"),
    "midSimplifiedMaxMeters": (1100, "gameDefault"),
    "farMassingMaxMeters": (2800, "gameDefault"),
    "lodHysteresisMeters": (35, "gameDefault"),
    "heroLandmarkReachPermille": (1500, "gameDefault"),
    "heroLandmarkCullMeters": (4200, "exactMath"),
    "shrunkNearRadiusPermille": (500, "gameDefault"),
    "shrunkNearRadiusMeters": (175, "exactMath"),
    "maxInstancesPerBatch": (1024, "gameDefault"),
    "instanceStrideBytes": (64, "exactMath"),
    "ringPageAlignmentBytes": (4096, "gameDefault"),
    "instancesPerPage": (64, "exactMath"),
    "fullBatchBytes": (65536, "exactMath"),
    "tripleBufferSlotCount": (3, "gameDefault"),
    "permilleBase": (1000, "exactMath"),
    "materialBucketPassSpan": (1000, "gameDefault"),
}

CONTRACT_DEVICES = {
    "gb4": (220, 300, 350_000, 500_000, 4_194_304),
    "gb6": (320, 420, 550_000, 800_000, 6_291_456),
    "gb8": (450, 600, 850_000, 1_200_000, 8_388_608),
    "gb12Plus": (600, 800, 1_200_000, 1_800_000, 12_582_912),
}
DEVICE_FIELDS = ["maxDrawCallsSoft", "maxDrawCallsHard", "maxTrianglesSoft", "maxTrianglesHard", "maxInstanceRingBytesHard"]

SCENARIO_SLUGS = [
    "tokyo-shinjuku-marunouchi", "osaka-umeda-namba", "nagoya-station-sakae", "taipei-xinyi-main-station",
    "taichung-seventh-redevelopment", "hong-kong-central-yau-tsim-mong", "hualien-taitung-towns",
    "hysteresis-350-crossing", "batch-split-over-1024", "hero-landmark-reach-1500-permille",
    "hong-kong-harbour-gb4-downgrade", "cross-pass-mix-intercept",
]

BOUNDARY_WORDS = [
    "Map3DSceneBudget", "Map3DStreaming", "Map3DBoxInstances", "Map3DMetalView",
    "1451", "1506", "1507", "1508", "358", "711", "exactMath", "gameDefault",
]

ENGINE_FUNCTIONS = ["func evaluateTier(", "func batch(", "func pageAligned(", "func gate(", "func run(",
                    "func summary(of", "func outcome(of", "func accepts("]


def number(text: str) -> int:
    return int(text.replace("_", ""))


# MARK: parsing

def parse_statics(spec: str) -> dict[str, int]:
    return {m.group(1): number(m.group(2)) for m in re.finditer(r"public static let (\w+) = ([\d_]+)\n", spec)}


def parse_constants(spec: str) -> list[dict]:
    pattern = re.compile(r'\.init\(name: "(\w+)", value: (\w+), unit: "(\w+)", kind: \.(\w+), note: "([^"]*)"\)')
    return [dict(name=m.group(1), ref=m.group(2), unit=m.group(3), kind=m.group(4)) for m in pattern.finditer(spec)]


def parse_devices(spec: str) -> dict[str, tuple[int, ...]]:
    pattern = re.compile(
        r"\.init\(deviceClass: \.(\w+), maxDrawCallsSoft: ([\d_]+), maxDrawCallsHard: ([\d_]+), "
        r"maxTrianglesSoft: ([\d_]+), maxTrianglesHard: ([\d_]+), maxInstanceRingBytesHard: ([\d_]+)\)")
    found: dict[str, tuple[int, ...]] = {}
    order = []
    for m in pattern.finditer(spec):
        order.append(m.group(1))
        found[m.group(1)] = tuple(number(m.group(i)) for i in range(2, 7))
    found["__order__"] = tuple(order)  # type: ignore[assignment]
    return found


GROUP = re.compile(
    r"\.init\(pass: \.(\w+), meshAssetID: ([\d_]+), materialBucketID: ([\d_]+), distanceMeters: ([\d_]+), "
    r"previousTier: (nil|\.\w+), isHeroLandmark: (true|false), instanceCount: ([\d_]+), "
    r"trianglesNear: ([\d_]+), trianglesMid: ([\d_]+), trianglesFar: ([\d_]+)\)")
SCENARIO_HEAD = re.compile(
    r'Map3DCityDenseViewScenario\(\s*id: "(\w+)", slug: "([\w-]+)", title: "([^"]*)", deviceClass: \.(\w+),\s*'
    r"fixedDrawCalls: ([\d_]+), fixedTriangles: ([\d_]+),")
EXPECTED = re.compile(r'expected: "([^"]*)"')


def parse_scenarios(spec: str) -> list[dict]:
    heads = list(SCENARIO_HEAD.finditer(spec))
    scenarios = []
    for index, head in enumerate(heads):
        end = heads[index + 1].start() if index + 1 < len(heads) else spec.find("public static let cases", head.end())
        body = spec[head.end():end]
        groups = [dict(pass_=g.group(1), mesh=number(g.group(2)), material=number(g.group(3)),
                       distance=number(g.group(4)),
                       previous=None if g.group(5) == "nil" else g.group(5)[1:],
                       hero=g.group(6) == "true", count=number(g.group(7)),
                       tris=(number(g.group(8)), number(g.group(9)), number(g.group(10))))
                  for g in GROUP.finditer(body)]
        expected = EXPECTED.search(body)
        scenarios.append(dict(id=head.group(1), slug=head.group(2), device=head.group(4),
                              fixed_draws=number(head.group(5)), fixed_tris=number(head.group(6)),
                              groups=groups, expected=expected.group(1) if expected else None))
    return scenarios


CASE = re.compile(
    r'\.init\(id: "(C\d\d)", title: "([^"]*)", kind: \.(\w+), distanceMeters: ([\d_]+), previousTier: (nil|\.\w+), '
    r"isHeroLandmark: (true|false), pass: \.(\w+), materialBucketID: ([\d_]+), instanceCount: ([\d_]+), "
    r'deviceClass: \.(\w+), drawCalls: ([\d_]+), triangles: ([\d_]+), ringBytes: ([\d_]+), expected: "([^"]*)"\)')


def parse_cases(spec: str) -> list[dict]:
    return [dict(id=m.group(1), kind=m.group(3), distance=number(m.group(4)),
                 previous=None if m.group(5) == "nil" else m.group(5)[1:], hero=m.group(6) == "true",
                 pass_=m.group(7), material=number(m.group(8)), count=number(m.group(9)), device=m.group(10),
                 draws=number(m.group(11)), tris=number(m.group(12)), ring=number(m.group(13)), expected=m.group(14))
            for m in CASE.finditer(spec)]


# MARK: the formulas (an independent copy of the engine)

class Model:
    def __init__(self, c: dict[str, int], devices: dict[str, tuple[int, ...]]):
        self.c = c
        self.devices = devices

    def cull(self, hero: bool) -> int:
        return self.c["heroLandmarkCullMeters"] if hero else self.c["farMassingMaxMeters"]

    def tier_range(self, tier: str, hero: bool):
        near, mid = self.c["nearDetailedMaxMeters"], self.c["midSimplifiedMaxMeters"]
        return {"nearDetailed": (0, near), "midSimplified": (near, mid),
                "farMassingBox": (mid, self.cull(hero)), "culled": (self.cull(hero), None)}[tier]

    def raw_tier(self, d: int, hero: bool) -> str:
        d = max(0, d)
        if d < self.c["nearDetailedMaxMeters"]:
            return "nearDetailed"
        if d < self.c["midSimplifiedMaxMeters"]:
            return "midSimplified"
        if d < self.cull(hero):
            return "farMassingBox"
        return "culled"

    def evaluate(self, d: int, previous: str | None, hero: bool) -> str:
        d = max(0, d)
        tier = self.raw_tier(d, hero)
        if previous is not None and previous != tier:
            band = self.c["lodHysteresisMeters"]
            lower, upper = self.tier_range(previous, hero)
            if d >= lower - band and (upper is None or d < upper + band):
                tier = previous
        if hero and tier == "culled" and d < self.c["heroLandmarkCullMeters"]:
            tier = "farMassingBox"
        return tier

    def page(self, nbytes: int) -> int:
        p = self.c["ringPageAlignmentBytes"]
        return (nbytes + p - 1) // p * p

    def material_pass(self, material: int):
        if material < 0:
            return None
        index = material // self.c["materialBucketPassSpan"]
        return PASSES[index] if index < len(PASSES) else None

    def batch(self, items: list[dict]) -> dict:
        totals: dict[tuple, int] = {}
        rejected = []
        triangles = 0
        for it in items:
            if it["tier"] == "culled" or it["count"] <= 0:
                continue
            if self.material_pass(it["material"]) != it["pass_"]:
                rejected.append(it)
                continue
            key = (PASSES.index(it["pass_"]), it["mesh"], TIERS.index(it["tier"]), it["material"])
            totals[key] = totals.get(key, 0) + it["count"]
            triangles += it["count"] * it["tpi"]
        sizes = []
        offset = 0
        for key in sorted(totals):
            left = totals[key]
            while left > 0:
                n = min(left, self.c["maxInstancesPerBatch"])
                sizes.append(n)
                offset += self.page(n * self.c["instanceStrideBytes"])
                left -= n
        return dict(sizes=sizes, rejected_items=len(rejected), rejected=sum(r["count"] for r in rejected),
                    triangles=triangles, frame=offset, ring=offset * self.c["tripleBufferSlotCount"])

    def gate(self, device: str, draws: int, tris: int, ring: int):
        soft_d, hard_d, soft_t, hard_t, hard_r = self.devices[device]
        if draws > hard_d or tris > hard_t or ring > hard_r:
            return "exceededForceBoxFallback", STEPS[:]
        if draws > soft_d or tris > soft_t:
            return "throttleLodBias", STEPS[:-1]
        return "withinBudget", []

    def ladder_tier(self, g: dict, level: int) -> str:
        base = self.evaluate(g["distance"], g["previous"], g["hero"])
        if g["pass_"] != "opaqueStructure" or base == "culled":
            return base
        if level >= len(STEPS):
            return "farMassingBox"
        if level >= 2 and base == "nearDetailed" and g["distance"] >= self.c["shrunkNearRadiusMeters"]:
            return "farMassingBox"
        if level >= 1 and base == "midSimplified":
            return "farMassingBox"
        return base

    def measure(self, s: dict, level: int):
        items = []
        for g in s["groups"]:
            t = self.ladder_tier(g, level)
            tpi = 0 if t == "culled" else g["tris"][TIERS.index(t)]
            items.append(dict(pass_=g["pass_"], mesh=g["mesh"], tier=t, material=g["material"], count=g["count"], tpi=tpi))
        plan = self.batch(items)
        draws = s["fixed_draws"] + len(plan["sizes"])
        tris = s["fixed_tris"] + plan["triangles"]
        verdict, _ = self.gate(s["device"], draws, tris, plan["ring"])
        return dict(batches=len(plan["sizes"]), draws=draws, tris=tris, frame=plan["frame"], ring=plan["ring"],
                    verdict=verdict, rejected=plan["rejected"])

    def summary(self, s: dict) -> str:
        per = [0, 0, 0, 0]
        for g in s["groups"]:
            per[TIERS.index(self.ladder_tier(g, 0))] += g["count"]
        a = self.measure(s, 0)
        b, level = a, 0
        while b["verdict"] != "withinBudget" and level < len(STEPS):
            level += 1
            b = self.measure(s, level)
        tiers = ",".join(f"{n}:{v}" for n, v in zip(["near", "mid", "far", "culled"], per))
        applied = ",".join(STEPS[:level]) or "none"
        return (f"tiers={tiers};batches={a['batches']};drawCalls={a['draws']};triangles={a['tris']}"
                f";frameBytes={a['frame']};ringBytes={a['ring']};rejected={a['rejected']}"
                f";verdict={a['verdict']};applied={applied};final={b['verdict']}"
                f";finalDrawCalls={b['draws']};finalTriangles={b['tris']};finalRingBytes={b['ring']}")

    def outcome(self, k: dict) -> str:
        if k["kind"] == "lodTier":
            return "tier=" + self.evaluate(k["distance"], k["previous"], k["hero"])
        if k["kind"] in ("batchSplit", "ringBytes", "crossPassMix"):
            t = self.evaluate(k["distance"], k["previous"], k["hero"])
            plan = self.batch([dict(pass_=k["pass_"], mesh=1, tier=t, material=k["material"], count=k["count"], tpi=1)])
            if k["kind"] == "batchSplit":
                return f"batches={len(plan['sizes'])};sizes=" + ",".join(str(n) for n in plan["sizes"])
            if k["kind"] == "ringBytes":
                return f"frameBytes={plan['frame']};ringBytes={plan['ring']}"
            return f"batches={len(plan['sizes'])};rejectedItems={plan['rejected_items']};rejectedInstances={plan['rejected']}"
        verdict, steps = self.gate(k["device"], k["draws"], k["tris"], k["ring"])
        return f"verdict={verdict};recommended=" + (",".join(steps) or "none")


# MARK: the audit

def strip_comments(swift: str) -> str:
    out = []
    for line in swift.splitlines():
        code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', line)
        out.append(code.split("//", 1)[0])
    return "\n".join(out)


def md_constants(md: str) -> dict[str, tuple[int, str]]:
    return {m.group(1): (number(m.group(2)), m.group(4))
            for m in re.finditer(r"^\| `(\w+)` \| ([\d_,]+?) \| (\w+) \| `(exactMath|gameDefault)` \|", md.replace(",", "_"), re.M)}


def md_devices(md: str) -> dict[str, tuple[int, ...]]:
    found = {}
    for m in re.finditer(r"^\| `(gb\w+)` \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \|", md, re.M):
        found[m.group(1)] = tuple(int(m.group(i).replace(",", "")) for i in range(2, 7))
    return found


def md_lines(md: str, prefix: str) -> dict[str, str]:
    return {m.group(1): m.group(2) for m in re.finditer(rf"^({prefix}\d\d) (\S+)$", md, re.M)}


def audit(spec: str, engine: str, md: str) -> list[str]:
    problems: list[str] = []

    # The decision.
    first = md.splitlines()[0] if md else ""
    if first != HEADING:
        problems.append("1512.md: the first line is not the decision heading")
    for word in BOUNDARY_WORDS:
        if word not in md:
            problems.append(f"1512.md: does not name {word}")

    # The Swift sources: Foundation only, integers only.
    for name, text in (("spec", spec), ("engine", engine)):
        imports = re.findall(r"^import (\w+)", text, re.M)
        if imports != ["Foundation"]:
            problems.append(f"{name}: imports {imports}, only Foundation is allowed")
        if re.search(r"\b(Float|Double|CGFloat|Float32|SIMD\w*)\b", strip_comments(text)):
            problems.append(f"{name}: uses a floating point type")

    # Constants.
    statics = parse_statics(spec)
    rows = parse_constants(spec)
    names = [r["name"] for r in rows]
    if len(set(names)) != len(names):
        problems.append("spec: a constant is listed twice")
    for row in rows:
        if row["ref"] != row["name"]:
            problems.append(f"spec: constant {row['name']} reads {row['ref']}")
    for name, (value, kind) in CONTRACT.items():
        if statics.get(name) != value:
            problems.append(f"spec: {name} is {statics.get(name)}, the contract says {value}")
        row = next((r for r in rows if r["name"] == name), None)
        if row is None:
            problems.append(f"spec: {name} is not in constants")
        elif row["kind"] != kind:
            problems.append(f"spec: {name} is {row['kind']}, the contract says {kind}")
    for name in statics:
        if name not in CONTRACT:
            problems.append(f"spec: {name} is not in the contract")
    c = {name: statics.get(name, 0) for name in CONTRACT}
    if c["heroLandmarkCullMeters"] != c["farMassingMaxMeters"] * c["heroLandmarkReachPermille"] // max(1, c["permilleBase"]):
        problems.append("spec: heroLandmarkCullMeters is not farMassingMaxMeters x reach / 1000")
    if c["shrunkNearRadiusMeters"] != c["nearDetailedMaxMeters"] * c["shrunkNearRadiusPermille"] // max(1, c["permilleBase"]):
        problems.append("spec: shrunkNearRadiusMeters is not nearDetailedMaxMeters x permille / 1000")
    if c["instancesPerPage"] * c["instanceStrideBytes"] != c["ringPageAlignmentBytes"]:
        problems.append("spec: instancesPerPage x stride is not a page")
    if c["fullBatchBytes"] != c["maxInstancesPerBatch"] * c["instanceStrideBytes"]:
        problems.append("spec: fullBatchBytes is not maxInstancesPerBatch x stride")

    # Device budgets.
    devices = parse_devices(spec)
    if devices.get("__order__") != tuple(DEVICES):
        problems.append(f"spec: device budgets are {devices.get('__order__')}, expected {DEVICES}")
    for device, values in CONTRACT_DEVICES.items():
        if devices.get(device) != values:
            problems.append(f"spec: {device} budget is {devices.get(device)}, the contract says {values}")
        got = devices.get(device)
        if got and (got[0] > got[1] or got[2] > got[3]):
            problems.append(f"spec: {device} has a soft limit over its hard limit")

    # Scenarios and cases, recomputed.
    model = Model(c, {d: devices.get(d, CONTRACT_DEVICES[d]) for d in DEVICES})
    scenarios = parse_scenarios(spec)
    if [s["id"] for s in scenarios] != [f"S{i:02d}" for i in range(1, 13)]:
        problems.append(f"spec: scenarios are {[s['id'] for s in scenarios]}, expected S01 to S12")
    if [s["slug"] for s in scenarios] != SCENARIO_SLUGS:
        problems.append("spec: scenario slugs differ from the contract's twelve views")
    for s in scenarios:
        if not s["groups"]:
            problems.append(f"spec: {s['id']} has no groups")
            continue
        for g in s["groups"]:
            near, mid, far = g["tris"]
            if g["count"] <= 0 or not (near >= mid >= far > 0):
                problems.append(f"spec: {s['id']} mesh {g['mesh']} has a bad count or triangles")
        got = model.summary(s)
        if got != s["expected"]:
            problems.append(f"spec: {s['id']} got {got} expected {s['expected']}")
    cases = parse_cases(spec)
    if [k["id"] for k in cases] != [f"C{i:02d}" for i in range(1, 17)]:
        problems.append(f"spec: cases are {[k['id'] for k in cases]}, expected C01 to C16")
    if {k["kind"] for k in cases} != set(KINDS):
        problems.append("spec: a case kind has no case")
    for k in cases:
        got = model.outcome(k)
        if got != k["expected"]:
            problems.append(f"spec: {k['id']} got {got} expected {k['expected']}")

    # The decision's tables agree with the Swift registry.
    if md_constants(md) != {n: (statics.get(n), next((r["kind"] for r in rows if r["name"] == n), None)) for n in statics}:
        problems.append("1512.md: the constants table differs from the Swift registry")
    if md_devices(md) != {d: devices.get(d) for d in DEVICES}:
        problems.append("1512.md: the device budget table differs from the Swift registry")
    if md_lines(md, "S") != {s["id"]: s["expected"] for s in scenarios}:
        problems.append("1512.md: the scenario results differ from the Swift registry")
    if md_lines(md, "C") != {k["id"]: k["expected"] for k in cases}:
        problems.append("1512.md: the case results differ from the Swift registry")

    # The engine.
    for fn in ENGINE_FUNCTIONS:
        if fn not in engine:
            problems.append(f"engine: {fn} is missing")
    code = strip_comments(engine)
    literals = sorted({m.group(0) for m in re.finditer(r"(?<![\w.])\d[\d_]*(?![\w.])", code)} - {"0", "1"})
    if literals:
        problems.append(f"engine: writes numbers of its own {literals}; read them from the registry")
    return problems


def read_all() -> tuple[str, str, str]:
    return tuple(p.read_text(encoding="utf-8") if p.is_file() else "" for p in (SPEC, ENGINE, DECISION))  # type: ignore[return-value]


# MARK: pending

def pending(spec: str) -> list[str]:
    statics = parse_statics(spec)
    lines = [f"{r['name']} = {statics.get(r['name'])} {r['unit']} (gameDefault)"
             for r in parse_constants(spec) if r["kind"] == "gameDefault"]
    devices = parse_devices(spec)
    for device in DEVICES:
        for field, value in zip(DEVICE_FIELDS, devices.get(device, ())):
            lines.append(f"{device}.{field} = {value} (gameDefault)")
    return lines


# MARK: selftest

def tampers(spec: str, engine: str, md: str):
    """(description, spec, engine, md) with one thing broken each."""
    def sub(text: str, old: str, new: str) -> str:
        assert old in text, f"selftest anchor missing: {old!r}"
        return text.replace(old, new, 1)

    first_scenario_expected = parse_scenarios(spec)[0]["expected"]
    first_case_expected = parse_cases(spec)[0]["expected"]
    out = []

    def s(desc, old, new):
        out.append((desc, sub(spec, old, new), engine, md))

    def e(desc, old, new):
        out.append((desc, spec, sub(engine, old, new), md))

    def m(desc, old, new):
        out.append((desc, spec, engine, sub(md, old, new)))

    s("near threshold moved", "nearDetailedMaxMeters = 350\n", "nearDetailedMaxMeters = 351\n")
    s("mid threshold moved", "midSimplifiedMaxMeters = 1_100\n", "midSimplifiedMaxMeters = 1_000\n")
    s("cull threshold moved", "farMassingMaxMeters = 2_800\n", "farMassingMaxMeters = 3_000\n")
    s("hysteresis widened", "lodHysteresisMeters = 35\n", "lodHysteresisMeters = 50\n")
    s("hero reach shortened", "heroLandmarkReachPermille = 1_500\n", "heroLandmarkReachPermille = 1_200\n")
    s("hero cull not derived", "heroLandmarkCullMeters = 4_200\n", "heroLandmarkCullMeters = 4_000\n")
    s("shrunk radius not derived", "shrunkNearRadiusMeters = 175\n", "shrunkNearRadiusMeters = 200\n")
    s("batch cap raised", "maxInstancesPerBatch = 1_024\n", "maxInstancesPerBatch = 2_048\n")
    s("stride changed", "instanceStrideBytes = 64\n", "instanceStrideBytes = 80\n")
    s("page alignment changed", "ringPageAlignmentBytes = 4_096\n", "ringPageAlignmentBytes = 16_384\n")
    s("double buffering", "tripleBufferSlotCount = 3\n", "tripleBufferSlotCount = 2\n")
    s("material span changed", "materialBucketPassSpan = 1_000\n", "materialBucketPassSpan = 500\n")
    s("a gameDefault called exactMath", 'value: lodHysteresisMeters, unit: "m", kind: .gameDefault',
      'value: lodHysteresisMeters, unit: "m", kind: .exactMath')
    s("an exactMath called gameDefault", 'value: instanceStrideBytes, unit: "B", kind: .exactMath',
      'value: instanceStrideBytes, unit: "B", kind: .gameDefault')
    s("a constant left out", '        .init(name: "permilleBase", value: permilleBase, unit: "permille", kind: .exactMath, note: "1000 permille is one"),\n', "")
    s("gb4 draw soft raised", "maxDrawCallsSoft: 220,", "maxDrawCallsSoft: 230,")
    s("gb6 draw hard raised", "maxDrawCallsHard: 420,", "maxDrawCallsHard: 440,")
    s("gb8 triangle soft raised", "maxTrianglesSoft: 850_000,", "maxTrianglesSoft: 900_000,")
    s("gb12Plus triangle hard lowered", "maxTrianglesHard: 1_800_000,", "maxTrianglesHard: 1_700_000,")
    s("gb4 ring hard raised", "maxInstanceRingBytesHard: 4_194_304", "maxInstanceRingBytesHard: 5_194_304")
    s("device order swapped", ".init(deviceClass: .gb6,", ".init(deviceClass: .gb8,")
    s("a scenario expectation edited", f'expected: "{first_scenario_expected}"',
      f'expected: "{first_scenario_expected.replace("drawCalls=", "drawCalls=1", 1)}"')
    s("a case expectation edited", f'expected: "{first_case_expected}"', 'expected: "tier=midSimplified"')
    s("a group's distance moved", "distanceMeters: 384, previousTier: .nearDetailed", "distanceMeters: 386, previousTier: .nearDetailed")
    s("a group's count moved", "instanceCount: 1_025, trianglesNear", "instanceCount: 1_024, trianglesNear")
    s("hero flag dropped", "distanceMeters: 4_199, previousTier: nil, isHeroLandmark: true",
      "distanceMeters: 4_199, previousTier: nil, isHeroLandmark: false")
    s("glass moved to the opaque pass", ".init(pass: .transparentGlass, meshAssetID: 1_203,", ".init(pass: .opaqueStructure, meshAssetID: 1_203,")
    s("a scenario slug renamed", 'slug: "hualien-taitung-towns"', 'slug: "hualien-towns"')
    s("a case renumbered", 'id: "C16"', 'id: "C17"')
    s("a float sneaks in", "public static let permilleBase = 1_000\n", "public static let permilleBase = 1_000\n    static let scale: Double = 1\n")
    s("another import", "import Foundation\n", "import Foundation\nimport Metal\n")
    e("engine writes its own threshold", "if d < nearMaxMeters { return .nearDetailed }", "if d < 350 { return .nearDetailed }")
    e("engine loses the gate", "public static func gate(", "public static func verdict(")
    e("engine imports SwiftUI", "import Foundation\n", "import Foundation\nimport SwiftUI\n")
    m("heading changed", "（MAP3D-CITY-DENSE-LOD-GPU-BATCH-SPEC）", "（MAP3D-CITY-LOD）")
    m("decision constants table edited", "| `lodHysteresisMeters` | 35 |", "| `lodHysteresisMeters` | 40 |")
    m("decision device table edited", "| `gb4` | 220 |", "| `gb4` | 200 |")
    m("decision scenario line edited", "\nS01 ", "\nS01 x")
    m("decision case line edited", "\nC09 ", "\nC09 x")
    out.append(("decision boundary dropped", spec, engine, md.replace("Map3DBoxInstances", "Map3DBoxes")))
    return out


def selftest() -> int:
    spec, engine, md = read_all()
    clean = audit(spec, engine, md)
    if clean:
        print("selftest: the repository itself fails the audit:")
        for line in clean:
            print("  " + line)
        return 1
    missed = []
    cases = tampers(spec, engine, md)
    for desc, s, e, m in cases:
        if not audit(s, e, m):
            missed.append(desc)
    if len(cases) < 32:
        print(f"selftest: only {len(cases)} tampers; at least 32 are required")
        return 1
    if missed:
        print(f"selftest: {len(missed)} of {len(cases)} tampers not caught:")
        for desc in missed:
            print("  " + desc)
        return 1
    print(f"selftest OK: the clean files pass; {len(cases)} of {len(cases)} tampers caught")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="audit the contract (the default)")
    group.add_argument("--selftest", action="store_true", help="tamper with the files in memory and see every tamper caught")
    group.add_argument("--pending", action="store_true", help="list the gameDefault values not yet measured on a device")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    spec, engine, md = read_all()
    if args.pending:
        lines = pending(spec)
        print(f"{len(lines)} gameDefault values wait for a device's Metal frame measurement:")
        for line in lines:
            print("  " + line)
        return 0
    problems = audit(spec, engine, md)
    if problems:
        print(f"{len(problems)} problem(s):")
        for line in problems:
            print("  " + line)
        return 1
    print(f"OK: {len(parse_scenarios(spec))} scenarios and {len(parse_cases(spec))} cases match verbatim; "
          f"{len(parse_constants(spec))} constants and {len(DEVICES)} device budgets agree with the decision")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
