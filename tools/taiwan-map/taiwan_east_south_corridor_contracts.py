#!/usr/bin/env python3
"""Decision 1388. Check the eastern and southern TRA corridor offline."""
import argparse
import sys
from collections import Counter
from itertools import product
from pathlib import Path

HERE = Path(__file__).resolve().parent
if __name__ == "__main__":
    sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import taiwan_contracts as tc  # noqa: E402
import taiwan_branch_through_contracts as branch  # noqa: E402
from taiwan_branch_through_contracts import expect, indexed, require  # noqa: E402

SOUTH = "南迴線"
DOUBLE = ("中央號誌", "古莊號誌")
OUTER = ("枋野", "大武")
JUNCTIONS = ("蘇澳新", "花蓮", "臺東", "枋寮")
OSM_TOLERANCE_M = 1.0


def load_data():
    # Reuse 1372's loader, including the source formulas and 1357's topology.
    resources = Path(tc.RAILWAYS)
    return {
        "spec": tc.load_contract(HERE / "taiwan_east_south_corridor_spec.json"),
        "schedule": tc.load_contract(resources / "tra-south-link-schedule.json"),
        "geometry": tc.load_contract(resources / "tra_platforms.json"),
        "branch": branch.load_data(),
    }


def check_signals(line, source):
    signals = line["signals"]
    expect("signal stations", set(signals), {"枋野", *DOUBLE})
    fangye = indexed(source["stations"], "name")["枋野"]
    expect("1357 枋野 passenger", fangye["passenger"], False)
    for name, signal in signals.items():
        expect(f"{name} allows_passenger_stop", signal["allows_passenger_stop"], False)
        expect(f"{name} in_schedule", signal["in_schedule"], name == "枋野")
        expect(f"{name} has_passing_loop", signal["has_passing_loop"], name != "中央號誌")
        expect(f"{name} passing_tracks", signal["passing_tracks"], 3 if name == "枋野" else None)
    expect("1357 枋野 tracks", fangye["passing_tracks"], signals["枋野"]["passing_tracks"])
    partial = line["partial"]
    expect("parallel_fraction", partial["parallel_fraction"], 0.739)
    expect("1357 partly", source["segments"][1]["partly"],
           {"double": list(DOUBLE), "parallel_fraction": partial["parallel_fraction"]})
    expect("chainage_m", partial["chainage_m"],
           {"枋野": 20500, "中央號誌": 23700, "古莊號誌": 40500, "大武": 43800})


def check_profile(key, line, source, data):
    """Expand the one partly double pair before comparing every physical edge."""
    step = 1 if key == SOUTH else -1
    names = line["stations"]
    expect(f"{key} stations", names, tc.stations_of(source)[::step])
    expect(f"{key} tra.json", names, tc.stations_of(data["tra"][key])[::step])
    stations = indexed(source["stations"], "name")
    edges = {pair[::step]: count for pair, count in tc.pair_tracks(source).items()}
    if key == SOUTH:
        check_signals(line, source)
        i = names.index("大武")
        names = names[:i] + list(DOUBLE) + names[i:]
        expect("枋野–大武", edges.pop(OUTER), 2)
        edges.update({("枋野", DOUBLE[0]): 1, DOUBLE: 2, (DOUBLE[1], "大武"): 1})

    start = 0
    previous = None
    for segment in line["segments"]:
        label = f"{key} {segment['from']}–{segment['to']}"
        expect(f"{label} continuity", segment["from"], names[start])
        end = names.index(segment["to"])
        require(end > start, f"{label} reversed or empty")
        expect(f"{label} electrified", segment["electrified"], True)
        tracks = segment["tracks"]
        require(tracks != previous, f"{label} redundant split")
        for i in range(start, end):
            expect(f"{label} tracks", tracks, edges[names[i], names[i + 1]])
        if tracks == 1:
            passing, excluded = [], []
            for name in names[start + 1:end]:
                count = stations[name]["passing_tracks"]
                station = tc.by_station(data["overtake"], name, data["east"]["station_data_aliases"])
                expect(f"{name} tracks", count, max(map(len, station["dirs"].values())))
                (passing if count >= 2 else excluded).append(name)
            expect(f"{label} passing", segment["passing"], passing)
            expect(f"{label} no_passing", segment["no_passing"], excluded)
        else:
            require("passing" not in segment and "no_passing" not in segment, f"{label} double")
        previous, start = tracks, end
    expect(f"{key} last station", names[start], names[-1])


