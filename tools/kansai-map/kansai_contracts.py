#!/usr/bin/env python3
"""What the Kansai map's files must agree on (decision 1257): the line
and station specifications, the region's box and portals, the prefecture
packs, and the staged lines `build_kansai_lines.py` wrote, each checked
against the others and against the game's own contracts (decision 1245's
`RegionID` and `BorderPortalCatalog`, decision 1229's pack parts).

Standard library only, and nothing is fetched: every check reads files of
this repository. Each `check_...` returns the problems it found, one
sentence each; none means the files agree.

    python3 -I tools/kansai-map/kansai_contracts.py        # every check; exit 1 on a problem
"""
import json
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_geometry as kg  # noqa: E402

REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
STAGED = os.path.join(HERE, "staged")
CONTRACTS_SWIFT = os.path.join(REPO, "Sources", "GameCore", "World", "MultiRegionContracts.swift")
RECIPES = os.path.join(REPO, "Sources", "GamePresentation")
FUKUOKA_PACK = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks", "fukuoka", "pack.json")

REGION = "jp-kansai"
GRADES = {"official", "double", "single", "estimate"}
MODEL_STATUS = {"shared", "new"}
# `BorderPortalSpec`'s own limits (GameCore): a heading in 0..<360 and a
# handover speed within `LimitedRunningCurve.maximumSpeed`.
MAXIMUM_SPEED_KMH = 2000
# How near a portal the end of its approach must be, in metres: the two
# tracks of a double line are some 4 m apart, and decision 1245 measured
# each portal on one of them.
PORTAL_REACH_M = 15.0
# How far the line may turn from the portal's heading there, in degrees.
PORTAL_TURN = 10.0
# How far a measured length may be from the line's own.
KM_TOLERANCE = 0.03
# Two lines' places for one station (Shin-Osaka on the Sanyo and the
# Tokaido Shinkansen) lie this near, in metres.
SHARED_STATION_M = 300.0
# Two stations of one line are at least this far apart, in kilometres
# (the nearest two of the first wave's are some 0.6 km apart).
SHORTEST_STRETCH_KM = 0.2
# A pack's top-level fields decision 1245 added to those the game's packs
# have.
REGION_LINK_FIELDS = ("borderPortals", "connectedRegionIDs")
PORTAL_FIELDS = ("id", "fromRegion", "toRegion", "latitude", "longitude", "headingDegrees", "systemIDs",
                 "tunnelSectionID", "handoverSpeedLimitKmh")


def load(name, folder=HERE):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def swift_contracts(path=CONTRACTS_SWIFT):
    with open(path, encoding="utf-8") as f:
        return f.read()


def region_ids(swift=None):
    """`RegionID`'s cases as GameCore declares them: {case: raw value},
    in order."""
    swift = swift_contracts() if swift is None else swift
    body = re.search(r"public enum RegionID\b[^{]*\{(.*?)\n\s*///[^\n]*\n\s*public var ", swift, re.S)
    if not body:
        raise ValueError("RegionID is not declared as it was")
    out = {}
    for name, raw in re.findall(r"^\s*case (\w+)(?:\s*=\s*\"([^\"]+)\")?\s*$", body.group(1), re.M):
        out[name] = raw or name
    return out


def portal_catalog(swift=None):
    """`BorderPortalCatalog.japan` as GameCore declares it, each portal as
    its JSON (`BorderPortalSpec`'s coding keys): places in ten-millionths
    of a degree."""
    swift = swift_contracts() if swift is None else swift
    names = region_ids(swift)
    pattern = re.compile(
        r'portal\(\s*"([^"]+)"\s*,\s*\.(\w+)\s*,\s*\.(\w+)\s*,\s*(-?[\d_]+)\s*,\s*(-?[\d_]+)\s*,\s*heading:\s*(\d+)\s*,'
        r'\s*\[([^\]]*)\]\s*,\s*tunnel:\s*(nil|"[^"]*")\s*,\s*kmh:\s*(\d+)\s*\)', re.S)
    out = []
    for name, a, b, lat, lon, heading, systems, tunnel, kmh in pattern.findall(swift):
        portal = {
            "id": name, "fromRegion": names[a], "toRegion": names[b],
            "latitude": int(lat.replace("_", "")), "longitude": int(lon.replace("_", "")),
            "headingDegrees": int(heading), "systemIDs": re.findall(r'"([^"]+)"', systems),
        }
        if tunnel != "nil":
            portal["tunnelSectionID"] = tunnel.strip('"')
        portal["handoverSpeedLimitKmh"] = int(kmh)
        out.append(portal)
    if not out:
        raise ValueError("BorderPortalCatalog is not declared as it was")
    return out


def portals_touching(region, catalog):
    return [p for p in catalog if region in (p["fromRegion"], p["toRegion"])]


def neighbours(region, catalog, names):
    """As `BorderPortalCatalog.neighbours(of:)`: each region across one of
    the region's portals, once, in `RegionID`'s order."""
    across = {p["toRegion"] if p["fromRegion"] == region else p["fromRegion"] for p in portals_touching(region, catalog)}
    return [raw for raw in names.values() if raw in across]


def heading_leaving(portal, region):
    """As `BorderPortalSpec.heading(leaving:)`."""
    return portal["headingDegrees"] if portal["fromRegion"] == region else (portal["headingDegrees"] + 180) % 360


def portal_point(portal):
    return (kg.degrees(portal["longitude"]), kg.degrees(portal["latitude"]))


