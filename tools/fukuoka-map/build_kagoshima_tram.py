#!/usr/bin/env python3
"""The Kagoshima City Tram (鹿児島市電, 鹿児島市交通局), Routes 1 and 2, as
the game's real-railway files (decision 1119, KAGOSHIMA-TRAM): street trams
on 1,435 mm track, a system of their own (`kagoshimatram`) on Japan's map,
read and laid out as the Nagasaki Electric Tramway's are
(`build_nagasaki_tram.py`, decision 1102), but to the operator's own
timetable.

    python3 -I tools/fukuoka-map/build_kagoshima_tram.py fetch /tmp/kgs
    python3 -I tools/fukuoka-map/build_kagoshima_tram.py \\
        kyushu.pbf /tmp/kgs tools/fukuoka-map/kagoshima-tram

and merged into the map pack beside the other systems':

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge \\
        tools/fukuoka-map/kagoshima-tram RailwayGameApp/Resources/MapPacks/fukuoka
    python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

When only the timetable changes (fetched again), the day's trips are read
again without OpenStreetMap:

    python3 -I tools/fukuoka-map/build_kagoshima_tram.py times /tmp/kgs tools/fukuoka-map/kagoshima-tram

Where each part comes from:

- **Routes, their stops in order, the stops' numbers and English names,
  the routes' colours**: the operator's route map (電車路線・系統図,
  2026-08, `ROUTE_MAP`): Route 1 (I) Kagoshima-ekimae to Taniyama by
  Korimoto, Route 2 (N) Kagoshima-ekimae to Korimoto by
  Kagoshima-chuo-ekimae.
- **The day's trams**: the operator's timetable at each stop (路線・運賃・
  時刻表検索, `TIMETABLE`, weekdays, Saturdays and Sundays with public
  holidays), each tram followed stop to stop (`chained`). A stop's table
  gives departures only, so a tram's arrival at the end of its route is
  its last departure plus the minutes the other way take over that leg.
  The through and depot trams between Taniyama and Route 2 by the link
  from Korimoto (Minamigawa) to Nakagori (rosen 1860/1861, some 20 a
  weekday) are not laid: the game has no track there (decision 1119 §2).
- **Where each stop is, its Japanese name**: OpenStreetMap's
  `railway=tram_stop` nodes by their `ref` (the operator's stop numbers,
  `I01;N01` where both routes stop), the middle of each stop's nodes.
- **Track**: OpenStreetMap (osmtoday.com's Kyushu extract, read whole):
  the `railway=tram` ways of Kagoshima (`BOX`), the stops snapped to them.
- **Chinese names**: this project's (the Japanese in traditional
  characters, 駅前 → 站前).
- **Gauge**: 1,435 mm, 600 V DC overhead wire, 40 km/h at most, written on
  the lines as a record.
"""
import html
import json
import math
import os
import re
import statistics
import subprocess
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_fukuoka_rail as fk  # noqa: E402
import build_kyushu_shinkansen as ks  # noqa: E402
import build_nagasaki_tram as nt  # noqa: E402

