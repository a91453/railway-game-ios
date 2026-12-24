#!/usr/bin/env python3
"""Decision 1950: each map's people and jobs, as the Android network overview reads them.

    python3 -I Android/population/pack_population.py OUT_FOLDER REGION=POPULATION.json ...

Reads the iOS app's population grids (the maps' own
censuses, each file's `licence` and `credit`) and writes one OUT_FOLDER/REGION.bin
each: the residents of every cell and its jobs of all kinds added up, without
the kinds apart, which this app never shows. The Gradle build runs it
(`populationGrids` in app/build.gradle.kts), so the repository holds no second
copy. Python's own library only.

The file, big-endian, as Java's DataInputStream reads it (PopulationGrid.kt):

    int     0x414C5047 ("ALPG")
    short   1, the format's version
    UTF     the data's credit (a short length, then UTF-8)
    double  north, west, cellDegrees
    int     rows, columns, cells
    rows    times: varint, how many of the cells are in the row
    cells   times: varint, columns past the cell before it in its row
                   (the first: past column -1); varint people; varint jobs

A varint is 7 bits a byte, the least first, the top bit set but on the last.
Cells are in rows from the north, then from the west; none is empty.
"""
import json
import os
import struct
import sys

MAGIC = 0x414C5047
VERSION = 1


def varint(value):
    out = bytearray()
    while value > 0x7F:
        out.append(value & 0x7F | 0x80)
        value >>= 7
    out.append(value)
    return bytes(out)


def packed(source):
    cells = {}
    kinds = [(0, source['runs'])] + [(1, runs) for runs in source.get('jobs', {}).values()]
    for kind, runs in kinds:
        for run in runs:
            for offset, count in enumerate(run['p']):
                if count < 0 or run['r'] < 0 or run['c'] < 0:
                    raise SystemExit(f"a cell this file cannot hold: row {run['r']}, column {run['c'] + offset}")
                if count:
                    cells.setdefault((run['r'], run['c'] + offset), [0, 0])[kind] += int(count)
    order = sorted(cells)
    rows = 1 + max((row for row, _ in order), default=-1)
    columns = 1 + max((column for _, column in order), default=-1)
    in_row = [0] * rows
    for row, _ in order:
        in_row[row] += 1

    credit = source['credit'].encode('utf-8')
    if '\0' in source['credit'] or max(map(ord, source['credit']), default=0) > 0xFFFF:
        raise SystemExit('a credit DataInputStream.readUTF cannot read')
    out = bytearray(struct.pack('>IHH', MAGIC, VERSION, len(credit)) + credit)
    out += struct.pack('>dddiii', source['north'], source['west'], source['cellDegrees'], rows, columns, len(order))
    for count in in_row:
        out += varint(count)
    last = (-1, -1)
    for row, column in order:
        people, jobs = cells[row, column]
        before = last[1] if last[0] == row else -1
        out += varint(column - before) + varint(people) + varint(jobs)
        last = (row, column)
    return bytes(out)


if __name__ == '__main__':
    if len(sys.argv) < 3 or not all('=' in argument for argument in sys.argv[2:]):
        raise SystemExit(__doc__)
    for argument in sys.argv[2:]:
        region, path = argument.split('=', 1)
        with open(path, encoding='utf-8') as file:
            data = packed(json.load(file))
        with open(os.path.join(sys.argv[1], region + '.bin'), 'wb') as file:
            file.write(data)
