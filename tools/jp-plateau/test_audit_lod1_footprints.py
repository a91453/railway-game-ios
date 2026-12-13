#!/usr/bin/env python3
"""Tests of audit_lod1_footprints.py without the network:

    python3 -I -B tools/jp-plateau/test_audit_lod1_footprints.py
"""

import base64
import json
import math
import os
import struct
import sys
import tempfile
import unittest
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import audit_lod1_footprints as audit  # noqa: E402

LATITUDE, LONGITUDE = 33.9451280, 130.9614742
NORTH, EAST = audit.metres_per_degree(LATITUDE)


def degrees(point):
    """(east, north) metres of the test's place as `latitude longitude`."""
    return LATITUDE + point[1] / NORTH, LONGITUDE + point[0] / EAST


def ring_text(ring, height):
    return ' '.join(f'{lat:.9f} {lon:.9f} {height}' for lat, lon in (degrees(p) for p in ring + ring[:1]))


def polygon(ring, height, holes=()):
    inner = ''.join(f'<gml:interior><gml:LinearRing><gml:posList>{ring_text(h, height)}</gml:posList></gml:LinearRing></gml:interior>'
                    for h in holes)
    return ('<gml:Polygon><gml:exterior><gml:LinearRing><gml:posList>' + ring_text(ring, height)
            + '</gml:posList></gml:LinearRing></gml:exterior>' + inner + '</gml:Polygon>')


def solid(ring, foot, top):
    walls = ''
    for i in range(len(ring)):
        a, b = degrees(ring[i]), degrees(ring[(i + 1) % len(ring)])
        walls += ('<gml:surfaceMember><gml:Polygon><gml:exterior><gml:LinearRing><gml:posList>'
                  f'{a[0]:.9f} {a[1]:.9f} {foot} {b[0]:.9f} {b[1]:.9f} {foot} {b[0]:.9f} {b[1]:.9f} {top} '
                  f'{a[0]:.9f} {a[1]:.9f} {top} {a[0]:.9f} {a[1]:.9f} {foot}'
                  '</gml:posList></gml:LinearRing></gml:exterior></gml:Polygon></gml:surfaceMember>')
    return ('<bldg:lod1Solid><gml:Solid><gml:exterior><gml:CompositeSurface>'
            f'<gml:surfaceMember>{polygon(ring, foot)}</gml:surfaceMember>{walls}'
            f'<gml:surfaceMember>{polygon(ring, top)}</gml:surfaceMember>'
            '</gml:CompositeSurface></gml:exterior></gml:Solid></bldg:lod1Solid>')


def building(name, ring, foot=3.0, top=15.0, measured='12.5', title='', footprint=True, holes=(), more=''):
    return (f'<core:cityObjectMember><bldg:Building gml:id="{name}">'
            + (f'<gml:name>{title}</gml:name>' if title else '')
            + (f'<bldg:measuredHeight uom="m">{measured}</bldg:measuredHeight>' if measured else '')
            + (f'<bldg:lod0RoofEdge><gml:MultiSurface><gml:surfaceMember>{polygon(ring, 0, holes)}</gml:surfaceMember>'
               '</gml:MultiSurface></bldg:lod0RoofEdge>' if footprint else '')
            + solid(ring, foot, top) + more + '</bldg:Building></core:cityObjectMember>')


def city(*members):
    return '<?xml version="1.0"?><core:CityModel>' + ''.join(members) + '</core:CityModel>'


def rectangle(long_, short, bearing=90.0, middle=(0.0, 0.0)):
    """A rectangle's corners, its long side along `bearing`."""
    ux, uy = math.sin(math.radians(bearing)), math.cos(math.radians(bearing))
    vx, vy = uy, -ux
    return [(middle[0] + ux * a * long_ / 2 + vx * b * short / 2, middle[1] + uy * a * long_ / 2 + vy * b * short / 2)
            for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]


