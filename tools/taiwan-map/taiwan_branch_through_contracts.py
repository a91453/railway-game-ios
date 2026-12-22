#!/usr/bin/env python3
"""Decision 1372. Offline checks for through services and full-length platforms.

Decision 1402: the platforms of the North-Link, Taitung and South-Link
Lines are each station's longest platform as it stands (the shortest
official plan reading, OpenStreetMap only where no plan has one), and the
list is every station there with a Monday EMU3000 call in tra-schedule.json.

Run with python3 -I tools/taiwan-map/taiwan_branch_through_contracts.py --summary
"""
import argparse
import math
import re
import sys
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import taiwan_contracts as tc  # noqa: E402

BRANCHES = ("PINGXI", "SHENAO", "NEIWAN", "LIUJIA")
TRUNKS = ("宜蘭線", "北迴線", "臺東線", "南迴線")
# 1372's Yilan Line stations; from 蘇澳新 on, the list is every EMU3000 call.
YILAN_MAJOR = ("八堵", "瑞芳", "宜蘭", "羅東")
CALIBRATED_FROM = "蘇澳新"
CARS = {"EMU3000": 12, "PUSHPULL": 14}
# Platform readings: two official plans' present lengths, then OpenStreetMap.
OFFICIAL = ("hualienTaitung2021", "southLink2013")
READINGS = (*OFFICIAL, "osm")
MONDAY = 1  # tra-schedule.json's `days` start on Sunday.


def require(ok, message):
    if not ok:
        raise ValueError(message)


def expect(label, actual, expected):
    require(type(actual) is type(expected) and actual == expected,
            f"{label}: got {actual!r}, expected {expected!r}")


def indexed(rows, key):
    table = {row[key]: row for row in rows}
    require(len(table) == len(rows), f"duplicate {key}")
    return table


def load_data():
    def resource(name):
        return tc.load_contract(Path(tc.RAILWAYS) / f"tra{name}.json")

    core = Path(tc.REPO) / "Sources" / "GameCore"
    return {
        "spec": tc.load_contract(HERE / "taiwan_branch_through_spec.json"),
        "east": tc.load_contract(),
        "tra": indexed(resource("")["lines"], "id"),
        "runs": indexed(resource("_branch_runs")["lines"], "network"),
        "schedule": resource("-schedule"),
        "sections": resource("_track_sections")["pairs"],
        "overtake": resource("_overtake_tracks")["stations"],
        "acquisition": tc.read_swift("RealLineAcquisition.swift"),
        "demo": tc.read_swift("DemoRealLines.swift"),
        "length": tc.read_swift("TrainLength.swift", core / "Railway"),
        "catalog": tc.read_swift("TrainTypeCatalog.swift", core / "Railway"),
        "coordinate": tc.read_swift("WorldCoordinate.swift", core / "Geometry"),
    }


def check_sources(data):
    east, tra, runs = data["east"], data["tra"], data["runs"]
    lines = indexed(east["lines"], "id")
    names = tc.sale_names(data["acquisition"])
    expect("RealBranchLine.names", sorted(names), sorted(east["game"]["on_sale"]))
    expect("tra_branch_runs networks", sorted(runs), sorted(names))
    double = tc.double_track(data["acquisition"])
    expect("RealBranchLine.doubleTrack", double, sorted(east["game"]["double_track"]))
    expect("1357 shared stations", tc.check_shared(east), [])
    for key in (*BRANCHES, "宜蘭線"):
        expect(f"{key} sale name", names[key][1], tra[key]["name"].split("（")[0])
        if key in lines:
            sale = lines[key]["sale"]
            expect(f"1357 {key} platform tracks", runs[key]["tracks"], sale["platform_tracks"])
            expect(f"1357 {key} sale endpoints", [runs[key]["stops"][0], runs[key]["stops"][-1]],
                   [sale["from"], sale["to"]])
            expect(f"1357 {key} double track", sale["double_track"], key in double)
    for key in (*TRUNKS, "PINGXI", "NEIWAN"):
        expect(f"tra.json {key}", tc.stations_of(tra[key]), tc.stations_of(lines[key]))
    for station, first, second in (("三貂嶺", "宜蘭線", "PINGXI"), ("瑞芳", "宜蘭線", "SHENAO"),
                                   ("竹中", "NEIWAN", "LIUJIA")):
        if second not in lines:
            junction = {"name": station, "line": first, "meets": [second]}
            require(junction in east["junctions_outside"], f"1357 missing junction {station}")
        a, b = [indexed(tra[k]["stations"], "name")[station] for k in (first, second)]
        expect(f"{station} shared coordinates", (a["lat"], a["lon"]), (b["lat"], b["lon"]))
    return lines


