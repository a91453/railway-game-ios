#!/usr/bin/env python3
"""The stations extract_throats.py reads, made from the game's own station
points and line shapes: every end of every line on sale, and the stretches of
single track to look for passing places on. Standard library only.

    python3 -I tools/station-throats/throat_sites.py --repo . --out tools/station-throats/sites
"""
import argparse
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from extract_throats import flat  # noqa: E402

RES = "RailwayGameApp/Resources/"
FOLDERS = {"taiwan": "RealRailways", "hong_kong": "MapPacks/hongkong", "lapland": "MapPacks/rovaniemi", "kansai": "MapPacks/kansai", "kyushu": "MapPacks/fukuoka"}
FILES = {"thsr_sched": "thsr_track"}  # a system whose shape is in a file of another name
# The Taiwan Railway's ends are not in metro_runs.json: (line on sale, network, end, the station after it).
TRA = [("宜蘭線", "宜蘭線", "蘇澳", 1), ("宜蘭線", "宜蘭線", "八堵", -1), ("北迴線", "北迴線", "花蓮", 1), ("北迴線", "北迴線", "蘇澳新", -1), ("臺東線", "臺東線", "臺東", 1),
       ("臺東線", "臺東線", "花蓮", -1), ("南迴線", "南迴線", "枋寮", 1), ("南迴線", "南迴線", "臺東", -1), ("屏東線", "縱貫線南段", "新左營", 1), ("屏東線", "屏東線", "枋寮", -1),
       ("LIUJIA", "LIUJIA", "竹中", 1), ("LIUJIA", "LIUJIA", "六家", -1), ("SHALUN", "SHALUN", "中洲", 1), ("SHALUN", "SHALUN", "沙崙", -1)]
# The ends, and whole lines, whose way in is really a single track; every other end is expected to have two.
SINGLE = {"tra:" + x for x in ("臺東線@花蓮", "南迴線@枋寮", "南迴線@臺東", "屏東線@枋寮")} | {"trtc:G_XBT@七張", "trtc:G_XBT@小碧潭", "hkmtr:DRL@迪士尼", "hkmtr:DRL@欣澳"}
SINGLE_LINES = {"vr:KJA", "vr:MUL", "jrkyushu:HH", "jrkyushu:NS", "afr:AFR_ALISHAN"}
SINGLE |= {"jrkyushu:RK@武雄溫泉", "jrwest:HRK@京都", "kumamotocity:A@田崎橋", "kumamotocity:A@健軍町", "kumamotocity:B@健軍町", "nagasakitram:1@赤迫", "nagasakitram:3@赤迫", "nagasakitram:1@崇福寺"}
# What each operator's ways are tagged, where another railway stands beside it.
KIND = {"thsr_sched": (["rail"], "1435"), "tra": (["rail"], "1067"), "ntdlrt": (["light_rail", "tram"], None), "ntalrt": (["light_rail", "tram"], None), "afr": (["rail", "narrow_gauge"], "762"), "trtc:BR": (["subway", "light_rail"], "1880"),
        "jrkyushu": (["rail"], "1067"), "jrwest": (["rail"], "1067"), "kitakyushumonorail": (["monorail"], None), "vr": (["rail"], None),
        **{s: (["rail"], "1435") for s in ("sanyoshinkansen", "tokaidoshinkansen", "kyushushinkansen")}, **{s: (["tram", "light_rail"], None) for s in ("kumamotocity", "nagasakitram", "kagoshimatram")}}
PASSING = {"hong_kong": [("hkmtr:DRL", "迪士尼", "欣澳")], "lapland": [("vr:KJA", "羅瓦涅米", "凱米耶爾維")], "kyushu": [("jrkyushu:RK", "江北", "武雄溫泉")], "taiwan": [("tra:PINGXI", "三貂嶺", "菁桐"), ("tra:JIJI", "二水", "車埕")]}
REACH = 2500.0


def networks(folder):
    out = {}
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            found = json.load(f)
        for line in (found.get("lines") or []) if isinstance(found, dict) else []:
            if isinstance(line, dict) and line.get("shape") and line.get("stations"):
                out[name[:-5], line["id"]] = line
    return out


def nearest(shape, centre):
    return min(range(len(shape)), key=lambda i: (math.hypot(*flat(centre, shape[i])), i))


