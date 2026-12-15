#!/usr/bin/env python3
"""Blueprint multi-line draft, cost and ridership audit (decision 1577).

    python3 -I -B tools/ui-checks/blueprint_multiline_draft_audit.py --check     # exit 1 on any problem
    python3 -I -B tools/ui-checks/blueprint_multiline_draft_audit.py --selftest  # the guards catch broken data
    python3 -I -B tools/ui-checks/blueprint_multiline_draft_audit.py --pending   # the game-default ledger (JSON)
    python3 -I -B tools/ui-checks/blueprint_multiline_draft_audit.py --digest    # the canonical text's FNV-1a 64

Standard library only, offline. This file is the second, independent copy of
decision 1577's tables (Sources/GamePresentation/BlueprintMultilineDraftSpec.swift)
and of its engine's rules (BlueprintMultilineDraftEngine.swift): the seven
elevation tiers, the four water crossings, the three track counts, land and
building compensation, stations and crossovers, the blueprint checks, the
atomic commit gate with its reserve buffer, phases and zero-fee undo, and the
ridership and payback estimate. --check recomputes every scenario and standard
case from the tables, pins the canonical text's 64-bit FNV-1a digest, and reads
the Swift files (read only) to see that the engine pins the same digest; the
Swift test recomputes the digest from the Swift tables, so the two copies
cannot drift apart unseen. Every number is an integer (metres, permille,
credits, riders a day, days).
"""
import argparse
import copy
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SWIFT_SPEC = ROOT / "Sources" / "GamePresentation" / "BlueprintMultilineDraftSpec.swift"
SWIFT_ENGINE = ROOT / "Sources" / "GamePresentation" / "BlueprintMultilineDraftEngine.swift"
SWIFT_TESTS = ROOT / "Tests" / "GamePresentationTests" / "BlueprintMultilineDraftTests.swift"
DECISION_DOC = ROOT / "docs" / "decisions" / "1577.md"

DECISION = 1577
TASK = "BLUEPRINT-MULTILINE-DRAFT-SPEC"
TYPE_PREFIX = "BlueprintMultilineDraft"

# --- The cost ladder ------------------------------------------------------

# name -> (tier, credits a metre of one dry track, land footprint permille)
TIERS = [
    ("deepTunnel", -3, 180000, 0),
    ("cutAndCover", -2, 115000, 1000),
    ("cutting", -1, 52000, 1000),
    ("atGrade", 0, 30000, 1000),
    ("embankment", 1, 41000, 1200),
    ("viaduct", 2, 86000, 400),
    ("highViaduct", 3, 132000, 450),
]

# name -> (permille, the tiers it may be built on)
WATER = [
    ("none", 1000, ["deepTunnel", "cutAndCover", "cutting", "atGrade", "embankment", "viaduct", "highViaduct"]),
    ("riverBridge", 1650, ["embankment", "viaduct", "highViaduct"]),
    ("baySeaBridge", 2600, ["viaduct", "highViaduct"]),
    ("underwaterShieldTunnel", 3100, ["deepTunnel"]),
]

# name -> (tracks, permille)
TRACKS = [
    ("single", 1, 1000),
    ("double", 2, 1750),
    ("quadruple", 4, 3150),
]

# name -> credits a metre of land
LAND = [
    ("none", 0),
    ("rural", 4000),
    ("suburban", 18000),
    ("urban", 65000),
]

POWER = ["dc1500Overhead", "ac25kvOverhead", "dc750ThirdRail", "nonElectrified"]
LEGAL_GAUGES = [762, 1067, 1435]
PHASES = ["phase1", "phase2"]
SELECTIONS = ["phase1Only", "phase2AfterPhase1", "allPhases"]

# name -> credits
CROSSOVERS = [
    ("single", 45000000),
    ("scissors", 110000000),
]

# Every other game value, by the key the fact ledger uses.
RATES = [
    ("buildingCompensationCredits", 25000000),
    ("stationUndergroundCredits", 900000000),
    ("stationSurfaceCredits", 300000000),
    ("stationElevatedCredits", 600000000),
    ("stationPlatformTrackCredits", 80000000),
    ("segmentMetersMin", 1),
    ("segmentMetersMax", 100000),
    ("capturePermille", 180),
    ("transferBonusPermille", 120),
    ("transferBonusCap", 3),
    ("interchangeBonusPermille", 80),
    ("interchangeBonusCap", 3),
    ("tripSharePermille", 450),
    ("tripMetersMin", 2000),
    ("tripMetersMax", 25000),
    ("fareBaseCredits", 25),
    ("farePerKmCredits", 4),
    ("trackUpkeepPer100000", 3),
    ("stationUpkeepCredits", 200000),
    ("crossoverUpkeepCredits", 30000),
    ("slowPaybackDays", 7300),
    ("undoFeeCredits", 0),
]

# --- The catalogue --------------------------------------------------------


def station(sid, tier, platforms, catchment, transfers):
    return {"id": sid, "tier": tier, "platforms": platforms, "catchment": catchment, "transfers": transfers}


STATIONS = [
    station("S01", "deepTunnel", 4, 180000, 2),
    station("S02", "cutAndCover", 2, 90000, 0),
    station("S03", "viaduct", 2, 40000, 0),
    station("S04", "atGrade", 2, 55000, 1),
    station("S05", "viaduct", 2, 30000, 0),
    station("S06", "cutAndCover", 2, 70000, 0),
    station("S07", "atGrade", 4, 20000, 0),
    station("S08", "embankment", 2, 25000, 0),
    station("S09", "highViaduct", 4, 60000, 1),
    station("S10", "atGrade", 1, 5000, 0),
]


