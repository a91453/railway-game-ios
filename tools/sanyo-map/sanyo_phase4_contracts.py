#!/usr/bin/env python3
"""Check the Sanyo map's Phase 4 wiring contract against itself, the game and
its Swift tables (decision 1481, SANYO-PHASE4-WIRING-SPEC).

    python3 -I tools/sanyo-map/sanyo_phase4_contracts.py --check [--summary]

Standard library only, offline. Prints the problems and exits 1 when any check
fails; exits 0 when the contract, the game's files it reads and
`Sources/GamePresentation/SanyoPhase4WiringSpec.swift` agree.

What it holds:
- the twelve Sanyo Shinkansen stations, Shin-Kobe to Shin-Iwakuni, in
  strictly rising kilometres, each on the map its side of the border portals;
- the platform and passing-track layouts against the stopping patterns: a
  station with no through track is stopped at by every train that runs
  through it, and Mihara's through tracks stay `uncertain` with a pending item;
- the voice risks and the override table, both ways;
- the Okayama and Hiroshima depots, at the stations trains turn at;
- the six standard daytime patterns, every stop one of the twelve stations;
- the eleven regional lines' gauge and power classes, which classes may
  share track and which pairs a gauge-only check would wrongly let;
- the PLATEAU grid squares each station needs (JIS X 0410 third level);
- the four network milestones against the 2026 baseline;
- and the Swift tables, field by field.
"""
import argparse
from datetime import date
import json
import math
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SPEC = HERE / "sanyo_phase4_spec.json"
SWIFT = ROOT / "Sources/GamePresentation/SanyoPhase4WiringSpec.swift"
TRACK_GAUGE = ROOT / "Sources/GameCore/Railway/TrackGauge.swift"
PORTALS = ROOT / "Sources/GameCore/World/MultiRegionContracts.swift"
OVERSEAS = ROOT / "Sources/GamePresentation/OverseasMaps.swift"
FUKUOKA_NAMES = ROOT / "tools/fukuoka-map/sanyo-shinkansen/station_names.json"
KANSAI_NAMES = ROOT / "tools/kansai-map/staged/sanyoshinkansen/station_names.json"

DECISION = 1481
# Kept here as well as in the JSON so that an edit to one alone is caught.
STATION_IDS = [
    "shin-kobe", "nishi-akashi", "himeji", "aioi", "okayama", "shin-kurashiki",
    "fukuyama", "shin-onomichi", "mihara", "higashi-hiroshima", "hiroshima", "shin-iwakuni",
]
PATTERN_IDS = ["nozomiHakataA", "nozomiHakataB", "nozomiHiroshima", "sakura", "hikariOkayama", "kodamaSanyo"]
ALL_STATIONS_PATTERN = "kodamaSanyo"
LINE_IDS = [
    "jrwest:sanyo-okayama", "jrwest:marine-liner", "jrwest:yakumo", "okaden:higashiyama", "okaden:seikibashi",
    "jrwest:sanyo-hiroshima", "jrwest:kabe", "jrwest:kure", "hiroden:city", "hiroden:miyajima", "astram:1",
]
CLASS_IDS = [
    "shinkansen-ac25000-60hz-overhead", "cape-dc1500-overhead", "cape-dc600-overhead",
    "standard-dc600-overhead", "rubber-dc750-side-rail",
]
MILESTONE_IDS = ["hiroshima-minamoa", "hiroden-ekimae-ohashi", "hiroden-loop", "okaden-station-plaza"]
DEPOT_IDS = ["okayama", "hiroshima"]
# What the game's `TrackGauge` should give each system once it knows it.
GAME_GAUGE = {"sanyoshinkansen": "shinkansen", "jrwest": "cape", "okaden": "cape", "hiroden": "standard"}
GUIDEWAY_SYSTEMS = {"astram"}
# The class every regional line of a system runs on (the Swift checker's
# `systemTraction`).
SYSTEM_CLASS = {
    "jrwest": "cape-dc1500-overhead", "okaden": "cape-dc600-overhead",
    "hiroden": "standard-dc600-overhead", "astram": "rubber-dc750-side-rail",
}
CLASS_GAUGE = {1067: "cape", 1435: "standard"}
HYPHEN_PREFIXES = ("Shin", "Higashi", "Nishi")
LAYOUT_FORMS = {"opposed", "island", "islandAndOpposed"}
PASSING = {"none", "present", "uncertain"}
RISKS = {"high", "medium", "low"}
EARTH_M = 6_371_008.8


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key {key}")
        result[key] = value
    return result


def load_contract(path=SPEC):
    return json.loads(Path(path).read_text(encoding="utf-8"), object_pairs_hook=unique_object)


def text_ok(value):
    """Non-empty, no surrounding blanks, no invisible or control characters."""
    return isinstance(value, str) and bool(value) and value.strip() == value and value.isprintable()


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def iso_date(value):
    try:
        return isinstance(value, str) and date.fromisoformat(value).isoformat() == value
    except ValueError:
        return False


def month_or_day(value):
    return iso_date(value) or (isinstance(value, str) and re.fullmatch(r"\d{4}-(0[1-9]|1[0-2])", value) is not None)


def hiragana(value):
    return isinstance(value, str) and bool(value) and all("ぁ" <= c <= "ゟ" or c == "ー" for c in value)


def pending_has(contract, scope, field):
    return any(p.get("scope") == scope and p.get("field") == field for p in contract.get("pending", []))


# MARK: - Grid squares (JIS X 0410)

def mesh_indices(lat, lon):
    return math.floor(lat * 120), math.floor((lon - 100) * 80)


def mesh_code(row, column):
    return f"{row // 80:02d}{column // 80:02d}{(row % 80) // 10}{(column % 80) // 10}{row % 10}{column % 10}"


def mesh_of(lat, lon):
    return mesh_code(*mesh_indices(lat, lon))


def mesh_parse(code):
    if not (isinstance(code, str) and re.fullmatch(r"\d{8}", code)):
        return None
    d = [int(c) for c in code]
    return (d[0] * 10 + d[1]) * 80 + d[4] * 10 + d[6], (d[2] * 10 + d[3]) * 80 + d[5] * 10 + d[7]


def edge_distances_m(lat, lon):
    per_degree = EARTH_M * math.pi / 180
    row_fraction = lat * 120 - math.floor(lat * 120)
    column_fraction = (lon - 100) * 80 - math.floor((lon - 100) * 80)
    ns = per_degree / 120
    ew = per_degree * math.cos(math.radians(lat)) / 80
    return {"south": row_fraction * ns, "north": (1 - row_fraction) * ns,
            "west": column_fraction * ew, "east": (1 - column_fraction) * ew}


def mesh_required(lat, lon, within_m):
    row, column = mesh_indices(lat, lon)
    edges = edge_distances_m(lat, lon)
    rows = [0] + ([-1] if edges["south"] < within_m else []) + ([1] if edges["north"] < within_m else [])
    columns = [0] + ([-1] if edges["west"] < within_m else []) + ([1] if edges["east"] < within_m else [])
    return [mesh_code(row + dr, column + dc) for dr in rows for dc in columns]


def mesh_neighbours(a, b):
    p, q = mesh_parse(a), mesh_parse(b)
    return p is not None and q is not None and a != b and abs(p[0] - q[0]) <= 1 and abs(p[1] - q[1]) <= 1


# MARK: - Classes

def classes_by_id(contract):
    return {c["id"]: c for c in contract["tractionClasses"]}