def check_segments(data, lines):
    spec, runs = data["spec"], data["runs"]
    sold, segments = spec["soldBranches"], spec["segments"]
    expect("soldBranches", set(sold), set(BRANCHES))
    expect("segments", set(segments), set(BRANCHES) | {"hsinchu", "宜蘭線"})
    paths = {k: sold[k]["stops"] for k in BRANCHES}
    paths.update({k: segments[k]["stops"] for k in ("宜蘭線", "hsinchu")})
    expect("宜蘭線 bridge", paths["宜蘭線"], tc.stretch(lines["宜蘭線"], "三貂嶺", "瑞芳"))
    expect("宜蘭線 sale stops", runs["宜蘭線"]["stops"], tc.stations_of(lines["宜蘭線"])[::-1])
    expect("hsinchu shared section", paths["hsinchu"], tc.stretch(lines["NEIWAN"], "新竹", "竹中"))
    double = tc.double_track(data["acquisition"])
    for key, stops in paths.items():
        segment = segments[key]
        line = "NEIWAN" if key == "hsinchu" else key
        # Power is an independent infrastructure constraint, never inferred from track count.
        expect(f"{key} electrified", segment["electrified"], key in ("hsinchu", "宜蘭線", "LIUJIA"))
        if key in BRANCHES:
            expect(f"{key} sale stops", stops, runs[key]["stops"])
            full = paths["hsinchu"][:-1] + stops if key == "NEIWAN" else stops
            expect(f"{key} tra.json", full, tc.stations_of(data["tra"][key]))
        if key != "hsinchu":
            expect(f"{key} doubleTrack", segment["tracks"], 2 if key in double else 1)
            tracks = (sold[key] if key in sold else segment)["platformTracks"]
            expect(f"{key} platformTracks", tracks, [runs[key]["tracks"][s] for s in stops])
            require(all(type(n) is int and n >= 1 for n in tracks), f"{key} missing platform")
        pairs = tc.pair_tracks(lines[line]) if line in lines else {}
        for a, b in zip(stops, stops[1:]):
            section = data["sections"][tc.section_key(a, b, {})]
            expect(f"{key} {a}–{b} tracks", segment["tracks"], section["tracks"])
            if line in lines:
                expect(f"1357 {a}–{b}", segment["tracks"], pairs[a, b])
        if segment["tracks"] == 1:
            passing = [s for s in stops[1:-1] if runs[key]["tracks"][s] >= 2]
            expect(f"{key} blockLimits", segment["blockLimits"], [stops[0], *passing, stops[-1]])
            if key in lines:
                expect(f"1357 {key} passing", passing, lines[key]["segments"][-1]["passing"])
        else:
            require("blockLimits" not in segment, f"{key} double track marked single")
    return paths


def check_routes(data, paths):
    spec = data["spec"]
    routes = spec["routes"]
    required = {"pingxiShenao": ["PINGXI", "宜蘭線", "SHENAO"],
                "hsinchuNeiwan": ["hsinchu", "NEIWAN"], "hsinchuLiujia": ["hsinchu", "LIUJIA"]}
    expect("routes", set(routes), set(required))
    expect("transfer", spec["transfer"], {"station": "竹中", "between": ["NEIWAN", "LIUJIA"], "directRun": False})
    joined = {}
    for name, legs in required.items():
        route = routes[name]
        expect(f"{name} legs", route["legs"], legs)
        stops, seams = [route["from"]], []
        for key in legs:
            part = paths[key]
            if part[-1] == stops[-1]:
                part = part[::-1]
            expect(f"{name} junction", part[0], stops[-1])
            if not spec["segments"][key]["electrified"]:
                expect(f"{key} non-electrified", route["stock"], "DR1000")
            if len(stops) > 1:
                seams.append(stops[-1])
            stops.extend(part[1:])
        expect(f"{name} destination", route["to"], stops[-1])
        expect(f"{name} junctions", route["junctions"], seams)
        expect(f"{name} stock", route["stock"], "EMU800" if legs[-1] == "LIUJIA" else "DR1000")
        require(len(set(stops)) == len(stops), f"{name} duplicate stop")
        # moves are local route IDs, not counts of tracks or proof of simultaneous clearance.
        for a, station, b in zip([""] + stops, stops, stops[1:] + [""]):
            moves = data["overtake"][station]["moves"]
            for move in (f"{a}>{b}|s", f"{b}>{a}|s"):
                require(moves.get(move), f"{station} missing move {move}")
        joined[name] = stops
    return joined


