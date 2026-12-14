"""Offline regression tests for decision 1481 (SANYO-PHASE4-WIRING-SPEC).
Mutations only touch in-memory copies.

    python3 -I -m unittest discover -s tools/sanyo-map -p 'test_*.py' -v
"""
import contextlib
import copy
import io
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sanyo_phase4_contracts as sc  # noqa: E402


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = sc.load_contract()
        cls.shipped = sc.load_game()
        cls.swift_text = sc.SWIFT.read_text(encoding="utf-8")

    def setUp(self):
        self.spec = copy.deepcopy(self.original)
        self.game = copy.deepcopy(self.shipped)
        self.swift = self.swift_text

    def station(self, sid):
        return next(s for s in self.spec["stations"] if s["id"] == sid)

    def pattern(self, pid):
        return next(p for p in self.spec["stoppingPatterns"] if p["id"] == pid)

    def line(self, lid):
        return next(line for line in self.spec["regionalLines"] if line["id"] == lid)

    def drop_pending(self, scope, field):
        before = len(self.spec["pending"])
        self.spec["pending"] = [p for p in self.spec["pending"] if (p["scope"], p["field"]) != (scope, field)]
        self.assertEqual(len(self.spec["pending"]), before - 1, f"{scope}|{field}")

    def problems(self):
        return sc.check_everything(self.spec, self.game, self.swift)

    def assertFinds(self, *words):
        problems = self.problems()
        self.assertTrue(problems, "expected a problem")
        joined = "\n".join(problems)
        for word in words:
            self.assertIn(word, joined)


