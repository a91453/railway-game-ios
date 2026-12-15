#!/usr/bin/env python3
"""Check the Tokaido, Sanyo and Kyushu Shinkansen fleet and depot contract
(decision 1485) against itself, GameCore's regions and border portals, the
game's 3D model keys, and its Swift copy.

    python3 -I tools/japan-corridor/shinkansen_fleet_depot_contracts.py [--check] [--summary] [--pending]

Standard library only, offline. Prints the problems and exits 1 when any check
fails; exits 0 when the contract, the game and the Swift copy agree.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SPEC = HERE / "shinkansen_fleet_depot_spec.json"
REGIONS_SWIFT = ROOT / "Sources" / "GameCore" / "World" / "MultiRegionContracts.swift"
PRESENTATION = ROOT / "Sources" / "GamePresentation"

CORRIDOR_REGIONS = ["jp-tokyo", "jp-nagoya", "jp-kansai", "jp-sanyo", "fukuoka"]
SECTIONS = ["tokaido", "sanyo", "kyushu", "nishiKyushu"]
CORRIDOR_PORTALS = ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
KINDS = {"arrivalDeparture", "stabling", "inspection"}
SOURCES = {"public-single-source", "pending"}
SWIFT_SOURCES = {"publicSingleSource": "public-single-source", "pending": "pending"}


def load_spec(path=SPEC):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


# MARK: - The game, read from its Swift sources


def strings(text):
    return re.findall(r'"([^"]*)"', text)


def ints(text):
    return [int(n) for n in re.findall(r"\d+", text)]


def read_regions(text):
    block = re.search(r"public enum RegionID: String[^{]*\{(.*?)\n\}", text, re.S)
    regions = {}
    for name, raw in re.findall(r"^\s*case (\w+)(?: = \"([^\"]+)\")?\s*$", block.group(1), re.M):
        regions[name] = raw or name
    return regions


def read_portals(text, regions):
    pattern = re.compile(
        r'portal\("([^"]+)", \.(\w+), \.(\w+), [\d_]+, [\d_]+, heading: \d+,\s*\[([^\]]*)\], tunnel: [^,]+, kmh: (\d+)\)'
    )
    return {
        pid: {"from": regions.get(a, a), "to": regions.get(b, b), "systems": strings(systems), "kmh": int(kmh)}
        for pid, a, b, systems, kmh in pattern.findall(text)
    }


def read_model_keys(directory):
    keys = set()
    for path in sorted(directory.glob("Map3D*.swift")):
        keys.update(re.findall(r'public static let key = "(\w+)"', path.read_text(encoding="utf-8")))
    return keys


def read_swift_spec(text, regions):
    def region(name):
        return regions.get(name, name)

    def demands(body):
        return [{"formation": f, "sets": int(n)} for f, n in re.findall(r'\.init\("([^"]+)", (\d+)\)', body)]

    def optional_int(token):
        return None if token == "nil" else int(token)

    spec = {}
    spec["gaugeMm"] = int(re.search(r"gaugeMillimetres: (\d+),", text).group(1))
    requirements = re.search(r"platformRequirements: \[(\.init[^\]]*)\]", text).group(1)
    spec["platformRequirementM"] = [
        {"cars": int(c), "meters": int(m)} for c, m in re.findall(r"\.init\((\d+), (\d+)\)", requirements)
    ]
    spec["tokaidoUniformCars"] = int(re.search(r"tokaidoUniformCars: (\d+),", text).group(1))
    spec["sections"] = [
        {
            "id": sid, "nameJA": name, "systemID": system,
            "network": None if network == "nil" else network.strip('"'),
            "endsJA": strings(ends), "regions": [region(r) for r in re.findall(r"\.(\w+)", rs)],
            "maxKmh": int(kmh), "platformCars": int(cars), "allowedCars": ints(allowed), "portals": strings(portals),
        }
        for sid, name, system, network, ends, rs, kmh, cars, allowed, portals in re.findall(
            r'ShinkansenSectionSpec\(\s*id: \.(\w+), nameJA: "([^"]*)", systemID: "([^"]*)", network: (nil|"[^"]*"), '
            r'endsJA: \[([^\]]*)\],\s*regions: \[([^\]]*)\], maxKmh: (\d+), platformCars: (\d+), allowedCars: \[([^\]]*)\],'
            r'\s*portalIDs: \[([^\]]*)\]',
            text,
        )
    ]
    formations = []
    for match in re.finditer(
        r'ShinkansenFormationSpec\(\s*id: "([^"]+)", series: "([^"]+)", cars: (\d+), lengthDecimetres: (\d+), topKmh: (\d+),'
        r'\s*speeds: \[([^\]]*)\],\s*services: \[([^\]]*)\], operatorsJA: \[([^\]]*)\],\s*model: ([^\n]+)\n',
        text,
    ):
        fid, series, cars, length, top, speeds, services, operators, model = match.groups()
        in_game = re.fullmatch(r'\.inGame\(key: "(\w+)"\)', model.strip())
        pending = re.fullmatch(r'\.pendingNewModel\(proposedKey: "(\w+)", standInKey: (nil|"\w+")\)', model.strip())
        if in_game:
            parsed_model = {"status": "in-game", "key": in_game.group(1)}
        elif pending:
            stand_in = pending.group(2)
            parsed_model = {
                "status": "pending-new-model", "proposedKey": pending.group(1),
                "standInKey": None if stand_in == "nil" else stand_in.strip('"'),
            }
        else:
            parsed_model = {"status": "unreadable", "text": model.strip()}
        formations.append({
            "id": fid, "series": series, "cars": int(cars), "lengthDm": int(length), "topKmh": int(top),
            "speeds": [{"section": s, "kmh": int(k)} for s, k in re.findall(r"\.init\(\.(\w+), (\d+)\)", speeds)],
            "services": strings(services), "operatorsJA": strings(operators), "model": parsed_model,
        })
    spec["formations"] = formations
    spec["portals"] = [
        {"id": pid, "section": section, "from": region(a), "to": region(b), "handoverKmh": int(kmh)}
        for pid, section, a, b, kmh in re.findall(
            r'ShinkansenPortalRule\(portalID: "([^"]+)", section: \.(\w+), fromRegion: \.(\w+), toRegion: \.(\w+), '
            r'handoverKmh: (\d+)\)',
            text,
        )
    ]
    depots = []
    for match in re.finditer(
        r'ShinkansenDepotSpec\(\s*id: "([^"]+)", nameJA: "([^"]*)", operatorJA: "([^"]*)", region: \.(\w+), '
        r'sections: \[([^\]]*)\],\s*accessJA: "([^"]*)",\s*trackGroups: \[(.*?)\n\s*\]\n',
        text, re.S,
    ):
        did, name, operator, reg, sections, access, groups = match.groups()
        depots.append({
            "id": did, "nameJA": name, "operatorJA": operator, "region": region(reg),
            "sections": re.findall(r"\.(\w+)", sections), "accessJA": access,
            "trackGroups": [
                {
                    "id": gid, "kind": kind, "maxCars": optional_int(max_cars), "tracks": optional_int(tracks),
                    "trackNumbers": None if numbers == "nil" else ints(numbers),
                    "trackCountSource": SWIFT_SOURCES.get(source, source),
                }
                for gid, kind, max_cars, tracks, numbers, source in re.findall(
                    r'ShinkansenTrackGroup\(id: "([^"]+)", kind: \.(\w+), maxCars: (nil|\d+), tracks: (nil|\d+), '
                    r'trackNumbers: (nil|\[[^\]]*\]), source: \.(\w+)\)',
                    groups,
                )
            ],
        })
    spec["depots"] = depots
    windows = {
        name: {"start": int(a), "end": int(b)}
        for name, a, b in re.findall(r"(\w+Window): ShinkansenServiceWindow\(startMinute: (\d+), endMinute: (\d+)\)", text)
    }
    spec["windows"] = windows
    spec["overnight"] = [
        {"depot": did, "expected": expected, "lastInbound": demands(last), "firstOutbound": demands(first)}
        for did, expected, last, first in re.findall(
            r'ShinkansenOvernightBalance\(\s*depotID: "([^"]+)", expected: \.(\w+),\s*lastInbound: \[([^\]]*)\],'
            r'\s*firstOutbound: \[([^\]]*)\]',
            text,
        )
    ]
    spec["pendingItems"] = [
        {"id": pid, "scope": scope}
        for pid, scope in re.findall(r'ShinkansenPendingItem\(id: "([^"]+)", scope: "([^"]+)"\)', text)
    ]
    return spec


def load_game(swift_path=None):
    text = REGIONS_SWIFT.read_text(encoding="utf-8")
    regions = read_regions(text)
    swift_file = Path(swift_path) if swift_path else PRESENTATION / "ShinkansenFleetDepotSpec.swift"
    return {
        "regions": regions,
        "portals": read_portals(text, regions),
        "modelKeys": read_model_keys(PRESENTATION),
        "swift": read_swift_spec(swift_file.read_text(encoding="utf-8"), regions),
    }


# MARK: - The rules (the same as ShinkansenFleetDepotSpec's)


def by_id(rows, key="id"):
    return {row[key]: row for row in rows}


def section_of(spec, sid):
    return by_id(spec["sections"]).get(sid)


def formation_of(spec, fid):
    return by_id(spec["formations"]).get(fid)


def speed_on(formation, sid):
    return next((s["kmh"] for s in formation["speeds"] if s["section"] == sid), None)


def can_operate_section(spec, fid, sid):
    formation, section = formation_of(spec, fid), section_of(spec, sid)
    if not formation or not section or speed_on(formation, sid) is None:
        return False
    return formation["cars"] in section["allowedCars"] and formation["cars"] <= section["platformCars"]


def max_speed(spec, fid, region):
    formation = formation_of(spec, fid)
    if not formation:
        return None
    speeds = [
        speed_on(formation, s["id"]) for s in spec["sections"]
        if region in s["regions"] and can_operate_section(spec, fid, s["id"])
    ]
    return max(speeds) if speeds else None


def handover_speed(spec, game, fid, pid):
    portal = game["portals"].get(pid)
    rule = by_id(spec["portals"]).get(pid)
    if not portal or not rule:
        return None
    section = section_of(spec, rule["section"])
    if not section or section["systemID"] not in portal["systems"]:
        return None
    if portal["from"] not in section["regions"] or portal["to"] not in section["regions"]:
        return None
    if not can_operate_section(spec, fid, rule["section"]):
        return None
    return min(speed_on(formation_of(spec, fid), rule["section"]), portal["kmh"])


def can_cross(spec, game, fid, pid):
    return handover_speed(spec, game, fid, pid) is not None


def find_group(spec, gid):
    for depot in spec["depots"]:
        for group in depot["trackGroups"]:
            if group["id"] == gid:
                return depot, group
    return None, None


def serves(spec, depot, fid):
    return any(can_operate_section(spec, fid, sid) for sid in depot["sections"])


def can_stable(spec, fid, gid):
    formation = formation_of(spec, fid)
    depot, group = find_group(spec, gid)
    if not formation or not group or group["kind"] == "inspection" or group["maxCars"] is None:
        return False
    return formation["cars"] <= group["maxCars"] and serves(spec, depot, fid)


def placeable(group):
    return group["kind"] != "inspection" and group["maxCars"] is not None and group["tracks"] is not None


def pending_capacity(group, cars):
    return (group["kind"] != "inspection" and group["maxCars"] is not None and group["tracks"] is None
            and cars <= group["maxCars"])


def assign(spec, demands, depot_id):
    """("ok", plan) or ("error", kind, *details), as assignOvernightStabling."""
    depot = by_id(spec["depots"]).get(depot_id)
    if not depot:
        return ("error", "unknownDepot", depot_id)
    sized = []
    for demand in demands:
        formation = formation_of(spec, demand["formation"])
        if not formation:
            return ("error", "unknownFormation", demand["formation"])
        if demand["sets"] < 0:
            return ("error", "invalidDemand", demand["formation"], demand["sets"])
        if not serves(spec, depot, demand["formation"]):
            return ("error", "formationNotServed", demand["formation"], depot_id)
        sized.append((demand, formation["cars"]))
    ordered = [d for _, d in sorted(enumerate(sized), key=lambda pair: (-pair[1][1], pair[0]))]
    groups = [g for _, g in sorted(
        ((i, g) for i, g in enumerate(depot["trackGroups"]) if placeable(g)), key=lambda pair: (pair[1]["maxCars"], pair[0])
    )]
    free = [g["tracks"] for g in groups]
    plan = []
    for demand, cars in ordered:
        remaining = demand["sets"]
        for index, group in enumerate(groups):
            if remaining <= 0 or cars > group["maxCars"]:
                continue
            taken = min(remaining, free[index])
            if taken <= 0:
                continue
            free[index] -= taken
            remaining -= taken
            plan.append({"formation": demand["formation"], "trackGroup": group["id"], "sets": taken})
        if remaining > 0:
            kind = "capacityPending" if any(pending_capacity(g, cars) for g in depot["trackGroups"]) else "insufficientCapacity"
            return ("error", kind, demand["formation"], remaining)
    return ("ok", plan)


def required_tracks(spec, demands):
    totals = Counter()
    for demand in demands:
        formation = formation_of(spec, demand["formation"])
        if formation:
            totals[formation["cars"]] += demand["sets"]
    return [{"cars": cars, "tracks": totals[cars]} for cars in sorted(totals, reverse=True) if totals[cars] > 0]


def balance(spec, night):
    def totals(rows):
        counter = Counter()
        for row in rows:
            counter[row["formation"]] += row["sets"]
        return counter

    inbound, outbound = totals(night["lastInbound"]), totals(night["firstOutbound"])
    for row in night["lastInbound"] + night["firstOutbound"]:
        if inbound[row["formation"]] != outbound[row["formation"]]:
            return ("notConserved", row["formation"])
    result = assign(spec, night["firstOutbound"], night["depot"])
    if result[0] == "ok":
        return ("balanced", result[1])
    if result[1] == "capacityPending":
        return ("pending", required_tracks(spec, night["firstOutbound"]))
    return ("failed",) + result[1:]


def minutes(clock):
    hours, mins = clock.split(":")
    return int(hours) * 60 + int(mins)


# MARK: - The checks


def check_contract(spec, game):
    problems = []
    add = problems.append

    def unique(names, what):
        for name, count in Counter(names).items():
            if count > 1:
                add(f"{what} {name} appears {count} times")

    if spec.get("decision") != 1485 or spec.get("task") != "SHINKANSEN-FLEET-DEPOT-OPERATIONS-SPEC":
        add("the contract is not decision 1485's")
    if spec["electrification"]["gaugeMm"] != 1435:
        add("gauge is not 1435 mm")
    region_names = set(game["regions"].values())
    for region in CORRIDOR_REGIONS:
        if region not in region_names:
            add(f"RegionID has no {region}")

    unique([s["id"] for s in spec["sections"]], "section")
    unique([f["id"] for f in spec["formations"]], "formation")
    unique([d["id"] for d in spec["depots"]], "depot")
    unique([g["id"] for d in spec["depots"] for g in d["trackGroups"]], "track group")
    unique([p["id"] for p in spec["portals"]], "portal")
    unique([p["id"] for p in spec["pendingItems"]], "pending item")
    requirements = {r["cars"]: r["meters"] for r in spec["platformRequirementM"]}
    if requirements != {6: 160, 8: 210, 16: 410}:
        add(f"platform requirements are {requirements}")
    pending_scopes = {p["scope"] for p in spec["pendingItems"]}
    for item in spec["pendingItems"]:
        if not item.get("detail", "").strip():
            add(f"pending item {item['id']} has no detail")

    # Sections.
    if sorted(s["id"] for s in spec["sections"]) != sorted(SECTIONS):
        add(f"sections are {[s['id'] for s in spec['sections']]}")
    for section in spec["sections"]:
        sid = section["id"]
        for region in section["regions"]:
            if region not in CORRIDOR_REGIONS:
                add(f"{sid} runs in {region}, outside the corridor")
        if not section["regions"]:
            add(f"{sid} has no region")
        for cars in section["allowedCars"]:
            if cars > section["platformCars"]:
                add(f"{sid} allows {cars} cars on {section['platformCars']}-car platforms")
        if section["platformCars"] not in requirements:
            add(f"{sid}: no platform length for {section['platformCars']} cars")
        for pid in section["portals"]:
            rule = by_id(spec["portals"]).get(pid)
            if not rule or rule["section"] != sid:
                add(f"{sid} lists {pid} without a rule")
    tokaido = section_of(spec, "tokaido")
    if tokaido and tokaido["allowedCars"] != [spec["tokaidoUniformCars"]]:
        add(f"tokaido must run only {spec['tokaidoUniformCars']}-car sets, allows {tokaido['allowedCars']}")

    # Formations.
    for formation in spec["formations"]:
        fid = formation["id"]
        need = requirements.get(formation["cars"])
        if need is None:
            add(f"{fid}: no platform length for {formation['cars']} cars")
        elif formation["lengthM"] > need:
            add(f"{fid} ({formation['lengthM']} m) is longer than its {need} m platform")
        if not formation["speeds"]:
            add(f"{fid} runs on no section")
        unique([f"{fid}/{s['section']}" for s in formation["speeds"]], "speed")
        for speed in formation["speeds"]:
            section = section_of(spec, speed["section"])
            if not section:
                add(f"{fid} runs on unknown section {speed['section']}")
                continue
            if speed["kmh"] > formation["topKmh"]:
                add(f"{fid} over its top speed on {speed['section']}")
            if speed["kmh"] > section["maxKmh"]:
                add(f"{fid} over {speed['section']}'s {section['maxKmh']} km/h")
            if not can_operate_section(spec, fid, speed["section"]):
                add(f"{fid} is listed on {speed['section']} but does not fit it")
        model = formation["model"]
        if model["status"] == "in-game":
            if model["key"] not in game["modelKeys"]:
                add(f"{fid}: no model {model['key']} in the game")
        elif model["status"] == "pending-new-model":
            if model["proposedKey"] in game["modelKeys"]:
                add(f"{fid}: {model['proposedKey']} already exists")
            if model.get("standInKey") and model["standInKey"] not in game["modelKeys"]:
                add(f"{fid}: no stand-in {model['standInKey']} in the game")
            if fid not in pending_scopes:
                add(f"{fid}: its model is not in pendingItems")
        else:
            add(f"{fid}: model status {model['status']}")
        if formation["cars"] != spec["tokaidoUniformCars"] and can_operate_section(spec, fid, "tokaido"):
            add(f"{fid} ({formation['cars']} cars) may run on the Tokaido")
        if not any(can_stable(spec, fid, g["id"]) for d in spec["depots"] for g in d["trackGroups"]):
            add(f"{fid} has no depot track that takes it")

    # Portals, against GameCore's BorderPortalCatalog.
    if sorted(p["id"] for p in spec["portals"]) != sorted(CORRIDOR_PORTALS):
        add(f"portals are {[p['id'] for p in spec['portals']]}")
    for rule in spec["portals"]:
        portal = game["portals"].get(rule["id"])
        if not portal:
            add(f"{rule['id']} is not in BorderPortalCatalog")
            continue
        if (portal["from"], portal["to"]) != (rule["from"], rule["to"]):
            add(f"{rule['id']} joins {portal['from']}–{portal['to']} in BorderPortalCatalog, not {rule['from']}–{rule['to']}")
        if portal["kmh"] != rule["handoverKmh"]:
            add(f"{rule['id']} hands over at {portal['kmh']} km/h in BorderPortalCatalog")
        section = section_of(spec, rule["section"])
        if section:
            if section["systemID"] not in portal["systems"]:
                add(f"{rule['id']} is not on {section['systemID']}")
            if rule["from"] not in section["regions"] or rule["to"] not in section["regions"]:
                add(f"{rule['id']} leaves {rule['section']}'s regions")
            if rule["id"] not in section["portals"]:
                add(f"{rule['section']} does not list {rule['id']}")
    systems = {s["systemID"] for s in spec["sections"]}
    for pid, portal in game["portals"].items():
        if systems & set(portal["systems"]) and pid not in by_id(spec["portals"]):
            add(f"{pid} has no rule")

    # Depots.
    for region in CORRIDOR_REGIONS:
        if not any(d["region"] == region for d in spec["depots"]):
            add(f"{region} has no depot")
    for depot in spec["depots"]:
        did = depot["id"]
        if depot["region"] not in CORRIDOR_REGIONS:
            add(f"{did} is in {depot['region']}, outside the corridor")
        if not any(depot["region"] in (section_of(spec, s) or {}).get("regions", []) for s in depot["sections"]):
            add(f"{did} is in {depot['region']}, off its sections")
        longest = max([(section_of(spec, s) or {}).get("platformCars", 0) for s in depot["sections"]] or [0])
        for group in depot["trackGroups"]:
            gid = group["id"]
            if group["kind"] not in KINDS:
                add(f"{gid}: kind {group['kind']}")
            if group["trackCountSource"] not in SOURCES:
                add(f"{gid}: source {group['trackCountSource']}")
            if group["maxCars"] is not None and group["maxCars"] > longest:
                add(f"{gid} takes {group['maxCars']} cars, longer than its sections run")
            if group["trackNumbers"] is not None and len(group["trackNumbers"]) != group["tracks"]:
                add(f"{gid} numbers {len(group['trackNumbers'])} tracks, counts {group['tracks']}")
            if (group["tracks"] is None) != (group["trackCountSource"] == "pending"):
                add(f"{gid}: a count must be pending exactly when it is unknown")
            if group["kind"] != "inspection" and (group["maxCars"] is None or group["tracks"] is None) and gid not in pending_scopes:
                add(f"{gid} is unknown but not in pendingItems")

    # Forbidden runs, crossings and stabling.
    for row in spec["forbidden"]["runs"]:
        if can_operate_section(spec, row["formation"], row["section"]):
            add(f"{row['formation']} may run on {row['section']}: {row['reason']}")
    for row in spec["forbidden"]["crossings"]:
        if can_cross(spec, game, row["formation"], row["portal"]):
            add(f"{row['formation']} may pass {row['portal']}")
    for row in spec["forbidden"]["stabling"]:
        if can_stable(spec, row["formation"], row["trackGroup"]):
            add(f"{row['formation']} may stand on {row['trackGroup']}")

    # The night.
    night = spec["overnight"]
    last_in = (minutes(night["lastInboundWindow"]["start"]), minutes(night["lastInboundWindow"]["end"]))
    first_out = (minutes(night["firstOutboundWindow"]["start"]), minutes(night["firstOutboundWindow"]["end"]))
    if not (first_out[0] < first_out[1] <= last_in[0] < last_in[1] <= 1440):
        add("the last-in and first-out windows are out of order")
    if night.get("basis") != "game-baseline" or "overnight" not in pending_scopes:
        add("the overnight counts must be marked as the game's baseline and pending")
    unique([n["depot"] for n in night["depots"]], "overnight depot")
    for entry in night["depots"]:
        did = entry["depot"]
        if did not in by_id(spec["depots"]):
            add(f"overnight names no depot {did}")
            continue
        outcome = balance(spec, entry)
        if outcome[0] != entry["expected"]:
            add(f"{did} is {outcome}, expected {entry['expected']}")
            continue
        if outcome[0] == "balanced" and entry.get("expectedPlan") != outcome[1]:
            add(f"{did}'s plan is {outcome[1]}, the contract says {entry.get('expectedPlan')}")
        if outcome[0] == "pending" and entry.get("requiredMinimumTracks") != outcome[1]:
            add(f"{did} needs {outcome[1]}, the contract says {entry.get('requiredMinimumTracks')}")

    problems.extend(check_swift(spec, game["swift"]))
    return problems


def expected_swift(spec):
    """The contract in the shape read_swift_spec reads the Swift copy in."""
    night = spec["overnight"]

    def window(w):
        return {"start": minutes(w["start"]), "end": minutes(w["end"])}

    return {
        "gaugeMm": spec["electrification"]["gaugeMm"],
        "platformRequirementM": spec["platformRequirementM"],
        "tokaidoUniformCars": spec["tokaidoUniformCars"],
        "sections": [{k: s[k] for k in (
            "id", "nameJA", "systemID", "network", "endsJA", "regions", "maxKmh", "platformCars", "allowedCars", "portals"
        )} for s in spec["sections"]],
        "formations": [{
            "id": f["id"], "series": f["series"], "cars": f["cars"], "lengthDm": round(f["lengthM"] * 10),
            "topKmh": f["topKmh"], "speeds": f["speeds"], "services": f["services"], "operatorsJA": f["operatorsJA"],
            "model": f["model"],
        } for f in spec["formations"]],
        "portals": spec["portals"],
        "depots": [{k: d[k] for k in ("id", "nameJA", "operatorJA", "region", "sections", "accessJA", "trackGroups")}
                   for d in spec["depots"]],
        "windows": {"lastInboundWindow": window(night["lastInboundWindow"]),
                    "firstOutboundWindow": window(night["firstOutboundWindow"])},
        "overnight": [{k: n[k] for k in ("depot", "expected", "lastInbound", "firstOutbound")} for n in night["depots"]],
        "pendingItems": [{"id": p["id"], "scope": p["scope"]} for p in spec["pendingItems"]],
    }


def check_swift(spec, swift):
    problems = []
    expected = expected_swift(spec)
    for key, want in expected.items():
        got = swift.get(key)
        if isinstance(want, list) and isinstance(got, list):
            if len(got) != len(want):
                problems.append(f"Swift {key}: {len(got)} rows, the contract {len(want)}")
            for index, (a, b) in enumerate(zip(got, want)):
                if a != b:
                    name = b.get("id") or b.get("depot") or index
                    problems.append(f"Swift {key} {name} differs from the contract: {a} != {b}")
        elif got != want:
            problems.append(f"Swift {key} differs from the contract: {got} != {want}")
    return problems


# MARK: - Output


def summary(spec, game):
    lines = ["Sections:"]
    for s in spec["sections"]:
        lines.append(f"  {s['id']:<12} {s['nameJA']} {'/'.join(s['regions'])} ≤{s['maxKmh']} km/h, "
                     f"{s['platformCars']}-car platforms, allows {s['allowedCars']}")
    lines.append("Formations:")
    for f in spec["formations"]:
        sections = ", ".join(f"{s['section']} {s['kmh']}" for s in f["speeds"])
        model = f["model"].get("key") or f"pending {f['model']['proposedKey']} (drawn as {f['model'].get('standInKey')})"
        crosses = [p for p in CORRIDOR_PORTALS if can_cross(spec, game, f["id"], p)]
        lines.append(f"  {f['id']:<18} {f['cars']:>2} cars {f['lengthM']:>6} m  {sections}; model {model}; portals {crosses}")
    lines.append("Depots:")
    for d in spec["depots"]:
        groups = ", ".join(
            f"{g['id']}({g['kind']}, ≤{g['maxCars'] if g['maxCars'] is not None else '?'} cars × "
            f"{g['tracks'] if g['tracks'] is not None else '?'}, {g['trackCountSource']})" for g in d["trackGroups"]
        )
        lines.append(f"  {d['id']:<15} {d['region']:<10} {d['nameJA']}: {groups}")
    lines.append("Overnight (game baseline):")
    for entry in spec["overnight"]["depots"]:
        lines.append(f"  {entry['depot']:<15} {balance(spec, entry)}")
    return "\n".join(lines)


def pending_report(spec):
    return "\n".join(f"{p['id']} [{p['scope']}]: {p['detail']}" for p in spec["pendingItems"])


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="check the contract (the default)")
    parser.add_argument("--summary", action="store_true", help="print the sections, formations, depots and nights")
    parser.add_argument("--pending", action="store_true", help="print what the contract leaves open")
    options = parser.parse_args(arguments)
    spec = load_spec()
    game = load_game()
    problems = check_contract(spec, game)
    if options.summary:
        print(summary(spec, game))
    if options.pending:
        print(pending_report(spec))
    for problem in problems:
        print(f"PROBLEM: {problem}")
    if problems:
        print(f"{len(problems)} problem(s)")
        return 1
    print(f"OK: {len(spec['formations'])} formations, {len(spec['sections'])} sections, {len(spec['portals'])} portals, "
          f"{len(spec['depots'])} depots, {len(spec['overnight']['depots'])} nights, {len(spec['pendingItems'])} pending items")
    return 0


if __name__ == "__main__":
    sys.exit(main())
