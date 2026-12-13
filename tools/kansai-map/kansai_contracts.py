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
from collections import Counter, defaultdict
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
    for folder, subdirs, names in os.walk(staged):
        # Decision 1431 has its own manifest. Prune only the sibling stage,
        # including when the production stage is copied for an offline check.
        if folder == os.fspath(staged) and "wave3a" in subdirs:
            subdirs.remove("wave3a")
        subdirs.sort()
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


# MARK: - Decision 1358: JR Kyoto/Kobe Line quad-track core station table (B1)

QUAD_TRACK_ORDERS = {
    "directional_outer": ["ED", "LD", "LU", "EU"],
    "directional_inner": ["LD", "ED", "EU", "LU"],
    "by_line_left_e": ["ED", "EU", "LD", "LU"],
    "by_line_left_l": ["LD", "LU", "ED", "EU"],
}

QUAD_STANDARD_SECTIONS = {
    "Q-L": {
        "swiftSection": "through",
        "offsetsM": [-10.0, -5.0, 0.0, 5.0],
        "spacingsM": [5.0, 5.0, 5.0],
        "outerSpanM": 15.0,
        "baseDeckWidthM": 20.0,
        "islands": 0,
    },
    "Q-I": {
        "swiftSection": "singleIsland",
        "offsetsM": [-13.0, -8.0, 3.0, 8.0],
        "spacingsM": [5.0, 11.0, 5.0],
        "outerSpanM": 21.0,
        "baseDeckWidthM": 26.0,
        "islands": 1,
    },
    "Q-II": {
        "swiftSection": "twinIslands",
        "offsetsM": [-16.0, -5.0, 0.0, 11.0],
        "spacingsM": [11.0, 5.0, 11.0],
        "outerSpanM": 27.0,
        "baseDeckWidthM": 32.0,
        "islands": 2,
    },
    "Q-III": {
        "swiftSection": "tripleIslands",
        "offsetsM": [-19.0, -8.0, 3.0, 14.0],
        "spacingsM": [11.0, 11.0, 11.0],
        "outerSpanM": 33.0,
        "baseDeckWidthM": 38.0,
        "islands": 3,
    },
}

QUAD_STATION_SECTIONS = {"Q-I", "Q-II", "Q-III", "Q-X"}
QUAD_TRACK_KINDS = {"main", "stopping_branch", "passing_loop", "turnback", "depot_lead", "crossover"}
QUAD_BOARD_RULES = {"open", "closed", "peak_only", "unverified"}
QUAD_EXPRESS_FACE_STATUSES = {
    "open",
    "closed",
    "none",
    "peak_only",
    "fixed_fence",
    "permanently_closed",
    "unverified",
    "branch_stopping_tracks",
    "asymmetric_up_partial_closed",
}
QUAD_CORRIDOR_GROUPS = {
    "kyoto-takatsuki": 7,
    "takatsuki-shinosaka": 8,
    "shinosaka-osaka": 1,
    "osaka-amagasaki": 2,
    "amagasaki-ashiya": 5,
    "ashiya-sannomiya": 7,
    "sannomiya-kobe": 2,
}

QUAD_JRWEST_A_SPECIAL_RAPID = [
    "JR-A31", "JR-A38", "JR-A46", "JR-A47",
    "JR-A49", "JR-A54", "JR-A61", "JR-A63",
]
QUAD_JRWEST_A_DAYTIME_RAPID = [
    "JR-A31", "JR-A32", "JR-A33", "JR-A34", "JR-A35", "JR-A36", "JR-A37", "JR-A38",
    "JR-A41", "JR-A46", "JR-A47", "JR-A49", "JR-A52", "JR-A54", "JR-A57", "JR-A58",
    "JR-A61", "JR-A62", "JR-A63",
]
QUAD_JRWEST_A_MORNING_RAPID = [
    "JR-A31", "JR-A35", "JR-A38", "JR-A41", "JR-A46", "JR-A47", "JR-A49",
    "JR-A52", "JR-A54", "JR-A57", "JR-A58", "JR-A61", "JR-A62", "JR-A63",
]
QUAD_JRWEST_A_PEAK_ONLY_OUTER = ["JR-A41", "JR-A52", "JR-A58"]