def check_portal_json(portal, names):
    """`BorderPortalSpec`'s decoding, in the words of its own errors."""
    problems = []
    known = set(names.values())
    name = portal.get("id", "")
    for key in portal:
        if key not in PORTAL_FIELDS:
            problems.append(f"{name}: {key} is not a field of a portal")
    for key in PORTAL_FIELDS:
        if key != "tunnelSectionID" and key not in portal:
            problems.append(f"{name}: no {key}")
    if problems:
        return problems
    if not name:
        problems.append("a portal has no name")
    if portal["fromRegion"] not in known or portal["toRegion"] not in known:
        problems.append(f"{name}: a region the game does not know")
    if portal["fromRegion"] == portal["toRegion"]:
        problems.append(f"{name}: one region on both sides")
    if not (isinstance(portal["latitude"], int) and isinstance(portal["longitude"], int)
            and -900_000_000 <= portal["latitude"] <= 900_000_000
            and -1_800_000_000 <= portal["longitude"] < 1_800_000_000):
        problems.append(f"{name}: its place is not in ten-millionths of a degree on the Earth")
    if not (isinstance(portal["headingDegrees"], int) and 0 <= portal["headingDegrees"] < 360):
        problems.append(f"{name}: its heading is outside 0..<360")
    systems = portal["systemIDs"]
    if not systems or any(not s for s in systems) or len(set(systems)) != len(systems):
        problems.append(f"{name}: its systems are none, empty or named twice")
    if portal.get("tunnelSectionID") == "":
        problems.append(f"{name}: an empty tunnel")
    if not (isinstance(portal["handoverSpeedLimitKmh"], int) and 1 <= portal["handoverSpeedLimitKmh"] <= MAXIMUM_SPEED_KMH):
        problems.append(f"{name}: its speed limit is outside the game's")
    return problems


# MARK: - The lines

def sections(lines):
    """Every section of every line, with its line: (line, section)."""
    return [(line, section) for line in lines["lines"] for section in line["sections"]]


def station_names(section):
    """N02's names of a section's stations, in order."""
    return [s[1] for s in section["stations"]]


def trains_an_hour(line, when):
    """Every tier's trains an hour at `when` ('peak' or 'offpeak') added
    up, a tier with no number for the peak counted at its day's; `None`
    when a tier has neither."""
    total = 0.0
    for tier in line["service"]["tiers"]:
        tph = tier["tph"]
        value = tph.get(when)
        if value is None and when == "peak":
            value = tph.get("offpeak")
        if value is None:
            return None
        total += value
    return total


def check_lines(lines, catalog=None, recipes=RECIPES):
    problems = []
    if lines.get("decision") != 1257 or lines.get("region") != REGION:
        problems.append("the lines are decision 1257's, of jp-kansai")
    keys = [line["key"] for line in lines["lines"]]
    if len(set(keys)) != len(keys):
        problems.append("a line is listed twice")
    seen, codes = set(), {}
    portal_ids = {p["id"] for p in (catalog or [])}
    for line, section in sections(lines):
        key = f"{line['key']} {section['lineID']}"
        pair = (section["system"], section["lineID"])
        if pair in seen:
            problems.append(f"{key}: the line of its system is listed twice")
        seen.add(pair)
        if not re.fullmatch(r"[a-z]+", section["system"]):
            problems.append(f"{key}: a system is lower-case letters, as the game's are")
        if not re.fullmatch(r"#[0-9A-Fa-f]{6}", section["colour"]):
            problems.append(f"{key}: its colour is not #RRGGBB")
        track = section["track"]
        if track["gaugeMm"] not in (1067, 1435):
            problems.append(f"{key}: its gauge is neither 1,067 nor 1,435 mm")
        if not 1 <= track["maxSpeedKmh"] <= 320:
            problems.append(f"{key}: its top speed is not a railway's")
        run = section["run"]
        if not (0 < run["topSpeedKmh"] <= track["maxSpeedKmh"] and 0 < run["rate"] <= 1.5 and 1 <= run["slack"] <= 1.5
                and 15 <= run["dwellSec"] <= 120):
            problems.append(f"{key}: its running is out of shape")
        stations = section["stations"]
        if len(stations) < 2:
            problems.append(f"{key}: fewer than two stations")
        names = station_names(section)
        if len(set(names)) != len(names):
            problems.append(f"{key}: a station is listed twice")
        for station in stations:
            if len(station) != 5 or not all(isinstance(part, str) and part for part in station):
                problems.append(f"{key}: a station is [code, N02's name, Japanese, Chinese, English]: {station}")
                continue
            code = station[0]
            # A shared station (Hanshin HS08 and HS09) keeps its code on
            # both lines. It must denote exactly the same station.
            if codes.setdefault((section["system"], code), station) != station:
                problems.append(f"{key}: the code {code} is given twice")
            if not station[4].isascii():
                problems.append(f"{key} {station[1]}: its English name is not plain letters")
        for end in ("start", "end"):
            portal = (section.get(end) or {}).get("portal")
            if portal and catalog is not None and portal not in portal_ids:
                problems.append(f"{key}: {portal} is not a portal of the game's")
        if section.get("closed") and (section.get("start") or section.get("end")):
            problems.append(f"{key}: a line round a ring has no ends")
        for real in section.get("realKm", []):
            if real["from"] not in names or real["to"] not in names or real["grade"] not in GRADES or real["km"] <= 0:
                problems.append(f"{key}: a length between two of its stations is out of shape")
    for line in lines["lines"]:
        every = [name for section in line["sections"] for name in station_names(section)]
        wave = line["firstWave"]
        if wave["from"] not in every or wave["to"] not in every:
            problems.append(f"{line['key']}: its first wave runs between two of its stations")
        service = line["service"]
        tiers = [tier["ja"] for tier in service["tiers"]]
        if len(set(tiers)) != len(tiers) or not tiers:
            problems.append(f"{line['key']}: its kinds of train are none or named twice")
        for tier in service["tiers"]:
            if tier["grade"] not in GRADES:
                problems.append(f"{line['key']} {tier['ja']}: no grade")
            stops = tier.get("stops")
            if stops is None and not tier.get("osmRelations") and not tier.get("passes"):
                problems.append(f"{line['key']} {tier['ja']}: neither its stops nor a relation to read them from")
            if isinstance(stops, list) and not set(stops) <= set(every):
                problems.append(f"{line['key']} {tier['ja']}: it calls at a station the line does not have")
            for name in tier.get("passes", []) + tier.get("between", []):
                if name not in every:
                    problems.append(f"{line['key']} {tier['ja']}: {name} is not on the line")
            for when in ("peak", "offpeak"):
                value = tier["tph"].get(when)
                if value is not None and not 0 <= value <= 30:
                    problems.append(f"{line['key']} {tier['ja']}: {value} trains an hour")
        if not any(tier.get("stops") == "all" for tier in service["tiers"]):
            problems.append(f"{line['key']}: no train calls at every station")
        for section in line["sections"]:
            headway = service["headwaySec"].get(section["lineID"])
            if headway is None:
                problems.append(f"{line['key']} {section['lineID']}: no headway")
                continue
            if headway["grade"] not in GRADES or not 90 <= headway["peak"] <= headway["offpeak"] <= 3600:
                problems.append(f"{line['key']} {section['lineID']}: its headways are out of shape")
        for name in ("firstTrain", "lastTrain"):
            value = service.get(name)
            if value is not None and (not re.fullmatch(r"[0-2]\d:[0-5]\d", value["time"]) or value["grade"] not in GRADES):
                problems.append(f"{line['key']}: its {name} is out of shape")
        for stock in line["rollingStock"]:
            model = stock["model"]
            if model["status"] not in MODEL_STATUS:
                problems.append(f"{line['key']} {stock['series']}: a model is shared or new")
            elif model["status"] == "shared":
                recipe = model.get("gameRecipe")
                if not recipe or not os.path.isfile(os.path.join(recipes, recipe)):
                    problems.append(f"{line['key']} {stock['series']}: the game has no {recipe}")
            elif model.get("gameRecipe") is not None or not model.get("standIn"):
                problems.append(f"{line['key']} {stock['series']}: a model to make names no recipe, and a stand-in")
            if not set(stock["tiers"]) <= set(tiers):
                problems.append(f"{line['key']} {stock['series']}: it runs as a kind of train the line does not have")
            if stock["capacity"] is not None and stock.get("capacityGrade") not in GRADES:
                problems.append(f"{line['key']} {stock['series']}: a capacity with no grade")
            if not 1 <= stock["cars"] <= 16:
                problems.append(f"{line['key']} {stock['series']}: {stock['cars']} cars")
        for source in line["sources"]:
            if not source["url"].startswith("https://") or source["kind"] not in ("official", "wiki", "press"):
                problems.append(f"{line['key']}: a source is out of shape")
    return problems


