#!/usr/bin/env python3
"""Decision 1517 (MAP3D-AUDIO-SPATIAL-MIX-OCCLUSION-SPEC) audit.

Reads the two Swift files and the decision directly, recomputes every
verification case with the same integer formulas, and compares them line by
line with the expected text the Swift registry pins:

    python3 -I tools/map3d-preview/audio_spatial_mix_audit.py --check
    python3 -I tools/map3d-preview/audio_spatial_mix_audit.py --selftest
    python3 -I tools/map3d-preview/audio_spatial_mix_audit.py --pending

Python standard library only. Every quantity is an integer: metres (m),
kilometres per hour (kmh), hertz (Hz), permille (0 ... 1000) and tenths of
a decibel (deciDb, -120 = -12.0 dB). The one floating-point step is the
check that the decibel table equals round(1e6 * 10 ** (-k / 20)); the
engines themselves only look the table up.
"""

import argparse
import math
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC_PATH = "Sources/GamePresentation/Map3DAudioSpatialMixSpec.swift"
ENGINE_PATH = "Sources/GamePresentation/Map3DAudioSpatialMixEngine.swift"
TEST_PATH = "Tests/GamePresentationTests/Map3DAudioSpatialMixTests.swift"
DECISION_PATH = "docs/decisions/1517.md"
TOOL_PATH = "tools/map3d-preview/audio_spatial_mix_audit.py"

HEADING = "### 1517. Map3D 實景 3D 鐵道空間音效衰減、隧道／高架聲學遮蔽混響與多車併發混音優先級契約（MAP3D-AUDIO-SPATIAL-MIX-OCCLUSION-SPEC）"

CATEGORIES = ["tractionMotor", "railJointRoll", "crossingBell", "stationChimeTTS", "hornWhistle", "ambientCityNature"]
ENVIRONMENTS = ["openAir", "insideTunnel", "steelBridge", "undergroundStation", "urbanCanyon"]
TIERS = ["gb4", "gb6", "gb8", "gb12Plus"]
ROLLING_STOCK = ("tractionMotor", "railJointRoll")
DUCK_TRIGGERS = ("stationChimeTTS", "hornWhistle")
DUCKED = "ambientCityNature"

# The task's own numbers: the contract fails if the Swift registry drifts
# from them.
REQUIRED_CONSTANTS = {
    "gainCeilingPermille": 1000,
    "silenceDeciDb": -600,
    "bridgeResonanceBoostPermille": 200,
    "openAirLowPassHz": 18000,
    "occlusionStepHz": 2500,
    "occlusionFloorHz": 2200,
    "muffledLowPassHz": 1200,
    "muffledGainPermille": 350,
    "enclosedLowPassHz": 6500,
    "enclosedReverbWetPermille": 450,
    "followedTrainPriority": 75,
    "duckTriggerPermille": 500,
    "duckGainPermille": 650,
}
REQUIRED_PRIORITIES = {
    "hornWhistle": 100, "stationChimeTTS": 90, "crossingBell": 80,
    "tractionMotor": 55, "railJointRoll": 45, "ambientCityNature": 20,
}
REQUIRED_TIERS = {"gb4": 12, "gb6": 18, "gb8": 24, "gb12Plus": 32}
REQUIRED_MOTOR_FLOOR = 150
EXPECTED_SCENARIOS = 12
EXPECTED_CASES = 16

# FNV-1a 64 of every expected line of every case, in registry order, each
# line followed by "\n". The Swift test computes the same digest of the
# registry and compares it with this number, so the Python and Swift sides
# pin the same text.
CASE_LINES_FNV1A64 = 0x0724E9E8F0501428

# Words no file of this decision may contain, kept as hex so this file does
# not contain them either.
FORBIDDEN_HEX = [
    "40636c61756465",
    "2f55736572732f",
    "636869656e6c696e796568",
    "7261696c7761792d6173736574732d70726976617465",
    "7261696c7761792d7265666572656e63652d70726976617465",
    "647565742d756c747261",
    "53776966745261696c4d6163",
    "7570646174652f",
    "7265666572656e63655f736e617073686f74",
    "7261696c2d7265666572656e6365",
    "736974655f617263686976655f636c65616e",
]
FORBIDDEN = [bytes.fromhex(item).decode("utf-8") for item in FORBIDDEN_HEX]

