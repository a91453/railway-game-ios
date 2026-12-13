#!/usr/bin/env python3
"""The Kansai map's specifications against the game's contracts
(decision 1257): `kansai_lines.json`, `kansai_region.json` and
`kansai_packs.json` agree with each other, with GameCore's `RegionID` and
`BorderPortalCatalog` (decision 1245) and with the parts a pack of Japan's
map has (decision 1229), and each check finds what it is there to find.

Standard library only; nothing is fetched.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import copy
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

SWIFT = '''
public enum RegionID: String, Codable {
    case taiwan
    case jpKansai = "jp-kansai"
    case jpNagoya = "jp-nagoya"

    /// Whether it is one of Japan's.
    public var isJapan: Bool { true }
}
public enum BorderPortalCatalog {
    public static let japan: [BorderPortalSpec] = [
        portal("portal-a", .jpKansai, .jpNagoya, 353_610_561, 1_364_133_866, heading: 95,
               ["tokaidoshinkansen", "other"], tunnel: nil, kmh: 285),
        portal("portal-b", .taiwan, .jpKansai, -10, 20, heading: 0, ["x"], tunnel: "a-tunnel", kmh: 60),
    ]
}
'''


class TheGamesContracts(unittest.TestCase):
    """What the tools read out of GameCore's source."""

    def test_reading_region_ids_and_portals_from_swift(self):
        names = kc.region_ids(SWIFT)
        self.assertEqual(names, {"taiwan": "taiwan", "jpKansai": "jp-kansai", "jpNagoya": "jp-nagoya"})
        catalog = kc.portal_catalog(SWIFT)
        self.assertEqual(catalog[0], {
            "id": "portal-a", "fromRegion": "jp-kansai", "toRegion": "jp-nagoya", "latitude": 353610561,
            "longitude": 1364133866, "headingDegrees": 95, "systemIDs": ["tokaidoshinkansen", "other"],
            "handoverSpeedLimitKmh": 285})
        self.assertEqual(catalog[1]["tunnelSectionID"], "a-tunnel")
        self.assertEqual((catalog[1]["latitude"], catalog[1]["longitude"]), (-10, 20))
        self.assertEqual(kc.neighbours("jp-kansai", catalog, names), ["taiwan", "jp-nagoya"])
        self.assertEqual(kc.heading_leaving(catalog[0], "jp-kansai"), 95)
        self.assertEqual(kc.heading_leaving(catalog[0], "jp-nagoya"), 275)
        self.assertEqual(kc.heading_leaving(catalog[1], "jp-kansai"), 180)

    def test_source_that_changed_shape_is_an_error_not_an_empty_answer(self):
        with self.assertRaises(ValueError):
            kc.region_ids("enum Other {}")
        with self.assertRaises(ValueError):
            kc.portal_catalog(SWIFT.replace("portal(", "gate("))

    def test_the_game_has_kansai_and_its_three_portals(self):
        names = kc.region_ids()
        for raw in ("fukuoka", "jp-kansai", "jp-nagoya", "jp-tokyo", "jp-sanyo", "jp-hokuriku"):
            self.assertIn(raw, names.values())
        catalog = kc.portal_catalog()
        self.assertEqual(len(catalog), 5)
        for portal in catalog:
            self.assertEqual(kc.check_portal_json(portal, names), [])
        # Decision 1245's places, pinned: a change there is a change here.
        touching = {p["id"]: p for p in kc.portals_touching("jp-kansai", catalog)}
        self.assertEqual(list(touching), ["portal-sanyo-kansai", "portal-tokaido-central", "portal-hokuriku-south"])
        self.assertEqual(touching["portal-sanyo-kansai"], {
            "id": "portal-sanyo-kansai", "fromRegion": "jp-sanyo", "toRegion": "jp-kansai", "latitude": 346978189,
            "longitude": 1351523830, "headingDegrees": 80, "systemIDs": ["sanyoshinkansen"],
            "tunnelSectionID": "sanyo-kobe-tunnel", "handoverSpeedLimitKmh": 275})
        self.assertEqual(touching["portal-tokaido-central"], {
            "id": "portal-tokaido-central", "fromRegion": "jp-kansai", "toRegion": "jp-nagoya", "latitude": 353610561,
            "longitude": 1364133866, "headingDegrees": 95, "systemIDs": ["tokaidoshinkansen"],
            "handoverSpeedLimitKmh": 285})
        self.assertEqual(touching["portal-hokuriku-south"]["tunnelSectionID"], "hokuriku-shin-hokuriku-tunnel")
        self.assertEqual(kc.neighbours("jp-kansai", catalog, names), ["jp-nagoya", "jp-sanyo", "jp-hokuriku"])

    def test_a_portal_out_of_shape(self):
        names = kc.region_ids(SWIFT)
        good = kc.portal_catalog(SWIFT)[0]
        self.assertEqual(kc.check_portal_json(good, names), [])
        for change, phrase in (
                ({"headingDegrees": 360}, "heading"),
                ({"headingDegrees": -1}, "heading"),
                ({"latitude": 900_000_001}, "place"),
                ({"longitude": 1_800_000_000}, "place"),
                ({"latitude": 35.36}, "place"),
                ({"toRegion": "jp-kansai"}, "both sides"),
                ({"toRegion": "jp-osaka"}, "does not know"),
                ({"systemIDs": []}, "systems"),
                ({"systemIDs": ["a", "a"]}, "systems"),
                ({"tunnelSectionID": ""}, "empty tunnel"),
                ({"handoverSpeedLimitKmh": 0}, "speed limit"),
                ({"handoverSpeedLimitKmh": 2001}, "speed limit"),
                ({"colour": "#000000"}, "not a field"),
        ):
            problems = kc.check_portal_json({**good, **change}, names)
            self.assertTrue(any(phrase in p for p in problems), (change, problems))
        missing = {k: v for k, v in good.items() if k != "headingDegrees"}
        self.assertTrue(any("no headingDegrees" in p for p in kc.check_portal_json(missing, names)))


