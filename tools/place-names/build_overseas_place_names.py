#!/usr/bin/env python3
"""Builds offline multilingual `place_names.json` packs for Hong Kong,
Rovaniemi (Lapland), and Fukuoka (Kyushu + Yamaguchi) from commercially clear
official sources (Decision 1248 / OVERSEAS-PLACE-NAMES-HK-FI-JP-1218).

All outputs match the compact integer delta-ring JSON format read by
`PlaceNames.init(data:)` (`scale = 100_000`, `places`, `wards`, `townships`),
with optional `namesInLatin` and per-entry Japanese (`ja`) fields while keeping
full compatibility with `taiwan_place_names.json`.

Important legal note for Japan:
  MLIT National Land Numerical Information N03-2026 (`KS-META-N03-20260101.xml`)
  carries a Survey Act reproduction approval clause requiring permission from the
  Director-General of GSI and lacks an in-app embedding exemption. Therefore
  this pipeline NEVER embeds N03 geometry; instead it builds all Japan
  municipality and designated-city ward boundaries cleanly by dissolving e-Stat
  2020 Population Census small-area boundaries (`HCODE == 8101`), paired with:
    - Ministry of Internal Affairs and Communications municipal codes (PDL 1.0)
    - Japan Post `utf_ken_all.zip` and `KEN_ALL_ROME.zip` (copyright waived)
    - Wikidata `P429` labels (CC0) + deterministic Traditional Chinese tables.

Usage:
    python3 -I tools/place-names/build_overseas_place_names.py --self-test
    python3 -I tools/place-names/build_overseas_place_names.py fetch hongkong /tmp/pn_cache
    python3 -I tools/place-names/build_overseas_place_names.py build hongkong /tmp/pn_cache RailwayGameApp/Resources/MapPacks/hongkong/place_names.json
    python3 -I tools/place-names/build_overseas_place_names.py fetch rovaniemi /tmp/pn_cache
    python3 -I tools/place-names/build_overseas_place_names.py build rovaniemi /tmp/pn_cache RailwayGameApp/Resources/MapPacks/rovaniemi/place_names.json
    python3 -I tools/place-names/build_overseas_place_names.py fetch fukuoka /tmp/pn_cache
    python3 -I tools/place-names/build_overseas_place_names.py build fukuoka /tmp/pn_cache RailwayGameApp/Resources/MapPacks/fukuoka/place_names.json
"""

from __future__ import annotations

import argparse
import csv
import io
import json
import math
import os
import re
import ssl
import subprocess
import sys
import unicodedata
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from collections import defaultdict

SCALE = 100_000

HK_HAD_URL = (
    "https://portal.csdi.gov.hk/server/rest/services/common/"
    "had_rcd_1634523272907_75218/FeatureServer/0/query"
    "?where=1%3D1&outFields=*&outSR=4326&f=geojson"
)
HK_LANDSD_PTS_URL = (
    "https://portal.csdi.gov.hk/server/rest/services/common/"
    "landsd_rcd_1648571595120_89752/FeatureServer/0/query"
    "?where=1%3D1&outFields=*&outSR=4326&f=geojson&resultRecordCount=3000"
)
HK_LANDSD_TBL_URL = (
    "https://portal.csdi.gov.hk/server/rest/services/common/"
    "landsd_rcd_1648571595120_89752/FeatureServer/1000/query"
    "?where=1%3D1&outFields=*&f=json&resultRecordCount=3000"
)

FI_KUNTA_URL = (
    "https://kartat.kapsi.fi/files/kuntajako/kuntajako_100k/etrs89/gpkg/"
    "TietoaKuntajaosta_2026_100k.zip"
)
FI_PLACENAMES_URL = (
    "https://kartat.kapsi.fi/files/nimisto_oapif/placenames_simple/etrs89/gml/"
    "placenames_simple_2026_09.zip"
)

JP_PREFS = ("35", "40", "41", "42", "43", "44", "45", "46")
KANSAI_PREFS = ("25", "26", "27", "28", "29", "30")
JP_ESTAT_URL = (
    "https://www.e-stat.go.jp/gis/statmap-search/data"
    "?dlserveyId=A002005212020&code={pref}&coordSys=1&format=shape&downloadType=5&datum=2000"
)
JP_MIC_XLSX_URL = "https://www.soumu.go.jp/main_content/000925835.xlsx"
JP_POST_UTF_URL = "https://www.post.japanpost.jp/service/search/zipcode/download/utf/zip/utf_ken_all.zip"
JP_POST_ROME_URL = "https://www.post.japanpost.jp/service/search/zipcode/download/roman/KEN_ALL_ROME.zip"


def jp_wikidata_sparql(prefs: tuple[str, ...]) -> str:
    regex = "^(" + "|".join(prefs) + ")"
    return (
        'SELECT ?code ?labelJa ?labelTw ?labelHant ?labelEn WHERE { '
        f'?item wdt:P429 ?code . FILTER(REGEX(?code, "{regex}")) '
        'OPTIONAL { ?item rdfs:label ?labelJa FILTER(LANG(?labelJa)="ja") } '
        'OPTIONAL { ?item rdfs:label ?labelTw FILTER(LANG(?labelTw)="zh-tw") } '
        'OPTIONAL { ?item rdfs:label ?labelHant FILTER(LANG(?labelHant)="zh-hant") } '
        'OPTIONAL { ?item rdfs:label ?labelEn FILTER(LANG(?labelEn)="en") } }'
    )


JP_WIKIDATA_SPARQL = jp_wikidata_sparql(JP_PREFS)

# Matching RailwayGameApp/Resources/MapPacks/*/pack.json extents.
FUKUOKA_EXTENT = dict(south=30.98, north=34.70, west=129.34, east=132.25)
KANSAI_EXTENT = dict(south=34.15, north=35.80, west=135.00, east=136.46)

LAPLAND_MUNICIPALITIES = {
    "047": ("Enontekiö", "埃農泰基厄"),
    "148": ("Inari", "伊納里"),
    "240": ("Kemi", "凱米"),
    "241": ("Keminmaa", "凱明馬"),
    "261": ("Kittilä", "基蒂萊"),
    "273": ("Kolari", "科拉里"),
    "320": ("Kemijärvi", "凱米耶爾維"),
    "498": ("Muonio", "穆奧尼奧"),
    "583": ("Pelkosenniemi", "佩爾科森涅米"),
    "614": ("Posio", "波西奧"),
    "683": ("Ranua", "拉努阿"),
    "698": ("Rovaniemi", "羅瓦涅米"),
    "732": ("Salla", "薩拉"),
    "742": ("Savukoski", "薩武科斯基"),
    "751": ("Simo", "錫莫"),
    "758": ("Sodankylä", "索丹屈萊"),
    "845": ("Tervola", "泰爾沃拉"),
    "851": ("Tornio", "托爾尼奧"),
    "854": ("Pello", "佩洛"),
    "890": ("Utsjoki", "烏茨約基"),
    "976": ("Ylitornio", "上托爾尼奧"),
}

