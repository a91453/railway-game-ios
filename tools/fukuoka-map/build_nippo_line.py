#!/usr/bin/env python3
"""The Nippō Main Line (日豊本線), JR Kyushu's line from Kokura down the
east coast through Ōita to Miyazaki and its airport, as the game's
real-railway files (decision 1147, NIPPO-LINE): two lines of the
`jrkyushu` system beside the Relay Kamome (decision 1028) and the Hōhi
Line (decision 1144), read and laid out as the Hōhi Line is
(`build_hohi_line.py`):

- `NP`, Kokura to Ōita, double track as the real line mostly is (two
  short single stretches, Tateishi to Naka-Yamaga and Kitsuki to Hiji,
  laid double too: a line is one or the other in the game);
- `NS`, Ōita to Miyazaki Airport, single track as the real line is, on
  the Nichinan Line from Minami-Miyazaki to Tayoshi and the Miyazaki
  Airport Line beyond (the real limited expresses' way).

The day is first read from the limited expresses' tables:

    python3 -I tools/fukuoka-map/build_nippo_line.py trips sonic.html nichirin.html

(`https://jr-group.jp/sonic-timetable/` and `.../nichirin-timetable/`
saved as they are) into `nippo_trips.json`, then the line is built:

    python3 -I tools/fukuoka-map/build_nippo_line.py \\
        N02-25_Station.geojson kyushu.pbf tools/fukuoka-map/nippo-line

and merged into the map pack beside the Hōhi Line:

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge \\
        tools/fukuoka-map/nippo-line RailwayGameApp/Resources/MapPacks/fukuoka
    python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

Where each part comes from:

- **Stations and their Japanese names**: N02 (2025 edition, CC BY 4.0),
  九州旅客鉄道's stations the limited expresses call at (`NORTH`,
  `SOUTH`), and on `NS` the loops where two of them meet between those
  (`LOOPS`, the timetable study's table of the line's stations that can
  pass trains, railway-assets-private-2
  `duet-ultra-1129/results/HOHI-NIPPO-TIMETABLE-2026-12.md` §B3), each the
  middle of N02's platform line. The codes `NP01`… and `NS01`… are this
  project's.
- **Track, tunnels and viaducts**: OpenStreetMap (osmtoday.com's Kyushu
  extract, read whole): the `railway=rail` ways of the infrastructure
  relations of the Nippō, Nichinan and Miyazaki Airport Lines
  (`RELATIONS`), joined and walked as the Hōhi Line's are.
- **Chinese and English names**: this project's (N02's names in
  traditional characters, ケ as 之; JR Kyushu's romaji without macrons).
- **The colours**: this project's (`NORTH_COLOUR`, the Sonic's blue;
  `SOUTH_COLOUR`, the Nichirin's sun): OpenStreetMap's relations of the
  line carry none.
- **Times**: JR Kyushu publishes no open timetable. The day is every
  limited express of the 2026-03-14 timetable on the line, to the minute,
  as jr-group.jp's two tables list them (October 2026; the owner's
  timetable study checked them against Yahoo! Transit's station boards):
  the Sonic, the Nichirin, the Nichirin Seagaia and the Hyuga. The
  through trains (the Nichirin 3 and 16 and the Seagaia 5 and 14 from
  Kokura, the Sonic 41 and 12 to and from Saiki) are two trips each, one
  on each line, at Ōita. Only the times are taken, not the tables.
- **Gauge**: 1,067 mm, wired (20 kV 60 Hz) all the way.
"""
import collections
import html
import json
import math
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_fukuoka_rail as fk  # noqa: E402
import build_kyushu_shinkansen as ks  # noqa: E402
import build_relay_kamome as rk  # noqa: E402

