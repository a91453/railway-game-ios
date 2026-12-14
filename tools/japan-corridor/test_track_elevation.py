"""Tests of the decision 1491 track level contract (track_elevation_contracts.py).

    python3 -I -m unittest discover -s tools/japan-corridor -p 'test_track_elevation.py' -v
"""
import copy
import json
from pathlib import Path
import subprocess
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import track_elevation_contracts as tc  # noqa: E402


class TrackElevationContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = tc.load_spec()
        cls.ctx = tc.load_context()

    def broken(self, edit):
        """The problems after `edit` changes a copy of the JSON."""
        spec = copy.deepcopy(self.spec)
        edit(spec)
        return tc.check(spec, self.ctx)

    def assertCaught(self, errors, fragment):
        self.assertTrue(any(fragment in e for e in errors), f"{fragment!r} not in {errors}")

    def segment(self, spec, sid):
        return next(s for s in spec["segments"] if s["id"] == sid)

    def crossing(self, spec, cid):
        return next(c for c in spec["crossings"] if c["id"] == cid)

    # MARK: - The contract as it stands

    def test_contract_holds(self):
        self.assertEqual(tc.check(self.spec, self.ctx), [])

    def test_command_line(self):
        script = HERE / "track_elevation_contracts.py"
        for flag in ("--check", "--summary", "--pending"):
            run = subprocess.run([sys.executable, "-I", str(script), flag], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)
        pending = json.loads(subprocess.run([sys.executable, "-I", str(script), "--pending"], capture_output=True, text=True).stdout)
        self.assertEqual(len(pending), len(self.spec["pendingItems"]))

    def test_tiers_and_clearances_are_whole_centimetres(self):
        self.assertEqual(tc.floats(self.spec), [])
        self.assertEqual({t["id"]: t["elevationCm"] for t in self.spec["tiers"]}, tc.TIERS)
        self.assertEqual({c["id"]: c["minimumCm"] for c in self.spec["clearanceClasses"]}, {"overhead": 600, "thirdRail": 500, "streetTram": 550})
        self.assertTrue(all(type(t["elevationCm"]) is int for t in self.spec["tiers"]))

    def test_every_wiring_spec_station_has_one_tier(self):
        lines = self.ctx["lines"]
        self.assertEqual(sum(len(l["main"]) for l in lines.values() if l["region"] == "jp-nagoya"), 80)
        self.assertEqual(sum(len(l["main"]) + len(l["branch"]) for l in lines.values() if l["region"] == "jp-tokyo"), 238)
        self.assertEqual(len([l for l in lines if lines[l]["region"] == "jp-nagoya"]), 7)
        self.assertEqual(len([l for l in lines if lines[l]["region"] == "jp-tokyo"]), 11)

    def test_crossings_are_at_least_twelve_and_safe(self):
        self.assertGreaterEqual(len(self.spec["crossings"]), 12)
        for crossing in self.spec["crossings"]:
            self.assertEqual(tc.clearance_problems(crossing), [], crossing["id"])
        ids = {c["id"] for c in self.spec["crossings"]}
        for cid in ("nagoya-station", "tokyo-station", "hiroshima", "keikyu-kamata", "oimachi", "shinagawa", "shibuya", "shinjuku", "okayama"):
            self.assertIn(cid, ids)

    def test_portals_match_the_catalog(self):
        self.assertEqual([p["portalID"] for p in self.spec["portals"]], tc.REQUIRED_PORTALS)
        for anchor in self.spec["portals"]:
            self.assertEqual(anchor["fromSideTier"], anchor["toSideTier"])
            self.assertEqual(anchor["tunnelSectionID"], self.ctx["portals"][anchor["portalID"]]["tunnelSectionID"])

    def test_swift_is_parsed_whole(self):
        swift = self.ctx["swift"]
        self.assertEqual(len(swift["segments"]), len(self.spec["segments"]))
        self.assertEqual(len(swift["crossings"]), len(self.spec["crossings"]))
        self.assertEqual(len(swift["portals"]), 4)
        self.assertEqual(len(swift["pendingItems"]), len(self.spec["pendingItems"]))
        self.assertEqual(len(swift["externalLines"]), len(self.spec["externalLines"]))

    # MARK: - Broken on purpose

    def test_insufficient_clearance(self):
        def edit(spec):
            hiroshima = self.crossing(spec, "hiroshima")
            hiroshima["levels"][0]["tier"] = "standardViaduct"
            self.segment(spec, "sanyoshinkansen:SYK|広島")["tier"] = "standardViaduct"
        self.assertCaught(self.broken(edit), "crossing hiroshima: clearance 300 cm < 550 cm")

    def test_overhead_needs_six_metres(self):
        crossing = {"id": "t", "levels": [
            {"tier": "standardViaduct", "lines": [{"traction": "overhead"}]},
            {"tier": "lowViaduct", "lines": [{"traction": "overhead"}]},
        ]}
        self.assertTrue(any("300 cm < 600 cm" in e for e in tc.clearance_problems(crossing)))
        crossing["levels"][1]["lines"] = [{"traction": "thirdRail"}]
        self.assertTrue(any("300 cm < 500 cm" in e for e in tc.clearance_problems(crossing)))
        crossing["levels"][0]["tier"] = "upperViaduct"
        self.assertEqual(tc.clearance_problems(crossing), [])

    def test_same_level_collision(self):
        def edit(spec):
            self.crossing(spec, "shinagawa")["levels"][0]["tier"] = "atGrade"
        self.assertCaught(self.broken(edit), "crossing shinagawa: collision")
        tram = {"id": "t", "levels": [
            {"tier": "streetTram", "lines": [{"traction": "streetTram"}]},
            {"tier": "atGrade", "lines": [{"traction": "overhead"}]},
        ]}
        self.assertTrue(any("collision" in e for e in tc.clearance_problems(tram)))

    def test_levels_out_of_order(self):
        def edit(spec):
            self.crossing(spec, "shibuya")["levels"].reverse()
        self.assertCaught(self.broken(edit), "crossing shibuya: levels out of order")

    def test_fake_line_id(self):
        def edit(spec):
            self.segment(spec, "nagoyasubway:H|H01..H04")["lineID"] = "nagoyasubway:Z"
        errors = self.broken(edit)
        self.assertCaught(errors, "unknown line nagoyasubway:Z")
        self.assertCaught(errors, "coverage nagoyasubway:H")

    def test_fake_station_code(self):
        def edit(spec):
            self.crossing(spec, "nagoya-station")["levels"][2]["lines"][0]["station"] = "H99"
        self.assertCaught(self.broken(edit), "nagoyasubway:H has no station H99")

    def test_backwards_segment(self):
        def edit(spec):
            seg = self.segment(spec, "jreast:JY|JY01..JY04")
            seg["from"], seg["to"] = "JY04", "JY01"
        self.assertCaught(self.broken(edit), "is not a run of jreast:JY")

    def test_coverage_gap(self):
        def edit(spec):
            spec["segments"] = [s for s in spec["segments"] if s["id"] != "metro:G|G02..G19"]
        self.assertCaught(self.broken(edit), "coverage metro:G")

    def test_branch_coverage(self):
        def edit(spec):
            self.segment(spec, "metro:M|m03..m06")["to"] = "m05"
        self.assertCaught(self.broken(edit), "coverage metro:M branch")

    def test_crossing_disagrees_with_segment(self):
        def edit(spec):
            self.segment(spec, "jreast:JC|JC01")["tier"] = "standardViaduct"
        self.assertCaught(self.broken(edit), "jreast:JC|JC01 is not on upperViaduct")

    def test_traction_mismatch(self):
        def edit(spec):
            self.crossing(spec, "tokyo-station")["levels"][2]["lines"][0]["traction"] = "overhead"
        self.assertCaught(self.broken(edit), "metro:M traction overhead != thirdRail")

    def test_wrong_region(self):
        def edit(spec):
            self.segment(spec, "aonami:AN|AN01..AN11")["region"] = "jp-tokyo"
        self.assertCaught(self.broken(edit), "segment aonami:AN|AN01..AN11: region jp-tokyo != jp-nagoya")

    def test_portal_step(self):
        def edit(spec):
            spec["portals"][0]["toSideTier"] = "atGrade"
        errors = self.broken(edit)
        self.assertCaught(errors, "portal portal-tokaido-east: step")
        self.assertCaught(errors, "portal portal-tokaido-east: must be inside segment")

    def test_portal_open_crossing_enclosed(self):
        def edit(spec):
            spec["portals"][1]["fromSideTier"] = spec["portals"][1]["toSideTier"] = "mountainTunnel"
        self.assertCaught(self.broken(edit), "portal portal-tokaido-central: crossed in the open but on an enclosed tier")

    def test_portal_disagrees_with_catalog(self):
        def edit(spec):
            spec["portals"][2]["tunnelSectionID"] = "sanyo-rokko-tunnel"
            spec["portals"][3]["fromRegion"] = "jp-kansai"
        errors = self.broken(edit)
        self.assertCaught(errors, "portal portal-sanyo-kansai: tunnelSectionID")
        self.assertCaught(errors, "portal portal-kanmon: fromRegion")

    def test_portal_missing(self):
        def edit(spec):
            spec["portals"] = spec["portals"][:3]
        self.assertCaught(self.broken(edit), "portal portal-kanmon: no anchor")

    def test_float_in_json(self):
        def edit(spec):
            spec["tiers"][6]["elevationCm"] = 950.0
        errors = self.broken(edit)
        self.assertCaught(errors, "$.tiers[6].elevationCm: a float")
        self.assertCaught(errors, "tier standardViaduct: elevationCm must be an integer")

    def test_tier_value_tampered(self):
        def edit(spec):
            spec["tiers"][7]["elevationCm"] = 1500
        self.assertCaught(self.broken(edit), "tier upperViaduct: elevationCm 1500 != 1600")

    def test_clearance_tampered(self):
        def edit(spec):
            spec["clearanceClasses"][0]["minimumCm"] = 590
        self.assertCaught(self.broken(edit), "clearanceClasses must be")

    def test_too_few_crossings(self):
        def edit(spec):
            spec["crossings"] = spec["crossings"][:11]
            spec["pendingItems"] = [p for p in spec["pendingItems"]
                                    if p["scope"] != "crossing" or p["id"] in {c["id"] for c in spec["crossings"]}]
        self.assertCaught(self.broken(edit), "crossings: 11 < 12")

    def test_template_without_pending(self):
        def edit(spec):
            spec["pendingItems"] = [p for p in spec["pendingItems"] if p["id"] != "toei:A|A01..A20"]
        self.assertCaught(self.broken(edit), "templateBaseline segment toei:A|A01..A20 has no pending item")

    def test_pending_for_settled_row(self):
        def edit(spec):
            self.segment(spec, "toei:A|A01..A20")["surveyStatus"] = "tierConfirmed"
        self.assertCaught(self.broken(edit), "pending toei:A|A01..A20: no templateBaseline segment has this id")

    def test_external_line_shadowing_or_unsettled(self):
        def edit(spec):
            spec["externalLines"][2]["provisional"] = False
            spec["externalLines"].append(dict(spec["externalLines"][0], lineID="metro:G"))
        errors = self.broken(edit)
        self.assertCaught(errors, "external line hiroden:city: not provisional")
        self.assertCaught(errors, "external line metro:G is a wiring spec line")

    def test_swift_out_of_sync(self):
        ctx = copy.deepcopy(self.ctx)
        ctx["swift"]["segments"][5]["tier"] = "lowViaduct"
        ctx["swift"]["crossings"][0]["levels"].pop()
        ctx["swift"]["tiers"]["seaBridge"] = 1200
        errors = tc.check(self.spec, ctx)
        self.assertCaught(errors, "swift: segments differ from the JSON at row 5")
        self.assertCaught(errors, "swift: crossings differ from the JSON at row 0")
        self.assertCaught(errors, "swift: elevationCm table")

    def test_missing_key(self):
        def edit(spec):
            del spec["segments"][0]["deckTiers"]
        self.assertCaught(self.broken(edit), "segments[0]: keys must be")


if __name__ == "__main__":
    unittest.main()
