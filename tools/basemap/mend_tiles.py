#!/usr/bin/env python3
"""Decision 1252: a base map `build_basemap.py` wrote before that decision,
as it writes one since, without cutting it again. Rewrites the PMTiles
archive in place, keeping its header's bounds, centre and zooms:

    python3 -I tools/basemap/mend_tiles.py polygons FILE...
    python3 -I tools/basemap/mend_tiles.py islands EXTRACT.pbf FILE
    python3 -I tools/basemap/mend_tiles.py check FILE...
    python3 -I tools/basemap/mend_tiles.py --selftest

`polygons`: every polygon one of whose holes ran along its outer ring at
the tile's edge (the sea wherever a shore crosses a tile's edge; a wood
with a clearing there) as the valid polygons it stands for
(`build_basemap.mended`). MapLibre Native filled such a sea's whole tile:
squares of sea over Kowloon and Hong Kong Island. Only the layers that
change are encoded again; the rest of the archive is kept byte for byte.

`islands`: the names of the extract's islands and islets, one for each
(`build_basemap.island_labels`), in place of the file's: an island drawn
as several rings (Hong Kong Island's relation has 39) had a name on each.
The extract need not be the one the file was cut from: only these names
are taken from it, and the file's metadata says from when they are.

`check`: how many polygons still have a hole on the tile's edge (none in
a file `build_basemap.py` writes since the decision, or a mended one), and
which names an island or an islet has more than once in a tile's reach at
zoom 12. Exits 1 when a polygon is left.

Both steps are idempotent: a file already mended is written again
unchanged.
"""
import gzip
import os
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
# `build_basemap` reads the coastline with numpy; nothing here asks for one.
import importlib.util  # noqa: E402
if importlib.util.find_spec('numpy') is None:
    sys.modules.setdefault('build_water_grid', types.SimpleNamespace(coastline=None))
import build_basemap as base  # noqa: E402
import slim_tiles as slim  # noqa: E402

ISLAND_CLASSES = tuple(base.field_bytes(1, name.encode()) for name in base.ISLANDS)


def unzigzag(v):
    return (v >> 1) ^ -(v & 1)


def rings_of(geometry):
    """The rings of a polygon's commands, as lists of (x, y)."""
    rings, at, x, y = [], 0, 0, 0
    while at < len(geometry):
        command, count = geometry[at] & 7, geometry[at] >> 3
        at += 1
        if command == 1:
            for _ in range(count):
                x, y = x + unzigzag(geometry[at]), y + unzigzag(geometry[at + 1])
                at += 2
                rings.append([(x, y)])
        elif command == 2:
            for _ in range(count):
                x, y = x + unzigzag(geometry[at]), y + unzigzag(geometry[at + 1])
                at += 2
                rings[-1].append((x, y))
        elif command != 7:
            raise ValueError(f'command {command}')
    return rings


def commands_of(rings):
    out, cx, cy = [], 0, 0
    for ring in rings:
        cx, cy = base.path(out, ring, cx, cy, True)
    return out


def polygons_of(rings):
    """A feature's rings as polygons: each ring clockwise as drawn (a
    positive area, y down) with the rings the other way after it."""
    polygons = []
    for ring in rings:
        if base.shoelace(ring) > 0 or not polygons:
            polygons.append([ring])
        else:
            polygons[-1].append(ring)
    return polygons


def on_edge(polygon, extent):
    """Whether a hole of the polygon has a point on the tile's buffered
    square: what `build_basemap.mended` leaves none of."""
    low, high = -base.BUFFER, extent + base.BUFFER
    return any(c == low or c == high for ring in polygon[1:] for point in ring for c in point)


def mended_geometry(geometry, extent):
    """A polygon feature's commands with its polygons mended, None when
    nothing changes, [] when nothing is left of it."""
    before = polygons_of(rings_of(geometry))
    after, changed = [], False
    for polygon in before:
        new = base.mended(polygon, -base.BUFFER, extent + base.BUFFER)
        if new is None or new == [polygon]:
            after.append(polygon)
        else:
            after += new
            changed = True
    return commands_of([ring for polygon in after for ring in polygon]) if changed else None


