#!/usr/bin/env python3
"""The Kyushu Shinkansen, whole line from Hakata to Kagoshima-Chuo
(decision 975, Hakata–Kumamoto; decision 1030, Kumamoto–Shin-Minamata;
decision 1082, KYUSHU-SHINKANSEN-KAGOSHIMA: unified 12-station line from
Hakata to Kagoshima-Chuo, retiring the temporary Kumamoto yard and split
`KS2` line so Kumamoto has its real 2面4線 layout and the line uses its
two real depots, Kumamoto General Rolling Stock Depot at Tomiai and
Sendai Sidings).

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py \\
        N02-25_Station.geojson kyushu.pbf tools/fukuoka-map/kyushu-shinkansen

Merged from there into the map pack:

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge \\
        tools/fukuoka-map/kyushu-shinkansen RailwayGameApp/Resources/MapPacks/fukuoka
    python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

When only the service changes, the day's trips are laid out again without
N02 or OpenStreetMap:

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py times \\
        tools/fukuoka-map/kyushu-shinkansen RailwayGameApp/Resources/MapPacks/fukuoka

Where each part comes from:

- **Stations and their Japanese names**: N02 (2025 edition, CC BY 4.0), all
  twelve stations of 九州旅客鉄道's 九州新幹線 from Hakata to Kagoshima-Chuo,
  in the line's order (`STATIONS`). Codes `KS01`–`KS12` are this project's.
- **Track, tunnels and viaducts**: OpenStreetMap (osmtoday.com's Kyushu
  extract, read whole with pyosmium): the `railway=rail`, `highspeed=yes`
  main-line ways whose name has 九州新幹線 (excluding 西九州新幹線), joined
  and walked as the subway's are. Sendai is the sole ground-level station
  (embankment, no bridge tag in OSM); the other eleven lie on viaducts.
- **The depots**: JR Kyushu's Kumamoto General Rolling Stock Depot
  (熊本総合車両所, OSM way 732086837) at Tomiai 8.45 km south of Kumamoto
  (`depot.json`), and Sendai Sidings (former 川内新幹線車両センター, OSM way
  190517677) 0.64 km south of Sendai (`sendai_depot.json`). Both are laid
  as real mid-line depots (`RealLineDepotSite.tomiai` and `.sendai`); the
  temporary Kumamoto yard of decision 975 is retired.
- **Chinese and English names, the line's colour**: this project's. 新水俣
  is written 新水俁, 川内 as 川內, 鹿児島中央 as 鹿兒島中央 in traditional
  Chinese; English names are JR Kyushu's romaji without macrons.
- **Times**: JR Kyushu publishes no open timetable (no GTFS; its timetable
  pages may not be reused). The 108 daily runs (54 southbound + 54 northbound,
  matching the official 2026-03-14 pre-earthquake 107 regular trains/day)
  model all three service tiers:
  - Mizuho (みずほ): 8 pairs (6 Hakata–Kumamoto–Kagoshima-Chuo nonstop,
    2 also calling Kurume & Sendai)
  - Sakura (さくら): 23 pairs (6 rapid Hakata–Shin-Tosu–Kurume–Kumamoto–
    Sendai–Kagoshima-Chuo, 16 standard skipping Chikugo-Funagoya/Shin-Omuta/
    Shin-Tamana and stopping all stations south of Kumamoto, 1 Hakata–Kumamoto
    short turn)
  - Tsubame (つばめ): 7 full-line all-stops pairs, 15 Hakata–Kumamoto all-stops
    pairs, plus early-morning Sendai→Kagoshima-Chuo Tsubame 301 and late-night
    Kagoshima-Chuo→Sendai return for Sendai Sidings.
  Section running times use 260 km/h physics (`run_seconds`), conflict-free
  across all twelve stations. `kyushushinkansen_times.json` says it is an
  estimate.
- **Gauge and loading gauge**: 1,435 mm and the Shinkansen's, with 25 kV
  60 Hz overhead wire, 260 km/h top speed.
"""
import collections
import json
import math
import os
import sys

import osmium

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_fukuoka_rail as fk  # noqa: E402

SYSTEM = "kyushushinkansen"
LINE_ID = "KS"
N02_LINE = "九州新幹線"
OPERATOR = "九州旅客鉄道"
RELATION = 1565609
COLOUR = "#C8102E"

# All twelve stations Hakata to Kagoshima-Chuo: (N02 ja, game zh, English).
STATIONS = [
    ("博多", "博多", "Hakata"),
    ("新鳥栖", "新鳥栖", "Shin-Tosu"),
    ("久留米", "久留米", "Kurume"),
    ("筑後船小屋", "筑後船小屋", "Chikugo-Funagoya"),
    ("新大牟田", "新大牟田", "Shin-Omuta"),
    ("新玉名", "新玉名", "Shin-Tamana"),
    ("熊本", "熊本", "Kumamoto"),
    ("新八代", "新八代", "Shin-Yatsushiro"),
    ("新水俣", "新水俁", "Shin-Minamata"),
    ("出水", "出水", "Izumi"),
    ("川内", "川內", "Sendai"),
    ("鹿児島中央", "鹿兒島中央", "Kagoshima-Chuo"),
]
EXTENT = {"north": 34.03, "south": 30.98, "west": 129.34, "east": 131.33}
# Real track distance (実キロ): 256.8 km (operating distance 営業キロ: 288.9 km).
REAL_KM, KM_TOLERANCE = 256.8, 0.02
TRACK = {"gaugeMm": 1435, "loadingGauge": "shinkansen", "electrification": "AC 25 kV 60 Hz overhead",
         "maxSpeedKmh": 260}

SERVICE = {"peakHeadwaySec": 900, "offpeakHeadwaySec": 1800}
PEAKS = [[7 * 3600, 9 * 3600 + 30 * 60], [17 * 3600, 19 * 3600 + 30 * 60]]
DWELL = 110
# 260 km/h operating top speed, 0.45 m/s² service accel/decel, 10% timetable slack.
TOP_SPEED, RATE, SLACK = 260 / 3.6, 0.45, 1.10