SYSTEM = "kagoshimatram"
OPERATOR = "鹿児島市交通局"
# Kagoshima's tram ways: the city, not Kumamoto's or Nagasaki's trams.
BOX = {"north": 31.61, "south": 31.52, "west": 130.51, "east": 130.57}
ROUTE_MAP = "https://www.kotsu-city-kagoshima.jp/wp/wp-content/uploads/2026/08/0bfe6934a57be48b03c0f86880ed5312.pdf"
TIMETABLE = "https://www.kotsu-city-kagoshima.jp/wp/timesearch/"
# The operator's stops by number: Japanese name (its timetable's, without
# a sponsor's name in brackets), Chinese name, English name (the route
# map's).
STOPS = {
    "I01": ("鹿児島駅前", "鹿兒島站前", "Kagoshima-ekimae"),
    "I02": ("桜島桟橋通", "櫻島棧橋通", "Sakurajima-sanbashidori"),
    "I03": ("水族館口", "水族館口", "Suizokukanguchi"),
    "I04": ("市役所前", "市役所前", "Shiyakusho-mae"),
    "I05": ("朝日通", "朝日通", "Asahidori"),
    "I06": ("いづろ通", "いづろ通", "Izurodori"),
    "I07": ("天文館通", "天文館通", "Tenmonkandori"),
    "I08": ("高見馬場", "高見馬場", "Takamibaba"),
    "I09": ("甲東中学校前", "甲東中學校前", "Koto chugakko-mae"),
    "I10": ("新屋敷", "新屋敷", "Shinyashiki"),
    "I11": ("武之橋", "武之橋", "Takenohashi"),
    "I12": ("二中通", "二中通", "Nichudori"),
    "I13": ("荒田八幡", "荒田八幡", "Arata hachiman"),
    "I14": ("騎射場", "騎射場", "Kishaba"),
    "I15": ("鴨池", "鴨池", "Kamoike"),
    "I16": ("郡元", "郡元", "Korimoto"),
    "I17": ("郡元(南側)", "郡元南側", "Korimoto (Minamigawa)"),
    "I18": ("涙橋", "淚橋", "Namidabashi"),
    "I19": ("南鹿児島駅前", "南鹿兒島站前", "Minami-Kagoshima-ekimae"),
    "I20": ("二軒茶屋", "二軒茶屋", "Nikenjaya"),
    "I21": ("宇宿一丁目", "宇宿一丁目", "Usuki 1-chome"),
    "I22": ("脇田", "脇田", "Wakita"),
    "I23": ("笹貫", "笹貫", "Sasanuki"),
    "I24": ("上塩屋", "上鹽屋", "Kamishioya"),
    "I25": ("谷山", "谷山", "Taniyama"),
    "N08": ("高見馬場", "高見馬場", "Takamibaba"),
    "N09": ("加治屋町", "加治屋町", "Kajiya-cho"),
    "N10": ("高見橋", "高見橋", "Takamibashi"),
    "N11": ("鹿児島中央駅前", "鹿兒島中央站前", "Kagoshima-chuo-ekimae"),
    "N12": ("都通", "都通", "Miyakodori"),
    "N13": ("中洲通", "中洲通", "Nakasudori"),
    "N14": ("市立病院前", "市立病院前", "Shiritsu byoin-mae"),
    "N15": ("神田(交通局前)", "神田（交通局前）", "Shinden (Kotsukyoku-mae)"),
    "N16": ("唐湊", "唐湊", "Toso"),
    "N17": ("工学部前", "工學部前", "Kogakubu-mae"),
    "N18": ("純心学園前", "純心學園前", "Junshingakuen-mae"),
    "N19": ("中郡", "中郡", "Nakagori"),
}
SHARED = ["I01", "I02", "I03", "I04", "I05", "I06", "I07"]
# Line id, Chinese name, English name, colour (the operator's route map),
# its stops by number in the line's order, the timetable's route
# (`rosenId`, out and back) and its stops' names there.
LINES = [
    ("1", "鹿兒島市電1系統", "Kagoshima City Tram Route 1", "#0888C4",
     SHARED + ["I08", "I09", "I10", "I11", "I12", "I13", "I14", "I15", "I16", "I17", "I18", "I19", "I20", "I21",
               "I22", "I23", "I24", "I25"],
     "1820,1821"),
    ("2", "鹿兒島市電2系統", "Kagoshima City Tram Route 2", "#E04C2A",
     SHARED + ["N08", "N09", "N10", "N11", "N12", "N13", "N14", "N15", "N16", "N17", "N18", "N19", "I16"],
     "1840,1841"),
]
JAPANESE_LINES = {"1": "1系統", "2": "2系統"}
EXTENT = ks.EXTENT
TRACK = {"gaugeMm": 1435, "loadingGauge": "tram", "electrification": "DC 600 V overhead", "maxSpeedKmh": 40}
# The timetable's three days: Sunday first, as the game's `days` are.
DAY_SETS = ["平日", "土曜", "日祝"]
DAYS = ["日祝", "平日", "平日", "平日", "平日", "平日", "土曜"]
HOLIDAY = "日祝"
DWELL = 20
# The route map's table of minutes (電車路線・系統図, its foot): the stops it
# times each route between, where a tram keeps the operator's minute; and
# Shinden, the depot's stop, where trams out of the depot start.
TIMING = {"1": {"I01", "I04", "I07", "I08", "I16", "I22", "I25"},
          "2": {"I01", "I04", "I07", "I08", "N11", "N14", "N15", "I16"}}