def box_mesh(ring, top):
    """A prism over a four-cornered ring as (points, triangles), metres."""
    points = [(x, y, 0.0) for x, y in ring] + [(x, y, top) for x, y in ring]
    triangles = [(0, 1, 2), (0, 2, 3), (4, 5, 6), (4, 6, 7)]
    for i in range(4):
        j = (i + 1) % 4
        triangles += [(i, j, 4 + j), (i, 4 + j, 4 + i)]
    return points, triangles


def encoded(points, triangles):
    data = struct.pack('<H', len(points))
    for x, y, z in points:
        data += struct.pack('<hhH', round(x * 100), round(y * 100), round(z * 100))
    data += struct.pack('<H', len(triangles))
    for a, b, c in triangles:
        data += struct.pack('<HHHB', a, b, c, 0)
    text = base64.b64encode(data).decode()
    return '\n'.join('        ' + text[i:i + 120] for i in range(0, len(text), 120))


def repository(root, name, ring, top, sink=None, latitude=LATITUDE, longitude=LONGITUDE):
    """A repository with one landmark: its registration and its mesh."""
    points, triangles = box_mesh(ring, top)
    west, south, east, north = audit.box(ring)
    os.makedirs(os.path.join(root, 'Sources', 'GamePresentation'), exist_ok=True)
    os.makedirs(os.path.join(root, 'Sources', 'Map3DMeshData'), exist_ok=True)
    with open(os.path.join(root, 'Sources', 'GamePresentation', 'Map3DTest.swift'), 'w', encoding='utf-8') as f:
        f.write('enum Map3DTest {\n    static let registration = Map3DLandmarkRegistration(\n'
                f'        id: "{name}", map: "fukuoka",\n        latitude: {latitude}, longitude: {longitude},\n'
                + (f'        sink: {sink},\n' if sink is not None else '')
                + f'        palette: [], encoded: encoded,\n        size: ({east - west:.2f}, {north - south:.2f}, {top:.2f}))\n}}\n'
                'enum Map3DOther {\n    static let registration = Map3DLandmarkRegistration(\n'
                '        id: "other", map: "fukuoka",\n        latitude: 1.0, longitude: 2.0,\n        sink: 9.0,\n'
                '        palette: [], encoded: encoded,\n        size: (1.0, 2.0, 3.0))\n}\n')
    with open(os.path.join(root, 'Sources', 'Map3DMeshData', 'Map3DTestMesh.swift'), 'w', encoding='utf-8') as f:
        f.write('public enum Map3DTestMesh {\n    public static let encoded: [String: String] = [\n'
                f'        "{name}": """\n{encoded(points, triangles)}\n        """,\n'
                f'        "{name}-far": """\n{encoded(points[:3], [(0, 1, 2)])}\n        """,\n    ]\n}}\n')


def cache(folder, town, gml, year=2024, max_lod=1):
    """A cache with one town's catalogue and its files of the test's square."""
    square = audit.mesh3(LATITUDE, LONGITUDE)
    url = f'https://example.invalid/{town}/udx/bldg/{square}_bldg_6697_op.gml'
    catalogue = {'cities': [
        {'cityName': 'old', 'year': year - 2, 'url': 'https://example.invalid/old.zip',
         'files': {'bldg': [{'code': square, 'maxLod': 1, 'url': 'https://example.invalid/old.gml'}]}},
        {'cityName': 'town', 'year': year, 'url': f'https://example.invalid/{town}.zip',
         'files': {'bldg': [{'code': square, 'maxLod': max_lod, 'url': url}]}},
        {'cityName': 'no buildings', 'year': year + 1, 'url': '', 'files': {}},
    ]}
    os.makedirs(os.path.join(folder, town), exist_ok=True)
    with open(os.path.join(folder, f'catalogue-{town}.json'), 'w', encoding='utf-8') as f:
        json.dump(catalogue, f)
    with open(os.path.join(folder, town, os.path.basename(url)), 'w', encoding='utf-8') as f:
        f.write(gml)