# Tomiai depot (熊本総合車両所, OSM way 732086837).
DEPOT_AREA = 732086837
DEPOT_BOX = {"north": 32.720, "south": 32.698, "west": 130.665, "east": 130.680}
STORAGE_MIN = 250

# Sendai Sidings (former 川内新幹線車両センター, OSM way 190517677).
SENDAI_DEPOT_AREA = 190517677
SENDAI_DEPOT_BOX = {"north": 31.816, "south": 31.795, "west": 130.310, "east": 130.320}
SENDAI_STORAGE_MIN = 250


def run_seconds(km):
    """Seconds between two stations `km` apart, without the dwell: up to
    the 260 km/h top speed and down again at `RATE`, with `SLACK`."""
    d = km * 1000
    reach = TOP_SPEED ** 2 / RATE
    seconds = d / TOP_SPEED + TOP_SPEED / RATE if d >= reach else 2 * math.sqrt(d / RATE)
    return int(round(seconds * SLACK))


# Pre-earthquake 2026-03-14 regular timetable across all 12 stations:
# 54 southbound + 54 northbound = 108 runs/day (official: 107 regular/day):
# - Mizuho ("M_NS": 0-6-11 nonstop, 6 pairs; "M_KS": 0-2-6-10-11, 2 pairs) = 16
# - Sakura ("S_RP": 0-1-2-6-10-11 rapid, 6 pairs; "S_STD": 0-1-2-6-7-8-9-10-11
#   standard, 16 pairs; "S_KM": 0-1-2-6 Hakata-Kumamoto, 1 pair) = 46
# - Tsubame ("T_FULL": 0..11 all-stops, 6 pairs; "T_KM": 0..6 Hakata-Kumamoto
#   all-stops, 13 pairs; "T_SO": 6..11 Kumamoto-Kagoshima-Chuo morning out of
#   Tomiai Depot and late-night return, 3 pairs; "T_SD": 10-11 Sendai Sidings
#   out/in, Tsubame 301 & late return, 1 pair) = 46
#
# Service codes and stop indices:
PATTERNS_DOWN = {
    "M_NS": ([0, 6, 11], "2"),
    "M_KS": ([0, 2, 6, 10, 11], "2"),
    "S_RP": ([0, 1, 2, 6, 10, 11], "2"),
    "S_STD": ([0, 1, 2, 6, 7, 8, 9, 10, 11], "2"),
    "S_KM": ([0, 1, 2, 6], "2"),
    "T_FULL": (list(range(12)), "1"),
    "T_KM": (list(range(7)), "1"),
    "T_SO": (list(range(6, 12)), "1"),
    "T_SD": ([10, 11], "1"),
}
PATTERNS_UP = {k: (list(reversed(v[0])), v[1]) for k, v in PATTERNS_DOWN.items()}

# Structured hourly cadence calibrated to GameCore's 110 s high-speed dwell
# (`RealisticOperation.highSpeedDwellSeconds`), with >= 5 min separation at
# every station, zero overtakes, <= 2 concurrent KS trains at Hakata (leaving
# tracks 13-16 for Sanyo Shinkansen), and <= 4 at Kagoshima-Chuo.
SOUTHBOUND_SCHEDULE = [
    ("05:40", "T_SO"),   # つばめ303: 熊本 05:40 -> 鹿兒島中央 06:42 (Sendai 06:28)
    ("06:10", "T_FULL"), # つばめ307: 博多 06:10 首班南下
    ("06:40", "T_SD"),   # つばめ301: 川內 06:40 -> 鹿兒島中央 06:52 (Sendai Sidings, 12m after 06:28 SB)
    ("06:55", "T_SO"),   # つばめ305: 熊本 06:55 -> 鹿兒島中央 07:57 (Tomiai Depot)
    ("07:04", "M_NS"),   # arr Kuma 07:33 (7m after Through 07:26)
    ("07:22", "S_STD"),
    ("07:44", "T_KM"),   # arr Kuma 08:36 (8m after 08:28 START)
    ("07:52", "T_SO"),   # つばめ: 熊本 07:52 -> 鹿兒島中央 08:54 (Tomiai Depot)
    ("08:08", "M_KS"),   # みずほ (久留米・川內停車)
    ("08:30", "S_STD"),  # after 08:27 ARR (was 08:22 +7m)
    ("08:44", "T_KM"),   # arr Kuma 09:36
    ("09:04", "S_RP"),   # さくら快速型
    ("09:24", "S_STD"),
    ("09:56", "T_KM"),   # arr Kuma 10:47 (staggered clear of Sanyo-Kyushu through :26/:38)
    ("10:06", "M_NS"),   # arr Kuma 10:35
    ("10:22", "S_STD"),
    ("10:56", "T_KM"),
    ("11:04", "S_RP"),
    ("11:22", "S_STD"),
    ("11:56", "T_KM"),
    ("12:04", "M_NS"),
    ("12:26", "T_FULL"),
    ("12:56", "T_KM"),
    ("13:04", "S_RP"),
    ("13:22", "S_STD"),
    ("13:56", "T_KM"),
    ("14:04", "S_RP"),
    ("14:22", "S_STD"),
    ("14:56", "T_KM"),
    ("15:04", "M_NS"),
    ("15:26", "T_FULL"),
    ("15:56", "T_KM"),
    ("16:04", "S_RP"),
    ("16:22", "S_STD"),
    ("16:56", "T_KM"),
    ("17:04", "M_NS"),
    ("17:26", "T_FULL"),
    ("17:56", "T_KM"),
    ("18:06", "M_KS"),   # みずほ (久留米・川內停車)
    ("18:22", "S_STD"),
    ("18:36", "S_STD"),
    ("19:04", "T_KM"),   # after 19:01 ARR (was 18:52 +9m), arr Kuma 19:56
    ("19:24", "S_RP"),   # arr Kuma 20:02 (6m after 19:56), arr Kago 20:51
    ("19:46", "S_STD"),  # 11m after 19:35 ARR (was 19:36 +13m)
    ("20:06", "S_STD"),  # after 20:03 ARR (31m after 19:35 ARR)
    ("20:28", "T_FULL"), # after 20:26 ARR (was 20:20 +6m), arr Kago 22:24
    ("20:54", "S_STD"),  # arr Kuma 21:32 (6m after Through 21:26), arr Kago 22:35
    ("21:00", "S_STD"),  # 6m after 20:54 S_STD, arr Kago 22:41
    ("21:34", "M_NS"),   # みずほ (末班みずほ, before 21:35 ARR -> Hakata <= 2, arr Kago 22:47)
    ("21:46", "S_STD"),  # 25m after 21:21 ARR, 2m before 21:48 ARR
    ("21:55", "S_STD"),  # 20m after 21:35 ARR
    ("22:03", "T_FULL"), # つばめ343 (全線末班, 15m after 21:48 ARR, arr Kago 23:59)
    ("22:50", "T_KM"),   # つばめ345 (博多->熊本 末班つばめ, 15m after 22:35 ARR, arr Kuma 23:42)
    ("23:22", "S_KM"),   # さくら773 (博多->熊本 末班さくら, arr Kuma 23:59)
]