# What starting and stopping add to a leg, as metres of running (a tram at
# 40 km/h with the metro's acceleration and braking loses some 20 seconds).
START = 200
# Decision 1119: Route 2's track ends this far short of its drawn end,
# its Kōrimoto stop there, on the Tōso Line some 155 m west of Route 1's
# track: the drawn line turns north-east onto Route 1's track at the stop
# (I16, Route 1's), and laid on its own it crossed Route 1's on the flat,
# which a line laid on its own cannot do (as Nagasaki's Route 5, decision
# 1102 §2). Ended 40 m from it, the shared end was moved beside Route 1's
# track (`sharedEnds`, within 60 m) and crossed it there; ended 80 m
# from it, its track running on past the end (120 m, the street tram's
# loops and 60 m, `RealBranchLine.runsOnOnlyPastItsLoops`) still reached
# it. From 200 m back the run-on stays 30 m clear. The two Kōrimoto stops
# keep one name and are one station, as Nagasaki's two Shiyakusho stops
# are.
END_BACK = {"2": 200}
# The shortest leg a tram takes, in seconds (`read_timetable`).
SHORTEST = 30
# The stops between a route's ends where a tram may end its trip
# (`read_timetable`): Route 2's beside the depot at Shinden. A tram the
# tables lose short of an end (four a weekday on Route 2 leave Kajiyachō
# north and are not in Takamibaba's table) goes on to the next of these or
# the end, over each leg's minutes: the game has no crossover to turn it
# on the street, and it stood on the line, every tram behind it held.
ENDS_BETWEEN = {"2": {"N15"}}
# A stop where the tables start trams out of the depot, and the stop on
# from it where the game starts them (`read_timetable`): the game's depot
# joins Route 2 between Nakasu-dōri and Shiritsu-byōin-mae (decision 1119
# §3), so a tram out of it heading north reached Shiritsu-byōin-mae only
# by turning back on the street, in the way of the trams running there;
# the morning's 14 weekday trips the tables start there begin at
# Nakasu-dōri, where it comes out.
STARTS_PAST = {"2": {"N14": "N13"}}
PEAK = (7 * 3600, 9 * 3600)
DAY = (10 * 3600, 16 * 3600)
STEP = 5
CHOICE = 6


def cached(cache, route, n):
    return os.path.join(cache, f"tt_{route.split(',')[0]}_{n:02d}.html")


def stop_names(cache, route):
    """The timetable's stops of `route`, in order, from its list page."""
    with open(os.path.join(cache, f"list_{route.split(',')[0]}.html"), encoding="utf-8") as f:
        page = f.read()
    return [html.unescape(m.group(1)).strip() for m in re.finditer(r'<a[^>]+href="time_table[^"]+"[^>]*>(.*?)</a>', page, re.S)]


def fetch(cache):
    """The operator's timetable pages of both routes into `cache`, one
    page a stop, half a second apart."""
    os.makedirs(cache, exist_ok=True)
    for _, _, _, _, _, route in LINES:
        listing = os.path.join(cache, f"list_{route.split(',')[0]}.html")
        subprocess.run(["curl", "-sSfL", "-o", listing, f"{TIMETABLE}bus_list.php?rosenId={route}&syubetuId=1"], check=True)
        for n, name in enumerate(stop_names(cache, route)):
            url = f"{TIMETABLE}time_table.php?rosenId={route}&name={urllib.parse.quote(name)}&syubetuId=1"
            subprocess.run(["curl", "-sSfL", "-o", cached(cache, route, n), url], check=True)
            time.sleep(0.5)
    print(f"fetched into {cache}")