class Where(unittest.TestCase):
    def test_mesh_squares(self):
        # The squares the project's own records name for these places.
        for latitude, longitude, code in ((33.5895973, 130.4203736, '50303303'), (33.9451280, 130.9614742, '50307736'),
                                          (34.7024960, 135.4953782, '52350349'), (34.6525393, 135.5063099, '51357480'),
                                          (32.7899893, 130.6889398, '49301545'), (34.9947964, 135.7849699, '52353692')):
            self.assertEqual(audit.mesh3(latitude, longitude), code)
            south, north, west, east = audit.mesh3_bounds(code)
            self.assertTrue(south <= latitude < north and west <= longitude < east)
            self.assertAlmostEqual(north - south, 1 / 120)
            self.assertAlmostEqual(east - west, 1 / 80)

    def test_metres_of_a_degree(self):
        north, east = audit.metres_per_degree(35.0)
        self.assertAlmostEqual(north, 110941, delta=10)
        self.assertAlmostEqual(east, 91288, delta=10)

    def test_squares_round_a_place(self):
        # 6.8 m from its square's east side, as the Mitsui Club is.
        south, north, west, east = audit.mesh3_bounds('50307737')
        latitude, longitude = (south + north) / 2, west + 6.8 / audit.metres_per_degree(south)[1]
        self.assertEqual(audit.meshes_round(latitude, longitude, 5), ['50307737'])
        self.assertEqual(audit.meshes_round(latitude, longitude, 30), ['50307737', '50307736'])


class CityGML(unittest.TestCase):
    def test_a_building(self):
        ring = rectangle(40, 10, 30)
        hole = rectangle(4, 2, 30)
        found = audit.buildings(city(building('bldg_a', ring, 3.0, 15.0, '12.5', '門司港駅', holes=[hole])))
        self.assertEqual(len(found), 1)
        b = found[0]
        self.assertEqual((b['id'], b['names'], b['measured'], b['lod2'], b['lod3']), ('bldg_a', ['門司港駅'], 12.5, None, False))
        self.assertEqual(b['lod1'], (3.0, 15.0))
        self.assertEqual([len(r) for r in b['outline'][0]], [4, 4])
        self.assertAlmostEqual(audit.outline_area(audit.local(b, LATITUDE, LONGITUDE)), 400 - 8, delta=0.05)

    def test_the_outline_of_a_solid_alone(self):
        b = audit.buildings(city(building('bldg_b', rectangle(20, 10), 2.0, 8.0, '', footprint=False)))[0]
        self.assertIsNone(b['measured'])
        self.assertEqual(len(b['outline']), 1)
        self.assertAlmostEqual(audit.outline_area(audit.local(b, LATITUDE, LONGITUDE)), 200, delta=0.05)

    def test_parts_lod2_and_missing_heights(self):
        part = ('<bldg:consistsOfBuildingPart><bldg:BuildingPart gml:id="part_1"><gml:name>熊本城</gml:name>'
                '<bldg:measuredHeight uom="m">30.5</bldg:measuredHeight></bldg:BuildingPart></bldg:consistsOfBuildingPart>')
        roof = ('<bldg:boundedBy><bldg:RoofSurface><bldg:lod2MultiSurface><gml:MultiSurface><gml:surfaceMember>'
                + polygon(rectangle(20, 10), 27.5) + '</gml:surfaceMember></gml:MultiSurface></bldg:lod2MultiSurface>'
                '</bldg:RoofSurface></bldg:boundedBy><bldg:boundedBy><bldg:GroundSurface><bldg:lod2MultiSurface>'
                + polygon(rectangle(20, 10), 4.0) + '</bldg:lod2MultiSurface></bldg:GroundSurface></bldg:boundedBy>')
        found = audit.buildings(city(building('bldg_c', rectangle(20, 10), 4.0, 20.0, '-9999', '熊本城', more=part + roof),
                                     building('bldg_d', rectangle(5, 5, middle=(50, 0)))))
        self.assertEqual([b['id'] for b in found], ['bldg_c', 'bldg_d'])
        self.assertEqual(found[0]['names'], ['熊本城'])
        self.assertEqual(found[0]['measured'], 30.5)
        self.assertEqual(found[0]['lod2'], (4.0, 27.5))
        self.assertIsNone(found[1]['lod2'])


