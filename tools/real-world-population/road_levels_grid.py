#!/usr/bin/env python3
"""Shared STRL v2 street-level rasterizer and sparse encoder.

Used by regional road-level builders (`tools/fukuoka-map/build_fukuoka_road_levels.py`,
and Taiwan/overseas packs) so large extents (e.g. Kyushu 46k x 36k, Taiwan 60k x 52k)
rasterize and encode `STRL` v2 `road_levels.dat` grids with bounded memory and exact
equivalence to global smoothing + 5x5 neighbourhood blending.
"""
import json
import math
import struct
import numpy as np
from scipy.spatial import cKDTree

CELL = 0.00008
STEP = 2.0
FADE = 20.0
SMOOTH_M = 30.0
REACH = 18.0
HALF = {
    'trunk': 6.0,
    'primary': 5.0,
    'secondary': 4.2,
    'tertiary': 3.5,
    'minor': 3.0,
    'service': 2.5,
}


def bridge_gaps(raw, max_gap_m=60.0, step=STEP):
    """Bridge interior missing-elevation gaps up to `max_gap_m` metres."""
    has = ~np.isnan(raw)
    if not has.any():
        return raw.copy(), has
    valid = np.flatnonzero(has)
    out = raw.copy()
    keep = has.copy()
    for a, b in zip(valid, valid[1:]):
        gap = (b - a - 1) * step
        if 0 < gap <= max_gap_m:
            idx = np.arange(a + 1, b)
            out[a + 1:b] = np.interp(idx, [a, b], [raw[a], raw[b]])
            keep[a + 1:b] = True
    return out, keep


def load_rle_water_mask(water_json_path):
    """Load an RLE `water.json` mask `(mask, north, west, cell_deg, rows, cols)`."""
    with open(water_json_path, encoding='utf-8') as f:
        data = json.load(f)
    rows, cols = int(data['rows']), int(data['columns'])
    mask = np.zeros((rows, cols), dtype=bool)
    for entry in data.get('water', ()):
        r = int(entry[0])
        c = 0
        for skip, ln in zip(entry[1::2], entry[2::2]):
            c += int(skip)
            mask[r, c:c + int(ln)] = True
            c += int(ln)
    return mask, float(data['north']), float(data['west']), float(data['cellDegrees']), rows, cols


def dry_mask(lats, lons, water_mask, wn, ww, wcell, wrows, wcols):
    """Return boolean mask `True` where `(lats, lons)` fall on dry land."""
    wr = np.clip(np.floor((wn - lats) / wcell).astype(np.intp), 0, wrows - 1)
    wc = np.clip(np.floor((lons - ww) / wcell).astype(np.intp), 0, wcols - 1)
    return ~water_mask[wr, wc]


def base_map_roads(pmtiles_path, extent, zoom=14, seen_classes=HALF):
    """Extract ground `transportation` LineStrings inside `extent` from a PMTiles file."""
    import build_hk_road_levels as hk
    old_extent = hk.EXTENT
    hk.EXTENT = tuple(extent)
    try:
        roads = hk.base_map_roads(pmtiles_path, zoom=zoom)
    finally:
        hk.EXTENT = old_extent
    out = []
    for props, line in roads:
        cls = props.get('class')
        if props.get('brunnel') or cls not in seen_classes:
            continue
        arr = np.asarray(line, dtype=np.float64)
        if len(arr) >= 2:
            out.append((seen_classes[cls], arr))
    return out


def _varint(n, out):
    while n >= 0x80:
        out.append((n & 0x7F) | 0x80)
        n >>= 7
    out.append(n)