def departures(path):
    """[column][seconds of the day]: the six columns of a stop's table
    (out on weekdays, Saturdays, Sundays; back on the same), sorted."""
    with open(path, encoding="utf-8") as f:
        page = re.sub(r"<(script|style).*?</\1>", "", f.read(), flags=re.S)
    columns = [[] for _ in range(6)]
    for row in re.findall(r"<tr[^>]*>(.*?)</tr>", page, re.S):
        cells = [re.sub(r"\s+", " ", html.unescape(re.sub("<[^>]+>", " ", c))).strip()
                 for c in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.S)]
        if len(cells) != 6 or not re.match(r"(\d\d:\d\d|--:--)", cells[0]):
            continue
        for c, cell in enumerate(cells):
            m = re.match(r"(\d\d):(\d\d)", cell)
            if m:
                columns[c].append(int(m[1]) * 3600 + int(m[2]) * 60)
    return [sorted(c) for c in columns]


def chained(stops):
    """The trams of one way and day: `stops` the departures at each stop in
    the way's order; each tram a list of (stop, second). A departure is
    the tram before it at the stop before, when it left as long before as
    that leg takes (the leg's median, 2 minutes less to 3 more; trams do not
    pass each other), or else a tram starting there."""
    trams, running = [], []
    for i, times in enumerate(stops):
        if not running:
            running = [[(i, t)] for t in times]
            trams += running
            continue
        before = sorted(tram[-1][1] for tram in running)
        gaps = [t - max(b for b in before if b <= t) for t in times if before[0] <= t]
        leg = statistics.median(gaps) if gaps else 60
        low, high = max(0, leg - 120), leg + 180
        waiting, j, now = sorted(running, key=lambda tram: tram[-1][1]), 0, []
        for t in times:
            while j < len(waiting) and t - waiting[j][-1][1] > high:
                j += 1
            if j < len(waiting) and low <= t - waiting[j][-1][1] <= high:
                waiting[j].append((i, t))
                now.append(waiting[j])
                j += 1
            else:
                tram = [(i, t)]
                trams.append(tram)
                now.append(tram)
        running = now
    return [tram for tram in trams if len(tram) >= 2]