def mismatches(a, b):
    keys = ("guidance", "gaugeMm", "loading", "current", "volts", "hz", "collection")
    return [k for k in keys if a.get(k) != b.get(k)]


def blind_spot(a, b):
    """A gauge-only check would let these two share track though they cannot."""
    if a["id"] == b["id"]:
        return False
    if a["guidance"] != b["guidance"]:
        return True
    return a["gaugeMm"] == b["gaugeMm"] and bool(mismatches(a, b))


def class_gauge(c):
    if c.get("guidance") != "steelRail" or c.get("gaugeMm") is None:
        return None
    if c.get("loading") == "shinkansen":
        return "shinkansen"
    return CLASS_GAUGE.get(c["gaugeMm"])


# MARK: - Checks

def check_header(contract):
    problems = []
    if (contract.get("version"), contract.get("decision"), contract.get("task")) != (1, DECISION, "SANYO-PHASE4-WIRING-SPEC"):
        problems.append("header: unexpected version, decision or task")
    if not iso_date(contract.get("checkedOn")):
        problems.append("header: checkedOn is not a date")
    baseline = contract.get("baseline", {})
    if not iso_date(baseline.get("date")) or baseline.get("year") != int(str(baseline.get("date", "0"))[:4] or 0):
        problems.append("header: baseline date and year disagree")
    if contract.get("region") != "jp-sanyo":
        problems.append("header: region is not jp-sanyo")
    if contract.get("portals") != {"east": "portal-sanyo-kansai", "west": "portal-kanmon"}:
        problems.append("header: portals")
    for key, value in contract.get("sources", {}).items():
        if not text_ok(value):
            problems.append(f"header: source {key} empty")
    shin = contract.get("shinkansen", {})
    if shin.get("id") != "sanyoshinkansen:SY" or shin.get("maxKmh") != 300 or shin.get("kmOrigin") != "新大阪":
        problems.append("shinkansen: id, kmOrigin or maxKmh")
    if shin.get("tractionClass") != CLASS_IDS[0]:
        problems.append("shinkansen: traction class")
    return problems


def check_stations(contract):
    problems = []
    stations = contract["stations"]
    ids = [s.get("id") for s in stations]
    if ids != STATION_IDS:
        problems.append(f"stations: ids {ids} are not the twelve in order")
    if len(set(ids)) != len(ids):
        problems.append("stations: duplicate id")
    kms = [s.get("kmFromShinOsaka") for s in stations]
    if not all(number(k) for k in kms):
        problems.append("stations: kilometres missing")
    else:
        for a, b in zip(stations, stations[1:]):
            if not a["kmFromShinOsaka"] < b["kmFromShinOsaka"]:
                problems.append(f"stations: km not strictly rising at {a['id']}→{b['id']}")
    for index, s in enumerate(stations):
        sid = s.get("id")
        for field in ("ja", "zh", "en", "kana"):
            if not text_ok(s.get(field)):
                problems.append(f"station {sid}: {field} empty")
        if not hiragana(s.get("kana")):
            problems.append(f"station {sid}: kana is not hiragana")
        en = s.get("en", "")
        for prefix in HYPHEN_PREFIXES:
            if en.startswith(prefix) and not en.startswith(prefix + "-"):
                problems.append(f"station {sid}: English name lacks the hyphen after {prefix}")
        for code in s.get("jrCodes", []):
            if not re.fullmatch(r"JR-[A-Z]\d{2}", code):
                problems.append(f"station {sid}: JR code {code}")
        wanted = "jp-kansai" if index == 0 else "fukuoka" if index == len(stations) - 1 else "jp-sanyo"
        if s.get("region") != wanted:
            problems.append(f"station {sid}: region {s.get('region')} is not {wanted}")
        opened = s.get("opened")
        if opened is not None and not (iso_date(opened) or re.fullmatch(r"\d{4}", str(opened))):
            problems.append(f"station {sid}: opened {opened}")
        tph = s.get("daytimeDownTph", {})
        if not (isinstance(tph.get("min"), int) and isinstance(tph.get("max"), int) and 1 <= tph["min"] <= tph["max"]):
            problems.append(f"station {sid}: daytimeDownTph")
        if not (isinstance(s.get("extraTerminatingDownTph"), int) and s["extraTerminatingDownTph"] >= 0):
            problems.append(f"station {sid}: extraTerminatingDownTph")
        muni = s.get("municipality", {})
        if not (isinstance(muni.get("code"), str) and re.fullmatch(r"\d{5}", muni["code"]) and text_ok(muni.get("ja"))):
            problems.append(f"station {sid}: municipality")
        problems += check_layout(contract, s)
    return problems


def check_layout(contract, s):
    sid, lay = s["id"], s.get("layout", {})
    problems = []
    form, platforms, tracks = lay.get("form"), lay.get("platforms"), lay.get("platformTracks")
    passing, through, total = lay.get("passing"), lay.get("passingTracks"), lay.get("totalTracks")
    if form not in LAYOUT_FORMS or passing not in PASSING:
        return [f"station {sid}: layout form or passing"]
    if not (isinstance(platforms, int) and isinstance(tracks, int) and 1 <= platforms <= tracks):
        return [f"station {sid}: platforms and tracks"]
    if form == "island" and tracks != platforms * 2:
        problems.append(f"station {sid}: island platforms take two tracks each")
    if form == "opposed" and tracks != platforms:
        problems.append(f"station {sid}: side platforms take one track each")
    if form == "islandAndOpposed" and tracks != platforms + 1:
        problems.append(f"station {sid}: an island and a side platform take three tracks")
    if passing == "none" and (through != 0 or lay.get("allTrainsStop") is not True):
        problems.append(f"station {sid}: no through track, so every train must stop")
    if passing == "present" and not (isinstance(through, int) and through >= 1):
        problems.append(f"station {sid}: through tracks present but not counted")
    if passing == "uncertain":
        if through is not None or total is not None:
            problems.append(f"station {sid}: uncertain through tracks are counted")
        if not pending_has(contract, f"station:{sid}", "layout.passing"):
            problems.append(f"station {sid}: uncertain through tracks have no pending item")
    if isinstance(through, int) and total != tracks + through:
        problems.append(f"station {sid}: totalTracks is not platform plus through tracks")
    numbers = lay.get("trackNumbers", [])
    if numbers and (len(numbers) != tracks or len({n.get("number") for n in numbers}) != len(numbers)):
        problems.append(f"station {sid}: track numbers do not match the platform tracks")
    reserved = lay.get("reserved")
    if reserved is not None and not (reserved.get("platforms", 0) > platforms and reserved.get("platformTracks", 0) > tracks):
        problems.append(f"station {sid}: reserved layout is not bigger")
    return problems


def pattern_span(stations, pattern):
    index = {s["id"]: i for i, s in enumerate(stations)}
    stops = [index[x] for x in pattern["stops"] if x in index]
    if not stops:
        return None
    start = 0 if pattern.get("entersFromEast") else stops[0]
    end = len(stations) - 1 if pattern.get("exitsToWest") else stops[-1]
    return range(start, end + 1) if start <= end else None


def terminating(contract, sid):
    return [p for p in contract["stoppingPatterns"] if not p.get("exitsToWest") and (p.get("stops") or [None])[-1] == sid]


def originating(contract, sid):
    return [p for p in contract["stoppingPatterns"] if not p.get("entersFromEast") and (p.get("stops") or [None])[0] == sid]


