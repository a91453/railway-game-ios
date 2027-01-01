#!/usr/bin/env python3
"""Contract tests for `quad_jrwest_a.json` (decision 1358, Phase 2B B1):
the 33-station, 32-section JR Kyoto/Kobe Line core quad-track table agrees
with `kansai_lines.json`, `staged/jrwest/jrwest.json`, `staged/service_patterns.json`,
and decision 1334's standard cross-sections, and every negative mutation is
rejected by `kansai_contracts.validate_quad_jrwest_a`.

Standard library only; nothing is fetched.

    python3 -I -m unittest discover -s tools/kansai-map -p test_quad_jrwest_a.py
"""
import copy
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kansai_contracts as kc  # noqa: E402


class QuadJRWestAContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lines = kc.load("kansai_lines.json")
        cls.quad = kc.load("quad_jrwest_a.json")

    def changed(self, mutate):
        doc = copy.deepcopy(self.quad)
        mutate(doc)
        return kc.validate_quad_jrwest_a(doc, self.lines, kc.STAGED)

    def found(self, problems, phrase):
        self.assertTrue(
            any(phrase in p for p in problems),
            f"expected phrase {phrase!r} in problems: {problems}",
        )

    def station(self, doc, code):
        return next(s for s in doc["stations"] if s["code"] == code)

    def face(self, station, track_key):
        return next(f for f in station["faces"] if f["trackKey"] == track_key)

    # MARK: Positive contract checks

    def test_committed_table_passes_validation(self):
        self.assertEqual(kc.validate_quad_jrwest_a(self.quad, self.lines, kc.STAGED), [])

    def test_core_counts_distances_and_services(self):
        self.assertEqual(self.quad["decision"], 1358)
        self.assertEqual(self.quad["realLineID"], "jrwest:A")
        self.assertTrue(self.quad["testDataOnly"])
        self.assertEqual(len(self.quad["stations"]), 33)
        self.assertEqual(len(self.quad["sections"]), 32)
        self.assertEqual(self.quad["orderedStopCodes"], [f"JR-A{n}" for n in range(31, 64)])
        self.assertAlmostEqual(self.quad["stations"][-1]["dKm"], 75.8005, places=4)
        self.assertAlmostEqual(sum(s["lengthKm"] for s in self.quad["sections"]), 75.8005, places=4)

        svcs = self.quad["services"]
        self.assertEqual(len(svcs["specialRapid"]["calls"]), 8)
        self.assertEqual(svcs["specialRapid"]["lane"], "express")
        self.assertEqual(len(svcs["daytimeRapid"]["calls"]), 19)
        self.assertEqual(svcs["daytimeRapid"]["lane"], "local")
        self.assertEqual(len(svcs["morningRapid"]["calls"]), 14)
        self.assertEqual(svcs["morningRapid"]["lane"], "local")
        self.assertEqual(len(svcs["local"]["calls"]), 33)
        self.assertEqual(svcs["local"]["lane"], "local")

    def test_cross_sections_match_decision_1334(self):
        cs = self.quad["crossSections"]
        self.assertEqual(cs["Q-L"]["offsetsM"], [-10.0, -5.0, 0.0, 5.0])
        self.assertEqual(cs["Q-L"]["baseDeckWidthM"], 20.0)
        self.assertEqual(cs["Q-I"]["offsetsM"], [-13.0, -8.0, 3.0, 8.0])
        self.assertEqual(cs["Q-I"]["baseDeckWidthM"], 26.0)
        self.assertEqual(cs["Q-II"]["offsetsM"], [-16.0, -5.0, 0.0, 11.0])
        self.assertEqual(cs["Q-II"]["baseDeckWidthM"], 32.0)
        self.assertEqual(cs["Q-III"]["offsetsM"], [-19.0, -8.0, 3.0, 14.0])
        self.assertEqual(cs["Q-III"]["baseDeckWidthM"], 38.0)
        self.assertEqual(cs["Q-X"]["swiftSection"], "perStation")

    def test_outer_face_status_partition_and_special_cases(self):
        by_code = {s["code"]: s for s in self.quad["stations"]}
        counts = {}
        for s in self.quad["stations"]:
            counts[s["expressFaceStatus"]] = counts.get(s["expressFaceStatus"], 0) + 1
        self.assertEqual(counts, {
            "open": 7,
            "branch_stopping_tracks": 1,
            "peak_only": 3,
            "unverified": 1,
            "permanently_closed": 1,
            "fixed_fence": 1,
            "asymmetric_up_partial_closed": 1,
            "none": 6,
            "closed": 12,
        })
        self.assertEqual(sum(counts.values()), 33)

        # Ashiya 6-track outer stopping branches
        a54 = by_code["JR-A54"]
        self.assertEqual(a54["trackKeys"], ["ED", "ED_STOP", "LD", "LU", "EU_STOP", "EU"])
        self.assertEqual(a54["customSection"]["offsetsM"], [-21.0, -16.0, -5.0, 0.0, 11.0, 16.0])
        self.assertEqual({f["trackKey"] for f in a54["faces"]}, {"ED_STOP", "LD", "LU", "EU_STOP"})
        self.assertTrue(all(f["publicNumber"] is None for f in a54["faces"]))

        # Kobe 5-track terminus
        a63 = by_code["JR-A63"]
        self.assertEqual(len(a63["trackKeys"]), 5)
        self.assertEqual(self.face(a63, "EU_LOOP")["maxCars"], 8)
        self.assertEqual(self.face(a63, "EU_LOOP")["publicNumber"], 1)
        self.assertIn(6, a63["excludedPublicTracks"])
        self.assertTrue(self.face(a63, "LD")["directMainlineDeparturePendingVerification"])

        # Koshienguchi A51 asymmetric layout
        a51 = by_code["JR-A51"]
        self.assertEqual(a51["trackKeys"], ["ED", "LD", "TURNBACK_U", "LU", "EU"])
        self.assertNotIn("ED", {f["trackKey"] for f in a51["faces"]})
        self.assertTrue(self.face(a51, "TURNBACK_U")["forbidsThroughExpress"])
        self.assertEqual(self.face(a51, "EU")["boardRule"], "closed")

        # Sumiyoshi A57 unverified outer faces disabled
        a57 = by_code["JR-A57"]
        for tk in ("ED", "EU"):
            f = self.face(a57, tk)
            self.assertEqual(f["boardRule"], "unverified")
            self.assertFalse(f["operational"])
            self.assertFalse(f["daytimeEnabled"])
            self.assertEqual(f["maxCars"], 0)

    def test_shipped_kansai_pack_runs_are_the_stopping_trains_and_the_special_rapids(self):
        metro_runs_path = os.path.join(kc.PACK, "metro_runs.json")
        if not os.path.isfile(metro_runs_path):
            self.skipTest("kansai map pack not present")
        with open(metro_runs_path, encoding="utf-8") as f:
            lines = {line["id"]: line for line in json.load(f)["lines"]}
        a_runs = lines["jrwest:A"]["runs"]
        # Decision 1711: the line's times hold the game's station, so its
        # 306 stopping trips take 26 sets (24 before); decision 2549: with
        # 40 positioning runs (36 before), and the 150 special rapid trains
        # beside them on the fast tracks.
        self.assertEqual(len(a_runs), 496)
        fast = [r for r in a_runs if r.get("lane") == "express"]
        self.assertEqual(len(fast), 150)
        self.assertEqual({r["type"] for r in fast}, {"新快速"})
        positioning = [r for r in a_runs if r.get("positioning")]
        self.assertEqual(len(positioning), 40)
        self.assertEqual(len(a_runs) - len(positioning) - len(fast), 306)
        # Decision 1693: twelve laps an hour each way all day, 450 (498 before).
        self.assertEqual(len(lines["jrwest:O"]["runs"]), 450)

    # MARK: Negative tests — station names, counts, contiguity

    def test_wrong_station_names_or_codes_rejected(self):
        self.found(
            self.changed(lambda d: self.station(d, "JR-A61").update(zh="三ノ宮")),
            "do not match kansai_lines.json",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A54").update(ja="蘆屋")),
            "do not match kansai_lines.json",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A63").update(en="Koube")),
            "do not match kansai_lines.json",
        )
        self.found(
            self.changed(lambda d: (
                self.station(d, "JR-A32").update(code="JR-A99"),
                d["orderedStopCodes"].__setitem__(1, "JR-A99"),
            )),
            "do not match kansai_lines.json",
        )

    def test_wrong_station_or_section_count_rejected(self):
        self.found(
            self.changed(lambda d: (d["stations"].pop(), d["orderedStopCodes"].pop())),
            "must have 33 core stations, got 32",
        )
        self.found(
            self.changed(lambda d: d["stations"].append(copy.deepcopy(d["stations"][-1]))),
            "must have 33 core stations, got 34",
        )
        self.found(
            self.changed(lambda d: d["sections"].pop()),
            "must have 32 inter-station sections, got 31",
        )
        self.found(
            self.changed(lambda d: d["sections"].append(copy.deepcopy(d["sections"][-1]))),
            "must have 32 inter-station sections, got 33",
        )
        self.found(
            self.changed(lambda d: d["sections"][5].update(toCode="JR-A38")),
            "connects JR-A36->JR-A38, expected JR-A36->JR-A37",
        )
        self.found(
            self.changed(lambda d: d["sections"][0].update(lengthKm=9.9999)),
            "lengthKm 9.9999",
        )

    # MARK: Negative tests — duplicate faces, unknown sections/tracks

    def test_duplicate_faces_and_public_numbers_rejected(self):
        self.found(
            self.changed(lambda d: self.station(d, "JR-A32")["faces"].append(
                copy.deepcopy(self.station(d, "JR-A32")["faces"][0])
            )),
            "duplicate platform face A32-ED",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A33"), "LD").update(faceID="A32-LD")),
            "duplicate platform face A32-LD",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A46"), "LD").update(publicNumber=8)),
            "duplicate public platform number 8",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A47"), "LD").update(publicNumber=21)),
            "excludedPublicTracks",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A33"), "LU").update(railSide="right")),
            "opposite railSides",
        )

    def test_unknown_section_and_track_codes_rejected(self):
        self.found(
            self.changed(lambda d: self.station(d, "JR-A32").update(sectionCode="Q-IV")),
            "unknown or invalid station sectionCode",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A32").update(sectionCode="Q-L")),
            "unknown or invalid station sectionCode",
        )
        self.found(
            self.changed(lambda d: d["sections"][0].update(sectionCode="Q-Z")),
            "unknown or non-interstation sectionCode",
        )
        self.found(
            self.changed(lambda d: d["crossSections"]["Q-II"].update(baseDeckWidthM=30.0)),
            "disagrees with decision 1334",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A32")["trackKeys"].append("UNKNOWN_T")),
            "unknown track code 'UNKNOWN_T'",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A32"), "LD").update(trackKey="NO_SUCH")),
            "unknown track code 'NO_SUCH'",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A32")["trackKeys"].remove("EU")),
            "missing continuous main track",
        )
        self.found(
            self.changed(lambda d: d["sections"][0].update(order="bogus_order")),
            "unknown track order",
        )
        self.found(
            self.changed(lambda d: d["sections"][0].update(slotOrder=["LD", "ED", "LU", "EU"])),
            "slotOrder",
        )

    # MARK: Negative tests — unverified / closed / peak-only faces accidentally enabled

    def test_unverified_closed_and_peak_only_faces_cannot_be_enabled(self):
        # Sumiyoshi unverified outer face accidentally enabled
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A57"), "ED").update(operational=True)),
            "unverified face must not be enabled",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A57"), "EU").update(daytimeEnabled=True)),
            "unverified face must not be enabled",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A57"), "ED").update(
                boardRule="open", operational=True, daytimeEnabled=True, maxCars=12
            )),
            "JR-A57 (Sumiyoshi): outer faces must remain unverified and disabled",
        )
        # Closed outer face accidentally enabled
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A32"), "ED").update(operational=True)),
            "closed face must not be enabled",
        )
        # Peak-only outer face accidentally enabled for static daytime
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A41"), "ED").update(daytimeEnabled=True)),
            "peak_only face must stay disabled in static daytime mode",
        )
        # Q-I station given an outer face
        self.found(
            self.changed(lambda d: self.station(d, "JR-A33")["faces"].append({
                "faceID": "A33-ED", "trackKey": "ED", "islandID": "S1", "railSide": "left",
                "boardRule": "closed", "operational": False, "daytimeEnabled": False,
                "maxCars": 0, "publicNumber": None,
            })),
            "Q-I station must not have platform faces on outer through tracks ED/EU",
        )

    # MARK: Negative tests — services and mandatory special cases

    def test_service_pattern_tampering_rejected(self):
        self.found(
            self.changed(lambda d: d["services"]["specialRapid"]["calls"].append("JR-A35")),
            "services.specialRapid: expected 8 stops, got 9",
        )
        self.found(
            self.changed(lambda d: d["services"]["daytimeRapid"]["calls"].remove("JR-A32")),
            "services.daytimeRapid: expected 19 stops, got 18",
        )
        self.found(
            self.changed(lambda d: d["services"]["morningRapid"]["calls"].remove("JR-A35")),
            "services.morningRapid: expected 14 stops, got 13",
        )
        self.found(
            self.changed(lambda d: d["services"]["specialRapid"].update(lane="local")),
            "services.specialRapid: lane is 'local', expected 'express'",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A35").update(morningRapidCall=False)),
            "morningRapidCall disagrees",
        )

    def test_missing_or_corrupted_special_cases_rejected(self):
        # Ashiya 6-track special case broken
        self.found(
            self.changed(lambda d: self.station(d, "JR-A54").update(trackKeys=["ED", "LD", "LU", "EU"])),
            "JR-A54 (Ashiya): missing or malformed 6-track",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A54")["faces"].append({
                "faceID": "A54-ED", "trackKey": "ED", "islandID": "S1", "railSide": "left",
                "boardRule": "open", "operational": True, "daytimeEnabled": True,
                "maxCars": 12, "publicNumber": None,
            })),
            "JR-A54 (Ashiya): outer through tracks ED/EU must not have stopping faces",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A54"), "ED_STOP").update(publicNumber=4)),
            "publicNumber=null pending verification",
        )

        # Kobe 5-track / 8-car siding / track 4 restriction broken
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A63"), "EU_LOOP").update(maxCars=12)),
            "JR-A63 (Kobe): missing or malformed 5-track",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A63").update(excludedPublicTracks=[])),
            "JR-A63 (Kobe): missing or malformed 5-track",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A63"), "LD").update(
                directMainlineDeparturePendingVerification=False
            )),
            "JR-A63 (Kobe): missing or malformed 5-track",
        )

        # Koshienguchi A51 asymmetric special case broken
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A51"), "TURNBACK_U").update(
                forbidsThroughExpress=False
            )),
            "JR-A51 (Koshienguchi): missing or malformed asymmetric layout",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A51")["faces"].append({
                "faceID": "A51-ED", "trackKey": "ED", "islandID": "S9", "railSide": "left",
                "boardRule": "closed", "operational": False, "daytimeEnabled": False,
                "maxCars": 0, "publicNumber": None,
            })),
            "JR-A51 (Koshienguchi): missing or malformed asymmetric layout",
        )

        # Motomachi, Tsukamoto, Sannomiya, Hub exclusions, testDataOnly
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A62"), "ED").update(fenced=False)),
            "JR-A62 (Motomachi)",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A48"), "LD").update(maxCars=12)),
            "JR-A48 (Tsukamoto)",
        )
        self.found(
            self.changed(lambda d: self.face(self.station(d, "JR-A61"), "ED").update(maxCars=12)),
            "JR-A61 (Sannomiya)",
        )
        self.found(
            self.changed(lambda d: self.station(d, "JR-A49").update(excludedPublicTracks=[2, 3])),
            "JR-A49: must exclude other-system public tracks",
        )
        self.found(
            self.changed(lambda d: d.update(testDataOnly=False)),
            "testDataOnly=true",
        )


if __name__ == "__main__":
    unittest.main()
