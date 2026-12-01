#!/usr/bin/env python3
"""The Nagasaki Electric Tramway (長崎電気軌道), Routes 1, 3 and 5, as the
game's real-railway files (decision 1102, NAGASAKI-TRAM): street trams on
1,435 mm track, a system of their own (`nagasakitram`) on Japan's map,
read and laid out as the Kumamoto City Tram's are (`build_kumamoto_tram.py`,
decision 1041).

    python3 -I tools/fukuoka-map/build_nagasaki_tram.py \\
        kyushu.pbf tools/fukuoka-map/nagasaki-tram

and merged into the map pack beside the other systems':

    python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge \\
        tools/fukuoka-map/nagasaki-tram RailwayGameApp/Resources/MapPacks/fukuoka
    python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

When only the timetable changes, the day's trips are laid out again
without OpenStreetMap:

    python3 -I tools/fukuoka-map/build_nagasaki_tram.py times tools/fukuoka-map/nagasaki-tram

Where each part comes from:

- **Routes, their stops in order and the stops' numbers**: the operator's
  route page (https://www.naga-den.com/pages/9/) and its distance table
  between stops (電停間距離表, 2026-02-18,
  https://www.naga-den.com/files/libs/6804/202602180016543538.pdf). Route
  4 (崇福寺 to 蛍茶屋) has not run since the timetable of 2026-02-18
  (https://www.naga-den.com/pages/1405/) and Route 2 is one late tram a
  day outside the public timetable; neither is laid.
- **Where each stop is, its Japanese and English name**: OpenStreetMap's
  `railway=tram_stop` nodes by their `ref` (the operator's stop number),
  the middle of each stop's nodes; the Japanese name the operator's,
  without the old name OpenStreetMap keeps in brackets.
- **Track**: OpenStreetMap (osmtoday.com's Kyushu extract, read whole):
  the `railway=tram` ways of Nagasaki (`BOX`), joined and walked as the
  subway's are, the stops snapped to them.
- **Times between stops**: the operator's table of minutes between stops
  (電停間時間表, https://www.naga-den.com/files/libs/6772/202602041817332449.pdf).
- **The day's trams**: laid out by this project from the operator's
  first and last trams (始発・終発時刻表, weekdays, 2026-02,
  https://www.naga-den.com/files/libs/6767/202602041617124478.pdf) and
  its daytime headways (9:00 to 19:59: Route 1 about 7 minutes, 3 about
  10, 5 about 11, https://www.naga-den.com/pages/1405/); the headways
  before 7:00 and after 20:00 read off the first and last trams' table.
  Not the operator's timetable (`estimated`).
- **Colours**: the operator's route map (Route 1 blue, 3 red, 5 green).
- **Chinese names**: this project's (the Japanese in traditional
  characters, 駅前 → 站前, katakana in Chinese words).
- **Gauge**: 1,435 mm, 600 V DC overhead wire, 40 km/h at most (the
  5000 class's top speed), written on the lines as a record.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_fukuoka_rail as fk  # noqa: E402
import build_kyushu_shinkansen as ks  # noqa: E402

SYSTEM = "nagasakitram"
OPERATOR = "長崎電気軌道"
# Nagasaki's tram ways: the city, not Kumamoto's or Kagoshima's trams.
BOX = {"north": 32.80, "south": 32.73, "west": 129.85, "east": 129.91}
# The operator's stops by number: Japanese name, Chinese name, English name.
STOPS = {
    "11": ("赤迫", "赤迫", "Akasako"),
    "12": ("住吉", "住吉", "Sumiyoshi"),
    "13A": ("昭和町通", "昭和町通", "Showamachi-dori"),
    "13": ("千歳町", "千歲町", "Chitose-machi"),
    "14": ("若葉町", "若葉町", "Wakaba-machi"),
    "15": ("長崎大学", "長崎大學", "Nagasaki University"),
    "16": ("岩屋橋", "岩屋橋", "Iwayabashi"),
    "17": ("浦上車庫", "浦上車庫", "Urakami Depot"),
    "18": ("大橋", "大橋", "Ohashi"),
    "19": ("平和公園", "平和公園", "Peace Park"),
    "20": ("原爆資料館", "原爆資料館", "Atomic Bomb Museum"),
    "21": ("大学病院", "大學病院", "University Hospital"),
    "22": ("浦上駅前", "浦上站前", "Urakami Station"),
    "23": ("茂里町", "茂里町", "Mori-machi"),
    "24": ("スタジアムシティノース", "體育場城市北", "Stadium City North"),
    "25": ("スタジアムシティサウス", "體育場城市南", "Stadium City South"),
    "26": ("八千代町", "八千代町", "Yachiyo-machi"),
    "27": ("長崎駅前", "長崎站前", "Nagasaki Station"),
    "28": ("五島町", "五島町", "Goto-machi"),
    "29": ("大波止", "大波止", "Ohato"),
    "30": ("出島", "出島", "Dejima"),
    "31": ("新地中華街", "新地中華街", "Shinchi Chinatown"),
    "32": ("西浜町", "西濱町", "Nishihamano-machi"),
    "33": ("観光通", "觀光通", "Kanko-dori"),
    "34": ("思案橋", "思案橋", "Shianbashi"),
    "35": ("崇福寺", "崇福寺", "Sofukuji"),
    "36": ("浜町アーケード", "濱町商店街", "Hamano-machi Arcade"),
    "37": ("めがね橋", "眼鏡橋", "Meganebashi"),
    # The two numbers of 市役所: Route 5's on the Hotarujaya Line (38),
    # Route 3's on the Sakuramachi Line (45), a road's width apart where
    # the two lines meet; one station in the game, each line at its own.
    "38": ("市役所", "市役所", "City Hall"),
    "39": ("諏訪神社", "諏訪神社", "Suwa Shrine"),
    "40": ("新大工町", "新大工町", "Shindaiku-machi"),
    "41": ("新中川町", "新中川町", "Shinnakagawa-machi"),
    "43": ("蛍茶屋", "螢茶屋", "Hotarujaya"),
    "44": ("桜町", "櫻町", "Sakuramachi"),
    "45": ("市役所", "市役所", "City Hall"),
    "47": ("メディカルセンター", "醫療中心", "Medical Center"),
    "48": ("大浦海岸通", "大浦海岸通", "Ourakaigan-dori"),
    "50": ("大浦天主堂", "大浦天主堂", "Oura Cathedral"),
    "51": ("石橋", "石橋", "Ishibashi"),
}
MAIN = ["11", "12", "13A", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27"]
# Line id, Chinese name, English name, colour (the operator's route map),
# its stops by number in the line's order, the operator's minutes from its
# first stop to each (電停間時間表).
LINES = [
    ("1", "長崎電車1號系統", "Nagasaki Tram Route 1", "#0079C3",
     MAIN + ["28", "29", "30", "31", "32", "33", "34", "35"],
     [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 15, 17, 19, 20, 22, 24, 26, 28, 31, 33, 35, 36, 37]),
    ("3", "長崎電車3號系統", "Nagasaki Tram Route 3", "#E60012",
     MAIN + ["44", "45", "39", "40", "41", "43"],
     [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 15, 17, 19, 20, 22, 24, 26, 29, 31, 33, 34]),
    ("5", "長崎電車5號系統", "Nagasaki Tram Route 5", "#6FBA2C",
     ["43", "41", "40", "39", "38", "37", "36", "32", "31", "47", "48", "50", "51"],
     [0, 1, 3, 5, 8, 10, 12, 14, 16, 18, 20, 22, 23]),
]
JAPANESE_LINES = {"1": "1号系統", "3": "3号系統", "5": "5号系統"}
EXTENT = ks.EXTENT
TRACK = {"gaugeMm": 1435, "loadingGauge": "tram", "electrification": "DC 600 V overhead", "maxSpeedKmh": 40}
# Every day the same: the operator's weekday trams (it runs fewer on
# Saturdays, Sundays and school holidays; not laid out).
DAYS = ["毎日"] * 7
HOLIDAY = "毎日"
# A tram's dwell at a stop (the operator's minutes between stops hold it):
# the time a stop's run is written without, as `segs.run` is.
DWELL = 20
PEAK = (7 * 3600, 9 * 3600)
# How far apart the points `Parts.dense` puts along a way are, at most,
# and how much farther than the nearest a stop's point may be (the
# subway's `CHOICE`, 40 m, let a stop slide along a straight).
STEP = 5
CHOICE = 6
DAY = (10 * 3600, 16 * 3600)


def hm(text):
    h, m = (int(x) for x in text.split(":"))
    return h * 3600 + m * 60


# Each line's trams, each way (`down` from its first stop, `up` toward
# it): the first and the last leaving the end (the operator's first and
# last trams' table), and the minutes between them from each time on.
# Route 1's first trams from Akasako 6:20 (8 minutes before 7:00), 3's
# 6:26; daytime 7, 10 and 11 minutes (the operator's 9:00 to 19:59, held
# from 7:00, as its morning trams already run that close); after 20:00 the
# last trams' table's gaps (Route 1 from Akasako 21:45, 21:56, 22:09, 22:25).
SERVICE = {
    "1": {"down": ("6:20", "22:25"), "up": ("6:37", "23:02"),
          "headways": [("0:00", 8), ("7:00", 7), ("20:00", 10), ("21:30", 13)]},
    "3": {"down": ("6:26", "22:18"), "up": ("6:15", "22:55"),
          "headways": [("0:00", 9), ("7:00", 10), ("20:00", 12), ("21:30", 14)]},
    "5": {"down": ("6:17", "22:43"), "up": ("6:36", "23:05"),
          "headways": [("0:00", 11), ("7:00", 11), ("20:00", 13), ("21:30", 15)]},
}


def leaves(first, last, headways):
    """The seconds of the day trams leave an end, `first` to `last`."""
    steps = [(hm(at), minutes * 60) for at, minutes in headways]
    out, t, end = [], hm(first), hm(last)
    while t < end:
        out.append(t)
        t += next(step for at, step in reversed(steps) if at <= t)
    if out and end - out[-1] < 3 * 60:
        out[-1] = end
    else:
        out.append(end)
    return out


def trips_of():
    """{line id: {service: [trip]}}: each trip a list of the line's
    station index and the second of the day it leaves (the last,
    arrives), as `build_kumamoto_tram.trips_of`'s."""
    out = {}
    for line_id, _, _, _, numbers, minutes in LINES:
        service = SERVICE[line_id]
        count = len(numbers)
        trips = []
        for way, order in (("down", list(range(count))), ("up", list(range(count - 1, -1, -1)))):
            for start in leaves(*service[way], service["headways"]):
                trip = []
                for i in order:
                    trip += [i, start + abs(minutes[i] - minutes[order[0]]) * 60]
                trips.append(trip)
        trips.sort(key=lambda trip: (trip[1], trip[0]))
        out[line_id] = {HOLIDAY: trips}
    return out


