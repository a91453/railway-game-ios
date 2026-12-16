#!/usr/bin/env python3
"""Decision 1367: extract the runs of the TRA South-Link Line (Fangliao to
Taitung, 12 stations) for sale on the Taiwan real-world map, from the
reference website's `tra_schedule_dense.json` (TRA open data, 2026-10-16
to 2026-10-29), and append or replace its entry (`"id": "southlink"`,
`"network": "南迴線"`) in `RailwayGameApp/Resources/RealRailways/tra_branch_runs.json`.

    python3 -I tools/real-timetables/extract_south_link_runs.py \\
        <reference>/Railway/rail-reference/regions/taiwan/source/data/tra_schedule_dense.json \\
        RailwayGameApp/Resources/RealRailways/tra.json \\
        RailwayGameApp/Resources/RealRailways/tra_branch_runs.json

With `--check` in front of the arguments it writes nothing and exits 1
when the entry the file has is not the one the timetable gives.

With `--dry-run` in front of `<source> <tra.json> [out_path]` it writes
nothing, validates the extracted runs and track layout (and, if `out_path`
is given, checks that merging into it produces valid JSON), prints summary
statistics, and exits 0.

Design notes, as `extract_north_link_runs.py` (decision 1360) and
`extract_taitung_runs.py` (decision 1363) do the North-Link and Taitung Lines:
- Stations are all 12 of `tra.json`'s `南迴線`, in the file's order, from
  枋寮 to 臺東.
- Trains are all regular TRA trains of the timetable's first week (no
  holiday) that call at least once on the line past 枋寮, excluding the
  one-off charters (`專`, `其他`).
- Fangye (枋野) is a signal crossing station (`SIGNAL_STATIONS`) with no
  passenger service: its `stop` flag is always forced to `false`, so every
  regular run passing through it lists 枋野 in `passes`.
- A train that comes from beyond 枋寮 (the Pingtung Line) or goes on beyond
  臺東 (the Taitung Line) calls at that end at the time it passes or stops
  there, so the expresses run the whole line rather than starting between.
- Stations skipped between a train's first and last calls are its `passes`
  (decision 605); each limited express keeps the timetable's `carName` as
  its `model` (decision 1127).
- The trains stand overnight at the two ends, five at 枋寮 (Fangliao
  sidings) and four at 臺東, on its four tracks (decision 1601: the
  Taitung depot is the Taitung Line's, bought with it alone): nine sets, balancing the week with only two positioning runs (one Friday
  night after the Friday-only westbound express and one Saturday morning
  before the Saturday-only eastbound express) and zero daytime weekday
  positioning runs.
- Station `tracks`: 枋寮 and 臺東 as many as stand there at once with the
  Fangliao sidings taking those that wait long at 枋寮
  (`extract_metro_runs.depot_tracks`); 臺東's four hold its overnight sets;
  every intermediate station as many tracks as its real station has where a
  train may stand (`PASSING`, from `tra_overtake_tracks.json`): 內獅 has 1
  track (no passing), 枋野 has 3 tracks (signal crossing station), 大武,
  瀧溪 and 金崙 have 3, 加祿 has 4, and 枋山, 太麻里, 知本 and 康樂 have 2.
"""
import importlib.util
import json
import os
import sys

NETWORK = "南迴線"
GAME_ID = "southlink"
ALIASES = {}
BOUNDARY_STOPS = {"枋寮", "臺東"}
SIGNAL_STATIONS = {"枋野"}
OVERNIGHT = {"枋寮": 5, "臺東": 4}
# 枋寮's overnight sets stand in the Fangliao sidings past the station
# (decision 1601); 臺東's on its own four tracks, as many as stand there at
# once overnight, the Taitung depot being the Taitung Line's.
DEPOTS = ("枋寮",)
# Intermediate stations along the line and how many tracks each has where a
# train may stand (`tra_overtake_tracks.json`'s maximum per direction):
# 內獅 has 1 track (cannot pass two trains); 枋野 is a signal crossing
# station with 3 tracks (no passenger calls).
PASSING = {
    "加祿": 4,
    "內獅": 1,
    "枋山": 2,
    "枋野": 3,
    "大武": 3,
    "瀧溪": 3,
    "金崙": 3,
    "太麻里": 2,
    "知本": 2,
    "康樂": 2,
}
LOCAL_TYPES = {"區間車", "區間快"}