def read_timetable(cache, along):
    """{line id: {day: [trip]}} (each trip the line's station index and the
    second it leaves, the last its arrival) and {line id: [each leg's
    seconds, door to door]}; `along` {line id: [each station's km along
    the line]}.

    A stop's table gives the minute only, so between two stops 600 m apart
    it may read one minute and between two 200 m apart two. A tram keeps
    the operator's times at its first and last stops and at the timing
    points of the route map's table of minutes (`TIMING`), and between them
    the minutes are spread over the legs by their length and a fixed
    `START` for starting and stopping, as the trams themselves take them."""
    trips, legs = {}, {}
    for line_id, _, _, _, numbers, route in LINES:
        names = stop_names(cache, route)
        if len(names) != len(numbers):
            sys.exit(f"Route {line_id}: the timetable lists {len(names)} stops, the route map {len(numbers)}: {names}")
        tables = [departures(cached(cache, route, n)) for n in range(len(numbers))]
        count = len(numbers)
        km = along[line_id]
        weight = [(km[n + 1] - km[n]) * 1000 + START for n in range(count - 1)]
        timing = {n for n, number in enumerate(numbers) if number in TIMING[line_id]}
        ways = {}
        for d, day in enumerate(DAY_SETS):
            down = chained([tables[i][d] for i in range(count)])
            up = chained([tables[i][3 + d] for i in reversed(range(count))])
            ways[day] = (down, [[(count - 1 - i, t) for i, t in tram] for tram in up])

        def end_leg(n):
            """The seconds over leg `n` (stations n and n + 1) the tables
            give the way that has them: the mean of the weekday's trams."""
            over = [abs(dict(tram)[n + 1] - dict(tram)[n]) for way in ways["平日"] for tram in way
                    if n in dict(tram) and n + 1 in dict(tram)]
            return max(60, round(statistics.mean(over))) if over else 60

        def spread(tram):
            """`tram`'s times kept at its ends and timing points, those
            between spread over the legs by their weight."""
            kept = [k for k, (stop, _) in enumerate(tram) if k in (0, len(tram) - 1) or stop in timing]
            out = list(tram)
            for a, b in zip(kept, kept[1:]):
                (sa, ta), (sb, tb) = tram[a], tram[b]
                lo, hi = min(sa, sb), max(sa, sb)
                total = sum(weight[lo:hi])
                for k in range(a + 1, b):
                    stop = tram[k][0]
                    part = sum(weight[min(sa, stop):max(sa, stop)])
                    out[k] = (stop, ta + int(round((tb - ta) * part / total)))
            # A stop's minute can equal the next one's at two timing points
            # (one Sunday tram leaves Takamibaba and Tenmonkandori in the same
            # minute): each leg takes at least `SHORTEST`, the later times
            # moved on as far as that needs.
            for k in range(1, len(out)):
                if out[k][1] < out[k - 1][1] + SHORTEST:
                    out[k] = (out[k][0], out[k - 1][1] + SHORTEST)
            return out

        trips[line_id] = {}
        for day, (down, up) in ways.items():
            out = []
            # The line's end has no departure the way a tram ends there:
            # one the tables last list at the stop before goes on to the
            # end, over that leg's minutes the other way; and one they lose
            # between the ends goes on to the next stop it may end at
            # (`ENDS_BETWEEN`) or the end.
            between = {n for n, number in enumerate(numbers) if number in ENDS_BETWEEN.get(line_id, ())}
            for tram in down:
                while tram[-1][0] != count - 1 and tram[-1][0] not in between:
                    n = tram[-1][0]
                    tram = tram + [(n + 1, tram[-1][1] + end_leg(n))]
                out.append(spread(tram))
            past = {numbers.index(a): numbers.index(b) for a, b in STARTS_PAST.get(line_id, {}).items()}
            up = [tram[1:] if tram[0][0] in past and tram[1][0] == past[tram[0][0]] else tram for tram in up]
            for tram in up:
                while tram[-1][0] != 0 and tram[-1][0] not in between:
                    n = tram[-1][0]
                    tram = tram + [(n - 1, tram[-1][1] + end_leg(n - 1))]
                out.append(spread(tram))
            out.sort(key=lambda trip: (trip[0][1], trip[0][0]))
            trips[line_id][day] = [[x for stop, t in tram for x in (stop, t)] for tram in out]
        # Each leg's seconds: the mean of the weekday's trams over it, either way.
        seconds = []
        for n in range(count - 1):
            over = [abs(dict(zip(trip[0::2], trip[1::2]))[n + 1] - dict(zip(trip[0::2], trip[1::2]))[n])
                    for trip in trips[line_id]["平日"] if n in trip[0::2] and n + 1 in trip[0::2]]
            seconds.append(round(statistics.mean(over)) if over else 60)
        legs[line_id] = seconds
    return trips, legs


def set_up():
    fk.SYSTEM, fk.OPERATOR, fk.EXTENT = SYSTEM, OPERATOR, EXTENT
    fk.LINES = [(line_id, None, chinese, english, None, colour) for line_id, chinese, english, colour, _, _ in LINES]
    fk.STATIONS = {line_id: [(STOPS[n][0], STOPS[n][1], STOPS[n][2]) for n in numbers]
                   for line_id, _, _, _, numbers, _ in LINES}
    fk.DWELL = DWELL
    fk.CHOICE = CHOICE
    nt.BOX = BOX
    nt.STEP = STEP


NOTE = ("Routes, stops, their numbers and English names: 鹿児島市交通局's route map (電車路線・系統図, 2026-08). "
        "Timetable: 鹿児島市交通局's timetable at each stop (路線・運賃・時刻表検索). Stops' places and track: "
        "© OpenStreetMap contributors, ODbL 1.0. Chinese names: this project's.")


