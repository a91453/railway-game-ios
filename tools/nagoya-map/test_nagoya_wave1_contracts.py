"""Offline regression tests for decision 1405. Mutations only touch in-memory copies.

    python3 -I tools/nagoya-map/test_nagoya_wave1_contracts.py
"""
import contextlib
import copy
import io
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nagoya_wave1_contracts as nc  # noqa: E402


class Contract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = nc.load_contract()
        cls.shipped = nc.load_game(cls.original)

    def setUp(self):
        self.spec = copy.deepcopy(self.original)
        self.game = copy.deepcopy(self.shipped)

    def station(self, code):
        return next(s for s in self.spec["stations"] if s["code"] == code)

    def line(self, lid):
        return next(line for line in self.spec["lines"] if line["id"] == lid)

    def plateau(self, pid):
        return next(p for p in self.spec["plateau_stations"] if p["id"] == pid)

    def problems(self):
        return nc.check_everything(self.spec, self.game)

    def assertFinds(self, problems, *words):
        self.assertTrue(any(all(w in p for w in words) for p in problems), (words, problems))


class Current(Contract):
    def test_contract_and_game_agree(self):
        self.assertEqual(self.problems(), [])

    def test_inventory(self):
        self.assertEqual([len(line["stations"]) for line in self.spec["lines"]], [12, 12, 11, 11, 14, 12, 8])
        self.assertEqual(len(self.spec["stations"]), 80)
        self.assertEqual(len(self.spec["interchanges"]), 9)
        self.assertEqual(sum(bool(s.get("hardReading")) for s in self.spec["stations"]), 15)
        self.assertEqual({line["status"] for line in self.spec["lines"]}, {"planned"})

    def test_game_snapshot(self):
        for flag in nc.FLAGS:
            self.assertIs(self.spec["game"][flag], False)
        self.assertFalse({"nagoya", "tokyo", "hokuriku"} & set(self.game["mapPacks"]))
        self.assertIn("kansai", self.game["mapPacks"])
        self.assertEqual({r: self.game["regionsOpen"][r] for r in nc.FLAGS.values()},
                         {"jp-nagoya": False, "jp-tokyo": False, "jp-hokuriku": False})

    def test_readings(self):
        for code, kana in {"TA07": "しゅうらくえん", "TA22": "とこなめ", "CA47": "がまごおり",
                           "CF06": "かちがわ", "E31": "しろこ", "H01": "たかばた",
                           "M23": "あらたまばし", "AN09": "いなえい", "M13": "なごやどーむまえやだ"}.items():
            self.assertEqual(self.station(code)["kana"], kana)

    def test_main_and_summary(self):
        for arguments, part in (([], "80 stations"), (["--summary"], "環狀（金山起，全 28 站）")):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(nc.main(arguments), 0)
            self.assertIn(part, out.getvalue())
        text = nc.summary(self.spec)
        for part in ("| 合計 | | 80 |", "NH36 名鉄名古屋", "plateau-23100-nagoya-shi-2022", "18/36", "NGO/RJGG"):
            self.assertIn(part, text)

    def test_duplicate_json_key(self):
        with self.assertRaisesRegex(ValueError, "duplicate JSON key"):
            nc.unique_object([("CA68", 1), ("CA68", 2)])


