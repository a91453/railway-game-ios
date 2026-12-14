"""Decision 1480: tests of shinkansen_corridor_contracts.py and the corridor
spec it checks. Each broken copy of the spec must be caught; the spec on
disk must pass.

  python3 -I -m unittest discover -s tools/japan-corridor -p 'test_*.py' -v
"""

import contextlib
import copy
import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import shinkansen_corridor_contracts as corridor  # noqa: E402


class CorridorTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = corridor.load_spec()
        cls.gamecore = corridor.read_gamecore()
        cls.nagoya = corridor.load_json(corridor.ROOT / corridor.NAGOYA_SPEC)
        cls.measured = corridor.measured_actual_km()

    def broken(self):
        return copy.deepcopy(self.spec)

    def problems(self, spec):
        return corridor.problems(spec, gamecore=self.gamecore, nagoya_spec=self.nagoya, measured=self.measured)

    def assertCaught(self, spec, fragment):
        found = self.problems(spec)
        self.assertTrue(any(fragment in problem for problem in found), f"{fragment!r} not in {found}")

    def station(self, spec, sid):
        return next(station for station in spec["stations"] if station["id"] == sid)

    def service(self, spec, sid):
        return next(service for service in spec["services"] if service["id"] == sid)

    def portal(self, spec, pid):
        return next(portal for portal in spec["portals"] if portal["id"] == pid)


