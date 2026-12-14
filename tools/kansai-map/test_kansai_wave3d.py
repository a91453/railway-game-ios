"""Offline contracts for Kyoto Municipal Subway (1438). Standard library only."""
import hashlib
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_kansai_wave3d as wave
import kansai_contracts as kc
import kansai_geometry as kg

ROOT = wave.STAGED / "kyotosubway"

# Independent operator table. The service guide's parenthetical destination
# descriptions are omitted, and the Japanese display form of 辻 has no IVS.
OFFICIAL = """
K01 國際會館 国際会館 こくさいかいかん Kokusaikaikan
K02 松崎 松ヶ崎 まつがさき Matsugasaki
K03 北山 北山 きたやま Kitayama
K04 北大路 北大路 きたおおじ Kitaoji
K05 鞍馬口 鞍馬口 くらまぐち Kuramaguchi
K06 今出川 今出川 いまでがわ Imadegawa
K07 丸太町 丸太町 まるたまち Marutamachi
K08 烏丸御池 烏丸御池 からすまおいけ Karasuma Oike
K09 四条 四条 しじょう Shijo
K10 五条 五条 ごじょう Gojo
K11 京都 京都 きょうと Kyoto
K12 九条 九条 くじょう Kujo
K13 十条 十条 じゅうじょう Jujo
K14 水雞橋 くいな橋 くいなばし Kuinabashi
K15 竹田 竹田 たけだ Takeda
T01 六地藏 六地蔵 ろくじぞう Rokujizo
T02 石田 石田 いしだ Ishida
T03 醍醐 醍醐 だいご Daigo
T04 小野 小野 おの Ono
T05 椥辻 椥辻 なぎつじ Nagitsuji
T06 東野 東野 ひがしの Higashino
T07 山科 山科 やましな Yamashina
T08 御陵 御陵 みささぎ Misasagi
T09 蹴上 蹴上 けあげ Keage
T10 東山 東山 ひがしやま Higashiyama
T11 三条京阪 三条京阪 さんじょうけいはん Sanjo Keihan
T12 京都市役所前 京都市役所前 きょうとしやくしょまえ Kyoto Shiyakusho-mae
T13 烏丸御池 烏丸御池 からすまおいけ Karasuma Oike
T14 二条城前 二条城前 にじょうじょうまえ Nijojo-mae
T15 二条 二条 にじょう Nijo
T16 西大路御池 西大路御池 にしおおじおいけ Nishioji Oike
T17 太秦天神川 太秦天神川 うずまさてんじんがわ Uzumasa Tenjingawa
""".strip().splitlines()


