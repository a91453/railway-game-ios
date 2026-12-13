"""Decision 1431. Offline checks on the published files, without pyosmium or tiles."""
from itertools import combinations
from pathlib import Path
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

STAGE = HERE / "staged" / "wave3a"
EXPECTED = {
    "kitaosaka:NB": (6, 8.4, 21371799),
    "hankyu:HKKB": (16, 32.3, 11966252),
    "hankyu:HKTB": (19, 24.5, 11982564),
    "osakametro:T": (26, 28.1, 444907),
}


def point(station):
    return station["lon"], station["lat"]


class Wave3A(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = kc.load("kansai_wave3_spec.json")
        cls.refs = {l["id"]: l for l in cls.spec["lines"] if l["wave"] == "3A"}
        cls.contract = {l["id"] + "|" + s["code"]: s for l in cls.spec["lines"] for s in l["stations"]}
        cls.config = kc.load("kansai_wave3a_lines.json")
        cls.sources = kc.load("kansai_wave3a_sources.json")
        cls.tracks, cls.stops = {}, {}
        for system in ("kitaosaka", "hankyu", "osakametro"):
            for line in kc.load(system + ".json", STAGE / system)["lines"]:
                key = system + ":" + line["id"]
                cls.tracks[key] = line
                for station, ref in zip(line["stations"], cls.refs[key]["stations"]):
                    cls.stops[key + "|" + ref["code"]] = station

    def test_stage_schema_and_manifest(self):
        self.assertEqual(kc.check_staged(self.config, kc.load("kansai_region.json"), STAGE), [])
        self.assertEqual(self.sources["files"], kc.staged_files(STAGE))
        self.assertEqual(len(self.sources["files"]), 15)
        self.assertEqual(self.sources["decision"], 1431)
        for source in self.sources["inputs"].values():
            self.assertRegex(source["sha256"], "^[0-9a-f]{64}$")
            self.assertTrue(source["licence"])
        for system, sections in kc.staged_systems(self.config).items():
            folder = STAGE / system
            self.assertEqual({p.name for p in folder.iterdir()},
                             {system + ".json", "rail_structures.json", "station_names.json",
                              "track_lines.geojson", "track_stations.geojson"})
            doc = kc.load(system + ".json", folder)
            for credit in ("国土数値情報", "OpenStreetMap", "国土地理院"):
                self.assertIn(credit, doc["source_notes"])
            ids = [s["lineID"] for s in sections]
            for name, kind in (("track_lines", "LineString"), ("track_stations", "Point")):
                geo = kc.load(name + ".geojson", folder)
                self.assertEqual(geo["type"], "FeatureCollection")
                self.assertEqual(geo["osm"]["newestTrackEdit"], self.sources["newestTrackEdit"])
                for feature in geo["features"]:
                    self.assertEqual(feature["type"], "Feature")
                    self.assertEqual(feature["geometry"]["type"], kind)
                    self.assertEqual(feature["properties"]["sys"], system)
            self.assertEqual([f["properties"]["id"] for f in kc.load("track_lines.geojson", folder)["features"]], ids)
            structures = kc.load("rail_structures.json", folder)["structures"]
            for item in structures:
                self.assertIn(item["line"], ids)
                self.assertIn(item["kind"], ("tunnel", "bridge"))
                self.assertGreaterEqual(len(item["points"]), 2)
                self.assertGreater(kg.length(item["points"]), 0)
                if item["way"] is None:
                    self.assertIn("GSI", item["note"])

    def test_contract_rows_and_vertices(self):
        self.assertEqual(list(self.refs), list(EXPECTED))
        self.assertEqual(list(self.tracks), list(EXPECTED))
        self.assertEqual([l["key"] for l in self.config["lines"]], list(EXPECTED))
        self.assertEqual(len(self.stops), 67)
        for system, sections in kc.staged_systems(self.config).items():
            folder = STAGE / system
            names = kc.load("station_names.json", folder)["systems"][system]
            features = kc.load("track_stations.geojson", folder)["features"]
            self.assertEqual(len(features), sum(len(s["stations"]) for s in sections))
            for section in sections:
                lid = section["lineID"]
                key = system + ":" + lid
                line, ref = self.tracks[key], self.refs[key]
                self.assertEqual(line["name"], ref["zh"])
                self.assertEqual(len(line["stations"]), EXPECTED[key][0])
                self.assertEqual(len(ref["stations"]), EXPECTED[key][0])
                self.assertEqual(line["gaugeMm"], 1435)
                self.assertEqual(line["dwellSec"], [section["run"]["dwellSec"]] * EXPECTED[key][0])
                self.assertTrue(line["headway_estimated"])
                points = [f for f in features if f["properties"]["lineId"] == lid]
                self.assertEqual(len(points), len(line["stations"]))
                shape = [(x, y) for y, x in line["shape"]]
                reach = kg.along(shape)
                previous = -1
                for station, feature, expected in zip(line["stations"], points, ref["stations"]):
                    props = feature["properties"]
                    self.assertEqual(set(station), {"name", "lon", "lat", "d"})
                    self.assertEqual(props["lineKey"], system + "|" + lid)
                    self.assertEqual(props["name"], station["name"])
                    self.assertEqual((props["code"], station["name"], names[station["name"]]),
                                     (expected["code"], expected["stationKey"],
                                      {"ja": expected["ja"], "en": expected["en"]}))
                    self.assertEqual(feature["geometry"]["coordinates"], list(point(station)))
                    self.assertLess(kg.metres(point(station), point(expected)), 20, expected["code"])
                    vertex = shape.index(point(station))
                    self.assertGreater(station["d"], previous)
                    self.assertAlmostEqual(station["d"] * 1000, reach[vertex], delta=0.1)
                    previous = station["d"]

    def test_lengths_and_structures(self):
        measured = kc.measured(self.config, STAGE)
        self.assertEqual(self.sources["lines"], measured)
        self.assertEqual(len(measured), 4)
        for m in measured:
            key = m["system"] + ":" + m["id"]
            count, km, relation = EXPECTED[key]
            self.assertEqual((m["stations"], m["osmRelations"]), (count, [relation]))
            self.assertEqual(len(m["againstReal"]), 1)
            real = m["againstReal"][0]
            stations = self.refs[key]["stations"]
            self.assertEqual((real["from"], real["to"]), (stations[0]["ja"], stations[-1]["ja"]))
            self.assertEqual((real["realKm"], real["measuredKm"]), (km, m["km"]))
            self.assertLess(abs(m["km"] - km) / km, 0.015, key)
            tunnel, viaduct, ground = m["tunnelKm"], m["viaductKm"], m["groundKm"]
            self.assertGreaterEqual(min(tunnel, viaduct, ground), 0)
            self.assertAlmostEqual(tunnel + viaduct + ground, m["km"], delta=0.02)
            if m["id"] == "T":
                self.assertGreater(tunnel, 27)
                self.assertGreater(ground, 0.2)
            elif m["id"] == "NB":
                self.assertGreater(min(tunnel, viaduct, ground), 2)
            else:
                self.assertGreater(min(viaduct, ground), 9)

    def test_railcl_coverage_and_exceptions(self):
        report = self.sources["gsi"]["lines"]
        self.assertEqual([r["lineKey"].replace("|", ":") for r in report], list(EXPECTED))
        for r in report:
            lid = r["lineKey"].split("|")[1]
            match = r["match"]
            self.assertTrue(r["applied"])
            self.assertEqual(match["gap_jumps"], 0)
            self.assertEqual(match["total_probes"], match["matched_probes"] + match["fallback_probes"])
            self.assertGreaterEqual(match["matched_probes"], {"NB": 5, "HKKB": 476, "HKTB": 140, "T": 409}[lid])
            self.assertLess(r["offlineTiles"]["missing"], r["offlineTiles"]["requested"])
            self.assertLessEqual(r["offlineTiles"]["missing"], r["limits"]["maxMissingTiles"])
            self.assertLessEqual(match["fallback_probes"], r["limits"]["maxFallback"])
            self.assertLess(r["after"]["max_turn_deg"], {"T": 30, "HKKB": 17}.get(lid, 15))
            shape = [(x, y) for y, x in self.tracks[r["lineKey"].replace("|", ":")]["shape"]]
            worst = max(kg.turn(kg.bearing(a, b), kg.bearing(b, c))
                        for a, b, c in zip(shape, shape[1:], shape[2:]))
            self.assertAlmostEqual(worst, r["after"]["max_turn_deg"], delta=0.15)
            cached = r["cachedAfter"]
            self.assertGreater(cached["samples"], 0)
            self.assertLess(cached["p95_m"], 0.5)
            self.assertLessEqual(cached["overLimit"], 79 if lid == "T" else 0)
            self.assertLess(cached["max_m"], 392 if lid == "T" else 2)
            if match["fallback_probes"] or r["after"]["max_turn_deg"] >= 15:
                self.assertTrue(r["allowance"])

    def test_separate_stations(self):
        for a, b, expected in (
            ("osakametro:T|T20", "osakametro:M|M16", 374),
            ("hankyu:HKTB|HK-56", "jrwest:G|JR-G56", 202),
            ("hankyu:HKKB|HK-02", "osakametro:M|M15", 483),
            ("hankyu:HKKB|HK-06", "jrwest:G|JR-G50", 822),
        ):
            left, right = self.contract[a], self.contract[b]
            pair = {left["canonicalKey"], right["canonicalKey"]}
            self.assertEqual(len(pair), 2)
            self.assertTrue(any(pair.issubset(group) for group in self.spec["separate"]))
            self.assertAlmostEqual(kg.metres(point(left), point(right)), expected, delta=2)
            self.assertAlmostEqual(kg.metres(point(self.stops[a]), point(right)), expected, delta=15)

    def test_shared_platforms(self):
        for key, limit, size in (("hankyu|大阪梅田", 100, 3), ("hankyu|十三", 55, 3),
                                 ("osakametro|江坂", 15, 2), ("osakametro|天王寺", 280, 2),
                                 ("hankyu|中津", 25, 2)):
            members = self.spec["shared"][key]
            self.assertEqual(len(set(members)), size)
            self.assertEqual({k for k, v in self.contract.items() if v["canonicalKey"] == key}, set(members))
            platforms = [point(self.stops.get(k, self.contract[k])) for k in members]
            for a, b in combinations(platforms, 2):
                self.assertLess(kg.metres(a, b), limit, key)
        # M11 is the same through platform, down to the rounded GSI vertex
        # of the existing M line. The other joins have separate platforms.
        self.assertEqual(point(self.stops["kitaosaka:NB|M11"]), (135.497101, 34.758867))


if __name__ == "__main__":
    unittest.main()
