#!/usr/bin/env python3
"""The Kitakyushu Monorail (北九州高速鉄道 小倉線, 北九州モノレール),
Kokura to Kikugaoka, 13 stations, 8.8 km, a straddle monorail on its own
viaduct all the way (decision 1259, KITAKYUSHU-KOKURA-MONORAIL-STAGE1), as
the game's real-railway files, staged here and not yet merged into the
map pack (Stage 2 merges it and puts it on sale):

    python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py \\
        N02-25_Station.geojson kyushu.pbf tools/fukuoka-map/kitakyushu-monorail

The measurement against GSI's track centrelines (network; the result is
kept in `kitakyushu_monorail_sources.json`):

    python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py gsi \\
        tools/fukuoka-map/kitakyushu-monorail [<cache folder>]

Kokura Station's monorail portal against the staged line (decision 1200's
model, `jp-station-kokura.glb` of the private assets repository's
`game-art-previews/docs/art/jp-station-kokura-2026-12/revision-1`):

    python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py portal \\
        jp-station-kokura.glb tools/fukuoka-map/kitakyushu-monorail \\
        RailwayGameApp/Resources/MapPacks/fukuoka/track_lines.geojson

When only the service or the fares change, without N02 or OpenStreetMap:

    python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py times tools/fukuoka-map/kitakyushu-monorail

Where each part comes from:

- **Stations and their Japanese names**: N02 (2025 edition, CC BY 4.0),
  北九州高速鉄道's 小倉線, each the middle of N02's platform line. The
  operator numbers its stations 01 to 13 with no letter; the codes
  `KM01`..`KM13` are this project's.
- **Track, viaducts, the depot's leads and yard**: OpenStreetMap
  (osmtoday.com's Kyushu extract, read whole): the `railway=monorail` ways
  named 北九州高速鉄道小倉線 (the two ways into Kikugaoka are tagged
  `service=siding`, and are the main line), joined and walked as the
  subway's are; the depot's area (`landuse=railway`, way 687710735) and its
  `service=yard` ways.
- **Structures**: the whole line is on its own viaduct (the operator's and
  Kitakyushu City's records: 全線高架, 664 bridges, no tunnel). Every way is
  written `bridge`; those OpenStreetMap leaves untagged are listed in the
  sources record (`forcedBridgeWays`).
- **Chinese and English names, the colour**: this project's, from the
  operator's station pages (study 47 of the private assets repository,
  official Kitakyushu Monorail / MLIT Kyushu Transport Bureau / Kitakyushu City
  public specifications compiled in 2026-12);
  the colour is OpenStreetMap's route relations' (`#3333FF`).
- **Times**: there is no open timetable (no GTFS, GTFS-JP or ODPT feed;
  the operator's timetable pages carry no licence). Each day's trips are
  laid out from the first and last trains, the headways and the number of
  trips a day read off those pages (study 47, §2-2), and the 19 minutes end
  to end; `kitakyushumonorail_times.json` says it is an estimate.
- **Fares**: the operator's five zones from 1 April 2026 (adult 200, 230,
  290, 340 and 380 yen; study 47, §2-3), from the line's official
  kilometres (one decimal, the only ones published).
"""
import collections
import hashlib
import heapq
import json
import math
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

SYSTEM = "kitakyushumonorail"
LINE_ID = "KM"
N02_LINE = "小倉線"
OPERATOR = "北九州高速鉄道"
# OpenStreetMap's two route relations of the line (both `#3333FF`) and
# their route master 9638664.
RELATION = 4567944
RELATIONS = (4567944, 4568069)
COLOUR = "#3333FF"
CHINESE_LINE, ENGLISH_LINE, JAPANESE_LINE = "北九州單軌電車", "Kitakyushu Monorail", "北九州モノレール小倉線"
OSM_LINE_NAME = "北九州高速鉄道小倉線"

# Kokura to Kikugaoka: (N02's name, the game's Chinese name, the English
# name, the official 営業キロ from Kokura). English: the operator's station
# pages without long marks. Chinese: N02's in traditional characters
# (徳 → 德, 団 → 團, 恒 → 恆). Kilometres: Japanese and English Wikipedia,
# which agree station by station; the operator publishes only 8.8 km.
STATIONS = [
    ("小倉", "小倉", "Kokura", 0.0),
    ("平和通", "平和通", "Heiwa-dori", 0.4),
    ("旦過", "旦過", "Tanga", 0.7),
    ("香春口三萩野", "香春口三萩野", "Kawaraguchi Mihagino", 1.6),
    ("片野", "片野", "Katano", 2.4),
    ("城野", "城野", "Jono", 3.2),
    ("北方", "北方", "Kitagata", 4.2),
    ("競馬場前", "競馬場前", "Keibajo-mae", 4.9),
    ("守恒", "守恆", "Moritsune", 5.7),
    ("徳力公団前", "德力公團前", "Tokuriki Kodan-mae", 6.6),
    ("徳力嵐山口", "德力嵐山口", "Tokuriki Arashiyamaguchi", 7.3),
    ("志井", "志井", "Shii", 8.2),
    ("企救丘", "企救丘", "Kikugaoka", 8.8),
]
# The line's own length and how far the measured one may differ (the
# measured runs between N02's platform middles, not the official ends).
REAL_KM, KM_TOLERANCE = 8.8, 0.03
# How far one station's measured kilometre may lie from its official one
# (published to 0.1 km).
STATION_KM_TOLERANCE = 0.12
# The map's extent (decision 1115), which holds Kitakyushu.
EXTENT = {"north": 34.70, "south": 30.98, "west": 129.34, "east": 132.25}
TRACK = {"guideway": "straddle", "trainType": "MONORAIL", "beamWidthMm": 850, "beamDepthMm": 1500,
         "standardSpanM": 20, "electrification": "DC 1,500 V, rigid conductor rails on the beam's sides",
         "maxSpeedKmh": 65, "maxGradePermille": 40, "minRadiusM": 80}
ROLLING_STOCK = {"type": "1000", "cars": 4, "sets": 9, "lengthM": 60.47, "widthM": 2.98, "heightM": 5.165,
                 "capacity": 392}

# --- Service (study 47, §2-2: the operator's timetable pages, weekday and
# Saturdays, Sundays and holidays) -----------------------------------------
# End to end 19 minutes, each way; 3 to 4 minutes to turn round.
END_TO_END_SEC = 19 * 60
DWELL = 20
TURN_SEC = 180
# Trips a day each way: weekday 106, Saturday/Sunday/holiday 101.
TRIPS_A_DAY = {"平日": 106, "土日祝": 101}


def hm(text):
    """'6:07' → seconds of the day ('24:00' is 86400)."""
    h, m = text.split(":")
    return int(h) * 3600 + int(m) * 60


