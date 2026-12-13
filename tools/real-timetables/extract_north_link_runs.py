#!/usr/bin/env python3
"""Decision 1360: extract the runs of the TRA North-Link Line (Su'aoxin to
Hualien, 13 stations) for sale on the Taiwan real-world map, from the
reference website's `tra_schedule_dense.json` (TRA open data, 2026-10-16
to 2026-10-29), and append or replace its entry (`"id": "northlink"`,
`"network": "北迴線"`) in `RailwayGameApp/Resources/RealRailways/tra_branch_runs.json`.

    python3 -I tools/real-timetables/extract_north_link_runs.py \\
        <reference>/Railway/rail-reference/regions/taiwan/source/data/tra_schedule_dense.json \\
        RailwayGameApp/Resources/RealRailways/tra.json \\
        RailwayGameApp/Resources/RealRailways/tra_branch_runs.json

With `--check` in front of the arguments it writes nothing and exits 1
when the entry the file has is not the one the timetable gives.

Design notes, as `extract_yilan_runs.py` (decision 1093) does the Yilan Line:
- Stations are all 13 of `tra.json`'s `北迴線`, from the junction with the
  Yilan Line (蘇澳新) to the end (花蓮): the reverse of the file's order.
- The timetable calls Xincheng `新城`; the game's line, map and names
  call it `新城 (太魯閣)` (`tra.json`, `station_names.json`), so the
  timetable's name is read as the game's.
- Trains are all regular TRA trains of the timetable's first week (no
  holiday) that call at least once on the line past 蘇澳新, but the
  one-off charters (`專`, `其他`).
- A train that comes from beyond 蘇澳新 (the Yilan Line) or goes on beyond
  花蓮 (the Taitung Line) calls at that end at the time it passes or stops
  there, so the expresses run the whole line rather than starting
  between.
- Stations skipped between a train's first and last calls are its
  `passes` (decision 605); each limited express keeps the timetable's
  `carName` as its `model` (decision 1127).
- The trains stand overnight at the two ends, ten at 花蓮 (in the Hualien
  depot beside the line, `RealLineDepotSite.hualien`) and five at 蘇澳新:
  fifteen sets, the fewest the week's runs balance with at those two.
- Station `tracks`: 花蓮 as many as stand there at once with the depot
  taking those that wait long (`extract_metro_runs.depot_tracks`),
  蘇澳新 as many as stand there at once (the junction end, with no depot
  of the line's own), four at the three stations with real passing loops
  each side where the expresses overtake (新城 (太魯閣), 和平, 南澳), two
  at every other station.
"""
import importlib.util
import json
import os
import sys

NETWORK = "北迴線"
GAME_ID = "northlink"
ALIASES = {"新城": "新城 (太魯閣)"}
BOUNDARY_STOPS = {"蘇澳新", "花蓮"}
OVERTAKE_STATIONS = {"新城 (太魯閣)", "和平", "南澳"}
OVERNIGHT = {"花蓮": 10, "蘇澳新": 5}
DEPOT_ENDS = ("花蓮",)
LOCAL_TYPES = {"區間車", "區間快"}