class Game(unittest.TestCase):
    def test_a_registration_and_its_model(self):
        with tempfile.TemporaryDirectory() as root:
            repository(root, 'jp-test', rectangle(40, 10, 30), 16.6, sink=1.5)
            game = audit.landmark('jp-test', root)
            self.assertEqual((game['latitude'], game['longitude'], game['sink']), (LATITUDE, LONGITUDE, 1.5))
            self.assertEqual(game['size'][2], 16.6)
            self.assertEqual((len(game['points']), len(game['triangles'])), (8, 12))
            self.assertAlmostEqual(max(p[2] for p in game['points']), 16.6)
            # The next landmark's sink is not this one's.
            repository(root, 'jp-test', rectangle(40, 10, 30), 16.6)
            self.assertEqual(audit.landmark('jp-test', root)['sink'], 0.0)
            with self.assertRaises(KeyError):
                audit.landmark('jp-none', root)


class Outlines(unittest.TestCase):
    def test_the_narrowest_rectangle(self):
        for bearing in (0.0, 30.0, 90.0, 127.8, 171.0):
            found = audit.narrowest_rectangle(rectangle(40, 10, bearing, middle=(3, -2)) + [(3, -2)])
            self.assertAlmostEqual(found['long'], 40, places=6)
            self.assertAlmostEqual(found['short'], 10, places=6)
            self.assertAlmostEqual(abs(audit.bearing_between(found['bearing'], bearing)), 0, places=6)
            self.assertAlmostEqual(found['centre'][0], 3, places=6)
            self.assertAlmostEqual(found['centre'][1], -2, places=6)
        self.assertIsNone(audit.narrowest_rectangle([(0, 0), (1, 1)]))
        self.assertIsNone(audit.narrowest_rectangle([(0, 0), (1, 1), (2, 2)]))

    def test_bearings_between(self):
        self.assertAlmostEqual(audit.bearing_between(179, 1), 2)
        self.assertAlmostEqual(audit.bearing_between(1, 179), -2)
        self.assertAlmostEqual(audit.bearing_between(10, 95, 90), -5)

    def test_pictures(self):
        square = [(0, 0), (10, 0), (10, 10), (0, 10)]
        a = audit.frame([square], 5)
        a.add_polygon([square, [(4, 4), (6, 4), (6, 6), (4, 6)]])
        self.assertAlmostEqual(a.area(), 96, delta=0.01)
        self.assertTrue(a.holds(1, 1))
        self.assertFalse(a.holds(5, 5))
        self.assertFalse(a.holds(-100, 0))
        b = a.like()
        b.add_triangle((0, 0), (10, 0), (0, 10))
        self.assertAlmostEqual(b.area(), 50, delta=3)
        c = a.like()
        c.add_polygon([square])
        both, either = c.overlap(c, round(2 / audit.CELL), 0)
        self.assertAlmostEqual(both * audit.CELL ** 2, 80, delta=0.01)
        self.assertAlmostEqual(either * audit.CELL ** 2, 120, delta=0.01)
        self.assertAlmostEqual(c.grown(1.0).area(), 144, delta=0.01)
        self.assertEqual(c.grown(0).bits, c.bits)

    def test_the_best_overlap_finds_a_move(self):
        outline = rectangle(40, 16, 30)
        moved = [(x - 3.0, y + 2.0) for x, y in outline]
        found = audit.fit([(moved[0], moved[1], moved[2]), (moved[0], moved[2], moved[3])], [[outline]])
        self.assertLess(found['overlap'], 0.7)
        self.assertEqual((found['moved']['east'], found['moved']['north']), (3.0, -2.0))
        self.assertGreater(found['moved']['overlap'], 0.97)
        self.assertEqual(found['fitted']['turn'], 0.0)
        self.assertAlmostEqual(found['model_area'], 640, delta=8)
        self.assertAlmostEqual(found['plateau_area'], 640, delta=8)

    def test_the_best_overlap_finds_a_turn(self):
        outline = rectangle(60, 12, 30)
        model = rectangle(60, 12, 25.5, middle=(1.0, 0.5))
        found = audit.fit([(model[0], model[1], model[2]), (model[0], model[2], model[3])], [[outline]])
        self.assertAlmostEqual(found['fitted']['turn'], 4.5, delta=0.26)
        self.assertGreater(found['fitted']['overlap'], found['moved']['overlap'] + 0.1)
        self.assertGreater(found['fitted']['overlap'], 0.93)

    def test_a_model_inside_its_outline_asks_no_move(self):
        inner = rectangle(10, 10, 0)
        found = audit.fit([(inner[0], inner[1], inner[2]), (inner[0], inner[2], inner[3])], [[rectangle(40, 40, 0)]])
        self.assertEqual((found['moved']['east'], found['moved']['north']), (0.0, 0.0))
        self.assertAlmostEqual(found['model_on_plateau'], 1.0)

    def test_parts_tops_and_crowns(self):
        outline = rectangle(20, 10)
        hall, _ = box_mesh(outline, 8.0)
        tower, _ = box_mesh(rectangle(4, 4, middle=(30, 0)), 50.0)
        triangles = [(hall[4], hall[5], hall[6]), (tower[4], tower[5], tower[6])]
        self.assertEqual(audit.close_to(triangles, [[outline]], 2.0), triangles[:1])
        self.assertEqual(audit.top_over(hall + tower, [[outline]]), 8.0)
        self.assertIsNone(audit.top_over(tower, [[outline]]))
        self.assertEqual(audit.crown(hall + tower), (30.0, 0.0))


