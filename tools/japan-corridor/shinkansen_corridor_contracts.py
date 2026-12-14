#!/usr/bin/env python3
"""Decision 1480: checks and reads the Tokaido and Sanyo Shinkansen corridor
spec (tools/japan-corridor/shinkansen_corridor_spec.json).

Standard library only. Reads, never writes:

- the spec itself;
- Sources/GameCore/World/MultiRegionContracts.swift, for the RegionID cases
  and BorderPortalCatalog's portals (decision 1245), so the spec's portals
  are GameCore's own;
- tools/nagoya-map/nagoya_wave1_spec.json, for the PLATEAU stations'
  registration points and Shinkansen rail heights (decision 1405);
- tools/kansai-map/kansai_sources.json and
  tools/fukuoka-map/sanyo-shinkansen/sanyoshinkansen.json, for the actual
  km this repository measured on OpenStreetMap's track.

Usage:
  python3 -I tools/japan-corridor/shinkansen_corridor_contracts.py --check
  python3 -I tools/japan-corridor/shinkansen_corridor_contracts.py --summary
  python3 -I tools/japan-corridor/shinkansen_corridor_contracts.py --pending
  python3 -I tools/japan-corridor/shinkansen_corridor_contracts.py --portals
"""

import argparse
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SPEC_PATH = HERE / "shinkansen_corridor_spec.json"
CONTRACTS_SWIFT = "Sources/GameCore/World/MultiRegionContracts.swift"
NAGOYA_SPEC = "tools/nagoya-map/nagoya_wave1_spec.json"
KANSAI_SOURCES = "tools/kansai-map/kansai_sources.json"
FUKUOKA_SANYO = "tools/fukuoka-map/sanyo-shinkansen/sanyoshinkansen.json"

TOKAIDO = "tokaidoshinkansen"
SANYO = "sanyoshinkansen"
LINE_PREFIX = {TOKAIDO: "TK", SANYO: "SY"}
EXPECTED_STATIONS = 35
EXPECTED_LINE_STATIONS = {TOKAIDO: 17, SANYO: 19}
SERVICE_IDS = ["nozomi", "hikari", "kodama", "mizuho", "sakura"]
TEMPLATE_CLASSES = ["twoSideTwoPass", "twoIslandFourTrack", "twoSideNoPass", "twoSideOnePass"]
LAYOUT_CLASSES = TEMPLATE_CLASSES + ["bespoke"]
CERTAINTIES = ["verified", "pendingVerification"]
BUILDINGS = ["plateau", "sharedTemplate", "ownModel"]
# Map3DN700S, Map3DKyushuN700, Map3DShinkansen500, Map3DSeries700 keys.
MODEL_KEYS = {"n700s", "kyushuN700", "shinkansen500", "series700"}
TOKAIDO_CARS = 16
MEASURED_TOLERANCE_KM = 0.5
REGISTRATION_TOLERANCE_DEG = 1e-7
HIRAGANA = re.compile(r"^[ぁ-ゖー]+$")
# Kansai's and Fukuoka's measured station names are the game's Chinese.
MEASURED_KANSAI = {"tokaidoshinkansen|TK": TOKAIDO, "sanyoshinkansen|SYK": SANYO}


