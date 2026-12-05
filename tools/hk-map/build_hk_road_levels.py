#!/usr/bin/env python3
"""Hong Kong's surveyed street levels, for the roads' beds (decision 1176).

    python3 -I tools/hk-map/build_hk_road_levels.py fetch <work>
    python3 -I tools/hk-map/build_hk_road_levels.py build <work> [--pack <folder>]

The game's roads lie on the drawn ground, 64 m triangles of whole-metre
corners (decisions 124, 737, 865): on Hong Kong's slopes a road's long
profile bends at every facet. The Lands Department's 3D Pedestrian Network
(CSDI dataset `landsd_rcd_1637222018065_52265`, layer `PedestrianRoute`,
465,892 lines on the HK1980 Grid, each vertex with its surveyed level in
metres over the Principal Datum) gives the true level of the pavements and
crossings along almost every street. `fetch` pages the layer through the
portal's FeatureServer into `<work>/ped.jsonl` (some 100 MB, ten minutes).

`build` reads the roads the game draws (the zoom-14 `transportation` lines
of the pack's `basemap.pmtiles`; no bridge, tunnel or motorway) and, every
2 m along each:

1. the surveyed level: the median of the outdoor footways', service lanes',
   traffic islands', run-ins' and crossings' points (`KINDS`) within the
   road's half width and 6 m; gaps up to 60 m are bridged, and the profile
   is averaged over 30 m;
2. the game's bed as near as this tool can tell it (the pack's
   `heights.dat`, the highest across the road's width; the game's own 64 m
   grid is laid from wherever a game starts, so its facets are not these);
3. the target: the surveyed profile lifted by the smooth part (a Gaussian
   of 30 m) of the difference between the two, and by that difference's
   spread (so the target lies over the ground most of the way and the game,
   which never cuts a road into the ground, can follow it).

So the target keeps the street's true grades and leaves out the facets; it
is not the street's true height over the sea (the terrain model stands a
metre or so over the streets, being whole metres). The targets are drawn
into a grid of `CELL` degrees (some 8.9 x 8.2 m) round each road's line,
the nearest road's where two reach a cell, and evened out between cells
whose levels are within a slope of each other (roads that meet), not
across roads at different heights on a hillside. A target fades over
`FADE` metres towards a road with no surveyed level (a bridge's end, a
motorway, an unsurveyed lane), where the game's own bed goes on.

Written as `road_levels.dat` in the form of the heights file
(`build_slope_grid.py`'s `encode_heights`, magic `HKRL`): each cell 0
(no target) or `1 + (decimetres + 2000) * 4 + (quarters of weight - 1)`
as a 16-bit pattern, read by `StreetLevelGrid` (GamePresentation).

Needs numpy, scipy and mapbox-vector-tile (Python, the data tools' only).
"""
import argparse
import gzip
import json
import math
import os
import struct
import sys
import time
import urllib.parse
import urllib.request

LAYER = 'https://portal.csdi.gov.hk/server/rest/services/common/landsd_rcd_1637222018065_52265/FeatureServer/0/query'
#: Location 1 (outdoor) and these FeatureTypes: footway, service lane,
#: traffic island, run-in, and the four kinds of crossing on the road.
KINDS = {1, 5, 6, 7, 30, 31, 32, 33}
EXTENT = (113.8333, 22.15, 114.4417, 22.5584)
CELL = 0.00008
STEP = 2.0
FADE = 40.0
#: Half widths by the base map's class, metres (the game's, rounded up).
HALF = {'trunk': 8, 'primary': 7.5, 'secondary': 6.5, 'tertiary': 5.5, 'minor': 4.5, 'service': 3}