# Verified Traditional Chinese names for Rovaniemi rail corridor & major Lapland places
# matching `MapPacks/rovaniemi/station_names.json` plus canonical municipal centers.
LAPLAND_PLACE_CHINESE = {
    **{fin: zh for fin, zh in LAPLAND_MUNICIPALITIES.values()},
    "Muurola": "穆羅拉",
    "Misi": "米西",
    "Napapiiri": "北極圈",
    "Joulupukin Pajakylä": "聖誕老人村",
}

JP_PREF_ZH = {
    "滋賀県": "滋賀縣",
    "京都府": "京都府",
    "大阪府": "大阪府",
    "兵庫県": "兵庫縣",
    "奈良県": "奈良縣",
    "和歌山県": "和歌山縣",
    "山口県": "山口縣",
    "福岡県": "福岡縣",
    "佐賀県": "佐賀縣",
    "長崎県": "長崎縣",
    "熊本県": "熊本縣",
    "大分県": "大分縣",
    "宮崎県": "宮崎縣",
    "鹿児島県": "鹿兒島縣",
}

# Japanese Shinjitai / variant kanji -> Traditional Chinese character table.
# Intentionally avoids false merges like 筑後/筑前 -> 築 or 崎 -> 﨑.
JP_SHIN_TO_ZH = str.maketrans({
    "亜": "亞", "悪": "惡", "芦": "蘆", "圧": "壓", "囲": "圍", "医": "醫",
    "壱": "壹", "稲": "稻", "隠": "隱", "梅": "梅", "栄": "榮", "営": "營",
    "衛": "衛", "駅": "站", "円": "圓", "塩": "鹽", "縁": "緣", "艶": "艷",
    "応": "應", "横": "橫", "欧": "歐", "殴": "毆", "黄": "黃", "沖": "沖",
    "穏": "穩", "仮": "假", "価": "價", "画": "畫", "会": "會", "懐": "懷",
    "絵": "繪", "拡": "擴", "殻": "殼", "覚": "覺", "学": "學", "岳": "嶽",
    "楽": "樂", "渇": "渴", "鎌": "鐮", "勧": "勸", "巻": "卷", "歓": "歡",
    "缶": "罐", "観": "觀", "関": "關", "陥": "陷", "顔": "顏", "帰": "歸",
    "気": "氣", "亀": "龜", "偽": "僞", "戯": "戲", "犠": "犧", "旧": "舊",
    "拠": "據", "挙": "舉", "峡": "峽", "挟": "挾", "狭": "狹", "郷": "鄉",
    "響": "響", "尭": "堯", "暁": "曉", "区": "區", "駆": "驅", "勲": "勳",
    "薫": "薰", "径": "徑", "恵": "惠", "掲": "揭", "渓": "溪", "経": "經",
    "継": "繼", "茎": "莖", "蛍": "螢", "軽": "輕", "鶏": "雞", "芸": "藝",
    "欠": "缺", "倹": "儉", "剣": "劍", "圏": "圈", "検": "檢", "権": "權",
    "憲": "憲", "県": "縣", "険": "險", "顕": "顯", "験": "驗", "厳": "嚴", "戸": "戶",
    "効": "效", "広": "廣", "恒": "恆", "鉱": "礦", "号": "號", "国": "國",
    "黒": "黑", "済": "濟", "砕": "碎", "斎": "齋", "剤": "劑", "桜": "櫻",
    "冊": "冊", "雑": "雜", "参": "參", "惨": "慘", "桟": "棧", "蚕": "蠶",
    "残": "殘", "糸": "絲", "児": "兒", "辞": "辭", "湿": "濕", "実": "實",
    "写": "寫", "社": "社", "舎": "舍", "寿": "壽", "収": "收", "従": "從",
    "渋": "澀", "獣": "獸", "縦": "縱", "祝": "祝", "粛": "肅", "処": "處",
    "緒": "緒", "叙": "敘", "奨": "獎", "将": "將", "焼": "燒", "称": "稱",
    "証": "證", "乗": "乘", "剰": "剩", "壌": "壤", "嬢": "孃", "条": "條",
    "浄": "淨", "状": "狀", "畳": "疊", "譲": "讓", "醸": "釀", "嘱": "囑",
    "触": "觸", "寝": "寢", "慎": "愼", "真": "真", "尽": "盡", "図": "圖",
    "粋": "粹", "酔": "醉", "随": "隨", "髄": "髓", "数": "數", "枢": "樞",
    "瀬": "瀨", "声": "聲", "斉": "齊", "静": "靜", "摂": "攝", "節": "節",
    "専": "專", "戦": "戰", "浅": "淺", "銭": "錢", "潜": "潛", "線": "線",
    "繊": "纖", "双": "雙", "壮": "壯", "争": "爭", "総": "總", "荘": "莊",
    "装": "裝", "蔵": "藏", "臓": "臟", "属": "屬", "続": "續", "堕": "墮",
    "体": "體", "対": "對", "帯": "帶", "滞": "滯", "台": "台", "滝": "瀧",
    "択": "擇", "沢": "澤", "単": "單", "担": "擔", "胆": "膽", "団": "團",
    "弾": "彈", "断": "斷", "痴": "癡", "遅": "遲", "昼": "晝", "虫": "蟲",
    "鋳": "鑄", "庁": "廳", "聴": "聽", "鎮": "鎮", "逓": "遞", "鉄": "鐵",
    "転": "轉", "点": "點", "伝": "傳", "都": "都", "党": "黨", "盗": "盜",
    "灯": "燈", "当": "當", "闘": "鬥", "徳": "德", "独": "獨", "読": "讀",
    "届": "屆", "縄": "繩", "難": "難", "弐": "貳", "脳": "腦", "覇": "霸",
    "廃": "廢", "拝": "拜", "売": "賣", "梅": "梅", "麦": "麥", "発": "發",
    "髪": "髮", "抜": "拔", "晩": "晚", "蛮": "蠻", "秘": "秘", "浜": "濱",
    "敏": "敏", "瓶": "瓶", "払": "拂", "仏": "佛", "並": "並", "変": "變",
    "辺": "邊", "弁": "辨", "保": "保", "舗": "鋪", "穂": "穗", "宝": "寶",
    "豊": "豐", "没": "沒", "翻": "翻", "毎": "每", "万": "萬", "満": "滿",
    "黙": "默", "弥": "彌", "訳": "譯", "薬": "藥", "与": "與", "予": "予",
    "余": "餘", "誉": "譽", "揺": "搖", "様": "樣", "謡": "謠", "来": "來",
    "頼": "賴", "乱": "亂", "覧": "覽", "竜": "龍", "両": "兩", "猟": "獵",
    "緑": "綠", "隣": "鄰", "涙": "淚", "励": "勵", "礼": "禮", "隷": "隸",
    "霊": "靈", "齢": "齡", "歴": "曆", "恋": "戀", "練": "練", "炉": "爐",
    "労": "勞", "楼": "樓", "朗": "朗", "郎": "郎", "禄": "祿", "湾": "灣",
    "広": "廣", "舘": "館", "澤": "澤", "邊": "邊", "髙": "高", "﨑": "崎",
    "栁": "柳",
})

