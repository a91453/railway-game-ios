"""Offline tests for decision 1477's readiness checks. Mutations only touch in-memory copies.

    python3 -I -B -m unittest discover -s tools/tokyo-map
"""
import contextlib
import copy
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tokyo_wave12_contracts as tc  # noqa: E402
import tokyo_wave12_readiness as tr  # noqa: E402


class Readiness(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = tc.load_contract()
        cls.original_readiness = tr.load_readiness()
        cls.shipped = tr.load_game(cls.original_readiness)

    def setUp(self):
        self.spec = copy.deepcopy(self.original)
        self.ready = copy.deepcopy(self.original_readiness)
        self.game = copy.deepcopy(self.shipped)

    def station(self, code):
        return next(s for s in self.spec["stations"] if s["code"] == code)

    def line(self, lid):
        return next(line for line in self.spec["lines"] if line["id"] == lid)

    def plateau(self, pid):
        return next(p for p in self.spec["plateau_stations"] if p["id"] == pid)

    def problems(self):
        return tr.check_everything(self.spec, self.ready, self.game)

    def voice(self):
        return tr.check_voice(self.spec, self.ready, self.game)

    def traction(self):
        return tr.check_traction(self.spec, self.ready, self.game)

    def assertFinds(self, problems, *words):
        self.assertTrue(any(all(w in p for w in words) for p in problems), (words, problems))

    def entries(self):
        return {e["key"]: e for e in tr.voice_ledger(self.spec, self.ready, self.game)}

    def pending(self):
        return {(i["scope"], i["field"]) for i in tr.pending_items(self.spec, self.ready, self.game)}


class Current(Readiness):
    def test_everything_agrees(self):
        self.assertEqual(self.problems(), [])

    def test_ledger_inventory(self):
        entries = tr.voice_ledger(self.spec, self.ready, self.game)
        self.assertEqual(len(entries), 187)
        self.assertEqual(sorted(c for e in entries for c in e["codes"]), sorted(s["code"] for s in self.spec["stations"]))
        risks = [e["risk"] for e in entries]
        self.assertEqual((risks.count("high"), risks.count("medium"), risks.count("low")), (47, 27, 113))
        self.assertEqual(sum(len(e["codes"]) > 1 for e in entries), 32)

    def test_hubs_are_one_key_each(self):
        keys = self.entries()
        for hid, (name, members) in tc.HUBS.items():
            self.assertEqual(sorted(keys[name]["codes"]), sorted(members.split()), hid)
            self.assertEqual(keys[name]["hub"], hid)
        self.assertEqual(sorted(keys["新橋"]["codes"]), ["A10", "G08", "JK24", "JO18", "JT02", "JY29"])

    def test_marunouchi_branch(self):
        keys = self.entries()
        self.assertEqual(keys["中野坂上"]["codes"], ["M06", "m06"])
        self.assertEqual(keys["方南町"]["codes"], ["m03"])
        self.assertEqual(keys["新高円寺"]["codes"], ["M03"])
        self.assertEqual(keys["中野新橋"]["codes"], ["m05"])
        self.assertEqual(keys["中野坂上"]["risk"], "medium")

    def test_named_hard_keys(self):
        keys = self.entries()
        for ja in ("浅草橋", "押上", "新橋", "御茶ノ水", "四ツ谷", "高輪ゲートウェイ", "日本橋", "三田", "糀谷"):
            self.assertEqual(keys[ja]["risk"], "high", ja)
            self.assertEqual(keys[ja]["writtenTextJA"], keys[ja]["kana"], ja)
        self.assertEqual(keys["高輪ゲートウェイ"]["kana"], "たかなわげーとうぇい")
        self.assertEqual(keys["山手"]["kana"], "やまて")
        self.assertEqual(keys["東京"]["writtenTextJA"], "東京")

    def test_rule_risks(self):
        keys = self.entries()
        self.assertEqual((keys["浜松町"]["risk"], keys["浜松町"]["reason"]), ("medium", "町讀まち或ちょう"))
        self.assertEqual((keys["霞ケ関"]["risk"], keys["霞ケ関"]["reason"]), ("medium", "ケ讀が"))
        self.assertIn("駒込", keys["馬込"]["reason"])
        self.assertIn("中延", keys["中野"]["reason"])

    def test_variants(self):
        self.assertEqual(sorted(tr.variants(self.ready["voice"]["readings"])),
                         [("中野", "中延"), ("四ツ谷", "四谷三丁目"), ("馬込", "駒込")])

    def test_homographs(self):
        self.assertEqual([(ja, k, o) for ja, k, o, _ in tr.homographs(self.ready, self.game)], [("三田", "みた", "さんだ")])

    def test_table_status(self):
        tables = {e["table"] for e in tr.voice_ledger(self.spec, self.ready, self.game)}
        self.assertEqual(tables, {"record"})

    def test_ledger_report(self):
        text = tr.ledger(self.spec, self.ready, self.game)
        self.assertIn("238 個線別站號 → 187 個語音鍵", text)
        self.assertIn("m06 和 M06 同一個鍵", text)
        self.assertIn("同音異寫：四ツ谷／四谷三丁目", text)
        self.assertIn("三田（本圖 みた，kansai_wave3_spec.json さんだ）", text)
        self.assertIn("馬喰町（ばくろちょう）、麹町（こうじまち）", text)
        self.assertIn("| 中野坂上 | なかのさかうえ | なかのさかうえ | 中 |", text)

    def test_traction_matrix(self):
        m = tr.matrix(self.spec, self.ready)
        self.assertIsNone(m[("jreast:JY", "tokyu:TY")])
        self.assertIsNone(m[("metro:G", "metro:M")])
        self.assertIsNone(m[("toei:A", "keikyu:KK-airport")])
        self.assertEqual(m[("toei:A", "jreast:JY")], "gauge 1435 mm vs 1067 mm")
        self.assertNotIn("gauge", m[("metro:G", "toei:A")])
        self.assertEqual(sum(why is None for why in m.values()), 6 * 6 + 3 * 3 + 2 * 2)

    def test_through_pairs(self):
        pairs = tr.through_pairs(self.spec)
        self.assertEqual([(la, lb) for _, _, la, lb in pairs],
                         [("keikyu:KK", "toei:A"), ("toei:A", "keisei:KS"), ("tokyu:TY", "metro:F"), ("tokyu:TY", "mm:MM")])
        for _, _, la, lb in pairs:
            self.assertIsNone(tr.dispatch_problem(tr.LINE_CLASS[la], tr.LINE_CLASS[lb]))

    def test_blind_spots(self):
        blind = tr.gauge_only_blind_spots(self.spec)
        self.assertEqual(len(blind), 6)
        self.assertIn(("metro:G", "toei:A"), blind)
        self.assertIn(("metro:M", "keikyu:KK-airport"), blind)

    def test_metro_needs_line_codes(self):
        self.assertEqual(tr.systems_needing_line_codes(), {"metro": {1435: ["G", "M"], 1067: ["F"]}})

    def test_game_gauges(self):
        # Decision 1855 registered JR East's, at 1,067 mm.
        self.assertEqual(self.game["gauges"]["jreast"], "cape")
        self.assertEqual(tr.unregistered_systems(self.game), ["keikyu", "keisei", "metro", "mm", "toei", "tokyu"])
        self.assertEqual(tr.game_gauge(self.game["gauges"], "kintetsu:E"), "standard")

    def test_matrix_report(self):
        text = tr.matrix_report(self.spec, self.ready, self.game)
        self.assertIn("| `metro:G` | 1,435 mm／直流 600 V 第三軌 | 未登錄 |", text)
        self.assertIn("| `metro:F`（直通對象） | 1,067 mm／直流 1,500 V 架空線 | 未登錄 |", text)
        self.assertIn("- KK00 ↔ A07（keikyu:KK ↔ toei:A）：通過", text)
        self.assertIn("`metro` 要依線碼分：F → 1067 mm；G、M → 1435 mm", text)
        self.assertIn("- shimbashi：", text)

    def test_airport_catalog(self):
        self.assertEqual(self.game["airport"], {"destination": True, "place": False, "runway": False})

    def test_pending(self):
        self.assertEqual(self.pending(), {
            ("stations", "lat/lon"), ("stations", "lat/lon（精確）"), ("stations", "en"),
            *{(f"plateau:{p}", f) for p in ("tokyo", "shinagawa", "shin-yokohama") for f in ("map", "groundElevationM")},
            ("plateau:tokyo", "trackBearings[中央線上層].modelDeg"),
            ("plateau:tokyo", "plateau.provider"),
            ("plateau:shinagawa", "levels[JR 東日本].modelRailHeightM"),
            ("plateau:shinagawa", "trackBearings[JR 東日本（地面）]"),
            ("plateau:shinagawa", "plateau.provider"),
            ("plateau:shinagawa", "stationLandmark"),
            ("plateau:shin-yokohama", "line"),
            ("plateau:shin-yokohama", "levels[JR 横浜線（1 面 2 線）].modelRailHeightM"),
            ("plateau:shin-yokohama", "trackBearings[JR 横浜線（地面）].modelDeg"),
            ("airport:HND", "KK16.lat/lon"), ("airport:HND", "KK17.lat/lon（精確）"),
            ("airport:HND", "referencePoint/elevationM/runways"), ("airport:HND", "AirportCatalog"),
            ("game", "TrackGauge.ofRealLine"), ("game", "TrackGauge.ofRealLine[metro]"), ("game", "electrification"),
        })
        for item in tr.pending_items(self.spec, self.ready, self.game):
            self.assertTrue(all(tr.text_ok(item[k]) for k in ("scope", "field", "reason", "resolveWhen")), item)

    def test_pending_coordinates_cover_every_code(self):
        items = {i["field"]: i for i in tr.pending_items(self.spec, self.ready, self.game) if i["scope"] == "stations"}
        missing, rough = items["lat/lon"]["codes"], items["lat/lon（精確）"]["codes"]
        self.assertEqual((len(missing), len(rough)), (202, 36))
        self.assertEqual(sorted(missing + rough), sorted(s["code"] for s in self.spec["stations"]))
        self.assertIn("KK16", missing)
        self.assertIn("KK17", rough)

    def test_no_coordinates_invented(self):
        for s in self.spec["stations"]:
            if "hub" not in s:
                self.assertFalse({"lat", "lon", "position"} & set(s), s["code"])
        self.assertNotIn("airport", self.spec)
        text = json.dumps(self.ready, ensure_ascii=False)
        for word in ('"lat"', '"lon"', "elevationM", "runways"):
            self.assertNotIn(word, text)


class Voice(Readiness):
    def test_missing_reading(self):
        del self.ready["voice"]["readings"]["反町"]
        self.assertFinds(self.voice(), "反町 has no reading")

    def test_extra_reading(self):
        self.ready["voice"]["readings"]["馬喰町"] = "ばくろちょう"
        self.assertFinds(self.voice(), "馬喰町 is not a Wave 1 + 2 station")

    def test_katakana_reading(self):
        self.ready["voice"]["readings"]["東京"] = "トウキョウ"
        self.assertFinds(self.voice(), "東京", "not hiragana")

    def test_reading_drops_written_kana(self):
        self.ready["voice"]["readings"]["御茶ノ水"] = "おちゃみず"
        self.assertFinds(self.voice(), "御茶ノ水", "written with ノ")

    def test_mixed_name_reading(self):
        self.ready["voice"]["readings"]["高輪ゲートウェイ"] = "たかなわげいとうえい"
        self.assertFinds(self.voice(), "高輪ゲートウェイ", "ゲートウェイ")

    def test_ke_read_ga_is_fine(self):
        self.assertEqual(self.ready["voice"]["readings"]["保土ケ谷"], "ほどがや")
        self.assertEqual(self.voice(), [])

    def test_high_reason_missing(self):
        self.ready["voice"]["high"]["反町"] = " "
        self.assertFinds(self.voice(), "voice.high", "反町 needs a reason")

    def test_listed_twice(self):
        self.ready["voice"]["medium"]["反町"] = "測試"
        self.assertFinds(self.voice(), "反町 is listed both high and medium")

    def test_risk_list_unknown_station(self):
        self.ready["voice"]["medium"]["麹町"] = "測試"
        self.assertFinds(self.voice(), "voice.medium", "麹町 is not a Wave 1 + 2 station")

    def test_out_of_scope_name_added_to_spec(self):
        self.station("JY27")["ja"] = "麹町"
        self.station("JK22")["ja"] = "麹町"
        self.assertFinds(self.voice(), "麹町 is now in the spec")

    def test_homophone_must_be_high(self):
        self.ready["voice"]["readings"]["大崎"] = "おおもり"
        self.assertFinds(self.voice(), "大崎 sounds like 大森", "list it high")

    def test_other_map_reading_must_be_high(self):
        del self.ready["voice"]["high"]["三田"]
        self.assertFinds(self.voice(), "三田 is read さんだ on another map")

    def test_new_other_map_homograph(self):
        self.game["otherMaps"]["京橋"] = {("けいばし", "test.json")}
        self.assertFinds(self.voice(), "京橋", "けいばし")

    def test_pronunciation_table_conflict(self):
        self.game["pronunciation"]["ja"]["日本橋"] = "にっぽんばし"
        self.assertFinds(self.voice(), "日本橋", "にっぽんばし", "CabAnnouncerPronunciation")

    def test_pronunciation_table_agrees(self):
        self.game["pronunciation"]["ja"]["山手"] = "やまて"
        self.assertEqual(self.voice(), [])
        self.assertEqual(self.entries()["山手"]["table"], "inTable")

    def test_chinese_table_collision(self):
        self.game["pronunciation"]["zh"]["蕨"] = "決"
        self.assertFinds(self.voice(), "蕨", "zh-TW")

    def test_hub_split(self):
        self.station("JT01")["ja"] = "東京駅"
        problems = tr.check_voice(self.spec, self.ready, self.game)
        self.assertFinds(problems, "東京駅 has no reading")

    def test_hub_split_with_reading(self):
        self.station("JT01")["ja"] = "東京駅"
        self.ready["voice"]["readings"]["東京駅"] = "とうきょうえき"
        self.assertFinds(self.voice(), "hub tokyo is split over 2 recording keys")

    def test_key_spanning_hubs(self):
        self.station("KK37")["ja"] = "品川"
        self.assertFinds(self.voice(), "品川 spans hubs")

    def test_branch_end_split_from_main_line(self):
        self.station("m06")["ja"] = "中野新橋"
        self.assertFinds(self.voice(), "branch end m06 and M06 must share one key")

    def test_case_twins_must_not_merge(self):
        self.station("m03")["ja"] = "新高円寺"
        self.ready["voice"]["readings"].pop("方南町")
        self.ready["voice"]["medium"].pop("方南町")
        self.assertFinds(self.voice(), "m03 and M03 differ only in case")

    def test_missing_code_in_ledger(self):
        entries = tr.voice_ledger(self.spec, self.ready, self.game)
        with mock.patch.object(tr, "voice_ledger", return_value=entries[1:]):
            self.assertFinds(tr.check_voice(self.spec, self.ready, self.game), "exactly one recording key")

    def test_contract_failure_comes_first(self):
        self.station("JY26")["ja"] = "高輪"
        self.assertFinds(self.problems(), "contract:", "JY26")


class Traction(Readiness):
    def test_dispatch_problem(self):
        self.assertIsNone(tr.dispatch_problem("cape-dc1500-overhead", "cape-dc1500-overhead"))
        self.assertEqual(tr.dispatch_problem("standard-dc600-thirdRail", "standard-dc1500-overhead"),
                         "power DC 600 V vs DC 1500 V; collection thirdRail vs overhead")
        self.assertEqual(tr.dispatch_problem("nope", "cape-dc1500-overhead"), "unknown traction class")

    def test_line_class_changed_in_json_only(self):
        self.ready["traction"]["lines"]["metro:G"]["class"] = "standard-dc1500-overhead"
        self.assertFinds(self.traction(), "metro:G", "differs from the checker")

    def test_class_table_changed(self):
        self.ready["traction"]["classes"]["standard-dc600-thirdRail"]["volts"] = 750
        self.assertFinds(self.traction(), "standard-dc600-thirdRail", "differ from the checker")

    def test_single_source(self):
        self.ready["traction"]["lines"]["tokyu:TY"]["sources"] = ["only one"]
        self.assertFinds(self.traction(), "tokyu:TY", "sources")

    def test_missing_partner(self):
        del self.ready["traction"]["lines"]["mm:MM"]
        self.assertFinds(self.traction(), "every Wave 1 + 2 line and through partner")

    def test_fukutoshin_wrong_gauge_breaks_through(self):
        with mock.patch.dict(tr.LINE_CLASS, {"metro:F": "standard-dc1500-overhead"}):
            self.assertFinds(self.traction(), "through TY01↔metro:F16", "gauge 1067 mm vs 1435 mm")

    def test_asakusa_third_rail_breaks_through(self):
        with mock.patch.dict(tr.LINE_CLASS, {"toei:A": "standard-dc600-thirdRail"}):
            problems = self.traction()
        self.assertFinds(problems, "through KK00↔A07", "power")
        self.assertFinds(problems, "through A20↔keisei:KS45", "collection")

    def test_through_fleet(self):
        self.ready["traction"]["rollingStock"]["tokyu:TY|5050系"] = "standard-dc1500-overhead"
        problems = self.traction()
        self.assertFinds(problems, "fleet guard", "5050系")
        self.assertFinds(problems, "5050系 of tokyu:TY cannot run on metro:F")

    def test_unknown_through_line(self):
        with mock.patch.dict(tc.THROUGH, {"A20": "keisei:XX45"}):
            self.assertFinds(self.traction(), "unknown line keisei:XX")

    def test_ginza_train_on_jr(self):
        self.line("jreast:JY")["rollingStock"].append({"series": "1000系", "cars": [11], "maxKmh": 65})
        self.assertFinds(self.traction(), "jreast:JY|1000系 is not classed")

    def test_series_dropped_from_spec(self):
        self.line("toei:A")["rollingStock"][0]["series"] = "5300形"
        self.assertFinds(self.traction(), "toei:A|5500形 is not in the spec")

    def test_verification_missing(self):
        self.ready["traction"]["verification"] = ""
        self.assertFinds(self.traction(), "verification is missing")

    def test_game_registers_wrong_gauge(self):
        self.game["gauges"]["tokyu"] = "standard"
        self.assertFinds(self.traction(), "tokyu:TY", ".standard", "1067 mm")

    def test_game_registers_metro_without_line_codes(self):
        self.game["gauges"]["metro"] = "standard"
        self.assertFinds(self.traction(), "metro:F", ".standard", "1067 mm")

    def test_game_registers_shinkansen_gauge(self):
        self.game["gauges"]["keikyu"] = "shinkansen"
        self.assertFinds(self.traction(), "keikyu:KK", ".shinkansen")

    def test_game_registers_right_gauges(self):
        self.game["gauges"].update(jreast="cape", tokyu="cape", mm="cape", toei="standard", keikyu="standard",
                                   keisei="standard", metro=("byLine", {"F"}, "cape", "standard"))
        self.assertEqual(self.traction(), [])
        pending = self.pending()
        self.assertNotIn(("game", "TrackGauge.ofRealLine"), pending)
        self.assertIn(("game", "TrackGauge.ofRealLine[metro]"), pending)

    def test_pack_open_drops_game_items(self):
        self.spec["game"]["tokyo_pack_in_game"] = True
        pending = self.pending()
        self.assertFalse({p for p in pending if p[0] == "game"})
        self.assertNotIn(("plateau:tokyo", "map"), pending)


class GameSources(Readiness):
    def test_real_airport_catalog_parses(self):
        source = (tr.ROOT / self.ready["airportCatalog"]["source"]).read_text(encoding="utf-8")
        self.assertTrue(tr.parse_airport_catalog(source)["destination"])

    def test_airport_catalog_missing_tables(self):
        with self.assertRaisesRegex(ValueError, "cannot locate"):
            tr.parse_airport_catalog("enum AirportCatalog {}")

    def test_airport_catalog_with_haneda(self):
        swift = ('static let destinations = ["hnd": ("東京羽田", "Tokyo Haneda", false)]\n'
                 'Place(key: "hnd", chinese: "羽田")\nstatic let runways: [String: Int64] = ["hnd": 3_360]\n')
        self.assertEqual(tr.parse_airport_catalog(swift), {"destination": True, "place": True, "runway": True})
        self.game["airport"] = tr.parse_airport_catalog(swift)
        self.assertNotIn(("airport:HND", "AirportCatalog"), self.pending())

    def test_other_map_readings(self):
        readings = self.game["otherMaps"]
        self.assertIn(("さんだ", "tools/kansai-map/kansai_wave3_spec.json"), readings["三田"])
        self.assertEqual({k for k, _ in readings["名古屋"]}, {"なごや"})

    def test_other_map_file_missing(self):
        self.ready["voice"]["otherMapReadings"].append("tools/nowhere.json")
        with self.assertRaises(OSError):
            tr.load_game(self.ready)

    def test_line_of_boundary_nodes(self):
        stations = {s["code"]: s for s in self.spec["stations"]}
        self.assertEqual(tr.line_of("keisei:KS45", stations), "keisei:KS")
        self.assertEqual(tr.line_of("m06", stations), "metro:M")
        self.assertEqual(tr.line_of("KK00", stations), "keikyu:KK")


class PlateauAndHaneda(Readiness):
    def check(self):
        return tr.check_plateau_and_haneda(self.spec)

    def test_empty_registration(self):
        self.plateau("tokyo")["registration"] = {}
        self.assertFinds(self.check(), "plateau:tokyo", "registration")

    def test_raised_station_without_rail_height(self):
        self.plateau("shin-yokohama")["stationLandmark"][0]["railHeightM"] = None
        self.assertFinds(self.check(), "plateau:shin-yokohama", "railHeightM")

    def test_shinagawa_option_without_when(self):
        del self.plateau("shinagawa")["stationLandmark"][1]["when"]
        self.assertFinds(self.check(), "plateau:shinagawa", "when")

    def test_bearing_out_of_range(self):
        self.plateau("tokyo")["trackBearings"][0]["osmDeg"] = 400
        self.assertFinds(self.check(), "plateau:tokyo", "osmDeg")

    def test_bearing_gap_wraps(self):
        self.assertAlmostEqual(tr.bearing_gap(359.85, 0.0), 0.15)
        self.plateau("tokyo")["trackBearings"][0]["modelDeg"] = 19.0
        self.assertIn(("plateau:tokyo", "trackBearings[新幹線＋在來線（高架）]"), self.pending())

    def test_level_mismatch_is_pending(self):
        self.plateau("tokyo")["levels"][1]["model"] = "ground"
        self.assertIn(("plateau:tokyo", "levels[JR 在來線 3–10 番]"), self.pending())

    def test_haneda_terminal_3_in_hub(self):
        self.spec["interchanges"]["haneda"]["members"] = ["KK16", "KK17"]
        self.assertFinds(self.check(), "haneda")

    def test_haneda_terminals_swapped(self):
        self.station("KK17")["ja"], self.station("KK16")["ja"] = self.station("KK16")["ja"], self.station("KK17")["ja"]
        self.assertFinds(self.check(), "KK17 is Terminal 1 and 2")

    def test_haneda_t3_measured(self):
        self.station("KK16").update(lat=35.544, lon=139.768)
        self.assertNotIn(("airport:HND", "KK16.lat/lon"), self.pending())

    def test_airport_block_added(self):
        self.spec["airport"] = {"iata": "HND"}
        self.assertNotIn(("airport:HND", "referencePoint/elevationM/runways"), self.pending())


class Header(Readiness):
    def test_wrong_decision(self):
        self.ready["decision"] = 1472
        self.assertFinds(self.problems(), "unexpected version, decision or spec")

    def test_bad_date(self):
        self.ready["checkedOn"] = "2026-13-01"
        self.assertFinds(self.problems(), "checkedOn")

    def test_duplicate_json_key(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "r.json"
            path.write_text('{"version": 1, "version": 2}', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "duplicate"):
                tr.load_readiness(path)


class Command(Readiness):
    def run_main(self, *arguments):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = tr.main(list(arguments))
        return code, out.getvalue(), err.getvalue()

    def test_default(self):
        code, out, _ = self.run_main()
        self.assertEqual(code, 0)
        self.assertIn("238 station codes -> 187 voice keys", out)
        self.assertIn("4 through pairs", out)

    def test_ledger(self):
        code, out, _ = self.run_main("--ledger")
        self.assertEqual(code, 0)
        self.assertIn("共 187 段", out)

    def test_matrix(self):
        code, out, _ = self.run_main("--matrix")
        self.assertEqual(code, 0)
        self.assertIn("TY21 ↔ mm:MM01", out)

    def test_pending(self):
        code, out, _ = self.run_main("--pending")
        self.assertEqual(code, 0)
        self.assertIn('"scope": "airport:HND"', out)
        json.loads(out)

    def test_options_exclusive(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            tr.main(["--ledger", "--matrix"])

    def test_broken_readiness_file(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "r.json"
            path.write_text("{", encoding="utf-8")
            with mock.patch.object(tr, "READINESS", path):
                code, _, err = self.run_main()
        self.assertEqual(code, 1)
        self.assertIn("invalid contract, readiness or game data", err)


if __name__ == "__main__":
    unittest.main()
