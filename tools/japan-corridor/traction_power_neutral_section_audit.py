#!/usr/bin/env python3
"""Decision 1501: audits the traction power and neutral section contract,
Sources/GamePresentation/TractionPowerNeutralSectionSpec.swift.

Standard library only. Reads, never writes:

- the spec's Swift source, whose rows (lines, boundaries, fleets, reference
  cases, pending items, limits and running-resistance coefficients) it
  parses;
- Sources/GamePresentation/TractionPowerNeutralSectionEngine.swift, for the
  constants of the coasting step, so both languages take the same step;
- the Map3D sources and Sources/GamePresentation/NagoyaWave1TimetableSpec.swift,
  so every model key a fleet names is one the game has.

It holds the rows to the same rules as the Swift checker and runs its own
copy of the engine (whole-number arithmetic, truncating division as Swift
does) on every reference case.

Usage:
  python3 -I tools/japan-corridor/traction_power_neutral_section_audit.py --check
  python3 -I tools/japan-corridor/traction_power_neutral_section_audit.py --selftest
  python3 -I tools/japan-corridor/traction_power_neutral_section_audit.py --cases
  python3 -I tools/japan-corridor/traction_power_neutral_section_audit.py --pending
"""

import argparse
import copy
import math
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SPEC_SWIFT = ROOT / "Sources/GamePresentation/TractionPowerNeutralSectionSpec.swift"
ENGINE_SWIFT = ROOT / "Sources/GamePresentation/TractionPowerNeutralSectionEngine.swift"
PRESENTATION = ROOT / "Sources/GamePresentation"
NAGOYA_TIMETABLE = PRESENTATION / "NagoyaWave1TimetableSpec.swift"

DECISION = 1501

# ElectrificationSystem: current, volts, hertz, collector (None: no wire).
SYSTEMS = {
    "dc1500Overhead": ("dc", 1500, 0, "pantograph"),
    "dc750ThirdRail": ("dc", 750, 0, "thirdRailShoe"),
    "dc600ThirdRail": ("dc", 600, 0, "thirdRailShoe"),
    "dc750LightRail": ("dc", 750, 0, "pantograph"),
    "dc600Tramway": ("dc", 600, 0, "pantograph"),
    "ac20k50Hz": ("ac", 20000, 50, "pantograph"),
    "ac20k60Hz": ("ac", 20000, 60, "pantograph"),
    "ac25k50Hz": ("ac", 25000, 50, "pantograph"),
    "ac25k60Hz": ("ac", 25000, 60, "pantograph"),
    "nonElectrified": ("none", 0, 0, None),
}
CATEGORIES = ["jr", "shinkansen", "privateRailway", "metro", "lightRail", "tra", "thsr"]
BOUNDARY_CATEGORIES = ["jr", "shinkansen", "privateRailway", "metro", "tra", "thsr"]
COASTING = {"driverNotchOff", "automaticOnboard"}
ALLOWED_PASSAGES = {
    "acDcDeadSection": {"driverNotchOff", "automaticOnboard"},
    "phaseBreak": {"driverNotchOff", "automaticOnboard", "groundSwitchedChangeover"},
    "frequencyBoundary": {"driverNotchOff", "automaticOnboard", "groundSwitchedChangeover"},
    "nonTraversable": {"notPassable"},
    "electrifiedEnd": {"selfPoweredOnly"},
}
STEP_FACTOR = 196133
SEARCH_CEILING_KMH = 400
FORBIDDEN_WORDS = ["@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets-" + "private",
                   "duet-" + "ultra", "Swift" + "RailMac", "update" + "/"]


# MARK: - Parsing the Swift rows


def split_top(text):
    """Splits on commas outside quotes, brackets and parentheses."""
    parts, depth, quote, current = [], 0, False, []
    for char in text:
        if char == '"':
            quote = not quote
        elif not quote:
            if char in "([":
                depth += 1
            elif char in ")]":
                depth -= 1
            elif char == "," and depth == 0:
                parts.append("".join(current).strip())
                current = []
                continue
        current.append(char)
    tail = "".join(current).strip()
    if tail:
        parts.append(tail)
    return parts


