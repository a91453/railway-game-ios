#!/usr/bin/env python3
"""Decision 1574: audits the Hokuriku Phase 5 network contract,
Sources/GamePresentation/HokurikuPhase5NetworkSpec.swift.

Standard library only. Reads, never writes:

- the spec's Swift source, whose rows (stations, lines, supply boundaries,
  vehicles, services, depots, region boxes, reference cases, scenarios and
  pending items) and constants it parses;
- Sources/GamePresentation/TractionPowerNeutralSectionSpec.swift (decision
  1501), so the supplies are its ElectrificationSystem cases and every
  `ref1501` names one of its boundaries;
- Sources/GamePresentation/NagoyaWave1WiringSpec.swift, so the legacy box is
  the `jp-hokuriku` box written there;
- Sources/GameCore/World/MultiRegionContracts.swift, so the south portal of
  `jp-hokuriku` lies in the box.

It holds the rows to the same rules as HokurikuPhase5NetworkEngine.problems,
runs its own copy of the engine on every reference case and scenario, and
builds the same canonical text and 64-bit FNV-1a digest.

Usage:
  python3 -I tools/japan-corridor/hokuriku_phase5_network_audit.py --check
  python3 -I tools/japan-corridor/hokuriku_phase5_network_audit.py --selftest
  python3 -I tools/japan-corridor/hokuriku_phase5_network_audit.py --pending
  python3 -I tools/japan-corridor/hokuriku_phase5_network_audit.py --digest
"""

import argparse
import copy
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PRESENTATION = ROOT / "Sources/GamePresentation"
SPEC_SWIFT = PRESENTATION / "HokurikuPhase5NetworkSpec.swift"
ENGINE_SWIFT = PRESENTATION / "HokurikuPhase5NetworkEngine.swift"
TRACTION_SWIFT = PRESENTATION / "TractionPowerNeutralSectionSpec.swift"
NAGOYA_SWIFT = PRESENTATION / "NagoyaWave1WiringSpec.swift"
REGIONS_SWIFT = ROOT / "Sources/GameCore/World/MultiRegionContracts.swift"
TEST_SWIFT = ROOT / "Tests/GamePresentationTests/HokurikuPhase5NetworkTests.swift"
DECISION_MD = ROOT / "docs/decisions/1574.md"

DECISION = 1574
FNV_OFFSET = 0xCBF29CE484222325
FNV_PRIME = 0x100000001B3
MASK = (1 << 64) - 1

# ElectrificationSystem (decision 1501): current, volts, hertz.
SYSTEMS = {
    "dc1500Overhead": ("dc", 1500, 0),
    "dc750ThirdRail": ("dc", 750, 0),
    "dc600ThirdRail": ("dc", 600, 0),
    "dc750LightRail": ("dc", 750, 0),
    "dc600Tramway": ("dc", 600, 0),
    "ac20k50Hz": ("ac", 20000, 50),
    "ac20k60Hz": ("ac", 20000, 60),
    "ac25k50Hz": ("ac", 25000, 50),
    "ac25k60Hz": ("ac", 25000, 60),
    "nonElectrified": ("none", 0, 0),
}
# Written split so this file does not hold the words it looks for.
FORBIDDEN_WORDS = ["@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets-" + "private",
                   "railway-reference-" + "private", "duet-" + "ultra", "Swift" + "RailMac", "update" + "/",
                   "reference" + "_snapshot", "rail-" + "reference", "site_archive" + "_clean"]

ROW_TYPES = {
    "stations": "HokurikuPhase5Station",
    "lines": "HokurikuPhase5Line",
    "boundaries": "HokurikuPhase5Boundary",
    "vehicles": "HokurikuPhase5Vehicle",
    "services": "HokurikuPhase5Service",
    "depots": "HokurikuPhase5Depot",
    "boxes": "HokurikuPhase5RegionBox",
    "cases": "HokurikuPhase5ReferenceCase",
    "scenarios": "HokurikuPhase5Scenario",
    "pending": "HokurikuPhase5PendingItem",
}


# MARK: - Parsing the Swift rows


