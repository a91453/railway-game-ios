#!/usr/bin/env python3
"""Timetable and operations contract for the Nagoya Wave 1 lines (decision 1483).

    python3 -I -B tools/nagoya-map/nagoya_wave1_timetable_contracts.py --check    # problems, exit 1 on any
    python3 -I -B tools/nagoya-map/nagoya_wave1_timetable_contracts.py --summary  # one line per line, loop, hubs
    python3 -I -B tools/nagoya-map/nagoya_wave1_timetable_contracts.py --pending  # the pending ledger (JSON)

Standard library only, offline. Reads nagoya_wave1_timetable_spec.json and
holds it against decision 1405's contract (nagoya_wave1_spec.json): the same
seven line ids, every stop on its line in line order, trains per hour equal to
the contract's, the Meijo loop closed both ways, turnarounds of at least
120 s, consist counts by ceil(roundTripSeconds * tph / 3600), transfers only
inside the contract's nine interchanges. It also reads the two Swift files the
timetable names (read only): the border portals in MultiRegionContracts.swift
and the timetable's own table in NagoyaWave1TimetableSpec.swift, which must say
the same as the JSON. Nothing here fills in a number the public sources do
not have: those are the pendingItems, recomputed here from the data.
"""
import argparse
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nagoya_wave1_contracts as nc  # noqa: E402

HERE = nc.HERE
ROOT = nc.ROOT
TIMETABLE = HERE / "nagoya_wave1_timetable_spec.json"
SWIFT = ROOT / "Sources" / "GamePresentation" / "NagoyaWave1TimetableSpec.swift"
PORTALS = ROOT / "Sources" / "GameCore" / "World" / "MultiRegionContracts.swift"

DECISION = 1483
PERIODS = ("peak", "offpeak", "lateNight")
MIN_TURNAROUND_S = 120
MIN_WALK_S = 60
HEADWAY_TOLERANCE_MIN = 0.15
LOOP_GUARD_MIN_S = 60
PORTAL_IDS = ("portal-tokaido-central", "portal-tokaido-east")
SHINKANSEN = "tokaidoshinkansen"
MODEL_PREFIX = "nagoya-wave1/"


def load_timetable(path=TIMETABLE):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=nc.unique_object)