class Specifications(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.names = kc.region_ids()
        cls.catalog = kc.portal_catalog()
        cls.lines = kc.load("kansai_lines.json")
        cls.region = kc.load("kansai_region.json")
        cls.packs = kc.load("kansai_packs.json")

    def found(self, problems, phrase):
        self.assertTrue(any(phrase in p for p in problems), f"nothing says {phrase!r}: {problems}")

    # MARK: The lines

    def changed(self, change):
        lines = copy.deepcopy(self.lines)
        change(lines)
        return kc.check_lines(lines, self.catalog)

    def test_the_lines_agree(self):
        self.assertEqual(kc.check_lines(self.lines, self.catalog), [])

    def test_kansai_lines_and_station_counts(self):
        self.assertEqual([line["key"] for line in self.lines["lines"]],
                         ["shinkansen", "jr-kyoto-kobe", "osaka-loop", "midosuji", "hankyu-kyoto", "jr-hanwa", "jr-kansai-airport", "jr-haruka",
                          "hanshin-main", "hanshin-namba", "kintetsu-namba-nara",
                          "keihan-main-oto", "keihan-nakanoshima", "nankai-main", "nankai-airport"])
        pairs = [(s["system"], s["lineID"], len(s["stations"])) for _, s in kc.sections(self.lines)]
        self.assertEqual(pairs, [("sanyoshinkansen", "SYK", 2), ("tokaidoshinkansen", "TK", 3), ("jrwest", "A", 33),
                                 ("jrwest", "O", 19), ("osakametro", "M", 20), ("hankyu", "HK", 28),
                                 ("jrwest", "R", 35), ("jrwest", "S", 3), ("jrwest", "HRK", 6),
                                 ("hanshin", "HS", 33), ("hanshin", "HSN", 11), ("kintetsu", "A", 24),
                                 ("keihan", "KH", 42), ("keihan", "KHN", 5), ("nankai", "NK", 41), ("nankai", "NKA", 3)])
        waves = {line["key"]: (line["firstWave"]["from"], line["firstWave"]["to"]) for line in self.lines["lines"]}
        self.assertEqual(waves["shinkansen"], ("新神戸", "京都"))
        self.assertEqual(waves["jr-kyoto-kobe"], ("京都", "神戸"))
        ring = [s for _, s in kc.sections(self.lines) if s.get("closed")]
        self.assertEqual([s["lineID"] for s in ring], ["O"])

    def test_station_codes_follow_the_operators(self):
        by_line = {(s["system"], s["lineID"]): s["stations"] for _, s in kc.sections(self.lines)}
        self.assertEqual([by_line["sanyoshinkansen", "SYK"][0][0], by_line["sanyoshinkansen", "SYK"][-1][0]], ["SY18", "SY19"])
        self.assertEqual([s[0] for s in by_line["tokaidoshinkansen", "TK"]], ["TK17", "TK16", "TK15"])
        self.assertEqual([s[0] for s in by_line["jrwest", "A"]], [f"JR-A{n}" for n in range(31, 64)])
        self.assertEqual([s[0] for s in by_line["jrwest", "O"]], [f"JR-O{n:02d}" for n in range(1, 20)])
        self.assertEqual([s[0] for s in by_line["osakametro", "M"]], [f"M{n}" for n in range(11, 31)])
        self.assertEqual([s[0] for s in by_line["hankyu", "HK"]], ["HK-01", "HK-03"] + [f"HK-{n}" for n in range(61, 87)])

        self.assertEqual([s[0] for s in by_line["hanshin", "HS"]], [f"HS{n:02d}" for n in range(1, 34)])
        self.assertEqual([s[0] for s in by_line["hanshin", "HSN"]], [f"HS{n:02d}" for n in [9, 8, *range(49, 40, -1)]])
        self.assertEqual([s[0] for s in by_line["kintetsu", "A"]], [f"A{n:02d}" for n in [*range(1, 22), 26, 27, 28]])
        self.assertEqual([s[0] for s in by_line["keihan", "KH"]], [f"KH{n:02d}" for n in range(1, 43)])
        self.assertEqual([s[0] for s in by_line["keihan", "KHN"]], ["KH54", "KH53", "KH52", "KH51", "KH03"])
        # NK02 and NK04 are Koya-only stops. NK31 and NK32 are on the airport branch.
        self.assertEqual([s[0] for s in by_line["nankai", "NK"]],
                         [f"NK{n:02d}" for n in [1, 3, *range(5, 31), *range(33, 46)]])
        self.assertEqual([s[0] for s in by_line["nankai", "NKA"]], ["NK30", "NK31", "NK32"])

    def test_every_number_has_its_grade_and_its_source(self):
        for line in self.lines["lines"]:
            self.assertTrue(line["sources"], line["key"])
            for tier in line["service"]["tiers"]:
                self.assertIn(tier["grade"], kc.GRADES)
            for headway in line["service"]["headwaySec"].values():
                self.assertIn(headway["grade"], kc.GRADES)
                # An estimate says what it is an estimate of.
                if headway["grade"] in ("estimate", "single"):
                    self.assertTrue(headway.get("note"), line["key"])

    def test_headways_are_no_tighter_than_the_trains_counted(self):
        # A headway never promises more trains than the line's kinds of
        # train add up to (one train's leeway: the Osaka Loop's morning
        # is the mean of two hours' counts).
        for line in self.lines["lines"]:
            for when in ("peak", "offpeak"):
                total = kc.trains_an_hour(line, when)
                if total is None:
                    continue
                for headway in line["service"]["headwaySec"].values():
                    self.assertLessEqual(3600 / headway[when], total + 1, (line["key"], when))

    def test_trains_an_hour(self):
        line = {"service": {"tiers": [{"tph": {"peak": 13, "offpeak": None}}, {"tph": {"peak": None, "offpeak": 2}}]}}
        self.assertEqual(kc.trains_an_hour(line, "peak"), 15)
        self.assertIsNone(kc.trains_an_hour(line, "offpeak"))

    def test_a_line_out_of_shape(self):
        def section(lines, n=0, m=0):
            return lines["lines"][n]["sections"][m]

        self.found(self.changed(lambda l: l.update(region="jp-nagoya")), "decision 1257's")
        self.found(self.changed(lambda l: l["lines"].append(copy.deepcopy(l["lines"][0]))), "listed twice")
        self.found(self.changed(lambda l: section(l).update(system="SanyoShinkansen")), "lower-case")
        self.found(self.changed(lambda l: section(l).update(colour="blue")), "#RRGGBB")
        self.found(self.changed(lambda l: section(l)["track"].update(gaugeMm=1372)), "gauge")
        self.found(self.changed(lambda l: section(l)["track"].update(maxSpeedKmh=500)), "top speed")
        self.found(self.changed(lambda l: section(l)["run"].update(topSpeedKmh=320)), "running")
        self.found(self.changed(lambda l: section(l)["run"].update(slack=0.9)), "running")
        self.found(self.changed(lambda l: section(l)["stations"].pop()), "fewer than two")
        self.found(self.changed(lambda l: section(l, 1)["stations"].append(list(section(l, 1)["stations"][0]))), "listed twice")
        self.found(self.changed(lambda l: section(l, 1)["stations"][1].__setitem__(0, "JR-A31")), "given twice")
        self.found(self.changed(lambda l: section(l, 1)["stations"][1].__setitem__(4, "Nishiōji")), "plain letters")
        self.found(self.changed(lambda l: section(l, 1)["stations"][1].pop()), "[code, N02's name")
        self.found(self.changed(lambda l: section(l).update(start={"portal": "portal-kobe"})), "not a portal")
        self.found(self.changed(lambda l: section(l, 2).update(end={"portal": "portal-tokaido-central"})), "no ends")
        self.found(self.changed(lambda l: section(l)["realKm"][0].update(to="岡山")), "length between")
        self.found(self.changed(lambda l: l["lines"][0]["firstWave"].update(to="名古屋")), "first wave")

    def test_a_service_out_of_shape(self):
        def service(lines, n=0):
            return lines["lines"][n]["service"]

        self.found(self.changed(lambda l: service(l)["tiers"][0].update(grade="guess")), "no grade")
        self.found(self.changed(lambda l: service(l)["tiers"][0].update(stops=["新神戸", "名古屋"])), "does not have")
        self.found(self.changed(lambda l: service(l)["tiers"][0].pop("stops")), "neither its stops")
        self.found(self.changed(lambda l: service(l)["tiers"][0]["tph"].update(peak=40)), "trains an hour")
        self.found(self.changed(lambda l: service(l)["tiers"][2].update(stops=["新神戸", "京都"])), "calls at every station")
        self.found(self.changed(lambda l: service(l)["tiers"].append(copy.deepcopy(service(l)["tiers"][0]))), "named twice")
        self.found(self.changed(lambda l: service(l)["headwaySec"].pop("TK")), "no headway")
        self.found(self.changed(lambda l: service(l)["headwaySec"]["TK"].update(peak=400)), "headways are out of shape")
        self.found(self.changed(lambda l: service(l)["headwaySec"]["TK"].update(peak=60)), "headways are out of shape")
        self.found(self.changed(lambda l: service(l)["firstTrain"].update(time="6:55")), "firstTrain")
        self.found(self.changed(lambda l: l["lines"][0]["sources"][0].update(url="http://example.org")), "source")

    def test_a_train_out_of_shape(self):
        def stock(lines, n=0, m=0):
            return lines["lines"][n]["rollingStock"][m]

        self.found(self.changed(lambda l: stock(l)["model"].update(status="borrowed")), "shared or new")
        self.found(self.changed(lambda l: stock(l)["model"].update(status="new")), "names no recipe")
        self.found(self.changed(lambda l: stock(l).update(tiers=["はやぶさ"])), "kind of train")
        self.found(self.changed(lambda l: stock(l).update(capacityGrade=None)), "capacity with no grade")
        self.found(self.changed(lambda l: stock(l).update(cars=17)), "17 cars")
        # A shared model is one the game has: its recipe is a file there.
        with tempfile.TemporaryDirectory() as empty:
            problems = kc.check_lines(self.lines, self.catalog, recipes=empty)
        self.found(problems, "the game has no Map3DN700S.swift")

    def test_models_are_shared_or_to_be_made(self):
        shared = {stock["model"]["gameRecipe"] for line in self.lines["lines"] for stock in line["rollingStock"]
                  if stock["model"]["status"] == "shared"}
        # Shared models have a recipe. The remaining fleets need a stand-in.
        self.assertEqual(shared, {"Map3DN700S.swift", "Map3DKyushuN700.swift", "Map3DJRWest223.swift", "Map3DJRWest281.swift",
                                  "Map3DHanshin1000.swift", "Map3DKeihan8000.swift", "Map3DNankai50000.swift"})
        for line in self.lines["lines"]:
            for stock in line["rollingStock"]:
                if stock["model"]["status"] == "new":
                    self.assertTrue(stock["model"]["standIn"], stock["series"])

    # MARK: The region

    def region_changed(self, change):
        region = copy.deepcopy(self.region)
        change(region)
        return kc.check_region(region, self.catalog, self.names, self.lines)

    def test_the_region_agrees(self):
        self.assertEqual(kc.check_region(self.region, self.catalog, self.names, self.lines), [])

    def test_the_first_box_is_locked(self):
        # Decision 1257's box. Decision 969: a map grows cheaply only to
        # the south and the east, so its north and its west are for good.
        self.assertEqual(self.region["extent"], {"north": 35.80, "south": 34.15, "west": 135.00, "east": 136.46})
        self.assertEqual(self.region["portalMarginDegrees"], 0.04)

    def test_every_portal_of_kansai_is_well_inside_the_box(self):
        extent, margin = self.region["extent"], self.region["portalMarginDegrees"]
        for portal in kc.portals_touching("jp-kansai", self.catalog):
            lon, lat = kc.portal_point(portal)
            self.assertTrue(kg.inside(extent, (lon, lat), margin), portal["id"])
            edge = min(extent["north"] - lat, lat - extent["south"], lon - extent["west"], extent["east"] - lon)
            # In metres too: three kilometres or more of the neighbour's
            # track are on this map beyond each portal.
            self.assertGreater(edge * 91_000, 3_000, portal["id"])

    def test_the_two_boundary_questions_of_decision_1245_are_answered(self):
        rulings = {r["id"]: r for r in self.region["boundaryRulings"]}
        self.assertEqual(rulings["mishima"]["portal"], "portal-tokaido-east")
        self.assertFalse(rulings["mishima"]["touchesKansai"])
        self.assertEqual(rulings["tsuruga"]["portal"], "portal-hokuriku-south")
        self.assertTrue(rulings["tsuruga"]["touchesKansai"])
        by_id = {p["id"]: p for p in self.catalog}
        # Mishima's portal is not Kansai's; Tsuruga's is.
        self.assertNotIn("jp-kansai", (by_id["portal-tokaido-east"]["fromRegion"], by_id["portal-tokaido-east"]["toRegion"]))
        self.assertEqual(by_id["portal-hokuriku-south"]["fromRegion"], "jp-kansai")

    def test_a_region_out_of_shape(self):
        self.found(self.region_changed(lambda r: r.update(regionID="jp-osaka")), "the region is jp-kansai")
        self.found(self.region_changed(lambda r: r["extent"].update(north=34.0)), "right way up")
        self.found(self.region_changed(lambda r: r["portals"].pop()), "in the game's order")
        self.found(self.region_changed(lambda r: r["portals"].reverse()), "in the game's order")
        self.found(self.region_changed(lambda r: r["portals"][0].update(neighbour="jp-nagoya")), "it leads to jp-sanyo")
        # 136.4133866°E is 0.0466° from an edge at 136.46 and 0.0366° from one at 136.45.
        self.found(self.region_changed(lambda r: r["extent"].update(east=136.45)), "portal-tokaido-central: it is not 0.04")
        self.found(self.region_changed(lambda r: r["extent"].update(north=35.78)), "portal-hokuriku-south: it is not 0.04")
        self.found(self.region_changed(lambda r: r["extent"].update(west=135.12)), "portal-sanyo-kansai: it is not 0.04")
        self.found(self.region_changed(lambda r: r["portals"][0].update(wave="second")), "first or later")
        self.found(self.region_changed(lambda r: r["portals"][0].update(line=None)), "has its line")
        self.found(self.region_changed(lambda r: r["portals"][0]["line"].update(system="jrwest")), "does not run through it")
        self.found(self.region_changed(lambda r: r["portals"][0].update(line={"system": "sanyoshinkansen", "lineID": "X"})),
                   "no line of the first wave ends at it")
        self.found(self.region_changed(lambda r: r["portals"][0].update(station="岡山")), "not a station of its line")
        self.found(self.region_changed(lambda r: r["starts"][0].update(latitude=36.0)), "begins outside")
        self.found(self.region_changed(lambda r: r.update(starts=[])), "nowhere to begin")
        self.found(self.region_changed(lambda r: r["boundaryRulings"].pop()), "Mishima and Tsuruga")

    # MARK: The packs

    def packs_changed(self, change):
        packs = copy.deepcopy(self.packs)
        change(packs)
        return kc.check_packs(packs, self.region, self.lines)

    def test_the_packs_agree(self):
        self.assertEqual(kc.check_packs(self.packs, self.region, self.lines), [])

    def test_osaka_is_the_base_pack_and_five_prefectures_are_on_demand(self):
        self.assertEqual((self.packs["base"]["folder"], self.packs["base"]["assetPackID"], self.packs["base"]["prefecture"]),
                         ("kansai", "mappack-kansai", "大阪府"))
        self.assertEqual([(p["folder"], p["assetPackID"], p["prefecture"]) for p in self.packs["parts"]], [
            ("kansai-kyoto", "mappack-kansai-kyoto", "京都府"), ("kansai-hyogo", "mappack-kansai-hyogo", "兵庫県"),
            ("kansai-nara", "mappack-kansai-nara", "奈良県"), ("kansai-shiga", "mappack-kansai-shiga", "滋賀県"),
            ("kansai-wakayama", "mappack-kansai-wakayama", "和歌山県")])
        # Decision 1229: a part holds the ground's three large files and
        # nothing a new game needs before it is downloaded.
        self.assertEqual(sorted(self.packs["partFiles"]), ["basemap.pmtiles", "buildings.pmtiles", "road_levels.dat"])
        for system in ("sanyoshinkansen", "tokaidoshinkansen", "jrwest", "osakametro", "hankyu", "hanshin", "kintetsu",
                       "keihan", "nankai"):
            self.assertIn(f"{system}.json", self.packs["sharedFiles"])
            self.assertIn(f"{system}_times.json", self.packs["sharedFiles"])

    def test_the_prefectures_boxes_cover_every_station_of_the_first_wave(self):
        # Each station's place is in the staged lines; here only that the
        # boxes together reach the map's four edges' prefectures.
        boxes = [self.packs["base"]["box"]] + [p["box"] for p in self.packs["parts"]]
        extent = self.region["extent"]
        self.assertEqual(max(b["north"] for b in boxes), extent["north"])
        self.assertEqual(min(b["south"] for b in boxes), extent["south"])
        self.assertEqual(min(b["west"] for b in boxes), extent["west"])
        self.assertEqual(max(b["east"] for b in boxes), extent["east"])

    def test_packs_out_of_shape(self):
        self.found(self.packs_changed(lambda p: p["base"].update(assetPackID="mappack-osaka")), "mappack-<folder>")
        self.found(self.packs_changed(lambda p: p["base"].update(folder="Kansai")), "lower-case")
        self.found(self.packs_changed(lambda p: p["base"].update(start=1)), "the base pack's start")
        self.found(self.packs_changed(lambda p: p["parts"][0].update(folder="kyoto")), "<base>-<prefecture>")
        self.found(self.packs_changed(lambda p: p["parts"][0].update(assetPackID="mappack-kyoto")), "kansai-kyoto: an asset pack")
        self.found(self.packs_changed(lambda p: p["parts"][1].update(prefecture="京都府")), "listed twice")
        self.found(self.packs_changed(lambda p: p["parts"][1].update(start=1)), "each start is one pack's")
        self.found(self.packs_changed(lambda p: p["parts"][1].update(start=9)), "no start of its own")
        self.found(self.packs_changed(lambda p: p["parts"][0]["box"].update(north=36.0)), "not inside the map's")
        self.found(self.packs_changed(lambda p: p["parts"][0]["box"].update(north=35.0)), "Kyoto is not in its prefecture's box")
        self.found(self.packs_changed(lambda p: p["partFiles"].append("places.json")), "as Kyushu's parts do")
        self.found(self.packs_changed(lambda p: p["partFiles"].append(p["sharedFiles"][0])), "either cut along")
        self.found(self.packs_changed(lambda p: p["sharedFiles"].remove("hankyu.json")), "does not hold hankyu.json")
        self.found(self.packs_changed(lambda p: p.update(system="unknown")), "one of its lines'")

    # MARK: The pack's header

    def test_the_header_is_what_the_region_and_its_packs_make(self):
        header = kc.pack_header(self.region, self.packs, self.catalog, self.names)
        self.assertEqual(kc.check_pack_header(header, self.names), [])
        self.assertEqual(kc.load("pack_header.json", kc.STAGED), header)
        self.assertEqual(header["id"], "kansai")
        self.assertEqual(header["decision"], 1257)
        self.assertEqual(header["extent"], self.region["extent"])
        self.assertEqual(list(header["parts"]), ["kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama"])
        self.assertEqual([p["id"] for p in header["borderPortals"]],
                         ["portal-sanyo-kansai", "portal-tokaido-central", "portal-hokuriku-south"])
        self.assertEqual(header["connectedRegionIDs"], ["jp-nagoya", "jp-sanyo", "jp-hokuriku"])
        self.assertEqual([s["name"] for s in header["starts"]], ["大阪", "京都", "神戶", "奈良", "大津", "和歌山"])

    def test_the_header_has_only_fields_the_games_packs_have(self):
        # Kyushu's pack (decision 1229's parts) and decision 1245's two.
        fukuoka = set(kc.load(os.path.basename(kc.FUKUOKA_PACK), os.path.dirname(kc.FUKUOKA_PACK)))
        header = kc.load("pack_header.json", kc.STAGED)
        self.assertLessEqual(set(header) - set(kc.REGION_LINK_FIELDS), fukuoka)
        for portal in header["borderPortals"]:
            self.assertLessEqual(set(portal), set(kc.PORTAL_FIELDS))

    def test_a_header_out_of_shape(self):
        header = kc.pack_header(self.region, self.packs, self.catalog, self.names)

        def changed(change):
            other = copy.deepcopy(header)
            change(other)
            return kc.check_pack_header(other, self.names)

        self.found(changed(lambda h: h.update(portals=[])), "the game's packs have no portals")
        self.found(changed(lambda h: h.pop("borderPortals")), "the pack has no borderPortals")
        self.found(changed(lambda h: h["extent"].pop("east")), "an extent is")
        self.found(changed(lambda h: h["starts"][0].update(zoom=3)), "a start is")
        self.found(changed(lambda h: h["borderPortals"][0].update(headingDegrees=400)), "heading")
        self.found(changed(lambda h: h["connectedRegionIDs"].pop()), "across its portals")
        self.found(changed(lambda h: h["borderPortals"].append(
            {**h["borderPortals"][0], "id": "portal-x", "fromRegion": "jp-tokyo", "toRegion": "jp-nagoya"})),
            "does not touch the region")

    # MARK: Running times

    def test_seconds_between_two_stations(self):
        run = {"topSpeedKmh": 300, "rate": 0.45, "slack": 1.1, "dwellSec": 60}
        top = 300 / 3.6
        # Far enough to reach the top speed: the distance at it, and one
        # top speed over the rate more for getting there and back.
        self.assertEqual(kc.run_seconds(32.6, run), round((32600 / top + top / 0.45) * 1.1))
        # Too near to reach it: up and down again.
        self.assertEqual(kc.run_seconds(1.0, run), round(2 * (1000 / 0.45) ** 0.5 * 1.1))
        self.assertEqual(kc.run_seconds(0.0, run), 0)
        self.assertLess(kc.run_seconds(1.0, run), kc.run_seconds(2.0, run))

    # MARK: Pack ground contract

    def test_missing_prefecture_road_levels_is_rejected_by_check_pack(self):
        # Decision 1297: `LATER_GROUND` is empty, so whenever ground files are
        # present, every prefecture pack's `road_levels.dat` is required.
        import json
        import shutil
        self.assertEqual(kc.LATER_GROUND, set())
        with tempfile.TemporaryDirectory() as root:
            base = os.path.join(root, "kansai")
            os.makedirs(base)
            part_folders = [p["folder"] for p in self.packs["parts"]]
            for folder in part_folders:
                os.makedirs(os.path.join(root, folder))
            with open(os.path.join(kc.PACK, "pack.json"), encoding="utf-8") as f:
                manifest = copy.deepcopy(json.load(f))
            # Drop one prefecture's road_levels.dat from the manifest and disk.
            dropped = "kansai-nara/road_levels.dat"
            self.assertIn(dropped, manifest["files"])
            manifest["files"].pop(dropped)
            total = 0
            for name, entry in manifest["files"].items():
                dst = os.path.join(root, name) if "/" in name else os.path.join(base, name)
                src = os.path.join(os.path.dirname(kc.PACK), name) if "/" in name else os.path.join(kc.PACK, name)
                if name.endswith(".json") or name.endswith(".geojson"):
                    shutil.copy2(src, dst)
                else:
                    with open(dst, "wb") as f:
                        f.write(b"x")
                size = os.path.getsize(dst)
                entry["bytes"] = size
                total += size
            manifest["bytes"] = total
            with open(os.path.join(base, "pack.json"), "w", encoding="utf-8") as f:
                json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
                f.write("\n")
            problems = kc.check_pack(pack=base, staged=kc.STAGED)
            self.found(problems, f"the ground is there in part: no {dropped}")


if __name__ == "__main__":
    unittest.main()