class Lines(Contract):
    def test_missing_line(self):
        self.spec["lines"].pop()
        self.assertFinds(nc.check_lines(self.spec), "missing", "line")

    def test_wrong_station_order(self):
        self.line("jrcentral:CF")["stations"].reverse()
        self.assertFinds(nc.check_lines(self.spec), "jrcentral:CF", "sequence")

    def test_station_dropped_from_line(self):
        self.line("kintetsu:E")["stations"].remove("E21")
        self.assertFinds(nc.check_lines(self.spec), "kintetsu:E", "sequence")

    def test_termini(self):
        self.line("aonami:AN")["termini"] = ["AN01", "AN09"]
        self.assertFinds(nc.check_lines(self.spec), "aonami:AN", "termini")

    def test_loop_opened(self):
        self.line("nagoyasubway:M")["loop"]["closingVia"].pop()
        self.assertFinds(nc.check_lines(self.spec), "nagoyasubway:M", "not closed", "M28")

    def test_loop_closes_at_wrong_station(self):
        self.line("nagoyasubway:M")["loop"]["closesAt"] = "M03"
        self.assertFinds(nc.check_lines(self.spec), "nagoyasubway:M", "not closed")

    def test_loop_turned_linear(self):
        line = self.line("nagoyasubway:M")
        line["topology"] = "linear"
        self.assertFinds(nc.check_lines(self.spec), "nagoyasubway:M", "expected a loop")

    def test_loop_numbers(self):
        self.line("nagoyasubway:M")["loop"]["totalStations"] = 23
        self.assertFinds(nc.check_lines(self.spec), "nagoyasubway:M", "number order")

    def test_headway(self):
        self.line("jrcentral:CA")["service"]["peakHeadwayMin"] = 6.0
        self.line("aonami:AN")["service"]["offpeakTph"] = 0
        problems = nc.check_lines(self.spec)
        self.assertFinds(problems, "jrcentral:CA", "peak headway")
        self.assertFinds(problems, "aonami:AN", "offpeak")

    def test_peak_below_offpeak(self):
        self.line("aonami:AN")["service"].update(peakTph=3, peakHeadwayMin=20.0)
        self.assertFinds(nc.check_lines(self.spec), "aonami:AN", "fewer peak")

    def test_status_stays_planned(self):
        self.line("meitetsu:TA")["status"] = "inGame"
        self.line("jrcentral:CF")["status"] = "open"
        problems = nc.check_lines(self.spec)
        self.assertFinds(problems, "meitetsu:TA", "planned")
        self.assertFinds(problems, "jrcentral:CF", "unknown status")

    def test_rolling_stock(self):
        self.line("jrcentral:CF")["rollingStock"][0]["cars"] = [8, 4]
        self.line("nagoyasubway:H")["rollingStock"][0]["maxKmh"] = 650
        problems = nc.check_lines(self.spec)
        self.assertFinds(problems, "jrcentral:CF", "rolling stock")
        self.assertFinds(problems, "nagoyasubway:H", "maxKmh")


class Stations(Contract):
    def test_missing_station(self):
        self.spec["stations"] = [s for s in self.spec["stations"] if s["code"] != "H17"]
        problems = nc.check_stations(self.spec)
        self.assertFinds(problems, "missing station H17")
        self.assertFinds(problems, "expected 80")

    def test_duplicate_station(self):
        self.spec["stations"].append(copy.deepcopy(self.station("AN07")))
        self.assertFinds(nc.check_stations(self.spec), "duplicate station AN07")

    def test_unknown_station(self):
        self.station("E39")["code"] = "E40"
        problems = nc.check_stations(self.spec)
        self.assertFinds(problems, "unknown station E40")
        self.assertFinds(problems, "missing station E39")

    def test_station_on_wrong_line(self):
        self.station("CF05")["line"] = "jrcentral:CA"
        self.assertFinds(nc.check_stations(self.spec), "CF05", "belongs to jrcentral:CF")

    def test_missing_names_and_reading(self):
        for field in ("ja", "zh", "en", "kana"):
            with self.subTest(field=field):
                s = self.station("M20")
                old = s.pop(field)
                self.assertFinds(nc.check_stations(self.spec), "M20", field)
                s[field] = ""
                self.assertFinds(nc.check_stations(self.spec), "M20", f"invalid {field}")
                s[field] = old

    def test_kana_must_be_hiragana(self):
        for bad in ("ヤゴト", "八事", "yagoto", "やごと（駅）"):
            with self.subTest(bad=bad):
                self.station("M20")["kana"] = bad
                self.assertFinds(nc.check_stations(self.spec), "M20", "hiragana")

    def test_invisible_characters(self):
        for field, bad in (("zh", "八​事"), ("ja", "八事 "), ("en", "﻿Yagoto"),
                           ("zh", "八　事"), ("kana", "やご‍と"), ("note", "改名\t")):
            with self.subTest(field=field, bad=bad):
                s = self.station("M20")
                old = s.get(field)
                s[field] = bad
                self.assertFinds(nc.check_stations(self.spec), "M20", f"invalid {field}")
                if old is None:
                    del s[field]
                else:
                    s[field] = old

    def test_romanisation(self):
        self.station("CA60")["en"] = "大府"
        self.station("M07")["enAlt"] = "Nagoyajo!"
        problems = nc.check_stations(self.spec)
        self.assertFinds(problems, "CA60", "romanised en")
        self.assertFinds(problems, "M07", "romanised enAlt")

    def test_unknown_field(self):
        self.station("H09")["kanaa"] = "ふしみ"
        self.assertFinds(nc.check_stations(self.spec), "H09", "unknown field kanaa")

    def test_shared_name_drift(self):
        self.station("CF01")["en"] = "Kanayama-eki"
        self.station("M05")["hub"] = None
        problems = nc.check_stations(self.spec)
        self.assertFinds(problems, "金山", "inconsistent")
        self.assertFinds(problems, "栄", "one interchange")


