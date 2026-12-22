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
        for text in ("120 班", "630–990 秒", "6 個閉塞區間", "月台 28 站，最短 200 m", "35.5625 m", "44.15625 m",
                     "EMU3000 全列超出月台 3 站：康樂 200 m、金崙 240 m、瀧溪 200 m", "PUSHPULL 全列超出月台 7 站",
                     "保守採官方較短值：康樂、金崙、瀧溪"):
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
        self.data["acquisition"] = self.data["acquisition"].replace(
            "carLength: Train.carLength, real: real", "carLength: Train.carLength, real: false")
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

    def station(self, name):
        return next(s for s in self.platforms["stations"] if s["name"] == name)

    def measure(self, name, metres, short):
        """Give a station one official reading and the judgement it should carry."""
        plan = self.station(name)
        plan.update(readings={"hualienTaitung2021": metres}, plannedMetres=metres, shortFor=short)

    def test_centre_span_fits_but_emu_ends_do_not(self):
        self.measure("花蓮", 243, ["PUSHPULL"])
        self.rejects("花蓮 shortFor")
        self.measure("花蓮", 243, ["EMU3000", "PUSHPULL"])
        check.validate(self.data)

    def test_244_fits_only_emu(self):
        self.measure("玉里", 244, ["PUSHPULL"])
        check.validate(self.data)
        self.measure("玉里", 244, [])
        self.rejects("玉里 shortFor")

    def test_push_pull_round_up(self):
        self.measure("枋寮", 284, [])
        self.rejects("枋寮 shortFor")
        self.measure("枋寮", 285, [])
        check.validate(self.data)

    def test_missing_station(self):
        self.platforms["stations"].pop()
        self.rejects("major stations")

    # Decision 1402: platforms as they stand, EMU3000 calls and the conservative three.

    def test_calibrated_lengths(self):
        lengths = {s["name"]: s["plannedMetres"] for s in self.platforms["stations"]}
        self.assertEqual(len(lengths), 28)
        self.assertEqual([lengths[n] for n in check.YILAN_MAJOR], [285] * 4)
        self.assertEqual({n: lengths[n] for n in ("蘇澳新", "南澳", "新城 (太魯閣)", "花蓮", "光復", "富里", "池上", "臺東")},
                         {"蘇澳新": 301, "南澳": 309, "新城 (太魯閣)": 315, "花蓮": 303, "光復": 301, "富里": 285,
                          "池上": 310, "臺東": 300})
        self.assertNotIn(285, [lengths[n] for n in ("康樂", "金崙", "瀧溪", "鹿野", "關山", "志學", "林榮新光")])

    def test_conservative_three_take_the_shorter_official_reading(self):
        emu = self.platforms["consists"]["EMU3000"]
        self.assertEqual(self.platforms["conservative"], ["康樂", "金崙", "瀧溪"])
        for name, metres, longer in (("康樂", 200, 300), ("金崙", 240, 289), ("瀧溪", 200, 252)):
            with self.subTest(name=name):
                plan = self.station(name)
                self.assertEqual(plan["plannedMetres"], metres)
                self.assertEqual(max(plan["readings"].values()), longer)
                self.assertLess(metres, emu["minimumMetres"])
                self.assertGreaterEqual(longer, emu["minimumMetres"])
                self.assertEqual(plan["shortFor"], ["EMU3000", "PUSHPULL"])
                self.assertGreater(plan["emu3000Calls"], 0)
        self.assertLess(240 * 64, emu["required"])
        self.assertGreaterEqual(244 * 64, emu["required"])

    def test_longer_osm_reading_is_not_adopted(self):
        plan = self.station("金崙")
        plan.update(plannedMetres=289, shortFor=[])
        self.rejects("金崙 plannedMetres")

    def test_kangle_takes_the_shorter_of_two_plans(self):
        self.assertEqual(self.station("康樂")["readings"], {"hualienTaitung2021": 300, "southLink2013": 200})
        self.station("康樂").update(plannedMetres=300, shortFor=[])
        self.rejects("康樂 plannedMetres")

    def test_conservative_list_drift(self):
        self.platforms["conservative"].remove("瀧溪")
        self.rejects("conservative")
        self.platforms["conservative"] = ["康樂", "金崙", "瀧溪", "富里"]
        self.rejects("conservative")

    def test_official_before_osm_and_round_down(self):
        self.assertEqual(check.adopted({"hualienTaitung2021": 301.5}), 301)
        self.assertEqual(check.adopted({"southLink2013": 240, "osm": 289}), 240)
        self.assertEqual(check.adopted({"hualienTaitung2021": 300, "southLink2013": 200}), 200)
        self.assertEqual(check.adopted({"osm": 309}), 309)
        self.assertIsNone(check.adopted({}))
        self.station("蘇澳新")["readings"]["hualienTaitung2021"] = 290
        self.rejects("蘇澳新 plannedMetres")

    def test_untested_target_only_on_the_yilan_line(self):
        self.station("南澳")["readings"] = {}
        self.rejects("南澳 needs a platform reading")

    def test_unknown_reading_source(self):
        self.station("花蓮")["readings"]["survey"] = 303
        self.rejects("花蓮 readings: unknown source")

    def test_every_monday_emu3000_call_is_listed(self):
        self.assertEqual(sorted(s["name"] for s in self.platforms["stations"] if s["name"] not in check.YILAN_MAJOR),
                         sorted(n for n, c in check.emu3000_calls(self.data["schedule"]).items()
                                if n in {"蘇澳新", "南澳", "新城 (太魯閣)", "花蓮", "吉安", "志學", "壽豐", "林榮新光",
                                         "鳳林", "光復", "瑞穗", "玉里", "富里", "池上", "關山", "鹿野", "臺東",
                                         "康樂", "知本", "太麻里", "金崙", "瀧溪", "大武", "枋寮"} and c > 0))
        self.platforms["stations"].remove(self.station("南澳"))
        self.rejects("major stations")

    def test_a_new_emu3000_call_needs_a_platform(self):
        schedule = self.data["schedule"]
        if "和平" not in schedule["stations"]:
            schedule["stations"].append("和平")
        emu = next(i for i, m in enumerate(schedule["models"]) if "3000" in m)
        schedule["trains"].append({"n": "9999", "t": 1, "k": emu, "d": 1 << check.MONDAY,
                                   "s": [schedule["stations"].index("和平"), 36000, 60]})
        self.rejects("major stations")

    def test_emu3000_call_count_drift(self):
        self.station("花蓮")["emu3000Calls"] = 33
        self.rejects("花蓮 emu3000Calls")

    def test_monday_is_a_monday(self):
        self.data["schedule"]["days"][check.MONDAY] = "2026-11-17"
        self.rejects("not a Monday")

    # Decision 1360 made the eight-car EMUs every eastern trunk line's.

    def test_eastern_trunk_lines_from_swift(self):
        # Decision 1363 put the Taitung Line on sale as the third eastern
        # trunk line, decision 1601 the South-Link Line as the fourth.
        self.assertEqual(check.eastern_trunk_lines(self.data["acquisition"]), ["宜蘭線", "北迴線", "臺東線", "南迴線"])
        self.assertEqual(self.platforms["easternTrunkLines"], ["宜蘭線", "北迴線", "臺東線", "南迴線"])
        self.assertEqual(self.platforms["easternTrunkCars"], 8)

    def test_cars_back_to_the_yilan_line_only(self):
        self.data["acquisition"] = self.data["acquisition"].replace(
            "if isTRATrunkLine { return 8 }", "if isYilanLine { return 8 }")
        self.rejects("Swift branch cars")

    def test_eight_cars_changed(self):
        self.platforms["easternTrunkCars"] = 6
        self.rejects("Swift branch cars")

    def test_north_link_dropped_from_eastern_trunk(self):
        self.data["acquisition"] = self.data["acquisition"].replace(
            "var isEasternTrunkLine: Bool { isYilanLine || isNorthLinkLine || isTaitungLine || isSouthLinkLine }",
            "var isEasternTrunkLine: Bool { isYilanLine || isTaitungLine || isSouthLinkLine }")
        self.rejects("Swift isEasternTrunkLine")

    def test_eastern_trunk_not_a_tra_line(self):
        self.data["acquisition"] = self.data["acquisition"].replace(
            "{ isYilanLine || isNorthLinkLine || isTaitungLine || isSouthLinkLine }",
            "{ isYilanLine || isNorthLinkLine || isTaitungLine || isSouthLinkLine || isTaiwanHighSpeedRail }")
        self.rejects("isTaiwanHighSpeedRail: .* is not a TRA line")

    def test_eastern_trunk_line_id_changed(self):
        self.data["acquisition"] = self.data["acquisition"].replace(
            'static let northLinkLine = "tra:北迴線"', 'static let northLinkLine = "tra:臺東線"')
        self.rejects("Swift isEasternTrunkLine")

    def test_eastern_trunk_lines_keep_yilan_and_north_link(self):
        self.data["acquisition"] = self.data["acquisition"].replace(
            "{ isYilanLine || isNorthLinkLine || isTaitungLine || isSouthLinkLine }", "{ isYilanLine || isTaitungLine || isSouthLinkLine }")
        self.platforms["easternTrunkLines"] = ["宜蘭線", "臺東線", "南迴線"]
        self.rejects("lost 宜蘭線 or 北迴線")

    def test_eastern_trunk_line_must_be_on_sale(self):
        # Decision 1601: every eastern trunk line is on sale; one taken off
        # sale (from the game's names and the contract) is refused.
        self.data["acquisition"] = self.data["acquisition"].replace(
            '        southLinkNetwork: ("South-Link Line", "南迴線"),\n', "")
        self.data["east"]["game"]["on_sale"].remove("南迴線")
        del self.data["runs"]["南迴線"]
        self.rejects(r"easternTrunkLines not on sale: \['南迴線'\]")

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
