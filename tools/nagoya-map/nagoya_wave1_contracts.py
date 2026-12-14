#!/usr/bin/env python3
"""Check the Nagoya and Tokai corridor Wave 1 plan against itself and the game
(decision 1405; the airport's published figures, decision 1436).

    python3 -I tools/nagoya-map/nagoya_wave1_contracts.py [--summary]

Standard library only, offline. Prints the problems and exits 1 when any check
fails; exits 0 when the contract and the game agree.
"""
import argparse
from collections import Counter
from datetime import date
import json
import math
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SPEC = HERE / "nagoya_wave1_spec.json"


def codes(prefix, numbers):
    return [f"{prefix}{n}" for n in numbers.split()]


# The core stops of each line, in running order. Kept here as well as in the
# JSON so that an edit to one of them alone is caught.
SCOPE = {
    "meitetsu:TA": ["NH36", "NH34", "NH33"] + codes("TA", "03 07 09 10 12 16 22 23 24"),
    "jrcentral:CA": codes("CA", "42 47 52 54 58 60 61 66 68 71 72 74"),
    "jrcentral:CF": codes("CF", "00 01 02 03 04 05 06 07 08 09 12"),
    "kintetsu:E": codes("E", "01 08 11 13 17 21 24 29 31 38 39"),
    "nagoyasubway:H": codes("H", "01 03 04 08 09 10 12 13 14 16 17 18 20 22"),
    "nagoyasubway:M": codes("M", "01 03 05 06 07 11 12 13 17 18 20 23"),
    "aonami:AN": codes("AN", "01 02 04 06 07 08 09 11"),
}
LOOPS = {"nagoyasubway:M"}
STATION_COUNT = 80

# The interchanges a player changes trains at, with every member in Wave 1.
HUBS = {
    "nagoya": {"CA68", "CF00", "H08", "AN01", "NH36", "E01"},
    "kanayama": {"NH34", "CA66", "CF01", "M01"},
    "sakae": {"H10", "M05"},
    "ozone": {"CF04", "M12"},
    "chikusa": {"CF03", "H12"},
    "motoyama": {"H16", "M17"},
    "chubu-airport": {"TA24"},
    "gifu": {"CA74"},
    "toyohashi": {"CA42"},
}

# Game flag -> region. Each PLATEAU station waits for its region's map pack.
FLAGS = {
    "nagoya_pack_in_game": "jp-nagoya",
    "tokyo_pack_in_game": "jp-tokyo",
    "hokuriku_pack_in_game": "jp-hokuriku",
}
PLATEAU_REGIONS = {
    "nagoya": "jp-nagoya", "toyohashi": "jp-nagoya", "hamamatsu": "jp-nagoya",
    "tokyo": "jp-tokyo", "shinagawa": "jp-tokyo", "shin-yokohama": "jp-tokyo",
    "kanazawa": "jp-hokuriku",
}
JAPAN = (24.0, 46.0, 122.0, 154.0)
REGION_BOX = {
    "jp-nagoya": (34.5, 35.7, 136.4, 137.9),
    "jp-tokyo": (35.3, 35.9, 139.3, 140.1),
    "jp-hokuriku": (35.6, 37.0, 135.9, 137.4),
}
PREFLIGHT = {"bbox-centre", "map-folder", "track-height", "suppress-own-platforms",
             "ground-test", "replaces", "credit", "triangle-budget"}

TIERS = {"underground": 0, "ground": 1, "elevated": 2, "elevatedUpper": 3}
VIADUCT_M = 4.0          # Map3DRealTrains.viaductHeight: higher than this is a viaduct
GROUND_MAX_M = 1.5       # a rail this close to the ground is laid on it
INT16_CM_M = 327.67      # glb_to_swift stores whole centimetres in Int16
CELL_M = 8192.0          # decision 1198: landmark triangles per 8.192 km cell
CELL_TRIANGLES = 120_000
OFFSET_TOLERANCE_M = 0.5
GSI_TOLERANCE_M = 150.0
EARTH_M = 6371008.8

# Chubu Centrair's published figures (decision 1436). Kept here as well as in
# the JSON so that an edit to one of them alone is caught.
AMENDMENTS = [1436]
FOOT_M = 0.3048
ELEVATION_MAX_M = 5.0    # the island is lower than the 5 m first written down
AIRPORT = {
    "elevationM": 3.7, "elevationFt": 12,                # aerodrome elevation, given with the reference point
    "runwayElevationM": 4.57, "runwayElevationFt": 15,   # both ends of the runway
    "runway": ("18/36", 3500, 60),
    "plannedRunway": (3290, 45),
    "approvedOn": "2025-02-17",
    "plannedOpeningBy": "2028-03-31",
    "verifiedSince": "2026-12-13",
}
ARP = {"lat": 34 + 51 / 60 + 30 / 3600, "lon": 136 + 48 / 60 + 19 / 3600}
ARP_TOLERANCE_M = 30.0   # published to the second of arc
STATION_FROM_ARP_M = 2000.0
AIRPORT_SOURCES = (
    "https://www.centrair.jp/",
    "https://www.mlit.go.jp/report/press/kouku18_hh_000058.html",
    "https://www.pref.aichi.jp/soshiki/kouku/0000005832.html",
    "https://www.jma.go.jp/jma/kishou/know/kouku/2_kannsoku/28_kikohyo/RJGG_e.pdf",
    "https://skyvector.com/airport/RJGG/Chubu-Centrair-International-Airport",
)
STALE = ("未逐項重查", "沒有逐項重查", "未重查")

