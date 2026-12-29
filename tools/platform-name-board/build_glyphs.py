#!/usr/bin/env python3
"""Decision 882: the platform name boards' letters (`Map3DBoardGlyphs`).

Every character of the game's bundled names (each string in the JSON
files under `RailwayGameApp/Resources`, the base map aside), of the words a
train's destination sign writes (`SIGN_WORDS`, decision 2368), kana, and
Latin letters, figures and signs, drawn from Noto Sans TC Bold (SIL Open
Font License 1.1, `Licenses/` beside it in the app) on a grid of
`GRID` cells, each glyph kept as the fewest rectangles a greedy merge of
its filled cells gives.

Decision 2368: a character the first font has not (most of Japan's own
forms, 桜 and 薬; the accented Latin letters) is drawn from the next one
given, and one that none has is left out: it was the font's crossed box.

The Swift file it writes is generated; run again when names with new
characters are bundled:

    noto=https://cdn.jsdelivr.net/gh/notofonts
    curl -sSL -o /tmp/NotoSansTC-Bold.otf \
      $noto/noto-cjk@main/Sans/SubsetOTF/TC/NotoSansTC-Bold.otf
    curl -sSL -o /tmp/NotoSansCJKtc-Bold.otf \
      https://raw.githubusercontent.com/notofonts/noto-cjk/main/Sans/OTF/TraditionalChinese/NotoSansCJKtc-Bold.otf
    curl -sSL -o /tmp/NotoSans-Bold.ttf \
      $noto/notofonts.github.io@main/fonts/NotoSans/unhinted/ttf/NotoSans-Bold.ttf
    python3 -I tools/platform-name-board/build_glyphs.py \
      /tmp/NotoSansTC-Bold.otf /tmp/NotoSansCJKtc-Bold.otf /tmp/NotoSans-Bold.ttf \
      > /tmp/Map3DBoardGlyphsData.swift
    mv /tmp/Map3DBoardGlyphsData.swift Sources/GamePresentation/Map3DBoardGlyphsData.swift

Needs Pillow. The font files are not committed.
"""
import base64
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

GRID = 16
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
RESOURCES = os.path.join(ROOT, 'RailwayGameApp', 'Resources')

# Decision 2368: what the destination signs of the five maps' trains write
# beside a station's name (`Map3DTrainDestination`), and the signs round it.
SIGN_WORDS = [
    # Taiwan
    '區間', '區間快', '自強', '莒光', '復興', '普通', '太魯閣', '普悠瑪', '新自強', '高鐵', '捷運', '輕軌', '直達', '環狀', '阿里山號', '神木', '夜車', '回送',
    # Japan
    '普通', '各停', '各駅停車', '準急', '区間準急', '急行', '区間急行', '通勤急行', '快速', '区間快速', '快速急行', '新快速', '特急',
    '通勤特急', '快速特急', '直通特急', '新幹線', '環状', '直通', '夜行', '高鉄', '回送', '試運転', '臨時', '団体', '行き', '方面', '々児姫',
    # Hong Kong
    '東鐵', '屯馬', '荃灣', '港島', '觀塘', '將軍澳', '東涌', '機場', '機場快綫', '南港島', '迪士尼', '往', '不載客',
    # Finland, and English on every map
    'Local', 'Express', 'Rapid', 'Limited', 'Special', 'Semi', 'Non-stop', 'Loop', 'Shinkansen', 'HSR', 'IC', 'InterCity', 'Pendolino',
    'Lähijuna', 'Yöjuna', 'Pikajuna', 'Rengas', 'Ei matkustajille', 'Närtåg', 'Nattåg', 'Snälltåg', 'Ring', 'Ej i trafik',
    '→←↑↓⇒⇔・●○◎■□▲▼★☆♪', '（）「」『』【】〔〕［］〈〉《》', '、。，．：；！？／＆～－ー―…＋',
]


def characters():
    chars = set()

    def walk(value):
        if isinstance(value, dict):
            for key, item in value.items():
                chars.update(key)
                walk(item)
        elif isinstance(value, list):
            for item in value:
                walk(item)
        elif isinstance(value, str):
            chars.update(value)

    for folder, dirs, files in os.walk(RESOURCES):
        dirs[:] = sorted(d for d in dirs if d != 'BaseMap')
        for name in sorted(files):
            if name.endswith('.json'):
                with open(os.path.join(folder, name), encoding='utf-8') as handle:
                    walk(json.load(handle))
    wide = {c for c in chars if ord(c) >= 0x2E80 and not 0xE000 <= ord(c) <= 0xF8FF}
    latin = {chr(c) for c in range(0x21, 0x7F)} | {chr(c) for c in range(0xC0, 0x180)} - {'×', '÷'}
    kana = {chr(c) for c in range(0x3041, 0x3097)} | {chr(c) for c in range(0x30A1, 0x30FB)} | {'ー', '・', '〇'}
    # The full-width letters, figures and signs: ！ to ～.
    full = {chr(c) for c in range(0xFF01, 0xFF5F)}
    signs = {c for word in SIGN_WORDS for c in word}
    return sorted(wide | latin | kana | full | signs)


