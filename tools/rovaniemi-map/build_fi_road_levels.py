#!/usr/bin/env python3
"""Rovaniemi's surveyed street levels, for the roads' beds (decision 1221).

    python3 -I tools/rovaniemi-map/build_fi_road_levels.py fetch <work> [--pack <folder>]
    python3 -I tools/rovaniemi-map/build_fi_road_levels.py build <work> [--pack <folder>]

The game's roads sit on the drawn ground, 64 m triangles of whole-metre
corners (decisions 124, 737, 971): on Lapland's slopes and river valleys a
road's long profile bends across every 64 m facet. Väylävirasto's Digiroad
(`dr_tielinkki_hall_lk`, CC BY 4.0, ETRS-TM35FIN / N2000 3D Z with 0.4 m
vertical accuracy) gives surveyed 3D road centrelines, and the National Land
Survey of Finland's 2 m laser-scanned bare-earth DEM (`Korkeusmalli 2 m`,
CC BY 4.0, Kapsi / CSC Paituli mirrors) covers every minor/service street
not covered by Digiroad or near Digiroad transitions.

`fetch` downloads `digiroad_tielinkki.geojson` from the Digiroad OGC WFS
(EPSG:3067) and the required 6 km x 6 km NLS 2 m DEM sheets covering the
pack's roads into `<work>/dem2m/`.

`build` reads the ground roads drawn from `<pack>/basemap.pmtiles` (zoom 14
`transportation` lines without bridge/tunnel), samples every 2 m along each:

1. Surveyed 3D level: median of ground Digiroad points (`silta_alik == 0`,
   `link_tila == 3`, excluding points > 8 m above the 2 m DEM) within the
   road's half width + 6 m, with gaps up to 60 m bridged.
2. Bare-earth fill: bilinearly samples the 2 m DEM tiles on dry land
   (excluding `water.json` water bodies and nodata), smoothly aligned across
   Digiroad transitions via `merge_ped_and_dtm`, with gaps up to 60 m bridged.
3. The combined profile is smoothed over 30 m and written directly as
   `target` (decision 1218 / 1182 vertical retaining walls, no upward bias),
   rasterised at `CELL` degrees (0.00008 deg) and encoded as `STRL` v2
   (0.25 m steps from -100 m up to +3,995.5 m) into `<pack>/road_levels.dat`,
   then refreshes `<pack>/pack.json`.

Needs numpy, scipy, mapbox-vector-tile, tifffile, and imagecodecs.
"""
import argparse
import glob
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'real-world-population'))
sys.path.insert(0, os.path.join(HERE, '..', 'hk-map'))

import build_hk_road_levels as hk  # noqa: E402
import build_slope_grid  # noqa: E402

EXTENT = (25.2, 66.3, 27.6, 66.8)  # west, south, east, north
CELL = 0.00008
STEP = hk.STEP
FADE = hk.FADE
HALF = hk.HALF

TM35_MERIDIAN = 27.0
TM35_SCALE = 0.9996
TM35_EASTING = 500_000.0

ROWS = 'KLMNPQRSTUVWX'
ROW_SOUTH, COLUMN_WEST, FIRST_COLUMN = 6_570_000, -76_000, 2
PARENT_EAST, PARENT_NORTH = 24_000, 12_000
SHEET_EAST, SHEET_NORTH = 6_000, 6_000
DEM_STEP = 2.0
DEM_NODATA = -1000.0

DIGIROAD_WFS = 'https://avoinapi.vaylapilvi.fi/vaylatiedot/digiroad/ows'
DIGIROAD_LAYER = 'digiroad:dr_tielinkki_hall_lk'
DEM2M_URLS = (
    'https://kartat.kapsi.fi/files/korkeusmalli/hila_2m/etrs-tm35fin-n2000/{a}/{b}/{name}.tif',
    'https://www.nic.funet.fi/index/geodata/mml/dem2m/2008_latest/{a}/{b}/{name}.tif',
)


def tm35(latitudes, longitudes):
    """ETRS-TM35FIN eastings and northings of WGS84 degrees (GRS 80)."""
    easting, northing = build_slope_grid.tm2(latitudes, longitudes, TM35_MERIDIAN)
    ratio = TM35_SCALE / build_slope_grid.TM2_SCALE
    return TM35_EASTING + (easting - build_slope_grid.TM2_EASTING) * ratio, northing * ratio