def mended_tile(data):
    """A tile's bytes (unzipped) with its polygons mended, or None when
    nothing in it changes."""
    out, changed = [], False
    for number, wire, value in slim._fields(data):
        if number != 3 or wire != 2:
            raise ValueError('not a vector tile')
        layer = slim.decode_layer(value)
        features, touched = [], False
        for fid, tags, kind, geometry in layer['features']:
            if kind == 3:
                new = mended_geometry(geometry, layer['extent'])
                if new is not None:
                    touched = True
                    if not new:
                        continue
                    geometry = new
            features.append((fid, tags, kind, geometry))
        if not touched:
            out.append(value)
        else:
            changed = True
            if features:
                out.append(slim.encode_layer(dict(layer, features=features)))
    return b''.join(base.field_bytes(3, layer) for layer in out) if changed else None


def polygons(path):
    entries, metadata, header = slim.read_archive(path)
    out, done, count = {}, {}, 0
    for tid, stored in entries.items():
        if stored not in done:
            new = mended_tile(gzip.decompress(stored))
            done[stored] = stored if new is None else (gzip.compress(new, 9, mtime=0) if new else None)
            count += new is not None
        if done[stored] is not None:
            out[tid] = done[stored]
    metadata['mended'] = 'decision 1252: no hole along a polygon\'s outer ring'
    slim.write_archive(path, out, metadata, header)
    print(f'{path}: polygons mended in {count:,} of {len(done):,} different tiles; {os.path.getsize(path):,} bytes', flush=True)


# --- islands ---------------------------------------------------------------

def tile_of(feature, z):
    """The tile of zoom `z` a point feature is written in and its place in
    it, as `build_basemap.encode_geometry` has it."""
    n = 1 << z
    out = []
    for value in feature[5]:
        t = int(value * n)
        i = round((value * n - t) * base.EXTENT)
        if i == base.EXTENT:
            t, i = t + 1, 0
        out += (t, i)
    return (out[0], out[2]), (out[1], out[3])


def encoded_point(feature, at):
    """A point feature as `slim_tiles` holds one, its tags in
    `build_basemap.encode_layer`'s order."""
    tags = [(key, base.field_bytes(1, feature[4][key].encode())) for key in sorted(feature[4])]
    return (None, tags, 1, [base.command(1, 1), base.zigzag(at[0]), base.zigzag(at[1])])


def is_island(feature):
    return feature[2] == 1 and any(key == 'class' and value in ISLAND_CLASSES for key, value in feature[1])


def with_islands(data, new):
    """A tile's bytes (unzipped) with `new` for its islands' and islets'
    names (`place`, the last layer)."""
    out, place = [], None
    for number, wire, value in slim._fields(data):
        if number != 3 or wire != 2:
            raise ValueError('not a vector tile')
        if value[:9] == b'\x78\x02\x0a\x05place':
            place = slim.decode_layer(value)
        else:
            out.append(value)
    place = place or {'name': 'place', 'extent': base.EXTENT, 'features': []}
    features = [f for f in place['features'] if not is_island(f)] + new
    if features:
        out.append(slim.encode_layer(dict(place, features=features)))
    return b''.join(base.field_bytes(3, layer) for layer in out)


def islands(extract, path):
    labels, newest = base.island_labels(extract)
    entries, metadata, header = slim.read_archive(path)
    first, last = header['zooms']
    new = {}
    for feature in labels:
        for z in range(max(feature[2], first), last + 1):
            (x, y), at = tile_of(feature, z)
            new.setdefault(base.tile_id(z, x, y), []).append(encoded_point(feature, at))
    out, had, count = {}, {}, 0
    for tid, stored in entries.items():
        if stored not in had:
            had[stored] = b'\x0a\x05place' in gzip.decompress(stored)
        if had[stored] or tid in new:
            data = gzip.decompress(stored)
            changed = with_islands(data, new.get(tid, []))
            if changed != data:
                count += 1
                stored = gzip.compress(changed, 9, mtime=0) if changed else None
        if stored is not None:
            out[tid] = stored
    lost = sorted(tid for tid in new if tid not in entries)
    metadata['islands'] = f'decision 1252: one name an island, from the extract {os.path.basename(extract)}, data to {newest}'
    slim.write_archive(path, out, metadata, header)
    print(f'{path}: {len(labels)} islands and islets named once each, {count:,} tiles written again'
          + (f', {len(lost)} tiles of theirs not in the file' if lost else '') + f'; {os.path.getsize(path):,} bytes', flush=True)