def parse_value(text):
    text = text.strip()
    if text.startswith('"') and text.endswith('"'):
        return text[1:-1]
    if text.startswith("[") and text.endswith("]"):
        return [parse_value(item) for item in split_top(text[1:-1])]
    if text == "nil":
        return None
    if text in ("true", "false"):
        return text == "true"
    if text.startswith("."):
        return text[1:]
    if re.fullmatch(r"-?[\d_]+", text):
        return int(text.replace("_", ""))
    raise ValueError(f"cannot read Swift value {text!r}")


def parse_call(inner):
    """`label: value, ...` (or positional values) into a dict or a list."""
    labelled, positional = {}, []
    for part in split_top(inner):
        match = re.match(r"^(\w+):\s*(.*)$", part, re.S)
        if match and not part.startswith('"'):
            labelled[match.group(1)] = parse_value(match.group(2))
        else:
            positional.append(parse_value(part))
    return labelled if labelled else positional


def rows(text, constructor):
    found = []
    for match in re.finditer(r"^\s*" + re.escape(constructor) + r"\((.*)\),\s*$", text, re.M):
        found.append(parse_call(match.group(1)))
    return found


def enum_cases(text, name):
    block = re.search(r"^( *)public enum " + name + r"\b[^{]*\{\n(.*?)^\1\}", text, re.S | re.M)
    if not block:
        return []
    indent = block.group(1) + "    "
    return re.findall(r"^" + indent + r"case (\w+)\s*$", block.group(2), re.M)


def resistance_table(text):
    block = re.search(r"public enum RunningResistance\b.*?\n    \}\n", text, re.S)
    if not block:
        return {}
    body = block.group(0)
    table = {}
    for coefficient in ("a", "b", "c"):
        var = re.search(r"public var " + coefficient + r": Int \{(.*?)\n        \}", body, re.S)
        if not var:
            continue
        for case, value in re.findall(r"case \.(\w+): ([\d_]+)", var.group(1)):
            table.setdefault(case, {})[coefficient] = int(value.replace("_", ""))
    return table


def closed_range(text, name):
    match = re.search(r"public static let " + name + r" = (\d+)\.\.\.(\d+)", text)
    return (int(match.group(1)), int(match.group(2))) if match else None


def load_spec(path=SPEC_SWIFT):
    text = Path(path).read_text(encoding="utf-8")
    spec = {
        "decision": int(re.search(r"public static let decision = (\d+)", text).group(1)),
        "systems": enum_cases(text, "ElectrificationSystem"),
        "categories": enum_cases(text, "Category"),
        "resistance": resistance_table(text),
        "lines": [],
        "boundaries": rows(text, "BoundarySection"),
        "profiles": rows(text, "TractionProfile"),
        "cases": rows(text, "ReferenceCase"),
        "extraPending": rows(text, "PendingItem"),
        "phaseBreakMetres": closed_range(text, "phaseBreakMetres"),
        "acDcDeadSectionMetres": closed_range(text, "acDcDeadSectionMetres"),
        "rotatingMassPercent": closed_range(text, "rotatingMassPercent"),
        "boundaryCount": closed_range(text, "boundaryCount"),
        "maxGrade": int(re.search(r"maxGradeTenthsPermille = (\d+)", text).group(1)),
    }
    for values in rows(text, "line"):
        identifier, ja, zh, country, category, system = values
        spec["lines"].append({"id": identifier, "nameJA": ja, "nameZH": zh, "country": country,
                              "category": category, "system": system})
    return spec


# MARK: - The engine, as Swift computes it