def split_top(text):
    """Splits on commas outside quotes, brackets and parentheses."""
    parts, depth, quote, current = [], 0, False, []
    for char in text:
        if char == '"':
            quote = not quote
        elif not quote:
            if char in "([":
                depth += 1
            elif char in ")]":
                depth -= 1
            elif char == "," and depth == 0:
                parts.append("".join(current).strip())
                current = []
                continue
        current.append(char)
    tail = "".join(current).strip()
    if tail:
        parts.append(tail)
    return parts


def parse_value(text):
    text = text.strip()
    if text.startswith('"') and text.endswith('"'):
        return text[1:-1]
    if text.startswith("[") and text.endswith("]"):
        return [parse_value(item) for item in split_top(text[1:-1])]
    if text == "nil":
        return None
    if text in ("true", "false"):
        return text == "true"
    if text.startswith("."):
        return text[1:]
    if re.fullmatch(r"-?[\d_]+", text):
        return int(text.replace("_", ""))
    raise ValueError(f"cannot read Swift value {text!r}")


def parse_call(inner):
    row = {}
    for part in split_top(inner):
        match = re.match(r"^(\w+):\s*(.*)$", part, re.S)
        if not match:
            raise ValueError(f"unlabelled value {part!r}")
        row[match.group(1)] = parse_value(match.group(2))
    return row


def rows(text, constructor):
    pattern = r"^\s*" + re.escape(constructor) + r"\((.*)\),\s*$"
    return [parse_call(match.group(1)) for match in re.finditer(pattern, text, re.M)]


def constant(text, name):
    match = re.search(r"public static let " + name + r"(?:: [\w.]+)? = ([^\n]+)", text)
    if not match:
        raise ValueError(f"no constant {name}")
    raw = match.group(1).strip()
    if raw.startswith('"'):
        return raw.strip('"')
    if raw.startswith("0x"):
        return int(raw.replace("_", ""), 16)
    if "." in raw:
        return raw.rsplit(".", 1)[1]
    return int(raw.replace("_", ""))


def load_spec(path=SPEC_SWIFT):
    text = Path(path).read_text(encoding="utf-8")
    spec = {key: rows(text, name) for key, name in ROW_TYPES.items()}
    for name in ("decision", "task", "regionID", "tsurugaFromTokyoTenthKm", "designKmh", "shinkansenGaugeMm",
                 "conventionalGaugeMm", "shinkansenCars", "metresPerDegreeLongitude", "chosenEastEdge",
                 "expectedDigest"):
        spec[name] = constant(text, name)
    return spec


# MARK: - The engine, as Swift computes it


def find(items, identifier):
    return next((item for item in items if item["id"] == identifier), None)


def overtake(spec, station_id, fast_stops):
    station = find(spec["stations"], station_id)
    if station is None:
        return "unknown:station-" + station_id
    if station["isTerminal"]:
        return "forbidden:terminal"
    if fast_stops:
        return "bothStop" if station["tracks"] >= 4 else "forbidden:noPassingTrack"
    return "passThrough" if station["passingTracks"] >= 2 else "forbidden:noPassingTrack"


def plan(spec, fast_id, slow_id, station_id):
    fast, slow = find(spec["services"], fast_id), find(spec["services"], slow_id)
    if fast is None:
        return "unknown:service-" + fast_id
    if slow is None:
        return "unknown:service-" + slow_id
    if find(spec["stations"], station_id) is None:
        return "unknown:station-" + station_id
    if station_id not in slow["stops"]:
        return "invalid:slowPasses"
    return overtake(spec, station_id, station_id in fast["stops"])


def run(spec, vehicle_id, line_id):
    vehicle, line = find(spec["vehicles"], vehicle_id), find(spec["lines"], line_id)
    if vehicle is None:
        return "unknown:vehicle-" + vehicle_id
    if line is None:
        return "unknown:line-" + line_id
    if vehicle["gaugeMm"] != line["gaugeMm"]:
        return f"blocked:gauge-{line['gaugeMm']}"
    if vehicle["selfPowered"]:
        return "selfPowered"
    if line["power"] == "nonElectrified":
        return "blocked:noWire"
    return "ok" if line["power"] in vehicle["systems"] else "blocked:system-" + line["power"]