def rectangles(cells):
    """The filled cells as rectangles: runs along each row, a run grown
    down while the rows below hold the same run."""
    filled = [row[:] for row in cells]
    found = []
    for y in range(GRID):
        x = 0
        while x < GRID:
            if not filled[y][x]:
                x += 1
                continue
            end = x
            while end + 1 < GRID and filled[y][end + 1]:
                end += 1
            bottom = y
            while bottom + 1 < GRID and all(filled[bottom + 1][x:end + 1]):
                bottom += 1
            for row in range(y, bottom + 1):
                for col in range(x, end + 1):
                    filled[row][col] = False
            found.append((x, y, end - x + 1, bottom - y + 1))
            x = end + 1
    return found


def main():
    if len(sys.argv) < 2:
        sys.exit('usage: build_glyphs.py FONT [FALLBACK_FONT ...]')
    # The em a little under the grid, so strokes keep a cell's margin.
    scale = 4
    size = GRID * scale * 15 // 16
    baseline = GRID * scale * 13 // 16  # from the top
    fonts = []
    for path in sys.argv[1:]:
        # The basic layout on every machine, and each advance from a font of
        # 1,000 pixels to the em, so no hinting rounds it.
        font = ImageFont.truetype(path, size, layout_engine=ImageFont.Layout.BASIC)
        units = ImageFont.truetype(path, 1000, layout_engine=ImageFont.Layout.BASIC)
        fonts.append((font, units, font.getmetrics()[0], bytes(font.getmask('\uffff'))))
    entries, dropped = [], []
    for char in characters():
        if char.isspace():
            continue
        found = next(((f, u, a) for f, u, a, box in fonts if f.getmask(char).getbbox() and bytes(f.getmask(char)) != box), None)
        if found is None:
            dropped.append(char)
            continue
        font, units, ascent = found
        advance = units.getlength(char) / 1000 * size / scale
        image = Image.new('L', (GRID * scale, GRID * scale), 0)
        width = round(advance * scale)
        x0 = max(0, (GRID * scale - width) // 2) if advance > GRID * 0.75 else 0
        ImageDraw.Draw(image).text((x0, baseline - ascent), char, fill=255, font=font)
        small = image.resize((GRID, GRID), Image.BOX)
        cells = [[small.getpixel((x, y)) >= 110 for x in range(GRID)] for y in range(GRID)]
        rects = rectangles(cells)
        if not rects:
            dropped.append(char)
            continue
        cells_wide = GRID if advance > GRID * 0.75 else max(1, min(GRID, round(advance)))
        data = bytes([cells_wide - 1, len(rects)]) + b''.join(
            bytes([(x << 4) | y, ((w - 1) << 4) | (h - 1)]) for x, y, w, h in rects)
        entries.append((char, data))
    rect_total = sum(e[1][1] for e in entries)
    blob = b''.join(c.encode('utf-8') + d for c, d in entries)
    encoded = base64.b64encode(blob).decode('ascii')
    lines = [encoded[i:i + 116] for i in range(0, len(encoded), 116)]
    out = sys.stdout
    out.write('// Generated by tools/platform-name-board/build_glyphs.py (decision 882); do not edit.\n')
    out.write(f'// {len(entries)} glyphs, {rect_total} rectangles, from Noto Sans TC Bold, then\n')
    out.write('// Noto Sans CJK TC Bold and Noto Sans Bold (SIL Open Font License 1.1),\n')
    out.write('// on a 16-cell grid.\n\n')
    out.write('extension Map3DBoardGlyphs {\n')
    out.write('    /// Each glyph: its character in UTF-8, its width in cells less one, its\n')
    out.write('    /// rectangles\' count, then two bytes each (x and y from the top left,\n')
    out.write('    /// width and height less one, four bits each); in Base64.\n')
    out.write('    static let packed = """\n')
    for line in lines:
        out.write(f'        {line}\n')
    out.write('        """\n}\n')
    print(f'{len(entries)} glyphs, {rect_total} rectangles, {len(encoded)} bytes; in no font: {" ".join(f"U+{ord(c):04X}" for c in dropped)}', file=sys.stderr)


if __name__ == '__main__':
    main()
