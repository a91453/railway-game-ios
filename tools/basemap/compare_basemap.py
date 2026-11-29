#!/usr/bin/env python3
"""How much the roads of two base maps differ: the one in the game and one
rebuilt from a newer OpenStreetMap extract by the same tool.

    python3 -I tools/basemap/compare_basemap.py OLD.pmtiles NEW.pmtiles [--json OUT]
    python3 -I tools/basemap/compare_basemap.py A.pmtiles+B.pmtiles NEW.pmtiles   # a split map

It reads the `transportation` layer of every zoom-14 tile (the zoom the 3D
map, the road grid and the bus network read), walks each road every CELL
metres and marks the CELL-metre squares it passes. A square of the new map
with no square of the old one in the 3 × 3 around it is a road that was
added or moved more than about CELL metres; the other way round, removed or
moved. The counts are kilometres of road, per class, and what changed of the
`brunnel`, `layer`, `oneway` and `ramp` fields where both maps have the road.
Only the tile itself is walked, not the 64-unit buffer around it, so a road
is counted once.

Used to decide whether a map is worth rebuilding when OpenStreetMap has moved
on (`tools/basemap/README.md`, 「換新的 OSM」).
"""

import gzip
import json
import math
import multiprocessing
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import slim_tiles  # noqa: E402

ZOOM = 14
# Metres.
CELL = 3.0
CLASSES = ('motorway', 'trunk', 'primary', 'secondary', 'tertiary', 'minor', 'service')
EARTH = 40075016.686
# Cell keys: column × KEY + row.
KEY = 1 << 32
# Codes of the brunnel, layer, oneway and ramp fields.
FIELDS = 4 * 10 * 2 * 2
NEIGHBOURS = [(0, 0)] + [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]


def _value(raw):
    """A vector tile value message as a Python value."""
    for number, _, value in slim_tiles._fields(raw):
        if number == 1:
            return value.decode()
        if number in (4, 5, 6):  # int, uint, sint
            return value if number != 6 else (value >> 1) ^ -(value & 1)
        if number == 7:
            return bool(value)
    return None


def _lines(geometry):
    """The lines of a LineString geometry, as lists of tile coordinates."""
    lines, at, x, y = [], 0, 0, 0
    while at < len(geometry):
        command = geometry[at] & 7
        count = geometry[at] >> 3
        at += 1
        for _ in range(count if command != 7 else 0):
            dx, dy = geometry[at], geometry[at + 1]
            at += 2
            x += (dx >> 1) ^ -(dx & 1)
            y += (dy >> 1) ^ -(dy & 1)
            if command == 1:
                lines.append([(x, y)])
            else:
                lines[-1].append((x, y))
    return lines


def _tile_cells(job):
    """(cell keys, values) of one zoom-14 tile's roads: a key is the cell's
    column and row in CELL-metre squares of the whole map, a value the
    class's index in CLASSES times FIELDS plus the fields' code."""
    x, y, stored = job
    data = gzip.decompress(stored) if stored[:2] == b'\x1f\x8b' else stored
    ax, ay, bx, by, value = [], [], [], [], []
    extent = 4096
    for layer in slim_tiles.decode_tile(data):
        if layer['name'] != 'transportation':
            continue
        extent = layer['extent']
        for _, tags, kind, geometry in layer['features']:
            if kind != 2:
                continue
            props = {key: _value(raw) for key, raw in tags}
            code = CLASSES.index(props.get('class')) * FIELDS + _fields_code(props)
            for line in _lines(geometry):
                for (x0, y0), (x1, y1) in zip(line, line[1:]):
                    ax.append(x0)
                    ay.append(y0)
                    bx.append(x1)
                    by.append(y1)
                    value.append(code)
    if not ax:
        return np.zeros(0, np.int64), np.zeros(0, np.int32)
    # Metres per tile unit at the tile's middle latitude.
    lat = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * (y + 0.5) / (1 << ZOOM)))))
    unit = EARTH * math.cos(math.radians(lat)) / ((1 << ZOOM) * extent)
    ax, ay, bx, by = (np.array(v, np.float64) for v in (ax, ay, bx, by))
    value = np.array(value, np.int32)
    n = np.maximum(1, (np.hypot(bx - ax, by - ay) * unit / CELL).astype(np.int64))
    seg = np.repeat(np.arange(len(n)), n)
    t = (np.arange(len(seg)) - np.repeat(np.cumsum(n) - n, n)) / n[seg]
    px = ax[seg] + (bx - ax)[seg] * t
    py = ay[seg] + (by - ay)[seg] * t
    inside = (px >= 0) & (px < extent) & (py >= 0) & (py < extent)
    cx = ((x * extent + px[inside]) * unit / CELL).astype(np.int64)
    cy = ((y * extent + py[inside]) * unit / CELL).astype(np.int64)
    return cx * KEY + cy, value[seg[inside]]


