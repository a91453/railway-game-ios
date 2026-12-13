"""Offline regression tests for decision 1369. Mutations only touch in-memory copies."""
from collections import Counter
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kansai_wave3_contracts as wc  # noqa: E402


class Contract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = wc.load_contract()

    def setUp(self):
        self.spec = copy.deepcopy(self.original)

    def stop(self, code, line=None):
        return next(s for lid, s in wc.rows(self.spec) if s["code"] == code and line in (None, lid))

    def assertFinds(self, problems, *words):
        self.assertTrue(any(all(w in p for w in words) for p in problems), (words, problems))


class StationTable(Contract):
    def test_inventory(self):
        stops = list(wc.rows(self.spec))
        self.assertEqual(len(stops), 197)
        self.assertEqual(len({s["canonicalKey"] for _, s in stops}), 183)
        self.assertEqual(Counter(s["status"] for _, s in stops), {"new": 131, "existing": 64, "shared": 2})
        self.assertEqual(Counter(s["risk"] for _, s in stops), {"高": 84, "中": 61, "低": 52})
        self.assertEqual([s["code"] for _, s in stops if s["lat"] is None], [f"Y{i}" for i in range(11, 22)])

    def test_ledger(self):
        table = wc.ledger(self.spec)
        for part in ("197 | 64 | 2 | 131", "3A 59", "3B 64", "3C 8", "121", "78", "70", "喜連瓜破"):
            self.assertIn(part, table)

    def test_duplicate_json_property(self):
        with self.assertRaisesRegex(ValueError, "duplicate JSON key"):
            wc.unique_object([("M11", 1), ("M11", 2)])

    def test_missing_line(self):
        self.spec["lines"].pop()
        self.assertFinds(wc.check_everything(self.spec), "missing", "line")

    def test_wrong_wave(self):
        self.spec["lines"][-1]["wave"] = "3B"
        self.assertFinds(wc.check_stations(self.spec), "3C")

    def test_duplicate_code(self):
        self.stop("JR-H42")["code"] = "JR-H43"
        self.assertFinds(wc.check_stations(self.spec), "duplicate code", "JR-H43")

    def test_wrong_station_order(self):
        self.spec["lines"][-1]["stations"].reverse()
        self.assertFinds(wc.check_stations(self.spec), "osakametro:Y", "sequence")

    def test_missing_translation(self):
        for field in ("stationKey", "ja", "en"):
            with self.subTest(field=field):
                s = self.stop("M07")
                old = s.pop(field)
                self.assertFinds(wc.check_everything(self.spec), "M07", field)
                s[field] = old

    def test_coordinates(self):
        self.stop("T19")["lon"] = 35.0
        self.stop("Y11")["lat"] = 34.7
        problems = wc.check_stations(self.spec)
        self.assertFinds(problems, "T19", "outside")
        self.assertFinds(problems, "Y11", "pending")

    def test_readings(self):
        for code, kana in {"HK-03": "じゅうそう", "JR-H39": "はなてん", "JR-H34": "しじょうなわて",
                           "T33": "きれうりわり", "JR-G61": "さんだ", "JR-H22": "じぇいあーるみやまき",
                           "T23": "たにまちよんちょうめ"}.items():
            self.assertEqual(self.stop(code)["writtenText_ja"], kana)
            self.assertEqual(self.stop(code)["risk"], "高")

    def test_missing_reading(self):
        del self.stop("JR-H39")["kana"]
        self.assertFinds(wc.check_everything(self.spec), "JR-H39", "kana")

    def test_kanji_or_katakana_in_kana(self):
        for bad in ("放出", "ハナテン", "はなten"):
            self.stop("JR-H39").update(kana=bad, writtenText_ja=bad)
            self.assertFinds(wc.check_stations(self.spec), "JR-H39", "hiragana")

    def test_medium_and_high_use_kana(self):
        for code in ("T33", "T20"):
            self.stop(code)["writtenText_ja"] = self.stop(code)["ja"]
            self.assertFinds(wc.check_stations(self.spec), code, "writtenText_ja", "kana")

    def test_unknown_risk(self):
        self.stop("T33")["risk"] = "?"
        self.assertFinds(wc.check_stations(self.spec), "risk")

    def test_pending_names(self):
        pending = self.spec["pronunciation"]["pending"]
        self.assertEqual(len(set(pending)), 121)
        self.assertTrue({"寶塚", "塚口", "放出"} <= set(pending))
        self.assertFalse({"天滿橋", "中津", "弁天町", "森之宮"} & set(pending))

    def test_pending_replaced_by_recorded(self):
        self.spec["pronunciation"]["pending"][0] = "中津"
        self.assertFinds(wc.check_pronunciation(self.spec), "partition")

    def test_wave2_assignment(self):
        self.spec["pronunciation"]["wave2"]["九條"] = "hanshin:HS"
        self.assertFinds(wc.check_pronunciation(self.spec), "Wave 2", "九條")