def fetch(work):
    os.makedirs(work, exist_ok=True)
    last = count = 0
    with open(os.path.join(work, 'ped.jsonl'), 'w') as out:
        while True:
            query = urllib.parse.urlencode({
                'where': f'OBJECTID>{last}', 'outFields': 'OBJECTID,Location,FeatureType', 'returnZ': 'true', 'f': 'json',
                'resultRecordCount': 3000, 'orderByFields': 'OBJECTID', 'geometryPrecision': 2})
            for attempt in range(6):
                try:
                    page = json.load(urllib.request.urlopen(LAYER + '?' + query, timeout=180))
                    if 'features' in page:
                        break
                except Exception as error:  # the portal drops a page now and then
                    print('retry', error, file=sys.stderr)
                    time.sleep(5)
            else:
                raise SystemExit('The portal did not answer.')
            if not page['features']:
                break
            for feature in page['features']:
                a = feature['attributes']
                last = max(last, a['OBJECTID'])
                for path in feature.get('geometry', {}).get('paths', []):
                    out.write(json.dumps([a['OBJECTID'], a['Location'], a['FeatureType'], path]) + '\n')
            count += len(page['features'])
            print(count, file=sys.stderr, flush=True)
    print('lines', count)


# WGS 84 to the HK1980 Grid: the Lands Department's shift of the datum
# (+5.5", -8.8") and the grid's transverse Mercator (build_hk_ground_grids.py).
_A, _F = 6378388.0, 1 / 297.0
_LAT0, _LON0 = math.radians(22 + 18 / 60 + 43.68 / 3600), math.radians(114 + 10 / 60 + 42.80 / 3600)
_FE, _FN = 836694.05, 819069.80