JP_MUNI_ZH_OVERRIDES = {
    "40225": "浮羽市",       # うきは市
    "40229": "三山市",       # みやま市
    "40625": "京都町",       # みやこ町
    "41327": "吉野里町",     # 吉野ヶ里町
    "41346": "三養基町",     # みやき町
    "43514": "朝霧町",       # あさぎり町
    "45209": "蝦野市",       # えびの市
    "45443": "五瀨町",       # 五ヶ瀬町
    "46219": "市來串木野市", # いちき串木野市
    "46220": "南薩摩市",     # 南さつま市
    "46392": "薩摩町",       # さつま町
}

JP_MUNI_EN_OVERRIDES = {
    "35216": "Sanyo-Onoda",
    "35305": "Suo-Oshima",
    "42208": "Matsuura",
    "44212": "Bungo-Ono",
}

HW_KANA = str.maketrans(
    "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜｦﾝｧｨｩｪｫｯｬｭｮｰ",
    "アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンァィゥェォッャュョー",
)
DAKUTEN = {
    "カ": "ガ", "キ": "ギ", "ク": "グ", "ケ": "ゲ", "コ": "ゴ",
    "サ": "ザ", "シ": "ジ", "ス": "ズ", "セ": "ゼ", "ソ": "ゾ",
    "タ": "ダ", "チ": "ヂ", "ツ": "ヅ", "テ": "デ", "ト": "ド",
    "ハ": "バ", "ヒ": "ビ", "フ": "ブ", "ヘ": "ベ", "ホ": "ボ", "ウ": "ヴ",
}
HANDAKUTEN = {"ハ": "パ", "ヒ": "ピ", "フ": "プ", "ヘ": "ペ", "ホ": "ポ"}

KANA_DIGRAPHS = {
    "キャ": "kya", "キュ": "kyu", "キョ": "kyo",
    "シャ": "sha", "シュ": "shu", "ショ": "sho",
    "チャ": "cha", "チュ": "chu", "チョ": "cho",
    "ニャ": "nya", "ニュ": "nyu", "ニョ": "nyo",
    "ヒャ": "hya", "ヒュ": "hyu", "ヒョ": "hyo",
    "ミャ": "mya", "ミュ": "myu", "ミョ": "myo",
    "リャ": "rya", "リュ": "ryu", "リョ": "ryo",
    "ギャ": "gya", "ギュ": "gyu", "ギョ": "gyo",
    "ジャ": "ja", "ジュ": "ju", "ジョ": "jo",
    "ビャ": "bya", "ビュ": "byu", "ビョ": "byo",
    "ピャ": "pya", "ピュ": "pyu", "ピョ": "pyo",
    "ヂャ": "ja", "ヂュ": "ju", "ヂョ": "jo",
    "ファ": "fa", "フィ": "fi", "フェ": "fe", "フォ": "fo",
    "ティ": "ti", "ディ": "di", "ウィ": "wi", "ウェ": "we", "ウォ": "wo",
    "ヴァ": "va", "ヴィ": "vi", "ヴ": "vu", "ヴェ": "ve", "ヴォ": "vo",
    "シェ": "she", "ジェ": "je", "チェ": "che", "ツァ": "tsa", "ツェ": "tse", "ツォ": "tso",
}
KANA_SINGLE = {
    "ア": "a", "イ": "i", "ウ": "u", "エ": "e", "オ": "o",
    "カ": "ka", "キ": "ki", "ク": "ku", "ケ": "ke", "コ": "ko",
    "サ": "sa", "シ": "shi", "ス": "su", "セ": "se", "ソ": "so",
    "タ": "ta", "チ": "chi", "ツ": "tsu", "テ": "te", "ト": "to",
    "ナ": "na", "ニ": "ni", "ヌ": "nu", "ネ": "ne", "ノ": "no",
    "ハ": "ha", "ヒ": "hi", "フ": "fu", "ヘ": "he", "ホ": "ho",
    "マ": "ma", "ミ": "mi", "ム": "mu", "メ": "me", "モ": "mo",
    "ヤ": "ya", "ユ": "yu", "ヨ": "yo",
    "ラ": "ra", "リ": "ri", "ル": "ru", "レ": "re", "ロ": "ro",
    "ワ": "wa", "ヲ": "o", "ン": "n",
    "ガ": "ga", "ギ": "gi", "グ": "gu", "ゲ": "ge", "ゴ": "go",
    "ザ": "za", "ジ": "ji", "ズ": "zu", "ゼ": "ze", "ゾ": "zo",
    "ダ": "da", "ヂ": "ji", "ヅ": "zu", "デ": "de", "ド": "do",
    "バ": "ba", "ビ": "bi", "ブ": "bu", "ベ": "be", "ボ": "bo",
    "パ": "pa", "ピ": "pi", "プ": "pu", "ペ": "pe", "ポ": "po",
    "ァ": "a", "ィ": "i", "ゥ": "u", "ェ": "e", "ォ": "o", "ャ": "ya", "ュ": "yu", "ョ": "yo",
}


def to_fullwidth_kana(text: str) -> str:
    res: list[str] = []
    for ch in text.translate(HW_KANA):
        if ch == "ﾞ" and res and res[-1] in DAKUTEN:
            res[-1] = DAKUTEN[res[-1]]
        elif ch == "ﾟ" and res and res[-1] in HANDAKUTEN:
            res[-1] = HANDAKUTEN[res[-1]]
        elif ch not in ("ﾞ", "ﾟ"):
            res.append(ch)
    return "".join(res)