def check_corridor(spec, data):
    east = data["east"]
    expect("profile decision", east["decision"], 1357)
    lines = indexed(east["lines"], "id")
    expect("1357 shared", tc.check_shared(east), [])
    expect("1357 segments", tc.check_segments(east), [])
    expect("1357 tracks", tc.check_tracks_in_game(east, data), [])
    expect("lines", set(spec["lines"]), set(branch.TRUNKS))
    for key, line in spec["lines"].items():
        check_profile(key, line, lines[key], data)

    junctions = indexed(spec["junctions"], "name")
    expect("junctions", list(junctions), list(JUNCTIONS))
    route = []
    for key, after, name in zip(branch.TRUNKS, (*branch.TRUNKS[1:], "屏東線"), JUNCTIONS):
        seam = junctions[name]
        expect(f"{name} lines", seam["lines"], [key, after])
        if after == "屏東線":
            require({"name": name, "line": key, "meets": [after]} in east["junctions_outside"],
                    "1357 missing 枋寮")
            expect("屏東線 endpoint", tc.stations_of(data["tra"][after])[-1], name)
        left, right = [indexed(data["tra"][k]["stations"], "name")[name] for k in (key, after)]
        expect(f"{name} coordinates", (left["lat"], left["lon"]), (right["lat"], right["lon"]))
        expect(f"{name} code", seam["code"], indexed(lines[key]["stations"], "name")[name]["code"])
        leg = spec["lines"][key]["stations"]
        if key == "宜蘭線":
            leg = leg[:leg.index(name) + 1]  # 蘇澳 stays on the Yilan Line.
        if key == SOUTH:
            leg = leg[::-1]
        if route:
            expect(f"{key} junction", leg[0], route[-1])
            leg = leg[1:]
        expect(f"{key} endpoint", leg[-1], name)
        route.extend(leg)
    require(len(route) == len(set(route)), "duplicate station in corridor")
    return route


def check_schedule(schedule, line, baseline):
    expect("date", schedule["date"], "20261019")
    expect("south_link date", baseline["date"], schedule["date"])
    trains = indexed(schedule["trains"], "train")
    expect("trains", len(trains), 44)
    expect("south_link trains", baseline["trains"], len(trains))
    names = line["stations"]
    short, calls, emu = {}, Counter(), Counter()
    directions, passes = Counter(), 0
    single_stops = {name: [] for segment in line["segments"] for name in segment.get("no_passing", [])}
    for number, train in trains.items():
        stops = train["stops"]
        require(isinstance(number, str) and number and len(stops) >= 2, f"invalid train {number}")
        visited = [s["name"] for s in stops]
        step = 1 if names.index(visited[0]) < names.index(visited[-1]) else -1
        directions[step] += 1
        if len(visited) != len(names):
            short[number] = [visited[0], visited[-1]]
        path = names[::step]
        start = path.index(visited[0])
        expect(f"{number} station sequence", visited, path[start:start + len(stops)])
        previous = -1
        for i, stop in enumerate(stops, 1):
            name = stop["name"]
            label = f"{number} {name}"
            expect(f"{label} order", stop["order"], i)
            arrival, departure = stop["arrSec"], stop["depSec"]
            require(type(arrival) is int and type(departure) is int and previous < arrival <= departure,
                    f"{label} times {previous} -> {arrival}/{departure}")
            previous = departure
            require(type(stop["stop"]) is bool, f"{label} stop must be boolean")
            if name in line["signals"]:
                expect(f"{label} stop", stop["stop"], False)
                passes += 1
            if stop["stop"]:
                calls[name] += 1
                if name in single_stops:
                    single_stops[name].append((arrival, departure, number))
                if "3000" in train["carName"]:
                    emu[name] += 1
            else:
                expect(f"{label} pass", arrival, departure)
                require(1 < i < len(stops), f"{label} endpoint not a call")
    departure_order = [(t["stops"][0]["depSec"], t["train"]) for t in trains.values()]
    require(departure_order == sorted(departure_order), "train departure order")
    for name, dwells in single_stops.items():
        dwells.sort()
        for a, b in zip(dwells, dwells[1:]):
            require(a[1] <= b[0], f"{name} no passing track for {a[2]} / {b[2]}")
    expect("short_turns", short, baseline["short_turns"])
    expect("directions", dict(directions), {1: 22, -1: 22})
    expect("each_direction", baseline["each_direction"], directions[1])
    expect("枋野 passes", passes, 40)
    expect("枋野 stop", baseline["fangye"]["stop"], False)
    expect("fangye", baseline["fangye"], {"passes": passes, "stops": calls["枋野"], "stop": False})
    expect("passenger_calls", dict(calls), baseline["passenger_calls"])
    return dict(emu)


