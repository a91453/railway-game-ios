#!/usr/bin/env python3
"""The Kansai map's staged lines (decision 1257): the files
`build_kansai_lines.py` wrote agree with the specifications, each
portal's approach meets decision 1245's place running the portal's way,
and each check finds what it is there to find, on a copy of the staged
files with one thing wrong.

Standard library only; nothing is fetched.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import copy
import json
import os
import shutil
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402
import snap_kansai_to_gsi as snap  # noqa: E402


def rewrite(folder, name, change):
    path = os.path.join(folder, name)
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    change(doc)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


class Staged(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.names = kc.region_ids()
        cls.catalog = kc.portal_catalog()
        cls.lines = kc.load("kansai_lines.json")
        cls.region = kc.load("kansai_region.json")
        cls.sources = kc.load("kansai_sources.json")

    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.folder)
        self.staged = os.path.join(self.folder, "staged")
        shutil.copytree(kc.STAGED, self.staged)

    def found(self, problems, phrase):
        self.assertTrue(any(phrase in p for p in problems), f"nothing says {phrase!r}: {problems}")

    def system(self, system, change):
        """Every staged check after `change` to a system's file."""
        rewrite(os.path.join(self.staged, system), f"{system}.json", change)
        return kc.check_staged(self.lines, self.region, self.staged)

    def line(self, system, line_id):
        doc = kc.load(f"{system}.json", os.path.join(self.staged, system))
        return next(l for l in doc["lines"] if l["id"] == line_id)

    # MARK: Everything as committed

    def test_every_file_agrees(self):
        self.assertEqual(kc.check_all(), [])

    def test_the_copy_agrees_too(self):
        self.assertEqual(kc.check_staged(self.lines, self.region, self.staged), [])
        self.assertEqual(kc.check_shared_stations(self.lines, self.staged), [])
        self.assertEqual(kc.check_approaches(self.lines, self.region, self.catalog, self.staged), [])
        self.assertEqual(kc.check_patterns(self.lines, self.staged), [])
        self.assertEqual(kc.check_sources(self.lines, self.sources, self.staged), [])

    def test_each_system_has_the_games_five_files(self):
        for system in kc.staged_systems(self.lines):
            names = sorted(os.listdir(os.path.join(kc.STAGED, system)))
            self.assertEqual(names, sorted([f"{system}.json", "rail_structures.json", "station_names.json",
                                            "track_lines.geojson", "track_stations.geojson"]))
            doc = kc.load(f"{system}.json", os.path.join(kc.STAGED, system))
            self.assertIn("OpenStreetMap", doc["source_notes"])
            self.assertIn("国土数値情報", doc["source_notes"])
            for line in doc["lines"]:
                # The fields the game's real-railway files have.
                for field in ("id", "name", "color", "peakHeadwaySec", "offpeakHeadwaySec", "headway_estimated", "gaugeMm",
                              "loadingGauge", "electrification", "maxSpeedKmh", "singleTrack", "stations", "shape", "segs",
                              "dwellSec"):
                    self.assertIn(field, line, (system, line["id"], field))
                for station in line["stations"]:
                    self.assertEqual(sorted(station), ["d", "lat", "lon", "name"])

    def test_the_lines_measure_as_the_real_lines_do(self):
        measured = {(m["system"], m["id"]): m for m in kc.measured(self.lines)}
        self.assertEqual(sum(m["stations"] for m in measured.values()), 308)
        # Each within 1 % of the length the line's own sources give.
        for m in measured.values():
            self.assertTrue(m["againstReal"], m["id"])
            for real in m["againstReal"]:
                self.assertLess(abs(real["measuredKm"] - real["realKm"]), real["realKm"] * 0.01, (m["id"], real))
        # The Shinkansen west of Shin-Osaka is half tunnels (the Rokko
        # Tunnel) and the Midosuji Line a subway but for its north end.
        self.assertGreater(measured["sanyoshinkansen", "SYK"]["tunnelKm"], 15)
        self.assertGreater(measured["osakametro", "M"]["tunnelKm"], 19)
        self.assertGreater(measured["osakametro", "M"]["viaductKm"], 4)
        self.assertGreater(measured["jrwest", "O"]["viaductKm"], 15)
        # A local train round the Osaka Loop takes some 40 minutes.
        self.assertTrue(34 * 60 <= measured["jrwest", "O"]["endToEndSec"] <= 46 * 60, measured["jrwest", "O"]["endToEndSec"])
        for m in measured.values():
            self.assertAlmostEqual(m["tunnelKm"] + m["viaductKm"] + m["groundKm"], m["km"], delta=0.02)

    def test_hanshin_and_kintetsu_interchanges(self):
        main = self.line("hanshin", "HS")
        namba = self.line("hanshin", "HSN")
        nara = self.line("kintetsu", "A")
        for line in (main, namba, nara):
            self.assertEqual(line["gaugeMm"], 1435)
        self.assertEqual([s["name"] for s in main["stations"][7:9]], ["大物", "尼崎"])
        self.assertEqual([s["name"] for s in namba["stations"][:2]], ["尼崎", "大物"])
        self.assertEqual(namba["stations"][6]["name"], "西九條")
        self.assertIn("西九條", [s["name"] for s in self.line("jrwest", "O")["stations"]])
        self.assertEqual([s["name"] for s in nara["stations"][:7]],
                         ["大阪難波", "近鐵日本橋", "大阪上本町", "鶴橋", "今里", "布施", "河內永和"])
        self.assertEqual(nara["stations"][-1]["name"], "近鐵奈良")
        for field in ("name", "lat", "lon"):
            self.assertEqual(namba["stations"][-1][field], nara["stations"][0][field])

    def test_keihan_and_nankai_interchanges(self):
        main = self.line("keihan", "KH")
        branch = self.line("keihan", "KHN")
        south = self.line("nankai", "NK")
        airport = self.line("nankai", "NKA")
        self.assertEqual([l["gaugeMm"] for l in (main, branch, south, airport)], [1435, 1435, 1067, 1067])
        self.assertEqual([s["name"] for s in main["stations"][:4]], ["淀屋橋", "北濱", "天滿橋", "京橋"])
        self.assertEqual([s["name"] for s in main["stations"][-3:]], ["三條", "神宮丸太町", "出町柳"])
        self.assertEqual([s["name"] for s in branch["stations"]], ["中之島", "渡邊橋", "大江橋", "浪花橋", "天滿橋"])
        self.assertEqual([s["name"] for s in south["stations"][:3]], ["難波", "新今宮", "天下茶屋"])
        self.assertEqual(south["stations"][-1]["name"], "和歌山市")
        self.assertEqual(self.line("jrwest", "R")["stations"][-1]["name"], "和歌山")
        self.assertEqual([s["name"] for s in airport["stations"]], ["泉佐野", "臨空城", "關西機場"])

        def point(line, name):
            station = next(s for s in line["stations"] if s["name"] == name)
            return station["lon"], station["lat"]

        self.assertEqual(point(south, "泉佐野"), point(airport, "泉佐野"))
        self.assertLess(kg.metres(point(main, "天滿橋"), point(branch, "天滿橋")), 20)
        metro, loop = self.line("osakametro", "M"), self.line("jrwest", "O")
        for line, other, name in ((main, metro, "淀屋橋"), (main, loop, "京橋"),
                                  (south, metro, "難波"), (south, loop, "新今宮")):
            self.assertLess(kg.metres(point(line, name), point(other, name)), 400, name)
        jr = self.line("jrwest", "S")
        for name in ("臨空城", "關西機場"):
            self.assertLess(kg.metres(point(airport, name), point(jr, name)), 40, name)
        # Separate platforms at both ends, one railway across the bridge.
        jr_shape = [(lon, lat) for lat, lon in jr["shape"]]
        shared = [(lon, lat) for lat, lon in airport["shape"] if 135.2454 <= lon <= 135.3005]
        self.assertGreater(kg.length(shared), 6000)
        self.assertLess(max(kg.project(jr_shape, p)["offset"] for p in shared), 6)

    def test_the_ring_is_a_ring(self):
        ring = self.line("jrwest", "O")
        self.assertTrue(ring["loop"])
        self.assertEqual(ring["shape"][0], ring["shape"][-1])
        self.assertEqual(len(ring["segs"]), len(ring["stations"]))
        self.assertEqual((ring["stations"][0]["name"], ring["stations"][-1]["name"]), ("天王寺", "新今宮"))
        self.assertGreater(ring["loopLen"], ring["stations"][-1]["d"] + 1)
        other = self.line("jrwest", "A")
        self.assertNotIn("loop", other)
        self.assertEqual(len(other["segs"]), len(other["stations"]) - 1)

    def test_shin_osaka_is_one_place_on_both_shinkansen(self):
        west = self.line("sanyoshinkansen", "SYK")["stations"][-1]
        east = self.line("tokaidoshinkansen", "TK")["stations"][0]
        self.assertEqual((west["name"], east["name"]), ("新大阪", "新大阪"))
        self.assertLess(kg.metres((west["lon"], west["lat"]), (east["lon"], east["lat"])), 50)

    # MARK: A staged line with one thing wrong

    def test_a_station_off_its_line(self):
        def move(doc):
            doc["lines"][0]["stations"][1]["lat"] += 0.0002
        self.found(self.system("hankyu", move), "m off its line")

    def test_a_station_off_the_map(self):
        def move(doc):
            doc["lines"][0]["stations"][0]["lon"] = 134.9
        self.found(self.system("sanyoshinkansen", move), "新神戶: off the map")

    def test_stations_out_of_order_or_missing(self):
        def swap(doc):
            stations = doc["lines"][0]["stations"]
            stations[1], stations[2] = stations[2], stations[1]
        self.found(self.system("osakametro", swap), "not the specification's, in order")
        self.setUp()
        self.found(self.system("osakametro", lambda doc: doc["lines"][0]["stations"].pop()), "not the specification's, in order")

    def test_distances_that_do_not_grow(self):
        def flat(doc):
            doc["lines"][0]["stations"][2]["d"] = doc["lines"][0]["stations"][1]["d"]
        self.found(self.system("hankyu", flat), "do not grow from 0")

    def test_a_ring_whose_last_station_fell_on_its_first(self):
        # What moving the Osaka Loop onto GSI's track did (it knows no
        # rings): Shin-Imamiya put where the line ends, at Tennoji.
        def fall(doc):
            ring = doc["lines"][1]
            last, first = ring["stations"][-1], ring["stations"][0]
            last["d"], last["lat"], last["lon"] = ring["loopLen"], first["lat"], first["lon"]
            ends = [s["d"] for s in ring["stations"]] + [ring["loopLen"]]
            run = next(s for _, s in kc.sections(self.lines) if s["lineID"] == "O")["run"]
            ring["segs"] = [{"run": kc.run_seconds(b - a, run)} for a, b in zip(ends, ends[1:])]
        self.found(self.system("jrwest", fall), "O: two of its stations are less than 0.2 km apart")

    def test_a_ring_left_open(self):
        self.found(self.system("jrwest", lambda doc: doc["lines"][1]["shape"].pop()), "O:")
        self.setUp()
        self.found(self.system("jrwest", lambda doc: doc["lines"][1].pop("loop")), "a ring says so")
        self.setUp()
        self.found(self.system("jrwest", lambda doc: doc["lines"][0].update(loop=True)), "A: a ring says so")

    def test_a_length_far_from_the_lines_own(self):
        def stretch(doc):
            line = doc["lines"][0]
            for station in line["stations"]:
                station["d"] = round(station["d"] * 1.05, 4)
        self.found(self.system("osakametro", stretch), "the line's own is 24.5")

    def test_running_times_not_worked_out_from_the_distances(self):
        def slow(doc):
            doc["lines"][0]["segs"][0]["run"] += 1
        self.found(self.system("hankyu", slow), "not worked out from its distances")
        self.setUp()
        self.found(self.system("hankyu", lambda doc: doc["lines"][0]["segs"].pop()), "a run for each stretch")

    def test_fields_that_are_not_the_specifications(self):
        self.found(self.system("hankyu", lambda doc: doc["lines"][0].update(color="#000000")), "name or colour")
        self.setUp()
        self.found(self.system("hankyu", lambda doc: doc["lines"][0].update(gaugeMm=1067)), "its gaugeMm")
        self.setUp()
        self.found(self.system("hankyu", lambda doc: doc["lines"][0].update(peakHeadwaySec=60)), "headways are not")
        self.setUp()
        self.found(self.system("jrwest", lambda doc: doc["lines"][1].update(headway_estimated=True)), "unless the operator's own")
        self.setUp()
        self.found(self.system("hankyu", lambda doc: doc.update(system="HANSHIN")), "names another system")
        self.setUp()
        self.found(self.system("jrwest", lambda doc: doc["lines"].reverse()), "its lines are not the specification's")

    def test_a_systems_files_that_disagree(self):
        folder = os.path.join(self.staged, "osakametro")
        rewrite(folder, "track_lines.geojson", lambda doc: doc["features"][0]["geometry"]["coordinates"].pop())
        rewrite(folder, "track_stations.geojson", lambda doc: doc["features"][0]["properties"].update(code="M10"))
        rewrite(folder, "station_names.json", lambda doc: doc["systems"]["osakametro"]["梅田"].update(en="Umeda Station"))
        rewrite(folder, "rail_structures.json", lambda doc: doc["structures"][0].update(kind="cutting"))
        problems = kc.check_staged(self.lines, self.region, self.staged)
        for phrase in ("track_lines.geojson has another line", "codes are not the specification's",
                       "梅田: station_names.json has other names", "a tunnel or a bridge of its system"):
            self.found(problems, phrase)

    def test_a_tunnel_that_is_not_on_the_line(self):
        def away(doc):
            for point in doc["structures"][0]["points"]:
                point[1] += 0.001
        rewrite(os.path.join(self.staged, "hankyu"), "rail_structures.json", away)
        self.found(kc.check_staged(self.lines, self.region, self.staged), "is not on the line")

    def test_a_missing_file(self):
        os.remove(os.path.join(self.staged, "hankyu", "station_names.json"))
        self.found(kc.check_staged(self.lines, self.region, self.staged), "hankyu:")

    def test_shin_osaka_in_two_places(self):
        def move(doc):
            doc["lines"][0]["stations"][0]["lat"] += 0.01
        rewrite(os.path.join(self.staged, "tokaidoshinkansen"), "tokaidoshinkansen.json", move)
        self.found(kc.check_shared_stations(self.lines, self.staged), "新大阪: SYK's and TK's are")

    # MARK: The portals

    def approaches(self, change=None):
        if change:
            rewrite(self.staged, "portal_approaches.json", change)
        return kc.check_approaches(self.lines, self.region, self.catalog, self.staged)

    def test_each_approach_meets_its_portal(self):
        """Decision 1245's places are on the staged track: the end of
        each approach lies on the portal, the track runs the portal's way
        there, in a tunnel, at the speed the portal hands trains over at."""
        stored = {a["portal"]: a for a in kc.load("portal_approaches.json", kc.STAGED)["approaches"]}
        self.assertEqual(sorted(stored), ["portal-sanyo-kansai", "portal-tokaido-central"])
        by_id = {p["id"]: p for p in self.catalog}
        for name, approach in stored.items():
            portal = by_id[name]
            points = [tuple(p) for p in approach["points"]]
            outward = approach["end"] == "end"
            end = points[-1] if outward else points[0]
            self.assertLess(kg.metres(end, kc.portal_point(portal)), 5.0, name)
            heading = kg.heading_at(points, kg.length(points) if outward else 0.0)
            self.assertLess(kg.turn(heading, portal["headingDegrees"]), 2.0, name)
            self.assertEqual(approach["maxSpeedKmh"], portal["handoverSpeedLimitKmh"], name)
            self.assertIsNotNone(approach["tunnelAtPortal"], name)
            self.assertTrue(all(kg.inside(self.region["extent"], p) for p in points), name)
            self.assertIn(approach["system"], portal["systemIDs"])
        # Kobe Tunnel is some 7.97 km long (decision 1245), and the
        # portal is in it, between Shin-Kobe and the map's west edge.
        west = stored["portal-sanyo-kansai"]
        self.assertEqual((west["station"], west["stationCode"], west["end"]), ("新神戶", "SY18", "start"))
        self.assertAlmostEqual(west["tunnelAtPortal"]["km"], 7.97, delta=0.1)
        east = stored["portal-tokaido-central"]
        self.assertEqual((east["station"], east["stationCode"], east["end"]), ("米原", "TK15", "end"))
        self.assertTrue(2.0 < east["tunnelAtPortal"]["km"] < 3.5)

    def test_line_and_approach_are_one_track_from_portal_to_portal(self):
        """Portal, Shin-Kobe, Shin-Osaka, Kyoto, Maibara, portal: each
        piece begins where the one before it ended, the Shinkansen runs
        east all the way, and no piece doubles back."""
        stored = {a["portal"]: a for a in kc.load("portal_approaches.json", kc.STAGED)["approaches"]}
        west = [tuple(p) for p in stored["portal-sanyo-kansai"]["points"]]
        east = [tuple(p) for p in stored["portal-tokaido-central"]["points"]]
        sanyo = [(p[1], p[0]) for p in self.line("sanyoshinkansen", "SYK")["shape"]]
        tokaido = [(p[1], p[0]) for p in self.line("tokaidoshinkansen", "TK")["shape"]]
        self.assertEqual(west[-1], sanyo[0])
        self.assertLess(kg.metres(sanyo[-1], tokaido[0]), 50)
        self.assertEqual(tokaido[-1], east[0])
        whole = west + sanyo[1:] + tokaido + east[1:]
        self.assertLess(whole[0][0], whole[-1][0])
        # 4.2 + 32.6 + 107.0 + 14.3 km.
        self.assertAlmostEqual(kg.length(whole) / 1000, 158.1, delta=0.5)
        for piece in (west, sanyo, tokaido, east):
            # (A step of a metre or so over a few metres of
            # OpenStreetMap's track is not a turn of the line.)
            turns = [kg.turn(kg.bearing(a, b), kg.bearing(b, c)) for a, b, c in zip(piece, piece[1:], piece[2:])
                     if kg.metres(a, b) > 10 and kg.metres(b, c) > 10]
            self.assertLess(max(turns), 15.0)

    def test_an_approach_that_ends_short_of_its_portal(self):
        def shorten(doc):
            doc["approaches"][1]["points"] = doc["approaches"][1]["points"][:-3]
        problems = self.approaches(shorten)
        self.found(problems, "portal-tokaido-central: the approach ends")
        self.found(problems, "km long, not")

    def test_an_approach_running_the_wrong_way(self):
        def turn(doc):
            # The same track, told as the other end of its line.
            doc["approaches"][0]["points"].reverse()
        problems = self.approaches(turn)
        self.found(problems, "portal-sanyo-kansai: the approach ends")
        self.found(problems, "does not begin at 新神戶")

    def test_an_approach_bent_at_the_portal(self):
        def bend(doc):
            points = doc["approaches"][1]["points"]
            points[-1] = [points[-1][0], points[-1][1] + 0.00012]
            points[-2] = [points[-1][0] - 0.0001, points[-1][1] - 0.004]
        self.found(self.approaches(bend), "portal-tokaido-central: the line runs")

    def test_an_approach_in_the_open_at_a_portal_that_names_a_tunnel(self):
        self.found(self.approaches(lambda doc: doc["approaches"][0].update(tunnelAtPortal=None)),
                   "names a tunnel and the track there is in the open")

    def test_an_approach_whose_tunnels_stop_before_the_portal(self):
        def drop(doc):
            doc["approaches"][1]["structures"] = [s for s in doc["approaches"][1]["structures"] if s["kind"] != "tunnel"]
        self.found(self.approaches(drop), "none of its tunnels reaches the portal")

    def test_an_approach_at_another_speed(self):
        self.found(self.approaches(lambda doc: doc["approaches"][0].update(maxSpeedKmh=300)), "275")

    def test_an_approach_of_another_line_or_none(self):
        self.found(self.approaches(lambda doc: doc["approaches"][0].update(line="TK")), "another line's")
        self.setUp()
        self.found(self.approaches(lambda doc: doc["approaches"].pop()), "an approach for each portal")
        self.setUp()
        os.remove(os.path.join(self.staged, "portal_approaches.json"))
        self.found(self.approaches(), "portal_approaches.json:")

    def test_an_approach_torn_from_its_line(self):
        def tear(doc):
            doc["approaches"][1]["points"][0][1] += 0.0005
        self.found(self.approaches(tear), "does not begin at 米原")

    def test_a_portal_that_moved_in_the_game(self):
        # Were decision 1245's place to change, the staged track would
        # no longer meet it.
        catalog = copy.deepcopy(self.catalog)
        next(p for p in catalog if p["id"] == "portal-sanyo-kansai")["latitude"] += 5_000
        self.found(kc.check_approaches(self.lines, self.region, catalog, self.staged), "portal-sanyo-kansai: the approach ends")
        catalog = copy.deepcopy(self.catalog)
        next(p for p in catalog if p["id"] == "portal-tokaido-central")["headingDegrees"] = 120
        self.found(kc.check_approaches(self.lines, self.region, catalog, self.staged), "the portal 120°")

    # MARK: Which trains call where

    def patterns(self, change):
        rewrite(self.staged, "service_patterns.json", change)
        return kc.check_patterns(self.lines, self.staged)

    def test_the_calls_of_each_kind_of_train(self):
        stored = kc.load("service_patterns.json", kc.STAGED)["lines"]
        calls = {(key, tier["ja"]): tier["calls"] for key, line in stored.items() for tier in line["tiers"]}
        # Shin-Osaka is one call under the Sanyo's code.
        self.assertEqual(calls[("shinkansen", "のぞみ")], ["SY18", "SY19", "TK16"])
        self.assertEqual(calls[("shinkansen", "こだま")], ["SY18", "SY19", "TK16", "TK15"])
        # The Special Rapid from Kyoto to Kobe.
        self.assertEqual(calls[("jr-kyoto-kobe", "新快速")],
                         ["JR-A31", "JR-A38", "JR-A46", "JR-A47", "JR-A49", "JR-A54", "JR-A61", "JR-A63"])
        self.assertEqual(len(calls[("jr-kyoto-kobe", "普通")]), 33)
        self.assertEqual(len(calls[("osaka-loop", "普通")]), 19)
        self.assertEqual(calls[("keihan-main-oto", "特急")],
                         [f"KH{n:02d}" for n in (1, 2, 3, 4, 21, 24, 28, 30, 37, 39, 40, 42)])
        for tier in ("空港急行", "特急ラピート"):
            self.assertEqual(calls[("nankai-airport", tier)], ["NK30", "NK31", "NK32"])
        self.assertEqual(calls[("midosuji", "区間運転")], [f"M{n}" for n in range(13, 24)])
        # Each faster kind of Hankyu train calls at fewer stations.
        hankyu = [len(calls[("hankyu-kyoto", name)]) for name in ("特急", "通勤特急", "準特急", "急行", "準急", "普通")]
        self.assertEqual(hankyu, sorted(hankyu))
        self.assertEqual(hankyu[-1], 28)
        for tier in ("特急", "準急", "普通"):
            self.assertEqual((calls[("hankyu-kyoto", tier)][0], calls[("hankyu-kyoto", tier)][-1]), ("HK-01", "HK-86"))

    def test_calls_out_of_shape(self):
        self.found(self.patterns(lambda doc: doc["lines"]["midosuji"]["tiers"][0]["calls"].reverse()), "not in the line's order")
        self.setUp()
        self.found(self.patterns(lambda doc: doc["lines"]["midosuji"]["tiers"][0]["calls"].pop()), "it calls at every station")
        self.setUp()
        self.found(self.patterns(lambda doc: doc["lines"]["midosuji"]["tiers"][0]["calls"].append("M99")), "does not have")
        self.setUp()
        self.found(self.patterns(lambda doc: doc["lines"]["shinkansen"]["tiers"][0]["calls"].append("TK15")),
                   "its calls are not the specification's")
        self.setUp()
        self.found(self.patterns(lambda doc: doc["lines"]["shinkansen"]["tiers"].pop()), "kinds of train are not")
        self.setUp()
        self.found(self.patterns(lambda doc: doc["lines"]["hankyu-kyoto"]["tiers"][0].update(calls=["HK-01"])), "fewer than two")

    # MARK: Where it all came from

    def test_the_record_of_sources(self):
        sources = self.sources
        self.assertEqual((sources["task"], sources["decision"]), ("KANSAI-DAY2-PACK-AND-CORE-LINES-PIPELINE", 1257))
        self.assertEqual(len(sources["inputs"]), 3)
        licences = " ".join(source["licence"] for source in sources["inputs"].values())
        self.assertIn("ODbL", licences)
        self.assertIn("CC BY 4.0", licences)
        self.assertRegex(sources["newestTrackEdit"], r"^20\d\d-\d\d-\d\dT")
        # Keep the original budget for the first seven systems and
        # common files. Each GSI-aligned railway stages under 85 kB.
        files = sources["files"]
        self.assertLess(sum(n for path, n in files.items() if not path.startswith(("keihan/", "nankai/"))), 500_000)
        for system in ("keihan", "nankai"):
            self.assertLess(sum(n for path, n in files.items() if path.startswith(system + "/")), 85_000)

    def test_a_record_that_fell_behind_the_files(self):
        def changed(change):
            sources = copy.deepcopy(self.sources)
            change(sources)
            return kc.check_sources(self.lines, sources, self.staged)

        self.found(changed(lambda s: s["files"].update({"hankyu/hankyu.json": 1})), "files are not the staged files")
        self.found(changed(lambda s: s["files"].pop("pack_header.json")), "files are not the staged files")
        self.found(changed(lambda s: s["lines"][0].update(km=99)), "not what the staged lines measure")
        self.found(changed(lambda s: s["approaches"][0].update(km=1)), "portal-sanyo-kansai is not the staged approach")
        self.found(changed(lambda s: s["approaches"].pop()), "lists each staged approach")
        self.found(changed(lambda s: s["inputs"]["kansai.pbf"].update(sha256="2f2e")), "no sha256")
        self.found(changed(lambda s: s["systemInputs"]["hanshin"]["inputs"]["kansai.pbf"].update(sha256="bad")), "no sha256")
        self.found(changed(lambda s: s["systemInputs"]["kintetsu"].update(newestTrackEdit="")), "disagree on OpenStreetMap")
        rewrite(os.path.join(self.staged, "hankyu"), "hankyu.json", lambda doc: doc.update(extra=1))
        self.found(kc.check_sources(self.lines, self.sources, self.staged), "files are not the staged files")