def _run(start, end, step):
    """Every `step` minutes from `start` to `end`, both 'h:mm', inclusive."""
    t, out = hm(start), []
    while t <= hm(end):
        out.append(t)
        t += step * 60
    return out


def departures():
    """The departures of each day from each end, an estimate from the
    timetable's parameters (study 47, §2-2): {day: {"小倉": [...],
    "企救丘": [...]}} in seconds of the day. Weekday: from Kokura 6:07, a
    7-minute morning peak 7:23 to 9:00, every 10 minutes to 21:50, every
    15 in the 22 o'clock hour, every 20 from 23:00 to the last at 24:00;
    from Kikugaoka 5:45, the peak 6:56 to 8:33, every 10 minutes, then 15
    to 20, the last two 23:10 and 23:30. Saturdays, Sundays and holidays:
    every 15 to 17 minutes to about 7:10, then every 10, the same evening.
    The early minutes before the peak are this project's."""
    weekday_kokura = ([hm(t) for t in ("6:07", "6:22", "6:36", "6:49", "7:01", "7:12")]
                      + _run("7:23", "8:54", 7) + _run("9:00", "21:50", 10)
                      + [hm(t) for t in ("22:05", "22:20", "22:35", "22:50")]
                      + _run("23:00", "24:00", 20))
    weekday_kikugaoka = ([hm(t) for t in ("5:45", "6:00", "6:14", "6:27", "6:38", "6:47")]
                         + _run("6:56", "8:27", 7) + _run("8:33", "21:23", 10)
                         + [hm(t) for t in ("21:38", "21:53", "22:08", "22:23", "22:38", "22:53", "23:10", "23:30")])
    weekend_kokura = ([hm(t) for t in ("6:07", "6:23", "6:39", "6:55", "7:10")]
                      + _run("7:20", "21:50", 10)
                      + [hm(t) for t in ("22:05", "22:20", "22:35", "22:50")]
                      + _run("23:00", "24:00", 20))
    weekend_kikugaoka = ([hm(t) for t in ("5:45", "6:01", "6:17", "6:33", "6:48")]
                         + _run("6:58", "21:28", 10)
                         + [hm(t) for t in ("21:43", "21:58", "22:13", "22:28", "22:43", "22:55", "23:10", "23:30")])
    return {"平日": {"小倉": weekday_kokura, "企救丘": weekday_kikugaoka},
            "土日祝": {"小倉": weekend_kokura, "企救丘": weekend_kikugaoka}}


def run_seconds_between(stations):
    """Seconds between each pair of stations, without the dwell: the 19
    minutes end to end less the dwells, shared by 20 s of starting and
    stopping each and the rest in proportion to the distance (the line's
    mean 33.9 km/h with stops; an estimate, no running times are
    published). Sums to `END_TO_END_SEC` less the dwells exactly."""
    gaps = [b["d"] - a["d"] for a, b in zip(stations, stations[1:])]
    moving = END_TO_END_SEC - DWELL * (len(stations) - 2)
    share = moving - 20 * len(gaps)
    total = sum(gaps)
    raw = [20 + share * g / total for g in gaps]
    out = [int(math.floor(r)) for r in raw]
    # Largest remainders first, so the sum is exact.
    for i in sorted(range(len(raw)), key=lambda i: raw[i] - out[i], reverse=True)[:moving - sum(out)]:
        out[i] += 1
    return out


def day_trips(stations):
    """Each day's trips both ways: each trip the index of each station and
    the second of the day it leaves it (the last, arrives), every train
    calling everywhere."""
    runs = run_seconds_between(stations)
    count = len(stations)
    out = {}
    for day, ends in departures().items():
        trips = []
        for end, order in (("小倉", list(range(count))), ("企救丘", list(range(count - 1, -1, -1)))):
            for leave in ends[end]:
                t, trip = leave, []
                for n, index in enumerate(order):
                    if n:
                        t += runs[min(index, order[n - 1])] + (DWELL if n > 1 else 0)
                    trip += [index, t]
                trips.append(trip)
        out[day] = trips
    return out


def sets_needed(trips, turn=TURN_SEC):
    """The most trains out at once on a day, each standing `turn` seconds
    at an end before its next trip: the fleet the timetable needs."""
    events = []
    for trip in trips:
        events.append((trip[1], 1))
        events.append((trip[-1] + turn, -1))
    most = now = 0
    for _, step in sorted(events):
        now += step
        most = max(most, now)
    return most


# --- Fares (study 47, §2-3: 国土交通省九州運輸局's approval and the
# operator's ticket page, from 2026-04-01) ------------------------------------
# (zone, up to km inclusive, adult yen, child yen).
FARE_ZONES = [(1, 1.0, 200, 100), (2, 3.0, 230, 120), (3, 5.0, 290, 150), (4, 7.0, 340, 170), (5, 9.0, 380, 190)]
FARES_BEFORE_2026_04 = [180, 210, 250, 290, 320]
# The 100-yen ticket (ticket machines only): next stations, and Kokura to Tanga.
HUNDRED_YEN_EXTRA = [("小倉", "旦過")]
ONE_DAY_TICKET = {"adult": 800, "child": 400}


def zone_of(km):
    """The fare zone of a journey of `km` official kilometres."""
    for zone, upto, _, _ in FARE_ZONES:
        if km <= upto + 1e-9:
            return zone
    raise ValueError(f"{km} km is past the last zone")


def fare(a, b, child=False):
    """The fare between two stations by their Japanese names (yen)."""
    km = dict((s[0], s[3]) for s in STATIONS)
    zone = zone_of(round(abs(km[a] - km[b]), 1))
    row = FARE_ZONES[zone - 1]
    return row[3] if child else row[2]


def fares_record():
    names = [s[0] for s in STATIONS]
    index = {name: n for n, name in enumerate(names)}
    hundred = sorted({tuple(sorted((index[a], index[b]))) for a, b in
                      [(x, y) for x, y in zip(names, names[1:])] + HUNDRED_YEN_EXTRA})
    return {
        "system": SYSTEM.upper(), "line": LINE_ID, "currency": "JPY", "from": "2026-04-01",
        "source_notes": "国土交通省九州運輸局's approval of 2025-12-25 and the operator's ticket page (study 47 of the "
                        "private assets repository, §2-3): five zones by the line's official kilometres; children half, "
                        "rounded up to 10 yen. The 100-yen ticket between next stations and Kokura–Tanga is sold by "
                        "ticket machines only.",
        "zones": [{"zone": z, "uptoKm": upto, "adult": adult, "child": child} for z, upto, adult, child in FARE_ZONES],
        "before20260401": FARES_BEFORE_2026_04,
        "stations": [{"ja": s[0], "name": s[1], "officialKm": s[3]} for s in STATIONS],
        "adult": [[fare(a, b) if a != b else 0 for b in names] for a in names],
        "hundredYenPairs": [list(p) for p in hundred],
        "oneDay": ONE_DAY_TICKET,
    }


