#!/usr/bin/env python3
"""Check the Tokyo Wave 1 + 2 plan and shared PLATEAU inventory offline."""
import argparse
from itertools import combinations
import json
import math
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
SPEC = HERE / "tokyo_wave12_spec.json"
NAGOYA = HERE.parent / "nagoya-map" / "nagoya_wave1_spec.json"
PLATEAU = {"tokyo", "shinagawa", "shin-yokohama"}
TOLERANCE_M = 100


def codes(prefix, numbers):
    return [f"{prefix}{i:02}" for i in numbers]


# Wave, ordered main stops and permitted formations. KK12–17 belong to the spur.
LINES = {
    "jreast:JY": (1, codes("JY", range(1, 31)), {11}),
    "jreast:JK": (1, codes("JK", range(1, 48)), {10}),
    "jreast:JC": (1, codes("JC", range(1, 25)), {12}),
    "jreast:JT": (1, codes("JT", range(1, 6)), {10, 15}),
    "metro:G": (2, codes("G", range(1, 20)), {6}),
    "metro:M": (2, codes("M", range(1, 26)), {6}),
    "toei:A": (2, codes("A", range(1, 21)), {8}),
    "keikyu:KK": (2, codes("KK", [*range(12), *range(18, 21), *range(27, 38)]), {4, 6, 8}),
    "keikyu:KK-airport": (2, codes("KK", range(12, 18)), {6, 8}),
    "jreast:JO": (2, codes("JO", range(19, 8, -1)), {11, 15}),
    "tokyu:TY": (2, codes("TY", range(1, 22)), {8, 10}),
}
BRANCH = {"stations": codes("m", range(3, 7)), "joins": "M06"}
HUBS = {
    "tokyo": ("東京", "JY01 JK26 JC01 JT01 M17 JO19"),
    "shinagawa": ("品川", "JY25 JK20 JT03 KK01 JO17"),
    "shimbashi": ("新橋", "JY29 JK24 JT02 G08 A10 JO18"),
    "shibuya": ("渋谷", "JY20 G01 TY01"),
    "shinjuku": ("新宿", "JY17 JC05 M08"),
    "ikebukuro": ("池袋", "JY13 M25"),
    "yokohama": ("横浜", "JK12 JT05 KK37 JO13 TY21"),
    "yotsuya": ("四ツ谷", "JC04 M12"),
    "sengakuji": ("泉岳寺", "A07 KK00"),
    "oshiage": ("押上", "A20"),
    "haneda": ("羽田空港第1・第2ターミナル", "KK17"),
}
THROUGH = {"KK00": "A07", "A20": "keisei:KS45", "TY01": "metro:F16", "TY21": "mm:MM01"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_object(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "duplicate JSON key")
    return result


def load_contract(path=SPEC):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)


def index(rows, key):
    require(isinstance(rows, list), f"expected list indexed by {key}")
    result = {row[key]: row for row in rows}
    require(len(result) == len(rows), f"duplicate {key}")
    return result


def number(x):
    return type(x) in (int, float) and math.isfinite(x)


def check_service(line, allowed):
    lid = line["id"]
    service = line["service"]
    peak, off = service["peakHeadwayMin"], service["offpeakHeadwayMin"]
    require(number(peak) and number(off) and 1.5 <= peak <= off <= 30, f"{lid}: headway")
    stock = line["rollingStock"]
    require(isinstance(stock, list) and stock, f"{lid}: rollingStock")
    for train in stock:
        cars, speed = train["cars"], train["maxKmh"]
        require(isinstance(train["series"], str) and train["series"].strip(), f"{lid}: series")
        require(isinstance(cars, list) and cars and all(type(n) is int and n in allowed for n in cars)
                and len(set(cars)) == len(cars), f"{lid}: cars")
        require(number(speed) and 60 <= speed <= 130, f"{lid}: maxKmh")


