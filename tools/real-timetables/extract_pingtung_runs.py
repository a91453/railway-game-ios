#!/usr/bin/env python3
"""Decision 1643. Build the TRA Pingtung Line's weekly service.

    python3 -I tools/real-timetables/extract_pingtung_runs.py [--check | --dry-run] \
        tra_schedule_dense.json tra.json tra_branch_runs.json

TRA open data (Open Government Data License, version 1). Keep the first
instance of each weekday, as for the South-Link Line. Both tools use the
same clipping, station aliases, charter exclusion and terminal calls.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import extract_branch_runs as branch
from extract_south_link_runs import entry_text, with_entry

NETWORK = "屏東線"
# The main tracks either side of an island, or a pair of passing loops
# (tra_overtake_tracks and OpenStreetMap, ODbL). Jiadong can host a meet.
TRACKS = {"新左營": 5, "美術館": 4, "高雄": 4, "鳳山": 4, "九曲堂": 4,
          "屏東": 4, "西勢": 4, "潮州": 6, "崁頂": 1, "南州": 4, "東海": 1, "枋寮": 3}
OVERNIGHT = {"新左營": 4, "高雄": 2, "屏東": 2, "潮州": 14, "枋寮": 1}

# Minutes of the service day. Only empty movements are timed here.
# Decision 1806: shift two Xinzuoying -> Chaozhou transfers earlier (509 -> 495
# and 825 -> 815) so real 5-track surface Xinzuoying clears its 08:14 and 13:38
# arrival pulses cleanly without single-track deadlocks south of Chaozhou.
TRANSFERS = [
    ("枋寮", "潮州", [365, 438, 559, 649, 736]),
    ("新左營", "潮州", [450, 495, 590, 735, 815, 958, 1002]),
    ("新左營", "枋寮", [970]),
    ("潮州", "新左營", [1260, 1300, 1422, 1437, 1453]),
    ("潮州", "高雄", [1330, 1395]),
    ("潮州", "屏東", [1360, 1406, 1467]),
]


def stations(tra):
    lines = {line["id"]: [s["name"] for s in line["stations"]] for line in tra["lines"]}
    trunk = lines["縱貫線南段"]
    if trunk[-1] != lines[NETWORK][0] or trunk[-1] != "高雄":
        raise ValueError("The two traces must meet at 高雄")
    return trunk[trunk.index("新左營"):-1] + lines[NETWORK]


def clipped(train, stops):
    if "專" in train["carName"] or train["typeName"] == "其他":
        return None
    kept = []
    for i, stop in enumerate(train["stops"]):
        name = "左營(舊城)" if stop["name"] == "左營" else stop["name"]
        if name in stops:
            # A through train turns at the boundary at its passing time.
            boundary = name in (stops[0], stops[-1]) and 0 < i < len(train["stops"]) - 1
            kept.append(dict(stop, name=name, stop=boundary or bool(stop.get("stop"))))
    calls = [i for i, stop in enumerate(kept) if stop["stop"]]
    if len(calls) < 2:
        return None
    kept = kept[calls[0]:calls[-1] + 1]
    indices = [stops.index(s["name"]) for s in kept]
    step = 1 if indices[-1] > indices[0] else -1
    if indices != list(range(indices[0], indices[-1] + step, step)):
        raise ValueError(f"Train {train['train']} skips a station or doubles back")
    return dict(train, stops=kept)


def entry(data, tra):
    stops = stations(tra)
    trains, days = [], {}
    for index, weekdays in sorted(branch.weekdays(data).items()):
        train = clipped(data["trains"][index], stops)
        if train:
            days[len(trains)] = weekdays
            trains.append(train)
    service, problem = branch.runs({"trains": trains}, days, stops)
    if problem:
        raise ValueError(problem)
    # Cutting trains off at the two ends leaves no train to take them
    # north or south off the map. Clear the three berths at Fangliao
    # before the next pulse of arrivals. Return stock from Xinzuoying
    # for the evening peak and clear Chaozhou before the last arrivals.
    # These transfers run even with the depot. The remaining balancing
    # trips below are replaced by the depot's own empty workings.
    for origin, destination, minutes in TRANSFERS:
        for minute in minutes:
            calls = branch.stretch(service, origin, destination, minute * 60)
            service.append({"train": "回送", "type": "調度回送", "positioning": True,
                            "days": list(range(7)), "calls": calls, "passes": [c[0] for c in calls[1:-1]]})
    start = Counter(OVERNIGHT)
    for day in range(7):
        extra, stuck = branch.rescue(service, day, start)
        if stuck:
            raise ValueError(f"No train for {stuck['train']} on day {day}")
        service.extend(extra)
    line, problem = branch.balanced(service, start, stops, prompt="spare")
    if problem:
        raise ValueError(problem)
    line["tracks"] = {name: TRACKS.get(name, 2) for name in stops}
    # A number may have a different schedule or consist at weekends.
    by_service = {(t["train"], tuple(sorted(days[i]))): t for i, t in enumerate(trains)}
    for run in line["runs"]:
        if run.get("positioning"):
            continue
        train = by_service[run["train"], tuple(run["days"])]
        passes = [s["name"] for s in train["stops"] if not s["stop"]]
        if passes:
            run["passes"] = passes
        if train["typeName"] not in {"區間車", "區間快"}:
            run["model"] = train["carName"]
    return {"id": "pingtung", "network": NETWORK, **line}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--dry-run", action="store_true")
    parser.add_argument("source", type=Path)
    parser.add_argument("network", type=Path)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    line = entry(json.loads(args.source.read_text()), json.loads(args.network.read_text()))
    current = args.target.read_text()
    updated = with_entry(current, entry_text(line), NETWORK)
    real = sum(not run.get("positioning") for run in line["runs"])
    print(f"{real} trains, {len(line['runs']) - real} positioning, overnight {line['overnight']}")
    if args.check:
        return int(updated != current)
    if not args.dry_run:
        args.target.write_text(updated)
    return 0


if __name__ == "__main__":
    sys.exit(main())