NORTHBOUND_SCHEDULE = [
    ("06:00", "S_KM"),   # さくら740 (熊本 06:00 -> 博多 06:37, 20m after 05:40 T_SO)
    ("06:26", "T_KM"),   # つばめ300 (熊本 06:26 -> 博多 07:17, 16m after Sanyo-Kyushu through 06:10)
    ("06:00", "M_NS"),   # みずほ600 (鹿兒島中央 06:00 -> 博多 07:12, passes Kuma 06:44 after through 06:10 leaves Shin-Tosu)
    ("06:05", "S_STD"),  # さくら400 (鹿兒島中央 06:05 -> 博多 07:46)
    ("06:11", "T_FULL"), # つばめ306 (鹿兒島中央 06:11 -> 博多 08:07)
    ("07:36", "T_KM"),
    ("07:00", "S_STD"),  # 18m after 06:42 ARR
    ("07:10", "T_FULL"), # 18m after 06:52 ARR, Kuma 08:13, Hakata 09:06
    ("08:28", "T_KM"),   # 15m after 08:13 NB, 8m before 08:36 SB, arr Hakata 09:20
    ("08:28", "M_KS"),   # みずほ (川內・久留米停車, arr Hakata 09:50 keeping Hakata clear 09:24..09:49)
    ("09:13", "T_KM"),
    ("08:38", "S_STD"),
    ("09:04", "S_RP"),
    ("10:48", "T_KM"),   # staggered clear of Sanyo-Kyushu through :10/:38
    ("09:30", "S_STD"),
    ("10:10", "M_NS"),
    ("11:58", "T_KM"),
    ("10:30", "S_STD"),
    ("11:04", "S_RP"),
    ("12:48", "T_KM"),
    ("11:16", "T_FULL"),
    ("12:10", "M_NS"),
    ("13:58", "T_KM"),
    ("12:30", "S_STD"),
    ("13:04", "S_RP"),
    ("14:58", "T_KM"),
    ("13:30", "S_STD"),
    ("14:04", "S_RP"),
    ("15:48", "T_KM"),
    ("14:16", "T_FULL"),
    ("15:10", "M_NS"),
    ("16:58", "T_KM"),
    ("15:30", "S_STD"),
    ("16:04", "S_RP"),
    ("17:48", "T_KM"),
    ("16:30", "S_STD"),
    ("17:10", "M_NS"),
    ("18:48", "T_KM"),
    ("17:30", "S_STD"),
    ("18:08", "S_RP"),   # after 18:03 ARR, arr Hakata 19:35
    ("18:22", "S_STD"),  # after 18:17 ARR, arr Hakata 20:03
    ("18:30", "T_FULL"), # arr Hakata 20:26
    ("18:54", "S_STD"),  # arr Hakata 20:35
    ("19:32", "M_KS"),   # みずほ (川內・久留米停車), arr Hakata 20:55
    ("19:40", "S_STD"),  # arr Hakata 21:21
    ("19:54", "S_STD"),  # arr Hakata 21:35 (20m before 21:55)
    ("20:35", "M_NS"),   # arr Hakata 21:48 (after 21:46 DEP -> Hakata <= 2, 15m before 22:03)
    ("20:54", "S_STD"),  # after 20:51 ARR (was 20:40 +12m), arr Hakata 22:35
    ("21:08", "T_FULL"), # arr Hakata 23:04
    ("22:00", "S_STD"),  # さくら410 (鹿兒島中央 22:00 -> 博多 23:41)
    ("22:26", "T_SO"),   # after 22:24 ARR, arr Kuma 23:28 (14m before 23:42 T_KM)
    ("22:48", "T_SO"),   # 鹿兒島中央 22:48 -> 熊本 23:50 (8m after 23:42 T_KM)
    ("22:56", "T_SO"),   # 鹿兒島中央 22:56 -> 熊本 23:58 (8m after 23:50 T_SO)
    ("23:25", "T_SD"),   # 鹿兒島中央 23:25 -> 川內 23:37 (Sendai Sidings)
]


def _sec(hm):
    h, m = hm.split(":")
    return int(h) * 3600 + int(m) * 60