def encode_sparse_heights(rows, cols, row_idx, col_idx, vals, meta, magic=b'STRL', version=2):
    """Encode sorted unique `(row_idx, col_idx, vals)` directly into TWHG/STRL bytes."""
    zero_row = bytearray([0])
    _varint(cols, zero_row)
    zero_row = bytes(zero_row)

    offsets = [0] * (rows + 1)
    body = bytearray()
    n = len(row_idx)
    p = 0
    for r in range(rows):
        if p >= n or row_idx[p] != r:
            body.extend(zero_row)
            offsets[r + 1] = len(body)
            continue
        prev = 0
        c = 0
        buf = bytearray()
        while p < n and row_idx[p] == r:
            ci = int(col_idx[p])
            vi = int(vals[p])
            if ci > c:
                if prev == 0:
                    buf.append(0)
                    _varint(ci - c, buf)
                else:
                    delta = -prev
                    _varint((delta << 1) if delta >= 0 else ((-delta << 1) - 1), buf)
                    prev = 0
                    if ci - c > 1:
                        buf.append(0)
                        _varint(ci - c - 1, buf)
                c = ci
            delta = vi - prev
            if delta == 0:
                run = 1
                while (p + run < n and row_idx[p + run] == r
                       and col_idx[p + run] == ci + run and int(vals[p + run]) == prev):
                    run += 1
                buf.append(0)
                _varint(run, buf)
                c += run
                p += run
            else:
                _varint((delta << 1) if delta >= 0 else ((-delta << 1) - 1), buf)
                prev = vi
                c += 1
                p += 1
        if c < cols:
            rem = cols - c
            if prev == 0:
                buf.append(0)
                _varint(rem, buf)
            else:
                delta = -prev
                _varint((delta << 1) if delta >= 0 else ((-delta << 1) - 1), buf)
                prev = 0
                if rem > 1:
                    buf.append(0)
                    _varint(rem - 1, buf)
        body.extend(buf)
        offsets[r + 1] = len(body)

    hdr = struct.pack('<4sHHdddII', magic, version, 0,
                      meta['north'], meta['west'], meta['cellDegrees'], rows, cols)
    off_bytes = struct.pack('<%dI' % (rows + 1), *offsets)
    return hdr + off_bytes + bytes(body)


def _dedupe_chunk(cells_u64, away_f32, target_f32, fade_f32):
    if len(cells_u64) == 0:
        return (np.empty(0, dtype=np.uint64), np.empty(0, dtype=np.float32),
                np.empty(0, dtype=np.float32), np.empty(0, dtype=np.float32))
    order = np.lexsort((away_f32, cells_u64))
    c = cells_u64[order]
    a = away_f32[order]
    t = target_f32[order]
    f = fade_f32[order]
    first = np.r_[True, c[1:] != c[:-1]]
    return c[first], a[first], t[first], f[first]