class KyotoSubway(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = wave.specification()
        cls.sources = kc.load(wave.SOURCES)
        cls.lines = kc.load("kyotosubway.json", ROOT)["lines"]
        cls.features = kc.load("track_stations.geojson", ROOT)["features"]
        cls.points = {f["properties"]["code"]: f["geometry"]["coordinates"] for f in cls.features}
        cls.depots = cls.sources["depots"]

    def test_isolated_five_file_contract(self):
        self.assertEqual({p.name for p in ROOT.iterdir()},
                         {"kyotosubway.json", "station_names.json", "rail_structures.json",
                          "track_lines.geojson", "track_stations.geojson"})
        self.assertEqual(self.sources["files"], kc.staged_files(wave.STAGED))
        self.assertEqual(self.sources["sha256"],
                         {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in ROOT.iterdir()})
        self.assertFalse(any(p.startswith("wave3d/") for p in kc.staged_files()))
        self.assertEqual(kc.check_staged(self.spec, kc.load("kansai_region.json"), wave.STAGED), [])
        self.assertEqual([line["key"] for line in self.spec["lines"]], ["kyotosubway:K", "kyotosubway:T"])
        self.assertEqual([line["id"] for line in self.lines], ["K", "T"])
        for name in ("track_lines.geojson", "track_stations.geojson"):
            self.assertEqual(kc.load(name, ROOT)["type"], "FeatureCollection")
        self.assertEqual(len(kc.load("track_lines.geojson", ROOT)["features"]), 2)
        for line in self.lines:
            self.assertTrue(line["headway_estimated"])
            self.assertEqual((line["gaugeMm"], line["maxSpeedKmh"], line["loadingGauge"]), (1435, 75, "metro"))
            self.assertFalse(line["singleTrack"])
            for station in line["stations"]:
                self.assertEqual(set(station), {"name", "lon", "lat", "d"})

    def test_every_code_name_and_reading(self):
        names = kc.load("station_names.json", ROOT)["systems"]["kyotosubway"]
        self.assertEqual((len(names), len(self.features), len(self.points)), (31, 32, 32))
        readings = {code: kana for _, sec in kc.sections(self.spec) for code, kana in sec["kana"].items()}
        keys = set()
        for f, row in zip(self.features, OFFICIAL):
            code, key, ja, kana, en = row.split(" ", 4)
            p = f["properties"]
            with self.subTest(code=code):
                self.assertEqual(f["geometry"]["type"], "Point")
                self.assertEqual((p["sys"], p["lineId"], p["lineKey"]), ("kyotosubway", code[0], "kyotosubway|" + code[0]))
                self.assertEqual((p["code"], p["name"], p["stationKey"], p["kana"]), (code, key, key, kana))
                self.assertEqual(readings[code], kana)
                self.assertEqual(names[key], {"ja": ja, "en": en})
                self.assertEqual(p["canonicalKey"], "kyotosubway|" + key)
                keys.add(p["canonicalKey"])
        self.assertEqual(len(keys), 31)

    def test_station_positions_and_distances(self):
        measurements = kc.measured(self.spec, wave.STAGED)
        self.assertEqual(set(self.points), set(self.sources["stops"]))
        for line, m, record, real, count in zip(self.lines, measurements, self.sources["lines"],
                                                (13.7, 17.5), (15, 17)):
            self.assertEqual(m, {k: record[k] for k in m})
            self.assertEqual(m["againstReal"][0]["realKm"], real)
            self.assertEqual(record["errorPct"], round((m["km"] / real - 1) * 100, 4))
            self.assertLess(abs(record["errorPct"]), 1)
            self.assertEqual(record["osmKm"], m["km"])
            shape = [[x, y] for y, x in line["shape"]]
            stations = line["stations"]
            self.assertEqual(len(stations), count)
            self.assertEqual(stations[0]["d"], 0)
            self.assertEqual((shape[0], shape[-1]), (self.points[line["id"] + "01"], self.points[line["id"] + str(count)]))
            previous = -1
            for i, station in enumerate(stations, 1):
                code = f"{line['id']}{i:02d}"
                at = self.points[code]
                self.assertEqual(at, [station["lon"], station["lat"]])
                stop = self.sources["stops"][code]
                self.assertLess(kg.metres(at, stop["at"]), 0.1)
                self.assertAlmostEqual(kg.metres(stop["at"], stop["n02Middle"]), stop["n02OffsetM"], delta=0.01)
                self.assertLess(stop["n02OffsetM"], 100)
                self.assertGreater(station["d"], previous)
                self.assertAlmostEqual(kg.project(shape, at)["along"], 1000 * station["d"], delta=0.5)
                previous = station["d"]
        self.assertLess(kg.metres(self.points["T08"], [135.80118, 34.99628]), 10)
        self.assertLess(kg.metres(self.points["K15"], [135.75614, 34.95632]), 10)

    def test_tunnels_end_before_takeda_only(self):
        structures = kc.load("rail_structures.json", ROOT)["structures"]
        self.assertEqual({s["kind"] for s in structures}, {"tunnel"})
        for lid in ("K", "T"):
            pieces = [s["points"] for s in structures if s["line"] == lid]
            self.assertEqual(pieces[0][0], self.points[lid + "01"])
            for a, b in zip(pieces, pieces[1:]):
                self.assertEqual(a[-1], b[0])
            for f in self.features:
                props = f["properties"]
                if props["lineId"] != lid:
                    continue
                code = props["code"]
                distance = min(kg.project(piece, self.points[code])["offset"] for piece in pieces)
                if code == "K15":
                    self.assertTrue(370 < distance < 375)
                    self.assertEqual(props["structure"], "ground")
                else:
                    self.assertLess(distance, 1, code)
                    self.assertEqual(props["structure"], "tunnel")

    def test_shared_key_and_separate_interchanges(self):
        keys = {f["properties"]["code"]: f["properties"]["canonicalKey"] for f in self.features}
        self.assertEqual(keys["K08"], keys["T13"])
        self.assertAlmostEqual(kg.metres(self.points["K08"], self.points["T13"]), 103, delta=5)
        for code, system, other, name, metres in (("K09", "hankyu", "HK-85", "烏丸", 145),
                                                  ("K11", "jrwest", "JR-A31", "京都", 169),
                                                  ("T11", "keihan", "KH40", "三條", 130)):
            old = kc.load("track_stations.geojson", Path(kc.STAGED) / system)
            station, = [f for f in old["features"] if f["properties"]["code"] == other]
            self.assertEqual(station["properties"]["name"], name)
            self.assertNotEqual(keys[code], system + "|" + name)
            self.assertAlmostEqual(kg.metres(self.points[code], station["geometry"]["coordinates"]), metres, delta=10)

    def test_partial_cache_never_moves_a_line(self):
        gsi = self.sources["gsi"]
        self.assertEqual((gsi["rtcode"], gsi["allowances"]), ("地下鉄", {}))
        self.assertEqual(len(gsi["lines"]), 2)
        for entry, lid, total, cached in zip(gsi["lines"], "KT", (33, 48), (4, 3)):
            self.assertEqual(entry["lineKey"], "kyotosubway|" + lid)
            self.assertEqual(entry["offlineTiles"], {"requested": total, "cached": cached,
                                                     "missing": total - cached, "withSubway": cached})
            self.assertFalse(entry["applied"])
            self.assertTrue(entry["left"])
            match = entry["match"]
            self.assertEqual(match["gap_jumps"], 0)
            self.assertGreater(match["fallback_probes"], 0)
            self.assertEqual(match["total_probes"], match["fallback_probes"] + match["matched_probes"])
            trial = entry["cachedAfter"]
            self.assertTrue(0 < trial["samples"] < trial["totalSamples"])
            self.assertTrue(0 < trial["p95_m"] <= trial["max_m"] < 2)
            self.assertLess(trial["p95_m"], entry["cachedBefore"]["p95_m"])

    def test_takeda_parcel_and_depot_are_distinct(self):
        d = self.depots["takeda"]
        self.assertEqual(d["landuseWay"], 196489055)
        self.assertEqual(d["officialAreaM2"], 67670.88)
        self.assertEqual(d["blockPoint"], [135.755081, 34.959003])
        for key, area, distance in (("landuse", 103814, 240.54), ("coreEstimate", 70458, 317.5)):
            footprint = d[key]
            measured = wave.polygon(footprint["ring"])
            self.assertEqual(footprint["centroid"], measured["centroid"])
            self.assertAlmostEqual(footprint["areaM2"], area, delta=1)
            self.assertEqual(footprint["areaM2"], measured["areaM2"])
            self.assertAlmostEqual(kg.metres(self.points["K15"], footprint["centroid"]), distance, delta=0.1)
            self.assertAlmostEqual(footprint["fromK15M"], distance, delta=0.1)
        self.assertLess(kg.metres(d["blockPoint"], d["coreEstimate"]["centroid"]), 10)

    def test_yard_tracks_and_ono_branch(self):
        for key, code, ways, junctions in (("takeda", "K15", 44, 2), ("daigo", "T04", 6, 4)):
            yard = self.depots[key]
            self.assertEqual(yard["station"], code)
            tracks = yard["yardTracks"]
            self.assertEqual(len({t["way"] for t in tracks}), ways)
            for t in tracks:
                self.assertAlmostEqual(kg.length(t["points"]), t["lengthM"], delta=0.01)
                if key == "daigo":
                    self.assertEqual(t["tunnel"], "yes")
            joins = [j for t in tracks for j in t["mainJunctions"]]
            self.assertEqual(len(joins), junctions)
            for j in joins:
                distance = kg.metres(j["at"], self.points[code])
                self.assertAlmostEqual(distance, j["fromStationM"], delta=0.01)
                self.assertTrue(130 < distance < 500)
        d = self.depots["daigo"]
        self.assertIsNone(d["depotPolygon"])
        self.assertEqual(d["railwayLanduseWays"], [])
        self.assertEqual(len(d["stationEntrances"]), 5)
        self.assertEqual([b["way"] for b in d["surfaceBuildings"]], [868354340, 234280027])
        lead = {t["way"]: t["points"] for t in d["yardTracks"]}
        self.assertEqual(lead[1178325670][0], lead[1178325672][0])
        self.assertEqual(lead[1178325672][-1], lead[1178325675][0])
        self.assertAlmostEqual(kg.metres(lead[1178325675][-1], self.points["T03"]), 108, delta=1)


if __name__ == "__main__":
    unittest.main()
