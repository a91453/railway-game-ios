#!/usr/bin/env python3
"""Decision 1516 (MAP3D-WEATHER-ATMOSPHERE-LIGHTING-SPEC): checks the 3D
map's weather, time-of-day and season lighting table.

Reads Sources/GamePresentation/Map3DWeatherAtmosphereSpec.swift (the
tables, line by line), Sources/GamePresentation/Map3DWeatherAtmosphereEngine.swift
(that it has the functions and uses no floating point) and
docs/decisions/1516.md, then recomputes the sixteen standard cases with the
same integer formulas (floor division as Swift's floorDiv) and compares
every line word for word with the Swift literals and the decision.

Python 3 standard library only:
    python3 -I tools/map3d-preview/weather_atmosphere_lighting_audit.py --check
    python3 -I tools/map3d-preview/weather_atmosphere_lighting_audit.py --selftest
    python3 -I tools/map3d-preview/weather_atmosphere_lighting_audit.py --pending
    python3 -I tools/map3d-preview/weather_atmosphere_lighting_audit.py --cases
"""
import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/Map3DWeatherAtmosphereSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DWeatherAtmosphereEngine.swift"
TESTS = "Tests/GamePresentationTests/Map3DWeatherAtmosphereTests.swift"
DECISION = "docs/decisions/1516.md"
HEADING = ("### 1516. Map3D 四季日夜晴雨霧氣大氣光照預設與能見度色彩護欄契約"
           "（MAP3D-WEATHER-ATMOSPHERE-LIGHTING-SPEC）")

WEATHERS = ["clear", "partlyCloudy", "overcast", "lightRain", "heavyRain", "morningMist"]
ANCHORS = ["dawn", "noon", "dusk", "night"]
SEASONS = ["spring", "summer", "autumn", "winter"]
TIERS = ["gb4", "gb6", "gb8", "gb12Plus"]
WET = {"lightRain", "heavyRain"}

# The values the decision specifies (not game defaults).
SPECIFIED = {
    "minutesPerDay": 1440,
    "minimumColorTemperatureK": 2600,
    "maximumColorTemperatureK": 6800,
    "maximumSunIntensityPermille": 1000,
    "minimumAmbientPermille": 180,
    "maximumAmbientPermille": 750,
    "minimumFogStartMeters": 180,
    "minimumFogGapMeters": 400,
    "maxFogOpacityCeilingPermille": 780,
    "nearCheckDistanceMeters": 400,
    "minimumContrastLumaSteps": 18,
    "lumaWeightRed": 2126,
    "lumaWeightGreen": 7152,
    "lumaWeightBlue": 722,
    "lumaWeightTotal": 10000,
    "maximumSeasonShiftMinutes": 90,
}
SPECIFIED_ANCHORS = {"dawn": 330, "noon": 720, "dusk": 1080, "night": 1350}
SPECIFIED_SHIFTS = {"spring": (0, 0), "summer": (-45, 45), "autumn": (0, 0), "winter": (45, -45)}
SHADOW_SIZES = {1024, 2048, 4096}
REQUIRED_CONSTANTS = list(SPECIFIED) + [
    "exposureCeilingPermille", "displayLumaFloor", "displayLumaCeiling", "fogChromaCeiling",
    "maximumFogDistancePermille", "snowParticlePermille", "particleCostDivisor", "reflectionCostUnits",
]
ENGINE_FUNCTIONS = [
    "func floorDiv(", "func lerp(", "func luma(", "func segment(", "func sample(",
    "func validate(sample:", "func validate(preset:", "func fogFactorPermille(", "func blend(",
    "func contrast(", "func budget(", "func format(", "func validateRegistry(",
]
# Words no file of this decision may hold, kept as hex so this file holds none.
FORBIDDEN_HEX = [
    "40636c61756465", "2f55736572732f", "636869656e6c696e796568",
    "7261696c7761792d6173736574732d70726976617465", "7261696c7761792d7265666572656e63652d70726976617465",
    "647565742d756c747261", "53776966745261696c4d6163", "7570646174652f",
    "7265666572656e63655f736e617073686f74", "7261696c2d7265666572656e6365",
    "736974655f617263686976655f636c65616e",
]
FORBIDDEN = [bytes.fromhex(h).decode() for h in FORBIDDEN_HEX]

NUM = r"(-?[\d_]+)"


def to_int(text):
    return int(text.replace("_", ""))


# ---------------------------------------------------------------- parsing


def array_block(src, name):
    m = re.search(r"static let " + name + r": \[[\w]+\] = \[\n(.*?)\n    \]\n", src, re.S)
    return m.group(1) if m else ""