def load_tool(name):
    here = os.path.dirname(os.path.abspath(__file__))
    spec = importlib.util.spec_from_file_location(name, os.path.join(here, f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def renamed(data):
    """The timetable with its stations named as the game names them."""
    if not ALIASES:
        return data
    return {
        **data,
        "trains": [
            {
                **train,
                "stops": [
                    {**stop, "name": ALIASES.get(stop["name"], stop["name"])}
                    for stop in train["stops"]
                ],
            }
            for train in data["trains"]
        ],
    }


def line_stops(tra):
    """The line's stations, 枋寮 first, as `tra.json` has them."""
    line = next(l for l in tra["lines"] if l["id"] == NETWORK)
    return [s["name"] for s in line["stations"]]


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
        if not any(
            s.get("stop") and s["name"] in inner and s["name"] not in SIGNAL_STATIONS
            for s in train["stops"]
        ):
            continue
        inside = [i for i, s in enumerate(train["stops"]) if s["name"] in stop_set]
        if not inside:
            continue
        on_line = [
            dict(
                train["stops"][i],
                stop=(False if train["stops"][i]["name"] in SIGNAL_STATIONS else bool(train["stops"][i].get("stop"))),
            )
            for i in inside
        ]
        first = inside[0]
        last = inside[-1]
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


def entry(data, tra, overnight=OVERNIGHT):
    """The line's entry of `tra_branch_runs.json`, as the tools write it."""
    branch = load_tool("extract_branch_runs")
    metro = load_tool("extract_metro_runs")
    stops = line_stops(tra)
    data = renamed(data)
    days = branch.weekdays(data)
    found, found_days, passed, models = extract_trains(data, days, stops)
    line, problem = branch.line_runs({"trains": found}, found_days, stops, start=overnight, prompt="spare")
    if problem:
        sys.exit(f"{GAME_ID}: left out: {problem}")
    at_depot = metro.depot_tracks(branch, line["runs"], line["overnight"], stops, DEPOTS)
    tracks = {}
    for s in stops:
        if s in DEPOTS or s in BOUNDARY_STOPS:
            tracks[s] = at_depot[s]
        elif s in PASSING:
            tracks[s] = PASSING[s]
        else:
            tracks[s] = 2
        # Never fewer than the timetable stands there at once with the
        # depots taking their trains in.
        if at_depot[s] > tracks[s]:
            sys.exit(f"{GAME_ID}: {s} stands {at_depot[s]} trains at once, more than its {tracks[s]} tracks")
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


def with_entry(existing, text, network=NETWORK):
    """`tra_branch_runs.json`'s text with the line's entry `text` in place
    of the one it has (or last, where it has none)."""
    head, rest = existing.split(',"lines":[\n', 1)
    parts = rest.rstrip().removesuffix("]}").rstrip().split("\n]},\n")
    parts = [p if p.endswith("\n]}") else p + "\n]}" for p in parts]
    kept = [p for p in parts if json.loads(p)["network"] != network]
    if len(kept) == len(parts):
        kept.append(text)
    else:
        kept.insert(next(i for i, p in enumerate(parts) if json.loads(p)["network"] == network), text)
    return head + ',"lines":[\n' + ",\n".join(kept) + "\n]}\n"


def main(arguments):
    check = False
    dry_run = False
    if arguments[:1] == ["--check"]:
        check = True
        arguments = arguments[1:]
    elif arguments[:1] == ["--dry-run"]:
        dry_run = True
        arguments = arguments[1:]
    if dry_run:
        if len(arguments) not in (2, 3):
            print(__doc__)
            return 2
        source, network_path = arguments[0], arguments[1]
        out_path = arguments[2] if len(arguments) == 3 else None
    else:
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
    signal_passes = sum(
        1 for r in line["runs"]
        if not r.get("positioning") and any(s in r.get("passes", ()) for s in SIGNAL_STATIONS)
    )
    print(
        f"{GAME_ID} ({NETWORK}): {line['stops'][0]}–{line['stops'][-1]} ({len(line['stops'])} stops), "
        f"{real} real trains, {len(line['runs']) - real} positioning runs, "
        f"{sum(line['overnight'].values())} trainsets, overnight {line['overnight']}, "
        f"tracks {line['tracks']}, signal-station passes {signal_passes}"
    )
    rendered = entry_text(line)
    parsed_entry = json.loads(rendered)
    assert parsed_entry["network"] == NETWORK and parsed_entry["id"] == GAME_ID
    if dry_run:
        if out_path is not None:
            with open(out_path, encoding="utf-8") as f:
                existing = f.read()
            merged = with_entry(existing, rendered)
            parsed = json.loads(merged)
            assert any(l["network"] == NETWORK for l in parsed["lines"])
            print(f"{out_path}: dry-run merge ok ({len(merged.encode())} bytes, {len(parsed['lines'])} lines)")
        else:
            print(f"{GAME_ID}: dry-run ok ({len(rendered.encode())} bytes)")
        return 0
    with open(out_path, encoding="utf-8") as f:
        existing = f.read()
    text = with_entry(existing, rendered)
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
