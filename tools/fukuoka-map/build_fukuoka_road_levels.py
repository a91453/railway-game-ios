#!/usr/bin/env python3
"""All-8-prefecture Fukuoka/Kyushu surveyed street levels (`road_levels.dat`, decision 1223).

    python3 -I tools/fukuoka-map/build_fukuoka_road_levels.py build <dem_dir> [--pack <folder>] [--qa-dir <dir>]

Reads ground `transportation` roads from all 8 sub-packs (`fukuoka/basemap.pmtiles` +
`fukuoka-{kagoshima,kumamoto,miyazaki,nagasaki,oita,saga,yamaguchi}/basemap.pmtiles`),
excludes water (`water.json`), samples GSI elevation tiles hierarchically:
  1. 1 m LiDAR (`z17 dem1a_png`) in major urban cores where available,
  2. 5 m DEM (`z15 dem5a_png` -> `dem5b_png` -> `dem5c_png`),
  3. 10 m DEM (`z14 dem_png`) where 5 m is unavailable,
smooths each road's profile over 30 m, fades edges smoothly, applies 2-round 5x5 blend
via `tools/real-world-population/road_levels_grid.py`, encodes sparse `STRL` v2
(`MapPacks/fukuoka/road_levels.dat`), and updates `MapPacks/fukuoka/pack.json`.
"""
import argparse
from collections import OrderedDict
import glob
import json
import math
import os
import struct
import sys
import time
import imagecodecs
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
POP_TOOLS = os.path.join(HERE, '..', 'real-world-population')
HK_TOOLS = os.path.join(HERE, '..', 'hk-map')
sys.path.insert(0, POP_TOOLS)
sys.path.insert(0, HK_TOOLS)

import road_levels_grid as rlg  # noqa: E402

FIVE_LAYERS = ('dem5a_png', 'dem5b_png', 'dem5c_png')
TEN_LAYER = 'dem_png'
ONE_LAYER = 'dem1a_png'
ROAD_SOURCES = {
    'elevations along each street (GSI 1 m / 5 m / 10 m elevation tiles)': 'GSI elevation tiles',
    'which roads are drawn': 'OpenStreetMap',
    'the smoothing, the 0.00008 degree cells and the fade': 'this project',
}


def decode_gsi_png_tile(path):
    """Decode a GSI RGB elevation PNG tile to `(256, 256) float32` metres (`NaN` nodata)."""
    with open(path, 'rb') as f:
        img = imagecodecs.png_decode(f.read())
    r = img[..., 0].astype(np.int32)
    g = img[..., 1].astype(np.int32)
    b = img[..., 2].astype(np.int32)
    u = (r << 16) + (g << 8) + b
    nodata = (u == (1 << 23))
    z = np.where(nodata, np.nan, np.where(u < (1 << 23), u * 0.01, (u - (1 << 24)) * 0.01))
    return z.astype(np.float32)


