#!/usr/bin/env python3
"""Offline tests of the Kitakyushu Monorail's staged files (decision 1259):
the 13 stations in order and their kilometres, the line on its viaduct all
the way, the estimated day's trips against the operator's first and last
trains, headways and trips a day, the 2026 fares, Kikugaoka depot, and
Kokura Station's monorail portal (decision 1200) against the staged line.
Reads only files of this repository; no network, no OpenStreetMap, no
pyosmium.

    python3 -B -m unittest discover -s tools/fukuoka-map -p 'test_kitakyushu_monorail.py'
"""
import json
import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_kitakyushu_monorail as km  # noqa: E402

STAGED = os.path.join(HERE, "kitakyushu-monorail")
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))


def load(name, folder=STAGED):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def hhmm(seconds):
    return f"{seconds // 3600}:{seconds % 3600 // 60:02d}"


class StationsTests(unittest.TestCase):
    def setUp(self):
        self.system = load("kitakyushumonorail.json")
        self.line = self.system["lines"][0]
        self.stations = self.line["stations"]

    def test_thirteen_stations_in_order(self):
        self.assertEqual([s["name"] for s in self.stations], [s[1] for s in km.STATIONS])
        self.assertEqual(len(self.stations), 13)
        self.assertEqual(self.stations[0]["name"], "小倉")
        self.assertEqual(self.stations[-1]["name"], "企救丘")

    def test_codes_and_names(self):
        features = load("track_stations.geojson")["features"]
        self.assertEqual([f["properties"]["code"] for f in features], [f"KM{n:02d}" for n in range(1, 14)])
        names = load("station_names.json")["systems"][km.SYSTEM]
        for ja, zh, en, _ in km.STATIONS:
            self.assertEqual(names[zh], {"en": en, "ja": ja})
        # Traditional characters for N02's shinjitai.
        self.assertIn("德力公團前", names)
        self.assertIn("守恆", names)
        route = load("station_names.json")["routes"][km.SYSTEM][km.CHINESE_LINE]
        self.assertEqual(route, {"en": "Kitakyushu Monorail", "ja": "北九州モノレール小倉線"})

    def test_kilometres(self):
        d = [s["d"] for s in self.stations]
        self.assertEqual(d[0], 0.0)
        self.assertTrue(all(b > a for a, b in zip(d, d[1:])), d)
        self.assertLessEqual(abs(d[-1] - km.REAL_KM), km.REAL_KM * km.KM_TOLERANCE)
        for s, (_, _, _, official) in zip(self.stations, km.STATIONS):
            self.assertLessEqual(abs(s["d"] - official), km.STATION_KM_TOLERANCE, s["name"])

    def test_stations_on_the_shape(self):
        shape = [(p[1], p[0]) for p in self.line["shape"]]  # [lat, lon] → (lon, lat)
        self.assertEqual(shape[0], (self.stations[0]["lon"], self.stations[0]["lat"]))
        self.assertEqual(shape[-1], (self.stations[-1]["lon"], self.stations[-1]["lat"]))
        along, total = {shape[0]: 0.0}, 0.0
        for a, b in zip(shape, shape[1:]):
            total += km.metres(a, b)
            along.setdefault(b, total)
        for s in self.stations:
            self.assertIn((s["lon"], s["lat"]), along, s["name"])
            self.assertAlmostEqual(along[(s["lon"], s["lat"])] / 1000, s["d"], delta=0.002)
        lines = load("track_lines.geojson")["features"]
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0]["properties"]["lineKey"], "kitakyushumonorail|KM")
        self.assertEqual([[p[1], p[0]] for p in lines[0]["geometry"]["coordinates"]], self.line["shape"])

    def test_track_record(self):
        self.assertEqual(self.line["guideway"], "straddle")
        self.assertEqual(self.line["trainType"], "MONORAIL")
        self.assertEqual((self.line["beamWidthMm"], self.line["beamDepthMm"]), (850, 1500))
        self.assertEqual(self.line["maxSpeedKmh"], 65)
        self.assertEqual(self.line["rollingStock"]["sets"], 9)
        self.assertEqual(self.line["color"], "#3333FF")
        self.assertTrue(self.line["headway_estimated"])
        self.assertEqual(len(self.line["segs"]), 12)
        self.assertEqual(self.line["dwellSec"], [km.DWELL] * 13)

    def test_all_on_the_viaduct(self):
        structures = load("rail_structures.json")["structures"]
        self.assertTrue(structures)
        self.assertEqual({s["kind"] for s in structures}, {"bridge"})
        self.assertEqual({s["line"] for s in structures}, {"KM"})
        covered = sum(km.length(s["points"]) for s in structures) / 1000
        self.assertAlmostEqual(covered, self.stations[-1]["d"], delta=0.03)