class Parts(osmium.SimpleHandler):
    """The line's main-line ways (as `build_fukuoka_rail.Parts`), and the
    Kumamoto General Depot's: every standard-gauge way in its box."""

    def __init__(self):
        super().__init__()
        self.ways, self.named, self.colours = {}, [], {}
        self.depot, self.depot_area = {}, None
        self.newest = ""

    def way(self, w):
        tags = dict(w.tags)
        if w.id == DEPOT_AREA:
            self.depot_area = {"name": tags.get("name"), "points": [(n.lon, n.lat) for n in w.nodes]}
        if tags.get("railway") != "rail":
            return
        nodes = [(n.ref, n.lon, n.lat) for n in w.nodes]
        stamp = w.timestamp.strftime("%Y-%m-%dT%H:%M:%SZ")
        box = DEPOT_BOX
        if (tags.get("gauge") == "1435" or tags.get("highspeed") == "yes") and any(
                box["south"] <= y <= box["north"] and box["west"] <= x <= box["east"] for _, x, y in nodes):
            self.depot[w.id] = {"tags": tags, "nodes": nodes}
            self.newest = max(self.newest, stamp)
        if tags.get("highspeed") != "yes" or N02_LINE not in tags.get("name", ""):
            return
        if "西九州新幹線" in tags.get("name", ""):
            return
        if tags.get("service") in fk.SKIPPED_SERVICE:
            return
        self.ways[w.id] = {"tags": tags, "nodes": nodes}
        self.newest = max(self.newest, stamp)

    def node(self, n):
        tags = dict(n.tags)
        if "name" in tags and (tags.get("railway") in ("station", "stop") or tags.get("public_transport") in ("station", "stop_position")):
            self.named.append({"name": tags["name"], "en": tags.get("name:en"), "at": (n.location.lon, n.location.lat)})

    def relation(self, r):
        if r.id == RELATION:
            self.colours[r.id] = dict(r.tags).get("colour")


class SendaiParts(osmium.SimpleHandler):
    """Reads Sendai Sidings (former 川内新幹線車両センター, OSM way 190517677)
    and its 1,435 mm yard ways from OpenStreetMap."""

    def __init__(self):
        super().__init__()
        self.yard = {}
        self.main = {}
        self.landuse = None

    def way(self, w):
        tags = dict(w.tags)
        nodes = [(n.ref, n.lon, n.lat) for n in w.nodes]
        if w.id == SENDAI_DEPOT_AREA:
            self.landuse = {"name": tags.get("name"), "points": [(x, y) for _, x, y in nodes]}
        if tags.get("railway") != "rail" or tags.get("gauge") != "1435":
            return
        box = SENDAI_DEPOT_BOX
        if not any(box["south"] <= y <= box["north"] and box["west"] <= x <= box["east"] for _, x, y in nodes):
            return
        if tags.get("service") == "yard":
            self.yard[w.id] = {"tags": tags, "nodes": nodes}
        elif tags.get("highspeed") == "yes":
            self.main[w.id] = {"tags": tags, "nodes": nodes}


def kind_of(tags):
    return "tunnel" if tags.get("tunnel") not in (None, "no") else "bridge" if tags.get("bridge") not in (None, "no") else None


def length(points):
    return sum(fk.metres(a, b) for a, b in zip(points, points[1:]))


def middle(points):
    return [round(sum(p[0] for p in points) / len(points), 6), round(sum(p[1] for p in points) / len(points), 6)]


def depot_of(parts, line, at):
    """Where Kumamoto General Rolling Stock Depot's lead leaves the main line
    south of Kumamoto, the lead to the storage tracks, and the storage tracks."""
    if parts.depot_area is None or parts.depot_area["name"] != "熊本総合車両所":
        sys.exit(f"OpenStreetMap's way {DEPOT_AREA} is no longer the depot: {parts.depot_area}")
    yard = {ref: way for ref, way in parts.depot.items() if way["tags"].get("service") == "yard"}
    long = {ref: [(x, y) for _, x, y in way["nodes"]] for ref, way in yard.items()
            if length([(x, y) for _, x, y in way["nodes"]]) >= STORAGE_MIN}
    common = collections.Counter(round(length(p) / 10) for p in long.values()).most_common(1)[0][0]
    storage = {ref: p for ref, p in long.items() if round(length(p) / 10) == common}
    if len(storage) < 6:
        sys.exit(f"the depot has only {len(storage)} storage tracks of one length")
    north = [max(p[0], p[-1], key=lambda q: q[1]) for p in storage.values()]
    south = [min(p[0], p[-1], key=lambda q: q[1]) for p in storage.values()]
    ways = dict(parts.ways)
    ways.update(parts.depot)
    graph, where, way_of = fk.track(type("P", (), {"ways": ways})())
    kumamoto = next(s for s in line["stations"] if s["name"] == "熊本")
    start = min(at, key=lambda n: fk.metres(at[n], (kumamoto["lon"], kumamoto["lat"])))
    ends = {ref: way["nodes"][0][0] if way["nodes"][0][2] > way["nodes"][-1][2] else way["nodes"][-1][0]
            for ref, way in parts.depot.items() if ref in storage}
    reached = fk.distances(graph, start, set(ends.values()))
    if not reached:
        sys.exit("no track from Kumamoto to the depot's storage tracks")
    target = min(reached, key=reached.get)
    path = fk.cheapest(graph, start, target)
    leaves = next(i for i, (p, q) in enumerate(zip(path, path[1:])) if way_of[(p, q)] not in parts.ways)
    main, lead = [where[n] for n in path[:leaves + 1]], [where[n] for n in path[leaves:]]
    structures = []
    for p, q in zip(path, path[1:]):
        way = way_of[(p, q)]
        kind = kind_of(ways[way]["tags"])
        if kind is None:
            continue
        if structures and structures[-1]["way"] == way:
            structures[-1]["points"].append([round(where[q][0], 6), round(where[q][1], 6)])
        else:
            structures.append({"way": way, "system": SYSTEM, "kind": kind,
                               "points": [[round(c, 6) for c in where[p]], [round(c, 6) for c in where[q]]]})
    junction = where[path[leaves]]
    for point in [junction] + north + south:
        if not (EXTENT["south"] <= point[1] <= EXTENT["north"] and EXTENT["west"] <= point[0] <= EXTENT["east"]):
            sys.exit(f"the depot's {point} is off the map")
    return {
        "_readme": "JR Kyushu's Kumamoto General Rolling Stock Depot at Tomiai, from OpenStreetMap: where its lead "
                   "leaves the main line (junction, kmFromKumamoto along mainLine), the lead from there to the storage "
                   "tracks (lead), and the storage tracks (storage), for RealLineDepotSite.tomiai (decision 1082). "
                   "Points are [lon, lat]. Made by tools/fukuoka-map/build_kyushu_shinkansen.py.",
        "system": SYSTEM, "line": LINE_ID, "end": "熊本",
        "ja": "熊本総合車両所", "name": "熊本綜合車輛所", "english": "Kumamoto General Rolling Stock Depot",
        "osmArea": DEPOT_AREA, "centre": middle(parts.depot_area["points"]),
        "junction": [round(junction[0], 6), round(junction[1], 6)],
        "kmFromKumamoto": round(length(main) / 1000, 3),
        "mainLine": [[round(x, 6), round(y, 6)] for x, y in fk.simplified(main)],
        "lead": [[round(x, 6), round(y, 6)] for x, y in fk.simplified(lead)],
        "leadKm": round(length(lead) / 1000, 3),
        "storage": {"tracks": len(storage), "metres": round(sum(length(p) for p in storage.values()) / len(storage)),
                    "near": middle(north), "far": middle(south), "ways": sorted(storage)},
        "structures": structures,
        **TRACK,
    }