# --- check -----------------------------------------------------------------

def check(path, zoom=12):
    entries, _, _ = slim.read_archive(path)
    left, seen, names = 0, {}, {}
    for tid, stored in entries.items():
        z, x, y = slim.zxy(tid)
        if stored not in seen:
            seen[stored] = 0
            for layer in slim.decode_tile(gzip.decompress(stored)):
                for _, _, kind, geometry in layer['features']:
                    if kind == 3:
                        seen[stored] += sum(on_edge(polygon, layer['extent']) for polygon in polygons_of(rings_of(geometry)))
        left += seen[stored]
        if z == zoom:
            for layer in slim.decode_tile(gzip.decompress(stored)):
                if layer['name'] == 'place':
                    for feature in layer['features']:
                        if is_island(feature):
                            name = dict(feature[1]).get('name', b'')[2:].decode()
                            names.setdefault(name, []).append((x, y))
    # The same name within a tile of itself: one island named again.
    again = {name: len(tiles) for name, tiles in names.items()
             if any(abs(a[0] - b[0]) <= 1 and abs(a[1] - b[1]) <= 1 for i, a in enumerate(tiles) for b in tiles[i + 1:])}
    print(f'{path}: {left:,} polygons with a hole on their tile\'s edge; at zoom {zoom}, {sum(len(t) for t in names.values())} names of '
          f'{len(names)} islands and islets, {len(again)} of them again within a tile: '
          + ', '.join(f'{name} ×{count}' for name, count in sorted(again.items(), key=lambda item: -item[1])[:12]), flush=True)
    return left


# --- self-test -------------------------------------------------------------