def parse_spec(src):
    spec = {"problems": []}
    consts = {}
    for m in re.finditer(r"public static let (\w+) = " + NUM + r"\n", src):
        consts[m.group(1)] = to_int(m.group(2))
    spec["consts"] = consts

    def enum_cases(name):
        m = re.search(r"public enum " + name + r": [^{]*\{\n(.*?)\n\}", src, re.S)
        return re.findall(r"^    case (\w+)$", m.group(1), re.M) if m else []

    spec["enums"] = {
        "weather": enum_cases("Map3DWeatherAtmosphereKind"),
        "anchor": enum_cases("Map3DWeatherAtmosphereAnchor"),
        "season": enum_cases("Map3DWeatherAtmosphereSeason"),
        "tier": enum_cases("Map3DWeatherAtmosphereDeviceTier"),
    }
    spec["anchors"] = [
        (m.group(1), to_int(m.group(2)))
        for m in re.finditer(r"\.init\(anchor: \.(\w+), minuteOfDay: " + NUM + r"\)", array_block(src, "anchorTimes"))
    ]
    spec["presets"] = [
        {
            "weather": m.group(1), "anchor": m.group(2), "K": to_int(m.group(3)), "sun": to_int(m.group(4)),
            "amb": to_int(m.group(5)), "sky": int(m.group(6), 16), "fog": int(m.group(7), 16),
            "fs": to_int(m.group(8)), "fe": to_int(m.group(9)),
        }
        for m in re.finditer(
            r"\.init\(weather: \.(\w+), anchor: \.(\w+), colorTemperatureK: " + NUM
            + r", sunIntensityPermille: " + NUM + r", ambientIntensityPermille: " + NUM
            + r", skyTintRGB: 0x([0-9A-Fa-f]+), fogColorRGB: 0x([0-9A-Fa-f]+), fogStartMeters: " + NUM
            + r", fogEndMeters: " + NUM + r"\),",
            array_block(src, "presets"),
        )
    ]
    spec["weatherProfiles"] = [
        {"weather": m.group(1), "maxFog": to_int(m.group(2)), "demand": to_int(m.group(3))}
        for m in re.finditer(
            r"\.init\(weather: \.(\w+), maxFogOpacityPermille: " + NUM + r", precipitationDemand: " + NUM + r"\),",
            array_block(src, "weatherProfiles"),
        )
    ]
    spec["seasonProfiles"] = [
        {"season": m.group(1), "dawn": to_int(m.group(2)), "dusk": to_int(m.group(3)), "dK": to_int(m.group(4)),
         "sun": to_int(m.group(5)), "fog": to_int(m.group(6))}
        for m in re.finditer(
            r"\.init\(season: \.(\w+), dawnShiftMinutes: " + NUM + r", duskShiftMinutes: " + NUM
            + r", colorTemperatureShiftK: " + NUM + r", sunIntensityPermille: " + NUM
            + r", fogDistancePermille: " + NUM + r"\),",
            array_block(src, "seasonProfiles"),
        )
    ]
    spec["budgets"] = [
        {"tier": m.group(1), "cap": to_int(m.group(2)), "shadow": to_int(m.group(3)), "degraded": to_int(m.group(4)),
         "reflLight": m.group(5) == "true", "reflHeavy": m.group(6) == "true", "budget": to_int(m.group(7))}
        for m in re.finditer(
            r"\.init\(tier: \.(\w+), particleCap: " + NUM + r", shadowMapSize: " + NUM
            + r", degradedShadowMapSize: " + NUM + r", reflectionInLightRain: (true|false), "
            r"reflectionInHeavyRain: (true|false), frameBudgetUnits: " + NUM + r"\),",
            array_block(src, "deviceBudgets"),
        )
    ]
    spec["shadowCosts"] = {
        to_int(m.group(1)): to_int(m.group(2))
        for m in re.finditer(r"\.init\(size: " + NUM + r", costUnits: " + NUM + r"\),", array_block(src, "shadowCosts"))
    }
    cases = []
    block = array_block(src, "cases")
    for line in block.splitlines():
        line = line.strip()
        if not line:
            continue
        m = re.fullmatch(r'\.sample\("(\w+)", \.(\w+), \.(\w+), minute: ' + NUM + r', expected: "(.*)"\),', line)
        if m:
            cases.append({"id": m.group(1), "kind": "sample", "weather": m.group(2), "season": m.group(3),
                          "minute": to_int(m.group(4)), "expected": m.group(5)})
            continue
        m = re.fullmatch(r'\.contrast\("(\w+)", \.(\w+), \.(\w+), minute: ' + NUM
                         + r', rgb: 0x([0-9A-Fa-f]+), distance: ' + NUM + r', expected: "(.*)"\),', line)
        if m:
            cases.append({"id": m.group(1), "kind": "contrast", "weather": m.group(2), "season": m.group(3),
                          "minute": to_int(m.group(4)), "rgb": int(m.group(5), 16), "distance": to_int(m.group(6)),
                          "expected": m.group(7)})
            continue
        m = re.fullmatch(r'\.budget\("(\w+)", \.(\w+), \.(\w+), snow: (true|false), expected: "(.*)"\),', line)
        if m:
            cases.append({"id": m.group(1), "kind": "budget", "tier": m.group(2), "weather": m.group(3),
                          "snow": m.group(4) == "true", "expected": m.group(5)})
            continue
        m = re.fullmatch(r'\.reject\("(\w+)", \.(\w+), \.(\w+), field: "(\w+)", value: ' + NUM
                         + r', expected: "(.*)"\),', line)
        if m:
            cases.append({"id": m.group(1), "kind": "reject", "weather": m.group(2), "anchor": m.group(3),
                          "field": m.group(4), "value": to_int(m.group(5)), "expected": m.group(6)})
            continue
        spec["problems"].append("unparsedCaseLine:" + line[:40])
    spec["cases"] = cases
    spec["scenarios"] = [
        {"id": m.group(1), "title": m.group(2), "region": m.group(3),
         "caseIDs": re.findall(r'"(\w+)"', m.group(4)), "verdicts": re.findall(r'"(\w+)"', m.group(5))}
        for m in re.finditer(
            r'\.init\(id: "(\w+)", title: "([^"]*)", region: "([^"]*)", caseIDs: \[([^\]]*)\], '
            r'expectedVerdicts: \[([^\]]*)\]\),',
            array_block(src, "scenarios"),
        )
    ]
    spec["provenance"] = [
        {"key": m.group(1), "kind": m.group(2), "note": m.group(3)}
        for m in re.finditer(r'\.init\(key: "([\w-]+)", kind: \.(\w+), note: "([^"]*)"\),', array_block(src, "provenance"))
    ]
    return spec


