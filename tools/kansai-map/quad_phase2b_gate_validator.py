#!/usr/bin/env python3
"""Decision 1389. Audit offline JR-A contracts and explicit XCTest assignments."""
import argparse
from collections import defaultdict
import json
import math
import operator
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import kansai_contracts as kc  # noqa: E402
import quad_daytime_diagram as daytime  # noqa: E402
import quad_jrwest_a_connections as b8  # noqa: E402
import quad_jrwest_a_extensions_contracts as ends  # noqa: E402
from quad_jrwest_a_extensions_contracts import expect, require  # noqa: E402


# Independent limits prevent a looser matrix from certifying itself.
LIMITS = {
    "positionError": ("<=", 0.05, "m"),
    "headingError": ("<=", 0.2, "deg"),
    "sameLevelSpacing": (">=", 4.0, "m"),
    "flyoverSeparation": (">=", 8.0, "m"),
    "wireClearance": (">=", 4.2, "m"),
    "legacyWest": ("==", 135.0, "degE"),
    "legacyDiff": ("==", 0, "count"),
    "rails": ("==", 8, "count"),
    "parapets": ("==", 2, "count"),
    "closedFaceGuides": ("==", 0, "count"),
    "contactWires": ("==", 4, "count"),
    "lateralOffset": ("==", 0, "m"),
    "layerJumps": ("==", 0, "count"),
    "activeSources": ("==", 1, "count"),
}


def check_sample(gates, name, value):
    gate = gates[name]
    compare = {"==": operator.eq, "<=": operator.le, ">=": operator.ge}[gate["op"]]
    require(type(value) in (int, float) and math.isfinite(value) and value >= 0
            and compare(value, gate["limit"]),
            f"{name}: {value!r} must be {gate['op']} {gate['limit']} {gate['unit']}")


def check_matrix(matrix):
    expect(matrix["decision"], 1389, "decision")
    expect(matrix["testDataOnly"], True, "testDataOnly")
    expect(matrix["realLineID"], "jrwest:A", "realLineID")
    expect(matrix["contracts"], {"D5": 1355, "B1": 1358, "B2": 1362, "B3": 1364,
                                 "E1/W1": 1370, "B8": 1371}, "contracts")
    expect(matrix["platforms"], ["iOS", "Android"], "platforms")
    expect(matrix["pinnedShards"], {"QuadWalkTests": "campaigns-4"}, "pinnedShards")
    gates = matrix["gates3D"]
    ends.fields(gates, LIMITS, "gates3D")
    for name, (op, limit, unit) in LIMITS.items():
        gate = gates[name]
        ends.fields(gate, ["op", "limit", "unit", "check"], name)
        expect(gate["op"], op, name + ".op")
        expect(gate["limit"], limit, name + ".limit")
        expect(gate["unit"], unit, name + ".unit")
        require(isinstance(gate["check"], str) and gate["check"].strip(), f"{name}: missing check")


