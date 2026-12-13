"""Offline contract and mutation tests for decision 1370."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import quad_jrwest_a_extensions_contracts as qc  # noqa: E402


class ExtensionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inputs = qc.load_inputs()

    def rejected(self, path, value, message, *, delete=False):
        inputs = copy.deepcopy(self.inputs)
        obj = inputs
        for key in path[:-1]:
            obj = obj[key]
        if delete:
            del obj[path[-1]]
        else:
            obj[path[-1]] = value
        with self.assertRaisesRegex(ValueError, message):
            qc.validate(*inputs)

    def test_single_corridor_with_two_through_seams(self):
        doc, core, *_ = self.inputs
        stations, sections = qc.validate(*self.inputs)
        codes = [f"JR-A{n}" for n in range(24, 75)]
        self.assertEqual([s["code"] for s in stations], codes)
        self.assertEqual([(s["fromCode"], s["toCode"]) for s in sections], list(zip(codes, codes[1:])))
        self.assertEqual(doc["assembly"]["throughAt"], ["JR-A31", "JR-A63"])
        self.assertIs(stations[7], core["stations"][0])
        self.assertIs(stations[39], core["stations"][-1])
        self.assertEqual([len(p["sections"]) for p in (doc["east"], core, doc["west"])], [7, 32, 11])

    def test_station_code_resolves_against_each_versions_pack_names(self):
        stations, _ = qc.validate(*self.inputs)
        core = self.inputs[1]["stations"]
        before, after = qc.stop_indices(core), qc.stop_indices(stations)
        for code, name, index in (("JR-A31", "京都", 0), ("JR-A54", "蘆屋", 23),
                                  ("JR-A61", "三之宮", 30), ("JR-A63", "神戶", 32)):
            self.assertEqual((before[code], after[code]), (index, index + 7))
            self.assertEqual(stations[after[code]]["zh"], name)
        self.rejected((1, "stations", 1, "zh"), "京都", "ambiguous")
        self.rejected((1, "stations", 0, "index"), 7, "stop index")

    def test_candidate_markers_required_and_strict_booleans(self):
        for key in ("testDataOnly", "candidateWorkingAssumptions", "evidenceLevel", "onSale"):
            with self.subTest(key=key):
                self.rejected((0, key), None, key, delete=True)
        for key, value in (("testDataOnly", 1), ("candidateWorkingAssumptions", False),
                           ("evidenceLevel", "verified"), ("onSale", True), ("onSale", 0),
                           ("verifiedSurvey", {}), ("releaseReady", True)):
            with self.subTest(key=key):
                self.rejected((0, key), value, key)
        for end in ("east", "west"):
            for group in ("stations", "sections"):
                path = (0, end, group, 0, "evidenceLevel")
                with self.subTest(path=path):
                    self.rejected(path, None, "evidenceLevel", delete=True)
                    self.rejected(path, "measured", "evidenceLevel")

    def test_no_invented_survey_numbers_or_release_overrides(self):
        for group, key in (("stations", "publicNumber"), ("stations", "latitude"),
                           ("stations", "longitude"), ("stations", "dKm"),
                           ("sections", "lengthKm"), ("sections", "onSale")):
            with self.subTest(key=key):
                self.rejected((0, "west", group, -1, key), 1, key)

    def test_repeated_codes_missing_rows_and_broken_seams(self):
        self.rejected((0, "east", "stations", -1, "code"), "JR-A31", "code")
        self.rejected((0, "west", "stations", 1, "code"), "JR-A64", "code")
        self.rejected((1, "stations", 0, "code"), "JR-A30", "duplicate station")
        self.rejected((1, "orderedStopCodes", -1), "JR-A64", "orderedStopCodes")
        self.rejected((0, "west", "stations", 3), None, "11 stations", delete=True)
        self.rejected((0, "east", "sections", 3), None, "7 stations", delete=True)
        self.rejected((0, "east", "sections", -1, "toCode"), "JR-A32", "JR-A30 -> JR-A31")
        self.rejected((0, "west", "sections", 0, "fromCode"), "JR-A62", "JR-A63 -> JR-A64")
        self.rejected((1, "sections", -1, "toCode"), "JR-A64", "JR-A62 -> JR-A63")
        self.rejected((1, "stations", -1, "trackKeys", 0), "EU_LOOP", "seam")
        self.rejected((0, "assembly", "throughAt"), [], "throughAt")

    def test_stop_templates_and_isolation(self):
        self.rejected((0, "east", "stations", 2, "stopPairs"), ["E", "L"], "stopPairs")
        self.rejected((0, "west", "stations", 0, "calls"), ["S", "R", "P"], "calls")
        self.rejected((0, "west", "stations", 9, "ja"), "西明石", "ja")
        for n, field, value in ((30, "separatePaths", ["main"]), (30, "inferByProximity", True),
                                (66, "freightPassengerFaces", True), (68, "shortTurnPair", "E"),
                                (68, "occupiesExpressMain", True), (73, "assumeSameDirectionIsland", True),
                                (74, "separateRoutes", ["westContinuation"]), (74, "arrivalMainTracks", 2),
                                (74, "shinkansenShared", True), (74, "portalID", "portal-sanyo-kansai")):
            with self.subTest(station=n, field=field):
                self.rejected((0, "constraints", f"JR-A{n}", field), value, field)

    def test_hyogo_changeover_needs_a_survey_and_has_no_crossing_exits(self):
        path = (0, "constraints", "JR-A64")
        for key in ("overTracks", "underTracks", "startChainageM", "transitionLengthM"):
            with self.subTest(key=key):
                self.rejected((*path, key), None, key, delete=True)
                self.rejected((*path, key), 1, key)
        for key, value in (("useStationCenter", True), ("gradeSeparated", False), ("sharedNode", True),
                           ("crossingExits", ["LU"]), ("toArrangement", "directional")):
            with self.subTest(key=key):
                self.rejected((*path, key), value, key)
        self.rejected((*path, "changeoverChainageM", "U"), None, "U", delete=True)
        self.rejected((*path, "trackSurvey", "EU", "bridgeTunnel"), "bridge", "bridgeTunnel")

    def test_layouts_share_exactly_one_purchase_identity(self):
        self.rejected((0, "realLineID"), "jrwest|A", "realLineID")
        self.rejected((0, "versions", "maxPurchasesPerRealLine"), 3, "maxPurchases")
        self.rejected((0, "versions", "crossVersionKey"), "stopIndex", "crossVersionKey")
        for layout in ("core", "full"):
            self.rejected((0, "versions", layout, "onSale"), True, "onSale")
            self.rejected((0, "versions", layout, "realLineID"), "jrwest:A2", "realLineID")
        self.rejected((0, "versions", "full", "mapRevision"), qc.BASE, "mapRevision")
        self.rejected((0, "versions", "full", "layoutVersion"), "quad-core-33-v1", "layoutVersion")
        self.rejected((1, "mapRevision"), "kansai-west-candidate", "core version")

    def test_legacy_extent_pinned_even_if_all_inputs_move_together(self):
        for i in (2, 4):
            self.rejected((i, "extent", "west"), 134.99, "west")
        doc, core, region, packs, pack = copy.deepcopy(self.inputs)
        for extent in (doc["mapContract"]["legacyExtent"], region["extent"], pack["extent"]):
            extent["west"] = 134.99
        with self.assertRaisesRegex(ValueError, "west"):
            qc.validate(doc, core, region, packs, pack)
        self.rejected((4, "earlier"), [qc.EXTENT], "anchor")
        for key, value in (("oldGames", "growWest"), ("newGamesOnly", False),
                           ("newWest", 134.9), ("outsideExtent", "clamp"),
                           ("constructionBufferRequired", False), ("minTerrainSamples", 0)):
            self.rejected((0, "mapContract", key), value, key)

    def test_manifest_and_prefecture_boxes(self):
        hyogo = next(i for i, p in enumerate(self.inputs[3]["parts"]) if p["folder"] == "kansai-hyogo")
        self.rejected((3, "parts", hyogo, "box", "west"), 135.01, "kansai-hyogo")
        self.rejected((3, "parts", hyogo, "box", "west"), 134.99, "outside legacy")
        self.rejected((3, "partFiles"), [], "partFiles")
        self.rejected((4, "parts", "kansai-shiga"), None, "parts", delete=True)
        self.rejected((4, "files", "kansai-kyoto/basemap.pmtiles"), None, "missing pack", delete=True)
        self.rejected((4, "files", "jrwest.json"), None, "shared files", delete=True)
        self.rejected((4, "starts", 0, "longitude"), 135.0, "starts")

    def test_reserved_sanyo_portal(self):
        self.rejected((0, "mapContract", "reservedPortal", "lineID"), "A", "lineID")
        for i, group, key, value in ((2, "portals", "line", {"system": "jrwest", "lineID": "A"}),
                                     (4, "borderPortals", "systemIDs", ["sanyoshinkansen", "jrwest"]),
                                     (4, "borderPortals", "longitude", 1350000000)):
            index = next(j for j, p in enumerate(self.inputs[i][group]) if p["id"] == qc.PORTAL)
            self.rejected((i, group, index, key), value, qc.PORTAL)


class SyntheticWestTests(unittest.TestCase):
    """Offsets from the legacy edge are artificial probes, never station coordinates."""

    def setUp(self):
        self.west = qc.EXTENT["west"]
        self.mid = (qc.EXTENT["south"] + qc.EXTENT["north"]) / 2
        self.samples = {key: [(self.west, self.mid)] for key in qc.ENVELOPES}

    def test_legacy_rejects_each_outside_point_even_after_an_inside_point(self):
        qc.check_envelopes(qc.EXTENT, self.samples)
        for key in qc.ENVELOPES:
            with self.subTest(key=key):
                samples = copy.deepcopy(self.samples)
                samples[key].append((self.west - 0.000001, self.mid))
                with self.assertRaisesRegex(ValueError, key):
                    qc.check_envelopes(qc.EXTENT, samples)

    def test_new_tile_covers_station_envelopes_and_depot_with_both_margins(self):
        self.samples["JR-A73"].append((self.west - 0.01, self.mid))
        self.samples["JR-A74"].append((self.west - 0.02, self.mid))
        self.samples["depot"].append((self.west - 0.08, self.mid))
        # One z12 tile spans 0.087890625 degrees. Both margins make a second tile necessary.
        extent = qc.proposed_extent(self.samples, 0.004, 0.004, 12)
        self.assertEqual(extent, {**qc.EXTENT, "west": self.west - 2 * 360 / 4096})
        self.assertEqual(qc.EXTENT["west"], 135.00)
        qc.check_envelopes(extent, self.samples)
        self.samples["trainTail"].append((extent["west"] - 0.000001, self.mid))
        with self.assertRaisesRegex(ValueError, "trainTail"):
            qc.check_envelopes(extent, self.samples)

    def test_exact_tile_edge_and_no_clipping_to_other_edges(self):
        extent = qc.proposed_extent(self.samples, 0.04, 0.047890625, 12)
        self.assertEqual(extent["west"], self.west - 360 / 4096)
        self.samples["roadbed"].append((self.west, qc.EXTENT["north"] + 0.01))
        with self.assertRaisesRegex(ValueError, "roadbed"):
            qc.proposed_extent(self.samples, 0.04, 0.01, 12)

    def test_no_missing_envelope_or_zero_margin(self):
        for step, buffer in ((0, 0.01), (0.01, 0), (0.01, -0.01)):
            with self.assertRaisesRegex(ValueError, "positive"):
                qc.proposed_extent(self.samples, step, buffer, 12)
        del self.samples["turnback"]
        with self.assertRaisesRegex(ValueError, "turnback"):
            qc.proposed_extent(self.samples, 0.01, 0.01, 12)


if __name__ == "__main__":
    unittest.main()