# ---------------------------------------------------------------- engine


def clamp(v, lo, hi):
    return min(max(v, lo), hi)


def lerp(a, b, e, s):
    return a + ((b - a) * e) // s


def ch(c):
    return (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF


def rgb(r, g, b):
    return (clamp(r, 0, 255) << 16) | (clamp(g, 0, 255) << 8) | clamp(b, 0, 255)


def lerp_rgb(a, b, e, s):
    (ar, ag, ab), (br, bg, bb) = ch(a), ch(b)
    return rgb(lerp(ar, br, e, s), lerp(ag, bg, e, s), lerp(ab, bb, e, s))


class Engine:
    def __init__(self, spec):
        self.spec = spec
        self.c = spec["consts"]

    def luma(self, color):
        r, g, b = ch(color)
        c = self.c
        return (c["lumaWeightRed"] * r + c["lumaWeightGreen"] * g + c["lumaWeightBlue"] * b) // c["lumaWeightTotal"]

    @staticmethod
    def chroma(color):
        r, g, b = ch(color)
        return max(r, g, b) - min(r, g, b)

    def preset(self, weather, anchor):
        for p in self.spec["presets"]:
            if p["weather"] == weather and p["anchor"] == anchor:
                return p
        return None

    def season(self, season):
        return next((p for p in self.spec["seasonProfiles"] if p["season"] == season), None)

    def weather(self, weather):
        return next((p for p in self.spec["weatherProfiles"] if p["weather"] == weather), None)

    def anchor_times(self, season):
        prof = self.season(season)
        out = []
        for anchor, minute in self.spec["anchors"]:
            if anchor == "dawn" and prof:
                minute += prof["dawn"]
            if anchor == "dusk" and prof:
                minute += prof["dusk"]
            out.append((anchor, minute))
        return out

    def segment(self, minute, season):
        day = self.c["minutesPerDay"]
        times = self.anchor_times(season)
        if len(times) < 2:
            return None
        m = minute % day
        for i in range(len(times) - 1):
            if times[i][1] <= m < times[i + 1][1]:
                return times[i][0], times[i + 1][0], m - times[i][1], times[i + 1][1] - times[i][1]
        last, first = times[-1], times[0]
        elapsed = m - last[1] if m >= last[1] else m + day - last[1]
        return last[0], first[0], elapsed, first[1] + day - last[1]

    def sample(self, weather, season, minute):
        seg = self.segment(minute, season)
        if seg is None or seg[3] <= 0:
            return None
        frm, to, e, s = seg
        a, b = self.preset(weather, frm), self.preset(weather, to)
        clim, prof = self.season(season), self.weather(weather)
        if not (a and b and clim and prof):
            return None
        c = self.c
        kelvin = lerp(a["K"], b["K"], e, s)
        return {
            "weather": weather, "season": season, "minute": minute % c["minutesPerDay"],
            "from": frm, "to": to, "e": e, "s": s,
            "K": clamp(kelvin + clim["dK"], c["minimumColorTemperatureK"], c["maximumColorTemperatureK"]),
            "sun": (lerp(a["sun"], b["sun"], e, s) * clim["sun"]) // 1000,
            "amb": lerp(a["amb"], b["amb"], e, s),
            "sky": lerp_rgb(a["sky"], b["sky"], e, s),
            "fog": lerp_rgb(a["fog"], b["fog"], e, s),
            "fs": (lerp(a["fs"], b["fs"], e, s) * clim["fog"]) // 1000,
            "fe": (lerp(a["fe"], b["fe"], e, s) * clim["fog"]) // 1000,
            "maxFog": prof["maxFog"],
        }

    def validate_sample(self, smp):
        c, out = self.c, []
        if not c["minimumColorTemperatureK"] <= smp["K"] <= c["maximumColorTemperatureK"]:
            out.append("colorTemperatureOutOfRange")
        if not 0 <= smp["sun"] <= c["maximumSunIntensityPermille"]:
            out.append("sunIntensityOutOfRange")
        if smp["amb"] < c["minimumAmbientPermille"]:
            out.append("ambientBelowMinimum")
        if smp["amb"] > c["maximumAmbientPermille"]:
            out.append("ambientAboveMaximum")
        if smp["sun"] + smp["amb"] > c["exposureCeilingPermille"]:
            out.append("exposureAboveCeiling")
        if smp["fs"] < c["minimumFogStartMeters"]:
            out.append("fogStartBelowMinimum")
        if smp["fe"] - smp["fs"] < c["minimumFogGapMeters"]:
            out.append("fogGapBelowMinimum")
        if not 0 <= smp["maxFog"] <= c["maxFogOpacityCeilingPermille"]:
            out.append("maxFogOpacityAboveCeiling")
        return out

    def validate_preset(self, p):
        c, out = self.c, []
        if not c["minimumColorTemperatureK"] <= p["K"] <= c["maximumColorTemperatureK"]:
            out.append("colorTemperatureOutOfRange")
        if not 0 <= p["sun"] <= c["maximumSunIntensityPermille"]:
            out.append("sunIntensityOutOfRange")
        if p["amb"] < c["minimumAmbientPermille"]:
            out.append("ambientBelowMinimum")
        if p["amb"] > c["maximumAmbientPermille"]:
            out.append("ambientAboveMaximum")
        if p["sun"] + p["amb"] > c["exposureCeilingPermille"]:
            out.append("exposureAboveCeiling")
        if p["fs"] < c["minimumFogStartMeters"]:
            out.append("fogStartBelowMinimum")
        if p["fe"] - p["fs"] < c["minimumFogGapMeters"]:
            out.append("fogGapBelowMinimum")
        if not (0 <= p["sky"] <= 0xFFFFFF and 0 <= p["fog"] <= 0xFFFFFF):
            out.append("rgbOutOfRange")
            return out
        band = range(c["displayLumaFloor"], c["displayLumaCeiling"] + 1)
        if self.luma(p["sky"]) not in band:
            out.append("skyLumaOutOfBand")
        if self.luma(p["fog"]) not in band:
            out.append("fogLumaOutOfBand")
        if self.chroma(p["fog"]) > c["fogChromaCeiling"]:
            out.append("fogChromaAboveCeiling")
        return out

    def fog_factor(self, d, fs, fe, mx):
        return clamp(((d - fs) * 1000) // max(fe - fs, 1), 0, mx)

    @staticmethod
    def blend(color, fog, f):
        def mix(a, g):
            return (a * (1000 - f) + g * f + 500) // 1000
        (r, g, b), (fr, fg, fb) = ch(color), ch(fog)
        return rgb(mix(r, fr), mix(g, fg), mix(b, fb))

    def contrast(self, color, d, smp):
        f = self.fog_factor(d, smp["fs"], smp["fe"], smp["maxFog"])
        shown = self.blend(color, smp["fog"], f)
        ls, lf = self.luma(shown), self.luma(smp["fog"])
        con = abs(ls - lf)
        th = self.c["minimumContrastLumaSteps"]
        rep = {"d": d, "src": color, "f": f, "shown": shown, "ls": ls, "lf": lf, "contrast": con}
        if con >= th:
            rep.update(verdict="ok", lift=0, lifted=shown, liftedContrast=con)
            return rep
        darken = ls < lf or (ls == lf and lf >= 128)
        steps = (th - con) * (-1 if darken else 1)
        r, g, b = ch(shown)
        lifted = rgb(r + steps, g + steps, b + steps)
        lc = abs(self.luma(lifted) - lf)
        rep.update(verdict="liftRequired" if lc >= th else "liftSaturated", lift=steps, lifted=lifted, liftedContrast=lc)
        return rep

    def budget(self, tier, weather, snow):
        dev = next((b for b in self.spec["budgets"] if b["tier"] == tier), None)
        prof = self.weather(weather)
        if not dev or not prof:
            return None
        c = self.c
        wet = prof["demand"] > 0
        demand = (prof["demand"] * c["snowParticlePermille"]) // 1000 if snow else prof["demand"]
        particles = min(demand, dev["cap"])
        if weather == "lightRain":
            refl = (not snow) and dev["reflLight"]
        elif weather == "heavyRain":
            refl = (not snow) and dev["reflHeavy"]
        else:
            refl = False
        shadow = dev["degraded"] if wet else dev["shadow"]
        if shadow not in self.spec["shadowCosts"]:
            return None
        cost = particles // c["particleCostDivisor"] + (c["reflectionCostUnits"] if refl else 0) + self.spec["shadowCosts"][shadow]
        lost = wet and not snow and not refl
        if cost > dev["budget"]:
            verdict = "overBudget"
        elif particles < demand or lost or shadow < dev["shadow"]:
            verdict = "degraded"
        else:
            verdict = "full"
        return {"tier": tier, "weather": weather, "snow": snow, "demand": demand, "particles": particles,
                "refl": refl, "shadow": shadow, "cost": cost, "budget": dev["budget"], "verdict": verdict}

    @staticmethod
    def hhmm(minute):
        m = minute % 1440
        return "%02d:%02d" % (m // 60, m % 60)

    @staticmethod
    def hex(color):
        return "#%06X" % (color & 0xFFFFFF)

    def format(self, case):
        head = case["id"] + " " + case["kind"] + " "
        kind = case["kind"]
        if kind == "sample":
            s = self.sample(case["weather"], case["season"], case["minute"])
            if s is None:
                return head + "unavailable"
            probs = self.validate_sample(s)
            return (head + "%s/%s@%s seg=%s>%s+%d/%d K=%d sun=%d amb=%d sky=%s fog=%s fogRange=%d..%d maxFog=%d verdict=%s" % (
                s["weather"], s["season"], self.hhmm(s["minute"]), s["from"], s["to"], s["e"], s["s"], s["K"], s["sun"],
                s["amb"], self.hex(s["sky"]), self.hex(s["fog"]), s["fs"], s["fe"], s["maxFog"],
                "ok" if not probs else "guard:" + ",".join(probs)))
        if kind == "contrast":
            s = self.sample(case["weather"], case["season"], case["minute"])
            if s is None:
                return head + "unavailable"
            r = self.contrast(case["rgb"], case["distance"], s)
            line = head + "%s/%s@%s d=%d src=%s fogF=%d shown=%s luma=%d/%d contrast=%d verdict=%s" % (
                s["weather"], s["season"], self.hhmm(s["minute"]), r["d"], self.hex(r["src"]), r["f"],
                self.hex(r["shown"]), r["ls"], r["lf"], r["contrast"], r["verdict"])
            if r["verdict"] != "ok":
                line += " lift=%d lifted=%s liftedContrast=%d" % (r["lift"], self.hex(r["lifted"]), r["liftedContrast"])
            return line
        if kind == "budget":
            d = self.budget(case["tier"], case["weather"], case["snow"])
            if d is None:
                return head + "unavailable"
            return head + "%s/%s snow=%d demand=%d particles=%d reflection=%d shadow=%d cost=%d/%d verdict=%s" % (
                d["tier"], d["weather"], 1 if d["snow"] else 0, d["demand"], d["particles"], 1 if d["refl"] else 0,
                d["shadow"], d["cost"], d["budget"], d["verdict"])
        cell = self.preset(case["weather"], case["anchor"])
        field_map = {"colorTemperatureK": "K", "sunIntensityPermille": "sun", "ambientIntensityPermille": "amb",
                     "skyTintRGB": "sky", "fogColorRGB": "fog", "fogStartMeters": "fs", "fogEndMeters": "fe"}
        if cell is None or case["field"] not in field_map:
            return head + "unavailable"
        changed = dict(cell)
        changed[field_map[case["field"]]] = case["value"]
        probs = self.validate_preset(changed)
        return head + "%s/%s %s=%d" % (case["weather"], case["anchor"], case["field"], case["value"]) + (
            " verdict=accepted" if not probs else " verdict=rejected problems=" + ",".join(probs))


def verdict_of(line):
    m = re.search(r" verdict=(\S+)", line)
    return m.group(1) if m else ""


# ---------------------------------------------------------------- checks


def check(texts):
    problems = []
    spec_src, engine_src, doc = texts[SPEC], texts[ENGINE], texts[DECISION]
    spec = parse_spec(spec_src)
    problems += spec["problems"]
    c = spec["consts"]

    # Privacy: no forbidden word in any of the decision's files.
    for name, text in texts.items():
        for word in FORBIDDEN:
            if word in text:
                problems.append("forbiddenWord:%s" % name)
    # Imports and determinism.
    for name in (SPEC, ENGINE):
        imports = re.findall(r"^import (\w+)", texts[name], re.M)
        if imports != ["Foundation"]:
            problems.append("imports:%s" % name)
        if re.search(r"\b(Double|Float|CGFloat|Float32|Float64|SIMD\w*)\b", texts[name]):
            problems.append("floatingPoint:%s" % name)
    for fn in ENGINE_FUNCTIONS:
        if fn not in engine_src:
            problems.append("engineMissing:" + fn)
    for name in REQUIRED_CONSTANTS:
        if name not in c:
            problems.append("constantMissing:" + name)
    if problems and any(p.startswith("constantMissing") for p in problems):
        return problems
    for name, value in SPECIFIED.items():
        if c[name] != value:
            problems.append("specifiedConstant:" + name)
    if c["lumaWeightRed"] + c["lumaWeightGreen"] + c["lumaWeightBlue"] != c["lumaWeightTotal"]:
        problems.append("lumaWeightsSum")

    # Enums.
    expect_enums = {"weather": WEATHERS, "anchor": ANCHORS, "season": SEASONS, "tier": TIERS}
    for key, want in expect_enums.items():
        if spec["enums"][key] != want:
            problems.append("enum:" + key)

    # Anchors.
    if [a for a, _ in spec["anchors"]] != ANCHORS or dict(spec["anchors"]) != SPECIFIED_ANCHORS:
        problems.append("anchorMinutes")

    eng = Engine(spec)
    # Grid.
    for w in WEATHERS:
        for a in ANCHORS:
            cells = [p for p in spec["presets"] if p["weather"] == w and p["anchor"] == a]
            if not cells:
                problems.append("missingPreset:%s/%s" % (w, a))
            if len(cells) > 1:
                problems.append("duplicatePreset:%s/%s" % (w, a))
            for cell in cells:
                problems += ["preset:%s/%s:%s" % (w, a, p) for p in eng.validate_preset(cell)]
    if len(spec["presets"]) != 24:
        problems.append("presetCount")
    # Weathers.
    for w in WEATHERS:
        profs = [p for p in spec["weatherProfiles"] if p["weather"] == w]
        if len(profs) != 1:
            problems.append("weatherProfileCount:" + w)
            continue
        p = profs[0]
        if not 0 <= p["maxFog"] <= c["maxFogOpacityCeilingPermille"]:
            problems.append("maxFogOpacityAboveCeiling:" + w)
        if p["demand"] < 0 or (w in WET) != (p["demand"] > 0):
            problems.append("precipitationDemandInvalid:" + w)
    # Seasons.
    for s in SEASONS:
        profs = [p for p in spec["seasonProfiles"] if p["season"] == s]
        if len(profs) != 1:
            problems.append("seasonProfileCount:" + s)
            continue
        p = profs[0]
        if (p["dawn"], p["dusk"]) != SPECIFIED_SHIFTS[s]:
            problems.append("seasonShiftNotSpecified:" + s)
        if abs(p["dawn"]) > c["maximumSeasonShiftMinutes"] or abs(p["dusk"]) > c["maximumSeasonShiftMinutes"]:
            problems.append("seasonShiftTooLarge:" + s)
        if not 0 < p["sun"] <= 1000:
            problems.append("seasonSunInvalid:" + s)
        if not 1000 <= p["fog"] <= c["maximumFogDistancePermille"]:
            problems.append("seasonFogInvalid:" + s)
        shifted = [m for _, m in eng.anchor_times(s)]
        if any(x >= y for x, y in zip(shifted, shifted[1:])) or any(not 0 <= m < 1440 for m in shifted):
            problems.append("seasonAnchorsOutOfOrder:" + s)
    # Every minute of every weather and season, and no jumps (midnight too).
    if not problems:
        problems += day_guards(eng)
    # Devices.
    if set(spec["shadowCosts"]) != SHADOW_SIZES:
        problems.append("shadowSizesInvalid")
    prev = -1
    for t in TIERS:
        bs = [b for b in spec["budgets"] if b["tier"] == t]
        if len(bs) != 1:
            problems.append("deviceBudgetCount:" + t)
            continue
        b = bs[0]
        if b["shadow"] not in SHADOW_SIZES or b["degraded"] not in SHADOW_SIZES or b["degraded"] > b["shadow"]:
            problems.append("shadowMapInvalid:" + t)
        if b["cap"] < prev:
            problems.append("particleCapNotIncreasing:" + t)
        prev = b["cap"]
        if t == "gb4" and (b["reflLight"] or b["reflHeavy"]):
            problems.append("reflectionOnLowestTier")
        for w in WEATHERS:
            for snow in (False, True):
                d = eng.budget(t, w, snow)
                if d is None:
                    problems.append("budgetUnavailable:%s/%s" % (t, w))
                elif d["verdict"] == "overBudget":
                    problems.append("overBudget:%s/%s/%s" % (t, w, "snow" if snow else "rain"))
    if not 0 < c["snowParticlePermille"] <= 1000:
        problems.append("snowParticlePermille")
    # Cases: Swift literal == recomputed == decision.
    cases = spec["cases"]
    if len(cases) != 16:
        problems.append("caseCount")
    if len({x["id"] for x in cases}) != len(cases):
        problems.append("duplicateCaseID")
    doc_lines = set(doc_case_lines(doc))
    computed = {}
    for case in cases:
        line = eng.format(case)
        computed[case["id"]] = line
        if line != case["expected"]:
            problems.append("caseMismatch:" + case["id"])
        if case["expected"] not in doc_lines:
            problems.append("caseNotInDecision:" + case["id"])
    if len(doc_lines) != len(cases):
        problems.append("decisionCaseCount")
    # Scenarios.
    scen = spec["scenarios"]
    if len(scen) != 12:
        problems.append("scenarioCount")
    if len({s["id"] for s in scen}) != len(scen):
        problems.append("duplicateScenarioID")
    for s in scen:
        if not s["caseIDs"] or len(s["caseIDs"]) != len(s["verdicts"]):
            problems.append("scenarioShape:" + s["id"])
            continue
        for cid, want in zip(s["caseIDs"], s["verdicts"]):
            if cid not in computed:
                problems.append("scenarioUnknownCase:%s:%s" % (s["id"], cid))
            elif verdict_of(computed[cid]) != want:
                problems.append("scenarioVerdict:%s:%s" % (s["id"], cid))
        if s["title"] not in doc:
            problems.append("scenarioNotInDecision:" + s["id"])
    # Provenance and pending.
    prov = spec["provenance"]
    if len({p["key"] for p in prov}) != len(prov):
        problems.append("duplicateProvenanceKey")
    if any(p["kind"] not in ("exactMath", "specified", "gameDefault") for p in prov):
        problems.append("provenanceKind")
    pending = [p["key"] for p in prov if p["kind"] == "gameDefault"]
    if not pending:
        problems.append("noPendingGameDefaults")
    for w in WEATHERS:
        for prefix in ("fog-distance-", "sun-intensity-"):
            if prefix + w not in pending:
                problems.append("pendingMissing:" + prefix + w)
    for t in TIERS:
        if "particle-cap-" + t not in pending:
            problems.append("pendingMissing:particle-cap-" + t)
    for key in pending:
        if "`%s`" % key not in doc:
            problems.append("pendingNotInDecision:" + key)
    for p in prov:
        if p["kind"] == "exactMath" and "`%s`" % p["key"] not in doc:
            problems.append("exactMathNotInDecision:" + p["key"])
    # The decision's own form.
    if doc.splitlines()[0:1] != [HEADING]:
        problems.append("decisionHeading")
    for word in ("exactMath", "gameDefault", "舊版功能與外部專案查核", "Map3DLook", "Map3DPalette", "Map3DRain",
                 "1508", "241", "272", "370"):
        if word not in doc:
            problems.append("decisionMissing:" + word)
    # The tests name the engine and the registry.
    if TESTS in texts:
        for word in ("Map3DWeatherAtmosphereEngine", "Map3DWeatherAtmosphereRegistry", "docs/decisions/1516.md"):
            if word not in texts[TESTS]:
                problems.append("testsMissing:" + word)
    return problems


def day_guards(eng):
    problems = []
    for w in WEATHERS:
        for s in SEASONS:
            samples = [eng.sample(w, s, m) for m in range(1440)]
            if any(x is None for x in samples):
                return ["dayGuard:%s/%s:unavailable" % (w, s)]
            for m, smp in enumerate(samples):
                found = eng.validate_sample(smp)
                if found:
                    return ["dayGuard:%s/%s@%d:%s" % (w, s, m, ",".join(found))]
            # No jump: a minute's step is at most its segment's slope plus two.
            bounds = step_bounds(eng, w, s)
            for m in range(1440):
                a, b = samples[m], samples[(m + 1) % 1440]
                for key in ("K", "sun", "amb", "fs", "fe"):
                    if abs(b[key] - a[key]) > bounds[key]:
                        return ["jump:%s/%s@%d:%s" % (w, s, m, key)]
                for key in ("sky", "fog"):
                    for x, y in zip(ch(a[key]), ch(b[key])):
                        if abs(y - x) > bounds[key]:
                            return ["jump:%s/%s@%d:%s" % (w, s, m, key)]
    return problems


def step_bounds(eng, w, s):
    times = eng.anchor_times(s)
    anchors = [eng.sample(w, s, m) for _, m in times]
    spans = []
    for i in range(len(times)):
        nxt = (i + 1) % len(times)
        span = (times[nxt][1] - times[i][1]) % 1440
        spans.append((anchors[i], anchors[nxt], span))
    bounds = {}
    for key in ("K", "sun", "amb", "fs", "fe"):
        bounds[key] = max(-(-abs(b[key] - a[key]) // sp) for a, b, sp in spans) + 2
    for key in ("sky", "fog"):
        bounds[key] = max(-(-abs(y - x) // sp) for a, b, sp in spans for x, y in zip(ch(a[key]), ch(b[key]))) + 2
    return bounds


def doc_case_lines(doc):
    m = re.search(r"<!-- cases -->\n```text\n(.*?)\n```", doc, re.S)
    return m.group(1).splitlines() if m else []


def load():
    texts = {}
    for name in (SPEC, ENGINE, DECISION, TESTS, "tools/map3d-preview/weather_atmosphere_lighting_audit.py"):
        path = ROOT / name
        if path.exists():
            texts[name] = path.read_text(encoding="utf-8")
    return texts


# ---------------------------------------------------------------- selftest


def mutations():
    """Each tampering, as (name, file, function of its text); every one must be caught."""
    def sub(pattern, repl, count=1):
        return lambda t: re.sub(pattern, repl, t, count=count)

    clear_noon = r"(weather: \.clear, anchor: \.noon, colorTemperatureK: )5_600"
    return [
        ("ambient below 180", SPEC, sub(r"ambientIntensityPermille: 180, skyTintRGB: 0x1A1F28", "ambientIntensityPermille: 170, skyTintRGB: 0x1A1F28")),
        ("fog start below 180", SPEC, sub(r"fogStartMeters: 180, fogEndMeters: 620", "fogStartMeters: 170, fogEndMeters: 620")),
        ("fog gap below 400", SPEC, sub(r"fogStartMeters: 200, fogEndMeters: 950", "fogStartMeters: 200, fogEndMeters: 500")),
        ("max fog opacity above 780", SPEC, sub(r"maxFogOpacityPermille: 780", "maxFogOpacityPermille: 820")),
        ("colour temperature below 2600", SPEC, sub(r"colorTemperatureK: 2_600, sunIntensityPermille: 380", "colorTemperatureK: 2_500, sunIntensityPermille: 380")),
        ("colour temperature above 6800", SPEC, sub(r"colorTemperatureK: 6_800, sunIntensityPermille: 200", "colorTemperatureK: 7_000, sunIntensityPermille: 200")),
        ("sun above 1000", SPEC, sub(r"sunIntensityPermille: 1_000, ambientIntensityPermille: 600", "sunIntensityPermille: 1_100, ambientIntensityPermille: 400")),
        ("ambient above 750", SPEC, sub(r"ambientIntensityPermille: 700, skyTintRGB: 0xC8CED6", "ambientIntensityPermille: 800, skyTintRGB: 0xC8CED6")),
        ("exposure above ceiling", SPEC, sub(r"sunIntensityPermille: 780, ambientIntensityPermille: 640", "sunIntensityPermille: 990, ambientIntensityPermille: 700")),
        ("sky black", SPEC, sub(r"skyTintRGB: 0x1A1F28", "skyTintRGB: 0x000000")),
        ("fog white", SPEC, sub(r"fogColorRGB: 0xE4E2DE", "fogColorRGB: 0xFFFFFF")),
        ("fog saturated", SPEC, sub(r"fogColorRGB: 0xE6C4A8", "fogColorRGB: 0xE65020")),
        ("preset removed", SPEC, sub(r"        \.init\(weather: \.lightRain, anchor: \.dusk[^\n]*\n", "")),
        ("preset duplicated", SPEC, sub(r"(        \.init\(weather: \.overcast, anchor: \.dawn[^\n]*\n)", r"\1\1")),
        ("summer dawn shift", SPEC, sub(r"dawnShiftMinutes: -45", "dawnShiftMinutes: -30")),
        ("winter dusk shift", SPEC, sub(r"duskShiftMinutes: -45", "duskShiftMinutes: -60")),
        ("season pulls fog in", SPEC, sub(r"fogDistancePermille: 1_040", "fogDistancePermille: 900")),
        ("season sun above 1000", SPEC, sub(r"sunIntensityPermille: 850, fogDistancePermille", "sunIntensityPermille: 1_100, fogDistancePermille")),
        ("gb4 mirrors wet roads", SPEC, sub(r"(tier: \.gb4,[^\n]*)reflectionInLightRain: false", r"\1reflectionInLightRain: true")),
        ("gb4 over budget", SPEC, sub(r"tier: \.gb4, particleCap: 900", "tier: .gb4, particleCap: 5_000")),
        ("shadow size not allowed", SPEC, sub(r"degradedShadowMapSize: 2_048", "degradedShadowMapSize: 3_000")),
        ("particle caps not increasing", SPEC, sub(r"tier: \.gb8, particleCap: 3_000", "tier: .gb8, particleCap: 1_000")),
        ("case expected digit", SPEC, sub(r'(expected: "C01 sample[^"]*?K=)(\d)', lambda m: m.group(1) + str((int(m.group(2)) + 1) % 10))),
        ("case removed", SPEC, sub(r'        \.budget\("C14"[^\n]*\n', "")),
        ("case id duplicated", SPEC, sub(r'\.sample\("C11"', '.sample("C10"')),
        ("scenario unknown case", SPEC, sub(r'caseIDs: \["C07"\]', 'caseIDs: ["C99"]')),
        ("scenario verdict wrong", SPEC, sub(r'caseIDs: \["C14"\], expectedVerdicts: \["degraded"\]', 'caseIDs: ["C14"], expectedVerdicts: ["full"]')),
        ("scenario removed", SPEC, sub(r'        \.init\(id: "S05"[^\n]*\n', "")),
        ("contrast threshold", SPEC, sub(r"minimumContrastLumaSteps = 18", "minimumContrastLumaSteps = 10")),
        ("near check distance", SPEC, sub(r"nearCheckDistanceMeters = 400", "nearCheckDistanceMeters = 300")),
        ("fog opacity ceiling", SPEC, sub(r"maxFogOpacityCeilingPermille = 780", "maxFogOpacityCeilingPermille = 900")),
        ("fog gap guard", SPEC, sub(r"minimumFogGapMeters = 400", "minimumFogGapMeters = 300")),
        ("ambient guard", SPEC, sub(r"minimumAmbientPermille = 180", "minimumAmbientPermille = 150")),
        ("luma weight", SPEC, sub(r"lumaWeightRed = 2_126", "lumaWeightRed = 2_000")),
        ("noon anchor moved", SPEC, sub(r"anchor: \.noon, minuteOfDay: 720", "anchor: .noon, minuteOfDay: 700")),
        ("weather case removed", SPEC, sub(r"    case heavyRain\n", "")),
        ("dry weather rains", SPEC, sub(r"weather: \.clear, maxFogOpacityPermille: 520, precipitationDemand: 0", "weather: .clear, maxFogOpacityPermille: 520, precipitationDemand: 300")),
        ("snow share above rain", SPEC, sub(r"snowParticlePermille = 600", "snowParticlePermille = 1_200")),
        ("pending default dropped", SPEC, sub(r'key: "particle-cap-gb6", kind: \.gameDefault', 'key: "particle-cap-gb6", kind: .specified')),
        ("floating point in spec", SPEC, sub(r"public static let minutesPerDay = 1_440", "public static let minutesPerDay = 1_440\n    public static let gamma: Double = 2.2")),
        ("UI framework import", ENGINE, sub(r"^import Foundation", "import Foundation\nimport SwiftUI")),
        ("floating point in engine", ENGINE, sub(r"let e = seg\.elapsed", "let e = Int(Double(seg.elapsed))")),
        ("engine function missing", ENGINE, sub(r"func floorDiv\(", "func floorDivide(")),
        ("decision heading", DECISION, sub(r"^### 1516\. ", "### 1517. ")),
        ("decision case line", DECISION, sub(r"(\nC14 budget [^\n]*cost=)(\d)", lambda m: m.group(1) + str((int(m.group(2)) + 1) % 10))),
        ("decision pending key", DECISION, sub(r"`frame-cost-model`", "`frame-cost`", count=0)),
        ("decision exactMath key", DECISION, sub(r"`rec709-luma`", "`luma`", count=0)),
        ("decision scenario title", DECISION, sub(r"赫爾辛基冬日低日照短晝", "赫爾辛基冬日", count=0)),
        ("forbidden word", DECISION, lambda t: t + "\n" + FORBIDDEN[0] + "\n"),
        ("forbidden path", ENGINE, lambda t: t + "\n// " + FORBIDDEN[1] + "x\n"),
    ]


def selftest():
    texts = load()
    base = check(texts)
    if base:
        print("selftest: the unchanged files already have problems:", base[:5])
        return 1
    missed = []
    unchanged = []
    for name, target, fn in mutations():
        changed = dict(texts)
        changed[target] = fn(texts[target])
        if changed[target] == texts[target]:
            unchanged.append(name)
            continue
        if not check(changed):
            missed.append(name)
    total = len(mutations())
    if unchanged or missed:
        for name in unchanged:
            print("selftest: tampering did not change the text:", name)
        for name in missed:
            print("selftest: tampering not caught:", name)
        return 1
    print("selftest: OK, %d tamperings, all caught" % total)
    return 0


# ---------------------------------------------------------------- main


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--cases", action="store_true", help="print the sixteen recomputed case lines")
    args = parser.parse_args(argv)
    texts = load()
    for name in (SPEC, ENGINE, DECISION):
        if name not in texts:
            print("missing file:", name)
            return 1
    if args.selftest:
        return selftest()
    spec = parse_spec(texts[SPEC])
    if args.cases:
        eng = Engine(spec)
        for case in spec["cases"]:
            print(eng.format(case))
        return 0
    if args.pending:
        pending = [p for p in spec["provenance"] if p["kind"] == "gameDefault"]
        print("pending (gameDefault, not yet tuned by eye on a device): %d" % len(pending))
        for p in pending:
            print("  %-32s %s" % (p["key"], p["note"]))
        return 0
    problems = check(texts)
    if problems:
        for p in problems:
            print("problem:", p)
        print("FAILED: %d problems" % len(problems))
        return 1
    print("OK: %d presets, %d weathers, %d seasons, %d device tiers, %d cases, %d scenarios, %d pending" % (
        len(spec["presets"]), len(spec["weatherProfiles"]), len(spec["seasonProfiles"]), len(spec["budgets"]),
        len(spec["cases"]), len(spec["scenarios"]),
        sum(1 for p in spec["provenance"] if p["kind"] == "gameDefault")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