def check_lines(data, stations):
    lines = index(data["lines"], "id")
    require(lines.keys() == LINES.keys(), "line inventory")
    owners = {}
    for lid, (wave, stops, allowed) in LINES.items():
        line = lines[lid]
        require(type(line["wave"]) is int and line["wave"] == wave and line["status"] == "planned"
                and line["operator"] == lid.split(":")[0] and line["nameJA"].strip(), f"{lid}: metadata")
        topology = "loop" if lid == "jreast:JY" else "linear"
        require(line["topology"] == topology and line["stations"] == stops, f"{lid}: station order")
        branch = BRANCH if lid == "metro:M" else None
        require(line.get("branch") == branch, f"{lid}: branch")
        require(line.get("joins") == ("KK11" if lid == "keikyu:KK-airport" else None), f"{lid}: joins")
        check_service(line, allowed)
        for code in stops + (branch["stations"] if branch else []):
            owners[code] = lid
    require(stations.keys() == owners.keys(), "station inventory")
    for code, lid in owners.items():
        s = stations[code]
        require(s["line"] == lid and s["ja"].strip(), f"{code}: station")
    for code, name in {"JY26": "高輪ゲートウェイ", "JK21": "高輪ゲートウェイ", "m03": "方南町",
                       "m06": "中野坂上", "M06": "中野坂上", "KK11": "京急蒲田"}.items():
        require(stations[code]["ja"] == name, f"{code}: name")


def distance_m(a, b):
    north = a["lat"] - b["lat"]
    east = (a["lon"] - b["lon"]) * math.cos(math.radians((a["lat"] + b["lat"]) / 2))
    return math.hypot(north, east) * 111_320


def check_hubs(data, stations):
    hubs = data["interchanges"]
    require(hubs.keys() == HUBS.keys(), "interchange inventory")
    for hid, (name, members) in HUBS.items():
        hub = hubs[hid]
        codes_here = members.split()
        require(hub["ja"] == name and sorted(hub["members"]) == sorted(codes_here), f"{hid}: members")
        points = [hub]
        for code in codes_here:
            s = stations[code]
            require(s["hub"] == hid and s["ja"] == name, f"{code}: hub")
            points.append(s)
        for p in points:
            require(number(p["lat"]) and number(p["lon"]) and 35 <= p["lat"] <= 36
                    and 139 <= p["lon"] <= 140, f"{hid}: coordinates")
        for a, b in combinations(points, 2):
            require(distance_m(a, b) <= TOLERANCE_M, f"{hid}: drift over {TOLERANCE_M} m")
    for code, s in stations.items():
        if "hub" in s:
            require(code in hubs[s["hub"]]["members"], f"{code}: unexpected hub")


def check_through(nodes, stations):
    require(nodes.keys() == THROUGH.keys() | set(THROUGH.values()), "through nodes")
    for a, b in THROUGH.items():
        hub = stations[a]["hub"]
        for node, peer in ((a, b), (b, a)):
            require(nodes[node]["peer"] == peer and nodes[node]["hub"] == hub, f"{node}: through link")


def check_plateau(data, nagoya):
    flag = "tokyo_pack_in_game"
    require(data["game"][flag] is nagoya["game"][flag] is False, flag)
    local = index(data["plateau_stations"], "id")
    shared = index(nagoya["plateau_stations"], "id")
    require(local.keys() == PLATEAU, "PLATEAU inventory")
    for pid, row in local.items():
        require(row["packFlag"] == flag and row["region"] == "jp-tokyo", f"{pid}: pack")
        # JSON comparison distinguishes booleans from 0/1 even inside nested fields.
        require(json.dumps(row, sort_keys=True) == json.dumps(shared[pid], sort_keys=True),
                f"{pid}: PLATEAU mismatch")
        if pid in HUBS:
            require(distance_m(row["gsi"], data["interchanges"][pid]) <= TOLERANCE_M, f"{pid}: GSI")


def check_everything(contract=None, nagoya=None):
    try:
        data = load_contract() if contract is None else contract
        require(data["decision"] == 1425 and data["version"] == 1, "header")
        stations = index(data["stations"], "code")
        check_lines(data, stations)
        check_hubs(data, stations)
        check_through(data["throughNodes"], stations)
        check_plateau(data, load_contract(NAGOYA) if nagoya is None else nagoya)
    except (ValueError, KeyError, TypeError, AttributeError, OverflowError, OSError) as exc:
        return [f"invalid contract: {exc}"]
    return []


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--summary", action="store_true")
    args = parser.parse_args()
    try:
        data = load_contract()
    except (ValueError, OSError) as exc:
        print(exc, file=sys.stderr)
        return 1
    problems = check_everything(data)
    if problems:
        print(*problems, file=sys.stderr, sep="\n")
        return 1
    if args.summary:
        for line in data["lines"]:
            stops = line["stations"]
            print(f"Wave {line['wave']} {line['nameJA']} {stops[0]}–{stops[-1]}")
    print(f"{len(data['lines'])} lines, {len(data['stations'])} station codes, "
          f"{len(HUBS)} interchanges, {len(THROUGH)} through pairs, {len(PLATEAU)} PLATEAU stations: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