class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.stations = load("kitakyushumonorail.json")["lines"][0]["stations"]
        self.times = load("kitakyushumonorail_times.json")
        self.sets = self.times["lines"]["KM"]["sets"]

    def test_file_says_estimated(self):
        self.assertTrue(self.times["estimated"])
        self.assertEqual(self.times["lines"]["KM"]["days"], ["土日祝", "平日", "平日", "平日", "平日", "平日", "土日祝"])
        self.assertEqual(self.times["lines"]["KM"]["holiday"], "土日祝")

    def test_staged_trips_are_the_generator_s(self):
        self.assertEqual(self.sets, km.day_trips(self.stations))

    def ends(self, day):
        north = [t for t in self.sets[day] if t[0] == 0]
        south = [t for t in self.sets[day] if t[0] == 12]
        return north, south

    def test_trips_a_day_each_way(self):
        for day, count in km.TRIPS_A_DAY.items():
            north, south = self.ends(day)
            self.assertEqual(len(north), count, day)
            self.assertEqual(len(south), count, day)
            self.assertEqual(len(self.times["lines"]["KM"]["kinds"][day]), 2 * count)

    def test_first_and_last_trains(self):
        for day in km.TRIPS_A_DAY:
            from_kokura, from_kikugaoka = self.ends(day)
            self.assertEqual(hhmm(from_kokura[0][1]), "6:07")
            self.assertEqual(hhmm(from_kokura[-1][1]), "24:00")
            self.assertEqual(hhmm(from_kikugaoka[0][1]), "5:45")
            self.assertEqual(hhmm(from_kikugaoka[-1][1]), "23:30")

    def test_headways(self):
        d = km.departures()
        kokura = d["平日"]["小倉"]
        peak = [b - a for a, b in zip(kokura, kokura[1:]) if km.hm("7:23") <= a < km.hm("8:54")]
        self.assertEqual(set(peak), {420})
        day = [b - a for a, b in zip(kokura, kokura[1:]) if km.hm("9:00") <= a < km.hm("21:50")]
        self.assertEqual(set(day), {600})
        late = [b - a for a, b in zip(kokura, kokura[1:]) if a >= km.hm("23:00")]
        self.assertEqual(set(late), {1200})
        kikugaoka = d["平日"]["企救丘"]
        self.assertEqual(hhmm(kikugaoka[kikugaoka.index(km.hm("6:56")) + 1]), "7:03")
        self.assertEqual([hhmm(t) for t in kikugaoka[-2:]], ["23:10", "23:30"])
        for day, ends in d.items():
            for end, times in ends.items():
                gaps = [b - a for a, b in zip(times, times[1:])]
                self.assertTrue(all(360 <= g <= 1200 for g in gaps), (day, end, gaps))
        weekend = d["土日祝"]["小倉"]
        self.assertNotIn(420, {b - a for a, b in zip(weekend, weekend[1:])})

    def test_end_to_end_and_order(self):
        for day, trips in self.sets.items():
            for trip in trips:
                calls = trip[0::2]
                self.assertIn(calls, (list(range(13)), list(range(12, -1, -1))))
                seconds = trip[1::2]
                self.assertTrue(all(b > a for a, b in zip(seconds, seconds[1:])))
                self.assertEqual(seconds[-1] - seconds[0], km.END_TO_END_SEC)

    def test_runs_between_stations(self):
        runs = km.run_seconds_between(self.stations)
        self.assertEqual(sum(runs) + km.DWELL * 11, 19 * 60)
        self.assertTrue(all(30 <= r <= 120 for r in runs), runs)
        mean_kmh = self.stations[-1]["d"] / (19 / 60)
        self.assertAlmostEqual(mean_kmh, 27.4, delta=1.0)  # 表定速度 27.4 km/h

    def test_fleet(self):
        for day, trips in self.sets.items():
            self.assertLessEqual(km.sets_needed(trips), km.ROLLING_STOCK["sets"], day)
        self.assertGreaterEqual(km.sets_needed(self.sets["平日"]), 7)