def collapse_hepburn_long_vowels(word: str) -> str:
    w = word.lower()
    # Keep moraic `tsuu` (e.g. Matsuura), `suu`, `ku+u` intact while folding
    # Sino-Japanese yoon/o-long sequences matching `station_names.json`.
    w = re.sub(r"([cs]h|j|[kgnhpbmr]y)uu", r"\1u", w)
    w = w.replace("oo", "o").replace("ou", "o")
    return w


def kana_to_hepburn(kana: str) -> str:
    s = to_fullwidth_kana(kana)
    out: list[str] = []
    i = 0
    geminate = False
    while i < len(s):
        ch = s[i]
        if ch == "ッ":
            geminate = True
            i += 1
            continue
        if ch == "ー":
            i += 1
            continue
        pair = s[i : i + 2]
        if pair in KANA_DIGRAPHS:
            syl = KANA_DIGRAPHS[pair]
            i += 2
        elif ch in KANA_SINGLE:
            syl = KANA_SINGLE[ch]
            i += 1
        else:
            geminate = False
            out.append(ch)
            i += 1
            continue
        if geminate:
            out.append("t" if syl.startswith("ch") else syl[0])
            geminate = False
        out.append(syl)
    word = collapse_hepburn_long_vowels("".join(out))
    return word[:1].upper() + word[1:] if word else ""


def jp_to_traditional_chinese(text: str) -> str:
    # Keep station/bridge-like kanji conversions clean without breaking mixed kana
    return text.translate(JP_SHIN_TO_ZH)


def strip_macrons(text: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", text) if unicodedata.category(c) != "Mn")


def fetch_bytes(url: str, timeout: int = 90) -> bytes:
    ctx = ssl.create_default_context()
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "AlongTheLinePlaceNamesTool/1.0 (https://github.com/a91453/railway-game-ios)"},
    )
    with urllib.request.urlopen(req, context=ctx, timeout=timeout) as resp:
        return resp.read()


def encode_rings(geom, scale: int = SCALE) -> list[list[int]]:
    if geom is None or geom.is_empty:
        return []
    if geom.geom_type == "Polygon":
        polys = [geom]
    elif hasattr(geom, "geoms"):
        polys = [g for g in geom.geoms if g.geom_type == "Polygon"]
    else:
        return []
    rings: list[list[int]] = []
    for poly in polys:
        for ring in [poly.exterior] + list(poly.interiors):
            coords = list(ring.coords)
            if len(coords) < 4:
                continue
            deltas: list[int] = []
            py = 0
            px = 0
            last_pt = None
            for lon, lat in coords[:-1]:
                iy = round(lat * scale)
                ix = round(lon * scale)
                if last_pt == (iy, ix):
                    continue
                deltas.extend((iy - py, ix - px))
                py = iy
                px = ix
                last_pt = (iy, ix)
            if len(deltas) >= 6:
                rings.append(deltas)
    return rings


def decode_rings(rings: list[list[int]], scale: int = SCALE) -> list[list[tuple[float, float]]]:
    decoded = []
    for ring in rings:
        pts = []
        lat = 0
        lon = 0
        for i in range(0, len(ring), 2):
            lat += ring[i]
            lon += ring[i + 1]
            pts.append((lat / scale, lon / scale))
        decoded.append(pts)
    return decoded


def toposimplify_features(features: list[dict], epsilon: float):
    import shapely.geometry
    import topojson as tp

    fc = {"type": "FeatureCollection", "features": features}
    topo = tp.Topology(fc, prequantize=False)
    simplified = json.loads(topo.toposimplify(epsilon=epsilon, prevent_oversimplify=True).to_geojson())
    return [(f["properties"], shapely.geometry.shape(f["geometry"])) for f in simplified["features"]]


# MARK: - Hong Kong

def fetch_hongkong(cache_dir: str) -> None:
    d = os.path.join(cache_dir, "hongkong")
    os.makedirs(d, exist_ok=True)
    for fname, url in [
        ("had_districts.geojson", HK_HAD_URL),
        ("landsd_points.geojson", HK_LANDSD_PTS_URL),
        ("landsd_names.json", HK_LANDSD_TBL_URL),
    ]:
        out = os.path.join(d, fname)
        data = fetch_bytes(url)
        with open(out, "wb") as f:
            f.write(data)
        print(f"Saved {out} ({len(data)} bytes)")


def build_hongkong(cache_dir: str, output_path: str) -> dict:
    d = os.path.join(cache_dir, "hongkong")
    districts = json.load(open(os.path.join(d, "had_districts.geojson"), encoding="utf-8"))["features"]
    pts = json.load(open(os.path.join(d, "landsd_points.geojson"), encoding="utf-8"))["features"]
    tbl = json.load(open(os.path.join(d, "landsd_names.json"), encoding="utf-8"))["features"]

    official = {
        r["attributes"]["GEO_NAME_ID"]: r["attributes"]
        for r in tbl
        if r["attributes"].get("NAME_STATUS") == "Official"
    }

    places: list[list] = []
    wards: list[list] = []
    for feat in pts:
        props = feat["properties"]
        if props.get("PLACE_CLASS") != "Settlement":
            continue
        names = official.get(props.get("GEO_NAME_ID"), {})
        tc = (names.get("NAME_TC") or "").strip()
        en = (names.get("NAME_EN") or "").strip()
        if not tc:
            continue
        lon, lat = feat["geometry"]["coordinates"][:2]
        row = [round(lat * SCALE), round(lon * SCALE), tc, en or None]
        if props.get("PLACE_TYPE") in ("Town", "Area"):
            places.append(row)
        else:
            wards.append(row)

    places.sort(key=lambda r: (r[0], r[1], r[2]))
    wards.sort(key=lambda r: (r[0], r[1], r[2]))

    simplified = toposimplify_features(districts, epsilon=0.0005)
    region_tc = {"HK": "香港島", "KLN": "九龍", "NT": "新界"}
    townships = []
    for props, geom in simplified:
        rings = encode_rings(geom)
        if not rings:
            continue
        townships.append({
            "name": props["NAME_TC"].strip(),
            "en": props["NAME_EN"].strip(),
            "county": region_tc.get(props.get("REGION", ""), props.get("REGION")),
            "rings": rings,
        })
    townships.sort(key=lambda t: (t["name"]))

    out = {
        "source": (
            "District boundaries and names: Home Affairs Department, Government of the Hong Kong SAR (CSDI Portal). "
            "Settlements and villages: GeoInfo Place Name, Survey and Mapping Office, Lands Department, "
            "Government of the Hong Kong SAR (CSDI Portal)."
        ),
        "licence": "DATA.GOV.HK Terms and Conditions of Use; CSDI Portal Terms and Conditions of Use",
        "namesInLatin": False,
        "scale": SCALE,
        "places": places,
        "wards": wards,
        "townships": townships,
    }
    write_place_names_json(output_path, out)
    return out