def sendai_depot_of(extract, line):
    """Record Sendai Sidings (former 川内新幹線車両センター, OSM way 190517677)."""
    sp = SendaiParts()
    sp.apply_file(extract, locations=True, filters=[osmium.filter.KeyFilter("railway", "landuse")])
    if sp.landuse is None:
        sys.exit(f"OpenStreetMap way {SENDAI_DEPOT_AREA} (Sendai depot) not found")
    stabling = {}
    for wid, w in sp.yard.items():
        pts = [(x, y) for _, x, y in w["nodes"]]
        L = length(pts)
        if SENDAI_STORAGE_MIN <= L <= 450:
            stabling[wid] = pts
    if len(stabling) < 4:
        sys.exit(f"Sendai depot has only {len(stabling)} stabling tracks")
    north = [max(p[0], p[-1], key=lambda q: q[1]) for p in stabling.values()]
    south = [min(p[0], p[-1], key=lambda q: q[1]) for p in stabling.values()]
    main_ids = {nid for w in sp.main.values() for nid, _, _ in w["nodes"]}
    junction = None
    for wid, w in sp.yard.items():
        shared = [(x, y) for nid, x, y in w["nodes"] if nid in main_ids]
        if shared:
            junction = shared[0]
            break
    if junction is None:
        sys.exit("Sendai depot: no junction node found on main line")
    sendai = next(s for s in line["stations"] if s["name"] == "川內")
    km_from_sendai = round(fk.metres((sendai["lon"], sendai["lat"]), junction) / 1000, 3)
    near, far = middle(north), middle(south)
    return {
        "_readme": "JR Kyushu's Sendai Sidings (former 川内新幹線車両センター, OSM landuse way 190517677), "
                   "south of Sendai station on the west side of the line, for RealLineDepotSite.sendai "
                   "(decision 1082). Points are [lon, lat]. Made by tools/fukuoka-map/build_kyushu_shinkansen.py.",
        "system": SYSTEM, "line": LINE_ID, "end": "鹿兒島中央",
        "ja": "川内新幹線車両センター（川内駅構内留置線）", "name": "川內留置線", "english": "Sendai Sidings",
        "osmArea": SENDAI_DEPOT_AREA, "centre": middle(sp.landuse["points"]),
        "junction": [round(junction[0], 6), round(junction[1], 6)],
        "kmFromSendai": km_from_sendai,
        "storage": {
            "tracks": len(stabling),
            "metres": round(sum(length(p) for p in stabling.values()) / len(stabling)),
            "near": near,
            "far": far,
            "ways": sorted(stabling),
        },
        **TRACK,
    }


def set_up():
    """`build_fukuoka_rail`'s line building, told this line."""
    fk.SYSTEM, fk.OPERATOR, fk.EXTENT = SYSTEM, OPERATOR, EXTENT
    fk.LINES = [(LINE_ID, N02_LINE, "九州新幹線", "Kyushu Shinkansen", RELATION, COLOUR)]
    fk.STATIONS = {LINE_ID: STATIONS}
    fk.SERVICE = {LINE_ID: SERVICE}
    fk.PEAKS, fk.DWELL, fk.run_seconds = PEAKS, DWELL, run_seconds


NOTE = ("Stations and their Japanese names: " + fk.MLIT_CREDIT + ". Tracks, tunnels and viaducts: © OpenStreetMap "
        "contributors, ODbL 1.0. Chinese and English names, the colour and times: this project's; JR Kyushu publishes "
        "no open timetable, so each day's trips model the pre-earthquake 2026-03-14 regular service (Mizuho, Sakura "
        "rapid/standard, Tsubame) at 260 km/h, not the operator's timetable.")


def build_trips(line):
    """Build the full-line 12-station timetable (Mizuho, Sakura rapid/standard,
    Tsubame full/north/Sendai-depot) and check that no train overtakes another."""
    stations = line["stations"]
    d = [s["d"] for s in stations]

    def run_trip(indices, leave):
        t = leave
        trip = []
        for pos, idx in enumerate(indices):
            if pos > 0:
                prev = indices[pos - 1]
                km = abs(d[idx] - d[prev])
                is_last = pos == len(indices) - 1
                t += run_seconds(km) + (0 if is_last else DWELL)
            trip += [idx, t]
        return trip

    # Verify balanced counts (note: NORTHBOUND_SCHEDULE & SOUTHBOUND_SCHEDULE).
    down_entries = [(hm, code, PATTERNS_DOWN[code]) for hm, code in SOUTHBOUND_SCHEDULE]
    up_entries = [(hm, code, PATTERNS_UP[code]) for hm, code in NORTHBOUND_SCHEDULE]

    trips, kinds = [], []
    for entries in (down_entries, up_entries):
        for hm, _code, (idxs, kind) in entries:
            trips.append(run_trip(idxs, _sec(hm)))
            kinds.append(kind)
    return trips, "".join(kinds)