def check_runs(key, data):
    """Check sold calls, including empty moves, with exclusive single-track blocks."""
    line = data["runs"][key]
    limits = data["spec"]["segments"][key].get("blockLimits", [])
    occupied = defaultdict(list)
    passengers = {}
    for run in line["runs"]:
        calls = run["calls"]
        label = f"{key} {run['train']}"
        names = [c[0] for c in calls]
        require(len(names) >= 2, f"{label} short run")
        start, end = [line["stops"].index(s) for s in (names[0], names[-1])]
        step = 1 if start < end else -1
        expect(f"{label} calls", names, [line["stops"][i] for i in range(start, end + step, step)])
        require(all(a <= d for _, a, d in calls) and all(a[2] < b[1] for a, b in zip(calls, calls[1:])),
                f"{label} times")
        if limits:
            require(names[0] in limits and names[-1] in limits, f"{label} turns inside block")
        bounds = [c for c in calls if c[0] in limits]
        days = run["days"]
        require(days and len(days) == len(set(days)) and all(type(d) is int and 0 <= d < 7 for d in days),
                f"{label} days")
        for day in days:
            if not run.get("positioning"):
                service = (run["train"], day)
                require(service not in passengers, f"{label} duplicate day {day}")
                passengers[service] = calls
            for a, b in zip(bounds, bounds[1:]):
                block = tuple(sorted((a[0], b[0])))
                occupied[day, block].append((a[2], b[1], run["train"]))
    for (day, block), spans in occupied.items():
        spans.sort()
        for a, b in zip(spans, spans[1:]):
            require(a[1] <= b[0], f"{key} day {day} block {block} overlap {a[2]} / {b[2]}")
    expect(f"{key} weeklyPassengerRuns", len(passengers), data["spec"]["soldBranches"][key]["weeklyPassengerRuns"])
    return passengers


def check_matches(data, services):
    """A matching service day and time window still leave the Houtong call unknown."""
    gaps = []
    for service, sea in services["SHENAO"].items():
        hill = services["PINGXI"].get(service)
        require(hill, f"unmatched SHENAO {service}")
        first, last = (hill, sea) if sea[0][0] == "瑞芳" else (sea, hill)
        endpoints = [first[0][0], first[-1][0], last[0][0], last[-1][0]]
        forward = ["菁桐", "三貂嶺", "瑞芳", "八斗子"]
        require(endpoints in (forward, forward[::-1]), f"{service} wrong direction")
        gap = last[0][1] - first[-1][2]
        require(gap > 0, f"{service} no time for 猴硐")
        gaps.append(gap)
    route = data["spec"]["routes"]["pingxiShenao"]
    yilan = {(run["train"], d) for run in data["runs"]["宜蘭線"]["runs"] for d in run["days"]}
    require(services["SHENAO"].keys().isdisjoint(yilan), "review 宜蘭線 connecting runs")
    expect("weeklyMatchedRuns", len(gaps), route["weeklyMatchedRuns"])
    expect("gapSeconds", [min(gaps), max(gaps)], route["gapSeconds"])
    require(services["NEIWAN"].keys().isdisjoint(services["LIUJIA"]), "review 竹中 through runs")


def swift_integer(source, name):
    match = re.search(rf"^\s*(?:public )?static let {name}(?:: Int64)? = ([\d_]+)\s*$", source, re.M)
    require(match, f"cannot read Swift {name}")
    return int(match[1])


def swift_body(source, declaration):
    body = tc.block(source, r"    (?:public )?" + re.escape(declaration) + r"[^\n{]*\{", "    }", declaration)
    return " ".join(re.sub(r"//[^\n]*", "", body).split())


def swift_flag(source, name):
    """A one-line `var name: Bool { expression }`'s expression."""
    match = re.search(rf"^    (?:public )?var {name}: Bool \{{ ([^{{}}\n]+) \}}[ \t]*$", source, re.M)
    require(match, f"cannot read Swift {name}")
    return match[1]