# MARK: - Rovaniemi (Lapland)

def fetch_rovaniemi(cache_dir: str) -> None:
    d = os.path.join(cache_dir, "rovaniemi")
    os.makedirs(d, exist_ok=True)
    for fname, url in [
        ("kuntajako_2026_100k.zip", FI_KUNTA_URL),
        ("placenames_simple_2026_09.zip", FI_PLACENAMES_URL),
    ]:
        out = os.path.join(d, fname)
        data = fetch_bytes(url, timeout=180)
        with open(out, "wb") as f:
            f.write(data)
        print(f"Saved {out} ({len(data)} bytes)")


def tm35_to_wgs84_transformer():
    from osgeo import osr
    src = osr.SpatialReference()
    src.ImportFromEPSG(3067)
    src.SetAxisMappingStrategy(osr.OAMS_TRADITIONAL_GIS_ORDER)
    dst = osr.SpatialReference()
    dst.ImportFromEPSG(4326)
    dst.SetAxisMappingStrategy(osr.OAMS_TRADITIONAL_GIS_ORDER)
    return osr.CoordinateTransformation(src, dst)


def build_rovaniemi(cache_dir: str, output_path: str) -> dict:
    d = os.path.join(cache_dir, "rovaniemi")
    unpacked = os.path.join(d, "unpacked")
    os.makedirs(unpacked, exist_ok=True)

    with zipfile.ZipFile(os.path.join(d, "kuntajako_2026_100k.zip")) as zf:
        zf.extractall(unpacked)
    with zipfile.ZipFile(os.path.join(d, "placenames_simple_2026_09.zip")) as zf:
        zf.extract("placenames_simple.xml", unpacked)

    gpkg_path = next(
        os.path.join(unpacked, fn) for fn in os.listdir(unpacked) if fn.endswith(".gpkg")
    )
    lapland_gj = os.path.join(unpacked, "lapland_kunta.geojson")
    if os.path.exists(lapland_gj):
        os.remove(lapland_gj)
    where = "natcode IN (" + ",".join(f"'{c}'" for c in sorted(LAPLAND_MUNICIPALITIES)) + ")"
    subprocess.run(
        [
            "ogr2ogr", "-f", "GeoJSON", "-t_srs", "EPSG:4326",
            "-where", where, lapland_gj, gpkg_path, "Kunta",
        ],
        check=True,
    )
    raw_features = json.load(open(lapland_gj, encoding="utf-8"))["features"]
    simplified = toposimplify_features(raw_features, epsilon=0.001)

    townships = []
    for props, geom in simplified:
        code = props["natcode"]
        fin, zh = LAPLAND_MUNICIPALITIES[code]
        rings = encode_rings(geom)
        if not rings:
            continue
        townships.append({
            "name": zh,
            "en": props.get("namefin") or fin,
            "county": "拉普蘭",
            "rings": rings,
        })
    townships.sort(key=lambda t: t["en"])

    ct = tm35_to_wgs84_transformer()
    places_dict: dict[tuple[str, str], tuple[int, int, str, str]] = {}
    wards_dict: dict[tuple[str, str], tuple[int, int, str, str]] = {}

    xml_path = os.path.join(unpacked, "placenames_simple.xml")
    lap_codes = set(LAPLAND_MUNICIPALITIES)
    for _event, elem in ET.iterparse(xml_path, events=("end",)):
        if elem.tag.split("}")[-1] != "PlaceNameSimple":
            continue
        vals: dict[str, str] = {}
        pos = None
        for child in elem:
            ctag = child.tag.split("}")[-1]
            if ctag == "placeLocation":
                p = child.find(".//{http://www.opengis.net/gml}pos")
                if p is not None and p.text:
                    pos = p.text
            elif child.text:
                vals[ctag] = child.text.strip()
        muni = vals.get("municipality")
        grp = vals.get("placeTypeGroup")
        dom = vals.get("languageDominance")
        spelling = vals.get("spelling")
        if muni in lap_codes and grp in ("301", "302") and dom == "1" and spelling and pos:
            parts = pos.split()
            if len(parts) >= 2:
                easting, northing = float(parts[0]), float(parts[1])
                lon, lat, _ = ct.TransformPoint(easting, northing)
                lat_i = round(lat * SCALE)
                lon_i = round(lon * SCALE)
                zh = LAPLAND_PLACE_CHINESE.get(spelling, spelling)
                row = (lat_i, lon_i, zh, spelling)
                key = (muni, spelling)
                target = places_dict if grp == "301" else wards_dict
                # Prefer primary Finnish spelling when two dominant-1 spellings coexist
                if key not in target or vals.get("language") == "fin":
                    target[key] = row
        elem.clear()

    # Keep Napapiiri (Arctic Circle) out of wards duplication if promoted, else both deduplicate cleanly
    places = [list(v) for v in sorted(places_dict.values())]
    wards = [list(v) for k, v in sorted(wards_dict.items()) if k not in places_dict]
    wards.sort()

    out = {
        "source": (
            "Municipality boundaries: National Land Survey of Finland, Administrative Borders 1:100,000 (2026). "
            "Settlements and districts: National Land Survey of Finland, Geographic Names (09/2026)."
        ),
        "licence": "National Land Survey of Finland open data licence (CC BY 4.0)",
        "namesInLatin": True,
        "scale": SCALE,
        "places": places,
        "wards": wards,
        "townships": townships,
    }
    write_place_names_json(output_path, out)
    return out


# MARK: - Fukuoka (Kyushu 7 prefectures + Yamaguchi)

def fetch_japan_region(cache_dir: str, city: str, prefs: tuple[str, ...]) -> None:
    d = os.path.join(cache_dir, city)
    os.makedirs(d, exist_ok=True)
    for pref in prefs:
        out = os.path.join(d, f"r2ka{pref}.zip")
        data = fetch_bytes(JP_ESTAT_URL.format(pref=pref), timeout=90)
        with open(out, "wb") as f:
            f.write(data)
        print(f"Saved {out} ({len(data)} bytes)")
    sparql = jp_wikidata_sparql(prefs)
    for fname, url in [
        ("mic_000925835.xlsx", JP_MIC_XLSX_URL),
        ("utf_ken_all.zip", JP_POST_UTF_URL),
        ("KEN_ALL_ROME.zip", JP_POST_ROME_URL),
        ("wikidata_p429.json", "https://query.wikidata.org/sparql?format=json&query=" + urllib.parse.quote(sparql)),
    ]:
        out = os.path.join(d, fname)
        data = fetch_bytes(url, timeout=90)
        with open(out, "wb") as f:
            f.write(data)
        print(f"Saved {out} ({len(data)} bytes)")