# MARK: - The region and its packs

def check_region(region, catalog, names, lines=None):
    problems = []
    if region.get("regionID") != REGION or REGION not in names.values():
        problems.append("the region is jp-kansai, one of the game's")
    extent = region["extent"]
    if not (extent["south"] < extent["north"] and extent["west"] < extent["east"]):
        problems.append("the box is not the right way up")
    touching = portals_touching(REGION, catalog)
    listed = [p["id"] for p in region["portals"]]
    if listed != [p["id"] for p in touching]:
        problems.append("the region's portals are the game's, in the game's order")
    margin = region["portalMarginDegrees"]
    by_id = {p["id"]: p for p in catalog}
    for entry in region["portals"]:
        portal = by_id.get(entry["id"])
        if portal is None:
            continue
        across = portal["toRegion"] if portal["fromRegion"] == REGION else portal["fromRegion"]
        if entry["neighbour"] != across:
            problems.append(f"{entry['id']}: it leads to {across}")
        if not kg.inside(extent, portal_point(portal), margin):
            problems.append(f"{entry['id']}: it is not {margin}° or more inside the box")
        if entry["wave"] not in ("first", "later"):
            problems.append(f"{entry['id']}: a wave is first or later")
        line = entry.get("line")
        if entry["wave"] == "first" and not line:
            problems.append(f"{entry['id']}: a portal of the first wave has its line")
        if line:
            if line["system"] not in portal["systemIDs"]:
                problems.append(f"{entry['id']}: {line['system']} does not run through it")
            if lines is not None:
                found = [s for _, s in sections(lines) if (s["system"], s["lineID"]) == (line["system"], line["lineID"])]
                ends = [(s.get("start") or {}).get("portal") for s in found] + [(s.get("end") or {}).get("portal") for s in found]
                if entry["id"] not in ends:
                    problems.append(f"{entry['id']}: no line of the first wave ends at it")
                elif entry.get("station") not in station_names(found[0]):
                    problems.append(f"{entry['id']}: {entry.get('station')} is not a station of its line")
    starts = region["starts"]
    if not starts:
        problems.append("the region has nowhere to begin")
    for start in starts:
        if not kg.inside(extent, (start["longitude"], start["latitude"])):
            problems.append(f"{start['english']}: it begins outside the box")
    ruled = {ruling["id"] for ruling in region["boundaryRulings"]}
    if ruled != {"mishima", "tsuruga"}:
        problems.append("decision 1245's two questions, Mishima and Tsuruga, are each answered once")
    return problems


def pack_header(region, packs, catalog, names):
    """The first fields of the `pack.json` the map's pack will have: the
    fields the game's packs have (`MapPack.Manifest`, decision 991's
    `parts`) and decision 1245's two."""
    return {
        "id": packs["base"]["folder"],
        "system": packs["system"],
        "decision": 1257,
        "english": packs["english"],
        "chinese": packs["chinese"],
        "extent": dict(region["extent"]),
        "starts": [dict(start) for start in region["starts"]],
        "parts": {part["folder"]: part["prefecture"] for part in packs["parts"]},
        "borderPortals": portals_touching(REGION, catalog),
        "connectedRegionIDs": neighbours(REGION, catalog, names),
    }