# Lines the Swift engine must keep: each is the Swift form of a formula this
# file uses below. A change to one of them is a change to the contract.
ENGINE_ANCHORS = [
    "if distance <= profile.refDistanceM { return R.gainCeilingPermille }",
    "if distance > profile.maxAudibleDistanceM { return 0 }",
    "return R.gainCeilingPermille * (profile.maxAudibleDistanceM - distance) / (profile.maxAudibleDistanceM - profile.refDistanceM)",
    "return R.gainCeilingPermille * profile.refDistanceM / distance",
    "if speed < profile.minSpeedKmh { return 0 }",
    "return floor + (R.gainCeilingPermille - floor) * min(speed, profile.fullSpeedKmh) / profile.fullSpeedKmh",
    "let scaled = distanceGain * speedFactor / R.gainCeilingPermille",
    "let spatial = boost > 0 ? min(R.gainCeilingPermille, scaled + boost) : scaled",
    "return Map3DAcousticFilter(lowPassCutoffHz: R.enclosedLowPassHz, reverbWetPermille: R.enclosedReverbWetPermille, gainPermille: R.gainCeilingPermille)",
    "return Map3DAcousticFilter(lowPassCutoffHz: R.muffledLowPassHz, reverbWetPermille: 0, gainPermille: R.muffledGainPermille)",
    "let cutoff = max(R.occlusionFloorHz, R.openAirLowPassHz - R.occlusionStepHz * buildings)",
    "let final = spatial.spatialGainPermille * filter.gainPermille / R.gainCeilingPermille",
    "return isFollowedTrain ? max(base, R.followedTrainPriority) : base",
    "if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }",
    "if lhs.distanceM != rhs.distanceM { return lhs.distanceM < rhs.distanceM }",
    "return lhs.sourceID.utf8.lexicographicallyPrecedes(rhs.sourceID.utf8)",
    "return (category == .stationChimeTTS || category == .hornWhistle) && gainPermille >= R.duckTriggerPermille",
    "let mixed = duck && result.category == .ambientCityNature ? result.finalGainPermille * R.duckGainPermille / R.gainCeilingPermille : result.finalGainPermille",
    "return -(10 * step + 10 * (upper - ppm) / (upper - lower))",
]

STRING = r'"((?:[^"\\]|\\.)*)"'


def read_texts(root=ROOT):
    paths = {"spec": SPEC_PATH, "engine": ENGINE_PATH, "test": TEST_PATH, "decision": DECISION_PATH, "tool": TOOL_PATH}
    texts = {}
    for key, relative in paths.items():
        path = pathlib.Path(root) / relative
        texts[key] = path.read_text(encoding="utf-8") if path.exists() else None
    return texts


def number(text):
    return int(text.replace("_", ""))


# ---------------------------------------------------------------- parsing


def parse_enum(spec, name):
    match = re.search(r"public enum " + name + r"\b[^{]*\{(.*?)\n\}", spec, re.S)
    if not match:
        return None
    return re.findall(r"^\s*case (\w+)", match.group(1), re.M)


def parse_constants(spec):
    constants = {}
    for name, value in re.findall(r"public static let (\w+)(?:: Int)? = (-?[\d_]+)\b", spec):
        constants[name] = number(value)
    return constants


def parse_sources(spec):
    pattern = re.compile(
        r"Map3DAudioSourceProfile\(category: \.(\w+), refDistanceM: ([\d_]+), maxAudibleDistanceM: ([\d_]+), "
        r"minSpeedKmh: ([\d_]+), fullSpeedKmh: ([\d_]+), stationaryFloorPermille: ([\d_]+), rolloff: \.(\w+), priority: ([\d_]+)\)"
    )
    sources = {}
    order = []
    for row in pattern.findall(spec):
        order.append(row[0])
        sources[row[0]] = {
            "ref": number(row[1]), "max": number(row[2]), "min_speed": number(row[3]),
            "full_speed": number(row[4]), "floor": number(row[5]), "rolloff": row[6], "priority": number(row[7]),
        }
    return sources, order


def parse_environments(spec):
    pattern = re.compile(r"Map3DAcousticEnvironmentProfile\(environment: \.(\w+), isEnclosed: (true|false), openReverbWetPermille: ([\d_]+)\)")
    return {row[0]: {"enclosed": row[1] == "true", "wet": number(row[2])} for row in pattern.findall(spec)}


def parse_tiers(spec):
    pattern = re.compile(r"Map3DAudioDeviceQuota\(tier: \.(\w+), maxActiveVoices: ([\d_]+)\)")
    return {row[0]: number(row[1]) for row in pattern.findall(spec)}


def parse_decibel_table(spec):
    match = re.search(r"public static let decibelTablePpm: \[Int\] = \[(.*?)\]", spec, re.S)
    if not match:
        return None
    return [number(item) for item in re.findall(r"-?[\d_]+", match.group(1))]


def parse_tunables(spec):
    pattern = re.compile(r'Map3DAudioTunable\(key: "([^"]+)", value: (-?[\d_]+), unit: "([^"]+)", basis: \.(\w+), note: ' + STRING + r"\)")
    return [{"key": row[0], "value": number(row[1]), "unit": row[2], "basis": row[3], "note": row[4]} for row in pattern.findall(spec)]


