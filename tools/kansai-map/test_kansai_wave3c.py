"""Offline contracts for the Osaka Metro Yotsubashi Line (1460). Standard
library only, except one survey replay that needs pyosmium and is skipped
without it."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_kansai_wave3c as wave  # noqa: E402
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

ROOT = wave.STAGED / "osakametro"

# Independent table: code, station key, Japanese, reading, English.
OFFICIAL = """
Y11 西梅田 西梅田 にしうめだ Nishi-Umeda
Y12 肥後橋 肥後橋 ひごばし Higobashi
Y13 本町 本町 ほんまち Hommachi
Y14 四橋 四ツ橋 よつばし Yotsubashi
Y15 難波 なんば なんば Namba
Y16 大國町 大国町 だいこくちょう Daikokucho
Y17 花園町 花園町 はなぞのちょう Hanazonocho
Y18 岸里 岸里 きしのさと Kishinosato
Y19 玉出 玉出 たまで Tamade
Y20 北加賀屋 北加賀屋 きたかがや Kitakagaya
Y21 住之江公園 住之江公園 すみのえこうえん Suminoekoen
""".strip().splitlines()


class Yotsubashi(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = wave.specification()
        cls.sources = kc.load(wave.SOURCES)
        cls.line, = kc.load("osakametro.json", ROOT)["lines"]
        cls.features = kc.load("track_stations.geojson", ROOT)["features"]
        cls.points = {f["properties"]["code"]: f["geometry"]["coordinates"] for f in cls.features}
        cls.shape = [[x, y] for y, x in cls.line["shape"]]
        cls.depot = cls.sources["depots"]["midorigi"]

    def test_isolated_five_file_contract(self):
        self.assertEqual({p.name for p in ROOT.iterdir()},
                         {"osakametro.json", "station_names.json", "rail_structures.json",
                          "track_lines.geojson", "track_stations.geojson"})
        self.assertEqual({p.name for p in wave.STAGED.iterdir()}, {"osakametro"})
        self.assertEqual(self.sources["files"], kc.staged_files(wave.STAGED))
        self.assertEqual(self.sources["sha256"],
                         {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in ROOT.iterdir()})
        self.assertFalse(any(p.startswith("wave3c/") for p in kc.staged_files()))
        self.assertEqual(kc.check_staged(self.spec, kc.load("kansai_region.json"), wave.STAGED), [])
        self.assertEqual((self.sources["decision"], self.spec["decision"]), (1460, 1460))
        self.assertEqual([line["key"] for line in self.spec["lines"]], ["osakametro:Y"])
        self.assertEqual(self.line["id"], "Y")
        self.assertEqual(len(kc.load("track_lines.geojson", ROOT)["features"]), 1)
        self.assertTrue(self.line["headway_estimated"])
        self.assertEqual((self.line["gaugeMm"], self.line["maxSpeedKmh"], self.line["loadingGauge"],
                          self.line["electrification"]), (1435, 70, "metro", "DC 750 V third rail"))
        self.assertFalse(self.line["singleTrack"])
        for station in self.line["stations"]:
            self.assertEqual(set(station), {"name", "lon", "lat", "d"})

    def test_matches_the_wave3_contract(self):
        canonical = wave.check_contract(self.spec)
        contract, = [l for l in kc.load("kansai_wave3_spec.json")["lines"] if l["id"] == "osakametro:Y"]
        self.assertEqual(contract["wave"], "3C")
        self.assertEqual(len(contract["stations"]), 11)
        names = kc.load("station_names.json", ROOT)["systems"]["osakametro"]
        self.assertEqual((len(names), len(self.features)), (11, 11))
        for f, row, s in zip(self.features, OFFICIAL, contract["stations"]):
            code, key, ja, kana, en = row.split(" ", 4)
            p = f["properties"]
            with self.subTest(code=code):
                self.assertEqual((s["code"], s["stationKey"], s["ja"], s["kana"], s["en"]), (code, key, ja, kana, en))
                self.assertEqual((p["sys"], p["lineId"], p["lineKey"]), ("osakametro", "Y", "osakametro|Y"))
                self.assertEqual((p["code"], p["name"], p["stationKey"], p["kana"]), (code, key, key, kana))
                self.assertEqual(p["canonicalKey"], canonical[code])
                self.assertEqual(p["canonicalKey"], s["canonicalKey"])
                self.assertEqual(names[key], {"ja": ja, "en": en})
                self.assertEqual(p["structure"], "tunnel")
        levels = {f["properties"]["code"]: f["properties"].get("trackLevel") for f in self.features}
        self.assertEqual({c: v for c, v in levels.items() if v},
                         {"Y11": ["underground", 0], "Y13": ["underground", 1], "Y15": ["underground", 0]})

    def test_station_positions_and_distances(self):
        m, = kc.measured(self.spec, wave.STAGED)
        record, = self.sources["lines"]
        self.assertEqual(m, {k: record[k] for k in m})
        self.assertEqual((m["againstReal"][0]["realKm"], m["stations"]), (11.4, 11))
        self.assertEqual(record["errorPct"], round((m["km"] / 11.4 - 1) * 100, 4))
        self.assertLess(abs(record["errorPct"]), 1)
        self.assertEqual(record["osmKm"], m["km"])
        self.assertEqual((m["tunnelKm"], m["viaductKm"], m["groundKm"]), (round(m["km"], 2), 0.0, 0.0))
        self.assertEqual((self.shape[0], self.shape[-1]), (self.points["Y11"], self.points["Y21"]))
        self.assertEqual(set(self.points), set(self.sources["stops"]))
        previous = -1
        for i, station in enumerate(self.line["stations"], 11):
            code = f"Y{i}"
            at = self.points[code]
            self.assertEqual(at, [station["lon"], station["lat"]])
            stop = self.sources["stops"][code]
            self.assertLess(kg.metres(at, stop["at"]), 0.1)
            self.assertAlmostEqual(kg.metres(stop["at"], stop["n02Middle"]), stop["n02OffsetM"], delta=0.01)
            self.assertLess(stop["n02OffsetM"], 40)
            self.assertAlmostEqual(kg.metres(stop["at"], stop["northboundAt"]), stop["betweenTracksM"], delta=0.01)
            self.assertTrue(3 < stop["betweenTracksM"] < 7, code)
            self.assertGreater(station["d"], previous)
            self.assertAlmostEqual(kg.project(self.shape, at)["along"], 1000 * station["d"], delta=0.5)
            previous = station["d"]

    def test_one_tunnel_from_end_to_end(self):
        structures = kc.load("rail_structures.json", ROOT)["structures"]
        self.assertEqual({s["kind"] for s in structures}, {"tunnel"})
        pieces = [s["points"] for s in structures]
        self.assertEqual((pieces[0][0], pieces[-1][-1]), (self.points["Y11"], self.points["Y21"]))
        for a, b in zip(pieces, pieces[1:]):
            self.assertEqual(a[-1], b[0])
        for code, at in self.points.items():
            self.assertLess(min(kg.project(piece, at)["offset"] for piece in pieces), 1, code)

    def test_shared_stations_and_measured_interchanges(self):
        shared = kc.load("kansai_wave3_spec.json")["shared"]
        keys = {f["properties"]["code"]: f["properties"]["canonicalKey"] for f in self.features}
        for key, code in (("osakametro|本町", "Y13"), ("osakametro|難波", "Y15"), ("osakametro|大國町", "Y16")):
            self.assertIn("osakametro:Y|" + code, shared[key])
            self.assertEqual(keys[code], key)
        self.assertEqual(keys["Y11"], "osakametro|西梅田")
        expected = {("Y11", "M16"): 470, ("Y11", "T20"): 398, ("Y13", "M18"): 353, ("Y13", "C16"): 183,
                    ("Y14", "M19"): 331, ("Y15", "M20"): 243, ("Y16", "M21"): 3}
        rows = self.sources["interchanges"]
        self.assertEqual({(r["code"], r["other"]) for r in rows}, set(expected))
        for r in rows:
            old = kc.load("track_stations.geojson", Path(kc.STAGED).parent / r["staged"])
            station, = [f for f in old["features"] if f["properties"]["code"] == r["other"]]
            self.assertEqual((station["geometry"]["coordinates"], station["properties"]["name"]), (r["otherAt"], r["name"]))
            distance = kg.metres(self.points[r["code"]], r["otherAt"])
            self.assertAlmostEqual(distance, r["stagedM"], delta=0.01)
            self.assertAlmostEqual(distance, expected[r["code"], r["other"]], delta=1)
            self.assertLess(abs(r["n02M"] - r["stagedM"]), 40)

    def test_gsi_measured_but_kept_on_osm(self):
        gsi = self.sources["gsi"]
        self.assertEqual((gsi["rtcode"], gsi["allowances"], gsi["maxM"], gsi["maxTurnDeg"]), ("地下鉄", {}, 2.0, 15.0))
        entry, = gsi["lines"]
        self.assertEqual(entry["lineKey"], "osakametro|Y")
        self.assertEqual(entry["offlineTiles"], {"requested": 26, "cached": 26, "missing": 0, "withSubway": 25})
        self.assertFalse(entry["applied"])
        self.assertEqual(entry["left"], ["Y: moved, it would turn 28° at one point"])
        match = entry["match"]
        self.assertEqual((match["gap_jumps"], match["fallback_probes"]), (0, 0))
        self.assertEqual(match["total_probes"], match["matched_probes"])
        self.assertLess(entry["after"]["max_m"], 2)
        self.assertGreaterEqual(entry["after"]["max_turn_deg"], 15)
        self.assertGreaterEqual(entry["before"]["max_turn_deg"], 15)
        before, after = entry["cachedBefore"], entry["cachedAfter"]
        self.assertEqual(before["samples"], before["totalSamples"])
        self.assertTrue(0 < after["p95_m"] <= after["max_m"] < 2 < before["max_m"])
        # The OSM line's own sharpest corner is where the depot lead leaves.
        turns = [(kg.turn(kg.bearing(a, b), kg.bearing(b, c)), b)
                 for a, b, c in zip(self.shape, self.shape[1:], self.shape[2:])]
        worst, corner = max(turns)
        self.assertAlmostEqual(worst, entry["before"]["max_turn_deg"], delta=0.1)
        self.assertLess(kg.metres(corner, self.depot["lead"]["junctionAt"]), 5)

    def test_midorigi_parcel_and_lead_beyond_kitakagaya(self):
        d = self.depot
        self.assertEqual((d["landuseWay"], d["wikidata"], d["station"]), (247150064, "Q85883200", "Y20"))
        land = d["landuse"]
        measured = wave.polygon(land["ring"])
        self.assertEqual((land["centroid"], land["areaM2"]), (measured["centroid"], measured["areaM2"]))
        self.assertAlmostEqual(land["areaM2"], 104917, delta=1)
        self.assertAlmostEqual(kg.metres(land["centroid"], self.points["Y20"]), land["fromY20M"], delta=0.01)
        self.assertAlmostEqual(kg.metres(land["centroid"], self.points["Y21"]), land["fromY21M"], delta=0.01)
        lead = d["lead"]
        self.assertEqual((lead["way"], lead["junctionNode"], lead["mainWay"]), (891438389, 8005451560, 858782655))
        self.assertEqual((lead["tunnel"], lead["layer"], lead["service"]), ("yes", "-1", None))
        self.assertAlmostEqual(kg.length(lead["points"]), lead["lengthM"], delta=0.01)
        self.assertIn(lead["junctionAt"], (lead["points"][0], lead["points"][-1]))
        self.assertIn(lead["portalAt"], (lead["points"][0], lead["points"][-1]))
        self.assertNotEqual(lead["junctionAt"], lead["portalAt"])
        self.assertTrue(wave.inside(land["ring"], lead["portalAt"]))
        self.assertFalse(wave.inside(land["ring"], lead["junctionAt"]))
        self.assertFalse(wave.inside(land["ring"], self.points["Y20"]))
        y20 = 1000 * self.line["stations"][9]["d"]
        along = kg.project(self.shape, lead["junctionAt"])
        self.assertLess(along["offset"], 10)
        self.assertAlmostEqual(along["along"] - y20, lead["beyondY20M"], delta=1)
        self.assertTrue(250 < lead["beyondY20M"] < 350)
        self.assertLess(along["along"], 1000 * self.line["stations"][10]["d"])

    def test_yard_tracks_and_tail_tracks(self):
        d = self.depot
        tracks = d["yardTracks"]
        summary = d["yardSummary"]
        self.assertEqual(len({t["way"] for t in tracks}), summary["ways"])
        self.assertEqual(summary["ways"], 48)
        self.assertEqual(summary["sidingWays"], sum(t["service"] == "yard" for t in tracks))
        self.assertAlmostEqual(sum(t["lengthM"] for t in tracks), summary["lengthM"], delta=0.05)
        for t in tracks:
            self.assertAlmostEqual(kg.length(t["points"]), t["lengthM"], delta=0.01)
            self.assertEqual(t["insideParcel"], sum(wave.inside(d["landuse"]["ring"], p) for p in t["points"]))
        self.assertEqual(summary["waysInsideParcel"], sum(t["insideParcel"] == len(t["points"]) for t in tracks))
        tails = self.sources["depots"]["suminoekoenTails"]
        self.assertEqual([t["way"] for t in tails], [858782645, 858782646])
        for t in tails:
            self.assertAlmostEqual(t["lengthM"], 87.2, delta=0.1)
            self.assertLess(t["fromY21M"], 5)
            self.assertEqual(t["insideParcel"], 0)

    @unittest.skipUnless(__import__("importlib").util.find_spec("osmium"), "needs pyosmium")
    def test_survey_replays_on_recorded_geometry(self):
        """Write the recorded ways as OSM XML and run the survey again."""
        d = self.depot
        ids = {}

        def node(at, fixed=None):
            key = tuple(at)
            if key not in ids:
                ids[key] = fixed or 9000000000 + len(ids)
            return ids[key]

        lead = d["lead"]
        tails = self.sources["depots"]["suminoekoenTails"]
        node(lead["junctionAt"], lead["junctionNode"])
        node(lead["portalAt"], lead["portalNode"])
        for t in tails:
            node(t["junctionAt"], t["junctionNode"])
        ways = [(d["landuseWay"], d["landuse"]["ring"], {"landuse": "railway", "name": d["name"],
                                                         "wikidata": d["wikidata"]})]
        for t in [lead, *d["yardTracks"], *tails]:
            tags = {"railway": "subway"}
            tags.update({k: t[k] for k in ("service", "layer", "tunnel") if t[k] is not None})
            ways.append((t["way"], t["points"], tags))
        for _, points, _ in ways:
            for p in points:
                node(p)
        lines = ["<?xml version='1.0' encoding='UTF-8'?>", "<osm version='0.6'>"]
        lines += [f"<node id='{n}' version='1' lon='{x!r}' lat='{y!r}'/>" for (x, y), n in sorted(ids.items(), key=lambda i: i[1])]
        for way, points, tags in ways:
            lines.append(f"<way id='{way}' version='1'>")
            lines += [f"<nd ref='{ids[tuple(p)]}'/>" for p in points]
            lines += [f"<tag k='{k}' v='{v}'/>" for k, v in tags.items()]
            lines.append("</way>")
        lines.append("</osm>")
        main = {}
        for t in [lead, *tails]:
            main.setdefault(t["mainWay"], []).append(t["junctionAt"])
        parts = type("Parts", (), {})()
        parts.ways = {w: {"nodes": [(ids[tuple(p)], *p) for p in points]} for w, points in main.items()}
        parts.relations = {8028854: {"members": [("w", w, "") for w in main]}, 444899: {"members": []}}
        section, = [s for _, s in kc.sections(self.spec)]
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "midorigi.osm"
            path.write_text("\n".join(lines), encoding="utf-8")
            again = wave.depot_survey(str(path), parts, section, self.points, self.shape)
        self.assertEqual(again, self.sources["depots"])


if __name__ == "__main__":
    unittest.main()
