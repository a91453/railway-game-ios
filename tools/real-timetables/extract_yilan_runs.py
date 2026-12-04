#!/usr/bin/env python3
"""Decision 1093: extract the runs of the TRA Yilan Line (Badu to Su'ao,
27 stations) for sale on the Taiwan real-world map, from the reference
website's `tra_schedule_dense.json` (TRA open data, 2026-10-16 to 2026-10-29),
and append/replace its entry (`"id": "yilan"`, `"network": "宜蘭線"`) in
`RailwayGameApp/Resources/RealRailways/tra_branch_runs.json`.

    python3 -I tools/real-timetables/extract_yilan_runs.py \\
        ../railway-reference-private/Railway/rail-reference/regions/taiwan/source/data/tra_schedule_dense.json \\
        RailwayGameApp/Resources/RealRailways/tra.json \\
        RailwayGameApp/Resources/RealRailways/tra_branch_runs.json \\
        Sources/GamePresentation/YilanLineExpressRunsTable.swift

Design notes:
- Stations are all 27 stations of `tra.json`'s `宜蘭線` in North-to-South order
  (八堵 to 蘇澳).
- Trains are all regular scheduled TRA trains in the timetable's first week
  (no holiday) that call at least once past 八堵 on the Yilan Line, excluding:
  1) Pingxi / Shen'ao branch through-trains (which call on `大華..菁桐` or
     `海科館..八斗子`; their DR1000 diesel railcar service already runs on the
     separately acquirable `tra:PINGXI` and `tra:SHENAO` branch lines), and
  2) One-off charter specials (`專`, `其他`) that do not form regular service.
- Trains continuing beyond 八堵 (to/from the Western Trunk Line) or beyond
  蘇澳新 (to/from the North-Link Line) call at their passing/stopping time at
  the boundary station, as `extract_yilan_schedule.py` does for the TRA demo,
  so expresses run the whole Yilan corridor rather than starting mid-line.
- Stations skipped by a train between its first and last calls (expresses
  passing local stops, and 新馬 where no train called that week) are recorded
  in `passes` (decision 605).
- Overnight trainsets stand at the four yards/terminals (`八堵` 10 in the
  north-end sidings toward Qidu, `宜蘭` 7 in Yilan Depot, `蘇澳新` 5 in
  Su'aoxin Sidings, `蘇澳` 3 at the Su'ao terminus: 25 trainsets in all).
- Decision 1127: each limited express keeps the timetable's `carName` as its
  run's `model` (`自強(3000障)`, `自強(普,障)`, `自強(太,障)`, `自強(PP障)`,
  `自強(D31)`, `莒光`), which the game draws it as; local trains have none.
- Station `tracks` are capped to what the game lays: 7 at 八堵 (north end
  with depot), 3 at 蘇澳 (south terminus), 4 at the 13 real overtake /
  multi-island stations, and 2 at the remaining double-track stations.
"""
import importlib.util
import json
import os
import sys

NETWORK = "宜蘭線"
GAME_ID = "yilan"
BOUNDARY_STOPS = {"八堵", "蘇澳新"}
BRANCH_STOPS = {"大華", "十分", "望古", "嶺腳", "平溪", "菁桐", "海科館", "八斗子"}
OVERTAKE_STATIONS = {
    "四腳亭", "瑞芳", "猴硐", "雙溪", "福隆", "大里", "龜山",
    "頭城", "礁溪", "宜蘭", "羅東", "冬山", "蘇澳新",
}
OVERNIGHT = {"八堵": 10, "宜蘭": 7, "蘇澳新": 5, "蘇澳": 3}
RECOVERY_STOPS = ("八堵", "蘇澳", "蘇澳新", "宜蘭")
END_TRACKS = {"八堵": 7, "蘇澳": 3}
LOCAL_TYPES = {"區間車", "區間快"}