def dem2m_sheet(east, north):
    """Return `(sheet_name, west, north)` for the 6 km x 6 km NLS 2 m DEM sheet."""
    row, column = int((north - ROW_SOUTH) // 96_000), int((east - COLUMN_WEST) // 192_000)
    name = ROWS[row] + str(column + FIRST_COLUMN)
    west, south = COLUMN_WEST + column * 192_000, ROW_SOUTH + row * 96_000
    width, height = 192_000, 96_000
    for _ in range(3):
        width, height = width // 2, height // 2
        right, upper = east >= west + width, north >= south + height
        name += str(1 + (2 if right else 0) + (1 if upper else 0))
        west, south = west + (width if right else 0), south + (height if upper else 0)
    col2 = int((east - west) // SHEET_EAST)
    row2 = int((north - south) // SHEET_NORTH)
    sub = 'ABCDEFGH'[col2 * 2 + row2]
    sub_west = west + col2 * SHEET_EAST
    sub_north = south + (row2 + 1) * SHEET_NORTH
    return name + sub, float(sub_west), float(sub_north)


def required_dem2m_sheets(pack):
    """Identify all 6 km x 6 km 2 m DEM sheets touched by the pack's ground roads."""
    import numpy as np
    hk.EXTENT = EXTENT
    needed = set()
    for properties, line in hk.base_map_roads(os.path.join(pack, 'basemap.pmtiles')):
        if properties.get('brunnel') or properties.get('class') not in HALF:
            continue
        pts = np.asarray(line, dtype=np.float64)
        east, north = tm35(pts[:, 1], pts[:, 0])
        for e, n in zip(east, north):
            needed.add(dem2m_sheet(float(e), float(n))[0])
    return sorted(needed)


def fetch(work, pack):
    """Fetch Digiroad 3D links (EPSG:3067) and required NLS 2 m DEM GeoTIFFs."""
    import numpy as np
    os.makedirs(work, exist_ok=True)
    geojson_path = os.path.join(work, 'digiroad_tielinkki.geojson')
    if not os.path.exists(geojson_path):
        lat = np.array([EXTENT[1], EXTENT[1], EXTENT[3], EXTENT[3]], dtype=np.float64)
        lon = np.array([EXTENT[0], EXTENT[2], EXTENT[0], EXTENT[2]], dtype=np.float64)
        e, n = tm35(lat, lon)
        bbox = f'{e.min() - 1000:.0f},{n.min() - 1000:.0f},{e.max() + 1000:.0f},{n.max() + 1000:.0f},EPSG:3067'
        features = []
        start = 0
        page_size = 5000
        while True:
            query = urllib.parse.urlencode({
                'service': 'WFS',
                'version': '2.0.0',
                'request': 'GetFeature',
                'typeNames': DIGIROAD_LAYER,
                'outputFormat': 'application/json',
                'srsName': 'EPSG:3067',
                'bbox': bbox,
                'count': page_size,
                'startIndex': start,
            })
            url = DIGIROAD_WFS + '?' + query
            for attempt in range(5):
                try:
                    page = json.load(urllib.request.urlopen(url, timeout=180))
                    batch = page.get('features', [])
                    break
                except Exception as exc:
                    print('retry digiroad', attempt, exc, file=sys.stderr)
                    time.sleep(2 ** attempt)
            else:
                raise SystemExit('Digiroad WFS did not answer.')
            if not batch:
                break
            features.extend(batch)
            start += len(batch)
            print('digiroad', start, file=sys.stderr, flush=True)
            if len(batch) < page_size:
                break
        with open(geojson_path, 'w', encoding='utf-8') as f:
            json.dump({'type': 'FeatureCollection', 'features': features}, f, separators=(',', ':'))

    dem_dir = os.path.join(work, 'dem2m')
    os.makedirs(dem_dir, exist_ok=True)
    sheets = required_dem2m_sheets(pack)
    for idx, name in enumerate(sheets, start=1):
        out_path = os.path.join(dem_dir, name + '.tif')
        if os.path.exists(out_path):
            continue
        for template in DEM2M_URLS:
            url = template.format(a=name[:2], b=name[:3], name=name)
            try:
                for attempt in range(3):
                    try:
                        with urllib.request.urlopen(url, timeout=120) as resp:
                            data = resp.read()
                        with open(out_path, 'wb') as f:
                            f.write(data)
                        break
                    except (urllib.error.URLError, OSError):
                        time.sleep(2 ** attempt)
                else:
                    continue
                break
            except Exception:
                continue
        else:
            print(f'warning: missing {name}.tif on mirrors', file=sys.stderr)
            continue
        print(f'dem2m {idx}/{len(sheets)} {name}', file=sys.stderr, flush=True)


def load_digiroad_points(work):
    """Load or build ground 3D Digiroad sample points `(N, 3)` `[E, N, Z]`."""
    import numpy as np
    cache = os.path.join(work, 'digiroad_ground_pts.npy')
    if os.path.exists(cache):
        return np.load(cache).astype(np.float64)
    geojson_path = os.path.join(work, 'digiroad_tielinkki.geojson')
    if not os.path.exists(geojson_path):
        raise SystemExit(f'Missing {geojson_path}; run fetch first.')
    with open(geojson_path, encoding='utf-8') as f:
        data = json.load(f)
    points = []
    for feat in data.get('features', []):
        props = feat.get('properties', {})
        if props.get('silta_alik') != 0 or props.get('link_tila') != 3:
            continue
        # Exclude cycle/pedestrian paths (toiminn_lk 8, linkkityyp 8), forest tracks (linkkityyp 12),
        # and ferry/unclassified links (9, 13, 99) so underpasses/footbridges never pull vehicle roads.
        if props.get('toiminn_lk') in (8, 9, 99) or props.get('linkkityyp') in (8, 12, 13, 99):
            continue
        geom = feat.get('geometry') or {}
        lines = [geom.get('coordinates')] if geom.get('type') == 'LineString' else geom.get('coordinates', [])
        for coords in lines:
            if not coords or len(coords[0]) < 3:
                continue
            p = np.asarray(coords, dtype=np.float64)
            s = np.r_[0.0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]
            t = np.arange(0.0, s[-1] + 1e-6, 3.0) if s[-1] > 3.0 else np.array([0.0, s[-1]])
            points.append(np.c_[np.interp(t, s, p[:, 0]), np.interp(t, s, p[:, 1]), np.interp(t, s, p[:, 2])])
    arr = np.vstack(points) if points else np.zeros((0, 3), dtype=np.float64)
    np.save(cache, arr)
    return arr


def index_dem2m_tiles(dem_dir):
    """Index `dem2m/*.tif` bounds `(west, top, rows, cols, path)` without loading pixels."""
    import tifffile
    tiles = []
    for path in sorted(glob.glob(os.path.join(dem_dir, '*.tif'))):
        with tifffile.TiffFile(path) as tf:
            page = tf.pages[0]
            tie = page.tags['ModelTiepointTag'].value
            rows, cols = page.shape
            tiles.append((float(tie[3]), float(tie[4]), rows, cols, path))
    return tiles


def sample_dem2m_tiles(tiles, east, north, valid_mask=None):
    """Bilinearly sample 2 m DEM tiles at `(east, north)`, tile by tile (<50 MB RAM)."""
    import numpy as np
    import tifffile

    out = np.full(len(east), np.nan, dtype=np.float64)
    active = np.ones(len(east), dtype=bool) if valid_mask is None else np.asarray(valid_mask, dtype=bool)
    if not active.any() or not tiles:
        return out

    idx_active = np.flatnonzero(active)
    e_act, n_act = east[idx_active], north[idx_active]

    for west, top, rows, cols, path in tiles:
        max_e = west + (cols - 1) * DEM_STEP
        min_n = top - (rows - 1) * DEM_STEP
        in_tile = (e_act >= west) & (e_act <= max_e) & (n_act <= top) & (n_act >= min_n)
        if not in_tile.any():
            continue
        arr = tifffile.imread(path)
        sub_idx = idx_active[in_tile]
        c = (east[sub_idx] - west) / DEM_STEP
        r = (top - north[sub_idx]) / DEM_STEP
        r0 = np.minimum(np.floor(r).astype(np.int64), rows - 2)
        c0 = np.minimum(np.floor(c).astype(np.int64), cols - 2)
        fr, fc = r - r0, c - c0
        total = np.zeros(len(sub_idx), dtype=np.float64)
        weight = np.zeros(len(sub_idx), dtype=np.float64)
        for dr, dc, w in ((0, 0, (1 - fr) * (1 - fc)), (0, 1, (1 - fr) * fc), (1, 0, fr * (1 - fc)), (1, 1, fr * fc)):
            val = arr[r0 + dr, c0 + dc].astype(np.float64)
            ok = np.isfinite(val) & (val > DEM_NODATA)
            total += np.where(ok, val * w, 0.0)
            weight += np.where(ok, w, 0.0)
        sampled = np.where(weight > 0.25, total / np.maximum(weight, 1e-6), np.nan)
        # Keep the first valid value if tiles overlap by a boundary pixel.
        fill = np.isnan(out[sub_idx]) & np.isfinite(sampled)
        out[sub_idx[fill]] = sampled[fill]
    return out


def refresh_manifest(pack, has_dem):
    """Update `pack.json` byte sizes and `road_levels.dat` sources without requiring osmium."""
    path = os.path.join(pack, 'pack.json')
    if not os.path.exists(path):
        return
    with open(path, encoding='utf-8') as f:
        manifest = json.load(f)
    files = manifest.setdefault('files', {})
    sources = {
        'the 3D centrelines along each street (Digiroad)': 'Väylävirasto / Digiroad',
        'which roads are drawn': 'OpenStreetMap',
    }
    if has_dem:
        sources['the 2 m elevation model along streets outside Digiroad'] = 'National Land Survey of Finland'
    sources['the smoothing, the 0.00008 degree cells and the fade'] = 'this project'
    files['road_levels.dat'] = {
        'bytes': os.path.getsize(os.path.join(pack, 'road_levels.dat')),
        'sources': sources,
    }
    # Preserve key order cleanly (sorted file keys, matching write_manifest).
    manifest['files'] = {k: files[k] for k in sorted(files)}
    licences = manifest.setdefault('licences', {})
    licences['Väylävirasto / Digiroad'] = 'Source: Väylävirasto (Finnish Transport Infrastructure Agency) / Digiroad, CC BY 4.0'
    if has_dem:
        nls_parts = []
        if 'heights.dat' in files:
            nls_parts.append('Elevation model 10 m, 08/2023')
        nls_parts.append('Elevation model 2 m, 08/2023')
        if 'buildings.pmtiles' in files:
            nls_parts.append('Topographic Database and Buildings 3D (2022)')
        licences['National Land Survey of Finland'] = 'National Land Survey of Finland, ' + ', '.join(nls_parts) + ', CC BY 4.0'
    manifest['bytes'] = sum(entry['bytes'] for entry in manifest['files'].values())
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')


def build(work, pack):
    """Build `STRL` v2 `road_levels.dat` in `pack` from `<work>` Digiroad + 2 m DEM."""
    import numpy as np
    from scipy.spatial import cKDTree

    surveyed = load_digiroad_points(work)
    print('digiroad points', len(surveyed))

    dem_dir = os.path.join(work, 'dem2m')
    tiles = index_dem2m_tiles(dem_dir) if os.path.isdir(dem_dir) else []
    print('indexed 2 m DEM tiles', len(tiles))

    if tiles and len(surveyed):
        dem_p = sample_dem2m_tiles(tiles, surveyed[:, 0], surveyed[:, 1])
        off_ground = np.isfinite(dem_p) & (((surveyed[:, 2] - dem_p) > 3.0) | ((surveyed[:, 2] - dem_p) < -2.5))
        if off_ground.any():
            surveyed = surveyed[~off_ground]
            print('filtered off-ground Digiroad points (> DEM + 3 m or < DEM - 2.5 m):', int(off_ground.sum()))

    tree = cKDTree(surveyed[:, :2])

    w_mask = None
    w_north = w_west = w_cell = 0.0
    w_rows = w_cols = 0
    water_path = os.path.join(pack, 'water.json')
    if os.path.exists(water_path):
        w_data = json.load(open(water_path, encoding='utf-8'))
        w_mask = build_slope_grid.water_mask(w_data)
        w_north, w_west, w_cell = w_data['north'], w_data['west'], w_data['cellDegrees']
        w_rows, w_cols = w_mask.shape

    hk.EXTENT = EXTENT
    middle = math.radians((EXTENT[1] + EXTENT[3]) / 2)
    east_metres, north_metres = 111320 * math.cos(middle), 110574
    rows, columns = round((EXTENT[3] - EXTENT[1]) / CELL), round((EXTENT[2] - EXTENT[0]) / CELL)

    drawn = {name: [] for name in ('cell', 'away', 'target', 'fade')}
    bare, digi_length, dem_length, covered_length, length = [], 0.0, 0.0, 0.0, 0.0
    reach = 4
    by_half = {}
    for properties, line in hk.base_map_roads(os.path.join(pack, 'basemap.pmtiles')):
        kind, structure = properties.get('class'), properties.get('brunnel')
        lonlat = np.array(line)
        m = np.c_[lonlat[:, 0] * east_metres, lonlat[:, 1] * north_metres]
        if structure or kind not in HALF:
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
        e, n = tm35(lat, lon)
        by_half.setdefault(half, []).append((x, y, lon, lat, e, n, float(s[-1])))

    # Sample 2 m DEM across all road sample points in a single tile-by-tile pass.
    all_samples = []
    for half, group in by_half.items():
        for x, y, lon, lat, e, n, road_len in group:
            if w_mask is not None:
                wr = np.clip(np.floor((w_north - lat) / w_cell).astype(np.int64), 0, w_rows - 1)
                wc = np.clip(np.floor((lon - w_west) / w_cell).astype(np.int64), 0, w_cols - 1)
                in_grid = (lat <= w_north) & (lat > w_north - w_rows * w_cell) & (lon >= w_west) & (lon < w_west + w_cols * w_cell)
                is_water = in_grid & w_mask[wr, wc]
            else:
                is_water = np.zeros(len(lat), dtype=bool)
            all_samples.append((e, n, ~is_water))
    if tiles and all_samples:
        cat_e = np.concatenate([s[0] for s in all_samples])
        cat_n = np.concatenate([s[1] for s in all_samples])
        cat_dry = np.concatenate([s[2] for s in all_samples])
        cat_dem = sample_dem2m_tiles(tiles, cat_e, cat_n, cat_dry)
    else:
        cat_dem = None

    z_digi = surveyed[:, 2]
    width = max(1, round(40 / STEP))
    dem_offset = 0
    for half, group in by_half.items():
        pts = np.vstack([np.c_[e, n] for _, _, _, _, e, n, _ in group])
        hits = tree.query_ball_point(pts, half + 6, workers=-1)
        raw_all = np.array([np.median(z_digi[near]) if near else np.nan for near in hits])
        del hits
        pos_in_group = 0
        for x, y, lon, lat, e, n, road_len in group:
            count = len(x)
            digi_raw = raw_all[pos_in_group:pos_in_group + count]
            pos_in_group += count
            digi_level, digi_has = hk.bridge_gaps(digi_raw)
            if cat_dem is not None:
                dem_raw = cat_dem[dem_offset:dem_offset + count]
                dem_offset += count
                dem_level, dem_has = hk.bridge_gaps(dem_raw)
                level, has = hk.merge_ped_and_dtm(digi_level, digi_has, dem_level, dem_has)
            else:
                level, has = digi_level, digi_has

            enough = has.any() and ((road_len < 30 and has.mean() >= 0.5) or has.sum() * STEP >= 30)
            if not enough:
                bare.extend(np.c_[x, y])
                continue
            bare.extend(np.c_[x, y][~has])
            digi_length += (has & digi_has).sum() * STEP
            dem_length += (has & ~digi_has).sum() * STEP
            covered_length += has.sum() * STEP
            index = np.arange(count)
            filled = np.interp(index, index[has], level[has])
            target = np.convolve(np.pad(filled, (width // 2, width // 2), mode='edge'), np.ones(width) / width, mode='valid')[:count]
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

    print('roads on the ground %.1f km, covered %.1f km (Digiroad 3D %.1f km, 2 m DEM %.1f km)' % (
        length / 1000, covered_length / 1000, digi_length / 1000, dem_length / 1000))
    cells, away, target, fade = (np.concatenate(drawn[name]) for name in ('cell', 'away', 'target', 'fade'))
    order = np.lexsort((away, cells))
    cells, target, fade = cells[order], target[order], fade[order]
    first = np.r_[True, cells[1:] != cells[:-1]]
    cells, target, fade = cells[first], target[first].astype(np.float64), fade[first].astype(np.float64)
    r, c = cells // columns, cells % columns
    x, y = ((c + 0.5) * CELL + EXTENT[0]) * east_metres, (EXTENT[3] - (r + 0.5) * CELL) * north_metres
    if bare:
        far, _ = cKDTree(np.array(bare)).query(np.c_[x, y], distance_upper_bound=FADE + 16)
        fade = np.minimum(fade, np.clip((far - 12) / FADE, 0, 1))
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
    step = np.clip(np.round((target + 100.0) * 4).astype(int), 0, 16_382)
    value = 1 + step * 4 + (quarters - 1)
    grid[cells[keep]] = np.where(value[keep] >= 32768, value[keep] - 65536, value[keep])
    data = build_slope_grid.encode_heights(
        grid.reshape(rows, columns),
        {'north': EXTENT[3], 'west': EXTENT[0], 'cellDegrees': CELL},
        magic=b'STRL',
        version=2,
    )
    out_dat = os.path.join(pack, 'road_levels.dat')
    with open(out_dat, 'wb') as out:
        out.write(data)
    refresh_manifest(pack, bool(tiles))
    print('cells', int(keep.sum()), 'bytes', len(data))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('step', choices=('fetch', 'build'))
    parser.add_argument('work')
    parser.add_argument('--pack', default=os.path.join(HERE, '..', '..', 'RailwayGameApp', 'Resources', 'MapPacks', 'rovaniemi'))
    args = parser.parse_args()
    fetch(args.work, args.pack) if args.step == 'fetch' else build(args.work, args.pack)