class FareTests(unittest.TestCase):
    def setUp(self):
        self.fares = load("kitakyushumonorail_fares.json")

    def test_staged_is_the_generator_s(self):
        self.assertEqual(self.fares, km.fares_record())

    def test_zones(self):
        self.assertEqual([z["adult"] for z in self.fares["zones"]], [200, 230, 290, 340, 380])
        self.assertEqual([z["child"] for z in self.fares["zones"]], [100, 120, 150, 170, 190])
        self.assertEqual(km.zone_of(1.0), 1)
        self.assertEqual(km.zone_of(1.1), 2)
        self.assertEqual(km.zone_of(3.0), 2)
        self.assertEqual(km.zone_of(8.8), 5)
        with self.assertRaises(ValueError):
            km.zone_of(9.1)

    def test_from_kokura(self):
        expected = {"平和通": 200, "旦過": 200, "香春口三萩野": 230, "片野": 230, "城野": 290, "北方": 290,
                    "競馬場前": 290, "守恒": 340, "徳力公団前": 340, "徳力嵐山口": 380, "志井": 380, "企救丘": 380}
        for station, yen in expected.items():
            self.assertEqual(km.fare("小倉", station), yen, station)
        self.assertEqual(km.fare("企救丘", "小倉", child=True), 190)

    def test_matrix(self):
        adult = self.fares["adult"]
        self.assertEqual(len(adult), 13)
        for a in range(13):
            self.assertEqual(adult[a][a], 0)
            for b in range(13):
                self.assertEqual(adult[a][b], adult[b][a])
        pairs = {tuple(p) for p in self.fares["hundredYenPairs"]}
        self.assertTrue(all((n, n + 1) in pairs for n in range(12)))
        self.assertIn((0, 2), pairs)  # Kokura–Tanga
        self.assertEqual(len(pairs), 13)


class DepotTests(unittest.TestCase):
    def setUp(self):
        self.depot = load("depot.json")
        self.stations = load("kitakyushumonorail.json")["lines"][0]["stations"]

    def test_where(self):
        end = self.stations[-1]
        self.assertEqual(self.depot["end"], "企救丘")
        self.assertEqual(self.depot["osmArea"], 687710735)
        self.assertTrue(km._in_ring(self.depot["centre"], self.depot["area"]))
        self.assertLess(self.depot["metresFromStation"], 400)
        # East of the station (study 47: east, between it and JR's Hitahikosan Line).
        self.assertTrue(20 <= self.depot["bearingFromStationDeg"] <= 120, self.depot["bearingFromStationDeg"])
        self.assertLess(km.metres(self.depot["junction"], (end["lon"], end["lat"])), 50)

    def test_lead_and_yard(self):
        self.assertGreater(self.depot["leadMetres"], 300)
        self.assertLess(self.depot["leadMetres"], 2000)
        self.assertLess(self.depot["spiralFootToYardM"], 30)
        self.assertGreaterEqual(self.depot["storageTracksInArea"], 3)
        self.assertTrue(any(r.get("inShed") for r in self.depot["storage"]))
        self.assertEqual(len(self.depot["leads"]), 2)
        self.assertEqual((self.depot["leadGradePermille"], self.depot["leadRadiusM"]), (47, 50))
        self.assertEqual((self.depot["setsInService"], self.depot["capacitySets"]), (9, 10))