def check_patterns(contract):
    problems = []
    stations = contract["stations"]
    by_id = {s["id"]: s for s in stations}
    index = {s["id"]: i for i, s in enumerate(stations)}
    patterns = contract["stoppingPatterns"]
    if [p.get("id") for p in patterns] != PATTERN_IDS:
        problems.append("patterns: not the six standard ones in order")
    minutes = []
    for p in patterns:
        pid, stops = p.get("id"), p.get("stops", [])
        unknown = [x for x in stops if x not in by_id]
        if unknown or not stops:
            problems.append(f"pattern {pid}: stops {unknown or 'none'} not among the twelve stations")
            continue
        positions = [index[x] for x in stops]
        if positions != sorted(set(positions)):
            problems.append(f"pattern {pid}: stops out of order or repeated")
        if not p.get("entersFromEast") and by_id[stops[0]]["ja"] != p.get("from"):
            problems.append(f"pattern {pid}: starts in the map but not at its origin")
        if not p.get("exitsToWest") and by_id[stops[-1]]["ja"] != p.get("to"):
            problems.append(f"pattern {pid}: ends in the map but not at its terminus")
        if not (isinstance(p.get("cars"), int) and p["cars"] in (8, 16)):
            problems.append(f"pattern {pid}: cars")
        minute = p.get("shinOsakaMinute")
        if minute is not None:
            if not (isinstance(minute, int) and 0 <= minute < 60) or minute in minutes:
                problems.append(f"pattern {pid}: Shin-Osaka minute {minute}")
            minutes.append(minute)
        span = pattern_span(stations, p)
        if span is None:
            problems.append(f"pattern {pid}: no span")
            continue
        for i in span:
            s = stations[i]
            stopped = s["id"] in stops
            if s["layout"].get("allTrainsStop") and not stopped:
                problems.append(f"pattern {pid}: passes {s['id']}, where every train stops")
            if not stopped and s["layout"].get("passing") == "none":
                problems.append(f"pattern {pid}: passes {s['id']}, which has no through track")
            if pid == ALL_STATIONS_PATTERN and not stopped:
                problems.append(f"pattern {pid}: skips {s['id']}")
    for s in stations:
        sid = s["id"]
        count = sum(sid in p.get("stops", []) for p in patterns) - s["extraTerminatingDownTph"]
        if count > s["daytimeDownTph"]["max"]:
            problems.append(f"station {sid}: {count} patterns stop, more than {s['daytimeDownTph']['max']} an hour")
        if len(terminating(contract, sid)) < s["extraTerminatingDownTph"]:
            problems.append(f"station {sid}: fewer patterns end here than extraTerminatingDownTph")
        if count < s["daytimeDownTph"]["min"] and not pending_has(contract, f"station:{sid}", "daytimeDownTph"):
            problems.append(f"station {sid}: {count} patterns stop but {s['daytimeDownTph']['min']} an hour, and no pending item")
    return problems


def check_voice(contract):
    problems = []
    by_id = {s["id"]: s for s in contract["stations"]}
    seen = set()
    for o in contract.get("ttsOverrides", []):
        key = (o.get("lang"), o.get("station"))
        if key in seen:
            problems.append(f"voice {key}: listed twice")
        seen.add(key)
        s = by_id.get(o.get("station"))
        if s is None or o.get("lang") not in ("ja", "zh"):
            problems.append(f"voice {key}: unknown station or language")
            continue
        if not text_ok(o.get("writeAs")) or not o.get("misreadings") or o["writeAs"] in o["misreadings"]:
            problems.append(f"voice {key}: writeAs or misreadings")
        if o["lang"] == "ja" and o.get("writeAs") != s["kana"]:
            problems.append(f"voice {key}: the Japanese override is not the reading")
    for s in contract["stations"]:
        for lang in ("ja", "zh"):
            risk = s.get("tts", {}).get(lang)
            if risk not in RISKS:
                problems.append(f"station {s['id']}: tts {lang} risk {risk}")
                continue
            if (risk != "low") != ((lang, s["id"]) in seen):
                problems.append(f"station {s['id']}: {lang} risk {risk} and the override table disagree")
    return problems


def check_depots(contract):
    problems = []
    station_ids = {s["id"] for s in contract["stations"]}
    depots = contract.get("depots", [])
    if [d.get("id") for d in depots] != DEPOT_IDS:
        problems.append("depots: not Okayama and Hiroshima")
    for d in depots:
        did = d.get("id")
        if d.get("station") not in station_ids:
            problems.append(f"depot {did}: station {d.get('station')} is not on the line")
        if d.get("parentJA") != "博多総合車両所" or d.get("side") not in ("east", "west"):
            problems.append(f"depot {did}: parent or side")
        if not (d.get("inspectionTracks", 0) >= 1 and d.get("stablingTracks", 0) >= 1 and d.get("testTracks", -1) >= 0):
            problems.append(f"depot {did}: track counts")
        numbers = [n for group in d.get("arrivalTracks", []) for n in group.get("numbers", [])]
        if len(set(numbers)) != len(numbers) or any(g.get("cars", 0) < 1 or not g.get("numbers") for g in d.get("arrivalTracks", [])):
            problems.append(f"depot {did}: arrival tracks")
    for s in contract["stations"]:
        turning = terminating(contract, s["id"]) + originating(contract, s["id"])
        if not turning:
            continue
        depot = next((d for d in depots if d.get("station") == s["id"]), None)
        if depot is None:
            problems.append(f"station {s['id']}: trains turn here but no depot")
            continue
        groups = depot.get("arrivalTracks", [])
        for p in turning:
            if groups and not any(g["cars"] >= p["cars"] for g in groups):
                problems.append(f"depot {depot['id']}: no arrival track for {p['id']}'s {p['cars']} cars")
    return problems


def check_traction(contract):
    problems = []
    classes = contract["tractionClasses"]
    if [c.get("id") for c in classes] != CLASS_IDS:
        problems.append("traction: not the five classes in order")
    by_id = classes_by_id(contract)
    for c in classes:
        if c.get("guidance") == "steelRail" and c.get("gaugeMm") not in (1067, 1435):
            problems.append(f"class {c['id']}: a steel-rail class needs a gauge")
        if c.get("guidance") != "steelRail" and c.get("gaugeMm") is not None:
            problems.append(f"class {c['id']}: a guideway has no gauge")
        if (c.get("current") == "AC") != (c.get("hz") is not None):
            problems.append(f"class {c['id']}: frequency only for alternating current")
    listed = {}
    for pair in contract.get("forbiddenSharedTrack", []):
        key = frozenset(pair.get("classes", []))
        if len(key) != 2 or not key <= set(by_id) or not text_ok(pair.get("reason")):
            problems.append(f"forbidden {pair.get('classes')}: malformed")
            continue
        if key in listed:
            problems.append(f"forbidden {sorted(key)}: listed twice")
        listed[key] = pair
        a, b = (by_id[k] for k in pair["classes"])
        if not mismatches(a, b):
            problems.append(f"forbidden {sorted(key)}: the two classes could share track")
    for i, a in enumerate(classes):
        for b in classes[i + 1:]:
            if blind_spot(a, b) and frozenset((a["id"], b["id"])) not in listed:
                problems.append(f"forbidden: {a['id']} and {b['id']} pass a gauge-only check but are not listed")
    lines = {line["id"]: line for line in contract["regionalLines"]}
    for run in contract.get("throughRunning", []):
        pair = run.get("lines", [])
        if len(pair) != 2 or pair[0] == pair[1] or not all(x in lines for x in pair):
            problems.append(f"through run {pair}: unknown lines")
            continue
        a, b = (by_id.get(lines[x]["tractionClass"]) for x in pair)
        if a is None or b is None or mismatches(a, b):
            problems.append(f"through run {pair}: the two lines cannot share track")
    return problems


