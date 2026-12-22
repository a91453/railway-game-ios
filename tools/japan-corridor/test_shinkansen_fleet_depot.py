"""Offline regression tests for decision 1485. Mutations only touch in-memory copies.

    python3 -I -m unittest discover -s tools/japan-corridor -p 'test_shinkansen_fleet_depot.py' -v
"""
import contextlib
import copy
import io
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import shinkansen_fleet_depot_contracts as sc  # noqa: E402


class FleetDepotContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.original = sc.load_spec()
        cls.shipped = sc.load_game()

    def setUp(self):
        self.spec = copy.deepcopy(self.original)
        self.game = copy.deepcopy(self.shipped)

    def problems(self):
        return sc.check_contract(self.spec, self.game)

    def assertProblem(self, fragment):
        problems = self.problems()
        self.assertTrue(any(fragment in p for p in problems), f"no problem with {fragment!r} in {problems}")

    def formation(self, fid):
        return next(f for f in self.spec["formations"] if f["id"] == fid)

    def section(self, sid):
        return next(s for s in self.spec["sections"] if s["id"] == sid)

    def group(self, gid):
        return sc.find_group(self.spec, gid)[1]

    def night(self, depot):
        return next(n for n in self.spec["overnight"]["depots"] if n["depot"] == depot)

    # MARK: - The shipped contract

    def test_shipped_contract_has_no_problem(self):
        self.assertEqual(self.problems(), [])

    def test_swift_copy_is_read_whole(self):
        swift = self.game["swift"]
        self.assertEqual(len(swift["sections"]), 4)
        self.assertEqual(len(swift["formations"]), 7)
        self.assertEqual(len(swift["portals"]), 4)
        self.assertEqual(len(swift["depots"]), 8)
        self.assertEqual(sum(len(d["trackGroups"]) for d in swift["depots"]), 13)
        self.assertEqual(len(swift["overnight"]), 7)
        self.assertEqual(len(swift["pendingItems"]), len(self.spec["pendingItems"]))

    def test_game_regions_and_portals(self):
        for region in sc.CORRIDOR_REGIONS:
            self.assertIn(region, self.game["regions"].values())
        portals = self.game["portals"]
        self.assertEqual((portals["portal-kanmon"]["from"], portals["portal-kanmon"]["to"]), ("fukuoka", "jp-sanyo"))
        self.assertEqual(portals["portal-sanyo-kansai"]["kmh"], 275)
        self.assertEqual(portals["portal-tokaido-east"]["systems"], ["tokaidoshinkansen"])
        self.assertIn("portal-hokuriku-south", portals)

    def test_model_keys_exist(self):
        for key in ("n700s", "n700a", "kyushuN700", "shinkansen500", "n700sKamome", "kyushu800", "series700"):
            self.assertIn(key, self.game["modelKeys"])
        self.assertNotIn("series700RailStar", self.game["modelKeys"])

    def test_tokaido_only_sixteen(self):
        for formation in self.spec["formations"]:
            self.assertEqual(sc.can_operate_section(self.spec, formation["id"], "tokaido"), formation["cars"] == 16)

    def test_speeds_by_region(self):
        self.assertEqual(sc.max_speed(self.spec, "n700s-16", "jp-tokyo"), 285)
        self.assertEqual(sc.max_speed(self.spec, "n700s-16", "jp-sanyo"), 300)
        self.assertEqual(sc.max_speed(self.spec, "n700-7000-8000", "fukuoka"), 300)
        self.assertIsNone(sc.max_speed(self.spec, "n700-7000-8000", "jp-nagoya"))
        self.assertEqual(sc.max_speed(self.spec, "n700s-8000-kamome", "fukuoka"), 260)
        self.assertIsNone(sc.max_speed(self.spec, "n700s-8000-kamome", "jp-sanyo"))

    def test_portal_handover_speeds(self):
        self.assertEqual(sc.handover_speed(self.spec, self.game, "n700s-16", "portal-tokaido-east"), 285)
        self.assertEqual(sc.handover_speed(self.spec, self.game, "n700s-16", "portal-sanyo-kansai"), 275)
        self.assertEqual(sc.handover_speed(self.spec, self.game, "n700-7000-8000", "portal-kanmon"), 300)
        self.assertEqual(sc.handover_speed(self.spec, self.game, "500-v", "portal-kanmon"), 285)
        self.assertIsNone(sc.handover_speed(self.spec, self.game, "n700-7000-8000", "portal-tokaido-central"))
        self.assertIsNone(sc.handover_speed(self.spec, self.game, "n700s-16", "portal-hokuriku-south"))

    # MARK: - Stabling

    def test_hiroshima_eight_first_then_borrows_sixteen(self):
        result = sc.assign(self.spec, [{"formation": "500-v", "sets": 8}], "hiroshima")
        self.assertEqual(result, ("ok", [
            {"formation": "500-v", "trackGroup": "hiroshima-arrival-8", "sets": 6},
            {"formation": "500-v", "trackGroup": "hiroshima-arrival-16", "sets": 2},
        ]))

    def test_sixteen_never_on_eight_car_tracks(self):
        self.assertFalse(sc.can_stable(self.spec, "n700s-16", "hiroshima-arrival-8"))
        result = sc.assign(self.spec, [{"formation": "n700s-16", "sets": 4}], "hiroshima")
        self.assertEqual(result, ("error", "insufficientCapacity", "n700s-16", 1))

    def test_sixteen_placed_before_eight_whatever_the_order(self):
        demands = [{"formation": "700-7000", "sets": 9}, {"formation": "n700s-16", "sets": 1}]
        self.assertEqual(sc.assign(self.spec, demands, "hiroshima"), ("error", "insufficientCapacity", "700-7000", 1))
        demands[0]["sets"] = 8
        status, plan = sc.assign(self.spec, demands, "hiroshima")
        self.assertEqual(status, "ok")
        self.assertEqual(plan[0], {"formation": "n700s-16", "trackGroup": "hiroshima-arrival-16", "sets": 1})

    def test_overflow_is_insufficient_capacity(self):
        result = sc.assign(self.spec, [{"formation": "500-v", "sets": 10}], "hiroshima")
        self.assertEqual(result, ("error", "insufficientCapacity", "500-v", 1))

    def test_unknown_count_is_pending_not_insufficient(self):
        result = sc.assign(self.spec, [{"formation": "n700s-16", "sets": 1}], "oi")
        self.assertEqual(result, ("error", "capacityPending", "n700s-16", 1))

    def test_depot_refuses_formations_off_its_sections(self):
        self.assertEqual(sc.assign(self.spec, [{"formation": "n700-7000-8000", "sets": 1}], "oi"),
                         ("error", "formationNotServed", "n700-7000-8000", "oi"))
        self.assertEqual(sc.assign(self.spec, [{"formation": "n700s-8000-kamome", "sets": 1}], "hakata"),
                         ("error", "formationNotServed", "n700s-8000-kamome", "hakata"))
        self.assertEqual(sc.assign(self.spec, [{"formation": "500-v", "sets": -1}], "hiroshima"),
                         ("error", "invalidDemand", "500-v", -1))
        self.assertEqual(sc.assign(self.spec, [], "nowhere"), ("error", "unknownDepot", "nowhere"))

    # MARK: - Breaking the contract

    def test_eight_cars_on_the_tokaido(self):
        self.formation("n700-7000-8000")["speeds"].append({"section": "tokaido", "kmh": 285})
        self.assertProblem("n700-7000-8000 is listed on tokaido but does not fit it")

    def test_tokaido_allowing_eight(self):
        self.section("tokaido")["allowedCars"] = [8, 16]
        self.assertProblem("tokaido must run only 16-car sets")
        # Its own speeds still keep it off; given a Tokaido speed too, both guards are gone.
        self.assertFalse(sc.can_cross(self.spec, self.game, "n700-7000-8000", "portal-tokaido-central"))
        self.formation("n700-7000-8000")["speeds"].append({"section": "tokaido", "kmh": 285})
        self.assertProblem("n700-7000-8000 (8 cars) may run on the Tokaido")
        self.assertProblem("n700-7000-8000 may pass portal-tokaido-central")
        self.assertProblem("n700-7000-8000 may run on tokaido")

    def test_sixteen_on_the_kyushu(self):
        self.section("kyushu")["allowedCars"] = [6, 8, 16]
        self.assertProblem("kyushu allows 16 cars on 8-car platforms")

    def test_sixteen_on_an_eight_car_track(self):
        self.group("hiroshima-arrival-8")["maxCars"] = 16
        self.assertProblem("n700s-16 may stand on hiroshima-arrival-8")

    def test_illegal_portal(self):
        rule = next(p for p in self.spec["portals"] if p["id"] == "portal-kanmon")
        rule["from"], rule["to"] = "jp-sanyo", "jp-kansai"
        self.assertProblem("portal-kanmon joins fukuoka–jp-sanyo in BorderPortalCatalog")
        self.spec["portals"].append({"id": "portal-shin-kanmon", "section": "sanyo", "from": "fukuoka",
                                     "to": "jp-sanyo", "handoverKmh": 300})
        self.assertProblem("portal-shin-kanmon is not in BorderPortalCatalog")

    def test_portal_speed_out_of_step(self):
        next(p for p in self.spec["portals"] if p["id"] == "portal-sanyo-kansai")["handoverKmh"] = 300
        self.assertProblem("portal-sanyo-kansai hands over at 275 km/h")

    def test_catalog_portal_without_rule(self):
        self.spec["portals"] = [p for p in self.spec["portals"] if p["id"] != "portal-tokaido-east"]
        self.assertProblem("portal-tokaido-east has no rule")

    def test_over_speed(self):
        self.formation("500-v")["speeds"][0]["kmh"] = 300
        self.assertProblem("500-v over its top speed on sanyo")
        self.formation("n700s-16")["speeds"][0]["kmh"] = 300
        self.assertProblem("n700s-16 over tokaido's 285 km/h")

    def test_formation_too_long(self):
        self.formation("n700s-8000-kamome")["lengthM"] = 170.0
        self.assertProblem("n700s-8000-kamome (170.0 m) is longer than its 160 m platform")

    def test_kamome_isolated(self):
        self.formation("n700s-8000-kamome")["speeds"].append({"section": "kyushu", "kmh": 260})
        self.assertProblem("n700s-8000-kamome may run on kyushu")

    def test_missing_model(self):
        self.formation("500-v")["model"] = {"status": "in-game", "key": "shinkansen500x"}
        self.assertProblem("500-v: no model shinkansen500x in the game")
        self.formation("700-7000")["model"]["proposedKey"] = "n700s"
        self.assertProblem("700-7000: n700s already exists")

    def test_unknown_region(self):
        next(d for d in self.spec["depots"] if d["id"] == "torikai")["region"] = "jp-osaka"
        self.assertProblem("torikai is in jp-osaka, outside the corridor")

    def test_track_numbers_out_of_count(self):
        self.group("hiroshima-arrival-16")["trackNumbers"] = [18, 19]
        self.assertProblem("hiroshima-arrival-16 numbers 2 tracks, counts 3")

    def test_unknown_count_must_be_pending(self):
        self.group("oi-stabling")["trackCountSource"] = "public-single-source"
        self.assertProblem("oi-stabling: a count must be pending exactly when it is unknown")

    def test_unknown_group_needs_pending_item(self):
        self.spec["pendingItems"] = [p for p in self.spec["pendingItems"] if p["scope"] != "hiroshima-stabling"]
        self.assertProblem("hiroshima-stabling is unknown but not in pendingItems")

    def test_night_not_conserved(self):
        self.night("hiroshima")["firstOutbound"][2]["sets"] = 3
        self.assertProblem("hiroshima is ('notConserved', 'n700-7000-8000')")

    def test_night_over_capacity(self):
        for key in ("lastInbound", "firstOutbound"):
            self.night("hiroshima")[key][4]["sets"] = 4
        self.assertProblem("hiroshima is ('failed', 'insufficientCapacity', '500-v', 2)")

    def test_expected_plan_out_of_step(self):
        self.night("hiroshima")["expectedPlan"][0]["sets"] = 2
        self.assertProblem("hiroshima's plan is")

    def test_required_tracks_out_of_step(self):
        self.night("hakata")["requiredMinimumTracks"] = [{"cars": 16, "tracks": 5}]
        self.assertProblem("hakata needs")

    def test_windows_out_of_order(self):
        self.spec["overnight"]["firstOutboundWindow"] = {"start": "23:30", "end": "23:59"}
        self.assertProblem("the last-in and first-out windows are out of order")

    def test_swift_copy_out_of_step(self):
        self.game["swift"]["formations"][2]["cars"] = 16
        self.assertProblem("Swift formations n700-7000-8000 differs from the contract")
        self.game["swift"]["depots"][4]["trackGroups"][0]["maxCars"] = 16
        self.assertProblem("Swift depots hiroshima differs from the contract")
        self.game["swift"]["pendingItems"].pop()
        self.assertProblem("Swift pendingItems: 15 rows, the contract 16")

    # MARK: - The command line

    def test_command_line(self):
        for arguments in (["--check"], ["--summary"], ["--pending"]):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(sc.main(arguments), 0)
            self.assertIn("OK: 7 formations", out.getvalue())
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            sc.main(["--pending"])
        self.assertIn("depot-oi-tracks [oi-stabling]", out.getvalue())


if __name__ == "__main__":
    unittest.main()