def validate_quad_jrwest_a(quad, lines=None, staged=STAGED):
    """Validate `quad_jrwest_a.json` (decision 1358, Phase 2B B1): the 33-station,
    32-section JR Kyoto/Kobe Line core quad-track table against `kansai_lines.json`,
    the staged JR West A profile, decision 1334's standard cross-sections, service
    call sets, platform face safety rules, and station-level special cases."""
    problems = []
    if not isinstance(quad, dict):
        return ["quad_jrwest_a.json must be a JSON object"]

    if quad.get("decision") != 1358 or quad.get("region") != REGION:
        problems.append("quad_jrwest_a.json is decision 1358's, of jp-kansai")
    if (quad.get("lineKey"), quad.get("realLineID"), quad.get("system"), quad.get("lineID")) != (
        "jr-kyoto-kobe", "jrwest:A", "jrwest", "A"
    ):
        problems.append("quad_jrwest_a.json must identify jr-kyoto-kobe / jrwest:A")
    if quad.get("testDataOnly") is not True:
        problems.append("quad_jrwest_a.json must declare testDataOnly=true until acquisition integration")
    if quad.get("arrangement") != "directional" or quad.get("expressSide") != "outer":
        problems.append("quad_jrwest_a.json core segment must be directional with outer express tracks")
    if quad.get("defaultOrder") != "directional_outer" or quad.get("defaultSlotOrder") != QUAD_TRACK_ORDERS["directional_outer"]:
        problems.append("quad_jrwest_a.json default order must be directional_outer [ED, LD, LU, EU]")
    if quad.get("gaugeMm") != 1067:
        problems.append("quad_jrwest_a.json gaugeMm must be 1067")

    # 1. Cross-sections (decision 1334 D1)
    cross_sections = quad.get("crossSections")
    if not isinstance(cross_sections, dict):
        problems.append("quad_jrwest_a.json has no crossSections table")
        known_sections = set()
    else:
        known_sections = set(cross_sections)
        expected_keys = set(QUAD_STANDARD_SECTIONS) | {"Q-X"}
        if known_sections != expected_keys:
            problems.append(f"quad_jrwest_a.json crossSections must be {sorted(expected_keys)}, got {sorted(known_sections)}")
        for sec_code, expected in QUAD_STANDARD_SECTIONS.items():
            actual = cross_sections.get(sec_code)
            if actual != expected:
                problems.append(f"quad_jrwest_a.json cross-section {sec_code} disagrees with decision 1334")
        if (cross_sections.get("Q-X") or {}).get("swiftSection") != "perStation":
            problems.append("quad_jrwest_a.json cross-section Q-X must map to swiftSection perStation")

    # 2. Track roles
    track_roles = quad.get("trackRoles")
    if not isinstance(track_roles, dict):
        problems.append("quad_jrwest_a.json has no trackRoles table")
        track_roles = {}
    else:
        required_main = {
            "ED": ("express", "D", True, "main"),
            "LD": ("local", "D", True, "main"),
            "LU": ("local", "U", False, "main"),
            "EU": ("express", "U", False, "main"),
        }
        for key, (lane, direction, up, kind) in required_main.items():
            role = track_roles.get(key)
            if not isinstance(role, dict) or (role.get("lane"), role.get("direction"), role.get("up"), role.get("kind")) != (
                lane, direction, up, kind
            ):
                problems.append(f"quad_jrwest_a.json main track role {key} is missing or malformed")
        for key, role in track_roles.items():
            if not isinstance(role, dict):
                problems.append(f"track role {key} must be an object")
                continue
            if role.get("lane") not in ("express", "local"):
                problems.append(f"track role {key}: unknown lane {role.get('lane')!r}")
            if role.get("direction") not in ("D", "U"):
                problems.append(f"track role {key}: unknown direction {role.get('direction')!r}")
            elif role.get("up") is not (role.get("direction") == "D"):
                problems.append(f"track role {key}: up flag disagrees with direction {role.get('direction')}")
            if role.get("kind") not in QUAD_TRACK_KINDS:
                problems.append(f"track role {key}: unknown track kind {role.get('kind')!r}")

    # 3. Stations list, count, order, and alignment with kansai_lines.json & staged/jrwest
    stations = quad.get("stations")
    if not isinstance(stations, list):
        return problems + ["quad_jrwest_a.json has no stations list"]
    if len(stations) != 33:
        problems.append(f"quad_jrwest_a.json must have 33 core stations, got {len(stations)}")

    codes = [s.get("code") for s in stations if isinstance(s, dict)]
    if len(set(codes)) != len(codes):
        problems.append("quad_jrwest_a.json has duplicate station codes")
    if quad.get("orderedStopCodes") != codes:
        problems.append("quad_jrwest_a.json orderedStopCodes disagrees with stations order")

    if lines is None:
        try:
            lines = load("kansai_lines.json")
        except (OSError, ValueError) as error:
            problems.append(f"kansai_lines.json: {error}")

    if lines is not None:
        jr_sec = next(
            (sec for _, sec in sections(lines) if sec["system"] == "jrwest" and sec["lineID"] == "A"),
            None,
        )
        if jr_sec is None:
            problems.append("kansai_lines.json has no jrwest:A section")
        else:
            spec_stations = jr_sec["stations"]
            if len(stations) == len(spec_stations):
                for idx, (station, spec_row) in enumerate(zip(stations, spec_stations)):
                    actual_row = [station.get("code"), station.get("n02"), station.get("ja"), station.get("zh"), station.get("en")]
                    if actual_row != spec_row:
                        problems.append(
                            f"station {idx} ({station.get('code')}): names/code {actual_row} do not match kansai_lines.json {spec_row}"
                        )
            else:
                problems.append(
                    f"quad_jrwest_a.json station count {len(stations)} does not match kansai_lines.json jrwest:A ({len(spec_stations)})"
                )

    staged_d = None
    staged_patterns = None
    if staged is not None:
        jrwest_path = os.path.join(staged, "jrwest", "jrwest.json")
        if os.path.isfile(jrwest_path):
            try:
                jrwest_doc = load("jrwest.json", os.path.join(staged, "jrwest"))
                staged_a = next(l for l in jrwest_doc["lines"] if l["id"] == "A")
                staged_d = {s["name"]: s["d"] for s in staged_a["stations"]}
            except (OSError, ValueError, StopIteration, KeyError) as error:
                problems.append(f"staged/jrwest/jrwest.json: {error}")
        patterns_path = os.path.join(staged, "service_patterns.json")
        if os.path.isfile(patterns_path):
            try:
                staged_patterns = load("service_patterns.json", staged)["lines"]["jr-kyoto-kobe"]["tiers"]
            except (OSError, ValueError, KeyError) as error:
                problems.append(f"staged/service_patterns.json: {error}")

    # 4. Sections list, count, contiguity, geometry and corridor groups
    quad_sections = quad.get("sections")
    if not isinstance(quad_sections, list):
        problems.append("quad_jrwest_a.json has no sections list")
        quad_sections = []
    if len(quad_sections) != 32:
        problems.append(f"quad_jrwest_a.json must have 32 inter-station sections, got {len(quad_sections)}")

    group_counts = {}
    section_length_sum = 0.0
    for idx, sec in enumerate(quad_sections):
        if not isinstance(sec, dict):
            problems.append(f"section {idx}: must be an object")
            continue
        if sec.get("index") != idx:
            problems.append(f"section {idx}: index is {sec.get('index')}, expected {idx}")
        if idx + 1 < len(stations):
            a, b = stations[idx], stations[idx + 1]
            if (sec.get("fromCode"), sec.get("toCode")) != (a.get("code"), b.get("code")):
                problems.append(f"section {idx}: connects {sec.get('fromCode')}->{sec.get('toCode')}, expected {a.get('code')}->{b.get('code')}")
            if (sec.get("fromZh"), sec.get("toZh")) != (a.get("zh"), b.get("zh")):
                problems.append(f"section {idx}: station zh names {sec.get('fromZh')}->{sec.get('toZh')} disagree with stations")
            if isinstance(a.get("dKm"), (int, float)) and isinstance(b.get("dKm"), (int, float)):
                expected_len = round(b["dKm"] - a["dKm"], 4)
                length_km = sec.get("lengthKm")
                if not isinstance(length_km, (int, float)) or length_km <= 0 or abs(length_km - expected_len) > 0.0002:
                    problems.append(f"section {idx} ({sec.get('fromCode')}->{sec.get('toCode')}): lengthKm {length_km} != {expected_len}")
                else:
                    section_length_sum += length_km
        sec_code = sec.get("sectionCode")
        if sec_code not in known_sections or sec_code != "Q-L":
            problems.append(f"section {idx}: unknown or non-interstation sectionCode {sec_code!r}")
        order = sec.get("order")
        if order not in QUAD_TRACK_ORDERS:
            problems.append(f"section {idx}: unknown track order {order!r}")
        else:
            slot_order = sec.get("slotOrder")
            if slot_order != QUAD_TRACK_ORDERS[order]:
                problems.append(f"section {idx}: slotOrder {slot_order} does not match order {order}")
            if isinstance(slot_order, list):
                for tk in slot_order:
                    if tk not in track_roles:
                        problems.append(f"section {idx}: unknown track code {tk!r} in slotOrder")
        grp = sec.get("corridorGroup")
        if grp not in QUAD_CORRIDOR_GROUPS:
            problems.append(f"section {idx}: unknown corridorGroup {grp!r}")
        else:
            group_counts[grp] = group_counts.get(grp, 0) + 1

    if len(quad_sections) == 32 and group_counts != QUAD_CORRIDOR_GROUPS:
        problems.append(f"quad_jrwest_a.json corridorGroup section counts {group_counts} != {QUAD_CORRIDOR_GROUPS}")

    # 5. Services (8 Special Rapid, 19 Daytime Rapid, 14 Morning Rapid, 33 Local)
    services = quad.get("services")
    if not isinstance(services, dict):
        problems.append("quad_jrwest_a.json has no services table")
        services = {}
    code_order = {code: i for i, code in enumerate(codes)}
    expected_services = {
        "specialRapid": ("express", QUAD_JRWEST_A_SPECIAL_RAPID, 8),
        "daytimeRapid": ("local", QUAD_JRWEST_A_DAYTIME_RAPID, 19),
        "morningRapid": ("local", QUAD_JRWEST_A_MORNING_RAPID, 14),
        "local": ("local", codes, 33),
    }
    for svc_key, (expected_lane, expected_calls, expected_count) in expected_services.items():
        svc = services.get(svc_key)
        if not isinstance(svc, dict):
            problems.append(f"services.{svc_key} is missing")
            continue
        if svc.get("lane") != expected_lane:
            problems.append(f"services.{svc_key}: lane is {svc.get('lane')!r}, expected {expected_lane!r}")
        calls = svc.get("calls")
        if not isinstance(calls, list):
            problems.append(f"services.{svc_key}: calls must be a list")
            continue
        if len(calls) != expected_count:
            problems.append(f"services.{svc_key}: expected {expected_count} stops, got {len(calls)}")
        if any(c not in code_order for c in calls):
            problems.append(f"services.{svc_key}: calls contain unknown station code")
        elif [code_order[c] for c in calls] != sorted({code_order[c] for c in calls}):
            problems.append(f"services.{svc_key}: calls are out of order or duplicated")
        if calls != expected_calls:
            problems.append(f"services.{svc_key}: calls disagree with core specification")

    if staged_patterns is not None:
        by_ja = {t["ja"]: t["calls"] for t in staged_patterns}
        if (services.get("specialRapid") or {}).get("calls") != by_ja.get("新快速"):
            problems.append("services.specialRapid disagrees with staged/service_patterns.json 新快速")
        if (services.get("morningRapid") or {}).get("calls") != by_ja.get("快速"):
            problems.append("services.morningRapid disagrees with staged/service_patterns.json 快速")
        if (services.get("local") or {}).get("calls") != by_ja.get("普通"):
            problems.append("services.local disagrees with staged/service_patterns.json 普通")

    # 6. Per-station validation: distances, cross-sections, tracks, faces, safety rules
    by_code = {}
    global_face_ids = set()
    open_outer_codes = []
    peak_outer_codes = []
    prev_d = None

    for idx, st in enumerate(stations):
        if not isinstance(st, dict):
            problems.append(f"station {idx}: must be an object")
            continue
        code = st.get("code", f"#{idx}")
        by_code[code] = st
        if st.get("index") != idx:
            problems.append(f"{code}: index is {st.get('index')}, expected {idx}")

        d_km = st.get("dKm")
        if not isinstance(d_km, (int, float)):
            problems.append(f"{code}: dKm must be numeric")
        else:
            if idx == 0 and d_km != 0:
                problems.append(f"{code}: first station dKm must be 0.0, got {d_km}")
            if prev_d is not None and d_km <= prev_d:
                problems.append(f"{code}: dKm {d_km} does not increase after {prev_d}")
            prev_d = d_km
            if staged_d is not None and st.get("zh") in staged_d:
                if abs(d_km - staged_d[st["zh"]]) > 0.0005:
                    problems.append(f"{code}: dKm {d_km} disagrees with staged jrwest.json {staged_d[st['zh']]}")

        sec_code = st.get("sectionCode")
        if sec_code not in known_sections or sec_code not in QUAD_STATION_SECTIONS:
            problems.append(f"{code}: unknown or invalid station sectionCode {sec_code!r}")

        express_status = st.get("expressFaceStatus")
        if express_status not in QUAD_EXPRESS_FACE_STATUSES:
            problems.append(f"{code}: unknown expressFaceStatus {express_status!r}")

        track_keys = st.get("trackKeys")
        if not isinstance(track_keys, list) or not track_keys:
            problems.append(f"{code}: trackKeys must be a non-empty list")
            track_keys = []
        else:
            if len(set(track_keys)) != len(track_keys):
                problems.append(f"{code}: duplicate track key in trackKeys")
            for tk in track_keys:
                if tk not in track_roles:
                    problems.append(f"{code}: unknown track code {tk!r} in trackKeys")
            missing_main = [tk for tk in ("ED", "LD", "LU", "EU") if tk not in track_keys]
            if missing_main:
                problems.append(f"{code}: missing continuous main track(s) {missing_main}")

        faces = st.get("faces")
        if not isinstance(faces, list) or not faces:
            problems.append(f"{code}: faces must be a non-empty list")
            faces = []

        station_face_ids = set()
        station_face_tracks = set()
        station_pub_numbers = set()
        excluded_pubs = set(st.get("excludedPublicTracks") or [])
        islands = {}
        faces_by_track = {}

        for face_entry in faces:
            if not isinstance(face_entry, dict):
                problems.append(f"{code}: face entry must be an object")
                continue
            fid = face_entry.get("faceID")
            tk = face_entry.get("trackKey")
            if not fid or not isinstance(fid, str):
                problems.append(f"{code}: face has missing faceID")
            else:
                if fid in station_face_ids or fid in global_face_ids:
                    problems.append(f"{code}: duplicate platform face {fid}")
                station_face_ids.add(fid)
                global_face_ids.add(fid)

            if tk not in track_roles:
                problems.append(f"{code} {fid}: unknown track code {tk!r}")
            elif tk not in track_keys:
                problems.append(f"{code} {fid}: face trackKey {tk!r} is not in station trackKeys")
            if tk in station_face_tracks:
                problems.append(f"{code}: duplicate platform face on track {tk}")
            station_face_tracks.add(tk)
            faces_by_track[tk] = face_entry

            side = face_entry.get("railSide")
            if side not in ("left", "right"):
                problems.append(f"{code} {fid}: railSide must be left or right")
            island_id = face_entry.get("islandID")
            if isinstance(island_id, str) and island_id.startswith("I"):
                islands.setdefault(island_id, []).append((fid, side))

            rule = face_entry.get("boardRule")
            op = face_entry.get("operational")
            day_en = face_entry.get("daytimeEnabled")
            max_cars = face_entry.get("maxCars")
            if rule not in QUAD_BOARD_RULES:
                problems.append(f"{code} {fid}: unknown boardRule {rule!r}")
            elif rule == "open":
                if op is not True or day_en is not True or not isinstance(max_cars, int) or max_cars < 7:
                    problems.append(f"{code} {fid}: open face must be operational, daytimeEnabled, and maxCars >= 7")
            elif rule == "closed":
                if op is not False or day_en is not False or max_cars != 0:
                    problems.append(f"{code} {fid}: closed face must not be enabled (operational=false, daytimeEnabled=false, maxCars=0)")
            elif rule == "unverified":
                if op is not False or day_en is not False or max_cars != 0:
                    problems.append(f"{code} {fid}: unverified face must not be enabled (operational=false, daytimeEnabled=false, maxCars=0)")
            elif rule == "peak_only":
                if op is not False or day_en is not False or face_entry.get("peakWindowOnly") is not True or not isinstance(max_cars, int) or max_cars < 8:
                    problems.append(f"{code} {fid}: peak_only face must stay disabled in static daytime mode with peakWindowOnly=true and maxCars >= 8")

            pub = face_entry.get("publicNumber")
            if pub is not None:
                if not isinstance(pub, int) or pub <= 0:
                    problems.append(f"{code} {fid}: publicNumber must be a positive integer or null")
                elif pub in station_pub_numbers:
                    problems.append(f"{code}: duplicate public platform number {pub}")
                elif pub in excluded_pubs:
                    problems.append(f"{code} {fid}: publicNumber {pub} is in excludedPublicTracks")
                station_pub_numbers.add(pub)

        for island_id, members in islands.items():
            if len(members) > 2:
                problems.append(f"{code} {island_id}: more than 2 faces on one island")
            elif len(members) == 2 and {m[1] for m in members} != {"left", "right"}:
                problems.append(f"{code} {island_id}: two faces on one island must sit on opposite railSides")

        # Q-I single inner island: no outer faces
        if sec_code == "Q-I":
            if express_status != "none":
                problems.append(f"{code}: Q-I station must have expressFaceStatus='none'")
            if "ED" in faces_by_track or "EU" in faces_by_track:
                problems.append(f"{code}: Q-I station must not have platform faces on outer through tracks ED/EU")

        # Daytime/morning service consistency at station level
        expected_day_calls = []
        if code in QUAD_JRWEST_A_SPECIAL_RAPID:
            expected_day_calls.append("S")
        if code in QUAD_JRWEST_A_DAYTIME_RAPID:
            expected_day_calls.append("R")
        expected_day_calls.append("P")
        if st.get("daytimeCalls") != expected_day_calls:
            problems.append(f"{code}: daytimeCalls {st.get('daytimeCalls')} != {expected_day_calls}")
        if st.get("morningRapidCall") is not (code in QUAD_JRWEST_A_MORNING_RAPID):
            problems.append(f"{code}: morningRapidCall disagrees with services.morningRapid")

        # Operational berth checks per calling tier
        inner_d, inner_u = faces_by_track.get("LD"), faces_by_track.get("LU")
        if not inner_d or not inner_u or inner_d.get("boardRule") != "open" or inner_u.get("boardRule") != "open":
            problems.append(f"{code}: local inner faces LD and LU must both be open")
        elif "R" in expected_day_calls and (inner_d.get("maxCars", 0) < 12 or inner_u.get("maxCars", 0) < 12):
            problems.append(f"{code}: daytime Rapid stop requires LD/LU maxCars >= 12")

        express_faces_d = [
            f for tk, f in faces_by_track.items()
            if tk in track_roles and track_roles[tk].get("lane") == "express" and track_roles[tk].get("direction") == "D"
        ]
        express_faces_u = [
            f for tk, f in faces_by_track.items()
            if tk in track_roles and track_roles[tk].get("lane") == "express" and track_roles[tk].get("direction") == "U"
        ]
        has_open_outer_d = any(f.get("boardRule") == "open" and f.get("operational") is True for f in express_faces_d)
        has_open_outer_u = any(f.get("boardRule") == "open" and f.get("operational") is True for f in express_faces_u)
        if has_open_outer_d or has_open_outer_u:
            open_outer_codes.append(code)
        if any(f.get("boardRule") == "peak_only" for f in express_faces_d + express_faces_u):
            peak_outer_codes.append(code)
        if "S" in expected_day_calls:
            if not (has_open_outer_d and has_open_outer_u):
                problems.append(f"{code}: Special Rapid stop must have open express faces in both directions")
            else:
                if max(f.get("maxCars", 0) for f in express_faces_d if f.get("operational")) < 12 or max(
                    f.get("maxCars", 0) for f in express_faces_u if f.get("operational")
                ) < 12:
                    problems.append(f"{code}: Special Rapid stop requires express face maxCars >= 12 in both directions")

    if len(stations) == 33 and len(quad_sections) == 32:
        total_d = stations[-1].get("dKm")
        if isinstance(total_d, (int, float)) and abs(section_length_sum - total_d) > 0.001:
            problems.append(f"sum of 32 section lengths ({section_length_sum:.4f}) disagrees with total dKm ({total_d})")

    if open_outer_codes != QUAD_JRWEST_A_SPECIAL_RAPID:
        problems.append(f"open outer express stations {open_outer_codes} != expected 8 core stops {QUAD_JRWEST_A_SPECIAL_RAPID}")
    if peak_outer_codes != QUAD_JRWEST_A_PEAK_ONLY_OUTER:
        problems.append(f"peak_only outer express stations {peak_outer_codes} != expected 3 stops {QUAD_JRWEST_A_PEAK_ONLY_OUTER}")

    # 7. Mandatory station special-case invariants (§2.2 & §9.1 B1)
    # Ashiya (JR-A54): 6 tracks, 2 outer through (no face) + 2 outer stopping branches + 2 inner
    a54 = by_code.get("JR-A54")
    if a54 is None:
        problems.append("missing special-case station JR-A54 (Ashiya)")
    else:
        a54_faces = {f["trackKey"]: f for f in a54.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        a54_custom = a54.get("customSection") or {}
        if (
            a54.get("sectionCode") != "Q-X"
            or a54.get("expressFaceStatus") != "branch_stopping_tracks"
            or a54.get("trackKeys") != ["ED", "ED_STOP", "LD", "LU", "EU_STOP", "EU"]
            or a54_custom.get("offsetsM") != [-21.0, -16.0, -5.0, 0.0, 11.0, 16.0]
            or a54_custom.get("baseDeckWidthM") != 42.0
            or (a54.get("specialCase") or {}).get("kind") != "ashiya_six_track_outer_stopping_branches"
        ):
            problems.append("JR-A54 (Ashiya): missing or malformed 6-track outer stopping branch special case")
        if "ED" in a54_faces or "EU" in a54_faces:
            problems.append("JR-A54 (Ashiya): outer through tracks ED/EU must not have stopping faces")
        for branch in ("ED_STOP", "EU_STOP"):
            bf = a54_faces.get(branch)
            if not bf or bf.get("boardRule") != "open" or bf.get("publicNumber") is not None:
                problems.append(f"JR-A54 (Ashiya): {branch} must be open with publicNumber=null pending verification")

    # Kobe (JR-A63): 3 platforms 5 active tracks, track 1 up-outer siding max 8 cars, retired 6, track 4 departure pending
    a63 = by_code.get("JR-A63")
    if a63 is None:
        problems.append("missing special-case station JR-A63 (Kobe)")
    else:
        a63_faces = {f["trackKey"]: f for f in a63.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        siding = a63_faces.get("EU_LOOP")
        ld_face = a63_faces.get("LD")
        if (
            a63.get("sectionCode") != "Q-X"
            or len(a63.get("trackKeys") or []) != 5
            or (a63.get("specialCase") or {}).get("kind") != "kobe_five_track_terminus"
            or not siding
            or siding.get("publicNumber") != 1
            or siding.get("maxCars") != 8
            or 6 not in (a63.get("excludedPublicTracks") or [])
            or not ld_face
            or ld_face.get("directMainlineDeparturePendingVerification") is not True
        ):
            problems.append("JR-A63 (Kobe): missing or malformed 5-track / 8-car siding / retired track 6 / track 4 restriction special case")

    # Koshienguchi (JR-A51): asymmetric layout (ED through no face, 1 LD, 2 turnback forbidding express, 3 LU, 4 EU closed)
    a51 = by_code.get("JR-A51")
    if a51 is None:
        problems.append("missing special-case station JR-A51 (Koshienguchi)")
    else:
        a51_faces = {f["trackKey"]: f for f in a51.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        tb = a51_faces.get("TURNBACK_U")
        eu = a51_faces.get("EU")
        if (
            a51.get("sectionCode") != "Q-X"
            or a51.get("expressFaceStatus") != "asymmetric_up_partial_closed"
            or (a51.get("specialCase") or {}).get("kind") != "a51_asymmetric_layout"
            or "ED" in a51_faces
            or not tb
            or tb.get("publicNumber") != 2
            or tb.get("forbidsThroughExpress") is not True
            or not eu
            or eu.get("publicNumber") != 4
            or eu.get("boardRule") != "closed"
            or eu.get("operational") is not False
        ):
            problems.append("JR-A51 (Koshienguchi): missing or malformed asymmetric layout special case")

    # Sumiyoshi (JR-A57): unverified outer faces must stay disabled
    a57 = by_code.get("JR-A57")
    if a57 is None:
        problems.append("missing special-case station JR-A57 (Sumiyoshi)")
    else:
        a57_faces = {f["trackKey"]: f for f in a57.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        if (
            a57.get("expressFaceStatus") != "unverified"
            or (a57.get("specialCase") or {}).get("kind") != "sumiyoshi_unverified_outer_faces"
            or any(
                (a57_faces.get(tk) or {}).get("boardRule") != "unverified"
                or (a57_faces.get(tk) or {}).get("operational") is not False
                or (a57_faces.get(tk) or {}).get("daytimeEnabled") is not False
                for tk in ("ED", "EU")
            )
        ):
            problems.append("JR-A57 (Sumiyoshi): outer faces must remain unverified and disabled")

    # Motomachi (JR-A62): permanently closed elevated outer faces with fence
    a62 = by_code.get("JR-A62")
    if a62 is None:
        problems.append("missing special-case station JR-A62 (Motomachi)")
    else:
        a62_faces = {f["trackKey"]: f for f in a62.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        if (
            a62.get("expressFaceStatus") != "permanently_closed"
            or a62.get("elevated") is not True
            or any((a62_faces.get(tk) or {}).get("boardRule") != "closed" or (a62_faces.get(tk) or {}).get("fenced") is not True for tk in ("ED", "EU"))
        ):
            problems.append("JR-A62 (Motomachi): elevated outer faces must be permanently closed and fenced")

    # Tsukamoto (JR-A48): fixed fence outer, 8-car inner
    a48 = by_code.get("JR-A48")
    if a48 is None:
        problems.append("missing special-case station JR-A48 (Tsukamoto)")
    else:
        a48_faces = {f["trackKey"]: f for f in a48.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        if (
            a48.get("expressFaceStatus") != "fixed_fence"
            or any((a48_faces.get(tk) or {}).get("maxCars") != 8 for tk in ("LD", "LU"))
            or any((a48_faces.get(tk) or {}).get("boardRule") != "closed" or (a48_faces.get(tk) or {}).get("fenced") is not True for tk in ("ED", "EU"))
        ):
            problems.append("JR-A48 (Tsukamoto): outer faces must have fixed fence and inner faces maxCars=8")

    # Sannomiya (JR-A61): elevated, 15-car outer, 12-car inner
    a61 = by_code.get("JR-A61")
    if a61 is None:
        problems.append("missing special-case station JR-A61 (Sannomiya)")
    else:
        a61_faces = {f["trackKey"]: f for f in a61.get("faces", []) if isinstance(f, dict) and "trackKey" in f}
        if (
            a61.get("elevated") is not True
            or any((a61_faces.get(tk) or {}).get("maxCars") != 15 for tk in ("ED", "EU"))
            or any((a61_faces.get(tk) or {}).get("maxCars") != 12 for tk in ("LD", "LU"))
        ):
            problems.append("JR-A61 (Sannomiya): elevated station must specify 15-car outer and 12-car inner faces")

    # Hub excluded tracks protection (Shin-Osaka, Osaka, Amagasaki)
    for hub_code, required_excluded in (("JR-A46", {1, 2}), ("JR-A47", {21, 22, 23, 24}), ("JR-A49", {2, 3, 6, 7})):
        hub = by_code.get(hub_code)
        if hub is None or not required_excluded <= set(hub.get("excludedPublicTracks") or []):
            problems.append(f"{hub_code}: must exclude other-system public tracks {sorted(required_excluded)}")

    return problems


# Decision 1362. Expected service boundaries, independent of the generator's
# timing points. A49's branch records do not claim other systems' platforms.
_QUAD_ROUTES = {
    "S": {("A31/E", "A63/E")},
    "R": {("A31/L", "A63/L")},
    "P": {("A38/L_LOOP", "A49/Takarazuka"), ("A38/L_LOOP", "A63/Suma"),
          ("A49/Tozai", "A63/NishiAkashi")},
    "Rm": {("A31/L", "A63/L")},
    "T": {("A31/E", "A63/E")},
    "F": {("A31/E", "A63/E")},
    "positioning": {("A34/L_DEPOT", "A49/L_TURN")},
}


def _quad_check_run(run, stations, services, lanes, problems):
    name, kind, direction = run["id"], run["service"], run["direction"]
    origin, destination = run["origin"], run["destination"]
    down = direction == "D"
    route = (origin, destination) if down else (destination, origin)
    if direction not in ("D", "U") or route not in _QUAD_ROUTES[kind]:
        problems.append(f"{name}: invalid {kind} direction or holding tracks {route}")
        return
    calls = run["calls"]
    start, end = int(origin[1:3]), int(destination[1:3])
    step = 1 if down else -1
    codes = [f"JR-A{i}" for i in range(start, end + step, step)]
    if [c["code"] for c in calls] != codes:
        problems.append(f"{name}: incomplete or out-of-order section walk")
    if kind == "Rm" and not 6 * 3600 <= calls[0]["depSec"] < 9 * 3600:
        problems.append(f"{name}: morning template outside morning peak")
    stops = tuple(c["code"] for c in calls if c["faceID"] is not None)
    lane = run.get("lane")
    if kind in services:
        expected = services[kind]["calls"]
        required = services[kind]["lane"]
        cars = services[kind]["designCars"]
    elif kind == "positioning":
        expected, required, cars = [codes[0], codes[-1]], "local", [7]
    else:
        expected = ["JR-A31", "JR-A46", "JR-A47", "JR-A61", "JR-A63"] if kind == "T" else []
        required, cars = "express", [8]
    if stops != tuple(code for code in codes if code in expected):
        problems.append(f"{name}: incorrect {kind} stops")
    if stops and lanes.setdefault(stops, lane) != lane:
        problems.append(f"{name}: conflicting lanes for identical stops")
    if lane != required:
        problems.append(f"{name}: lane must be {required}")
    if run["positioning"] is not (kind == "positioning"):
        problems.append(f"{name}: incorrect positioning flag")
    if type(run["cars"]) is not int or run["cars"] not in cars:
        problems.append(f"{name}: invalid design formation for {kind}")
    for c in calls:
        code, track, face = c["code"], c["trackKey"], c["faceID"]
        station = stations[code]
        if code == "JR-A47" and kind in ("T", "F") and not 43200 <= c["depSec"] < 50400:
            problems.append(f"{name}: synthetic path outside trial window")
        target = ("E" if required == "express" else "L") + direction
        if kind == "P" and code == "JR-A38":
            target += "_LOOP"
        if kind == "R" and code in ("JR-A46", "JR-A47"):
            target = "E" + direction
        if kind == "S" and code == "JR-A54":
            target += "_STOP"
        if track != target or track not in station["trackKeys"]:
            problems.append(f"{name} {code}: expected track {target}, got {track}")
        arr, dep = c["arrSec"], c["depSec"]
        if (type(arr) is not int or type(dep) is not int or not 14400 <= arr <= dep < 100800
                or (arr == dep) != (face is None)):
            problems.append(f"{name} {code}: invalid service-day times or dwell")
        if face is None:
            continue
        platform = next((f for f in station["faces"] if f["faceID"] == face), None)
        if (not platform or platform["trackKey"] != track or platform["boardRule"] != "open"
                or not platform["daytimeEnabled"] or not platform["operational"]):
            problems.append(f"{name} {code}: closed or mismatched face {face}")
        elif not platform.get("maxCars") or run["cars"] > platform["maxCars"]:
            problems.append(f"{name} {code}: unknown or exceeded car limit at {face}")


def _quad_traffic(runs, quad, problems):
    """Count departures at each directed section, including through trains
    from before noon. On the same line, protect both ends against overtaking."""
    resources = defaultdict(list)
    sections = defaultdict(list)
    flows = defaultdict(list)
    patterns = defaultdict(list)
    branches = Counter()
    limits = {(s["fromCode"], s["toCode"]): s for s in quad["sections"]}
    for r in runs:
        kind, direction, calls = r["service"], r["direction"], r["calls"]
        if kind in ("S", "R", "P"):
            patterns[kind, r["origin"], r["destination"]].append(calls[0]["depSec"])
        group = "E" if r.get("lane") == "express" else "L"
        for c in calls:
            resources[c["code"], c["trackKey"]].append((c["arrSec"], c["depSec"], r["id"]))
        for a, b in zip(calls, calls[1:]):
            edge = tuple(sorted((a["code"], b["code"])))
            dep, arr = a["depSec"], b["arrSec"]
            section = limits[edge]
            if (arr - dep) * section["maxSpeedKmh"][group] < section["lengthKm"] * 3600:
                problems.append(f"{r['id']} {edge}: invalid running time")
            sections[edge, direction, group].append((dep, arr, r["id"]))
            if kind in ("S", "R", "P") and 43200 <= dep < 50400:
                flows[edge, direction, kind].append(dep)
        for key, call, time in (("origin", calls[0], "depSec"), ("destination", calls[-1], "arrSec")):
            if r[key] in ("A49/Takarazuka", "A49/Tozai") and 43200 <= call[time] < 50400:
                branches[r[key], key, call[time] // 3600] += 1

    for key, windows in resources.items():
        windows.sort()
        for a, b in zip(windows, windows[1:]):
            if b[0] < a[1] + 30:
                problems.append(f"{key}: track occupation conflict {a[2]} and {b[2]}")
    for key, trains in sections.items():
        trains.sort()
        for a, b in zip(trains, trains[1:]):
            if min(b[0] - a[0], b[1] - a[1]) < 30:
                problems.append(f"{key}: section order or clearance conflict {a[2]} and {b[2]}")
    for pattern, times in patterns.items():
        times.sort()
        if len(times) != 14 or any(b - a != 900 for a, b in zip(times, times[1:])):
            problems.append(f"{pattern}: irregular 900 s cycle including guard trains")
    for edge in limits:
        for direction in ("D", "U"):
            for kind in ("S", "R", "P"):
                times = sorted(flows[edge, direction, kind])
                tph = (0 if edge[0] < "JR-A38" else 8) if kind == "P" else 4
                if any(sum(t // 3600 == hour for t in times) != tph for hour in (12, 13)):
                    problems.append(f"{edge} {direction}: expected {kind} {tph} tph in both hours")
                if kind != "P" and any(b - a != 900 for a, b in zip(times, times[1:])):
                    problems.append(f"{edge} {direction}: irregular {kind} headway")
    for branch in ("A49/Takarazuka", "A49/Tozai"):
        for hour in (12, 13):
            if any(branches[branch, key, hour] != 4 for key in ("origin", "destination")):
                problems.append(f"{branch}: unbalanced branch flow at {hour}h")


def _quad_balance(runs, overnight, problems):
    from quad_daytime_diagram import stock_ledger

    actual = stock_ledger(runs)
    if actual != overnight or any(t["opening"] != t["closing"] for t in actual["tracks"]):
        problems.append("quad: overnight inventory or holding track imbalance")
    # A single 7-car set works both depot round trips. Do not manufacture
    # spare stock at the turnback if the preceding movement has not cleared.
    shunts = sorted((r for r in runs if r["positioning"]), key=lambda r: r["calls"][0]["arrSec"])
    if ([r["direction"] for r in shunts] != ["D", "U", "D", "U"]
            or any(a["calls"][-1]["depSec"] + 360 > b["calls"][0]["arrSec"]
                   for a, b in zip(shunts, shunts[1:]))):
        problems.append("quad: unpaired or overlapping depot and turnback movements")
    first = min(runs, key=lambda r: r["calls"][0]["arrSec"])
    last = max(runs, key=lambda r: r["calls"][-1]["depSec"])
    if (first["origin"] != "A34/L_DEPOT" or first["calls"][0]["depSec"] >= 5 * 3600
            or last["destination"] != "A34/L_DEPOT"
            or not last["calls"][0]["depSec"] < 86400 <= last["calls"][-1]["arrSec"]
            or actual["awayAtMidnight"] != [last["id"]]):
        problems.append("quad: first departure or cross-midnight depot return missing")
    for direction in ("D", "U"):
        counts = Counter(r["service"] for r in runs if r["direction"] == direction)
        if counts != dict(S=14, R=14, P=42, Rm=1, T=1, F=1, positioning=2):
            problems.append(f"quad: incomplete {direction} trial including guard cycles and synthetic slots")


def validate_quad_daytime_diagram(diagram, quad=None):
    """Check a B2 candidate against B1 and fixed demand, never the pack defaults."""
    if quad is None:
        quad = load("quad_jrwest_a.json")
    problems = []
    try:
        if (diagram["decision"] != 1362 or diagram["testDataOnly"] is not True
                or diagram["realLineID"] != "jrwest:A" or diagram["layoutVersion"] != quad["layoutVersion"]
                or diagram["windowSec"] != [43200, 50400] or diagram["clearanceSec"] != 30
                or not diagram["carPolicy"] or not diagram["labels"]["Rm"]
                or diagram["labels"]["R"] != {"A31-A38": "普通", "A38-A63": "快速", "sameTrain": True}):
            problems.append("quad: invalid candidate header or rapid transition")
        stations = {s["code"]: s for s in quad["stations"]}
        services = {s["code"]: s for s in quad["services"].values()}
        runs = diagram["runs"]
        if len({r["id"] for r in runs}) != len(runs):
            problems.append("quad: duplicate train ID")
        lanes = {}
        for run in runs:
            _quad_check_run(run, stations, services, lanes, problems)
        _quad_traffic(runs, quad, problems)
        _quad_balance(runs, diagram["overnight"], problems)
    except (KeyError, TypeError, IndexError, AttributeError, ValueError) as error:
        problems.append(f"quad: malformed diagram: {error}")
    return problems


# Decision 1365. Independent expectations for the test-only Keihan corridor.
KH_CODES = [f"KH{i:02}" for i in range(3, 17)]
KH_SLOTS = ["B_K", "A_K", "A_O", "B_O"]
KH_SOURCE = {"N_K": "B_K", "N_O": "B_O", "Y_K": "A_K", "Y_O": "A_O"}
KH_STOPS = {
    "L": KH_CODES, "C": KH_CODES[:2] + KH_CODES[8:],
    "Q": ["KH03", "KH04", "KH11", "KH16"], "Qm": ["KH03", "KH04", "KH16"],
    "X": ["KH03", "KH04", "KH11"], "F": ["KH03", "KH04", "KH11"],
    **{kind: ["KH03", "KH04"] for kind in ("Fm", "T", "I", "Z")},
}


def validate_quad_keihan_kh(quad):
    problems = []

    def check(where, item, **fields):
        for key, value in fields.items():
            if key not in item or item[key] != value or type(item[key]) is not type(value):
                problems.append(f"{where}: expected {key}={value}")

    try:
        check("keihan:KH", quad, decision=1365, realLineID="keihan:KH", layoutVersion="kh03-16-v1",
              region=REGION, testDataOnly=True, arrangement="directional", expressSide="inner",
              defaultSlotOrder=KH_SLOTS, gaugeMm=1435, electrification="DC 1500 V overhead",
              maxSpeedKmh={"A": 110, "B": 100}, orderedStopCodes=KH_CODES,
              boundaryStops=["OsakaPort", "KyotoPort"])
        roles = {key: dict(lane="express" if key[0] in "AY" else "local", up=key.endswith("K"))
                 for key in KH_SLOTS + list(KH_SOURCE)}
        check("keihan:KH", quad, trackRoles=roles)
        if set(quad["services"]) != set(KH_STOPS):
            problems.append("KH: expected ten service kinds")
        kinds = "普通 区間急行 準急 通勤準急 急行 快速急行 通勤快急 特急 ライナー 快速特急".split()
        for (kind, stops), name in zip(KH_STOPS.items(), kinds):
            check(kind, quad["services"][kind], name=name, calls=stops, lane="local" if kind in ("L", "C") else "express",
                  directions=["O"] if kind in ("Qm", "Fm") else ["K", "O"])
        check("I", quad["services"]["I"], boardingOnlyK=["KH03", "KH04"])

        names = "天満橋 京橋 野江 関目 森小路 千林 滝井 土居 守口市 西三荘 門真市 古川橋 大和田 萱島".split()
        metres = [0, 1700, 3300, 4000, 4900, 5500, 5900, 6300, 7000, 8100, 8800, 9500, 10700, 11500]
        if len(quad["stations"]) != 14 or len(quad["sections"]) != 13:
            problems.append("KH: expected 14 stations and 13 sections")
        for i, section in enumerate(quad["sections"]):
            check(KH_CODES[i], section, fromCode=KH_CODES[i], toCode=KH_CODES[i + 1], tracks=4,
                  slotOrder=KH_SLOTS, bidirectionalCrossovers=False)
            if i in (5, 6) and section.get("crossovers"):
                problems.append(f"{KH_CODES[i]}: short section forbids crossovers")
            if section["lengthKm"] != (metres[i + 1] - metres[i]) / 1000:
                problems.append(f"{KH_CODES[i]}: wrong section length")
        for i, station in enumerate(quad["stations"]):
            code = KH_CODES[i]
            source = code == "KH03"
            twin = code in ("KH04", "KH07", "KH11", "KH16")
            tracks = list(KH_SOURCE) if source else KH_SLOTS
            level = {"KH03": "underground", "KH10": "embankment", "KH13": "ground"}.get(code, "elevated")
            check(code, station, code=code, ja=names[i], level=level, trackKeys=tracks,
                  form="twoSidesAndIsland" if source else "twinIslands" if twin else "localSides",
                  allowedKinds=[k for k, stops in KH_STOPS.items() if code in stops])
            if station["dKm"] != metres[i] / 1000:
                problems.append(f"{code}: wrong distance from KH03")
            expected = tracks if source or twin else ["B_K", "B_O"]
            if [f["trackKey"] for f in station["faces"]] != expected:
                problems.append(f"{code}: wrong platform tracks")
            for face in station["faces"]:
                key = face["trackKey"]
                number = tracks.index(key) + 1
                closed = code == "KH07" and key.startswith("A")
                if source:
                    deck = ["side1", "island23", "island23", "side4"][number - 1]
                elif twin:
                    deck = "island12" if number <= 2 else "island34"
                else:
                    deck = "left" if number == 1 else "right"
                check(f"{code}/{key}", face, faceID=f"{code}-{key}", deck=deck,
                      publicNumber=number if source or (twin and code != "KH07") else None,
                      boardRule="closed" if closed else "open", maxCars=0 if closed else 8)
            if code in ("KH08", "KH09", "KH10") and station.get("crossovers"):
                problems.append(f"{code}: short section forbids crossovers")
        stops = quad["stations"]
        check("KH03", stops[0], sources={"中之島": ["N_K", "N_O"], "淀屋橋": ["Y_K", "Y_O"]},
              portal=dict(over="Y_K", under="N_O", sharedNode=False, afterExit=True), toDirectional=KH_SOURCE)
        check("KH04", stops[1], floor=4, tier=1, westThroat=["K", "O"],
              transfer=dict(code="O08", tier=0, minimumSec=300, sharedTracks=False))
        check("KH07", stops[4], fenced=["A_K", "A_O"])
        check("KH11", stops[8], floor=3, kyotoCrossovers=[["A_K", "A_O"]], turnbacks=[])
        check("KH16", stops[13], through=["A_K", "A_O"], localMerge=["B_K", "B_O"],
              yard=dict(entry="B_K", berth="Neyagawa", exit="B_O", forbiddenExit="A_O", minimumSec=[180, 240, 180]))
    except (AttributeError, IndexError, KeyError, TypeError, ValueError) as error:
        problems.append(f"KH: malformed layout: {error}")
    return problems


def _keihan_run(run, stations, problems):
    kind, way, name = run["service"], run["direction"], run["id"]
    k = way == "K"
    local = kind in ("L", "C")
    south, north = (run["origin"], run["destination"]) if k else (run["destination"], run["origin"])
    short = north == "萱島"
    key = ("B_" if local else "A_") + way
    port = ("N_" if local else "Y_") + way
    variant = f"{port}-{key}-" + ("turn" if short else "through")
    if (way not in ("K", "O") or (k and kind in ("Qm", "Fm"))
            or run["lane"] != ("local" if local else "express") or run["variantID"] != variant
            or south != ("中之島" if local else "淀屋橋")
            or (short and kind != "L") or (not short and north != ("枚方市" if kind == "F" else "出町柳"))
            or run["cars"] != (4 if short else 7 if local else 8)):
        problems.append(f"{name}: wrong direction, lane, formation or variant")
    calls = run["calls"]
    codes = ["OsakaPort"] + KH_CODES + ([] if short else ["KyotoPort"])
    if not k:
        codes.reverse()
    if [c["code"] for c in calls] != codes:
        problems.append(f"{name}: missing continuation or incomplete station walk")
    passes = [code for code in codes if code in stations and code not in KH_STOPS[kind]]
    if run["passes"] != passes or [c["code"] for c in calls if c["faceID"] is None] != passes:
        problems.append(f"{name}: incorrect {kind} stops or passes")
    previous = None
    for c in calls:
        code, arr, dep = c["code"], c["arrSec"], c["depSec"]
        track = port if code in ("OsakaPort", "KH03") else key
        face = None if code in passes else f"{code}-{way if code == 'KyotoPort' else track}"
        if c["trackKey"] != track or c["faceID"] != face:
            problems.append(f"{name}/{code}: wrong track or face")
        if face and code in stations and not any(
                f["trackKey"] == track and f["faceID"] == face and f["boardRule"] == "open"
                and f["maxCars"] >= run["cars"] for f in stations[code]["faces"]):
            problems.append(f"{name}/{code}: unavailable face")
        if (type(arr) is not int or type(dep) is not int or not 0 <= arr <= dep < 86400
                or (code in passes and arr != dep) or (previous and previous["depSec"] >= arr)):
            problems.append(f"{name}/{code}: invalid times")
        if previous and code in stations and previous["code"] in stations:
            distance = abs(stations[code]["dKm"] - stations[previous["code"]]["dKm"])
            if round(distance * 3600) > (arr - previous["depSec"]) * (100 if local else 110):
                problems.append(f"{name}/{code}: speed cap exceeded")
        previous = c
    return {c["code"]: c for c in calls}


def _keihan_traffic(runs, calls, problems):
    # Count by service, direction, branch and actual KH04 second, independent of run IDs.
    actual, expected = Counter(), Counter()
    events = defaultdict(list)
    occupations = defaultdict(list)
    by_time = {}
    for r in runs:
        row = calls[r["id"]]
        way, kind = r["direction"], r["service"]
        t = row["KH04"]["depSec"] - 43200
        short = "萱島" in (r["origin"], r["destination"])
        actual[way, kind, short, t] += 1
        by_time[way, t] = row
        for code, c in row.items():
            if code in KH_CODES:
                occupations[code, c["trackKey"]].append((c["arrSec"] % 7200, c["depSec"] - c["arrSec"]))
        if kind != "L":
            events[way, "KH04 A departures"].append(t)
        if not short:
            events[way, "KH16 merge"].append(row["KH16"]["depSec" if way == "K" else "arrSec"] % 7200)
    for way, phases in (("K", [7, 19, 21, 9, 1, 13]), ("O", [0, 12, 22, 10, 6, 18])):
        for base in range(0, 7200, 1440):
            for kind, minute in zip(("T", "T", "F", "Q", "L", "L"), phases):
                expected[way, kind, kind == "L" and minute == phases[-1], base + minute * 60] += 1
    for (way, label), times in events.items():
        times.sort()
        for a, b in zip(times, times[1:] + [times[0] + 7200]):
            if b - a < 120:
                problems.append(f"{way} {label}: only {b - a}s clearance")
    for (code, track), slots in occupations.items():
        slots.sort()
        for (at, dwell), (following, _) in zip(slots, slots[1:] + [(slots[0][0] + 7200, 0)]):
            if following - at - dwell < 30:
                problems.append(f"{code}/{track}: track occupation conflict")
    if actual != expected:
        problems.append(f"KH04: wrong 120-minute pattern, missing {expected - actual}, extra {actual - expected}")
        return
    for base in range(0, 7200, 720):
        slow = by_time["K", base + 60]["KH11"]
        fast = by_time["K", base + 540]["KH11"]
        if (fast["depSec"] - slow["arrSec"] < 120 or slow["depSec"] - fast["arrSec"] < 225
                or not slow["arrSec"] < fast["arrSec"] < fast["depSec"] < slow["depSec"]):
            problems.append(f"KH11: failed K interchange at +{base}s")
    for base in range(0, 7200, 1440):
        q = by_time["O", base + 600]["KH11"]
        local = by_time["O", base + 1080]["KH11"]
        if not local["arrSec"] < q["depSec"] < local["depSec"]:
            problems.append(f"KH11: failed O interchange at +{base}s")


def _keihan_turns(turns, runs, calls, problems):
    incoming = [r["id"] for r in runs if r["destination"] == "萱島"]
    outgoing = [r["id"] for r in runs if r["origin"] == "萱島"]
    if (Counter(t["inbound"] for t in turns) != Counter(incoming)
            or Counter(t["outbound"] for t in turns) != Counter(outgoing)):
        problems.append("KH16: missing or reused short-turn train")
        return
    intervals = []
    for turn in turns:
        arrive = calls[turn["inbound"]]["KH16"]
        depart = calls[turn["outbound"]]["KH16"]
        a = arrive["arrSec"]
        b = depart["depSec"] + turn["shiftSec"]
        enter, leave = turn["enterSec"], turn["leaveSec"]
        if (any(type(v) is not int for v in (enter, leave, turn["shiftSec"]))
                or turn["path"] != ["KH16-B_K", "Neyagawa", "KH16-B_O"]
                or arrive["faceID"] != "KH16-B_K" or depart["faceID"] != "KH16-B_O"
                or arrive["depSec"] != a or depart["arrSec"] != depart["depSec"]
                or turn["shiftSec"] not in (0, 7200) or not 600 <= b - a < 600 + 1440
                or enter - a < 180 or leave - enter < 240 or b - leave < 180):
            problems.append(f"KH16: invalid turn {turn['inbound']} (+{b - a}s)")
        intervals.append((enter % 7200, leave - enter))
    if not intervals:
        return
    intervals.sort()
    for (start, duration), (next_start, _) in zip(intervals, intervals[1:] + [(intervals[0][0] + 7200, 0)]):
        if start + duration > next_start:
            problems.append(f"KH16: berth overlap {start + duration - next_start}s")


def validate_quad_keihan_diagram(diagram, quad=None):
    if quad is None:
        quad = load("quad_keihan_kh.json")
    problems = validate_quad_keihan_kh(quad)
    if problems:
        return problems
    try:
        if (diagram["testDataOnly"] is not True or diagram["decision"] != 1365
                or diagram["realLineID"] != quad["realLineID"] or diagram["layoutVersion"] != quad["layoutVersion"]
                or diagram["serviceDay"] != "weekday" or diagram["periodSec"] != 1440
                or diagram["windowSec"] != [43200, 50400]):
            problems.append("KH: wrong test diagram header")
        stations = {s["code"]: s for s in quad["stations"]}
        runs, samples = diagram["runs"], diagram["samples"]
        if Counter(r["service"] for r in samples) != Counter(KH_STOPS.keys()):
            problems.append("KH: expected one sample for each of ten kinds")
        calls = {r["id"]: _keihan_run(r, stations, problems) for r in runs + samples}
        if len(calls) != len(runs) + len(samples):
            problems.append("KH: duplicate run ID")
        _keihan_traffic(runs, calls, problems)
        _keihan_turns(diagram["turns"], runs, calls, problems)
    except (AttributeError, IndexError, KeyError, TypeError, ValueError) as error:
        problems.append(f"KH: malformed diagram: {error}")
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
    try:
        problems += validate_quad_jrwest_a(load("quad_jrwest_a.json"), lines, STAGED)
    except (OSError, ValueError) as error:
        problems.append(f"quad_jrwest_a.json: {error}")
    try:
        problems += validate_quad_daytime_diagram(load("quad_jrwest_a_daytime_runs.json"))
    except (OSError, ValueError) as error:
        problems.append(f"quad_jrwest_a_daytime_runs.json: {error}")
    try:
        problems += validate_quad_keihan_diagram(load("quad_keihan_kh_daytime_runs.json"))
    except (OSError, ValueError) as error:
        problems.append(f"Keihan quad: {error}")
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