def leaving(line, stop, following):
    """The line's shape from `stop` toward `following`, REACH metres of it."""
    place = {s["name"]: (s["lon"], s["lat"]) for s in line["stations"]}
    shape = [(p[1], p[0]) for p in line["shape"]]
    centre = place[stop]
    i, k = nearest(shape, centre), nearest(shape, place[following])
    step, run, out = (1 if k > i else -1), 0.0, [centre]
    while 0 <= i + step < len(shape) and run < REACH:
        i += step
        if math.dist(flat(centre, out[-1]), flat(centre, shape[i])) > 1:
            run += math.dist(flat(centre, out[-1]), flat(centre, shape[i]))
            out.append(shape[i])
    return out


def site(system, line_id, line, stop, following):
    axis = leaving(line, stop, following)
    along = {s["name"]: s["d"] for s in line["stations"] if "d" in s}
    apart = {"next_m": round(abs(along[stop] - along[following]) * 1000)} if {stop, following} <= set(along) else {}
    one = {**apart, "id": f"{system}:{line_id}@{stop}", "line": f"{system}:{line_id}", "stop": stop, "next": following, "lon": axis[0][0], "lat": axis[0][1], "radius_m": 800, "step_m": 25,
           "expect_tracks": 1 if f"{system}:{line_id}@{stop}" in SINGLE or f"{system}:{line_id}" in SINGLE_LINES else 2, "axis": [[round(x, 7), round(y, 7)] for x, y in axis]}
    return dress(one, system)


def dress(one, system):
    railway, gauge = KIND.get(one["line"]) or KIND.get(system, (None, None))
    return {**one, **({"railway": railway} if railway else {}), **({"gauge": gauge} if gauge else {})}


def sites(repo, region):
    folder = os.path.join(repo, RES, FOLDERS[region])
    nets, out, missing = networks(folder), {}, []
    with open(os.path.join(folder, "metro_runs.json"), encoding="utf-8") as f:
        sold = json.load(f)["lines"]
    for run in sold:
        system, line_id = run["id"].split(":", 1)
        file = FILES.get(system, system)
        line = nets.get((file, run["network"])) or nets.get((file, line_id))
        names = {s["name"] for s in line["stations"]} if line else set()
        ring = bool(line) and run["stops"][0] == run["stops"][-1]
        for stop, following in ((run["stops"][0], run["stops"][1]), (run["stops"][-1], run["stops"][-2])):
            if ring:
                continue
            if {stop, following} <= names:
                one = site(system, line_id, line, stop, following)
                out.setdefault(one["id"], one)
            else:
                missing.append(f"{system}:{line_id}@{stop}")
    if region == "taiwan":
        for line_id, net, stop, step in TRA:
            line = nets["tra", net]
            order = [s["name"] for s in line["stations"]]
            one = site("tra", line_id, line, stop, order[order.index(stop) + step])
            out[one["id"]] = one
    for full, a, b in PASSING.get(region, []):
        system, line_id = full.split(":")
        line = nets[FILES.get(system, system), line_id]
        shape, place = [(p[1], p[0]) for p in line["shape"]], {s["name"]: (s["lon"], s["lat"]) for s in line["stations"]}
        i, k = nearest(shape, place[a]), nearest(shape, place[b])
        part = shape[i:k + 1] if i < k else shape[k:i + 1][::-1]
        out[f"{full}@{a}-{b}"] = dress({"id": f"{full}@{a}-{b}", "line": full, "from": a, "to": b, "step_m": 25, "seed_m": 25, "axis": [[round(x, 7), round(y, 7)] for x, y in part]}, system)
    return {"region": region, "sites": [out[k] for k in sorted(out)], "missing": sorted(set(missing) - set(out))}


def main(argv=None):
    ask = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ask.add_argument("--repo", required=True)
    ask.add_argument("--out", required=True)
    given = ask.parse_args(argv)
    os.makedirs(given.out, exist_ok=True)
    for region in FOLDERS:
        made = sites(given.repo, region)
        with open(os.path.join(given.out, region + ".json"), "w", encoding="utf-8") as f:
            json.dump(made, f, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
            f.write("\n")
        print(region, len(made["sites"]), "missing:", *made["missing"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