def times_value(trips):
    return {
        "system": SYSTEM.upper(), "estimated": False,
        "source_notes": "The operator's timetable: 鹿児島市交通局's timetable at each stop (路線・運賃・時刻表検索, "
                        "weekdays, Saturdays and Sundays; public holidays run Sundays' trams), each tram followed "
                        "stop to stop; its arrival at the end is its last departure and the leg's minutes. The "
                        "through and depot trams by the Korimoto–Nakagori link are not laid.",
        "lines": {line_id: {"days": DAYS, "holiday": HOLIDAY, "sets": {k: v for k, v in sorted(sets.items())}}
                  for line_id, sets in trips.items()},
    }


def stop_points(parts):
    """{stop number: (lon, lat)}, the middle of the stop's nodes (a node's
    `ref` may name both routes' numbers, `I01;N01`)."""
    by_number = {}
    for ref, at in parts.stops.items():
        for number in (ref or "").split(";"):
            by_number.setdefault(number.strip(), []).extend(at)
    out = {}
    for number in STOPS:
        at = by_number.get(number)
        if not at:
            sys.exit(f"OpenStreetMap has no tram stop {number} ({STOPS[number][0]})")
        out[number] = (sum(x for x, _ in at) / len(at), sum(y for _, y in at) / len(at))
    return out


def cut_back(line, metres):
    """`line`'s track ended `metres` short of its drawn end, its last stop
    there (`END_BACK`)."""
    if not metres:
        return
    shape = line["shape"]
    k = 111_320.0

    def length(a, b):
        return math.hypot((a[0] - b[0]) * k * math.cos(math.radians(a[1])), (a[1] - b[1]) * k)

    left = metres
    while left > 0 and len(shape) > 1:
        step = length(shape[-2], shape[-1])
        if step > left:
            t = left / step
            shape[-1] = (shape[-1][0] + (shape[-2][0] - shape[-1][0]) * t, shape[-1][1] + (shape[-2][1] - shape[-1][1]) * t)
            break
        left -= step
        shape.pop()
    end = line["stations"][-1]
    end["lon"], end["lat"] = round(shape[-1][0], 6), round(shape[-1][1], 6)
    end["d"] = round(end["d"] - metres / 1000, 4)