def load_tool(name):
    here = os.path.dirname(os.path.abspath(__file__))
    spec = importlib.util.spec_from_file_location(name, os.path.join(here, f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def extract_trains(data, days, stops):
    """All regular scheduled Yilan Line trains as `extract_branch_runs` reads
    them, plus each train's passed stations map."""
    stop_set = set(stops)
    inner = stop_set - {stops[0]}
    out = []
    out_days = {}
    passed = {}
    models = {}
    for index, train in enumerate(data["trains"]):
        if index not in days:
            continue
        all_names = {s["name"] for s in train["stops"]}
        if all_names & BRANCH_STOPS:
            continue
        if "專" in train.get("carName", "") or train["typeName"] == "其他":
            continue
        if not any(s.get("stop") and s["name"] in inner for s in train["stops"]):
            continue
        on_line = [dict(s, stop=bool(s.get("stop"))) for s in train["stops"] if s["name"] in stop_set]
        if not on_line:
            continue
        first_orig = next(i for i, s in enumerate(train["stops"]) if s["name"] == on_line[0]["name"])
        last_orig = len(train["stops"]) - 1 - next(
            i for i, s in enumerate(reversed(train["stops"])) if s["name"] == on_line[-1]["name"]
        )
        if on_line[0]["name"] in BOUNDARY_STOPS and first_orig > 0:
            on_line[0]["stop"] = True
        if on_line[-1]["name"] in BOUNDARY_STOPS and last_orig < len(train["stops"]) - 1:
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
        out_index = len(out)
        out.append({"train": train["train"], "typeName": train["typeName"], "stops": on_line})
        out_days[out_index] = days[index]
        skipped = [s["name"] for s in on_line[1:-1] if not s["stop"]]
        if skipped:
            passed[train["train"]] = skipped
        # Decision 1127: what a limited express runs as (the timetable's
        # `carName`: `自強(3000障)`, `自強(普,障)`, `自強(太,障)`, `自強(PP障)`,
        # `自強(D31)`, `莒光`), which the game draws it as; a local train
        # has none and runs as the line's.
        if train["typeName"] not in LOCAL_TYPES:
            models[train["train"]] = train.get("carName") or train["typeName"]
    return out, out_days, passed, models


def swift_table(runs):
    """Decision 1127: `YilanLineExpressRuns.swift`'s table, each limited
    express run's first departure, last arrival and `model`, in the
    order of its first departure."""
    rows = sorted(
        (run["calls"][0][2], run["calls"][-1][1], sum(1 << day for day in run["days"]), run["model"], run["train"])
        for run in runs if run.get("model")
    )
    lines = [
        f'        Run(start: {start}, end: {end}, days: 0b{days:07b}, model: "{model}"), // {train}'
        for start, end, days, model, train in rows
    ]
    return (
        "// Written by tools/real-timetables/extract_yilan_runs.py (decision 1127); do not edit by hand.\n"
        "// YilanLineExpressRunsTests checks it against tra_branch_runs.json.\n\n"
        "extension YilanLineExpressRuns {\n"
        "    /// Each limited express of the Yilan Line's timetable: its first\n"
        "    /// departure and last arrival, seconds of the day, the weekdays it\n"
        "    /// runs (bit 0 Sunday), and what the timetable says it runs as\n"
        "    /// (its `carName`).\n"
        "    static let runs: [Run] = [\n" + "\n".join(lines) + "\n    ]\n}\n"
    )


def main(source, network_path, out_path, swift_path=None):
    branch = load_tool("extract_branch_runs")
    metro = load_tool("extract_metro_runs")

    data = json.load(open(source, encoding="utf-8"))
    tra = json.load(open(network_path, encoding="utf-8"))
    yilan = next(l for l in tra["lines"] if l["id"] == NETWORK)
    stops = [s["name"] for s in reversed(yilan["stations"])]
    days = branch.weekdays(data)

    found, found_days, passed, models = extract_trains(data, days, stops)
    branch.RECOVERY = {s: 300 for s in RECOVERY_STOPS}
    line, problem = branch.line_runs({"trains": found}, found_days, stops, start=OVERNIGHT, prompt="spare")
    if problem:
        sys.exit(f"{GAME_ID}: left out: {problem}")

    depot_counts = metro.depot_tracks(branch, line["runs"], line["overnight"], stops, tuple(OVERNIGHT.keys()))
    tracks = {}
    for s in stops:
        if s in END_TRACKS:
            tracks[s] = END_TRACKS[s]
        elif s in OVERTAKE_STATIONS:
            tracks[s] = 4
        else:
            tracks[s] = min(max(2, depot_counts[s]), 2)
    line["tracks"] = tracks

    for run in line["runs"]:
        if not run.get("positioning"):
            skipped = [c[0] for c in run["calls"][1:-1] if c[0] in passed.get(run["train"], ())]
            if skipped:
                run["passes"] = skipped
            if run["train"] in models:
                run["model"] = models[run["train"]]

    real = sum(1 for r in line["runs"] if not r.get("positioning"))
    print(
        f"{GAME_ID} ({NETWORK}): {stops[0]}–{stops[-1]} ({len(stops)} stops), "
        f"{real} real trains, {len(line['runs']) - real} positioning runs, "
        f"{sum(line['overnight'].values())} trainsets, overnight {line['overnight']}"
    )

    entry = {"id": GAME_ID, "network": NETWORK, **line}
    entry_head = json.dumps({k: v for k, v in entry.items() if k != "runs"}, ensure_ascii=False, separators=(",", ":"))
    entry_body = ",\n".join(json.dumps(run, ensure_ascii=False, separators=(",", ":")) for run in entry["runs"])
    entry_text = entry_head[:-1] + ',"runs":[\n' + entry_body + "\n]}"

    with open(out_path, encoding="utf-8") as f:
        existing = f.read()
    head, rest = existing.split(',"lines":[\n', 1)
    parts = rest.rstrip().removesuffix("]}").rstrip().split("\n]},\n")
    parts = [p if p.endswith("\n]}") else p + "\n]}" for p in parts]
    parts = [p for p in parts if json.loads(p)["network"] != NETWORK] + [entry_text]
    text = head + ',"lines":[\n' + ",\n".join(parts) + "\n]}\n"
    parsed = json.loads(text)
    assert parsed["lines"][-1]["network"] == NETWORK
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"{out_path}: {len(text.encode())} bytes, {len(parsed['lines'])} lines")
    if swift_path:
        with open(swift_path, "w", encoding="utf-8") as f:
            f.write(swift_table(entry["runs"]))
        print(f"{swift_path}: {sum(1 for r in entry['runs'] if r.get('model'))} limited express runs")


if __name__ == "__main__":
    main(*sys.argv[1:])