# --- Kikugaoka depot (企救丘総合基地) ----------------------------------------
DEPOT_AREA = 687710735
# The real depot: 9 sets in service, room for the 10 of 1998; the lead
# leaves past Kikugaoka's buffer end and turns down a spiral of a little
# more than half a turn into the yard, 47‰ and 50 m radius (study 47, §3).
DEPOT_FACTS = {"setsInService": 9, "capacitySets": 10, "leadGradePermille": 47, "leadRadiusM": 50,
               "everySetHomeOvernight": True}


# --- Kokura Station's monorail portal (decision 1200) --------------------------
# The model's frame (`jp-station-kokura.glb`, `--turn 0`): east-north-up
# metres from its PLATEAU origin, and (u, v) turned by atan2(-1, 4)
# (-14.036°) to the station's axis, v along the monorail toward the north.
KOKURA_ORIGIN = (33.8869182, 130.8832203)
KOKURA_TURN = math.atan2(-1.0, 4.0)
# Measured off the model (revision 1, round 3; `portal` reads them again):
# the beams' centre lines (u), their top (z), their south cut and inner
# end (v), the island platform's top and extent, the portal's opening.
PORTAL_MODEL = {
    "beamU": [-97.738, -83.596], "beamWidth": 0.866, "beamTop": 12.0, "beamBottom": 10.5,
    "beamV": [-101.016, -4.618],
    "island": {"top": 13.0, "u": [-95.491, -86.008], "v": [-83.988, -7.999]},
    "portal": {"u": [-104.2, -74.0], "faceV": -95.0, "z": [10.3, 18.6]},
    "lintel": [18.7, 19.3],
}
# The OpenStreetMap ways of the monorail the model was checked against.
PORTAL_OSM_WAYS = (24463152, 687710750, 1551301987, 1551301988)
# Kokura's stopping points on its two tracks (OpenStreetMap's
# `public_transport=stop_position` nodes 6704353640, west, and 1986609639,
# east), 40.5 m from the beams' inner end, in the island's middle third.
KOKURA_STOPS = (6704353640, 1986609639)
# The landmark's rail height and decision 1200's measured placement with
# the Sanyo Shinkansen and the Nippo Line bought (ground and drawn rails
# over it, and the shift across the track, east and north).
KOKURA_RAIL_HEIGHT = 12.3
DECISION_1200 = {"ground": 2.0, "drawnRails": 13.2875, "shiftEast": 1.3955207, "shiftNorth": 4.8085957}
# The game's straddle guideway (Map3DGuideway.Kind.straddle): the beam's
# top over the drawn rails, the doors' sill over the beam's top, a
# platform's edge from the beam's middle; the car's roof over the beam's
# top (guided-monorail revision 1); the island's spacing
# (PlatformTrackLayout.island); the elevated station's height
# (TrackRise.carriedHeight); the room kept over the rails (trackAbove).
GAME = {"runningSurface": 1.3, "doorSill": 1.15, "platformEdge": 1.6, "carRoof": 3.6, "carRoofWithCooler": 3.78,
        "islandSpacing": 11.0, "viaductStation": 10.0, "trackAbove": 6.5, "railHeightLevelGap": 4.0}
EARTH = 6371008.8


def metres(a, b):
    """Between two (lon, lat) points (as build_fukuoka_rail.metres)."""
    dlon, dlat = math.radians(b[0] - a[0]), math.radians(b[1] - a[1])
    h = math.sin(dlat / 2) ** 2 + math.cos(math.radians(a[1])) * math.cos(math.radians(b[1])) * math.sin(dlon / 2) ** 2
    return 2 * EARTH * math.asin(math.sqrt(h))


def enu_of(lon, lat):
    """(lon, lat) → east, north metres from Kokura's origin."""
    lat0, lon0 = KOKURA_ORIGIN
    return (math.radians(lon - lon0) * EARTH * math.cos(math.radians(lat0)), math.radians(lat - lat0) * EARTH)


def lonlat_of(east, north):
    lat0, lon0 = KOKURA_ORIGIN
    return (lon0 + math.degrees(east / (EARTH * math.cos(math.radians(lat0)))), lat0 + math.degrees(north / EARTH))


def uv_of(east, north):
    c, s = math.cos(KOKURA_TURN), math.sin(KOKURA_TURN)
    return (east * c + north * s, -east * s + north * c)


def enu_of_uv(u, v):
    c, s = math.cos(KOKURA_TURN), math.sin(KOKURA_TURN)
    return (u * c - v * s, u * s + v * c)


def u_at(points_uv, v):
    """Where a polyline (in u, v) crosses `v`, or None."""
    for (u0, v0), (u1, v1) in zip(points_uv, points_uv[1:]):
        if min(v0, v1) <= v <= max(v0, v1) and v0 != v1:
            return u0 + (u1 - u0) * (v - v0) / (v1 - v0)
    return None


def stretched(z, ground_rails_model=KOKURA_RAIL_HEIGHT, drawn=None):
    """A model height `z` once the landmark stands with its rails on the
    drawn ones (Map3DStationLandmarks, `StationLandmarkPlace.stood`): below
    the model's rails scaled by drawn / model, above it shifted."""
    if drawn is None or drawn <= ground_rails_model:
        return z
    return z * drawn / ground_rails_model if z < ground_rails_model else z + drawn - ground_rails_model


def docking(drawn=DECISION_1200["drawnRails"]):
    """The heights the game needs where the monorail goes into Kokura's
    portal, with the landmark's rails on the Sanyo Shinkansen's drawn ones
    `drawn` metres over its ground (decision 1200's 13.2875 by default):
    over the landmark's ground, metres."""
    m = PORTAL_MODEL
    beam_top = stretched(m["beamTop"], drawn=drawn)
    rails = beam_top - GAME["runningSurface"]
    island = stretched(m["island"]["top"], drawn=drawn)
    portal_top = stretched(m["portal"]["z"][1], drawn=drawn)
    portal_bottom = stretched(m["portal"]["z"][0], drawn=drawn)
    sill = rails + GAME["runningSurface"] + GAME["doorSill"]
    spacing = m["beamU"][1] - m["beamU"][0]
    return {
        "landmarkDrawnRails": round(drawn, 4),
        "beamTop": round(beam_top, 3),
        "monorailDrawnRails": round(rails, 3),
        "islandTop": round(island, 3),
        "doorSill": round(sill, 3),
        "sillOverIsland": round(sill - island, 3),
        "portalBottom": round(portal_bottom, 3),
        "portalTop": round(portal_top, 3),
        "clearOverBeam": round(portal_top - beam_top, 3),
        "clearOverRoof": round(portal_top - beam_top - GAME["carRoofWithCooler"], 3),
        "roomOverRails": round(portal_top - rails, 3),
        "beamSpacing": round(spacing, 3),
        "islandWidth": round(m["island"]["u"][1] - m["island"]["u"][0], 3),
        "platformEdgeFromBeam": round(m["island"]["u"][0] - m["beamU"][0], 3),
        "spacingShortOfModel": round(spacing - GAME["islandSpacing"], 3),
    }