def runs_between(line_id, count):
    """Each leg's run, door to door less the dwell (the operator's
    minutes, at least 30 seconds)."""
    minutes = next(spec[5] for spec in LINES if spec[0] == line_id)
    return [max(30, (minutes[n + 1] - minutes[n]) * 60 - DWELL) for n in range(count - 1)]


def headway(trips, window, station):
    """The seconds between trams leaving `station` in `window`, one way."""
    leaves_at = sorted(trip[n + 1] for trip in trips for n in range(0, len(trip) - 2, 2)
                       if trip[n] == station and trip[n + 2] == station + 1 and window[0] <= trip[n + 1] < window[1])
    return int(round((window[1] - window[0]) / len(leaves_at))) if leaves_at else None


class Parts(fk.osmium.SimpleHandler):
    """Nagasaki's tram ways and stops (as `build_fukuoka_rail.Parts`)."""

    def __init__(self):
        super().__init__()
        self.ways, self.named, self.colours = {}, [], {}
        self.stops = {}
        self.made = 0
        self.newest = ""

    def inside(self, x, y):
        return BOX["south"] <= y <= BOX["north"] and BOX["west"] <= x <= BOX["east"]

    def way(self, w):
        tags = dict(w.tags)
        if tags.get("railway") != "tram" or tags.get("service") in fk.SKIPPED_SERVICE:
            return
        nodes = [(n.ref, n.lon, n.lat) for n in w.nodes]
        if not all(self.inside(x, y) for _, x, y in nodes):
            return
        self.ways[w.id] = {"tags": tags, "nodes": self.dense(nodes)}
        self.newest = max(self.newest, w.timestamp.strftime("%Y-%m-%dT%H:%M:%SZ"))

    def dense(self, nodes):
        """The way's nodes with a point of its own every `STEP` metres or
        less between them (numbered below zero), so a stop beside a long
        straight snaps to the track abreast of it, not to the way's
        nearest node some 30 m along (OpenStreetMap's tram stops stand
        beside the track, not on it)."""
        out = [nodes[0]]
        for (_, ax, ay), b in zip(nodes, nodes[1:]):
            steps = int(fk.metres((ax, ay), b[1:]) // STEP)
            for k in range(1, steps + 1):
                self.made -= 1
                f = k / (steps + 1)
                out.append((self.made, ax + (b[1] - ax) * f, ay + (b[2] - ay) * f))
            out.append(b)
        return out

    def node(self, n):
        tags = dict(n.tags)
        if "tram_stop" not in tags.get("railway", "").split(";") or not self.inside(n.location.lon, n.location.lat):
            return
        at = (n.location.lon, n.location.lat)
        self.stops.setdefault(tags.get("ref"), []).append(at)
        if "name" in tags:
            self.named.append({"name": tags["name"], "en": tags.get("name:en"), "at": at})


def stop_points(parts):
    """{stop number: (lon, lat)}, the middle of the stop's nodes."""
    out = {}
    for number in STOPS:
        at = parts.stops.get(number)
        if not at:
            sys.exit(f"OpenStreetMap has no tram stop {number} ({STOPS[number][0]})")
        out[number] = (sum(x for x, _ in at) / len(at), sum(y for _, y in at) / len(at))
    return out


def set_up():
    fk.SYSTEM, fk.OPERATOR, fk.EXTENT = SYSTEM, OPERATOR, EXTENT
    fk.LINES = [(line_id, None, chinese, english, None, colour) for line_id, chinese, english, colour, _, _ in LINES]
    fk.STATIONS = {line_id: [(STOPS[n][0], STOPS[n][1], STOPS[n][2]) for n in numbers]
                   for line_id, _, _, _, numbers, _ in LINES}
    fk.DWELL = DWELL
    fk.CHOICE = CHOICE


NOTE = ("Routes, stops and minutes between stops: 長崎電気軌道 (the operator's route page and its tables of distances "
        "and minutes between stops, 2026-02). Stops' places and track: © OpenStreetMap contributors, ODbL 1.0. "
        "Trams of the day laid out by this project from the operator's first and last trams and daytime headways. "
        "Chinese names: this project's.")


def times_value(trips):
    return {
        "system": SYSTEM.upper(), "estimated": True,
        "source_notes": "Laid out by this project from 長崎電気軌道's first and last trams (始発・終発時刻表, weekdays, "
                        "2026-02), its daytime headways (pages/1405) and its minutes between stops (電停間時間表); "
                        "every day the same. Not the operator's timetable.",
        "lines": {line_id: {"days": DAYS, "holiday": HOLIDAY, "sets": {k: v for k, v in sorted(sets.items())}}
                  for line_id, sets in trips.items()},
    }


def main(extract, out):
    os.makedirs(out, exist_ok=True)
    set_up()
    trips = trips_of()
    parts = Parts()
    parts.apply_file(extract, locations=True, filters=[fk.osmium.filter.KeyFilter("railway")])
    points = stop_points(parts)
    n02 = {line_id: {STOPS[n][0]: points[n] for n in numbers} for line_id, _, _, _, numbers, _ in LINES}
    graph, at, way_of = fk.track(parts)
    import build_relay_kamome as rk
    joins = rk.joined(graph, at, way_of)
    lines = [fk.line_of(spec, n02, parts, graph, at, way_of) for spec in fk.LINES]

    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": os.path.basename(extract),
           "newestTrackEdit": parts.newest, "method": "tools/fukuoka-map/build_nagasaki_tram.py"}
    written = []
    for line in lines:
        stations = line["stations"]
        day = trips[line["id"]][HOLIDAY]
        written.append({
            "id": line["id"], "name": line["chinese"], "color": line["colour"],
            "peakHeadwaySec": headway(day, PEAK, 0), "offpeakHeadwaySec": headway(day, DAY, 0),
            "headway_estimated": True, **TRACK,
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in stations],
            "shape": [[y, x] for x, y in line["shape"]],
            "segs": [{"run": run} for run in runs_between(line["id"], len(stations))],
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
                   "OpenStreetMap way each; the rest is in the street. Made by tools/fukuoka-map/build_nagasaki_tram.py.",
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
        for a, b in zip(line["stations"], line["stations"][1:]):
            print(f"  {a['ja']} → {b['ja']}: {(b['d'] - a['d']) * 1000:5.0f} m")
    print(f"{len(joins)} ends joined")
    fk.write(here, "nagasaki_tram_sources.json", {
        "task": "NAGASAKI-TRAM", "decision": 1102, "staged": os.path.relpath(out, os.path.join(here, "..", "..")),
        "inputs": {
            "operator": {
                "routes": "https://www.naga-den.com/pages/9/",
                "distances": "https://www.naga-den.com/files/libs/6804/202602180016543538.pdf",
                "minutes": "https://www.naga-den.com/files/libs/6772/202602041817332449.pdf",
                "firstAndLast": "https://www.naga-den.com/files/libs/6767/202602041617124478.pdf",
                "headways": "https://www.naga-den.com/pages/1405/",
                "routeMap": "https://www.naga-den.com/relays/download/9/1789/155//?file=/files/libs/6996/202603271529469650.pdf",
            },
            os.path.basename(extract): {
                "sha256": fk.sha256(extract), "from": "https://osmtoday.com/asia/japan/kyushu.pbf (whole, not cut)",
                "newestTrackEdit": parts.newest, "licence": "ODbL 1.0, © OpenStreetMap contributors"},
        },
        "lines": summary,
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith("json")},
    })


def times(folder):
    """The day's trams laid out again in `folder`'s `nagasakitram_times.json`."""
    set_up()
    trips = trips_of()
    fk.write(folder, f"{SYSTEM}_times.json", times_value(trips))
    print(f"{folder}: " + ", ".join(f"{k} {sum(len(v) for v in s.values())}" for k, s in trips.items()))


if __name__ == "__main__":
    if sys.argv[1:2] == ["times"]:
        times(*sys.argv[2:])
    else:
        main(*sys.argv[1:])