def parse_scenarios(spec):
    pattern = re.compile(r'Map3DAudioScenario\(id: "([^"]+)", region: "([^"]+)", title: ' + STRING + r", summary: " + STRING + r"\)")
    return [{"id": row[0], "region": row[1], "title": row[2], "summary": row[3]} for row in pattern.findall(spec)]


def parse_cases(spec):
    cases = []
    for block in re.findall(r"Map3DAudioVerificationCase\((.*?)\n        \)", spec, re.S):
        head = re.search(r'id: "([^"]+)",\s*scenarioID: "([^"]+)",\s*kind: \.(\w+),\s*deviceTier: (nil|\.\w+),', block, re.S)
        voices = re.search(r"voices: \[(.*?)\]", block, re.S)
        expected = re.search(r"expected: \[(.*?)\]", block, re.S)
        if not (head and voices and expected):
            cases.append({"id": "?", "broken": True})
            continue
        tier = None if head.group(4) == "nil" else head.group(4)[1:]
        cases.append({
            "id": head.group(1), "scenario": head.group(2), "kind": head.group(3), "tier": tier,
            "voices": re.findall(STRING, voices.group(1)), "expected": re.findall(STRING, expected.group(1)),
        })
    return cases


def parse_spec(spec):
    sources, order = parse_sources(spec)
    return {
        "categories": parse_enum(spec, "Map3DAudioSourceCategory"),
        "environments_enum": parse_enum(spec, "Map3DAcousticEnvironment"),
        "tiers_enum": parse_enum(spec, "Map3DAudioDeviceTier"),
        "constants": parse_constants(spec),
        "sources": sources,
        "source_order": order,
        "environments": parse_environments(spec),
        "tiers": parse_tiers(spec),
        "db_table": parse_decibel_table(spec),
        "tunables": parse_tunables(spec),
        "scenarios": parse_scenarios(spec),
        "cases": parse_cases(spec),
    }


def parse_voice(text):
    parts = text.split("|")
    if len(parts) != 8:
        raise ValueError(f"voice needs 8 fields: {text}")
    source_id, category, distance, speed, source_env, listener_env, occluders, followed = parts
    if category not in CATEGORIES or source_env not in ENVIRONMENTS or listener_env not in ENVIRONMENTS:
        raise ValueError(f"unknown category or environment: {text}")
    if not source_id or not source_id.isascii() or followed not in ("0", "1"):
        raise ValueError(f"bad id or followed flag: {text}")
    values = [int(distance), int(speed), int(occluders)]
    if min(values) < 0:
        raise ValueError(f"negative value: {text}")
    return {
        "id": source_id, "category": category, "distance": values[0], "speed": values[1],
        "source_env": source_env, "listener_env": listener_env, "occluders": values[2], "followed": followed == "1",
    }


# ---------------------------------------------------------------- engine


