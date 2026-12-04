#!/usr/bin/env python3
"""The Hōhi Main Line (豊肥本線), JR Kyushu's line from Kumamoto over Aso to
Ōita, as the game's real-railway files (decision 1144, HOHI-LINE): the
map's second JR conventional line, a line of the `jrkyushu` system beside
the Relay Kamome (decision 1028), single track, read and laid out as that
one is (`build_relay_kamome.py`).

    python3 -I tools/fukuoka-map/build_hohi_line.py \\
        N02-25_Station.geojson kyushu.pbf tools/fukuoka-map/hohi-line

and merged into the map pack beside the Relay Kamome:

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge \\
        tools/fukuoka-map/hohi-line RailwayGameApp/Resources/MapPacks/fukuoka
    python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

When only the service changes, the day's trips are laid out again without
N02 or OpenStreetMap:

    python3 -I tools/fukuoka-map/build_hohi_line.py times tools/fukuoka-map/hohi-line

Where each part comes from:

- **Stations and their Japanese names**: N02 (2025 edition, CC BY 4.0),
  九州旅客鉄道's stations of 豊肥線 the limited expresses call at
  (`STATIONS`, the Kyushu Ōdan Limited Express's and the ASO BOY!'s stops,
  railway-assets-private-2 `duet-ultra-1129/results/HOHI-NIPPO-TIMETABLE-2026-12.md`
  §A1) and the two loops where they meet between them (Seta and Namino,
  §A5), each the middle of N02's platform line. The other stations only
  the local trains call at are left out, as the Relay Kamome's are. The
  codes `HH01`–`HH13` are this project's.
- **Track, tunnels and viaducts**: OpenStreetMap (osmtoday.com's Kyushu
  extract, read whole): the `railway=rail` ways of the line's
  infrastructure relation (`RELATION`, JR豊肥本線), joined and walked as
  the Relay Kamome's are. At Tateno the real line climbs by a switchback,
  the trains reversing twice; the game's trains do not reverse between
  two stations, so at each reversal the line turns round in a loop of
  60 m radius instead (`turned_round`, `LOOP_RADIUS`): see the decision.
- **Chinese and English names**: this project's (N02's names in
  traditional characters; JR Kyushu's romaji without macrons).
- **The colour**: this project's (`COLOUR`, Aso's volcanic brown):
  OpenStreetMap's relations of the line carry none.
- **Times**: JR Kyushu publishes no open timetable. The day is the
  limited expresses of the 2026-03-14 timetable as the owner's timetable
  study lists them, to the minute (`TRIPS`: the Kyushu Ōdan Limited
  Express's three round trips, Kumamoto to Ōita, and the ASO BOY!'s two,
  Kumamoto to Miyaji), each passing Seta and Namino but where it waits
  there for a train the other way; the line's local trains are not run.
  The segments' `run` seconds are the line's own estimate from the
  distance and its 95 km/h, as before.
- **Gauge**: 1,067 mm; wired (20 kV 60 Hz) only from Kumamoto to
  Higo-Ōzu, the rest unwired (diesel railcars), written on the line as a
  record; the game lays the line at the gauge `TrackGauge.ofRealLine`
  names (decision 970).
"""
import collections
import json
import math
import os
import sys

import osmium

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_fukuoka_rail as fk  # noqa: E402
import build_kyushu_shinkansen as ks  # noqa: E402
import build_relay_kamome as rk  # noqa: E402