def seg(meters, tier, water, tracks, land, buildings):
    return {"meters": meters, "tier": tier, "water": water, "tracks": tracks, "land": land, "buildings": buildings}


def line(lid, gauge, power, phase, stations, segments, crossovers=()):
    return {
        "id": lid, "gauge": gauge, "power": power, "phase": phase, "stations": list(stations),
        "segments": list(segments), "crossovers": [{"segment": s, "kind": k} for (s, k) in crossovers],
    }


QUAD_S04_S07 = seg(4000, "viaduct", "none", "quadruple", "urban", 12)

LINES = [
    line("L1", 1067, "dc1500Overhead", "phase1", ["S01", "S02", "S04"], [
        seg(2400, "deepTunnel", "none", "double", "urban", 0),
        seg(1800, "cutAndCover", "none", "double", "urban", 6),
    ], [(1, "scissors")]),
    line("L2", 1067, "dc1500Overhead", "phase1", ["S04", "S03", "S05"], [
        seg(3000, "viaduct", "riverBridge", "double", "suburban", 2),
        seg(2200, "embankment", "none", "double", "suburban", 4),
    ], [(0, "single")]),
    line("L3", 1435, "ac25kvOverhead", "phase2", ["S01", "S06"], [
        seg(6500, "deepTunnel", "underwaterShieldTunnel", "double", "none", 0),
    ]),
    line("L4", 1067, "dc1500Overhead", "phase1", ["S04", "S07", "S09"], [
        QUAD_S04_S07,
        seg(3500, "highViaduct", "none", "quadruple", "suburban", 3),
    ], [(0, "scissors"), (1, "single")]),
    line("L5", 1067, "dc1500Overhead", "phase2", ["S07", "S08"], [
        seg(2800, "cutting", "none", "single", "rural", 0),
    ]),
    line("L6", 1067, "dc1500Overhead", "phase2", ["S05", "S09"], [
        seg(5200, "highViaduct", "baySeaBridge", "double", "none", 0),
    ]),
    line("L7", 1435, "dc1500Overhead", "phase1", ["S04", "S07"], [dict(QUAD_S04_S07)]),
    line("L8", 1067, "dc750ThirdRail", "phase1", ["S04", "S07"], [dict(QUAD_S04_S07)]),
    line("L9", 1067, "dc1500Overhead", "phase1", ["S02", "S08"], [
        seg(3000, "atGrade", "baySeaBridge", "single", "rural", 0),
    ]),
    line("L10", 1067, "dc1500Overhead", "phase1", ["S07", "S08"], [
        seg(2800, "cutting", "none", "single", "rural", 0),
    ], [(0, "single")]),
    line("L11", 1000, "dc1500Overhead", "phase2", ["S07", "S08"], [
        seg(2800, "cutting", "none", "single", "rural", 0),
    ]),
]


def ledger(cash, limit, drawn, reserve):
    return {"cash": cash, "limit": limit, "drawn": drawn, "reserve": reserve}


AMPLE = ledger(40000000000, 10000000000, 0, 2000000000)
FULL_NETWORK = ["S01", "S02", "S03", "S04", "S05", "S06", "S07", "S08", "S09"]
PHASE1_CORE = ["S01", "S02", "S03", "S04", "S05", "S07", "S09"]


def scenario(sid, stations, lines, ledger_, selection, expected):
    return {"id": sid, "stations": list(stations), "lines": list(lines), "ledger": ledger_,
            "selection": selection, "expected": list(expected)}


SCENARIOS = [
    scenario("phase1Core", PHASE1_CORE, ["L1", "L2", "L4"], AMPLE, "phase1Only", ["approved"]),
    scenario("fullNetworkOnCredit", FULL_NETWORK, ["L1", "L2", "L3", "L4", "L5", "L6"],
             ledger(20000000000, 15000000000, 1000000000, 1500000000), "allPhases", ["approved"]),
    scenario("phase2AfterPhase1", FULL_NETWORK, ["L1", "L2", "L3", "L4", "L5", "L6"], AMPLE,
             "phase2AfterPhase1", ["approved"]),
    scenario("airportExpress", ["S01", "S02", "S04", "S06"], ["L1", "L3"], AMPLE, "allPhases", ["approved"]),
    scenario("shortOfFunds", PHASE1_CORE, ["L1", "L2", "L4"],
             ledger(8000000000, 2000000000, 500000000, 500000000), "phase1Only",
             ["insufficientFunds:2587587500"]),
    scenario("reserveBreached", PHASE1_CORE, ["L1", "L2", "L4"],
             ledger(11000000000, 2000000000, 0, 1500000000), "phase1Only",
             ["reserveBreached:587587500"]),
    scenario("isolatedHalt", ["S01", "S02", "S04", "S10"], ["L1"], AMPLE, "allPhases", ["isolatedStation:S10"]),
    scenario("gaugeClash", ["S04", "S07", "S09"], ["L4", "L7"], AMPLE, "allPhases", ["gaugeMix:S04~S07"]),
    scenario("powerClash", ["S04", "S07", "S09"], ["L4", "L8"], AMPLE, "allPhases", ["powerMix:S04~S07"]),
    scenario("duplicateStation", ["S01", "S02", "S04", "S04"], ["L1"], AMPLE, "allPhases",
             ["duplicateStation:S04"]),
    scenario("seaBridgeAtGrade", ["S01", "S02", "S04", "S08"], ["L1", "L9"], AMPLE, "allPhases",
             ["waterTier:L9#0"]),
    scenario("crossoverOnSingle", ["S04", "S07", "S08", "S09"], ["L4", "L10"], AMPLE, "allPhases",
             ["crossoverSingle:L10#0"]),
]

