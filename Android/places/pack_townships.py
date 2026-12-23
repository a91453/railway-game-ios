#!/usr/bin/env python3
"""Decision 1907: Taiwan's townships and districts, as the Android app reads them.

    python3 -I Android/places/pack_townships.py PLACE_NAMES.json OUT.txt

Reads the iOS app's `taiwan_place_names.json` (made by tools/place-names from
OpenStreetMap, ODbL 1.0) and writes the townships' names and outlines only:
the villages, wards and hamlets in it are never shown, so the app does not
carry them. The Gradle build runs it (`taiwanTownships` in
app/build.gradle.kts), so the repository holds no second copy. Python's own
library only.

The file, UTF-8, one record a line:

    scale <units in a degree>
    township <Chinese name><TAB><English name, or nothing>
    ring <latitude> <longitude> <step north> <step east> ...

A ring belongs to the township above it; its first point is whole, each next
one a step from the one before.
"""
import json
import sys


def packed(source):
    out = [
        '# Decision 1907. Townships and districts of Taiwan; made by',
        '# Android/places/pack_townships.py. (c) OpenStreetMap contributors, ODbL 1.0.',
        f"scale {int(source['scale'])}",
    ]
    for township in source['townships']:
        names = [township['name'], township.get('en') or '']
        if not names[0] or any(c in name for name in names for c in '\t\r\n'):
            raise SystemExit(f'a name this file cannot hold: {names}')
        out.append('township ' + '\t'.join(names))
        for ring in township['rings']:
            if len(ring) < 6 or len(ring) % 2:
                raise SystemExit(f'{names[0]}: a ring is at least three points, each two numbers')
            out.append('ring ' + ' '.join(str(int(n)) for n in ring))
    return '\n'.join(out) + '\n'


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    with open(sys.argv[1], encoding='utf-8') as file:
        text = packed(json.load(file))
    with open(sys.argv[2], 'w', encoding='utf-8', newline='\n') as file:
        file.write(text)