def check_packs(packs, region, lines=None, fukuoka_pack=FUKUOKA_PACK):
    problems = []
    base = packs["base"]
    folder = base["folder"]
    if not re.fullmatch(r"[a-z]+", folder):
        problems.append("the base pack's folder is lower-case letters")
    if base["assetPackID"] != f"mappack-{folder}":
        problems.append("an asset pack is mappack-<folder> (decision 1229)")
    folders = [part["folder"] for part in packs["parts"]]
    prefectures = [base["prefecture"]] + [part["prefecture"] for part in packs["parts"]]
    if len(set(folders)) != len(folders) or len(set(prefectures)) != len(prefectures):
        problems.append("a part or a prefecture is listed twice")
    extent = region["extent"]
    starts = region["starts"]
    if base.get("start") != 0:
        problems.append("the base pack's start is the first")
    for part in packs["parts"]:
        name = part["folder"]
        if not name.startswith(folder + "-") or not re.fullmatch(r"[a-z]+-[a-z]+", name):
            problems.append(f"{name}: a part is <base>-<prefecture>")
        if part["assetPackID"] != f"mappack-{name}":
            problems.append(f"{name}: an asset pack is mappack-<folder>")
        if not isinstance(part.get("start"), int) or not 0 < part["start"] < len(starts):
            problems.append(f"{name}: it has no start of its own")
        box = part.get("box")
        if not box or not (extent["south"] <= box["south"] < box["north"] <= extent["north"]
                           and extent["west"] <= box["west"] < box["east"] <= extent["east"]):
            problems.append(f"{name}: its box is not inside the map's")
        elif isinstance(part.get("start"), int) and 0 <= part["start"] < len(starts):
            start = starts[part["start"]]
            if not kg.inside(box, (start["longitude"], start["latitude"])):
                problems.append(f"{name}: {start['english']} is not in its prefecture's box")
    used = [base.get("start")] + [part.get("start") for part in packs["parts"]]
    if sorted(used, key=str) != sorted(range(len(starts)), key=str):
        problems.append("each start is one pack's")
    if set(packs["partFiles"]) & set(packs["sharedFiles"]):
        problems.append("a file is either cut along the prefectures or whole in the base pack")
    if lines is not None:
        systems = sorted({section["system"] for _, section in sections(lines)})
        if packs["system"] not in systems:
            problems.append("the pack's own system is one of its lines'")
        missing = [f"{s}.json" for s in systems if f"{s}.json" not in packs["sharedFiles"]]
        if missing:
            problems.append(f"the base pack does not hold {', '.join(missing)}")
    if os.path.isfile(fukuoka_pack):
        with open(fukuoka_pack, encoding="utf-8") as f:
            fukuoka = json.load(f)
        # Decision 1229: what a part of Japan's map holds, as Kyushu's do.
        cut = sorted({name.split("/", 1)[1] for name in fukuoka["files"] if "/" in name})
        if sorted(packs["partFiles"]) != cut:
            problems.append(f"a part holds {cut}, as Kyushu's parts do")
    return problems


def check_pack_header(header, names, fukuoka_pack=FUKUOKA_PACK):
    problems = []
    if os.path.isfile(fukuoka_pack):
        with open(fukuoka_pack, encoding="utf-8") as f:
            known = set(json.load(f)) | set(REGION_LINK_FIELDS)
        extra = sorted(set(header) - known)
        if extra:
            problems.append(f"the game's packs have no {', '.join(extra)}")
    for key in ("id", "system", "decision", "english", "chinese", "extent", "starts", "parts") + REGION_LINK_FIELDS:
        if key not in header:
            problems.append(f"the pack has no {key}")
    if problems:
        return problems
    if set(header["extent"]) != {"north", "south", "west", "east"}:
        problems.append("an extent is north, south, west and east")
    for start in header["starts"]:
        if set(start) != {"name", "english", "latitude", "longitude"}:
            problems.append("a start is name, english, latitude and longitude")
    for portal in header["borderPortals"]:
        problems += check_portal_json(portal, names)
        if REGION not in (portal.get("fromRegion"), portal.get("toRegion")):
            problems.append(f"{portal.get('id')}: it does not touch the region")
    across = {p["toRegion"] if p["fromRegion"] == REGION else p["fromRegion"] for p in header["borderPortals"]
              if "fromRegion" in p and "toRegion" in p}
    if set(header["connectedRegionIDs"]) != across or not set(header["connectedRegionIDs"]) <= set(names.values()):
        problems.append("the regions next to it are those across its portals")
    return problems


# MARK: - The staged lines

def staged_systems(lines):
    """{system: [section, ...]} in the lines' order."""
    out = {}
    for _, section in sections(lines):
        out.setdefault(section["system"], []).append(section)
    return out


def run_seconds(km, run):
    """Seconds between two stations `km` apart, without the dwell, as
    `tools/fukuoka-map/build_sanyo_shinkansen.py` works them out: up to
    the top speed and down again at `rate` m/s², and the timetable's
    slack."""
    top = run["topSpeedKmh"] / 3.6
    d = km * 1000
    reach = top ** 2 / run["rate"]
    seconds = d / top + top / run["rate"] if d >= reach else 2 * math.sqrt(d / run["rate"])
    return int(round(seconds * run["slack"]))