def main(extract, cache, out):
    os.makedirs(out, exist_ok=True)
    set_up()
    parts = nt.Parts()
    parts.apply_file(extract, locations=True, filters=[fk.osmium.filter.KeyFilter("railway")])
    points = stop_points(parts)
    n02 = {line_id: {STOPS[n][0]: points[n] for n in numbers} for line_id, _, _, _, numbers, _ in LINES}
    graph, at, way_of = fk.track(parts)
    lines = [fk.line_of(spec, n02, parts, graph, at, way_of) for spec in fk.LINES]
    for line in lines:
        cut_back(line, END_BACK.get(line["id"], 0))
    trips, legs = read_timetable(cache, {line["id"]: [s["d"] for s in line["stations"]] for line in lines})

    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": os.path.basename(extract),
           "newestTrackEdit": parts.newest, "method": "tools/fukuoka-map/build_kagoshima_tram.py"}
    written = []
    for line in lines:
        stations = line["stations"]
        day = trips[line["id"]]["平日"]
        written.append({
            "id": line["id"], "name": line["chinese"], "color": line["colour"],
            "peakHeadwaySec": nt.headway(day, PEAK, 0), "offpeakHeadwaySec": nt.headway(day, DAY, 0),
            **TRACK,
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in stations],
            "shape": [[y, x] for x, y in line["shape"]],
            "segs": [{"run": max(30, int(leg) - DWELL)} for leg in legs[line["id"]]],
            "dwellSec": [DWELL] * len(stations),
        })
    fk.write(out, f"{SYSTEM}.json", {"system": SYSTEM.upper(), "source_notes": NOTE, "lines": written})
    fk.write(out, f"{SYSTEM}_times.json", times_value(trips))
    fk.write(out, "track_lines.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "id": line["id"], "lineKey": f"{SYSTEM}|{line['id']}",
                                     "name": line["chinese"], "color": line["colour"], "sortKey": n, "kind": "track"},
                      "geometry": {"type": "LineString", "coordinates": line["shape"]}} for n, line in enumerate(lines)],
    })
    numbers_of = {spec[0]: spec[4] for spec in LINES}
    fk.write(out, "track_stations.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "lineId": line["id"], "lineKey": f"{SYSTEM}|{line['id']}",
                                     "name": s["name"], "code": numbers_of[line["id"]][n], "color": line["colour"]},
                      "geometry": {"type": "Point", "coordinates": [s["lon"], s["lat"]]}}
                     for line in lines for n, s in enumerate(line["stations"])],
    })
    names = {}
    for line in lines:
        for s in line["stations"]:
            names[s["name"]] = {"en": s["english"], "ja": s["ja"]}
    fk.write(out, "station_names.json", {
        "source": NOTE,
        "systems": {SYSTEM: dict(sorted(names.items()))},
        "routes": {SYSTEM: {line["chinese"]: {"en": line["english"], "ja": JAPANESE_LINES[line["id"]]} for line in lines}},
    })
    fk.write(out, "rail_structures.json", {
        "_readme": "Where the lines of track_lines.geojson are on bridges (bridge) or in tunnels (tunnel), one "
                   "OpenStreetMap way each; the rest is in the street. Made by tools/fukuoka-map/build_kagoshima_tram.py.",
        "source": {"openStreetMap": osm},
        "structures": [dict(s, line=line["id"]) for line in lines for s in line["structures"]],
    })

    here = os.path.dirname(os.path.abspath(__file__))
    summary = {}
    for line, row in zip(lines, written):
        sets = trips[line["id"]]
        summary[line["id"]] = {"stations": len(line["stations"]), "km": line["stations"][-1]["d"],
                               "trips": {k: len(v) for k, v in sorted(sets.items())},
                               "peakHeadwaySec": row["peakHeadwaySec"], "offpeakHeadwaySec": row["offpeakHeadwaySec"]}
        print(f"{line['id']} {len(line['stations'])} stops {line['stations'][-1]['d']:.2f} km {len(line['shape'])} points; "
              f"trips {summary[line['id']]['trips']}; headways {row['peakHeadwaySec']} / {row['offpeakHeadwaySec']} s; "
              f"{len(line['structures'])} structures")
        for a, b, leg in zip(line["stations"], line["stations"][1:], legs[line["id"]]):
            print(f"  {a['ja']} → {b['ja']}: {(b['d'] - a['d']) * 1000:5.0f} m, {leg / 60:.1f} min")
    fk.write(here, "kagoshima_tram_sources.json", {
        "task": "KAGOSHIMA-TRAM", "decision": 1119, "staged": os.path.relpath(out, os.path.join(here, "..", "..")),
        "inputs": {
            "operator": {"routeMap": ROUTE_MAP,
                         "timetable": {line_id: f"{TIMETABLE}bus_list.php?rosenId={route}&syubetuId=1"
                                       for line_id, _, _, _, _, route in LINES},
                         "read": time.strftime("%Y-%m-%d", time.gmtime(os.path.getmtime(cached(cache, LINES[0][5], 0))))},
            os.path.basename(extract): {
                "sha256": fk.sha256(extract), "from": "https://osmtoday.com/asia/japan/kyushu.pbf (whole, not cut)",
                "newestTrackEdit": parts.newest, "licence": "ODbL 1.0, © OpenStreetMap contributors"},
        },
        "lines": summary,
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith("json")},
    })


def times(cache, folder):
    """The day's trams read again into `folder`'s `kagoshimatram_times.json`."""
    set_up()
    with open(os.path.join(folder, f"{SYSTEM}.json"), encoding="utf-8") as f:
        along = {line["id"]: [s["d"] for s in line["stations"]] for line in json.load(f)["lines"]}
    trips, _ = read_timetable(cache, along)
    fk.write(folder, f"{SYSTEM}_times.json", times_value(trips))
    print(f"{folder}: " + ", ".join(f"{k} {', '.join(f'{d} {len(v)}' for d, v in s.items())}" for k, s in trips.items()))


if __name__ == "__main__":
    if sys.argv[1:2] == ["fetch"]:
        fetch(*sys.argv[2:])
    elif sys.argv[1:2] == ["times"]:
        times(*sys.argv[2:])
    else:
        main(*sys.argv[1:])
