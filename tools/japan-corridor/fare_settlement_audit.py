#!/usr/bin/env python3
"""Audits decision 1486's fare and settlement engine
(docs/decisions/1486.md) without building Swift.

Reads the tables written in
`Sources/GameCore/World/MultiRegionFareSettlementSpec.swift`
(`JapanFareTables`) and the engine in
`Sources/GameCore/World/MultiRegionFareSettlementEngine.swift`, and checks:

- every distance table starts at 0, its starts rise strictly, its rates
  are zero or more and never rise further out (cheaper the further);
- every charge table's ends rise strictly with only the last open, and
  its amounts are zero or more and never fall further out;
- with a port of the engine's rules: every class's fare never falls with
  distance, and at every distance up to the engine's longest
  local < limitedExpress <= shinkansenNonReserved < shinkansenReserved
  < shinkansenGreen, with and without the Nozomi supplement;
- no money in either file is a floating-point type (`Double`, `Float`,
  `CGFloat`, `Decimal` and the like, outside comments and strings);
- the engine keeps the largest remainder method's tie rule (the earlier
  part first);
- the largest remainder split, on 100 cases of prime totals and prime
  weights up to 2^61 - 1, adds up to the total exactly and equals an
  independent split on exact fractions;
- every value pinned in `Tests/GameCoreTests/MultiRegionFareSettlementTests.swift`
  (`auditPins`) is what this port computes.

    python3 -I tools/japan-corridor/fare_settlement_audit.py --check
    python3 -I tools/japan-corridor/fare_settlement_audit.py --selftest
    python3 -I tools/japan-corridor/fare_settlement_audit.py --pins

`--pins` prints the pinned values as Swift, for the test file.
"""

from __future__ import annotations

import argparse
import re
import sys
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GameCore/World/MultiRegionFareSettlementSpec.swift"
ENGINE = ROOT / "Sources/GameCore/World/MultiRegionFareSettlementEngine.swift"
TESTS = ROOT / "Tests/GameCoreTests/MultiRegionFareSettlementTests.swift"

DISTANCE_TABLES = ("conventionalBase", "shinkansenBase")
CHARGE_TABLES = ("limitedExpress", "shinkansenNonReserved", "green", "nozomiSupplement")
SCALARS = ("conventionalMinimumYen", "shinkansenMinimumYen", "reservedSeatYen")
CABINS = ("local", "limitedExpress", "shinkansenNonReserved", "shinkansenReserved", "shinkansenGreen")
SHINKANSEN = CABINS[2:]
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal|NSDecimalNumber)\b")
INT = r"-?[0-9][0-9_]*"

# The regions and portals of decision 1245 the journeys below cross.
NEIGHBOURS = {
    ("fukuoka", "jp-sanyo"), ("jp-sanyo", "jp-kansai"), ("jp-kansai", "jp-nagoya"),
    ("jp-nagoya", "jp-tokyo"), ("jp-kansai", "jp-hokuriku"),
}
REGION_ORDER = ("taiwan", "hongKong", "rovaniemi", "fukuoka", "jp-kansai", "jp-nagoya", "jp-tokyo", "jp-sanyo", "jp-hokuriku")


def number(text: str) -> int:
    return int(text.replace("_", ""))


def strip_comments_and_strings(source: str) -> str:
    source = re.sub(r"/\*.*?\*/", " ", source, flags=re.S)
    source = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', source)
    return re.sub(r"//[^\n]*", " ", source)


def table_body(source: str, name: str, element: str) -> str:
    match = re.search(rf"static let {name}: \[{element}\] = \[(.*?)\n    \]", source, flags=re.S)
    if not match:
        raise SystemExit(f"fare_settlement_audit: no table {name} of {element} in the spec")
    return match.group(1)


