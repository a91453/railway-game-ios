"""Offline tests for decision 1472's readiness checks. Mutations only touch in-memory copies.

    python3 -I -B tools/nagoya-map/test_nagoya_wave1_readiness.py
"""
import contextlib
import copy
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nagoya_wave1_contracts as nc  # noqa: E402
import nagoya_wave1_readiness as nr  # noqa: E402


class Readiness(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = nc.load_contract()
        cls.original_readiness = nr.load_readiness()
        cls.shipped = nr.load_game(cls.original, cls.original_readiness)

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
        return nr.check_everything(self.spec, self.ready, self.game)

    def assertFinds(self, problems, *words):
        self.assertTrue(any(all(w in p for w in words) for p in problems), (words, problems))

    def pending(self):
        return {(i["scope"], i["field"]) for i in nr.pending_items(self.spec, self.game)}


class Current(Readiness):
    def test_everything_agrees(self):
        self.assertEqual(self.problems(), [])

    def test_ledger_inventory(self):
        entries = nr.voice_ledger(self.spec)
        self.assertEqual(len(entries), 70)
        self.assertEqual(sorted(c for e in entries for c in e["codes"]), sorted(s["code"] for s in self.spec["stations"]))
        risks = [e["risk"] for e in entries]
        self.assertEqual((risks.count("high"), risks.count("medium"), risks.count("low")), (15, 7, 48))
        merged = {e["ja"]: sorted(e["codes"]) for e in entries if len(e["codes"]) > 1}
        self.assertEqual(merged, {
            "名古屋": ["AN01", "CA68", "CF00", "H08"], "金山": ["CA66", "CF01", "M01", "NH34"],
            "栄": ["H10", "M05"], "大曽根": ["CF04", "M12"], "千種": ["CF03", "H12"], "本山": ["H16", "M17"],
        })
        keys = {e["ja"]: e for e in entries}
        self.assertIn("名鉄名古屋", keys)
        self.assertIn("近鉄名古屋", keys)
        self.assertEqual(keys["白子"]["writtenTextJA"], "しろこ")
        self.assertEqual(keys["名古屋"]["writtenTextJA"], "名古屋")
        self.assertEqual(keys["中部国際空港"]["risk"], "medium")

    def test_ledger_report(self):
        text = nr.ledger(self.spec)
        self.assertIn("80 個核心站 → 70 個語音鍵", text)
        self.assertIn("共 140 段", text)
        self.assertIn("| 金山 | 金山 | 金山 | かなやま | Kanayama | 低 | NH34、CA66、CF01、M01 |", text)

    def test_traction_matrix(self):
        m = nr.matrix(self.spec, self.ready)
        self.assertIsNone(m[("meitetsu:TA", "aonami:AN")])
        self.assertIsNone(m[("nagoyasubway:H", "nagoyasubway:M")])
        self.assertEqual(m[("kintetsu:E", "jrcentral:CA")], "gauge 1435 mm vs 1067 mm")
        self.assertIn("power DC 1500 V vs DC 600 V", m[("kintetsu:E", "nagoyasubway:M")])
        self.assertNotIn("gauge", m[("kintetsu:E", "nagoyasubway:M")])
        self.assertEqual(sum(why is None for why in m.values()), 4 * 4 + 1 + 2 * 2)
        self.assertEqual(nr.gauge_only_blind_spots(self.spec, self.ready),
                         [("kintetsu:E", "nagoyasubway:H"), ("kintetsu:E", "nagoyasubway:M")])

    def test_matrix_report(self):
        text = nr.matrix_report(self.spec, self.ready, self.game)
        self.assertIn("| `kintetsu:E` | 1,435 mm／直流 1,500 V 架空線 | .standard |", text)
        self.assertIn("| `nagoyasubway:H` | 1,435 mm／直流 600 V 第三軌 | 未登錄 |", text)
        self.assertIn("回到 M01 閉合", text)

    def test_topology(self):
        graph, hub_lines = nr.line_graph(self.spec)
        self.assertEqual(hub_lines["nagoya"], {"jrcentral:CA", "jrcentral:CF", "nagoyasubway:H", "aonami:AN",
                                               "meitetsu:TA", "kintetsu:E"})
        t = nr.transfers(graph)
        self.assertEqual(max(n for row in t.values() for n in row.values()), 2)
        self.assertEqual(t["kintetsu:E"]["nagoyasubway:M"], 2)
        order = nr.loop_order(self.line("nagoyasubway:M"))
        self.assertEqual((order[0], order[-2], order[-1], len(order)), ("M01", "M28", "M01", 18))

    def test_game_gauges(self):
        rules = self.game["gauges"]
        self.assertEqual(nr.game_gauge(rules, "kintetsu:E"), "standard")
        self.assertEqual(nr.game_gauge(rules, "kintetsu:F"), "cape")
        self.assertEqual(nr.game_gauge(rules, "fksubway:N"), "standard")
        self.assertEqual(nr.game_gauge(rules, "tokaidoshinkansen:TK"), "shinkansen")
        for lid in ("meitetsu:TA", "jrcentral:CA", "jrcentral:CF", "nagoyasubway:H", "nagoyasubway:M", "aonami:AN"):
            self.assertIsNone(nr.game_gauge(rules, lid), lid)

    def test_pronunciation_tables(self):
        tables = self.game["pronunciation"]
        self.assertEqual(tables["ja"]["小倉"], "こくら")
        self.assertIn("Rovaniemi", tables["en"])
        self.assertEqual(tables["zh"]["紅磡"], "洪看")
        self.assertGreater(len(tables["ja"]), 200)    # Kansai's generated rows are in

    def test_pending(self):
        self.assertEqual(self.pending(), {
            ("stations", "lat/lon"),
            *{(f"plateau:{p}", "map") for p in ("nagoya", "toyohashi", "hamamatsu", "tokyo", "shinagawa",
                                                "shin-yokohama", "kanazawa")},
            *{(f"plateau:{p}", "groundElevationM") for p in ("nagoya", "toyohashi", "hamamatsu", "tokyo",
                                                             "shinagawa", "shin-yokohama", "kanazawa")},
            ("plateau:nagoya", "levels[JR 在來線 1–13 番（6 面 12 線）]"),
            ("plateau:tokyo", "plateau.provider"),
            ("plateau:shinagawa", "plateau.provider"),
            ("plateau:shinagawa", "levels[JR 東日本].modelRailHeightM"),
            ("plateau:shinagawa", "stationLandmark"),
            ("plateau:shin-yokohama", "levels[JR 横浜線（1 面 2 線）].modelRailHeightM"),
            ("airport:NGO", "railStationPosition"),
            ("airport:NGO", "runways[18/36].thresholds"),
            ("airport:NGO", "plannedRunway.designator"),
            ("airport:NGO", "elevationM/runwayElevationM"),
            ("game", "TrackGauge.ofRealLine"),
            ("game", "electrification"),
        })
        for item in nr.pending_items(self.spec, self.game):
            self.assertTrue(all(nc.text_ok(item[k]) for k in ("scope", "field", "reason", "resolveWhen")), item)

    def test_no_coordinates_invented(self):
        for s in self.spec["stations"]:
            self.assertFalse({"lat", "lon", "position"} & set(s), s["code"])
        self.assertEqual(self.spec["airport"]["railStationPosition"]["status"], "pending")
        self.assertNotIn("chosen", self.spec["airport"]["railStationPosition"])


class Voice(Readiness):
    def test_duplicate_key_across_stations(self):
        self.station("AN04")["zh"] = "中島"
        self.assertFinds(nr.check_voice(self.spec, self.game), "duplicate key 中島")

    def test_duplicate_english_across_stations(self):
        self.station("TA03")["en"] = "Ōtagawa"
        self.assertFinds(nr.check_voice(self.spec, self.game), "duplicate en Ōtagawa")

    def test_distinct_station_not_merged(self):
        e01 = self.station("E01")
        e01.update(ja="名古屋", zh="名古屋", en="Nagoya", kana="なごや")
        self.assertFinds(nr.check_voice(self.spec, self.game), "merges a station kept distinct")

    def test_kana_reading_of_kana_name(self):
        self.station("AN02")["kana"] = "ささしまらいふ"
        self.assertFinds(nr.check_voice(self.spec, self.game), "AN02", "not the reading")

    def test_missing_station_in_ledger(self):
        with mock.patch.object(nr, "voice_ledger", return_value=nr.voice_ledger(self.spec)[1:]):
            self.assertFinds(nr.check_voice(self.spec, self.game), "exactly one recording key")

    def test_global_japanese_override_collision(self):
        self.game["pronunciation"]["ja"]["白子"] = "しらこ"
        self.assertFinds(nr.check_voice(self.spec, self.game), "白子", "しらこ")

    def test_override_with_the_same_reading_is_fine(self):
        self.game["pronunciation"]["ja"]["白子"] = "しろこ"
        self.game["pronunciation"]["ja"]["蒲郡"] = "蒲郡"
        self.assertEqual(nr.check_voice(self.spec, self.game), [])

    def test_english_and_chinese_collisions(self):
        self.game["pronunciation"]["en"]["Tsu"] = "tsoo"
        self.game["pronunciation"]["zh"]["榮"] = "容"
        problems = nr.check_voice(self.spec, self.game)
        self.assertFinds(problems, "津", "tsoo")
        self.assertFinds(problems, "榮", "zh-TW")

    def test_contract_failure_comes_first(self):
        self.station("CA66")["kana"] = "きんざん"
        self.assertFinds(self.problems(), "contract:", "inconsistent")


class Topology(Readiness):
    def test_unreachable_line(self):
        for code in self.line("aonami:AN")["stations"]:
            self.station(code)["hub"] = None
        self.assertFinds(nr.check_topology(self.spec), "aonami:AN cannot be reached")

    def test_open_loop(self):
        self.line("nagoyasubway:M")["loop"]["closingVia"].pop()
        self.assertFinds(nr.check_topology(self.spec), "nagoyasubway:M does not close")

    def test_loop_closing_elsewhere(self):
        self.line("nagoyasubway:M")["loop"]["closesAt"] = "M03"
        self.assertFinds(nr.check_topology(self.spec), "does not close")

    def test_lonely_hub(self):
        self.spec["interchanges"]["gifu"]["externalLinks"] = []
        self.assertFinds(nr.check_topology(self.spec), "gifu joins fewer than two lines")


class Traction(Readiness):
    def traction(self):
        return nr.check_traction(self.spec, self.ready, self.game)

    def test_dispatch_problem(self):
        self.assertIsNone(nr.dispatch_problem("cape-dc1500-overhead", "cape-dc1500-overhead"))
        self.assertEqual(nr.dispatch_problem("standard-dc600-thirdRail", "standard-dc1500-overhead"),
                         "power DC 600 V vs DC 1500 V; collection thirdRail vs overhead")
        self.assertEqual(nr.dispatch_problem("nope", "cape-dc1500-overhead"), "unknown traction class")

    def test_line_class_changed_in_json_only(self):
        self.ready["traction"]["lines"]["nagoyasubway:H"]["class"] = "cape-dc1500-overhead"
        self.assertFinds(self.traction(), "nagoyasubway:H", "differs from the checker")

    def test_class_table_changed(self):
        self.ready["traction"]["classes"]["standard-dc600-thirdRail"]["volts"] = 750
        self.assertFinds(self.traction(), "standard-dc600-thirdRail", "differ from the checker")

    def test_single_source(self):
        self.ready["traction"]["lines"]["aonami:AN"]["sources"] = ["only one"]
        self.assertFinds(self.traction(), "aonami:AN", "sources")

    def test_missing_line(self):
        del self.ready["traction"]["lines"]["kintetsu:E"]
        self.assertFinds(self.traction(), "every Wave 1 line")

    def test_meijo_train_misclassed(self):
        self.ready["traction"]["rollingStock"]["nagoyasubway:M|2000形"] = "cape-dc1500-overhead"
        self.assertFinds(self.traction(), "fleet guard", "2000形", "nagoyasubway:M")

    def test_subway_train_added_to_jr_line(self):
        self.line("jrcentral:CA")["rollingStock"].append({"series": "2000形", "use": "普通", "cars": [6], "maxKmh": 65})
        self.assertFinds(self.traction(), "jrcentral:CA|2000形 is not classed")

    def test_series_dropped_from_spec(self):
        self.line("kintetsu:E")["rollingStock"].pop()
        self.assertFinds(self.traction(), "is not in the spec")

    def test_game_registers_wrong_gauge(self):
        self.game["gauges"]["nagoyasubway"] = "cape"
        self.assertFinds(self.traction(), "nagoyasubway:H", ".cape", "1435 mm")
        self.game["gauges"]["nagoyasubway"] = "standard"
        self.game["gauges"]["jrcentral"] = "shinkansen"
        self.assertFinds(self.traction(), "jrcentral:CA", ".shinkansen")

    def test_game_registers_right_gauges(self):
        self.game["gauges"].update(meitetsu="cape", jrcentral="cape", aonami="cape", nagoyasubway="standard")
        self.assertEqual(self.traction(), [])
        self.assertNotIn(("game", "TrackGauge.ofRealLine"), self.pending())


class GameSources(Readiness):
    def test_real_track_gauge_parses(self):
        rules = nr.parse_game_gauges((nc.ROOT / "Sources/GameCore/Railway/TrackGauge.swift").read_text(encoding="utf-8"))
        self.assertEqual(rules["kintetsu"][0], "byLine")
        self.assertEqual(rules["vr"], "broad")

    def swift(self, cases):
        return ("public static func ofRealLine(_ name: String) -> TrackGauge? {\n"
                "    let parts = name.split(separator: \":\")\n    switch system {\n" + cases +
                "\n    default: return nil\n    }\n}")

    def test_unknown_return_fails_closed(self):
        with self.assertRaisesRegex(ValueError, "unknown TrackGauge.ofRealLine return"):
            nr.parse_game_gauges(self.swift('    case "meitetsu": return pick(parts)'))

    def test_unknown_gauge_fails_closed(self):
        with self.assertRaisesRegex(ValueError, "unknown TrackGauge case"):
            nr.parse_game_gauges(self.swift('    case "meitetsu": return .metre'))

    def test_repeated_system_fails_closed(self):
        with self.assertRaisesRegex(ValueError, "listed twice"):
            nr.parse_game_gauges(self.swift('    case "a": return .cape\n    case "a", "b": return .standard'))

    def test_missing_function_fails_closed(self):
        with self.assertRaisesRegex(ValueError, "cannot locate"):
            nr.parse_game_gauges("enum Nothing {}")

    def test_parsed_fixture(self):
        rules = nr.parse_game_gauges(self.swift(
            '    case "jrcentral", "meitetsu": return .cape\n'
            '    case "nagoyasubway": return parts.count > 1 && ["T", "S"].contains(parts[1]) ? .cape : .standard'))
        self.assertEqual(nr.game_gauge(rules, "meitetsu:TA"), "cape")
        self.assertEqual(nr.game_gauge(rules, "nagoyasubway:T"), "cape")
        self.assertEqual(nr.game_gauge(rules, "nagoyasubway:H"), "standard")

    def test_pronunciation_block_missing(self):
        with self.assertRaisesRegex(ValueError, "cannot locate"):
            nr.parse_pronunciation("enum CabAnnouncerPronunciation {}")


class PlateauAndAirport(Readiness):
    def check(self):
        return nr.check_plateau_and_airport(self.spec)

    def test_empty_registration(self):
        self.plateau("tokyo")["registration"] = {}
        self.assertFinds(self.check(), "plateau:tokyo", "registration")

    def test_raised_station_without_rail_height(self):
        self.plateau("hamamatsu")["stationLandmark"][0]["railHeightM"] = None
        self.assertFinds(self.check(), "plateau:hamamatsu", "railHeightM")

    def test_ground_station_without_rail_height_is_fine(self):
        self.assertIsNone(self.plateau("toyohashi")["stationLandmark"][0]["railHeightM"])
        self.assertEqual(self.check(), [])

    def test_runway_lower_than_island(self):
        self.spec["airport"]["runwayElevationM"] = 3.0
        self.assertFinds(self.check(), "runway ends are lower")

    def test_unknown_station_position_status(self):
        self.spec["airport"]["railStationPosition"]["status"] = "guessed"
        self.assertFinds(self.check(), "pending or resolved")

    def test_resolved_without_point(self):
        self.spec["airport"]["railStationPosition"]["status"] = "resolved"
        self.assertFinds(self.check(), "chosen point")

    def test_resolved_with_point(self):
        position = self.spec["airport"]["railStationPosition"]
        position.update(status="resolved", chosen={"lat": 34.8597, "lon": 136.8163},
                        resolution="OSM 軌道中心線與國土地理院地圖量得（測試用）")
        self.assertEqual(self.check(), [])
        self.assertNotIn(("airport:NGO", "railStationPosition"), self.pending())

    def test_airport_link_removed(self):
        self.spec["interchanges"]["chubu-airport"]["externalLinks"] = []
        self.assertFinds(self.check(), "does not link the airport")

    def test_aip_pending_follows_the_text(self):
        self.spec["airport"]["verification"] = "AIP 原文已於某日核對。"
        self.assertNotIn(("airport:NGO", "elevationM/runwayElevationM"), self.pending())


class Header(Readiness):
    def test_wrong_decision(self):
        self.ready["decision"] = 1471
        self.assertFinds(self.problems(), "unexpected version, decision or spec")

    def test_bad_date(self):
        self.ready["checkedOn"] = "2026-13-01"
        self.assertFinds(self.problems(), "checkedOn")

    def test_duplicate_json_key(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "r.json"
            path.write_text('{"version": 1, "version": 2}', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "duplicate JSON key"):
                nr.load_readiness(path)


class Command(Readiness):
    def run_main(self, *arguments):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = nr.main(list(arguments))
        return code, out.getvalue(), err.getvalue()

    def test_default(self):
        code, out, _ = self.run_main()
        self.assertEqual(code, 0)
        self.assertIn("80 stations -> 70 voice keys", out)

    def test_ledger(self):
        code, out, _ = self.run_main("--ledger")
        self.assertEqual(code, 0)
        self.assertIn("共 140 段", out)

    def test_matrix(self):
        code, out, _ = self.run_main("--matrix")
        self.assertEqual(code, 0)
        self.assertIn("kintetsu:E ↔ nagoyasubway:H", out)

    def test_pending(self):
        code, out, _ = self.run_main("--pending")
        self.assertEqual(code, 0)
        self.assertIn('"scope": "airport:NGO"', out)

    def test_broken_readiness_file(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "r.json"
            path.write_text("{", encoding="utf-8")
            with mock.patch.object(nr, "READINESS", path):
                code, _, err = self.run_main()
        self.assertEqual(code, 1)
        self.assertIn("invalid contract, readiness or game data", err)


if __name__ == "__main__":
    unittest.main()