class Interchanges(Contract):
    def test_member_without_hub(self):
        self.station("CF04")["hub"] = "chikusa"
        problems = nc.check_interchanges(self.spec)
        self.assertFinds(problems, "CF04", "hub must be ozone")
        self.assertFinds(problems, "CF04", "chikusa does not list it")

    def test_distinct_name_needs_mapping(self):
        del self.spec["interchanges"]["nagoya"]["distinctNames"]["E01"]
        self.assertFinds(nc.check_interchanges(self.spec), "E01", "近鉄名古屋", "distinctNames")

    def test_distinct_mapping_on_same_name(self):
        self.spec["interchanges"]["kanayama"]["distinctNames"]["M01"] = "地下鐵站"
        self.assertFinds(nc.check_interchanges(self.spec), "M01", "same name")

    def test_wrong_members(self):
        self.spec["interchanges"]["sakae"]["members"].append("M06")
        self.station("M06")["hub"] = "sakae"
        self.assertFinds(nc.check_interchanges(self.spec), "sakae", "wrong members")

    def test_hub_chinese_name(self):
        self.station("H10")["zh"] = "荣"
        self.assertFinds(nc.check_interchanges(self.spec), "H10", "Chinese name")

    def test_single_line_hub_needs_link(self):
        self.spec["interchanges"]["gifu"]["externalLinks"] = []
        self.spec["interchanges"]["toyohashi"]["externalLinks"][0] = "plateau:toyohasi"
        problems = nc.check_interchanges(self.spec)
        self.assertFinds(problems, "gifu", "no external link")
        self.assertFinds(problems, "toyohashi", "unknown PLATEAU station toyohasi")

    def test_airport_link(self):
        self.spec["interchanges"]["chubu-airport"]["externalLinks"] = ["airport:NGY"]
        self.assertFinds(nc.check_interchanges(self.spec), "chubu-airport", "unknown airport")


class Airport(Contract):
    def test_single_runway(self):
        self.spec["airport"]["runways"].append({"designator": "18R/36L", "lengthM": 3500, "widthM": 60})
        self.assertFinds(nc.check_airport(self.spec), "single runway")

    def test_runway_fields(self):
        self.spec["airport"]["runways"][0].update(designator="18/35", lengthM=99999)
        problems = nc.check_airport(self.spec)
        self.assertFinds(problems, "designator")
        self.assertFinds(problems, "runway size")

    def test_rail_link(self):
        self.spec["airport"]["railStation"] = "TA22"
        self.spec["airport"]["fastestRailToMeitetsuNagoyaMin"] = 35
        problems = nc.check_airport(self.spec)
        self.assertFinds(problems, "terminus")
        self.assertFinds(problems, "fastest rail time")

    def test_reference_point(self):
        self.spec["airport"]["referencePoint"] = {"lat": 35.5494, "lon": 139.7798}
        self.assertFinds(nc.check_airport(self.spec), "outside the Nagoya region")