def eastern_trunk_lines(source):
    """The TRA lines `isEasternTrunkLine` names, through each `isX` flag's
    `id == Self.constant`, in the order it names them."""
    constants = tc.string_constants(source)
    lines = []
    for flag in swift_flag(source, "isEasternTrunkLine").split(" || "):
        require(re.fullmatch(r"is\w+", flag), f"Swift isEasternTrunkLine: cannot follow {flag!r}")
        match = re.fullmatch(r"id == Self\.(\w+)", swift_flag(source, flag))
        require(match and match[1] in constants, f"Swift {flag}: not one line id")
        line_id = constants[match[1]]
        require(line_id.startswith("tra:"), f"Swift {flag}: {line_id} is not a TRA line")
        lines.append(line_id.removeprefix("tra:"))
    return lines


def check_formulas(data, platforms):
    acquisition, length = data["acquisition"], data["length"]
    expect("unitsPerMetre", platforms["unitsPerMetre"], swift_integer(data["coordinate"], "unitsPerMetre"))
    expect("standardPitch", platforms["standardPitch"], swift_integer(length, "carLength"))
    expect("branchCars", platforms["branchCars"], swift_integer(acquisition, "carsPerTrain"))
    cars = swift_body(acquisition, "var cars: Int")
    require(cars.startswith(f"if isTRATrunkLine {{ return {platforms['easternTrunkCars']} }} "
                            "guard isUrban else { return RealLineAcquisition.carsPerTrain }"), "Swift branch cars")
    # Decision 1360: the eight-car EMUs run on every eastern trunk line for sale.
    expect("Swift TRA trunk layout", swift_flag(acquisition, "isTRATrunkLine"), "isEasternTrunkLine || isPingtungLine")
    trunks = platforms["easternTrunkLines"]
    expect("Swift isEasternTrunkLine", eastern_trunk_lines(acquisition), trunks)
    expect("easternTrunkLines order", trunks, [k for k in TRUNKS if k in trunks])
    require({"宜蘭線", "北迴線"} <= set(trunks), "easternTrunkLines lost 宜蘭線 or 北迴線")
    sale = set(data["east"]["game"]["on_sale"])
    require(set(trunks) <= sale, f"easternTrunkLines not on sale: {sorted(set(trunks) - sale)}")
    expect("Train.length", swift_body(length, "var length: Int64"), "Int64(cars - 1) * carPitch")
    expect("Train.carPitch", swift_body(length, "static func carPitch("),
           "guard real else { return carLength } return type?.carLength ?? realStandardCarLength")
    expect("worldUnits", swift_body(data["catalog"], "static func worldUnits("),
           "((metres * 10 + tenths) * WorldCoordinate.unitsPerMetre + 5) / 10")
    require("carLength = Self.worldUnits(metres: carMetres.0, tenths: carMetres.1)" in data["catalog"],
            "review catalogue carLength")
    # Decision 1781: all train families delegate to DemoRealLines.platformLength
    # when real == true, and TRA trunk lines floor against measured tra_platforms.json.
    expect("acquisition platformLength", swift_body(acquisition, "static func platformLength(cars:"),
           "DemoRealLines.platformLength(cars: cars, of: type, carLength: Train.carLength, real: real)")
    expect("demo platformLength", swift_body(data["demo"], "static func platformLength(cars:"),
           "max(Int64(cars + 1) * carLength, Int64(cars) * Train.carPitch(of: type, real: real))")
    expect("station platformLength", swift_body(acquisition, "func platformLength(at name:"),
           "let base: Int64 if let held = Self.realPlatformCars(system: system, network: network, name: name), "
           "held > cars { base = Self.platformLength(cars: held, of: trainType, real: real) } "
           "else { base = platformLength(real: real) } "
           "guard real, isTRATrunkLine, let data = stationData else { return base } "
           "if isTaitungLine { guard let grade = data.stationClass(forStation: name), grade.tier <= 2 else { return base } } "
           "let metres: Double? if let platform = data.platform(forStation: name) { metres = platform.lengthMetres } "
           "else if let grade = data.stationClass(forStation: name) { metres = data.estimatedPlatformLength(for: grade) } "
           "else { metres = nil } guard let metres else { return base } "
           "let measured = Int64((metres * Double(WorldCoordinate.unitsPerMetre)).rounded()) return max(base, measured)")
    # Only accept the current simple, system-specific exceptions and nil fallback.
    overrides = swift_body(acquisition, "static func realPlatformCars(")
    require(re.fullmatch(r'(?:if system == "\w+", [^{}]+ \{ return \d+ \} )*'
                         r'return system == "\w+" && [^?|{}]+ \? \d+ : nil', overrides),
            "review realPlatformCars")
    systems = re.findall(r'system == "(\w+)"', overrides)
    require(not {"tra", "tra_sched"}.intersection(systems), "TRA realPlatformCars override")
    expect("traOverrides", platforms["traOverrides"], [])