STATION_KEYS = {"code", "line", "ja", "zh", "en", "kana", "hub", "readingSource"}
STATION_OPTIONAL = {"zhAlt", "enAlt", "hardReading", "note"}
KANA = re.compile(r"[ぁ-ゖ]+(?:ー[ぁ-ゖ]+)*")
ROMAN = re.compile(r"[A-Za-zĀāĒēĪīŌōŪū][A-Za-zĀāĒēĪīŌōŪū .'-]*")
SLUG = re.compile(r"plateau-(\d{5})-([a-z]+(?:-[a-z]+)*)-(\d{4})")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key {key}")
        result[key] = value
    return result


def load_contract(path=SPEC):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)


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


def distance_m(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a["lat"], a["lon"], b["lat"], b["lon"]))
    return EARTH_M * math.hypot((lo2 - lo1) * math.cos((la1 + la2) / 2), la2 - la1)


def moved(point, east, north):
    lat = point["lat"] + math.degrees(north / EARTH_M)
    lon = point["lon"] + math.degrees(east / (EARTH_M * math.cos(math.radians(point["lat"]))))
    return {"lat": lat, "lon": lon}


def inside(point, box):
    south, north, west, east = box
    return (isinstance(point, dict) and number(point.get("lat")) and number(point.get("lon"))
            and south <= point["lat"] <= north and west <= point["lon"] <= east)


def axial_difference(a, b):
    d = abs(a - b) % 180
    return min(d, 180 - d)


def code_number(code):
    return int(re.search(r"\d+$", code).group())


def stations_by_code(contract):
    return {s.get("code"): s for s in contract["stations"]}


def check_header(contract):
    if (contract.get("version"), contract.get("decision")) != (1, 1405):
        return ["unexpected version or decision"]
    amendments = contract.get("amendments")
    if not (isinstance(amendments, list) and all(isinstance(a, dict) for a in amendments)
            and [a.get("decision") for a in amendments] == AMENDMENTS
            and all(iso_date(a.get("date")) and text_ok(a.get("scope")) for a in amendments)):
        return [f"amendments must list decisions {AMENDMENTS}, each with a date and a scope"]
    return []


def check_service(lid, service):
    problems = []
    for kind in ("peak", "offpeak"):
        tph, headway = service.get(kind + "Tph"), service.get(kind + "HeadwayMin")
        if type(tph) is not int or tph <= 0 or not number(headway) or headway <= 0:
            problems.append(f"{lid}: invalid {kind} trains per hour or headway")
        elif abs(headway - 60 / tph) > 0.15:
            problems.append(f"{lid}: {kind} headway {headway} does not match {tph} trains per hour")
        if not text_ok(service.get(kind + "Section")):
            problems.append(f"{lid}: missing {kind} section")
    if not problems and service["peakTph"] < service["offpeakTph"]:
        problems.append(f"{lid}: fewer peak than off-peak trains")
    return problems


def check_lines(contract):
    problems = []
    lines = contract["lines"]
    if Counter(line.get("id") for line in lines) != Counter(SCOPE.keys()):
        return ["missing, duplicate or unknown line"]
    planned_only = contract["game"].get("nagoya_pack_in_game") is False
    for line in lines:
        lid = line["id"]
        for field in ("operator", "operatorJA", "nameZH", "nameEN", "nameJA", "statusNote"):
            if not text_ok(line.get(field)):
                problems.append(f"{lid}: invalid {field}")
        stops = line.get("stations")
        if stops != SCOPE[lid]:
            problems.append(f"{lid}: wrong station sequence")
            continue
        for value, count in Counter(stops).items():
            if count > 1:
                problems.append(f"{lid}: duplicate station {value}")
        if lid in LOOPS:
            problems += check_loop(lid, line)
        else:
            if line.get("topology") != "linear" or "loop" in line:
                problems.append(f"{lid}: expected a linear line")
            if line.get("termini") != [stops[0], stops[-1]]:
                problems.append(f"{lid}: termini must be the first and last stations")
            total = line.get("totalStations")
            if total is not None and (type(total) is not int or code_number(stops[-1]) > total):
                problems.append(f"{lid}: totalStations smaller than the last station number")
        if not number(line.get("lengthKm")) or line["lengthKm"] <= 0:
            problems.append(f"{lid}: invalid lengthKm")
        problems += check_service(lid, line.get("service") or {})
        services = line.get("gameServices")
        if not services or not all(text_ok(s) for s in services) or len(set(services)) != len(services):
            problems.append(f"{lid}: invalid gameServices")
        stock = line.get("rollingStock")
        if not stock:
            problems.append(f"{lid}: missing rollingStock")
        for car in stock or []:
            cars = car.get("cars")
            if not (text_ok(car.get("series")) and text_ok(car.get("use"))
                    and isinstance(cars, list) and cars and cars == sorted(set(cars))
                    and all(type(n) is int and 1 <= n <= 16 for n in cars)):
                problems.append(f"{lid}: invalid rolling stock {car.get('series')!r}")
            speed = car.get("maxKmh")
            if speed is not None and (type(speed) is not int or not 30 <= speed <= 320):
                problems.append(f"{lid}: invalid maxKmh for {car.get('series')!r}")
        status = line.get("status")
        if status not in ("planned", "inGame"):
            problems.append(f"{lid}: unknown status {status!r}")
        elif planned_only and status != "planned":
            problems.append(f"{lid}: status must stay planned while the game has no Nagoya map pack")
        if not isinstance(line.get("uncertain"), list) or not all(text_ok(u) for u in line["uncertain"]):
            problems.append(f"{lid}: invalid uncertain list")
    return problems