class Plateau(Contract):
    def test_missing_station(self):
        self.spec["plateau_stations"].pop()
        self.assertFinds(nc.check_plateau(self.spec), "PLATEAU station")

    def test_coordinates_out_of_bounds(self):
        self.plateau("tokyo")["registration"] = {"lat": 139.7671837, "lon": 35.6811621}
        self.plateau("kanazawa")["gsi"]["lat"] = 47.5
        self.plateau("hamamatsu")["modelOrigin"] = {"lat": 35.6813, "lon": 139.7662}
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "tokyo", "registration", "outside")
        self.assertFinds(problems, "kanazawa", "gsi", "outside")
        self.assertFinds(problems, "hamamatsu", "modelOrigin", "jp-nagoya")

    def test_registration_must_follow_offset(self):
        self.plateau("tokyo")["registration"] = dict(self.plateau("tokyo")["modelOrigin"])
        self.plateau("shinagawa")["registerAt"] = "origin"
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "tokyo", "bboxCentreOffsetM")
        self.assertFinds(problems, "shinagawa", "register at bboxCentre")

    def test_far_from_gsi(self):
        self.plateau("nagoya")["gsi"] = {"lat": 35.1691277, "lon": 136.8853469}
        self.assertFinds(nc.check_plateau(self.spec), "nagoya", "GSI")

    def test_bearing_range(self):
        for bad in (360, -0.5, "337.87", None):
            with self.subTest(bad=bad):
                self.plateau("nagoya")["trackBearings"][0]["osmDeg"] = bad
                self.assertFinds(nc.check_plateau(self.spec), "nagoya", "0 <= deg < 360")

    def test_bearing_difference_needs_note(self):
        del self.plateau("shinagawa")["trackBearings"][1]["note"]
        self.assertFinds(nc.check_plateau(self.spec), "shinagawa", "4.25°", "note")
        # Axial bearings wrap: 359.85° and 0° are 0.15° apart.
        self.assertAlmostEqual(nc.axial_difference(359.85, 0.0), 0.15, places=6)
        self.assertAlmostEqual(nc.axial_difference(336.5, 156.5), 0.0, places=6)

    def test_rail_heights(self):
        self.plateau("hamamatsu")["levels"][0]["modelRailHeightM"] = 3.0
        self.plateau("tokyo")["levels"][2]["modelRailHeightM"] = 8.0
        self.plateau("toyohashi")["levels"][0]["modelRailHeightM"] = 2.5
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "hamamatsu", "viaduct threshold")
        self.assertFinds(problems, "tokyo", "not monotonic")
        self.assertFinds(problems, "toyohashi", "ground rail height")

    def test_level_mismatch_needs_note(self):
        del self.plateau("nagoya")["levels"][1]["mismatch"]
        self.plateau("kanazawa")["levels"][0]["mismatch"] = "?"
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "nagoya", "JR 在來線", "mismatch note")
        self.assertFinds(problems, "kanazawa", "matching level")

    def test_underground_not_built(self):
        self.plateau("kanazawa")["levels"][2].update(model="underground", modelRailHeightM=None)
        self.assertFinds(nc.check_plateau(self.spec), "kanazawa", "underground tracks")

    def test_station_landmark(self):
        self.plateau("nagoya")["stationLandmark"][0]["railHeightM"] = 7.5
        self.plateau("shin-yokohama")["stationLandmark"][0]["keepsBelowM"] = 9.0
        del self.plateau("shinagawa")["stationLandmark"][1]["when"]
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "nagoya", "not a model rail height")
        self.assertFinds(problems, "shin-yokohama", "keepsBelowM")
        self.assertFinds(problems, "shinagawa", "needs a when")

    def test_credit(self):
        self.plateau("nagoya")["plateau"]["creditJA"] = ""
        self.plateau("kanazawa")["plateau"]["fiscalYear"] = 2023
        self.plateau("tokyo")["plateau"]["license"] = "CC-BY-NC-4.0"
        self.plateau("hamamatsu")["plateau"]["url"] = "https://example.com/plateau-22130-hamamatsu-shi-2023"
        del self.plateau("toyohashi")["plateau"]
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "nagoya", "credit must read")
        self.assertFinds(problems, "kanazawa", "fiscal year")
        self.assertFinds(problems, "tokyo", "licence")
        self.assertFinds(problems, "hamamatsu", "URL")
        self.assertFinds(problems, "toyohashi", "missing PLATEAU credit")

    def test_credit_links(self):
        self.plateau("shinagawa")["plateau"]["linkEN"] = "Project PLATEAU: Minato City (2024)"
        self.plateau("shinagawa")["plateau"]["creditPrefixEN"] = "Shinagawa Station’s 3D shape:"
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "shinagawa", "English PLATEAU link")
        self.assertFinds(problems, "shinagawa", "English credit prefix")

    def test_bounding_box(self):
        self.plateau("shinagawa")["bboxM"]["north"] = 700.0
        self.plateau("tokyo")["triangles"] = {"near": 2000, "far": 2224}
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "shinagawa", "Int16")
        self.assertFinds(problems, "tokyo", "near > far")

    def test_triangle_budget(self):
        self.plateau("tokyo")["triangles"]["near"] = 115_000
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "tokyo", "120000")
        self.assertFinds(problems, "shinagawa", "120000")
        self.assertFalse(any(p.startswith("shin-yokohama") for p in problems), problems)

    def test_checklists(self):
        self.plateau("kanazawa")["checklist"] = []
        self.spec["preflight"]["common"].pop()
        problems = nc.check_plateau(self.spec)
        self.assertFinds(problems, "kanazawa", "checklist")
        self.assertFinds(problems, "preflight")

    def test_region_and_flag(self):
        self.plateau("kanazawa")["region"] = "jp-nagoya"
        self.assertFinds(nc.check_plateau(self.spec), "kanazawa", "jp-hokuriku")