SYSTEM = "jrkyushu"
OPERATOR = "九州旅客鉄道"
NORTH_ID, SOUTH_ID = "NP", "NS"
# OpenStreetMap's infrastructure relations (`route=railway`): the Nippō
# Main Line, the Nichinan Line (Minami-Miyazaki to Tayoshi) and the
# Miyazaki Airport Line (Tayoshi to the airport).
RELATIONS = {1867554, 1867645, 6106353}
NAMES = {"JR日豊本線", "日豊本線", "JR日豊線", "日豊線", "JR日南線", "日南線", "JR宮崎空港線", "宮崎空港線"}
NORTH_COLOUR, SOUTH_COLOUR = "#2E6DB4", "#D9381E"
HERE = os.path.dirname(os.path.abspath(__file__))
TRIPS_FILE = os.path.join(HERE, "nippo_trips.json")
# (N02's line, N02's name, the game's Chinese name, the English name,
# the name jr-group.jp's tables use).
NORTH = [
    ("日豊線", "小倉", "小倉", "Kokura", "小倉"), ("日豊線", "下曽根", "下曾根", "Shimosone", "下曽根"),
    ("日豊線", "朽網", "朽網", "Kusami", "朽網"), ("日豊線", "行橋", "行橋", "Yukuhashi", "行橋"),
    ("日豊線", "宇島", "宇島", "Unoshima", "宇島"), ("日豊線", "中津", "中津", "Nakatsu", "中津"),
    ("日豊線", "柳ヶ浦", "柳之浦", "Yanagigaura", "柳ケ浦"), ("日豊線", "宇佐", "宇佐", "Usa", "宇佐"),
    ("日豊線", "杵築", "杵築", "Kitsuki", "杵築"), ("日豊線", "亀川", "龜川", "Kamegawa", "亀川"),
    ("日豊線", "別府", "別府", "Beppu", "別府"), ("日豊線", "大分", "大分", "Oita", "大分"),
]
SOUTH = [
    ("日豊線", "大分", "大分", "Oita", "大分"), ("日豊線", "鶴崎", "鶴崎", "Tsurusaki", "鶴崎"),
    ("日豊線", "大在", "大在", "Ozai", "大在"), ("日豊線", "幸崎", "幸崎", "Kozaki", "幸崎"),
    ("日豊線", "臼杵", "臼杵", "Usuki", "臼杵"), ("日豊線", "津久見", "津久見", "Tsukumi", "津久見"),
    ("日豊線", "佐伯", "佐伯", "Saiki", "佐伯"), ("日豊線", "延岡", "延岡", "Nobeoka", "延岡"),
    ("日豊線", "南延岡", "南延岡", "Minami-Nobeoka", "南延岡"), ("日豊線", "門川", "門川", "Kadogawa", "門川"),
    ("日豊線", "日向市", "日向市", "Hyugashi", "日向市"), ("日豊線", "都農", "都農", "Tsuno", "都農"),
    ("日豊線", "高鍋", "高鍋", "Takanabe", "高鍋"), ("日豊線", "佐土原", "佐土原", "Sadowara", "佐土原"),
    ("日豊線", "宮崎神宮", "宮崎神宮", "Miyazaki-Jingu", "宮崎神宮"), ("日豊線", "宮崎", "宮崎", "Miyazaki", "宮崎"),
    ("日豊線", "南宮崎", "南宮崎", "Minami-Miyazaki", "南宮崎"), ("宮崎空港線", "宮崎空港", "宮崎機場", "Miyazaki Airport", "宮崎空港"),
]
# The stations between Ōita and Minami-Miyazaki the limited expresses
# pass where two trains can meet (the study's §B3: two tracks or more, or
# a loop the line's article names), in the line's order; and Tayoshi, on
# the Nichinan Line, where they can too. A meeting between two stations
# the trains call at is put at the one of these nearest it (`meetings`).
LOOPS = [
    ("日豊線", "高城", "高城", "Takajo"), ("日豊線", "佐志生", "佐志生", "Sashiu"), ("日豊線", "下ノ江", "下之江", "Shitanoe"),
    ("日豊線", "熊崎", "熊崎", "Kumasaki"), ("日豊線", "日代", "日代", "Hishiro"), ("日豊線", "浅海井", "淺海井", "Azamui"),
    ("日豊線", "狩生", "狩生", "Kariu"), ("日豊線", "海崎", "海崎", "Kaizaki"), ("日豊線", "上岡", "上岡", "Kamioka"),
    ("日豊線", "直見", "直見", "Naomi"), ("日豊線", "直川", "直川", "Naokawa"), ("日豊線", "重岡", "重岡", "Shigeoka"),
    ("日豊線", "宗太郎", "宗太郎", "Sotaro"), ("日豊線", "市棚", "市棚", "Ichitana"), ("日豊線", "北川", "北川", "Kitagawa"),
    ("日豊線", "日向長井", "日向長井", "Hyuga-Nagai"), ("日豊線", "北延岡", "北延岡", "Kita-Nobeoka"),
    ("日豊線", "土々呂", "土土呂", "Totoro"), ("日豊線", "南日向", "南日向", "Minami-Hyuga"),
    ("日豊線", "美々津", "美美津", "Mimitsu"), ("日豊線", "東都農", "東都農", "Higashi-Tsuno"),
    ("日豊線", "川南", "川南", "Kawaminami"), ("日豊線", "日向新富", "日向新富", "Hyuga-Shintomi"),
    ("日豊線", "日向住吉", "日向住吉", "Hyuga-Sumiyoshi"), ("宮崎空港線", "田吉", "田吉", "Tayoshi"),
]
EXTENT = fk.EXTENT
# The fare distances (営業キロ, JR Kyushu): Kokura to Ōita 132.9 km;
# Ōita to Minami-Miyazaki 209.6 km, on to Tayoshi 2.0 km and the airport
# 1.4 km (the study's §B3).
REAL_KM = {NORTH_ID: 132.9, SOUTH_ID: 213.0}
KM_TOLERANCE = 0.03
TRACK = {NORTH_ID: {"gaugeMm": 1067, "loadingGauge": "conventional", "electrification": "AC 20 kV 60 Hz overhead",
                    "maxSpeedKmh": 130, "singleTrack": False},
         SOUTH_ID: {"gaugeMm": 1067, "loadingGauge": "conventional", "electrification": "AC 20 kV 60 Hz overhead",
                    "maxSpeedKmh": 110, "singleTrack": True}}
