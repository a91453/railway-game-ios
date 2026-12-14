#!/usr/bin/env python3
"""Offline tests of `build_hk_footbridges.py` (Phase B4) and
`build_hk_slopes.py` (Phase B5), decision 1459: synthetic GeoJSON on the
HK1980 Grid and in WGS 84, no network, standard library only.

    python3 -B -m unittest discover -s tools/hk-map -v
"""
import copy
import importlib.util
import json
import math
import os
import random
import subprocess
import sys
import tempfile
import types
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_hk_footbridges as fb  # noqa: E402
import build_hk_road_levels as road_levels  # noqa: E402
import build_hk_slopes as sl  # noqa: E402

HK1980 = {'type': 'name', 'properties': {'name': 'EPSG:2326'}}
WGS84 = {'type': 'name', 'properties': {'name': 'urn:ogc:def:crs:OGC:1.3:CRS84'}}


def read_bytes(path):
    with open(path, 'rb') as f:
        return f.read()


def read_json(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def line(props, *points):
    return {'type': 'Feature', 'properties': props, 'geometry': {'type': 'LineString', 'coordinates': [list(p) for p in points]}}


def ped(kind, *points, location=1, weather=2, **extra):
    props = {'OBJECTID': extra.pop('oid', 0), 'FeatureType': kind, 'Location': location, 'WeatherProof': weather,
             'Enabled': 1, 'FloorID': None}
    props.update(extra)
    return line(props, *points)


def crossing(e, n, z=4.0):
    return ped(30, (e - 5, n, z), (e + 5, n, z))


# Exchange Square (inside `checks`' box), ground at 4.0 m PD.
E0, N0 = 834_200.0, 816_150.0


def network():
    features = [crossing(E0 + dx, N0 + dn) for dx in (0, 40, 80, 120) for dn in (-30, 30)]
    features += [
        # A covered footbridge of two lines; the middle vertex of the first
        # lies on its line in plan and is simplified away.
        ped(2, (E0 + 20, N0, 11.0), (E0 + 40, N0, 11.2), (E0 + 60, N0, 11.0), weather=1, oid=11,
            AliasNameEN='Exchange Square Footbridge', AliasNameTC='交易廣場天橋'),
        ped(2, (E0 + 60, N0, 11.0), (E0 + 80, N0, 11.1), weather=1, oid=12,
            AliasNameEN='Exchange Square Footbridge', AliasNameTC='交易廣場天橋'),
        # An elevated outdoor walkway joined to it, and one joined to that.
        ped(1, (E0 + 80, N0, 11.1), (E0 + 80, N0 + 20, 11.0), oid=13, AliasNameEN='Harbour View Street'),
        ped(1, (E0 + 80, N0 + 20, 11.0), (E0 + 100, N0 + 20, 11.0), oid=14),
        # A footway at street level that touches nothing elevated.
        ped(1, (E0 + 20, N0 - 30, 4.0), (E0 + 60, N0 - 30, 4.1), oid=15),
        # Stairs from the deck to the street, and a lift.
        ped(12, (E0 + 20, N0, 11.0), (E0 + 20, N0 - 20, 4.0), oid=16),
        ped(10, (E0 + 100, N0 + 20, 11.0), (E0 + 100, N0 + 20.2, 4.2), oid=17),
        # Stairs that end in a building, well over the street.
        ped(12, (E0 + 60, N0, 11.0), (E0 + 60, N0 + 8, 15.0), oid=18),
        # An enclosed, indoor link between two buildings (no floor).
        ped(2, (E0 + 120, N0 + 150, 12.0), (E0 + 150, N0 + 150, 12.0), location=2, oid=19,
            AliasNameEN='Link Bridge', AliasNameTC='連接橋'),
        # Not read: on a floor, disabled, an uncertain estimated level.
        ped(2, (E0, N0 + 100, 12.0), (E0 + 30, N0 + 100, 12.0), oid=20, FloorID=250000019),
        ped(2, (E0, N0 + 110, 12.0), (E0 + 30, N0 + 110, 12.0), oid=21, Enabled=2),
        ped(2, (E0, N0 + 120, 12.0), (E0 + 30, N0 + 120, 12.0), oid=22, LevelSource=10, PositionCertainty=0),
        # Too short, and too low over the street.
        ped(2, (E0 + 200, N0, 11.0), (E0 + 208, N0, 11.0), oid=23),
        ped(2, (E0 + 100, N0 - 40, 6.0), (E0 + 125, N0 - 40, 6.0), oid=24),
    ]
    # Tsuen Wan: no ground surveyed near it, so its deck's rise is unknown.
    e, n = fb.hk80_point(22.3712, 114.1180)
    features.append(ped(2, (e, n, 9.0), (e + 30, n, 9.0), oid=25))
    features.append(ped(12, (e, n, 9.0), (e, n - 15, 1.0), oid=26))
    return {'type': 'FeatureCollection', 'crs': HK1980, 'features': features}


def built(document, **options):
    segments, dropped = fb.segments_from(document, fb.crs_of(document), options.pop('bounds', None))
    bridges, landings, stats = fb.build(segments, **options)
    for reason, count in dropped.items():
        stats['dropped'][reason] = stats['dropped'].get(reason, 0) + count
    return bridges, landings, stats


class HK80Tests(unittest.TestCase):
    def test_origin_of_the_grid(self):
        # The grid's origin, taken back by the datum shift, is the false origin.
        lat = math.degrees(road_levels._LAT0) - 5.5 / 3600
        lon = math.degrees(road_levels._LON0) + 8.8 / 3600
        e, n = fb.hk80_point(lat, lon)
        self.assertAlmostEqual(e, road_levels._FE, places=6)
        self.assertAlmostEqual(n, road_levels._FN, places=6)

    def test_exchange_square(self):
        e, n = fb.hk80_point(22.2836, 114.1580)
        self.assertTrue(834_200 <= e <= 834_450 and 816_000 <= n <= 816_250, (e, n))

    def test_same_as_the_road_levels_formula(self):
        # `build_hk_road_levels.hk80` itself, on numpy or (where numpy is
        # not installed) on the few functions of it that it calls.
        shim = None
        if importlib.util.find_spec('numpy') is None:
            shim = types.ModuleType('numpy')
            for name in ('radians', 'sin', 'cos', 'tan', 'sqrt'):
                setattr(shim, name, getattr(math, name))
            sys.modules['numpy'] = shim
        try:
            for lat, lon in ((22.3193, 114.1694), (22.2516, 113.92), (22.5, 114.4), (22.2, 113.85)):
                e, n = road_levels.hk80(lat, lon)
                mine = fb.hk80_point(lat, lon)
                self.assertAlmostEqual(float(e), mine[0], places=4)
                self.assertAlmostEqual(float(n), mine[1], places=4)
        finally:
            if shim is not None:
                del sys.modules['numpy']

    def test_bounds_in_degrees_and_metres(self):
        self.assertEqual(fb.parse_bounds('834000,816000,835000,817000'), (834000.0, 816000.0, 835000.0, 817000.0))
        w, s, e, n = fb.parse_bounds('114.15,22.27,114.17,22.29')
        self.assertTrue(w < e and s < n and 833_000 < w < 835_000)
        with self.assertRaises(ValueError):
            fb.parse_bounds('1,2,3')
        with self.assertRaises(ValueError):
            fb.parse_bounds('835000,816000,834000,817000')


class FootbridgeTests(unittest.TestCase):
    def setUp(self):
        self.bridges, self.landings, self.stats = built(network())

    def bridge(self, name):
        return next(b for b in self.bridges if b['nameEN'] == name)

    def test_bridges_and_categories(self):
        self.assertEqual(len(self.bridges), 3)
        main = self.bridge('Exchange Square Footbridge')
        self.assertEqual(main['nameTC'], '交易廣場天橋')
        self.assertEqual(main['category'], 1)  # covered: most of its length is WeatherProof 1
        self.assertEqual(len(main['lines']), 4)  # two footbridge lines and two elevated walkways
        self.assertAlmostEqual(main['length'], 100.0, places=3)
        self.assertAlmostEqual(main['rise'], 7.0, delta=0.2)
        self.assertEqual(fb.CORRIDORS[main['corridor'] - 1][0], 'central-connaught-road')
        link = self.bridge('Link Bridge')
        self.assertEqual(link['category'], 2)  # enclosed
        tsuen_wan = self.bridge('')
        self.assertIsNone(tsuen_wan['rise'])
        self.assertEqual(fb.CORRIDORS[tsuen_wan['corridor'] - 1][0], 'tsuen-wan')
        self.assertEqual(tsuen_wan['category'], 0)

    def test_walkways_joined_and_ground_footway_not(self):
        self.assertEqual(self.stats['elevatedWalkwayLines'], 2)
        points = [p for b in self.bridges for l in b['lines'] for p in l]
        self.assertNotIn([E0 + 20, N0 - 30, 4.0], points)

    def test_dropped_and_why(self):
        dropped = self.stats['dropped']
        self.assertEqual(dropped['onAFloor'], 1)
        self.assertEqual(dropped['disabled'], 1)
        self.assertEqual(dropped['uncertainLevel'], 1)
        self.assertEqual(dropped['shortBridge'], 1)
        self.assertEqual(dropped['lowBridge'], 1)
        self.assertEqual(dropped['landingNoGround'], 1)
        self.assertEqual(dropped['landingFootOffGround'], 1)

    def test_outdoor_only(self):
        bridges, _, stats = built(network(), outdoor_only=True)
        self.assertEqual(sorted(b['nameEN'] for b in bridges), ['', 'Exchange Square Footbridge'])
        self.assertEqual(stats['dropped']['footbridgeNotOutdoor'], 1)

    def test_landings(self):
        self.assertEqual(len(self.landings), 2)
        stairs = next(m for m in self.landings if m['kind'] == fb.STAIRCASE)
        self.assertEqual((stairs['e'], stairs['n'], stairs['top'], stairs['foot']), (E0 + 20, N0 - 20, 11.0, 4.0))
        self.assertAlmostEqual(stairs['heading'], 0.0)  # foot to top: north
        lift = next(m for m in self.landings if m['kind'] == fb.LIFT)
        self.assertEqual(self.bridges[lift['bridge']]['nameEN'], 'Exchange Square Footbridge')
        self.assertAlmostEqual(lift['heading'], 180.0)

    def test_simplified_and_oriented(self):
        main = self.bridge('Exchange Square Footbridge')
        self.assertIn([[E0 + 20, N0, 11.0], [E0 + 60, N0, 11.0]], main['lines'])
        for l in main['lines']:
            self.assertLessEqual(tuple(l[0]), tuple(l[-1]))
        wiggle = [[0, 0, 0], [5, 0.3, 1], [10, 0, 0], [15, 2, 0], [20, 0, 0]]
        self.assertEqual(fb.simplify(wiggle, 0.5), [[0, 0, 0], [10, 0, 0], [15, 2, 0], [20, 0, 0]])

    def test_order_does_not_matter(self):
        document = network()
        data = fb.write_footbridges(*built(document)[:2])
        shuffled = copy.deepcopy(document)
        random.Random(1459).shuffle(shuffled['features'])
        for feature in shuffled['features'][::2]:
            feature['geometry']['coordinates'].reverse()
        self.assertEqual(fb.write_footbridges(*built(shuffled)[:2]), data)

    def test_round_trip(self):
        data = fb.write_footbridges(self.bridges, self.landings)
        self.assertEqual(data[:4], b'HKFB')
        back = fb.read_footbridges(data)
        self.assertEqual(back['version'], 1)
        self.assertEqual(len(back['bridges']), len(self.bridges))
        for mine, theirs in zip(self.bridges, back['bridges']):
            self.assertEqual((mine['category'], mine['corridor'], mine['nameEN'], mine['nameTC']),
                             (theirs['category'], theirs['corridor'], theirs['nameEN'], theirs['nameTC']))
            self.assertAlmostEqual(mine['length'], theirs['length'], delta=0.05)
            self.assertEqual(theirs['width'], 3.0)
            for a, b in zip([p for l in mine['lines'] for p in l], [p for l in theirs['lines'] for p in l]):
                for x, y in zip(a, b):
                    self.assertAlmostEqual(x, y, delta=0.005)
        for mine, theirs in zip(self.landings, back['landings']):
            self.assertEqual((mine['bridge'], mine['kind']), (theirs['bridge'], theirs['kind']))
            self.assertAlmostEqual(mine['heading'], theirs['heading'], delta=0.05)
        points = [p for b in back['bridges'] for l in b['lines'] for p in l]
        self.assertEqual(back['box'], [min(p[0] for p in points), min(p[1] for p in points),
                                       max(p[0] for p in points), max(p[1] for p in points)])
        with self.assertRaises(ValueError):
            fb.read_footbridges(b'XXXX' + data[4:])
        with self.assertRaises(ValueError):
            fb.read_footbridges(data + b'\0')

    def test_empty(self):
        data = fb.write_footbridges([], [])
        self.assertEqual(len(data), 40)
        self.assertEqual(fb.read_footbridges(data)['bridges'], [])

    def test_long_names_cut_at_a_character(self):
        bridge = dict(self.bridges[0], nameTC='天' * 200)
        back = fb.read_footbridges(fb.write_footbridges([bridge], []))
        self.assertEqual(back['bridges'][0]['nameTC'], '天' * 85)

    def test_bounds(self):
        bridges, _, stats = built(network(), bounds=(E0 - 100, N0 - 100, E0 + 300, N0 + 300))
        self.assertNotIn('tsuen-wan', [fb.CORRIDORS[b['corridor'] - 1][0] for b in bridges if b['corridor']])
        self.assertEqual(stats['dropped']['outsideBounds'], 2)  # Tsuen Wan's bridge and stairs

    def test_wgs84_reads_as_the_grid(self):
        origin = (22.2836, 114.1580)
        points = [(origin[1] + dx * 1e-4, origin[0] + dy * 1e-4, z) for dx, dy, z in
                  ((0, 0, 11.0), (2, 0, 11.0), (2, 1, 11.0))]
        feats = [ped(2, points[0], points[1], weather=1), ped(1, points[1], points[2])]
        feats += [ped(30, (p[0], p[1] - 3e-4, 4.0), (p[0] + 1e-4, p[1] - 3e-4, 4.0)) for p in points]
        wgs = {'type': 'FeatureCollection', 'crs': WGS84, 'features': feats}
        grid = copy.deepcopy(wgs)
        grid['crs'] = HK1980
        for feature in grid['features']:
            feature['geometry']['coordinates'] = [list(fb.hk80_point(c[1], c[0])) + [c[2]]
                                                  for c in feature['geometry']['coordinates']]
        self.assertEqual(fb.crs_of(wgs), '4326')
        a, b = fb.write_footbridges(*built(wgs)[:2]), fb.write_footbridges(*built(grid)[:2])
        self.assertEqual(a, b)
        self.assertEqual(len(fb.read_footbridges(a)['bridges']), 1)
        unnamed = copy.deepcopy(wgs)
        del unnamed['crs']
        self.assertEqual(fb.write_footbridges(*built(unnamed)[:2]), a)  # told by the numbers

    def test_upper_case_fields_and_esri_json(self):
        document = network()
        esri = {'spatialReference': {'wkid': 102140, 'latestWkid': 2326}, 'features': []}
        for feature in document['features']:
            props = {k.upper(): v for k, v in feature['properties'].items()}
            esri['features'].append({'attributes': props, 'geometry': {'paths': [feature['geometry']['coordinates']]}})
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'esri.json')
            with open(path, 'w') as f:
                json.dump(esri, f)
            loaded = fb.load_document(path)
        self.assertEqual(fb.crs_of(loaded), '2326')
        self.assertEqual(fb.write_footbridges(*built(loaded)[:2]), fb.write_footbridges(self.bridges, self.landings))

    def test_hong_kong_checks(self):
        self.assertEqual(fb.checks(self.bridges), [])  # Tsim Sha Tsui 0 < Tsuen Wan 1
        failed = fb.checks([b for b in self.bridges if b['nameEN'] != 'Exchange Square Footbridge'])
        self.assertTrue(any('Exchange Square' in f for f in failed))

    def test_fetch_pages(self):
        asked = []
        pages = [
            {'features': [{'attributes': {'OBJECTID': 5, 'FeatureType': 2, 'Location': 1},
                           'geometry': {'paths': [[[E0, N0, 11], [E0 + 30, N0, 11]]]}}]},
            {'features': []},
        ]

        def opener(url):
            asked.append(url)
            return pages[len(asked) - 1]
        document = fb.fetch(bounds=(E0, N0, E0 + 50, N0 + 50), opener=opener)
        self.assertEqual(len(document['features']), 1)
        self.assertEqual(document['crs']['properties']['name'], 'EPSG:2326')
        self.assertIn('OBJECTID%3E0', asked[0])
        self.assertIn('OBJECTID%3E5', asked[1])
        self.assertIn('returnZ=true', asked[0])
        self.assertIn('esriGeometryEnvelope', asked[0])