def measurements(data, code, cars):
    """Use the catalogue's rounded pitch once. Two half ends add up to one *odd* pitch."""
    catalog = data["catalog"]
    row = re.search(rf'\.init\(code: "{code}",(.*?)(?=\n        \.init|\n    \])', catalog, re.S)
    require(row and "gauge: .cape" in row[1], f"missing {code} catalogue row or gauge")
    match = re.search(r"carMetres: \((\d+), (\d+)\)", row[1])
    require(match, f"missing {code} carMetres")
    metres, tenths = map(int, match.groups())
    unit = swift_integer(data["coordinate"], "unitsPerMetre")
    require(1 <= cars <= swift_integer(data["length"], "maximumCars"), f"{code} cars")
    pitch = ((metres * 10 + tenths) * unit + 5) // 10
    span = (cars - 1) * pitch
    required = span + pitch
    standard = (cars + 1) * swift_integer(data["length"], "carLength")
    return {"cars": cars, "pitch": pitch, "centreSpan": span, "overhangEachEnd": pitch / 2,
            "required": required, "acquisition": standard, "shortfall": required - standard,
            "minimumMetres": (required + unit - 1) // unit}


def check_platforms(data, lines):
    platforms = data["spec"]["platforms"]
    check_formulas(data, platforms)
    consists = platforms["consists"]
    expect("consists", set(consists), set(CARS))
    for code, cars in CARS.items():
        expect(code, consists[code], measurements(data, code, cars))

    # tra.json lists the four trunks in the opposite direction to this trip.
    corridor = []
    stations = indexed(platforms["stations"], "name")
    for key in TRUNKS:
        section = list(reversed(lines[key]["stations"]))
        if key == "宜蘭線":
            section = section[:-1]  # Leave the Yilan Line at 蘇澳新, before 蘇澳.
        if corridor:
            expect(f"{key} junction", section[0]["name"], corridor[-1]["name"])
            section = section[1:]
        corridor.extend(section)
    calls = emu3000_calls(data["schedule"])
    names = [s["name"] for s in corridor]
    calibrated = set(names[names.index(CALIBRATED_FROM):])
    selected = [s for s in corridor if s["name"] in YILAN_MAJOR or (s["name"] in calibrated and calls[s["name"]] > 0)]
    expect("major stations", set(stations), {s["name"] for s in selected})
    expect("station order", list(stations), [s["name"] for s in selected])
    unit = platforms["unitsPerMetre"]
    target = max(train["minimumMetres"] for train in consists.values())
    conservative = []
    for station in selected:
        name = station["name"]
        plan = stations[name]
        expect(f"{name} code", plan["code"], station["code"])
        aliases = data["east"]["station_data_aliases"]
        info = tc.by_station(data["overtake"], name, aliases)
        require(info and info["moves"], f"{name} missing station moves")
        count = max(map(len, info["dirs"].values()), default=None)
        expect(f"1357 {name} passing", station["passing_tracks"], count)
        expect(f"{name} passingTracks", plan["passingTracks"], count)
        expect(f"{name} emu3000Calls", plan["emu3000Calls"], calls[name])
        require(type(plan["plannedMetres"]) is int, f"{name} plannedMetres must be whole metres")
        readings = plan["readings"]
        require(set(readings) <= set(READINGS), f"{name} readings: unknown source {sorted(set(readings) - set(READINGS))}")
        require(set(readings) <= set(platforms["sources"]), f"{name} readings: source not described")
        require(all(type(m) in (int, float) and m > 0 for m in readings.values()), f"{name} readings must be metres")
        chosen = adopted(readings)
        if chosen is None:
            # 1372's untested target stays only where no reading is to hand.
            require(name in YILAN_MAJOR, f"{name} needs a platform reading")
            expect(f"{name} plannedMetres (1372 target)", plan["plannedMetres"], target)
        else:
            expect(f"{name} plannedMetres (shortest official, else OSM)", plan["plannedMetres"], chosen)
        short = [code for code, train in consists.items() if plan["plannedMetres"] * unit < train["required"]]
        expect(f"{name} shortFor", plan["shortFor"], short)
        # A reading would seat a whole EMU3000, the one adopted does not.
        emu = consists["EMU3000"]["required"]
        if "EMU3000" in short and any(m * unit >= emu for m in readings.values()):
            conservative.append(name)
    expect("conservative", platforms["conservative"], conservative)


def adopted(readings):
    """Decision 1402: the shortest official plan reading, OpenStreetMap's
    only where no plan has one; whole metres, rounded down."""
    official = [readings[key] for key in OFFICIAL if key in readings]
    pool = official or ([readings["osm"]] if "osm" in readings else [])
    return math.floor(min(pool)) if pool else None


def emu3000_calls(schedule):
    """{station: Monday calls} of the trains whose model names an EMU3000."""
    days = schedule["days"]
    require(date.fromisoformat(days[MONDAY]).weekday() == 0, f"tra-schedule.json day {MONDAY} is not a Monday")
    models = {i for i, model in enumerate(schedule["models"]) if "3000" in model}
    require(models, "tra-schedule.json has no EMU3000 model")
    calls = Counter()
    for train in schedule["trains"]:
        if train["k"] in models and train["d"] >> MONDAY & 1:
            calls.update(schedule["stations"][i] for i in train["s"][0::3] if i >= 0)
    return calls


def validate(data):
    spec = data["spec"]
    expect("testDataOnly", spec["testDataOnly"], True)
    expect("decision", spec["decision"], 1372)
    lines = check_sources(data)
    paths = check_segments(data, lines)
    joined = check_routes(data, paths)
    check_matches(data, {k: check_runs(k, data) for k in BRANCHES})
    check_platforms(data, lines)
    return joined


def summary(spec, joined):
    rows = []
    for key, sale in spec["soldBranches"].items():
        rows.append(f"{key} 現售 {sale['stops'][0]}–{sale['stops'][-1]}，每週客運 {sale['weeklyPassengerRuns']} 班")
    for key, stops in joined.items():
        rows.append(f"{spec['routes'][key]['stock']} {len(stops)} 站 " + "–".join(stops))
    match = spec["routes"]["pingxiShenao"]
    low, high = match["gapSeconds"]
    blocks = sum(len(s["blockLimits"]) - 1 for s in spec["segments"].values() if "blockLimits" in s)
    rows.append(f"平溪／深澳每週同日同車次 {match['weeklyMatchedRuns']} 班，缺段 {low}–{high} 秒。"
                f"竹中轉乘。現售單線 {blocks} 個閉塞區間，靜態重疊 0。")
    platforms = spec["platforms"]
    unit = platforms["unitsPerMetre"]
    for code, train in platforms["consists"].items():
        rows.append(f"{code} {train['cars']} 輛，中心距 {train['centreSpan']/unit} m，"
                    f"每端 {train['overhangEachEnd']/unit} m，全長 {train['required']/unit} m，"
                    f"收購公式 {train['acquisition']/unit:g} m，差 {train['shortfall']/unit} m，"
                    f"至少 {train['minimumMetres']} m")
    stations = platforms["stations"]
    rows.append(f"月台 {len(stations)} 站，最短 {min(s['plannedMetres'] for s in stations)} m")
    for code in platforms["consists"]:
        short = [f"{s['name']} {s['plannedMetres']} m" for s in stations if code in s["shortFor"]]
        rows.append(f"{code} 全列超出月台 {len(short)} 站：" + ("、".join(short) or "無"))
    rows.append("保守採官方較短值：" + "、".join(platforms["conservative"]))
    return "\n".join(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--summary", action="store_true")
    args = parser.parse_args()
    try:
        data = load_data()
        joined = validate(data)
        if args.summary:
            print(summary(data["spec"], joined))
    except (ValueError, KeyError, IndexError, TypeError, OSError, AttributeError) as error:
        print(f"1372 FAIL: {error}", file=sys.stderr)
        return 1
    print("1372 OK (testDataOnly)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