def write_times(out, line):
    trips, kinds = build_trips(line)
    fk.write(out, f"{SYSTEM}_times.json", {
        "system": SYSTEM.upper(), "estimated": True,
        "source_notes": "No open timetable (JR Kyushu publishes no GTFS and its timetable pages may not be reused): "
                        "each day's trips model the pre-earthquake 2026-03-14 regular Kyushu Shinkansen timetable "
                        "across all 12 stations from Hakata to Kagoshima-Chuo (Mizuho, Sakura rapid/standard, "
                        "Tsubame full-line/Hakata–Kumamoto/Sendai–Kagoshima-Chuo) with 260 km/h section running "
                        "times; not the operator's timetable.",
        "lines": {line["id"]: {
            "days": ["每日"] * 7,
            "holiday": "每日",
            "sets": {"每日": trips},
            "kinds": {"每日": kinds},
        }},
    })
    return trips


def main(n02_path, extract, out):
    os.makedirs(out, exist_ok=True)
    set_up()
    n02 = fk.n02_stations(n02_path)
    wanted = {s[0] for s in STATIONS}
    n02[LINE_ID] = {name: point for name, point in n02[LINE_ID].items() if name in wanted}
    parts = Parts()
    parts.apply_file(extract, locations=True, filters=[osmium.filter.KeyFilter("railway", "landuse")])
    graph, at, way_of = fk.track(parts)
    line = fk.line_of(fk.LINES[0], n02, parts, graph, at, way_of)
    km = line["stations"][-1]["d"]
    if abs(km - REAL_KM) > REAL_KM * KM_TOLERANCE:
        sys.exit(f"Hakata to Kagoshima-Chuo measures {km:.2f} km, the line's own length is {REAL_KM} km")
    stations = line["stations"]
    end_to_end = sum(run_seconds(b["d"] - a["d"]) + DWELL for a, b in zip(stations, stations[1:])) - DWELL
    depot = depot_of(parts, line, at)
    sendai_depot = sendai_depot_of(extract, line)

    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": os.path.basename(extract),
           "newestTrackEdit": parts.newest, "method": "tools/fukuoka-map/build_kyushu_shinkansen.py"}
    fk.write(out, f"{SYSTEM}.json", {
        "system": SYSTEM.upper(), "source_notes": NOTE,
        "lines": [{
            "id": line["id"], "name": line["chinese"], "color": line["colour"],
            "peakHeadwaySec": SERVICE["peakHeadwaySec"], "offpeakHeadwaySec": SERVICE["offpeakHeadwaySec"],
            "headway_estimated": True,
            **TRACK,
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in stations],
            "shape": [[y, x] for x, y in line["shape"]],
            "segs": [{"run": run_seconds(b["d"] - a["d"])} for a, b in zip(stations, stations[1:])],
            "dwellSec": [DWELL] * len(stations),
        }],
    })
    trips = write_times(out, line)
    fk.write(out, "track_lines.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "id": line["id"], "lineKey": f"{SYSTEM}|{line['id']}",
                                     "name": line["chinese"], "color": line["colour"], "sortKey": 0, "kind": "track"},
                      "geometry": {"type": "LineString", "coordinates": line["shape"]}}],
    })
    fk.write(out, "track_stations.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "lineId": line["id"], "lineKey": f"{SYSTEM}|{line['id']}",
                                     "name": s["name"], "code": s["code"], "color": line["colour"]},
                      "geometry": {"type": "Point", "coordinates": [s["lon"], s["lat"]]}} for s in stations],
    })
    fk.write(out, "station_names.json", {
        "source": NOTE,
        "systems": {SYSTEM: {s["name"]: {"en": s["english"], "ja": s["ja"]} for s in sorted(stations, key=lambda s: s["name"])}},
        "routes": {SYSTEM: {line["chinese"]: {"en": line["english"], "ja": N02_LINE}}},
    })
    # Shin-Minamata is an elevated station (2面3線) in a narrow valley: OSM splits
    # its viaduct at the station midpoint (32.21478..32.21069 north 650 m,
    # 32.21069..32.20995 south 120 m — 40 m short of TrackRise.shortestCarried's
    # 160 m) and leaves the 200 m south throat (32.20995..32.20862) untagged
    # before the viaduct continues (32.20862..32.20626). Merge those three bridge
    # segments into one continuous viaduct across Shin-Minamata (as decision 1028
    # did for Hakata's untagged platform viaduct).
    shin_minamata = next(s for s in stations if s["name"] == "新水俁")
    merged_structures = []
    for s in line["structures"]:
        if merged_structures and merged_structures[-1]["kind"] == s["kind"] == "bridge":
            prev_end = merged_structures[-1]["points"][-1]
            cur_start = s["points"][0]
            gap = fk.metres(prev_end, cur_start)
            near_sm = (fk.metres(prev_end, (shin_minamata["lon"], shin_minamata["lat"])) < 400
                       or fk.metres(cur_start, (shin_minamata["lon"], shin_minamata["lat"])) < 400)
            if near_sm and gap < 250:
                pts = s["points"][1:] if gap < 5 else s["points"]
                merged_structures[-1]["points"].extend(pts)
                continue
        merged_structures.append(dict(s, points=list(s["points"])))
    line["structures"] = merged_structures

    fk.write(out, "rail_structures.json", {
        "_readme": "Where the line of track_lines.geojson is on viaducts and bridges (bridge) or in tunnels (tunnel), "
                   "one OpenStreetMap way each (adjacent bridge ways merged across Shin-Minamata's elevated station); "
                   "the rest is on the ground (embankments and cuttings, including Sendai station). Made by "
                   "tools/fukuoka-map/build_kyushu_shinkansen.py.",
        "source": {"openStreetMap": osm},
        "structures": [dict(s, line=LINE_ID) for s in line["structures"]],
    })
    fk.write(out, "depot.json", depot)
    fk.write(out, "sendai_depot.json", sendai_depot)

    by_kind = collections.Counter()
    for s in line["structures"]:
        by_kind[s["kind"]] += length(s["points"]) / 1000
    here = os.path.dirname(os.path.abspath(__file__))
    fk.write(here, "kyushu_shinkansen_sources.json", {
        "task": "KYUSHU-SHINKANSEN-KAGOSHIMA", "decision": 1082,
        "staged": os.path.relpath(out, os.path.join(here, "..", "..")),
        "inputs": {
            os.path.basename(n02_path): {
                "sha256": fk.sha256(n02_path), "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip "
                "(UTF-8/N02-25_Station.geojson)", "licence": "CC BY 4.0, " + fk.MLIT_CREDIT},
            os.path.basename(extract): {
                "sha256": fk.sha256(extract), "from": "https://osmtoday.com/asia/japan/kyushu.pbf (whole, not cut)",
                "newestTrackEdit": parts.newest, "licence": "ODbL 1.0, © OpenStreetMap contributors"},
        },
        "line": {"id": line["id"], "osmRelation": RELATION, "stations": len(stations), "km": km, "realKm": REAL_KM,
                 "operatingKm": 288.9,
                 "tunnelKm": round(by_kind["tunnel"], 2), "viaductKm": round(by_kind["bridge"], 2),
                 "groundKm": round(km - by_kind["tunnel"] - by_kind["bridge"], 2),
                 "endToEndSec": end_to_end, "trips": len(trips)},
        "depot": {"junction": depot["junction"], "kmFromKumamoto": depot["kmFromKumamoto"], "leadKm": depot["leadKm"],
                  "storageTracks": depot["storage"]["tracks"], "storageMetres": depot["storage"]["metres"]},
        "sendaiDepot": {"junction": sendai_depot["junction"], "kmFromSendai": sendai_depot["kmFromSendai"],
                        "storageTracks": sendai_depot["storage"]["tracks"], "storageMetres": sendai_depot["storage"]["metres"]},
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith("json")},
    })
    print(f"{line['id']} {len(stations)} stations {km:.2f} km (the line's own {REAL_KM}) {len(line['shape'])} points; "
          f"tunnels {by_kind['tunnel']:.1f} km, viaducts {by_kind['bridge']:.1f} km; "
          f"{end_to_end // 60} min {end_to_end % 60} s end to end, {len(trips)} trips a day")
    for a, b in zip(stations, stations[1:]):
        print(f"  {a['ja']} → {b['ja']}: {b['d'] - a['d']:6.2f} km, {run_seconds(b['d'] - a['d'])} s")
    print(f"tomiai depot: {depot['kmFromKumamoto']} km past Kumamoto at {depot['junction']}, "
          f"{depot['leadKm']} km to {depot['storage']['tracks']} storage tracks of {depot['storage']['metres']} m")
    print(f"sendai depot: {sendai_depot['kmFromSendai']} km past Sendai at {sendai_depot['junction']}, "
          f"{sendai_depot['storage']['tracks']} storage tracks of {sendai_depot['storage']['metres']} m")