def alone_docking():
    """When the monorail is the only line bought at Kokura, the landmark's
    rails (12.3 m) go on the monorail's drawn rails (Map3DTrainRoom.
    railHeight finds no other track): the model's beam top then stands
    12.3 - 12.0 m under the game's rails and the game's own beam top
    `runningSurface` over them."""
    m = PORTAL_MODEL
    return {"modelBeamUnderGameBeam": round(KOKURA_RAIL_HEIGHT - m["beamTop"] + GAME["runningSurface"], 3),
            "monorailRailHeightForLandmark": round(m["beamTop"] - GAME["runningSurface"], 3)}


# --- Small file helpers ------------------------------------------------------

def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def write(folder, name, value):
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        json.dump(value, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def read(folder, name):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def length(points):
    return sum(metres(a, b) for a, b in zip(points, points[1:]))


MLIT_CREDIT = ("「国土数値情報（鉄道データ）」（国土交通省）"
               "（https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html）を加工して作成")
NOTE = ("Stations and their Japanese names: " + MLIT_CREDIT + ". Tracks, viaducts and the depot: © OpenStreetMap "
        "contributors, ODbL 1.0. Chinese and English names, the colour, times and fares: this project's, from the "
        "operator's station, timetable and ticket pages; there is no open timetable, so each day's trips are laid out "
        "from the first and last trains and the headways, not the operator's timetable.")


def write_times(out, stations):
    trips = day_trips(stations)
    write(out, f"{SYSTEM}_times.json", {
        "system": SYSTEM.upper(), "estimated": True,
        "source_notes": "No open timetable (no GTFS, GTFS-JP or ODPT feed; the operator's timetable pages carry no "
                        "licence): each day's trips are laid out from the operator's first and last trains (Kokura "
                        "6:07 and 24:00, Kikugaoka 5:45 and 23:30), headways (7 minutes in the weekday morning peak, "
                        "10 in the day, 15 to 20 late), trips a day (106 weekdays, 101 Saturdays, Sundays and "
                        "holidays, each way) and 19 minutes end to end; not the operator's timetable.",
        "lines": {LINE_ID: {"days": ["土日祝", "平日", "平日", "平日", "平日", "平日", "土日祝"], "holiday": "土日祝",
                            "sets": trips, "kinds": {day: "1" * len(t) for day, t in trips.items()}}},
    })
    write(out, f"{SYSTEM}_fares.json", fares_record())
    return trips


# --- OpenStreetMap (main) ------------------------------------------------------

def _osm_parts():
    import osmium

    class Parts(osmium.SimpleHandler):
        """The line's ways (`railway=monorail` named for it, the yard's
        apart), the depot's area, named stops."""

        def __init__(self):
            super().__init__()
            self.ways, self.yard, self.named, self.colours = {}, {}, [], {}
            self.depot_area = None
            self.newest = ""

        def way(self, w):
            tags = dict(w.tags)
            if w.id == DEPOT_AREA:
                self.depot_area = {"tags": tags, "nodes": [(n.lon, n.lat) for n in w.nodes]}
                return
            if tags.get("railway") != "monorail":
                return
            nodes = [(n.ref, n.lon, n.lat) for n in w.nodes]
            if not all(EXTENT["west"] <= x <= EXTENT["east"] and EXTENT["south"] <= y <= EXTENT["north"] for _, x, y in nodes):
                return
            if tags.get("service") == "yard":
                self.yard[w.id] = {"tags": tags, "nodes": nodes}
            elif tags.get("name") == OSM_LINE_NAME:
                self.ways[w.id] = {"tags": tags, "nodes": nodes}
            else:
                return
            self.newest = max(self.newest, w.timestamp.strftime("%Y-%m-%dT%H:%M:%SZ"))

        def node(self, n):
            tags = dict(n.tags)
            if "name" in tags and (tags.get("railway") in ("station", "stop") or tags.get("public_transport") in ("station", "stop_position")):
                self.named.append({"name": tags["name"], "en": tags.get("name:en"), "at": (n.location.lon, n.location.lat)})

        def relation(self, r):
            if r.id in RELATIONS:
                self.colours[r.id] = dict(r.tags).get("colour")

    return Parts()


def depot_record(parts, line):
    """Kikugaoka depot from OpenStreetMap: where its leads leave the line
    past Kikugaoka, the lead down to the yard, the yard's tracks and its
    area, beside the real depot's facts (study 47, §3)."""
    import build_fukuoka_rail as fk
    if parts.depot_area is None:
        sys.exit(f"OpenStreetMap has no depot area {DEPOT_AREA}")
    ring = parts.depot_area["nodes"]
    centre = (sum(p[0] for p in ring[:-1]) / (len(ring) - 1), sum(p[1] for p in ring[:-1]) / (len(ring) - 1))
    end = line["stations"][-1]
    end_at = (end["lon"], end["lat"])
    # The main line's ways that run on past Kikugaoka (the depot's leads):
    # named for the line, nearer the depot than the station is.
    leads = []
    for ref, way in parts.ways.items():
        pts = [(x, y) for _, x, y in way["nodes"]]
        if min(metres(p, centre) for p in pts) < metres(end_at, centre) - 20 and min(metres(p, end_at) for p in pts) < 60:
            leads.append({"way": ref, "points": [[round(x, 6), round(y, 6)] for x, y in pts]})
    yard_graph = collections.defaultdict(set)
    for ref, way in parts.yard.items():
        for a, b in zip(way["nodes"], way["nodes"][1:]):
            yard_graph[a[0]].add(b[0])
            yard_graph[b[0]].add(a[0])
    storage, spiral = [], []
    for ref, way in sorted(parts.yard.items()):
        tags, pts = way["tags"], [(x, y) for _, x, y in way["nodes"]]
        rec = {"way": ref, "metres": round(length(pts), 1), "points": [[round(x, 6), round(y, 6)] for x, y in pts]}
        if tags.get("bridge") not in (None, "no"):
            spiral.append(rec)
        elif len(pts) >= 15:
            # The long way that winds down from the viaduct to the yard.
            spiral.append(rec)
        elif tags.get("tunnel") == "building_passage":
            rec["inShed"] = True
            storage.append(rec)
        else:
            storage.append(rec)
    # Track tips (one way's end met by no other): the stabling tracks' far ends.
    tips = sum(1 for node, near in yard_graph.items() if len(near) == 1)
    # The lead: from Kikugaoka's platform end along the leads, the yard's
    # viaduct and the spiral to the spiral's foot (its end met by no other
    # way), the shortest way along OpenStreetMap's track.
    graph, at = collections.defaultdict(list), {}
    lead_ways = [parts.ways[l["way"]] for l in leads] + [parts.yard[r["way"]] for r in spiral]
    for way in lead_ways:
        for a, b in zip(way["nodes"], way["nodes"][1:]):
            at[a[0]], at[b[0]] = (a[1], a[2]), (b[1], b[2])
            d = metres(at[a[0]], at[b[0]])
            graph[a[0]].append((b[0], d))
            graph[b[0]].append((a[0], d))
    start = min(at, key=lambda n: metres(at[n], end_at)) if at else None
    feet = [n for n in at if len(graph[n]) == 1 and n in yard_graph and len(yard_graph[n]) == 1]
    best = {start: 0.0} if start is not None else {}
    heap = [(0.0, start)] if start is not None else []
    while heap:
        d, u = heapq.heappop(heap)
        if d > best[u]:
            continue
        for v, w in graph[u]:
            if d + w < best.get(v, math.inf):
                best[v] = d + w
                heapq.heappush(heap, (d + w, v))
    foot = max((n for n in feet if n in best), key=lambda n: best[n], default=None)
    lead_metres = best[foot] if foot is not None else 0.0
    storage_nodes = [(x, y) for r in storage for x, y in r["points"]]
    foot_gap = min(metres(at[foot], p) for p in storage_nodes) if foot is not None and storage_nodes else None
    junction = at[start] if start is not None else end_at
    inside = sum(1 for r in storage if _in_ring(r["points"][len(r["points"]) // 2], ring))
    return {
        "_readme": "北九州高速鉄道's Kikugaoka depot (企救丘総合基地), from OpenStreetMap: its area, the main line's ways "
                   "on past Kikugaoka (leads; junction: where they leave the line at Kikugaoka's platforms; leadMetres: from "
                   "there to the spiral's foot; spiralFootToYardM: OpenStreetMap's gap from that foot to the nearest yard track), the yard's viaduct and the spiral down to the ground (spiral), and the "
                   "yard's tracks (storage; inShed: through the workshop). Points are [lon, lat]. Facts not in "
                   "OpenStreetMap from study 47, §3. Made by tools/fukuoka-map/build_kitakyushu_monorail.py.",
        "system": SYSTEM, "line": LINE_ID, "end": end["name"], "ja": "企救丘総合基地", "name": "企救丘總合基地",
        "english": "Kikugaoka Depot", "osmArea": DEPOT_AREA,
        "centre": [round(centre[0], 6), round(centre[1], 6)],
        "area": [[round(x, 6), round(y, 6)] for x, y in ring],
        "metresFromStation": round(metres(end_at, centre), 1),
        "bearingFromStationDeg": round(_bearing(end_at, centre), 1),
        "junction": [round(junction[0], 6), round(junction[1], 6)],
        "spiralFoot": None if foot is None else [round(at[foot][0], 6), round(at[foot][1], 6)],
        "spiralFootToYardM": None if foot_gap is None else round(foot_gap, 1),
        "leads": leads, "spiral": spiral, "storage": storage,
        "leadMetres": round(lead_metres, 1),
        "storageTracksInArea": inside, "trackTips": tips,
        **DEPOT_FACTS,
    }


def _in_ring(p, ring):
    x, y = p
    inside = False
    for (x0, y0), (x1, y1) in zip(ring, ring[1:]):
        if (y0 > y) != (y1 > y) and x < x0 + (x1 - x0) * (y - y0) / (y1 - y0):
            inside = not inside
    return inside


def _bearing(a, b):
    east, north = (math.radians(b[0] - a[0]) * math.cos(math.radians(a[1])), math.radians(b[1] - a[1]))
    return math.degrees(math.atan2(east, north)) % 360


def main(n02_path, extract, out):
    sys.path.insert(0, HERE)
    import build_fukuoka_rail as fk
    os.makedirs(out, exist_ok=True)
    fk.SYSTEM, fk.OPERATOR, fk.EXTENT = SYSTEM, OPERATOR, EXTENT
    fk.LINES = [(LINE_ID, N02_LINE, CHINESE_LINE, ENGLISH_LINE, RELATION, COLOUR)]
    fk.STATIONS = {LINE_ID: [(s[0], s[1], s[2]) for s in STATIONS]}
    n02 = fk.n02_stations(n02_path)
    parts = _osm_parts()
    parts.apply_file(extract, locations=True, filters=[osmium_filter()])
    for relation, colour in parts.colours.items():
        if colour and colour.upper() != COLOUR:
            sys.exit(f"OpenStreetMap's relation {relation} is now {colour}, not {COLOUR}")
    # The whole line is on its viaduct: a way OpenStreetMap leaves untagged
    # is written a bridge too (listed), so every stretch of it is one.
    forced = sorted(ref for ref, way in parts.ways.items() if way["tags"].get("bridge") in (None, "no"))
    for ref in forced:
        parts.ways[ref]["tags"] = dict(parts.ways[ref]["tags"], bridge="yes")
    graph, at, way_of = fk.track(parts)
    line = fk.line_of(fk.LINES[0], n02, parts, graph, at, way_of)
    anchor_kokura(line, graph, at, way_of, fk)
    stations = line["stations"]
    km = stations[-1]["d"]
    if abs(km - REAL_KM) > REAL_KM * KM_TOLERANCE:
        sys.exit(f"Kokura to Kikugaoka measures {km:.3f} km, the line's own is {REAL_KM} km")
    official = {s[0]: s[3] for s in STATIONS}
    for s in stations:
        if abs(s["d"] - official[s["ja"]]) > STATION_KM_TOLERANCE:
            sys.exit(f"{s['ja']} measures {s['d']:.3f} km from Kokura, officially {official[s['ja']]}")
    runs = line["structures"]
    if any(s["kind"] != "bridge" for s in runs):
        sys.exit("a stretch of the line is not on its viaduct")
    used = {s["way"] for s in runs}
    forced = [ref for ref in forced if ref in used]
    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": os.path.basename(extract),
           "newestTrackEdit": parts.newest, "method": "tools/fukuoka-map/build_kitakyushu_monorail.py"}
    runs_between = run_seconds_between(stations)
    write(out, f"{SYSTEM}.json", {
        "system": SYSTEM.upper(), "source_notes": NOTE,
        "lines": [{
            "id": LINE_ID, "name": CHINESE_LINE, "color": COLOUR,
            "peakHeadwaySec": 420, "offpeakHeadwaySec": 600, "headway_estimated": True,
            **TRACK, "rollingStock": ROLLING_STOCK,
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in stations],
            "shape": [[y, x] for x, y in line["shape"]],
            "segs": [{"run": r} for r in runs_between],
            "dwellSec": [DWELL] * len(stations),
        }],
    })
    trips = write_times(out, stations)
    write(out, "track_lines.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "id": LINE_ID, "lineKey": f"{SYSTEM}|{LINE_ID}",
                                     "name": CHINESE_LINE, "color": COLOUR, "sortKey": 0, "kind": "track"},
                      "geometry": {"type": "LineString", "coordinates": line["shape"]}}],
    })
    write(out, "track_stations.geojson", {
        "type": "FeatureCollection", "source": NOTE, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": SYSTEM, "lineId": LINE_ID, "lineKey": f"{SYSTEM}|{LINE_ID}",
                                     "name": s["name"], "code": s["code"], "color": COLOUR},
                      "geometry": {"type": "Point", "coordinates": [s["lon"], s["lat"]]}} for s in stations],
    })
    write(out, "station_names.json", {
        "source": NOTE,
        "systems": {SYSTEM: {s["name"]: {"en": s["english"], "ja": s["ja"]} for s in sorted(stations, key=lambda s: s["name"])}},
        "routes": {SYSTEM: {CHINESE_LINE: {"en": ENGLISH_LINE, "ja": JAPANESE_LINE}}},
    })
    write(out, "rail_structures.json", {
        "_readme": "Where the line of track_lines.geojson is on viaducts and bridges (bridge), one OpenStreetMap way "
                   "each: all of it (全線高架; the ways OpenStreetMap leaves untagged are written bridge too, listed in "
                   "tools/fukuoka-map/kitakyushu_monorail_sources.json). Made by "
                   "tools/fukuoka-map/build_kitakyushu_monorail.py.",
        "source": {"openStreetMap": osm},
        "structures": [dict(s, line=LINE_ID) for s in runs],
    })
    depot = depot_record(parts, line)
    write(out, "depot.json", depot)
    # OpenStreetMap's two tracks into Kokura (the ways the model was checked
    # against), kept for `portal`, which reads no OpenStreetMap.
    held = read(out, "kokura_portal.json") if os.path.exists(os.path.join(out, "kokura_portal.json")) else {}
    held["osmWays"] = {str(ref): [[round(x, 7), round(y, 7)] for _, x, y in parts.ways[ref]["nodes"]]
                       for ref in PORTAL_OSM_WAYS if ref in parts.ways}
    if len(held["osmWays"]) != len(PORTAL_OSM_WAYS):
        sys.exit(f"OpenStreetMap has {sorted(held['osmWays'])} of Kokura's monorail ways {PORTAL_OSM_WAYS}")
    write(out, "kokura_portal.json", held)
    viaduct = sum(length(s["points"]) for s in runs) / 1000
    sources_path = os.path.join(HERE, "kitakyushu_monorail_sources.json")
    old = json.load(open(sources_path, encoding="utf-8")) if os.path.exists(sources_path) else {}
    write(HERE, "kitakyushu_monorail_sources.json", {
        "task": "KITAKYUSHU-KOKURA-MONORAIL-STAGE1", "decision": 1259,
        "staged": os.path.relpath(out, os.path.join(HERE, "..", "..")),
        "inputs": {
            os.path.basename(n02_path): {
                "sha256": sha256(n02_path), "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip "
                "(UTF-8/N02-25_Station.geojson)", "licence": "CC BY 4.0, " + MLIT_CREDIT},
            os.path.basename(extract): {
                "sha256": sha256(extract), "from": f"https://osmtoday.com/asia/japan/{os.path.basename(extract)} (whole, not cut)",
                "licence": "ODbL 1.0, © OpenStreetMap contributors"},
        },
        "newestTrackEdit": parts.newest,
        "line": {"id": LINE_ID, "osmRelations": list(RELATIONS), "stations": len(stations), "km": km, "realKm": REAL_KM,
                 "stationKm": {s["ja"]: s["d"] for s in stations},
                 "officialKm": {s[0]: s[3] for s in STATIONS},
                 "viaductKm": round(viaduct, 3), "forcedBridgeWays": sorted(forced),
                 "endToEndSec": sum(runs_between) + DWELL * (len(stations) - 2),
                 "trips": {day: len(t) for day, t in trips.items()},
                 "setsNeeded": {day: sets_needed(t) for day, t in trips.items()}},
        "depot": {"osmArea": DEPOT_AREA, "metresFromStation": depot["metresFromStation"], "leadMetres": depot["leadMetres"],
                  "storageWays": len(depot["storage"]), "spiralWays": len(depot["spiral"])},
        **({"gsi": old["gsi"]} if "gsi" in old else {}),
        **({"portal": old["portal"]} if "portal" in old else {}),
        "files": {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out)) if name.endswith(("json", "geojson"))},
    })
    print(f"{LINE_ID} {len(stations)} stations {km:.3f} km (the line's own {REAL_KM}) {len(line['shape'])} points; "
          f"viaduct {viaduct:.2f} km ({len(forced)} ways untagged in OpenStreetMap written bridge); "
          f"{sum(runs_between) + DWELL * (len(stations) - 2)} s end to end; trips "
          f"{ {d: len(t) for d, t in trips.items()} }; depot {depot['metresFromStation']} m from Kikugaoka, lead "
          f"{depot['leadMetres']} m, {len(depot['storage'])} yard ways")