def load_tool(name):
    here = os.path.dirname(os.path.abspath(__file__))
    spec = importlib.util.spec_from_file_location(name, os.path.join(here, f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def renamed(data):
    """The timetable with its stations named as the game names them."""
    for train in data["trains"]:
        for stop in train["stops"]:
            stop["name"] = ALIASES.get(stop["name"], stop["name"])
    return data


def line_stops(tra):
    """The line's stations, junction first."""
    line = next(l for l in tra["lines"] if l["id"] == NETWORK)
    return [s["name"] for s in reversed(line["stations"])]


def extract_trains(data, days, stops):
    """The line's trains as `extract_branch_runs` reads them, each train's
    passed stations and each limited express's model."""
    stop_set = set(stops)
    inner = stop_set - {stops[0]}
    out, out_days, passed, models = [], {}, {}, {}
    for index, train in enumerate(data["trains"]):
        if index not in days:
            continue
        if "專" in train.get("carName", "") or train["typeName"] == "其他":
            continue
        if not any(s.get("stop") and s["name"] in inner for s in train["stops"]):
            continue
        on_line = [dict(s, stop=bool(s.get("stop"))) for s in train["stops"] if s["name"] in stop_set]
        first = next(i for i, s in enumerate(train["stops"]) if s["name"] == on_line[0]["name"])
        last = len(train["stops"]) - 1 - next(
            i for i, s in enumerate(reversed(train["stops"])) if s["name"] == on_line[-1]["name"]
        )
        if on_line[0]["name"] in BOUNDARY_STOPS and first > 0:
            on_line[0]["stop"] = True
        if on_line[-1]["name"] in BOUNDARY_STOPS and last < len(train["stops"]) - 1:
            on_line[-1]["stop"] = True
        while on_line and not on_line[0]["stop"]:
            on_line.pop(0)
        while on_line and not on_line[-1]["stop"]:
            on_line.pop()
        if len(on_line) < 2:
            continue
        positions = [stops.index(s["name"]) for s in on_line]
        step = 1 if positions[-1] > positions[0] else -1
        if positions != list(range(positions[0], positions[-1] + step, step)):
            sys.exit(f"train {train['train']} skips stations out of order: {[s['name'] for s in on_line]}")
        out_days[len(out)] = days[index]
        out.append({"train": train["train"], "typeName": train["typeName"], "stops": on_line})
        skipped = [s["name"] for s in on_line[1:-1] if not s["stop"]]
        if skipped:
            passed[train["train"]] = skipped
        if train["typeName"] not in LOCAL_TYPES:
            models[train["train"]] = train.get("carName") or train["typeName"]
    return out, out_days, passed, models


def entry(data, tra):
    """The line's entry of `tra_branch_runs.json`, as the tools write it."""
    branch = load_tool("extract_branch_runs")
    metro = load_tool("extract_metro_runs")
    stops = line_stops(tra)
    data = renamed(data)
    days = branch.weekdays(data)
    found, found_days, passed, models = extract_trains(data, days, stops)
    line, problem = branch.line_runs({"trains": found}, found_days, stops, start=OVERNIGHT, prompt="spare")
    if problem:
        sys.exit(f"{GAME_ID}: left out: {problem}")
    at_depot = metro.depot_tracks(branch, line["runs"], line["overnight"], stops, DEPOT_ENDS)
    tracks = {}
    for s in stops:
        if s in DEPOT_ENDS:
            tracks[s] = at_depot[s]
        elif s == stops[0]:
            tracks[s] = line["tracks"][s]
        elif s in OVERTAKE_STATIONS:
            tracks[s] = 4
        else:
            tracks[s] = 2
    line["tracks"] = tracks
    for run in line["runs"]:
        if run.get("positioning"):
            continue
        skipped = [c[0] for c in run["calls"][1:-1] if c[0] in passed.get(run["train"], ())]
        if skipped:
            run["passes"] = skipped
        if run["train"] in models:
            run["model"] = models[run["train"]]
    return {"id": GAME_ID, "network": NETWORK, **line}


def entry_text(entry):
    head = json.dumps({k: v for k, v in entry.items() if k != "runs"}, ensure_ascii=False, separators=(",", ":"))
    body = ",\n".join(json.dumps(run, ensure_ascii=False, separators=(",", ":")) for run in entry["runs"])
    return head[:-1] + ',"runs":[\n' + body + "\n]}"


def with_entry(existing, text):
    """`tra_branch_runs.json`'s text with the line's entry `text` in place
    of the one it has (or last, where it has none)."""
    head, rest = existing.split(',"lines":[\n', 1)
    parts = rest.rstrip().removesuffix("]}").rstrip().split("\n]},\n")
    parts = [p if p.endswith("\n]}") else p + "\n]}" for p in parts]
    kept = [p for p in parts if json.loads(p)["network"] != NETWORK]
    if len(kept) == len(parts):
        kept.append(text)
    else:
        kept.insert(next(i for i, p in enumerate(parts) if json.loads(p)["network"] == NETWORK), text)
    return head + ',"lines":[\n' + ",\n".join(kept) + "\n]}\n"


def main(arguments):
    check = arguments[:1] == ["--check"]
    if check:
        arguments = arguments[1:]
    if len(arguments) != 3:
        print(__doc__)
        return 2
    source, network_path, out_path = arguments
    with open(source, encoding="utf-8") as f:
        data = json.load(f)
    with open(network_path, encoding="utf-8") as f:
        tra = json.load(f)
    line = entry(data, tra)
    real = sum(1 for r in line["runs"] if not r.get("positioning"))
    print(
        f"{GAME_ID} ({NETWORK}): {line['stops'][0]}–{line['stops'][-1]} ({len(line['stops'])} stops), "
        f"{real} real trains, {len(line['runs']) - real} positioning runs, "
        f"{sum(line['overnight'].values())} trainsets, overnight {line['overnight']}, tracks {line['tracks']}"
    )
    with open(out_path, encoding="utf-8") as f:
        existing = f.read()
    text = with_entry(existing, entry_text(line))
    parsed = json.loads(text)
    assert any(l["network"] == NETWORK for l in parsed["lines"])
    if check:
        if text != existing:
            print(f"{out_path}: the {NETWORK} entry is not the one the timetable gives; run without --check")
            return 1
        print(f"{out_path}: the {NETWORK} entry is the timetable's")
        return 0
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"{out_path}: {len(text.encode())} bytes, {len(parsed['lines'])} lines")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
