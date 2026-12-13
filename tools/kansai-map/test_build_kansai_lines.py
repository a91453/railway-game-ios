#!/usr/bin/env python3
"""`build_kansai_lines.py` on a railway small enough to read: four ways,
a siding, a tunnel and a ring, with no extract and nothing fetched.

The builder reads OpenStreetMap extracts with pyosmium, so these tests
are skipped where it is not installed (`pip install osmium`); the tests
of what it wrote (`test_kansai_staged.py`) need nothing.

    python3 -B -m unittest discover -s tools/kansai-map
"""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    import build_kansai_lines as bk
except ImportError:  # pyosmium is not installed
    bk = None
import kansai_geometry as kg  # noqa: E402

# A line west to east along 35°N, a node every 0.01° (some 911 m):
#
#   1 - 2 - 3 - 4 - 5 - 6        way 10 (1-3), way 11 (3-4, a tunnel),
#           |                    way 12 (4-6, a bridge)
#           7 (a siding, 13)
LAT = 35.0


def node(n, lon=None, lat=LAT):
    return (n, 135.0 + 0.01 * (n - 1) if lon is None else lon, lat)


def ways():
    return {
        10: {"tags": {"railway": "rail"}, "nodes": [node(1), node(2), node(3)]},
        11: {"tags": {"railway": "rail", "tunnel": "yes", "maxspeed": "285"}, "nodes": [node(3), node(4)]},
        12: {"tags": {"railway": "rail", "bridge": "viaduct"}, "nodes": [node(4), node(5), node(6)]},
        13: {"tags": {"railway": "rail", "service": "siding"}, "nodes": [node(3), node(7, 135.02, 34.99)]},
    }


class Parts:
    def __init__(self, relations, nodes=None):
        self.ways, self.relations, self.nodes = ways(), relations, nodes or {}