def parse_tables(source: str) -> dict:
    tables: dict = {}
    for name in DISTANCE_TABLES:
        body = table_body(source, name, "DistanceFareBracket")
        tables[name] = [
            (number(a), number(b))
            for a, b in re.findall(rf"DistanceFareBracket\(fromTenthsKm: ({INT}), milliYenPerTenthKm: ({INT})\)", body)
        ]
    for name in CHARGE_TABLES:
        body = table_body(source, name, "ExpressSurchargeStep")
        tables[name] = [
            (None if end == "nil" else number(end), number(yen))
            for end, yen in re.findall(rf"ExpressSurchargeStep\(upToTenthsKm: ({INT}|nil), yen: ({INT})\)", body)
        ]
    for name in SCALARS:
        match = re.search(rf"static let {name}: Int64 = ({INT})", source)
        if not match:
            raise SystemExit(f"fare_settlement_audit: no {name} in the spec")
        tables[name] = number(match.group(1))
    return tables


def parse_engine_limits(source: str) -> dict:
    limits = {}
    for name in ("maximumDistanceTenthsKm", "maximumLegs", "maximumPassPriceYen"):
        match = re.search(rf"static let {name}(?:: Int64)? = ({INT})", source)
        if not match:
            raise SystemExit(f"fare_settlement_audit: no {name} in the engine")
        limits[name] = number(match.group(1))
    return limits


# --- Table checks --------------------------------------------------------


def distance_issues(name: str, brackets: list) -> list[str]:
    if not brackets:
        return [f"{name}: empty"]
    issues = []
    if brackets[0][0] != 0:
        issues.append(f"{name}[0]: does not start at 0")
    for index, (start, rate) in enumerate(brackets):
        if rate < 0:
            issues.append(f"{name}[{index}]: negative rate")
        if index and start <= brackets[index - 1][0]:
            issues.append(f"{name}[{index}]: start does not rise")
        if index and rate > brackets[index - 1][1]:
            issues.append(f"{name}[{index}]: rate rises with distance")
    return issues


def charge_issues(name: str, steps: list) -> list[str]:
    if not steps:
        return [f"{name}: empty"]
    issues = []
    if steps[-1][0] is not None:
        issues.append(f"{name}: last step is not open")
    for index, (end, yen) in enumerate(steps):
        if yen < 0:
            issues.append(f"{name}[{index}]: negative amount")
        if end is None and index < len(steps) - 1:
            issues.append(f"{name}[{index}]: open step before the last")
        if index == 0 and end is not None and end <= 0:
            issues.append(f"{name}[0]: end not above 0")
        if index:
            previous_end, previous_yen = steps[index - 1]
            if end is not None and previous_end is not None and end <= previous_end:
                issues.append(f"{name}[{index}]: end does not rise")
            if yen < previous_yen:
                issues.append(f"{name}[{index}]: amount falls with distance")
    return issues


def table_issues(tables: dict) -> list[str]:
    issues = []
    for name in DISTANCE_TABLES:
        issues += distance_issues(name, tables[name])
    for name in CHARGE_TABLES:
        issues += charge_issues(name, tables[name])
    for name in SCALARS:
        if tables[name] < 0:
            issues.append(f"{name}: negative")
    return issues


# --- A port of the engine's rules -----------------------------------------