def check_corridor(matrix, core, extension, maps):
    stations, sections = ends.validate(extension, core, *maps)
    c = matrix["corridor"]
    expect(c["layoutVersion"], core["layoutVersion"], "layoutVersion")
    expect(c["core"], dict(stations=len(core["stations"]), sections=len(core["sections"]),
                           lengthKm=core["stations"][-1]["dKm"]), "core")
    expect(c["full"], dict(stations=len(stations), sections=len(sections)), "full")
    expect(c["stationColumns"], ["code", "ja", "zh", "form"], "stationColumns")
    require(len(c["stations"]) == len(stations), "station row count")
    for s, row in zip(stations, c["stations"]):
        expect([s["code"], s["ja"], s["zh"], s.get("sectionCode", s.get("form"))], row, s["code"])

    expect(c["coreColumns"], ["dKm", "expressFaceStatus", "maxCarsByFace", "publicNumberByFace"],
           "coreColumns")
    details = {}
    forms = {"Q-I": "localIsland", "Q-II": "twinIslands", "Q-X": "perStation"}
    uses = {"open": "open", "branch_stopping_tracks": "open", "peak_only": "peakOnly"}
    for s in core["stations"]:
        code, status = s["code"], s["expressFaceStatus"]
        expect(s["swiftForm"], forms[s["sectionCode"]], code + ".swiftForm")
        expect(s["swiftExpressUse"], uses.get(status, "closed"), code + ".swiftExpressUse")
        details[code] = [s["dKm"], status, [f["maxCars"] for f in s["faces"]],
                         [f["publicNumber"] for f in s["faces"]]]
    expect(details, c["coreDetails"], "coreDetails")
    expect(core["electrification"], c["electrification"], "electrification")
    expect({v["code"]: v["designCars"] for v in core["services"].values()}, c["designCars"], "designCars")
    for service in ("specialRapid", "daytimeRapid"):
        values = core["services"][service]
        expect(values["daytimeTphPerDir"], 4, service + ".daytimeTphPerDir")
        expect(values["headwaySec"], 900, service + ".headwaySec")
    local = core["services"]["local"]
    expect(local["osakaSectionDaytimeTphPerDir"], 8, "local.osakaSectionDaytimeTphPerDir")
    expect(local["osakaSectionHeadwaySec"], 450, "local.osakaSectionHeadwaySec")
    expect(c["slotOrder"], extension["assembly"]["mainTracks"], "assembly.mainTracks")
    expect(core["defaultSlotOrder"], c["slotOrder"], "defaultSlotOrder")
    expect(core["maxSpeedKmh"], {**c["maxSpeedKmh"], "lGrade": "single"}, "maxSpeedKmh")
    expect([s["code"] for s in core["stations"] if s["changeover"]], c["changeovers"], "changeovers")
    expect({s["code"]: s["trackKeys"] for s in core["stations"] if s["trackKeys"] != c["slotOrder"]},
           c["extraTrackOrders"], "extraTrackOrders")
    transition = extension["constraints"]["JR-A64"]
    expect(c["candidateTransition"], dict(code="JR-A64", fromArrangement=transition["fromArrangement"],
                                          toArrangement=transition["toArrangement"]), "JR-A64")
    for direction, code, up, start, end in (("down", "D", True, "JR-A31", "JR-A63"),
                                             ("up", "U", False, "JR-A63", "JR-A31")):
        rule = core["directionConvention"][direction]
        expect([rule["code"], rule["from"], rule["to"]], [code, start, end], direction)
        expect(rule["up"], up, direction + ".up")
    groups = [group for group, size in kc.QUAD_CORRIDOR_GROUPS.items() for _ in range(size)]
    for i, section in enumerate(core["sections"]):
        label = section["fromCode"]
        for key in ("arrangement", "expressSide", "slotOrder", "maxSpeedKmh"):
            expect(section[key], c[key], f"{label}.{key}")
        expect(section["order"], core["defaultOrder"], label + ".order")
        expect(section["corridorGroup"], groups[i], label + ".corridorGroup")
        a, b = core["stations"][i:i + 2]
        expect(section["lengthKm"], round(b["dKm"] - a["dKm"], 4), label + ".lengthKm")

    profiles = [p for key, p in core["crossSections"].items() if key != "Q-X"]
    custom = {s["code"]: s["customSection"] for s in core["stations"] if "customSection" in s}
    expect(custom, c["customSections"], "customSections")
    profiles.extend(custom.values())
    gaps = [b - a for p in profiles for a, b in zip(p["offsetsM"], p["offsetsM"][1:])]
    west = extension["mapContract"]["legacyExtent"]["west"]
    check_sample(matrix["gates3D"], "sameLevelSpacing", min(gaps))
    check_sample(matrix["gates3D"], "legacyWest", west)
    return min(gaps), west