def check_loop(lid, line):
    """A loop's core stops run in number order from station 1, and the stops
    after the last core one lead back round to it."""
    problems = []
    stops = line["stations"]
    loop = line.get("loop")
    if line.get("topology") != "loop" or not isinstance(loop, dict) or "termini" in line:
        return [f"{lid}: expected a loop"]
    total = loop.get("totalStations")
    numbers = [code_number(c) for c in stops]
    prefix = re.match(r"[A-Z]+", stops[0]).group()
    if type(total) is not int or numbers != sorted(set(numbers)) or numbers[0] != 1 or numbers[-1] >= total:
        problems.append(f"{lid}: loop stations must run from 1 in number order below totalStations")
        return problems
    closing = [f"{prefix}{n:02}" for n in range(numbers[-1] + 1, total + 1)]
    if loop.get("closingVia") != closing or loop.get("closesAt") != stops[0]:
        problems.append(f"{lid}: loop is not closed from {stops[-1]} back to {stops[0]} via {closing}")
    return problems


def check_stations(contract):
    problems = []
    rows = contract["stations"]
    found = Counter(s.get("code") for s in rows)
    for code, count in found.items():
        if count > 1:
            problems.append(f"duplicate station {code}")
    wanted = {c: lid for lid, cs in SCOPE.items() for c in cs}
    for code in sorted(wanted.keys() - found.keys()):
        problems.append(f"missing station {code}")
    for code in sorted(found.keys() - wanted.keys(), key=str):
        problems.append(f"unknown station {code}")
    if len(rows) != STATION_COUNT:
        problems.append(f"expected {STATION_COUNT} stations, found {len(rows)}")
    for s in rows:
        code = s.get("code")
        if code in wanted and s.get("line") != wanted[code]:
            problems.append(f"{code}: belongs to {wanted[code]}, not {s.get('line')}")
        keys = set(s)
        for key in sorted(STATION_KEYS - keys):
            problems.append(f"{code}: missing {key}")
        for key in sorted(keys - STATION_KEYS - STATION_OPTIONAL):
            problems.append(f"{code}: unknown field {key}")
        for field in ("ja", "zh", "en", "kana", "readingSource", "zhAlt", "enAlt", "note"):
            if (field in s or field in STATION_KEYS) and not text_ok(s.get(field)):
                problems.append(f"{code}: invalid {field}")
        if text_ok(s.get("kana")) and not KANA.fullmatch(s["kana"]):
            problems.append(f"{code}: kana must be hiragana")
        for field in ("en", "enAlt"):
            if text_ok(s.get(field)) and not ROMAN.fullmatch(s[field]):
                problems.append(f"{code}: invalid romanised {field}")
        if "hardReading" in s and s["hardReading"] is not True:
            problems.append(f"{code}: hardReading is either true or absent")
    # One Japanese name is one station: same hub, same names and reading.
    by_ja = {}
    for s in rows:
        by_ja.setdefault(s.get("ja"), []).append(s)
    for ja, group in by_ja.items():
        if len(group) < 2:
            continue
        hubs = {s.get("hub") for s in group}
        names = {(s.get("zh"), s.get("en"), s.get("kana")) for s in group}
        if None in hubs or len(hubs) != 1:
            problems.append(f"{ja}: stations sharing a name must share one interchange")
        if len(names) != 1:
            problems.append(f"{ja}: inconsistent names or readings across lines")
    return problems