def ceil_div(a, b):
    return -(-a // b)


def is_int(value):
    return type(value) is int


def late_night_tph(offpeak):
    return ceil_div(offpeak, 2)


def evens(tph, phase=0):
    """Departures in seconds past the hour, evenly spaced, integer only."""
    return [phase + i * 3600 // tph for i in range(tph)]


def loop_phase(tph):
    return 3600 // (2 * tph)


def one_way_seconds(length_km, speed_kmh):
    return ceil_div(round(length_km * 1000) * 3600, speed_kmh * 1000)


def circular_gap(a, b):
    d = abs(a - b) % 3600
    return min(d, 3600 - d)


def spec_lines(spec):
    return {line["id"]: line for line in spec["lines"]}


def loop_order(line):
    loop = line["loop"]
    return list(line["stations"]) + list(loop["closingVia"]) + [loop["closesAt"]]


def round_trip(line_tt, spec_line, pattern):
    turn = line_tt["minTurnaroundSeconds"]
    if spec_line["topology"] == "loop":
        return pattern["oneWaySeconds"] + turn
    return 2 * (pattern["oneWaySeconds"] + turn)


def consists(line_tt, spec_line, pattern, tph):
    """ceil(roundTripSeconds * tph / 3600); a loop counts both directions."""
    if tph is None:
        return None
    directions = 2 if spec_line["topology"] == "loop" else 1
    return directions * ceil_div(round_trip(line_tt, spec_line, pattern) * tph, 3600)


def slowest(line_tt):
    return max(line_tt["patterns"], key=lambda p: p["oneWaySeconds"])


# ---------------------------------------------------------------- pending

def required_pending(tt):
    """The pending ledger the data implies, in its canonical order."""
    out = [("timetable", "departureSecondsByStation"), ("patterns", "oneWaySeconds"), ("transfers", "walkSeconds")]
    for line in tt.get("lines", []):
        lid = line.get("id")
        patterns = line.get("patterns", [])
        if any(p.get("peakTph") is None for p in patterns):
            out.append((lid, "peakTph.split"))
        if not line.get("offpeakVerified"):
            out.append((lid, "offpeakTph"))
        out += [(lid, "lateNightTph"), (lid, "nightStabling.depot"), (lid, "modelKeys")]
        for p in patterns:
            if p.get("partialStops"):
                out.append((p.get("id"), "partialStops"))
        for o in line.get("overtakes", []):
            out.append((f'{o.get("faster")}>{o.get("slower")}', "atStations"))
    out += [("meijoLoop", "directionNames"), ("meijoLoop", "counterClockwiseTph"), ("airportExpress", "flightBankWindows")]
    for hub in tt.get("transfers", []):
        for e in hub.get("external", []):
            if e.get("walkSeconds") is None:
                out.append((f'{hub.get("hub")}|{e.get("target")}', "walkSeconds"))
    out.append(("shinkansen", "connectionWindows"))
    return out


# ---------------------------------------------------------------- checks

def check_header(tt):
    problems = []
    if (tt.get("version"), tt.get("decision"), tt.get("spec")) != (1, DECISION, "nagoya_wave1_spec.json"):
        problems.append("header: unexpected version, decision or spec file")
    if tt.get("minTurnaroundFloorSeconds") != MIN_TURNAROUND_S:
        problems.append(f"header: minTurnaroundFloorSeconds must be {MIN_TURNAROUND_S}")
    return problems


def check_periods(lid, line, spec_line):
    problems = []
    service = spec_line["service"]
    for kind in ("peak", "offpeak"):
        if line.get(kind + "Tph") != service[kind + "Tph"]:
            problems.append(f"{lid}: {kind}Tph {line.get(kind + 'Tph')} differs from spec {service[kind + 'Tph']}")
        if line.get(kind + "HeadwayMin") != service[kind + "HeadwayMin"]:
            problems.append(f"{lid}: {kind}HeadwayMin differs from spec")
        tph = line.get(kind + "Tph")
        if is_int(tph) and tph > 0 and abs(60 / tph - service[kind + "HeadwayMin"]) > HEADWAY_TOLERANCE_MIN:
            problems.append(f"{lid}: {kind} headway is not 60 / tph")
    off, late = line.get("offpeakTph"), line.get("lateNightTph")
    if not (is_int(off) and is_int(late)) or late != late_night_tph(off) or not 0 < late <= off:
        problems.append(f"{lid}: lateNightTph must be ceil(offpeakTph / 2)")
    template = line.get("departureTemplate", {})
    for period in PERIODS:
        tph = line.get(period + "Tph")
        if is_int(tph) and tph > 0 and template.get(period) != evens(tph):
            problems.append(f"{lid}: departureTemplate.{period} is not the even template")
    return problems


def check_stops(lid, pattern, spec_line):
    problems = []
    pid = pattern.get("id")
    stations = list(spec_line["stations"])
    index = {code: i for i, code in enumerate(stations)}
    stops, partial = pattern.get("stops", []), pattern.get("partialStops", [])
    for code in stops + partial:
        if code not in index:
            problems.append(f"{pid}: stop {code} is not a station of {lid}")
    known = [index[c] for c in stops if c in index]
    if known != sorted(set(known)):
        problems.append(f"{pid}: stops are not in line order")
    if set(stops) & set(partial):
        problems.append(f"{pid}: a stop is listed as partial too")
    if spec_line["topology"] == "loop":
        if stops != stations or partial:
            problems.append(f"{pid}: the loop calls at every station")
    elif not stops or [stops[0], stops[-1]] != spec_line["termini"]:
        problems.append(f"{pid}: does not run terminus to terminus")
    return problems


def check_patterns(lid, line, spec_line, airport):
    problems = []
    patterns = line.get("patterns", [])
    services = [p.get("gameService") for p in patterns]
    if sorted(services) != sorted(spec_line["gameServices"]) or len(set(services)) != len(services):
        problems.append(f"{lid}: patterns do not match gameServices {spec_line['gameServices']}")
    ids = [p.get("id") for p in patterns]
    if len(set(ids)) != len(ids) or any(not str(i).startswith(lid + "|") for i in ids):
        problems.append(f"{lid}: pattern ids must be unique and start with the line id")
    stock = {s["series"]: s for s in spec_line["rollingStock"]}
    for p in patterns:
        pid = p.get("id")
        problems += check_stops(lid, p, spec_line)
        for period in PERIODS:
            tph = p.get(period + "Tph")
            if tph is not None and (not is_int(tph) or tph < 0):
                problems.append(f"{pid}: invalid {period}Tph")
        speed, one_way = p.get("planningSpeedKmh"), p.get("oneWaySeconds")
        if p.get("oneWayBasis") == "spec":
            if speed is not None or one_way != airport["fastestRailToMeitetsuNagoyaMin"] * 60:
                problems.append(f"{pid}: a spec run time is the airport's fastest run")
        elif not (is_int(speed) and speed > 0 and one_way == one_way_seconds(spec_line["lengthKm"], speed)):
            problems.append(f"{pid}: oneWaySeconds does not follow planningSpeedKmh")
        series = stock.get(p.get("series"))
        if series is None or p.get("cars") != max(series["cars"]):
            problems.append(f"{pid}: series or cars not the line's rolling stock")
        if not str(p.get("modelKey", "")).startswith(MODEL_PREFIX) or p.get("modelStatus") != "pendingWave1Model":
            problems.append(f"{pid}: model key must be a pending Wave 1 key")
    single = len(patterns) == 1
    for period in PERIODS:
        values = [p.get(period + "Tph") for p in patterns]
        total = line.get(period + "Tph")
        if single and values != [total]:
            problems.append(f"{lid}: the single pattern's {period}Tph must equal the line's")
        if period != "peak" and None in values:
            problems.append(f"{lid}: {period}Tph must be set for every pattern")
        if None not in values and all(is_int(v) for v in values) and sum(values) != total:
            problems.append(f"{lid}: {period} patterns sum to {sum(values)}, not {total}")
    return problems


def check_turnaround_fleet(lid, line, spec_line):
    problems = []
    turn = line.get("minTurnaroundSeconds")
    if not is_int(turn) or turn < MIN_TURNAROUND_S:
        problems.append(f"{lid}: minTurnaroundSeconds below {MIN_TURNAROUND_S}")
        return problems
    basis = slowest(line)
    fleet = line.get("fleet", {})
    if fleet.get("basisPattern") != basis["id"] or fleet.get("roundTripSeconds") != round_trip(line, spec_line, basis):
        problems.append(f"{lid}: fleet basis must be the slowest pattern's round trip")
    for period in PERIODS:
        if fleet.get(period) != consists(line, spec_line, basis, line[period + "Tph"]):
            problems.append(f"{lid}: fleet.{period} is not ceil(roundTripSeconds * tph / 3600)")
    if line.get("nightStabling", {}).get("consists") != fleet.get("peak"):
        problems.append(f"{lid}: night stabling must hold the peak fleet")
    return problems


def check_overtakes(lid, line):
    problems = []
    by_id = {p.get("id"): p for p in line.get("patterns", [])}
    for o in line.get("overtakes", []):
        fast, slow = by_id.get(o.get("faster")), by_id.get(o.get("slower"))
        if fast is None or slow is None:
            problems.append(f"{lid}: overtake names an unknown pattern")
            continue
        slow_served = set(slow["stops"]) | set(slow["partialStops"])
        if not set(fast["stops"]) < slow_served or fast["oneWaySeconds"] >= slow["oneWaySeconds"]:
            problems.append(f"{lid}: {fast['id']} must stop at fewer stations and run faster than {slow['id']}")
    return problems


def check_lines(tt, spec):
    problems = []
    specs = spec_lines(spec)
    lines = tt.get("lines", [])
    if [line.get("id") for line in lines] != list(specs):
        return [f"line ids {[line.get('id') for line in lines]} differ from spec {list(specs)}"]
    for line in lines:
        lid = line["id"]
        spec_line = specs[lid]
        if line.get("topology") != spec_line["topology"]:
            problems.append(f"{lid}: topology differs from spec")
        problems += check_periods(lid, line, spec_line)
        problems += check_patterns(lid, line, spec_line, spec["airport"])
        problems += check_turnaround_fleet(lid, line, spec_line)
        problems += check_overtakes(lid, line)
    return problems


def check_loop(tt, spec):
    problems = []
    loop = tt.get("meijoLoop", {})
    spec_line = spec_lines(spec).get(loop.get("lineID"))
    if spec_line is None or spec_line["topology"] != "loop":
        return ["meijoLoop: lineID is not the contract's loop"]
    order = loop_order(spec_line)
    if loop.get("clockwise") != order:
        problems.append("meijoLoop: clockwise is not the contract's loop order")
    if loop.get("counterClockwise") != list(reversed(order)):
        problems.append("meijoLoop: counterClockwise is not the loop reversed")
    for name in ("clockwise", "counterClockwise"):
        ring = loop.get(name) or []
        if not ring or ring[0] != ring[-1] or ring[0] != spec_line["loop"]["closesAt"]:
            problems.append(f"meijoLoop: {name} does not close at {spec_line['loop']['closesAt']}")
    if loop.get("referenceStation") != spec_line["loop"]["closesAt"]:
        problems.append("meijoLoop: the reference station is where the loop closes")
    line = next((x for x in tt.get("lines", []) if x.get("id") == loop.get("lineID")), None)
    if line is None:
        return problems + ["meijoLoop: no line entry"]
    pattern = line["patterns"][0]
    if loop.get("lapSeconds") != pattern["oneWaySeconds"] or loop.get("recoverySecondsPerLap") != line["minTurnaroundSeconds"]:
        problems.append("meijoLoop: lap and recovery differ from the line's pattern")
    guard = loop.get("antiSimultaneousGuardSeconds")
    if not is_int(guard) or guard < LOOP_GUARD_MIN_S:
        problems.append(f"meijoLoop: antiSimultaneousGuardSeconds below {LOOP_GUARD_MIN_S}")
        guard = LOOP_GUARD_MIN_S
    dispatch = loop.get("dispatch", {})
    for period in PERIODS:
        tph = line[period + "Tph"]
        got = dispatch.get(period, {})
        cw, ccw = evens(tph), evens(tph, loop_phase(tph))
        if (got.get("tph"), got.get("clockwise"), got.get("counterClockwise")) != (tph, cw, ccw):
            problems.append(f"meijoLoop: dispatch.{period} is not the even, offset schedule")
            continue
        gap = min(circular_gap(a, b) for a in cw for b in ccw)
        if gap < guard:
            problems.append(f"meijoLoop: {period} departures {gap} s apart at {loop['referenceStation']}")
    if loop.get("meikoThroughRunningInWave1") is not False:
        problems.append("meijoLoop: the Meiko Line through running is not in Wave 1")
    return problems


def check_airport(tt, spec):
    problems = []
    a = tt.get("airportExpress", {})
    airport = spec["airport"]
    line = next((x for x in tt.get("lines", []) if x.get("id") == a.get("lineID")), None)
    if line is None or a.get("lineID") != airport["railLine"] or a.get("railStation") != airport["railStation"]:
        return ["airportExpress: line or station differs from the contract's airport"]
    if a.get("airportIATA") != airport["iata"]:
        problems.append("airportExpress: airport differs from the contract's")
    by_id = {p["id"]: p for p in line["patterns"]}
    express = by_id.get(a.get("pattern"))
    if express is None:
        return problems + ["airportExpress: unknown pattern"]
    if express["stops"][0] != a.get("origin") or express["stops"][-1] != a.get("railStation"):
        problems.append("airportExpress: does not run origin to airport")
    if express["oneWaySeconds"] != airport["fastestRailToMeitetsuNagoyaMin"] * 60:
        problems.append("airportExpress: run time differs from the contract's fastest")
    served = set(express["stops"]) | set(express["partialStops"])
    others = a.get("strictSubsetOf", [])
    if sorted(others) != sorted(set(by_id) - {express["id"]}):
        problems.append("airportExpress: must be compared with every other pattern of the line")
    for other in others:
        if other not in by_id or not served < set(by_id[other]["stops"]) | set(by_id[other]["partialStops"]):
            problems.append(f"airportExpress: stops are not a strict subset of {other}")
    return problems


def check_transfers(tt, spec):
    problems = []
    hubs = spec["interchanges"]
    line_of = {s["code"]: s["line"] for s in spec["stations"]}
    transfers = tt.get("transfers", [])
    if [h.get("hub") for h in transfers] != list(hubs):
        return [f"transfers: hubs {[h.get('hub') for h in transfers]} differ from the nine interchanges"]
    for h in transfers:
        hid = h["hub"]
        members = hubs[hid]["members"]
        expected = {frozenset((a, b)) for i, a in enumerate(members) for b in members[i + 1:] if line_of[a] != line_of[b]}
        seen = set()
        for pair in h.get("pairs", []):
            a, b, walk = pair.get("a"), pair.get("b"), pair.get("walkSeconds")
            key = frozenset((a, b))
            if a not in members or b not in members or a == b:
                problems.append(f"transfers: {hid} pair {a}-{b} is not two of its members")
            elif key in seen:
                problems.append(f"transfers: {hid} pair {a}-{b} listed twice")
            seen.add(key)
            if not is_int(walk) or walk < MIN_WALK_S:
                problems.append(f"transfers: {hid} pair {a}-{b} walk must be at least {MIN_WALK_S} s")
        if seen != expected:
            problems.append(f"transfers: {hid} pairs must cover every two members on different lines once")
        for e in h.get("external", []):
            if e.get("member") not in members:
                problems.append(f"transfers: {hid} external {e.get('target')} from a station outside the hub")
            walk = e.get("walkSeconds")
            if walk is not None and (not is_int(walk) or walk < MIN_WALK_S):
                problems.append(f"transfers: {hid} external walk must be at least {MIN_WALK_S} s")
            if e.get("inWave1") is not False:
                problems.append(f"transfers: {hid} external {e.get('target')} is outside Wave 1")
    return problems


def portal_regions(text):
    found = {}
    for m in re.finditer(r'portal\("([a-z-]+)",\s*\.(\w+),\s*\.(\w+),[^\[]*\[([^\]]*)\]', text):
        found[m.group(1)] = ({m.group(2), m.group(3)}, set(re.findall(r'"([^"]+)"', m.group(4))))
    return found


def check_shinkansen(tt, portal_text):
    problems = []
    s = tt.get("shinkansen", {})
    if s.get("system") != SHINKANSEN or s.get("inWave1") is not False:
        problems.append("shinkansen: must be the Tokaido Shinkansen, outside Wave 1")
    portals = portal_regions(portal_text)
    if sorted(s.get("portals", [])) != sorted(PORTAL_IDS):
        problems.append(f"shinkansen: portals must be {list(PORTAL_IDS)}")
    for pid in s.get("portals", []):
        regions, systems = portals.get(pid, (set(), set()))
        if "jpNagoya" not in regions or SHINKANSEN not in systems:
            problems.append(f"shinkansen: portal {pid} is not a Tokaido Shinkansen portal of jp-nagoya")
    links = {h["hub"]: {e.get("target") for e in h.get("external", [])} for h in tt.get("transfers", [])}
    for service in s.get("services", []):
        for hub in service.get("stopsAt", []) + service.get("partialStopsAt", []):
            if SHINKANSEN not in links.get(hub, set()):
                problems.append(f"shinkansen: {service.get('name')} stops at {hub} with no walk to the platforms")
    if [x.get("name") for x in s.get("services", [])] != ["のぞみ", "ひかり", "こだま"]:
        problems.append("shinkansen: services must be のぞみ, ひかり, こだま")
    return problems


def check_pending(tt):
    want = required_pending(tt)
    got = [(p.get("scope"), p.get("field")) for p in tt.get("pendingItems", [])]
    problems = []
    if got != want:
        missing = [x for x in want if x not in got]
        extra = [x for x in got if x not in want]
        problems.append(f"pendingItems differ from the data: missing {missing}, extra {extra}"
                        if missing or extra else "pendingItems are out of order")
    if any(not nc.text_ok(p.get("reason")) for p in tt.get("pendingItems", [])):
        problems.append("pendingItems: every item needs a reason")
    return problems


# ---------------------------------------------------------------- Swift

PATTERN_RE = re.compile(
    r'id: "([^"]+)", gameService: "([^"]+)", stops: \[([^\]]*)\], partialStops: \[([^\]]*)\],\s*'
    r'peakTph: (nil|\d+), offpeakTph: (nil|\d+), lateNightTph: (nil|\d+), oneWaySeconds: (\d+), '
    r'planningSpeedKmh: (nil|\d+), series: "([^"]+)", cars: (\d+), modelKey: "([^"]+)"')
LINE_RE = re.compile(
    r'id: "([^"]+)", peakTph: (\d+), peakHeadwayMin: ([\d.]+), offpeakTph: (\d+), offpeakHeadwayMin: ([\d.]+), '
    r'lateNightTph: (\d+), offpeakVerified: (true|false), minTurnaroundSeconds: (\d+)')
PAIR_RE = re.compile(r'\.init\("([A-Z]+\d+)", "([A-Z]+\d+)", walkSeconds: (\d+)\)')
EXTERNAL_RE = re.compile(r'\.init\(member: "([^"]+)", target: "([^"]+)", walkSeconds: (nil|\d+)')
PENDING_RE = re.compile(r'\.init\("([^"]+)", "([^"]+)"\)')
GUARD_RE = re.compile(r'antiSimultaneousGuardSeconds: (\d+)')


def _opt(text):
    return None if text == "nil" else int(text)


def _codes(text):
    return re.findall(r'"([^"]+)"', text)


PENDING_MARK = "static let pendingItems: [NagoyaWave1TimetablePendingItem] = ["


def swift_table(text):
    pending_block = text.split(PENDING_MARK, 1)[1] if PENDING_MARK in text else ""
    return {
        "patterns": [(m[0], m[1], _codes(m[2]), _codes(m[3]), _opt(m[4]), _opt(m[5]), _opt(m[6]), int(m[7]),
                      _opt(m[8]), m[9], int(m[10]), m[11]) for m in PATTERN_RE.findall(text)],
        "lines": [(m[0], int(m[1]), float(m[2]), int(m[3]), float(m[4]), int(m[5]), m[6] == "true", int(m[7]))
                  for m in LINE_RE.findall(text)],
        "pairs": [(a, b, int(s)) for a, b, s in PAIR_RE.findall(text)],
        "external": [(m, t, _opt(s)) for m, t, s in EXTERNAL_RE.findall(text)],
        "pending": PENDING_RE.findall(pending_block.split("]", 1)[0]) if pending_block else [],
        "guard": [int(g) for g in GUARD_RE.findall(text)],
    }


def json_table(tt):
    return {
        "patterns": [(p["id"], p["gameService"], p["stops"], p["partialStops"], p["peakTph"], p["offpeakTph"],
                      p["lateNightTph"], p["oneWaySeconds"], p["planningSpeedKmh"], p["series"], p["cars"], p["modelKey"])
                     for line in tt["lines"] for p in line["patterns"]],
        "lines": [(x["id"], x["peakTph"], float(x["peakHeadwayMin"]), x["offpeakTph"], float(x["offpeakHeadwayMin"]),
                   x["lateNightTph"], x["offpeakVerified"], x["minTurnaroundSeconds"]) for x in tt["lines"]],
        "pairs": [(p["a"], p["b"], p["walkSeconds"]) for h in tt["transfers"] for p in h["pairs"]],
        "external": [(e["member"], e["target"], e["walkSeconds"]) for h in tt["transfers"] for e in h["external"]],
        "pending": [(p["scope"], p["field"]) for p in tt["pendingItems"]],
        "guard": [tt["meijoLoop"]["antiSimultaneousGuardSeconds"]],
    }


def check_swift(tt, swift_text):
    if swift_text is None:
        return ["swift: NagoyaWave1TimetableSpec.swift is missing"]
    try:
        ours = json_table(tt)
    except (KeyError, TypeError):
        return ["swift: the JSON is too broken to compare"]
    theirs = swift_table(swift_text)
    return [f"swift: {name} differ from the JSON" for name in ours if ours[name] != theirs[name]]


# ---------------------------------------------------------------- entry points

def read(path):
    return path.read_text(encoding="utf-8") if path.exists() else None


def problems(tt, spec, swift_text=None, portal_text=None):
    swift_text = read(SWIFT) if swift_text is None else swift_text
    portal_text = read(PORTALS) or "" if portal_text is None else portal_text
    found = check_header(tt)
    line_problems = check_lines(tt, spec)
    found += line_problems
    if not any(p.startswith("line ids") for p in line_problems):
        try:
            found += check_loop(tt, spec)
            found += check_airport(tt, spec)
        except (KeyError, TypeError, IndexError) as error:
            found.append(f"structure: {error!r}")
    found += check_transfers(tt, spec)
    found += check_shinkansen(tt, portal_text)
    found += check_pending(tt)
    found += check_swift(tt, swift_text)
    return found


def summary(tt, spec):
    specs = spec_lines(spec)
    out = []
    for line in tt["lines"]:
        spec_line = specs[line["id"]]
        basis = slowest(line)
        out.append(f'{line["id"]}: peak {line["peakTph"]}/h, offpeak {line["offpeakTph"]}/h, late {line["lateNightTph"]}/h; '
                   f'{len(line["patterns"])} patterns; round trip {round_trip(line, spec_line, basis)} s; '
                   f'consists peak {line["fleet"]["peak"]}, offpeak {line["fleet"]["offpeak"]}, late {line["fleet"]["lateNight"]}')
    loop = tt["meijoLoop"]
    gaps = {p: min(circular_gap(a, b) for a in loop["dispatch"][p]["clockwise"] for b in loop["dispatch"][p]["counterClockwise"])
            for p in PERIODS}
    out.append(f'meijoLoop: {len(loop["clockwise"]) - 1} stops a lap both ways, closest departures at '
               f'{loop["referenceStation"]}: ' + ", ".join(f"{p} {g} s" for p, g in gaps.items()))
    pairs = sum(len(h["pairs"]) for h in tt["transfers"])
    out.append(f'transfers: {len(tt["transfers"])} hubs, {pairs} walking pairs; pending {len(tt["pendingItems"])}')
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="list problems (default)")
    group.add_argument("--summary", action="store_true", help="one line per line, the loop and the hubs")
    group.add_argument("--pending", action="store_true", help="the pending ledger as JSON")
    args = parser.parse_args(argv)
    tt, spec = load_timetable(), nc.load_contract()
    found = problems(tt, spec)
    if args.pending:
        print(json.dumps(tt["pendingItems"], ensure_ascii=False, indent=1))
    elif args.summary:
        print("\n".join(summary(tt, spec)))
    if found:
        print("\n".join(found), file=sys.stderr)
        return 1
    if not (args.pending or args.summary):
        print(f"nagoya wave 1 timetable: {len(tt['lines'])} lines, "
              f"{sum(len(x['patterns']) for x in tt['lines'])} patterns, {len(tt['pendingItems'])} pending, 0 problems")
    return 0


if __name__ == "__main__":
    sys.exit(main())