def check_lines(contract):
    problems = []
    lines = contract["regionalLines"]
    if [line.get("id") for line in lines] != LINE_IDS:
        problems.append("lines: not the eleven regional lines in order")
    by_class = classes_by_id(contract)
    baseline = contract["baseline"]["date"]
    for line in lines:
        lid = line.get("id")
        system = str(lid).split(":")[0]
        if line.get("tractionClass") not in by_class or line["tractionClass"] == CLASS_IDS[0]:
            problems.append(f"line {lid}: traction class {line.get('tractionClass')}")
            continue
        c = by_class[line["tractionClass"]]
        if SYSTEM_CLASS.get(system) != line["tractionClass"]:
            problems.append(f"line {lid}: class {line['tractionClass']} is not {system}'s {SYSTEM_CLASS.get(system)}")
        if system in GUIDEWAY_SYSTEMS and c["guidance"] == "steelRail":
            problems.append(f"line {lid}: a guideway on steel rails")
        if system in GAME_GAUGE and class_gauge(c) != GAME_GAUGE[system]:
            problems.append(f"line {lid}: class gauge {class_gauge(c)} is not the system's {GAME_GAUGE[system]}")
        if line.get("area") not in ("okayama", "hiroshima"):
            problems.append(f"line {lid}: area")
        for field in ("operatorJA", "nameJA", "nameZH", "nameEN"):
            if not text_ok(line.get(field)):
                problems.append(f"line {lid}: {field} empty")
        if len(line.get("termini", [])) not in (0, 2):
            problems.append(f"line {lid}: termini")
        if line.get("lengthKm") is not None and not (number(line["lengthKm"]) and line["lengthKm"] > 0):
            problems.append(f"line {lid}: lengthKm")
        for stock in line.get("stock", []):
            low, high = stock.get("carsMin"), stock.get("carsMax")
            if (low is None) != (high is None) or (low is not None and not 1 <= low <= high):
                problems.append(f"line {lid}: {stock.get('series')} cars")
            if stock.get("since") is not None and not (iso_date(stock["since"]) and stock["since"] <= baseline):
                problems.append(f"line {lid}: {stock.get('series')} since")
        for retired in line.get("retired", []):
            if not (iso_date(retired.get("date")) and retired["date"] <= baseline):
                problems.append(f"line {lid}: retired {retired.get('series')} date")
            if any(s.get("series") == retired.get("series") for s in line.get("stock", [])):
                problems.append(f"line {lid}: retired {retired.get('series')} still in service")
        formation = line.get("formation")
        if formation is not None:
            base = sum(s.get("carsMin") or 0 for s in line.get("stock", []))
            if formation.get("min") != base or formation.get("max", 0) < formation.get("min", 0):
                problems.append(f"line {lid}: formation is not the stock coupled together")
        for service in line.get("service", []):
            given = [service.get("tphMin") is not None, service.get("headwayMin") is not None, service.get("trainsPerDay") is not None]
            if sum(given) != 1 or (service.get("tphMin") is None) != (service.get("tphMax") is None):
                problems.append(f"line {lid}: service {service.get('section')} needs one measure")
            if service.get("tphMin") is not None and not 1 <= service["tphMin"] <= service["tphMax"]:
                problems.append(f"line {lid}: service {service.get('section')} tph")
            if service.get("dayType") not in ("daily", "weekday", "holiday") or service.get("direction") not in ("both", "down", "up", "roundTrip"):
                problems.append(f"line {lid}: service {service.get('section')} day type or direction")
        if not line.get("service") and not pending_has(contract, f"line:{lid}", "service"):
            problems.append(f"line {lid}: no service and no pending item")
        if not line.get("stock") and not pending_has(contract, f"line:{lid}", "stock"):
            problems.append(f"line {lid}: no stock and no pending item")
    series = {s["series"]: s for line in lines for s in line.get("stock", [])}
    for s in series.values():
        other = s.get("sharedBodyWith")
        if other is not None and series.get(other, {}).get("sharedBodyWith") != s["series"]:
            problems.append(f"stock {s['series']}: shared body with {other} is not both ways")
    return problems


def check_milestones(contract):
    problems = []
    milestones = contract.get("milestones", [])
    if [m.get("id") for m in milestones] != MILESTONE_IDS:
        problems.append("milestones: not the four in order")
    baseline = contract["baseline"]["date"]
    stations = {s["id"] for s in contract["stations"]}
    lines = {line["id"] for line in contract["regionalLines"]}
    for a, b in zip(milestones, milestones[1:]):
        if not str(a.get("date")) < str(b.get("date")):
            problems.append(f"milestones: {a.get('id')} and {b.get('id')} out of order")
    for m in milestones:
        mid, when, status = m.get("id"), m.get("date"), m.get("status")
        if not month_or_day(when):
            problems.append(f"milestone {mid}: date {when}")
            continue
        if status == "opened" and not (iso_date(when) and when <= baseline):
            problems.append(f"milestone {mid}: opened after the baseline or without a day")
        if status == "planned":
            if when <= baseline:
                problems.append(f"milestone {mid}: planned but before the baseline")
            if not pending_has(contract, f"milestone:{mid}", "date"):
                problems.append(f"milestone {mid}: planned with no pending item")
        if status not in ("opened", "planned"):
            problems.append(f"milestone {mid}: status {status}")
        subject = str(m.get("subject"))
        known = (subject.startswith("station:") and subject[8:] in stations) or (subject.startswith("line:") and subject[5:] in lines)
        if not known:
            problems.append(f"milestone {mid}: subject {subject}")
        if not (text_ok(m.get("ja")) and text_ok(m.get("zh"))):
            problems.append(f"milestone {mid}: text")
    return problems


def check_plateau(contract):
    problems = []
    within = contract.get("meshRule", {}).get("mustFetchWithinM")
    if within != 100:
        problems.append("meshRule: mustFetchWithinM is not 100")
        within = 100
    milestones = {m["id"]: m for m in contract.get("milestones", [])}
    baseline_year = contract["baseline"]["year"]
    missing = []
    for s in contract["stations"]:
        sid, p = s["id"], s.get("plateau")
        if p is not None:
            years = p.get("fiscalYears", [])
            if not years or any(not isinstance(y, int) or y < 2020 or y > baseline_year for y in years):
                problems.append(f"plateau {sid}: fiscal years {years}")
            if p.get("lod2") not in ("present", "pending") or (p["lod2"] == "present") != ("LOD2" in p.get("lods", [])):
                problems.append(f"plateau {sid}: lod2 and lods disagree")
            if p.get("lod2") == "pending" and not pending_has(contract, f"plateau:{sid}", "lod2"):
                problems.append(f"plateau {sid}: LOD2 pending with no pending item")
            if p.get("lod2AreaKm2") is not None and p.get("lod2") != "present":
                problems.append(f"plateau {sid}: LOD2 area without LOD2")
            if p.get("predates") is not None:
                m = milestones.get(p["predates"])
                if m is None or m.get("status") != "opened" or any(y > int(m["date"][:4]) for y in years):
                    problems.append(f"plateau {sid}: predates {p['predates']}")
                if not pending_has(contract, f"plateau:{sid}", "predates"):
                    problems.append(f"plateau {sid}: older than {p['predates']} with no pending item")
        mesh = s.get("mesh")
        if mesh is None:
            missing.append(sid)
            continue
        lat, lon = mesh.get("lat"), mesh.get("lon")
        if not (number(lat) and number(lon)):
            problems.append(f"mesh {sid}: lat/lon")
            continue
        if mesh_of(lat, lon) != mesh.get("station"):
            problems.append(f"mesh {sid}: {mesh.get('station')} is not the square of {lat}, {lon} ({mesh_of(lat, lon)})")
        cells = [mesh.get("station")] + list(mesh.get("extra", []))
        if len(set(cells)) != len(cells):
            problems.append(f"mesh {sid}: a square listed twice")
        for need in mesh_required(lat, lon, within):
            if need not in cells:
                problems.append(f"mesh {sid}: square {need} within {within} m is not fetched")
        for cell in mesh.get("extra", []):
            if not mesh_neighbours(cell, mesh.get("station")):
                problems.append(f"mesh {sid}: {cell} does not touch {mesh.get('station')}")
    if missing and not pending_has(contract, "stations", "lat/lon"):
        problems.append(f"stations {missing}: no position and no pending item")
    return problems