class BandedRoadRasterizer:
    """Memory-bounded STRL v2 street-level rasterizer over arbitrary-size regional grids."""

    def __init__(self, extent, cell=CELL, step=STEP, fade_m=FADE, smooth_m=SMOOTH_M,
                 reach_m=REACH, num_bands=16, flush_limit=3_000_000):
        west, south, east, north = extent
        self.west = float(west)
        self.south = float(south)
        self.east = float(east)
        self.north = float(north)
        self.cell = float(cell)
        self.step = float(step)
        self.fade_m = float(fade_m)
        self.smooth_width = int(round(smooth_m / step)) | 1
        self.reach_m = float(reach_m)
        self.rows = math.ceil((self.north - self.south) / self.cell)
        self.cols = math.ceil((self.east - self.west) / self.cell)
        self.mid_lat = 0.5 * (self.south + self.north)
        self.east_m = 111320.0 * math.cos(math.radians(self.mid_lat))
        self.north_m = 110574.0
        self.num_bands = max(1, min(num_bands, self.rows))
        self.band_rows = max(16, math.ceil(self.rows / self.num_bands))
        self.num_bands = math.ceil(self.rows / self.band_rows)
        self.flush_limit = flush_limit
        self._buf = [[] for _ in range(self.num_bands)]
        self._buf_len = [0] * self.num_bands
        self._deduped = [None] * self.num_bands
        self._bare_y = [[] for _ in range(self.num_bands)]
        self.total_length_m = 0.0
        self.covered_length_m = 0.0
        self.road_count = 0

    def _flush_band(self, b):
        chunks = self._buf[b]
        if not chunks and self._deduped[b] is not None:
            return
        parts_c = [self._deduped[b][0]] if self._deduped[b] is not None else []
        parts_a = [self._deduped[b][1]] if self._deduped[b] is not None else []
        parts_t = [self._deduped[b][2]] if self._deduped[b] is not None else []
        parts_f = [self._deduped[b][3]] if self._deduped[b] is not None else []
        parts_p = [self._deduped[b][4]] if self._deduped[b] is not None else []
        for c, a, t, f, p in chunks:
            parts_c.append(c)
            parts_a.append(a)
            parts_t.append(t)
            parts_f.append(f)
            parts_p.append(p)
        self._buf[b] = []
        self._buf_len[b] = 0
        if not parts_c:
            return
        c, a, t, f, p = (
            np.concatenate(parts_c),
            np.concatenate(parts_a),
            np.concatenate(parts_t),
            np.concatenate(parts_f),
            np.concatenate(parts_p),
        )
        order = np.lexsort((a, c))
        c, a, t, f, p = c[order], a[order], t[order], f[order], p[order]
        first = np.r_[True, c[1:] != c[:-1]]
        self._deduped[b] = (c[first], a[first], t[first], f[first], p[first])

    def _record_bare(self, x, y, lat):
        if len(x) == 0:
            return
        r_approx = np.clip(np.floor((self.north - lat) / self.cell).astype(np.intp), 0, self.rows - 1)
        b_arr = np.minimum(r_approx // self.band_rows, self.num_bands - 1)
        pts = np.c_[x, y].astype(np.float32)
        for b in np.unique(b_arr):
            self._bare_y[int(b)].append(pts[b_arr == b])

    def process_batch(self, batch_items, sample_fn, part_id=0):
        """Process `[(half_width, arr_lonlat), ...]` using vectorized `sample_fn(lats, lons)`."""
        if not batch_items:
            return
        resampled = []
        all_lon = []
        all_lat = []
        for half, arr in batch_items:
            segs = np.hypot(np.diff(arr[:, 0]) * self.east_m, np.diff(arr[:, 1]) * self.north_m)
            rlen = float(segs.sum())
            self.total_length_m += rlen
            self.road_count += 1
            cum = np.r_[0.0, np.cumsum(segs)]
            npts = max(2, int(math.ceil(rlen / self.step)) + 1)
            s_grid = np.linspace(0.0, rlen, npts)
            lon = np.interp(s_grid, cum, arr[:, 0])
            lat = np.interp(s_grid, cum, arr[:, 1])
            x = lon * self.east_m
            y = lat * self.north_m
            resampled.append((half, lon, lat, x, y, rlen))
            all_lon.append(lon)
            all_lat.append(lat)

        cat_lon = np.concatenate(all_lon)
        cat_lat = np.concatenate(all_lat)
        raw_all = np.asarray(sample_fn(cat_lat, cat_lon), dtype=np.float64)

        w = self.smooth_width
        pad_l = w // 2
        pad_r = w - 1 - pad_l
        kern = np.ones(w, dtype=np.float64) / w

        pos_offset = 0
        c_list, a_list, t_list, f_list, r_list = [], [], [], [], []
        for half, lon, lat, x, y, rlen in resampled:
            cnt = len(lon)
            zr = raw_all[pos_offset:pos_offset + cnt]
            pos_offset += cnt
            level, has = bridge_gaps(zr, step=self.step)
            enough = has.any() and ((rlen < 30.0 and has.mean() >= 0.5) or has.sum() * self.step >= 30.0)
            if not enough:
                self._record_bare(x, y, lat)
                continue
            if not has.all():
                self._record_bare(x[~has], y[~has], lat[~has])
            self.covered_length_m += float(has.sum()) * self.step

            idx = np.arange(cnt)
            filled = np.interp(idx, idx[has], level[has])
            padded = np.pad(filled, (pad_l, pad_r), mode='edge')
            target = np.convolve(padded, kern, mode='valid')[:cnt]

            ends = np.flatnonzero(~has)
            if len(ends) == 0:
                fade = np.ones(cnt, dtype=np.float64)
            else:
                pos = np.searchsorted(ends, idx)
                d_l = np.where(pos > 0, (idx - ends[np.maximum(pos - 1, 0)]) * self.step, np.inf)
                d_r = np.where(pos < len(ends), (ends[np.minimum(pos, len(ends) - 1)] - idx) * self.step, np.inf)
                fade = np.clip(np.minimum(d_l, d_r) / self.fade_m, 0.0, 1.0)

            radius = half + self.reach_m
            span_r = math.ceil(radius / (self.cell * self.north_m))
            span_c = math.ceil(radius / (self.cell * self.east_m))
            r0 = np.floor((self.north - lat) / self.cell).astype(np.int64)
            c0 = np.floor((lon - self.west) / self.cell).astype(np.int64)
            for dr in range(-span_r, span_r + 1):
                for dc in range(-span_c, span_c + 1):
                    r = r0 + dr
                    c = c0 + dc
                    keep = has & (r >= 0) & (r < self.rows) & (c >= 0) & (c < self.cols)
                    if not keep.any():
                        continue
                    rk = r[keep]
                    ck = c[keep]
                    away = np.hypot(
                        ((ck + 0.5) * self.cell + self.west) * self.east_m - x[keep],
                        (self.north - (rk + 0.5) * self.cell) * self.north_m - y[keep],
                    )
                    m2 = away <= radius
                    if m2.any():
                        rk2 = rk[m2]
                        ck2 = ck[m2]
                        r_list.append(rk2)
                        c_list.append(rk2.astype(np.uint64) * np.uint64(self.cols) + ck2.astype(np.uint64))
                        a_list.append(away[m2].astype(np.float32))
                        t_list.append(target[keep][m2].astype(np.float32))
                        f_list.append(fade[keep][m2].astype(np.float32))

        if not c_list:
            return
        cat_r = np.concatenate(r_list)
        cat_c = np.concatenate(c_list)
        cat_a = np.concatenate(a_list)
        cat_t = np.concatenate(t_list)
        cat_f = np.concatenate(f_list)
        bands = np.minimum(cat_r // self.band_rows, self.num_bands - 1)
        pid_val = np.uint8(part_id)
        for b in np.unique(bands):
            bi = int(b)
            m = bands == b
            cnt_b = int(m.sum())
            self._buf[bi].append((cat_c[m], cat_a[m], cat_t[m], cat_f[m], np.full(cnt_b, pid_val, dtype=np.uint8)))
            self._buf_len[bi] += cnt_b
            if self._buf_len[bi] >= self.flush_limit:
                self._flush_band(bi)

    def _slice_rows(self, b, r_lo, r_hi):
        d = self._deduped[b]
        if d is None or len(d[0]) == 0:
            return (np.empty(0, dtype=np.uint64), np.empty(0, dtype=np.float32),
                    np.empty(0, dtype=np.float32), np.empty(0, dtype=np.uint8))
        cells, _, target, fade, part = d
        c_lo = np.uint64(max(0, r_lo)) * np.uint64(self.cols)
        c_hi = np.uint64(min(self.rows, r_hi)) * np.uint64(self.cols)
        i0 = int(np.searchsorted(cells, c_lo, side='left'))
        i1 = int(np.searchsorted(cells, c_hi, side='left'))
        return cells[i0:i1], target[i0:i1], fade[i0:i1], part[i0:i1]

    def _collect_cells(self):
        for b in range(self.num_bands):
            self._flush_band(b)
        bare_merged = [
            np.vstack(self._bare_y[b]) if self._bare_y[b] else np.empty((0, 2), dtype=np.float32)
            for b in range(self.num_bands)
        ]

        out_r, out_c, out_v, out_p = [], [], [], []
        for b in range(self.num_bands):
            r_own_lo = b * self.band_rows
            r_own_hi = min(self.rows, (b + 1) * self.band_rows)
            halo = 4
            parts_cells, parts_t, parts_f, parts_p = [], [], [], []
            if b > 0:
                c_p, t_p, f_p, p_p = self._slice_rows(b - 1, r_own_lo - halo, r_own_lo)
                if len(c_p):
                    parts_cells.append(c_p); parts_t.append(t_p); parts_f.append(f_p); parts_p.append(p_p)
            c_m, t_m, f_m, p_m = self._slice_rows(b, r_own_lo, r_own_hi)
            if len(c_m) == 0:
                continue
            parts_cells.append(c_m); parts_t.append(t_m); parts_f.append(f_m); parts_p.append(p_m)
            if b + 1 < self.num_bands:
                c_n, t_n, f_n, p_n = self._slice_rows(b + 1, r_own_hi, r_own_hi + halo)
                if len(c_n):
                    parts_cells.append(c_n); parts_t.append(t_n); parts_f.append(f_n); parts_p.append(p_n)

            cells = np.concatenate(parts_cells)
            target = np.concatenate(parts_t).astype(np.float64)
            fade = np.concatenate(parts_f).astype(np.float64)
            part_arr = np.concatenate(parts_p)
            r = (cells // np.uint64(self.cols)).astype(np.int64)
            c = (cells % np.uint64(self.cols)).astype(np.int64)

            bare_parts = [bare_merged[b]]
            if b > 0 and len(bare_merged[b - 1]):
                y_cut = (self.north - (r_own_lo - 10) * self.cell) * self.north_m
                bare_parts.append(bare_merged[b - 1][bare_merged[b - 1][:, 1] <= y_cut])
            if b + 1 < self.num_bands and len(bare_merged[b + 1]):
                y_cut = (self.north - (r_own_hi + 10) * self.cell) * self.north_m
                bare_parts.append(bare_merged[b + 1][bare_merged[b + 1][:, 1] >= y_cut])
            bare_pts = np.vstack([bp for bp in bare_parts if len(bp)]) if any(len(bp) for bp in bare_parts) else None
            if bare_pts is not None and len(bare_pts):
                x = ((c + 0.5) * self.cell + self.west) * self.east_m
                y = (self.north - (r + 0.5) * self.cell) * self.north_m
                far, _ = cKDTree(bare_pts).query(np.c_[x, y], distance_upper_bound=self.fade_m + 16.0, workers=-1)
                fade = np.minimum(fade, np.clip((far - 12.0) / self.fade_m, 0.0, 1.0))

            for _ in range(2):
                total = np.zeros(len(cells), dtype=np.float64)
                weight = np.zeros(len(cells), dtype=np.float64)
                for dr in range(-2, 3):
                    for dc in range(-2, 3):
                        other = (r + dr).astype(np.int64) * self.cols + (c + dc).astype(np.int64)
                        valid_nb = ((r + dr) >= 0) & ((r + dr) < self.rows) & ((c + dc) >= 0) & ((c + dc) < self.cols)
                        at = np.clip(np.searchsorted(cells, np.where(valid_nb, other, 0).astype(np.uint64)), 0, len(cells) - 1)
                        distance = math.hypot(dr * self.cell * self.north_m, dc * self.cell * self.east_m)
                        same = valid_nb & (cells[at] == other.astype(np.uint64)) & (np.abs(target[at] - target) <= 1.0 + 0.3 * distance)
                        w = np.where(same, math.exp(-distance * distance / (2.0 * 8.0 ** 2)), 0.0)
                        total += w * target[at]
                        weight += w
                target = total / weight

            own_mask = (r >= r_own_lo) & (r < r_own_hi)
            r_o = r[own_mask]
            c_o = c[own_mask]
            target_o = target[own_mask]
            fade_o = fade[own_mask]
            part_o = part_arr[own_mask]
            quarters = np.clip(np.ceil(fade_o * 4.0 - 1e-9), 0, 4).astype(np.int64)
            keep = quarters > 0
            if not keep.any():
                continue
            step = np.clip(np.round((target_o[keep] + 100.0) * 4.0).astype(np.int64), 0, 16_382)
            value = 1 + step * 4 + (quarters[keep] - 1)
            signed_v = np.where(value >= 32768, value - 65536, value).astype(np.int64)
            out_r.append(r_o[keep].astype(np.uint16))
            out_c.append(c_o[keep].astype(np.uint16))
            out_v.append(signed_v.astype(np.int16))
            out_p.append(part_o[keep])

        if out_r:
            return np.concatenate(out_r), np.concatenate(out_c), np.concatenate(out_v), np.concatenate(out_p)
        return (np.empty(0, dtype=np.uint16), np.empty(0, dtype=np.uint16),
                np.empty(0, dtype=np.int16), np.empty(0, dtype=np.uint8))

    def build_bytes(self):
        """Return single STRL v2 file spanning the full extent."""
        all_r, all_c, all_v, _ = self._collect_cells()
        data = encode_sparse_heights(
            self.rows, self.cols, all_r, all_c, all_v,
            {'north': self.north, 'west': self.west, 'cellDegrees': self.cell},
            magic=b'STRL', version=2,
        )
        stats = {
            'rows': self.rows,
            'cols': self.cols,
            'roads': self.road_count,
            'ground_km': round(self.total_length_m / 1000.0, 2),
            'covered_km': round(self.covered_length_m / 1000.0, 2),
            'cells': len(all_r),
            'bytes': len(data),
        }
        return data, stats

    def build_part_bytes(self, part_names):
        """Return `{name: (data_bytes, part_stats)}` tightly cropped per owning `part_id`."""
        all_r, all_c, all_v, all_p = self._collect_cells()
        out = {}
        for pid, name in enumerate(part_names):
            m = (all_p == pid)
            if not m.any():
                continue
            pr = all_r[m].astype(np.int64)
            pc = all_c[m].astype(np.int64)
            pv = all_v[m].astype(np.int64)
            r0, r1 = int(pr.min()), int(pr.max())
            c0, c1 = int(pc.min()), int(pc.max())
            p_rows = r1 - r0 + 1
            p_cols = c1 - c0 + 1
            p_north = self.north - r0 * self.cell
            p_west = self.west + c0 * self.cell
            data = encode_sparse_heights(
                p_rows, p_cols, pr - r0, pc - c0, pv,
                {'north': p_north, 'west': p_west, 'cellDegrees': self.cell},
                magic=b'STRL', version=2,
            )
            out[name] = (data, {'rows': p_rows, 'cols': p_cols, 'cells': int(m.sum()), 'bytes': len(data),
                                'north': p_north, 'west': p_west})
        return out, {'roads': self.road_count, 'ground_km': round(self.total_length_m / 1000.0, 2),
                     'covered_km': round(self.covered_length_m / 1000.0, 2), 'total_cells': len(all_r)}