def anchor_kokura(line, graph, at, way_of, fk):
    """Start the line at Kokura's stopping point in the station building
    (`KOKURA_STOPS`), not at the track node south of it that makes the line
    shortest (`build_fukuoka_rail.line_of` puts a terminal there, here 65 m
    south of Kokura's portal, outside the building): the track from that
    stop to where the line started is put in front of it, every station's
    kilometre moves on by its length."""
    first = (line["shape"][0][0], line["shape"][0][1])
    start = min(at, key=lambda n: metres(at[n], first))
    if start in KOKURA_STOPS:
        return 0.0
    paths = [fk.cheapest(graph, stop, start) for stop in KOKURA_STOPS if stop in at]
    paths = [p for p in paths if p]
    if not paths:
        sys.exit("no track from Kokura's stopping points to the line's start")
    path = min(paths, key=lambda p: sum(metres(at[a], at[b]) for a, b in zip(p, p[1:])))
    extra = sum(metres(at[a], at[b]) for a, b in zip(path, path[1:]))
    points = fk.simplified([at[n] for n in path])
    line["shape"] = [[round(x, 6), round(y, 6)] for x, y in points[:-1]] + line["shape"]
    for n, station in enumerate(line["stations"]):
        station["d"] = 0.0 if n == 0 else round(station["d"] + extra / 1000, 4)
    x, y = at[path[0]]
    line["stations"][0]["lon"], line["stations"][0]["lat"] = round(x, 6), round(y, 6)
    way = way_of[(path[0], path[1])]
    stretch = [[round(px, 6), round(py, 6)] for px, py in points]
    structures = line["structures"]
    if structures and structures[0]["way"] == way:
        structures[0]["points"] = stretch[:-1] + structures[0]["points"]
    else:
        structures.insert(0, {"way": way, "system": SYSTEM, "kind": "bridge", "points": stretch})
    return extra