def check_interchanges(contract):
    problems = []
    hubs = contract["interchanges"]
    stations = stations_by_code(contract)
    if set(hubs) != set(HUBS):
        problems.append("missing or unknown interchange")
    plateau_ids = {p.get("id") for p in contract["plateau_stations"]}
    airport = contract["airport"].get("iata")
    for hid, hub in hubs.items():
        members = hub.get("members") or []
        if hid in HUBS and (set(members) != HUBS[hid] or len(members) != len(set(members))):
            problems.append(f"interchange {hid}: wrong members")
        if not text_ok(hub.get("ja")) or not text_ok(hub.get("zh")):
            problems.append(f"interchange {hid}: invalid name")
        distinct = hub.get("distinctNames", {})
        lines = set()
        for code in members:
            s = stations.get(code)
            if s is None:
                problems.append(f"interchange {hid}: unknown station {code}")
                continue
            lines.add(s.get("line"))
            if s.get("hub") != hid:
                problems.append(f"{code}: hub must be {hid}")
            if s.get("ja") == hub.get("ja"):
                if s.get("zh") != hub.get("zh"):
                    problems.append(f"{code}: Chinese name differs from interchange {hid}")
                if code in distinct:
                    problems.append(f"{code}: distinctNames lists a station of the same name")
            elif not text_ok(distinct.get(code)):
                problems.append(f"{code}: {s.get('ja')} differs from interchange {hid} {hub.get('ja')} "
                                f"without a distinctNames mapping")
        for code in set(distinct) - set(members):
            problems.append(f"interchange {hid}: distinctNames lists a non-member {code}")
        if not any(stations.get(c, {}).get("ja") == hub.get("ja") for c in members):
            problems.append(f"interchange {hid}: no member carries its name")
        links = hub.get("externalLinks")
        if not isinstance(links, list) or not all(text_ok(x) for x in links):
            problems.append(f"interchange {hid}: invalid externalLinks")
            links = []
        if len(lines) < 2 and not links:
            problems.append(f"interchange {hid}: one line and no external link")
        for link in links:
            kind, _, target = link.partition(":")
            if kind == "plateau" and target not in plateau_ids:
                problems.append(f"interchange {hid}: unknown PLATEAU station {target}")
            if kind == "airport" and target != airport:
                problems.append(f"interchange {hid}: unknown airport {target}")
    for code, s in stations.items():
        hid = s.get("hub")
        if hid is not None and code not in (hubs.get(hid) or {}).get("members", []):
            problems.append(f"{code}: hub {hid} does not list it")
    return problems


def check_airport_elevation(a):
    """The aerodrome elevation and the runway ends' are two published figures."""
    problems = []
    for metres, feet in (("elevationM", "elevationFt"), ("runwayElevationM", "runwayElevationFt")):
        m, ft = a.get(metres), a.get(feet)
        if not number(m) or type(ft) is not int:
            problems.append(f"airport: invalid {metres} or {feet}")
        elif not 0 < m < ELEVATION_MAX_M:
            problems.append(f"airport: {metres} {m:g} m must be above sea level and below {ELEVATION_MAX_M:g} m")
        elif abs(m - ft * FOOT_M) > 0.05:
            problems.append(f"airport: {metres} {m:g} m does not match {feet} {ft} ft")
        elif (m, ft) != (AIRPORT[metres], AIRPORT[feet]):
            problems.append(f"airport: {metres} must be the published {AIRPORT[metres]} m ({AIRPORT[feet]} ft)")
    if not text_ok(a.get("elevationNote")):
        problems.append("airport: invalid elevationNote")
    return problems


def check_planned_runway(a):
    """The alternative runway is on record but is not an operating runway yet."""
    p = a.get("plannedRunway")
    if not isinstance(p, dict):
        return ["airport: missing plannedRunway"]
    problems = []
    for field in ("nameJA", "nameZH", "approvedBy", "note"):
        if not text_ok(p.get(field)):
            problems.append(f"airport: invalid plannedRunway {field}")
    if (p.get("role"), p.get("status")) != ("alternative", "planned"):
        problems.append("airport: plannedRunway must stay a planned alternative runway until it opens")
    size = (p.get("lengthM"), p.get("widthM"))
    if not all(type(n) is int for n in size) or size != AIRPORT["plannedRunway"]:
        problems.append("airport: plannedRunway must be {} × {} m".format(*AIRPORT["plannedRunway"]))
    approved, opening = p.get("approvedOn"), p.get("plannedOpeningBy")
    if not (iso_date(approved) and iso_date(opening) and approved < opening):
        problems.append("airport: plannedRunway needs approvedOn before plannedOpeningBy, as dates")
    elif (approved, opening) != (AIRPORT["approvedOn"], AIRPORT["plannedOpeningBy"]):
        problems.append(f"airport: plannedRunway was approved on {AIRPORT['approvedOn']} "
                        f"to open by {AIRPORT['plannedOpeningBy']}")
    return problems


def check_rail_station_position(a):
    """Two public coordinates of the airport station disagree; both stay on
    record, with how far apart they are, until the map is laid."""
    pos = a.get("railStationPosition")
    if not isinstance(pos, dict):
        return ["airport: missing railStationPosition"]
    problems = []
    if pos.get("station") != a.get("railStation"):
        problems.append("airport: railStationPosition is for another station")
    if pos.get("status") not in ("pending", "resolved") or not text_ok(pos.get("resolution")):
        problems.append("airport: railStationPosition needs a status and how it is resolved")
    points = pos.get("candidates")
    if not isinstance(points, list) or len(points) < 2 or not all(
            isinstance(c, dict) and text_ok(c.get("source")) and inside(c, REGION_BOX["jp-nagoya"]) for c in points):
        return problems + ["airport: railStationPosition needs two or more sourced candidates in the Nagoya region"]
    centre = a.get("referencePoint")
    if inside(centre, REGION_BOX["jp-nagoya"]):
        for c in points:
            if distance_m(centre, c) > STATION_FROM_ARP_M:
                problems.append(f"airport: rail station candidate {distance_m(centre, c):.0f} m from the "
                                f"reference point, over {STATION_FROM_ARP_M:.0f} m")
    gap = max(distance_m(c, d) for c in points for d in points)
    if not number(pos.get("differenceM")) or abs(gap - pos["differenceM"]) > 1:
        problems.append(f"airport: rail station candidates are {gap:.1f} m apart, not differenceM")
    return problems