def check_staged(lines, region, staged=STAGED):
    """The staged files of each system: the stations of the specification
    in order, on the line, in the box, at growing distances, the lengths
    near the lines' own, and the files of one system agreeing with each
    other."""
    problems = []
    extent = region["extent"]
    by_key = {line["key"]: line for line in lines["lines"]}
    line_of = {(s["system"], s["lineID"]): line for line, s in sections(lines)}
    for system, wanted in staged_systems(lines).items():
        folder = os.path.join(staged, system)
        try:
            doc = load(f"{system}.json", folder)
            tracks = load("track_lines.geojson", folder)
            points = load("track_stations.geojson", folder)
            names = load("station_names.json", folder)
            structures = load("rail_structures.json", folder)
        except (OSError, ValueError) as error:
            problems.append(f"{system}: {error}")
            continue
        if doc.get("system") != system.upper():
            problems.append(f"{system}: its file names another system")
        if [line["id"] for line in doc["lines"]] != [s["lineID"] for s in wanted]:
            problems.append(f"{system}: its lines are not the specification's")
            continue
        shapes = {f["properties"]["id"]: f["geometry"]["coordinates"] for f in tracks["features"]}
        for section, line in zip(wanted, doc["lines"]):
            key = f"{system} {line['id']}"
            spec = line_of[(system, section["lineID"])]
            stations = line["stations"]
            closed = bool(section.get("closed"))
            if [s["name"] for s in stations] != [s[3] for s in section["stations"]]:
                problems.append(f"{key}: its stations are not the specification's, in order")
                continue
            if line["name"] != section["zh"] or line["color"].upper() != section["colour"].upper():
                problems.append(f"{key}: its name or colour is not the specification's")
            for field, value in section["track"].items():
                if line.get(field) != value:
                    problems.append(f"{key}: its {field} is not the specification's")
            headway = spec["service"]["headwaySec"][section["lineID"]]
            if (line["peakHeadwaySec"], line["offpeakHeadwaySec"]) != (headway["peak"], headway["offpeak"]):
                problems.append(f"{key}: its headways are not the specification's")
            if line["headway_estimated"] != (headway["grade"] != "official"):
                problems.append(f"{key}: a headway is estimated unless the operator's own")
            shape = [(p[1], p[0]) for p in line["shape"]]
            if shapes.get(line["id"]) != [[x, y] for x, y in shape]:
                problems.append(f"{key}: track_lines.geojson has another line")
            reach = kg.along(shape)
            ds = [s["d"] for s in stations]
            if ds[0] != 0 or any(b <= a for a, b in zip(ds, ds[1:])):
                problems.append(f"{key}: its stations' distances do not grow from 0")
            # A ring (as Kaohsiung's Circular Light Rail, decision 535): its
            # stations once each, its shape closed, `loopLen` the way round.
            if closed != bool(line.get("loop")):
                problems.append(f"{key}: a ring says so, and only a ring")
            ends = ds + [line["loopLen"]] if closed and "loopLen" in line else ds
            if abs(reach[-1] / 1000 - ends[-1]) > 0.001:
                problems.append(f"{key}: the line is {reach[-1] / 1000:.3f} km long and ends at {ends[-1]} km")
            for station in stations:
                at = (station["lon"], station["lat"])
                if not kg.inside(extent, at):
                    problems.append(f"{key} {station['name']}: off the map")
                found = kg.project(shape, at)
                if found["offset"] > 0.5:
                    problems.append(f"{key} {station['name']}: {found['offset']:.1f} m off its line")
            if not all(kg.inside(extent, p) for p in shape):
                problems.append(f"{key}: the line leaves the map")
            if closed and shape[0] != shape[-1]:
                problems.append(f"{key}: a ring ends where it began")
            if any(b - a < SHORTEST_STRETCH_KM for a, b in zip(ends, ends[1:])):
                problems.append(f"{key}: two of its stations are less than {SHORTEST_STRETCH_KM} km apart")
            if len(line["segs"]) != len(ends) - 1 or len(line["dwellSec"]) != len(stations):
                problems.append(f"{key}: a run for each stretch and a dwell for each station")
            else:
                runs = [run_seconds(b - a, section["run"]) for a, b in zip(ends, ends[1:])]
                if [seg["run"] for seg in line["segs"]] != runs:
                    problems.append(f"{key}: its running times are not worked out from its distances")
            d_of = {s["name"]: s["d"] for s in stations}
            zh = {s[1]: s[3] for s in section["stations"]}
            for real in section.get("realKm", []):
                a, b = d_of[zh[real["from"]]], d_of[zh[real["to"]]]
                measured = ends[-1] if real["from"] == real["to"] else abs(b - a)
                if abs(measured - real["km"]) > real["km"] * KM_TOLERANCE:
                    problems.append(f"{key}: {real['from']} to {real['to']} measures {measured:.2f} km, the line's own is {real['km']}")
            listed = [f["properties"] for f in points["features"] if f["properties"]["lineId"] == line["id"]]
            if [p["code"] for p in listed] != [s[0] for s in section["stations"]]:
                problems.append(f"{key}: track_stations.geojson's codes are not the specification's")
            table = names["systems"].get(system, {})
            for code, n02, ja, chinese, english in section["stations"]:
                if table.get(chinese) != {"en": english, "ja": ja}:
                    problems.append(f"{key} {chinese}: station_names.json has other names")
            for structure in structures["structures"]:
                if structure["line"] == line["id"]:
                    if structure["kind"] not in ("tunnel", "bridge") or structure["system"] != system:
                        problems.append(f"{key}: a structure is a tunnel or a bridge of its system")
                    elif max(kg.project(shape, tuple(p))["offset"] for p in structure["points"]) > 25:
                        problems.append(f"{key}: way {structure['way']} is not on the line")
    return problems


def measured(lines, staged=STAGED):
    """What each staged line measures, for `kansai_sources.json`: its
    stations' distances, its length against the line's own, how much of
    it is in tunnels and on bridges, and how long a train that calls
    everywhere takes end to end."""
    out = []
    for system, wanted in staged_systems(lines).items():
        folder = os.path.join(staged, system)
        doc = load(f"{system}.json", folder)
        structures = load("rail_structures.json", folder)["structures"]
        for section, line in zip(wanted, doc["lines"]):
            stations = line["stations"]
            closed = bool(section.get("closed"))
            km = line["loopLen"] if closed else stations[-1]["d"]
            by_kind = {"tunnel": 0.0, "bridge": 0.0}
            for structure in structures:
                if structure["line"] == line["id"]:
                    by_kind[structure["kind"]] += kg.length([tuple(p) for p in structure["points"]]) / 1000
            d_of = {n02: station["d"] for (_, n02, *_), station in zip(section["stations"], stations)}
            real = [{"from": r["from"], "to": r["to"], "realKm": r["km"],
                     "measuredKm": round(km if r["from"] == r["to"] else abs(d_of[r["to"]] - d_of[r["from"]]), 4)}
                    for r in section.get("realKm", [])]
            ds = [s["d"] for s in stations] + ([km] if closed else [])
            out.append({
                "system": system, "id": line["id"], "osmRelations": section["osm"]["relations"],
                "stations": len(stations), "km": km, "points": len(line["shape"]),
                "stationKm": {s["name"]: s["d"] for s in stations}, "againstReal": real,
                "tunnelKm": round(by_kind["tunnel"], 2), "viaductKm": round(by_kind["bridge"], 2),
                "groundKm": round(km - by_kind["tunnel"] - by_kind["bridge"], 2),
                "endToEndSec": sum(run_seconds(b - a, section["run"]) for a, b in zip(ds, ds[1:]))
                               + section["run"]["dwellSec"] * (len(ds) - 2),
            })
    return out


def staged_files(staged=STAGED):
    """{name: bytes} of every staged file, for `kansai_sources.json`."""
    out = {}
    for folder, _, names in sorted(os.walk(staged)):
        for name in sorted(names):
            path = os.path.join(folder, name)
            out[os.path.relpath(path, staged).replace(os.sep, "/")] = os.path.getsize(path)
    return out