class Engine:
    """The integer formulas of Map3DAudioSpatialMixEngine, line for line."""

    def __init__(self, data):
        self.c = data["constants"]
        self.sources = data["sources"]
        self.envs = data["environments"]
        self.tiers = data["tiers"]
        self.table = data["db_table"]

    def distance_gain(self, category, distance):
        profile = self.sources[category]
        distance = max(0, distance)
        if distance <= profile["ref"]:
            return self.c["gainCeilingPermille"]
        if distance > profile["max"]:
            return 0
        if profile["rolloff"] == "linear":
            return self.c["gainCeilingPermille"] * (profile["max"] - distance) // (profile["max"] - profile["ref"])
        return self.c["gainCeilingPermille"] * profile["ref"] // distance

    def speed_factor(self, category, speed):
        profile = self.sources[category]
        speed = max(0, speed)
        if profile["full_speed"] == 0:
            return self.c["gainCeilingPermille"]
        if speed < profile["min_speed"]:
            return 0
        floor = profile["floor"]
        return floor + (self.c["gainCeilingPermille"] - floor) * min(speed, profile["full_speed"]) // profile["full_speed"]

    def spatial(self, category, distance, speed, source_env):
        distance_gain = self.distance_gain(category, distance)
        speed_factor = self.speed_factor(category, speed)
        scaled = distance_gain * speed_factor // self.c["gainCeilingPermille"]
        boost = self.c["bridgeResonanceBoostPermille"] if source_env == "steelBridge" and category in ROLLING_STOCK and scaled > 0 else 0
        spatial = min(self.c["gainCeilingPermille"], scaled + boost) if boost > 0 else scaled
        return distance_gain, speed_factor, boost, spatial

    def acoustics(self, source_env, listener_env, buildings):
        source_enclosed = self.envs[source_env]["enclosed"]
        listener_enclosed = self.envs[listener_env]["enclosed"]
        if source_enclosed and listener_enclosed:
            return self.c["enclosedLowPassHz"], self.c["enclosedReverbWetPermille"], self.c["gainCeilingPermille"]
        if source_enclosed != listener_enclosed:
            return self.c["muffledLowPassHz"], 0, self.c["muffledGainPermille"]
        buildings = max(0, buildings)
        cutoff = max(self.c["occlusionFloorHz"], self.c["openAirLowPassHz"] - self.c["occlusionStepHz"] * buildings)
        return cutoff, self.envs[listener_env]["wet"], self.c["gainCeilingPermille"]

    def attenuation(self, gain):
        ceiling = self.c["gainCeilingPermille"]
        if gain >= ceiling:
            return 0
        if gain <= 0:
            return self.c["silenceDeciDb"]
        ppm = gain * 1000
        if ppm <= self.table[-1]:
            return self.c["silenceDeciDb"]
        step = 0
        while self.table[step + 1] >= ppm:
            step += 1
        upper, lower = self.table[step], self.table[step + 1]
        return -(10 * step + 10 * (upper - ppm) // (upper - lower))

    def priority(self, voice):
        base = self.sources[voice["category"]]["priority"]
        return max(base, self.c["followedTrainPriority"]) if voice["followed"] else base

    def evaluate(self, voice):
        distance_gain, speed_factor, boost, spatial = self.spatial(voice["category"], voice["distance"], voice["speed"], voice["source_env"])
        cutoff, wet, filter_gain = self.acoustics(voice["source_env"], voice["listener_env"], voice["occluders"])
        final = spatial * filter_gain // self.c["gainCeilingPermille"]
        return dict(voice, priority=self.priority(voice), distance_gain=distance_gain, speed_factor=speed_factor,
                    boost=boost, spatial=spatial, cutoff=cutoff, wet=wet, filter_gain=filter_gain, final=final)

    def is_duck_trigger(self, category, gain):
        return category in DUCK_TRIGGERS and gain >= self.c["duckTriggerPermille"]

    def mix(self, voices, tier):
        results = [self.evaluate(voice) for voice in voices]
        key = lambda r: (-r["priority"], r["distance"], r["id"].encode("utf-8"))
        audible = sorted((r for r in results if r["final"] > 0), key=key)
        silent = sorted((r for r in results if r["final"] <= 0), key=key)
        limit = self.tiers[tier]
        active, culled = audible[:limit], audible[limit:]
        duck = any(self.is_duck_trigger(r["category"], r["final"]) for r in active)
        for r in active:
            r["mixed"] = r["final"] * self.c["duckGainPermille"] // self.c["gainCeilingPermille"] if duck and r["category"] == DUCKED else r["final"]
        bgm = self.c["duckGainPermille"] if duck else self.c["gainCeilingPermille"]
        return {"tier": tier, "limit": limit, "results": results, "audible": audible, "active": active,
                "culled": culled, "silent": silent, "duck": duck, "bgm": bgm}


def format_deci_db(value):
    if value == 0:
        return "0.0"
    sign = "-" if value < 0 else ""
    return f"{sign}{abs(value) // 10}.{abs(value) % 10}"


def voice_line(engine, r):
    return (f"voice {r['id']} {r['category']} p={r['priority']} d={r['distance']}m v={r['speed']}kmh "
            f"env={r['source_env']}>{r['listener_env']} occ={r['occluders']} dist={r['distance_gain']}‰ "
            f"speed={r['speed_factor']}‰ bridge=+{r['boost']}‰ spatial={r['spatial']}‰ lp={r['cutoff']}Hz "
            f"wet={r['wet']}‰ occl={r['filter_gain']}‰ gain={r['final']}‰ att={format_deci_db(engine.attenuation(r['final']))}dB")


def mix_lines(engine, mix):
    lines = [f"mix tier={mix['tier']} max={mix['limit']} voices={len(mix['results'])} audible={len(mix['audible'])} "
             f"silent={len(mix['silent'])} active={len(mix['active'])} culled={len(mix['culled'])} "
             f"duck={'on' if mix['duck'] else 'off'} bgm={mix['bgm']}‰"]
    for index, r in enumerate(mix["active"], start=1):
        lines.append(f"#{index:02d} p={r['priority']} {r['id']} {r['category']} d={r['distance']}m gain={r['mixed']}‰ "
                     f"att={format_deci_db(engine.attenuation(r['mixed']))}dB lp={r['cutoff']}Hz wet={r['wet']}‰")
    lines.append("culled=" + (",".join(r["id"] for r in mix["culled"]) or "-"))
    lines.append("silent=" + (",".join(r["id"] for r in mix["silent"]) or "-"))
    return lines


def case_lines(engine, case):
    voices = [parse_voice(text) for text in case["voices"]]
    if case["kind"] == "voice":
        return [voice_line(engine, engine.evaluate(voice)) for voice in voices]
    return mix_lines(engine, engine.mix(voices, case["tier"]))


def fnv1a64(lines):
    value = 0xCBF29CE484222325
    for line in lines:
        for byte in (line + "\n").encode("utf-8"):
            value ^= byte
            value = (value * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return value


# ---------------------------------------------------------------- checks


def check_texts(texts):
    problems = []
    for key in ("spec", "engine", "test", "decision"):
        if texts.get(key) is None:
            problems.append(f"missing file: {key}")
    if problems:
        return problems
    spec, engine_text, decision = texts["spec"], texts["engine"], texts["decision"]

    for key, text in texts.items():
        if text is None:
            continue
        for word in FORBIDDEN:
            if word in text:
                problems.append(f"{key}: forbidden word #{FORBIDDEN.index(word)}")

    for key in ("spec", "engine", "test"):
        imports = re.findall(r"^import (\w+)", texts[key], re.M)
        allowed = {"Foundation"} if key != "test" else {"Foundation", "XCTest", "GamePresentation"}
        for name in imports:
            if name not in allowed:
                problems.append(f"{key}: import {name} is not allowed")
        if re.search(r"\b(Double|Float|CGFloat)\b", texts[key]):
            problems.append(f"{key}: floating-point type used")

    data = parse_spec(spec)
    if data["categories"] != CATEGORIES:
        problems.append(f"categories {data['categories']} != {CATEGORIES}")
    if data["environments_enum"] != ENVIRONMENTS:
        problems.append(f"environments {data['environments_enum']} != {ENVIRONMENTS}")
    if data["tiers_enum"] != TIERS:
        problems.append(f"tiers {data['tiers_enum']} != {TIERS}")
    if data["source_order"] != CATEGORIES:
        problems.append(f"source profiles {data['source_order']} != {CATEGORIES}")
    if sorted(data["environments"]) != sorted(ENVIRONMENTS):
        problems.append("environment profiles incomplete")
    for name, value in REQUIRED_CONSTANTS.items():
        if data["constants"].get(name) != value:
            problems.append(f"constant {name} = {data['constants'].get(name)}, contract {value}")
    if data["tiers"] != REQUIRED_TIERS:
        problems.append(f"device quotas {data['tiers']} != {REQUIRED_TIERS}")
    for category, value in REQUIRED_PRIORITIES.items():
        if data["sources"].get(category, {}).get("priority") != value:
            problems.append(f"priority of {category} != {value}")
    if problems:
        return problems

    sources = data["sources"]
    for category, profile in sources.items():
        if not 0 < profile["ref"] < profile["max"]:
            problems.append(f"{category}: needs 0 < refDistanceM < maxAudibleDistanceM")
        if profile["rolloff"] not in ("linear", "inverse"):
            problems.append(f"{category}: unknown rolloff {profile['rolloff']}")
        if category in ROLLING_STOCK and profile["full_speed"] <= 0:
            problems.append(f"{category}: rolling stock must scale with speed")
        if category not in ROLLING_STOCK and (profile["full_speed"], profile["min_speed"], profile["floor"]) != (0, 0, 0):
            problems.append(f"{category}: only rolling stock scales with speed")
    if sources["railJointRoll"]["min_speed"] < 1 or sources["railJointRoll"]["floor"] != 0:
        problems.append("railJointRoll must be 0 permille at 0 km/h")
    if sources["tractionMotor"]["min_speed"] != 0 or sources["tractionMotor"]["floor"] != REQUIRED_MOTOR_FLOOR:
        problems.append(f"tractionMotor needs the {REQUIRED_MOTOR_FLOOR} permille auxiliary floor at 0 km/h")
    enclosed = sorted(name for name, env in data["environments"].items() if env["enclosed"])
    if enclosed != ["insideTunnel", "undergroundStation"]:
        problems.append(f"enclosed environments {enclosed}")
    if data["environments"]["urbanCanyon"]["wet"] <= 0 or data["environments"]["openAir"]["wet"] != 0:
        problems.append("open reverb: openAir dry, urbanCanyon wet")

    expected_table = [round(1e6 * 10 ** (-k / 20)) for k in range(61)]
    if data["db_table"] != expected_table:
        problems.append("decibelTablePpm differs from round(1e6 * 10^(-k/20)), k = 0 ... 60")

    # Tunables against the values they describe, and the pending list.
    tunables = {t["key"]: t for t in data["tunables"]}
    if len(tunables) != len(data["tunables"]):
        problems.append("duplicate tunable key")
    actual = dict(data["constants"])
    for category, profile in sources.items():
        actual[f"{category}.refDistanceM"] = profile["ref"]
        actual[f"{category}.maxAudibleDistanceM"] = profile["max"]
        actual[f"{category}.priority"] = profile["priority"]
        if profile["full_speed"]:
            actual[f"{category}.fullSpeedKmh"] = profile["full_speed"]
            actual[f"{category}.minSpeedKmh"] = profile["min_speed"]
            actual[f"{category}.stationaryFloorPermille"] = profile["floor"]
    actual["urbanCanyon.openReverbWetPermille"] = data["environments"]["urbanCanyon"]["wet"]
    for tier, value in data["tiers"].items():
        actual[f"maxActiveVoices.{tier}"] = value
    required_keys = [k for k in actual if k in REQUIRED_CONSTANTS or "." in k]
    for key in required_keys:
        if key not in tunables:
            problems.append(f"tunable {key} not registered")
    for key, tunable in tunables.items():
        if key not in actual:
            problems.append(f"tunable {key} describes nothing")
        elif actual[key] != tunable["value"]:
            problems.append(f"tunable {key} = {tunable['value']}, registry {actual[key]}")
        if tunable["basis"] not in ("exactMath", "gameDefault"):
            problems.append(f"tunable {key}: basis {tunable['basis']}")
    exact = {"gainCeilingPermille", "silenceDeciDb"}
    for key, tunable in tunables.items():
        want = "exactMath" if key in exact else "gameDefault"
        if tunable["basis"] != want:
            problems.append(f"tunable {key} must be {want}")
    for prefix in (".refDistanceM", ".maxAudibleDistanceM"):
        for category in CATEGORIES:
            if tunables.get(category + prefix, {}).get("basis") != "gameDefault":
                problems.append(f"{category}{prefix} must be a pending gameDefault")

    # Scenarios and cases.
    scenario_ids = [s["id"] for s in data["scenarios"]]
    if len(scenario_ids) != EXPECTED_SCENARIOS or len(set(scenario_ids)) != EXPECTED_SCENARIOS:
        problems.append(f"{len(scenario_ids)} scenarios, contract {EXPECTED_SCENARIOS} distinct")
    regions = {s["region"] for s in data["scenarios"]}
    for group in (("taiwan",), ("jp-tokyo", "jp-kansai", "fukuoka"), ("hongkong",), ("rovaniemi",)):
        if not regions.intersection(group):
            problems.append(f"no scenario in {group}")
    cases = data["cases"]
    case_ids = [c["id"] for c in cases]
    if len(cases) != EXPECTED_CASES or len(set(case_ids)) != EXPECTED_CASES:
        problems.append(f"{len(cases)} cases, contract {EXPECTED_CASES} distinct")
    engine = Engine(data)
    all_lines = []
    used_scenarios = set()
    for case in cases:
        if case.get("broken"):
            problems.append("a verification case could not be read")
            continue
        used_scenarios.add(case["scenario"])
        if case["scenario"] not in scenario_ids:
            problems.append(f"{case['id']}: unknown scenario {case['scenario']}")
        if (case["kind"] == "mix") != (case["tier"] is not None) or case["kind"] not in ("voice", "mix"):
            problems.append(f"{case['id']}: a mix case names its tier, a voice case does not")
            continue
        if case["tier"] is not None and case["tier"] not in TIERS:
            problems.append(f"{case['id']}: unknown tier {case['tier']}")
            continue
        try:
            got = case_lines(engine, case)
        except (ValueError, KeyError) as error:
            problems.append(f"{case['id']}: {error}")
            continue
        if got != case["expected"]:
            for index, (left, right) in enumerate(zip(got, case["expected"])):
                if left != right:
                    problems.append(f"{case['id']} line {index + 1}: computed {left!r}, registry {right!r}")
                    break
            else:
                problems.append(f"{case['id']}: computed {len(got)} lines, registry {len(case['expected'])}")
        all_lines.extend(case["expected"])
    if set(scenario_ids) - used_scenarios:
        problems.append(f"scenarios without a case: {sorted(set(scenario_ids) - used_scenarios)}")
    digest = fnv1a64(all_lines)
    if digest != CASE_LINES_FNV1A64:
        problems.append(f"case text digest 0x{digest:016x} != CASE_LINES_FNV1A64 0x{CASE_LINES_FNV1A64:016x}")

    # The engine keeps the formulas this file reimplements.
    for anchor in ENGINE_ANCHORS:
        if anchor not in engine_text:
            problems.append(f"engine formula missing: {anchor}")

    # The decision.
    if decision.splitlines()[0] != HEADING:
        problems.append("decision heading differs")
    for needed in ("舊版功能與外部專案查核", "MusicMoodPool", "1487", "1495", "1508", "1514", "941", "exactMath", "gameDefault"):
        if needed not in decision:
            problems.append(f"decision does not mention {needed}")
    rows = re.findall(r"^\| `([\w.]+)` \| (-?[\d_]+) \| (\w+) \| (exactMath|gameDefault) \|", decision, re.M)
    documented = {row[0]: (number(row[1]), row[2], row[3]) for row in rows}
    registered = {k: (t["value"], t["unit"], t["basis"]) for k, t in tunables.items()}
    if documented != registered:
        missing = sorted(set(registered) - set(documented))
        extra = sorted(set(documented) - set(registered))
        changed = sorted(k for k in set(documented) & set(registered) if documented[k] != registered[k])
        problems.append(f"decision table vs registry: missing {missing}, extra {extra}, changed {changed}")
    for case_id in case_ids:
        if f"`{case_id}`" not in decision:
            problems.append(f"decision does not list case {case_id}")
    for scenario_id in scenario_ids:
        if f"`{scenario_id}`" not in decision:
            problems.append(f"decision does not list scenario {scenario_id}")
    return problems


# ---------------------------------------------------------------- selftest


def tampers(texts):
    """(name, key, old, new): each must make check_texts report a problem."""
    spec = texts["spec"]
    items = []

    def source_field(category, field, new_value):
        match = re.search(r"Map3DAudioSourceProfile\(category: \." + category + r", .*?\)", spec)
        old = match.group(0)
        new = re.sub(field + r": [\w_.]+", f"{field}: {new_value}", old, count=1)
        return old, new

    for category in CATEGORIES:
        items.append((f"refDistance {category}", "spec") + source_field(category, "refDistanceM", "7"))
        items.append((f"maxAudible {category}", "spec") + source_field(category, "maxAudibleDistanceM", "9_999"))
        items.append((f"priority {category}", "spec") + source_field(category, "priority", "60"))
    items.append(("rolloff swap", "spec") + source_field("hornWhistle", "rolloff", ".linear"))
    items.append(("rail rolls at rest", "spec") + source_field("railJointRoll", "minSpeedKmh", "0"))
    items.append(("motor floor", "spec") + source_field("tractionMotor", "stationaryFloorPermille", "100"))
    for name, value in REQUIRED_CONSTANTS.items():
        old = f"public static let {name} = {value:_}".replace(",", "_")
        items.append((f"constant {name}", "spec", old, old + "1"))
    for tier, value in REQUIRED_TIERS.items():
        old = f"Map3DAudioDeviceQuota(tier: .{tier}, maxActiveVoices: {value})"
        items.append((f"quota {tier}", "spec", old, old.replace(f": {value})", f": {value + 1})")))
    items.append(("tunnel not enclosed", "spec",
                  "Map3DAcousticEnvironmentProfile(environment: .insideTunnel, isEnclosed: true",
                  "Map3DAcousticEnvironmentProfile(environment: .insideTunnel, isEnclosed: false"))
    items.append(("canyon dry", "spec",
                  "Map3DAcousticEnvironmentProfile(environment: .urbanCanyon, isEnclosed: false, openReverbWetPermille: 150)",
                  "Map3DAcousticEnvironmentProfile(environment: .urbanCanyon, isEnclosed: false, openReverbWetPermille: 0)"))
    items.append(("decibel table", "spec", "501_187,", "501_188,"))
    first_expected = parse_cases(spec)[0]["expected"][0]
    items.append(("expected line", "spec", first_expected, first_expected.replace("bgm=650‰", "bgm=651‰")))
    items.append(("case voice", "spec", "chime-shinjuku-p14|stationChimeTTS|20|", "chime-shinjuku-p14|stationChimeTTS|21|"))
    items.append(("scenario dropped", "spec", 'Map3DAudioScenario(id: "rovaniemi-snowfield-horn"', 'Map3DAudioScenarioX(id: "rovaniemi-snowfield-horn"'))
    items.append(("tunable basis", "spec", 'key: "maxActiveVoices.gb4", value: 12, unit: "voices", basis: .gameDefault',
                  'key: "maxActiveVoices.gb4", value: 12, unit: "voices", basis: .exactMath'))
    items.append(("tunable value", "spec", 'key: "duckGainPermille", value: 650,', 'key: "duckGainPermille", value: 600,'))
    items.append(("float creeps in", "engine", "import Foundation", "import Foundation\nlet drift: Double = 0"))
    items.append(("foreign import", "spec", "import Foundation", "import Foundation\nimport AVFoundation"))
    for index, anchor in enumerate(ENGINE_ANCHORS):
        items.append((f"engine anchor {index}", "engine", anchor, anchor.replace(" ", "  ", 1)))
    items.append(("forbidden word", "decision", "## 1.", FORBIDDEN[1] + "x\n## 1."))
    items.append(("decision heading", "decision", HEADING, HEADING.replace("1517.", "1518.")))
    items.append(("decision table value", "decision", "| `bridgeResonanceBoostPermille` | 200 |", "| `bridgeResonanceBoostPermille` | 250 |"))
    items.append(("decision table basis", "decision", "| `occlusionFloorHz` | 2_200 | Hz | gameDefault |", "| `occlusionFloorHz` | 2_200 | Hz | exactMath |"))
    items.append(("decision case id", "decision", "`C16-kansai-gb6-tie-break`", "`C16-kansai`"))
    items.append(("decision check section", "decision", "舊版功能與外部專案查核", "舊版查核"))
    return items


def selftest():
    texts = read_texts()
    baseline = check_texts(texts)
    if baseline:
        print("selftest: the real files already fail --check:")
        for problem in baseline:
            print("  -", problem)
        return 1
    failures = []
    items = tampers(texts)
    for name, key, old, new in items:
        if old not in texts[key]:
            failures.append(f"{name}: anchor text not found")
            continue
        changed = dict(texts)
        changed[key] = texts[key].replace(old, new, 1)
        if changed[key] == texts[key]:
            failures.append(f"{name}: tamper changed nothing")
            continue
        if not check_texts(changed):
            failures.append(f"{name}: not caught")
    # Unit checks of the formulas themselves.
    data = parse_spec(texts["spec"])
    engine = Engine(data)
    unit = [
        ("rail at 0 km/h is silent", engine.spatial("railJointRoll", 10, 0, "openAir")[3] == 0),
        ("motor at 0 km/h keeps its floor", engine.speed_factor("tractionMotor", 0) == REQUIRED_MOTOR_FLOOR),
        ("bridge boost caps at 1000", engine.spatial("railJointRoll", 1, 500, "steelBridge")[3] == 1000),
        ("beyond max is 0", all(engine.distance_gain(c, data["sources"][c]["max"] + 1) == 0 for c in CATEGORIES)),
        ("at ref is 1000", all(engine.distance_gain(c, data["sources"][c]["ref"]) == 1000 for c in CATEGORIES)),
        ("silence is -60.0 dB", engine.attenuation(0) == -600 and engine.attenuation(1) == -600),
        ("half power", engine.attenuation(501) == -60),
        ("occlusion floor", engine.acoustics("openAir", "openAir", 40)[0] == 2200),
        ("duck 499 vs 500", not engine.is_duck_trigger("stationChimeTTS", 499) and engine.is_duck_trigger("stationChimeTTS", 500)),
        ("monotone speed", all(engine.speed_factor(c, v) <= engine.speed_factor(c, v + 1) for c in ROLLING_STOCK for v in range(400))),
        ("monotone distance", all(engine.distance_gain(c, d) >= engine.distance_gain(c, d + 1) for c in CATEGORIES for d in range(2100))),
        ("monotone attenuation", all(engine.attenuation(g) <= engine.attenuation(g + 1) for g in range(1000))),
    ]
    for name, ok in unit:
        if not ok:
            failures.append(f"unit: {name}")
    print(f"selftest: {len(items)} tampers, {len(items) - sum(1 for f in failures if not f.startswith('unit'))} caught; {len(unit)} formula checks")
    for failure in failures:
        print("  FAIL", failure)
    return 1 if failures or len(items) < 36 else 0


def pending():
    data = parse_spec(read_texts()["spec"])
    rows = [t for t in data["tunables"] if t["basis"] == "gameDefault"]
    print(f"decision 1517 pending: {len(rows)} gameDefault values wait for binaural listening on devices")
    for t in rows:
        print(f"- {t['key']} = {t['value']} {t['unit']}: {t['note']}")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--print-cases", action="store_true", help="print every case as the engine computes it")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    texts = read_texts()
    if args.print_cases:
        data = parse_spec(texts["spec"])
        engine = Engine(data)
        lines = []
        for case in data["cases"]:
            got = case_lines(engine, case)
            lines.extend(got)
            print(case["id"])
            for line in got:
                print("   ", line)
        print(f"fnv1a64 0x{fnv1a64(lines):016x}")
        return 0
    problems = check_texts(texts)
    if problems:
        print(f"decision 1517 audit: {len(problems)} problems")
        for problem in problems:
            print("  -", problem)
        return 1
    data = parse_spec(texts["spec"])
    print(f"decision 1517 audit: OK ({len(data['sources'])} sources, {len(data['environments'])} environments, "
          f"{len(data['tiers'])} tiers, {len(data['scenarios'])} scenarios, {len(data['cases'])} cases, "
          f"{len(data['tunables'])} tunables, digest 0x{CASE_LINES_FNV1A64:016x})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