def check_airport_sources(contract):
    """Every figure names its publisher and when it was last checked."""
    problems = []
    a = contract["airport"]
    text = (contract.get("sources") or {}).get("airport")
    if not text_ok(text):
        problems.append("sources.airport: invalid")
        text = ""
    for url in AIRPORT_SOURCES:
        if url not in text:
            problems.append(f"sources.airport: missing {url}")
    checked = a.get("verifiedOn")
    if not iso_date(checked) or checked < AIRPORT["verifiedSince"] or checked not in str(a.get("verification")):
        problems.append(f"airport: verifiedOn must be a date from {AIRPORT['verifiedSince']} on "
                        f"that the verification text repeats")
    texts = {"sources.airport": text}
    texts.update((f"airport.{field}", a.get(field)) for field in ("verification", "note", "elevationNote"))
    for field, value in texts.items():
        for word in STALE:
            if isinstance(value, str) and word in value:
                problems.append(f"{field}: still says {word}")
    return problems


def check_airport(contract):
    problems = []
    a = contract["airport"]
    stations = stations_by_code(contract)
    lines = {line["id"]: line for line in contract["lines"]}
    if not (isinstance(a.get("iata"), str) and re.fullmatch(r"[A-Z]{3}", a["iata"])
            and isinstance(a.get("icao"), str) and re.fullmatch(r"RJ[A-Z]{2}", a["icao"])):
        problems.append("airport: invalid IATA or ICAO code")
    for field in ("nameJA", "nameZH", "nameEN", "verification"):
        if not text_ok(a.get(field)):
            problems.append(f"airport: invalid {field}")
    if not inside(a.get("referencePoint"), REGION_BOX["jp-nagoya"]):
        problems.append("airport: reference point outside the Nagoya region")
    elif distance_m(a["referencePoint"], ARP) > ARP_TOLERANCE_M:
        problems.append(f"airport: reference point {distance_m(a['referencePoint'], ARP):.0f} m from the published one")
    problems += check_airport_elevation(a)
    runways = a.get("runways")
    if not isinstance(runways, list) or len(runways) != 1:
        problems.append("airport: Wave 1 expects a single runway")
        runways = []
    for runway in runways:
        ends = re.fullmatch(r"(\d{2})/(\d{2})", str(runway.get("designator")))
        if not ends or abs(int(ends[1]) - int(ends[2])) != 18 or not {int(ends[1]), int(ends[2])} <= set(range(1, 37)):
            problems.append(f"airport: invalid runway designator {runway.get('designator')!r}")
        if not (number(runway.get("lengthM")) and 1000 <= runway["lengthM"] <= 5000
                and number(runway.get("widthM")) and 30 <= runway["widthM"] <= 80):
            problems.append("airport: invalid runway size")
        elif (runway.get("designator"), runway["lengthM"], runway["widthM"]) != AIRPORT["runway"]:
            problems.append("airport: the main runway is {} {} × {} m".format(*AIRPORT["runway"]))
    problems += check_planned_runway(a)
    lid, code = a.get("railLine"), a.get("railStation")
    line = lines.get(lid)
    if line is None or not line.get("stations") or line["stations"][-1] != code:
        problems.append("airport: rail station must be the terminus of its line")
    s = stations.get(code)
    if s is None or s.get("ja") != a.get("nameJA") or s.get("hub") != "chubu-airport":
        problems.append("airport: rail station name or interchange differs")
    minutes = a.get("fastestRailToMeitetsuNagoyaMin")
    if type(minutes) is not int or minutes <= 0 or (line and line.get("fastestToAirportMin") != minutes):
        problems.append("airport: fastest rail time differs from the line")
    problems += check_rail_station_position(a)
    problems += check_airport_sources(contract)
    return problems