def hk80(lat, lon):
    import numpy as np
    e2 = _F * (2 - _F)
    ep2 = e2 / (1 - e2)

    def meridian(phi):
        e4, e6 = e2 * e2, e2 ** 3
        return _A * ((1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi - (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * np.sin(2 * phi)
                     + (15 * e4 / 256 + 45 * e6 / 1024) * np.sin(4 * phi) - (35 * e6 / 3072) * np.sin(6 * phi))
    phi, lam = np.radians(lat + 5.5 / 3600), np.radians(lon - 8.8 / 3600)
    n = _A / np.sqrt(1 - e2 * np.sin(phi) ** 2)
    t, c, a = np.tan(phi) ** 2, ep2 * np.cos(phi) ** 2, (lam - _LON0) * np.cos(phi)
    x = n * (a + (1 - t + c) * a ** 3 / 6 + (5 - 18 * t + t * t + 72 * c - 58 * ep2) * a ** 5 / 120)
    y = meridian(phi) - meridian(_LAT0) + n * np.tan(phi) * (
        a * a / 2 + (5 - t + 9 * c + 4 * c * c) * a ** 4 / 24 + (61 - 58 * t + t * t + 600 * c - 330 * ep2) * a ** 6 / 720)
    return _FE + x, _FN + y


def varint_reader(data):
    position = 0

    def read():
        nonlocal position
        value = shift = 0
        while True:
            byte = data[position]
            position += 1
            value |= (byte & 0x7F) << shift
            if byte < 0x80:
                return value
            shift += 7
    return read, lambda: position


def heights_grid(path):
    """The pack's heights file as an array, with its north, west and cell."""
    import numpy as np
    data = open(path, 'rb').read()
    north, west, cell = struct.unpack_from('<ddd', data, 8)
    rows, columns = struct.unpack_from('<II', data, 32)
    offsets = struct.unpack_from(f'<{rows + 1}I', data, 40)
    start = 40 + 4 * (rows + 1)
    grid = np.zeros((rows, columns))
    for row in range(rows):
        body = data[start + offsets[row]:start + offsets[row + 1]]
        read, at = varint_reader(body)
        out, height = [], 0
        while at() < len(body):
            value = read()
            if value == 0:
                out.extend([height] * read())
            else:
                height += (value >> 1) ^ -(value & 1)
                out.append(height)
        grid[row, :len(out)] = out[:columns]
    return grid, north, west, cell


def base_map_roads(path, zoom=14):
    """The base map's `transportation` lines at `zoom`: (properties, [[lon, lat], ...])."""
    import mapbox_vector_tile
    pm = open(path, 'rb').read()

    def u64(offset):
        return struct.unpack_from('<Q', pm, offset)[0]
    root, root_length, leaves, tiles = u64(8), u64(16), u64(40), u64(56)

    def plain(data):
        return gzip.decompress(data) if data[:2] == b'\x1f\x8b' else data

    def directory(offset, length):
        read, _ = varint_reader(plain(pm[offset:offset + length]))
        count = read()
        ids, last = [], 0
        for _ in range(count):
            last += read()
            ids.append(last)
        runs = [read() for _ in range(count)]
        lengths = [read() for _ in range(count)]
        offsets = []
        for k in range(count):
            value = read()
            offsets.append(offsets[-1] + lengths[k - 1] if value == 0 and k > 0 else value - 1)
        return list(zip(ids, runs, lengths, offsets))

    def tile_id(z, x, y):
        first, d, s = ((1 << (2 * z)) - 1) // 3, 0, (1 << z) >> 1
        while s > 0:
            rx, ry = int(x & s > 0), int(y & s > 0)
            d += s * s * ((3 * rx) ^ ry)
            if ry == 0:
                if rx == 1:
                    x, y = s - 1 - x, s - 1 - y
                x, y = y, x
            s >>= 1
        return first + d
    known = {}

    def tile(number):
        offset, length = root, root_length
        for _ in range(4):
            if (offset, length) not in known:
                known[(offset, length)] = directory(offset, length)
            entries = known[(offset, length)]
            low, high, hit = 0, len(entries) - 1, None
            while low <= high:
                middle = (low + high) // 2
                if entries[middle][0] <= number:
                    hit, low = entries[middle], middle + 1
                else:
                    high = middle - 1
            if hit is None:
                return None
            first, run, size, at = hit
            if run == 0:
                offset, length = leaves + at, size
                continue
            return plain(pm[tiles + at:tiles + at + size]) if number < first + run else None
    n = 1 << zoom

    def column(lon):
        return int((lon + 180) / 360 * n)

    def row(lat):
        return int((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n)
    roads = []
    for x in range(column(EXTENT[0]), column(EXTENT[2]) + 1):
        for y in range(row(EXTENT[3]), row(EXTENT[1]) + 1):
            data = tile(tile_id(zoom, x, y))
            layer = mapbox_vector_tile.decode(data, default_options={'y_coord_down': True}).get('transportation') if data else None
            if not layer:
                continue
            extent = layer['extent']
            for feature in layer['features']:
                g = feature['geometry']
                lines = [g['coordinates']] if g['type'] == 'LineString' else g['coordinates'] if g['type'] == 'MultiLineString' else []
                for line in lines:
                    roads.append((feature['properties'], [
                        [(x + p[0] / extent) / n * 360 - 180, math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * (y + p[1] / extent) / n))))]
                        for p in line]))
    return roads