def fetch_fukuoka(cache_dir: str) -> None:
    fetch_japan_region(cache_dir, "fukuoka", JP_PREFS)


def fetch_kansai(cache_dir: str) -> None:
    fetch_japan_region(cache_dir, "kansai", KANSAI_PREFS)


def norm_jp_admin(s: str) -> str:
    s = s.replace("\u3000", "").replace(" ", "")
    return re.sub(r"[（(][^）)]*[）)]", "", s)


def strip_gun(s: str) -> str:
    return re.sub(r"^.+郡", "", s)


def norm_town_match_key(s: str) -> str:
    s = norm_jp_admin(s)
    s = re.sub(r"[一二三四五六七八九十百0-9０-９]+丁目$", "", s)
    s = s.replace("大字", "")
    s = re.sub(r"^字", "", s)
    for a, b in (
        ("ヶ", "ケ"), ("ヵ", "ケ"), ("ツ", "ッ"), ("之", "ノ"),
        ("檜", "桧"), ("澤", "沢"), ("濱", "浜"), ("廣", "広"),
        ("櫻", "桜"), ("龍", "竜"), ("邊", "辺"), ("齋", "斎"),
        ("條", "条"), ("國", "国"), ("鐵", "鉄"), ("萬", "万"),
        ("寶", "宝"), ("鹽", "塩"), ("黑", "黒"), ("學", "学"),
        ("榮", "栄"), ("豐", "豊"), ("髙", "高"), ("﨑", "崎"),
        ("塚", "塚"), ("嶋", "島"),
    ):
        s = s.replace(a, b)
    return s


def clean_town_display(s: str) -> str:
    s = re.sub(r"[一二三四五六七八九十百0-9０-９]+丁目$", "", s)
    s = re.sub(r"[（(][^）)]*[）)]$", "", s)
    s = re.sub(r"^(大字|字)", "", s)
    return s.strip()


def format_japan_town_romanization(raw_upper: str) -> str:
    words = raw_upper.strip().split()
    formatted: list[str] = []
    for w in words:
        sub = []
        for part in w.split("-"):
            sub.append(collapse_hepburn_long_vowels(part).capitalize())
        formatted.append("-".join(sub))
    return " ".join(formatted)


def _iter_estat_shapefile(shp_path: str):
    """Yield (fields_dict, shapely_geom_or_None) from an e-Stat shapefile using GDAL or pyshp."""
    import shapely.geometry
    import shapely.wkb

    try:
        from osgeo import ogr  # type: ignore

        ds = ogr.Open(shp_path)
        lyr = ds.GetLayer(0)
        for f in lyr:
            g = f.GetGeometryRef()
            geom = shapely.wkb.loads(bytes(g.ExportToWkb())).buffer(0) if g is not None else None
            yield {
                "HCODE": f.GetField("HCODE"),
                "PREF": f.GetField("PREF"),
                "CITY": f.GetField("CITY"),
                "PREF_NAME": f.GetField("PREF_NAME"),
                "CITY_NAME": f.GetField("CITY_NAME"),
                "S_NAME": f.GetField("S_NAME"),
                "X_CODE": f.GetField("X_CODE"),
                "Y_CODE": f.GetField("Y_CODE"),
                "JINKO": f.GetField("JINKO"),
            }, geom
        return
    except ImportError:
        pass

    import shapefile  # type: ignore

    cpg_path = os.path.splitext(shp_path)[0] + ".cpg"
    encoding = "cp932"
    if os.path.exists(cpg_path):
        raw_enc = open(cpg_path, "r", encoding="ascii", errors="ignore").read().strip().lower()
        if "utf" in raw_enc:
            encoding = "utf-8"
    sf = shapefile.Reader(shp_path, encoding=encoding, encodingErrors="replace")
    field_names = [fld[0] for fld in sf.fields[1:]]
    for sr in sf.iterShapeRecords():
        rec = dict(zip(field_names, sr.record))
        geom = None
        if sr.shape.shapeType != shapefile.NULL and sr.shape.points:
            geom = shapely.geometry.shape(sr.shape.__geo_interface__).buffer(0)
        yield rec, geom


