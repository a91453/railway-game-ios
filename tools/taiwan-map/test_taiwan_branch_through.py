"""Decision 1372. Mutate only in-memory copies of the contract and its sources."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import taiwan_branch_through_contracts as check  # noqa: E402


class BranchThrough(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sources = check.load_data()

    def setUp(self):
        self.data = copy.deepcopy(self.sources)
        self.spec = self.data["spec"]
        self.platforms = self.spec["platforms"]

    def rejects(self, message):
        with self.assertRaisesRegex(ValueError, message):
            check.validate(self.data)

    def test_repository_and_summary(self):
        paths = check.validate(self.data)
        report = check.summary(self.spec, paths)
        for text in ("120 班", "630–990 秒", "6 個閉塞區間", "16 站", "35.5625 m", "44.15625 m"):
            self.assertIn(text, report)

    def test_only_test_data(self):
        self.spec["testDataOnly"] = 1
        self.rejects("testDataOnly")

    def test_pingxi_both_junctions_once(self):
        self.assertEqual(check.validate(self.data)["pingxiShenao"],
                         "菁桐 平溪 嶺腳 望古 十分 大華 三貂嶺 猴硐 瑞芳 海科館 八斗子".split())

    def test_shared_double_track_then_fork(self):
        paths = check.validate(self.data)
        common = "新竹 北新竹 千甲 新莊 竹中".split()
        self.assertEqual(paths["hsinchuNeiwan"], common + "上員 榮華 竹東 橫山 九讚頭 合興 富貴 內灣".split())
        self.assertEqual(paths["hsinchuLiujia"], common + ["六家"])
        self.assertEqual([self.spec["segments"][k]["tracks"] for k in ("hsinchu", "NEIWAN", "LIUJIA")],
                         [2, 1, 2])

    def test_weekly_runs_exclude_positioning(self):
        self.assertEqual({k: len(check.check_runs(k, self.data)) for k in check.BRANCHES},
                         {"PINGXI": 231, "SHENAO": 120, "NEIWAN": 258, "LIUJIA": 574})

    def test_wrong_branch_name(self):
        self.spec["soldBranches"]["SHENAO"]["stops"][1] = "海洋館"
        self.rejects("SHENAO sale stops")

    def test_missing_houtong(self):
        self.spec["segments"]["宜蘭線"]["stops"].remove("猴硐")
        self.rejects("宜蘭線 bridge")

    def test_missing_shared_station(self):
        self.spec["routes"]["pingxiShenao"]["junctions"].remove("瑞芳")
        self.rejects("junctions")

    def test_wrong_origin_would_break_seam(self):
        self.spec["routes"]["pingxiShenao"]["from"] = "三貂嶺"
        self.rejects("pingxiShenao junction")

    def test_stations_with_same_name_must_coincide(self):
        self.data["tra"]["LIUJIA"]["stations"][0]["lon"] += 0.01
        self.rejects("竹中 shared coordinates")

    def test_missing_junction_in_east_contract(self):
        outside = self.data["east"]["junctions_outside"]
        outside.remove(next(row for row in outside if row["name"] == "竹中"))
        self.rejects("missing junction 竹中")

    def test_missing_reverse_move(self):
        del self.data["overtake"]["瑞芳"]["moves"]["海科館>猴硐|s"]
        self.rejects("瑞芳 missing move")

    def test_missing_neiwan_move(self):
        self.data["overtake"]["竹中"]["moves"]["新莊>上員|s"] = []
        self.rejects("竹中 missing move")

    def test_unsupported_direct_run(self):
        self.spec["transfer"]["directRun"] = True
        self.rejects("transfer")

    def test_no_emu_on_neiwan(self):
        self.spec["routes"]["hsinchuNeiwan"]["stock"] = "EMU800"
        self.rejects("NEIWAN non-electrified")

    def test_no_emu_on_pingxi(self):
        self.spec["routes"]["pingxiShenao"]["stock"] = "EMU3000"
        self.rejects("PINGXI non-electrified")

    def test_invented_electrification(self):
        self.spec["segments"]["NEIWAN"]["electrified"] = True
        self.rejects("NEIWAN electrified")

    def test_missing_common_section(self):
        self.spec["segments"]["hsinchu"]["stops"].remove("新莊")
        self.rejects("hsinchu shared section")

    def test_double_to_single_at_zhuzhong(self):
        self.data["sections"]["上員|竹中"]["tracks"] = 2
        self.rejects("NEIWAN 竹中–上員 tracks")

    def test_liujia_has_one_terminal_platform_on_double_track(self):
        self.data["runs"]["LIUJIA"]["tracks"]["六家"] = 2
        self.rejects("LIUJIA platformTracks")

    def test_no_meet_on_one_track(self):
        self.spec["segments"]["PINGXI"]["blockLimits"].insert(1, "大華")
        self.rejects("PINGXI blockLimits")

    def test_single_track_overlap(self):
        # Move the return trip into the opposing trip's occupancy, even though calls remain ordered.
        run = copy.deepcopy(self.data["runs"]["SHENAO"]["runs"][1])
        for call in run["calls"]:
            call[1] -= 600
            call[2] -= 600
        self.data["runs"]["SHENAO"]["runs"][1] = run
        self.rejects("block .*overlap")

    def test_sold_call_out_of_sequence(self):
        calls = self.data["runs"]["PINGXI"]["runs"][0]["calls"]
        calls[1][0], calls[2][0] = calls[2][0], calls[1][0]
        self.rejects("PINGXI .* calls")

    def test_no_match_by_number_alone(self):
        self.data["runs"]["SHENAO"]["runs"][0]["days"] = [1, 2]
        self.rejects("unmatched SHENAO")

    def test_new_yilan_connection_needs_review(self):
        self.data["runs"]["宜蘭線"]["runs"].append({"train": "4821", "days": [0]})
        self.rejects("review 宜蘭線 connecting runs")

    def test_no_zero_time_bridge(self):
        sea = self.data["runs"]["SHENAO"]["runs"][0]
        hill = next(r for r in self.data["runs"]["PINGXI"]["runs"] if r["train"] == sea["train"])
        sea["calls"][0][1] = hill["calls"][-1][2]
        self.rejects("no time for 猴硐")

    def test_swift_sale_changed(self):
        self.data["acquisition"] = self.data["acquisition"].replace('["LIUJIA", "SHALUN",', '["SHALUN",')
        self.rejects("doubleTrack")

    def test_swift_tra_override(self):
        self.data["acquisition"] = self.data["acquisition"].replace(
            'if system == "hanshin",', 'if system == "tra_sched",')
        self.rejects("TRA realPlatformCars")

    def test_swift_formula_drift(self):
        self.data["acquisition"] = self.data["acquisition"].replace("Int64(cars + 1)", "Int64(cars + 2)")
        self.rejects("acquisition platformLength")

    def test_demo_formula_drift(self):
        self.data["demo"] = self.data["demo"].replace("Int64(cars) * Train.carPitch", "Int64(cars - 1) * Train.carPitch")
        self.rejects("demo platformLength")

    def test_core_length_drift(self):
        self.data["length"] = self.data["length"].replace("Int64(cars - 1)", "Int64(cars)")
        self.rejects("Train.length")

    def test_catalogue_drift(self):
        self.data["catalog"] = self.data["catalog"].replace("carMetres: (20, 3)", "carMetres: (20, 4)")
        self.rejects("EMU3000")

    def test_fixed_consist(self):
        self.platforms["consists"]["PUSHPULL"]["cars"] = 12
        self.rejects("PUSHPULL")

    def test_both_ends_and_integer_rounding(self):
        for code, cars, span, full, shortfall in (("EMU3000", 12, 14289, 15588, 2276),
                                                   ("PUSHPULL", 14, 16887, 18186, 2826)):
            with self.subTest(code=code):
                sizing = check.measurements(self.data, code, cars)
                self.assertEqual(sizing["centreSpan"], span)
                self.assertEqual(sizing["overhangEachEnd"], 649.5)
                self.assertEqual(sizing["required"], full)
                self.assertEqual(sizing["shortfall"], shortfall)
                self.assertLess(sizing["acquisition"], span)
                self.assertLess(span + 2 * (1299 // 2), full)

    def test_lost_half_units(self):
        self.platforms["consists"]["EMU3000"]["required"] -= 1
        self.rejects("EMU3000")

    def test_centre_span_fits_but_emu_ends_do_not(self):
        self.platforms["stations"][0]["plannedMetres"] = 243
        self.rejects("八堵 too short for EMU3000: need 244 m")

    def test_244_fits_only_emu(self):
        self.platforms["stations"][1]["plannedMetres"] = 244
        self.rejects("瑞芳 too short for PUSHPULL")

    def test_push_pull_round_up(self):
        self.platforms["stations"][-1]["plannedMetres"] = 284
        self.rejects("枋寮 too short for PUSHPULL: need 285 m")

    def test_missing_station(self):
        self.platforms["stations"].pop()
        self.rejects("major stations")

    def test_station_order_southbound(self):
        stops = self.platforms["stations"]
        stops[8], stops[9] = stops[9], stops[8]
        self.rejects("station order")

    def test_xincheng_alias(self):
        self.data["overtake"]["新城"]["dirs"].clear()
        self.rejects("新城 .*passing")

    def test_missing_track_count_not_zero(self):
        next(s for s in self.platforms["stations"] if s["name"] == "臺東")["passingTracks"] = 0
        self.rejects("臺東 passingTracks")


if __name__ == "__main__":
    unittest.main()