SYSTEM = "jrkyushu"
LINE_ID = "HH"
OPERATOR = "九州旅客鉄道"
# OpenStreetMap's infrastructure relation (`route=railway`) of the line.
RELATION = 10105833
NAMES = {"JR豊肥本線", "豊肥本線", "JR豊肥線", "豊肥線"}
COLOUR = "#9C5B34"
# Mie-machi: the track through the station from the west end of the
# bridge over the Mie River to the station's east end (way 24461012) is
# the line itself, but OpenStreetMap tags it a siding; without it the line
# stops 718 m short of the station. It is kept as the Relay Kamome keeps
# Takeo-Onsen's track 10 (`build_relay_kamome.TAKEO_TRACK`).
SIDINGS_KEPT = {24461012}
# Kumamoto to Ōita in the line's order: (N02's line, N02's name, the
# game's Chinese name, the English name). The stations the limited
# expresses call at, and the two loops where they meet between them
# (Seta and Namino, which they pass: `PASSED`; the timetable study, §A5).
STATIONS = [
    ("豊肥線", "熊本", "熊本", "Kumamoto"), ("豊肥線", "新水前寺", "新水前寺", "Shin-Suizenji"),
    ("豊肥線", "肥後大津", "肥後大津", "Higo-Ozu"), ("豊肥線", "瀬田", "瀨田", "Seta"),
    ("豊肥線", "立野", "立野", "Tateno"), ("豊肥線", "阿蘇", "阿蘇", "Aso"), ("豊肥線", "宮地", "宮地", "Miyaji"),
    ("豊肥線", "波野", "波野", "Namino"), ("豊肥線", "豊後荻", "豐後荻", "Bungo-Ogi"), ("豊肥線", "豊後竹田", "豐後竹田", "Bungo-Taketa"),
    ("豊肥線", "緒方", "緒方", "Ogata"), ("豊肥線", "三重町", "三重町", "Mie-machi"),
    ("豊肥線", "大分", "大分", "Oita"),
]
EXTENT = fk.EXTENT
# The fare distance (営業キロ), Kumamoto to Ōita (JR Kyushu, 2025-03-15).
REAL_KM, KM_TOLERANCE = 148.0, 0.03
TRACK = {"gaugeMm": 1067, "loadingGauge": "conventional",
         "electrification": "AC 20 kV 60 Hz overhead from Kumamoto to Higo-Ozu; the rest unwired",
         "maxSpeedKmh": 95, "singleTrack": True}