def tdiv(a, b):
    """Integer division truncating toward zero, as Swift's `/`."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b > 0) else -q


def speed_squared(kmh):
    return tdiv(kmh * kmh * 25_000_000, 324)


def kmh_of(v2):
    return math.isqrt(tdiv(v2 * 324, 25_000_000))


def blockers(profile, system):
    if profile["selfPowered"]:
        return []
    current, volts, hertz, collector = SYSTEMS[system]
    if collector is None:
        return ["needsSelfPower"]
    found = []
    collectors = profile["collectors"]
    if collector not in collectors:
        found.append("missingPantograph" if collector == "pantograph" else "missingThirdRailShoe")
    if system not in profile["systems"]:
        if current == "ac":
            ac = [s for s in profile["systems"] if SYSTEMS[s][0] == "ac"]
            if not ac:
                found.append("missingACTransformer")
            elif any(SYSTEMS[s][1] == volts for s in ac):
                found.append(f"unsupportedFrequency-{hertz}")
            else:
                found.append(f"unsupportedVoltage-{volts}")
        else:
            found.append(f"unsupportedVoltage-{volts}")
    return found


def draws_power(profile, system):
    return profile["selfPowered"] if system == "nonElectrified" else system in profile["systems"]


def crossing_blockers(profile, boundary):
    found = blockers(profile, boundary["sideA"])
    for blocker in blockers(profile, boundary["sideB"]):
        if blocker not in found:
            found.append(blocker)
    if boundary["passage"] == "notPassable":
        found.append("boundaryClosed")
    return found


def coast(entry_kmh, metres, grade, coefficients, rotating):
    v2 = speed_squared(max(0, entry_kmh))
    if metres <= 0:
        return max(0, entry_kmh), None
    divisor = 100 * rotating
    for metre in range(1, metres + 1):
        v = kmh_of(v2)
        resistance = coefficients["a"] + coefficients["b"] * v + tdiv(coefficients["c"] * v * v, 100)
        total = grade * 100 + resistance
        v2 -= tdiv(total * STEP_FACTOR, divisor)
        if v2 <= 0:
            return 0, metre
    return kmh_of(v2), None


def coast_at(spec, profile, boundary, grade, entry):
    return coast(entry, boundary["neutralSectionMetres"] + profile["lengthMetres"], grade,
                 spec["resistance"][profile["resistance"]], profile["rotatingMassPercent"])


def passes(spec, profile, boundary, grade, entry):
    exit_kmh, stalled = coast_at(spec, profile, boundary, grade, entry)
    return stalled is None and exit_kmh >= boundary["minimumExitKmh"]


def side_grade(boundary, from_a):
    return boundary["gradeTenthsPermille"] if from_a else -boundary["gradeTenthsPermille"]


def minimum_entry(spec, profile, boundary, grade):
    if not passes(spec, profile, boundary, grade, SEARCH_CEILING_KMH):
        return None
    low, high = 0, SEARCH_CEILING_KMH
    while low < high:
        middle = (low + high) // 2
        if passes(spec, profile, boundary, grade, middle):
            high = middle
        else:
            low = middle + 1
    return low


def assess(spec, profile, boundary, from_a, entry, powered, grade_override=None):
    found = crossing_blockers(profile, boundary)
    if found:
        return "blocked:" + ",".join(found)
    passage = boundary["passage"]
    if passage == "notPassable":
        return "blocked:boundaryClosed"
    if passage == "selfPoweredOnly" or profile["selfPowered"]:
        return "selfPowered"
    limit = min(boundary["lineSpeedKmh"], profile["maxKmh"])
    if entry > limit:
        return f"overspeed:{limit}"
    if passage == "groundSwitchedChangeover":
        return "groundSwitched"
    if powered:
        return "powered"
    grade = side_grade(boundary, from_a) if grade_override is None else grade_override
    exit_kmh, stalled = coast_at(spec, profile, boundary, grade, entry)
    if stalled is None and exit_kmh >= boundary["minimumExitKmh"]:
        return f"clear:{exit_kmh}"
    required = minimum_entry(spec, profile, boundary, grade)
    if required is not None and required <= limit:
        return f"accelerate:{required}"
    return "prohibited:" + ("none" if required is None else str(required))


# MARK: - Rules


def expected_kind(a, b):
    if a == "nonElectrified" or b == "nonElectrified":
        return "electrifiedEnd"
    sa, sb = SYSTEMS[a], SYSTEMS[b]
    if sa[3] != sb[3]:
        return "nonTraversable"
    if sa[0] != sb[0]:
        return "acDcDeadSection"
    if sa[0] == "ac":
        if a == b:
            return "phaseBreak"
        if sa[1] == sb[1]:
            return "frequencyBoundary"
    return "nonTraversable"


def pending_items(spec):
    items = [(item["scope"], item["field"]) for item in spec["extraPending"]]
    for boundary in spec["boundaries"]:
        if boundary["location"] != "verified":
            items.append((boundary["id"], "location"))
        if boundary["geometry"] != "verified":
            items.append((boundary["id"], "geometry"))
    return sorted(items)


def problems(spec, repo_keys=None):
    found = []

    def duplicates(items, label):
        seen = set()
        for item in items:
            if item["id"] in seen:
                found.append(f"{label} {item['id']}: duplicate id")
            seen.add(item["id"])

    if spec["decision"] != DECISION:
        found.append(f"decision {spec['decision']} is not {DECISION}")
    if spec["systems"] != list(SYSTEMS):
        found.append(f"ElectrificationSystem cases {spec['systems']} are not {list(SYSTEMS)}")
    if spec["categories"] != CATEGORIES:
        found.append(f"Category cases {spec['categories']} are not {CATEGORIES}")
    duplicates(spec["lines"], "line")
    duplicates(spec["boundaries"], "boundary")
    duplicates(spec["profiles"], "profile")
    duplicates(spec["cases"], "case")
    places = set()
    for boundary in spec["boundaries"]:
        place = boundary["line"] + "|" + "–".join(boundary["between"])
        if place in places:
            found.append(f"boundary {boundary['id']}: same place as another ({place})")
        places.add(place)

    low, high = spec["boundaryCount"]
    if not low <= len(spec["boundaries"]) <= high:
        found.append(f"{len(spec['boundaries'])} boundaries, not {low}–{high}")

    for system in SYSTEMS:
        if not any(line["system"] == system for line in spec["lines"]):
            found.append(f"system {system}: no line")
        if not any(draws_power(profile, system) for profile in spec["profiles"]):
            found.append(f"system {system}: no fleet runs on it")
    for category in CATEGORIES:
        if not any(line["category"] == category for line in spec["lines"]):
            found.append(f"category {category}: no line")
    for category in BOUNDARY_CATEGORIES:
        if not any(boundary["category"] == category for boundary in spec["boundaries"]):
            found.append(f"category {category}: no boundary")
    for line in spec["lines"]:
        if line["system"] not in SYSTEMS or line["category"] not in CATEGORIES:
            found.append(f"line {line['id']}: unknown system or category")

    for b in spec["boundaries"]:
        name = f"boundary {b['id']}"
        if b["sideA"] not in SYSTEMS or b["sideB"] not in SYSTEMS:
            found.append(f"{name}: unknown system")
            continue
        if b["kind"] != expected_kind(b["sideA"], b["sideB"]):
            found.append(f"{name}: kind {b['kind']} is not {expected_kind(b['sideA'], b['sideB'])}")
        if b["passage"] not in ALLOWED_PASSAGES.get(b["kind"], set()):
            found.append(f"{name}: passage {b['passage']} not allowed for {b['kind']}")
        between = b["between"]
        if not between or len(between) > 2 or len(set(between)) != len(between):
            found.append(f"{name}: between {between}")
        if b["passage"] in COASTING:
            lo, hi = spec["acDcDeadSectionMetres"] if b["kind"] == "acDcDeadSection" else spec["phaseBreakMetres"]
            if not lo <= b["neutralSectionMetres"] <= hi:
                found.append(f"{name}: {b['neutralSectionMetres']} m outside {lo}–{hi}")
            if len(between) != 2:
                found.append(f"{name}: a coasting section lies between two stations")
            if abs(b["gradeTenthsPermille"]) > spec["maxGrade"]:
                found.append(f"{name}: grade {b['gradeTenthsPermille']} too steep")
            if b["lineSpeedKmh"] <= 0 or b["minimumExitKmh"] <= 0 or b["minimumExitKmh"] >= b["lineSpeedKmh"]:
                found.append(f"{name}: speeds {b['lineSpeedKmh']}/{b['minimumExitKmh']}")
        elif b["passage"] == "groundSwitchedChangeover":
            if b["neutralSectionMetres"] != 0:
                found.append(f"{name}: a ground-switched section has no dead wire")
            if b["lineSpeedKmh"] <= 0 or b["minimumExitKmh"] != 0:
                found.append(f"{name}: speeds {b['lineSpeedKmh']}/{b['minimumExitKmh']}")
            if len(between) != 2:
                found.append(f"{name}: a changeover section lies between two stations")
        else:
            if b["neutralSectionMetres"] != 0:
                found.append(f"{name}: no section length where nothing coasts")
            if b["gradeTenthsPermille"] != 0:
                found.append(f"{name}: no grade where nothing coasts")
            if b["lineSpeedKmh"] != 0 or b["minimumExitKmh"] != 0:
                found.append(f"{name}: no speeds where nothing coasts")
            if b["geometry"] != "verified":
                found.append(f"{name}: nothing to measure, so geometry is verified")
        crossers = [p for p in spec["profiles"] if b["kind"] == "electrifiedEnd" or not p["selfPowered"]]
        if b["passage"] != "notPassable" and not any(not crossing_blockers(p, b) for p in crossers):
            found.append(f"{name}: no fleet crosses it")
        if not any(crossing_blockers(p, b) for p in spec["profiles"]):
            found.append(f"{name}: no fleet is kept from it")

    rot_lo, rot_hi = spec["rotatingMassPercent"]
    for p in spec["profiles"]:
        name = f"profile {p['id']}"
        needed = {SYSTEMS[s][3] for s in p["systems"] if s in SYSTEMS and SYSTEMS[s][3]}
        if needed != set(p["collectors"]):
            found.append(f"{name}: collectors {p['collectors']} do not match its systems")
        if "nonElectrified" in p["systems"] or (not p["systems"] and not p["selfPowered"]):
            found.append(f"{name}: no power")
        if not rot_lo <= p["rotatingMassPercent"] <= rot_hi or p["maxKmh"] <= 0 or p["lengthMetres"] <= 0:
            found.append(f"{name}: numbers out of range")
        if p["resistance"] not in spec["resistance"]:
            found.append(f"{name}: unknown resistance {p['resistance']}")
        keys = p["modelKeys"]
        if any(not key for key in keys) or len(set(keys)) != len(keys):
            found.append(f"{name}: empty or repeated model key")
        if repo_keys is not None:
            for key in keys:
                if key not in repo_keys:
                    found.append(f"{name}: model key {key} is not in the game")
        if not p["examples"]:
            found.append(f"{name}: no example series")

    profiles = {p["id"]: p for p in spec["profiles"]}
    boundaries = {b["id"]: b for b in spec["boundaries"]}
    for case in spec["cases"]:
        profile, boundary = profiles.get(case["profile"]), boundaries.get(case["boundary"])
        if profile is None or boundary is None:
            found.append(f"case {case['id']}: unknown profile or boundary")
            continue
        got = assess(spec, profile, boundary, case["fromSideA"], case["entryKmh"], case["poweredInside"],
                     case.get("gradeOverride"))
        if got != case["expected"]:
            found.append(f"case {case['id']}: engine says {got}, the spec {case['expected']}")
    return found


def coverage_problems(spec):
    """What the reference cases must cover: every verdict, every kind."""
    found = []
    verdicts = {case["expected"].split(":")[0] for case in spec["cases"]}
    for verdict in ["blocked", "overspeed", "groundSwitched", "selfPowered", "powered", "clear",
                    "accelerate", "prohibited"]:
        if verdict not in verdicts:
            found.append(f"no reference case ends {verdict}")
    boundaries = {b["id"]: b for b in spec["boundaries"]}
    kinds = {boundaries[c["boundary"]]["kind"] for c in spec["cases"] if c["boundary"] in boundaries}
    for kind in ALLOWED_PASSAGES:
        if kind not in kinds:
            found.append(f"no reference case at a {kind}")
    return found


def engine_problems(text):
    found = []
    for needle in ["stepFactor: Int64 = 196_133", "searchCeilingKmh = 400", "* 25_000_000 / 324",
                   "* 324 / 25_000_000"]:
        if needle not in text:
            found.append(f"engine: {needle!r} not found; Python's step would differ")
    return found


def repo_model_keys():
    keys = set()
    for path in PRESENTATION.glob("Map3D*.swift"):
        text = path.read_text(encoding="utf-8")
        keys.update(re.findall(r'static let (?:key|setKey) = "([^"]+)"', text))
    if NAGOYA_TIMETABLE.exists():
        keys.update(re.findall(r'modelKey: "([^"]+)"', NAGOYA_TIMETABLE.read_text(encoding="utf-8")))
    return keys


def privacy_problems(paths):
    found = []
    for path in paths:
        text = Path(path).read_text(encoding="utf-8")
        for word in FORBIDDEN_WORDS:
            if word in text:
                found.append(f"{Path(path).name}: contains a private word")
    return found


# MARK: - Self-test


def selftest():
    base = load_spec()
    keys = repo_model_keys()
    results = []

    def expect(name, condition):
        results.append((name, bool(condition)))

    def mutated(change):
        spec = copy.deepcopy(base)
        change(spec)
        return problems(spec, keys)

    def boundary(spec, identifier):
        return next(b for b in spec["boundaries"] if b["id"] == identifier)

    def profile(spec, identifier):
        return next(p for p in spec["profiles"] if p["id"] == identifier)

    expect("spec has no problems", problems(base, keys) == [])
    expect("reference cases cover every verdict and kind", coverage_problems(base) == [])
    expect("isqrt floor", [math.isqrt(n) for n in (0, 1, 15, 16, 17)] == [0, 1, 3, 4, 4])
    expect("tdiv truncates like Swift", (tdiv(-7, 2), tdiv(7, -2), tdiv(7, 2)) == (-3, -3, 3))
    flat = coast(100, 0, 0, base["resistance"]["commuterEMU"], 108)
    expect("no distance keeps the speed", flat == (100, None))
    level = coast(100, 400, 0, base["resistance"]["commuterEMU"], 108)
    up = coast(100, 400, 100, base["resistance"]["commuterEMU"], 108)
    down = coast(100, 400, -100, base["resistance"]["commuterEMU"], 108)
    expect("uphill loses more than level, downhill less", up[0] < level[0] < down[0])
    stall = coast(10, 500, 200, base["resistance"]["commuterEMU"], 108)
    expect("slow and uphill stalls inside", stall[0] == 0 and stall[1] is not None and stall[1] < 500)
    expect("dead section 415 at Moji is clear", assess(base, profile(base, "acdc-60hz-emu"),
                                                       boundary(base, "moji"), True, 70, False).startswith("clear:"))
    expect("JR Kyushu 815 cannot reach 1,500 V", "unsupportedVoltage-1500" in crossing_blockers(
        profile(base, "kyushu-ac60-emu"), boundary(base, "moji")))
    expect("E5 lacks 60 Hz", crossing_blockers(profile(base, "shinkansen-50hz"),
                                                boundary(base, "karuizawa-sakudaira")) == ["unsupportedFrequency-60"])
    expect("N1000 cannot reach Tsurumai", "boundaryClosed" in crossing_blockers(
        profile(base, "third-rail-600"), boundary(base, "nagoya-fushimi")))
    expect("diesel crosses the end of the wire", assess(base, profile(base, "diesel"),
                                                        boundary(base, "sandiaoling"), True, 30, False) == "selfPowered")
    expect("powering inside is forbidden", assess(base, profile(base, "tra-ac25-emu"),
                                                  boundary(base, "tra-qidu"), True, 60, True) == "powered")

    expect("duplicate boundary id", any("duplicate id" in p for p in mutated(
        lambda s: s["boundaries"].append(copy.deepcopy(s["boundaries"][0])))))
    expect("duplicate boundary place", any("same place" in p for p in mutated(
        lambda s: boundary(s, "tra-qidu").update(between=["竹北", "新竹"], line="縱貫線"))))
    expect("wrong kind", any("kind" in p for p in mutated(
        lambda s: boundary(s, "moji").update(kind="phaseBreak"))))
    expect("wrong passage", any("passage" in p for p in mutated(
        lambda s: boundary(s, "ikoma").update(passage="driverNotchOff"))))
    expect("dead section too short", any("outside" in p for p in mutated(
        lambda s: boundary(s, "moji").update(neutralSectionMetres=60))))
    expect("phase break too long", any("outside" in p for p in mutated(
        lambda s: boundary(s, "tra-hsinchu").update(neutralSectionMetres=400))))
    expect("exit speed above line speed", any("speeds" in p for p in mutated(
        lambda s: boundary(s, "tra-hsinchu").update(minimumExitKmh=140))))
    expect("too few boundaries", any("boundaries, not" in p for p in mutated(
        lambda s: s.update(boundaries=s["boundaries"][:8]))))
    expect("system without a line", any("no line" in p for p in mutated(
        lambda s: s.update(lines=[l for l in s["lines"] if l["system"] != "dc600ThirdRail"]))))
    expect("system without a fleet", any("no fleet runs" in p for p in mutated(
        lambda s: s.update(profiles=[p for p in s["profiles"] if p["id"] != "third-rail-600"]))))
    expect("boundary nobody crosses", any("no fleet crosses" in p for p in mutated(
        lambda s: s.update(profiles=[p for p in s["profiles"] if p["id"] not in
                                     ("acdc-60hz-emu", "triple-current-locomotive")]))))
    expect("collectors that do not match", any("collectors" in p for p in mutated(
        lambda s: profile(s, "third-rail-600").update(collectors=["pantograph"]))))
    expect("unknown model key", any("not in the game" in p for p in mutated(
        lambda s: profile(s, "shinkansen-60hz")["modelKeys"].append("n800x"))))
    expect("changed reference result", any("engine says" in p for p in mutated(
        lambda s: s["cases"][0].update(expected="clear:1"))))
    expect("changed engine constant", engine_problems("stepFactor: Int64 = 196_000") != [])
    expect("ground-switched with dead wire", any("no dead wire" in p for p in mutated(
        lambda s: boundary(s, "fujikawa").update(neutralSectionMetres=50))))
    expect("an end of wire with a guessed geometry", any("geometry" in p for p in mutated(
        lambda s: boundary(s, "kinosakionsen").update(geometry="gameDefault"))))
    expect("pending lists every default", len(pending_items(base)) == len(base["extraPending"]) + sum(
        (b["location"] != "verified") + (b["geometry"] != "verified") for b in base["boundaries"]))
    expect("privacy scan finds a planted word", privacy_problems_text("x " + FORBIDDEN_WORDS[0]) != [])

    failed = [name for name, ok in results if not ok]
    for name, ok in results:
        print(("ok    " if ok else "FAIL  ") + name)
    print(f"{len(results) - len(failed)}/{len(results)} self-test cases passed")
    return 0 if not failed else 1


def privacy_problems_text(text):
    return [word for word in FORBIDDEN_WORDS if word in text]


# MARK: - CLI


def check():
    spec = load_spec()
    found = problems(spec, repo_model_keys())
    found += coverage_problems(spec)
    found += engine_problems(ENGINE_SWIFT.read_text(encoding="utf-8"))
    found += privacy_problems([SPEC_SWIFT, ENGINE_SWIFT, Path(__file__).resolve()])
    if found:
        for problem in found:
            print(problem)
        return 1
    print(f"OK: decision {spec['decision']}, {len(spec['lines'])} lines, {len(spec['boundaries'])} boundaries, "
          f"{len(spec['profiles'])} fleets, {len(spec['cases'])} reference cases, "
          f"{len(pending_items(spec))} pending items")
    return 0


def print_cases():
    spec = load_spec()
    profiles = {p["id"]: p for p in spec["profiles"]}
    boundaries = {b["id"]: b for b in spec["boundaries"]}
    for case in spec["cases"]:
        got = assess(spec, profiles[case["profile"]], boundaries[case["boundary"]], case["fromSideA"],
                     case["entryKmh"], case["poweredInside"], case.get("gradeOverride"))
        mark = "  " if got == case["expected"] else "≠ "
        print(f"{mark}{case['id']}: {got} (spec {case['expected']})")
    return 0


def print_pending():
    for scope, field in pending_items(load_spec()):
        print(f"{scope}|{field}")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="audit the spec; exit 1 on any problem")
    group.add_argument("--selftest", action="store_true", help="run the auditor's own cases")
    group.add_argument("--cases", action="store_true", help="print every reference case's verdict")
    group.add_argument("--pending", action="store_true", help="print what is still to verify")
    args = parser.parse_args(argv)
    if args.check:
        return check()
    if args.selftest:
        return selftest()
    if args.cases:
        return print_cases()
    return print_pending()


if __name__ == "__main__":
    sys.exit(main())