def check_pending(contract):
    problems = []
    stations = {s["id"] for s in contract["stations"]}
    depots = {d["id"] for d in contract.get("depots", [])}
    lines = {line["id"] for line in contract["regionalLines"]}
    milestones = {m["id"] for m in contract.get("milestones", [])}
    seen = set()
    for item in contract.get("pending", []):
        scope, field = item.get("scope", ""), item.get("field")
        if (scope, field) in seen:
            problems.append(f"pending {scope}|{field}: listed twice")
        seen.add((scope, field))
        kind, _, rest = scope.partition(":")
        known = {
            "station": rest in stations, "plateau": rest in stations, "depot": rest in depots,
            "line": rest in lines, "milestone": rest in milestones,
            "stations": not rest, "game": not rest,
        }.get(kind, False)
        if not known or not text_ok(field) or not text_ok(item.get("resolveWhen")):
            problems.append(f"pending {scope}|{field}: unknown scope or empty")
    return problems


# MARK: - The game's files

def load_game(root=ROOT):
    root = Path(root)
    return {
        "trackGauge": (root / TRACK_GAUGE.relative_to(ROOT)).read_text(encoding="utf-8"),
        "portals": (root / PORTALS.relative_to(ROOT)).read_text(encoding="utf-8"),
        "overseas": (root / OVERSEAS.relative_to(ROOT)).read_text(encoding="utf-8"),
        "fukuokaNames": json.loads((root / FUKUOKA_NAMES.relative_to(ROOT)).read_text(encoding="utf-8")),
        "kansaiNames": json.loads((root / KANSAI_NAMES.relative_to(ROOT)).read_text(encoding="utf-8")),
    }


def registered_gauges(track_gauge_swift):
    """`TrackGauge.ofRealLine`'s plain `case "a", "b": return .x` rows."""
    body = track_gauge_swift.split("func ofRealLine", 1)[-1]
    found = {}
    for names, gauge in re.findall(r'case\s+((?:"[^"]+",?\s*)+):\s*return\s+\.(\w+)', body):
        for name in re.findall(r'"([^"]+)"', names):
            found[name] = gauge
    for name in re.findall(r'case\s+"([^"]+)":\s*return\s+parts', body):
        found.setdefault(name, "by-line")
    return found


def portal_positions(portals_swift):
    found = {}
    for pid, a, b, lat, lon in re.findall(r'portal\("(portal-[a-z-]+)",\s*\.(\w+),\s*\.(\w+),\s*([\d_]+),\s*([\d_]+)', portals_swift):
        found[pid] = {"regions": {a, b}, "lat": int(lat.replace("_", "")) / 1e7, "lon": int(lon.replace("_", "")) / 1e7}
    return found


def check_game(contract, game):
    problems = []
    gauges = registered_gauges(game["trackGauge"])
    if gauges.get("sanyoshinkansen") != "shinkansen":
        problems.append("game: TrackGauge.ofRealLine does not lay the Sanyo Shinkansen at the Shinkansen's gauge")
    unregistered = []
    for system, wanted in GAME_GAUGE.items():
        got = gauges.get(system)
        if got is None:
            unregistered.append(system)
        elif got != wanted:
            problems.append(f"game: TrackGauge.ofRealLine gives {system} .{got}, the contract's class is .{wanted}")
    for system in GUIDEWAY_SYSTEMS:
        if system in gauges:
            problems.append(f"game: {system} is a guideway but TrackGauge.ofRealLine lays it as rails")
    if unregistered and not pending_has(contract, "game", "TrackGauge.ofRealLine"):
        problems.append(f"game: {unregistered} not registered and no pending item")
    if any(c.get("guidance") != "steelRail" for c in contract["tractionClasses"]) and not pending_has(contract, "game", "guideway"):
        problems.append("game: a guideway line with no pending item")

    portals = portal_positions(game["portals"])
    east, west = portals.get(contract["portals"]["east"]), portals.get(contract["portals"]["west"])
    if east is None or east["regions"] != {"jpSanyo", "jpKansai"}:
        problems.append("game: the eastern portal is not between Sanyo and Kansai")
    if west is None or west["regions"] != {"fukuoka", "jpSanyo"}:
        problems.append("game: the western portal is not between Kyushu and Sanyo")
    meshes = {s["id"]: s.get("mesh") for s in contract["stations"]}
    first, second = meshes.get(STATION_IDS[0]), meshes.get("himeji")
    if east is not None and first and second and not (first["lon"] > east["lon"] > second["lon"]):
        problems.append("game: Shin-Kobe and Himeji are not on the two sides of the eastern portal")
    hiroshima = meshes.get("hiroshima")
    if west is not None and hiroshima and not hiroshima["lon"] > west["lon"]:
        problems.append("game: Hiroshima is not east of the western portal")

    section = re.search(r'\.kansai:\s*\["sanyoshinkansen":\s*\[([^\]]*)\]\]', game["overseas"])
    kansai_section = set(re.findall(r'"([^"]+)"', section.group(1))) if section else set()
    fukuoka = game["fukuokaNames"].get("systems", {}).get("sanyoshinkansen", {})
    kansai = game["kansaiNames"].get("systems", {}).get("sanyoshinkansen", {})
    for s in contract["stations"]:
        where = s.get("currentGameMap")
        if where == "kansai" and not {s["zh"], s["ja"]} & kansai_section:
            problems.append(f"game: {s['id']} is said to be on Kansai's map but OverseasMaps does not list it")
        if where == "fukuoka":
            row = fukuoka.get(s["zh"])
            if row is None or row.get("ja") != s["ja"] or row.get("en") != s["en"]:
                problems.append(f"game: {s['id']} does not match the Kyushu pack's station names")
        if where not in (None, "kansai", "fukuoka"):
            problems.append(f"game: {s['id']} on unknown map {where}")
        if s["zh"] in kansai and (kansai[s["zh"]].get("ja") != s["ja"] or kansai[s["zh"]].get("en") != s["en"]):
            problems.append(f"game: {s['id']} does not match the Kansai pack's station names")
    existing = {f"{system}:{code}" for system, code in re.findall(r'\("(\w+)",\s*"([^"]+)",\s*"', game["overseas"])}
    for line in contract["regionalLines"]:
        if line["id"] in existing:
            problems.append(f"game: line id {line['id']} is already used by another map")
    return problems


# MARK: - The Swift tables

def _section(text, start, end):
    head = text.find(start)
    if head < 0:
        return ""
    tail = text.find(end, head + len(start))
    return text[head:tail if tail >= 0 else len(text)]


def _strings(group):
    return re.findall(r'"([^"]*)"', group or "")