# Where the wires end (the line is wired from Kumamoto as far as this).
WIRES_END = "肥後大津"
DWELL = 60
# `run_seconds`: the line's top speed (95 km/h), how fast a diesel railcar
# gains and loses it (m/s², about a KiHa 185's 1.6 km/h/s), and the slack
# a timetable keeps on a winding single line where trains wait at loops
# to pass: Kumamoto to Ōita comes to about three hours with the stops, as
# the real Kyushu Ōdan Limited Express takes (2 h 55 to 3 h 20).
TOP_SPEED, RATE, SLACK = 95 / 3.6, 0.45, 1.7
# The day's trains: the 2026-03-14 timetable's limited expresses, as the
# owner's timetable study (assets-2 `duet-ultra-1129/results/
# HOHI-NIPPO-TIMETABLE-2026-12.md` §A1 and its CSV, decision 1144) lists
# them: each train's name and, at every station it calls at, the time it
# leaves (at its last, the time it arrives). The Kyushu Ōdan Limited
# Express (jr-group.jp's table, checked against Yahoo! Transit's station
# boards) runs three round trips Kumamoto to Ōita, the 5 on to Beppu and
# the 2 from Beppu, both off the line; the ASO BOY! (JR Kyushu's own page)
# two Kumamoto to Miyaji. The Kawasemi Yamasemi runs only on the ASO BOY!'s
# days off and on particular days (its 71 and 72), so it is not in the day.
# Where two meet between the stations they call at, the one the timetable
# gives the slower run waits at the loop between (`PASSED`) and so calls
# there, its doors shut (運転停車), leaving a minute after the other passes:
# the ASO BOY! 1 at Seta for the Ōdan 2, the Ōdan 3 at Namino for the
# Ōdan 4, the Ōdan 6 at Namino for the Ōdan 5 (this project's, from the
# times either side; the study, §A5, has the loops but not which train
# waits). The others meet at stations both call at (Miyaji, Tateno).
TRIPS = [
    ("九州横断特急1", [("熊本", "8:25"), ("新水前寺", "8:34"), ("肥後大津", "9:09"), ("立野", "9:30"), ("阿蘇", "9:56"),
                  ("宮地", "10:08"), ("豊後荻", "10:33"), ("豊後竹田", "10:48"), ("緒方", "11:01"), ("三重町", "11:13"),
                  ("大分", "11:49")]),
    ("九州横断特急3", [("熊本", "11:51"), ("新水前寺", "11:58"), ("肥後大津", "12:24"), ("立野", "12:48"), ("阿蘇", "13:18"),
                  ("宮地", "13:24"), ("波野", "13:40"), ("豊後荻", "13:53"), ("豊後竹田", "14:07"), ("緒方", "14:19"), ("三重町", "14:32"),
                  ("大分", "15:07")]),
    ("九州横断特急5", [("熊本", "15:23"), ("新水前寺", "15:32"), ("肥後大津", "16:03"), ("立野", "16:21"), ("阿蘇", "16:48"),
                  ("宮地", "16:54"), ("豊後荻", "17:18"), ("豊後竹田", "17:32"), ("緒方", "17:44"), ("三重町", "17:56"),
                  ("大分", "18:30")]),
    ("九州横断特急2", [("大分", "8:07"), ("三重町", "8:51"), ("緒方", "9:02"), ("豊後竹田", "9:17"), ("豊後荻", "9:32"),
                  ("宮地", "10:01"), ("阿蘇", "10:08"), ("立野", "10:35"), ("肥後大津", "10:48"), ("新水前寺", "11:08"),
                  ("熊本", "11:21")]),
    ("九州横断特急4", [("大分", "12:09"), ("三重町", "12:45"), ("緒方", "12:57"), ("豊後竹田", "13:12"), ("豊後荻", "13:28"),
                  ("宮地", "13:51"), ("阿蘇", "13:57"), ("立野", "14:22"), ("肥後大津", "14:33"), ("新水前寺", "14:58"),
                  ("熊本", "15:05")]),
    ("九州横断特急6", [("大分", "15:32"), ("三重町", "16:07"), ("緒方", "16:19"), ("豊後竹田", "16:35"), ("豊後荻", "16:50"),
                  ("波野", "17:06"), ("宮地", "17:20"), ("阿蘇", "17:25"), ("立野", "17:57"), ("肥後大津", "18:14"), ("新水前寺", "18:41"),
                  ("熊本", "18:48")]),
    ("あそぼーい！1", [("熊本", "9:57"), ("新水前寺", "10:04"), ("肥後大津", "10:32"), ("瀬田", "10:42"), ("立野", "10:56"), ("阿蘇", "11:27"),
                  ("宮地", "11:32")]),
    ("あそぼーい！3", [("熊本", "13:36"), ("新水前寺", "13:43"), ("肥後大津", "14:06"), ("立野", "14:35"), ("阿蘇", "15:06"),
                  ("宮地", "15:11")]),
    ("あそぼーい！2", [("宮地", "12:02"), ("阿蘇", "12:12"), ("立野", "12:42"), ("肥後大津", "12:54"), ("新水前寺", "13:13"),
                  ("熊本", "13:20")]),
    ("あそぼーい！4", [("宮地", "15:48"), ("阿蘇", "15:56"), ("立野", "16:26"), ("肥後大津", "16:39"), ("新水前寺", "17:00"),
                  ("熊本", "17:08")]),
]
# Tateno: the real trains climb by a switchback, reversing at Tateno's
# platform and again at the dead end above it. The game's trains do not
# reverse between two stations, and a way that turns back on itself is not
# a track the game can lay (decision 1144). At each reversal the line runs
# on `RUN_ON` metres, turns round in a loop no tighter than `LOOP_RADIUS`
# metres or a little wider (the shortest Dubins path that crosses neither
# leg) and joins the other leg
# `JOIN` metres along it; the legs' real track between is laid as it is.
REVERSAL = 150          # degrees: a turn at a point sharper than this is a reversal
RUN_ON, JOIN, LOOP_RADIUS = 80.0, 120.0, 60.0


def run_seconds(km):
    d = km * 1000
    reach = TOP_SPEED ** 2 / RATE
    seconds = d / TOP_SPEED + TOP_SPEED / RATE if d >= reach else 2 * math.sqrt(d / RATE)
    return int(round(seconds * SLACK))


