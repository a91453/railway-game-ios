#!/usr/bin/env python3
"""Taiwan surveyed street levels (`taiwan_road_levels.dat`, STRL v2, decision 1224).

    python3 -I tools/real-world-population/build_tw_road_levels.py build \
        ~/Developer/railway-reference-private/Railway/moi-dtm-2026/data \
        --qa-dir /tmp/tw-road-qa

Samples MOI 20 m DTM (Taiwan main island + Kinmen, with bilinear fallback to
`taiwan_heights.dat` for outlying islets such as Penghu/Green/Orchid/Matsu)
along ground `transportation` ways from `BaseMap/taiwan.pmtiles`, excludes
water from `taiwan_water.json`, smooths along each road over 30 m, fades edges
and blends via `road_levels_grid.BandedRoadRasterizer`, and writes sparse
`STRL` v2 to `RailwayGameApp/Resources/RealWorld/taiwan_road_levels.dat`.
"""
import argparse
import math
import os
import struct
import sys
import time
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
HK_TOOLS = os.path.join(HERE, '..', 'hk-map')
sys.path.insert(0, HERE)
sys.path.insert(0, HK_TOOLS)

import build_slope_grid as bsg  # noqa: E402
import road_levels_grid as rlg  # noqa: E402


class SparseTWHGReader:
    """Row-decoding bilinear fallback reader for `taiwan_heights.dat` (`TWHG` v1)."""

    def __init__(self, path):
        raw = open(path, 'rb').read()
        magic, ver, _, north, west, cell, rows, cols = struct.unpack('<4sHHdddII', raw[:40])
        if magic != b'TWHG':
            raise ValueError(f'{path}: unexpected magic {magic!r}')
        self.north = north
        self.west = west
        self.cell = cell
        self.rows = rows
        self.columns = cols
        off_end = 40 + (rows + 1) * 4
        self.offsets = struct.unpack(f'<{rows + 1}I', raw[40:off_end])
        self.blob = raw[off_end:]
        self._row_cache = {}

    def extent(self):
        return (
            self.west,
            self.north - self.rows * self.cell,
            self.west + self.columns * self.cell,
            self.north,
        )

    def _row(self, r):
        arr = self._row_cache.get(r)
        if arr is not None:
            return arr
        s, e = self.offsets[r], self.offsets[r + 1]
        out = np.zeros(self.columns, dtype=np.int32)
        if s < e:
            blob = self.blob
            cols = self.columns
            p = s
            c = 0
            prev = 0
            while p < e and c < cols:
                v = 0
                sh = 0
                while True:
                    b = blob[p]
                    p += 1
                    v |= (b & 0x7F) << sh
                    if not (b & 0x80):
                        break
                    sh += 7
                if v == 0:
                    run = 0
                    sh = 0
                    while True:
                        b = blob[p]
                        p += 1
                        run |= (b & 0x7F) << sh
                        if not (b & 0x80):
                            break
                        sh += 7
                    if run > 0:
                        end = min(c + run, cols)
                        out[c:end] = prev
                    c += run
                else:
                    d = (v >> 1) if (v & 1) == 0 else -((v + 1) >> 1)
                    prev += d
                    out[c] = prev
                    c += 1
        if len(self._row_cache) > 4096:
            self._row_cache.clear()
        self._row_cache[r] = out
        return out

    def sample(self, lats, lons):
        y = (self.north - lats) / self.cell - 0.5
        x = (lons - self.west) / self.cell - 0.5
        r0 = np.floor(y).astype(np.intp)
        c0 = np.floor(x).astype(np.intp)
        fy = y - r0
        fx = x - c0
        valid = (r0 >= 0) & (r0 + 1 < self.rows) & (c0 >= 0) & (c0 + 1 < self.columns)
        out = np.full(len(lats), np.nan, dtype=np.float64)
        for i in np.flatnonzero(valid):
            rr, cc = int(r0[i]), int(c0[i])
            wy, wx = float(fy[i]), float(fx[i])
            r_top = self._row(rr)
            r_bot = self._row(rr + 1)
            out[i] = (
                r_top[cc] * (1.0 - wy) * (1.0 - wx)
                + r_top[cc + 1] * (1.0 - wy) * wx
                + r_bot[cc] * wy * (1.0 - wx)
                + r_bot[cc + 1] * wy * wx
            )
        return out