DWELL = 60
# `run_seconds`: the line's top speed (m/s), how fast a 787 or 883 gains
# and loses it (m/s²), and the slack of the timetable, so that the
# segments' estimate (the game's, for a line without real times) is about
# the limited expresses' own: Kokura to Ōita an hour and twenty minutes,
# Ōita to Miyazaki some three hours and twenty.
SPEED = {NORTH_ID: (130 / 3.6, 0.5, 1.0), SOUTH_ID: (110 / 3.6, 0.5, 1.0)}
# Two trains the other way meet at a station where both stop (decision
# 1147): each leaves at most `APART` after the other, so each is in, a
# minute before it leaves (the game's runs reach each stop `DWELL` before
# they leave it), before the other leaves.
APART = 30
# How late a train that stops or waits to meet one may reach its next
# stop at the line's run times: the game's trains, a little quicker than
# `run_seconds`, make it up.
LATE_AT_MOST = 90

def run_seconds_of(line_id):
    top, rate, slack = SPEED[line_id]

    def run_seconds(km):
        d = km * 1000
        reach = top ** 2 / rate
        seconds = d / top + top / rate if d >= reach else 2 * math.sqrt(d / rate)
        return int(round(seconds * slack))
    return run_seconds


# ---------------------------------------------------------------- the day