class OntoGSIsTrack(unittest.TestCase):
    """`snap_kansai_to_gsi.py`: when a system's lines are moved, and what
    is put right afterwards."""

    @classmethod
    def setUpClass(cls):
        cls.lines = kc.load("kansai_lines.json")
        cls.sources = kc.load("kansai_sources.json")

    @staticmethod
    def report(name="SY", fallback=0, gaps=0, worst=0.9, turn=5.0):
        return {"lines": [{"id": name, "lineKey": f"x|{name}",
                           "match": {"total_probes": 700, "matched_probes": 700 - fallback, "fallback_probes": fallback,
                                     "gap_jumps": gaps},
                           "before": {"median_m": 2.2, "p95_m": 4.5, "max_m": 17.1, "max_turn_deg": 6.9},
                           "after": {"median_m": 0.1, "p95_m": 0.5, "max_m": worst, "max_turn_deg": turn},
                           "bridge_recovery": {"recovered_count": 3}}]}

    def test_a_clean_measurement_is_moved(self):
        self.assertEqual(snap.refusals(self.report(), [{"lineID": "SY"}]), [])
        self.assertEqual(len(snap.refusals(self.report(worst=snap.CLEAN_MAX_M, turn=snap.CLEAN_TURN_DEG), [])), 2)

    def test_what_keeps_a_system_on_openstreetmaps_track(self):
        open_line = [{"lineID": "SY"}]
        self.assertIn("missing at 4 of 700", snap.refusals(self.report(fallback=4), open_line)[0])
        self.assertIn("missing at 1 of 700", snap.refusals(self.report(gaps=1), open_line)[0])
        self.assertIn("22.9 m", snap.refusals(self.report(worst=22.9), open_line)[0])
        self.assertIn("63°", snap.refusals(self.report(turn=63.0), open_line)[0])
        self.assertIn("a ring", snap.refusals(self.report("O"), [{"lineID": "O", "closed": True}])[0])
        self.assertEqual(len(snap.refusals(self.report(fallback=2, worst=52.0, turn=18.0), open_line)), 3)

    def test_a_branch_and_its_main_line_move_together_or_neither_moves(self):
        for system, main, branch in (("hanshin", "HS", "HSN"), ("keihan", "KH", "KHN"), ("nankai", "NK", "NKA")):
            sections = kc.staged_systems(self.lines)[system]
            report = self.report(main)
            report["lines"].extend(self.report(branch)["lines"])
            for line in report["lines"]:
                line["lineKey"] = f"{system}|{line['id']}"
            self.assertEqual(snap.system_refusals(system, report, sections), {main: [], branch: []})
            for index, field, base_limit in ((0, "max_m", 2.0), (1, "max_turn_deg", 15.0)):
                failed = copy.deepcopy(report)
                line_key = failed["lines"][index]["lineKey"]
                allow = snap.LINE_ALLOWANCES.get(line_key, {})
                limit = max(base_limit, allow.get("maxM" if field == "max_m" else "maxTurnDeg", base_limit))
                failed["lines"][index]["after"][field] = limit
                reasons = snap.system_refusals(system, failed, sections)
                self.assertTrue(reasons[main] and reasons[branch], reasons)

    def test_a_reports_summary(self):
        line = snap.summary(self.report())[0]
        self.assertEqual(line["lineKey"], "x|SY")
        self.assertEqual(line["before"], {"median_m": 2.2, "p95_m": 4.5, "max_m": 17.1, "max_turn_deg": 6.9})
        self.assertEqual(line["after"]["max_m"], 0.9)
        self.assertEqual(line["bridgesRecovered"], 3)

    def test_each_system_has_its_profile(self):
        made = snap.profiles(type("Snap", (), {"SystemProfile": staticmethod(lambda **fields: fields)}))
        self.assertEqual(sorted(made), sorted(kc.staged_systems(self.lines)))
        for system, profile in made.items():
            self.assertEqual((profile["system_id"], profile["staged_subdir"]), (system, system))
        # GSI's own classes of track: it calls the Shinkansen JR.
        self.assertIn("JR", made["sanyoshinkansen"]["rtcodes"])
        self.assertEqual(made["osakametro"]["rtcodes"], ("地下鉄",))
        for system in ("hankyu", "hanshin", "kintetsu", "keihan", "nankai"):
            self.assertEqual(made[system]["rtcodes"], ("JR以外",))
        self.assertEqual([zone["rtcode"] for zone in made["nankai"]["extra_rtcode_zones"]], ["JR"])
        self.assertGreater(made["tokaidoshinkansen"]["max_offset_m"], made["jrwest"]["max_offset_m"])

    def test_the_profiles_are_ones_the_gsi_tool_takes(self):
        # `tools/jp-gsi` (standard library only): its profile has every
        # field Kansai's are told, and its `calibrate_system` the
        # arguments this tool gives it.
        import inspect
        sys.path.insert(0, os.path.join(HERE, "..", "jp-gsi"))
        import snap_fukuoka_to_gsi as gsi
        made = snap.profiles(gsi)
        self.assertEqual(sorted(made), sorted(kc.staged_systems(self.lines)))
        for profile in made.values():
            self.assertIsInstance(profile, gsi.SystemProfile)
            self.assertIn(profile.category, ("shinkansen", "jr", "subway"))
        wanted = {"staged_root", "mappack_dir", "reader", "dry_run", "svg_dir"}
        self.assertLessEqual(wanted, set(inspect.signature(gsi.calibrate_system).parameters))
        self.assertTrue(callable(gsi.OfflineTileCacheReader))
        self.assertIn("国土地理院", gsi.GSI_CREDIT)

    def test_the_record_says_which_lines_were_moved_and_why_not(self):
        gsi = self.sources["gsi"]
        self.assertIn("国土地理院", gsi["credit"])
        self.assertEqual([entry["lineKey"] for entry in gsi["lines"]],
                         [f"{s['system']}|{s['lineID']}" for _, s in kc.sections(self.lines)])
        closed = {f"{s['system']}|{s['lineID']}" for _, s in kc.sections(self.lines) if s.get("closed")}
        moved = [entry["lineKey"] for entry in gsi["lines"] if entry["applied"]]
        self.assertEqual(moved, [
            "sanyoshinkansen|SYK", "tokaidoshinkansen|TK", "jrwest|A", "osakametro|M",
            "hankyu|HK", "jrwest|R", "jrwest|S",
            "keihan|KH", "keihan|KHN", "nankai|NK", "nankai|NKA",
        ])
        for entry in gsi["lines"]:
            allow = snap.LINE_ALLOWANCES.get(entry["lineKey"], {})
            max_fallback = allow.get("maxFallback", 0)
            max_m = allow.get("maxM", gsi["movedWhen"]["maxM"])
            max_turn = allow.get("maxTurnDeg", gsi["movedWhen"]["maxTurnDeg"])
            clean = (entry["match"]["gap_jumps"] == 0
                     and entry["match"]["fallback_probes"] <= max_fallback
                     and entry["after"]["max_m"] < max_m
                     and entry["after"]["max_turn_deg"] < max_turn
                     and entry["lineKey"] not in closed)
            if entry["applied"]:
                self.assertTrue(clean, entry["lineKey"])
                self.assertEqual(entry["left"], [])
                if entry["lineKey"] in snap.LINE_ALLOWANCES:
                    self.assertTrue(entry.get("allowance"), entry["lineKey"])
                # Within a metre or so of GSI's track almost everywhere.
                self.assertLess(entry["after"]["p95_m"], 1.0)
            else:
                self.assertTrue(entry["left"], entry["lineKey"])
            # Incomplete offline coverage measures distance to the nearest
            # cached track, which can be kilometres away.
            if "offlineTiles" in entry:
                tiles = entry["offlineTiles"]
                self.assertTrue(0 < tiles["missing"] < tiles["requested"])
                if not entry["applied"]:
                    self.assertGreater(entry["match"]["fallback_probes"], 0)
            else:
                self.assertLess(entry["before"]["median_m"], 10.0, entry["lineKey"])
        for system in ("sanyoshinkansen", "tokaidoshinkansen", "jrwest", "osakametro", "hankyu", "keihan", "nankai"):
            doc = kc.load(f"{system}.json", os.path.join(kc.STAGED, system))
            self.assertIn("国土地理院", doc["source_notes"])

    def test_documented_allowances_and_ring_refusal(self):
        # Strict defaults reject 34° urban subway turn, while documented allowance accepts it.
        metro = self.report("M", fallback=0, gaps=0, worst=0.38, turn=34.3)
        metro["lines"][0]["lineKey"] = "osakametro|M"
        self.assertTrue(snap.refusals(metro, [{"lineID": "M"}]))
        self.assertEqual(snap.refusals(metro, [{"lineID": "M"}], allowances=snap.LINE_ALLOWANCES), [])
        # Closed ring is always refused even with allowances.
        ring = self.report("O")
        ring["lines"][0]["lineKey"] = "jrwest|O"
        self.assertTrue(snap.refusals(ring, [{"lineID": "O", "closed": True}], allowances=snap.LINE_ALLOWANCES))

    def test_after_a_move_times_and_approach_follow_the_line(self):
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        staged = os.path.join(folder, "staged")
        shutil.copytree(kc.STAGED, staged)
        shutil.copy(os.path.join(HERE, "kansai_sources.json"), folder)

        # As the snapping leaves a system: its stations moved along and
        # across the line, its times and its approach as they were.
        def moved(doc):
            line = doc["lines"][0]
            line["stations"][-1]["d"] = round(line["stations"][-1]["d"] + 0.5, 4)
            last = line["shape"][-1]
            line["shape"].append([last[0] + 0.0002, last[1] + 0.005])
            line["stations"][-1]["lat"], line["stations"][-1]["lon"] = line["shape"][-1]
        rewrite(os.path.join(staged, "tokaidoshinkansen"), "tokaidoshinkansen.json", moved)
        catalog, region = kc.portal_catalog(), kc.load("kansai_region.json")
        self.assertTrue(any("does not begin at 米原" in p for p in kc.check_approaches(self.lines, region, catalog, staged)))

        snap.settle("tokaidoshinkansen", self.lines, staged)
        line = kc.load("tokaidoshinkansen.json", os.path.join(staged, "tokaidoshinkansen"))["lines"][0]
        section = next(s for _, s in kc.sections(self.lines) if s["lineID"] == "TK")
        ds = [s["d"] for s in line["stations"]]
        self.assertEqual([seg["run"] for seg in line["segs"]], [kc.run_seconds(b - a, section["run"]) for a, b in zip(ds, ds[1:])])
        approach = next(a for a in kc.load("portal_approaches.json", staged)["approaches"] if a["system"] == "tokaidoshinkansen")
        self.assertEqual(approach["points"][0], [line["stations"][-1]["lon"], line["stations"][-1]["lat"]])
        self.assertAlmostEqual(approach["km"], kg.length([tuple(p) for p in approach["points"]]) / 1000, places=3)
        problems = kc.check_approaches(self.lines, region, catalog, staged)
        self.assertFalse(any("does not begin" in p or "km long" in p for p in problems), problems)
        # The other system's approach is left alone.
        other = next(a for a in kc.load("portal_approaches.json", staged)["approaches"] if a["system"] == "sanyoshinkansen")
        self.assertEqual(other, next(a for a in kc.load("portal_approaches.json", kc.STAGED)["approaches"]
                                     if a["system"] == "sanyoshinkansen"))

        # And the record follows the files.
        measured = [{"lineKey": "tokaidoshinkansen|TK", "applied": False, "left": ["again"]},
                    {"lineKey": "jrwest|O", "applied": False, "left": ["new"]}]
        snap.record(self.lines, measured, "credit", folder=folder, staged=staged)
        sources = kc.load("kansai_sources.json", folder)
        self.assertEqual(kc.check_sources(self.lines, sources, staged), [])
        by_key = {entry["lineKey"]: entry for entry in sources["gsi"]["lines"]}
        # A line already moved keeps the record of the day it was moved.
        self.assertTrue(by_key["tokaidoshinkansen|TK"]["applied"])
        self.assertEqual(by_key["jrwest|O"]["left"], ["new"])
        self.assertEqual(len(by_key), 16)


if __name__ == "__main__":
    unittest.main()