def load_json(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def load_spec(path=SPEC_PATH):
    return load_json(path)


# MARK: - GameCore, read from its Swift source


def region_ids(swift_text):
    """RegionID's raw values, in the order of its cases."""
    block = re.search(r"public enum RegionID\b[^{]*\{(.*?)\n\}", swift_text, re.S)
    if not block:
        return {}
    cases = {}
    for name, raw in re.findall(r"^\s*case (\w+)(?: = \"([^\"]+)\")?\s*$", block.group(1), re.M):
        cases[name] = raw or name
    return cases


def catalog_portals(swift_text):
    """BorderPortalCatalog.japan's portals as dictionaries."""
    regions = region_ids(swift_text)
    pattern = re.compile(
        r'portal\("(?P<id>portal-[^"]+)",\s*\.(?P<from>\w+),\s*\.(?P<to>\w+),\s*(?P<lat>-?[\d_]+),\s*(?P<lon>-?[\d_]+),'
        r'\s*heading:\s*(?P<heading>\d+),\s*\[(?P<systems>[^\]]*)\],\s*tunnel:\s*(?P<tunnel>nil|"[^"]*"),\s*kmh:\s*(?P<kmh>\d+)\)',
        re.S,
    )
    portals = []
    for match in pattern.finditer(swift_text):
        tunnel = match.group("tunnel")
        portals.append({
            "id": match.group("id"),
            "fromRegion": regions.get(match.group("from"), match.group("from")),
            "toRegion": regions.get(match.group("to"), match.group("to")),
            "latitude": int(match.group("lat").replace("_", "")),
            "longitude": int(match.group("lon").replace("_", "")),
            "headingDegrees": int(match.group("heading")),
            "systemIDs": re.findall(r'"([^"]+)"', match.group("systems")),
            "tunnelSectionID": None if tunnel == "nil" else tunnel.strip('"'),
            "handoverSpeedLimitKmh": int(match.group("kmh")),
        })
    return portals


def read_gamecore(root=ROOT):
    text = (Path(root) / CONTRACTS_SWIFT).read_text(encoding="utf-8")
    return {"regions": region_ids(text), "portals": catalog_portals(text)}


# MARK: - Derived values


def station_index(spec):
    return {station["id"]: index for index, station in enumerate(spec["stations"])}


def line_stations(spec, line):
    """The stations of `line` in their order along the corridor."""
    return [station for station in spec["stations"] if line in station.get("lines", {})]


def span(spec, start, end):
    """The station ids from `start` to `end` along the corridor."""
    index = station_index(spec)
    if start not in index or end not in index:
        return []
    a, b = sorted((index[start], index[end]))
    return [station["id"] for station in spec["stations"][a:b + 1]]


def region_boundaries(spec):
    """Each pair of neighbouring stations in different regions:
    (eastStation, westStation, eastRegion, westRegion)."""
    stations = spec["stations"]
    found = []
    for east, west in zip(stations, stations[1:]):
        if east["regionID"] != west["regionID"]:
            found.append((east["id"], west["id"], east["regionID"], west["regionID"]))
    return found


def portals_crossed(spec, start, end):
    """The portal ids a train from `start` to `end` runs through, in order."""
    index = station_index(spec)
    if start not in index or end not in index:
        return []
    by_pair = {(portal["eastStation"], portal["westStation"]): portal["id"] for portal in spec["portals"]}
    a, b = index[start], index[end]
    step = 1 if b >= a else -1
    crossed = []
    for i in range(a, b, step):
        first, second = spec["stations"][i], spec["stations"][i + step]
        pair = (first["id"], second["id"]) if step == 1 else (second["id"], first["id"])
        if pair in by_pair:
            crossed.append(by_pair[pair])
    return crossed


def derived_pending(spec):
    items = []
    for station in spec["stations"]:
        if station.get("layoutCertainty") == "pendingVerification":
            items.append((station["id"], "layout"))
        if station.get("kmGrade") == "pendingVerification":
            items.append((station["id"], "km"))
    return items


# MARK: - Checks


def check_stations(spec, regions):
    problems = []
    stations = spec.get("stations", [])
    if len(stations) != EXPECTED_STATIONS:
        problems.append(f"stations: {len(stations)}, not {EXPECTED_STATIONS}")
    seen_ids, seen_codes = set(), set()
    corridor_regions = spec.get("corridor", {}).get("regions", [])
    for station in stations:
        sid = station.get("id", "")
        if not sid:
            problems.append("station without an id")
        elif sid in seen_ids:
            problems.append(f"{sid}: duplicate id")
        seen_ids.add(sid)
        for field in ("ja", "kana", "zh", "en"):
            if not str(station.get(field) or "").strip():
                problems.append(f"{sid}: empty {field}")
        kana = station.get("kana") or ""
        if kana and not HIRAGANA.match(kana):
            problems.append(f"{sid}: kana not hiragana: {kana}")
        region = station.get("regionID")
        if region not in regions.values():
            problems.append(f"{sid}: region {region} is not a RegionID")
        if region not in corridor_regions:
            problems.append(f"{sid}: region {region} is not the corridor's")
        lines = station.get("lines", {})
        if not lines:
            problems.append(f"{sid}: on no line")
        for line, entry in lines.items():
            if line not in LINE_PREFIX:
                problems.append(f"{sid}: unknown line {line}")
                continue
            code = entry.get("code", "")
            if not re.fullmatch(LINE_PREFIX[line] + r"\d{2}", code):
                problems.append(f"{sid}: code {code} is not {LINE_PREFIX[line]}nn")
            if code in seen_codes:
                problems.append(f"{sid}: duplicate code {code}")
            seen_codes.add(code)
        if station.get("kmGrade") not in CERTAINTIES:
            problems.append(f"{sid}: kmGrade {station.get('kmGrade')}")
    shared = [station["id"] for station in stations if len(station.get("lines", {})) > 1]
    if shared != [spec.get("corridor", {}).get("sharedStation")]:
        problems.append(f"shared stations {shared}")
    return problems


def check_order(spec):
    problems = []
    stations = spec.get("stations", [])
    for key in ("operating", "actual"):
        values = [station.get("corridorKm", {}).get(key) for station in stations]
        for (a, b), station in zip(zip(values, values[1:]), stations[1:]):
            if a is None or b is None or not b > a:
                problems.append(f"{station['id']}: corridor {key} km {b} does not grow from {a}")
    lines = {line["id"]: line for line in spec.get("lines", [])}
    if set(lines) != set(LINE_PREFIX):
        problems.append(f"lines {sorted(lines)}")
    for line_id, line in lines.items():
        members = line_stations(spec, line_id)
        if len(members) != EXPECTED_LINE_STATIONS.get(line_id) or len(members) != line.get("stations"):
            problems.append(f"{line_id}: {len(members)} stations")
        if not members:
            continue
        if members[0]["id"] != line.get("from") or members[-1]["id"] != line.get("to"):
            problems.append(f"{line_id}: runs {members[0]['id']}–{members[-1]['id']}")
        count = len(members)
        for position, station in enumerate(members):
            # Tokaido counts from Tokyo (TK01), Sanyo from Hakata (SY01).
            number = position + 1 if line_id == TOKAIDO else count - position
            expected = f"{LINE_PREFIX[line_id]}{number:02d}"
            if station["lines"][line_id].get("code") != expected:
                problems.append(f"{station['id']}: {line_id} code {station['lines'][line_id].get('code')}, not {expected}")
        for key in ("operatingKm", "actualKm"):
            values = [station["lines"][line_id].get(key) for station in members]
            if values[0] != 0.0:
                problems.append(f"{line_id}: {key} starts at {values[0]}")
            for (a, b), station in zip(zip(values, values[1:]), members[1:]):
                if not b > a:
                    problems.append(f"{station['id']}: {line_id} {key} {b} does not grow from {a}")
            if values[-1] != line.get(key):
                problems.append(f"{line_id}: {key} ends at {values[-1]}, not {line.get(key)}")
    tokaido = lines.get(TOKAIDO, {})
    for station in stations:
        entry = station.get("lines", {})
        if TOKAIDO in entry:
            expected = (entry[TOKAIDO]["operatingKm"], entry[TOKAIDO]["actualKm"])
        elif SANYO in entry:
            expected = (
                round(tokaido.get("operatingKm", 0) + entry[SANYO]["operatingKm"], 1),
                round(tokaido.get("actualKm", 0) + entry[SANYO]["actualKm"], 1),
            )
        else:
            continue
        found = (station.get("corridorKm", {}).get("operating"), station.get("corridorKm", {}).get("actual"))
        if found != expected:
            problems.append(f"{station['id']}: corridor km {found}, not {expected}")
    corridor = spec.get("corridor", {})
    if stations and (corridor.get("operatingKm"), corridor.get("actualKm")) != (
        stations[-1].get("corridorKm", {}).get("operating"), stations[-1].get("corridorKm", {}).get("actual")
    ):
        problems.append("corridor totals are not the last station's km")
    # The regions follow each other in the corridor's order, each once.
    order = corridor.get("regions", [])
    runs = []
    for station in stations:
        if not runs or runs[-1] != station.get("regionID"):
            runs.append(station.get("regionID"))
    if runs != order:
        problems.append(f"regions run {runs}, not {order}")
    return problems


def check_portals(spec, gamecore):
    problems = []
    lines = {line["id"]: line for line in spec.get("lines", [])}
    by_id = {station["id"]: station for station in spec.get("stations", [])}
    catalog = {portal["id"]: portal for portal in gamecore["portals"]}
    corridor_catalog = sorted(
        portal["id"] for portal in gamecore["portals"] if set(portal["systemIDs"]) & set(LINE_PREFIX)
    )
    portals = spec.get("portals", [])
    if sorted(portal["id"] for portal in portals) != corridor_catalog:
        problems.append(f"portals {sorted(p['id'] for p in portals)}, GameCore's corridor portals {corridor_catalog}")
    boundaries = region_boundaries(spec)
    pairs = {(portal["eastStation"], portal["westStation"]): portal for portal in portals}
    for east, west, east_region, west_region in boundaries:
        if (east, west) not in pairs:
            problems.append(f"{east}–{west}: {east_region}/{west_region} with no portal")
    boundary_pairs = {(east, west) for east, west, _, _ in boundaries}
    for portal in portals:
        pid = portal["id"]
        east, west = by_id.get(portal["eastStation"]), by_id.get(portal["westStation"])
        if not east or not west:
            problems.append(f"{pid}: unknown station")
            continue
        if (east["id"], west["id"]) not in boundary_pairs:
            problems.append(f"{pid}: {east['id']}–{west['id']} are not neighbours in two regions")
        if portal.get("fromRegion") != west["regionID"] or portal.get("toRegion") != east["regionID"]:
            problems.append(f"{pid}: {portal.get('fromRegion')}→{portal.get('toRegion')}, stations {west['regionID']}→{east['regionID']}")
        line = portal.get("line")
        if line not in east.get("lines", {}) or line not in west.get("lines", {}):
            problems.append(f"{pid}: {line} does not serve both stations")
        heading = portal.get("headingDegrees")
        if portal.get("eastboundHeadingDegrees") != heading or portal.get("westboundHeadingDegrees") != (heading + 180) % 360:
            problems.append(f"{pid}: direction headings")
        speeds = portal.get("handoverSpeedLimitKmh", {})
        top = lines.get(line, {}).get("maxSpeedKmh", 0)
        for direction in ("eastbound", "westbound"):
            if not 1 <= speeds.get(direction, 0) <= top:
                problems.append(f"{pid}: {direction} handover {speeds.get(direction)} outside 1…{top}")
        source = catalog.get(pid)
        if source is None:
            problems.append(f"{pid}: not in BorderPortalCatalog")
            continue
        for key in ("fromRegion", "toRegion", "latitude", "longitude", "headingDegrees", "tunnelSectionID"):
            if portal.get(key) != source[key]:
                problems.append(f"{pid}: {key} {portal.get(key)}, GameCore {source[key]}")
        if line not in source["systemIDs"]:
            problems.append(f"{pid}: GameCore's systems {source['systemIDs']} lack {line}")
        for direction in ("eastbound", "westbound"):
            if speeds.get(direction) != source["handoverSpeedLimitKmh"]:
                problems.append(f"{pid}: {direction} {speeds.get(direction)}, GameCore {source['handoverSpeedLimitKmh']}")
    return problems


def check_layouts(spec):
    problems = []
    classes = spec.get("layoutClasses", {})
    if sorted(classes) != sorted(TEMPLATE_CLASSES):
        problems.append(f"layout classes {sorted(classes)}")
    templates = spec.get("templateStations", [])
    for station in spec.get("stations", []):
        sid = station["id"]
        layout, kind = station.get("layout"), station.get("layoutClass")
        certainty, building = station.get("layoutCertainty"), station.get("building")
        if certainty not in CERTAINTIES:
            problems.append(f"{sid}: layout certainty {certainty}")
        if building not in BUILDINGS:
            problems.append(f"{sid}: building {building}")
        if kind is not None and kind not in LAYOUT_CLASSES:
            problems.append(f"{sid}: layout class {kind}")
        if (kind is None) != (layout is None):
            problems.append(f"{sid}: a layout class needs a layout, and a layout a class")
        if certainty == "verified" and kind is None:
            problems.append(f"{sid}: verified without a layout")
        if layout is not None:
            if layout.get("faces", 0) < 1 or layout.get("platformTracks", 0) < 1 or layout.get("passTracks", -1) < 0:
                problems.append(f"{sid}: layout counts {layout}")
            if kind in classes:
                shape = {key: classes[kind][key] for key in ("faces", "platformTracks", "passTracks")}
                if {key: layout.get(key) for key in shape} != shape:
                    problems.append(f"{sid}: layout {layout} is not {kind}")
        if (building == "sharedTemplate") != (sid in templates):
            problems.append(f"{sid}: template list and building disagree")
        if building == "sharedTemplate" and kind not in TEMPLATE_CLASSES:
            problems.append(f"{sid}: a template station's class is {kind}")
    return problems


def check_services(spec):
    problems = []
    services = spec.get("services", [])
    if [service.get("id") for service in services] != SERVICE_IDS:
        problems.append(f"services {[service.get('id') for service in services]}")
    by_id = {station["id"]: station for station in spec.get("stations", [])}
    shared = spec.get("corridor", {}).get("sharedStation")
    for service in services:
        sid = service.get("id")
        for field in ("ja", "kana", "zh", "en"):
            if not str(service.get(field) or "").strip():
                problems.append(f"{sid}: empty {field}")
        if service.get("kana") and not HIRAGANA.match(service["kana"]):
            problems.append(f"{sid}: kana not hiragana")
        start, end = (service.get("range") or [None, None])[:2]
        if start not in by_id or end not in by_id:
            problems.append(f"{sid}: range {service.get('range')}")
            continue
        reach = span(spec, start, end)
        if station_index(spec)[start] > station_index(spec)[end]:
            problems.append(f"{sid}: range runs west to east")
        required, optional = service.get("requiredStops", []), service.get("optionalStops", [])
        for stop in required + optional:
            if stop not in by_id:
                problems.append(f"{sid}: stop {stop} is not a corridor station")
            elif stop not in reach:
                problems.append(f"{sid}: stop {stop} outside {start}–{end}")
        if set(required) & set(optional):
            problems.append(f"{sid}: stops both required and optional {sorted(set(required) & set(optional))}")
        if len(set(required)) != len(required) or len(set(optional)) != len(optional):
            problems.append(f"{sid}: a stop listed twice")
        if start not in required or end not in required + optional:
            problems.append(f"{sid}: does not stop at the ends of its range")
        index = station_index(spec)
        if [stop for stop in required if stop in index] != sorted((s for s in required if s in index), key=index.get):
            problems.append(f"{sid}: required stops out of order")
        segments = service.get("segments", [])
        cursor = start
        for segment in segments:
            line = segment.get("line")
            if segment.get("from") != cursor:
                problems.append(f"{sid}: segment {line} starts at {segment.get('from')}, not {cursor}")
            for end_id in (segment.get("from"), segment.get("to")):
                if end_id not in by_id or line not in by_id[end_id].get("lines", {}):
                    problems.append(f"{sid}: {end_id} is not on {line}")
            cursor = segment.get("to")
            formations = segment.get("formations", [])
            if not formations:
                problems.append(f"{sid}: {line} segment has no formation")
            for formation in formations:
                if formation.get("model") not in MODEL_KEYS:
                    problems.append(f"{sid}: unknown model {formation.get('model')}")
                if line == TOKAIDO and formation.get("cars") != TOKAIDO_CARS:
                    problems.append(f"{sid}: {formation.get('cars')} cars on the Tokaido Shinkansen")
                if not 1 <= formation.get("cars", 0) <= TOKAIDO_CARS:
                    problems.append(f"{sid}: {formation.get('cars')} cars")
        if cursor != end:
            problems.append(f"{sid}: segments end at {cursor}, not {end}")
        crosses_shared = len(segments) > 1
        if service.get("through"):
            if not crosses_shared:
                problems.append(f"{sid}: a through service on one line")
            primaries = {(seg["formations"][0]["model"], seg["formations"][0]["cars"]) for seg in segments if seg.get("formations")}
            if len(primaries) > 1:
                problems.append(f"{sid}: a through train changes formation at {shared}")
        if service.get("id") == "kodama" and required != reach:
            problems.append(f"{sid}: does not call at every station of its range")
        onto = service.get("continuesOnto")
        if onto is not None:
            if end != "hakata" or any(seg.get("line") == TOKAIDO for seg in segments):
                problems.append(f"{sid}: continues to Kyushu but runs {start}–{end}")
            if onto.get("system") != "kyushushinkansen" or not onto.get("realLineID", "").startswith("kyushushinkansen:"):
                problems.append(f"{sid}: continues onto {onto}")
    return problems


def track_range(text):
    """The first `a–b` track numbers in `text`, or None."""
    match = re.search(r"(\d+)\s*[–-]\s*(\d+)", text or "")
    return (int(match.group(1)), int(match.group(2))) if match else None


def within_tracks(tracks, source):
    """Whether the track numbers `tracks` (`14–19`) lie within those
    `source` names (`東海道・東北新幹線 14–23 番`)."""
    inner, outer = track_range(tracks), track_range(source)
    return bool(inner and outer and outer[0] <= inner[0] <= inner[1] <= outer[1])


def check_plateau(spec, nagoya_spec):
    problems = []
    by_id = {station["id"]: station for station in spec.get("stations", [])}
    plateau = spec.get("plateau", [])
    wanted = sorted(station["id"] for station in spec.get("stations", []) if station.get("building") == "plateau")
    if sorted(entry["id"] for entry in plateau) != wanted:
        problems.append(f"plateau {sorted(entry['id'] for entry in plateau)}, plateau buildings {wanted}")
    source = {entry["id"]: entry for entry in nagoya_spec.get("plateau_stations", [])}
    for entry in plateau:
        pid = entry["id"]
        station, origin = by_id.get(pid), source.get(pid)
        if origin is None or station is None:
            problems.append(f"{pid}: not a PLATEAU station of decision 1405")
            continue
        if origin.get("region") != station.get("regionID"):
            problems.append(f"{pid}: region {station.get('regionID')}, PLATEAU {origin.get('region')}")
        registration = origin.get("registration", {})
        if abs(registration.get("lat", 0) - entry["latitude"]) > REGISTRATION_TOLERANCE_DEG or abs(
            registration.get("lon", 0) - entry["longitude"]
        ) > REGISTRATION_TOLERANCE_DEG:
            problems.append(f"{pid}: registration {entry['latitude']},{entry['longitude']} is not decision 1405's")
        shinkansen = [level for level in origin.get("levels", []) if "新幹線" in level.get("tracks", "")]
        if len(shinkansen) != 1 or shinkansen[0].get("modelRailHeightM") != entry.get("railHeightM"):
            problems.append(f"{pid}: rail height {entry.get('railHeightM')} is not decision 1405's Shinkansen level")
        elif shinkansen[0].get("real") != entry.get("level"):
            problems.append(f"{pid}: level {entry.get('level')}, decision 1405 {shinkansen[0].get('real')}")
        if entry.get("tracks") and (station.get("layout") or {}).get("trackNumbers") != entry["tracks"]:
            problems.append(f"{pid}: track numbers disagree with the station's layout")
        if entry.get("tracks") and not within_tracks(entry["tracks"], " ".join(level.get("tracks", "") for level in shinkansen)):
            problems.append(f"{pid}: tracks {entry['tracks']} not in decision 1405's Shinkansen level")
    return problems


def measured_actual_km(root=ROOT):
    """{(line, zh name): measured km from the line's start} from this
    repository's OpenStreetMap measurements."""
    measured = {}
    kansai = load_json(Path(root) / KANSAI_SOURCES)
    for entry in kansai.get("lines", []):
        key = f"{entry.get('system')}|{entry.get('id')}"
        if key in MEASURED_KANSAI:
            measured[(MEASURED_KANSAI[key], "kansai")] = entry.get("stationKm", {})
    fukuoka = load_json(Path(root) / FUKUOKA_SANYO)
    for entry in fukuoka.get("lines", []):
        if entry.get("id") == "SY":
            measured[(SANYO, "fukuoka")] = {station["name"]: station["d"] for station in entry.get("stations", [])}
    return measured


def check_measured(spec, measured):
    """Actual km against the repository's own measurement, which counts
    from the far end of each measured piece."""
    problems = []
    by_zh = {station["zh"]: station for station in spec.get("stations", [])}

    def compare(line, table, origin_zh):
        origin = by_zh.get(origin_zh)
        if origin is None or line not in origin.get("lines", {}):
            problems.append(f"measured {line}: no station {origin_zh}")
            return
        base = origin["lines"][line]["actualKm"]
        for zh, km in table.items():
            station = by_zh.get(zh)
            if station is None or line not in station.get("lines", {}):
                problems.append(f"measured {line}: {zh} is not on the line")
                continue
            spec_km = abs(station["lines"][line]["actualKm"] - base)
            if abs(spec_km - km) > MEASURED_TOLERANCE_KM:
                problems.append(f"{station['id']}: actual km {spec_km:.1f} from {origin_zh}, measured {km:.2f}")

    for (line, source), table in measured.items():
        origin = min(table, key=table.get) if table else None
        if origin is not None:
            compare(line, table, origin)
    return problems


def check_pending(spec):
    problems = []
    listed = [(item.get("scope"), item.get("field")) for item in spec.get("pending", [])]
    if len(set(listed)) != len(listed):
        problems.append("pending: an item listed twice")
    derived = derived_pending(spec)
    for item in derived:
        if item not in listed:
            problems.append(f"pending: missing {item[0]}|{item[1]}")
    station_ids = {station["id"] for station in spec.get("stations", [])}
    portal_ids = {portal["id"] for portal in spec.get("portals", [])}
    for scope, field in listed:
        if scope in station_ids and (scope, field) not in derived:
            problems.append(f"pending: {scope}|{field} is settled")
        elif scope not in station_ids | portal_ids | {"services"}:
            problems.append(f"pending: unknown scope {scope}")
    for item in spec.get("pending", []):
        if not str(item.get("resolveWhen") or "").strip():
            problems.append(f"pending: {item.get('scope')}|{item.get('field')} says nothing of when it is settled")
    for portal in spec.get("portals", []):
        if portal.get("tunnelSectionID") is None and (portal["id"], "tunnelSectionID") not in listed:
            problems.append(f"pending: missing {portal['id']}|tunnelSectionID")
    return problems


def problems(spec, root=ROOT, gamecore=None, nagoya_spec=None, measured=None):
    """Everything wrong with `spec`, each once, in order."""
    gamecore = gamecore if gamecore is not None else read_gamecore(root)
    nagoya_spec = nagoya_spec if nagoya_spec is not None else load_json(Path(root) / NAGOYA_SPEC)
    measured = measured if measured is not None else measured_actual_km(root)
    found = []
    if spec.get("decision") != 1480:
        found.append(f"decision {spec.get('decision')}")
    found += check_stations(spec, gamecore["regions"])
    found += check_order(spec)
    found += check_portals(spec, gamecore)
    found += check_layouts(spec)
    found += check_services(spec)
    found += check_plateau(spec, nagoya_spec)
    found += check_measured(spec, measured)
    found += check_pending(spec)
    unique = []
    for problem in found:
        if problem not in unique:
            unique.append(problem)
    return unique


# MARK: - Reports


def summary_lines(spec):
    out = []
    corridor = spec["corridor"]
    out.append(f"Tokaido・Sanyo Shinkansen corridor: {len(spec['stations'])} stations, "
               f"{corridor['operatingKm']} operating km, {corridor['actualKm']} actual km")
    for line in spec["lines"]:
        out.append(f"  {line['id']}: {line['stations']} stations, {line['operatingKm']} / {line['actualKm']} km, "
                   f"{line['maxSpeedKmh']} km/h, {line['gaugeMm']} mm, {line['electrification']}")
    for region in corridor["regions"]:
        names = [station["ja"] for station in spec["stations"] if station["regionID"] == region]
        out.append(f"  {region} ({len(names)}): {'・'.join(names)}")
    for service in spec["services"]:
        stops = len(service["requiredStops"])
        crossed = portals_crossed(spec, *service["range"])
        out.append(f"  {service['ja']} {service['en']}: {service['range'][0]}–{service['range'][1]}, "
                   f"{stops} required + {len(service['optionalStops'])} optional stops, portals {', '.join(crossed) or '-'}")
    templates = spec["templateStations"]
    out.append(f"  shared templates ({len(templates)}): {', '.join(templates)}")
    return out


def pending_lines(spec):
    by_id = {station["id"]: station for station in spec["stations"]}
    sanyo = [item for item in spec["pending"] if item["scope"] in by_id and SANYO in by_id[item["scope"]]["lines"]
             and TOKAIDO not in by_id[item["scope"]]["lines"]]
    other = [item for item in spec["pending"] if item not in sanyo]
    out = [f"{len(spec['pending'])} pending items"]
    out.append(f"Sanyo, to check ({len(sanyo)}):")
    out += [f"  {item['scope']}|{item['field']}: {item['resolveWhen']}" for item in sanyo]
    out.append(f"Others ({len(other)}):")
    out += [f"  {item['scope']}|{item['field']}: {item['resolveWhen']}" for item in other]
    return out


def portal_lines(spec):
    by_id = {station["id"]: station for station in spec["stations"]}
    out = []
    for portal in spec["portals"]:
        east, west = by_id[portal["eastStation"]], by_id[portal["westStation"]]
        speeds = portal["handoverSpeedLimitKmh"]
        out.append(f"{portal['id']}: {west['ja']} ({portal['fromRegion']}) ⇄ {east['ja']} ({portal['toRegion']}), "
                   f"{portal['line']}, tunnel {portal['tunnelSectionID'] or '-'}, "
                   f"east {portal['eastboundHeadingDegrees']}° {speeds['eastbound']} km/h, "
                   f"west {portal['westboundHeadingDegrees']}° {speeds['westbound']} km/h")
    return out


def main(argv=None, spec=None, root=ROOT, out=None):
    out = out or sys.stdout
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="validate the spec (the default)")
    group.add_argument("--summary", action="store_true", help="the corridor by region and service")
    group.add_argument("--pending", action="store_true", help="what is still to be verified")
    group.add_argument("--portals", action="store_true", help="the four border portals the corridor crosses")
    args = parser.parse_args(argv)
    spec = spec if spec is not None else load_spec()
    if args.summary:
        print("\n".join(summary_lines(spec)), file=out)
        return 0
    if args.pending:
        print("\n".join(pending_lines(spec)), file=out)
        return 0
    if args.portals:
        print("\n".join(portal_lines(spec)), file=out)
        return 0
    found = problems(spec, root)
    if found:
        print(f"{len(found)} problems:", file=out)
        for problem in found:
            print(f"  {problem}", file=out)
        return 1
    print(f"OK: {len(spec['stations'])} stations, {len(spec['portals'])} portals, "
          f"{len(spec['services'])} services, {len(spec['plateau'])} PLATEAU stations, "
          f"{len(spec['pending'])} pending items", file=out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
