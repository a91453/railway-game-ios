#!/usr/bin/env python3
"""Which way a real depot's leads face (decision 1700): for a site's JSON
of `extract_real_depot_tracks.py`, every group of service tracks joined to
one another, with how many of its tracks a train can stand on, how they
stand (ground, bridge, tunnel) and every node where it meets a main track:
whether the main track ends there (a depot past the line's end) and which
way a train on the main track is heading when it runs into the lead
without reversing.

    python3 -I tools/rail-depots/survey_real_depot_leads.py traces/danhai.json [--need 112] [--near LAT,LON] [--within 1500] [--railway tram] [--gauge 1435]

`--need`: the metres a train stands on (the game's depot platform and its
margins). `--near` and `--within`: only groups with a track that near the
point. `--railway` and `--gauge`: only that operator's kind of track. A lead that faces one way only takes trains from the other end of
the line after they turn round at a station. The data is OpenStreetMap's
(ODbL 1.0); nothing here reaches the game.
"""
import argparse
import json
import math
import sys

STABLING = {"yard", "siding", "spur"}
COMPASS = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]


def metres(a, b):
    return math.hypot((b[0] - a[0]) * 111_320.0, (b[1] - a[1]) * 111_320.0 * math.cos(math.radians(a[0])))


def heading(a, b):
    """The compass point a train going from `a` to `b` heads for."""
    east = (b[1] - a[1]) * math.cos(math.radians(a[0]))
    return COMPASS[int(((math.degrees(math.atan2(east, b[0] - a[0])) + 360 + 22.5) % 360) // 45)]


def turns(a, b, c):
    return (b[0] - a[0]) * (c[0] - b[0]) + (b[1] - a[1]) * (c[1] - b[1]) * math.cos(math.radians(b[0])) ** 2 > 0


def survey(site, need, near=None, within=1500.0, railway=None, gauge=None):
    tracks = [
        track for track in site["tracks"]
        if (not railway or track["tags"].get("railway") in railway) and (not gauge or track["tags"].get("gauge") in gauge)
    ]
    position = {}
    for track in tracks:
        position.update(zip(track["nodes"], track["points"]))
    main = [track for track in tracks if track["kind"] == "main"]
    service = [track for track in tracks if track["kind"] != "main"]
    # Groups of service tracks sharing nodes.
    group = {}

    def find(x):
        while group.setdefault(x, x) != x:
            group[x] = group[group[x]]
            x = group[x]
        return x

    for track in service:
        for node in track["nodes"][1:]:
            group[find(node)] = find(track["nodes"][0])
    # Each main node's neighbours along main tracks.
    beside = {}
    for track in main:
        for a, b in zip(track["nodes"], track["nodes"][1:]):
            beside.setdefault(a, set()).add(b)
            beside.setdefault(b, set()).add(a)
    out = {}
    for track in service:
        entry = out.setdefault(find(track["nodes"][0]), {"ways": [], "metres": 0.0, "stand": [], "levels": {}, "joins": {}})
        entry["ways"].append(track["way"])
        entry["metres"] += track["length"]
        if track["kind"] in STABLING and track["length"] >= need:
            entry["stand"].append(track["way"])
            entry["levels"][track["level"]] = entry["levels"].get(track["level"], 0) + 1
        for index, node in enumerate(track["nodes"]):
            if node not in beside:
                continue
            others = [track["nodes"][i] for i in (index - 1, index + 1) if 0 <= i < len(track["nodes"])]
            into = sorted({heading(position[m], position[node]) for m in beside[node] for s in others
                           if turns(position[m], position[node], position[s])})
            join = entry["joins"].setdefault(node, {"node": node, "point": position[node], "ends": len(beside[node]) == 1, "heading": []})
            join["heading"] = sorted(set(join["heading"]) | set(into))
    found = []
    for entry in out.values():
        points = [position[node] for way in entry["ways"] for track in service if track["way"] == way for node in track["nodes"]]
        if near is not None and min(metres(near, point) for point in points) > within:
            continue
        entry["centre"] = [sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points)]
        entry["joins"] = sorted(entry["joins"].values(), key=lambda join: join["node"])
        entry["metres"] = round(entry["metres"])
        found.append(entry)
    return sorted(found, key=lambda entry: -len(entry["stand"]))


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("site", help="a site's JSON of extract_real_depot_tracks.py")
    parser.add_argument("--need", type=float, default=112.0)
    parser.add_argument("--near", help="LAT,LON")
    parser.add_argument("--within", type=float, default=1500.0)
    parser.add_argument("--railway", help="only tracks of these `railway` values, as tram or rail,light_rail: another operator's beside it left out")
    parser.add_argument("--gauge", help="only tracks of these gauges, as 1435 (a track with none is left out)")
    parser.add_argument("--json", action="store_true", help="print JSON instead of text")
    args = parser.parse_args(argv[1:])
    with open(args.site, encoding="utf-8") as file:
        site = json.load(file)
    near = [float(value) for value in args.near.split(",")] if args.near else None
    found = survey(
        site, args.need, near, args.within,
        set(args.railway.split(",")) if args.railway else None, set(args.gauge.split(",")) if args.gauge else None
    )
    if args.json:
        json.dump(found, sys.stdout, ensure_ascii=False, indent=1)
        return 0
    for land in site["land"]:
        print("land way %s %s" % (land["way"], land.get("name") or ""))
    for entry in found:
        if not entry["stand"] and entry["metres"] < 2 * args.need:
            continue
        print("group at %.5f, %.5f: %d ways, %d m, %d tracks of %g m or more %s" % (
            entry["centre"][0], entry["centre"][1], len(entry["ways"]), entry["metres"], len(entry["stand"]), args.need,
            json.dumps(entry["levels"], sort_keys=True)))
        for join in entry["joins"]:
            print("  meets the main track at node %d (%.6f, %.6f)%s: a train heading %s runs in" % (
                join["node"], join["point"][0], join["point"][1], ", where it ends" if join["ends"] else "",
                "/".join(join["heading"]) or "nowhere (only by reversing)"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