def check_levels(pid, levels, landmarks):
    problems = []
    heights = []
    for level in levels or []:
        tracks, real, model, height = level.get("tracks"), level.get("real"), level.get("model"), level.get("modelRailHeightM")
        where = f"{pid} {tracks}"
        if not text_ok(tracks) or real not in TIERS or model not in {*TIERS, "notBuilt"}:
            problems.append(f"{where}: invalid level")
            continue
        if height is not None and not number(height):
            problems.append(f"{where}: invalid rail height")
            continue
        if model == "notBuilt" and height is not None:
            problems.append(f"{where}: a track the model does not build has no rail height")
        elif model == "ground" and height is not None and not 0 <= height <= GROUND_MAX_M:
            problems.append(f"{where}: ground rail height {height} m out of range")
        elif model in ("elevated", "elevatedUpper") and height is not None and height < VIADUCT_M:
            problems.append(f"{where}: elevated rail height {height} m below the {VIADUCT_M} m viaduct threshold")
        if real == "underground" and model != "notBuilt":
            problems.append(f"{where}: underground tracks are not built into the model")
        differs = model not in ("notBuilt", real)
        if differs and not text_ok(level.get("mismatch")):
            problems.append(f"{where}: model level {model} differs from real {real} without a mismatch note")
        if not differs and "mismatch" in level:
            problems.append(f"{where}: mismatch note on a matching level")
        if height is not None and model != "notBuilt":
            heights.append((TIERS[model], height, tracks))
    for tier_a, h_a, a in heights:
        for tier_b, h_b, b in heights:
            if tier_a < tier_b and not h_a < h_b:
                problems.append(f"{pid}: rail heights not monotonic ({a} {h_a} m, {b} {h_b} m)")
    built = {h for _, h, _ in heights}
    if not isinstance(landmarks, list) or not landmarks:
        return problems + [f"{pid}: missing stationLandmark"]
    for variant in landmarks:
        rail, keeps = variant.get("railHeightM"), variant.get("keepsBelowM")
        if rail is not None and rail not in built:
            problems.append(f"{pid}: stationLandmark rail height {rail} is not a model rail height")
        if variant.get("suppressesPlatforms") not in ("elevated", "all"):
            problems.append(f"{pid}: invalid suppressesPlatforms")
        if keeps is not None and not (number(keeps) and rail is not None and 0 < keeps < rail):
            problems.append(f"{pid}: keepsBelowM must lie between 0 and the rail height")
        if len(landmarks) > 1 and not text_ok(variant.get("when")):
            problems.append(f"{pid}: each stationLandmark option needs a when")
    return problems


def check_credit(pid, p):
    problems = []
    if not isinstance(p, dict):
        return [f"{pid}: missing PLATEAU credit"]
    slug = SLUG.fullmatch(str(p.get("dataset")))
    year = p.get("fiscalYear")
    if not slug or type(year) is not int or int(slug[3]) != year or not 2020 <= year <= 2030:
        problems.append(f"{pid}: PLATEAU dataset and fiscal year differ")
        return problems
    url = "https://www.geospatial.jp/ckan/dataset/" + p["dataset"]
    if p.get("url") != url:
        problems.append(f"{pid}: PLATEAU URL must be {url}")
    if (p.get("license"), p.get("compatibleWith")) != ("PDL-1.0", "CC-BY-4.0"):
        problems.append(f"{pid}: PLATEAU licence must be PDL-1.0, compatible with CC-BY-4.0")
    town, provider = p.get("municipality"), p.get("provider")
    if not text_ok(town) or not text_ok(provider) or not provider.startswith("国土交通省／"):
        problems.append(f"{pid}: invalid PLATEAU municipality or provider")
    credit = f"3D都市モデル（Project PLATEAU）{town}（{year}）（{provider}）（{url}）を加工して作成"
    if not text_ok(p.get("creditJA")) or p.get("creditJA") != credit:
        problems.append(f"{pid}: PLATEAU credit must read {credit}")
    prefix_zh, prefix_en = p.get("creditPrefixZH"), p.get("creditPrefixEN")
    if not text_ok(prefix_zh) or not prefix_zh.endswith("站造型："):
        problems.append(f"{pid}: invalid Chinese credit prefix")
    if not (isinstance(prefix_en, str) and prefix_en.endswith(": ") and text_ok(prefix_en[:-1])):
        problems.append(f"{pid}: invalid English credit prefix")
    if not (text_ok(p.get("linkEN")) and re.fullmatch(rf"Project PLATEAU: [A-Z][A-Za-z-]* City \({year}\)", p["linkEN"])):
        problems.append(f"{pid}: invalid English PLATEAU link")
    if not (text_ok(p.get("linkZH")) and p["linkZH"].startswith("Project PLATEAU：") and p["linkZH"].endswith(f"（{year}）")):
        problems.append(f"{pid}: invalid Chinese PLATEAU link")
    return problems


