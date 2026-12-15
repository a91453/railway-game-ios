"""Decision 1487: tests of `tts_announcement_contracts.py` and the table it
checks. Each check is shown passing on the committed table and failing on
a copy broken one way.

    python3 -I -m unittest discover -s tools/japan-corridor -p 'test_tts_announcement.py' -v
"""

from __future__ import annotations

import copy
import importlib.util
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("tts_announcement_contracts", HERE / "tts_announcement_contracts.py")
contracts = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(contracts)

ROOT = contracts.ROOT
SPEC = contracts.load_spec(ROOT)


def broken():
    return copy.deepcopy(SPEC)


def entry(spec, key):
    return next(e for e in spec["entries"] if e["stationKey"] == key)


def has(problems, prefix):
    return any(p.startswith(prefix) for p in problems)


class CommittedTableTests(unittest.TestCase):
    def test_every_check_passes(self):
        self.assertEqual(contracts.all_problems(SPEC, ROOT), [])

    def test_counts(self):
        entries = SPEC["entries"]
        self.assertEqual(len(entries), 136)
        self.assertEqual(sum(e["source"] == "tokaido-sanyo-shinkansen" for e in entries), 35)
        self.assertEqual(sum(e["source"] == "nagoya-wave1" for e in entries), 22)
        self.assertEqual(sum(e["source"] == "tokyo-wave12" for e in entries), 74)
        self.assertEqual(len(SPEC["shinkansenOrder"]), 35)
        self.assertEqual(SPEC["shinkansenOrder"][0], "jp-tokyo:東京")
        self.assertEqual(SPEC["shinkansenOrder"][-1], "fukuoka:博多")
        self.assertEqual(len(SPEC["templates"]), 12)

    def test_every_wave_key_at_risk_is_covered(self):
        nagoya, problems = contracts.nagoya_keys(ROOT)
        self.assertEqual(problems, [])
        tokyo, problems = contracts.tokyo_keys(ROOT)
        self.assertEqual(problems, [])
        keys = {e["stationKey"] for e in SPEC["entries"]}
        nagoya_at_risk = [k for k in nagoya if k["risk"] != "low"]
        tokyo_at_risk = [k for k in tokyo if k["risk"] != "low"]
        self.assertEqual(len(nagoya_at_risk), 22)
        self.assertEqual(len(tokyo_at_risk), 74)
        for key in nagoya_at_risk:
            self.assertIn(f"jp-nagoya:{key['jaName']}", keys)
        for key in tokyo_at_risk:
            self.assertIn(f"jp-tokyo:{key['key']}", keys)

    def test_aioi(self):
        key = "jp-sanyo:相生"
        self.assertEqual(contracts.spoken_text(SPEC, key, "ja"), "あいおい")
        self.assertEqual(contracts.spoken_text(SPEC, key, "zhHant"), "香生")
        self.assertEqual(contracts.spoken_text(SPEC, key, "en"), "Aioi")
        self.assertEqual(contracts.render(SPEC, "approachingStation", key, "ja", door="left"), "まもなく、あいおいです。お出口は左側です。")
        self.assertEqual(contracts.render(SPEC, "approachingStation", key, "zhHant", door="right"), "列車即將抵達香生。請由右側車門下車。")
        self.assertEqual(
            contracts.render(SPEC, "approachingStation", key, "en", door="left"),
            "We will soon arrive at Aioi. The doors on the left side will open.",
        )

    def test_low_risk_keeps_kanji_and_high_risk_reads_kana(self):
        self.assertEqual(contracts.spoken_text(SPEC, "fukuoka:博多", "ja"), "博多")
        self.assertEqual(contracts.spoken_text(SPEC, "jp-tokyo:日暮里", "ja"), "にっぽり")
        self.assertEqual(contracts.spoken_text(SPEC, "jp-kansai:米原", "ja"), "まいばら")
        self.assertEqual(contracts.spoken_text(SPEC, "jp-nagoya:名古屋城", "en"), "Nagoyajo")
        self.assertEqual(contracts.spoken_text(SPEC, "jp-nagoya:蒲郡", "en"), "Gamagori")
        self.assertIsNone(contracts.spoken_text(SPEC, "jp-tokyo:神田", "ja"))

    def test_interchange_lists_lines_in_each_language(self):
        lines = [c["name"] for c in SPEC["corridors"]]
        key = "jp-kansai:新大阪"
        self.assertEqual(
            contracts.render(SPEC, "approachingInterchange", key, "ja", transfers=lines[:2]),
            "まもなく、新大阪です。東海道新幹線、山陽新幹線は、お乗り換えです。",
        )
        self.assertEqual(
            contracts.render(SPEC, "approachingInterchange", key, "en", transfers=lines),
            "We will soon arrive at Shin-Osaka. Please change here for "
            "Tokaido Shinkansen line, Sanyo Shinkansen line and Kyushu Shinkansen line.",
        )
        self.assertIsNone(contracts.render(SPEC, "approachingInterchange", key, "en", transfers=[]))

    def test_through_border(self):
        self.assertEqual(
            contracts.through_border(SPEC, "portal-tokaido-east", "jp-tokyo", "jp-tokyo:熱海", "ja"),
            "この列車は、まもなくしんたんなトンネルを通過し、首都圏に入ります。次は、あたみに停まります。",
        )
        self.assertEqual(
            contracts.through_border(SPEC, "portal-tokaido-central", "jp-nagoya", "jp-nagoya:岐阜羽島", "zhHant"),
            "本列車即將進入東海地區。下一停靠站，岐阜羽島。",
        )
        # The next stop must be in the region entered.
        self.assertIsNone(contracts.through_border(SPEC, "portal-tokaido-east", "jp-tokyo", "jp-nagoya:三島", "en"))
        self.assertIsNone(contracts.through_border(SPEC, "portal-hokuriku-south", "jp-kansai", "jp-kansai:京都", "en"))

    def test_terminating(self):
        self.assertEqual(
            contracts.render(SPEC, "terminatingStation", "fukuoka:博多", "en", door="right"),
            "We will soon make our final stop at Hakata. Please make sure you have all your belongings with you. "
            "The doors on the right side will open.",
        )

    def test_script_guard(self):
        self.assertTrue(contracts.is_pure(SPEC, "まもなく、あいおいです。", "ja"))
        self.assertFalse(contracts.is_pure(SPEC, "まもなく、Aioiです。", "ja"))
        self.assertFalse(contracts.is_pure(SPEC, "まもなく、新神戶です。", "ja"))
        self.assertFalse(contracts.is_pure(SPEC, "列車即將抵達あいおい。", "zhHant"))
        self.assertFalse(contracts.is_pure(SPEC, "列車即將抵達京浜東北線。", "zhHant"))
        self.assertFalse(contracts.is_pure(SPEC, "We will soon arrive at 相生.", "en"))
        self.assertFalse(contracts.is_pure(SPEC, "We will soon arrive at Ōbu.", "en"))
        # A name passed in the wrong language makes no announcement.
        ja_name = {"ja": "京浜東北線", "zhHant": "京浜東北線", "en": "Keihin-Tohoku Line"}
        self.assertIsNone(contracts.render(SPEC, "approachingInterchange", "jp-tokyo:新橋", "zhHant", transfers=[ja_name]))

    def test_swift_parses_like_the_json(self):
        swift = contracts.swift_spec(ROOT)
        self.assertEqual(len(swift["entries"]), 136)
        self.assertEqual(swift["templates"], SPEC["templates"])


