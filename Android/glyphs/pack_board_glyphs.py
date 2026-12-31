#!/usr/bin/env python3
"""Decision 2376: the station boards' letters, as the Android trains' lit signs read them.

    python3 -I Android/glyphs/pack_board_glyphs.py Map3DBoardGlyphsData.swift OUT.bin

Reads the Base64 in Sources/GamePresentation/Map3DBoardGlyphsData.swift (made
by tools/platform-name-board/build_glyphs.py) and writes its bytes. The Gradle
build runs it (`boardGlyphs` in app/build.gradle.kts), so the repository holds
no second copy. Python's own library only.

The file, little-endian (TrainBoardGlyphFile.kt reads it):

    4 bytes "RGBG"
    short   1, the format's version
    short   how many glyphs
    int     how many rectangles they have together
    glyphs  each: the character in UTF-8, its width in cells less one, its
            rectangles' count, then two bytes a rectangle (x and y from the
            top left, width and height less one, four bits each)

What does not add up (a letter past the 16 cells, a character twice, another
count than the Swift file says) stops the build.
"""
import base64
import re
import struct
import sys

GRID = 16


def payload(source):
    """The Swift file's bytes, and how many glyphs and rectangles it says it has."""
    counts = re.search(r'^// (\d+) glyphs, (\d+) rectangles', source, re.M)
    text = re.search(r'static let packed = """\n(.*?)"""', source, re.S)
    if not counts or not text:
        raise SystemExit('not Map3DBoardGlyphsData.swift')
    return base64.b64decode(''.join(text.group(1).split()), validate=True), int(counts.group(1)), int(counts.group(2))


def counted(data):
    """How many glyphs and rectangles are in `data`, each looked at."""
    seen, rectangles, at = set(), 0, 0
    while at < len(data):
        lead = data[at]
        length = 1 if lead < 0x80 else 2 if lead < 0xE0 else 3 if lead < 0xF0 else 4
        character = data[at:at + length].decode('utf-8')
        at += length
        if at + 2 > len(data):
            raise SystemExit(f'{character!r} is cut short')
        width, count = data[at] + 1, data[at + 1]
        at += 2
        if at + 2 * count > len(data):
            raise SystemExit(f'{character!r} is cut short')
        if character in seen or width > GRID:
            raise SystemExit(f'{character!r} is there twice, or wider than {GRID} cells')
        for place, size in zip(data[at:at + 2 * count:2], data[at + 1:at + 2 * count:2]):
            if (place >> 4) + (size >> 4) + 1 > GRID or (place & 15) + (size & 15) + 1 > GRID:
                raise SystemExit(f'{character!r} is past its {GRID} cells')
        seen.add(character)
        rectangles += count
        at += 2 * count
    return len(seen), rectangles


def packed(source):
    data, glyphs, rectangles = payload(source)
    if counted(data) != (glyphs, rectangles):
        raise SystemExit(f'{counted(data)} glyphs and rectangles, not {(glyphs, rectangles)}')
    return b'RGBG' + struct.pack('<HHI', 1, glyphs, rectangles) + data


def main():
    with open(sys.argv[1], encoding='utf-8') as file:
        data = packed(file.read())
    with open(sys.argv[2], 'wb') as file:
        file.write(data)


if __name__ == '__main__':
    main()