class GameSnapshot(Contract):
    def test_new_map_pack_without_contract_update(self):
        for folder, flag in (("nagoya", "nagoya_pack_in_game"), ("jp-tokyo", "tokyo_pack_in_game"),
                             ("hokuriku-fukui", "hokuriku_pack_in_game")):
            with self.subTest(folder=folder):
                game = copy.deepcopy(self.game)
                game["mapPacks"].append(folder)
                self.assertFinds(nc.check_everything(self.spec, game), f"MapPacks/{folder}", flag, "update the contract")

    def test_unrelated_pack_is_ignored(self):
        self.game["mapPacks"] += ["kansai-osaka", "nagoyang"]
        self.assertEqual(self.problems(), [])

    def test_flag_without_pack(self):
        self.spec["game"]["tokyo_pack_in_game"] = True
        self.spec["game"]["hokuriku_pack_in_game"] = "no"
        problems = self.problems()
        self.assertFinds(problems, "tokyo_pack_in_game is true", "jp-tokyo")
        self.assertFinds(problems, "hokuriku_pack_in_game must be true or false")

    def test_pack_opened_updates_lines(self):
        self.game["mapPacks"].append("nagoya")
        self.spec["game"]["nagoya_pack_in_game"] = True
        self.assertEqual(self.problems(), [])
        self.line("aonami:AN")["status"] = "inGame"
        self.assertEqual(self.problems(), [])

    def test_region_opened(self):
        self.game["regionsOpen"]["jp-nagoya"] = True
        self.assertFinds(self.problems(), "jp-nagoya", "isOpenForGameplay", "update the contract")
        del self.game["regionsOpen"]["jp-tokyo"]
        self.assertFinds(self.problems(), "jp-tokyo", "missing")

    def test_load_game_reads_folders(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            packs = root / self.spec["game"]["mapPacksDir"]
            for name in ("kansai", "nagoya"):
                (packs / name).mkdir(parents=True)
            (packs / "tokyo.json").write_text("{}", encoding="utf-8")
            region = root / self.spec["game"]["regionSource"]
            region.parent.mkdir(parents=True)
            shutil.copyfile(nc.ROOT / self.spec["game"]["regionSource"], region)
            game = nc.load_game(self.spec, root)
            self.assertEqual(game["mapPacks"], ["kansai", "nagoya"])
            problems = nc.check_game(self.spec, game)
            self.assertFinds(problems, "MapPacks/nagoya", "nagoya_pack_in_game")
            self.assertFalse(any("tokyo" in p for p in problems), problems)

    def test_swift_parser_fails_closed(self):
        source = (nc.ROOT / self.spec["game"]["regionSource"]).read_text(encoding="utf-8")
        row = "case .jpKansai, .jpNagoya, .jpTokyo, .jpSanyo, .jpHokuriku: false"
        self.assertIn(row, source)
        for bad in (source.replace(row, "case .jpKansai, .jpTokyo, .jpSanyo, .jpHokuriku: false"),
                    source.replace(row, row + "\n        default: false"),
                    source.replace(row, row.replace(".jpSanyo", ".jpSanyo, .jpNagoya")),
                    ""):
            with self.assertRaises(ValueError):
                nc.parse_open_regions(bad)
        opened = nc.parse_open_regions(source.replace(row, "case .jpKansai, .jpTokyo, .jpSanyo, .jpHokuriku: false\n"
                                                           "        case .jpNagoya: true"))
        self.assertIs(opened["jp-nagoya"], True)


if __name__ == "__main__":
    unittest.main()