class BrokenTableTests(unittest.TestCase):
    def test_kanji_in_reading(self):
        spec = broken()
        entry(spec, "jp-sanyo:相生")["jaHiragana"] = "あい生"
        self.assertTrue(has(contracts.check_internal(spec), "notReading jp-sanyo:相生"))

    def test_katakana_in_reading(self):
        spec = broken()
        entry(spec, "jp-tokyo:高輪ゲートウェイ")["jaHiragana"] = "たかなわゲートウェイ"
        self.assertTrue(has(contracts.check_internal(spec), "notReading jp-tokyo:高輪ゲートウェイ"))

    def test_missing_nagoya_high_risk_station(self):
        spec = broken()
        spec["entries"] = [e for e in spec["entries"] if e["stationKey"] != "jp-nagoya:八事"]
        problems = contracts.check_wiring(spec, ROOT)
        self.assertIn("missingWaveEntry jp-nagoya:八事", problems)
        self.assertTrue(has(contracts.check_internal(spec), "countMismatch entries"))

    def test_missing_tokyo_medium_risk_station(self):
        spec = broken()
        spec["entries"] = [e for e in spec["entries"] if e["stationKey"] != "jp-tokyo:浜松町"]
        self.assertIn("missingWaveEntry jp-tokyo:浜松町", contracts.check_wiring(spec, ROOT))

    def test_kana_in_english(self):
        spec = broken()
        entry(spec, "jp-tokyo:鶯谷")["enDisplay"] = "うぐいすだに"
        self.assertTrue(has(contracts.check_internal(spec), "enDisplayNotASCII jp-tokyo:鶯谷"))
        self.assertTrue(has(contracts.check_render(spec), "render approachingStation|en|jp-tokyo:鶯谷"))

    def test_kanji_in_english_name(self):
        spec = broken()
        entry(spec, "jp-tokyo:鶯谷")["enName"] = "Uguisu谷"
        self.assertTrue(has(contracts.check_internal(spec), "enNotLatin jp-tokyo:鶯谷"))

    def test_kana_in_chinese(self):
        spec = broken()
        entry(spec, "jp-nagoya:金城ふ頭")["zhName"] = "金城ふ頭"
        self.assertTrue(has(contracts.check_internal(spec), "zhHasKana jp-nagoya:金城ふ頭"))
        spec = broken()
        entry(spec, "jp-sanyo:相生")["zhOverride"] = "あいおい"
        self.assertTrue(has(contracts.check_internal(spec), "zhHasKana jp-sanyo:相生"))

    def test_duplicate_key(self):
        spec = broken()
        spec["entries"].append(copy.deepcopy(entry(spec, "jp-tokyo:日暮里")))
        self.assertIn("duplicateKey jp-tokyo:日暮里", contracts.check_internal(spec))

    def test_reading_differs_from_wiring_spec(self):
        spec = broken()
        entry(spec, "jp-tokyo:三田")["jaHiragana"] = "さんだ"
        self.assertIn("waveMismatch jp-tokyo:三田 jaHiragana", contracts.check_wiring(spec, ROOT))
        spec = broken()
        entry(spec, "jp-nagoya:上社")["jaHiragana"] = "かみしゃ"
        self.assertIn("waveMismatch jp-nagoya:上社 jaHiragana", contracts.check_wiring(spec, ROOT))

    def test_risk_differs_from_wiring_spec(self):
        spec = broken()
        entry(spec, "jp-tokyo:駒込")["jaRisk"] = "high"
        self.assertIn("waveMismatch jp-tokyo:駒込 jaRisk", contracts.check_wiring(spec, ROOT))

    def test_rows_differ_from_wiring_spec(self):
        spec = broken()
        entry(spec, "jp-tokyo:中野坂上")["sourceRows"] = ["metro:M|M06"]
        self.assertIn("waveMismatch jp-tokyo:中野坂上 sourceRows", contracts.check_wiring(spec, ROOT))

    def test_names_differ_from_nagoya(self):
        spec = broken()
        entry(spec, "jp-nagoya:稲永")["zhName"] = "稲永"
        self.assertIn("waveMismatch jp-nagoya:稲永 zhName", contracts.check_wiring(spec, ROOT))
        spec = broken()
        entry(spec, "jp-nagoya:大府")["enDisplay"] = "Oobu"
        self.assertIn("waveMismatch jp-nagoya:大府 enDisplay", contracts.check_wiring(spec, ROOT))

    def test_low_risk_wave_key_is_not_an_entry(self):
        spec = broken()
        extra = copy.deepcopy(entry(spec, "jp-tokyo:日暮里"))
        extra.update(stationKey="jp-tokyo:神田", jaName="神田", zhName="神田", enName="Kanda", enDisplay="Kanda",
                     jaHiragana="かんだ", jaRisk="low", sourceRows=["jreast:JY|JY02"])
        spec["entries"].append(extra)
        self.assertIn("extraWaveEntry jp-tokyo:神田", contracts.check_wiring(spec, ROOT))

    def test_outside_wave_name_on_a_wave_line(self):
        spec = broken()
        target = entry(spec, "jp-nagoya:御器所")
        target.update(stationKey="jp-nagoya:八事", jaName="八事")
        self.assertIn("outsideWaveCollides jp-nagoya:八事", contracts.check_wiring(spec, ROOT))

    def test_out_of_scope_reading(self):
        spec = broken()
        entry(spec, "jp-tokyo:馬喰町")["jaHiragana"] = "ばくろうちょう"
        self.assertIn("waveMismatch jp-tokyo:馬喰町 namedOutOfScope", contracts.check_wiring(spec, ROOT))

    def test_override_that_changes_nothing(self):
        spec = broken()
        entry(spec, "jp-sanyo:相生")["zhOverride"] = "相生"
        self.assertIn("overrideUnchanged jp-sanyo:相生", contracts.check_internal(spec))

    def test_template_missing_placeholder(self):
        spec = broken()
        form = next(t for t in spec["templates"] if t["kind"] == "approachingInterchange" and t["language"] == "en")
        form["body"] = "We will soon arrive at {station}."
        self.assertIn("template approachingInterchange|en", contracts.check_internal(spec))

    def test_template_in_the_wrong_script(self):
        spec = broken()
        form = next(t for t in spec["templates"] if t["kind"] == "approachingStation" and t["language"] == "zhHant")
        form["body"] = "まもなく{station}。"
        self.assertIn("template approachingStation|zhHant", contracts.check_internal(spec))

    def test_chinese_glyph_in_japanese_template(self):
        spec = broken()
        form = next(t for t in spec["templates"] if t["kind"] == "terminatingStation" and t["language"] == "ja")
        form["body"] = "まもなく、終點、{station}です。"
        self.assertTrue(has(contracts.check_render(spec), "render terminatingStation|ja|"))
        self.assertTrue(has(contracts.check_internal(spec), "script ja|"))

    def test_traditional_glyph_in_japanese_name(self):
        spec = broken()
        entry(spec, "jp-kansai:新神戸")["jaName"] = "新神戶"
        self.assertTrue(has(contracts.check_internal(spec), "script ja|"))

    def test_kokuji_needs_a_chinese_homophone(self):
        spec = broken()
        entry(spec, "jp-nagoya:高畑")["zhOverride"] = None
        self.assertIn("script zh|jp-nagoya:高畑", contracts.check_internal(spec))
        self.assertTrue(has(contracts.check_render(spec), "render approachingStation|zhHant|jp-nagoya:高畑"))

    def test_markers_in_both_lists(self):
        spec = broken()
        spec["scriptMarkers"]["jaOnly"] += "國"
        self.assertIn("script markers", contracts.check_internal(spec))

    def test_shinkansen_order(self):
        spec = broken()
        order = spec["shinkansenOrder"]
        order[4], order[5] = order[5], order[4]
        self.assertIn("order regions", contracts.check_internal(spec))

    def test_border_disagrees_with_portal_catalog(self):
        spec = broken()
        spec["borders"][0]["toRegion"] = "jp-kansai"
        self.assertIn("border portal-kanmon", contracts.check_portals(spec, ROOT))
        spec = broken()
        spec["borders"][2]["corridorID"] = "sanyo-shinkansen"
        self.assertIn("border portal-tokaido-central system", contracts.check_portals(spec, ROOT))

    def test_announcer_conflict(self):
        spec = broken()
        entry(spec, "fukuoka:小倉")["jaHiragana"] = "おぐら"
        self.assertIn("announcerConflict ja|fukuoka:小倉", contracts.check_announcer(spec, ROOT))

    def test_map_pack_names(self):
        spec = broken()
        entry(spec, "jp-kansai:新神戸")["enName"] = "Shinkobe"
        self.assertIn("packMismatch kansai|sanyoshinkansen|新神戶", contracts.check_packs(spec, ROOT))

    def test_plateau_names(self):
        spec = broken()
        entry(spec, "jp-nagoya:浜松")["zhName"] = "浜松"
        self.assertIn("plateauMismatch jp-nagoya:浜松", contracts.check_plateau(spec, ROOT))

    def test_swift_out_of_step(self):
        text = (ROOT / contracts.SWIFT_SPEC).read_text(encoding="utf-8")
        self.assertEqual(contracts.check_swift_sync(SPEC, ROOT, text), [])
        changed = text.replace('kana: "あいおい"', 'kana: "あいおう"', 1)
        self.assertNotEqual(changed, text)
        self.assertIn("swift entry jp-sanyo:相生 jaHiragana", contracts.check_swift_sync(SPEC, ROOT, changed))
        changed = text.replace('zhOverride: "香生", ', "", 1)
        self.assertIn("swift entry jp-sanyo:相生 zhOverride", contracts.check_swift_sync(SPEC, ROOT, changed))
        changed = text.replace('jaOnly: "国鉄', 'jaOnly: "鉄', 1)
        self.assertIn("swift scriptMarkers", contracts.check_swift_sync(SPEC, ROOT, changed))
        changed = text.replace("static let expectedEntries = 136", "static let expectedEntries = 135", 1)
        self.assertIn("swift expected", contracts.check_swift_sync(SPEC, ROOT, changed))


if __name__ == "__main__":
    unittest.main()