def _optional(token):
    """A Swift literal: nil, a string, an int or a double."""
    if token is None or token == "nil":
        return None
    if token.startswith('"'):
        return token[1:-1]
    return float(token) if "." in token else int(token)


def swift_tables(text):
    """Read the tables back out of `SanyoPhase4WiringSpec.swift`."""
    out = {}
    scalars = {
        "decision": r"static let decision = (\d+)",
        "baselineYear": r"static let baselineYear = (\d+)",
        "baselineDate": r'static let baselineDate = "([^"]+)"',
        "eastPortal": r'static let eastPortal = "([^"]+)"',
        "westPortal": r'static let westPortal = "([^"]+)"',
        "shinkansenID": r'static let shinkansenID = "([^"]+)"',
        "shinkansenMaxKmh": r"static let shinkansenMaxKmh = (\d+)",
        "mustFetchWithinM": r"static let mustFetchWithinM = ([\d.]+)",
        "allStationsPattern": r'static let allStationsPattern = "([^"]+)"',
    }
    for key, pattern in scalars.items():
        m = re.search(pattern, text)
        out[key] = m.group(1) if m else None
    enum = _section(text, "enum SanyoPhase4TractionClass", "var gaugeMm")
    cases = re.findall(r'case (\w+) = "([a-z0-9-]+)"', enum)
    out["classes"] = [raw for _, raw in cases]
    case_raw = dict(cases)

    block = _section(text, "static let systemTraction", "\n    ]")
    out["systemTraction"] = {k: case_raw.get(v) for k, v in re.findall(r'"(\w+)": \.(\w+)', block)}

    block = _section(text, "static let stations:", "// MARK: - Voice overrides")
    stations = []
    for chunk in block.split("SanyoPhase4Station(")[1:]:
        head = re.search(r'id: "([^"]+)", ja: "([^"]+)", zh: "([^"]+)", en: "([^"]+)", kana: "([^"]+)", km: ([\d.]+)', chunk)
        layout = re.search(r'form: \.(\w+), platforms: (\d+), platformTracks: (\d+), passing: \.(\w+), passingTracks: (nil|\d+), '
                           r'totalTracks: (nil|\d+), allTrainsStop: (true|false)', chunk)
        tph = re.search(r'tphMin: (\d+), tphMax: (\d+), extraTerminatingTph: (\d+), municipalityCode: "(\d+)", municipalityJA: "([^"]+)"', chunk)
        mesh = re.search(r'mesh: (nil|\.init\(station: "(\d+)", extra: \[([^\]]*)\], lat: ([\d.]+), lon: ([\d.]+)\))', chunk)
        tts = re.search(r"ttsJA: \.(\w+), ttsZH: \.(\w+)", chunk)
        meta = re.search(r'jrCodes: \[([^\]]*)\], otherCodes: \[([^\]]*)\], region: \.(\w+), currentGameMap: (nil|"[^"]+"), opened: (nil|"[^"]+")', chunk)
        plateau = re.search(r'plateau: (nil|\.init\(\s*fiscalYears: \[([^\]]*)\], version: (nil|"[^"]+"), lods: \[([^\]]*)\], '
                            r'lod2Confirmed: (true|false), lod1AreaKm2: (nil|[\d.]+), lod2AreaKm2: (nil|[\d.]+),\s*predates: (nil|"[^"]+")\s*\))', chunk)
        if not all((head, layout, tph, mesh, tts, meta, plateau)):
            stations.append(None)
            continue
        stations.append({
            "id": head.group(1), "ja": head.group(2), "zh": head.group(3), "en": head.group(4), "kana": head.group(5),
            "km": float(head.group(6)),
            "form": layout.group(1), "platforms": int(layout.group(2)), "platformTracks": int(layout.group(3)),
            "passing": layout.group(4), "passingTracks": _optional(layout.group(5)), "totalTracks": _optional(layout.group(6)),
            "allTrainsStop": layout.group(7) == "true",
            "trackNumbers": [(int(n), r) for n, r in re.findall(r'\.init\((\d+), "([^"]+)"\)', chunk)],
            "platformLengthM": _optional((re.search(r"platformLengthM: (\d+)", chunk) or [None, None])[1]),
            "maxCars": _optional((re.search(r"maxCars: (\d+)", chunk) or [None, None])[1]),
            "reservedPlatforms": _optional((re.search(r"reservedPlatforms: (\d+)", chunk) or [None, None])[1]),
            "reservedPlatformTracks": _optional((re.search(r"reservedPlatformTracks: (\d+)", chunk) or [None, None])[1]),
            "tphMin": int(tph.group(1)), "tphMax": int(tph.group(2)), "extra": int(tph.group(3)),
            "municipalityCode": tph.group(4), "municipalityJA": tph.group(5),
            "mesh": None if mesh.group(1) == "nil" else {
                "station": mesh.group(2), "extra": _strings(mesh.group(3)), "lat": float(mesh.group(4)), "lon": float(mesh.group(5))},
            "ttsJA": tts.group(1), "ttsZH": tts.group(2),
            "jrCodes": _strings(meta.group(1)), "otherCodes": _strings(meta.group(2)), "region": meta.group(3),
            "currentGameMap": _optional(meta.group(4)), "opened": _optional(meta.group(5)),
            "plateau": None if plateau.group(1) == "nil" else {
                "fiscalYears": [int(y) for y in re.findall(r"\d+", plateau.group(2))], "version": _optional(plateau.group(3)),
                "lods": _strings(plateau.group(4)), "lod2Confirmed": plateau.group(5) == "true",
                "lod1AreaKm2": _optional(plateau.group(6)), "lod2AreaKm2": _optional(plateau.group(7)),
                "predates": _optional(plateau.group(8))},
        })
    out["stations"] = stations

    block = _section(text, "static let voiceOverrides", "// MARK: - Depots")
    out["voice"] = [(s, lang, w, _strings(m)) for s, lang, w, m in re.findall(
        r'\.init\(station: "([^"]+)", language: \.(ja|zh), writeAs: "([^"]+)", misreadings: \[([^\]]*)\]\)', block)]

    block = _section(text, "static let depots", "// MARK: - Stopping patterns")
    depots = []
    for chunk in block.split("SanyoPhase4Depot(")[1:]:
        head = re.search(r'id: "([^"]+)", ja: "([^"]+)", formerJA: "([^"]+)", parentJA: "([^"]+)", operatorJA: "([^"]+)"', chunk)
        where = re.search(r'station: "([^"]+)", side: \.(\w+), locationJA: "([^"]+)"', chunk)
        counts = re.search(r"inspectionTracks: (\d+), stablingTracks: (\d+), testTracks: (\d+)", chunk)
        tail = re.search(r'assignsSets: (nil|true|false), duties: \[([^\]]*)\], access: "([^"]+)"', chunk)
        if not all((head, where, counts, tail)):
            depots.append(None)
            continue
        depots.append({
            "id": head.group(1), "ja": head.group(2), "formerJA": head.group(3), "parentJA": head.group(4), "operatorJA": head.group(5),
            "station": where.group(1), "side": where.group(2), "locationJA": where.group(3),
            "inspectionTracks": int(counts.group(1)), "stablingTracks": int(counts.group(2)), "testTracks": int(counts.group(3)),
            "arrivalTracks": [([int(n) for n in re.findall(r"\d+", nums)], int(cars))
                              for nums, cars in re.findall(r"\.init\(numbers: \[([^\]]*)\], cars: (\d+)\)", chunk)],
            "assignsSets": {"nil": None, "true": True, "false": False}[tail.group(1)],
            "duties": _strings(tail.group(2)), "access": tail.group(3),
        })
    out["depots"] = depots

    block = _section(text, "static let stoppingPatterns", "static let allStationsPattern")
    heads = re.findall(r'id: "(\w+)", typeJA: "([^"]+)", from: "([^"]+)", to: "([^"]+)", shinOsakaMinute: (nil|\d+), '
                       r'trainNumber: (nil|"[^"]+"), cars: (\d+),', block)
    flags = re.findall(r"entersFromEast: (true|false), exitsToWest: (true|false)", block)
    stops = re.findall(r"stops: \[([^\]]*)\]", block)
    notes = re.findall(r"note: (nil|\"[^\"]+\")", block)
    out["patterns"] = [
        {"id": h[0], "typeJA": h[1], "from": h[2], "to": h[3], "shinOsakaMinute": _optional(h[4]), "trainNumber": _optional(h[5]),
         "cars": int(h[6]), "entersFromEast": f[0] == "true", "exitsToWest": f[1] == "true", "stops": _strings(s), "note": _optional(n)}
        for h, f, s, n in zip(heads, flags, stops, notes)
    ] if len({len(heads), len(flags), len(stops), len(notes)}) == 1 else None

    block = _section(text, "static let regionalLines", "// MARK: - Shared track")
    lines = []
    for chunk in block.split("SanyoPhase4RegionalLine(")[1:]:
        head = re.search(r'id: "([^"]+)", operatorJA: "([^"]+)", area: \.(\w+), traction: \.(\w+)', chunk)
        names = re.search(r'nameJA: "([^"]+)", nameZH: "([^"]+)",\s*nameEN: "([^"]+)"', chunk)
        shape = re.search(r'lineSymbols: \[([^\]]*)\], termini: \[([^\]]*)\], lengthKm: (nil|[\d.]+), stops: (nil|\d+), '
                          r'singleTrack: (true|false),\s*formationMin: (nil|\d+), formationMax: (nil|\d+)', chunk)
        if not all((head, names, shape)):
            lines.append(None)
            continue
        stock = re.findall(r'series: "([^"]+)", nickname: (nil|"[^"]+"), operatorJA: "([^"]+)", carsMin: (nil|\d+), carsMax: (nil|\d+), '
                           r'sharedBodyWith: (nil|"[^"]+"), since: (nil|"[^"]+")', chunk)
        retired = re.findall(r'series: "([^"]+)", date: "([^"]+)"', chunk)
        service = []
        for sec, day, direction, rest in re.findall(r'\.init\(section: "([^"]+)", dayType: \.(\w+), direction: \.(\w+)((?:, \w+: [\d.]+)*)\)', chunk):
            values = {k: _optional(v) for k, v in re.findall(r"(\w+): ([\d.]+)", rest)}
            service.append({"section": sec, "dayType": day, "direction": direction, "tphMin": values.get("tphMin"),
                            "tphMax": values.get("tphMax"), "headwayMin": values.get("headwayMin"), "trainsPerDay": values.get("trainsPerDay")})
        lines.append({
            "id": head.group(1), "operatorJA": head.group(2), "area": head.group(3), "tractionClass": case_raw.get(head.group(4)),
            "nameJA": names.group(1), "nameZH": names.group(2), "nameEN": names.group(3),
            "lineSymbols": _strings(shape.group(1)), "termini": _strings(shape.group(2)), "lengthKm": _optional(shape.group(3)),
            "stops": _optional(shape.group(4)), "singleTrack": shape.group(5) == "true",
            "formation": None if shape.group(6) == "nil" else {"min": int(shape.group(6)), "max": int(shape.group(7))},
            "stock": [{"series": a, "nickname": _optional(b), "operatorJA": c, "carsMin": _optional(d), "carsMax": _optional(e),
                       "sharedBodyWith": _optional(f), "since": _optional(g)} for a, b, c, d, e, f, g in stock],
            "retired": [{"series": a, "date": b} for a, b in retired],
            "service": service,
        })
    out["lines"] = lines

    block = _section(text, "static let throughRunning", "static let forbiddenSharedTrack")
    out["throughRunning"] = re.findall(r'lineA: "([^"]+)", lineB: "([^"]+)", section: "([^"]+)"', block)
    block = _section(text, "static let forbiddenSharedTrack", "// MARK: - Milestones")
    out["forbidden"] = [(case_raw.get(a), case_raw.get(b), r) for a, b, r in
                        re.findall(r'\.init\(a: \.(\w+), b: \.(\w+), reason: "([^"]+)"\)', block)]
    block = _section(text, "static let milestones", "// MARK: - Pending")
    out["milestones"] = [
        {"id": i, "date": d, "status": s, "subject": sub, "ja": ja, "zh": zh}
        for i, d, s, sub, ja, zh in re.findall(
            r'id: "([^"]+)", date: "([^"]+)", status: \.(\w+), subject: "([^"]+)",\s*ja: "([^"]+)", zh: "([^"]+)"', block)]
    block = _section(text, "static let pending", "// MARK: - Grid squares")
    out["pending"] = re.findall(r'scope: "([^"]+)", field: "([^"]+)",\s*resolveWhen: "([^"]+)"', block)
    return out