PACK_FILES = (f"{SYSTEM}.json", f"{SYSTEM}_times.json")

# Decision 1082: KS2 is retired as KS now runs the full Hakata–Kagoshima-Chuo line.
# Decision 1102: the Nagasaki Electric Tramway's Routes 1, 3 and 5
# (`build_nagasaki_tram.py`), whose one note is Route 1's.
# Decision 1147: the Nippo Line's two lines, NP and NS, one note, NP's
# (`build_nippo_line.py`).
# Decision 1119: the Kagoshima City Tram's Routes 1 and 2
# (`build_kagoshima_tram.py`), whose note in the files the systems share is
# named with its system (`NOTE_BY_SYSTEM`): its line ids are Nagasaki's.
# Decision 1272: the Kitakyushu Monorail's Kokura Line (`KM`), last.
LINE_ORDER = ("KS", "NK", "RK", "HH", "NP", "NS", "SY", "A", "B", "1", "2", "3", "5", "kagoshimatram:1", "KM")
LINE_NOTES = {"KS": " Kyushu Shinkansen: ", "NK": " Nishi-Kyushu Shinkansen: ", "RK": " Relay Kamome: ", "HH": " Hohi Line: ",
              "NP": " Nippo Line: ",
              "SY": " Sanyo Shinkansen: ", "KS2": " Kyushu Shinkansen south of Kumamoto: ",
              "A": " Kumamoto City Tram: ", "1": " Nagasaki Electric Tramway: ",
              "kagoshimatram:1": " Kagoshima City Tram: ", "KM": " Kitakyushu Monorail: "}
# Decision 1272: the Kitakyushu Monorail's Kokura Line (`build_kitakyushu_monorail.py`).
MERGED_SYSTEMS = (SYSTEM, "jrkyushu", "sanyoshinkansen", "kumamotocity", "nagasakitram", "kagoshimatram", "kitakyushumonorail")
NOTE_BY_SYSTEM = {"kagoshimatram"}