class GSITileSampler:
    """Fast LRU-cached Web Mercator bilinear sampler over prefetched GSI DEM PNGs."""

    def __init__(self, dem_dir, cache_size=2500):
        self.tile_paths = {}
        with os.scandir(dem_dir) as it:
            for entry in it:
                name = entry.name
                if not name.endswith('.png'):
                    continue
                # Format: <layer>_<z>_<x>_<y>.png (layer itself contains '_')
                stem = name[:-4]
                parts = stem.rsplit('_', 3)
                if len(parts) != 4:
                    continue
                layer, zs, xs, ys = parts
                self.tile_paths[(layer, int(zs), int(xs), int(ys))] = entry.path
        self.cache = OrderedDict()
        self.cache_size = cache_size
        self.tier_counts = {'dem1a': 0, 'dem5': 0, 'dem10': 0, 'missing': 0}

    def _tile(self, key):
        arr = self.cache.get(key)
        if arr is not None:
            self.cache.move_to_end(key)
            return arr
        path = self.tile_paths.get(key)
        if path is None:
            return None
        arr = decode_gsi_png_tile(path)
        self.cache[key] = arr
        if len(self.cache) > self.cache_size:
            self.cache.popitem(last=False)
        return arr

    def _sample_zoom(self, lats, lons, mask, z, layers):
        idx = np.flatnonzero(mask)
        if len(idx) == 0:
            return np.empty(0, dtype=np.float64), np.empty(0, dtype=np.intp), []
        la = lats[idx]
        lo = lons[idx]
        scale = float(1 << z)
        tx = (lo + 180.0) / 360.0 * scale
        lat_rad = np.radians(la)
        ty = (1.0 - np.arcsinh(np.tan(lat_rad)) / math.pi) * 0.5 * scale
        ix = np.floor(tx).astype(np.int64)
        iy = np.floor(ty).astype(np.int64)
        px = np.clip((tx - ix) * 256.0 - 0.5, 0.0, 255.0)
        py = np.clip((ty - iy) * 256.0 - 0.5, 0.0, 255.0)
        x0 = np.floor(px).astype(np.intp)
        y0 = np.floor(py).astype(np.intp)
        x1 = np.minimum(x0 + 1, 255)
        y1 = np.minimum(y0 + 1, 255)
        fx = px - x0
        fy = py - y0

        out = np.full(len(idx), np.nan, dtype=np.float64)
        used_layer = [None] * len(idx)
        tile_code = (ix << 24) | iy
        order = np.argsort(tile_code, kind='mergesort')
        sc = tile_code[order]
        boundaries = np.r_[0, np.flatnonzero(sc[1:] != sc[:-1]) + 1, len(sc)]

        for s, e in zip(boundaries[:-1], boundaries[1:]):
            pos = order[s:e]
            x_t = int(ix[pos[0]])
            y_t = int(iy[pos[0]])
            tile = None
            hit_layer = None
            for layer in layers:
                if (layer, z, x_t, y_t) in self.tile_paths:
                    tile = self._tile((layer, z, x_t, y_t))
                    hit_layer = layer
                    break
            if tile is None:
                continue
            v00 = tile[y0[pos], x0[pos]]
            v01 = tile[y0[pos], x1[pos]]
            v10 = tile[y1[pos], x0[pos]]
            v11 = tile[y1[pos], x1[pos]]
            fxx = fx[pos]
            fyy = fy[pos]
            w00 = (1.0 - fxx) * (1.0 - fyy)
            w01 = fxx * (1.0 - fyy)
            w10 = (1.0 - fxx) * fyy
            w11 = fxx * fyy
            num = np.zeros(len(pos), dtype=np.float64)
            den = np.zeros(len(pos), dtype=np.float64)
            for v, w in ((v00, w00), (v01, w01), (v10, w10), (v11, w11)):
                ok = ~np.isnan(v)
                num[ok] += v[ok] * w[ok]
                den[ok] += w[ok]
            vals = np.where(den > 1e-6, num / np.maximum(den, 1e-6), np.nan)
            out[pos] = vals
            for p_i, v_i in zip(pos, vals):
                if not np.isnan(v_i):
                    used_layer[p_i] = hit_layer
        return out, idx, used_layer

    def sample(self, lats, lons, dry):
        z_out = np.full(len(lats), np.nan, dtype=np.float64)
        rem = dry.copy()

        vals1, idx1, _ = self._sample_zoom(lats, lons, rem, 17, (ONE_LAYER,))
        ok1 = ~np.isnan(vals1)
        if ok1.any():
            hit = idx1[ok1]
            z_out[hit] = vals1[ok1]
            rem[hit] = False
            self.tier_counts['dem1a'] += int(ok1.sum())

        vals5, idx5, _ = self._sample_zoom(lats, lons, rem, 15, FIVE_LAYERS)
        ok5 = ~np.isnan(vals5)
        if ok5.any():
            hit = idx5[ok5]
            z_out[hit] = vals5[ok5]
            rem[hit] = False
            self.tier_counts['dem5'] += int(ok5.sum())

        vals10, idx10, _ = self._sample_zoom(lats, lons, rem, 14, (TEN_LAYER,))
        ok10 = ~np.isnan(vals10)
        if ok10.any():
            hit = idx10[ok10]
            z_out[hit] = vals10[ok10]
            rem[hit] = False
            self.tier_counts['dem10'] += int(ok10.sum())

        self.tier_counts['missing'] += int(rem.sum())
        return z_out