# --- The fact ledger ------------------------------------------------------

EXACT_FACTS = [
    ("rule.segmentCost", "track = round(m x base x water x tracks / 1,000,000), half up"),
    ("rule.landCost", "land = round(m x rate x tracks x footprint / 1,000,000), half up"),
    ("rule.totalCost", "total = track + land + buildings + stations + crossovers"),
    ("rule.segmentCount", "a line has one segment fewer than its stations"),
    ("rule.sharedSegment", "a station pair two lines share is built once, by its first owner"),
    ("rule.headroom", "headroom = cash + (limit - drawn) - reserve"),
    ("rule.spendOrder", "cash first, then the credit line"),
    ("rule.payback", "payback days = ceil(total / (revenue - upkeep))"),
    ("rule.undo", "undo restores the ledger before the commit exactly"),
]


def default_facts():
    facts = [{"key": k, "category": "exactMath", "note": n} for (k, n) in EXACT_FACTS]
    for (name, tier, base, foot) in TIERS:
        facts.append({"key": "tier.%s.base" % name, "category": "gameDefault", "note": "%d credits/m" % base})
        facts.append({"key": "tier.%s.footprint" % name, "category": "gameDefault", "note": "%d permille" % foot})
    for (name, permille, _) in WATER:
        facts.append({"key": "water.%s" % name, "category": "gameDefault", "note": "%d permille" % permille})
    for (name, count, permille) in TRACKS:
        facts.append({"key": "tracks.%s" % name, "category": "gameDefault", "note": "%d permille" % permille})
    for (name, rate) in LAND:
        facts.append({"key": "land.%s" % name, "category": "gameDefault", "note": "%d credits/m" % rate})
    for (name, credits) in CROSSOVERS:
        facts.append({"key": "crossover.%s" % name, "category": "gameDefault", "note": "%d credits" % credits})
    for (name, value) in RATES:
        facts.append({"key": "rate.%s" % name, "category": "gameDefault", "note": "%d" % value})
    return facts


# The canonical text's digest; BlueprintMultilineDraftEngine.swift pins the same.
DIGEST_PINNED = 0x2168CBC7F90C1845

# --- The rules ------------------------------------------------------------


def tier_row(data, name):
    for row in data["tiers"]:
        if row[0] == name:
            return row
    raise KeyError(name)


def water_row(data, name):
    for row in data["water"]:
        if row[0] == name:
            return row
    raise KeyError(name)


def tracks_row(data, name):
    for row in data["tracks"]:
        if row[0] == name:
            return row
    raise KeyError(name)


def rate(data, key):
    return dict(data["rates"])[key]