def check_sources(lines, sources, staged=STAGED):
    """`kansai_sources.json` says what the staged files are: their sizes,
    what each line measures, and each portal's approach."""
    problems = []
    if sources.get("files") != staged_files(staged):
        problems.append("kansai_sources.json's files are not the staged files and their sizes")
    try:
        if sources.get("lines") != measured(lines, staged):
            problems.append("kansai_sources.json's lines are not what the staged lines measure")
        stored = {a["portal"]: a for a in load("portal_approaches.json", staged)["approaches"]}
    except (OSError, ValueError, KeyError) as error:
        return problems + [f"the staged lines: {error}"]
    for approach in sources.get("approaches", []):
        whole = stored.get(approach["portal"], {})
        if any(whole.get(key) != value for key, value in approach.items()):
            problems.append(f"kansai_sources.json's {approach['portal']} is not the staged approach")
    if len(sources.get("approaches", [])) != len(stored):
        problems.append("kansai_sources.json lists each staged approach")
    overrides = sources.get("systemInputs", {})
    for batch in [sources, *overrides.values()]:
        for name, source in batch.get("inputs", {}).items():
            if not re.fullmatch(r"[0-9a-f]{64}", source.get("sha256", "")) or not source.get("licence"):
                problems.append(f"kansai_sources.json's {name} has no sha256 or no licence")
    for system in staged_systems(lines):
        batch = overrides.get(system, sources)
        try:
            osm = load("track_lines.geojson", os.path.join(staged, system))["osm"]
            if (batch.get("newestTrackEdit") != osm["newestTrackEdit"]
                    or not set(osm["extract"].split(", ")) <= set(batch.get("inputs", {}))):
                problems.append(f"{system}: staged track and source record disagree on OpenStreetMap inputs")
        except (OSError, ValueError, KeyError) as error:
            problems.append(f"{system}: {error}")
    return problems


def check_shared_stations(lines, staged=STAGED):
    """A station two of the first wave's Shinkansen sections share is one
    place: the Sanyo's last and the Tokaido's first, Shin-Osaka."""
    problems = []
    for line in lines["lines"]:
        placed = {}
        for section in line["sections"]:
            try:
                doc = load(f"{section['system']}.json", os.path.join(staged, section["system"]))
            except (OSError, ValueError):
                continue
            stored = next(l for l in doc["lines"] if l["id"] == section["lineID"])
            for station in stored["stations"]:
                placed.setdefault(station["name"], []).append((section["lineID"], (station["lon"], station["lat"])))
        for name, places in placed.items():
            for (a, at), (b, bt) in zip(places, places[1:]):
                if a != b and kg.metres(at, bt) > SHARED_STATION_M:
                    problems.append(f"{line['key']} {name}: {a}'s and {b}'s are {kg.metres(at, bt):.0f} m apart")
    return problems


def check_approaches(lines, region, catalog, staged=STAGED):
    """Each portal of the first wave: the track from the line's last
    station to the portal ends at the portal, running the portal's way,
    in the tunnel the portal names, inside the map; and it begins where
    the line ends."""
    problems = []
    try:
        approaches = {a["portal"]: a for a in load("portal_approaches.json", staged)["approaches"]}
    except (OSError, ValueError) as error:
        return [f"portal_approaches.json: {error}"]
    by_id = {p["id"]: p for p in catalog}
    wanted = [entry for entry in region["portals"] if entry["wave"] == "first"]
    if sorted(approaches) != sorted(entry["id"] for entry in wanted):
        problems.append("an approach for each portal of the first wave, and no other")
    for entry in wanted:
        approach, portal = approaches.get(entry["id"]), by_id[entry["id"]]
        if approach is None:
            continue
        name = entry["id"]
        points = [tuple(p) for p in approach["points"]]
        if (approach["system"], approach["line"]) != (entry["line"]["system"], entry["line"]["lineID"]):
            problems.append(f"{name}: its approach is another line's")
            continue
        outward = approach["end"] == "end"
        portal_end, station_end = (points[-1], points[0]) if outward else (points[0], points[-1])
        off = kg.metres(portal_end, portal_point(portal))
        if off > PORTAL_REACH_M:
            problems.append(f"{name}: the approach ends {off:.1f} m from the portal")
        total = kg.length(points)
        # The line runs out of the region at an `end` and into it at a
        # `start`: either way the heading along the points at the portal
        # is the portal's own leaving the region, or its reverse.
        heading = kg.heading_at(points, total if outward else 0.0)
        leaving = heading_leaving(portal, REGION)
        wanted_heading = leaving if outward else (leaving + 180) % 360
        if kg.turn(heading, wanted_heading) > PORTAL_TURN:
            problems.append(f"{name}: the line runs {heading:.0f}° there, the portal {wanted_heading}°")
        if abs(total / 1000 - approach["km"]) > 0.001:
            problems.append(f"{name}: its approach is {total / 1000:.3f} km long, not {approach['km']}")
        if not all(kg.inside(region["extent"], p) for p in points):
            problems.append(f"{name}: its approach leaves the map")
        try:
            doc = load(f"{approach['system']}.json", os.path.join(staged, approach["system"]))
            stored = next(l for l in doc["lines"] if l["id"] == approach["line"])
        except (OSError, ValueError, StopIteration):
            problems.append(f"{name}: its line is not staged")
            continue
        station = stored["stations"][-1 if outward else 0]
        if (station["lon"], station["lat"]) != station_end or approach["station"] != station["name"]:
            problems.append(f"{name}: its approach does not begin at {station['name']}, the line's end")
        in_tunnel = approach.get("tunnelAtPortal")
        if portal.get("tunnelSectionID") and not in_tunnel:
            problems.append(f"{name}: the portal names a tunnel and the track there is in the open")
        if in_tunnel:
            covering = [s for s in approach["structures"] if s["kind"] == "tunnel"
                        and min(kg.metres(tuple(p), portal_end) for p in s["points"]) <= PORTAL_REACH_M]
            if not covering:
                problems.append(f"{name}: none of its tunnels reaches the portal")
        if approach["maxSpeedKmh"] is not None and approach["maxSpeedKmh"] != portal["handoverSpeedLimitKmh"]:
            problems.append(f"{name}: the track's limit there is {approach['maxSpeedKmh']} km/h, the portal's {portal['handoverSpeedLimitKmh']}")
    return problems