def check_plateau(contract):
    problems = []
    rows = contract["plateau_stations"]
    if Counter(p.get("id") for p in rows) != Counter(PLATEAU_REGIONS.keys()):
        return ["missing, duplicate or unknown PLATEAU station"]
    flag_of = {region: flag for flag, region in FLAGS.items()}
    for p in rows:
        pid = p["id"]
        region = PLATEAU_REGIONS[pid]
        if p.get("region") != region or p.get("packFlag") != flag_of[region]:
            problems.append(f"{pid}: must wait for region {region} and flag {flag_of[region]}")
        for field in ("nameJA", "nameZH", "nameEN"):
            if not text_ok(p.get(field)):
                problems.append(f"{pid}: invalid {field}")
        points = {k: p.get(k) for k in ("modelOrigin", "registration", "gsi")}
        bad = [k for k, point in points.items() if not inside(point, JAPAN) or not inside(point, REGION_BOX[region])]
        for k in bad:
            problems.append(f"{pid}: {k} outside Japan or the {region} region")
        offset = p.get("bboxCentreOffsetM") or {}
        if not (number(offset.get("east")) and number(offset.get("north"))):
            problems.append(f"{pid}: invalid bboxCentreOffsetM")
        elif not bad:
            shift = math.hypot(offset["east"], offset["north"])
            if p.get("registerAt") not in ("bboxCentre", "origin") or (shift > 10 and p["registerAt"] != "bboxCentre"):
                problems.append(f"{pid}: origin is {shift:.1f} m off the bounding-box centre; register at bboxCentre")
            gap = distance_m(moved(points["modelOrigin"], offset["east"], offset["north"]), points["registration"])
            if gap > OFFSET_TOLERANCE_M:
                problems.append(f"{pid}: registration is {gap:.1f} m from origin plus bboxCentreOffsetM")
            if distance_m(points["registration"], points["gsi"]) > GSI_TOLERANCE_M:
                problems.append(f"{pid}: registration more than {GSI_TOLERANCE_M:.0f} m from the GSI point")
        box = p.get("bboxM") or {}
        if not all(number(box.get(k)) and box[k] > 0 for k in ("east", "north", "height")):
            problems.append(f"{pid}: invalid bboxM")
        elif max(box["east"], box["north"]) / 2 > INT16_CM_M:
            problems.append(f"{pid}: half the bounding box exceeds the Int16 centimetre range")
        tri = p.get("triangles") or {}
        if not (type(tri.get("near")) is int and type(tri.get("far")) is int and tri["near"] > tri["far"] > 0):
            problems.append(f"{pid}: triangles must be near > far > 0")
        bearings = p.get("trackBearings")
        if not bearings:
            problems.append(f"{pid}: missing trackBearings")
        for b in bearings or []:
            osm, model = b.get("osmDeg"), b.get("modelDeg")
            if not text_ok(b.get("tracks")) or not (number(osm) and 0 <= osm < 360) \
                    or not (model is None or (number(model) and 0 <= model < 360)):
                problems.append(f"{pid}: bearing of {b.get('tracks')!r} must satisfy 0 <= deg < 360")
            elif model is not None and axial_difference(osm, model) > 2 and not text_ok(b.get("note")):
                problems.append(f"{pid}: {b['tracks']} model bearing differs from OSM by "
                                f"{axial_difference(osm, model):.2f}° without a note")
        problems += check_levels(pid, p.get("levels"), p.get("stationLandmark"))
        problems += check_credit(pid, p.get("plateau"))
        checklist = p.get("checklist")
        if not checklist or not all(text_ok(c) for c in checklist):
            problems.append(f"{pid}: missing or invalid checklist")
    # Landmarks within one cell's reach share its triangle budget.
    for p in rows:
        near = [q for q in rows if inside(q.get("registration"), JAPAN) and inside(p.get("registration"), JAPAN)
                and distance_m(p["registration"], q["registration"]) < CELL_M]
        total = sum((q.get("triangles") or {}).get("near", 0) for q in near
                    if type((q.get("triangles") or {}).get("near")) is int)
        if total > CELL_TRIANGLES:
            problems.append(f"{p['id']}: {total} near triangles within {CELL_M / 1000} km exceed {CELL_TRIANGLES}")
    common = (contract.get("preflight") or {}).get("common") or []
    if Counter(c.get("id") for c in common) != Counter(PREFLIGHT) or not all(text_ok(c.get("text")) for c in common):
        problems.append("preflight: the common checklist must hold its 8 items once each")
    return problems


def parse_open_regions(swift):
    """Read RegionID's raw values and isOpenForGameplay. Fail closed on anything unknown."""
    source = re.sub(r"//[^\n]*", "", swift)
    enum = re.search(r"enum\s+RegionID\s*:[^{]*\{(.*?)\n\s*public\s+var", source, re.S)
    gate = re.search(r"var\s+isOpenForGameplay\s*:\s*Bool\s*\{\s*switch\s+self\s*\{(.*?)\}\s*\}", source, re.S)
    if not enum or not gate:
        raise ValueError("cannot locate RegionID or isOpenForGameplay")
    raw = {}
    for name, value in re.findall(r"^\s*case\s+(\w+)(?:\s*=\s*\"([^\"]+)\")?\s*$", enum[1], re.M):
        if name in raw:
            raise ValueError(f"duplicate RegionID case {name}")
        raw[name] = value or name
    open_ = {}
    for row in gate[1].strip().splitlines():
        match = re.fullmatch(r"\s*case\s+((?:\.\w+\s*,\s*)*\.\w+)\s*:\s*(true|false)\s*", row)
        if not match:
            raise ValueError(f"unknown isOpenForGameplay row: {row.strip()}")
        for name in re.findall(r"\.(\w+)", match[1]):
            if name not in raw or raw[name] in open_:
                raise ValueError(f"unknown or repeated region {name} in isOpenForGameplay")
            open_[raw[name]] = match[2] == "true"
    if set(open_) != set(raw.values()):
        raise ValueError("isOpenForGameplay does not cover every RegionID")
    return open_