def _fields_code(props):
    brunnel = ('', 'bridge', 'tunnel', 'ford').index(props.get('brunnel') or '')
    layer = min(int(props.get('layer') or 1), 9)
    return ((brunnel * 10 + layer) * 2 + int(props.get('oneway') or 0)) * 2 + int(props.get('ramp') or 0)


def _best(keys, values):
    """One value per key, the highest class (smallest value) where several
    roads share a cell; keys sorted."""
    order = np.lexsort((values, keys))
    keys, values = keys[order], values[order]
    first = np.ones(len(keys), bool)
    first[1:] = keys[1:] != keys[:-1]
    return keys[first], values[first]


def cells(path):
    """(sorted cell keys, values) of a base map's roads, and its OSM date.
    A map split into several packs (Kyushu's four, `split_prefectures.py`) is
    read as one: the paths joined with `+`."""
    jobs, dates = [], set()
    for part in path.split('+'):
        tiles, metadata, _ = slim_tiles.read_archive(part)
        dates.add(metadata.get('osmData'))
        for tid, stored in tiles.items():
            z, x, y = slim_tiles.zxy(tid)
            if z == ZOOM:
                jobs.append((x, y, stored))
    keys, values = [], []
    with multiprocessing.Pool() as pool:
        for k, v in pool.imap_unordered(_tile_cells, jobs, chunksize=64):
            k, v = _best(k, v)
            keys.append(k)
            values.append(v)
    keys, values = _best(np.concatenate(keys), np.concatenate(values))
    return (keys, values), ' '.join(sorted(d for d in dates if d))


def near(keys, values, other):
    """For each cell, the value of `other`'s road in the cell itself, else in
    one of the eight around it; -1 where there is none."""
    other_keys, other_values = other
    out = np.full(len(keys), -1, np.int32)
    for dx, dy in NEIGHBOURS:
        todo = out < 0
        probe = keys[todo] + dx * KEY + dy
        at = np.minimum(np.searchsorted(other_keys, probe), len(other_keys) - 1)
        hit = other_keys[at] == probe
        index = np.flatnonzero(todo)[hit]
        out[index] = other_values[at[hit]]
    return out


def compare(old_path, new_path):
    old, old_date = cells(old_path)
    new, new_date = cells(new_path)
    km = CELL / 1000.0
    report = {'old': {'file': old_path, 'osmData': old_date}, 'new': {'file': new_path, 'osmData': new_date},
              'cellMetres': CELL, 'classes': {}}
    rows = {}
    new_hit = near(new[0], new[1], old)
    old_hit = near(old[0], old[1], new)
    for index, cls in enumerate(CLASSES):
        in_new = new[1] // FIELDS == index
        in_old = old[1] // FIELDS == index
        rows[cls] = {
            'oldKm': in_old.sum() * km,
            'newKm': in_new.sum() * km,
            'addedKm': (in_new & (new_hit < 0)).sum() * km,
            'removedKm': (in_old & (old_hit < 0)).sum() * km,
            'fieldsChangedKm': (in_new & (new_hit >= 0) & (new_hit % FIELDS != new[1] % FIELDS)).sum() * km,
        }
    total = {key: sum(row[key] for row in rows.values()) for key in rows['minor']}
    report['classes'] = {cls: {key: round(float(value), 1) for key, value in row.items()} for cls, row in rows.items()}
    report['total'] = {key: round(float(value), 1) for key, value in total.items()}
    report['changedShare'] = round(float((total['addedKm'] + total['removedKm']) / max(total['oldKm'], 1e-9)), 4)
    return report


def main(argv):
    if len(argv) not in (3, 5) or (len(argv) == 5 and argv[3] != '--json'):
        sys.exit(__doc__)
    report = compare(argv[1], argv[2])
    print(f"old {report['old']['osmData']}  new {report['new']['osmData']}  ({CELL:g} m squares)")
    print(f"{'class':<10}{'old km':>10}{'new km':>10}{'added':>9}{'removed':>9}{'fields':>9}")
    for cls, row in list(report['classes'].items()) + [('total', report['total'])]:
        print(f"{cls:<10}{row['oldKm']:>10.1f}{row['newKm']:>10.1f}{row['addedKm']:>9.1f}"
              f"{row['removedKm']:>9.1f}{row['fieldsChangedKm']:>9.1f}")
    print(f"added + removed = {report['changedShare'] * 100:.2f}% of the old roads")
    if len(argv) == 5:
        with open(argv[4], 'w') as f:
            json.dump(report, f, ensure_ascii=False, indent=1)
            f.write('\n')


if __name__ == '__main__':
    main(sys.argv)