def rect(e, n, width, height, angle=0.0):
    c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    corners = [(0, 0), (width, 0), (width, height), (0, height)]
    ring = [(e + x * c - y * s, n + x * s + y * c) for x, y in corners]
    return ring + ring[:1]


def slope(number, ring, holes=(), **fields):
    props = {'OBJECTID': 1, 'SLOPE_NO': number, 'DISTRICT': 'CWD'}
    props.update(fields)
    return {'type': 'Feature', 'properties': props,
            'geometry': {'type': 'Polygon', 'coordinates': [[list(p) for p in ring]] + [[list(p) for p in h] for h in holes]}}


S0, T0 = 833_500.0, 815_500.0   # Mid-Levels


def catalogue():
    wiggly = [(S0 + 300 + x, T0 + 0.2 * (x % 2)) for x in range(0, 31)] + [(S0 + 330, T0 + 15), (S0 + 300, T0 + 15)]
    return {'type': 'FeatureCollection', 'crs': HK1980, 'features': [
        slope('11SW-A/C   1', rect(S0, T0, 20, 10), OVERALL_HT=8, OVERALL_AN=55),
        slope('11SW-A/C   2', rect(S0 + 30, T0, 20, 10), OVERALL_HT=5, OVERALL_AN=30),
        slope('11SW-A/C   3', rect(S0 + 60, T0, 20, 10), OVERALL_HT=None, OVERALL_AN=None, SLOPE2_HT=6, SLOPE1_ANG=40),
        slope('11SW-A/CR  4', rect(S0 + 90, T0, 20, 10), OVERALL_HT=9, OVERALL_AN=50, WALL1_HT=2.0, WALL2_HT=3.5),
        slope('11SW-A/F   5', rect(S0 + 120, T0, 20, 10), OVERALL_HT=7, OVERALL_AN=60),
        slope('11SW-A/FR  6', rect(S0 + 150, T0, 20, 10), OVERALL_HT=6, OVERALL_AN=33, WALL1_HT=1.0),
        slope('11SW-A/R   7', rect(S0 + 180, T0, 30, 2), OVERALL_HT=4, OVERALL_AN=80),
        slope('11SW-A/R   8', rect(S0 + 230, T0, 25, 1.5, angle=30), OVERALL_HT=3, WALL1_HT=3.2, WALL1_ANG=85),
        slope('11SW-A/ND  9', rect(S0, T0 + 50, 20, 10)),
        slope('11SW-A/NS 10', rect(S0 + 30, T0 + 50, 20, 10)),
        slope('11SW-A/C  11', rect(S0 + 60, T0 + 50, 3, 3), OVERALL_HT=5),
        slope('11SW-A/C  12', rect(S0 + 90, T0 + 50, 20, 10)),
        slope('11SW-A/C  13', [(S0 + 120, T0 + 50), (S0 + 130, T0 + 50), (S0 + 140, T0 + 50), (S0 + 120, T0 + 50)],
              OVERALL_HT=5),
        slope('11SW-A/C  14', rect(S0 + 150, T0 + 50, 20, 20), holes=[rect(S0 + 155, T0 + 55, 5, 5)], OVERALL_HT=5,
              OVERALL_AN=40),
        slope('11SW-A/C  15', wiggly + wiggly[:1], OVERALL_HT=5, OVERALL_AN=46),
    ]}