def osmium_filter():
    import osmium
    return osmium.filter.KeyFilter("railway", "type", "landuse")


# --- GSI ---------------------------------------------------------------------

def gsi(out, cache=None):
    """Measure the staged line against GSI's track centrelines (RailCL of
    国土地理院最適化ベクトルタイル): every 25 m along the line, the
    distance to the nearest RailCL line that is not JR's, within 40 m."""
    sys.path.insert(0, os.path.join(HERE, "..", "jp-gsi"))
    import optbv_query as ob
    shape = read(out, "track_lines.geojson")["features"][0]["geometry"]["coordinates"]
    samples = _samples(shape, 25.0)
    centres = _samples(shape, 700.0) + [shape[-1]]
    found = []
    for lon, lat in centres:
        res = ob.query_area(lat, lon, 520.0, ("RailCL",), cache_dir=cache)
        for f in res["layers"]["RailCL"]:
            if f["properties"].get("vt_rtcode") == "JR" or f["properties"].get("vt_rtcode", "").startswith("JR") and "以外" not in f["properties"].get("vt_rtcode", ""):
                continue
            for part in f["wgs84"]:
                found.append({"points": [(p[1], p[0]) for p in part], "state": f["properties"].get("vt_railstate")})
    offsets, states = [], collections.Counter()
    for p in samples:
        best = (math.inf, None)
        for line in found:
            for a, b in zip(line["points"], line["points"][1:]):
                d = _dist_point_segment(p, a, b)
                if d < best[0]:
                    best = (d, line["state"])
        if best[0] <= 40:
            offsets.append(best[0])
            states[best[1]] += 1
    offsets.sort()
    record = {
        "credit": "出典：国土地理院最適化ベクトルタイル（国土地理院コンテンツ利用規約）",
        "source": "https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles",
        "layer": "RailCL", "stepM": 25.0, "samples": len(samples), "matched": len(offsets),
        "meanM": round(sum(offsets) / len(offsets), 2), "medianM": round(offsets[len(offsets) // 2], 2),
        "p95M": round(offsets[int(len(offsets) * 0.95)], 2), "maxM": round(offsets[-1], 2),
        "railstate": dict(states),
    }
    path = os.path.join(HERE, "kitakyushu_monorail_sources.json")
    sources = json.load(open(path, encoding="utf-8"))
    sources["gsi"] = record
    write(HERE, "kitakyushu_monorail_sources.json", sources)
    print(json.dumps(record, ensure_ascii=False))


def _samples(shape, step):
    out, carry = [tuple(shape[0])], 0.0
    for a, b in zip(shape, shape[1:]):
        d = metres(a, b)
        t = step - carry
        while t <= d:
            f = t / d
            out.append((a[0] + f * (b[0] - a[0]), a[1] + f * (b[1] - a[1])))
            t += step
        carry = (carry + d) % step
    return out


def _dist_point_segment(p, a, b):
    lat0 = math.radians(p[1])
    kx, ky = math.radians(1) * EARTH * math.cos(lat0), math.radians(1) * EARTH
    ax, ay = (a[0] - p[0]) * kx, (a[1] - p[1]) * ky
    bx, by = (b[0] - p[0]) * kx, (b[1] - p[1]) * ky
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, -(ax * dx + ay * dy) / ((dx * dx + dy * dy) or 1e-12)))
    return math.hypot(ax + t * dx, ay + t * dy)


