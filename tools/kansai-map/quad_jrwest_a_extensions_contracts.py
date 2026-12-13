#!/usr/bin/env python3
"""Check the candidate ends of jrwest:A against the core and shipped map (1370)."""
import argparse
from decimal import Decimal
import json
import math
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
PACK = HERE.parents[1] / "RailwayGameApp/Resources/MapPacks/kansai"
BASE = "kansai-2026-12-base"
EXTENT = {"north": 35.80, "south": 34.15, "west": 135.00, "east": 136.46}
TRACKS = ["ED", "LD", "LU", "EU"]
ENVELOPES = ["JR-A73", "JR-A74", *TRACKS, "throat", "trainTail", "roadbed", "turnback", "depot"]
PORTAL = "portal-sanyo-kansai"
SYK = {"system": "sanyoshinkansen", "lineID": "SYK"}
HYPOTHESIS = "working_hypothesis"


def unique_object(items):
    obj = {}
    for key, value in items:
        if key in obj:
            raise ValueError(f"duplicate JSON key {key}")
        obj[key] = value
    return obj


def load_inputs():
    paths = (HERE / "quad_jrwest_a_extensions.json", HERE / "quad_jrwest_a.json",
             HERE / "kansai_region.json", HERE / "kansai_packs.json", PACK / "pack.json")
    return tuple(json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)
                 for path in paths)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def fields(obj, keys, path):
    require(isinstance(obj, dict), f"{path}: expected object")
    difference = set(obj) ^ set(keys)
    require(not difference, f"{path}: missing or unexpected fields {sorted(difference)}")


def expect(actual, expected, path):
    """Closed candidate schema. Reject added survey or release fields at any depth."""
    if isinstance(expected, dict):
        fields(actual, expected, path)
        for key, value in expected.items():
            expect(actual[key], value, f"{path}.{key}")
    else:
        require(type(actual) is type(expected) and actual == expected,
                f"{path}: expected {expected!r}, got {actual!r}")


def check_versions(doc, core):
    require(core["realLineID"] == doc["realLineID"] and core["region"] == doc["region"]
            and core["testDataOnly"] is True, "core identity or testDataOnly changed")
    require(core["mapRevision"] == BASE and core["layoutVersion"] == "quad-core-33-v1",
            "core version mismatch")
    expect(doc["versions"], {
        "crossVersionKey": "stationCode",
        "resolveWithinVersion": ["packName", "stopIndex", "StationID"],
        "maxPurchasesPerRealLine": 1,
        "legacy": {"layoutVersion": "double-33", "mapRevision": BASE, "onSale": True},
        "core": {"layoutVersion": core["layoutVersion"], "mapRevision": BASE, "onSale": False},
        "full": {"layoutVersion": "quad-51-candidate", "mapRevision": "kansai-west-candidate",
                 "onSale": False},
    }, "versions")


def check_constraints(rules):
    expect(rules, {
        "JR-A24": {"separateEntries": ["eastMain", "kusatsuBranch"], "turnback": True},
        "JR-A26": {"expressFaces": "closed"},
        "JR-A28": {"isolatedBranch": True},
        "JR-A30": {"separatePaths": ["main", "koseiBranch", "tunnelApproaches", "shinkansen"],
                   "inferByProximity": False},
        "JR-A64": {
            "fromArrangement": "directional", "toArrangement": "byLine",
            "separateDepotAndBranch": True, "useStationCenter": False,
            "gradeSeparated": True, "sharedNode": False, "crossingExits": [],
            "overTracks": None, "underTracks": None, "startChainageM": None, "transitionLengthM": None,
            "changeoverChainageM": {"D": None, "U": None},
            "trackSurvey": {role: {"electrification": None, "bridgeTunnel": None} for role in TRACKS},
        },
        "JR-A66": {"separateFreightBranch": True, "freightPassengerFaces": False},
        "JR-A68": {"shortTurnPair": "L", "occupiesExpressMain": False, "turnbackLocation": None},
        "JR-A69": {"independentPairAlignments": True},
        "JR-A73": {"transfer": True, "assumeSameDirectionIsland": False},
        "JR-A74": {"arrivalMainTracks": len(TRACKS),
                   "separateRoutes": ["westContinuation", "depot", "positioning", "turnback"],
                   "shinkansenShared": False, "portalID": None},
    }, "constraints")


