#!/usr/bin/env python3
"""Decision 1498 (TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC): an offline audit of
the FTW farmland shading contract.

Reads Sources/GamePresentation/Map3DFarmlandShadingSpec.swift (and the
engine beside it), re-does the engine's arithmetic in Python and checks the
contract the decision sets out, without building Swift:

- the three regions' twelve-month calendars against the decision's table;
- four seasons by four tones (16) plus the tea, orchard and flower slots,
  every one soft (channel spread <= 112, luma 550..920 permille);
- all sixteen colour seeds of every stage and month differ, and next seeds
  never match;
- every bund at least 60 permille of luma darker than its field;
- water stages shine within 550..780 permille, ripe and ploughed within
  40..120;
- the night's fields at or under 180 permille of luma;
- bund widths within 120..180 cm, alpha rising with the confidence band;
- railway clearances (viaduct >= 6.0 m, ground line and embankment
  >= 8.0 m), 64 points a parcel, a 512 m chunk with a triangle budget;
- the CC BY 4.0 credit word for word;
- no hexadecimal colour literal in the new Swift files (decision 891).

Usage:
    python3 -I tools/field-parcels/farmland_shading_audit.py --check
    python3 -I tools/field-parcels/farmland_shading_audit.py --selftest

Standard library only. Exit 0 when clean, 1 when a problem is found.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GamePresentation/Map3DFarmlandShadingSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/Map3DFarmlandShadingEngine.swift"
TESTS = ROOT / "Tests/GamePresentationTests/Map3DFarmlandShadingTests.swift"

ATTRIBUTION = (
    "Fields of The World, second edition (CC BY 4.0) Contains modified "
    "Copernicus Sentinel data (2025), Taylor Geospatial mosaics"
)

# The decision's table (§3), January first, written out again here so the
# Swift and the decision are compared, not the Swift with itself.
T, F, G, H, B, S = (
    "tilledFallow", "floodedTransplant", "growingGreen",
    "goldenHarvest", "flowerBloom", "storedWaterFallow",
)
EXPECTED_CALENDARS = {
    "westernPaddyCalendar": [T, F, F, G, G, H, F, F, G, G, H, T],
    "lanyangPaddyCalendar": [S, F, F, G, G, G, H, S, S, S, S, S],
    "eastTerraceCalendar": [B, F, F, G, G, H, F, G, G, H, T, T],
}
STAGES = [
    "floodedTransplant", "growingGreen", "goldenHarvest", "tilledFallow",
    "flowerBloom", "storedWaterFallow", "evergreenTea", "orchardCanopy",
]
WATER = {"floodedTransplant", "storedWaterFallow"}
DRY = {"goldenHarvest", "tilledFallow"}
ZONES = ["westernDoubleCropPlain", "lanyangSingleCropPlain", "eastRiftAndFoothillTerrace"]
CROPS = ["paddy", "tea", "orchard", "terrace"]

HEX_LITERAL = re.compile(r"\brgb(?:Color)?\(0x[0-9A-Fa-f]{6}\)")


def block(text: str, start: str) -> str:
    """The text from `start` to its matching closing brace."""
    at = text.find(start)
    if at < 0:
        return ""
    open_at = text.find("{", at)
    if open_at < 0:
        return ""
    depth, index = 0, open_at
    while index < len(text):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[open_at:index + 1]
        index += 1
    return text[open_at:]


def rgb_list(body: str) -> list[tuple[int, int, int]]:
    return [tuple(int(v) for v in m) for m in re.findall(r"FarmlandSRGB\((\d+), (\d+), (\d+)\)", body)]


def cases(body: str, value: str) -> dict[str, str]:
    """`case .a, .b: <value>` lines of a switch, by case name."""
    found: dict[str, str] = {}
    for names, rest in re.findall(r"case ([.\w, ]+?): (" + value + r")", body):
        for name in re.findall(r"\.(\w+)", names):
            found[name] = rest
    return found


class Contract:
    """The numbers read from the Swift spec."""

    def __init__(self, spec: str, engine: str):
        self.spec, self.engine = spec, engine
        self.calendars = {}
        for name in EXPECTED_CALENDARS:
            m = re.search(r"static let " + name + r": \[TaiwanFarmlandSeasonStage\] = \[(.*?)\]", spec, re.S)
            self.calendars[name] = re.findall(r"\.(\w+)", m.group(1)) if m else []
        self.tones = {}
        for name in ["flooded", "growing", "golden", "tilled", "tea", "orchard", "flower"]:
            m = re.search(r"static let " + name + r"Tones: \[FarmlandSRGB\] = \[(.*?)\n    \]", spec, re.S)
            self.tones[name] = rgb_list(m.group(1)) if m else []
        self.stage_tones = {k: v[:-len("Tones")] for k, v in cases(block(spec, "func tones("), r"\w+Tones").items()}
        self.bund = {k: rgb_list(v)[0] for k, v in cases(block(spec, "func bundSoil("), r"FarmlandSRGB\(\d+, \d+, \d+\)").items()}
        self.specular = {}
        for k, v in cases(block(spec, "func specular("), r"Specular\(base: \d+, step: \d+\)").items():
            base, step = re.findall(r"\d+", v)
            self.specular[k] = (int(base), int(step))
        m = re.search(r"static let seedSteps = \[(.*?)\]", spec)
        self.seed_steps = [int(v) for v in re.findall(r"-?\d+", m.group(1))] if m else []
        m = re.search(r"static let alphaPermilleByBand = \[(.*?)\]", spec)
        self.alpha = [int(v) for v in re.findall(r"\d+", m.group(1))] if m else []
        lighting = block(spec, "enum FarmlandLighting")
        self.luminance = {k: int(v) for k, v in cases(block(lighting, "var luminancePermille"), r"\d+").items()}
        self.lit_specular = {k: int(v) for k, v in cases(block(lighting, "var specularPermille"), r"\d+").items()}
        tea = block(spec, "func teaMonthStep(")
        self.tea_step = {}
        for months, step in re.findall(r"case ([\d., ]+): (-?\d+)", tea):
            if "..." in months:
                lo, hi = (int(v) for v in months.split("..."))
                for month in range(lo, hi + 1):
                    self.tea_step[month] = int(step)
            else:
                for month in re.findall(r"\d+", months):
                    self.tea_step[int(month)] = int(step)
        self.bund_base = {k: int(v) for k, v in cases(block(spec, "func bundBaseCentimetres("), r"\d+").items()}
        self.bund_crop = {k: int(v) for k, v in cases(block(spec, "func bundCropCentimetres("), r"\d+").items()}
        self.clearance = {k: float(v) for k, v in cases(block(spec, "var clearanceMetres"), r"[\d.]+").items()}
        self.numbers = {k: v.replace("_", "") for k, v in re.findall(r"static let (\w+) = ([\d_.]+)\b", spec)}
        m = re.search(r'static let requiredAttribution =\s*"(.*?)"', spec, re.S)
        self.attribution = m.group(1) if m else ""
        m = re.search(r"static let westernWinterFlowerSeedModulus = (\d+)", spec)
        self.flower_modulus = int(m.group(1)) if m else 0

    def number(self, name: str) -> float:
        return float(self.numbers.get(name, "nan"))

    def range_of(self, name: str) -> tuple[int, int]:
        m = re.search(r"static let " + name + r" = (\d+)\.\.\.(\d+)", self.spec)
        return (int(m.group(1)), int(m.group(2))) if m else (0, -1)

    # The engine, again.

    def stage(self, zone: str, crop: str, month: int, seed: int) -> str:
        if crop == "tea":
            return "evergreenTea"
        if crop == "orchard":
            return "orchardCanopy"
        name = {
            "westernDoubleCropPlain": "westernPaddyCalendar",
            "lanyangSingleCropPlain": "lanyangPaddyCalendar",
            "eastRiftAndFoothillTerrace": "eastTerraceCalendar",
        }[zone]
        found = self.calendars[name][month - 1]
        if found == "tilledFallow" and zone == "westernDoubleCropPlain" and self.flower_modulus and seed % self.flower_modulus == 0:
            return "flowerBloom"
        return found

    def fill(self, stage: str, seed: int, month: int) -> tuple[int, int, int]:
        tone = self.tones[self.stage_tones[stage]][seed & 3]
        step = self.seed_steps[seed >> 2]
        if stage == "evergreenTea":
            step += self.tea_step.get(month, 0)
        return tuple(min(max(c + step, 0), 255) for c in tone)

    def water(self, stage: str, seed: int) -> int:
        base, step = self.specular[stage]
        return base + (seed & 3) * step

    def bund_width(self, zone: str, crop: str, area: int) -> int:
        width = self.bund_base[zone] + self.bund_crop[crop]
        if area < self.number("smallParcelSquareMetres"):
            width -= 10
        elif area >= self.number("largeParcelSquareMetres"):
            width += 20
        elif area >= self.number("mediumParcelSquareMetres"):
            width += 10
        lo, hi = self.range_of("bundWidthRange")
        return min(max(width, lo), hi)


def luma(c: tuple[int, int, int]) -> int:
    return (2126 * c[0] + 7152 * c[1] + 722 * c[2]) // 2550


def scaled(c: tuple[int, int, int], permille: int) -> tuple[int, int, int]:
    return tuple((v * permille + 500) // 1000 for v in c)


def audit(spec: str, engine: str, tests: str) -> list[str]:
    problems: list[str] = []
    c = Contract(spec, engine)

    # Decision 891: no loose hexadecimal colour.
    for name, text in [("spec", spec), ("engine", engine), ("tests", tests)]:
        if HEX_LITERAL.search(text):
            problems.append(f"{name}: a hexadecimal colour literal (decision 891)")

    if 'specID = "TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC"' not in spec:
        problems.append("specID is not TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC")
    if c.attribution != ATTRIBUTION:
        problems.append(f"attribution is not the CC BY 4.0 credit word for word: {c.attribution!r}")

    for name, ranges in [("colorSeedRange", (0, 15)), ("confidenceBandRange", (0, 3)),
                         ("cropHintRange", (0, 15)), ("monthRange", (1, 12))]:
        if c.range_of(name) != ranges:
            problems.append(f"{name} is {c.range_of(name)}, fields/1 says {ranges}")

    for name, expected in EXPECTED_CALENDARS.items():
        if c.calendars[name] != expected:
            problems.append(f"{name} differs from the decision: {c.calendars[name]}")
    if c.flower_modulus != 4:
        problems.append(f"westernWinterFlowerSeedModulus is {c.flower_modulus}, not 4")

    # Palettes.
    main = [t for name in ["flooded", "growing", "golden", "tilled"] for t in c.tones[name]]
    slots = [t for name in ["tea", "orchard", "flower"] for t in c.tones[name]]
    for name, tones in c.tones.items():
        if len(tones) != 4 or len(set(tones)) != 4:
            problems.append(f"{name}Tones: not four distinct tones")
    if len(set(main)) != 16:
        problems.append("the four seasons' tones are not 16 distinct colours")
    if set(main) & set(slots):
        problems.append("a crop slot repeats a season's tone")
    for tone in main + slots:
        if max(tone) - min(tone) > 112:
            problems.append(f"{tone}: too saturated (spread {max(tone) - min(tone)} > 112)")
        if not 550 <= luma(tone) <= 920:
            problems.append(f"{tone}: luma {luma(tone)} outside 550..920")
    if sorted(c.stage_tones) != sorted(STAGES):
        problems.append(f"tones(_:) does not cover every stage: {sorted(c.stage_tones)}")
    if sorted(c.bund) != sorted(STAGES) or sorted(c.specular) != sorted(STAGES):
        problems.append("bundSoil(_:) or specular(_:) does not cover every stage")
    if len(c.seed_steps) != 4 or len(set(c.seed_steps)) != 4:
        problems.append(f"seedSteps is not four distinct steps: {c.seed_steps}")
    if problems:
        return problems

    lo_w, hi_w = c.range_of("waterMirrorSpecular")
    lo_d, hi_d = c.range_of("drySpecular")
    if (lo_w, hi_w) != (550, 780) or (lo_d, hi_d) != (40, 120):
        problems.append("waterMirrorSpecular or drySpecular moved from 550...780 and 40...120")
    ceiling = int(c.number("nightLuminanceCeilingPermille"))
    if ceiling > 180:
        problems.append(f"nightLuminanceCeilingPermille {ceiling} > 180")
    if c.luminance.get("night", 1000) > min(ceiling, 180):
        problems.append(f"night luminance {c.luminance.get('night')} glows (> {min(ceiling, 180)})")
    order = [c.luminance.get(k, -1) for k in ["day", "overcastRain", "dusk", "night"]]
    if order != sorted(order, reverse=True) or order[0] != 1000:
        problems.append(f"lighting does not dim from day to night: {order}")
    if any(not 0 <= v <= 1000 for v in c.lit_specular.values()) or len(c.lit_specular) != 4:
        problems.append("lighting specularPermille out of 0...1000")

    for stage in STAGES:
        waters = [c.water(stage, seed) for seed in range(16)]
        if stage in WATER and not all(lo_w <= v <= hi_w for v in waters):
            problems.append(f"{stage}: shine {min(waters)}..{max(waters)} outside {lo_w}..{hi_w}")
        if stage in DRY and not all(lo_d <= v <= hi_d for v in waters):
            problems.append(f"{stage}: shine {min(waters)}..{max(waters)} outside {lo_d}..{hi_d}")
        if not all(0 <= v <= 1000 for v in waters):
            problems.append(f"{stage}: shine outside 0..1000")
        for month in range(1, 13):
            fills = [c.fill(stage, seed, month) for seed in range(16)]
            if len(set(fills)) != 16:
                problems.append(f"{stage} month {month}: the 16 seeds do not all differ")
            if any(fills[s] == fills[s + 1] for s in range(15)):
                problems.append(f"{stage} month {month}: next seeds share a colour")
            for fill in fills:
                gap = luma(fill) - luma(c.bund[stage])
                if gap < 60:
                    problems.append(f"{stage} {fill}: bund {c.bund[stage]} only {gap} darker (< 60)")
                    break
                night = luma(scaled(fill, c.luminance["night"]))
                if night > 180:
                    problems.append(f"{stage} {fill}: night luma {night} > 180")
                    break

    # Wet months shine more than harvest months, region by region.
    for zone in ZONES:
        stages = [c.stage(zone, "paddy", m, 3) for m in range(1, 13)]
        wet = [c.water(s, 3) for s in stages if s in WATER]
        dry = [c.water(s, 3) for s in stages if s == "goldenHarvest"]
        if not wet or not dry or min(wet) <= max(dry):
            problems.append(f"{zone}: flooded months do not outshine the harvest")

    lo, hi = c.range_of("bundWidthRange")
    if (lo, hi) != (120, 180):
        problems.append(f"bundWidthRange is {lo}...{hi}, not 120...180")
    for zone in ZONES:
        for crop in CROPS:
            for area in (100, 1_499, 1_500, 5_999, 6_000, 19_999, 20_000, 500_000):
                width = c.bund_width(zone, crop, area)
                if not 120 <= width <= 180:
                    problems.append(f"{zone} {crop} {area} m2: bund {width} cm outside 120..180")
    if c.alpha != sorted(c.alpha) or len(set(c.alpha)) != 4 or c.alpha[-1] != 1000 or c.alpha[0] <= 0:
        problems.append(f"alphaPermilleByBand does not rise to 1000: {c.alpha}")

    if c.clearance.get("elevatedViaduct", 0) < 6.0:
        problems.append("viaduct clearance under 6.0 m")
    if c.clearance.get("groundLine", 0) < 8.0 or c.clearance.get("embankment", 0) < 8.0:
        problems.append("ground line or embankment clearance under 8.0 m")
    if c.number("maxVerticesPerParcel") != 64:
        problems.append("maxVerticesPerParcel is not 64")
    if c.number("chunkSideMetres") != 512:
        problems.append("chunkSideMetres is not 512")
    budget = c.number("maxTrianglesPerChunk")
    if not budget >= 3 * 64 - 2:
        problems.append("maxTrianglesPerChunk cannot hold one parcel of 64 points")

    # The engine's rules the Python mirror assumes.
    for needle in ["seed & 3", "seed >> 2", "colorSeed & 3", "confidenceBand < pb.confidenceBand",
                   "maxVerticesPerParcel", "drawsParcel", "Map3DPalette.farm"]:
        if needle not in engine:
            problems.append(f"engine: `{needle}` not found; update the audit with the engine")
    return problems


def selftest() -> int:
    spec, engine, tests = SPEC.read_text(), ENGINE.read_text(), TESTS.read_text()
    clean = audit(spec, engine, tests)
    assert clean == [], clean
    breaks = [
        ("a hex colour", lambda s: s + "\nlet x = Map3DColor.rgb(0xABCDEF)\n", "hexadecimal"),
        ("credit cut", lambda s: s.replace("Taylor Geospatial mosaics", "Taylor mosaics"), "attribution"),
        ("western June not harvest", lambda s: s.replace(
            ".growingGreen, .goldenHarvest, .floodedTransplant, .floodedTransplant,",
            ".growingGreen, .growingGreen, .floodedTransplant, .floodedTransplant,"), "westernPaddyCalendar"),
        ("night glows", lambda s: s.replace("case .night: 160", "case .night: 400"), "night"),
        ("flooded too dull", lambda s: s.replace("Specular(base: 640, step: 40)", "Specular(base: 300, step: 40)"), "floodedTransplant"),
        ("harvest shines", lambda s: s.replace("Specular(base: 60, step: 15)", "Specular(base: 400, step: 15)"), "goldenHarvest"),
        ("viaduct too close", lambda s: s.replace("case .elevatedViaduct: 6.0", "case .elevatedViaduct: 4.0"), "viaduct"),
        ("vertex cap", lambda s: s.replace("maxVerticesPerParcel = 64", "maxVerticesPerParcel = 96"), "maxVertices"),
        ("garish tone", lambda s: s.replace("FarmlandSRGB(236, 220, 128)", "FarmlandSRGB(250, 220, 40)"), "saturated"),
        ("two equal tones", lambda s: s.replace("FarmlandSRGB(166, 204, 214)", "FarmlandSRGB(176, 212, 220)"), "distinct"),
        ("pale bund", lambda s: s.replace("case .tilledFallow: FarmlandSRGB(156, 136, 108)",
                                          "case .tilledFallow: FarmlandSRGB(200, 180, 150)"), "bund"),
        ("alpha falls", lambda s: s.replace("[550, 700, 850, 1000]", "[1000, 850, 700, 550]"), "alpha"),
        ("seed range", lambda s: s.replace("colorSeedRange = 0...15", "colorSeedRange = 0...7"), "colorSeedRange"),
    ]
    for name, mutate, expected in breaks:
        broken = mutate(spec)
        assert broken != spec, f"{name}: the mutation did not apply"
        found = audit(broken, engine, tests)
        assert any(expected in p for p in found), f"{name}: expected a problem with {expected!r}, got {found}"
    found = audit(spec, engine.replace("seed >> 2", "seed / 4"), tests)
    assert any("seed >> 2" in p for p in found), found
    found = audit(spec, engine, tests + "\nlet y = rgb(0x123456)\n")
    assert any("tests" in p for p in found), found
    print(f"selftest: clean contract 0 problems; {len(breaks) + 2} broken copies all caught")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="audit the Swift contract")
    mode.add_argument("--selftest", action="store_true", help="prove the audit catches broken copies")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    problems = audit(SPEC.read_text(), ENGINE.read_text(), TESTS.read_text())
    for problem in problems:
        print(f"- {problem}")
    print(f"TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC: {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