def cross(spec, vehicle_id, boundary_id):
    vehicle, boundary = find(spec["vehicles"], vehicle_id), find(spec["boundaries"], boundary_id)
    if vehicle is None:
        return "unknown:vehicle-" + vehicle_id
    if boundary is None:
        return "unknown:boundary-" + boundary_id
    if vehicle["gaugeMm"] != boundary["gaugeMm"]:
        return f"blocked:gauge-{boundary['gaugeMm']}"
    if vehicle["selfPowered"]:
        return "selfPowered"
    for side in (boundary["sideA"], boundary["sideB"]):
        if side not in vehicle["systems"]:
            return "blocked:system-" + side
    return "coast" if boundary["kind"] == "acDcDeadSection" else "groundSwitched"


PASSING = {"ok", "selfPowered", "coast", "groundSwitched"}


def route(spec, vehicle_id, items):
    for item in items:
        if item.startswith("line:"):
            verdict = run(spec, vehicle_id, item[5:])
        elif item.startswith("boundary:"):
            verdict = cross(spec, vehicle_id, item[9:])
        else:
            verdict = "unknown:item-" + item
        if verdict not in PASSING:
            return verdict
    return "ok"


def placement(spec, lat, lon, box):
    within = box["southMicroDeg"] <= lat <= box["northMicroDeg"]
    if within and box["westMicroDeg"] <= lon <= box["eastMicroDeg"]:
        return "inside"
    if within and lon > box["eastMicroDeg"]:
        return f"beyondEast:{(lon - box['eastMicroDeg']) * spec['metresPerDegreeLongitude'] // 1_000_000}"
    return "outside"


def station_placement(spec, station_id, extended):
    station = find(spec["stations"], station_id)
    box = find(spec["boxes"], "extended" if extended else "legacy")
    if station is None or box is None:
        return "outside"
    return placement(spec, station["latMicroDeg"], station["lonMicroDeg"], box)


def evaluate_case(spec, row):
    kind = row["kind"]
    if kind == "overtake":
        return overtake(spec, row["target"], row["flag"])
    if kind == "line":
        return run(spec, row["subject"], row["target"])
    if kind == "boundary":
        return cross(spec, row["subject"], row["target"])
    if kind == "region":
        return station_placement(spec, row["target"], row["flag"])
    return "unknown:kind-" + kind


def evaluate_scenario(spec, row):
    kind = row["kind"]
    if kind == "plan":
        if not row["targets"]:
            return "unknown:station-"
        return plan(spec, row["subject"], row["other"], row["targets"][0])
    if kind == "route":
        return route(spec, row["subject"], row["targets"])
    if kind == "regionSweep":
        count = sum(1 for s in spec["stations"] if station_placement(spec, s["id"], row["flag"]) == "inside")
        return f"inside:{count}"
    return "unknown:kind-" + kind


# MARK: - The checker, in HokurikuPhase5NetworkEngine.problems' order


def is_hiragana(text):
    return bool(text) and all(0x3041 <= ord(char) <= 0x3096 for char in text)


def is_printable_ascii(text):
    return bool(text) and all(0x20 <= ord(char) <= 0x7E for char in text)


def reading_problems(station):
    found = []
    sid = station["id"]
    if not is_hiragana(station["kana"]):
        found.append("kana:" + sid)
    override = station["kanaOverride"] or ""
    if station["ttsRiskJa"] != "low" and not override:
        found.append("kanaOverride:" + sid)
    elif override and (not is_hiragana(override) or override != station["kana"]):
        found.append("kanaOverride:" + sid)
    for reading in station["misreadings"]:
        if not is_hiragana(reading) or reading == station["kana"]:
            found.append("misreading:" + sid)
    if not is_printable_ascii(station["enDisplay"]):
        found.append("enDisplay:" + sid)
    if station["zhPending"] and station["ttsRiskZh"] != "high":
        found.append("zhPending:" + sid)
    return found


