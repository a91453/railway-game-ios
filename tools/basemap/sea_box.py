#!/usr/bin/env python3
"""Decision 1117: a copy of a base map `build_basemap.py` wrote whose sea
MapLibre Android draws as the sea.

    python3 -I tools/basemap/sea_box.py IN.pmtiles OUT.pmtiles
    python3 -I tools/basemap/sea_box.py --selftest

`build_basemap.sea` gives the sea as one polygon: a box with the land as
holes. Cut into a tile, the box is the tile's square BUFFER past its edges
and the land is clipped to the same square, so wherever land crosses a
tile's edge the hole runs along the outer ring. MapLibre Android 13.8
fills such a polygon wrong (the hole is lost and the whole tile is sea;
measured on the Android 13 emulator with both its Vulkan and its OpenGL ES
library), while MapLibre iOS 7.0 draws it as meant.

This writes every tile again with that square GROW further out, so no hole
touches it; what is drawn inside the tile is the same. Everything else in
the archive is kept byte for byte. A file already grown is written
unchanged. The Android build runs it on the copy of Taiwan's tiles the app
carries (`Android/app/build.gradle.kts`); the iOS app's file is not
touched.
"""
import gzip
import importlib.util
import os
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
# `build_basemap` reads the coastline with numpy, which a machine that only
# builds the Android app need not have; nothing here asks for a coastline.
if importlib.util.find_spec('numpy') is None:
    sys.modules.setdefault('build_water_grid', types.SimpleNamespace(coastline=None))
import build_basemap as base  # noqa: E402
import slim_tiles as slim  # noqa: E402

# How much further out than the tile's buffer the sea's square goes.
GROW = 192
OCEAN = base.field_bytes(1, b'ocean')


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


def grown(geometry, extent):
    """A sea polygon's commands with its outer square GROW further out, or
    None when its outer ring is not the tile's buffered square."""
    low, high = -base.BUFFER, extent + base.BUFFER
    rings = rings_of(geometry)
    if not rings or len(rings[0]) != 4 or any(c not in (low, high) for point in rings[0] for c in point):
        return None
    rings[0] = [tuple(low - GROW if c == low else high + GROW for c in point) for point in rings[0]]
    return commands_of(rings)


def grown_tile(data):
    """A tile's bytes (unzipped) with its sea grown, or None when nothing
    in it changes. Only the `water` layer is read."""
    out, changed = [], False
    for number, wire, value in slim._fields(data):
        if number != 3 or wire != 2:
            raise ValueError('not a vector tile')
        if b'\x0a\x05water' not in value[:16]:
            out.append(value)
            continue
        layer = slim.decode_layer(value)
        features = []
        for fid, tags, kind, geometry in layer['features']:
            if kind == 3 and ('class', OCEAN) in tags:
                new = grown(geometry, layer['extent'])
                if new is not None:
                    geometry, changed = new, True
            features.append((fid, tags, kind, geometry))
        out.append(slim.encode_layer(dict(layer, features=features)))
    return b''.join(base.field_bytes(3, layer) for layer in out) if changed else None


def main(source, target):
    entries, metadata, header = slim.read_archive(source)
    out, done, count = {}, {}, 0
    for tid, stored in entries.items():
        if stored not in done:
            new = grown_tile(gzip.decompress(stored))
            done[stored] = stored if new is None else gzip.compress(new, 9, mtime=0)
            count += new is not None
        out[tid] = done[stored]
    slim.write_archive(target, out, metadata, header)
    print(f'{target}: the sea grown in {count:,} of {len(done):,} different tiles', flush=True)


def selftest():
    low, high = -base.BUFFER, base.EXTENT + base.BUFFER
    box = [(low, low), (high, low), (high, high), (low, high)]
    hole = [(low, 100), (low, 4000), (3000, 4000), (3000, 100)]
    geometry = commands_of([box, hole])
    assert rings_of(geometry) == [box, hole]
    new = rings_of(grown(geometry, base.EXTENT))
    assert new[1] == hole, 'the land is as it was'
    assert sorted(set(c for point in new[0] for c in point)) == [low - GROW, high + GROW]
    assert grown(commands_of(new), base.EXTENT) is None, 'grown once only'
    assert grown(commands_of([hole]), base.EXTENT) is None, 'a lagoon is no square'

    def layer(name, cls, commands):
        return slim.encode_layer({'name': name, 'extent': base.EXTENT, 'features': [(None, [('class', base.field_bytes(1, cls))], 3, commands)]})
    park = layer('park', b'ocean', geometry)
    tile = base.field_bytes(3, layer('water', b'ocean', geometry)) + base.field_bytes(3, park)
    out = grown_tile(tile)
    layers = slim.decode_tile(out)
    assert [entry['name'] for entry in layers] == ['water', 'park']
    assert rings_of(layers[0]['features'][0][3]) == new
    assert out.endswith(base.field_bytes(3, park)), 'other layers byte for byte'
    assert grown_tile(out) is None
    assert grown_tile(base.field_bytes(3, layer('water', b'lake', geometry))) is None, 'only the sea'
    print('sea_box: self-test passed')


if __name__ == '__main__':
    if sys.argv[1:] == ['--selftest']:
        selftest()
    elif len(sys.argv) == 3:
        main(sys.argv[1], sys.argv[2])
    else:
        sys.exit(__doc__)