def heights_extent(heights_path):
    with open(heights_path, 'rb') as f:
        raw = f.read(40)
    _, _, north, west, cell, rows, cols = struct.unpack('<4sIdddII', raw)
    return (west, north - rows * cell, west + cols * cell, north)


    if part == 'fukuoka':
        return 'road_levels.dat'
    return f'{part}/road_levels.dat'


def render_qa_profiles(pack, qa_dir):
    """Write clean SVG street elevation coverage & smoothing QA figures."""
    os.makedirs(qa_dir, exist_ok=True)
    packs_root = os.path.dirname(os.path.abspath(pack))
    dat_files = [os.path.join(pack, 'road_levels.dat')] + sorted(glob.glob(os.path.join(packs_root, 'fukuoka-*', 'road_levels.dat')))

    readers = []
    for dat_path in dat_files:
        if not os.path.exists(dat_path):
            continue
        with open(dat_path, 'rb') as f:
            sraw = f.read()
        magic, ver, _, sn, sw, scell, srows, scols = struct.unpack('<4sHHdddII', sraw[:40])
        assert magic == b'STRL' and ver == 2
        offs = struct.unpack('<%dI' % (srows + 1), sraw[40:40 + 4 * (srows + 1)])
        body = sraw[40 + 4 * (srows + 1):]
        readers.append((sn, sw, scell, srows, scols, offs, body, {}))

    def decode_row(reader, r):
        _, _, _, _, scols, offs, body, cache = reader
        if r in cache:
            return cache[r]
        idx, end = offs[r], offs[r + 1]
        vals = []
        h = 0
        while idx < end:
            v, sh = 0, 0
            while True:
                b = body[idx]; idx += 1
                v |= (b & 0x7F) << sh
                if b < 0x80:
                    break
                sh += 7
            if v == 0:
                cnt, sh2 = 0, 0
                while True:
                    b = body[idx]; idx += 1
                    cnt |= (b & 0x7F) << sh2
                    if b < 0x80:
                        break
                    sh2 += 7
                vals.extend([h] * cnt)
            else:
                h += (v >> 1) ^ -(v & 1)
                vals.append(h)
        res = vals if len(vals) == scols else None
        cache[r] = res
        return res

    def get_strl(lat, lon):
        best = None
        for reader in readers:
            sn, sw, scell, srows, scols, _, _, _ = reader
            y = (sn - lat) / scell - 0.5
            x = (lon - sw) / scell - 0.5
            r0, c0 = int(math.floor(y)), int(math.floor(x))
            if r0 < 0 or r0 + 1 >= srows or c0 < 0 or c0 + 1 >= scols:
                continue
            fy, fx = y - r0, x - c0
            lvl, sh, wt = 0.0, 0.0, 0.0
            for rr, wy in ((r0, 1.0 - fy), (r0 + 1, fy)):
                rowv = decode_row(reader, rr)
                if rowv is None:
                    continue
                for cc, wx in ((c0, 1.0 - fx), (c0 + 1, fx)):
                    u = rowv[cc] & 0xFFFF
                    if u == 0 or u > 65532:
                        continue
                    w = ((u - 1) % 4 + 1) / 4.0
                    z = ((u - 1) // 4) * 0.25 - 100.0
                    lvl += z * wy * wx
                    sh += wy * wx
                    wt += w * wy * wx
            if sh > 0.001:
                cand = (lvl / sh, wt)
                if best is None or cand[1] > best[1]:
                    best = cand
        return best

    qa_spots = [
        ('fukuoka_roppongi', 'Fukuoka Urban Ramp (Tenjin - Ropponmatsu, 1m LiDAR)', 130.372, 33.575, 130.398, 33.592),
        ('nagasaki_tram_hill', 'Nagasaki Hillside Corridor (5m DEM)', 129.865, 32.735, 129.888, 32.758),
        ('kumamoto_castle', 'Kumamoto Central Slope (1m LiDAR / 5m DEM)', 130.695, 32.796, 130.720, 32.815),
        ('kagoshima_chuo', 'Kagoshima Chuo - Temmonkan (1m LiDAR / 5m DEM)', 130.535, 31.578, 130.562, 31.598),
    ]
    pms = [os.path.join(pack, 'basemap.pmtiles')] + sorted(glob.glob(os.path.join(packs_root, 'fukuoka-*', 'basemap.pmtiles')))
    extent = heights_extent(os.path.join(pack, 'heights.dat'))
    spot_svgs = []
    for slug, title, bw, bs, be, bn in qa_spots:
        sub_roads = []
        for pm in pms:
            for half, arr in rlg.base_map_roads(pm, extent):
                xs, ys = arr[:, 0], arr[:, 1]
                if xs.max() < bw or xs.min() > be or ys.max() < bs or ys.min() > bn:
                    continue
                if half >= 4.2:
                    sub_roads.append((half, arr))
        w_px, h_px, pad = 900, 900, 48
        sx = (w_px - 2 * pad) / (be - bw)
        sy = (h_px - 2 * pad) / (bn - bs)
        def px(lon, lat):
            return pad + (lon - bw) * sx, h_px - pad - (lat - bs) * sy
        lines_svg, cov_dots, miss_dots = [], [], []
        for half, arr in sub_roads[:500]:
            pts_str = ' '.join(f'{px(lo, la)[0]:.1f},{px(lo, la)[1]:.1f}' for lo, la in arr)
            lines_svg.append(f'<polyline points="{pts_str}" fill="none" stroke="#c8cdd4" stroke-width="{max(1.2, half * 0.45):.1f}" stroke-linecap="round"/>')
            for lo, la in arr[::max(1, len(arr) // 8)]:
                if not (bw <= lo <= be and bs <= la <= bn):
                    continue
                res = get_strl(la, lo)
                xx, yy = px(lo, la)
                if res is not None:
                    _, wt = res
                    col = '#16a34a' if wt >= 0.75 else '#84cc16'
                    cov_dots.append(f'<circle cx="{xx:.1f}" cy="{yy:.1f}" r="2.6" fill="{col}"/>')
                else:
                    miss_dots.append(f'<circle cx="{xx:.1f}" cy="{yy:.1f}" r="2.2" fill="#dc2626"/>')
        svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{w_px}" height="{h_px}" viewBox="0 0 {w_px} {h_px}">
<rect width="100%" height="100%" fill="#f8f7f2"/>
<text x="{pad}" y="28" font-family="sans-serif" font-size="16" font-weight="700" fill="#1e293b">{title}</text>
{''.join(lines_svg)}
{''.join(cov_dots)}
{''.join(miss_dots)}
<rect x="{pad}" y="{h_px - 36}" width="540" height="24" rx="4" fill="#ffffff" fill-opacity="0.9"/>
<circle cx="{pad+14}" cy="{h_px-24}" r="4" fill="#16a34a"/><text x="{pad+24}" y="{h_px-20}" font-family="sans-serif" font-size="12" fill="#334155">Surveyed full weight ({len(cov_dots)})</text>
<circle cx="{pad+194}" cy="{h_px-24}" r="4" fill="#84cc16"/><text x="{pad+204}" y="{h_px-20}" font-family="sans-serif" font-size="12" fill="#334155">Fade edge</text>
<circle cx="{pad+294}" cy="{h_px-24}" r="4" fill="#dc2626"/><text x="{pad+304}" y="{h_px-20}" font-family="sans-serif" font-size="12" fill="#334155">Uncovered ({len(miss_dots)})</text>
</svg>'''
        svg_path = os.path.join(qa_dir, f'{slug}.svg')
        with open(svg_path, 'w', encoding='utf-8') as f:
            f.write(svg)
        spot_svgs.append(svg_path)
    return spot_svgs


def refresh_manifest(pack, written_parts):
    manifest_path = os.path.join(pack, 'pack.json')
    packs_root = os.path.dirname(os.path.abspath(pack))
    with open(manifest_path, encoding='utf-8') as f:
        manifest = json.load(f)
    files = manifest.get('files', {})
    # Remove any old road_levels entries before writing fresh ones
    for k in [k for k in files if os.path.basename(k) == 'road_levels.dat']:
        del files[k]
    for part in written_parts:
        rel = 'road_levels.dat' if part == 'fukuoka' else f'{part}/road_levels.dat'
        dat_path = os.path.join(packs_root, part, 'road_levels.dat')
        files[rel] = {'bytes': os.path.getsize(dat_path), 'sources': ROAD_SOURCES}
    manifest['files'] = dict(sorted(files.items()))
    manifest['bytes'] = sum(entry['bytes'] for entry in manifest['files'].values())
    with open(manifest_path, 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(',', ':'))


def build(dem_dir, pack, qa_dir=None):
    t0 = time.time()
    packs_root = os.path.dirname(os.path.abspath(pack))
    extent = heights_extent(os.path.join(pack, 'heights.dat'))
    water_tup = rlg.load_rle_water_mask(os.path.join(pack, 'water.json'))
    water_mask, wn, ww, wcell, wrows, wcols = water_tup
    sampler = GSITileSampler(dem_dir)
    print(f'Indexed {len(sampler.tile_paths)} cached GSI tiles from {dem_dir} in {time.time()-t0:.2f}s', flush=True)

    pms = [os.path.join(pack, 'basemap.pmtiles')] + sorted(glob.glob(os.path.join(packs_root, 'fukuoka-*', 'basemap.pmtiles')))
    part_names = [os.path.basename(os.path.dirname(pm)) for pm in pms]
    rast = rlg.BandedRoadRasterizer(extent, num_bands=16, flush_limit=3_000_000)

    def eval_fn(lats, lons):
        dry = rlg.dry_mask(lats, lons, water_mask, wn, ww, wcell, wrows, wcols)
        return sampler.sample(lats, lons, dry)

    BATCH_PTS = 300_000
    for pid, pm in enumerate(pms):
        t_pm = time.time()
        roads = rlg.base_map_roads(pm, extent, zoom=14)
        batch = []
        bpts = 0
        for half, arr in roads:
            segs = np.hypot(np.diff(arr[:, 0]) * rast.east_m, np.diff(arr[:, 1]) * rast.north_m)
            npts = max(2, int(math.ceil(float(segs.sum()) / rlg.STEP)) + 1)
            batch.append((half, arr))
            bpts += npts
            if bpts >= BATCH_PTS:
                rast.process_batch(batch, eval_fn, part_id=pid)
                batch.clear()
                bpts = 0
        rast.process_batch(batch, eval_fn, part_id=pid)
        print(f'  {part_names[pid]:22s}: {len(roads):6d} roads ({time.time()-t_pm:.1f}s) | tiers={sampler.tier_counts}', flush=True)

    t_enc = time.time()
    part_outputs, summary = rast.build_part_bytes(part_names)
    written = []
    for part, (data, pstats) in part_outputs.items():
        out_dat = os.path.join(packs_root, part, 'road_levels.dat')
        with open(out_dat, 'wb') as f:
            f.write(data)
        written.append(part)
        print(f'  wrote {part:22s}: {pstats["bytes"]/1e6:5.1f} MB ({pstats["cells"]} cells, {pstats["rows"]}x{pstats["cols"]})', flush=True)
    refresh_manifest(pack, written)
    print(f'Encoded all {len(written)} parts in {time.time()-t_enc:.1f}s (total {time.time()-t0:.1f}s): {summary} tiers={sampler.tier_counts}', flush=True)

    if qa_dir:
        svgs = render_qa_profiles(pack, qa_dir)
        print('QA SVGs:', svgs, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('step', choices=('build',))
    parser.add_argument('dem_dir')
    parser.add_argument('--pack', default=os.path.join(HERE, '..', '..', 'RailwayGameApp', 'Resources', 'MapPacks', 'fukuoka'))
    parser.add_argument('--qa-dir', default=None)
    args = parser.parse_args()
    build(args.dem_dir, args.pack, args.qa_dir)