def problems(spec):
    found = []
    station_ids = [s["id"] for s in spec["stations"]]
    line_ids = [line["id"] for line in spec["lines"]]
    extended = find(spec["boxes"], "extended")

    if len(spec["stations"]) != 10:
        found.append(f"stationCount:{len(spec['stations'])}")
    seen, previous = set(), -1
    for index, s in enumerate(spec["stations"]):
        sid = s["id"]
        if sid in seen:
            found.append("duplicateStation:" + sid)
        seen.add(sid)
        first_ok = index > 0 or s["tenthKmFromTsuruga"] == 0
        if not first_ok or s["tenthKmFromTsuruga"] <= previous:
            found.append("distanceOrder:" + sid)
        previous = s["tenthKmFromTsuruga"]
        if s["tenthKmFromTsuruga"] + s["tenthKmFromTokyo"] != spec["tsurugaFromTokyoTenthKm"]:
            found.append("tokyoDistance:" + sid)
        if len(s["trackNumbers"]) != s["tracks"] or len(set(s["trackNumbers"])) != s["tracks"]:
            found.append("trackNumbers:" + sid)
        form_tracks = s["platforms"] * 2 if s["form"] == "island" else s["platforms"]
        if s["platforms"] < 1 or s["tracks"] != form_tracks:
            found.append("platformForm:" + sid)
        if s["passingTracks"] not in (0, 2) or (s["isTerminal"] and s["passingTracks"] > 0):
            found.append("passingTracks:" + sid)
        if s["isTerminal"] != (index == 0):
            found.append("terminal:" + sid)
        if s["hour14DownMin"] < 1 or s["hour14DownMin"] > s["hour14DownMax"]:
            found.append("hour14:" + sid)
        found += reading_problems(s)
        for line in s["interchanges"]:
            if line not in line_ids:
                found.append("interchange:" + sid)
        if extended is not None and placement(spec, s["latMicroDeg"], s["lonMicroDeg"], extended) != "inside":
            found.append("outsideExtended:" + sid)
    tsuruga, kanazawa = find(spec["stations"], "tsuruga"), find(spec["stations"], "kanazawa")
    if tsuruga and kanazawa and tsuruga["hour14DownMax"] != kanazawa["hour14DownMax"]:
        found.append("hour14Balance:kanazawa")

    seen = set()
    last_tenth_km = spec["stations"][-1]["tenthKmFromTsuruga"] if spec["stations"] else 0
    for line in spec["lines"]:
        lid = line["id"]
        if lid in seen:
            found.append("duplicateLine:" + lid)
        seen.add(lid)
        if line["kind"] == "shinkansen":
            if (line["gaugeMm"] != spec["shinkansenGaugeMm"] or line["power"] != "ac25k60Hz"
                    or line["designKmh"] != spec["designKmh"] or line["tenthKm"] != last_tenth_km):
                found.append("shinkansenLine:" + lid)
        elif line["gaugeMm"] != spec["conventionalGaugeMm"]:
            found.append("gauge:" + lid)
        if line["kind"] == "thirdSector" and line["power"] != "ac20k60Hz":
            found.append("thirdSectorPower:" + lid)
        if line["kind"] == "tram" and line["power"] != "dc600Tramway":
            found.append("tramPower:" + lid)
        if line["tenthKm"] <= 0:
            found.append("length:" + lid)

    chain_side = "ac25k50Hz"
    for b in spec["boundaries"]:
        bid = b["id"]
        a_sys, b_sys = SYSTEMS[b["sideA"]], SYSTEMS[b["sideB"]]
        if b["sideA"] == b["sideB"]:
            found.append("sameSides:" + bid)
        if b["line"] != "hokuriku-shinkansen" and b["line"] not in line_ids:
            found.append("boundaryLine:" + bid)
        if b["kind"] == "acDcDeadSection":
            if {a_sys[0], b_sys[0]} != {"ac", "dc"} or b["gaugeMm"] != spec["conventionalGaugeMm"]:
                found.append("deadSectionSides:" + bid)
            if b["certainty"] == "sourced" and b["metresFromStation"] is None:
                found.append("boundaryPlace:" + bid)
        else:
            both = a_sys[1] == 25000 and b_sys[1] == 25000
            if not both or a_sys[2] == b_sys[2] or b["gaugeMm"] != spec["shinkansenGaugeMm"]:
                found.append("changeoverSides:" + bid)
            if b["sideA"] != chain_side:
                found.append("changeoverChain:" + bid)
            chain_side = b["sideB"]
            listed = any(p["scope"] == bid and p["field"] == "tenthKmFromTokyo" for p in spec["pending"])
            if b["tenthKmFromTokyo"] is None and not listed:
                found.append("unlistedPending:" + bid)
    phase5 = next((line for line in spec["lines"] if line["kind"] == "shinkansen"), None)
    if phase5 is not None and chain_side != phase5["power"]:
        found.append("changeoverChain:end")

    seen = set()
    for v in spec["vehicles"]:
        vid = v["id"]
        if vid in seen:
            found.append("duplicateVehicle:" + vid)
        seen.add(vid)
        if v["selfPowered"] != (len(v["systems"]) == 0):
            found.append("vehicleSystems:" + vid)
        if v["gaugeMm"] not in (spec["shinkansenGaugeMm"], spec["conventionalGaugeMm"]) or v["cars"] < 1:
            found.append("gauge:" + vid)
        if ("ac25k50Hz" in v["systems"] and "ac25k60Hz" in v["systems"]
                and (v["cars"] != spec["shinkansenCars"] or v["maxKmh"] < spec["designKmh"])):
            found.append("shinkansenSet:" + vid)

    for service in spec["services"]:
        indices = [station_ids.index(stop) if stop in station_ids else -1 for stop in service["stops"]]
        ascending = all(a < b for a, b in zip(indices, indices[1:]))
        if -1 in indices or not ascending or not service["stops"] or service["stops"][0] != "tsuruga":
            found.append("serviceStops:" + service["id"])

    for depot in spec["depots"]:
        station = find(spec["stations"], depot["nearStation"])
        if station is None:
            found.append("depotStation:" + depot["id"])
            continue
        if depot["accessTrack"] is not None and depot["accessTrack"] not in station["trackNumbers"]:
            found.append("depotAccess:" + depot["id"])
        if depot["fleetCars"] != depot["fleetSets"] * spec["shinkansenCars"]:
            found.append("depotFleet:" + depot["id"])

    legacy = find(spec["boxes"], "legacy")
    if legacy is not None and extended is not None:
        if (legacy["southMicroDeg"] != extended["southMicroDeg"] or legacy["northMicroDeg"] != extended["northMicroDeg"]
                or legacy["westMicroDeg"] != extended["westMicroDeg"] or extended["eastMicroDeg"] < legacy["eastMicroDeg"]):
            found.append("regionBox:extended")
    else:
        found.append("regionBox:missing")

    if len(spec["cases"]) != 16:
        found.append(f"caseCount:{len(spec['cases'])}")
    seen = set()
    for row in spec["cases"]:
        if row["id"] in seen:
            found.append("duplicateCase:" + row["id"])
        seen.add(row["id"])
        if evaluate_case(spec, row) != row["expected"]:
            found.append("case:" + row["id"])
    if len(spec["scenarios"]) != 12:
        found.append(f"scenarioCount:{len(spec['scenarios'])}")
    seen = set()
    for row in spec["scenarios"]:
        if row["id"] in seen:
            found.append("duplicateScenario:" + row["id"])
        seen.add(row["id"])
        if evaluate_scenario(spec, row) != row["expected"]:
            found.append("scenario:" + row["id"])

    known = set(station_ids + line_ids + [b["id"] for b in spec["boundaries"]]
                + [d["id"] for d in spec["depots"]] + ["contract", "vehicles"])
    for item in spec["pending"]:
        if item["scope"] not in known:
            found.append("pendingScope:" + item["scope"])
    return found