def walk_summary(runs):
    """B3 station-track signatures, including the tracks of intervening passes."""
    raw, adjusted = defaultdict(set), defaultdict(set)
    patterns = {}
    count = pairs = changes = 0
    shared = ["JR-A46", "JR-A47"]
    for run in runs:
        if run["service"] not in ("S", "R", "P"):
            continue
        count += 1
        calls, lane = run["calls"], run["lane"]
        stops = [i for i, call in enumerate(calls) if call["faceID"] is not None]
        order = tuple(calls[i]["code"] for i in stops)
        require(patterns.setdefault(order, lane) == lane, f"{run['id']}: conflicting lanes")
        tracks = [call["trackKey"] for call in calls]
        basic = tracks.copy()
        for i, call in enumerate(calls):
            if run["service"] == "R" and call["code"] in shared:
                expect(tracks[i], "E" + run["direction"], run["id"])
                basic[i] = "L" + run["direction"]
                changes += 1
        for i, j in zip(stops, stops[1:]):
            pairs += 1
            key = (calls[i]["code"], calls[j]["code"], lane)
            raw[key].add(tuple(tracks[i:j + 1]))
            adjusted[key].add(tuple(basic[i:j + 1]))
    return dict(daytimeRuns=count, stopPairs=pairs, stopPatterns=len(patterns),
                rapidLocalFaces=shared, changes=changes,
                rawConflicts=sorted(list(k) for k, ways in raw.items() if len(ways) > 1),
                localKeys=sum(k[2] == "local" for k in adjusted),
                expressKeys=sum(k[2] == "express" for k in adjusted),
                adjustedConflicts=sum(len(ways) > 1 for ways in adjusted.values()))


def connection_summary(spec, trains, locks, results, collisions):
    hubs = {}
    for code, hub in spec["hubs"].items():
        reasons = [reason for pair, _, reason in results if pair.code == code]
        missed = sum(bool(reason) for reason in reasons)
        throat = [w for w in locks if w.station == code and w.kind in ("switch", "crossing")]
        switches = sum(w.kind == "switch" for w in throat)
        hubs[code] = [hub["name"], len(reasons), len(reasons) - missed, missed,
                      switches, len(throat) - switches, sum(w.end - w.start for w in throat)]
    missed = sum(bool(reason) for _, _, reason in results)
    example, depot = spec["ashiyaOvertake"], spec["hyogo"]
    return dict(paths=len(trains), occupancies=len(locks), conflicts=len(collisions),
                requests=len(results), made=len(results) - missed, missed=missed,
                held=sum(wait > 0 and not reason for _, wait, reason in results),
                hubColumns=["name", "requests", "made", "missed", "switches", "crossings", "throatSec"],
                hubs=hubs,
                overtakeSec=[example["stop"]["arrSec"], example["pass"]["atSec"], example["stop"]["depSec"]],
                depotSec=[depot["depSec"], depot["atSec"], depot["arrSec"]])


def check_data(matrix, core, extension, diagram, spec, maps):
    check_matrix(matrix)
    gap, west = check_corridor(matrix, core, extension, maps)
    stations = {s["code"]: s for s in core["stations"]}
    for code, hub in spec["hubs"].items():
        station = stations[code]
        expect(hub["name"], station["ja" if code == "JR-A54" else "zh"], code + ".name")
    expect(spec["hyogo"]["via"], extension["west"]["stations"][0]["code"], "hyogo.via")
    # evaluate runs the B1/B2 contracts and computes the final B8 schedule.
    result = b8.evaluate(core, diagram, spec)
    require(diagram == daytime.build_diagram(core), "B2 differs from the generated daytime diagram")
    walks = walk_summary(diagram["runs"])
    expect(walks, matrix["B3"], "B3")
    connections = connection_summary(spec, *result)
    expect(connections, matrix["B8"], "B8")
    require(not result[-1], "B8 resource conflicts")
    return gap, west, walks, connections


def swift_classes():
    """Include the A1 and D1 suites whose names do not contain Quad."""
    classes = []
    for path in (ROOT / "Tests").rglob("*.swift"):
        source = path.read_text(encoding="utf-8")
        if "Quad" not in source:
            continue
        for name in re.findall(r"(?m)^\s*(?:final\s+)?class\s+(\w+Tests)\s*:\s*XCTestCase\b", source):
            if "Quad" in name or name in ("RealLineLaneRoundTripTests", "Map3DTrackLayoutTests"):
                classes.append(name)
    return sorted(classes)