def build(work, pack):
    import numpy as np
    from scipy.ndimage import gaussian_filter, gaussian_filter1d
    from scipy.spatial import cKDTree
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'real-world-population'))
    from build_slope_grid import encode_heights

    cache = os.path.join(work, 'ped.npy')
    if not os.path.exists(cache):
        points = []
        for line in open(os.path.join(work, 'ped.jsonl')):
            record = json.loads(line)
            if record[1] != 1 or record[2] not in KINDS:
                continue
            p = np.array(record[-1])
            s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]
            t = np.arange(0, s[-1] + 1e-6, 3.0) if s[-1] > 3 else np.array([0, s[-1]])
            points.append(np.c_[np.interp(t, s, p[:, 0]), np.interp(t, s, p[:, 1]), np.interp(t, s, p[:, 2])])
        np.save(cache, np.vstack(points))
    surveyed = np.load(cache).astype(np.float64)
    tree = cKDTree(surveyed[:, :2])
    print('surveyed points', len(surveyed))

    ground, north, west, cell = heights_grid(os.path.join(pack, 'heights.dat'))
    # The game levels its ground about as much (decision 737).
    ground = ground + np.clip(gaussian_filter(ground, 2.0, truncate=1.5) - ground, -3, 3)

    def ground_at(lat, lon):
        r, c = (north - lat) / cell - 0.5, (lon - west) / cell - 0.5
        r0 = np.clip(np.floor(r).astype(int), 0, ground.shape[0] - 2)
        c0 = np.clip(np.floor(c).astype(int), 0, ground.shape[1] - 2)
        fr, fc = r - r0, c - c0
        return (ground[r0, c0] * (1 - fr) * (1 - fc) + ground[r0, c0 + 1] * (1 - fr) * fc
                + ground[r0 + 1, c0] * fr * (1 - fc) + ground[r0 + 1, c0 + 1] * fr * fc)

    middle = math.radians((EXTENT[1] + EXTENT[3]) / 2)
    east_metres, north_metres = 111320 * math.cos(middle), 110574
    rows, columns = round((EXTENT[3] - EXTENT[1]) / CELL), round((EXTENT[2] - EXTENT[0]) / CELL)
    # What each road sample would draw: cell, distance from the line,
    # target, weight; and the samples with no target (the fade's ends).
    drawn = {name: [] for name in ('cell', 'away', 'target', 'fade')}
    bare, covered_length, length = [], 0.0, 0.0
    reach = 8
    for properties, line in base_map_roads(os.path.join(pack, 'basemap.pmtiles')):
        kind, structure = properties.get('class'), properties.get('brunnel')
        lonlat = np.array(line)
        m = np.c_[lonlat[:, 0] * east_metres, lonlat[:, 1] * north_metres]
        if structure or kind not in HALF:
            # Only where it meets the ground: its two ends.
            if kind in HALF or kind == 'motorway':
                bare.extend([m[0], m[-1]] if structure else list(m))
            continue
        s = np.r_[0, np.cumsum(np.hypot(*np.diff(m, axis=0).T))]
        if s[-1] < STEP:
            continue
        t = np.arange(0, s[-1] + STEP / 2, STEP)
        x, y = np.interp(t, s, m[:, 0]), np.interp(t, s, m[:, 1])
        lon, lat = x / east_metres, y / north_metres
        length += s[-1]
        half = HALF[kind]
        e, n = hk80(lat, lon)
        level = np.array([np.median(surveyed[near, 2]) if near else np.nan for near in tree.query_ball_point(np.c_[e, n], half + 6)])
        has = np.isfinite(level)
        # Gaps of up to 60 m bridged; longer ones and the ends stay bare.
        index = np.arange(len(t))
        if has.any():
            known = index[has]
            before = known[np.clip(np.searchsorted(known, index, side='right') - 1, 0, len(known) - 1)]
            after = known[np.clip(np.searchsorted(known, index), 0, len(known) - 1)]
            inside = (before <= index) & (after >= index) & ((after - before) * STEP <= 60)
            level = np.where(inside, np.interp(index, known, level[has]), np.nan)
            has = inside
        if has.sum() * STEP < 30:
            bare.extend(np.c_[x, y])
            continue
        bare.extend(np.c_[x, y][~has])
        covered_length += has.sum() * STEP
        filled = np.interp(index, index[has], level[has])
        width = max(1, round(30 / STEP))
        filled = np.convolve(np.pad(filled, (width // 2, width // 2), mode='edge'), np.ones(width) / width, mode='valid')[:len(t)]
        dx, dy = np.gradient(x), np.gradient(y)
        norm = np.hypot(dx, dy) + 1e-9
        across = np.arange(-half, half + 0.1, 1.5)
        bed = np.max([ground_at((y + o * dx / norm) / north_metres, (x - o * dy / norm) / east_metres) for o in across], axis=0) - 0.15
        over = bed - filled
        smooth = gaussian_filter1d(over, 30 / STEP, mode='nearest')
        spread = np.sqrt(gaussian_filter1d((over - smooth) ** 2, 30 / STEP, mode='nearest'))
        target = filled + smooth + spread
        # Fades to nothing at the ends of what is surveyed.
        ends = np.flatnonzero(~has)
        fade = np.ones(len(t)) if len(ends) == 0 else np.clip(np.abs(index[:, None] - ends[None, :]).min(1) * STEP / FADE, 0, 1)
        radius = half + reach
        span_r, span_c = math.ceil(radius / (CELL * north_metres)), math.ceil(radius / (CELL * east_metres))
        r0, c0 = np.floor((EXTENT[3] - lat) / CELL).astype(int), np.floor((lon - EXTENT[0]) / CELL).astype(int)
        for dr in range(-span_r, span_r + 1):
            for dc in range(-span_c, span_c + 1):
                r, c = r0 + dr, c0 + dc
                away = np.hypot(((c + 0.5) * CELL + EXTENT[0]) * east_metres - x, (EXTENT[3] - (r + 0.5) * CELL) * north_metres - y)
                keep = has & (away <= radius) & (r >= 0) & (r < rows) & (c >= 0) & (c < columns)
                drawn['cell'].append((r * columns + c)[keep])
                drawn['away'].append(away[keep].astype(np.float32))
                drawn['target'].append(target[keep].astype(np.float32))
                drawn['fade'].append(fade[keep].astype(np.float32))
    print('roads on the ground %.0f km, with a surveyed level %.0f km' % (length / 1000, covered_length / 1000))
    cells, away, target, fade = (np.concatenate(drawn[name]) for name in ('cell', 'away', 'target', 'fade'))
    # The nearest line's where several reach a cell.
    order = np.lexsort((away, cells))
    cells, target, fade = cells[order], target[order], fade[order]
    first = np.r_[True, cells[1:] != cells[:-1]]
    cells, target, fade = cells[first], target[first].astype(np.float64), fade[first].astype(np.float64)
    r, c = cells // columns, cells % columns
    x, y = ((c + 0.5) * CELL + EXTENT[0]) * east_metres, (EXTENT[3] - (r + 0.5) * CELL) * north_metres
    # The fade towards the roads with no level.
    if bare:
        far, _ = cKDTree(np.array(bare)).query(np.c_[x, y], distance_upper_bound=FADE + 16)
        fade = np.minimum(fade, np.clip((far - 12) / FADE, 0, 1))
    # Evened out with the cells round it on the same ground (twice):
    # those within 1 m and a 30 % slope of it.
    for _ in range(2):
        total, weight = np.zeros(len(cells)), np.zeros(len(cells))
        for dr in range(-2, 3):
            for dc in range(-2, 3):
                other = (r + dr) * columns + c + dc
                at = np.clip(np.searchsorted(cells, other), 0, len(cells) - 1)
                distance = math.hypot(dr * CELL * north_metres, dc * CELL * east_metres)
                same = (cells[at] == other) & (np.abs(target[at] - target) <= 1 + 0.3 * distance)
                w = np.where(same, math.exp(-distance * distance / (2 * 8.0 ** 2)), 0)
                total += w * target[at]
                weight += w
        target = total / weight
    quarters = np.clip(np.ceil(fade * 4 - 1e-9), 0, 4).astype(int)
    keep = quarters > 0
    grid = np.zeros(rows * columns, dtype=np.int64)
    value = 1 + (np.clip(np.round(target * 10).astype(int) + 2000, 0, 16000) * 4 + quarters - 1)
    grid[cells[keep]] = np.where(value[keep] >= 32768, value[keep] - 65536, value[keep])
    data = encode_heights(grid.reshape(rows, columns), {'north': EXTENT[3], 'west': EXTENT[0], 'cellDegrees': CELL}, magic=b'HKRL')
    with open(os.path.join(pack, 'road_levels.dat'), 'wb') as out:
        out.write(data)
    print('cells', int(keep.sum()), 'bytes', len(data))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('step', choices=('fetch', 'build'))
    parser.add_argument('work')
    parser.add_argument('--pack', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'RailwayGameApp', 'Resources', 'MapPacks', 'hongkong'))
    args = parser.parse_args()
    fetch(args.work) if args.step == 'fetch' else build(args.work, args.pack)