class SlopeTests(unittest.TestCase):
    def setUp(self):
        self.faces, self.walls, self.stats = sl.read(catalogue())

    def face(self, e, n):
        return next(f for f in self.faces if f['rings'][0][0] == (e, n))

    def test_classes(self):
        self.assertEqual(sl.kind_of('10NE-A/C   36'), 'C')
        self.assertEqual(sl.kind_of('10NE-A/CR  36'), 'CR')
        self.assertEqual(sl.kind_of('10NE-A/ND  36'), 'ND')
        self.assertIsNone(sl.kind_of('no slash'))
        self.assertEqual(self.stats['byKind'], {'C': 5, 'CR': 1, 'F': 1, 'FR': 1, 'R': 2})
        self.assertEqual(self.stats['byKindIn'], {'C': 8, 'CR': 1, 'F': 1, 'FR': 1, 'R': 2, 'ND': 1, 'NS': 1})
        self.assertEqual(sum(self.stats['byKind'].values()), len(self.faces))

    def test_surfaces_heights_and_angles(self):
        cases = {(S0, T0): (sl.HARD, 8, None, 55), (S0 + 30, T0): (sl.GREEN, 5, None, 30),
                 (S0 + 60, T0): (sl.HARD, 6, None, 40), (S0 + 90, T0): (sl.WALL, 9, 3.5, 50),
                 (S0 + 120, T0): (sl.GREEN, 7, None, 60), (S0 + 150, T0): (sl.GREEN, 6, 1.0, 33),
                 (S0 + 180, T0): (sl.WALL, 4, 4, 80)}
        for corner, (surface, height, wall, angle) in cases.items():
            f = self.face(*corner)
            self.assertEqual((f['surface'], f['height'], f['wall'], f['angle']), (surface, height, wall, angle), corner)

    def test_left_out_and_why(self):
        self.assertEqual(self.stats['left'], {'naturalTerrainOrDisturbed': 2, 'small': 1, 'noHeight': 1,
                                              'degenerate': 1})
        self.assertEqual(self.stats['byDistrict'], {'CWD': 10})

    def test_area_without_holes(self):
        # Six 20 x 10 faces, the two walls, 20 x 20 less its 5 x 5 hole,
        # and the 30 x 15 one less its zigzag's 30 x 0.1.
        self.assertAlmostEqual(self.stats['areaSquareMetres'], 6 * 200 + 60 + 25 * 1.5 + 400 - 25 + 30 * 15 - 3,
                               delta=0.5)

    def test_walls(self):
        self.assertEqual(len(self.walls), 2)
        straight = next(w for w in self.walls if w['height'] == 4)
        self.assertAlmostEqual(math.dist(*straight['ends']), 30, places=6)
        self.assertEqual(straight['ends'], ((S0 + 180, T0 + 1), (S0 + 210, T0 + 1)))
        turned = next(w for w in self.walls if w['height'] == 3.2)
        (e0, n0), (e1, n1) = turned['ends']
        self.assertAlmostEqual(math.dist((e0, n0), (e1, n1)), 25, places=6)
        self.assertAlmostEqual(math.degrees(math.atan2(n1 - n0, e1 - e0)), 30, places=6)
        self.assertEqual(turned['angle'], 85)
        _, _, stats = sl.read(catalogue(), min_wall_length=26)
        self.assertEqual(stats['left']['shortWall'], 1)

    def test_simplified_rings(self):
        f = self.face(S0 + 300, T0)
        self.assertEqual(f['rings'][0], [(S0 + 300, T0), (S0 + 330, T0), (S0 + 330, T0 + 15), (S0 + 300, T0 + 15)])
        unsimplified, _, _ = sl.read(catalogue(), tolerance=0)
        self.assertGreater(len(next(x for x in unsimplified if x['rings'][0][0] == (S0 + 300, T0))['rings'][0]), 20)

    def test_unknown_class_stops(self):
        document = catalogue()
        document['features'].append(slope('11SW-A/XX 99', rect(S0, T0 + 200, 20, 10), OVERALL_HT=5))
        with self.assertRaisesRegex(ValueError, 'XX'):
            sl.read(document)

    def test_order_and_orientation_do_not_matter(self):
        data = sl.write_slopes(self.faces, self.walls)
        shuffled = copy.deepcopy(catalogue())
        random.Random(1459).shuffle(shuffled['features'])
        for feature in shuffled['features'][::2]:
            ring = feature['geometry']['coordinates'][0][:-1]
            ring = list(reversed(ring[2:] + ring[:2]))
            feature['geometry']['coordinates'][0] = ring + ring[:1]
        faces, walls, _ = sl.read(shuffled)
        self.assertEqual(sl.write_slopes(faces, walls), data)

    def test_round_trip(self):
        data = sl.write_slopes(self.faces, self.walls)
        self.assertEqual(data[:4], b'HKSL')
        back = sl.read_slopes(data)
        self.assertEqual(len(back['faces']), len(self.faces))
        for mine, theirs in zip(self.faces, back['faces']):
            self.assertEqual((mine['kind'], mine['surface']), (theirs['kind'], theirs['surface']))
            self.assertAlmostEqual(mine['height'], theirs['height'], delta=0.05)
            for a, b in zip(mine['rings'][0], theirs['rings'][0]):
                self.assertAlmostEqual(a[0], b[0], delta=0.0501)  # decimetres
                self.assertAlmostEqual(a[1], b[1], delta=0.0501)
        for mine, theirs in zip(self.walls, back['walls']):
            for a, b in zip(mine['ends'], theirs['ends']):
                self.assertAlmostEqual(math.dist(a, b), 0, delta=0.08)
        self.assertEqual(sl.write_slopes(back['faces'], back['walls']), data)
        with self.assertRaises(ValueError):
            sl.read_slopes(data[:-1])

    def test_long_edges_split(self):
        ring = sl.densified([(0, 0), (7000, 0), (7000, 10)])
        self.assertEqual(ring[:3], [(0, 0), (7000 / 3, 0), (14000 / 3, 0)])
        big = {'type': 'FeatureCollection', 'crs': HK1980,
               'features': [slope('1/C 1', rect(830_000, 820_000, 7000, 10), OVERALL_HT=3)]}
        faces, walls, _ = sl.read(big)
        back = sl.read_slopes(sl.write_slopes(faces, walls))
        self.assertEqual(max(c[0] for c in back['faces'][0]['rings'][0]), 837_000)

    def test_wgs84_reads_as_the_grid(self):
        corners = [(114.150, 22.280), (114.1504, 22.280), (114.1504, 22.2802), (114.150, 22.2802), (114.150, 22.280)]
        wgs = {'type': 'FeatureCollection', 'crs': WGS84,
               'features': [slope('11SW-A/R 1', corners, OVERALL_HT=6, OVERALL_AN=70)]}
        grid = {'type': 'FeatureCollection', 'crs': HK1980,
                'features': [slope('11SW-A/R 1', [fb.hk80_point(lat, lon) for lon, lat in corners], OVERALL_HT=6,
                                   OVERALL_AN=70)]}
        self.assertEqual(sl.write_slopes(*sl.read(wgs)[:2]), sl.write_slopes(*sl.read(grid)[:2]))

    def test_fetch_never_asks_for_the_records_details(self):
        asked = []

        def opener(url):
            asked.append(url)
            return {'features': []}
        sl.fetch(opener=opener)
        self.assertNotIn('LOCATION', asked[0])
        self.assertNotIn('MAINT_PART', asked[0])
        self.assertNotIn('CTL_CAT', asked[0])
        self.assertIn('SLOPE_NO', asked[0])


