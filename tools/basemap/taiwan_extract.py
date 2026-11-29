#!/usr/bin/env python3
"""Taiwan's extract when osmtoday.com has none (2026-11-29: every file of
geo2day.com, where osmtoday.com sends, was empty, and Geofabrik is blocked
here). OpenStreetMap US's SliceOSM (https://slice.openstreetmap.us, ODbL
data, minutely fresh) cuts any area; this asks it for the boxes round Taiwan,
Kinmen, Wuqiu and Matsu, then draws Taiwan's outline from the counties in
the slice, so the mainland coast in those boxes stays out as it did in
osmtoday's `asia/taiwan.pbf`.

    python3 -I tools/basemap/taiwan_extract.py slice slice.pbf      # asks SliceOSM, about 12 minutes
    python3 -I tools/basemap/taiwan_extract.py poly slice.pbf taiwan.poly
    osmium extract -p taiwan.poly -s smart -o taiwan.pbf slice.pbf   # osmium-tool, GPL-3.0, only run

The outline: the counties and cities (admin_level 4, `ISO3166-2` TW-*),
Kaohsiung's districts (its own relation reaches Pratas and Taiping, outside
the slice, so it cannot be closed), Kinmen's townships and boxes over Lesser
Kinmen and Dadan (their relations are not closed in the slice either), each
grown so the islets and piers off the coast stay in: 0.2° round Taiwan and
Penghu, 0.05° round Wuqiu, 0.04° round Matsu, 0.008° round Kinmen (Xiamen is
2 km away). Needs pyosmium and shapely (BSD 3-Clause, as
`tools/fukuoka-map/split_prefectures.py`).
"""

import json
import sys
import time
import urllib.request

API = 'https://slice.openstreetmap.us/api/'
# GeoJSON (longitude, latitude): the boxes the slice covers.
REGION = {'type': 'MultiPolygon', 'coordinates': [
    [[[119.2, 21.6], [122.25, 21.6], [122.25, 25.75], [120.85, 25.75], [120.85, 24.95], [119.2, 24.95],
      [119.2, 21.6]]],
    [[[119.35, 24.9], [119.55, 24.9], [119.55, 25.1], [119.35, 25.1], [119.35, 24.9]]],
    [[[118.0, 24.3], [118.6, 24.3], [118.6, 24.7], [118.0, 24.7], [118.0, 24.3]]],
    [[[119.8, 25.85], [120.6, 25.85], [120.6, 26.5], [119.8, 26.5], [119.8, 25.85]]],
]}
KAOHSIUNG = 2127079
# Kinmen's townships whose relations close in the slice (烏坵鄉 among them).
KINMEN = {3339698, 3339699, 3339700, 3339701, 3339702}
# (west, south, east, north): Lesser Kinmen (烈嶼鄉) and Dadan, Erdan.
KINMEN_BOXES = [(118.21, 24.39, 118.28, 24.46), (118.13, 24.37, 118.16, 24.40)]
KINMEN_AREA = (118.13, 24.0, 118.6, 24.7)
MATSU_AREA = (119.8, 25.85, 120.6, 26.5)
WUQIU_AREA = (119.35, 24.9, 119.55, 25.1)
GROW = {'taiwan': 0.2, 'wuqiu': 0.05, 'matsu': 0.04, 'kinmen': 0.008}
SIMPLIFY = 0.002


def slice_extract(out):
    body = json.dumps({'Name': 'taiwan', 'RegionType': 'geojson', 'RegionData': REGION}).encode()
    request = urllib.request.Request(API, data=body, headers={'Content-Type': 'application/json'})
    uuid = urllib.request.urlopen(request, timeout=60).read().decode().strip()
    while True:
        state = json.load(urllib.request.urlopen(API + uuid, timeout=60))
        print(f"{state.get('NodesProg')}/{state.get('NodesTotal')} nodes, "
              f"{state.get('ElemsProg')}/{state.get('ElemsTotal')} elements", flush=True)
        if state.get('Complete'):
            break
        time.sleep(20)
    with urllib.request.urlopen(f'{API}{uuid}.osm.pbf', timeout=600) as response, open(out, 'wb') as f:
        while chunk := response.read(1 << 20):
            f.write(chunk)
    print(f"{out}: OSM data to {state.get('Timestamp')}")


def outline(path):
    import osmium
    import shapely.wkb
    from shapely.geometry import box
    from shapely.ops import unary_union

    wanted = set(KINMEN)
    for relation in osmium.FileProcessor(path, osmium.osm.RELATION):
        if relation.id == KAOHSIUNG:
            wanted |= {m.ref for m in relation.members if m.type == 'r'}
    shapes = []
    factory = osmium.geom.WKBFactory()
    processor = osmium.FileProcessor(path).with_areas(osmium.filter.KeyFilter('boundary'))
    for area in processor.with_filter(osmium.filter.EntityFilter(osmium.osm.AREA)):
        if area.from_way():
            continue
        tags = area.tags
        county = tags.get('admin_level') == '4' and tags.get('ISO3166-2', '').startswith('TW-')
        if county or area.orig_id() in wanted:
            shapes.append(shapely.wkb.loads(factory.create_multipolygon(area), hex=True))
    parts = {key: [] for key in GROW}
    for shape in shapes:
        for piece in getattr(shape, 'geoms', [shape]):
            point = piece.centroid
            place = next((key for key, area in (('kinmen', KINMEN_AREA), ('matsu', MATSU_AREA),
                                                ('wuqiu', WUQIU_AREA)) if box(*area).contains(point)), 'taiwan')
            parts[place].append(piece)
    parts['kinmen'] += [box(*b) for b in KINMEN_BOXES]
    return unary_union([unary_union(parts[key]).buffer(GROW[key], 8) for key in GROW]).simplify(SIMPLIFY)


def write_poly(shape, out):
    """Osmosis's polygon format, as `osmium extract -p` reads it."""
    with open(out, 'w') as f:
        f.write('taiwan\n')
        for i, piece in enumerate(getattr(shape, 'geoms', [shape])):
            f.write(f'{i + 1}\n' + ''.join(f'\t{x:.6f}\t{y:.6f}\n' for x, y in piece.exterior.coords) + 'END\n')
            for j, hole in enumerate(piece.interiors):
                f.write(f'!{i + 1}_{j}\n' + ''.join(f'\t{x:.6f}\t{y:.6f}\n' for x, y in hole.coords) + 'END\n')
        f.write('END\n')


def main(argv):
    if len(argv) == 3 and argv[1] == 'slice':
        slice_extract(argv[2])
    elif len(argv) == 4 and argv[1] == 'poly':
        shape = outline(argv[2])
        write_poly(shape, argv[3])
        print(f'{argv[3]}: {len(getattr(shape, "geoms", [shape]))} pieces, bounds {shape.bounds}')
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main(sys.argv)