@unittest.skipIf(bk is None, "pyosmium is not installed")
class BuildKansaiLinesTests(unittest.TestCase):
    def test_tunnels_and_bridges_by_their_tags(self):
        self.assertEqual(bk.kind_of({"tunnel": "yes"}), "tunnel")
        self.assertEqual(bk.kind_of({"bridge": "viaduct"}), "bridge")
        self.assertEqual(bk.kind_of({"tunnel": "yes", "bridge": "yes"}), "tunnel")
        self.assertIsNone(bk.kind_of({"tunnel": "no", "bridge": "no"}))
        self.assertIsNone(bk.kind_of({"tunnel": "building_passage"}))
        self.assertIsNone(bk.kind_of({"railway": "rail"}))

    def test_a_lines_own_relation_drops_sidings_and_platforms(self):
        members = [("w", 10, ""), ("w", 11, ""), ("w", 12, ""), ("w", 13, ""), ("w", 12, "platform"), ("w", 99, ""), ("n", 3, "stop")]
        parts = Parts({1: {"members": members}})
        own = bk.section_ways({"osm": {"relations": [1], "kind": "infrastructure"}}, parts)
        self.assertEqual(sorted(own), [10, 11, 12])
        # A train's relation holds only the track it runs on, sidings too.
        train = bk.section_ways({"osm": {"relations": [1], "kind": "route"}}, parts)
        self.assertEqual(sorted(train), [10, 11, 12, 13])
        only_platform = Parts({1: {"members": [("w", 12, "platform")]}})
        self.assertEqual(bk.section_ways({"osm": {"relations": [1], "kind": "route"}}, only_platform), {})

    def test_only_a_listed_crossover_can_link_main_tracks(self):
        parts = Parts({1: {"members": [("w", ref, "") for ref in (10, 11, 12, 13)]}})
        for ref in (11, 12):
            parts.ways[ref]["tags"]["service"] = "crossover"
        osm = {"relations": [1], "kind": "infrastructure"}
        self.assertEqual(sorted(bk.section_ways({"osm": osm}, parts)), [10])
        osm["crossovers"] = [11, 13]  # 13 is still a siding.
        self.assertEqual(sorted(bk.section_ways({"osm": osm}, parts)), [10, 11])

    def test_selective_build_rejects_unknown_or_portal_systems_before_reading(self):
        for system, message in (("unknown", "Unknown systems"), ("sanyoshinkansen", "portal")):
            with self.assertRaisesRegex(SystemExit, message):
                bk.main("unused.geojson", "unused.pbf", only=[system])

    def test_stop_node_must_be_on_the_route_and_near_the_platform(self):
        parts = Parts({1: {"members": [("w", 10, "")]}})
        parts.named = []
        n02 = {("Co", "L"): {"East": [(135.02, LAT)], "West": [(135.0, LAT)]}}
        section = {"system": "co", "lineID": "L", "operator": "Co", "n02Lines": ["L"],
                   "osm": {"kind": "route", "relations": [1]},
                   "stations": [["W", "West", "West", "西", "West"], ["E", "East", "East", "東", "East"]]}
        for ref in (99, 2):
            section["osm"]["stopNodes"] = {"West": ref}
            with self.assertRaisesRegex(SystemExit, "not on the track near"):
                bk.build_section({}, section, parts, n02, [], {}, [])

    def test_a_station_is_put_on_a_node_near_it(self):
        graph = bk.Graph({ref: way for ref, way in ways().items() if ref != 13})
        nearest, nodes = graph.near([(135.0101, LAT)])
        self.assertLess(nearest, 15)
        self.assertEqual(nodes, [2])
        # Farther than a station may lie from its track: none.
        nearest, nodes = graph.near([(135.0101, LAT + 0.01)])
        self.assertGreater(nearest, bk.SNAP)
        self.assertEqual(nodes, [])

    def test_a_portal_becomes_a_node_on_the_track(self):
        graph = bk.Graph({ref: way for ref, way in ways().items() if ref != 13})
        portal = (135.0275, LAT + 0.00005)
        name, offset, way = graph.add_point(portal, 30.0)
        self.assertLess(name, 0)
        self.assertEqual(way, 11)
        self.assertAlmostEqual(offset, 5.56, delta=0.1)
        self.assertAlmostEqual(graph.at[name][0], 135.0275, places=6)
        self.assertAlmostEqual(graph.at[name][1], LAT, places=6)
        # The node joins the two ends of its piece of track.
        self.assertEqual(sorted(other for other, _ in graph.graph[name]), [3, 4])
        self.assertIsNone(graph.add_point((135.0275, LAT + 0.01), 30.0))

    def test_the_line_through_its_stations_and_its_structures(self):
        graph = bk.Graph(ways())
        length, stops = bk.walk(graph, [[1], [3], [6]], False)
        self.assertEqual(stops, [1, 3, 6])
        self.assertAlmostEqual(length, kg.metres((135.0, LAT), (135.05, LAT)), delta=0.5)
        shape, vertices, runs = bk.trace(graph, stops)
        self.assertEqual(shape[0], (135.0, LAT))
        self.assertEqual(shape[-1], (135.05, LAT))
        self.assertEqual(vertices[0], 0)
        self.assertEqual(vertices[-1], len(shape) - 1)
        self.assertEqual([run[0] for run in runs], [10, 11, 12])
        found = bk.structures_of(runs, graph, "sys", "L", {2})
        self.assertEqual([(s["way"], s["kind"], s["line"], s["system"]) for s in found],
                         [(11, "tunnel", "L", "sys"), (12, "bridge", "L", "sys")])
        self.assertEqual(found[0]["points"], [[135.02, LAT], [135.03, LAT]])
        # Neither lies between the first two stations.
        self.assertEqual(bk.structures_of(runs, graph, "sys", "L", {1}), [])

    def test_of_a_stations_nodes_the_one_that_makes_the_line_shortest(self):
        graph = bk.Graph(ways())
        # The middle station may stand on the main line or on the siding.
        length, stops = bk.walk(graph, [[1], [4, 7], [6]], False)
        self.assertEqual(stops, [1, 4, 6])
        self.assertIsNone(bk.walk(graph, [[1], [99]], False))

    def test_a_ring_comes_back_to_where_it_began(self):
        # A square of four ways, a station at each corner.
        corners = {1: (135.0, 35.0), 2: (135.01, 35.0), 3: (135.01, 35.01), 4: (135.0, 35.01)}
        square = {n: {"tags": {"railway": "rail"}, "nodes": [(n, *corners[n]), (n % 4 + 1, *corners[n % 4 + 1])]} for n in corners}
        graph = bk.Graph(square)
        length, stops = bk.walk(graph, [[1], [2], [3], [4]], True)
        self.assertEqual(stops, [1, 2, 3, 4, 1])
        round_it = sum(kg.metres(corners[n], corners[n % 4 + 1]) for n in corners)
        self.assertAlmostEqual(length, round_it, delta=0.5)
        shape, vertices, _ = bk.trace(graph, stops)
        self.assertEqual(shape[0], shape[-1])
        self.assertEqual(len(vertices), 5)

    def test_a_tunnel_of_several_ways_is_one_tunnel(self):
        made = ways()
        made[12]["tags"] = {"railway": "rail", "tunnel": "yes"}
        graph = bk.Graph(made)
        whole = kg.metres((135.02, LAT), (135.05, LAT))
        self.assertAlmostEqual(bk.tunnel_length(graph, 11), whole, delta=0.5)
        self.assertAlmostEqual(bk.tunnel_length(graph, 12), whole, delta=0.5)
        # As it is drawn above, the tunnel is the one way.
        self.assertAlmostEqual(bk.tunnel_length(bk.Graph(ways()), 11), whole / 3, delta=0.5)

    def test_n02s_stations_by_operator_and_line(self):
        features = [
            {"properties": {"N02_003": "御堂筋線", "N02_004": "大阪市高速電気軌道", "N02_005": "梅田"},
             "geometry": {"coordinates": [[135.0, 34.70], [135.0, 34.702]]}},
            {"properties": {"N02_003": "御堂筋線", "N02_004": "大阪市高速電気軌道", "N02_005": "梅田"},
             "geometry": {"coordinates": [[135.001, 34.70], [135.001, 34.702]]}},
            {"properties": {"N02_003": "京都線", "N02_004": "阪急電鉄", "N02_005": "大阪梅田"},
             "geometry": {"coordinates": [[135.0, 34.705], [135.002, 34.705]]}},
        ]
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "stations.geojson")
            with open(path, "w", encoding="utf-8") as f:
                json.dump({"features": features}, f, ensure_ascii=False)
            found = bk.n02_middles(path)
        middles = found[("大阪市高速電気軌道", "御堂筋線")]["梅田"]
        self.assertEqual(len(middles), 2)
        self.assertAlmostEqual(middles[0][1], 34.701, places=6)
        self.assertAlmostEqual(found[("阪急電鉄", "京都線")]["大阪梅田"][0][0], 135.001, places=6)
        self.assertNotIn("梅田", found[("阪急電鉄", "京都線")])

    def test_which_stations_each_kind_of_train_calls_at(self):
        def station(code, name, lon):
            return {"code": code, "n02": name, "name": name, "lon": lon, "lat": LAT}

        west = {"stations": [station("W1", "甲", 135.00), station("W2", "乙", 135.02)]}
        east = {"stations": [station("E1", "乙", 135.0201), station("E2", "丙", 135.04), station("E3", "丁", 135.06)]}
        line = {"key": "test", "service": {"tiers": [
            {"ja": "各停", "en": "Local", "stops": "all"},
            {"ja": "区間", "en": "Short", "stops": "all", "between": ["乙", "丙"]},
            {"ja": "快速", "en": "Rapid", "stops": ["丁", "甲", "乙"]},
            {"ja": "通過", "en": "Passing", "passes": ["丙"]},
            {"ja": "特急", "en": "Express", "osmRelations": [5]},
            {"ja": "確認", "en": "Checked", "stops": ["甲", "丁"], "osmRelations": [5]},
        ]}}
        # The express's stops in OpenStreetMap: at 甲 and 丁, and one far
        # from every station, which is no call.
        parts = Parts({5: {"members": [("n", 1, "stop"), ("n", 2, "stop"), ("n", 3, "stop"), ("w", 10, ""), ("n", 404, "stop")]}},
                      nodes={1: (135.0005, LAT), 2: (135.0605, LAT), 3: (135.03, LAT)})
        tiers = {tier["ja"]: tier for tier in bk.calls_of(line, [west, east], parts)}
        # A station two sections share is one call, under the first's code.
        self.assertEqual(tiers["各停"]["calls"], ["W1", "W2", "E2", "E3"])
        self.assertEqual(tiers["区間"]["calls"], ["W2", "E2"])
        self.assertEqual(tiers["快速"]["calls"], ["W1", "W2", "E3"])
        self.assertEqual(tiers["通過"]["calls"], ["W1", "W2", "E3"])
        self.assertEqual(tiers["特急"]["calls"], ["W1", "E3"])
        self.assertIn("relation 5", tiers["特急"]["source"])
        self.assertEqual(tiers["確認"]["calls"], ["W1", "E3"])
        # A list OpenStreetMap does not bear out stops the build.
        line["service"]["tiers"] = [{"ja": "違う", "en": "Other", "stops": ["甲", "乙"], "osmRelations": [5]}]
        with self.assertRaises(SystemExit):
            bk.calls_of(line, [west, east], parts)


if __name__ == "__main__":
    unittest.main()