class CommandLineTests(unittest.TestCase):
    def run_tool(self, name, *args):
        return subprocess.run([sys.executable, '-I', '-B', os.path.join(HERE, name), *args],
                              capture_output=True, text=True, timeout=120)

    def test_help(self):
        for name in ('build_hk_footbridges.py', 'build_hk_slopes.py'):
            done = self.run_tool(name, '--help')
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertIn('--in-geojson', done.stdout)
            self.assertIn('--json-report', done.stdout)

    def test_needs_an_input(self):
        done = self.run_tool('build_hk_footbridges.py', '--out', 'x.dat')
        self.assertNotEqual(done.returncode, 0)

    def test_footbridges_end_to_end(self):
        with tempfile.TemporaryDirectory() as folder:
            source, out, summary = (os.path.join(folder, n) for n in ('ped.geojson', 'footbridges.dat', 'report.json'))
            with open(source, 'w', encoding='utf-8') as f:
                json.dump(network(), f, ensure_ascii=False)
            done = self.run_tool('build_hk_footbridges.py', '--in-geojson', source, '--out', out, '--json-report', summary,
                                 '--check-hk')
            self.assertEqual(done.returncode, 0, done.stderr)
            data = read_bytes(out)
            report = read_json(summary)
            self.assertEqual(report['bridges'], 3)
            self.assertEqual(report['landings'], 2)
            self.assertEqual(report['byCategory'], {'open': 1, 'covered': 1, 'enclosed': 1})
            self.assertEqual(report['byCorridor']['tsuen-wan']['bridges'], 1)
            self.assertEqual(report['inputCrs'], 'EPSG:2326')
            self.assertEqual(report['bytes'], len(data))
            self.assertEqual(report['format'], {'magic': 'HKFB', 'version': 1})
            self.assertEqual(len(fb.read_footbridges(data)['bridges']), 3)
            again = self.run_tool('build_hk_footbridges.py', '--in-geojson', source, '--out', out)
            self.assertEqual(again.returncode, 0, again.stderr)
            self.assertEqual(read_bytes(out), data)

    def test_slopes_end_to_end(self):
        with tempfile.TemporaryDirectory() as folder:
            source, out, summary = (os.path.join(folder, n) for n in ('slopes.json', 'slopes.dat', 'report.json'))
            esri = {'spatialReference': {'wkid': 102140, 'latestWkid': 2326}, 'features': [
                {'attributes': f['properties'], 'geometry': {'rings': [list(reversed(f['geometry']['coordinates'][0]))]}}
                for f in catalogue()['features']]}
            with open(source, 'w') as f:
                json.dump(esri, f)
            done = self.run_tool('build_hk_slopes.py', '--in-shp-json', source, '--out', out, '--json-report', summary)
            self.assertEqual(done.returncode, 0, done.stderr)
            report = read_json(summary)
            self.assertEqual(report['faces'], 10)
            self.assertEqual(report['walls'], 2)
            self.assertEqual(report['bySurface'], {'green': 3, 'hard': 4, 'wall': 3})
            self.assertEqual(report['format'], {'magic': 'HKSL', 'version': 1})
            self.assertEqual(report['sha256'], __import__('hashlib').sha256(read_bytes(out)).hexdigest())
            mine = sl.write_slopes(*sl.read(catalogue())[:2])
            self.assertEqual(read_bytes(out), mine)
            bad = catalogue()
            bad['features'].append(slope('1/XX 1', rect(S0, T0, 20, 10), OVERALL_HT=5))
            with open(source, 'w') as f:
                json.dump(bad, f)
            failed = self.run_tool('build_hk_slopes.py', '--in-geojson', source, '--out', out)
            self.assertNotEqual(failed.returncode, 0)
            self.assertIn('XX', failed.stderr)


if __name__ == '__main__':
    unittest.main()