# MARK: - Canonical text and digest


def flag(value):
    return "1" if value else "0"


def opt(value):
    return "-" if value is None else str(value)


def joined(values):
    return ",".join(str(value) for value in values)


def canonical_text(spec):
    out = [
        f"hokuriku-phase5|{spec['decision']}|{spec['task']}|{spec['regionID']}",
        "|".join(["constants", str(spec["tsurugaFromTokyoTenthKm"]), str(spec["designKmh"]),
                  str(spec["shinkansenGaugeMm"]), str(spec["conventionalGaugeMm"]), str(spec["shinkansenCars"]),
                  str(spec["metresPerDegreeLongitude"]), spec["chosenEastEdge"]]),
    ]
    for r in spec["stations"]:
        out.append("|".join(["station", r["id"], r["nameJa"], r["nameZh"], r["kana"], r["enDisplay"],
                             str(r["tenthKmFromTsuruga"]), str(r["tenthKmFromTokyo"]), str(r["latMicroDeg"]),
                             str(r["lonMicroDeg"]), r["form"], str(r["platforms"]), str(r["tracks"]),
                             str(r["passingTracks"]), joined(r["trackNumbers"]), flag(r["isTerminal"]),
                             str(r["hour14DownMin"]), str(r["hour14DownMax"]), r["ttsRiskJa"], r["ttsRiskZh"],
                             r["kanaOverride"] if r["kanaOverride"] is not None else "-", joined(r["misreadings"]),
                             flag(r["zhPending"]), joined(r["jrNumbers"]), joined(r["stopCodes"]),
                             joined(r["interchanges"]), str(r["platformAboveGroundM"]), str(r["buildingHeightM"])]))
    for r in spec["lines"]:
        out.append("|".join(["line", r["id"], r["nameJa"], r["nameZh"], r["kind"], str(r["gaugeMm"]), r["power"],
                             str(r["tenthKm"]), str(r["designKmh"]), r["certainty"]]))
    for r in spec["boundaries"]:
        out.append("|".join(["boundary", r["id"], r["nameJa"], r["kind"], r["line"], r["sideA"], r["sideB"],
                             str(r["gaugeMm"]), opt(r["tenthKmFromTokyo"]), opt(r["metresFromStation"]),
                             opt(r["metresFromPortal"]), flag(r["insidePhase5"]), r["certainty"],
                             r["ref1501"] if r["ref1501"] is not None else "-"]))
    for r in spec["vehicles"]:
        out.append("|".join(["vehicle", r["id"], r["nameJa"], str(r["gaugeMm"]), joined(r["systems"]),
                             flag(r["selfPowered"]), str(r["maxKmh"]), str(r["cars"])]))
    for r in spec["services"]:
        out.append("|".join(["service", r["id"], r["nameJa"], joined(r["stops"]), r["certainty"]]))
    for r in spec["depots"]:
        out.append("|".join(["depot", r["id"], r["nameJa"], r["nearStation"], str(r["tenthKmOffset"]), r["direction"],
                             opt(r["accessTrack"]), str(r["storageTracks"]), str(r["capacitySets"]),
                             str(r["fleetSets"]), str(r["fleetCars"]), r["certainty"]]))
    for r in spec["boxes"]:
        out.append("|".join(["box", r["id"], str(r["southMicroDeg"]), str(r["northMicroDeg"]),
                             str(r["westMicroDeg"]), str(r["eastMicroDeg"])]))
    for r in spec["cases"]:
        out.append("|".join(["case", r["id"], r["kind"], r["subject"], r["target"], flag(r["flag"]), r["expected"]]))
    for r in spec["scenarios"]:
        out.append("|".join(["scenario", r["id"], r["titleZh"], r["kind"], r["subject"], r["other"],
                             joined(r["targets"]), flag(r["flag"]), r["expected"]]))
    for r in spec["pending"]:
        out.append("|".join(["pending", r["scope"], r["field"]]))
    return "\n".join(out)


