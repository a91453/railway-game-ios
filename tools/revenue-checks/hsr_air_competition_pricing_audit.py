#!/usr/bin/env python3
"""Decision 1578: independent audit of the HSR / air competition pricing contract.

Reads the literals of `Sources/GamePresentation/HSRAirCompetitionPricingSpec.swift`
(constants, tier and pattern rules, fare brackets, the time-ratio share curve,
sources and the 28 pinned cases), prices every case with its own integer
implementation of the tiered fares, the generalised journey time with the
3.01 delay weight, the share curve, the fare tolerance and the typhoon
diversion, and checks the result character for character against the Swift
`expected` strings, the tables of `docs/decisions/1578.md` and the pinned
digest. It also checks the natural curve's distance bands (rail at least
85 per cent up to 300 km, 60 to 82 per cent from 500 to 800 km, about half
at 1,300 km, air at least 70 per cent from 1,600 km).

    --check       the comparison above, plus source hygiene (exit 1 on any difference)
    --selftest    this tool's own tests (rules, rounding, tamper detection)
    --pending     the game defaults still to be checked against a source
    --signatures  print the signatures this tool computes (for pinning)

Standard library only; integers only.
"""

import argparse
import copy
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GamePresentation/HSRAirCompetitionPricingSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/HSRAirCompetitionPricingEngine.swift"
TESTS = ROOT / "Tests/GamePresentationTests/HSRAirCompetitionPricingTests.swift"
DOC = ROOT / "docs/decisions/1578.md"

KV = re.compile(r'(\w+): ("(?:[^"\\]|\\.)*"|-?[0-9][0-9_]*|\.\w+|true|false|nil)')
RECORD_LINE = re.compile(r'^\s*(HSRAirCompetitionPricing\w+)\((.*)\),?\s*\Z')
CONSTANT = re.compile(r'static let (\w+) = (-?[0-9][0-9_]*)[ \t]*(?=\n|\Z)')
FLOAT_TOKENS = re.compile(r'\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal|NSDecimalNumber)\b')
DOLLAR = chr(36)
FORBIDDEN = (
    "@" + "claude", "/Us" + "ers/", "chien" + "linyeh", "railway-assets" + "-private",
    "railway-reference" + "-private", "duet" + "-ultra", "Swift" + "RailMac", "upd" + "ate/",
    "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean",
)
DISTANCE_SWEEP = range(150, 3001, 10)


class Reject(Exception):
    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


# MARK: - Parsing the Swift literals