def check_end(end, first, names):
    fields(end, ["stations", "sections"], f"JR-A{first} extension")
    require(len(end["stations"]) == len(end["sections"]) == len(names),
            f"JR-A{first} extension: expected {len(names)} stations and sections")
    for n, (station, name) in enumerate(zip(end["stations"], names), first):
        code = f"JR-A{n}"
        special = n in (24, 25, 27, 29, 30, 73, 74)
        rapid = n in (64, 68, 70, 71, 73, 74)
        form = "Q-II" if n <= 30 or n == 73 else "Q-I"
        if n in (24, 30, 64, 68, 74):
            form = "Q-X"
        expect(station, {
            "code": code, "ja": name, "zh": name.translate(str.maketrans("瀬浜塩", "瀨濱鹽")),
            "form": form, "stopPairs": ["E", "L"] if special else ["L"],
            "calls": (["S"] if special else []) + (["R"] if rapid else []) + ["P"],
            "evidenceLevel": HYPOTHESIS,
        }, code)
    for section in end["sections"]:
        fields(section, ["fromCode", "toCode", "evidenceLevel"], "candidate section")
        expect(section["evidenceLevel"], HYPOTHESIS, f'{section["fromCode"]}.evidenceLevel')


def stop_indices(stations):
    """Resolve codes through this version's pack labels, ignoring inherited row indices."""
    labels = [s["zh"] for s in stations]
    by_name = {name: index for index, name in enumerate(labels)}
    require(len(by_name) == len(labels), "ambiguous pack station name")
    return {s["code"]: by_name[s["zh"]] for s in stations}


def assemble(doc, core):
    """Return the ordered rows and edges, keeping the B1 station objects at both seams."""
    east, west = doc["east"], doc["west"]
    check_end(east, 24, "草津 南草津 瀬田 石山 膳所 大津 山科".split())
    check_end(west, 64, "兵庫 新長田 鷹取 須磨海浜公園 須磨 塩屋 垂水 舞子 朝霧 明石 西明石".split())
    stations = east["stations"] + core["stations"] + west["stations"]
    sections = east["sections"] + core["sections"] + west["sections"]
    codes = [s["code"] for s in stations]
    require(len(set(codes)) == len(codes), "duplicate station code across extensions and core")
    require(codes == [f"JR-A{n}" for n in range(24, 75)], "non-contiguous JR-A24..JR-A74")
    require(core["orderedStopCodes"] == codes[7:-11], "core orderedStopCodes disagree with stations")
    full_indices = stop_indices(stations)
    for s in core["stations"]:
        require(full_indices[s["code"]] == s["index"] + len(east["stations"]),
                f'{s["code"]}: core stop index does not round-trip')
    require(len(sections) == len(codes) - 1, "expected 50 sections")
    for section, start, end in zip(sections, codes, codes[1:]):
        require((section["fromCode"], section["toCode"]) == (start, end),
                f"broken section: expected {start} -> {end}")
    for station, name in zip((core["stations"][0], core["stations"][-1]), ("京都", "神戶")):
        require(station["zh"] == name and set(TRACKS) <= set(station["trackKeys"]),
                f"{name} seam needs all four main tracks")
    for section in (core["sections"][0], core["sections"][-1]):
        require(section["slotOrder"] == TRACKS, "core seam slotOrder changed")
    expect(doc["assembly"], {
        "stations": len(codes), "sections": len(sections),
        "down": [codes[0], codes[-1]], "up": [codes[-1], codes[0]],
        "throughAt": [core["orderedStopCodes"][0], core["orderedStopCodes"][-1]],
        "mainTracks": TRACKS,
    }, "assembly")
    return stations, sections


def check_map(contract, region, packs, pack):
    expect(contract, {
        "legacyExtent": EXTENT, "oldGames": "retainLayoutAndAnchor", "newGamesOnly": True,
        "newWest": None, "westRule": "floorToTileAfterBuffers", "minTerrainSamples": 1,
        "constructionBufferRequired": True, "requiredEnvelopes": ENVELOPES,
        "outsideExtent": "reject",
        "requiredPacks": ["kansai", "kansai-shiga", "kansai-kyoto", "kansai-hyogo"],
        "reservedPortal": {"id": PORTAL, **SYK},
    }, "mapContract")
    require(region["regionID"] == "jp-kansai" and pack["id"] == packs["base"]["folder"] == "kansai"
            and pack["system"] == packs["system"] == "osakametro", "wrong Kansai map")
    for label, data in (("region", region), ("pack", pack)):
        expect(data["extent"], EXTENT, f"{label}.extent")
    require(not pack.get("earlier") and not pack.get("older"), "legacy anchor history changed")
    require(region["starts"] == pack["starts"], "region and pack starts disagree")
    parts = {p["folder"]: p["prefecture"] for p in packs["parts"]}
    require(len(parts) == len(packs["parts"]) and parts == pack["parts"], "pack parts disagree")
    folders = [packs["base"]["folder"], *parts]
    require(set(contract["requiredPacks"]) <= set(folders), "missing required prefecture pack")
    require({"basemap.pmtiles", "buildings.pmtiles", "road_levels.dat"} <= set(packs["partFiles"]),
            "incomplete partFiles")
    for part in [packs["base"], *packs["parts"]]:
        folder = part["folder"]
        require(part["assetPackID"] == f"mappack-{folder}", f"{folder}: wrong assetPackID")
        box = part["box"]
        require(EXTENT["west"] <= box["west"] < box["east"] <= EXTENT["east"]
                and EXTENT["south"] <= box["south"] < box["north"] <= EXTENT["north"],
                f"{folder}: box outside legacy extent")
        if folder in ("kansai-hyogo", "kansai-kyoto", "kansai-wakayama"):
            require(box["west"] == EXTENT["west"], f"{folder} legacy west changed")
        for name in packs["partFiles"]:
            key = name if folder == pack["id"] else f"{folder}/{name}"
            require(key in pack["files"], f"missing pack file {key}")
    require({"pack.json", "jrwest.json", "station_names.json", "track_lines.geojson",
             "track_stations.geojson", "rail_structures.json", "metro_runs.json"}
            <= set(packs["sharedFiles"]), "incomplete shared rail assets")
    require((set(packs["sharedFiles"]) - {"pack.json"}) <= pack["files"].keys(),
            "shared files missing from pack")
    owners = [p for p in region["portals"] if p["id"] == PORTAL]
    portals = [p for p in pack["borderPortals"] if p["id"] == PORTAL]
    require(len(owners) == len(portals) == 1 and owners[0]["line"] == SYK
            and owners[0]["station"] == "新神戸" and owners[0]["neighbour"] == "jp-sanyo",
            f"{PORTAL} reserved for SYK")
    portal = portals[0]
    require(portal["systemIDs"] == [SYK["system"]] and portal["fromRegion"] == "jp-sanyo"
            and portal["toRegion"] == region["regionID"]
            and (portal["latitude"], portal["longitude"]) == (346978189, 1351523830),
            f"{PORTAL} ownership or location changed")


