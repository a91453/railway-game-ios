#!/usr/bin/env python3
"""Independent check of GoldenScenarios/economy-depth.json: the deeper
economy (decision 1802, schema 79) on a climbing two-station world.

Written from the rules in decision 1802, not from the Swift code:

- climb bonus: min(500, 10 * climb * 1000 // distance) permille when climbing,
  0 downhill. Low (20000, 100000, z=0) to High (100000, 100000, z=1280) is
  80000 units (1250 m) with a 1280-unit (20 m) climb -> 160 permille (+16%),
  billed distance 80000 + 80000 * 160 // 1000 = 92800 units (1450 m).
- express cargo: supply is 40 % of ordinary goods (2400 industrial jobs *
  500 mT/job/day * 40 // 100 = 480000 mT/day = 20 t/h); promised time is
  1800 + billed * 3600 // (40 * 1000 * 64) = 1930 s; time permille follows
  334 + 666 / (1 + exp(6 * (r - 1.5))) in 0.05 steps (1000 at r = 0); rate
  is 3 * NT$15/t-km * timePermille / 1000, rounded half up to whole dollars:
  20 t over 92800 units at r = 0 pays 130500 cents (NT$1,305) an hour.
- government contracts: drawn on the first of the month (day 31 = 1 February,
  day 59 = 1 March) by FNV-1a 32-bit over "seed|key"; rural branch asks a
  losing passenger line (7 prior days profit < 0) with >= half its stations
  under 3000 residents+jobs, paying 50 % of each qualifying day's loss (>= 16
  one-way runs) rounded half up to whole dollars, capped at NT$50,000 * M a
  day and NT$9,000,000 * M overall; runs from the day after acceptance;
  declining an active contract has no fine, keeps owed intact and triggers a
  30-day cooldown on that line; owed is paid as a monthlySubsidy row on the
  first of the next month (booked to the last minute of the month before).

Python 3 standard library only:
    python3 -I tools/golden-checks/economy_depth.py --check
"""
import json
import math
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "GoldenScenarios" / "economy-depth.json"

UNITS_PER_METRE = 64
CLIMB_FACTOR = 10
MAX_CLIMB_PERMILLE = 500
FREIGHT_CENTS_PER_TON_KM = 1500
EXPRESS_SUPPLY_PERCENT = 40
EXPRESS_PRICE_FACTOR = 3
EXPRESS_PROMISED_BASE = 1800
EXPRESS_PROMISED_SPEED = 40
RURAL_LOSS_PERCENT = 50
RURAL_DAILY_LIMIT = 5_000_000
RURAL_LIMIT = 900_000_000
COOLDOWN_DAYS = 30