def value(raw):
    if raw.startswith('"'):
        return raw[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    if raw.startswith("."):
        return raw[1:]
    if raw in ("true", "false"):
        return raw == "true"
    if raw == "nil":
        return None
    return int(raw.replace("_", ""))


def fields(text):
    return {m.group(1): value(m.group(2)) for m in KV.finditer(text)}


def parse_cases(text):
    cases = []
    for block in re.findall(r'HSRAirCompetitionPricingCase\((.*?expected: "(?:[^"\\]|\\.)*")\s*\)', text, re.S):
        cases.append(fields(block))
    return cases


def parse_spec(text):
    registry = {"constants": {}, "tierRules": {}, "patternRules": {}, "fareBrackets": [],
                "airFareBrackets": [], "sharePoints": [], "provenance": []}
    constants_text = text.split("enum HSRAirCompetitionPricingConstants", 1)[1].split("// MARK: - Registry records", 1)[0]
    for name, raw in CONSTANT.findall(constants_text):
        registry["constants"][name] = value(raw)
    head, _, rest = text.partition("static let standardScenarios")
    scenarios_text, _, audit_text = rest.partition("static let standardAuditCases")
    for line in head.splitlines():
        match = RECORD_LINE.match(line)
        if not match:
            continue
        kind, record = match.group(1), fields(match.group(2))
        if kind == "HSRAirCompetitionPricingTierRule":
            registry["tierRules"][record["tier"]] = record
        elif kind == "HSRAirCompetitionPricingPatternRule":
            registry["patternRules"][(record["tier"], record["pattern"])] = record
        elif kind == "HSRAirCompetitionPricingFareBracket":
            registry["fareBrackets"].append(record)
        elif kind == "HSRAirCompetitionPricingAirFareBracket":
            registry["airFareBrackets"].append(record)
        elif kind == "HSRAirCompetitionPricingSharePoint":
            registry["sharePoints"].append(record)
        elif kind == "HSRAirCompetitionPricingProvenance":
            registry["provenance"].append(record)
    digest = re.search(r'static let expectedDigest = "([^"]*)"', text)
    return registry, parse_cases(scenarios_text), parse_cases(audit_text), digest.group(1) if digest else None


# MARK: - The rules, written again

def ceil_div(n, d):
    return (n + d - 1) // d


def round_up(units, step):
    return ceil_div(units, step) * step


def tapered_hundredths(brackets, km):
    """Sum of km in each bracket times its rate per 100 km."""
    total, start = 0, 0
    for bracket in brackets:
        end = bracket["upToKm"]
        if km > start:
            total += (min(km, end) - start) * bracket["unitsPer100Km"]
        start = end
    return total


def brackets_of(registry, tier, part):
    return [b for b in registry["fareBrackets"] if b["tier"] == tier and b["part"] == part]


def rail_fare(registry, tier, pattern, km):
    c = registry["constants"]
    rule = registry["tierRules"][tier]
    pattern_rule = registry["patternRules"][(tier, pattern)]
    step = c["fareRoundingUnits"]
    base_raw = ceil_div(tapered_hundredths(brackets_of(registry, tier, "base"), km), c["bracketKm"])
    base = max(rule["minimumBaseFare"], round_up(base_raw, step))
    surcharge_brackets = brackets_of(registry, tier, "surcharge")
    surcharge = 0
    if surcharge_brackets:
        raw = tapered_hundredths(surcharge_brackets, km) * pattern_rule["surchargePermille"]
        surcharge_raw = ceil_div(raw, c["bracketKm"] * c["permilleDenominator"])
        surcharge = max(rule["minimumSurcharge"], round_up(surcharge_raw, step))
    return base + surcharge


def air_fare(registry, km):
    c = registry["constants"]
    raw = ceil_div(tapered_hundredths(registry["airFareBrackets"], km), c["bracketKm"])
    return round_up(c["airBaseFare"] + raw, c["fareRoundingUnits"])


def delay_penalty(registry, minutes):
    c = registry["constants"]
    return (minutes * c["delayWeightPermille"] + c["permilleDenominator"] // 2) // c["permilleDenominator"]


def effective_tolerance(registry, delay):
    c = registry["constants"]
    bonus = c["punctualBonusPermille"] if delay <= c["punctualDelayMinutes"] else 0
    raw = c["fareTolerancePermille"] + bonus - delay_penalty(registry, delay) * c["tolerancePerPenaltyMinutePermille"]
    return max(c["toleranceFloorPermille"], raw)


def time_share(registry, ratio):
    points = registry["sharePoints"]
    if ratio <= points[0]["ratioPermille"]:
        return points[0]["railBps"]
    for a, b in zip(points, points[1:]):
        if ratio <= b["ratioPermille"]:
            drop = (ratio - a["ratioPermille"]) * (a["railBps"] - b["railBps"]) // (b["ratioPermille"] - a["ratioPermille"])
            return a["railBps"] - drop
    return points[-1]["railBps"]


def in_vehicle(km, speed):
    return ceil_div(km * 60, speed)


def validate(registry, case):
    c = registry["constants"]
    tier_rule = registry["tierRules"].get(case["tier"])
    if tier_rule is None or case["km"] < 1 or case["km"] > c["maxKm"] or case["km"] > tier_rule["maxKm"]:
        raise Reject("distanceOutOfRange")
    if (case["tier"], case["pattern"]) not in registry["patternRules"]:
        raise Reject("patternNotOffered")
    if case["rival"] == "domesticAir":
        if case["rivalTier"] is not None or case["rivalPattern"] is not None or case["km"] < c["airMinimumKm"]:
            raise Reject("rivalNotOffered")
    else:
        rival_rule = registry["tierRules"].get(case["rivalTier"])
        if (rival_rule is None or case["rivalPattern"] is None or case["km"] > rival_rule["maxKm"]
                or (case["rivalTier"], case["rivalPattern"]) not in registry["patternRules"]):
            raise Reject("rivalNotOffered")
    for key in ("railInVehicleMinutes", "rivalInVehicleMinutes", "railDelayMinutes", "rivalDelayMinutes"):
        if case[key] < 0 or case[key] > c["maxMinutes"]:
            raise Reject("invalidMinutes")
    for key in ("railFare", "rivalFare"):
        if case[key] < 0 or case[key] > c["maxFare"]:
            raise Reject("invalidFare")
    if case["rivalCancelPermille"] < 0 or case["rivalCancelPermille"] > c["permilleDenominator"]:
        raise Reject("invalidPermille")
    if case["dailyTrips"] < 0 or case["dailyTrips"] > c["maxDailyTrips"]:
        raise Reject("invalidTrips")


def quote(registry, case):
    validate(registry, case)
    c = registry["constants"]
    pm, total_bps = c["permilleDenominator"], c["bpsTotal"]
    km = case["km"]
    rail_ref = rail_fare(registry, case["tier"], case["pattern"], km)
    rail_offer = case["railFare"] or rail_ref
    rail_ivt = case["railInVehicleMinutes"] or in_vehicle(km, registry["patternRules"][(case["tier"], case["pattern"])]["averageKmPerHour"])
    rail_pen = delay_penalty(registry, case["railDelayMinutes"])
    rail_gen = registry["tierRules"][case["tier"]]["stationAccessMinutes"] + rail_ivt + rail_pen
    rival_pen = delay_penalty(registry, case["rivalDelayMinutes"])
    if case["rival"] == "domesticAir":
        rival_ref = air_fare(registry, km)
        rival_gen = c["airAccessMinutes"] + c["airTaxiMinutes"] + in_vehicle(km, c["airCruiseKmPerHour"]) + rival_pen
    else:
        rival_ref = rail_fare(registry, case["rivalTier"], case["rivalPattern"], km)
        speed = registry["patternRules"][(case["rivalTier"], case["rivalPattern"])]["averageKmPerHour"]
        rival_ivt = case["rivalInVehicleMinutes"] or in_vehicle(km, speed)
        rival_gen = registry["tierRules"][case["rivalTier"]]["stationAccessMinutes"] + rival_ivt + rival_pen
    rival_offer = case["rivalFare"] or rival_ref
    ratio = rail_gen * pm // rival_gen
    base_share = time_share(registry, ratio)
    rail_tol = effective_tolerance(registry, case["railDelayMinutes"])
    rival_tol = effective_tolerance(registry, case["rivalDelayMinutes"])
    rail_excess = max(0, rail_offer * pm // rail_ref - rail_tol)
    rival_excess = max(0, rival_offer * pm // rival_ref - rival_tol)
    shift = c["shareShiftBpsPerPermille"]
    priced = min(total_bps, max(0, base_share - rail_excess * shift + rival_excess * shift))
    cancelled = (total_bps - priced) * case["rivalCancelPermille"] // pm
    diverted = cancelled * c["typhoonDivertPermille"] // pm
    rail_keep = priced + diverted
    rival_keep = total_bps - priced - cancelled
    keep = rail_keep + rival_keep
    if keep == 0:
        rail_bps = 0
    else:
        rail_bps = (rail_keep * total_bps + keep // 2) // keep
    rival_bps = total_bps - rail_bps
    weighted = rail_excess * base_share + rival_excess * (total_bps - base_share)
    suppression = min(c["maxDemandSuppressionPermille"], weighted // (c["suppressionDivisor"] * total_bps))
    demand = (pm - suppression) * keep // total_bps
    travelling = case["dailyTrips"] * demand // pm
    rail_trips = travelling * rail_bps // total_bps
    rival_trips = travelling - rail_trips
    lost = case["dailyTrips"] - travelling
    revenue = rail_trips * rail_offer
    step = c["fareRoundingUnits"]
    ceiling = rail_ref * rail_tol // pm // step * step
    sat = c["satisfactionBasePermille"]
    if case["railDelayMinutes"] <= c["punctualDelayMinutes"]:
        sat += c["satisfactionPunctualBonusPermille"]
    sat -= rail_pen * c["satisfactionPerPenaltyMinutePermille"]
    sat -= rail_excess // c["satisfactionExcessDivisor"]
    sat = min(pm, max(0, sat))
    return {
        "km": km, "railFare": rail_offer, "rivalFare": rival_offer, "railRef": rail_ref, "rivalRef": rival_ref,
        "railPen": rail_pen, "rivalPen": rival_pen, "railGen": rail_gen, "rivalGen": rival_gen, "ratio": ratio,
        "timeShare": base_share, "railTol": rail_tol, "rivalTol": rival_tol, "railBps": rail_bps, "rivalBps": rival_bps,
        "demand": demand, "railTrips": rail_trips, "rivalTrips": rival_trips, "lost": lost, "revenue": revenue,
        "ceiling": ceiling, "sat": sat,
    }


def signature_of(q):
    return (f"km={q['km']} fare={q['railFare']}/{q['rivalFare']} ref={q['railRef']}/{q['rivalRef']}"
            f" pen={q['railPen']}/{q['rivalPen']} gen={q['railGen']}/{q['rivalGen']} ratio={q['ratio']}"
            f" time={q['timeShare']} tol={q['railTol']}/{q['rivalTol']} share={q['railBps']}/{q['rivalBps']}"
            f" dem={q['demand']} trips={q['railTrips']}/{q['rivalTrips']}/{q['lost']} rev={q['revenue']}"
            f" ceil={q['ceiling']} sat={q['sat']}")


def run_case(registry, case):
    try:
        return signature_of(quote(registry, case))
    except Reject as reject:
        return f"reject:{reject.reason}"


def natural_share(registry, km):
    case = {"tier": "highSpeedShinkansen", "pattern": "superExpress", "rival": "domesticAir",
            "rivalTier": None, "rivalPattern": None, "km": km, "railInVehicleMinutes": 0,
            "rivalInVehicleMinutes": 0, "railDelayMinutes": 0, "rivalDelayMinutes": 0, "railFare": 0,
            "rivalFare": 0, "rivalCancelPermille": 0, "dailyTrips": 0}
    return quote(registry, case)["railBps"]


def curve_problems(registry):
    problems = []
    previous = None
    for km in range(150, 3001, 50):
        share = natural_share(registry, km)
        if previous is not None and share > previous:
            problems.append(f"the natural rail share rises at {km} km")
        previous = share
    for km in DISTANCE_SWEEP:
        share = natural_share(registry, km)
        if km <= 300 and share < 8500:
            problems.append(f"{km} km: rail {share} bps, below 8500")
        if 500 <= km <= 800 and not 6000 <= share <= 8200:
            problems.append(f"{km} km: rail {share} bps, outside 6000...8200")
        if km >= 1600 and share > 3000:
            problems.append(f"{km} km: rail {share} bps, above 3000")
    crossing = natural_share(registry, 1300)
    if not 4800 <= crossing <= 5200:
        problems.append(f"1300 km: rail {crossing} bps, not about half")
    first_half = next((km for km in DISTANCE_SWEEP if natural_share(registry, km) <= 5000), None)
    if first_half is None or not 1250 <= first_half <= 1350:
        problems.append(f"the rail share first reaches half at {first_half} km, not near 1300")
    return problems


def fnv1a64(text):
    digest = 0xCBF29CE484222325
    for byte in text.encode("utf-8"):
        digest ^= byte
        digest = (digest * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return f"{digest:016x}"


def doc_rows(doc_text):
    rows = {}
    for match in re.finditer(r'^\| `([a-z0-9-]+)` \| [^|]* \| `([^`]*)` \|(?=\n|\Z)', doc_text, re.M):
        rows[match.group(1)] = match.group(2)
    return rows


def hygiene_problems(texts):
    problems = []
    for name, text in texts:
        for number, line in enumerate(text.splitlines(), 1):
            if DOLLAR in line:
                problems.append(f"{name}:{number} has a dollar sign")
            for word in FORBIDDEN:
                if word in line:
                    problems.append(f"{name}:{number} has a forbidden word")
    return problems


def check(spec_text, doc_text, engine_text, tests_text, audit_text):
    problems = []
    registry, scenarios, audits, digest = parse_spec(spec_text)
    if len(scenarios) != 12:
        problems.append(f"standardScenarios has {len(scenarios)} cases, not 12")
    if len(audits) != 16:
        problems.append(f"standardAuditCases has {len(audits)} cases, not 16")
    if len(registry["tierRules"]) != 4:
        problems.append("there are not four rail tiers")
    if registry["constants"].get("delayWeightPermille") != 3010:
        problems.append("the delay weight is not 3010 permille")
    if registry["constants"].get("bpsTotal") != 10000:
        problems.append("the share total is not 10000 bps")
    cases = scenarios + audits
    ids = [case["id"] for case in cases]
    if len(set(ids)) != len(ids):
        problems.append("a case id is used twice")
    rows = doc_rows(doc_text)
    computed = []
    for case in cases:
        signature = run_case(registry, case)
        computed.append(signature)
        if signature != case["expected"]:
            problems.append(f"{case['id']}: Swift expects {case['expected']!r}, the audit computes {signature!r}")
        if rows.get(case["id"]) != signature:
            problems.append(f"{case['id']}: the decision's table says {rows.get(case['id'])!r}, the audit computes {signature!r}")
        if not signature.startswith("reject:"):
            q = quote(registry, case)
            if q["railBps"] + q["rivalBps"] != 10000:
                problems.append(f"{case['id']}: shares do not add up to 10000")
            if q["railTrips"] + q["rivalTrips"] + q["lost"] != case["dailyTrips"]:
                problems.append(f"{case['id']}: trips do not add up")
    whole = fnv1a64("\n".join(computed))
    if digest != whole:
        problems.append(f"expectedDigest is {digest!r}, the audit computes {whole!r}")
    if f"`{whole}`" not in doc_text:
        problems.append(f"the decision does not pin the digest `{whole}`")
    for key in (p["key"] for p in registry["provenance"] if p["kind"] == "gameDefault"):
        if f"`{key}`" not in doc_text:
            problems.append(f"the decision does not list the game default `{key}`")
    problems += curve_problems(registry)
    for name, text in (("Spec", spec_text), ("Engine", engine_text), ("Tests", tests_text)):
        imports = sorted(set(re.findall(r'^import (\w+)', text, re.M)))
        allowed = ["Foundation"] if name != "Tests" else ["Foundation", "XCTest"]
        if imports != allowed:
            problems.append(f"{name} imports {imports}, only {allowed} allowed")
        if name == "Tests" and "@testable import GamePresentation" not in text:
            problems.append("Tests does not import GamePresentation")
    for name, text in (("Spec", spec_text), ("Engine", engine_text)):
        for number, line in enumerate(text.splitlines(), 1):
            code = line.split("//")[0]
            if FLOAT_TOKENS.search(code):
                problems.append(f"{name}:{number} uses a floating or decimal type")
    problems += hygiene_problems((("Spec", spec_text), ("Engine", engine_text), ("Tests", tests_text),
                                  ("Decision", doc_text), ("Audit", audit_text)))
    if "Sendable" not in spec_text or "HSRAirCompetitionPricingRegistry" not in engine_text:
        problems.append("the Spec or the Engine lost its main types")
    return problems, computed, whole


# MARK: - Self-test

def selftest():
    spec_text = SPEC.read_text(encoding="utf-8")
    registry, scenarios, audits, _ = parse_spec(spec_text)
    assert fnv1a64("") == "cbf29ce484222325"
    assert fnv1a64("a") == "af63dc4c8601ec8c"
    assert ceil_div(0, 7) == 0 and ceil_div(1, 7) == 1 and ceil_div(7, 7) == 1 and ceil_div(8, 7) == 2
    assert round_up(14071, 10) == 14080 and round_up(14080, 10) == 14080

    # The 3.01 delay weight, rounded half up.
    assert delay_penalty(registry, 0) == 0
    assert delay_penalty(registry, 1) == 3
    assert delay_penalty(registry, 12) == 36
    assert delay_penalty(registry, 50) == 151
    assert delay_penalty(registry, 49) == 147

    # Reliability moves the fare tolerance.
    assert effective_tolerance(registry, 0) == 1250
    assert effective_tolerance(registry, 1) == 1235
    assert effective_tolerance(registry, 2) == 1120
    assert effective_tolerance(registry, 12) == 970
    assert effective_tolerance(registry, 600) == 600

    # Every tier's marginal rate per kilometre never rises.
    for tier, rule in registry["tierRules"].items():
        for part in ("base", "surcharge"):
            brackets = brackets_of(registry, tier, part)
            if not brackets:
                continue
            assert brackets[-1]["upToKm"] == rule["maxKm"], (tier, part)
            steps = [tapered_hundredths(brackets, km + 1) - tapered_hundredths(brackets, km) for km in range(rule["maxKm"])]
            assert all(b <= a for a, b in zip(steps, steps[1:])), (tier, part)

    # The tiers' fares rise with the tier at the same distance.
    order = [("commuterLocal", "allStop"), ("rapidRegional", "allStop"), ("limitedExpress", "allStop"),
             ("highSpeedShinkansen", "allStop"), ("highSpeedShinkansen", "semiFast"), ("highSpeedShinkansen", "superExpress")]
    fares = [rail_fare(registry, t, p, 100) for t, p in order]
    assert fares == sorted(fares) and len(set(fares)) == len(fares), fares

    # The curve's points, read exactly.
    assert time_share(registry, 0) == 9900
    assert time_share(registry, 800) == 8500
    assert time_share(registry, 1760) == 5000
    assert time_share(registry, 99999) == 300
    assert not curve_problems(registry), curve_problems(registry)

    cases = {case["id"]: case for case in scenarios + audits}
    base = quote(registry, cases["s02-tokyo-shin-osaka-515"])
    shock = quote(registry, cases["s07-tokyo-osaka-delay-12-shock"])
    assert shock["railPen"] == 36 and shock["railGen"] == base["railGen"] + 36
    assert shock["railBps"] < base["railBps"] and shock["ceiling"] < base["ceiling"] and shock["sat"] < base["sat"]

    # Rejections.
    bad = dict(cases["s02-tokyo-shin-osaka-515"])
    bad["km"] = 0
    assert run_case(registry, bad) == "reject:distanceOutOfRange"
    bad = dict(cases["c01-local-vs-rapid-40"], km=151)
    assert run_case(registry, bad) == "reject:distanceOutOfRange"
    bad = dict(cases["s02-tokyo-shin-osaka-515"], railDelayMinutes=-1)
    assert run_case(registry, bad) == "reject:invalidMinutes"
    bad = dict(cases["s02-tokyo-shin-osaka-515"], rivalFare=-1)
    assert run_case(registry, bad) == "reject:invalidFare"
    bad = dict(cases["s02-tokyo-shin-osaka-515"], rivalCancelPermille=1001)
    assert run_case(registry, bad) == "reject:invalidPermille"
    bad = dict(cases["s02-tokyo-shin-osaka-515"], dailyTrips=-1)
    assert run_case(registry, bad) == "reject:invalidTrips"
    bad = dict(cases["s12-taipei-taichung-hsr-vs-tra"], rivalPattern="semiFast")
    assert run_case(registry, bad) == "reject:rivalNotOffered"

    # Tampering with a rule is noticed.
    tampered = copy.deepcopy(registry)
    tampered["constants"]["delayWeightPermille"] = 3000
    assert delay_penalty(tampered, 12) == 36 and delay_penalty(tampered, 50) == 150
    tampered = copy.deepcopy(registry)
    tampered["sharePoints"][4]["railBps"] = 6000
    assert curve_problems(tampered)

    # Tampering with the Swift expected string or the decision is caught.
    doc_text = DOC.read_text(encoding="utf-8")
    engine_text = ENGINE.read_text(encoding="utf-8")
    tests_text = TESTS.read_text(encoding="utf-8")
    audit_text = Path(__file__).read_text(encoding="utf-8")
    problems, computed, _ = check(spec_text, doc_text, engine_text, tests_text, audit_text)
    assert not problems, problems
    first = computed[0]
    swapped = spec_text.replace(f'expected: "{first}"', f'expected: "{first} "', 1)
    assert any("Swift expects" in p for p in check(swapped, doc_text, engine_text, tests_text, audit_text)[0])
    swapped_doc = doc_text.replace(f"`{first}`", f"`{first} x`", 1)
    assert any("decision's table" in p for p in check(spec_text, swapped_doc, engine_text, tests_text, audit_text)[0])
    floaty = engine_text.replace("import Foundation", "import Foundation\nlet x: " + "Dou" + "ble = 1", 1)
    assert any("floating" in p for p in check(spec_text, doc_text, floaty, tests_text, audit_text)[0])
    dollar = engine_text + "\n// " + DOLLAR + "0\n"
    assert any("dollar" in p for p in check(spec_text, doc_text, dollar, tests_text, audit_text)[0])
    leaky = doc_text + "\n" + FORBIDDEN[1] + "\n"
    assert any("forbidden" in p for p in check(spec_text, leaky, engine_text, tests_text, audit_text)[0])
    print("selftest: OK")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--signatures", action="store_true")
    args = parser.parse_args(argv)
    spec_text = SPEC.read_text(encoding="utf-8")
    if args.selftest:
        return selftest()
    if args.pending:
        registry, _, _, _ = parse_spec(spec_text)
        pending = [p for p in registry["provenance"] if p["kind"] == "gameDefault"]
        for item in pending:
            print(f"{item['key']}: {item['note']}")
        print(f"{len(pending)} game defaults pending")
        return 0
    if args.signatures:
        registry, scenarios, audits, _ = parse_spec(spec_text)
        computed = []
        for case in scenarios + audits:
            signature = run_case(registry, case)
            computed.append(signature)
            print(f"{case['id']}\t{signature}")
        print(f"digest\t{fnv1a64(chr(10).join(computed))}")
        for km in (300, 345, 500, 515, 622, 800, 1069, 1250, 1300, 1350, 1600, 1800):
            print(f"natural\t{km}\t{natural_share(registry, km)}")
        return 0
    problems, computed, whole = check(
        spec_text, DOC.read_text(encoding="utf-8"), ENGINE.read_text(encoding="utf-8"),
        TESTS.read_text(encoding="utf-8"), Path(__file__).read_text(encoding="utf-8"))
    if problems:
        for problem in problems:
            print(f"FAIL {problem}")
        return 1
    print(f"check: OK ({len(computed)} cases, digest {whole})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