def _tables(path):
    """jr-group.jp's timetable tables in the page at `path`: each a list of
    train names and its rows (station, cells)."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    out = []
    for table in re.findall(r'<table class="jr-timetable">(.*?)</table>', text, re.S):
        heads = [re.sub(r"<br\s*/?>|\s", "", h) for h in re.findall(r'<th scope="col">(.*?)</th>', table, re.S)][1:]
        rows = []
        for tr in re.findall(r"<tr[^>]*>(.*?)</tr>", table.split("<tbody>")[1], re.S):
            name = re.sub(r"<[^>]+>", "", re.search(r'<th scope="row">(.*?)</th>', tr, re.S).group(1)).strip()
            cells = [html.unescape(re.sub(r"<[^>]+>", "", c)).strip() for c in re.findall(r"<td[^>]*>(.*?)</td>", tr, re.S)]
            if len(cells) != len(heads):
                sys.exit(f"{path}: {name} has {len(cells)} cells for {len(heads)} trains")
            rows.append((html.unescape(name), cells))
        out.append((heads, rows))
    return out


def _calls(heads, rows, stations):
    """Each train's calls at `stations` (jr-group.jp's names), in its
    order: (station, "H:MM" it leaves, or arrives at its last). A time
    marked ♦ is a stop made only on some days, taken as passing; ↓ is
    passing and － not running there. A station with two rows (着, 発)
    gives its 発 unless the train ends there."""
    out = {}
    for column, train in enumerate(heads):
        calls = []
        for name, cells in rows:
            station = re.sub(r"（[着発]）$", "", name)
            cell = cells[column]
            if station not in stations or not re.fullmatch(r"\d\d:\d\d", cell):
                continue
            if calls and calls[-1][0] == station:
                calls[-1] = (station, calls[-1][1], cell)
            else:
                calls.append((station, cell, cell))
        if len(calls) > 1:
            out[train] = [(s, come if n == len(calls) - 1 else leave) for n, (s, come, leave) in enumerate(calls)]
    return out


def read_trips(sonic, nichirin):
    """`nippo_trips.json` from the two pages: the north line's trips from
    the Sonic's page (which has the Nichirin and Seagaia that run from
    Kokura), the south line's from the Nichirin's (which has the Sonic
    that runs on to Saiki and back)."""
    north = [s[4] for s in NORTH]
    south = [s[4] for s in SOUTH]
    lines = {}
    for line_id, page, names in ((NORTH_ID, sonic, north), (SOUTH_ID, nichirin, south)):
        trips = []
        for heads, rows in _tables(page):
            for train, calls in _calls(heads, rows, set(names)).items():
                order = [names.index(s) for s, _ in calls]
                if order != sorted(order) and order != sorted(order, reverse=True):
                    sys.exit(f"{train}: calls out of the line's order")
                trips.append({"train": train, "calls": calls})
        lines[line_id] = trips
    marked = sum(open(p, encoding="utf-8").read().count("&#x2666;") for p in (sonic, nichirin))
    fk.write(HERE, "nippo_trips.json", {
        "source": "jr-group.jp's tables of the Sonic (https://jr-group.jp/sonic-timetable/) and the Nichirin and "
                  "Hyuga (https://jr-group.jp/nichirin-timetable/), as of October 2026 (JR Kyushu's 2026-03-14 "
                  "timetable); only the minute each train leaves each station of the line it calls at (arrives, "
                  "at its last) is kept. Stops marked ♦ (made only on some days) are passed.",
        "temporaryStopsPassed": marked,
        "lines": lines,
    })
    print(f"{TRIPS_FILE}: " + ", ".join(f"{k} {len(v)} trips" for k, v in lines.items()))


def _seconds(text):
    hours, minutes = text.split(":")
    return int(hours) * 3600 + int(minutes) * 60


def stored_trips():
    with open(TRIPS_FILE, encoding="utf-8") as f:
        lines = json.load(f)["lines"]
    out = {}
    for line_id, trips in lines.items():
        out[line_id] = []
        for trip in trips:
            calls, last = [], 0
            for station, time in trip["calls"]:
                t = _seconds(time)
                while t < last:
                    t += 24 * 3600
                calls.append((station, t))
                last = t
            out[line_id].append((trip["train"], calls))
    return out


# ------------------------------------------------------------ the meetings


def _stops(calls):
    """`calls` (station, second it leaves; the last, arrives) as the game
    runs them: (station, arrive, leave). The game fits a train's run to
    reach each stop `DWELL` before it leaves (its first stop: that long
    before it leaves too; its last: it arrives there and stands)."""
    last = len(calls) - 1
    return [(s, t if n == last else t - DWELL, t + DWELL if n == last else t) for n, (s, t) in enumerate(calls)]


def _window(stops, km_of, km):
    """When a train on `stops` (station, arrive, leave) is at `km`: (arrive,
    leave) at a station it stops at there, the second it passes there
    between two stops (along the distance from leaving one to reaching the
    next, as the game's fitted runs go), or `None` off its run."""
    for s, come, leave in stops:
        if abs(km_of[s] - km) < 1e-6:
            return (come, leave)
    for (s0, _, t0), (s1, t1, _) in zip(stops, stops[1:]):
        d0, d1 = km_of[s0], km_of[s1]
        if min(d0, d1) < km < max(d0, d1):
            t = t0 + (t1 - t0) * (km - d0) / (d1 - d0)
            return (t, t)
    return None


def _forward(stops, km_of):
    return km_of[stops[-1][0]] > km_of[stops[0][0]]


def _crossing(a, b, km_of):
    """Where runs `a` and `b` (stops), the other way, cross: (second, km),
    or `None` where they do not."""
    def km_at(stops, t):
        points = []
        for s, come, leave in stops:
            points += [(km_of[s], come), (km_of[s], leave)]
        for (d0, t0), (d1, t1) in zip(points, points[1:]):
            if t0 <= t <= t1:
                return d0 + (d1 - d0) * (t - t0) / max(1, t1 - t0)
        return None
    start, end = max(a[0][1], b[0][1]), min(a[-1][2], b[-1][2])
    sign = 1 if _forward(a, km_of) else -1
    before = None
    for t in range(int(start), int(end) + 1, 5):
        da, db = km_at(a, t), km_at(b, t)
        if da is None or db is None:
            continue
        gap = (da - db) * sign
        if before is not None and before < 0 <= gap:
            return t, (da + db) / 2
        before = gap
    return None


def _at(calls, station):
    """When a train on `calls` (station, second it leaves; the last,
    arrives) is in at `station` and when it leaves, and whether that is
    fixed (its first or last stop): `None` where it does not stop."""
    names = [x[0] for x in calls]
    if station not in names:
        return None
    n = names.index(station)
    t = calls[n][1]
    if n == len(calls) - 1:
        return t, math.inf, True
    return t - DWELL, t, n == 0


def _met(a, b):
    """Whether `a` and `b` (calls: station, second it leaves) meet at a
    station where both stop, each in, a minute before it leaves (the game
    fits a train's run to reach each stop `DWELL` before it leaves it),
    `DWELL - APART` at least before the other leaves. A train that leaves
    a stop to pass a station where the other is to stand while that one is
    still on its way there waits for it to come out of the track between;
    one that leaves its stop before the other is in meets it between the
    stations; the game's trains, off the timetable, met so in a deadlock
    (decision 1147)."""
    for station, _ in a:
        x, y = _at(a, station), _at(b, station)
        if x and y and x[0] + DWELL - APART <= y[1] and y[0] + DWELL - APART <= x[1]:
            return True
    return False


def meetings(trips, km_of, express, run, rounds=8):
    """`trips` with the stops that let each two trains the other way meet
    on the single track (`_met`): at a station of the line near where they
    cross (`km_of`, every station with a loop: the stations the trains
    call at, `express`, and the loops between), one that passes it stops
    there, and the one in first stands until the other is in, as long as
    each can still reach its next stop in time at the line's run times
    (`run`, `LATE_AT_MOST` late at most). A loop is only called at by
    trains that stop there to meet. Again until each two meet. Returns
    the trips and notes of each stop and wait."""
    trips = [(name, list(calls)) for name, calls in trips]
    notes = []

    def changed(calls, station, d, leave):
        """`calls` with the stop at `station` (km `d`) leaving at `leave`,
        or `None` where the train cannot reach it or its next in time."""
        forward = km_of[calls[-1][0]] > km_of[calls[0][0]]
        ahead = [x for x in calls if (km_of[x[0]] > d) == forward and x[0] != station]
        behind = [x for x in calls if (km_of[x[0]] > d) != forward and x[0] != station]
        if not ahead or not behind:
            return None
        if leave - DWELL + LATE_AT_MOST < behind[-1][1] + run(abs(km_of[behind[-1][0]] - d)):
            return None
        if ahead[0][1] + LATE_AT_MOST - leave < run(abs(km_of[ahead[0][0]] - d)) + (DWELL if len(ahead) > 1 else 0):
            return None
        return behind + [(station, leave)] + ahead

    for _ in range(rounds):
        added = 0
        for i in range(len(trips)):
            for j in range(i + 1, len(trips)):
                a, b = _stops(trips[i][1]), _stops(trips[j][1])
                if _forward(a, km_of) == _forward(b, km_of):
                    continue
                crossing = _crossing(a, b, km_of)
                if crossing is None or _met(trips[i][1], trips[j][1]):
                    continue
                t, km = crossing
                for station, d in sorted(km_of.items(), key=lambda kv: abs(kv[1] - km)):
                    wa, wb = _window(a, km_of, d), _window(b, km_of, d)
                    if wa is None or wb is None:
                        continue
                    # Each in and out as it would be, a station it passes
                    # stopped at as soon as it can be there; then the one
                    # in first waits for the other.
                    at = {}
                    for k in (i, j):
                        x = _at(trips[k][1], station)
                        if x:
                            at[k] = list(x)
                            continue
                        calls = trips[k][1]
                        forward = km_of[calls[-1][0]] > km_of[calls[0][0]]
                        behind = [c for c in calls if (km_of[c[0]] > d) != forward]
                        come = behind[-1][1] + run(abs(km_of[behind[-1][0]] - d)) if behind else calls[0][1]
                        at[k] = [come, come + DWELL, False]
                    ok = True
                    for _ in range(2):
                        for k, o in ((i, j), (j, i)):
                            need = int(math.ceil(at[o][0] + DWELL - APART))
                            if at[k][1] < need:
                                if at[k][2]:
                                    ok = False
                                at[k][1], at[k][0] = need, need - DWELL
                    if not ok:
                        continue
                    new = {}
                    for k in (i, j):
                        stops_there = _at(trips[k][1], station)
                        if stops_there is None or stops_there[1] != at[k][1]:
                            new[k] = changed(trips[k][1], station, d, at[k][1])
                    if any(v is None for v in new.values()):
                        continue
                    for k, calls in new.items():
                        was = _at(trips[k][1], station)
                        trips[k] = (trips[k][0], calls)
                        notes.append({"waits": trips[k][0], "for": trips[j if k == i else i][0], "at": station,
                                      "minutes": round((at[k][1] - (was[0] if was else at[k][1] - DWELL)) / 60, 1),
                                      "loop": station not in express, "longer": was is not None})
                    added += 1
                    break
                else:
                    print("  no station where they can meet:", trips[i][0], trips[j][0], round(km, 1))
        if not added:
            break
    # A train that stops at one station for two keeps its longest.
    merged = {}
    for note in notes:
        key = (note["waits"], note["at"])
        if key not in merged or merged[key]["minutes"] < note["minutes"]:
            merged[key] = note
    return trips, list(merged.values())


def late(trips, km_of, run):
    """The calls each trip cannot reach in time at the line's own run
    times (`run`, seconds a km apart): (trip, from, to, short by seconds)."""
    out = []
    for name, calls in trips:
        for (s0, t0), (s1, t1) in zip(calls, calls[1:]):
            need = run(abs(km_of[s1] - km_of[s0])) + (DWELL if (s1, t1) != calls[-1] else 0)
            if t1 - t0 < need:
                out.append((name, s0, s1, need - (t1 - t0)))
    return out


# ------------------------------------------------------------- the build


def n02_stations(path, specs):
    wanted = {(s[0], s[1]) for s in specs}
    with open(path, encoding="utf-8") as f:
        features = json.load(f)["features"]
    found = {}
    for feature in features:
        p = feature["properties"]
        if p["N02_004"] != OPERATOR or (p["N02_003"], p["N02_005"]) not in wanted:
            continue
        found[p["N02_005"]] = rk.middle_of(feature["geometry"]["coordinates"])
    missing = {s[1] for s in specs} - set(found)
    if missing:
        sys.exit(f"N02 has no {sorted(missing)}")
    return found


def _parts(extract):
    import osmium

    class Members(osmium.SimpleHandler):
        def __init__(self):
            super().__init__()
            self.ways = set()

        def relation(self, r):
            if r.id in RELATIONS:
                self.ways |= {m.ref for m in r.members if m.type == "w"}

    class Parts(osmium.SimpleHandler):
        def __init__(self, members):
            super().__init__()
            self.members = members
            self.ways, self.named, self.colours = {}, [], {}
            self.newest = ""

        def way(self, w):
            tags = dict(w.tags)
            if w.id not in self.members and not (tags.get("name") in NAMES and tags.get("gauge") == "1067"):
                return
            if tags.get("railway") != "rail" or tags.get("service") in rk.SKIPPED_SERVICE:
                return
            self.ways[w.id] = {"tags": tags, "nodes": [(n.ref, n.lon, n.lat) for n in w.nodes]}
            self.newest = max(self.newest, w.timestamp.strftime("%Y-%m-%dT%H:%M:%SZ"))

        def node(self, n):
            tags = dict(n.tags)
            if "name" in tags and (tags.get("railway") in ("station", "stop") or tags.get("public_transport") in ("station", "stop_position")):
                self.named.append({"name": tags["name"], "en": tags.get("name:en"), "at": (n.location.lon, n.location.lat)})

    members = Members()
    members.apply_file(extract, filters=[osmium.filter.KeyFilter("type")])
    parts = Parts(members.ways)
    parts.apply_file(extract, locations=True, filters=[osmium.filter.KeyFilter("railway")])
    return parts


def set_up(line_id, specs, chinese, english, colour):
    fk.SYSTEM, fk.OPERATOR, fk.EXTENT = SYSTEM, OPERATOR, EXTENT
    fk.LINES = [(line_id, None, chinese, english, None, colour)]
    fk.STATIONS = {line_id: [s[1:4] for s in specs]}
    fk.DWELL, fk.run_seconds = DWELL, run_seconds_of(line_id)


NAMES_OF = {NORTH_ID: ("日豐本線（小倉—大分）", "Nippo Line (Kokura–Oita)", "日豊本線（小倉〜大分）", NORTH_COLOUR),
            SOUTH_ID: ("日豐本線（大分—宮崎機場）", "Nippo Line (Oita–Miyazaki Airport)", "日豊本線（大分〜宮崎空港）", SOUTH_COLOUR)}


def built(line_id, specs, points, parts, graph, at, way_of):
    chinese, english, _, colour = NAMES_OF[line_id]
    set_up(line_id, specs, chinese, english, colour)
    return fk.line_of(fk.LINES[0], {line_id: {s[1]: points[s[1]] for s in specs}}, parts, graph, at, way_of)


def day_of(line, trips, jr_name):
    """The line's trips as the game's times: each a list of station index
    and the second it leaves (the last, arrives)."""
    index = {s["name"]: n for n, s in enumerate(line["stations"])}
    chinese = {v: k for k, v in jr_name.items()}
    out = []
    for _, calls in trips:
        trip = []
        for station, t in calls:
            trip += [index[chinese.get(station, station)], t]
        out.append(trip)
    return sorted(out, key=lambda trip: (trip[1], trip[0]))


NOTE = ("Stations and their Japanese names: " + fk.MLIT_CREDIT + ". Tracks, tunnels and viaducts: © OpenStreetMap "
        "contributors, ODbL 1.0. Chinese and English names and the colours: this project's. Times: the limited "
        "expresses of JR Kyushu's 2026-03-14 timetable, to the minute, as jr-group.jp's tables list them (checked "
        "against Yahoo! Transit's station boards by the owner's timetable study); the line's local trains are not run.")
TIMES_NOTE = ("JR Kyushu's 2026-03-14 timetable, weekdays, its limited expresses only: Kokura to Oita the Sonic "
              "(32 each way, two of them only from or to Nakatsu) and the Nichirin and Nichirin Seagaia that run from "
              "Kokura; Oita to Miyazaki Airport the Nichirin, the Nichirin Seagaia, the Hyuga (Nobeoka to Miyazaki "
              "Airport) and the Sonic that runs on to Saiki and back. A train through Oita is two trips, one on each "
              "line. The time each leaves every station it calls at, as jr-group.jp's tables (October 2026) list "
              "them; on the single track south of Oita the train the timetable brings first to a loop where two meet "
              "between their stations waits there (this project's, from their times). The line's local trains are "
              "not run.")


def main(n02_path, extract, out):
    os.makedirs(out, exist_ok=True)
    every = NORTH + SOUTH[1:] + [s + (s[1],) for s in LOOPS]
    points = n02_stations(n02_path, every)
    parts = _parts(extract)
    graph, at, way_of = fk.track(parts)
    joins = rk.joined(graph, at, way_of)
    day = stored_trips()

    north = built(NORTH_ID, NORTH, points, parts, graph, at, way_of)
    # The south line with every loop, to measure where trains meet; only
    # the loops where one waits are kept.
    southern = built(SOUTH_ID, _in_order(SOUTH, LOOPS, points), points, parts, graph, at, way_of)
    km_all = {s["name"]: s["d"] for s in southern["stations"]}
    express = {s[2] for s in SOUTH}
    south_trips = [(name, [(_chinese(SOUTH, s), t) for s, t in calls]) for name, calls in day[SOUTH_ID]]
    south_trips, notes = meetings(south_trips, km_all, express, run_seconds_of(SOUTH_ID))
    used = sorted({n["at"] for n in notes if n["loop"]}, key=lambda n: km_all[n])
    kept = [s for s in southern["stations"] if s["name"] in express or s["name"] in used]
    for n, s in enumerate(kept):
        s["code"] = f"{SOUTH_ID}{n + 1:02d}"
    south = dict(southern, stations=kept)
    north_trips = [(name, [(_chinese(NORTH, s), t) for s, t in calls]) for name, calls in day[NORTH_ID]]
    for line_id, trips, line in ((NORTH_ID, north_trips, north), (SOUTH_ID, south_trips, south)):
        for problem in late(trips, {s["name"]: s["d"] for s in line["stations"]}, run_seconds_of(line_id)):
            print("  late at the line's run times:", line_id, *problem)

    lines = [(north, north_trips, NORTH), (south, south_trips, SOUTH)]
    for line, _, _ in lines:
        km = line["stations"][-1]["d"]
        if abs(km - REAL_KM[line["id"]]) > REAL_KM[line["id"]] * KM_TOLERANCE:
            sys.exit(f"{line['id']} measures {km:.2f} km, the fare distance is {REAL_KM[line['id']]} km")

    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": os.path.basename(extract),
           "newestTrackEdit": parts.newest, "method": "tools/fukuoka-map/build_nippo_line.py"}
    fk.write(out, f"{SYSTEM}.json", {
        "system": SYSTEM.upper(), "source_notes": NOTE,
        "lines": [{
            "id": line["id"], "name": line["chinese"], "color": line["colour"],
            "peakHeadwaySec": 1800 if line["id"] == NORTH_ID else 3600, "offpeakHeadwaySec": 3600 if line["id"] == NORTH_ID else 7200,
            "headway_estimated": True, **TRACK[line["id"]],
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in line["stations"]],
            "shape": [[y, x] for x, y in line["shape"]],
            "segs": [{"run": run_seconds_of(line["id"])(b["d"] - a["d"])} for a, b in zip(line["stations"], line["stations"][1:])],
            "dwellSec": [DWELL] * len(line["stations"]),
        } for line, _, _ in lines],
    })
    times = {"system": SYSTEM.upper(), "estimated": False, "source_notes": TIMES_NOTE, "lines": {}}
    for line, trips, _ in lines:
        sets = day_of(line, trips, {})
        times["lines"][line["id"]] = {"days": ["每日"] * 7, "holiday": "每日", "sets": {"每日": sets},
                                      "kinds": {"每日": "2" * len(sets)}}
    fk.write(out, f"{SYSTEM}_times.json", times)
    fk.write(out, "track_lines.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "id": line["id"], "lineKey": f"{SYSTEM}|{line['id']}",
                                     "name": line["chinese"], "color": line["colour"], "sortKey": n, "kind": "track"},
                      "geometry": {"type": "LineString", "coordinates": line["shape"]}} for n, (line, _, _) in enumerate(lines)],
    })
    fk.write(out, "track_stations.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "lineId": line["id"], "lineKey": f"{SYSTEM}|{line['id']}",
                                     "name": s["name"], "code": s["code"], "color": line["colour"]},
                      "geometry": {"type": "Point", "coordinates": [s["lon"], s["lat"]]}}
                     for line, _, _ in lines for s in line["stations"]],
    })
    names = {}
    for line, _, _ in lines:
        for s in line["stations"]:
            names[s["name"]] = {"en": s["english"], "ja": s["ja"].replace("柳ヶ浦", "柳ケ浦")}
    fk.write(out, "station_names.json", {
        "source": NOTE,
        "systems": {SYSTEM: dict(sorted(names.items()))},
        "routes": {SYSTEM: {line["chinese"]: {"en": line["english"], "ja": NAMES_OF[line["id"]][2]} for line, _, _ in lines}},
    })
    fk.write(out, "rail_structures.json", {
        "_readme": "Where the lines of track_lines.geojson are on viaducts and bridges (bridge) or in tunnels (tunnel), "
                   "one OpenStreetMap way each; the rest is on the ground (embankments and cuttings). Made by "
                   "tools/fukuoka-map/build_nippo_line.py.",
        "source": {"openStreetMap": osm},
        "structures": [dict(s, line=line["id"]) for line, _, _ in lines for s in line["structures"]],
    })

    summary = {}
    for line, trips, _ in lines:
        by_kind = collections.Counter()
        for s in line["structures"]:
            by_kind[s["kind"]] += ks.length(s["points"]) / 1000
        km = line["stations"][-1]["d"]
        summary[line["id"]] = {"stations": len(line["stations"]), "km": km, "realKm": REAL_KM[line["id"]],
                               "tunnelKm": round(by_kind["tunnel"], 2), "viaductKm": round(by_kind["bridge"], 2),
                               "groundKm": round(km - by_kind["tunnel"] - by_kind["bridge"], 2), "trips": len(trips)}
        print(f"{line['id']} {len(line['stations'])} stations {km:.2f} km (fare {REAL_KM[line['id']]}) "
              f"{len(line['shape'])} points; tunnels {by_kind['tunnel']:.1f} km, viaducts {by_kind['bridge']:.1f} km; "
              f"{len(trips)} trips a day")
        run = run_seconds_of(line["id"])
        for a, b in zip(line["stations"], line["stations"][1:]):
            print(f"  {a['ja']} → {b['ja']}: {b['d'] - a['d']:6.2f} km, {run(b['d'] - a['d'])} s")
    print(f"{len(joins)} ends joined; loops where a train waits: {', '.join(used)}")
    for note in notes:
        print(f"  {note['waits']} waits {note['minutes']} min at {note['at']} for {note['for']}")
    fk.write(HERE, "nippo_line_sources.json", {
        "task": "NIPPO-LINE", "decision": 1147, "staged": os.path.relpath(out, os.path.join(HERE, "..", "..")),
        "inputs": {
            os.path.basename(n02_path): {
                "sha256": fk.sha256(n02_path), "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip "
                "(UTF-8/N02-25_Station.geojson)", "licence": "CC BY 4.0, " + fk.MLIT_CREDIT},
            os.path.basename(extract): {
                "sha256": fk.sha256(extract), "from": "https://osmtoday.com/asia/japan/kyushu.pbf (whole, not cut)",
                "newestTrackEdit": parts.newest, "licence": "ODbL 1.0, © OpenStreetMap contributors"},
            "nippo_trips.json": {"sha256": fk.sha256(TRIPS_FILE), "from": "jr-group.jp's Sonic and Nichirin tables"},
        },
        "osmRelations": sorted(RELATIONS),
        "lines": summary,
        "loopsWhereTrainsWait": used,
        "waits": notes,
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith("json")},
    })