def fnv1a64(text):
    value = FNV_OFFSET
    for byte in text.encode("utf-8"):
        value ^= byte
        value = (value * FNV_PRIME) & MASK
    return value


def pending_assumptions(spec):
    items = [(p["scope"], p["field"]) for p in spec["pending"]]
    items += [(r["id"], "row") for r in spec["lines"] if r["certainty"] == "pending"]
    items += [(r["id"], "row") for r in spec["boundaries"] if r["certainty"] == "pending"]
    items += [(r["id"], "stops") for r in spec["services"] if r["certainty"] == "pending"]
    return items


# MARK: - Cross-checks with the files beside it


def cross_checks(spec):
    found = []
    traction = TRACTION_SWIFT.read_text(encoding="utf-8")
    block = re.search(r"public enum ElectrificationSystem\b[^{]*\{\n(.*?)^\}", traction, re.S | re.M)
    cases = re.findall(r"^    case (\w+)\s*$", block.group(1), re.M) if block else []
    if sorted(cases) != sorted(SYSTEMS):
        found.append("decision 1501's ElectrificationSystem cases differ: " + ", ".join(cases))
    for b in spec["boundaries"]:
        for side in (b["sideA"], b["sideB"]):
            if side not in SYSTEMS:
                found.append(f"{b['id']}: supply {side} is not an ElectrificationSystem case")
        if b["ref1501"] is not None and f'BoundarySection(id: "{b["ref1501"]}"' not in traction:
            found.append(f"{b['id']}: ref1501 {b['ref1501']} is not a decision 1501 boundary")
    for item in spec["lines"] + spec["vehicles"]:
        for system in ([item["power"]] if "power" in item else item["systems"]):
            if system not in SYSTEMS:
                found.append(f"{item['id']}: supply {system} is not an ElectrificationSystem case")

    nagoya = NAGOYA_SWIFT.read_text(encoding="utf-8")
    match = re.search(r"\.jpHokuriku: \(([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+)\)", nagoya)
    legacy = find(spec["boxes"], "legacy")
    if not match or legacy is None:
        found.append("the jp-hokuriku box of NagoyaWave1WiringSpec was not found")
    else:
        def micro(text):
            whole, _, frac = text.partition(".")
            return int(whole) * 1_000_000 + int((frac + "000000")[:6])
        written = tuple(micro(match.group(i)) for i in range(1, 5))
        ours = (legacy["southMicroDeg"], legacy["northMicroDeg"], legacy["westMicroDeg"], legacy["eastMicroDeg"])
        if written != ours:
            found.append(f"legacy box {ours} is not NagoyaWave1WiringSpec's {written}")

    regions = REGIONS_SWIFT.read_text(encoding="utf-8")
    portal = re.search(r'portal\("portal-hokuriku-south", \.jpKansai, \.jpHokuriku, ([\d_]+), ([\d_]+)', regions)
    if not portal or legacy is None:
        found.append("portal-hokuriku-south was not found")
    else:
        lat = int(portal.group(1).replace("_", "")) // 10
        lon = int(portal.group(2).replace("_", "")) // 10
        if placement(spec, lat, lon, legacy) != "inside":
            found.append("portal-hokuriku-south lies outside the legacy box")
    return found