class PortalTests(unittest.TestCase):
    def setUp(self):
        self.portal = load("kokura_portal.json")
        self.shape = load("track_lines.geojson")["features"][0]["geometry"]["coordinates"]

    def test_record_is_reproducible(self):
        fukuoka = load("track_lines.geojson", os.path.join(ROOT, "RailwayGameApp", "Resources", "MapPacks", "fukuoka"))
        again = km.portal_record(self.shape, self.portal["osmWays"], fukuoka)
        for key in ("beams", "staged", "osm", "docking", "alone", "nearestToLandmark"):
            self.assertEqual(again[key], self.portal[key], key)

    def test_model_measured(self):
        measured = self.portal["glb"]["measured"]
        self.assertEqual(measured["beamU"], km.PORTAL_MODEL["beamU"])
        self.assertEqual(measured["beamV"], km.PORTAL_MODEL["beamV"])
        self.assertEqual(measured["island"], {k: km.PORTAL_MODEL["island"][k] for k in ("u", "v")})

    def test_frame_round_trip(self):
        for u, v in ((-97.738, -101.016), (-83.596, -4.618), (0.0, 0.0)):
            lon, lat = km.lonlat_of(*km.enu_of_uv(u, v))
            back = km.uv_of(*km.enu_of(lon, lat))
            self.assertAlmostEqual(back[0], u, places=4)
            self.assertAlmostEqual(back[1], v, places=4)
        # The beams run along v: 14.036° east of north.
        a = km.lonlat_of(*km.enu_of_uv(-97.738, -101.016))
        b = km.lonlat_of(*km.enu_of_uv(-97.738, -4.618))
        self.assertAlmostEqual(km._bearing(a, b), 14.036, delta=0.05)

    def test_staged_line_runs_through_the_portal_on_a_beam(self):
        staged = self.portal["staged"]
        self.assertTrue(staged["kokuraPoint"]["onIsland"])
        for name in ("modelCut", "portalFace", "islandSouth"):
            self.assertLess(abs(staged["offsetFromItsBeam"][name]), 0.25, name)
        self.assertLess(abs(staged["skewDeg"]), 1.0)

    def test_osm_tracks_on_the_beams(self):
        offsets = [o for way in self.portal["osm"].values() for o in way.values() if o is not None]
        self.assertGreaterEqual(len(offsets), 6)
        half = (km.PORTAL_MODEL["beamU"][1] - km.PORTAL_MODEL["beamU"][0]) / 2
        for o in offsets:
            self.assertLess(abs(abs(o) - half), 0.5, o)

    def test_docking_heights(self):
        dock = self.portal["docking"]
        self.assertEqual(dock, km.docking())
        # Decision 1200's placement: the model stretched 13.2875 / 12.3 under its rails.
        self.assertAlmostEqual(dock["beamTop"], 12.0 * 13.2875 / 12.3, places=3)
        self.assertAlmostEqual(dock["monorailDrawnRails"], dock["beamTop"] - km.GAME["runningSurface"], places=3)
        self.assertAlmostEqual(dock["portalTop"], 18.6 + 13.2875 - 12.3, places=3)
        self.assertGreater(dock["clearOverRoof"], 2.0)
        self.assertGreater(dock["roomOverRails"], km.GAME["trackAbove"])
        self.assertLess(dock["portalBottom"], dock["beamTop"] - 1.5)
        self.assertLess(abs(dock["sillOverIsland"]), 0.2)
        self.assertAlmostEqual(dock["beamSpacing"], 14.142, places=3)
        self.assertAlmostEqual(dock["spacingShortOfModel"], 14.142 - 11.0, places=3)
        alone = self.portal["alone"]
        self.assertAlmostEqual(alone["modelBeamUnderGameBeam"], 1.6, places=3)
        self.assertAlmostEqual(alone["monorailRailHeightForLandmark"], 10.7, places=3)

    def test_stretch_matches_the_game(self):
        # StationLandmarkPlace.stood: under the model's rails scaled, over them shifted.
        self.assertEqual(km.stretched(5.0), 5.0)
        self.assertAlmostEqual(km.stretched(6.15, drawn=13.2875), 6.15 * 13.2875 / 12.3)
        self.assertAlmostEqual(km.stretched(20.0, drawn=13.2875), 20.9875)
        self.assertEqual(km.stretched(20.0, drawn=12.0), 20.0)

    def test_landmark_follows_the_shinkansen(self):
        near = self.portal["nearestToLandmark"]
        self.assertEqual(next(iter(near)), "sanyoshinkansen|SY")
        self.assertGreater(near["kitakyushumonorail|KM"], near["sanyoshinkansen|SY"])


class SourcesTests(unittest.TestCase):
    def setUp(self):
        with open(os.path.join(HERE, "kitakyushu_monorail_sources.json"), encoding="utf-8") as f:
            self.sources = json.load(f)

    def test_inputs_and_decision(self):
        self.assertEqual(self.sources["decision"], 1259)
        self.assertEqual(self.sources["staged"], "tools/fukuoka-map/kitakyushu-monorail")
        for name, record in self.sources["inputs"].items():
            self.assertEqual(len(record["sha256"]), 64, name)
            self.assertTrue(record["licence"])

    def test_line_summary(self):
        line = self.sources["line"]
        stations = load("kitakyushumonorail.json")["lines"][0]["stations"]
        self.assertEqual(line["km"], stations[-1]["d"])
        self.assertEqual(line["trips"], {"平日": 212, "土日祝": 202})
        self.assertEqual(line["endToEndSec"], 1140)
        self.assertAlmostEqual(line["viaductKm"], line["km"], delta=0.03)
        self.assertIsInstance(line["forcedBridgeWays"], list)

    def test_gsi_measurement(self):
        gsi = self.sources["gsi"]
        self.assertEqual(gsi["layer"], "RailCL")
        self.assertEqual(gsi["matched"], gsi["samples"])
        self.assertGreater(gsi["samples"], 300)
        self.assertLess(gsi["p95M"], 5.0)
        self.assertLess(gsi["maxM"], 10.0)
        self.assertGreater(gsi["railstate"].get("橋・高架", 0), 0.8 * gsi["samples"])

    def test_files_listed(self):
        for name, size in self.sources["files"].items():
            self.assertEqual(os.path.getsize(os.path.join(STAGED, name)), size, name)


if __name__ == "__main__":
    unittest.main()