def load_game(contract, root=ROOT):
    folder = root / contract["game"]["mapPacksDir"]
    return {
        "mapPacks": sorted(p.name for p in folder.iterdir() if p.is_dir()),
        "regionsOpen": parse_open_regions((root / contract["game"]["regionSource"]).read_text(encoding="utf-8")),
    }


def check_game(contract, game):
    problems = []
    snapshot = contract["game"]
    aliases = snapshot.get("packFolderAliases") or {}
    for flag, region in FLAGS.items():
        recorded = snapshot.get(flag)
        if not isinstance(recorded, bool):
            problems.append(f"game.{flag} must be true or false")
            continue
        names = aliases.get(flag) or []
        if not names or not all(text_ok(n) for n in names):
            problems.append(f"game.packFolderAliases.{flag} is empty")
        found = [d for d in game["mapPacks"] if any(d == n or d.startswith(n + "-") for n in names)]
        if found and not recorded:
            problems.append(f"MapPacks/{found[0]} is in the game but game.{flag} is false: update the contract "
                            f"(game snapshot, line status, PLATEAU registration and credits for {region})")
        if recorded and not found:
            problems.append(f"game.{flag} is true but no {region} map pack folder exists")
        actual_open = game["regionsOpen"].get(region)
        if actual_open is None:
            problems.append(f"RegionID {region} is missing from the game")
        elif snapshot.get("regionsOpen", {}).get(region) != actual_open:
            problems.append(f"RegionID {region} isOpenForGameplay is {actual_open} in the game but "
                            f"{snapshot.get('regionsOpen', {}).get(region)} in game.regionsOpen: update the contract")
    return problems


def check_everything(contract=None, game=None):
    contract = load_contract() if contract is None else contract
    problems = check_header(contract)
    problems += check_lines(contract)
    problems += check_stations(contract)
    if problems:
        return problems
    problems += check_interchanges(contract)
    problems += check_airport(contract)
    problems += check_plateau(contract)
    game = load_game(contract) if game is None else game
    problems += check_game(contract, game)
    return problems


def summary(contract):
    stations = stations_by_code(contract)
    out = ["| 線 | 名稱 | 核心站 | 起訖 | 尖峰 | 離峰 | 狀態 |", "|---|---|---:|---|---|---|---|"]
    for line in contract["lines"]:
        stops = line["stations"]
        ends = f"{stations[stops[0]]['ja']}—{stations[stops[-1]]['ja']}"
        if line["topology"] == "loop":
            ends = f"環狀（{stations[stops[0]]['ja']}起，全 {line['loop']['totalStations']} 站）"
        sv = line["service"]
        out.append(f"| `{line['id']}` | {line['nameZH']} | {len(stops)} | {ends} | "
                   f"{sv['peakTph']} 本/h（{sv['peakHeadwayMin']:g} 分） | "
                   f"{sv['offpeakTph']} 本/h（{sv['offpeakHeadwayMin']:g} 分） | {line['status']} |")
    out.append(f"| 合計 | | {sum(len(line['stations']) for line in contract['lines'])} | | | | |")
    out += ["", "轉乘樞紐："]
    for hid, hub in contract["interchanges"].items():
        names = "、".join(f"{c} {stations[c]['ja']}" for c in hub["members"])
        out.append(f"- {hub['ja']}（{hid}）：{names}")
    hard = [s["ja"] for s in contract["stations"] if s.get("hardReading")]
    out += ["", f"難讀站 {len(hard)} 座：" + "、".join(hard), "", "PLATEAU 大站："]
    for p in contract["plateau_stations"]:
        reg, off = p["registration"], p["bboxCentreOffsetM"]
        rail = "／".join("地面" if v["railHeightM"] is None else f"{v['railHeightM']:g} m" for v in p["stationLandmark"])
        out.append(f"- {p['nameJA']}（{p['region']}）登錄 {reg['lat']}, {reg['lon']}；原點偏 "
                   f"{math.hypot(off['east'], off['north']):.1f} m；railHeight {rail}；{p['plateau']['dataset']}")
    a = contract["airport"]
    planned = a["plannedRunway"]
    out += ["", f"機場：{a['nameJA']}（{a['iata']}/{a['icao']}），標高 {a['elevationM']:g} m"
            f"（跑道端 {a['runwayElevationM']:g} m），跑道 "
            + "、".join(f"{r['designator']} {r['lengthM']}×{r['widthM']} m" for r in a["runways"])
            + f"，{planned['nameZH']} {planned['lengthM']}×{planned['widthM']} m（預定 {planned['plannedOpeningBy']} 前啟用）"
            + f"，鐵路 {a['railStation']}（{a['verifiedOn']} 查核）"]
    game = contract["game"]
    out.append("遊戲現況：" + "、".join(f"{flag}={str(game[flag]).lower()}" for flag in FLAGS))
    return "\n".join(out)


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--summary", action="store_true", help="print the checked lines, interchanges and stations")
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
        print(f"{len(contract['lines'])} lines, {len(contract['stations'])} stations, "
              f"{len(contract['interchanges'])} interchanges, {len(contract['plateau_stations'])} PLATEAU stations: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