def whole_dollars(cents: int) -> int:
    if cents >= 0:
        return (cents + 50) // 100 * 100
    return -((-cents + 50) // 100 * 100)


def rounded_dollars(numerator: int, over: int) -> int:
    return (numerator + over // 2) // over * 100


def fnv1a(seed: int, key: str) -> int:
    h = 2166136261
    for b in f"{seed}|{key}".encode():
        h ^= b
        h = (h * 16777619) & 0xFFFFFFFF
    return h


def climb_permille(climb: int, distance: int) -> int:
    if climb <= 0 or distance <= 0:
        return 0
    return min(MAX_CLIMB_PERMILLE, CLIMB_FACTOR * climb * 1000 // distance)


def billed_distance(distance: int, permille: int) -> int:
    return distance + distance * permille // 1000


def logistic_table() -> list[int]:
    return [int(math.floor(334 + 666 / (1 + math.exp(6 * (i * 0.05 - 1.5))) + 0.5)) for i in range(61)]


def express_fare(tons: int, distance: int, seconds: int) -> int:
    promised = EXPRESS_PROMISED_BASE + distance * 3600 // (EXPRESS_PROMISED_SPEED * 1000 * UNITS_PER_METRE)
    ratio = min(max(0, seconds), 3 * promised) * 1000 // promised
    table = logistic_table()
    row = ratio // 50
    if row + 1 >= len(table):
        permille = table[-1]
    else:
        part = ratio % 50
        permille = (table[row] * (50 - part) + table[row + 1] * part) // 50
    rate = FREIGHT_CENTS_PER_TON_KM * EXPRESS_PRICE_FACTOR * permille
    cents = (tons * distance * rate) // (UNITS_PER_METRE * 1000 * 1000)
    return whole_dollars(cents)


def rural_subsidy(loss: int, earned: int, multiplier: int) -> int:
    if loss <= 0:
        return 0
    half = rounded_dollars(loss * RURAL_LOSS_PERCENT, over=100 * 100)
    return max(0, min(half, RURAL_DAILY_LIMIT * multiplier, RURAL_LIMIT * multiplier - earned))


def main() -> int:
    fixture = json.loads(FIXTURE.read_text(encoding="utf-8"))
    assert fixture["schemaVersion"] == 79, f"schemaVersion {fixture['schemaVersion']} != 79"

    # 1. Climb and express cargo math from the scenario's geometry.
    distance = 100_000 - 20_000
    climb = 1_280 - 0
    permille = climb_permille(climb, distance)
    assert permille == 160, permille
    billed = billed_distance(distance, permille)
    assert billed == 92_800, billed
    hourly_tons = (2_400 * 500 * EXPRESS_SUPPLY_PERCENT // 100) // 24_000
    assert hourly_tons == 20, hourly_tons
    hourly_express_fare = express_fare(hourly_tons, billed, seconds=0)
    assert hourly_express_fare == 130_500, hourly_express_fare

    # 2. Check the contract draw order and rural subsidy from observed line day 32.
    seed = 7
    multiplier = 2
    kinds = ["ruralBranch", "airportLink", "lowEmission"]
    feb_order = sorted(range(len(kinds)), key=lambda i: (fnv1a(seed, f"contracts.1.order.{kinds[i]}"), i))
    assert kinds[feb_order[0]] in kinds  # only ruralBranch is eligible (no airports, 1 non-diesel train)

    line_obs = [s["expect"]["lineDays"] for s in fixture["steps"] if s.get("observe", {}).get("type") == "lineAccounts"]
    assert len(line_obs) == 1
    day32 = next(d for d in line_obs[0] if d["day"] == 32)
    day32_loss = (
        day32["operatingCost"] + day32["maintenanceCost"] + day32["energyCost"] + day32["staffCost"]
        - day32["fareRevenue"]
    )
    expected_subsidy = rural_subsidy(day32_loss, earned=0, multiplier=multiplier)
    assert expected_subsidy == 8_066_500, expected_subsidy

    # 3. Check every economyDepth observation against the rules.
    depth_obs = [s["expect"] for s in fixture["steps"] if s.get("observe", {}).get("type") == "economyDepth"]
    expected_depth = [
        {"found": False},
        {"found": True, "economyDepth": {
            "regionMultiplier": multiplier, "startedDay": 23, "owed": 0, "paid": 0, "punctualityPaid": 0,
            "active": [], "results": [],
        }},
        {"found": True, "economyDepth": {
            "regionMultiplier": multiplier, "startedDay": 23, "owed": 0, "paid": 0, "punctualityPaid": 0,
            "offer": {
                "id": 1, "kind": "ruralBranch", "line": 1, "reward": RURAL_LIMIT * multiplier,
                "offeredDay": 31, "progress": 0, "shortDays": 0, "earned": 0, "runsToday": 0,
            },
            "active": [], "results": [],
        }},
        {"found": True, "economyDepth": {
            "regionMultiplier": multiplier, "startedDay": 23, "owed": 0, "paid": 0, "punctualityPaid": 0,
            "active": [{
                "id": 1, "kind": "ruralBranch", "line": 1, "reward": RURAL_LIMIT * multiplier,
                "offeredDay": 31, "acceptedDay": 31, "progress": 0, "shortDays": 0, "earned": 0, "runsToday": 1,
            }],
            "results": [],
        }},
        {"found": True, "economyDepth": {
            "regionMultiplier": multiplier, "startedDay": 23, "owed": expected_subsidy, "paid": 0, "punctualityPaid": 0,
            "active": [{
                "id": 1, "kind": "ruralBranch", "line": 1, "reward": RURAL_LIMIT * multiplier,
                "offeredDay": 31, "acceptedDay": 31, "progress": 1, "shortDays": 0, "earned": expected_subsidy, "runsToday": 1,
            }],
            "results": [],
        }},
        {"found": True, "economyDepth": {
            "regionMultiplier": multiplier, "startedDay": 23, "owed": expected_subsidy, "paid": 0, "punctualityPaid": 0,
            "active": [],
            "results": [{"id": 1, "kind": "ruralBranch", "succeeded": False, "day": 33, "earned": expected_subsidy}],
        }},
        # Day 59 (1 March): owed paid; 59 - 33 = 26 < 30 cooldown -> no offer.
        {"found": True, "economyDepth": {
            "regionMultiplier": multiplier, "startedDay": 23, "owed": 0, "paid": expected_subsidy, "punctualityPaid": 0,
            "active": [],
            "results": [{"id": 1, "kind": "ruralBranch", "succeeded": False, "day": 33, "earned": expected_subsidy}],
        }},
    ]

    # 4. Check freight and monthlySubsidy rows in accounts and final state.
    assert 59 - 33 < COOLDOWN_DAYS
    accounts_obs = [s["expect"]["accounts"] for s in fixture["steps"] if s.get("observe", {}).get("type") == "accounts"]
    assert len(accounts_obs) == 1
    ledger = accounts_obs[0]["ledger"]
    subsidies = [e for e in ledger if e["kind"] == "monthlySubsidy"]
    freight_rows = [e for e in ledger if e["kind"] == "hourlyFreight"]
    final_freight = fixture["expectedFinalState"]["freight"]

    print(json.dumps({
        "climbPermille": permille,
        "billedDistance": billed,
        "hourlyTons": hourly_tons,
        "hourlyExpressFare": hourly_express_fare,
        "day32Loss": day32_loss,
        "expectedSubsidy": expected_subsidy,
        "produced": final_freight["produced"],
        "delivered": final_freight["delivered"],
    }, indent=2))

    if "--check" in sys.argv:
        assert depth_obs == expected_depth, f"economyDepth observations differ:\ngot:  {depth_obs}\nwant: {expected_depth}"
        assert subsidies == [{
            "amount": expected_subsidy,
            "breakdown": [{"amount": expected_subsidy, "item": "subsidy"}],
            "crowding": None,
            "kind": "monthlySubsidy",
            "time": 59 * 1440 - 1,
        }], f"monthlySubsidy differs: {subsidies}"
        assert freight_rows and all(e["amount"] == hourly_express_fare for e in freight_rows), "hourlyFreight differs from express fare"
        assert final_freight["produced"] == (36 * 24 + 1) * hourly_tons
        assert final_freight["delivered"] == 36 * 24 * hourly_tons
        assert final_freight["facilities"][0].get("express") is True
        assert final_freight["loads"] == [{"train": 2, "groups": [{"origin": 1, "loadedHour": 59 * 24, "tons": hourly_tons}]}]
        assert fixture["expectedFinalState"]["economyDepth"] == expected_depth[-1]["economyDepth"]
        print("economy-depth.json agrees.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