def contract_view(contract):
    """The contract in the shape `swift_tables` reads the Swift in."""
    stations = []
    for s in contract["stations"]:
        lay, p, m = s["layout"], s.get("plateau"), s.get("mesh")
        reserved = lay.get("reserved") or {}
        stations.append({
            "id": s["id"], "ja": s["ja"], "zh": s["zh"], "en": s["en"], "kana": s["kana"], "km": float(s["kmFromShinOsaka"]),
            "form": lay["form"], "platforms": lay["platforms"], "platformTracks": lay["platformTracks"],
            "passing": {"none": "absent"}.get(lay["passing"], lay["passing"]), "passingTracks": lay["passingTracks"],
            "totalTracks": lay["totalTracks"], "allTrainsStop": lay["allTrainsStop"],
            "trackNumbers": [(n["number"], n["role"]) for n in lay.get("trackNumbers", [])],
            "platformLengthM": lay.get("platformLengthM"), "maxCars": lay.get("maxCars"),
            "reservedPlatforms": reserved.get("platforms"), "reservedPlatformTracks": reserved.get("platformTracks"),
            "tphMin": s["daytimeDownTph"]["min"], "tphMax": s["daytimeDownTph"]["max"], "extra": s["extraTerminatingDownTph"],
            "municipalityCode": s["municipality"]["code"], "municipalityJA": s["municipality"]["ja"],
            "mesh": None if m is None else {"station": m["station"], "extra": list(m["extra"]), "lat": m["lat"], "lon": m["lon"]},
            "ttsJA": s["tts"]["ja"], "ttsZH": s["tts"]["zh"],
            "jrCodes": list(s["jrCodes"]), "otherCodes": [f"{o['operatorJA']}|{o['line']}|{o['code']}" for o in s["otherCodes"]],
            "region": {"jp-kansai": "jpKansai", "jp-sanyo": "jpSanyo", "fukuoka": "fukuoka"}.get(s["region"], s["region"]),
            "currentGameMap": s.get("currentGameMap"), "opened": s.get("opened"),
            "plateau": None if p is None else {
                "fiscalYears": list(p["fiscalYears"]), "version": p.get("version"), "lods": list(p["lods"]),
                "lod2Confirmed": p["lod2"] == "present",
                "lod1AreaKm2": None if p.get("lod1AreaKm2") is None else float(p["lod1AreaKm2"]),
                "lod2AreaKm2": None if p.get("lod2AreaKm2") is None else float(p["lod2AreaKm2"]),
                "predates": p.get("predates")},
        })
    lines = []
    for line in contract["regionalLines"]:
        lines.append({
            "id": line["id"], "operatorJA": line["operatorJA"], "area": line["area"], "tractionClass": line["tractionClass"],
            "nameJA": line["nameJA"], "nameZH": line["nameZH"], "nameEN": line["nameEN"],
            "lineSymbols": list(line["lineSymbols"]), "termini": list(line["termini"]),
            "lengthKm": None if line.get("lengthKm") is None else float(line["lengthKm"]), "stops": line.get("stops"),
            "singleTrack": line["singleTrack"], "formation": line.get("formation"),
            "stock": [{k: s.get(k) for k in ("series", "nickname", "operatorJA", "carsMin", "carsMax", "sharedBodyWith", "since")}
                      for s in line["stock"]],
            "retired": [{"series": r["series"], "date": r["date"]} for r in line["retired"]],
            "service": [{k: (float(v[k]) if k == "headwayMin" and v.get(k) is not None else v.get(k))
                         for k in ("section", "dayType", "direction", "tphMin", "tphMax", "headwayMin", "trainsPerDay")}
                        for v in line["service"]],
        })
    return {
        "decision": str(contract["decision"]), "baselineYear": str(contract["baseline"]["year"]),
        "baselineDate": contract["baseline"]["date"], "eastPortal": contract["portals"]["east"],
        "westPortal": contract["portals"]["west"], "shinkansenID": contract["shinkansen"]["id"],
        "shinkansenMaxKmh": str(contract["shinkansen"]["maxKmh"]),
        "mustFetchWithinM": float(contract["meshRule"]["mustFetchWithinM"]), "allStationsPattern": ALL_STATIONS_PATTERN,
        "classes": [c["id"] for c in contract["tractionClasses"]],
        "systemTraction": dict(SYSTEM_CLASS),
        "stations": stations,
        "voice": [(o["station"], o["lang"], o["writeAs"], list(o["misreadings"])) for o in contract["ttsOverrides"]],
        "depots": [{
            "id": d["id"], "ja": d["ja"], "formerJA": d["formerJA"], "parentJA": d["parentJA"], "operatorJA": d["operatorJA"],
            "station": d["station"], "side": d["side"], "locationJA": d["locationJA"],
            "inspectionTracks": d["inspectionTracks"], "stablingTracks": d["stablingTracks"], "testTracks": d["testTracks"],
            "arrivalTracks": [(list(g["numbers"]), g["cars"]) for g in d["arrivalTracks"]],
            "assignsSets": d["assignsSets"], "duties": list(d["duties"]), "access": d["access"]} for d in contract["depots"]],
        "patterns": [{k: p[k] for k in ("id", "typeJA", "from", "to", "shinOsakaMinute", "trainNumber", "cars", "entersFromEast",
                                        "exitsToWest", "stops", "note")} for p in contract["stoppingPatterns"]],
        "lines": lines,
        "throughRunning": [(r["lines"][0], r["lines"][1], r["section"]) for r in contract["throughRunning"]],
        "forbidden": [(p["classes"][0], p["classes"][1], p["reason"]) for p in contract["forbiddenSharedTrack"]],
        "milestones": [{k: m[k] for k in ("id", "date", "status", "subject", "ja", "zh")} for m in contract["milestones"]],
        "pending": [(p["scope"], p["field"], p["resolveWhen"]) for p in contract["pending"]],
    }