def check_patterns(lines, staged=STAGED):
    """Each kind of train's calls: stations of its line, in the line's
    order, its two ends among them, and a train that calls everywhere
    calling everywhere."""
    problems = []
    try:
        patterns = load("service_patterns.json", staged)["lines"]
    except (OSError, ValueError) as error:
        return [f"service_patterns.json: {error}"]
    for line in lines["lines"]:
        # A station two sections share is one call, under the first's code.
        zh = {}
        for section in line["sections"]:
            for station in section["stations"]:
                zh.setdefault(station[1], station[0])
        order = {code: n for n, code in enumerate(zh.values())}
        stored = patterns.get(line["key"])
        if stored is None or [t["ja"] for t in stored["tiers"]] != [t["ja"] for t in line["service"]["tiers"]]:
            problems.append(f"{line['key']}: its kinds of train are not the specification's")
            continue
        for tier, spec in zip(stored["tiers"], line["service"]["tiers"]):
            name = f"{line['key']} {tier['ja']}"
            calls = tier["calls"]
            if not set(calls) <= set(order):
                problems.append(f"{name}: it calls at a station the line does not have")
                continue
            if [order[c] for c in calls] != sorted({order[c] for c in calls}):
                problems.append(f"{name}: its calls are not in the line's order, each once")
            if len(calls) < 2:
                problems.append(f"{name}: fewer than two calls")
            if spec.get("stops") == "all" and not spec.get("between") and len(calls) != len(order):
                problems.append(f"{name}: it calls at every station")
            if isinstance(spec.get("stops"), list):
                if set(calls) != {zh[n] for n in spec["stops"]}:
                    problems.append(f"{name}: its calls are not the specification's")
    return problems


# MARK: - The pack

PACK = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks", "kansai")


# Decision 1280: every ground file — including all six packs' `road_levels.dat`
# — is now bundled and required whenever the ground is present.
LATER_GROUND: set[str] = set()


# Decision 1262: the lines the pack sells (the ones `metro_runs.json`
# holds), in `kansai_lines.json`'s order. The others are in the pack and
# held back, `extract_kansai_runs.HELD_BACK` and `LEFT_OUT` say why.
# Decision 1273: the Midosuji Line with them.
# Decision 1300: the Osaka Loop Line with its Morinomiya depot.
# Decision 1301: the Sanyo and Tokaido Shinkansen with Shin-Osaka through
# running and their Torikai Depot and Shin-Osaka Sidings.
# Decision 1303: the JR Hanwa Line, Kansai Airport Line, and Limited
# Express Haruka with Hineno Depot.
ON_SALE = [
    "sanyoshinkansen:SYK",
    "tokaidoshinkansen:TK",
    "jrwest:A",
    "jrwest:O",
    "osakametro:M",
    "hankyu:HK",
    "jrwest:R",
    "jrwest:S",
    "jrwest:HRK",
    "hanshin:HS",
    "hanshin:HSN",
    "kintetsu:A",
    "keihan:KH",
    "keihan:KHN",
    "nankai:NK",
    "nankai:NKA",
]