def render_qa_profiles(strl_bytes, pmtiles_path, extent, qa_dir):
    """Render 4 Taipei/Taichung/Kaohsiung/Taroko road-level coverage SVGs."""
    os.makedirs(qa_dir, exist_ok=True)
    magic, ver, _, sn, sw, scell, srows, scols = struct.unpack('<4sHHdddII', strl_bytes[:40])
    assert magic == b'STRL' and ver == 2
    off_end = 40 + (srows + 1) * 4
    offs = struct.unpack(f'<{srows + 1}I', strl_bytes[40:off_end])
    blob = strl_bytes[off_end:]
    cache = {}

    def decode_row(r):
        arr = cache.get(r)
        if arr is not None:
            return arr
        s, e = offs[r], offs[r + 1]
        out = [0] * scols
        if s < e:
            p, c, prev = s, 0, 0
            while p < e and c < scols:
                v, sh = 0, 0
                while True:
                    b = blob[p]; p += 1
                    v |= (b & 0x7F) << sh
                    if not (b & 0x80):
                        break
                    sh += 7
                if v == 0:
                    run, sh = 0, 0
                    while True:
                        b = blob[p]; p += 1
                        run |= (b & 0x7F) << sh
                        if not (b & 0x80):
                            break
                        sh += 7
                    for k in range(run):
                        if c + k < scols:
                            out[c + k] = prev
                    c += run
                else:
                    prev += (v >> 1) if (v & 1) == 0 else -((v + 1) >> 1)
                    out[c] = prev
                    c += 1
        if len(cache) > 2048:
            cache.clear()
        cache[r] = out
        return out

    def get_strl(lat, lon):
        y = (sn - lat) / scell - 0.5
        x = (lon - sw) / scell - 0.5
        r0, c0 = int(math.floor(y)), int(math.floor(x))
        if r0 < 0 or r0 + 1 >= srows or c0 < 0 or c0 + 1 >= scols:
            return None
        fy, fx = y - r0, x - c0
        lvl, sh, wt = 0.0, 0.0, 0.0
        for rr, wy in ((r0, 1.0 - fy), (r0 + 1, fy)):
            rowv = decode_row(rr)
            for cc, wx in ((c0, 1.0 - fx), (c0 + 1, fx)):
                u = rowv[cc] & 0xFFFF
                if u == 0 or u > 65532:
                    continue
                w = ((u - 1) % 4 + 1) / 4.0
                z = ((u - 1) // 4) * 0.25 - 100.0
                lvl += z * wy * wx
                sh += wy * wx
                wt += w * wy * wx
        return (lvl / sh, wt) if sh > 0.001 else None

    roads = rlg.base_map_roads(pmtiles_path, extent, zoom=14)
    qa_spots = [
        ('taipei_xinyi_maokong', 'Taipei Foothills / Muzha (MOI 20m DTM)', 121.560, 24.978, 121.592, 25.008),
        ('taichung_dadu', 'Taichung Dadu Ridge (MOI 20m DTM)', 120.558, 24.142, 120.595, 24.175),
        ('kaohsiung_shoushan', 'Kaohsiung Shoushan / Harbour (MOI 20m DTM)', 120.258, 22.615, 120.290, 22.642),
        ('hualien_taroko', 'Hualien / Taroko River Gorge (MOI 20m DTM)', 121.595, 24.145, 121.630, 24.172),
    ]
    svgs = []
    for slug, title, bw, bs, be, bn in qa_spots:
        sub = []
        for half, arr in roads:
            xs, ys = arr[:, 0], arr[:, 1]
            if xs.max() < bw or xs.min() > be or ys.max() < bs or ys.min() > bn:
                continue
            if half >= 3.5:
                sub.append((half, arr))
        w_px, h_px, pad = 900, 900, 48
        sx = (w_px - 2 * pad) / (be - bw)
        sy = (h_px - 2 * pad) / (bn - bs)
        def px(lon, lat):
            return pad + (lon - bw) * sx, h_px - pad - (lat - bs) * sy
        lines_svg, cov_dots, miss_dots = [], [], []
        for half, arr in sub[:600]:
            pts_str = ' '.join(f'{px(lo, la)[0]:.1f},{px(lo, la)[1]:.1f}' for lo, la in arr)
            lines_svg.append(f'<polyline points="{pts_str}" fill="none" stroke="#c8cdd4" stroke-width="{max(1.2, half * 0.45):.1f}" stroke-linecap="round"/>')
            for lo, la in arr[::max(1, len(arr) // 8)]:
                if not (bw <= lo <= be and bs <= la <= bn):
                    continue
                res = get_strl(la, lo)
                xx, yy = px(lo, la)
                if res is not None:
                    col = '#16a34a' if res[1] >= 0.75 else '#84cc16'
                    cov_dots.append(f'<circle cx="{xx:.1f}" cy="{yy:.1f}" r="2.6" fill="{col}"/>')
                else:
                    miss_dots.append(f'<circle cx="{xx:.1f}" cy="{yy:.1f}" r="2.2" fill="#dc2626"/>')
        svg = (
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{w_px}" height="{h_px}" viewBox="0 0 {w_px} {h_px}">'
            f'<rect width="100%" height="100%" fill="#f8f7f2"/>'
            f'<text x="{pad}" y="28" font-family="sans-serif" font-size="16" font-weight="700" fill="#1e293b">{title}</text>'
            f'{"".join(lines_svg)}{"".join(cov_dots)}{"".join(miss_dots)}'
            f'<rect x="{pad}" y="{h_px - 36}" width="540" height="24" rx="4" fill="#ffffff" fill-opacity="0.9"/>'
            f'<circle cx="{pad+14}" cy="{h_px-24}" r="4" fill="#16a34a"/><text x="{pad+24}" y="{h_px-20}" font-family="sans-serif" font-size="12" fill="#334155">Surveyed full weight ({len(cov_dots)})</text>'
            f'<circle cx="{pad+194}" cy="{h_px-24}" r="4" fill="#84cc16"/><text x="{pad+204}" y="{h_px-20}" font-family="sans-serif" font-size="12" fill="#334155">Fade edge</text>'
            f'<circle cx="{pad+294}" cy="{h_px-24}" r="4" fill="#dc2626"/><text x="{pad+304}" y="{h_px-20}" font-family="sans-serif" font-size="12" fill="#334155">Uncovered ({len(miss_dots)})</text>'
            f'</svg>'
        )
        out_path = os.path.join(qa_dir, f'{slug}.svg')
        with open(out_path, 'w', encoding='utf-8') as f:
            f.write(svg)
        svgs.append(out_path)
    return svgs


def build(moi_dir, resources_dir, out_path, qa_dir=None):
    t0 = time.time()
    heights_path = os.path.join(resources_dir, 'RealWorld', 'taiwan_heights.dat')
    water_path = os.path.join(resources_dir, 'RealWorld', 'taiwan_water.json')
    pmtiles_path = os.path.join(resources_dir, 'BaseMap', 'taiwan.pmtiles')

    twhg = SparseTWHGReader(heights_path)
    extent = twhg.extent()
    water_mask, wn, ww, wcell, wrows, wcols = rlg.load_rle_water_mask(water_path)
    sheets = list(bsg.moi_sheets(moi_dir))
    print(f'Loaded {len(sheets)} MOI sheets + TWHG + water mask in {time.time() - t0:.2f}s', flush=True)

    counts = {'moi': 0, 'fallback': 0, 'water_or_miss': 0}

    def eval_fn(lats, lons):
        dry = rlg.dry_mask(lats, lons, water_mask, wn, ww, wcell, wrows, wcols)
        z = np.full(len(lats), np.nan, dtype=np.float64)
        idx_dry = np.flatnonzero(dry)
        if len(idx_dry) > 0:
            sub = np.full(len(idx_dry), np.nan, dtype=np.float64)
            la_d, lo_d = lats[idx_dry], lons[idx_dry]
            for sh in sheets:
                miss = np.isnan(sub)
                if not miss.any():
                    break
                got = bsg.moi_at(sh, la_d[miss], lo_d[miss])
                sub[miss] = got
            moi_hit = int((~np.isnan(sub)).sum())
            counts['moi'] += moi_hit
            miss = np.isnan(sub)
            if miss.any():
                fb = twhg.sample(la_d[miss], lo_d[miss])
                sub[miss] = fb
                counts['fallback'] += int((~np.isnan(fb)).sum())
            z[idx_dry] = sub
        counts['water_or_miss'] += int((np.isnan(z)).sum())
        return z

    roads = rlg.base_map_roads(pmtiles_path, extent, zoom=14)
    print(f'Loaded {len(roads)} ground roads from taiwan.pmtiles in {time.time() - t0:.1f}s', flush=True)

    rast = rlg.BandedRoadRasterizer(extent, num_bands=20, flush_limit=3_000_000)
    batch = []
    bpts = 0
    BATCH_PTS = 300_000
    for i, (half, arr) in enumerate(roads):
        segs = np.hypot(np.diff(arr[:, 0]) * rast.east_m, np.diff(arr[:, 1]) * rast.north_m)
        npts = max(2, int(math.ceil(float(segs.sum()) / rlg.STEP)) + 1)
        batch.append((half, arr))
        bpts += npts
        if bpts >= BATCH_PTS:
            rast.process_batch(batch, eval_fn)
            batch.clear()
            bpts = 0
            if (i + 1) % 100_000 < 20_000:
                print(f'  processed {i + 1}/{len(roads)} roads ({time.time() - t0:.1f}s) | {counts}', flush=True)
    rast.process_batch(batch, eval_fn)
    print(f'Rasterizing 5x5 + encoding ({time.time() - t0:.1f}s) | {counts}', flush=True)

    data, summary = rast.build_bytes()
    with open(out_path, 'wb') as f:
        f.write(data)
    print(f'Wrote {out_path}: {len(data) / 1e6:.2f} MB ({summary}) in {time.time() - t0:.1f}s', flush=True)

    if qa_dir:
        svgs = render_qa_profiles(data, pmtiles_path, extent, qa_dir)
        print('QA SVGs:', svgs, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('step', choices=('build',))
    parser.add_argument('moi_dir')
    parser.add_argument('--resources', default=os.path.join(HERE, '..', '..', 'RailwayGameApp', 'Resources'))
    parser.add_argument('--out', default=os.path.join(HERE, '..', '..', 'RailwayGameApp', 'Resources', 'RealWorld', 'taiwan_road_levels.dat'))
    parser.add_argument('--qa-dir', default=None)
    args = parser.parse_args()
    build(args.moi_dir, args.resources, args.out, args.qa_dir)