class Shipped(Base):
    def test_shipped_contract_is_clean(self):
        self.assertEqual(sc.check_everything(), [])

    def test_cli_check_exits_zero(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(sc.main(["--check"]), 0)
        self.assertIn("12 stations, 6 stopping patterns, 2 depots, 11 regional lines, 4 milestones", out.getvalue())

    def test_cli_summary(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(sc.main(["--check", "--summary"]), 0)
        self.assertIn("三原（Mihara）", out.getvalue())
        self.assertIn("待定", out.getvalue())
        self.assertIn("12 格", out.getvalue())

    def test_twelve_stations_in_rising_kilometres(self):
        stations = self.spec["stations"]
        self.assertEqual([s["id"] for s in stations], sc.STATION_IDS)
        kms = [s["kmFromShinOsaka"] for s in stations]
        self.assertEqual(kms, sorted(set(kms)))
        self.assertEqual((kms[0], kms[-1]), (32.6, 350.0))
        self.assertEqual([s["region"] for s in stations], ["jp-kansai"] + ["jp-sanyo"] * 10 + ["fukuoka"])

    def test_all_stop_stations_have_no_through_track(self):
        all_stop = [s["id"] for s in self.spec["stations"] if s["layout"]["allTrainsStop"]]
        self.assertEqual(all_stop, ["shin-kobe", "okayama", "hiroshima"])
        for sid in all_stop:
            self.assertEqual(self.station(sid)["layout"]["passing"], "none")
        self.assertEqual(self.station("mihara")["layout"]["passing"], "uncertain")
        self.assertIsNone(self.station("mihara")["layout"]["passingTracks"])
        self.assertEqual(self.station("himeji")["layout"]["totalTracks"], 5)
        self.assertEqual(self.station("nishi-akashi")["layout"]["totalTracks"], 4)

    def test_voice_overrides(self):
        keys = {(o["lang"], o["station"]) for o in self.spec["ttsOverrides"]}
        self.assertEqual(keys, {("ja", "shin-kobe"), ("ja", "nishi-akashi"), ("ja", "aioi"), ("zh", "aioi"),
                                ("ja", "shin-onomichi"), ("ja", "shin-iwakuni")})
        self.assertEqual(self.station("aioi")["tts"], {"ja": "high", "zh": "high"})

    def test_patterns_stay_on_the_twelve(self):
        ids = set(sc.STATION_IDS)
        for p in self.spec["stoppingPatterns"]:
            self.assertTrue(set(p["stops"]) <= ids, p["id"])
        self.assertEqual(len(self.pattern("kodamaSanyo")["stops"]), 8)

    def test_grid_squares(self):
        counts = {s["id"]: 1 + len(s["mesh"]["extra"]) for s in self.spec["stations"] if s["mesh"]}
        self.assertEqual(counts, {"shin-kobe": 1, "himeji": 3, "okayama": 2, "fukuyama": 2, "hiroshima": 4})
        self.assertEqual(sc.mesh_of(34.66642, 133.91811), "51337793")
        self.assertLess(sc.edge_distances_m(34.66642, 133.91811)["north"], 30)
        self.assertLess(sc.edge_distances_m(34.48905, 133.36173)["east"], 75)
        self.assertEqual(set(sc.mesh_required(34.40021, 132.47557, 100)), {"51324388", "51324378", "51324387", "51324377"})
        self.assertTrue(sc.mesh_neighbours("51337793", "52330703"))
        self.assertFalse(sc.mesh_neighbours("51337793", "51337793"))

    def test_traction_blind_spots(self):
        classes = sc.classes_by_id(self.spec)
        self.assertTrue(sc.blind_spot(classes["standard-dc600-overhead"], classes["shinkansen-ac25000-60hz-overhead"]))
        self.assertTrue(sc.blind_spot(classes["cape-dc600-overhead"], classes["cape-dc1500-overhead"]))
        self.assertTrue(sc.blind_spot(classes["rubber-dc750-side-rail"], classes["cape-dc1500-overhead"]))
        self.assertFalse(sc.blind_spot(classes["standard-dc600-overhead"], classes["cape-dc600-overhead"]))
        self.assertEqual(len(self.spec["forbiddenSharedTrack"]), 6)

    def test_game_registrations(self):
        gauges = sc.registered_gauges(self.game["trackGauge"])
        self.assertEqual(gauges["sanyoshinkansen"], "shinkansen")
        self.assertEqual(gauges["jrwest"], "cape")
        for system in ("okaden", "hiroden", "astram"):
            self.assertNotIn(system, gauges)

    def test_swift_tables_read_back_whole(self):
        tables = sc.swift_tables(self.swift)
        for key in ("stations", "depots", "lines"):
            self.assertNotIn(None, tables[key], key)
        self.assertEqual(len(tables["stations"]), 12)
        self.assertEqual(len(tables["lines"]), 11)
        self.assertEqual(len(tables["patterns"]), 6)
        self.assertEqual(tables["classes"], sc.CLASS_IDS)


class Broken(Base):
    # Header and stations.

    def test_wrong_decision(self):
        self.spec["decision"] = 1480
        self.assertFinds("header")

    def test_kilometres_not_rising(self):
        self.station("fukuyama")["kmFromShinOsaka"] = 186.7
        self.assertFinds("km not strictly rising at shin-kurashiki→fukuyama")

    def test_missing_station(self):
        self.spec["stations"] = [s for s in self.spec["stations"] if s["id"] != "aioi"]
        self.assertFinds("not the twelve")

    def test_station_reordered(self):
        s = self.spec["stations"]
        s[1], s[2] = s[2], s[1]
        self.assertFinds("not the twelve")

    def test_katakana_reading(self):
        self.station("aioi")["kana"] = "アイオイ"
        self.assertFinds("aioi: kana is not hiragana")

    def test_english_without_hyphen(self):
        self.station("higashi-hiroshima")["en"] = "Higashihiroshima"
        self.assertFinds("higashi-hiroshima: English name lacks the hyphen")

    def test_wrong_region(self):
        self.station("shin-iwakuni")["region"] = "jp-sanyo"
        self.assertFinds("shin-iwakuni: region jp-sanyo is not fukuoka")

    def test_bad_jr_code(self):
        self.station("okayama")["jrCodes"].append("S01")
        self.assertFinds("JR code S01")

    # Layouts.

    def test_all_stop_station_given_through_tracks_but_still_none(self):
        self.station("okayama")["layout"]["passingTracks"] = 2
        self.assertFinds("okayama: no through track, so every train must stop")

    def test_island_with_wrong_track_count(self):
        self.station("hiroshima")["layout"]["platformTracks"] = 3
        self.assertFinds("hiroshima: island platforms take two tracks each")

    def test_total_tracks_wrong(self):
        self.station("himeji")["layout"]["totalTracks"] = 4
        self.assertFinds("himeji: totalTracks is not platform plus through tracks")

    def test_mihara_counted_while_uncertain(self):
        self.station("mihara")["layout"]["passingTracks"] = 2
        self.assertFinds("mihara: uncertain through tracks are counted")

    def test_mihara_pending_removed(self):
        self.drop_pending("station:mihara", "layout.passing")
        self.assertFinds("mihara: uncertain through tracks have no pending item")

    def test_track_numbers_do_not_match(self):
        self.station("okayama")["layout"]["trackNumbers"].pop()
        self.assertFinds("okayama: track numbers do not match")

    def test_reserved_not_bigger(self):
        self.station("hiroshima")["layout"]["reserved"] = {"platforms": 2, "platformTracks": 4}
        self.assertFinds("hiroshima: reserved layout is not bigger")

    # Patterns.

    def test_pattern_skips_all_stop_station(self):
        self.pattern("nozomiHakataB")["stops"].remove("okayama")
        self.assertFinds("nozomiHakataB: passes okayama, where every train stops")

    def test_pattern_stop_outside_the_line(self):
        self.pattern("sakura")["stops"].append("kokura")
        self.assertFinds("sakura: stops ['kokura'] not among the twelve stations")

    def test_pattern_out_of_order(self):
        stops = self.pattern("nozomiHakataA")["stops"]
        stops[1], stops[2] = stops[2], stops[1]
        self.assertFinds("nozomiHakataA: stops out of order")

    def test_kodama_skips_a_station(self):
        self.pattern("kodamaSanyo")["stops"].remove("shin-onomichi")
        self.assertFinds("kodamaSanyo: skips shin-onomichi")

    def test_turning_pattern_not_at_its_terminus(self):
        self.pattern("hikariOkayama")["to"] = "広島"
        self.assertFinds("hikariOkayama: ends in the map but not at its terminus")

    def test_station_with_no_through_track_passed(self):
        s = self.station("nishi-akashi")["layout"]
        s.update({"passing": "none", "passingTracks": 0, "totalTracks": 2, "allTrainsStop": True})
        self.assertFinds("passes nishi-akashi, where every train stops")

    def test_duplicate_minute(self):
        self.pattern("nozomiHakataB")["shinOsakaMinute"] = 2
        self.assertFinds("nozomiHakataB: Shin-Osaka minute 2")

    def test_too_many_patterns_for_the_hour(self):
        self.station("himeji")["daytimeDownTph"] = {"min": 1, "max": 1}
        self.assertFinds("himeji: 2 patterns stop, more than 1 an hour")

    def test_fukuyama_pending_removed(self):
        self.drop_pending("station:fukuyama", "daytimeDownTph")
        self.assertFinds("fukuyama: 3 patterns stop but 4 an hour")

    def test_terminating_without_pattern(self):
        self.station("okayama")["extraTerminatingDownTph"] = 2
        self.assertFinds("okayama: fewer patterns end here")

    # Voice.

    def test_override_missing_for_high_risk(self):
        self.spec["ttsOverrides"] = [o for o in self.spec["ttsOverrides"] if (o["lang"], o["station"]) != ("zh", "aioi")]
        self.assertFinds("aioi: zh risk high and the override table disagree")

    def test_override_for_low_risk(self):
        self.spec["ttsOverrides"].append({"station": "okayama", "lang": "ja", "writeAs": "おかやま", "misreadings": ["こうざん"]})
        self.assertFinds("okayama: ja risk low and the override table disagree")

    def test_override_not_the_reading(self):
        self.spec["ttsOverrides"][2]["writeAs"] = "あいしょう"
        self.assertFinds("the Japanese override is not the reading")

    def test_override_without_misreadings(self):
        self.spec["ttsOverrides"][0]["misreadings"] = []
        self.assertFinds("writeAs or misreadings")

    # Depots.

    def test_depot_removed(self):
        self.spec["depots"] = self.spec["depots"][:1]
        self.assertFinds("hiroshima: trains turn here but no depot")

    def test_depot_arrival_tracks_too_short(self):
        self.spec["depots"][1]["arrivalTracks"][1]["cars"] = 8
        self.assertFinds("no arrival track for nozomiHiroshima's 16 cars")

    def test_depot_at_unknown_station(self):
        self.spec["depots"][0]["station"] = "kurashiki"
        self.assertFinds("station kurashiki is not on the line")

    def test_depot_duplicate_arrival_numbers(self):
        self.spec["depots"][1]["arrivalTracks"][1]["numbers"].append(12)
        self.assertFinds("depot hiroshima: arrival tracks")

    # Traction and shared track.

    def test_hiroden_through_runs_onto_shinkansen(self):
        self.spec["throughRunning"].append({"lines": ["hiroden:city", "jrwest:sanyo-hiroshima"], "section": "x"})
        self.assertFinds("cannot share track")

    def test_okaden_through_runs_onto_jr(self):
        self.spec["throughRunning"].append({"lines": ["okaden:higashiyama", "jrwest:sanyo-okayama"], "section": "x"})
        self.assertFinds("['okaden:higashiyama', 'jrwest:sanyo-okayama']: the two lines cannot share track")

    def test_astram_through_runs_onto_rails(self):
        self.spec["throughRunning"].append({"lines": ["astram:1", "hiroden:city"], "section": "x"})
        self.assertFinds("['astram:1', 'hiroden:city']: the two lines cannot share track")

    def test_forbidden_pair_unlisted(self):
        self.spec["forbiddenSharedTrack"] = self.spec["forbiddenSharedTrack"][1:]
        self.assertFinds("shinkansen-ac25000-60hz-overhead and standard-dc600-overhead pass a gauge-only check")

    def test_forbidden_pair_that_could_share(self):
        self.spec["forbiddenSharedTrack"].append({"classes": ["cape-dc1500-overhead", "cape-dc1500-overhead"], "reason": "x"})
        self.assertFinds("malformed")

    def test_hiroden_on_cape_gauge(self):
        self.line("hiroden:city")["tractionClass"] = "cape-dc600-overhead"
        self.assertFinds("line hiroden:city: class gauge cape is not the system's standard")

    def test_okaden_on_jr_power(self):
        self.line("okaden:seikibashi")["tractionClass"] = "cape-dc1500-overhead"
        self.assertFinds("line okaden:seikibashi: class cape-dc1500-overhead is not okaden's cape-dc600-overhead")

    def test_swift_system_traction_drift(self):
        self.swift = self.swift.replace('"okaden": .capeDC600', '"okaden": .capeDC1500')
        self.assertFinds("swift: systemTraction")

    def test_astram_on_rails(self):
        self.line("astram:1")["tractionClass"] = "standard-dc600-overhead"
        self.assertFinds("line astram:1: a guideway on steel rails")

    def test_class_volts_changed_breaks_swift_sync(self):
        self.spec["tractionClasses"][2]["id"] = "cape-dc750-overhead"
        self.assertFinds("traction: not the five classes")

    def test_guideway_given_a_gauge(self):
        self.spec["tractionClasses"][4]["gaugeMm"] = 1435
        self.assertFinds("a guideway has no gauge")

    # Lines.

    def test_retired_stock_back_in_service(self):
        self.line("astram:1")["stock"].append(dict(self.line("astram:1")["stock"][0], series="6000系"))
        self.assertFinds("retired 6000系 still in service")

    def test_formation_not_the_coupled_stock(self):
        self.line("jrwest:marine-liner")["formation"]["min"] = 4
        self.assertFinds("formation is not the stock coupled together")

    def test_shared_body_one_way(self):
        self.line("jrwest:sanyo-hiroshima")["stock"][0]["sharedBodyWith"] = None
        self.assertFinds("shared body with 227系0番台 is not both ways")

    def test_service_with_two_measures(self):
        self.line("astram:1")["service"][0]["tphMin"] = 6
        self.line("astram:1")["service"][0]["tphMax"] = 6
        self.assertFinds("needs one measure")

    def test_line_without_service_pending(self):
        self.drop_pending("line:hiroden:miyajima", "service")
        self.assertFinds("line hiroden:miyajima: no service and no pending item")

    def test_line_list_changed(self):
        self.spec["regionalLines"].pop()
        self.assertFinds("not the eleven regional lines")

    # Milestones.

    def test_planned_milestone_marked_opened(self):
        self.spec["milestones"][3]["status"] = "opened"
        self.assertFinds("okaden-station-plaza: opened after the baseline")

    def test_opened_milestone_after_baseline(self):
        self.spec["milestones"][2]["date"] = "2026-12-20"
        self.assertFinds("hiroden-loop: opened after the baseline")

    def test_milestones_out_of_order(self):
        m = self.spec["milestones"]
        m[0]["date"] = "2025-09-01"
        self.assertFinds("out of order")

    def test_milestone_subject_unknown(self):
        self.spec["milestones"][0]["subject"] = "station:yokogawa"
        self.assertFinds("subject station:yokogawa")

    # PLATEAU and grid squares.

    def test_mesh_code_wrong(self):
        self.station("okayama")["mesh"]["station"] = "51337794"
        self.assertFinds("mesh okayama: 51337794 is not the square")

    def test_must_fetch_square_dropped(self):
        self.station("okayama")["mesh"]["extra"] = []
        self.assertFinds("mesh okayama: square 52330703 within 100 m is not fetched")

    def test_hiroshima_corner_dropped(self):
        self.station("hiroshima")["mesh"]["extra"].remove("51324377")
        self.assertFinds("square 51324377 within 100 m")

    def test_extra_square_not_touching(self):
        self.station("himeji")["mesh"]["extra"].append("52341597")
        self.assertFinds("52341597 does not touch 52341595")

    def test_lod2_pending_without_item(self):
        self.drop_pending("plateau:fukuyama", "lod2")
        self.assertFinds("plateau fukuyama: LOD2 pending with no pending item")

    def test_lod2_and_lods_disagree(self):
        self.station("himeji")["plateau"]["lods"] = ["LOD1"]
        self.assertFinds("plateau himeji: lod2 and lods disagree")

    def test_hiroshima_newer_than_minamoa(self):
        self.station("hiroshima")["plateau"]["fiscalYears"] = [2026]
        self.assertFinds("plateau hiroshima: predates hiroshima-minamoa")

    def test_missing_positions_pending(self):
        self.drop_pending("stations", "lat/lon")
        self.assertFinds("no position and no pending item")

    # Pending.

    def test_pending_unknown_scope(self):
        self.spec["pending"].append({"scope": "station:kokura", "field": "x", "resolveWhen": "y"})
        self.assertFinds("pending station:kokura|x: unknown scope")

    def test_pending_twice(self):
        self.spec["pending"].append(dict(self.spec["pending"][0]))
        self.assertFinds("listed twice")

    # The game.

    def test_game_registers_hiroden_wrong(self):
        self.game["trackGauge"] = self.game["trackGauge"].replace('case "vr": return .broad', 'case "hiroden": return .cape\n        case "vr": return .broad')
        self.assertFinds("TrackGauge.ofRealLine gives hiroden .cape")

    def test_game_registers_astram(self):
        self.game["trackGauge"] = self.game["trackGauge"].replace('case "vr": return .broad', 'case "astram": return .standard\n        case "vr": return .broad')
        self.assertFinds("astram is a guideway")

    def test_game_lost_the_shinkansen(self):
        self.game["trackGauge"] = self.game["trackGauge"].replace('"sanyoshinkansen", ', "")
        self.assertFinds("does not lay the Sanyo Shinkansen")

    def test_game_portal_moved(self):
        self.game["portals"] = self.game["portals"].replace("portal-sanyo-kansai", "portal-sanyo-kinki")
        self.assertFinds("eastern portal")

    def test_game_kyushu_name_disagrees(self):
        self.game["fukuokaNames"]["systems"]["sanyoshinkansen"]["新岩國"]["en"] = "Shin Iwakuni"
        self.assertFinds("shin-iwakuni does not match the Kyushu pack")

    def test_game_kansai_section_drops_himeji(self):
        self.game["overseas"] = self.game["overseas"].replace('"姬路", "姫路"', '"龍野"')
        self.assertFinds("himeji is said to be on Kansai's map")

    def test_line_id_already_used(self):
        self.game["overseas"] += '\n("astram", "1", "Astram", "x", nil, .metro, false),'
        self.assertFinds("line id astram:1 is already used")

    # The Swift tables.

    def test_swift_station_kilometres_drift(self):
        self.swift = self.swift.replace("km: 245.6", "km: 245.7")
        self.assertFinds("swift: stations mihara.km")

    def test_swift_mihara_passing_drift(self):
        self.swift = self.swift.replace("passing: .uncertain, passingTracks: nil, totalTracks: nil",
                                        "passing: .present, passingTracks: 2, totalTracks: 4")
        self.assertFinds("swift: stations mihara.passing")

    def test_swift_pattern_drift(self):
        self.swift = self.swift.replace('stops: ["shin-kobe", "okayama", "hiroshima"]', 'stops: ["shin-kobe", "himeji", "okayama", "hiroshima"]')
        self.assertFinds("swift: patterns")

    def test_swift_line_class_drift(self):
        self.swift = self.swift.replace('area: .hiroshima, traction: .standardDC600,\n            nameJA: "宮島線"',
                                        'area: .hiroshima, traction: .shinkansen,\n            nameJA: "宮島線"')
        self.assertFinds("swift: lines hiroden:miyajima.tractionClass")

    def test_swift_depot_drift(self):
        self.swift = self.swift.replace("inspectionTracks: 2, stablingTracks: 14", "inspectionTracks: 2, stablingTracks: 12")
        self.assertFinds("swift: depots okayama.stablingTracks")

    def test_swift_mesh_drift(self):
        self.swift = self.swift.replace('extra: ["52330703"]', "extra: []")
        self.assertFinds("swift: stations okayama.mesh")

    def test_swift_voice_drift(self):
        self.swift = self.swift.replace('writeAs: "香生"', 'writeAs: "相生"')
        self.assertFinds("swift: voice")

    def test_swift_milestone_drift(self):
        self.swift = self.swift.replace('date: "2026-03-28"', 'date: "2026-03-29"')
        self.assertFinds("swift: milestones")

    def test_swift_pending_drift(self):
        self.swift = self.swift.replace('scope: "game", field: "guideway"', 'scope: "game", field: "rubber"')
        self.assertFinds("swift: pending")

    def test_swift_forbidden_drift(self):
        self.swift = self.swift.replace(".init(a: .capeDC600, b: .capeDC1500,", ".init(a: .capeDC600, b: .standardDC600,")
        self.assertFinds("swift: forbidden")

    def test_swift_unreadable_station(self):
        self.swift = self.swift.replace('id: "aioi", ja: "相生"', 'id: "aioi",  ja: "相生"')
        self.assertFinds("swift: stations[3] (aioi) could not be read")

    def test_json_duplicate_key_rejected(self):
        with self.assertRaises(ValueError):
            sc.unique_object([("a", 1), ("a", 2)])


if __name__ == "__main__":
    unittest.main()