class SpecPassesTests(CorridorTestCase):
    def test_the_spec_on_disk_has_no_problems(self):
        self.assertEqual(self.problems(self.spec), [])
        self.assertEqual(corridor.problems(self.spec), [])

    def test_counts(self):
        stations = self.spec["stations"]
        self.assertEqual(len(stations), 35)
        self.assertEqual(len(corridor.line_stations(self.spec, corridor.TOKAIDO)), 17)
        self.assertEqual(len(corridor.line_stations(self.spec, corridor.SANYO)), 19)
        by_region = {}
        for station in stations:
            by_region.setdefault(station["regionID"], []).append(station["id"])
        self.assertEqual({region: len(ids) for region, ids in by_region.items()},
                         {"jp-tokyo": 5, "jp-nagoya": 9, "jp-kansai": 4, "jp-sanyo": 10, "fukuoka": 7})
        self.assertEqual(len(self.spec["templateStations"]), 15)
        self.assertEqual(len(self.spec["plateau"]), 6)

    def test_ends_and_totals(self):
        stations = self.spec["stations"]
        self.assertEqual(stations[0]["id"], "tokyo")
        self.assertEqual(stations[-1]["id"], "hakata")
        self.assertEqual(self.spec["corridor"]["operatingKm"], 1174.9)
        self.assertEqual(self.spec["corridor"]["actualKm"], 1069.1)
        shin_osaka = self.station(self.spec, "shin-osaka")
        self.assertEqual(shin_osaka["lines"]["tokaidoshinkansen"]["code"], "TK17")
        self.assertEqual(shin_osaka["lines"]["sanyoshinkansen"]["code"], "SY19")
        self.assertEqual(shin_osaka["corridorKm"], {"operating": 552.6, "actual": 515.4})

    def test_regions_follow_the_repository_not_a_guess(self):
        # Decision 1245: Shin-Kobe is Kansai's (the portal is in Kobe
        # Tunnel west of it); Yamaguchi stays in Kyushu's map, so
        # Shin-Iwakuni is fukuoka's.
        self.assertEqual(self.station(self.spec, "shin-kobe")["regionID"], "jp-kansai")
        self.assertEqual(self.station(self.spec, "shin-iwakuni")["regionID"], "fukuoka")
        self.assertEqual(self.station(self.spec, "atami")["regionID"], "jp-tokyo")
        self.assertEqual(self.station(self.spec, "mishima")["regionID"], "jp-nagoya")
        self.assertEqual(self.station(self.spec, "maibara")["regionID"], "jp-kansai")

    def test_gamecore_is_read_from_its_source(self):
        regions = self.gamecore["regions"]
        self.assertEqual(regions["jpKansai"], "jp-kansai")
        self.assertEqual(regions["fukuoka"], "fukuoka")
        ids = [portal["id"] for portal in self.gamecore["portals"]]
        self.assertEqual(ids, ["portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east",
                               "portal-hokuriku-south"])
        kanmon = self.gamecore["portals"][0]
        self.assertEqual((kanmon["fromRegion"], kanmon["toRegion"]), ("fukuoka", "jp-sanyo"))
        self.assertEqual((kanmon["latitude"], kanmon["longitude"]), (342275036, 1321866577))
        self.assertIsNone(self.gamecore["portals"][2]["tunnelSectionID"])

    def test_portals_crossed(self):
        self.assertEqual(corridor.portals_crossed(self.spec, "tokyo", "hakata"),
                         ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"])
        self.assertEqual(corridor.portals_crossed(self.spec, "hakata", "nagoya"),
                         ["portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central"])
        self.assertEqual(corridor.portals_crossed(self.spec, "shin-osaka", "shin-kobe"), [])
        self.assertEqual(corridor.portals_crossed(self.spec, "nowhere", "hakata"), [])

    def test_measurements_were_compared(self):
        self.assertEqual(len(self.measured), 3)
        self.assertIn("德山", self.measured[(corridor.SANYO, "fukuoka")])

    def test_pending_lists_every_unverified_value(self):
        listed = {(item["scope"], item["field"]) for item in self.spec["pending"]}
        self.assertTrue(set(corridor.derived_pending(self.spec)) <= listed)
        self.assertIn(("portal-tokaido-central", "tunnelSectionID"), listed)
        self.assertIn(("hakata", "layout"), listed)
        self.assertNotIn(("hakata", "km"), listed)
        self.assertNotIn(("tokyo", "layout"), listed)
        self.assertEqual(len(listed), 29)


class CliTests(CorridorTestCase):
    def run_cli(self, *argv, spec=None):
        out = io.StringIO()
        code = corridor.main(list(argv), spec=spec, out=out)
        return code, out.getvalue()

    def test_check(self):
        code, text = self.run_cli("--check")
        self.assertEqual(code, 0)
        self.assertTrue(text.startswith("OK: 35 stations, 4 portals, 5 services, 6 PLATEAU stations"))
        code, _ = self.run_cli()
        self.assertEqual(code, 0)

    def test_check_fails_on_a_broken_spec(self):
        spec = self.broken()
        spec["stations"][3]["kana"] = ""
        code, text = self.run_cli("--check", spec=spec)
        self.assertEqual(code, 1)
        self.assertIn("odawara: empty kana", text)

    def test_summary_portals_pending(self):
        code, text = self.run_cli("--summary")
        self.assertEqual(code, 0)
        self.assertIn("jp-kansai (4): 米原・京都・新大阪・新神戸", text)
        code, text = self.run_cli("--portals")
        self.assertEqual(code, 0)
        self.assertEqual(len(text.strip().splitlines()), 4)
        self.assertIn("portal-tokaido-east: 三島 (jp-nagoya) ⇄ 熱海 (jp-tokyo)", text)
        code, text = self.run_cli("--pending")
        self.assertEqual(code, 0)
        self.assertIn("Sanyo, to check", text)
        self.assertIn("hakata|layout", text)

    def test_modes_are_exclusive(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            corridor.main(["--check", "--summary"], out=io.StringIO())


class BrokenStationTests(CorridorTestCase):
    def test_duplicate_code(self):
        spec = self.broken()
        self.station(spec, "shinagawa")["lines"]["tokaidoshinkansen"]["code"] = "TK01"
        self.assertCaught(spec, "duplicate code TK01")

    def test_duplicate_id(self):
        spec = self.broken()
        self.station(spec, "atami")["id"] = "odawara"
        self.assertCaught(spec, "odawara: duplicate id")

    def test_empty_names(self):
        for field in ("ja", "zh", "en", "kana"):
            spec = self.broken()
            self.station(spec, "mihara")[field] = " "
            self.assertCaught(spec, f"mihara: empty {field}")

    def test_kana_must_be_hiragana(self):
        spec = self.broken()
        self.station(spec, "kyoto")["kana"] = "キョウト"
        self.assertCaught(spec, "kyoto: kana not hiragana")

    def test_unknown_region(self):
        spec = self.broken()
        self.station(spec, "kokura")["regionID"] = "jp-kyushu"
        self.assertCaught(spec, "kokura: region jp-kyushu is not a RegionID")

    def test_region_outside_the_corridor(self):
        spec = self.broken()
        self.station(spec, "maibara")["regionID"] = "jp-hokuriku"
        self.assertCaught(spec, "maibara: region jp-hokuriku is not the corridor's")

    def test_regions_must_not_interleave(self):
        spec = self.broken()
        self.station(spec, "kakegawa")["regionID"] = "jp-tokyo"
        self.assertCaught(spec, "regions run")

    def test_code_shape(self):
        spec = self.broken()
        self.station(spec, "hakata")["lines"]["sanyoshinkansen"]["code"] = "SY1"
        self.assertCaught(spec, "hakata: code SY1 is not SYnn")

    def test_codes_in_order(self):
        spec = self.broken()
        self.station(spec, "kokura")["lines"]["sanyoshinkansen"]["code"] = "SY32"
        self.assertCaught(spec, "kokura: sanyoshinkansen code SY32, not SY02")

    def test_a_second_shared_station(self):
        spec = self.broken()
        self.station(spec, "shin-kobe")["lines"]["tokaidoshinkansen"] = {"code": "TK18", "operatingKm": 600.0, "actualKm": 560.0}
        self.assertCaught(spec, "shared stations")

    def test_missing_station(self):
        spec = self.broken()
        spec["stations"] = [station for station in spec["stations"] if station["id"] != "shin-fuji"]
        self.assertCaught(spec, "stations: 34, not 35")


class BrokenKmTests(CorridorTestCase):
    def test_line_km_must_grow(self):
        spec = self.broken()
        self.station(spec, "kakegawa")["lines"]["tokaidoshinkansen"]["actualKm"] = 160.0
        self.assertCaught(spec, "kakegawa: tokaidoshinkansen actualKm 160.0 does not grow")

    def test_corridor_km_must_grow(self):
        spec = self.broken()
        self.station(spec, "aioi")["corridorKm"]["operating"] = 600.0
        self.assertCaught(spec, "corridor operating km")

    def test_corridor_km_is_tokaido_plus_sanyo(self):
        spec = self.broken()
        self.station(spec, "okayama")["corridorKm"]["actual"] = 676.4
        self.assertCaught(spec, "okayama: corridor km")

    def test_line_total(self):
        spec = self.broken()
        spec["lines"][1]["actualKm"] = 553.0
        self.assertCaught(spec, "sanyoshinkansen: actualKm ends at 553.7, not 553.0")

    def test_measured_km(self):
        spec = self.broken()
        # Tokuyama 3 km off what the Fukuoka map measured from Hakata.
        station = self.station(spec, "tokuyama")
        station["lines"]["sanyoshinkansen"]["actualKm"] = 385.0
        station["corridorKm"]["actual"] = 900.4
        self.assertCaught(spec, "tokuyama: actual km")

    def test_measured_km_on_kansai(self):
        spec = self.broken()
        station = self.station(spec, "kyoto")
        station["lines"]["tokaidoshinkansen"]["actualKm"] = 470.0
        station["corridorKm"]["actual"] = 470.0
        self.assertCaught(spec, "kyoto: actual km")


class BrokenPortalTests(CorridorTestCase):
    def test_region_sides(self):
        spec = self.broken()
        portal = self.portal(spec, "portal-tokaido-east")
        portal["fromRegion"], portal["toRegion"] = portal["toRegion"], portal["fromRegion"]
        self.assertCaught(spec, "portal-tokaido-east: jp-tokyo→jp-nagoya, stations jp-nagoya→jp-tokyo")

    def test_wrong_stations(self):
        spec = self.broken()
        self.portal(spec, "portal-sanyo-kansai")["westStation"] = "himeji"
        self.assertCaught(spec, "portal-sanyo-kansai: shin-kobe–himeji are not neighbours in two regions")
        self.assertCaught(spec, "shin-kobe–nishi-akashi: jp-kansai/jp-sanyo with no portal")

    def test_against_gamecore(self):
        spec = self.broken()
        self.portal(spec, "portal-kanmon")["latitude"] += 1
        self.assertCaught(spec, "portal-kanmon: latitude 342275037, GameCore 342275036")
        spec = self.broken()
        self.portal(spec, "portal-tokaido-central")["tunnelSectionID"] = "maibara-tunnel"
        self.assertCaught(spec, "portal-tokaido-central: tunnelSectionID maibara-tunnel, GameCore None")

    def test_speed_limits(self):
        spec = self.broken()
        self.portal(spec, "portal-sanyo-kansai")["handoverSpeedLimitKmh"]["westbound"] = 300
        self.assertCaught(spec, "portal-sanyo-kansai: westbound 300, GameCore 275")
        spec = self.broken()
        self.portal(spec, "portal-tokaido-east")["handoverSpeedLimitKmh"]["eastbound"] = 300
        self.assertCaught(spec, "portal-tokaido-east: eastbound handover 300 outside 1…285")

    def test_direction_headings(self):
        spec = self.broken()
        self.portal(spec, "portal-kanmon")["westboundHeadingDegrees"] = 29
        self.assertCaught(spec, "portal-kanmon: direction headings")

    def test_line_must_serve_both_stations(self):
        spec = self.broken()
        self.portal(spec, "portal-tokaido-central")["line"] = "sanyoshinkansen"
        self.assertCaught(spec, "portal-tokaido-central: sanyoshinkansen does not serve both stations")

    def test_a_portal_gamecore_does_not_have(self):
        spec = self.broken()
        extra = copy.deepcopy(self.portal(spec, "portal-kanmon"))
        extra["id"] = "portal-sanyo-west"
        spec["portals"].append(extra)
        self.assertCaught(spec, "portal-sanyo-west: not in BorderPortalCatalog")

    def test_a_missing_portal(self):
        spec = self.broken()
        spec["portals"] = [portal for portal in spec["portals"] if portal["id"] != "portal-kanmon"]
        self.assertCaught(spec, "hiroshima–shin-iwakuni: jp-sanyo/fukuoka with no portal")


class BrokenLayoutTests(CorridorTestCase):
    def test_template_station_must_use_a_template_class(self):
        spec = self.broken()
        station = self.station(spec, "atami")
        station["layoutClass"] = "bespoke"
        self.assertCaught(spec, "atami: a template station's class is bespoke")

    def test_layout_must_match_its_class(self):
        spec = self.broken()
        self.station(spec, "mihara")["layout"]["passTracks"] = 0
        self.assertCaught(spec, "mihara: layout")

    def test_verified_needs_a_layout(self):
        spec = self.broken()
        self.station(spec, "hakata")["layoutCertainty"] = "verified"
        self.assertCaught(spec, "hakata: verified without a layout")

    def test_template_list_and_building_agree(self):
        spec = self.broken()
        self.station(spec, "shizuoka")["building"] = "sharedTemplate"
        self.assertCaught(spec, "shizuoka: template list and building disagree")

    def test_unknown_class(self):
        spec = self.broken()
        self.station(spec, "aioi")["layoutClass"] = "threeSide"
        self.assertCaught(spec, "aioi: layout class threeSide")


class BrokenServiceTests(CorridorTestCase):
    def test_stop_outside_the_corridor(self):
        spec = self.broken()
        self.service(spec, "nozomi")["optionalStops"].append("kumamoto")
        self.assertCaught(spec, "nozomi: stop kumamoto is not a corridor station")

    def test_stop_outside_the_range(self):
        spec = self.broken()
        self.service(spec, "mizuho")["optionalStops"].append("nagoya")
        self.assertCaught(spec, "mizuho: stop nagoya outside shin-osaka–hakata")

    def test_required_and_optional_overlap(self):
        spec = self.broken()
        self.service(spec, "sakura")["optionalStops"].append("okayama")
        self.assertCaught(spec, "sakura: stops both required and optional")

    def test_short_train_on_the_tokaido(self):
        spec = self.broken()
        self.service(spec, "kodama")["segments"][0]["formations"][0]["cars"] = 8
        self.assertCaught(spec, "kodama: 8 cars on the Tokaido Shinkansen")

    def test_kyushu_trains_stay_off_the_tokaido(self):
        spec = self.broken()
        service = self.service(spec, "mizuho")
        service["range"] = ["nagoya", "hakata"]
        service["requiredStops"].insert(0, "nagoya")
        service["segments"].insert(0, {"line": "tokaidoshinkansen", "from": "nagoya", "to": "shin-osaka",
                                       "formations": [{"model": "kyushuN700", "cars": 16}]})
        self.assertCaught(spec, "mizuho: continues to Kyushu but runs nagoya–hakata")

    def test_through_train_keeps_its_formation(self):
        spec = self.broken()
        self.service(spec, "nozomi")["segments"][1]["formations"] = [{"model": "kyushuN700", "cars": 8}]
        self.assertCaught(spec, "nozomi: a through train changes formation at shin-osaka")

    def test_unknown_model(self):
        spec = self.broken()
        self.service(spec, "hikari")["segments"][1]["formations"][0]["model"] = "n700-8000"
        self.assertCaught(spec, "hikari: unknown model n700-8000")

    def test_kodama_calls_everywhere(self):
        spec = self.broken()
        self.service(spec, "kodama")["requiredStops"].remove("atami")
        self.assertCaught(spec, "kodama: does not call at every station of its range")

    def test_segments_must_join(self):
        spec = self.broken()
        self.service(spec, "nozomi")["segments"][1]["from"] = "kyoto"
        self.assertCaught(spec, "nozomi: segment sanyoshinkansen starts at kyoto, not shin-osaka")

    def test_range_end_must_be_a_stop(self):
        spec = self.broken()
        self.service(spec, "hikari")["optionalStops"].remove("okayama")
        self.assertCaught(spec, "hikari: does not stop at the ends of its range")

    def test_service_order(self):
        spec = self.broken()
        spec["services"].reverse()
        self.assertCaught(spec, "services ['sakura'")

    def test_stops_in_order(self):
        spec = self.broken()
        stops = self.service(spec, "nozomi")["requiredStops"]
        stops[1], stops[2] = stops[2], stops[1]
        self.assertCaught(spec, "nozomi: required stops out of order")


class BrokenPlateauTests(CorridorTestCase):
    def test_registration(self):
        spec = self.broken()
        spec["plateau"][0]["latitude"] = 35.6813
        self.assertCaught(spec, "tokyo: registration")

    def test_rail_height(self):
        spec = self.broken()
        entry = next(entry for entry in spec["plateau"] if entry["id"] == "shinagawa")
        entry["railHeightM"] = 7.0
        self.assertCaught(spec, "shinagawa: rail height 7.0")

    def test_plateau_list_matches_buildings(self):
        spec = self.broken()
        self.station(spec, "kyoto")["building"] = "plateau"
        self.assertCaught(spec, "plateau buildings")

    def test_track_numbers(self):
        spec = self.broken()
        entry = next(entry for entry in spec["plateau"] if entry["id"] == "nagoya")
        entry["tracks"] = "13–17"
        self.assertCaught(spec, "nagoya: track numbers disagree")
        self.assertCaught(spec, "nagoya: tracks 13–17 not in decision 1405's Shinkansen level")

    def test_track_ranges(self):
        self.assertTrue(corridor.within_tracks("14–19", "東海道・東北新幹線 14–23 番"))
        self.assertFalse(corridor.within_tracks("14–24", "東海道・東北新幹線 14–23 番"))
        self.assertFalse(corridor.within_tracks("14–19", "東海道新幹線（高架）"))


class BrokenPendingTests(CorridorTestCase):
    def test_a_missing_item(self):
        spec = self.broken()
        spec["pending"] = [item for item in spec["pending"] if (item["scope"], item["field"]) != ("hakata", "layout")]
        self.assertCaught(spec, "pending: missing hakata|layout")

    def test_unverified_km_must_be_listed(self):
        spec = self.broken()
        self.station(spec, "okayama")["kmGrade"] = "pendingVerification"
        self.assertCaught(spec, "pending: missing okayama|km")

    def test_a_settled_item(self):
        spec = self.broken()
        spec["pending"].append({"scope": "tokyo", "field": "layout", "resolveWhen": "never"})
        self.assertCaught(spec, "pending: tokyo|layout is settled")

    def test_unknown_scope(self):
        spec = self.broken()
        spec["pending"].append({"scope": "kumamoto", "field": "km", "resolveWhen": "later"})
        self.assertCaught(spec, "pending: unknown scope kumamoto")

    def test_twice(self):
        spec = self.broken()
        spec["pending"].append(copy.deepcopy(spec["pending"][0]))
        self.assertCaught(spec, "pending: an item listed twice")

    def test_unnamed_tunnel_must_be_pending(self):
        spec = self.broken()
        spec["pending"] = [item for item in spec["pending"] if item["scope"] != "portal-tokaido-central"]
        self.assertCaught(spec, "pending: missing portal-tokaido-central|tunnelSectionID")


if __name__ == "__main__":
    unittest.main()