def build_japan_region(cache_dir: str, output_path: str, city: str, prefs: tuple[str, ...], ext: dict) -> dict:
    import openpyxl
    import shapely.geometry
    import shapely.ops

    d = os.path.join(cache_dir, city)
    shp_dir = os.path.join(d, "shp")
    os.makedirs(shp_dir, exist_ok=True)
    for pref in prefs:
        pdir = os.path.join(shp_dir, pref)
        os.makedirs(pdir, exist_ok=True)
        with zipfile.ZipFile(os.path.join(d, f"r2ka{pref}.zip")) as zf:
            zf.extractall(pdir)

    # 1. MIC official municipal kana readings (by 5-digit code and full kanji name)
    wb = openpyxl.load_workbook(os.path.join(d, "mic_000925835.xlsx"), read_only=True)
    mic_kana: dict[str, str] = {}
    mic_kana_by_name: dict[str, str] = {}
    for sname in wb.sheetnames:
        for row in wb[sname].iter_rows(values_only=True):
            if row and row[0] and str(row[0]).strip()[:5].isdigit() and len(row) >= 5 and row[4]:
                code5 = str(row[0]).strip()[:5]
                kana_val = str(row[4]).strip()
                mic_kana[code5] = kana_val
                if len(row) >= 3 and row[2]:
                    mic_kana_by_name[str(row[2]).strip()] = kana_val

    # 2. Wikidata P429 cross-check
    wd_raw = json.load(open(os.path.join(d, "wikidata_p429.json"), encoding="utf-8"))["results"]["bindings"]
    wd_by5: dict[str, dict[str, str]] = {}
    for row in wd_raw:
        c5 = row["code"]["value"][:5]
        wd_by5[c5] = {k: row[k]["value"] for k in ("labelJa", "labelTw", "labelHant", "labelEn") if k in row}

    # 3. Japan Post romanization + full kana fallback
    rome_exact: dict[tuple[str, str, str], str] = {}
    rome_by_city: dict[tuple[str, str], list[tuple[str, str]]] = defaultdict(list)
    with zipfile.ZipFile(os.path.join(d, "KEN_ALL_ROME.zip")) as zf:
        with zf.open(zf.namelist()[0]) as f:
            for row in csv.reader(io.TextIOWrapper(f, encoding="cp932", errors="replace")):
                if len(row) < 7 or "以下に掲載" in row[3] or "の一円" in row[3]:
                    continue
                pn = norm_jp_admin(row[1])
                cn = strip_gun(norm_jp_admin(row[2]))
                tn = norm_town_match_key(row[3])
                t_en = re.sub(r"\s*\([^)]*\)", "", row[6].strip()).strip()
                if tn and t_en:
                    en_fmt = format_japan_town_romanization(t_en)
                    rome_exact[(pn, cn, tn)] = en_fmt
                    rome_by_city[(pn, cn)].append((tn, en_fmt))

    kana_exact: dict[tuple[str, str, str], str] = {}
    kana_by_city: dict[tuple[str, str], list[tuple[str, str]]] = defaultdict(list)
    with zipfile.ZipFile(os.path.join(d, "utf_ken_all.zip")) as zf:
        with zf.open(zf.namelist()[0]) as f:
            for row in csv.reader(io.TextIOWrapper(f, encoding="utf-8", errors="replace")):
                if len(row) < 9 or "以下に掲載" in row[8] or "の一円" in row[8]:
                    continue
                pn = norm_jp_admin(row[6])
                cn = strip_gun(norm_jp_admin(row[7]))
                tn = norm_town_match_key(row[8])
                k = re.sub(r"[（(][^）)]*[）)]", "", row[5].strip())
                if tn and k:
                    kana_exact[(pn, cn, tn)] = k
                    kana_by_city[(pn, cn)].append((tn, k))

    # 4. Read & dissolve e-Stat small areas (HCODE == 8101 land only) by 5-digit code
    raw_feats = []
    town_groups: dict[tuple[str, str, str, str], list[tuple[float, float, int]]] = defaultdict(list)

    for pref in prefs:
        by_code: dict[str, list] = defaultdict(list)
        meta: dict[str, tuple[str, str]] = {}
        for rec, geom in _iter_estat_shapefile(os.path.join(shp_dir, pref, f"r2ka{pref}.shp")):
            if rec["HCODE"] != 8101:
                continue
            code = str(rec["PREF"]) + str(rec["CITY"])
            pn = rec["PREF_NAME"]
            cn = rec["CITY_NAME"]
            meta[code] = (pn, cn)
            if geom is not None and not geom.is_empty:
                by_code[code].append(geom)
            sn = (rec["S_NAME"] or "").strip()
            xc = rec["X_CODE"]
            yc = rec["Y_CODE"]
            jinko = rec["JINKO"] or 0
            if sn and xc and yc and ext["south"] <= yc <= ext["north"] and ext["west"] <= xc <= ext["east"]:
                disp = clean_town_display(sn)
                if disp:
                    town_groups[(code, pn, cn, disp)].append((yc, xc, int(jinko)))

        for code, geoms in by_code.items():
            union = shapely.ops.unary_union(geoms)
            # Remove tiny census-tract stitching slivers/holes while keeping every island/exclave >= ~0.01 km^2.
            min_sliver_area = 1e-6
            polys = [union] if union.geom_type == "Polygon" else list(getattr(union, "geoms", []))
            clean_polys = []
            for p in polys:
                if p.area < min_sliver_area:
                    continue
                holes = [r for r in p.interiors if shapely.geometry.Polygon(r).area >= min_sliver_area]
                clean_polys.append(shapely.geometry.Polygon(p.exterior, holes))
            if not clean_polys:
                clean_polys = polys
            union = clean_polys[0] if len(clean_polys) == 1 else shapely.geometry.MultiPolygon(clean_polys)
            b = union.bounds
            if b[2] < ext["west"] or b[0] > ext["east"] or b[3] < ext["south"] or b[1] > ext["north"]:
                continue
            pn, cn = meta[code]
            raw_feats.append({
                "type": "Feature",
                "properties": {"code": code, "pref": pn, "city": cn},
                "geometry": shapely.geometry.mapping(union),
            })

    simplified = toposimplify_features(raw_feats, epsilon=0.001)
    townships = []
    for props, geom in simplified:
        code = props["code"]
        pn = props["pref"]
        cn = props["city"]
        rings = encode_rings(geom)
        if not rings:
            continue

        # Build trilingual names (Chinese, English, Japanese)
        fk = to_fullwidth_kana(mic_kana[code])
        ward_match = re.match(r"^(.+市)(.+区)$", cn)
        if code in JP_MUNI_EN_OVERRIDES:
            en_name = JP_MUNI_EN_OVERRIDES[code]
        elif ward_match:
            city_ja, _ = ward_match.groups()
            ckana = to_fullwidth_kana(mic_kana_by_name.get(city_ja, ""))
            wkana = fk[len(ckana):] if ckana and fk.startswith(ckana) else fk
            base_wk = wkana[:-1] if wkana.endswith("ク") else wkana
            base_ck = ckana[:-1] if ckana.endswith("シ") else ckana
            en_name = f"{kana_to_hepburn(base_wk)} Ward, {kana_to_hepburn(base_ck)}"
        else:
            for suf in ("シ", "マチ", "チョウ", "ムラ", "ソン"):
                if fk.endswith(suf) and len(fk) > len(suf):
                    fk = fk[:-len(suf)]
                    break
            en_name = kana_to_hepburn(fk)

        if code in JP_MUNI_ZH_OVERRIDES:
            zh_name = JP_MUNI_ZH_OVERRIDES[code]
        else:
            wd = wd_by5.get(code, {})
            wd_zh = wd.get("labelTw") or wd.get("labelHant")
            if wd_zh and ward_match and not wd_zh.startswith(jp_to_traditional_chinese(ward_match.group(1))):
                zh_name = jp_to_traditional_chinese(cn)
            elif wd_zh and ("々" in wd_zh or not re.search(r"[ぁ-んァ-ンヶケ]", wd_zh)):
                zh_name = jp_to_traditional_chinese(wd_zh)
            else:
                zh_name = jp_to_traditional_chinese(cn)

        townships.append({
            "name": zh_name,
            "en": en_name,
            "ja": cn,
            "county": JP_PREF_ZH.get(pn, pn),
            "rings": rings,
        })
    townships.sort(key=lambda t: (t["county"] or "", t["ja"]))

    # 5. Match towns against Japan Post romanizations / kana (skip unverified rural readings)
    places: list[list] = []
    wards: list[list] = []
    for (code, pn, cn, disp), pts in sorted(town_groups.items()):
        npn = norm_jp_admin(pn)
        ncn = strip_gun(norm_jp_admin(cn))
        ntn = norm_town_match_key(disp)
        ntn2 = norm_town_match_key(re.sub(r"^.+町(?=大字)", "", disp))

        en = None
        for key_tn in (ntn, ntn2):
            if not key_tn:
                continue
            en = rome_exact.get((npn, ncn, key_tn))
            if not en and (npn, ncn, key_tn) in kana_exact:
                en = kana_to_hepburn(kana_exact[(npn, ncn, key_tn)])
            if en:
                break

        # Suffix match for merged-town prefixes in Japan Post (e.g. 佐土原町下田島 -> 下田島)
        if not en and len(ntn) >= 2:
            for cand_tn, cand_k in kana_by_city.get((npn, ncn), []):
                if cand_tn.endswith(ntn) and len(cand_tn) > len(ntn):
                    prefix_kanji = cand_tn[:-len(ntn)]
                    if prefix_kanji.endswith(("町", "村")):
                        m_suf = re.match(r"^.+?(?:チョウ|マチ|ムラ|ソン)(.+)$", to_fullwidth_kana(cand_k))
                        if m_suf:
                            en = kana_to_hepburn(m_suf.group(1))
                            break
        if not en:
            continue

        total_pop = sum(p[2] for p in pts)
        if total_pop == 0:
            continue
        w_lat = sum(p[0] * p[2] for p in pts) / total_pop
        w_lon = sum(p[1] * p[2] for p in pts) / total_pop
        zh = jp_to_traditional_chinese(disp)
        # Omit kana-only or mixed-kana towns without clean zh conversion when matched?
        # Kana in town name stays readable in both ZH and EN; `ja` keeps official e-Stat string.
        row = [round(w_lat * SCALE), round(w_lon * SCALE), zh, en, disp]
        if total_pop >= 1_500:
            places.append(row)
        else:
            wards.append(row)

    places.sort(key=lambda r: (r[0], r[1], r[2]))
    wards.sort(key=lambda r: (r[0], r[1], r[2]))

    out = {
        "source": (
            "Municipality and designated-city ward boundaries and small-area centroids: "
            "2020 Population Census small-area boundaries, Statistics Bureau of Japan (e-Stat). "
            "Municipal codes and readings: Ministry of Internal Affairs and Communications. "
            "Locality romanizations: Japan Post (KEN_ALL_ROME, utf_ken_all). "
            "Multilingual labels: Wikidata (CC0)."
        ),
        "licence": (
            "e-Stat Terms of Use (Government of Japan Standard Terms of Use 2.0); "
            "Public Data License v1.0 (PDL 1.0); Japan Post public postal data; CC0"
        ),
        "namesInLatin": False,
        "scale": SCALE,
        "places": places,
        "wards": wards,
        "townships": townships,
    }
    write_place_names_json(output_path, out)
    return out