def round_div(numerator, denominator):
    return (numerator + denominator // 2) // denominator


def ceil_div(numerator, denominator):
    return (numerator + denominator - 1) // denominator


def segment_track_cost(data, s):
    base = tier_row(data, s["tier"])[2]
    water = water_row(data, s["water"])[1]
    tracks = tracks_row(data, s["tracks"])[2]
    return round_div(s["meters"] * base * water * tracks, 1000000)


def segment_land_cost(data, s):
    land = dict(data["land"])[s["land"]]
    foot = tier_row(data, s["tier"])[3]
    tracks = tracks_row(data, s["tracks"])[2]
    return round_div(s["meters"] * land * tracks * foot, 1000000)


def station_cost(data, st):
    tier = tier_row(data, st["tier"])[1]
    if tier <= -2:
        base = rate(data, "stationUndergroundCredits")
    elif tier >= 2:
        base = rate(data, "stationElevatedCredits")
    else:
        base = rate(data, "stationSurfaceCredits")
    return base + st["platforms"] * rate(data, "stationPlatformTrackCredits")


def pair_key(a, b):
    return "%s~%s" % (min(a, b), max(a, b))


def build_blueprint(data, sc):
    stations = {s["id"]: s for s in data["stations"]}
    lines = {l["id"]: l for l in data["lines"]}
    return {"stations": [stations[s] for s in sc["stations"]], "lines": [lines[l] for l in sc["lines"]]}


def ordered_lines(bp):
    """Lines by phase, then by their place in the blueprint."""
    return sorted(bp["lines"], key=lambda l: PHASES.index(l["phase"]))


def built_lines(bp, selection):
    if selection == "phase1Only":
        return [l for l in bp["lines"] if l["phase"] == "phase1"]
    return list(bp["lines"])


def charged_lines(bp, selection):
    if selection == "phase1Only":
        return [l for l in bp["lines"] if l["phase"] == "phase1"]
    if selection == "phase2AfterPhase1":
        return [l for l in bp["lines"] if l["phase"] == "phase2"]
    return list(bp["lines"])


def components(lines):
    """The station groups the lines' segments join, each in first-seen order."""
    parent = {}
    order = []

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for l in lines:
        for s in l["stations"]:
            if s not in parent:
                parent[s] = s
                order.append(s)
        for i in range(len(l["stations"]) - 1):
            a, b = find(l["stations"][i]), find(l["stations"][i + 1])
            if a != b:
                if order.index(a) < order.index(b):
                    parent[b] = a
                else:
                    parent[a] = b
    groups = {}
    for s in order:
        groups.setdefault(find(s), []).append(s)
    return [groups[root] for root in sorted(groups, key=order.index)]


def issues(data, bp, selection):
    out = []
    seen = set()
    station_ids = set()
    for st in bp["stations"]:
        if st["id"] in station_ids and st["id"] not in seen:
            out.append("duplicateStation:%s" % st["id"])
            seen.add(st["id"])
        station_ids.add(st["id"])
    line_ids = set()
    for l in bp["lines"]:
        if l["id"] in line_ids:
            out.append("duplicateLine:%s" % l["id"])
        line_ids.add(l["id"])
    tier_names = [t[0] for t in data["tiers"]]
    legal_gauges = data["gauges"]
    min_m, max_m = rate(data, "segmentMetersMin"), rate(data, "segmentMetersMax")
    for l in bp["lines"]:
        if l["gauge"] not in legal_gauges:
            out.append("illegalGauge:%s:%d" % (l["id"], l["gauge"]))
        if len(l["stations"]) < 2:
            out.append("tooFewStations:%s" % l["id"])
        if len(l["segments"]) != max(len(l["stations"]) - 1, 0):
            out.append("segmentCount:%s" % l["id"])
        repeated = []
        for i, s in enumerate(l["stations"]):
            if s not in station_ids:
                out.append("unknownStation:%s:%s" % (l["id"], s))
            if s in l["stations"][:i] and s not in repeated:
                repeated.append(s)
                out.append("repeatStation:%s:%s" % (l["id"], s))
        for i, s in enumerate(l["segments"]):
            if not (min_m <= s["meters"] <= max_m):
                out.append("segmentLength:%s#%d" % (l["id"], i))
            if s["tier"] not in water_row(data, s["water"])[2] or s["tier"] not in tier_names:
                out.append("waterTier:%s#%d" % (l["id"], i))
        for c in l["crossovers"]:
            i = c["segment"]
            if not (0 <= i < len(l["segments"])):
                out.append("crossoverSegment:%s#%d" % (l["id"], i))
            elif tracks_row(data, l["segments"][i]["tracks"])[1] < 2:
                out.append("crossoverSingle:%s#%d" % (l["id"], i))
    # Shared station pairs: one track, so one gauge, one power, one build.
    owners = {}
    reported = set()
    for l in ordered_lines(bp):
        for i in range(min(len(l["stations"]) - 1, len(l["segments"]))):
            key = pair_key(l["stations"][i], l["stations"][i + 1])
            if key not in owners:
                owners[key] = (l, l["segments"][i])
                continue
            first, first_seg = owners[key]
            if first["gauge"] != l["gauge"] and ("g", key) not in reported:
                reported.add(("g", key))
                out.append("gaugeMix:%s" % key)
            if first["power"] != l["power"] and ("p", key) not in reported:
                reported.add(("p", key))
                out.append("powerMix:%s" % key)
            if first_seg != l["segments"][i] and ("s", key) not in reported:
                reported.add(("s", key))
                out.append("sharedSegment:%s" % key)
    served = set()
    for l in bp["lines"]:
        served.update(l["stations"])
    for st in bp["stations"]:
        if st["id"] not in served and "isolatedStation:%s" % st["id"] not in out:
            out.append("isolatedStation:%s" % st["id"])
    by_id = {}
    for st in bp["stations"]:
        by_id.setdefault(st["id"], st)
    groups = components(built_lines(bp, selection))
    if len(groups) > 1:
        for g in groups:
            if not any(by_id.get(s, {}).get("transfers", 0) > 0 for s in g):
                out.append("unanchored:%s" % g[0])
    if not charged_lines(bp, selection):
        out.append("emptySelection")
    return out


def costs(data, bp, selection):
    charged = charged_lines(bp, selection)
    charged_ids = [l["id"] for l in charged]
    owners = {}
    for l in ordered_lines(bp):
        for i in range(min(len(l["stations"]) - 1, len(l["segments"]))):
            owners.setdefault(pair_key(l["stations"][i], l["stations"][i + 1]), (l["id"], i))
    track = land = buildings = crossovers = 0
    for l in charged:
        for i in range(min(len(l["stations"]) - 1, len(l["segments"]))):
            if owners[pair_key(l["stations"][i], l["stations"][i + 1])] != (l["id"], i):
                continue
            s = l["segments"][i]
            track += segment_track_cost(data, s)
            land += segment_land_cost(data, s)
            buildings += s["buildings"] * rate(data, "buildingCompensationCredits")
        for c in l["crossovers"]:
            crossovers += dict(data["crossovers"])[c["kind"]]
    phase1_served = set()
    for l in bp["lines"]:
        if l["phase"] == "phase1":
            phase1_served.update(l["stations"])
    by_id = {}
    for st in bp["stations"]:
        by_id.setdefault(st["id"], st)
    stations = []
    for l in charged:
        for s in l["stations"]:
            if s in stations or s not in by_id:
                continue
            if selection == "phase2AfterPhase1" and s in phase1_served:
                continue
            stations.append(s)
    station_credits = sum(station_cost(data, by_id[s]) for s in stations)
    crossover_count = sum(len(l["crossovers"]) for l in charged)
    total = track + land + buildings + station_credits + crossovers
    return {"lines": charged_ids, "track": track, "land": land, "buildings": buildings,
            "stations": station_credits, "stationCount": len(stations), "crossovers": crossovers,
            "crossoverCount": crossover_count, "total": total}


def ridership(data, bp, selection, cost):
    charged = charged_lines(bp, selection)
    by_id = {}
    for st in bp["stations"]:
        by_id.setdefault(st["id"], st)
    served = []
    serving = {}
    for l in charged:
        for s in l["stations"]:
            if s not in served:
                served.append(s)
            serving[s] = serving.get(s, 0) + 1
    riders = 0
    for s in served:
        st = by_id.get(s)
        if st is None:
            continue
        base = st["catchment"] * rate(data, "capturePermille") // 1000
        bonus = min(st["transfers"], rate(data, "transferBonusCap")) * rate(data, "transferBonusPermille")
        bonus += min(max(serving[s] - 1, 0), rate(data, "interchangeBonusCap")) * rate(data, "interchangeBonusPermille")
        riders += base + base * bonus // 1000
    route_meters = sum(s["meters"] for l in charged for s in l["segments"])
    average_line = route_meters // len(charged) if charged else 0
    trip = average_line * rate(data, "tripSharePermille") // 1000
    trip = max(rate(data, "tripMetersMin"), min(rate(data, "tripMetersMax"), trip))
    fare = rate(data, "fareBaseCredits") + trip * rate(data, "farePerKmCredits") // 1000
    revenue = riders * fare
    upkeep = (cost["track"] * rate(data, "trackUpkeepPer100000") // 100000
              + cost["stationCount"] * rate(data, "stationUpkeepCredits")
              + cost["crossoverCount"] * rate(data, "crossoverUpkeepCredits"))
    net = revenue - upkeep
    payback = ceil_div(cost["total"], net) if net > 0 else None
    warnings = []
    if net <= 0:
        warnings.append("operatingLoss")
    elif payback > rate(data, "slowPaybackDays"):
        warnings.append("slowPayback:%d" % payback)
    return {"riders": riders, "routeMeters": route_meters, "tripMeters": trip, "fare": fare,
            "revenue": revenue, "upkeep": upkeep, "net": net, "payback": payback, "warnings": warnings}


def gate(data, bp, ledger_, selection):
    """(blockers, cost, estimate, ledger after, warnings)."""
    found = issues(data, bp, selection)
    cost = costs(data, bp, selection)
    estimate = ridership(data, bp, selection, cost)
    if found:
        return found, cost, estimate, ledger_, []
    room = ledger_["limit"] - ledger_["drawn"]
    liquidity = ledger_["cash"] + room
    headroom = liquidity - ledger_["reserve"]
    if cost["total"] > liquidity:
        return ["insufficientFunds:%d" % (cost["total"] - liquidity)], cost, estimate, ledger_, []
    if cost["total"] > headroom:
        return ["reserveBreached:%d" % (cost["total"] - headroom)], cost, estimate, ledger_, []
    from_cash = min(cost["total"], ledger_["cash"])
    drawn = cost["total"] - from_cash
    after = dict(ledger_)
    after["cash"] = ledger_["cash"] - from_cash
    after["drawn"] = ledger_["drawn"] + drawn
    warnings = []
    if drawn > 0:
        warnings.append("drawsCredit:%d" % drawn)
    warnings += estimate["warnings"]
    return [], cost, estimate, after, warnings


def undo(current, before, after):
    """The ledger an undo leaves: `before` exactly, when nothing moved since."""
    if current != after:
        return None
    return dict(before)


def standard_cases(data):
    def s(meters, tier, water, tracks, land="none", buildings=0):
        return seg(meters, tier, water, tracks, land, buildings)

    full = scenario_by_id(data, "fullNetworkOnCredit")
    bp = build_blueprint(data, full)
    blockers, cost, estimate, after, _ = gate(data, bp, full["ledger"], full["selection"])
    back = undo(after, full["ledger"], after)
    refund = (full["ledger"]["cash"] - after["cash"]) + (after["drawn"] - full["ledger"]["drawn"])
    route_all = sum(x["meters"] for l in data["lines"][:6] for x in l["segments"])
    ledger_ = ledger(5000000000, 2000000000, 500000000, 1000000000)
    return [
        ("track.atGrade.1000m.dry.single", segment_track_cost(data, s(1000, "atGrade", "none", "single")), "gameDefault"),
        ("track.deepTunnel.1000m.dry.double", segment_track_cost(data, s(1000, "deepTunnel", "none", "double")), "gameDefault"),
        ("track.highViaduct.1000m.baySea.quadruple", segment_track_cost(data, s(1000, "highViaduct", "baySeaBridge", "quadruple")), "gameDefault"),
        ("track.deepTunnel.1000m.underwater.double", segment_track_cost(data, s(1000, "deepTunnel", "underwaterShieldTunnel", "double")), "gameDefault"),
        ("ladder.deepTunnelOverAtGrade.permille", tier_row(data, "deepTunnel")[2] * 1000 // tier_row(data, "atGrade")[2], "gameDefault"),
        ("ladder.maxStack.permille", water_row(data, "underwaterShieldTunnel")[1] * tracks_row(data, "quadruple")[2] // 1000, "gameDefault"),
        ("track.embankment.7m.river.double.roundsHalfUp", segment_track_cost(data, s(7, "embankment", "riverBridge", "double")), "exactMath"),
        ("land.viaduct.1000m.urban.double", segment_land_cost(data, s(1000, "viaduct", "none", "double", "urban")), "gameDefault"),
        ("station.underground.4platforms", station_cost(data, station("X", "deepTunnel", 4, 0, 0)), "gameDefault"),
        ("funds.headroom", ledger_["cash"] + ledger_["limit"] - ledger_["drawn"] - ledger_["reserve"], "exactMath"),
        ("payback.ceil.1000000001over1000000", ceil_div(1000000001, 1000000), "exactMath"),
        ("route.catalogueL1toL6.meters", route_all, "exactMath"),
        ("fullNetwork.total.equalsParts", cost["total"] - (cost["track"] + cost["land"] + cost["buildings"] + cost["stations"] + cost["crossovers"]), "exactMath"),
        ("fullNetwork.ridersPerDay", estimate["riders"], "gameDefault"),
        ("fullNetwork.tripMeters", estimate["tripMeters"], "gameDefault"),
        ("fullNetwork.undoFee", refund - cost["total"] + (0 if back == full["ledger"] else 1), "exactMath"),
    ]


CASES_PINNED = [
    ("track.atGrade.1000m.dry.single", 30000000),
    ("track.deepTunnel.1000m.dry.double", 315000000),
    ("track.highViaduct.1000m.baySea.quadruple", 1081080000),
    ("track.deepTunnel.1000m.underwater.double", 976500000),
    ("ladder.deepTunnelOverAtGrade.permille", 6000),
    ("ladder.maxStack.permille", 9765),
    ("track.embankment.7m.river.double.roundsHalfUp", 828713),
    ("land.viaduct.1000m.urban.double", 45500000),
    ("station.underground.4platforms", 1220000000),
    ("funds.headroom", 5500000000),
    ("payback.ceil.1000000001over1000000", 1001),
    ("route.catalogueL1toL6.meters", 31400),
    ("fullNetwork.total.equalsParts", 0),
    ("fullNetwork.ridersPerDay", 118620),
    ("fullNetwork.tripMeters", 2354),
    ("fullNetwork.undoFee", 0),
]


def scenario_by_id(data, sid):
    for sc in data["scenarios"]:
        if sc["id"] == sid:
            return sc
    raise KeyError(sid)


# --- The canonical text ---------------------------------------------------


def opt(value):
    return "-" if value is None else str(value)


def canonical_lines(data):
    out = ["decision|%d|%s" % (DECISION, TASK)]
    for (name, tier, base, foot) in data["tiers"]:
        out.append("tier|%s|%d|%d|%d" % (name, tier, base, foot))
    for (name, permille, allowed) in data["water"]:
        out.append("water|%s|%d|%s" % (name, permille, ",".join(allowed)))
    for (name, count, permille) in data["tracks"]:
        out.append("tracks|%s|%d|%d" % (name, count, permille))
    for (name, value) in data["land"]:
        out.append("land|%s|%d" % (name, value))
    for (name, value) in data["crossovers"]:
        out.append("crossover|%s|%d" % (name, value))
    out.append("power|%s" % ",".join(data["power"]))
    out.append("gauges|%s" % ",".join(str(g) for g in data["gauges"]))
    for (name, value) in data["rates"]:
        out.append("rate|%s|%d" % (name, value))
    for st in data["stations"]:
        out.append("station|%s|%s|%d|%d|%d" % (st["id"], st["tier"], st["platforms"], st["catchment"], st["transfers"]))
    for l in data["lines"]:
        out.append("line|%s|%d|%s|%s|%s" % (l["id"], l["gauge"], l["power"], l["phase"], ",".join(l["stations"])))
        for i, s in enumerate(l["segments"]):
            out.append("segment|%s#%d|%d|%s|%s|%s|%s|%d" % (
                l["id"], i, s["meters"], s["tier"], s["water"], s["tracks"], s["land"], s["buildings"]))
        for c in l["crossovers"]:
            out.append("crossoverAt|%s#%d|%s" % (l["id"], c["segment"], c["kind"]))
    for sc in data["scenarios"]:
        bp = build_blueprint(data, sc)
        blockers, cost, estimate, after, warnings = gate(data, bp, sc["ledger"], sc["selection"])
        lg = sc["ledger"]
        out.append("scenario|%s|%s|%s|%s|ledger=%d,%d,%d,%d" % (
            sc["id"], sc["selection"], ",".join(sc["stations"]), ",".join(sc["lines"]),
            lg["cash"], lg["limit"], lg["drawn"], lg["reserve"]))
        out.append("verdict|%s|%s" % (sc["id"], ",".join(blockers) if blockers else "approved"))
        out.append("cost|%s|%s|%d|%d|%d|%d|%d|%d" % (
            sc["id"], ",".join(cost["lines"]), cost["track"], cost["land"], cost["buildings"],
            cost["stations"], cost["crossovers"], cost["total"]))
        out.append("estimate|%s|%d|%d|%d|%d|%d|%d|%s" % (
            sc["id"], estimate["riders"], estimate["tripMeters"], estimate["fare"], estimate["revenue"],
            estimate["upkeep"], estimate["net"], opt(estimate["payback"])))
        out.append("after|%s|%d,%d,%d,%d|%s" % (
            sc["id"], after["cash"], after["limit"], after["drawn"], after["reserve"],
            ",".join(warnings) if warnings else "-"))
    for (name, value, category) in standard_cases(data):
        out.append("case|%s|%d|%s" % (name, value, category))
    for f in data["facts"]:
        out.append("fact|%s|%s" % (f["key"], f["category"]))
    return out


def fnv1a64(text):
    value = 0xCBF29CE484222325
    for byte in text.encode("utf-8"):
        value ^= byte
        value = (value * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return value


def digest(data):
    return fnv1a64("\n".join(canonical_lines(data)))


def default_data():
    return {
        "tiers": copy.deepcopy(TIERS), "water": copy.deepcopy(WATER), "tracks": copy.deepcopy(TRACKS),
        "land": copy.deepcopy(LAND), "crossovers": copy.deepcopy(CROSSOVERS), "power": list(POWER),
        "gauges": list(LEGAL_GAUGES), "rates": copy.deepcopy(RATES), "stations": copy.deepcopy(STATIONS),
        "lines": copy.deepcopy(LINES), "scenarios": copy.deepcopy(SCENARIOS), "facts": default_facts(),
    }


# --- The checks -----------------------------------------------------------

SWIFT_FORBIDDEN_TYPES = re.compile(r"\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal)\b")
SWIFT_TYPE_DECL = re.compile(r"^\s*(?:public\s+|internal\s+|private\s+|fileprivate\s+)?(?:struct|enum|class|actor|protocol|typealias)\s+(\w+)", re.M)
SWIFT_EXTENSION = re.compile(r"^\s*(?:public\s+)?extension\s+(\w+)", re.M)

# The words no file of this decision may hold, spelled in pieces so this file
# does not hit its own scan.
FORBIDDEN_WORDS = [
    "@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets" + "-private",
    "railway-reference" + "-private", "duet" + "-ultra", "SwiftRail" + "Mac", "upd" + "ate/",
    "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean",
]


def check_data(data, with_digest=True):
    problems = []
    names = [t[0] for t in data["tiers"]]
    if names != ["deepTunnel", "cutAndCover", "cutting", "atGrade", "embankment", "viaduct", "highViaduct"]:
        problems.append("the ladder is not the seven tiers in order")
    if [t[1] for t in data["tiers"]] != list(range(-3, 4)):
        problems.append("the tiers are not -3 to +3")
    if [w[1] for w in data["water"]] != [1000, 1650, 2600, 3100]:
        problems.append("the water permille are not 1000/1650/2600/3100")
    if [(t[1], t[2]) for t in data["tracks"]] != [(1, 1000), (2, 1750), (4, 3150)]:
        problems.append("the track permille are not 1000/1750/3150")
    for (name, _, allowed) in data["water"]:
        for tier in allowed:
            if tier not in names:
                problems.append("water %s allows unknown tier %s" % (name, tier))
    ids = [s["id"] for s in data["stations"]]
    if len(set(ids)) != len(ids):
        problems.append("the station catalogue repeats an id")
    lids = [l["id"] for l in data["lines"]]
    if len(set(lids)) != len(lids):
        problems.append("the line catalogue repeats an id")
    for sc in data["scenarios"]:
        try:
            bp = build_blueprint(data, sc)
        except KeyError as error:
            problems.append("scenario %s names unknown %s" % (sc["id"], error))
            continue
        blockers, _, _, _, _ = gate(data, bp, sc["ledger"], sc["selection"])
        got = blockers if blockers else ["approved"]
        if got != sc["expected"]:
            problems.append("scenario %s: expected %s, got %s" % (sc["id"], sc["expected"], got))
    if len(data["scenarios"]) != 12:
        problems.append("there are %d scenarios, not 12" % len(data["scenarios"]))
    cases = standard_cases(data)
    if len(cases) != 16:
        problems.append("there are %d standard cases, not 16" % len(cases))
    pinned = dict(CASES_PINNED)
    for (name, value, _) in cases:
        if pinned.get(name) != value:
            problems.append("case %s: pinned %s, computed %d" % (name, pinned.get(name), value))
    keys = {f["key"]: f["category"] for f in data["facts"]}
    for f in data["facts"]:
        if f["category"] not in ("exactMath", "gameDefault"):
            problems.append("fact %s has category %s" % (f["key"], f["category"]))
    for (name, _, _, _) in data["tiers"]:
        for part in ("base", "footprint"):
            if keys.get("tier.%s.%s" % (name, part)) != "gameDefault":
                problems.append("tier %s %s is not a gameDefault fact" % (name, part))
    for (prefix, rows) in (("water", data["water"]), ("tracks", data["tracks"]), ("land", data["land"]),
                           ("crossover", data["crossovers"]), ("rate", data["rates"])):
        for row in rows:
            if keys.get("%s.%s" % (prefix, row[0])) != "gameDefault":
                problems.append("%s %s is not a gameDefault fact" % (prefix, row[0]))
    for (name, _, category) in cases:
        if category not in ("exactMath", "gameDefault"):
            problems.append("case %s has category %s" % (name, category))
    value = digest(data)
    if with_digest and value != DIGEST_PINNED:
        problems.append("digest 0x%016X, pinned 0x%016X" % (value, DIGEST_PINNED))
    return problems


def check_swift():
    problems = []
    for path in (SWIFT_SPEC, SWIFT_ENGINE, SWIFT_TESTS):
        if not path.exists():
            problems.append("%s is missing" % path.name)
            continue
        text = path.read_text(encoding="utf-8")
        if "$" in text:
            problems.append("%s has a dollar sign" % path.name)
        if SWIFT_FORBIDDEN_TYPES.search(text):
            problems.append("%s names a floating-point type" % path.name)
        imports = sorted(set(re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", text, re.M)))
        allowed = {"Foundation"} if path != SWIFT_TESTS else {"Foundation", "GamePresentation", "XCTest"}
        if not set(imports) <= allowed:
            problems.append("%s imports %s" % (path.name, ",".join(imports)))
        if path != SWIFT_TESTS:
            for name in SWIFT_TYPE_DECL.findall(text):
                if not name.startswith(TYPE_PREFIX):
                    problems.append("%s declares %s, not a %s type" % (path.name, name, TYPE_PREFIX))
            for name in SWIFT_EXTENSION.findall(text):
                if not name.startswith(TYPE_PREFIX):
                    problems.append("%s extends %s" % (path.name, name))
    if SWIFT_ENGINE.exists():
        text = SWIFT_ENGINE.read_text(encoding="utf-8")
        found = re.search(r"canonicalDigest:\s*UInt64\s*=\s*0x([0-9A-Fa-f_]+)", text)
        if found is None:
            problems.append("the Swift engine pins no canonicalDigest")
        elif int(found.group(1).replace("_", ""), 16) != DIGEST_PINNED:
            problems.append("the Swift engine pins 0x%s, the audit 0x%016X" % (found.group(1), DIGEST_PINNED))
    return problems


def check_words():
    problems = []
    for path in (SWIFT_SPEC, SWIFT_ENGINE, SWIFT_TESTS, DECISION_DOC, Path(__file__).resolve()):
        if not path.exists():
            problems.append("%s is missing" % path.name)
            continue
        text = path.read_text(encoding="utf-8")
        for word in FORBIDDEN_WORDS:
            if word in text:
                problems.append("%s holds a forbidden word" % path.name)
    if DECISION_DOC.exists():
        first = DECISION_DOC.read_text(encoding="utf-8").splitlines()[0]
        if not first.startswith("### %d. " % DECISION):
            problems.append("the decision's first heading is not ### %d." % DECISION)
    return problems


def run_check():
    problems = check_data(default_data()) + check_swift() + check_words()
    for p in problems:
        print("FAIL", p)
    if problems:
        return 1
    print("OK decision %d: 7 tiers, 4 water crossings, 3 track counts, %d stations, %d lines, "
          "12 scenarios, 16 cases, %d facts, digest 0x%016X" % (
              DECISION, len(STATIONS), len(LINES), len(default_facts()), DIGEST_PINNED))
    return 0


def mutated(change):
    data = default_data()
    change(data)
    return data


def run_selftest():
    def set_water(data):
        data["water"][1] = ("riverBridge", 1600, data["water"][1][2])

    def drop_fact(data):
        data["facts"] = [f for f in data["facts"] if f["key"] != "water.baySeaBridge"]

    def wrong_category(data):
        data["facts"][0]["category"] = "verified"

    def allow_sea_at_grade(data):
        data["water"][2] = ("baySeaBridge", 2600, data["water"][2][2] + ["atGrade"])

    def same_gauge(data):
        for l in data["lines"]:
            if l["id"] == "L7":
                l["gauge"] = 1067

    def cheaper_station(data):
        data["rates"] = [(k, 200000000 if k == "stationSurfaceCredits" else v) for (k, v) in data["rates"]]

    def no_reserve(data):
        for sc in data["scenarios"]:
            if sc["id"] == "reserveBreached":
                sc["ledger"] = dict(sc["ledger"], reserve=0)

    def eleven(data):
        data["scenarios"] = data["scenarios"][:11]

    def swap_tiers(data):
        data["tiers"][0], data["tiers"][1] = data["tiers"][1], data["tiers"][0]

    def bigger_catchment(data):
        data["stations"][0]["catchment"] += 1000

    cases = [
        ("a water permille moves", set_water),
        ("a game default loses its fact", drop_fact),
        ("a fact takes an unknown category", wrong_category),
        ("a sea bridge is allowed at grade", allow_sea_at_grade),
        ("the gauge clash is removed", same_gauge),
        ("a station gets cheaper", cheaper_station),
        ("the reserve buffer is dropped", no_reserve),
        ("a scenario goes missing", eleven),
        ("the ladder is out of order", swap_tiers),
        ("a catchment moves", bigger_catchment),
    ]
    failed = 0
    for (label, change) in cases:
        # Each is caught by a rule or a pinned value, not only by the digest.
        if not check_data(mutated(change), with_digest=False):
            print("FAIL the check missed: %s" % label)
            failed += 1
        else:
            print("ok caught: %s" % label)
    # Rules the scenarios do not reach on their own.
    data = default_data()
    lines = {l["id"]: l for l in data["lines"]}
    stations = {s["id"]: s for s in data["stations"]}

    def bp(sids, lids):
        return {"stations": [stations[s] for s in sids], "lines": [lines[l] for l in lids]}

    expect = [
        ("illegal gauge", issues(data, bp(["S04", "S07", "S08", "S09"], ["L4", "L11"]), "allPhases"), ["illegalGauge:L11:1000"]),
        ("unanchored component", issues(data, bp(["S01", "S02", "S04", "S07", "S08"], ["L1", "L5"]), "allPhases"), ["unanchored:S07"]),
        ("phase 1 empty", issues(data, bp(["S07", "S08"], ["L5"]), "phase1Only"), ["emptySelection"]),
        ("unknown station", issues(data, bp(["S01", "S02"], ["L1"]), "allPhases"), ["unknownStation:L1:S04"]),
    ]
    for (label, got, want) in expect:
        if got != want:
            print("FAIL %s: expected %s, got %s" % (label, want, got))
            failed += 1
        else:
            print("ok rule: %s" % label)
    full = scenario_by_id(data, "fullNetworkOnCredit")
    _, cost, _, after, _ = gate(data, build_blueprint(data, full), full["ledger"], full["selection"])
    if undo(after, full["ledger"], after) != full["ledger"]:
        print("FAIL undo does not restore the ledger")
        failed += 1
    elif undo(dict(after, cash=after["cash"] - 1), full["ledger"], after) is not None:
        print("FAIL a stale undo is accepted")
        failed += 1
    else:
        print("ok rule: undo restores exactly and refuses a stale ledger")
    if fnv1a64("") != 0xCBF29CE484222325 or fnv1a64("a") != 0xAF63DC4C8601EC8C:
        print("FAIL FNV-1a 64 is not the standard one")
        failed += 1
    else:
        print("ok FNV-1a 64 offset and prime")
    print("selftest %s" % ("FAILED" if failed else "OK"))
    return 1 if failed else 0


def run_pending():
    rows = [f for f in default_facts() if f["category"] == "gameDefault"]
    cases = [{"case": n, "value": v} for (n, v, c) in standard_cases(default_data()) if c == "gameDefault"]
    print(json.dumps({"decision": DECISION, "gameDefault": rows, "gameDefaultCases": cases}, ensure_ascii=False, indent=2))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--digest", action="store_true")
    args = parser.parse_args(argv)
    if args.check:
        return run_check()
    if args.selftest:
        return run_selftest()
    if args.pending:
        return run_pending()
    print("0x%016X" % digest(default_data()))
    for row in canonical_lines(default_data()):
        print(row)
    return 0


if __name__ == "__main__":
    sys.exit(main())