# --- Kokura's portal ------------------------------------------------------------

def read_glb(path):
    """The triangles of a GLB (no node transforms, as the studio's check
    requires), each [(e, n, up)] ×3, with its material's name."""
    with open(path, "rb") as f:
        data = f.read()
    length0 = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length0])
    at = 20 + length0
    blob = data[at + 8:at + 8 + struct.unpack_from("<I", data, at)[0]]

    def accessor(i):
        acc = gltf["accessors"][i]
        view = gltf["bufferViews"][acc["bufferView"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        code, size = {5126: ("f", 4), 5125: ("I", 4), 5123: ("H", 2), 5121: ("B", 1)}[acc["componentType"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        values = struct.unpack_from(f"<{acc['count'] * width}{code}", blob, start)
        return [values[n:n + width] for n in range(0, len(values), width)] if width > 1 else list(values)

    out = []
    for mesh in gltf["meshes"]:
        for prim in mesh["primitives"]:
            name = gltf["materials"][prim["material"]]["name"]
            pos = [(x, -z, y) for x, y, z in accessor(prim["attributes"]["POSITION"])]
            idx = accessor(prim["indices"])
            for n in range(0, len(idx), 3):
                out.append((name, [pos[idx[n]], pos[idx[n + 1]], pos[idx[n + 2]]]))
    return out


def measure_portal(glb):
    """The monorail's beams, island and portal off the model, in (u, v, z)."""
    tris = read_glb(glb)
    beams, island = [], []
    for name, tri in tris:
        uvz = [(*uv_of(e, n), z) for e, n, z in tri]
        us = [p[0] for p in uvz]
        if not -110 < sum(us) / 3 < -70:
            continue
        if name == "concretePier" and all(abs(p[2] - 12.0) < 1e-3 for p in uvz):
            beams.append(uvz)
        if name == "platformStone" and all(abs(p[2] - 13.0) < 1e-3 for p in uvz):
            island.append(uvz)
    if not beams or not island:
        sys.exit("the model has no monorail beam tops at 12.00 m or no island at 13.00 m")
    groups = []
    for t in beams:
        mid = sum(p[0] for p in t) / 3
        for g in groups:
            if abs(g["u"] - mid) < 2.0:
                g["tris"].extend(t)
                break
        else:
            groups.append({"u": mid, "tris": list(t)})
    groups = [g["tris"] for g in groups]
    centres = sorted((min(p[0] for p in g) + max(p[0] for p in g)) / 2 for g in groups)
    widths = [max(p[0] for p in g) - min(p[0] for p in g) for g in groups]
    vs = [p[1] for t in beams for p in t]
    iu, iv = [p[0] for t in island for p in t], [p[1] for t in island for p in t]
    return {"beamU": [round(u, 3) for u in centres], "beamWidth": round(sum(widths) / len(widths), 3),
            "beamV": [round(min(vs), 3), round(max(vs), 3)],
            "island": {"u": [round(min(iu), 3), round(max(iu), 3)], "v": [round(min(iv), 3), round(max(iv), 3)]}}


def portal(glb, out, fukuoka_tracks=None):
    """Kokura's portal against the staged line and OpenStreetMap: where
    the model's beams are (u, v and on the map), how far the staged line
    and OpenStreetMap's four monorail ways lie from them, the heights the
    game needs (`docking`), and which drawn track the landmark's rails
    follow (the nearest to its middle)."""
    measured = measure_portal(glb)
    for key in ("beamU", "beamV"):
        if any(abs(a - b) > 0.01 for a, b in zip(measured[key], PORTAL_MODEL[key])):
            sys.exit(f"the model's {key} is now {measured[key]}, not {PORTAL_MODEL[key]}: update PORTAL_MODEL")
    held = read(out, "kokura_portal.json")
    record = portal_record(read(out, "track_lines.geojson")["features"][0]["geometry"]["coordinates"],
                           held["osmWays"], fukuoka_tracks and read(*os.path.split(fukuoka_tracks)))
    record["osmWays"] = held["osmWays"]
    record["glb"] = {"file": os.path.basename(glb), "sha256": sha256(glb), "measured": measured}
    write(out, "kokura_portal.json", record)
    path = os.path.join(HERE, "kitakyushu_monorail_sources.json")
    sources = json.load(open(path, encoding="utf-8"))
    sources["portal"] = {"glbSha256": record["glb"]["sha256"], "stagedOffsetM": record["staged"]["offsetFromItsBeam"],
                         "docking": record["docking"]}
    sources["files"] = {name: os.path.getsize(os.path.join(out, name)) for name in sorted(os.listdir(out))
                        if name.endswith(("json", "geojson"))}
    write(HERE, "kitakyushu_monorail_sources.json", sources)
    print(json.dumps({k: record[k] for k in ("staged", "docking")}, ensure_ascii=False))


def portal_record(shape, osm_ways, fukuoka_tracks=None):
    """`portal`'s record from the staged line's shape ([lon, lat]), its
    structures and, when given, the map pack's track lines (for the
    landmark's nearest track)."""
    m = PORTAL_MODEL
    middle = (m["beamU"][0] + m["beamU"][1]) / 2
    marks = {"modelCut": m["beamV"][0], "portalFace": m["portal"]["faceV"], "islandSouth": m["island"]["v"][0],
             "islandNorth": m["island"]["v"][1], "beamEnd": m["beamV"][1]}
    beams = {}
    for name, v in marks.items():
        beams[name] = {"v": v, "beams": [[round(c, 7) for c in lonlat_of(*enu_of_uv(u, v))] for u in m["beamU"]],
                       "middle": [round(c, 7) for c in lonlat_of(*enu_of_uv(middle, v))]}
    shape_uv = [uv_of(*enu_of(x, y)) for x, y in shape]
    staged = {}
    for name, v in marks.items():
        u = u_at(shape_uv, v)
        staged[name] = None if u is None else round(u - middle, 3)
    # The staged line's turn off the beams through the portal (the model's
    # cut to the island's south end), degrees, + toward the east.
    a, b = u_at(shape_uv, marks["modelCut"]), u_at(shape_uv, marks["islandSouth"])
    skew = None if a is None or b is None else round(math.degrees(math.atan2(b - a, marks["islandSouth"] - marks["modelCut"])), 3)
    beam_of = {name: (None if off is None else round(off - (m["beamU"][0] - middle if off < 0 else m["beamU"][1] - middle), 3))
               for name, off in staged.items()}
    end_uv = shape_uv[0]
    osm = {}
    for way, points in sorted(osm_ways.items()):
        pts = [uv_of(*enu_of(x, y)) for x, y in points]
        osm[way] = {name: (None if u_at(pts, v) is None else round(u_at(pts, v) - middle, 3))
                    for name, v in marks.items()}
    nearest = None
    if fukuoka_tracks:
        centre = (DECISION_1200["shiftEast"], DECISION_1200["shiftNorth"])
        found = {}
        for f in fukuoka_tracks["features"]:
            g = f["geometry"]
            lines = [g["coordinates"]] if g["type"] == "LineString" else g["coordinates"]
            pts = [[enu_of(*p) for p in line] for line in lines]
            d = min(_dist_xy(centre, p, q) for line in pts for p, q in zip(line, line[1:]))
            if d < 250:
                found[f["properties"]["lineKey"]] = round(d, 1)
        mono = [enu_of(*p) for p in shape]
        found[f"{SYSTEM}|{LINE_ID}"] = round(min(_dist_xy(centre, p, q) for p, q in zip(mono, mono[1:])), 1)
        nearest = dict(sorted(found.items(), key=lambda kv: kv[1]))
    return {
        "_readme": "Kokura Station's monorail portal (decision 1200's landmark jp-station-kokura) against the staged "
                   "Kitakyushu Monorail: the model's beams at five places along them ([lon, lat], the model's (u, v) "
                   "frame turned -14.036° from its PLATEAU origin), how far the staged line and OpenStreetMap's "
                   "monorail ways lie across from the island's middle (metres, + east of it), the heights the game "
                   "needs over the landmark's ground (docking, with the landmark on the Sanyo Shinkansen's drawn "
                   "rails as decision 1200 measured; alone, when the monorail is the only line there) and each drawn "
                   "line's distance from the landmark's middle. Made by tools/fukuoka-map/build_kitakyushu_monorail.py.",
        "origin": list(KOKURA_ORIGIN), "turnDeg": round(math.degrees(KOKURA_TURN), 4),
        "model": PORTAL_MODEL, "beams": beams,
        "staged": {"offsetFromIslandMiddle": staged, "offsetFromItsBeam": beam_of, "skewDeg": skew,
                   "kokuraPoint": {"u": round(end_uv[0], 3), "v": round(end_uv[1], 3),
                                   "offset": round(end_uv[0] - middle, 3),
                                   "onIsland": m["island"]["v"][0] <= end_uv[1] <= m["island"]["v"][1]}},
        "osm": osm,
        "docking": docking(), "alone": alone_docking(),
        "game": GAME, "decision1200": DECISION_1200,
        "nearestToLandmark": nearest,
    }


def _dist_xy(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / ((dx * dx + dy * dy) or 1e-12)))
    return math.hypot(a[0] + t * dx - p[0], a[1] + t * dy - p[1])


def times(*folders):
    """The day's trips and fares again from each folder's line, without
    N02 or OpenStreetMap."""
    for folder in folders:
        stored = read(folder, f"{SYSTEM}.json")["lines"][0]
        trips = write_times(folder, stored["stations"])
        print(f"{folder}: {({d: len(t) for d, t in trips.items()})} trips")


if __name__ == "__main__":
    command = sys.argv[1:2]
    if command == ["times"]:
        times(*sys.argv[2:])
    elif command == ["gsi"]:
        gsi(*sys.argv[2:])
    elif command == ["portal"]:
        portal(*sys.argv[2:])
    else:
        main(*sys.argv[1:])
