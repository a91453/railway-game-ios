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
  codes `HH01`–`HH13` are this project's (the dead end above Tateno, no
  station, is `HH05S`).
- **Track, tunnels and viaducts**: OpenStreetMap (osmtoday.com's Kyushu
  extract, read whole): the `railway=rail` ways of the line's
  infrastructure relation (`RELATION`, JR豊肥本線), joined and walked as
  the Relay Kamome's are. At Tateno the real line climbs by a switchback,
  the trains reversing twice: at Tateno's platforms and in the dead end
  925 m west above them. The way is kept as OpenStreetMap draws it,
  turning back at both (decision 1161; decision 1144 laid a loop at each
  instead), and the dead end is a stop of the line (`SWITCHBACK`, this
  project's name: the real one is no station), where the game makes a
  signal station (decision 1153) for its trains to reverse at.
- **Chinese and English names**: this project's (N02's names in
  traditional characters; JR Kyushu's romaji without macrons).
- **The colour**: this project's (`COLOUR`, Aso's volcanic brown):
  OpenStreetMap's relations of the line carry none.
- **Times**: JR Kyushu publishes no open timetable. The day is the
  limited expresses of the 2026-03-14 timetable as the owner's timetable
  study lists them, to the minute (`TRIPS`: the Kyushu Ōdan Limited
  Express's three round trips, Kumamoto to Ōita, and the ASO BOY!'s two,
  Kumamoto to Miyaji), each passing Seta and Namino but where it waits
  there for a train the other way. Decision 1164: and the local trains
  east of Miyaji (`LOCAL_TRIPS`, Yahoo! Transit's train pages of
  2026-12-08, to the minute: the five round trips over the Miyaji to
  Bungo-Taketa mountain section, two of them to or from the Oita side),
  which call at every station of the line on their way, Namino and
  Bungo-Ogi among them; the locals west of Miyaji and the Oita side's own
  are not run (their loops, Akamizu, Uchinomaki, Nakahanda and others, are
  not stations of the game's line).
  Every train calls at the dead end above Tateno to reverse
  (`REVERSE_STOP`), at a time this project works out from the times
  either side (`trips_of`).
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
# platform and again at the dead end above it (decision 1161). A turn of
# the way at a point sharper than `REVERSAL` degrees is one of the two.
# The dead end is a stop of the line after Tateno: its Japanese name (the
# railway's word for the track, 転向線), the game's Chinese name and its
# English one, all this project's. A train stands there `REVERSE_STOP`
# seconds to reverse, as the Alishan Forest Railway's do at its zigzags
# (`extract_metro_runs.REVERSE_STOP`).
# Decision 1164: the local trains east of Miyaji, the KiHa 200 and KiHa 220
# railcars' (the 2026-12 timetable, weekdays, Yahoo! Transit's train
# pages read 2026-12-05, each from its station board at Miyaji or
# Bungo-Taketa): the five each way over the mountain section between
# Miyaji and Bungo-Taketa, the only section where the limited expresses
# and the locals share the loops the game has (Namino and Bungo-Ogi), and
# of them the 13:46 from Oita and the 17:00 from Mie-machi from where they
# start. Only the times at the line's stations: the halts between (Takimizu,
# Tamarai, Asaji, Bungo-Kiyokawa and those nearer Oita) are not stations of
# the game's line. The others meet at stations both call at: the 7:04 and
# the 6:43 at Namino, the 11:22 and the 11:01 at Namino, the 12:59 and the
# Odan 4 at Bungo-Ogi, the 13:46 and the Odan 3 at Mie-machi, the 17:31 and
# the 17:00 at Bungo-Ogi.
LOCAL_TRIPS = [
    ("普通 宮地7:04", [("宮地", "7:04"), ("波野", "7:20"), ("豊後荻", "7:34"), ("豊後竹田", "7:49")]),
    ("普通 宮地11:22", [("宮地", "11:22"), ("波野", "11:38"), ("豊後荻", "11:54"), ("豊後竹田", "12:09")]),
    ("普通 宮地12:59", [("宮地", "12:59"), ("波野", "13:14"), ("豊後荻", "13:28"), ("豊後竹田", "13:42")]),
    ("普通 宮地17:31", [("宮地", "17:31"), ("波野", "17:46"), ("豊後荻", "18:00"), ("豊後竹田", "18:15")]),
    ("普通 宮地20:01", [("宮地", "20:01"), ("波野", "20:17"), ("豊後荻", "20:30"), ("豊後竹田", "20:45")]),
    ("普通 豊後竹田6:43", [("豊後竹田", "6:43"), ("豊後荻", "7:02"), ("波野", "7:20"), ("宮地", "7:32")]),
    ("普通 豊後竹田11:01", [("豊後竹田", "11:01"), ("豊後荻", "11:20"), ("波野", "11:38"), ("宮地", "11:50")]),
    ("普通 大分13:46", [("大分", "13:46"), ("三重町", "14:32"), ("緒方", "14:46"), ("豊後竹田", "15:01"), ("豊後荻", "15:18"),
                    ("波野", "15:34"), ("宮地", "15:46")]),
    ("普通 三重町17:00", [("三重町", "17:00"), ("緒方", "17:13"), ("豊後竹田", "17:41"), ("豊後荻", "18:00"), ("波野", "18:18"),
                     ("宮地", "18:30")]),
    ("普通 豊後竹田20:59", [("豊後竹田", "20:59"), ("豊後荻", "21:18"), ("波野", "21:35"), ("宮地", "21:47")]),
]
REVERSAL = 150
SWITCHBACK = ("立野転向線", "立野折返線", "Tateno Switchback")
REVERSE_STOP = 30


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
    """The day's trips (`TRIPS`, `LOCAL_TRIPS`), sorted by when they set
    off, and their kinds (`2` an express, `1` a local train): each a list of station index and the
    second of the day it leaves (the last, arrives). Every trip calls at
    the dead end above Tateno (`SWITCHBACK`) between Tateno and Aso, to
    reverse: a train up the line leaves it the run from Tateno and
    `REVERSE_STOP` after it leaves Tateno; one down the line the run from
    Aso and `REVERSE_STOP` after it leaves Aso, so it is at Tateno, where
    the trains meet, as early as it can be and waits there for its time."""
    stations = line["stations"]
    index = {s["name"]: n for n, s in enumerate(stations)}
    chinese = {s[1]: s[2] for s in STATIONS}
    tateno, switchback, aso = index["立野"], index[SWITCHBACK[1]], index["阿蘇"]
    out = []
    for name, calls in TRIPS + LOCAL_TRIPS:
        trip = []
        for station, time in calls:
            hours, minutes = time.split(":")
            at, second = index[chinese[station]], int(hours) * 3600 + int(minutes) * 60
            if trip and {trip[-2], at} == {tateno, aso}:
                # From Tateno up, or from Aso down.
                km = abs(stations[switchback]["d"] - stations[trip[-2]]["d"])
                reverses = trip[-1] + run_seconds(km) + REVERSE_STOP
                onward = run_seconds(abs(stations[at]["d"] - stations[switchback]["d"]))
                if reverses + onward > second:
                    sys.exit(f"{name}: no time to reverse above Tateno")
                trip += [switchback, reverses]
            trip += [at, second]
        if switchback not in trip[::2] and tateno in trip[::2]:
            sys.exit(f"{name}: calls at Tateno but not at Aso")
        out.append((trip, "1" if name.startswith("普通") else "2"))
    out.sort(key=lambda pair: pair[0][1])
    return [trip for trip, _ in out], "".join(kind for _, kind in out)


# The loops where the limited expresses meet between the stations they
# call at, which they otherwise pass: every express (`kinds`
# `2`) that passes the stations of the line it does not list.
PASSED = ("瀬田", "波野")


NOTE = ("Stations and their Japanese names: " + fk.MLIT_CREDIT + ". Tracks, tunnels and viaducts: © OpenStreetMap "
        "contributors, ODbL 1.0. Chinese and English names and the colour: this project's. Times: the limited "
        "expresses of JR Kyushu's 2026-03-14 timetable, to the minute, as the owner's timetable study lists them "
        "(the ASO BOY! from JR Kyushu's page, the Kyushu Odan Limited Express from jr-group.jp checked against "
        "Yahoo! Transit's station boards); the local trains east of Miyaji from Yahoo! Transit's train pages "
        "(decision 1164).")


def times_of(line):
    trips, kinds = trips_of(line)
    return trips, {
        "system": SYSTEM.upper(), "estimated": False,
        "source_notes": "JR Kyushu's 2026-03-14 timetable, weekdays, its limited expresses only: the Kyushu Odan "
                        "Limited Express's three round trips (Kumamoto to Oita; the 5 runs on to Beppu and the 2 "
                        "comes from Beppu, off the line) and the ASO BOY!'s two (Kumamoto to Miyaji), the time each "
                        "leaves every station it calls at, as the owner's timetable study (2026-12-04) lists them: "
                        "the ASO BOY! from JR Kyushu's own page, the Kyushu Odan from jr-group.jp checked against "
                        "Yahoo! Transit's station boards. Decision 1164: and the five local round trips over the "
                        "Miyaji to Bungo-Taketa section (two of them from Oita and Mie-machi), from Yahoo! Transit's "
                        "train pages (2026-12-08), only their times at the line's stations; the other local trains "
                        "are not run.",
        "lines": {line["id"]: {"days": ["每日"] * 7, "holiday": "每日", "sets": {"每日": trips},
                               "kinds": {"每日": kinds}}},
    }


def _heading(a, b):
    k = math.cos(math.radians(a[1]))
    return math.atan2(b[1] - a[1], (b[0] - a[0]) * k)


def with_switchback(line):
    """`line` (from `fk.line_of`) with the stop in the dead end above
    Tateno (`SWITCHBACK`) after Tateno, where the way turns back the second
    time. Its way must turn back (`REVERSAL`) exactly twice: at Tateno's
    station and at that dead end. Returns the two turns' notes too."""
    shape = line["shape"]
    along = [0.0]
    for p, q in zip(shape, shape[1:]):
        along.append(along[-1] + fk.metres(p, q))
    turns = []
    for i in range(1, len(shape) - 1):
        turn = abs(math.degrees((_heading(shape[i], shape[i + 1]) - _heading(shape[i - 1], shape[i]) + math.pi) % (2 * math.pi) - math.pi))
        if turn >= REVERSAL:
            turns.append((i, turn))
    stations = list(line["stations"])
    tateno = next(n for n, s in enumerate(stations) if s["ja"] == "立野")
    at_tateno = [stations[tateno]["lon"], stations[tateno]["lat"]]
    if len(turns) != 2 or shape[turns[0][0]] != at_tateno:
        sys.exit(f"the way turns back at {[shape[i] for i, _ in turns]}, not at Tateno {at_tateno} and once above it")
    i = turns[1][0]
    ja, chinese, english = SWITCHBACK
    stations.insert(tateno + 1, {"code": f"{stations[tateno]['code']}S", "ja": ja, "name": chinese, "english": english,
                                 "lon": shape[i][0], "lat": shape[i][1], "d": round(along[i] / 1000, 4)})
    notes = [{"at": shape[j], "turnDegrees": round(turn, 1), "stop": stop}
             for (j, turn), stop in zip(turns, ("立野", chinese))]
    return dict(line, stations=stations), notes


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
    line, turns = with_switchback(fk.line_of(fk.LINES[0], n02, parts, graph, at, way_of))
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
        "task": "HOHI-LINE", "decision": 1144, "switchbackDecision": 1161, "staged": os.path.relpath(out, os.path.join(here, "..", "..")),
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
                 "endToEndSec": end_to_end, "trips": len(trips), "switchback": turns},
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith("json")},
    })
    print(f"{line['id']} {len(stations)} stations {km:.2f} km (fare {REAL_KM}) {len(line['shape'])} points; "
          f"tunnels {by_kind['tunnel']:.1f} km, viaducts {by_kind['bridge']:.1f} km; "
          f"{end_to_end // 60} min {end_to_end % 60} s end to end, {len(trips)} trips a day; {len(joins)} ends joined")
    for turn in turns:
        print(f"  the way turns back {turn['turnDegrees']}° at {turn['at']} ({turn['stop']})")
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