def build_fukuoka(cache_dir: str, output_path: str) -> dict:
    return build_japan_region(cache_dir, output_path, "fukuoka", JP_PREFS, FUKUOKA_EXTENT)


def build_kansai(cache_dir: str, output_path: str) -> dict:
    return build_japan_region(cache_dir, output_path, "kansai", KANSAI_PREFS, KANSAI_EXTENT)


def write_place_names_json(path: str, payload: dict) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))
    print(
        f"Wrote {path} ({os.path.getsize(path)} bytes): "
        f"places={len(payload['places'])}, wards={len(payload['wards'])}, townships={len(payload['townships'])}"
    )


def run_self_test() -> None:
    import shapely.geometry

    assert kana_to_hepburn("ﾌｸｵｶｼ") == "Fukuokashi"
    assert kana_to_hepburn("ﾊｶﾀ") == "Hakata"
    assert kana_to_hepburn("ｵｵｲﾀ") == "Oita"
    assert kana_to_hepburn("ｵｵﾑﾀ") == "Omuta"
    assert kana_to_hepburn("ﾁｭｳｵｳ") == "Chuo"
    assert kana_to_hepburn("ﾏﾂｳﾗ") == "Matsuura"
    assert kana_to_hepburn("ｼﾞｮｳﾅﾝ") == "Jonan"
    assert format_japan_town_romanization("ASAHIGAOKA") == "Asahigaoka"
    assert format_japan_town_romanization("CHUUOU") == "Chuo"
    assert format_japan_town_romanization("MATSUURA") == "Matsuura"
    assert jp_to_traditional_chinese("福岡市博多区") == "福岡市博多區"
    assert jp_to_traditional_chinese("鹿児島市") == "鹿兒島市"
    assert jp_to_traditional_chinese("筑後市") == "筑後市"
    assert clean_town_display("大字鶴見") == "鶴見"
    assert clean_town_display("博多駅前一丁目") == "博多駅前"

    sq = shapely.geometry.box(114.1, 22.2, 114.2, 22.3)
    rings = encode_rings(sq)
    assert len(rings) == 1 and len(rings[0]) == 8
    pts = decode_rings(rings)[0]
    assert len(pts) == 4
    assert {round(p[0], 1) for p in pts} == {22.2, 22.3}
    assert {round(p[1], 1) for p in pts} == {114.1, 114.2}
    print("Self-tests passed.")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build overseas place_names.json packs.")
    parser.add_argument("--self-test", action="store_true", help="Run internal self-tests.")
    sub = parser.add_subparsers(dest="cmd")

    for name in ("fetch", "build"):
        p = sub.add_parser(name)
        p.add_argument("city", choices=("hongkong", "rovaniemi", "fukuoka", "kansai", "all"))
        p.add_argument("cache_dir")
        if name == "build":
            p.add_argument("output", help="Output path (or MapPacks root when city=all)")

    args = parser.parse_args(argv)
    if args.self_test:
        run_self_test()
        if not args.cmd:
            return 0
    if not args.cmd:
        parser.print_help()
        return 2

    cities = ("hongkong", "rovaniemi", "fukuoka", "kansai") if args.city == "all" else (args.city,)
    if args.cmd == "fetch":
        for c in cities:
            {"hongkong": fetch_hongkong, "rovaniemi": fetch_rovaniemi, "fukuoka": fetch_fukuoka, "kansai": fetch_kansai}[c](args.cache_dir)
    elif args.cmd == "build":
        for c in cities:
            out_path = os.path.join(args.output, c, "place_names.json") if args.city == "all" else args.output
            {"hongkong": build_hongkong, "rovaniemi": build_rovaniemi, "fukuoka": build_fukuoka, "kansai": build_kansai}[c](args.cache_dir, out_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