class Measured(unittest.TestCase):
    def measured(self, model, plateau, target=None, top=16.6, sink=None, more='', max_lod=1, measured='21.9'):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as folder:
            repository(root, 'jp-test', model, top, sink)
            cache(folder, '40100', city(building('bldg_hall', plateau, 4.0, 25.3, measured, more=more),
                                        building('bldg_far', rectangle(8, 8, middle=(300, 300))),
                                        building('bldg_side', rectangle(10, 10, middle=(0, 40)), title='門司港駅', measured='5.7')),
                  max_lod=max_lod)
            result = audit.measure(dict({'id': 'jp-test', 'town': '40100'}, **(target or {})), folder, offline=True, root=root,
                                   pictures=os.path.join(folder, 'pictures'))
            with open(os.path.join(folder, 'pictures', result['id'].replace('/', '-') + '.png'), 'rb') as f:
                return result, f.read()

    def test_a_landmark_where_plateau_has_it(self):
        outline = rectangle(65, 39, 127.8)
        result, _ = self.measured(outline, outline)
        self.assertEqual(result['verdict'], 'within limits')
        self.assertEqual((result['town'], result['year']), ('town', 2024))
        self.assertEqual(result['mesh_max_lod'], {'50307736': 1})
        self.assertEqual([b['id'] for b in result['buildings']], ['bldg_hall'])
        self.assertAlmostEqual(result['plateau']['measured'], 21.9)
        self.assertAlmostEqual(result['plateau']['lod1_tallest'], 21.3)
        self.assertAlmostEqual(result['difference']['height_measured'], 16.6 - 21.9)
        self.assertAlmostEqual(result['difference']['middle'], 0, delta=0.01)
        self.assertAlmostEqual(result['difference']['bearing'], 0, delta=0.01)
        self.assertAlmostEqual(result['game']['top_over_plateau'], 16.6)
        self.assertGreater(result['fit']['overlap'], 0.98)
        self.assertEqual(result['others'], [])
        self.assertAlmostEqual(result['plateau']['latitude'], LATITUDE, places=6)

    def test_a_landmark_beside_plateaus_outline(self):
        outline = rectangle(30, 15, 138.7)
        # PLATEAU's outline half a metre west and two and a half south of the model's.
        result, data = self.measured(outline, [(x - 0.5, y - 2.5) for x, y in outline])
        self.assertEqual(result['verdict'], 'beyond limits: best overlap asks a move')
        self.assertEqual((result['fit']['moved']['east'], result['fit']['moved']['north']), (-0.5, -2.5))
        self.assertEqual(data[:8], b'\x89PNG\r\n\x1a\n')
        width, height = struct.unpack('>II', data[16:24])
        self.assertGreater(width * height, 60 * 30)
        self.assertEqual(zlib.crc32(data[12:29]) & 0xffffffff, struct.unpack('>I', data[29:33])[0])

    def test_a_far_move_is_asked_from_a_small_gain(self):
        # 4 m along a 200 m building adds little to the overlap, yet is over the limit.
        outline = rectangle(200, 40, 90)
        result, _ = self.measured(outline, [(x - 4.0, y) for x, y in outline])
        self.assertIn('best overlap asks a move', result['verdict'])
        self.assertIn('middle', result['verdict'])

    def test_a_turned_landmark(self):
        result, _ = self.measured(rectangle(60, 12, 25.0), rectangle(60, 12, 30.0))
        self.assertIn('bearing', result['verdict'])
        self.assertIn('best overlap asks a turn', result['verdict'])
        self.assertAlmostEqual(result['difference']['bearing'], -5.0, delta=0.01)
        self.assertAlmostEqual(result['fit']['fitted']['turn'], 5.0, delta=0.26)

    def test_a_square_has_no_long_side(self):
        # A square's narrowest rectangle may lie along either side.
        result, _ = self.measured(rectangle(20, 20, 0.0), rectangle(20, 20.5, 90.0))
        self.assertEqual(result['difference']['bearing_period'], 90.0)
        self.assertAlmostEqual(result['difference']['bearing'], 0, delta=0.01)

    def test_where_plateau_has_no_building(self):
        result, _ = self.measured(rectangle(10, 10), rectangle(30, 15, middle=(100, -100)))
        self.assertEqual(result['verdict'], 'PLATEAU has no building here')
        self.assertNotIn('plateau', result)
        self.assertEqual(audit.row(result)['plateau_buildings'], '0')

    def test_a_model_plateau_knows_little_of(self):
        result, _ = self.measured(rectangle(150, 100), rectangle(20, 10, middle=(30, 20)), target={'ids': ['bldg_hall']})
        self.assertTrue(result['verdict'].startswith('not comparable'))

    def test_named_buildings_parts_and_known_differences(self):
        # The model reaches from the hall north over the building beside it.
        outline = rectangle(30, 15, middle=(0, -22.5))
        model = rectangle(30, 76)
        whole, _ = self.measured(model, outline, target={'ids': ['bldg_side']})
        self.assertEqual([b['names'] for b in whole['buildings']], [['門司港駅']])
        self.assertAlmostEqual(whole['plateau']['measured'], 5.7)
        part, _ = self.measured(model, outline, target={'ids': ['bldg_hall'], 'part': 'hall', 'near': 8.0,
                                                           'known': 'the rest is a canopy'})
        self.assertEqual(part['id'], 'jp-test/hall')
        self.assertLess(part['game']['triangles'], part['game']['triangles_of'])
        self.assertTrue(part['verdict'].endswith('; known: the rest is a canopy'))
        # The building beside it that the whole model reaches over.
        over, _ = self.measured(model, outline)
        self.assertEqual([o['id'] for o in over['others']], ['bldg_side'])
        self.assertAlmostEqual(over['others'][0]['reached'], 30, delta=1)

    def test_heights_over_the_sink_and_lod2(self):
        roof = '<bldg:lod2MultiSurface>' + polygon(rectangle(30, 15), 39.78) + polygon(rectangle(30, 15), 4.0) + '</bldg:lod2MultiSurface>'
        result, _ = self.measured(rectangle(30, 15), rectangle(30, 15), top=56.7, sink=4.0, more=roof, max_lod=2, measured='53.2')
        self.assertAlmostEqual(result['game']['height'], 52.7)
        self.assertAlmostEqual(result['game']['top_over_plateau'], 52.7)
        self.assertAlmostEqual(result['difference']['height_measured'], -0.5)
        self.assertEqual(result['plateau']['lod2_buildings'], 1)
        self.assertAlmostEqual(result['plateau']['lod2_tallest'], 35.78)
        self.assertEqual(result['mesh_max_lod'], {'50307736': 2})

    def test_nothing_is_read_offline(self):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as folder:
            repository(root, 'jp-test', rectangle(30, 15), 10.0)
            with self.assertRaises(FileNotFoundError):
                audit.measure({'id': 'jp-test', 'town': '40100'}, folder, offline=True, root=root)

    def test_what_it_writes(self):
        outline = rectangle(65, 39, 127.8)
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as folder:
            repository(root, 'jp-test', outline, 16.6)
            cache(folder, '40100', city(building('bldg_hall', outline, 4.0, 25.3, '21.9')))
            results = [audit.measure({'id': 'jp-test', 'town': '40100'}, folder, offline=True, root=root),
                       audit.measure({'id': 'jp-test', 'town': '40100', 'ids': ['bldg_none'], 'part': 'none'}, folder,
                                     offline=True, root=root)]
        lines = audit.table(results).splitlines()
        self.assertEqual(lines[0].split('\t'), list(audit.COLUMNS))
        self.assertTrue(all(len(line.split('\t')) == len(audit.COLUMNS) for line in lines))
        self.assertEqual(lines[1].split('\t')[0], 'jp-test')
        self.assertEqual(lines[2].split('\t')[-1], 'PLATEAU has no building here')
        table = audit.markdown(results).splitlines()
        self.assertEqual(len({line.count('|') for line in table}), 1)
        json.dumps(results)