def leak_scan():
    found = []
    for path in (SPEC_SWIFT, ENGINE_SWIFT, TEST_SWIFT, DECISION_MD, Path(__file__).resolve()):
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        for word in FORBIDDEN_WORDS:
            if word in text:
                found.append(f"{path.name}: holds a forbidden word")
        if path.suffix == ".swift" and "$" in text:
            found.append(f"{path.name}: holds a dollar sign")
    return found


# MARK: - Commands


def check():
    spec = load_spec()
    found = [f"rule: {problem}" for problem in problems(spec)]
    digest = fnv1a64(canonical_text(spec))
    if spec["decision"] != DECISION:
        found.append(f"decision is {spec['decision']}, not {DECISION}")
    if digest != spec["expectedDigest"]:
        found.append(f"digest 0x{digest:016x} is not expectedDigest 0x{spec['expectedDigest']:016x}")
    found += cross_checks(spec)
    found += leak_scan()
    for problem in found:
        print("FAIL", problem)
    print(f"stations {len(spec['stations'])}, lines {len(spec['lines'])}, boundaries {len(spec['boundaries'])}, "
          f"vehicles {len(spec['vehicles'])}, cases {len(spec['cases'])}, scenarios {len(spec['scenarios'])}, "
          f"pending {len(pending_assumptions(spec))}, digest 0x{digest:016x}")
    print("OK" if not found else f"{len(found)} problem(s)")
    return 0 if not found else 1


