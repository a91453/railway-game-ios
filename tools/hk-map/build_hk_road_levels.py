#!/usr/bin/env python3
"""Hong Kong's surveyed street levels, for the roads' beds (decisions 1176, 1218).

    python3 -I tools/hk-map/build_hk_road_levels.py fetch <work>
    python3 -I tools/hk-map/build_hk_road_levels.py build <work> [--dtm "Digital Terrain Model.tif"] [--pack <folder>]

The game's roads lie on the drawn ground, 64 m triangles of whole-metre
corners (decisions 124, 737, 865): on Hong Kong's slopes a road's long
profile bends at every facet. The Lands Department's 3D Pedestrian Network
(CSDI dataset `landsd_rcd_1637222018065_52265`, layer `PedestrianRoute`,
465,892 lines on the HK1980 Grid, each vertex with its surveyed level in
metres over the Principal Datum) gives the true level of the pavements and
crossings along most streets. `fetch` pages the layer through the portal's
FeatureServer into `<work>/ped.jsonl` (some 100 MB, ten minutes).

`build` reads the roads the game draws (the zoom-14 `transportation` lines
of the pack's `basemap.pmtiles`; no bridge, tunnel or motorway) and, every
2 m along each:

1. the surveyed level: the median of the outdoor footways', service lanes',
   traffic islands', run-ins' and crossings' points (`KINDS`) within the
   road's half width and 6 m, with gaps up to 60 m bridged;
2. with `--dtm` (the Lands Department's 5 m Digital Terrain Model GeoTIFF,
   `DTM_EAST`, `DTM_NORTH`, `DTM_STEP`), samples lacking pedestrian network
   points (steep lanes and rural roads outside the pedestrian network) sample
   the 5 m DTM bilinearly on dry HKSAR land (excluding `-9999` nodata, water
   from `water.json`, and uncovered zero-filled areas outside HK), align
   smoothly across pedestrian-network transitions with zero step, and bridge
   gaps up to 60 m;
3. the combined profile is averaged over 30 m and written directly as `target`
   (decision 1218: decision 1182 cuts up to 10 m and fills up to 8 m with
   vertical retaining walls, removing decision 1176's upward bias over the
   64 m ground).

The targets are drawn into a grid of `CELL` degrees (some 8.9 x 8.2 m)
round each road's line, the nearest road's where two reach a cell, and
evened out between cells whose levels are within a slope of each other
(roads that meet), not across roads at different heights on a hillside. A
target fades over `FADE` metres towards a road with no level (a bridge's
end, a motorway, water or outside HK), where the game's own bed goes on.

Written as `road_levels.dat` in the form of the heights file
(`build_slope_grid.py`'s `encode_heights`, magic `HKRL`): each cell 0
(no target) or `1 + (decimetres + 2000) * 4 + (quarters of weight - 1)`
as a 16-bit pattern, read by `StreetLevelGrid` (GamePresentation).

Needs numpy, scipy, mapbox-vector-tile, and (with `--dtm`) tifffile and
imagecodecs.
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
#: Lands Department 5 m DTM (EPSG:2326, `build_hk_ground_grids.py`).
DTM_EAST, DTM_NORTH, DTM_STEP = 800_000.0, 848_000.0, 5.0
DTM_NODATA = -9999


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


def load_dtm(dtm_path):
    """Load Lands Department 5 m DTM GeoTIFF and build a 100 m coverage mask
    (True on HKSAR land within 300 m of non-zero DTM, False in Shenzhen / sea)."""
    import numpy as np
    import tifffile
    from scipy.ndimage import binary_dilation

    dtm = tifffile.imread(dtm_path)
    nz = (dtm != DTM_NODATA) & (dtm != 0)
    bh, bw = dtm.shape[0] // 20, dtm.shape[1] // 20
    coarse = nz[:bh * 20, :bw * 20].reshape(bh, 20, bw, 20).any(axis=(1, 3))
    covered = binary_dilation(coarse, structure=np.ones((7, 7), dtype=bool))
    return dtm, covered


def dtm_at(dtm, covered, e, n, is_water):
    """Bilinearly sample 5 m DTM at HK1980 `(e, n)`, excluding nodata, water and
    uncovered regions outside HK."""
    import numpy as np

    dtm_rows, dtm_cols = dtm.shape
    cov_rows, cov_cols = covered.shape
    c = (e - DTM_EAST) / DTM_STEP
    r = (DTM_NORTH - n) / DTM_STEP
    inside = (r >= 0) & (r <= dtm_rows - 1) & (c >= 0) & (c <= dtm_cols - 1) & (~is_water)
    out = np.full(len(e), np.nan, dtype=np.float64)
    if not inside.any():
        return out
    ri, ci = r[inside], c[inside]
    r0 = np.minimum(np.floor(ri).astype(np.int64), dtm_rows - 2)
    c0 = np.minimum(np.floor(ci).astype(np.int64), dtm_cols - 2)
    fr, fc = ri - r0, ci - c0
    cov = covered[np.minimum(r0 // 20, cov_rows - 1), np.minimum(c0 // 20, cov_cols - 1)]
    total = np.zeros(len(ri), dtype=np.float64)
    weight = np.zeros(len(ri), dtype=np.float64)
    for dr, dc, w in ((0, 0, (1 - fr) * (1 - fc)), (0, 1, (1 - fr) * fc), (1, 0, fr * (1 - fc)), (1, 1, fr * fc)):
        val = dtm[r0 + dr, c0 + dc]
        ok = (val != DTM_NODATA) & cov
        total += np.where(ok, val.astype(np.float64) * w, 0.0)
        weight += np.where(ok, w, 0.0)
    out[inside] = np.where(weight > 0.25, total / np.maximum(weight, 1e-6), np.nan)
    return out


def bridge_gaps(level, max_gap_m=60.0):
    """Bridge interior gaps up to `max_gap_m` along a sampled road profile."""
    import numpy as np

    has = np.isfinite(level)
    if not has.any():
        return level, has
    index = np.arange(len(level))
    known = index[has]
    before = known[np.clip(np.searchsorted(known, index, side='right') - 1, 0, len(known) - 1)]
    after = known[np.clip(np.searchsorted(known, index), 0, len(known) - 1)]
    inside = (before <= index) & (after >= index) & ((after - before) * STEP <= max_gap_m)
    return np.where(inside, np.interp(index, known, level[has]), np.nan), inside


def merge_ped_and_dtm(ped_level, ped_has, dtm_level, dtm_has):
    """Merge 3D Pedestrian Network and 5 m DTM profiles, keeping pedestrian
    network where available and smoothly aligning DTM across transitions."""
    import numpy as np

    has = ped_has | dtm_has
    if not ped_has.any():
        return np.where(dtm_has, dtm_level, np.nan), has
    if not (dtm_has & ~ped_has).any():
        return np.where(ped_has, ped_level, np.nan), has
    both = ped_has & dtm_has
    if not both.any():
        return np.where(ped_has, ped_level, np.where(dtm_has, dtm_level, np.nan)), has
    index = np.arange(len(ped_level))
    b_idx = np.flatnonzero(both)
    b_diff = np.clip(ped_level[b_idx] - dtm_level[b_idx], -8.0, 8.0)
    interp_diff = np.interp(index, b_idx, b_diff)
    pos = np.searchsorted(b_idx, index)
    d_left = np.where(pos > 0, (index - b_idx[np.maximum(pos - 1, 0)]) * STEP, np.inf)
    d_right = np.where(pos < len(b_idx), (b_idx[np.minimum(pos, len(b_idx) - 1)] - index) * STEP, np.inf)
    dist_m = np.minimum(d_left, d_right)
    in_short_gap = (pos > 0) & (pos < len(b_idx)) & ((b_idx[np.minimum(pos, len(b_idx) - 1)] - b_idx[np.maximum(pos - 1, 0)]) * STEP <= 160)
    offset = np.where(in_short_gap, interp_diff, interp_diff * np.exp(-dist_m / 40.0))
    merged = np.where(ped_has, ped_level, np.where(dtm_has, dtm_level + offset, np.nan))
    return merged, has


def refresh_manifest(pack, has_dtm):
    """Update `pack.json` byte sizes and `road_levels.dat` sources without requiring osmium."""
    path = os.path.join(pack, 'pack.json')
    if not os.path.exists(path):
        return
    with open(path, encoding='utf-8') as f:
        manifest = json.load(f)
    files = manifest.get('files', {})
    if 'road_levels.dat' in files:
        files['road_levels.dat']['bytes'] = os.path.getsize(os.path.join(pack, 'road_levels.dat'))
        sources = {
            'the levels of the pavements and crossings along each street': 'Lands Department 3D Pedestrian Network',
            'which roads are drawn': 'OpenStreetMap',
        }
        if has_dtm:
            sources['the 5 m terrain model along streets outside the pedestrian network'] = 'Lands Department DTM'
        sources['the smoothing, the 0.00008 degree cells and the fade'] = 'this project'
        files['road_levels.dat']['sources'] = sources
        manifest['bytes'] = sum(entry['bytes'] for entry in files.values())
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')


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


def build(work, pack, dtm_path=None):
    import numpy as np
    from scipy.spatial import cKDTree
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'real-world-population'))
    from build_slope_grid import encode_heights, water_mask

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
    print('surveyed points', len(surveyed))

    dtm = covered_dtm = w_mask = None
    w_north = w_west = w_cell = 0.0
    w_rows = w_cols = 0
    if dtm_path:
        dtm, covered_dtm = load_dtm(dtm_path)
        water_path = os.path.join(pack, 'water.json')
        if os.path.exists(water_path):
            w_data = json.load(open(water_path, encoding='utf-8'))
            w_mask = water_mask(w_data)
            w_north, w_west, w_cell = w_data['north'], w_data['west'], w_data['cellDegrees']
            w_rows, w_cols = w_mask.shape
        print('loaded 5 m DTM', dtm.shape)
        # Drop elevated skywalks/podium decks (> 8 m above the 5 m DTM) so
        # pedestrian overpasses do not pull ground roads underneath into the air.
        c_p = (surveyed[:, 0] - DTM_EAST) / DTM_STEP
        r_p = (DTM_NORTH - surveyed[:, 1]) / DTM_STEP
        inb = (r_p >= 0) & (r_p < dtm.shape[0]) & (c_p >= 0) & (c_p < dtm.shape[1])
        ri = np.clip(np.rint(r_p).astype(np.int64), 0, dtm.shape[0] - 1)
        ci = np.clip(np.rint(c_p).astype(np.int64), 0, dtm.shape[1] - 1)
        dtm_p = dtm[ri, ci]
        cov_p = covered_dtm[np.minimum(ri // 20, covered_dtm.shape[0] - 1), np.minimum(ci // 20, covered_dtm.shape[1] - 1)]
        elevated = inb & (dtm_p != DTM_NODATA) & cov_p & ((surveyed[:, 2] - dtm_p) > 8.0)
        if elevated.any():
            surveyed = surveyed[~elevated]
            print('filtered elevated pedestrian points (> DTM + 8 m):', int(elevated.sum()))

    tree = cKDTree(surveyed[:, :2])

    middle = math.radians((EXTENT[1] + EXTENT[3]) / 2)
    east_metres, north_metres = 111320 * math.cos(middle), 110574
    rows, columns = round((EXTENT[3] - EXTENT[1]) / CELL), round((EXTENT[2] - EXTENT[0]) / CELL)
    # What each road sample would draw: cell, distance from the line,
    # target, weight; and the samples with no target (the fade's ends).
    drawn = {name: [] for name in ('cell', 'away', 'target', 'fade')}
    bare, ped_length, dtm_length, covered_length, length = [], 0.0, 0.0, 0.0, 0.0
    reach = 8
    by_half = {}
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
        by_half.setdefault(half, []).append((x, y, lon, lat, e, n, float(s[-1])))

    z_ped = surveyed[:, 2]
    width = max(1, round(30 / STEP))
    for half, group in by_half.items():
        pts = np.vstack([np.c_[e, n] for _, _, _, _, e, n, _ in group])
        hits = tree.query_ball_point(pts, half + 6, workers=-1)
        raw_all = np.array([np.median(z_ped[near]) if near else np.nan for near in hits])
        del hits
        pos_in_group = 0
        for x, y, lon, lat, e, n, road_len in group:
            count = len(x)
            ped_raw = raw_all[pos_in_group:pos_in_group + count]
            pos_in_group += count
            ped_level, ped_has = bridge_gaps(ped_raw)
            if dtm is not None:
                if w_mask is not None:
                    wr = np.clip(np.floor((w_north - lat) / w_cell).astype(np.int64), 0, w_rows - 1)
                    wc = np.clip(np.floor((lon - w_west) / w_cell).astype(np.int64), 0, w_cols - 1)
                    in_grid = (lat <= w_north) & (lat > w_north - w_rows * w_cell) & (lon >= w_west) & (lon < w_west + w_cols * w_cell)
                    is_water = in_grid & w_mask[wr, wc]
                else:
                    is_water = np.zeros(count, dtype=bool)
                dtm_raw = dtm_at(dtm, covered_dtm, e, n, is_water)
                dtm_level, dtm_has = bridge_gaps(dtm_raw)
                level, has = merge_ped_and_dtm(ped_level, ped_has, dtm_level, dtm_has)
            else:
                level, has = ped_level, ped_has

            # Keep short (<30 m) tile/intersection stubs when >=50% covered so
            # they do not punch bare fade-out holes into surrounding intersections.
            enough = has.any() and ((road_len < 30 and has.mean() >= 0.5) or has.sum() * STEP >= 30)
            if not enough:
                bare.extend(np.c_[x, y])
                continue
            bare.extend(np.c_[x, y][~has])
            ped_length += (has & ped_has).sum() * STEP
            dtm_length += (has & ~ped_has).sum() * STEP
            covered_length += has.sum() * STEP
            index = np.arange(count)
            filled = np.interp(index, index[has], level[has])
            filled = np.convolve(np.pad(filled, (width // 2, width // 2), mode='edge'), np.ones(width) / width, mode='valid')[:count]
            # Decision 1218: output true smoothed surveyed/DTM profile without decision 1176's upward bias.
            target = filled
            # Fades to nothing at the ends of what is surveyed.
            ends = np.flatnonzero(~has)
            if len(ends) == 0:
                fade = np.ones(count)
            else:
                pos = np.searchsorted(ends, index)
                d_left = np.where(pos > 0, (index - ends[np.maximum(pos - 1, 0)]) * STEP, np.inf)
                d_right = np.where(pos < len(ends), (ends[np.minimum(pos, len(ends) - 1)] - index) * STEP, np.inf)
                fade = np.clip(np.minimum(d_left, d_right) / FADE, 0, 1)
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
    print('roads on the ground %.1f km, covered %.1f km (3D ped %.1f km, 5 m DTM %.1f km)' % (
        length / 1000, covered_length / 1000, ped_length / 1000, dtm_length / 1000))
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
    refresh_manifest(pack, dtm_path is not None)
    print('cells', int(keep.sum()), 'bytes', len(data))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('step', choices=('fetch', 'build'))
    parser.add_argument('work')
    parser.add_argument('--pack', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'RailwayGameApp', 'Resources', 'MapPacks', 'hongkong'))
    parser.add_argument('--dtm', help='optional Lands Department 5 m Digital Terrain Model GeoTIFF to fill streets outside the 3D Pedestrian Network')
    args = parser.parse_args()
    fetch(args.work) if args.step == 'fetch' else build(args.work, args.pack, args.dtm)