def _chinese(specs, jr):
    return next(s[2] for s in specs if s[4] == jr)


def _in_order(express, loops, points):
    """The south line's express stations and loops, in the line's order
    (south from Ōita, by their place along it: the study's §B3 lists them
    in that order, so each loop goes after the last station before it)."""
    order = ["大分", "高城", "鶴崎", "大在", "幸崎", "佐志生", "下ノ江", "熊崎", "臼杵", "津久見", "日代", "浅海井", "狩生",
             "海崎", "佐伯", "上岡", "直見", "直川", "重岡", "宗太郎", "市棚", "北川", "日向長井", "北延岡", "延岡", "南延岡",
             "土々呂", "門川", "日向市", "南日向", "美々津", "東都農", "都農", "川南", "高鍋", "日向新富", "佐土原",
             "日向住吉", "宮崎神宮", "宮崎", "南宮崎", "田吉", "宮崎空港"]
    by_name = {s[1]: s for s in express} | {s[1]: s + (s[1],) for s in loops}
    if set(order) != set(by_name):
        sys.exit(f"south order: {sorted(set(order) ^ set(by_name))}")
    return [by_name[n] for n in order]


if __name__ == "__main__":
    if sys.argv[1:2] == ["trips"]:
        read_trips(*sys.argv[2:])
    else:
        main(*sys.argv[1:])