class Boundaries(Contract):
    def test_esaka_is_one_station_with_two_m11_stops(self):
        self.assertEqual(self.spec["shared"]["osakametro|江坂"], ["osakametro:M|M11", "kitaosaka:NB|M11"])
        self.stop("M11", "kitaosaka:NB")["canonicalKey"] = "kitaosaka|江坂"
        self.assertFinds(wc.check_shared(self.spec), "M11", "canonicalKey")

    def test_shared_stops_reuse_an_identity(self):
        for a, b in (("T23", "C18"), ("HK-02", "HK-02T"), ("JR-H41", "JR-H41Z"), ("JR-H49", "JR-G49")):
            self.assertEqual(self.stop(a)["canonicalKey"], self.stop(b)["canonicalKey"])
        self.stop("T23")["status"] = "new"
        self.assertFinds(wc.check_shared(self.spec), "T23", "shared")

    def test_shared_name_drift(self):
        self.stop("HK-02T")["en"] = "Nakatu"
        self.assertFinds(wc.check_shared(self.spec), "中津", "inconsistent")

    def test_missing_jr_interchange(self):
        self.spec["shared"]["jrwest|京橋"].remove("jrwest:O|JR-O08")
        self.assertFinds(wc.check_shared(self.spec), "shared", "京橋")

    def test_forbidden_mergers(self):
        for code, other in (("T20", "M16"), ("Y11", "M16"), ("JR-H44", "JR-G47"), ("JR-G56", "HK-56"),
                            ("JR-G50", "HK-06"), ("HK-02", "M15"), ("HK-61", "M14")):
            with self.subTest(code=code):
                s = self.stop(code)
                original = s["canonicalKey"]
                s["canonicalKey"] = self.stop(other)["canonicalKey"]
                self.assertFinds(wc.check_shared(self.spec), code, "canonicalKey")
                s["canonicalKey"] = original

    def test_missing_separation_rule(self):
        self.spec["separate"].pop()
        self.assertFinds(wc.check_shared(self.spec), "separate")

    def test_missing_level(self):
        del self.spec["trackLevels"]["osakametro:Y|西梅田"]
        self.assertFinds(wc.check_levels(self.spec), "planned", "西梅田")

    def test_wrong_deck(self):
        self.spec["trackLevels"]["osakametro:C|弁天町"] = ["elevated", 0]
        self.spec["trackLevels"]["osakametro:T|天王寺"] = ["underground", 1]
        problems = wc.check_levels(self.spec)
        self.assertFinds(problems, "弁天町")
        self.assertFinds(problems, "天王寺")

    def test_takarazuka_stays_undeclared(self):
        self.spec["trackLevels"]["jrwest:G|寶塚"] = ["ground", 0]
        self.assertFinds(wc.check_levels(self.spec), "寶塚", "undeclared")


class GameData(Contract):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.shipped = wc.load_game()

    def setUp(self):
        super().setUp()
        self.game = copy.deepcopy(self.shipped)

    def section(self, lid):
        return next(s for line in self.game["lines"] for s in line["sections"]
                    if s["system"] + ":" + s["lineID"] == lid)

    def test_current_game(self):
        self.assertEqual(wc.check_everything(self.spec, self.game), [])
        self.assertEqual(len(self.game["trackLevels"]), 28)
        self.assertEqual(len(self.spec["trackLevels"]), 24)
        self.assertEqual(len(self.game["index"]["entries"]), 268)

    def test_existing_name_changed(self):
        self.section("hankyu:HK")["stations"][1][4] = "Thirteen"
        self.assertFinds(wc.check_lines_in_game(self.spec, self.game), "kansai_lines.json", "hankyu:HK")

    def test_existing_station_order_changed(self):
        self.section("osakametro:M")["stations"].reverse()
        self.assertFinds(wc.check_lines_in_game(self.spec, self.game), "osakametro:M", "order")

    def test_anchor_code_changed(self):
        self.section("jrwest:O")["stations"][7][0] = "JR-O99"
        self.assertFinds(wc.check_lines_in_game(self.spec, self.game), "anchor", "JR-O08")

    def test_line_added(self):
        self.game["lines"].append({"sections": [{"system": "jrwest", "lineID": "G", "stations": []}]})
        self.assertFinds(wc.check_lines_in_game(self.spec, self.game), "kansai_lines.json", "jrwest:G")

    def test_missing_audio(self):
        self.game["index"]["entries"].pop(0)
        self.assertFinds(wc.check_cab_audio(self.spec, self.game), "coverage", "我孫子", "en-US")

    def test_recording_changed(self):
        self.game["audio"] = bytes([self.game["audio"][0] ^ 1]) + self.game["audio"][1:]
        self.assertFinds(wc.check_cab_audio(self.spec, self.game), "SHA256", "我孫子")

    def test_script_changed(self):
        self.game["index"]["entries"][0]["writtenText"] = "Unknown"
        self.assertFinds(wc.check_cab_audio(self.spec, self.game), "script", "我孫子")

    def test_duplicate_audio(self):
        entries = self.game["index"]["entries"]
        entries[1] = entries[0]
        self.assertFinds(wc.check_cab_audio(self.spec, self.game), "duplicate cab audio")

    def test_offset_changed(self):
        self.game["index"]["entries"][0]["offset"] += 1
        self.assertFinds(wc.check_cab_audio(self.spec, self.game), "range")

    def test_current_level_changed(self):
        self.game["trackLevels"]["osakametro:M|梅田"][1] = 1
        self.assertFinds(wc.check_everything(self.spec, self.game), "RealTrackLevel", "梅田")

    def test_swift_parser_fails_closed(self):
        source = wc.SWIFT.read_text(encoding="utf-8")
        row = '"jrwest:A|新大阪": (.ground, 0),'
        for bad in (source.replace(row, row + "\n" + row), source.replace(row, "other()"), ""):
            with self.assertRaisesRegex(ValueError, "RealTrackLevel"):
                wc.declared_levels(bad)


if __name__ == "__main__":
    unittest.main()