def shard_assignments(script, names):
    """Read only the literal classes_of table and the enabled campaign list."""
    tables = re.findall(r"(?ms)^classes_of\(\)\s*\{(.*?)^}", script)
    lists = re.findall(r"(?m)^CAMPAIGN_SHARDS=\(([^)]*)\)", script)
    require(len(tables) == len(lists) == 1, "missing or duplicate classes_of / CAMPAIGN_SHARDS")
    active = lists[0].split()
    require(active and len(active) == len(set(active)), "invalid CAMPAIGN_SHARDS")
    rows = re.findall(r'(?m)^[ \t]*(campaigns-\d+)\)\s+echo\s+"([\w \t]+)"\s*;;[ \t]*(?:#.*)?$',
                      tables[0])
    require(sorted(active) == sorted(shard for shard, _ in rows),
            "classes_of rows disagree with CAMPAIGN_SHARDS")
    assigned = {name: [] for name in names}
    for shard, words in rows:
        for name in words.split():
            if name in assigned:
                assigned[name].append(shard)
    return assigned


def load_json(name):
    def reject(value):
        raise ValueError(f"{name}: non-finite number {value}")

    return json.loads((HERE / name).read_text(encoding="utf-8"),
                      object_pairs_hook=ends.unique_object, parse_constant=reject)


def load_inputs():
    extension, core, *maps = ends.load_inputs()
    return (load_json("quad_phase2b_gate_matrix.json"), core, extension,
            load_json("quad_jrwest_a_daytime_runs.json"), load_json("quad_jrwest_a_connections.json"), maps)


def report(matrix, gap, west, walks, connections):
    c = matrix["corridor"]
    print(f"B1 京都—神戶 {c['core']['stations']} 站 / {c['core']['sections']} 段，"
          f"E1/W1 草津—西明石 {c['full']['stations']} 站 / {c['full']['sections']} 段")
    print(f"B3 {walks['daytimeRuns']} 班，{walks['stopPairs']} 實停對，"
          f"同鍵衝突 {len(walks['rawConflicts'])} → {walks['adjustedConflicts']}（換面 {walks['changes']} 筆）")
    print(f"B2/B8 路徑 {connections['paths']}，接續 {connections['requests']}，"
          f"達成 {connections['made']}（含加等 {connections['held']}），失接 {connections['missed']}，"
          f"占用 {connections['occupancies']:,}，衝突 {connections['conflicts']}")
    for code, (name, total, made, missed, *_) in connections["hubs"].items():
        print(f"  {code} {name} 達成 {made}/{total} 失接 {missed}")
    print(f"3D 標準及自訂斷面最小間距 {gap} m，舊圖包西界 {west:.2f}°E")
    print("iOS / Android 3D 實機驗收 UNVERIFIED")
    for name, gate in matrix["gates3D"].items():
        print(f"  {name} {gate['op']} {gate['limit']} {gate['unit']}  {gate['check']}")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail on any implicit or duplicate shard")
    parser.add_argument("--report", action="store_true", help="print offline totals, 3D limits and assignments")
    args = parser.parse_args(argv)
    try:
        inputs = load_inputs()
        matrix = inputs[0]
        summary = check_data(*inputs)
        if args.report:
            report(matrix, *summary)
        classes = swift_classes()
        expect(sorted(matrix["swiftTests"].values()), classes, "swiftTests")
        script = (ROOT / ".github/scripts/swift-shards.sh").read_text(encoding="utf-8")
        assignments = shard_assignments(script, classes)
    except OSError as error:
        print(f"FAIL: {Path(error.filename).name if error.filename else 'input'}: {error.strerror}",
              file=sys.stderr)
        return 1
    except (ValueError, KeyError, IndexError, TypeError, AttributeError, ArithmeticError, StopIteration) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1

    explicit = 0
    for name, shards in assignments.items():
        pinned = matrix["pinnedShards"].get(name)
        valid = len(shards) == 1 and (not pinned or shards == [pinned])
        explicit += valid
        if args.report or not valid:
            detail = f" (expected {pinned})" if pinned and not valid else ""
            print(f"  {name}: {', '.join(shards) or 'rest (missing explicit shard)'}{detail}")
    passed = explicit == len(classes)
    print(f"Phase 2B data PASS | explicit shards {explicit}/{len(classes)} {'PASS' if passed else 'FAIL'}")
    return int(not passed and (args.check or not args.report))


if __name__ == "__main__":
    sys.exit(main())