def merge(staged, pack, retire_ids=()):
    """Merge the staged line into `pack`, optionally retiring old line ids
    (e.g. `KS2` when unifying `KS` to Kagoshima-Chuo in decision 1082)."""
    system = next(s for s in MERGED_SYSTEMS if os.path.exists(os.path.join(staged, f"{s}.json")))

    def read(folder, name):
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            return json.load(f)

    def order(line_id):
        return LINE_ORDER.index(line_id) if line_id in LINE_ORDER else len(LINE_ORDER)

    def notes(theirs, ours, line_ids, own=None):
        head, parts = theirs, {}
        markers = sorted(((theirs.find(mark), line_id) for line_id, mark in LINE_NOTES.items() if mark in theirs))
        if markers:
            head = theirs[:markers[0][0]]
            for (at, line_id), (after, _) in zip(markers, markers[1:] + [(len(theirs), None)]):
                parts[line_id] = theirs[at + len(LINE_NOTES[line_id]):after]
        elif own and theirs:
            head, parts = "", {own: theirs}
        for line_id in list(line_ids) + list(retire_ids):
            parts.pop(line_id, None)
        parts[line_ids[0]] = ours
        if own and not head and len(parts) == 1:
            return next(iter(parts.values()))
        return head + "".join(LINE_NOTES[k] + parts[k] for k in sorted(parts, key=order))

    system_file, times_file = f"{system}.json", f"{system}_times.json"
    ours = read(staged, system_file)
    added_ids = [line["id"] for line in ours["lines"]]
    drop_ids = set(added_ids) | set(retire_ids)
    # The note's name in the files every system shares (`NOTE_BY_SYSTEM`).
    note_ids = [f"{system}:{line_id}" for line_id in added_ids] if system in NOTE_BY_SYSTEM else added_ids
    own = LINE_ID if system == SYSTEM else added_ids[0]
    if os.path.exists(os.path.join(pack, system_file)):
        theirs, their_times = read(pack, system_file), read(pack, times_file)
        # Decision 1144: a note with no line's mark is the first line's
        # (the Relay Kamome's when the Hohi Line joins `jrkyushu`), kept.
        if system != SYSTEM and theirs["lines"]:
            own = theirs["lines"][0]["id"]
    else:
        theirs = dict(ours, lines=[], source_notes="")
        their_times = dict(read(staged, times_file), lines={}, source_notes="")
    theirs["lines"] = sorted([line for line in theirs["lines"] if line["id"] not in drop_ids] + ours["lines"],
                             key=lambda line: order(line["id"]))
    theirs["source_notes"] = notes(theirs["source_notes"], ours["source_notes"], added_ids, own=own)
    fk.write(pack, system_file, theirs)
    our_times = read(staged, times_file)
    lines = {k: v for k, v in their_times["lines"].items() if k not in drop_ids}
    lines.update(our_times["lines"])
    their_times["lines"] = {k: lines[k] for k in sorted(lines, key=order)}
    their_times["source_notes"] = notes(their_times["source_notes"], our_times["source_notes"], added_ids, own=own)
    fk.write(pack, times_file, their_times)

    def ours_too(properties):
        return properties["sys"] == system and properties.get("id", properties.get("lineId")) in drop_ids

    for name in ("track_lines.geojson", "track_stations.geojson"):
        ours_g, theirs_g = read(staged, name), read(pack, name)
        kept = [f for f in theirs_g["features"] if not ours_too(f["properties"])]
        added = ours_g["features"]
        if name == "track_lines.geojson":
            kept = [f for f in kept if f["properties"]["sys"] != system] + sorted(
                (f for f in kept if f["properties"]["sys"] == system), key=lambda f: order(f["properties"]["id"]))
            added = [dict(f, properties=dict(f["properties"], sortKey=len(kept) + n)) for n, f in enumerate(added)]
        theirs_g["source"] = notes(theirs_g["source"], ours_g["source"], note_ids)
        theirs_g["features"] = kept + added
        fk.write(pack, name, theirs_g)
    ours_n, theirs_n = read(staged, "station_names.json"), read(pack, "station_names.json")
    theirs_n["source"] = notes(theirs_n["source"], ours_n["source"], note_ids)
    for key in ("systems", "routes"):
        cleaned = dict(theirs_n[key].get(system, {}))
        if key == "routes" and "KS2" in retire_ids:
            cleaned.pop("九州新幹線（新水俁）", None)
            cleaned.pop("九州新幹線（鹿兒島中央）", None)
        theirs_n[key][system] = {**cleaned, **ours_n[key][system]}
    fk.write(pack, "station_names.json", theirs_n)
    ours_s, theirs_s = read(staged, "rail_structures.json"), read(pack, "rail_structures.json")
    theirs_s["structures"] = [s for s in theirs_s["structures"]
                              if s["system"] != system or s.get("line", "KS") not in drop_ids] + ours_s["structures"]
    theirs_s["source"][system] = ours_s["source"]["openStreetMap"]
    fk.write(pack, "rail_structures.json", theirs_s)
    fk.refresh_manifest(pack)
    print(f"{pack}: {len(read(pack, 'track_lines.geojson')['features'])} lines, "
          f"{len(read(pack, 'track_stations.geojson')['features'])} stations, "
          f"{len(theirs_s['structures'])} structures")


def times(*folders):
    """Lay out `kyushushinkansen_times.json` (line `KS`) again from the line its
    `kyushushinkansen.json` holds without N02 or OpenStreetMap."""
    set_up()
    for folder in folders:
        with open(os.path.join(folder, f"{SYSTEM}.json"), encoding="utf-8") as f:
            stored = next(line for line in json.load(f)["lines"] if line["id"] == LINE_ID)
        line = {"id": LINE_ID, "stations": stored["stations"]}
        trips, kinds = build_trips(line)
        path = os.path.join(folder, f"{SYSTEM}_times.json")
        with open(path, encoding="utf-8") as f:
            old = json.load(f)
        old["lines"][LINE_ID] = {
            "days": ["每日"] * 7,
            "holiday": "每日",
            "sets": {"每日": trips},
            "kinds": {"每日": kinds},
        }
        fk.write(folder, f"{SYSTEM}_times.json", old)
        print(f"{folder}: {len(trips)} trips")


if __name__ == "__main__":
    if sys.argv[1:2] == ["merge"]:
        retire = ()
        args = sys.argv[2:]
        if "--retire" in args:
            i = args.index("--retire")
            retire = tuple(args[i + 1].split(","))
            args = args[:i] + args[i + 2:]
        merge(*args, retire_ids=retire)
    elif sys.argv[1:2] == ["times"]:
        times(*sys.argv[2:])
    else:
        main(*sys.argv[1:])
