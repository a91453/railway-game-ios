"""Offline contracts for decision 1435. No PBF, GSI cache or pyosmium needed."""
from itertools import combinations
from pathlib import Path
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

STAGE = HERE / "staged" / "wave3b"


def point(station):
    return station["lon"], station["lat"]


class Wave3B(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = kc.load("kansai_wave3_spec.json")
        cls.config = kc.load("kansai_wave3b_lines.json")
        cls.sources = kc.load("kansai_wave3b_sources.json")
        cls.expected = {l["id"]: l for l in cls.spec["lines"] if l["wave"] == "3B"}
        cls.lines, cls.positions, cls.keys = {}, {}, {}
        # A, O and Hanshin have names but no coordinates in game.anchors.
        # Use the checked-in platform positions for these and the existing M.
        for folder in (STAGE.parent / "jrwest", STAGE.parent / "osakametro", STAGE.parent / "hanshin",
                       STAGE / "jrwest", STAGE / "osakametro"):
            for feature in kc.load("track_stations.geojson", folder)["features"]:
                props = feature["properties"]
                ref = f"{folder.name}:{props['lineId']}|{props['code']}"
                cls.positions[ref] = feature["geometry"]["coordinates"]
                cls.keys[ref] = props.get("canonicalKey", f"{folder.name}|{props['name']}")
        # Wave 3A may be built independently. Use the contract's candidates.
        for line in cls.spec["lines"]:
            if line["wave"] == "3A":
                for s in line["stations"]:
                    ref = f"{line['id']}|{s['code']}"
                    cls.positions[ref] = point(s)
                    cls.keys[ref] = s["canonicalKey"]
        for system in ("jrwest", "osakametro"):
            for line in kc.load(f"{system}.json", STAGE / system)["lines"]:
                cls.lines[f"{system}:{line['id']}"] = line

    def test_stage_schema_and_manifest(self):
        self.assertEqual(kc.check_staged(self.config, kc.load("kansai_region.json"), STAGE), [])
        self.assertEqual(kc.staged_files(STAGE), self.sources["files"])
        self.assertEqual(kc.measured(self.config, STAGE), self.sources["lines"])
        self.assertEqual(set(self.sources["inputs"]), {"N02-25_Station.geojson", "kansai.pbf"})
        for entry in self.sources["inputs"].values():
            self.assertRegex(entry["sha256"], r"^[0-9a-f]{64}$")
            self.assertTrue(entry["licence"])
        for system in ("jrwest", "osakametro"):
            folder = STAGE / system
            self.assertEqual({f.name for f in folder.iterdir()}, {
                f"{system}.json", "rail_structures.json", "station_names.json",
                "track_lines.geojson", "track_stations.geojson"})
            doc = kc.load(f"{system}.json", folder)
            for source in ("国土地理院", "国土数値情報", "OpenStreetMap"):
                self.assertIn(source, doc["source_notes"])
            tracks = kc.load("track_lines.geojson", folder)
            self.assertEqual(tracks["type"], "FeatureCollection")
            self.assertEqual(tracks["osm"]["newestTrackEdit"], self.sources["newestTrackEdit"])
            self.assertEqual([f["properties"]["id"] for f in tracks["features"]], [l["id"] for l in doc["lines"]])
            for f in tracks["features"]:
                self.assertEqual(f["geometry"]["type"], "LineString")
                self.assertEqual(f["properties"]["lineKey"], f"{system}|{f['properties']['id']}")

    def test_station_rows_match_contract(self):
        counts = {"osakametro:C": 15, "jrwest:H": 24, "jrwest:HZ": 9, "jrwest:G": 23}
        self.assertEqual({k: len(l["stations"]) for k, l in self.lines.items()}, counts)
        self.assertEqual(set(self.expected), set(counts))
        for system in ("jrwest", "osakametro"):
            folder = STAGE / system
            names = kc.load("station_names.json", folder)["systems"][system]
            geo = kc.load("track_stations.geojson", folder)
            self.assertEqual(geo["type"], "FeatureCollection")
            features = iter(geo["features"])
            for key, ref in self.expected.items():
                if not key.startswith(system + ":"):
                    continue
                line = self.lines[key]
                self.assertEqual(line["name"], ref["zh"])
                self.assertEqual(len(ref["stations"]), counts[key])
                for station, s in zip(line["stations"], ref["stations"]):
                    f = next(features)
                    p = f["properties"]
                    self.assertEqual(set(station), {"name", "lon", "lat", "d"})
                    self.assertEqual(f["geometry"], {"type": "Point", "coordinates": list(point(station))})
                    self.assertEqual((p["sys"], p["lineId"], p["lineKey"]), (system, line["id"], key.replace(":", "|")))
                    self.assertEqual(station["name"], p["name"])
                    self.assertEqual(p["name"], s["stationKey"])
                    for field in ("code", "stationKey", "canonicalKey"):
                        self.assertEqual(p[field], s[field], (key, s["code"], field))
                    self.assertEqual(names[p["name"]], {"ja": s["ja"], "en": s["en"]})
                    self.assertEqual(p.get("trackLevel"), self.spec["trackLevels"].get(f"{key}|{station['name']}"))
                    self.assertLess(kg.metres(point(station), point(s)), 215 if s["code"] == "C09" else 160)
            self.assertIsNone(next(features, None))

    def test_chainage_and_reference_lengths(self):
        references = {"C": [21.1, 3.2, 17.9], "H": [44.8], "HZ": [12.5], "G": [66.1, 7.7, 58.4]}
        for m in self.sources["lines"]:
            key = f"{m['system']}:{m['id']}"
            line = self.lines[key]
            shape = [p[::-1] for p in line["shape"]]
            along = kg.along(shape)
            self.assertTrue(all(b > a for a, b in zip(along, along[1:])))
            self.assertEqual(len(set(map(tuple, shape))), len(shape))
            distances = [s["d"] for s in line["stations"]]
            self.assertEqual(distances[0], 0)
            self.assertTrue(all(b > a for a, b in zip(distances, distances[1:])))
            for s in line["stations"]:
                i = shape.index(list(point(s)))
                self.assertAlmostEqual(along[i], 1000 * s["d"], delta=0.051)
            self.assertEqual([r["realKm"] for r in m["againstReal"]], references[m["id"]])
            for r in m["againstReal"]:
                self.assertLess(abs(r["measuredKm"] - r["realKm"]), r["realKm"] * 0.03, r)
            self.assertLess(abs(m["km"] - references[m["id"]][0]), m["km"] * 0.015)
            self.assertLess(abs(self.sources["rawOsmKm"][key] - m["km"]), 0.02)

    def test_yumeshima_extension(self):
        measured = self.sources["yumeshima"]
        self.assertEqual(measured["officialKm"], 3.2)
        self.assertEqual(measured["platforms"][0]["node"], self.sources["stopNodes"]["osakametro:C"]["C09"])
        a, b = measured["platforms"]
        self.assertAlmostEqual(b["projectedM"] - a["projectedM"], measured["n02ProjectedKm"] * 1000, delta=0.011)
        self.assertAlmostEqual(a["n02ToStopM"], 170.5, delta=1)
        self.assertAlmostEqual(measured["osmStopKm"], self.lines["osakametro:C"]["stations"][1]["d"], delta=0.001)
        self.assertLess(measured["n02ProjectedKm"], measured["officialKm"])
        self.assertGreater(measured["osmStopKm"], measured["officialKm"])

    def test_structures_and_levels(self):
        for m in self.sources["lines"]:
            system, lid = m["system"], m["id"]
            key = f"{system}:{lid}"
            structures = kc.load("rail_structures.json", STAGE / system)["structures"]
            spans = [s for s in structures if s["line"] == lid]
            self.assertEqual({s["kind"] for s in spans}, {"bridge", "tunnel"})
            for span in spans:
                self.assertGreater(kg.length(span["points"]), 0)
            self.assertAlmostEqual(m["tunnelKm"] + m["viaductKm"] + m["groundKm"], m["km"], delta=0.02)
            self.assertGreater(m["groundKm"], 0)
            self.assertGreater(m["tunnelKm"], {"C": 14, "H": 0.1, "HZ": 10, "G": 8}[lid])
            self.assertGreater(m["viaductKm"], {"C": 5, "H": 12, "HZ": 0.25, "G": 7}[lid])
            for station in self.lines[key]["stations"]:
                level = self.spec["trackLevels"].get(f"{key}|{station['name']}")
                if level:
                    kinds = {s["kind"] for s in spans if kg.project(s["points"], point(station))["offset"] < 1}
                    self.assertEqual(kinds, {"ground": set(), "elevated": {"bridge"}, "underground": {"tunnel"}}[level[0]])

    def test_tracks_and_through_nodes(self):
        sections = {l["key"]: s for l, s in kc.sections(self.config)}
        for key, expected in [("jrwest:H", [("JR-H18", "JR-H26", 1), ("JR-H26", "JR-H41", 2)]),
                              ("jrwest:G", [("JR-G47", "JR-G49", 4), ("JR-G49", "JR-G69", 2)])]:
            self.assertEqual([(s["from"], s["to"], s["tracks"]) for s in sections[key]["trackSections"]], expected)
        self.assertEqual([k for k, l in self.lines.items() if l["singleTrack"]], ["jrwest:H"])
        nodes = self.sources["stopNodes"]
        self.assertEqual(nodes["jrwest:H"]["JR-H41"], nodes["jrwest:HZ"]["JR-H41Z"])
        self.assertEqual(nodes["jrwest:HZ"]["JR-H49"], nodes["jrwest:G"]["JR-G49"])
        self.assertEqual(nodes["jrwest:G"]["JR-G48"], 8018060092)
        self.assertEqual(nodes["jrwest:G"]["JR-G50"], 8018046705)
        # The G line leaves Osaka alongside the Loop before turning north.
        # Check the whole shared corridor against A, including the fork.
        a = next(l for l in kc.load("jrwest.json", STAGE.parent / "jrwest")["lines"] if l["id"] == "A")
        corridor = [p[::-1] for p in a["shape"]]
        g = self.lines["jrwest:G"]
        end = g["shape"].index(self.positions["jrwest:G|JR-G49"][::-1])
        self.assertGreater(g["stations"][2]["d"], 7.4)
        for p in g["shape"][:end + 1]:
            self.assertLess(kg.project(corridor, p[::-1])["offset"], 1)

    def test_shared_platforms_and_interchanges(self):
        for key, limit in [("osakametro|本町", 260), ("osakametro|谷町四丁目", 120), ("jrwest|京橋", 90),
                           ("jrwest|大阪", 250), ("jrwest|塚本", 1), ("jrwest|尼崎", 50)]:
            members = [r for r in self.spec["shared"][key] if not r.startswith("osakametro:Y|")]
            self.assertGreaterEqual(len(members), 2)
            for a, b in combinations(members, 2):
                self.assertEqual((self.keys[a], self.keys[b]), (key, key))
                self.assertLess(kg.metres(self.positions[a], self.positions[b]), limit, (a, b))
        for a, b in [("jrwest:H|JR-H41", "jrwest:HZ|JR-H41Z"), ("jrwest:HZ|JR-H49", "jrwest:G|JR-G49"),
                     ("jrwest:A|JR-A47", "jrwest:G|JR-G47")]:
            self.assertLess(kg.metres(self.positions[a], self.positions[b]), 1)
        for a, b in [("osakametro:C|C13", "jrwest:O|JR-O15"), ("osakametro:C|C19", "jrwest:O|JR-O06")]:
            self.assertNotEqual(self.keys[a], self.keys[b])
            distance = kg.metres(self.positions[a], self.positions[b])
            self.assertTrue(180 < distance < 240, distance)

    def test_separate_stations(self):
        for a, b, low, high in [
            ("jrwest:G|JR-G47", "jrwest:HZ|JR-H44", 440, 520),
            ("jrwest:G|JR-G47", "osakametro:M|M16", 190, 260),
            ("jrwest:HZ|JR-H44", "osakametro:M|M16", 510, 610),
            ("jrwest:G|JR-G56", "hankyu:HKTB|HK-56", 200, 270),
            ("jrwest:G|JR-G50", "hankyu:HKKB|HK-06", 760, 880),
            ("jrwest:G|JR-G49", "hanshin:HS|HS09", 1900, 2100),
            ("jrwest:HZ|JR-H49", "hanshin:HS|HS09", 1900, 2100),
        ]:
            self.assertNotEqual(self.keys[a], self.keys[b])
            self.assertTrue(any({self.keys[a], self.keys[b]} <= set(group) for group in self.spec["separate"]))
            d = kg.metres(self.positions[a], self.positions[b])
            self.assertTrue(low < d < high, (a, b, d))

    def test_cached_railcl(self):
        gsi = self.sources["gsi"]
        self.assertIn("国土地理院", gsi["credit"])
        self.assertEqual([r["lineKey"].replace("|", ":") for r in gsi["lines"]], list(self.expected))
        for r in gsi["lines"]:
            tiles, match, cached = r["offlineTiles"], r["match"], r["cachedAfter"]
            self.assertEqual(tiles["cached"] + tiles["missing"], tiles["requested"])
            self.assertEqual(len(tiles["sha256"]), tiles["cached"])
            self.assertLessEqual(tiles["missing"], r["limits"]["maxMissingTiles"])
            self.assertTrue(r["applied"] and r["allowance"])
            self.assertEqual(match["gap_jumps"], 0)
            self.assertEqual(match["total_probes"], match["matched_probes"] + match["fallback_probes"])
            self.assertGreater(match["matched_probes"], 0)
            self.assertLessEqual(match["fallback_probes"], r["limits"]["maxFallback"])
            self.assertGreater(cached["samples"], 0)
            self.assertEqual(cached["overLimit"], 0)
            self.assertLessEqual(cached["p95_m"], cached["max_m"])
            self.assertLess(cached["max_m"], 0.55)
            self.assertLess(r["after"]["max_turn_deg"], 18 if r["lineKey"] == "jrwest|H" else 15)
            shape = [p[::-1] for p in self.lines[r["lineKey"].replace("|", ":")]["shape"]]
            for a, b, c in zip(shape, shape[1:], shape[2:]):
                angle = kg.turn(kg.bearing(a, b), kg.bearing(b, c))
                if angle >= 15:
                    self.assertEqual(r["lineKey"], "jrwest|H")
                    self.assertLess(kg.metres(b, (135.542665, 34.696693)), 5)
                    self.assertLess(angle, 18)


if __name__ == "__main__":
    unittest.main()