class Members(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.ways = {}

    def relation(self, r):
        if r.id == RELATION:
            for m in r.members:
                if m.type == "w":
                    self.ways.setdefault(m.ref, set()).add(r.id)


class Parts(osmium.SimpleHandler):
    """The rail ways of the relation, and those named as the line."""

    def __init__(self, members):
        super().__init__()
        self.members = members
        self.ways, self.named, self.colours = {}, [], {}
        self.newest = ""

    def way(self, w):
        tags = dict(w.tags)
        if w.id not in self.members and not (tags.get("name") in NAMES and tags.get("gauge") == "1067"):
            return
        if tags.get("railway") != "rail" or tags.get("service") in rk.SKIPPED_SERVICE and w.id not in SIDINGS_KEPT:
            return
        self.ways[w.id] = {"tags": tags, "nodes": [(n.ref, n.lon, n.lat) for n in w.nodes]}
        self.newest = max(self.newest, w.timestamp.strftime("%Y-%m-%dT%H:%M:%SZ"))

    def node(self, n):
        tags = dict(n.tags)
        if "name" in tags and (tags.get("railway") in ("station", "stop") or tags.get("public_transport") in ("station", "stop_position")):
            self.named.append({"name": tags["name"], "en": tags.get("name:en"), "at": (n.location.lon, n.location.lat)})


def n02_stations(path):
    wanted = {(s[0], s[1]) for s in STATIONS}
    with open(path, encoding="utf-8") as f:
        features = json.load(f)["features"]
    found = {}
    for feature in features:
        p = feature["properties"]
        if p["N02_004"] != OPERATOR or (p["N02_003"], p["N02_005"]) not in wanted:
            continue
        found[p["N02_005"]] = rk.middle_of(feature["geometry"]["coordinates"])
    missing = {s[1] for s in STATIONS} - set(found)
    if missing:
        sys.exit(f"N02 has no {sorted(missing)}")
    return {LINE_ID: found}


def set_up():
    fk.SYSTEM, fk.OPERATOR, fk.EXTENT = SYSTEM, OPERATOR, EXTENT
    fk.LINES = [(LINE_ID, None, "豐肥本線", "Hohi Line", None, COLOUR)]
    fk.STATIONS = {LINE_ID: [s[1:] for s in STATIONS]}
    fk.DWELL, fk.run_seconds = DWELL, run_seconds


def trips_of(line):
    """The day's trips (`TRIPS`): each a list of station index and the
    second of the day it leaves (the last, arrives)."""
    index = {s["name"]: n for n, s in enumerate(line["stations"])}
    chinese = {s[1]: s[2] for s in STATIONS}
    out = []
    for _, calls in TRIPS:
        trip = []
        for station, time in calls:
            hours, minutes = time.split(":")
            trip += [index[chinese[station]], int(hours) * 3600 + int(minutes) * 60]
        out.append(trip)
    return sorted(out, key=lambda trip: trip[1])


# The loops where the limited expresses meet between the stations they
# call at, which they otherwise pass: every trip is an express (`kinds`
# `2`) that passes the stations of the line it does not list.
PASSED = ("瀬田", "波野")


NOTE = ("Stations and their Japanese names: " + fk.MLIT_CREDIT + ". Tracks, tunnels and viaducts: © OpenStreetMap "
        "contributors, ODbL 1.0. Chinese and English names and the colour: this project's. Times: the limited "
        "expresses of JR Kyushu's 2026-03-14 timetable, to the minute, as the owner's timetable study lists them "
        "(the ASO BOY! from JR Kyushu's page, the Kyushu Odan Limited Express from jr-group.jp checked against "
        "Yahoo! Transit's station boards); the line's local trains are not run.")


def times_of(line):
    trips = trips_of(line)
    return trips, {
        "system": SYSTEM.upper(), "estimated": False,
        "source_notes": "JR Kyushu's 2026-03-14 timetable, weekdays, its limited expresses only: the Kyushu Odan "
                        "Limited Express's three round trips (Kumamoto to Oita; the 5 runs on to Beppu and the 2 "
                        "comes from Beppu, off the line) and the ASO BOY!'s two (Kumamoto to Miyaji), the time each "
                        "leaves every station it calls at, as the owner's timetable study (2026-12-04) lists them: "
                        "the ASO BOY! from JR Kyushu's own page, the Kyushu Odan from jr-group.jp checked against "
                        "Yahoo! Transit's station boards. The line's local trains are not run.",
        "lines": {line["id"]: {"days": ["每日"] * 7, "holiday": "每日", "sets": {"每日": trips},
                               "kinds": {"每日": "2" * len(trips)}}},
    }


def _plane(origin):
    """Metres east and north of `origin` ([lon, lat]) and back."""
    k = math.cos(math.radians(origin[1]))
    m = fk.metres([origin[0], origin[1]], [origin[0], origin[1] + 0.01]) / 0.01

    def to(p):
        return ((p[0] - origin[0]) * k * m, (p[1] - origin[1]) * m)

    def back(q):
        return [round(origin[0] + q[0] / (k * m), 6), round(origin[1] + q[1] / m, 6)]
    return to, back


def _heading(a, b):
    return math.atan2(b[1] - a[1], b[0] - a[0])


def dubins(start, end, radius, step=10.0):
    """The ways from pose `start` to pose `end` ((x, y, heading), metres
    and radians) that turn no tighter than `radius`, the six Dubins words
    that exist, shortest first, each (word, points sampled every `step`
    metres)."""
    def mod(a):
        return a % (2 * math.pi)
    dx, dy = end[0] - start[0], end[1] - start[1]
    d = math.hypot(dx, dy) / radius
    th = math.atan2(dy, dx)
    a, b = mod(start[2] - th), mod(end[2] - th)
    sa, sb, ca, cb = math.sin(a), math.sin(b), math.cos(a), math.cos(b)
    words = []
    p = 2 + d * d - 2 * math.cos(a - b) + 2 * d * (sa - sb)
    if p >= 0:
        t = mod(-a + math.atan2(cb - ca, d + sa - sb)); q = mod(b - math.atan2(cb - ca, d + sa - sb))
        words.append(("LSL", t, math.sqrt(p), q))
    p = 2 + d * d - 2 * math.cos(a - b) + 2 * d * (sb - sa)
    if p >= 0:
        t = mod(a - math.atan2(ca - cb, d - sa + sb)); q = mod(-b + math.atan2(ca - cb, d - sa + sb))
        words.append(("RSR", t, math.sqrt(p), q))
    p = -2 + d * d + 2 * math.cos(a - b) + 2 * d * (sa + sb)
    if p >= 0:
        u = math.sqrt(p); x = math.atan2(-ca - cb, d + sa + sb) - math.atan2(-2, u)
        words.append(("LSR", mod(-a + x), u, mod(-mod(b) + x)))
    p = d * d - 2 + 2 * math.cos(a - b) - 2 * d * (sa + sb)
    if p >= 0:
        u = math.sqrt(p); x = math.atan2(ca + cb, d - sa - sb) - math.atan2(2, u)
        words.append(("RSL", mod(a - x), u, mod(b - x)))
    p = (6 - d * d + 2 * math.cos(a - b) + 2 * d * (sa - sb)) / 8
    if abs(p) <= 1:
        u = mod(2 * math.pi - math.acos(p)); t = mod(a - math.atan2(ca - cb, d - sa + sb) + u / 2)
        words.append(("RLR", t, u, mod(a - b - t + u)))
    p = (6 - d * d + 2 * math.cos(a - b) + 2 * d * (sb - sa)) / 8
    if abs(p) <= 1:
        u = mod(2 * math.pi - math.acos(p)); t = mod(-a - math.atan2(ca - cb, d + sa - sb) + u / 2)
        words.append(("LRL", t, u, mod(b - a - t + u)))
    return [(word, _sampled(start, word, parts, radius, step)) for word, *parts in sorted(words, key=lambda w: w[1] + w[2] + w[3])]


def _sampled(start, word, parts, radius, step):
    x, y, h = start
    points = [(x, y)]
    for kind, length in zip(word, parts):
        metres = length * radius
        n = max(1, int(math.ceil(metres / step)))
        for _ in range(n):
            ds = metres / n
            if kind == "S":
                x, y = x + ds * math.cos(h), y + ds * math.sin(h)
            else:
                turn = (ds / radius) * (1 if kind == "L" else -1)
                cx, cy = x - radius * math.sin(h) * (1 if kind == "L" else -1), y + radius * math.cos(h) * (1 if kind == "L" else -1)
                h += turn
                x, y = cx + radius * math.sin(h) * (1 if kind == "L" else -1), cy - radius * math.cos(h) * (1 if kind == "L" else -1)
            points.append((x, y))
    return points


def _crosses(path, others):
    """Whether polyline `path` crosses any of polylines `others`."""
    def ccw(a, b, c):
        return (c[1] - a[1]) * (b[0] - a[0]) - (b[1] - a[1]) * (c[0] - a[0])
    for p, q in zip(path, path[1:]):
        for other in others:
            for r, t in zip(other, other[1:]):
                if ccw(p, q, r) * ccw(p, q, t) < 0 and ccw(r, t, p) * ccw(r, t, q) < 0:
                    return True
    return False


def turned_round(line):
    """`line` (from `fk.line_of`) with each reversal of its way, Tateno's
    switchback, laid as a loop (`REVERSAL`, `RUN_ON`, `JOIN`,
    `LOOP_RADIUS`); its stations' distances measured again along it.
    Returns the loops' notes too."""
    shape = [list(p) for p in line["shape"]]
    station_at = [shape.index([s["lon"], s["lat"]]) for s in line["stations"]]
    notes, i = [], 1
    while i < len(shape) - 1:
        to, back = _plane(shape[i])
        a, b, c = to(shape[i - 1]), to(shape[i]), to(shape[i + 1])
        turn = abs(math.degrees((_heading(b, c) - _heading(a, b) + math.pi) % (2 * math.pi) - math.pi))
        if turn < REVERSAL:
            i += 1
            continue
        # The leg in: on past the tip as it came; the leg out: from `JOIN`
        # metres along it, the way it runs.
        h_in = _heading(a, b)
        start = (b[0] + RUN_ON * math.cos(h_in), b[1] + RUN_ON * math.sin(h_in), h_in)
        along, j = 0.0, i
        while j < len(shape) - 1 and along < JOIN:
            along += fk.metres(shape[j], shape[j + 1])
            j += 1
        q0, q1 = to(shape[j]), to(shape[j + 1])
        end = (q0[0], q0[1], _heading(q0, q1))
        # The shortest loop, of the tightest radius from `LOOP_RADIUS` up,
        # that crosses neither leg (the line 2 km either side).
        near = [to(p) for p in shape[max(0, i - 200):i + 1]], [to(p) for p in shape[j + 1:j + 200]]
        found = None
        for radius in (LOOP_RADIUS, LOOP_RADIUS * 1.25, LOOP_RADIUS * 1.5, LOOP_RADIUS * 2):
            for word, loop in dubins(start, end, radius):
                if math.hypot(loop[-1][0] - end[0], loop[-1][1] - end[1]) > 1:
                    continue
                if not _crosses(loop[1:-1], [near[0][:-1], near[1]]):
                    found = (word, loop, radius)
                    break
            if found:
                break
        if found is None:
            sys.exit(f"no loop at {shape[i]} crosses neither leg")
        word, loop, radius = found
        made = [back(p) for p in [b] + loop[:-1]]
        shape[i:j] = made
        moved = len(made) - (j - i)
        station_at = [v + moved if v > i else v for v in station_at]
        notes.append({"at": shape[i], "word": word, "radiusMetres": radius, "loopMetres": round(sum(
            fk.metres(p, q) for p, q in zip(made, made[1:] + [shape[i + len(made)]]))), "realLegSkippedPoints": j - i - 1})
        i += len(made)
    along = [0.0]
    for p, q in zip(shape, shape[1:]):
        along.append(along[-1] + fk.metres(p, q))
    stations = [dict(s, d=round(along[v] / 1000, 4)) for s, v in zip(line["stations"], station_at)]
    return dict(line, shape=shape, stations=stations), notes


def main(n02_path, extract, out):
    os.makedirs(out, exist_ok=True)
    set_up()
    n02 = n02_stations(n02_path)
    members = Members()
    members.apply_file(extract, filters=[osmium.filter.KeyFilter("type")])
    parts = Parts(members.ways)
    parts.apply_file(extract, locations=True, filters=[osmium.filter.KeyFilter("railway")])
    graph, at, way_of = fk.track(parts)
    joins = rk.joined(graph, at, way_of)
    line, loops = turned_round(fk.line_of(fk.LINES[0], n02, parts, graph, at, way_of))
    km = line["stations"][-1]["d"]
    if abs(km - REAL_KM) > REAL_KM * KM_TOLERANCE:
        sys.exit(f"Kumamoto to Oita measures {km:.2f} km, the fare distance is {REAL_KM} km")

    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": os.path.basename(extract),
           "newestTrackEdit": parts.newest, "method": "tools/fukuoka-map/build_hohi_line.py"}
    stations = line["stations"]
    fk.write(out, f"{SYSTEM}.json", {
        "system": SYSTEM.upper(), "source_notes": NOTE,
        "lines": [{
            "id": line["id"], "name": line["chinese"], "color": line["colour"],
            "peakHeadwaySec": 7200, "offpeakHeadwaySec": 10800, "headway_estimated": True,
            **TRACK,
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in stations],
            "shape": [[y, x] for x, y in line["shape"]],
            "segs": [{"run": run_seconds(b["d"] - a["d"])} for a, b in zip(stations, stations[1:])],
            "dwellSec": [DWELL] * len(stations),
        }],
    })
    trips, times = times_of(line)
    fk.write(out, f"{SYSTEM}_times.json", times)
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
        "routes": {SYSTEM: {line["chinese"]: {"en": line["english"], "ja": "豊肥本線"}}},
    })
    fk.write(out, "rail_structures.json", {
        "_readme": "Where the line of track_lines.geojson is on viaducts and bridges (bridge) or in tunnels (tunnel), "
                   "one OpenStreetMap way each; the rest is on the ground (embankments and cuttings). Made by "
                   "tools/fukuoka-map/build_hohi_line.py.",
        "source": {"openStreetMap": osm},
        "structures": [dict(s, line=LINE_ID) for s in line["structures"]],
    })

    by_kind = collections.Counter()
    for s in line["structures"]:
        by_kind[s["kind"]] += ks.length(s["points"]) / 1000
    end_to_end = sum(run_seconds(b["d"] - a["d"]) + DWELL for a, b in zip(stations, stations[1:])) - DWELL
    here = os.path.dirname(os.path.abspath(__file__))
    fk.write(here, "hohi_line_sources.json", {
        "task": "HOHI-LINE", "decision": 1144, "staged": os.path.relpath(out, os.path.join(here, "..", "..")),
        "inputs": {
            os.path.basename(n02_path): {
                "sha256": fk.sha256(n02_path), "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip "
                "(UTF-8/N02-25_Station.geojson)", "licence": "CC BY 4.0, " + fk.MLIT_CREDIT},
            os.path.basename(extract): {
                "sha256": fk.sha256(extract), "from": "https://osmtoday.com/asia/japan/kyushu.pbf (whole, not cut)",
                "newestTrackEdit": parts.newest, "licence": "ODbL 1.0, © OpenStreetMap contributors"},
        },
        "line": {"id": line["id"], "osmRelations": [RELATION], "stations": len(stations), "km": km, "realKm": REAL_KM,
                 "tunnelKm": round(by_kind["tunnel"], 2), "viaductKm": round(by_kind["bridge"], 2),
                 "groundKm": round(km - by_kind["tunnel"] - by_kind["bridge"], 2),
                 "endToEndSec": end_to_end, "trips": len(trips), "reversalsLaidAsLoops": loops},
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith("json")},
    })
    print(f"{line['id']} {len(stations)} stations {km:.2f} km (fare {REAL_KM}) {len(line['shape'])} points; "
          f"tunnels {by_kind['tunnel']:.1f} km, viaducts {by_kind['bridge']:.1f} km; "
          f"{end_to_end // 60} min {end_to_end % 60} s end to end, {len(trips)} trips a day; {len(joins)} ends joined")
    for loop in loops:
        print(f"  reversal at {loop['at']} laid as a {loop['word']} loop of {loop['loopMetres']} m, radius {loop['radiusMetres']} m")
    for a, b in zip(stations, stations[1:]):
        print(f"  {a['ja']} → {b['ja']}: {b['d'] - a['d']:6.2f} km, {run_seconds(b['d'] - a['d'])} s")


def times(folder):
    set_up()
    with open(os.path.join(folder, f"{SYSTEM}.json"), encoding="utf-8") as f:
        stored = next(line for line in json.load(f)["lines"] if line["id"] == LINE_ID)
    line = {"id": LINE_ID, "stations": stored["stations"]}
    trips, value = times_of(line)
    fk.write(folder, f"{SYSTEM}_times.json", value)
    print(f"{folder}: {len(trips)} trips")


if __name__ == "__main__":
    if sys.argv[1:2] == ["times"]:
        times(*sys.argv[2:])
    else:
        main(*sys.argv[1:])