def check_envelopes(extent, samples):
    """Require every (longitude, latitude) sample, including vehicle and civil works limits."""
    for key in ENVELOPES:
        require(samples.get(key), f"missing envelope: {key}")
    for key, points in samples.items():
        for lon, lat in points:
            require(extent["west"] <= lon <= extent["east"] and extent["south"] <= lat <= extent["north"],
                    f"{key} outside extent")


def proposed_extent(samples, terrain_step, construction_buffer, zoom):
    """W1 dry run. Inputs in degrees, with the west edge snapped out to an XYZ tile."""
    for distance in (terrain_step, construction_buffer):
        require(math.isfinite(distance) and distance > 0, "positive terrain step and buffer required")
    require(type(zoom) is int and 0 <= zoom <= 30, "invalid tile zoom")
    edge = min((lon for points in samples.values() for lon, lat in points), default=None)
    require(edge is not None and math.isfinite(edge), "missing or invalid western edge")
    # Decimal keeps a point exactly on a tile edge on that edge.
    limit = Decimal(str(edge)) - Decimal(str(terrain_step)) - Decimal(str(construction_buffer))
    width = Decimal(360) / (1 << zoom)
    require(-180 <= limit < EXTENT["west"], "invalid western limit")
    west = float((limit + 180) // width * width - 180)
    extent = {**EXTENT, "west": west}
    check_envelopes(extent, samples)
    return extent


def validate(doc, core, region, packs, pack):
    metadata = {"decision": 1370, "region": "jp-kansai", "realLineID": "jrwest:A",
                "testDataOnly": True, "candidateWorkingAssumptions": True,
                "evidenceLevel": HYPOTHESIS, "onSale": False, "verifiedSurvey": None}
    fields(doc, [*metadata, "versions", "assembly", "east", "west", "constraints", "mapContract"],
           "extensions")
    for key, value in metadata.items():
        expect(doc[key], value, key)
    check_versions(doc, core)
    check_constraints(doc["constraints"])
    check_map(doc["mapContract"], region, packs, pack)
    return assemble(doc, core)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--summary", action="store_true", help="show station and section totals")
    args = parser.parse_args()
    try:
        doc, core, region, packs, pack = load_inputs()
        stations, sections = validate(doc, core, region, packs, pack)
    except (OSError, ValueError, KeyError, TypeError, IndexError) as error:
        print(f"jrwest:A contract failed: {error}", file=sys.stderr)
        return 1
    if args.summary:
        print("Part    Stations  Sections  From -> To (including seams)  Evidence")
        for label, part in (("East", doc["east"]), ("Core", core), ("West", doc["west"])):
            edges = part["sections"]
            evidence = "B1 test table" if part is core else doc["evidenceLevel"]
            print(f'{label:6} {len(part["stations"]):9} {len(edges):9}  '
                  f'{edges[0]["fromCode"]} -> {edges[-1]["toCode"]}              {evidence}')
        print(f"Total  {len(stations):9} {len(sections):9}  jrwest:A (test only, full layout off sale)")
        print(f'Legacy west {pack["extent"]["west"]:.2f} | new west pending survey | {PORTAL}: SYK only')
        for name in ("legacy", "core", "full"):
            version = doc["versions"][name]
            print(f'{name:6} {version["layoutVersion"]:20} {version["mapRevision"]}')
    print("jrwest:A extension contracts passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