def selftest():
    low, high = -base.BUFFER, base.EXTENT + base.BUFFER
    box = [(low, low), (high, low), (high, high), (low, high)]

    def area(polygons):
        return sum(base.shoelace(ring) for polygon in polygons for ring in polygon)

    def valid(polygons):
        for polygon in polygons:
            assert base.shoelace(polygon[0]) > 0, 'an outer ring clockwise'
            assert all(base.shoelace(ring) < 0 for ring in polygon[1:]), 'holes the other way'
            assert not on_edge(polygon, base.EXTENT), 'no hole on the edge'

    # An island inside: as it was, the same lists.
    island = [(100, 100), (100, 300), (300, 300), (300, 100)]
    assert base.shoelace(island) < 0
    assert base.mended([box, island]) == [[box, island]]
    # Land across the west edge: one outer ring round the sea, no hole.
    west = [(low, 1000), (low, 3000), (2000, 3000), (2000, 1000)]
    out = base.mended([box, west])
    valid(out)
    assert len(out) == 1 and len(out[0]) == 1 and area(out) == area([[box, west]])
    assert set(out[0][0]) == set(box) | set(west)
    # Land from the west edge to the east: two seas, the island in the south one.
    belt = [(low, 1000), (low, 2000), (high, 2000), (high, 1000)]
    south = [(500, 3000), (500, 3500), (900, 3500), (900, 3000)]
    out = base.mended([box, belt, south])
    valid(out)
    assert sorted(len(polygon) for polygon in out) == [1, 2] and area(out) == area([[box, belt, south]])
    assert [polygon for polygon in out if len(polygon) == 2][0][1] == south
    # Two lands, the harbour between them, as Kowloon and Hong Kong Island.
    north = [(low, low), (low, 2800), (1500, 3200), (high, 2900), (high, low)]
    island2 = [(low, 3400), (low, high), (3700, high), (3700, 3300)]
    assert base.shoelace(north) < 0 and base.shoelace(island2) < 0
    out = base.mended([box, north, island2])
    valid(out)
    assert len(out) == 1 and area(out) == area([[box, north, island2]])
    # A hole that only touches the edge moves in off it.
    touch = [(low, 500), (300, 700), (300, 300)]
    assert base.shoelace(touch) < 0
    out = base.mended([box, touch])
    valid(out)
    assert out == [[box, [(low + 1, 500), (300, 700), (300, 300)]]]
    # An islet that reaches a little over the shore (simplified) stays, a
    # hole in the sea that holds most of it; one all on the land is gone.
    islet = [(1990, 1500), (2100, 1600), (2100, 1400)]
    inland = [(500, 1500), (700, 1600), (700, 1400)]
    assert base.shoelace(islet) < 0 and base.shoelace(inland) < 0
    out = base.mended([box, west, islet, inland])
    valid(out)
    assert len(out) == 1 and out[0][1:] == [islet]
    # All land: nothing; a lake cut at the edge with its island cut too.
    assert base.mended([box, box[::-1]]) == []
    lake = [(low, 100), (2000, 100), (2000, 2000), (low, 2000)]
    isle = [(low, 500), (low, 900), (700, 900), (700, 500)]
    assert base.shoelace(lake) > 0 and base.shoelace(isle) < 0
    out = base.mended([lake, isle])
    valid(out)
    assert len(out) == 1 and len(out[0]) == 1 and area(out) == area([[lake, isle]])
    # A sea box that ends inside the tile (the box's own edge).
    edge = [(0, low), (high, low), (high, high), (0, high)]
    shore = [(1000, low), (1000, 800), (3000, 800), (3000, low)]
    assert base.shoelace(shore) < 0
    out = base.mended([edge, shore])
    valid(out)
    assert len(out) == 1 and area(out) == area([[edge, shore]])
    # Mended once: the same again.
    for polygon in out:
        assert base.mended(polygon) == [polygon]

    # A tile: only the layer that changes is encoded again, and once only.
    ocean = base.field_bytes(1, b'ocean')

    def layer(name, rings):
        return slim.encode_layer({'name': name, 'extent': base.EXTENT, 'features': [(None, [('class', ocean)], 3, commands_of(rings))]})
    park = layer('park', [box, island])
    tile = base.field_bytes(3, layer('water', [box, north, island2])) + base.field_bytes(3, park)
    new = mended_tile(tile)
    layers = slim.decode_tile(new)
    assert [entry['name'] for entry in layers] == ['water', 'park']
    assert new.endswith(base.field_bytes(3, park)), 'other layers byte for byte'
    assert polygons_of(rings_of(layers[0]['features'][0][3])) == base.mended([box, north, island2])
    assert mended_tile(new) is None
    assert mended_tile(base.field_bytes(3, layer('water', [box, box[::-1]]))) == b''

    # Islands: a tile's names of islands for new ones, the towns kept.
    town = (None, [('class', base.field_bytes(1, b'town')), ('name', base.field_bytes(1, b'A'))], 1, [9, 20, 20])
    old = (None, [('class', base.field_bytes(1, b'island')), ('name', base.field_bytes(1, b'B'))], 1, [9, 40, 40])
    place = slim.encode_layer({'name': 'place', 'extent': base.EXTENT, 'features': [old, town, old]})
    feature = base.point_feature('place', 8, {'class': 'island', 'name': 'B'}, 114.2, 22.25)
    (x, y), at = tile_of(feature, 12)
    assert (x, y) == (3347, 1788) and 0 <= at[0] < base.EXTENT and 0 <= at[1] < base.EXTENT
    assert base.encode_geometry(feature, 12, x, y, 1 << 12, 0) == encoded_point(feature, at)[3]
    tile = base.field_bytes(3, park) + base.field_bytes(3, place)
    new = with_islands(tile, [encoded_point(feature, at)])
    layers = slim.decode_tile(new)
    assert [entry['name'] for entry in layers] == ['park', 'place']
    assert layers[1]['features'] == [town, encoded_point(feature, at)]
    assert with_islands(new, [encoded_point(feature, at)]) == new
    assert with_islands(base.field_bytes(3, park), []) == base.field_bytes(3, park)
    print('mend_tiles: self-test passed')


if __name__ == '__main__':
    arguments = sys.argv[1:]
    if arguments == ['--selftest']:
        selftest()
    elif len(arguments) >= 2 and arguments[0] == 'polygons':
        for file in arguments[1:]:
            polygons(file)
    elif len(arguments) == 3 and arguments[0] == 'islands':
        islands(arguments[1], arguments[2])
    elif len(arguments) >= 2 and arguments[0] == 'check':
        sys.exit(1 if sum([check(file) for file in arguments[1:]]) else 0)
    else:
        sys.exit(__doc__)