def selftest():
    assert fnv1a64("") == 0xCBF29CE484222325
    assert fnv1a64("a") == 0xAF63DC4C8601EC8C
    assert fnv1a64("foobar") == 0x85944171F73967E8
    assert split_top('a: "x, y", b: [1, 2], c: f(1, 2)') == ['a: "x, y"', "b: [1, 2]", "c: f(1, 2)"]
    assert parse_call('id: "a", n: 1_000, o: nil, f: true, e: .island, l: ["x", "y"]') == {
        "id": "a", "n": 1000, "o": None, "f": True, "e": "island", "l": ["x", "y"]}
    assert is_hiragana("くろべうなづきおんせん") and not is_hiragana("クロベ") and not is_hiragana("")
    assert is_printable_ascii("Kurobe-Unazukionsen") and not is_printable_ascii("Kurobe–Unazuki")

    base = load_spec()
    assert problems(base) == [], problems(base)
    assert fnv1a64(canonical_text(base)) == base["expectedDigest"]

    def mutated(change, expected):
        spec = copy.deepcopy(base)
        change(spec)
        got = problems(spec)
        assert expected in got, (expected, got)
        assert fnv1a64(canonical_text(spec)) != base["expectedDigest"]

    def station(spec, sid):
        return find(spec["stations"], sid)

    mutated(lambda s: station(s, "kurobe-unazukionsen").update(kanaOverride=None),
            "kanaOverride:kurobe-unazukionsen")
    mutated(lambda s: station(s, "toyama").update(kanaOverride="トヤマ"), "kanaOverride:toyama")
    mutated(lambda s: station(s, "awaraonsen").update(enDisplay="Āwara"), "enDisplay:awaraonsen")
    mutated(lambda s: station(s, "fukui").update(tenthKmFromTokyo=5265), "tokyoDistance:fukui")
    mutated(lambda s: station(s, "fukui").update(passingTracks=1), "passingTracks:fukui")
    mutated(lambda s: station(s, "kurobe-unazukionsen").update(lonMicroDeg=137_600_000),
            "outsideExtended:kurobe-unazukionsen")
    mutated(lambda s: find(s["boxes"], "extended").update(eastMicroDeg=137_450_000),
            "outsideExtended:kurobe-unazukionsen")
    mutated(lambda s: station(s, "echizen-takefu").update(ttsRiskZh="low"), "zhPending:echizen-takefu")
    mutated(lambda s: find(s["boundaries"], "shin-takada-sp").update(sideB="ac25k60Hz"),
            "sameSides:shin-takada-sp")
    mutated(lambda s: find(s["boundaries"], "shin-itoigawa-sp").update(sideA="ac25k60Hz", sideB="ac25k50Hz"),
            "changeoverChain:end")
    mutated(lambda s: find(s["boundaries"], "tsuruga-north-dead-section").update(sideA="ac20k50Hz"),
            "deadSectionSides:tsuruga-north-dead-section")
    mutated(lambda s: s["pending"].pop(0), "unlistedPending:shin-karuizawa-sp")
    mutated(lambda s: find(s["depots"], "tsuruga-branch-depot").update(accessTrack=15),
            "depotAccess:tsuruga-branch-depot")
    mutated(lambda s: find(s["depots"], "hakusan-general-depot").update(fleetCars=260),
            "depotFleet:hakusan-general-depot")
    mutated(lambda s: find(s["vehicles"], "w7").update(cars=10), "shinkansenSet:w7")
    mutated(lambda s: find(s["lines"], "hapiline-fukui").update(power="dc1500Overhead"),
            "thirdSectorPower:hapiline-fukui")
    mutated(lambda s: station(s, "kagaonsen").update(passingTracks=0), "case:overtake-kagaonsen-pass")
    mutated(lambda s: find(s["vehicles"], "jr225").update(systems=["dc1500Overhead", "ac20k60Hz"]),
            "scenario:225-into-hapiline")
    mutated(lambda s: find(s["services"], "kagayaki").update(stops=["fukui", "tsuruga"]), "serviceStops:kagayaki")
    mutated(lambda s: s["cases"].pop(), "caseCount:15")

    # The engine on its own.
    assert station_placement(base, "kurobe-unazukionsen", False) == "beyondEast:7249"
    assert station_placement(base, "kurobe-unazukionsen", True) == "inside"
    assert station_placement(base, "toyama", False) == "inside"
    assert route(base, "e7", ["boundary:shin-karuizawa-sp", "boundary:shin-takada-sp",
                              "boundary:shin-itoigawa-sp", "line:hokuriku-shinkansen-p5"]) == "ok"
    assert run(base, "kiha120", "jr-johana") == "selfPowered"
    assert run(base, "fukui-f1000", "echizen-railway") == "ok"
    assert plan(base, "kagayaki", "tsurugi-rapid", "komatsu") == "invalid:slowPasses"
    assert overtake(base, "nowhere", False) == "unknown:station-nowhere"
    assert leak_scan() == [], leak_scan()
    print("selftest OK")
    return 0


def pending():
    spec = load_spec()
    items = pending_assumptions(spec)
    for scope, field in items:
        print(f"{scope}\t{field}")
    print(f"{len(items)} pending assumption(s)")
    return 0


def digest():
    print(f"0x{fnv1a64(canonical_text(load_spec())):016x}")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--digest", action="store_true")
    args = parser.parse_args(argv)
    if args.check:
        return check()
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    return digest()


if __name__ == "__main__":
    sys.exit(main())