def distance_fare(distance: int, brackets: list, minimum: int) -> int:
    milli = 0
    for index, (start, rate) in enumerate(brackets):
        end = min(distance, brackets[index + 1][0]) if index + 1 < len(brackets) else distance
        if end <= start:
            break
        milli += (end - start) * rate
    yen = -(-milli // 1000)
    return max(-(-yen // 10) * 10, minimum)


def step(distance: int, steps: list) -> int:
    for end, yen in steps:
        if end is None or distance <= end:
            return yen
    return 0


def fare(tables: dict, distance: int, cabin: str, nozomi: bool) -> list[int]:
    """[base, express, green, nozomi, total], as `FareBreakdown`."""
    assert distance > 0 and (not nozomi or cabin in SHINKANSEN)
    if cabin in SHINKANSEN:
        base = distance_fare(distance, tables["shinkansenBase"], tables["shinkansenMinimumYen"])
    else:
        base = distance_fare(distance, tables["conventionalBase"], tables["conventionalMinimumYen"])
    green = 0
    if cabin == "local":
        express = 0
    elif cabin == "limitedExpress":
        express = step(distance, tables["limitedExpress"])
    elif cabin == "shinkansenNonReserved":
        express = step(distance, tables["shinkansenNonReserved"])
    elif cabin == "shinkansenReserved":
        express = step(distance, tables["shinkansenNonReserved"]) + tables["reservedSeatYen"]
    else:
        express = step(distance, tables["shinkansenNonReserved"])
        green = step(distance, tables["green"])
    supplement = step(distance, tables["nozomiSupplement"]) if nozomi and cabin in ("shinkansenReserved", "shinkansenGreen") else 0
    return [base, express, green, supplement, base + express + green + supplement]


def largest_remainder(total: int, weights: list[int]) -> list[int]:
    """The engine's split: whole shares, the rest by remainder, earlier first."""
    assert total >= 0 and weights and min(weights) >= 0 and sum(weights) > 0
    whole = sum(weights)
    parts = [total * w // whole for w in weights]
    remainders = [total * w % whole for w in weights]
    order = sorted(range(len(weights)), key=lambda i: (-remainders[i], i))
    for index in order[: total - sum(parts)]:
        parts[index] += 1
    return parts


def hamilton_fractions(total: int, weights: list[int]) -> list[int]:
    """The same method written apart, on exact fractions."""
    quotas = [Fraction(total * w, sum(weights)) for w in weights]
    floors = [q.numerator // q.denominator for q in quotas]
    left = total - sum(floors)
    ranked = sorted(range(len(weights)), key=lambda i: (quotas[i] - floors[i], -i), reverse=True)
    return [floors[i] + (1 if i in ranked[:left] else 0) for i in range(len(weights))]


def settle(tables: dict, legs: list[dict], cabin: str, nozomi: bool) -> dict:
    for index, leg in enumerate(legs):
        if index and leg["region"] != legs[index - 1]["region"]:
            pair = (legs[index - 1]["region"], leg["region"])
            assert pair in NEIGHBOURS or pair[::-1] in NEIGHBOURS, pair
    total_distance = sum(leg["distance"] for leg in legs)
    ticket = fare(tables, total_distance, cabin, nozomi)
    weights = [leg["distance"] for leg in legs]
    base = largest_remainder(ticket[0], weights)
    surcharge = largest_remainder(ticket[4] - ticket[0], weights)
    kinds = {"player": 0, "partner": 0, "external": 0}
    for index, leg in enumerate(legs):
        kind = "external" if not leg["unlocked"] else "player" if leg["player"] else "partner"
        kinds[kind] += base[index] + surcharge[index]
    return {
        "fare": ticket,
        "base": base,
        "surcharge": surcharge,
        "totals": [b + s for b, s in zip(base, surcharge)],
        "kinds": [kinds["player"], kinds["partner"], kinds["external"]],
    }


def settle_pass(price: int, issuing: str, rides: list[tuple[str, int]]) -> list[int]:
    ridden: dict[str, int] = {}
    for region, distance in rides:
        ridden[region] = ridden.get(region, 0) + distance
    if not ridden:
        return [price]
    regions = [r for r in REGION_ORDER if r in ridden]
    return largest_remainder(price, [ridden[r] for r in regions])


def money_from_yen(yen: int) -> int:
    quotient, remainder = divmod(yen * 125, 6)
    return quotient + 1 if remainder * 2 >= 6 else quotient


# --- The journeys and values the tests pin ---------------------------------


def leg(region: str, operator: str, distance: int, player: bool = False, unlocked: bool = True) -> dict:
    return {"region": region, "operator": operator, "distance": distance, "player": player, "unlocked": unlocked}


# Tokyo to Hakata on the Tokaido and Sanyo Shinkansen, cut at decision
# 1245's portals (game test distances, summing to 1,174.9 km).
FIVE_REGION = [
    leg("jp-tokyo", "jr-central", 1124),
    leg("jp-nagoya", "jr-central", 3230),
    leg("jp-kansai", "jr-central", 1581),
    leg("jp-sanyo", "jr-west", 3305),
    leg("fukuoka", "jr-west", 2509),
]
FIVE_REGION_PARTLY_LOCKED = [
    leg("jp-tokyo", "jr-central", 1124, unlocked=False),
    leg("jp-nagoya", "jr-central", 3230, unlocked=False),
    leg("jp-kansai", "jr-central", 1581, player=True),
    leg("jp-sanyo", "jr-west", 3305),
    leg("fukuoka", "jr-west", 2509, player=True),
]
KANSAI_PAIRS = {
    "hankyu-sakaisuji": [leg("jp-kansai", "hankyu", 435, player=True), leg("jp-kansai", "osaka-metro", 81)],
    "midosuji-kita-osaka": [leg("jp-kansai", "osaka-metro", 245), leg("jp-kansai", "kita-osaka-kyuko", 84, player=True)],
    "hanshin-kintetsu": [leg("jp-kansai", "hanshin", 101, player=True), leg("jp-kansai", "kintetsu", 328)],
}
CORRIDOR_PASS_RIDES = [("jp-tokyo", 1124), ("jp-nagoya", 3230), ("jp-kansai", 1581), ("jp-kansai", 87), ("jp-sanyo", 1617)]


def pins(tables: dict) -> dict[str, list[int]]:
    values: dict[str, list[int]] = {}
    for name, distance, cabin, nozomi in (
        ("fare-local-1", 1, "local", False),
        ("fare-local-435", 435, "local", False),
        ("fare-limitedExpress-1500", 1500, "limitedExpress", False),
        ("fare-shinkansenNonReserved-5526", 5526, "shinkansenNonReserved", False),
        ("fare-shinkansenReserved-nozomi-5526", 5526, "shinkansenReserved", True),
        ("fare-shinkansenGreen-nozomi-11749", 11749, "shinkansenGreen", True),
    ):
        values[name] = fare(tables, distance, cabin, nozomi)
    five = settle(tables, FIVE_REGION, "shinkansenReserved", True)
    values["five-region-fare"] = five["fare"]
    values["five-region-base"] = five["base"]
    values["five-region-surcharge"] = five["surcharge"]
    values["five-region-totals"] = five["totals"]
    values["five-region-locked-kinds"] = settle(tables, FIVE_REGION_PARTLY_LOCKED, "shinkansenReserved", True)["kinds"]
    for name, legs in KANSAI_PAIRS.items():
        settled = settle(tables, legs, "local", False)
        values[f"kansai-{name}"] = settled["totals"] + [settled["fare"][4]]
    weights = [leg["distance"] for leg in FIVE_REGION]
    values["split-7-thirds"] = largest_remainder(7, [1, 1, 1])
    values["split-13-fifths"] = largest_remainder(13, [1, 1, 1, 1, 1])
    values["split-997-five-region"] = largest_remainder(997, weights)
    values["split-7-five-region"] = largest_remainder(7, weights)
    values["split-13-five-region"] = largest_remainder(13, weights)
    values["pass-corridor"] = settle_pass(47_000, "jp-tokyo", CORRIDOR_PASS_RIDES)
    values["pass-kansai"] = settle_pass(2_800, "jp-kansai", [("jp-kansai", 435), ("jp-kansai", 81)])
    values["money-from-yen"] = [money_from_yen(y) for y in (0, 1, 2, 3, 6, 13_870, 47_000)]
    return values


def test_pins(source: str) -> dict[str, list[int]]:
    match = re.search(r"static let auditPins: \[String: \[Int64\]\] = \[(.*?)\n    \]", source, flags=re.S)
    if not match:
        return {}
    return {
        name: [number(v) for v in re.findall(INT, body)]
        for name, body in re.findall(r'"([^"]+)": \[([^\]]*)\]', match.group(1))
    }


# --- Checks -------------------------------------------------------------


def primes(limit: int) -> list[int]:
    sieve = bytearray([1]) * (limit + 1)
    sieve[0:2] = b"\x00\x00"
    for i in range(2, int(limit**0.5) + 1):
        if sieve[i]:
            sieve[i * i :: i] = bytearray(len(sieve[i * i :: i]))
    return [i for i, p in enumerate(sieve) if p]


def prime_cases() -> list[tuple[int, list[int]]]:
    """100 cases: prime totals (7, 13, 997 and up to 2^61 - 1) over 1 to 8
    prime weights, some of them huge and some equal, to force ties."""
    small = primes(20_000)
    big = [2_147_483_647, 1_000_000_007, 998_244_353, 2_305_843_009_213_693_951]
    cases: list[tuple[int, list[int]]] = []
    for k in range(100):
        total = [7, 13, 997][k] if k < 3 else (big[k % 4] if k % 10 == 0 else small[(k * 37) % len(small)])
        count = 1 + k % 8
        weights = [small[(k * 13 + i * 101) % len(small)] for i in range(count)]
        if k % 7 == 0:
            weights = [weights[0]] * count
        if k % 11 == 0:
            weights[-1] = big[k % 3]
        cases.append((total, weights))
    return cases


def float_hits(source: str) -> list[str]:
    return sorted(set(FLOAT_TYPES.findall(strip_comments_and_strings(source))))


def check(verbose: bool = True) -> list[str]:
    spec = SPEC.read_text(encoding="utf-8")
    engine = ENGINE.read_text(encoding="utf-8")
    tables = parse_tables(spec)
    limits = parse_engine_limits(engine)
    problems = table_issues(tables)

    for path, source in ((SPEC, spec), (ENGINE, engine)):
        hits = float_hits(source)
        if hits:
            problems.append(f"{path.name}: floating-point types {', '.join(hits)}")
    if "remainders[$0] > remainders[$1] : $0 < $1" not in engine:
        problems.append("engine: the largest remainder tie rule (earlier part first) is not the one audited")

    previous = {}
    for distance in range(1, limits["maximumDistanceTenthsKm"] + 1):
        for nozomi in (False, True):
            totals = [fare(tables, distance, c, nozomi and c in SHINKANSEN)[4] for c in CABINS]
            if not (totals[0] < totals[1] <= totals[2] < totals[3] < totals[4]):
                problems.append(f"classes out of order at {distance} tenths of a km (nozomi {nozomi}): {totals}")
                break
            for cabin, total in zip(CABINS, totals):
                key = (cabin, nozomi)
                if key in previous and total < previous[key]:
                    problems.append(f"{cabin} (nozomi {nozomi}) falls at {distance} tenths of a km")
                previous[key] = total
        if len(problems) > 20:
            break

    cases = prime_cases()
    for total, weights in cases:
        split = largest_remainder(total, weights)
        if sum(split) != total:
            problems.append(f"split of {total} over {weights} adds up to {sum(split)}")
        if split != hamilton_fractions(total, weights):
            problems.append(f"split of {total} over {weights} differs from the exact-fraction split")
        if not all(0 <= part - total * w // sum(weights) <= 1 for part, w in zip(split, weights)):
            problems.append(f"split of {total} over {weights} strays more than one from a share")

    expected = pins(tables)
    pinned = test_pins(TESTS.read_text(encoding="utf-8")) if TESTS.exists() else {}
    if not pinned:
        problems.append(f"{TESTS.name}: no auditPins")
    for name, values in pinned.items():
        if name not in expected:
            problems.append(f"{TESTS.name}: pin {name} is not one the audit computes")
        elif values != expected[name]:
            problems.append(f"{TESTS.name}: pin {name} is {values}, the audit computes {expected[name]}")
    for name in expected.keys() - pinned.keys():
        problems.append(f"{TESTS.name}: pin {name} is missing")

    if verbose:
        print(
            f"fare_settlement_audit: {len(DISTANCE_TABLES) + len(CHARGE_TABLES)} tables, "
            f"{limits['maximumDistanceTenthsKm']} distances x 5 classes x 2, {len(cases)} prime splits, "
            f"{len(pinned)} pins: {'OK' if not problems else f'{len(problems)} problems'}"
        )
    return problems


def selftest() -> list[str]:
    failures = []

    def expect(condition: bool, what: str) -> None:
        if not condition:
            failures.append(what)

    expect(largest_remainder(7, [1, 1, 1]) == [3, 2, 2], "7 over three equal parts gives the first the spare yen")
    expect(largest_remainder(13, [1] * 5) == [3, 3, 3, 2, 2], "13 over five equal parts")
    expect(largest_remainder(10, [1, 2]) == [3, 7], "10 over 1:2")
    expect(largest_remainder(0, [3, 4]) == [0, 0], "nothing to split")
    expect(largest_remainder(5, [0, 3]) == [0, 5], "a zero weight takes nothing")
    for total, weights in prime_cases():
        expect(largest_remainder(total, weights) == hamilton_fractions(total, weights), f"split {total} {weights}")

    expect(distance_issues("t", [(0, 3), (10, 2), (20, 2)]) == [], "a tapering table passes")
    expect(any("rises" in i for i in distance_issues("t", [(0, 2), (10, 3)])), "a rising rate is caught")
    expect(any("start" in i for i in distance_issues("t", [(0, 3), (10, 2), (10, 1)])), "a repeated start is caught")
    expect(any("0" in i for i in distance_issues("t", [(5, 3)])), "a table not from 0 is caught")
    expect(any("negative" in i for i in distance_issues("t", [(0, -1)])), "a negative rate is caught")
    expect(charge_issues("t", [(10, 1), (None, 2)]) == [], "a rising charge table passes")
    expect(any("falls" in i for i in charge_issues("t", [(10, 2), (None, 1)])), "a falling charge is caught")
    expect(any("not open" in i for i in charge_issues("t", [(10, 2)])), "a closed last step is caught")
    expect(any("open step" in i for i in charge_issues("t", [(None, 1), (None, 2)])), "an early open step is caught")

    tables = {
        "conventionalBase": [(0, 2400), (100, 1900)], "shinkansenBase": [(0, 1620)], "conventionalMinimumYen": 150,
        "shinkansenMinimumYen": 200, "limitedExpress": [(None, 760)], "shinkansenNonReserved": [(None, 1000)],
        "reservedSeatYen": 530, "green": [(None, 1300)], "nozomiSupplement": [(None, 210)],
    }
    expect(fare(tables, 1, "local", False) == [150, 0, 0, 0, 150], "the minimum fare")
    expect(fare(tables, 101, "local", False)[0] == 250, "240 + 1.9 rounded up to 242, then to 250")
    expect(fare(tables, 10, "shinkansenGreen", True) == [200, 1000, 1300, 210, 2710], "a Green Nozomi seat")
    expect(fare(tables, 10, "shinkansenNonReserved", True)[3] == 0, "no supplement in the non-reserved cars")
    expect(money_from_yen(6) == 125 and money_from_yen(1) == 21 and money_from_yen(3) == 63, "yen to Money")

    expect(float_hits("let a: Double = 1 // Float\nlet s = \"Decimal\"") == ["Double"], "floats outside comments and strings")
    expect(float_hits("/* Double */ let a: Int64 = 1") == [], "a float in a comment is not counted")
    sample = '    static let auditPins: [String: [Int64]] = [\n        "a": [1, 2_000],\n        "b": [-3],\n    ]\n'
    expect(test_pins(sample) == {"a": [1, 2000], "b": [-3]}, "pins are read")
    swift = (
        "    static let conventionalBase: [DistanceFareBracket] = [\n"
        "        DistanceFareBracket(fromTenthsKm: 0, milliYenPerTenthKm: 2_400),\n    ]\n"
    )
    expect(re.findall(rf"fromTenthsKm: ({INT})", table_body(swift, "conventionalBase", "DistanceFareBracket")) == ["0"], "tables are read")
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="audit the Swift files")
    group.add_argument("--selftest", action="store_true", help="test this script")
    group.add_argument("--pins", action="store_true", help="print the pinned values as Swift")
    args = parser.parse_args()
    if args.pins:
        print("    static let auditPins: [String: [Int64]] = [")
        for name, values in pins(parse_tables(SPEC.read_text(encoding="utf-8"))).items():
            print(f'        "{name}": [{", ".join(f"{v:_}" for v in values)}],')
        print("    ]")
        return 0
    problems = selftest() if args.selftest else check()
    for problem in problems:
        print(f"  {problem}", file=sys.stderr)
    if args.selftest:
        print(f"fare_settlement_audit --selftest: {'OK' if not problems else f'{len(problems)} failures'}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