def check_swift(contract, swift_text):
    problems = []
    got, want = swift_tables(swift_text), contract_view(contract)
    if got["mustFetchWithinM"] is not None:
        got["mustFetchWithinM"] = float(got["mustFetchWithinM"])
    for key in want:
        if key in ("stations", "depots", "lines"):
            rows_got, rows_want = got.get(key) or [], want[key]
            if len(rows_got) != len(rows_want):
                problems.append(f"swift: {key} has {len(rows_got)} rows, the contract {len(rows_want)}")
                continue
            for index, (g, w) in enumerate(zip(rows_got, rows_want)):
                if g is None:
                    problems.append(f"swift: {key}[{index}] ({w['id']}) could not be read")
                    continue
                for field in w:
                    if g.get(field) != w[field]:
                        problems.append(f"swift: {key} {w['id']}.{field} is {g.get(field)!r}, the contract {w[field]!r}")
        elif got.get(key) != want[key]:
            problems.append(f"swift: {key} is {got.get(key)!r}, the contract {want[key]!r}")
    return problems


def check_everything(contract=None, game=None, swift=None):
    contract = load_contract() if contract is None else contract
    problems = check_header(contract)
    problems += check_stations(contract)
    if problems:
        return problems
    problems += check_patterns(contract)
    problems += check_voice(contract)
    problems += check_depots(contract)
    problems += check_traction(contract)
    problems += check_lines(contract)
    problems += check_milestones(contract)
    problems += check_plateau(contract)
    problems += check_pending(contract)
    game = load_game() if game is None else game
    problems += check_game(contract, game)
    swift = SWIFT.read_text(encoding="utf-8") if swift is None else swift
    problems += check_swift(contract, swift)
    return problems


def summary(contract):
    out = ["| 站 | km | 配線 | 通過線 | 白天下行/時 | 日語 TTS |", "|---|---:|---|---|---|---|"]
    for s in contract["stations"]:
        lay = s["layout"]
        through = {"none": "無", "present": f"{lay['passingTracks']} 線", "uncertain": "待定"}[lay["passing"]]
        tph = s["daytimeDownTph"]
        rate = f"{tph['min']}" if tph["min"] == tph["max"] else f"{tph['min']}–{tph['max']}"
        out.append(f"| {s['ja']}（{s['en']}） | {s['kmFromShinOsaka']:g} | {lay['platforms']} 面 {lay['platformTracks']} 線 | "
                   f"{through} | {rate} | {s['tts']['ja']} |")
    out += ["", "停站模式："]
    names = {s["id"]: s["ja"] for s in contract["stations"]}
    for p in contract["stoppingPatterns"]:
        out.append(f"- {p['id']}（{p['typeJA']} {p['from']}–{p['to']}）：" + "、".join(names[x] for x in p["stops"]))
    out += ["", "地區線："]
    for line in contract["regionalLines"]:
        out.append(f"- `{line['id']}` {line['nameZH']}：{line['tractionClass']}")
    squares = sum(1 + len(s["mesh"]["extra"]) for s in contract["stations"] if s.get("mesh"))
    out += ["", f"PLATEAU／網格：{squares} 格；待定 {len(contract['pending'])} 項"]
    return "\n".join(out)


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="check the contract, the game's files and the Swift tables (the default)")
    parser.add_argument("--summary", action="store_true", help="print the stations, patterns and lines after checking")
    args = parser.parse_args(arguments)
    try:
        contract = load_contract()
        problems = check_everything(contract)
    except (ValueError, KeyError, TypeError, AttributeError, IndexError, OSError) as exc:
        problems = [f"invalid contract or game data: {exc}"]
    if problems:
        for problem in problems:
            print(problem, file=sys.stderr)
        return 1
    if args.summary:
        print(summary(contract))
    else:
        print(f"{len(contract['stations'])} stations, {len(contract['stoppingPatterns'])} stopping patterns, "
              f"{len(contract['depots'])} depots, {len(contract['regionalLines'])} regional lines, "
              f"{len(contract['milestones'])} milestones, {len(contract['pending'])} pending: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