def check_pack(pack=PACK, staged=STAGED):
    """Decision 1262: the map pack the game reads against `kansai_packs.json`
    and `staged/`: its `pack.json` begins as `staged/pack_header.json`
    does and lists what the folder and its parts' folders hold, no file
    more or less, with each file's size; the base pack's files are
    `sharedFiles`' and `partFiles`' and a part's `partFiles`'; the
    railways' files are all there, the ground's either all or none (a pack
    made before `build_kansai_ground.py` has run has the railways only;
    `LATER_GROUND` is now empty since decision 1280, so every ground file,
    including `place_names.json` and all six packs' `road_levels.dat`, is
    required whenever ground files are present);
    each system's file is the staged one, and the lines `metro_runs.json`
    holds are lines of the systems' files, the ones on sale (`ON_SALE`)."""
    problems = []
    packs = load("kansai_packs.json")
    try:
        with open(os.path.join(pack, "pack.json"), encoding="utf-8") as f:
            manifest = json.load(f)
        header = load("pack_header.json", staged)
    except (OSError, ValueError) as error:
        return [f"pack.json: {error}"]
    for key, value in header.items():
        if key != "decision" and manifest.get(key) != value:
            problems.append(f"pack.json: its {key} is not staged/pack_header.json's")
    if manifest.get("id") != packs["base"]["folder"] or os.path.basename(os.path.normpath(pack)) != packs["base"]["folder"]:
        problems.append("the pack's folder and id are the base pack's folder")
    listed = manifest.get("files", {})
    held = {name for name in os.listdir(pack) if name != "pack.json" and not name.startswith(".")}
    beside = os.path.dirname(os.path.abspath(pack))
    part_folders = [part["folder"] for part in packs["parts"]]
    for folder in part_folders:
        if os.path.isdir(os.path.join(beside, folder)):
            held |= {f"{folder}/{name}" for name in os.listdir(os.path.join(beside, folder)) if not name.startswith(".")}
    if set(listed) != held:
        problems.append(f"pack.json lists {sorted(set(listed) - held)} it does not hold and leaves out {sorted(held - set(listed))}")
    total = 0
    for name in sorted(set(listed) & held):
        path = os.path.join(beside, name) if "/" in name else os.path.join(pack, name)
        size = os.path.getsize(path)
        total += size
        if listed[name].get("bytes") != size:
            problems.append(f"pack.json: {name} is {size} bytes")
        if not listed[name].get("sources"):
            problems.append(f"pack.json: {name} has no source")
        used = set(listed[name].get("sources", {}).values())
        unknown = sorted(used - set(manifest.get("licences", {})) - {"this project"})
        if unknown:
            problems.append(f"pack.json: {name} names {', '.join(unknown)}, which its licences do not")
    if manifest.get("bytes") != total and set(listed) == held:
        problems.append(f"pack.json: its files are {total} bytes")
    allowed = set(packs["sharedFiles"]) | set(packs["partFiles"])
    own = {name for name in listed if "/" not in name} | {"pack.json"}
    if not own <= allowed:
        problems.append(f"the base pack holds {sorted(own - allowed)}, which kansai_packs.json does not list")
    for name in listed:
        if "/" in name:
            folder, file = name.split("/", 1)
            if folder not in part_folders or file not in packs["partFiles"]:
                problems.append(f"{name}: not a part's file")
    systems = sorted({name[:-len("_times.json")] for name in packs["sharedFiles"] if name.endswith("_times.json")})
    railway = {"pack.json", "track_lines.geojson", "track_stations.geojson", "rail_structures.json", "station_names.json", "metro_runs.json"}
    railway |= {f"{s}.json" for s in systems} | {f"{s}_times.json" for s in systems}
    missing = sorted(railway - own)
    if missing:
        problems.append(f"the pack has no {', '.join(missing)}")
    ground = allowed - railway
    there = {name for name in ground if name in own}
    for folder in part_folders:
        there |= {f"{folder}/{name}" for name in packs["partFiles"] if f"{folder}/{name}" in listed}
    everything = ground | {f"{folder}/{name}" for folder in part_folders for name in packs["partFiles"]}
    # Decision 1297: with `LATER_GROUND` empty (decision 1280), every pack's
    # `road_levels.dat` is required whenever ground files are present;
    # `build_kansai_road_levels.write_part_outputs` refuses empty-road parts
    # rather than dropping a prefecture's `road_levels.dat`.
    needed = {name for name in everything if os.path.basename(name) not in LATER_GROUND}
    if there and not needed <= there:
        problems.append(f"the ground is there in part: no {', '.join(sorted(needed - there))}")
    lines_of = {}
    for system in systems:
        try:
            with open(os.path.join(pack, f"{system}.json"), encoding="utf-8") as f:
                doc = json.load(f)
            with open(os.path.join(pack, f"{system}_times.json"), encoding="utf-8") as f:
                times = json.load(f)
        except (OSError, ValueError) as error:
            problems.append(f"{system}: {error}")
            continue
        if doc != load(f"{system}.json", os.path.join(staged, system)):
            problems.append(f"{system}.json is not the staged one (run extract_kansai_runs.py)")
        lines_of[system] = {line["id"]: line for line in doc["lines"]}
        if set(times.get("lines", {})) != set(lines_of[system]):
            problems.append(f"{system}_times.json: its lines are not {system}.json's")
        for line_id, table in times.get("lines", {}).items():
            count = len(lines_of[system].get(line_id, {}).get("stations", []))
            for trip in table["sets"]["每日"]:
                calls = trip[0::2]
                if len(trip) < 4 or any(not 0 <= index < count for index in calls) or trip[1::2] != sorted(trip[1::2]):
                    problems.append(f"{system}_times.json: a trip of {line_id} is out of shape")
                    break
    try:
        with open(os.path.join(pack, "metro_runs.json"), encoding="utf-8") as f:
            runs = json.load(f)["lines"]
    except (OSError, ValueError) as error:
        return problems + [f"metro_runs.json: {error}"]
    for line in runs:
        system, _, line_id = line["id"].partition(":")
        stored = lines_of.get(system, {}).get(line_id)
        if stored is None:
            problems.append(f"metro_runs.json: {line['id']} is no line of the pack")
        elif line["stops"] != [s["name"] for s in stored["stations"]]:
            problems.append(f"metro_runs.json: {line['id']}'s stops are not the line's stations")
        elif not line["runs"]:
            problems.append(f"metro_runs.json: {line['id']} has no runs")
    if [line["id"] for line in runs] != ON_SALE:
        problems.append(f"metro_runs.json: on sale are {ON_SALE}, and it holds {[line['id'] for line in runs]}")
    # Decision 1273: the runs of the lines held back, beside this tool
    # for the tests that buy them: lines of the pack, none on sale.
    held_path = os.path.join(HERE, "held_runs.json")
    if os.path.exists(held_path):
        with open(held_path, encoding="utf-8") as f:
            held_lines = json.load(f).get("lines", [])
        for line in held_lines:
            system, _, line_id = line["id"].partition(":")
            if line["id"] in ON_SALE:
                problems.append(f"held_runs.json: {line['id']} is on sale")
            elif lines_of.get(system, {}).get(line_id) is None:
                problems.append(f"held_runs.json: {line['id']} is no line of the pack")
    return problems


def check_all():
    names = region_ids()
    catalog = portal_catalog()
    lines, region, packs = load("kansai_lines.json"), load("kansai_region.json"), load("kansai_packs.json")
    problems = check_lines(lines, catalog) + check_region(region, catalog, names, lines) + check_packs(packs, region, lines)
    for portal in catalog:
        problems += check_portal_json(portal, names)
    header = pack_header(region, packs, catalog, names)
    problems += check_pack_header(header, names)
    try:
        if load("pack_header.json", STAGED) != header:
            problems.append("staged/pack_header.json is not what the region and its packs make (run kansai_contracts.py header)")
    except (OSError, ValueError) as error:
        problems.append(f"pack_header.json: {error}")
    problems += check_staged(lines, region) + check_shared_stations(lines) + check_approaches(lines, region, catalog)
    problems += check_patterns(lines)
    try:
        problems += check_sources(lines, load("kansai_sources.json"))
    except (OSError, ValueError) as error:
        problems.append(f"kansai_sources.json: {error}")
    # Decision 1262: the pack, once extract_kansai_runs.py has made it.
    if os.path.isdir(PACK):
        problems += check_pack()
    return problems


def write_header():
    names, catalog = region_ids(), portal_catalog()
    header = pack_header(load("kansai_region.json"), load("kansai_packs.json"), catalog, names)
    os.makedirs(STAGED, exist_ok=True)
    with open(os.path.join(STAGED, "pack_header.json"), "w", encoding="utf-8") as f:
        json.dump(header, f, ensure_ascii=False, indent=2)
        f.write("\n")
    return header


if __name__ == "__main__":
    if sys.argv[1:2] == ["header"]:
        print(json.dumps(write_header(), ensure_ascii=False, indent=2))
        sys.exit(0)
    found = check_all()
    for problem in found:
        print(problem)
    print(f"{len(found)} problem(s)" if found else "The Kansai map's files agree.")
    sys.exit(1 if found else 0)
