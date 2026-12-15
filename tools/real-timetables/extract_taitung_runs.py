#!/usr/bin/env python3
"""Decision 1363: extract the runs of the TRA Taitung Line (Taitung to
Hualien, 27 stations) for sale on the Taiwan real-world map, from the
reference website's `tra_schedule_dense.json` (TRA open data, 2026-10-16
to 2026-10-29), and append or replace its entry (`"id": "taitung"`,
`"network": "臺東線"`) in `RailwayGameApp/Resources/RealRailways/tra_branch_runs.json`.

    python3 -I tools/real-timetables/extract_taitung_runs.py \\
        <the reference website's data>/tra_schedule_dense.json \\
        RailwayGameApp/Resources/RealRailways/tra.json \\
        RailwayGameApp/Resources/RealRailways/tra_branch_runs.json

With `--check` in front of the arguments it writes nothing and exits 1
when the entry the file has is not the one the timetable gives.

Design notes, as `extract_north_link_runs.py` (decision 1360) does the
North-Link Line:
- Stations are all 27 of `tra.json`'s `臺東線`, in the file's order, from
  臺東 to 花蓮, the order `RealLineTrackProfile.taitungLine` declares its
  single and double stretches in.
- Trains are all regular TRA trains of the timetable's first week (no
  holiday) that call at least once on the line past 臺東, but the one-off
  charters (`專`, `其他`).
- A train that comes from beyond 臺東 (the South-Link Line) or goes on
  beyond 花蓮 (the North-Link Line) calls at that end at the time it
  passes or stops there, so the expresses run the whole line rather than
  starting between.
- Stations skipped between a train's first and last calls are its
  `passes` (decision 605); each limited express keeps the timetable's
  `carName` as its `model` (decision 1127).
- The trains stand overnight at 臺東 (nine, in the Taitung depot beside
  the line north of the station, `RealLineDepotSite.taitung`), at 玉里
  (three, in the Yuli sidings beside the line south of the station,
  `RealLineDepotSite.yuli`) and at 花蓮 (four, on its platforms): sixteen
  sets. The few real trains that start the morning at 光復, 壽豐 and 關山
  are brought there by positioning runs, so no set stands overnight on a
  single line's passing loop.
- Station `tracks`: 臺東 and 玉里 as many as stand there at once with the
  depots taking those that wait long (`extract_metro_runs.depot_tracks`);
  花蓮 as many as stand there at once (the end it shares with the
  North-Link Line, with no depot of the line's own); 玉里 four (two main
  tracks and a loop outside each, the line's one station where the
  expresses overtake); every station of a single stretch as many tracks
  as its real station has where a train may stand (`PASSING`, from
  `tra_overtake_tracks.json`: one where two trains cannot pass); every
  other station of a double stretch two.
"""
import importlib.util
import json
import os
import sys

NETWORK = "臺東線"
GAME_ID = "taitung"
ALIASES = {}
BOUNDARY_STOPS = {"臺東", "花蓮"}
OVERTAKE_STATIONS = {"玉里"}
OVERNIGHT = {"臺東": 9, "玉里": 3, "花蓮": 4}
# The stations whose overnight trains stand in a depot of the line's own:
# 臺東's in the Taitung depot, 玉里's in the Yuli sidings.
DEPOTS = ("臺東", "玉里")
# The stations of the single stretches between their ends and how many
# tracks each has a train may stand on (`tra_overtake_tracks.json`'s
# most for a way through it): 瑞和, 大富 and 平和 one, where two trains
# cannot pass.
PASSING = {
    "鹿野": 2, "瑞源": 3, "瑞和": 1, "關山": 4, "海端": 2, "池上": 2, "富里": 3, "東竹": 2,
    "富源": 4, "大富": 1,
    "平和": 1, "志學": 2, "吉安": 2,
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
    for train in data["trains"]:
        for stop in train["stops"]:
            stop["name"] = ALIASES.get(stop["name"], stop["name"])
    return data


def line_stops(tra):
    """The line's stations, 臺東 first, as `tra.json` has them."""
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
    at_depot = metro.depot_tracks(branch, line["runs"], line["overnight"], stops, DEPOTS)
    tracks = {}
    for s in stops:
        if s in OVERTAKE_STATIONS:
            tracks[s] = 4
        elif s in DEPOTS:
            tracks[s] = at_depot[s]
        elif s == stops[-1]:
            tracks[s] = line["tracks"][s]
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