class Targets(unittest.TestCase):
    def test_every_target_is_a_landmark_of_the_game(self):
        found = audit.targets()
        self.assertGreaterEqual(len(found), 19)
        for target in found:
            self.assertRegex(target['town'], r'^\d{5}$')
            game = audit.landmark(target['id'])
            self.assertTrue(30 < game['latitude'] < 36 and 129 < game['longitude'] < 137, target['id'])
            self.assertTrue(game['triangles'], target['id'])
            # The model is as big as its registration says (the registry's own half metre).
            west, south, east, north = audit.box([p[:2] for p in game['points']])
            self.assertAlmostEqual(east - west, game['size'][0], delta=0.5, msg=target['id'])
            self.assertAlmostEqual(north - south, game['size'][1], delta=0.5, msg=target['id'])
            if target.get('near') is not None:
                self.assertTrue(target.get('part'), target['id'])

    def test_a_target_listed_twice(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'targets.json')
            with open(path, 'w', encoding='utf-8') as f:
                json.dump({'landmarks': [{'id': 'a', 'town': '40100'}, {'id': 'a', 'town': '40100', 'part': 'roof'}]}, f)
            self.assertEqual([audit.label(t) for t in audit.targets(path)], ['a', 'a/roof'])
            with open(path, 'w', encoding='utf-8') as f:
                json.dump({'landmarks': [{'id': 'a', 'town': '40100'}, {'id': 'a', 'town': '40130'}]}, f)
            with self.assertRaises(ValueError):
                audit.targets(path)


if __name__ == '__main__':
    unittest.main()
