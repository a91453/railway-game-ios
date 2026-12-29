#!/usr/bin/env python3
"""Decision 2371: each map's heights, as the mountains round the Android 3D map read them.

    python3 -I Android/horizon/pack_horizon_heights.py OUT_FOLDER REGION=HEIGHTS.dat ...

Reads the iOS app's heights files (`TWHG` v1, RailwayGameApp/Resources) and
writes one OUT_FOLDER/REGION.bin each: of every square of 4 x 4 cells (some
230 m) its highest height, which is all Map3DHorizonWindow reads, in a
twentieth of the bytes. The Gradle build runs it (`horizonHeights` in
app/build.gradle.kts), so the repository holds no second copy. Python's own
library only.

The file is laid out as the one it is made from, little-endian
(Map3DHeightFile in Map3DHorizonRingsEngine.kt):

    4 bytes "TWHM"
    short   1, the format's version
    short   4, the cells a side of a square
    double  north, west, cellDegrees of the file it is made from
    int     its rows, its columns
    int     times the rows of squares and one: where each row starts
    rows    varint differences (zigzag) with runs of zeros: 0, then how many

A square past the last row or column counts only the cells it has.
"""
import os
import struct
import sys

HEADER = 40
SIDE = 4


def varint(value):
    out = bytearray()
    while value > 0x7F:
        out.append(value & 0x7F | 0x80)
        value >>= 7
    out.append(value)
    return bytes(out)


def rows_of(data):
    """The file's corner, cell and size, and its rows of heights one by one."""
    if data[:4] != b'TWHG' or struct.unpack_from('<h', data, 4)[0] != 1:
        raise SystemExit('not a TWHG v1 heights file')
    north, west, cell, rows, columns = struct.unpack_from('<dddii', data, 8)
    starts = struct.unpack_from(f'<{rows + 1}i', data, HEADER)
    body = HEADER + 4 * (rows + 1)
    if body + starts[-1] != len(data):
        raise SystemExit('the heights do not fill the file')

    def decoded():
        for row in range(rows):
            at, end = body + starts[row], body + starts[row + 1]
            height, line = 0, []

            def number():
                nonlocal at
                value = shift = 0
                while True:
                    byte = data[at]
                    at += 1
                    value |= (byte & 0x7F) << shift
                    if byte < 0x80:
                        return value
                    shift += 7

            while at < end:
                value = number()
                if value == 0:
                    line.extend([height] * number())
                else:
                    height += (value >> 1) ^ -(value & 1)
                    line.append(height)
            if len(line) != columns or at != end:
                raise SystemExit(f'row {row} does not hold {columns} heights')
            yield line

    return (north, west, cell, rows, columns), decoded()


def encoded(line):
    out = bytearray()
    height = at = 0
    while at < len(line):
        change = line[at] - height
        if change:
            out += varint(change * 2 if change > 0 else -change * 2 - 1)
            height = line[at]
            at += 1
            continue
        first = at
        while at < len(line) and line[at] == height:
            at += 1
        out += b'\0' + varint(at - first)
    return bytes(out)


def packed(data):
    (north, west, cell, rows, columns), heights = rows_of(data)
    lines = []
    highest = None
    for row, line in enumerate(heights):
        highest = line if highest is None else list(map(max, highest, line))
        if row % SIDE == SIDE - 1 or row == rows - 1:
            lines.append(encoded([max(highest[at:at + SIDE]) for at in range(0, columns, SIDE)]))
            highest = None
    starts = [0]
    for line in lines:
        starts.append(starts[-1] + len(line))
    head = b'TWHM' + struct.pack('<hhdddii', 1, SIDE, north, west, cell, rows, columns)
    return head + struct.pack(f'<{len(starts)}i', *starts) + b''.join(lines)


def main():
    folder = sys.argv[1]
    for pair in sys.argv[2:]:
        region, _, path = pair.partition('=')
        with open(path, 'rb') as file:
            data = packed(file.read())
        with open(os.path.join(folder, f'{region}.bin'), 'wb') as file:
            file.write(data)


if __name__ == '__main__':
    main()