def timed_path(stops, chainage):
    """Insert only estimated events, leaving the source timetable untouched."""
    path = indexed(stops, "name")
    if "枋野" in path:
        first, last = sorted(OUTER, key=lambda name: path[name]["order"])
        start = path[first]["depSec"]
        duration = path[last]["arrSec"] - start
        distance = abs(chainage[last] - chainage[first])
        for name in DOUBLE:
            offset = abs(chainage[name] - chainage[first])
            second = start + (duration * offset + distance // 2) // distance
            path[name] = {"arrSec": second, "depSec": second, "stop": False}
    return path


def overlaps(paths, first, last):
    """Compare every opposing pair, including multiple trains in the same window."""
    east, west = [], []
    for number, path in paths.items():
        if first not in path or last not in path:
            continue
        a, b = path[first], path[last]
        forward = a["depSec"] < b["arrSec"]
        if not forward:
            a, b = b, a
        require(a["depSec"] < b["arrSec"], f"{number} {first}–{last} empty interval")
        (east if forward else west).append((number, a["depSec"], b["arrSec"], a["stop"] and b["stop"]))
    for a, b in product(east, west):
        start, end = max(a[1], b[1]), min(a[2], b[2])
        if start < end:
            yield [a[0], b[0], start, end], a[3] and b[3]


def analyse(schedule, line):
    paths = {t["train"]: timed_path(t["stops"], line["partial"]["chainage_m"]) for t in schedule["trains"]}
    hints, conflicts = [], []
    for segment in line["segments"]:
        if segment["tracks"] != 1:
            continue
        # A stop without a loop (內獅) never releases a block.
        limits = [segment["from"], *segment["passing"], segment["to"]]
        for first, last in zip(limits, limits[1:]):
            for pair, confirmed in overlaps(paths, first, last):
                (conflicts if confirmed else hints).append([first, last, *pair])
    outer = [pair for pair, _ in overlaps(paths, *OUTER)]
    double = sorted((pair for pair, _ in overlaps(paths, *DOUBLE)), key=lambda p: p[2])
    return {"conflicts": conflicts, "hints": hints, "outer": outer, "double": double}


def check_analysis(result, baseline):
    require(not result["conflicts"], f"single-track conflict {result['conflicts']}")
    expect("single_conflicts", baseline["single_conflicts"], len(result["conflicts"]))
    expect("single_estimates", baseline["single_estimates"], len(result["hints"]))
    expect("fangye_dawu_overlaps", baseline["fangye_dawu_overlaps"], len(result["outer"]))
    expect("estimated_double_pairs", result["double"], baseline["estimated_double_pairs"])
    # Snapshot invariant only. An overlap in an approach need not extend
    # into the double-track section for a different timetable.
    expect("枋野–大武 vs 中央–古莊", {tuple(p[:2]) for p in result["outer"]},
           {tuple(p[:2]) for p in result["double"]})


def check_platforms(data, route, emu):
    source = data["branch"]
    plan = source["spec"]["platforms"]
    spec = data["spec"]["platforms"]
    expect("decision", source["spec"]["decision"], 1372)
    expect("1372 testDataOnly", source["spec"]["testDataOnly"], True)
    # Validates every station code and usable test length against both
    # formations, including the two half-pitch overhangs, in world units.
    branch.check_platforms(source, indexed(source["east"]["lines"], "id"))
    unit = plan["unitsPerMetre"]
    expect("unitsPerMetre", unit, 64)
    expect("standardPitch", plan["standardPitch"], 1024)
    expect("consists", set(spec["consists"]), set(branch.CARS))
    for code, train in plan["consists"].items():
        expect(f"{code} pitch", train["pitch"], 1299)
        expect(code, spec["consists"][code], {
            "cars": train["cars"], "standard_m": train["acquisition"] // unit,
            "required_m": train["required"] / unit, "shortfall_m": train["shortfall"] / unit,
            "minimum_m": train["minimumMetres"],
        })
    stations = indexed(plan["stations"], "name")
    expect("1372 stations", spec["stations"], list(stations))
    expect("south_emu3000_calls", emu, spec["south_emu3000_calls"])
    # Decision 1402: every South-Link EMU3000 call has a measured platform.
    unlisted = sorted(emu.keys() - stations.keys())
    require(not unlisted, f"south EMU3000 calls without a 1402 platform: {unlisted}")
    selected = stations.keys() | emu.keys()
    require(selected <= set(route), "platform outside corridor")
    short = [name for name in route if name in emu and "EMU3000" in stations[name]["shortFor"]]
    expect("south_emu3000_short", spec["south_emu3000_short"], short)
    rows = []
    for name in route:
        if name not in selected:
            continue
        planned = None
        if name in stations:
            planned = stations[name]["plannedMetres"]
        # A station-wide chord is only a screening proxy, never a usable face.
        # The 'derived' tier medians are not measurements.
        points = tc.by_station(data["geometry"]["stations"], name, source["east"]["station_data_aliases"])
        chord = tc.metres(*points[0], *points[1]) if points else None
        if name in stations and name not in branch.YILAN_MAJOR:
            # Decision 1402: an OSM reading is the bundled span, within a metre.
            osm = stations[name]["readings"].get("osm")
            require((osm is None) == (chord is None), f"{name} OSM reading {osm} beside span {chord}")
            if osm is not None:
                require(abs(osm - chord) < OSM_TOLERANCE_M, f"{name} OSM reading {osm} m, span {chord:.1f} m")
        rows.append((name, planned, emu.get(name), chord))
    return rows


def validate(data):
    spec = data["spec"]
    expect("decision", spec["decision"], 1388)
    expect("testDataOnly", spec["testDataOnly"], True)
    route = check_corridor(spec, data["branch"])
    line, baseline = spec["lines"][SOUTH], spec["south_link"]
    emu = check_schedule(data["schedule"], line, baseline)
    result = analyse(data["schedule"], line)
    check_analysis(result, baseline)
    result["route"] = route
    result["platforms"] = check_platforms(data, route, emu)
    return result


def clock(seconds):
    return f"{seconds // 3600:02}:{seconds // 60 % 60:02}:{seconds % 60:02}"


def report(spec, result):
    lines = [f"八堵至枋寮 {len(result['route'])} 站（含枋野），接點 " + "、".join(JUNCTIONS)]
    for key in branch.TRUNKS:
        segments = spec["lines"][key]["segments"]
        profile = " ".join(f"{s['from']}–{s['to']}{'單' if s['tracks'] == 1 else '雙'}" for s in segments)
        lines.append(f"{key} 電化 {profile}")
    day = spec["south_link"]
    lines.append(f"{day['date']} 南迴 {day['trains']} 班，各向 {day['each_direction']} 班，"
                 f"短程 {len(day['short_turns'])} 班。枋野 {day['fangye']['passes']} 班全數 stop=false")
    lines.append(f"單線兩車兩端皆停衝突 {len(result['conflicts'])}，含通過估時提示 {len(result['hints'])} 筆")
    for first, last, east, west, start, end in result["hints"]:
        lines.append(f"  {first}–{last} {east}/{west} {clock(start)}–{clock(end)}")
    lines.append(f"1357 若枋野–大武視為單一單線區間，對向重疊 {len(result['outer'])} 對（含估時）")
    lines.append(f"中央號誌–古莊號誌雙線推估同時在線 {len(result['double'])} 對（往臺東／往枋寮）")
    for east, west, start, end in result["double"]:
        lines.append(f"  {east}/{west} {clock(start)}–{clock(end)}（{end - start} 秒）")
    trains = spec["platforms"]["consists"]
    for code in branch.CARS:
        t = trains[code]
        lines.append(f"{code} {t['cars']} 輛，全長 {t['required_m']} m，標準 {t['standard_m']} m，"
                     f"短 {t['shortfall_m']} m，至少 {t['minimum_m']} m")
    lines.append("站名｜1402 月台 m｜南迴 3000 實停班次｜站區跨度 m｜依跨度估算短少 m（EMU3000／PP）")
    for name, planned, calls, chord in result["platforms"]:
        proxy = "未知｜未知"
        if chord is not None:
            gaps = [max(0, trains[k]["required_m"] - chord) for k in branch.CARS]
            proxy = f"{chord:.1f}｜{gaps[0]:.1f}／{gaps[1]:.1f}"
        lines.append(f"  {name}｜{planned or '未列'}｜{calls or '—'}｜{proxy}")
    lines.append("站區跨度取自 © OpenStreetMap contributors（ODbL 1.0），各面有效長仍待核。")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check all inputs (default)")
    parser.add_argument("--report", action="store_true", help="include checked profiles, pairs and platform gaps")
    args = parser.parse_args()
    try:
        data = load_data()
        result = validate(data)
        if args.report:
            print(report(data["spec"], result))
    except OSError as error:
        print(f"1388 FAIL: {Path(error.filename).name}: {error.strerror}", file=sys.stderr)
        return 1
    except (ValueError, KeyError, TypeError, IndexError, AttributeError) as error:
        print(f"1388 FAIL: {error}", file=sys.stderr)
        return 1
    print("1388 OK (testDataOnly)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
