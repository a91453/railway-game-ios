#!/usr/bin/env python3
"""Readiness checks for Tokyo Wave 1 + 2 (decision 1477), on top of the
decision 1425 contract.

    python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py            # one line
    python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py --ledger   # Japanese voice recording ledger
    python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py --matrix   # gauge, power and through-running
    python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py --pending  # big stations, Haneda, coordinates (JSON)

Standard library only, offline: reads tokyo_wave12_spec.json,
tokyo_wave12_readiness.json, the other maps' station readings under tools/
and three Swift files of the game (read only). The contract checks run
first; prints the problems and exits 1 when any check fails. Coordinates
are never filled in here: a field the spec does not have is listed as
pending.
"""
import argparse
from collections import Counter
from datetime import date
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(1, str(HERE.parent / "nagoya-map"))
import tokyo_wave12_contracts as tc  # noqa: E402
# The two Swift parsers (TrackGauge.ofRealLine, CabAnnouncerPronunciation)
# are decision 1472's; one copy, so both maps read the game the same way.
from nagoya_wave1_readiness import game_gauge, parse_game_gauges, parse_pronunciation  # noqa: E402

ROOT = HERE.parent.parent
READINESS = HERE / "tokyo_wave12_readiness.json"

# Kept here as well as in the JSON so that an edit to one of them alone is caught.
CLASSES = {
    "cape-dc1500-overhead": (1067, "DC", 1500, "overhead"),
    "standard-dc1500-overhead": (1435, "DC", 1500, "overhead"),
    "standard-dc600-thirdRail": (1435, "DC", 600, "thirdRail"),
}
CAPE, STANDARD, THIRD_RAIL = CLASSES
LINE_CLASS = {
    "jreast:JY": CAPE, "jreast:JK": CAPE, "jreast:JC": CAPE, "jreast:JT": CAPE, "jreast:JO": CAPE,
    "tokyu:TY": CAPE,
    "metro:G": THIRD_RAIL, "metro:M": THIRD_RAIL,
    "toei:A": STANDARD, "keikyu:KK": STANDARD, "keikyu:KK-airport": STANDARD,
    # Through-running partners outside Wave 1 + 2 (the spec's boundary nodes).
    "keisei:KS": STANDARD, "metro:F": CAPE, "mm:MM": CAPE,
}
PARTNERS = ("keisei:KS", "metro:F", "mm:MM")
MIN_SOURCES = 2
GAME_GAUGES = {"cape": (1067, False), "standard": (1435, False), "shinkansen": (1435, True),
               "forest": (762, False), "broad": (1524, False)}
RISKS = ("high", "medium", "low")
RISK_ZH = {"high": "高", "medium": "中", "low": "低"}
KANA = re.compile(r"[ぁ-ゖー・]+")
# A run of kana in a written name that the reading must contain. ケ and ヶ are
# left out: in 阿佐ケ谷 or 霞ケ関 they are read が.
WRITTEN_KANA = re.compile(r"[ぁ-ゖァ-グゲ-ヵヷ-ヺー]+")
MIN_VARIANT = 3          # kana length for the "same sound, other writing" rule
BEARING_LIMIT_DEG = 1.0  # model vs OSM track bearing worth a look at
HANEDA_T3 = "KK16"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def text_ok(value):
    return isinstance(value, str) and bool(value) and value.strip() == value and value.isprintable()


def iso_date(value):
    try:
        return isinstance(value, str) and date.fromisoformat(value).isoformat() == value
    except ValueError:
        return False


def load_readiness(path=None):
    path = READINESS if path is None else path
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=tc.unique_object)


def line_of(node, stations):
    """The line a station code or a boundary node (`keisei:KS45`) belongs to."""
    if ":" in node:
        system, code = node.split(":")
        return f"{system}:{code.rstrip('0123456789')}"
    return stations[node]["line"]


# ---------------------------------------------------------------- game sources

def parse_airport_catalog(swift):
    """What AirportCatalog holds for Haneda: a destination name, a Place
    (a point on the map) and a runway length."""
    if "static let destinations" not in swift or "static let runways" not in swift:
        raise ValueError("cannot locate AirportCatalog's destinations or runways")
    runways = swift[swift.index("static let runways"):]
    runways = runways[runways.index("= ["):]
    runways = runways[:runways.index("]")]
    return {"destination": bool(re.search(r"\"hnd\"\s*:\s*\(", swift)),
            "place": bool(re.search(r"Place\(\s*key:\s*\"hnd", swift)),
            "runway": bool(re.search(r"\"hnd\d*\"\s*:", runways))}


def other_map_readings(readiness, root=ROOT):
    """{written name: {(reading, file)}} from the other maps' specs."""
    out = {}

    def walk(node, source):
        if isinstance(node, dict):
            if isinstance(node.get("ja"), str) and isinstance(node.get("kana"), str):
                out.setdefault(node["ja"], set()).add((node["kana"], source))
            for value in node.values():
                walk(value, source)
        elif isinstance(node, list):
            for value in node:
                walk(value, source)

    for path in readiness["voice"]["otherMapReadings"]:
        walk(json.loads((root / path).read_text(encoding="utf-8")), path)
    return out


def load_game(readiness, root=ROOT):
    read = lambda key: (root / key).read_text(encoding="utf-8")  # noqa: E731
    return {
        "gauges": parse_game_gauges(read(readiness["gameGauge"]["source"])),
        "pronunciation": parse_pronunciation(read(readiness["voice"]["pronunciationSource"])),
        "airport": parse_airport_catalog(read(readiness["airportCatalog"]["source"])),
        "otherMaps": other_map_readings(readiness, root),
    }


# ---------------------------------------------------------------- voice ledger

def hiragana(text):
    return "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in text)


def variants(readings):
    """Pairs (a, b) whose readings nest (a's inside b's) though b is not
    written with a: 四ツ谷 and 四谷三丁目, 中野 and 中延."""
    out = []
    for a, ka in readings.items():
        for b, kb in readings.items():
            if a != b and len(ka) >= MIN_VARIANT and ka in kb and a not in b:
                out.append((a, b))
    return out


def risk_of(ja, voice, nested):
    """(risk, reason). Listed high first, then listed medium, then the rules."""
    if ja in voice["high"]:
        return "high", voice["high"][ja]
    if ja in voice["medium"]:
        return "medium", voice["medium"][ja]
    if ja in nested:
        return "medium", "同音異寫：讀音和「" + "」「".join(sorted(nested[ja])) + "」相套"
    if "町" in ja:
        return "medium", "町讀まち或ちょう"
    if "ケ" in ja or "ヶ" in ja:
        return "medium", "ケ讀が"
    return "low", ""


def voice_ledger(contract, readiness, game=None):
    """One entry per recording key: the spec's line codes merged by Japanese
    name (a hub's members share it, contract decision 1425)."""
    voice = readiness["voice"]
    readings = voice["readings"]
    nested = {}
    for a, b in variants(readings):
        nested.setdefault(a, set()).add(b)
        nested.setdefault(b, set()).add(a)
    table = (game or {}).get("pronunciation", {}).get("ja", {})
    groups = {}
    for s in contract["stations"]:
        groups.setdefault(s["ja"], []).append(s)
    entries = []
    for ja, group in groups.items():
        kana = readings.get(ja)
        risk, reason = risk_of(ja, voice, nested)
        spoken = table.get(ja)
        entries.append({
            "key": ja, "kana": kana, "writtenTextJA": kana if risk != "low" else ja,
            "risk": risk, "reason": reason,
            "hub": next((s["hub"] for s in group if "hub" in s), None),
            "hubs": sorted({s["hub"] for s in group if "hub" in s}),
            "codes": [s["code"] for s in group], "lines": sorted({s["line"] for s in group}),
            "table": "record" if spoken is None else ("inTable" if spoken in (kana, ja) else "conflict"),
            "spoken": spoken,
        })
    return entries


def check_voice(contract, readiness, game):
    problems = []
    voice = readiness["voice"]
    readings = voice.get("readings") or {}
    names = {s["ja"] for s in contract["stations"]}
    for ja in sorted(names - readings.keys()):
        problems.append(f"voice.readings: {ja} has no reading")
    for ja in sorted(readings.keys() - names):
        problems.append(f"voice.readings: {ja} is not a Wave 1 + 2 station")
    for ja, kana in readings.items():
        if not (isinstance(kana, str) and KANA.fullmatch(kana)):
            problems.append(f"voice.readings: {ja} reading {kana!r} is not hiragana")
            continue
        for run in WRITTEN_KANA.findall(ja):
            if hiragana(run) not in kana:
                problems.append(f"voice.readings: {ja} is written with {run} but read {kana}")
    for field in ("high", "medium"):
        for ja, reason in (voice.get(field) or {}).items():
            if ja not in names:
                problems.append(f"voice.{field}: {ja} is not a Wave 1 + 2 station")
            if not text_ok(reason):
                problems.append(f"voice.{field}: {ja} needs a reason")
    for ja in sorted(set(voice.get("high") or {}) & set(voice.get("medium") or {})):
        problems.append(f"voice: {ja} is listed both high and medium")
    for ja, kana in (voice.get("namedOutOfScope") or {}).items():
        if ja in names:
            problems.append(f"voice.namedOutOfScope: {ja} is now in the spec; move it to readings")
        if not (isinstance(kana, str) and KANA.fullmatch(kana)):
            problems.append(f"voice.namedOutOfScope: {ja} reading is not hiragana")
    if problems:
        return problems

    entries = voice_ledger(contract, readiness, game)
    codes = Counter(c for e in entries for c in e["codes"])
    if sorted(codes) != sorted(s["code"] for s in contract["stations"]) or any(n > 1 for n in codes.values()):
        problems.append("voice ledger: every line code must be in exactly one recording key")
    for e in entries:
        if len(e["hubs"]) > 1:
            problems.append(f"voice ledger: {e['key']} spans hubs {', '.join(e['hubs'])}")
    for hid, hub in contract["interchanges"].items():
        keys = {e["key"] for e in entries if set(e["codes"]) & set(hub["members"])}
        if len(keys) != 1:
            problems.append(f"voice ledger: hub {hid} is split over {len(keys)} recording keys")
    by_code = {c: e["key"] for e in entries for c in e["codes"]}
    branch = next(line["branch"] for line in contract["lines"] if line.get("branch"))
    if by_code.get(branch["stations"][-1]) != by_code.get(branch["joins"]):
        problems.append(f"voice ledger: branch end {branch['stations'][-1]} and {branch['joins']} must share one key")
    # Codes are case-sensitive: m03 (方南町) is not M03 (新高円寺). Only the
    # branch end and the station it joins are one place.
    for c in codes:
        twin = c.swapcase()
        if twin != c and twin in codes and by_code[c] == by_code[twin] and c not in (branch["stations"][-1], branch["joins"]):
            problems.append(f"voice ledger: {c} and {twin} differ only in case but share a key")
    # Two different names read the same way must be listed high.
    by_kana = {}
    for ja, kana in readings.items():
        by_kana.setdefault(kana, []).append(ja)
    for kana, group in by_kana.items():
        if len(group) > 1:
            for ja in group:
                if ja not in voice["high"]:
                    problems.append(f"voice: {ja} sounds like {'、'.join(g for g in group if g != ja)} ({kana}); list it high")
    # A name another map reads differently must be listed high: the cab
    # announcer's spoken-form table is one table for every map.
    for ja, kana in readings.items():
        others = {k for k, _ in game["otherMaps"].get(ja, ())}
        if others - {kana} and ja not in voice["high"]:
            problems.append(f"voice: {ja} is read {'、'.join(sorted(others - {kana}))} on another map; list it high")
    for e in entries:
        if e["table"] == "conflict":
            problems.append(f"voice: {e['key']} ({e['codes'][0]}) would be spoken {e['spoken']!r} by "
                            f"CabAnnouncerPronunciation, not {e['kana']}")
        if e["key"] in game["pronunciation"]["zh"]:
            problems.append(f"voice: {e['key']} is already a zh-TW pronunciation key of another map")
    return problems


def homographs(readiness, game):
    """Wave 1 + 2 names another map writes the same and reads differently."""
    out = []
    for ja, kana in readiness["voice"]["readings"].items():
        for other, source in sorted(game["otherMaps"].get(ja, ())):
            if other != kana:
                out.append((ja, kana, other, source))
    return out


# ---------------------------------------------------------------- traction

def dispatch_problem(train_class, line_class):
    """Why a train of `train_class` must not run on a line of `line_class`; None when it may."""
    if train_class not in CLASSES or line_class not in CLASSES:
        return "unknown traction class"
    gauge_a, current_a, volts_a, collection_a = CLASSES[train_class]
    gauge_b, current_b, volts_b, collection_b = CLASSES[line_class]
    reasons = []
    if gauge_a != gauge_b:
        reasons.append(f"gauge {gauge_a} mm vs {gauge_b} mm")
    if (current_a, volts_a) != (current_b, volts_b):
        reasons.append(f"power {current_a} {volts_a} V vs {current_b} {volts_b} V")
    if collection_a != collection_b:
        reasons.append(f"collection {collection_a} vs {collection_b}")
    return "; ".join(reasons) or None


def systems_needing_line_codes():
    """Systems whose lines differ in gauge: TrackGauge.ofRealLine must look at
    the line code for them, as it does for kintetsu and fksubway."""
    gauges = {}
    for lid, cls in LINE_CLASS.items():
        gauges.setdefault(lid.split(":")[0], {}).setdefault(CLASSES[cls][0], []).append(lid.split(":")[1])
    return {system: by for system, by in gauges.items() if len(by) > 1}


def through_pairs(contract):
    stations = {s["code"]: s for s in contract["stations"]}
    return [(a, b, line_of(a, stations), line_of(b, stations)) for a, b in tc.THROUGH.items()]


def check_traction(contract, readiness, game):
    problems = []
    traction = readiness["traction"]
    classes = traction.get("classes") or {}
    if set(classes) != set(CLASSES):
        problems.append("traction.classes must be the three Tokyo classes")
    for cid, row in classes.items():
        if CLASSES.get(cid) != (row.get("gaugeMm"), row.get("current"), row.get("volts"), row.get("collection")):
            problems.append(f"traction.classes.{cid}: gauge, current, volts or collection differ from the checker")
        if not text_ok(row.get("zh")):
            problems.append(f"traction.classes.{cid}: missing zh")
    lines = traction.get("lines") or {}
    spec_lines = {line["id"]: line for line in contract["lines"]}
    if set(lines) != set(spec_lines) | set(PARTNERS):
        problems.append("traction.lines must hold every Wave 1 + 2 line and through partner once")
    for lid, row in lines.items():
        if row.get("class") != LINE_CLASS.get(lid):
            problems.append(f"traction.lines.{lid}: class {row.get('class')} differs from the checker's {LINE_CLASS.get(lid)}")
        sources = row.get("sources")
        if not isinstance(sources, list) or len(sources) < MIN_SOURCES or not all(text_ok(s) for s in sources):
            problems.append(f"traction.lines.{lid}: needs at least {MIN_SOURCES} sources")
    # Fleet guard: every series of the spec is classed once, as its line.
    stock = traction.get("rollingStock") or {}
    wanted = {f"{lid}|{car['series']}": lid for lid, line in spec_lines.items() for car in line["rollingStock"]}
    for key in sorted(wanted.keys() - stock.keys()):
        problems.append(f"traction.rollingStock: {key} is not classed")
    for key in sorted(stock.keys() - wanted.keys()):
        problems.append(f"traction.rollingStock: {key} is not in the spec")
    for key, cls in stock.items():
        lid = wanted.get(key)
        if lid and (why := dispatch_problem(cls, LINE_CLASS[lid])):
            problems.append(f"fleet guard: {key} cannot run on its own line {lid} ({why})")
    # Through running: both lines, and each side's trains on the other side.
    for a, b, la, lb in through_pairs(contract):
        if la not in LINE_CLASS or lb not in LINE_CLASS:
            problems.append(f"through {a}↔{b}: unknown line {la if la not in LINE_CLASS else lb}")
            continue
        if why := dispatch_problem(LINE_CLASS[la], LINE_CLASS[lb]):
            problems.append(f"through {a}↔{b}: {la} and {lb} are not compatible ({why})")
        for mine, theirs in ((la, lb), (lb, la)):
            for car in spec_lines.get(mine, {}).get("rollingStock", []):
                cls = stock.get(f"{mine}|{car['series']}")
                if cls and (why := dispatch_problem(cls, LINE_CLASS[theirs])):
                    problems.append(f"through {a}↔{b}: {car['series']} of {mine} cannot run on {theirs} ({why})")
    if not text_ok(traction.get("verification")):
        problems.append("traction.verification is missing")
    # The game lays a bought real line at TrackGauge.ofRealLine's gauge; one it
    # knows must be the real gauge, never the Shinkansen's.
    for lid in LINE_CLASS:
        gauge = game_gauge(game["gauges"], lid)
        if gauge is None:
            continue
        rail, shinkansen = GAME_GAUGES[gauge]
        if rail != CLASSES[LINE_CLASS[lid]][0] or shinkansen:
            problems.append(f"game gauge: TrackGauge.ofRealLine lays {lid} at .{gauge}, "
                            f"but the line is {CLASSES[LINE_CLASS[lid]][0]} mm")
    return problems


def matrix(contract, readiness):
    """{(a, b): reason or None} for every ordered pair of Wave 1 + 2 lines."""
    ids = [line["id"] for line in contract["lines"]]
    lines = readiness["traction"]["lines"]
    return {(a, b): dispatch_problem(lines[a]["class"], lines[b]["class"]) for a in ids for b in ids}


def gauge_only_blind_spots(contract):
    """Pairs the game's gauge-only guard lets through though their power differs."""
    ids = [line["id"] for line in contract["lines"]]
    out = []
    for i, a in enumerate(ids):
        for b in ids[i + 1:]:
            ca, cb = CLASSES[LINE_CLASS[a]], CLASSES[LINE_CLASS[b]]
            if ca[0] == cb[0] and ca[1:] != cb[1:]:
                out.append((a, b))
    return out


def unregistered_systems(game):
    return sorted({lid.split(":")[0] for lid in LINE_CLASS if game_gauge(game["gauges"], lid) is None})


# ---------------------------------------------------------------- big stations, Haneda, coordinates

READY_FIELDS = ("registration", "gsi", "bboxM", "triangles", "trackBearings", "levels", "stationLandmark",
                "plateau", "checklist")


def bearing_gap(a, b):
    gap = abs(a - b) % 360
    return min(gap, 360 - gap)


def pending_items(contract, readiness, game):
    """Structured list of what the spec does not settle yet. Derived from the
    spec, this file and the game only; nothing here fills a value in."""
    items = []
    flags = contract["game"]
    stations = contract["stations"]
    missing = [s["code"] for s in stations if not {"lat", "lon"} <= set(s)]
    approximate = [s["code"] for s in stations if {"lat", "lon"} <= set(s)]
    items.append({"scope": "stations", "field": "lat/lon", "codes": missing,
                  "reason": f"{len(missing)} 個線別站號沒有站點座標（spec 只給樞紐站）",
                  "resolveWhen": "開東京地圖包時用 OSM 軌道中心線逐站量"})
    items.append({"scope": "stations", "field": "lat/lon（精確）", "codes": approximate,
                  "reason": f"{len(approximate)} 個樞紐站號只有概略站心（決策 1425，100 m 公差）",
                  "resolveWhen": "開東京地圖包時改成各線月台中心"})
    items.append({"scope": "stations", "field": "en",
                  "reason": f"spec 沒有英文站名，{len({s['ja'] for s in stations})} 個語音鍵的英文段不能錄",
                  "resolveWhen": "錄英文前以各營運者站一覽補英文站名"})
    hubs = set(tc.HUBS)
    names = {s["ja"] for s in stations}
    for p in contract["plateau_stations"]:
        scope = f"plateau:{p['id']}"
        if not flags[p["packFlag"]]:
            items.append({"scope": scope, "field": "map", "reason": f"{p['region']} 沒有地圖包，map 欄還不能填",
                          "resolveWhen": "東京地圖包建立的 PR"})
        items.append({"scope": scope, "field": "groundElevationM", "reason": "spec 沒有站底地面標高",
                      "resolveWhen": "接回時由地圖包的地形量（preflight ground-test）"})
        if p["id"] not in hubs and p["nameJA"] not in names:
            items.append({"scope": scope, "field": "line",
                          "reason": "Wave 1＋2 沒有一條線經過這站，只列庫存",
                          "resolveWhen": "東海道新幹線、JR 横浜線或相鉄・東急新横浜線排進範圍時"})
        for level in p["levels"]:
            built = level["model"] in ("ground", "elevated", "elevatedUpper")
            if built and level.get("modelRailHeightM") is None:
                items.append({"scope": scope, "field": f"levels[{level['tracks']}].modelRailHeightM",
                              "reason": "模型有這組月台但沒有記軌高", "resolveWhen": "接回時在模型裡量"})
            if built and level["real"] != level["model"]:
                items.append({"scope": scope, "field": f"levels[{level['tracks']}]",
                              "reason": f"實際 {level['real']}、模型 {level['model']}",
                              "resolveWhen": "遊戲決定這組線畫在哪個高度時"})
        for b in p["trackBearings"]:
            if b.get("modelDeg") is None:
                if "地下" not in b["tracks"]:
                    items.append({"scope": scope, "field": f"trackBearings[{b['tracks']}].modelDeg",
                                  "reason": f"OSM {b['osmDeg']}°，模型沒有這組軌的方位",
                                  "resolveWhen": "接回時在模型裡量"})
            elif (gap := bearing_gap(b["osmDeg"], b["modelDeg"])) > BEARING_LIMIT_DEG:
                items.append({"scope": scope, "field": f"trackBearings[{b['tracks']}]",
                              "reason": f"方位差 {gap:.2f}°（OSM {b['osmDeg']}°、模型 {b['modelDeg']}°）"
                                        + (f"：{b['note']}" if b.get("note") else ""),
                              "resolveWhen": "接回時截圖核對月台，必要時請工作室轉格點"})
        note = p["plateau"].get("note") or ""
        if "接回時" in note:
            items.append({"scope": scope, "field": "plateau.provider", "reason": note,
                          "resolveWhen": "接回時開資料集頁核對"})
        options = p["stationLandmark"]
        if len(options) > 1:
            items.append({"scope": scope, "field": "stationLandmark",
                          "reason": f"{len(options)} 個方案待選：" + "／".join(o["when"] for o in options),
                          "resolveWhen": "看東京圖怎麼畫京急（高架或地面）"})
    by_code = {s["code"]: s for s in stations}
    t3 = by_code[HANEDA_T3]
    if not {"lat", "lon"} <= set(t3):
        items.append({"scope": "airport:HND", "field": f"{HANEDA_T3}.lat/lon",
                      "reason": f"{t3['ja']}不在樞紐，spec 沒有座標",
                      "resolveWhen": "開東京地圖包時用 OSM 軌道中心線量"})
    items.append({"scope": "airport:HND", "field": "KK17.lat/lon（精確）",
                  "reason": "羽田樞紐只有小數 3 位的概略站心",
                  "resolveWhen": "開東京地圖包時改成月台中心"})
    if "airport" not in contract:
        items.append({"scope": "airport:HND", "field": "referencePoint/elevationM/runways",
                      "reason": "spec 沒有羽田機場的參考點、標高與跑道（名古屋 spec 的 airport 欄沒有東京版）",
                      "resolveWhen": "接機場模型前，以 AIP 原文與兩個以上公開來源取值"})
    airport = game["airport"]
    if not airport["place"] or not airport["runway"]:
        lacks = [k for k, v in (("Place", airport["place"]), ("runways", airport["runway"])) if not v]
        items.append({"scope": "airport:HND", "field": "AirportCatalog",
                      "reason": ("遊戲只有目的地 hnd（東京羽田）" if airport["destination"] else "遊戲沒有 hnd")
                                + "，沒有 " + "、".join(lacks),
                      "resolveWhen": "開東京地圖包、羽田成為可蓋的機場時"})
    if not flags["tokyo_pack_in_game"]:
        unknown = unregistered_systems(game)
        if unknown:
            items.append({"scope": "game", "field": "TrackGauge.ofRealLine",
                          "reason": "遊戲還不認得這些系統，買線時不知道軌距：" + "、".join(unknown),
                          "resolveWhen": "開東京地圖包的 PR 補登錄（1,067 或 1,435，依本表）"})
        for system, by in sorted(systems_needing_line_codes().items()):
            items.append({"scope": "game", "field": f"TrackGauge.ofRealLine[{system}]",
                          "reason": f"{system} 各線軌距不同，要依線碼分："
                                    + "；".join(f"{'、'.join(sorted(codes))} {mm} mm" for mm, codes in sorted(by.items())),
                          "resolveWhen": "登錄時照 kintetsu、fksubway 的寫法看 parts[1]"})
        blind = gauge_only_blind_spots(contract)
        if blind:
            items.append({"scope": "game", "field": "electrification",
                          "reason": "遊戲的派車只看軌距，同為 1,435 mm 但供電不同的線會被當成相容："
                                    + "、".join(f"{a}／{b}" for a, b in blind),
                          "resolveWhen": "開圖時讓銀座線、丸ノ内線的軌道和淺草線、京急不相連，或另加供電檢查"})
    return items


def check_plateau_and_haneda(contract):
    problems = []
    for p in contract["plateau_stations"]:
        for field in READY_FIELDS:
            if not p.get(field):
                problems.append(f"plateau:{p['id']}: {field} is empty")
        built = [lv for lv in p.get("levels") or [] if lv["model"] != "notBuilt"]
        for option in p.get("stationLandmark") or []:
            if option.get("railHeightM") is None and any(lv["model"] != "ground" for lv in built):
                problems.append(f"plateau:{p['id']}: a station with raised platforms needs a railHeightM")
        options = p.get("stationLandmark") or []
        if len(options) > 1 and not all(text_ok(o.get("when")) for o in options):
            problems.append(f"plateau:{p['id']}: each stationLandmark option needs its when")
        for b in p.get("trackBearings") or []:
            if not (tc.number(b.get("osmDeg")) and 0 <= b["osmDeg"] < 360):
                problems.append(f"plateau:{p['id']}: trackBearings {b.get('tracks')} needs osmDeg")
    by_code = {s["code"]: s for s in contract["stations"]}
    haneda = contract["interchanges"]["haneda"]
    airport_line = next(line for line in contract["lines"] if line["id"] == "keikyu:KK-airport")
    if haneda["members"] != ["KK17"] or airport_line["stations"][-2:] != [HANEDA_T3, "KK17"]:
        problems.append("haneda: KK17 must be the hub and KK16 the stop before it on the airport line")
    t1, t3 = by_code["KK17"]["ja"], by_code[HANEDA_T3]["ja"]
    if not ("第1" in t1 and "第2" in t1 and "第3" in t3 and t1 != t3 and "hub" not in by_code[HANEDA_T3]):
        problems.append("haneda: KK17 is Terminal 1 and 2, KK16 Terminal 3 outside the hub")
    return problems


# ---------------------------------------------------------------- everything

def check_header(readiness):
    if (readiness.get("version"), readiness.get("decision"), readiness.get("spec")) != (1, 1477, tc.SPEC.name):
        return ["readiness: unexpected version, decision or spec"]
    if not iso_date(readiness.get("checkedOn")):
        return ["readiness: checkedOn is not a date"]
    return []


def check_everything(contract=None, readiness=None, game=None, nagoya=None):
    contract = tc.load_contract() if contract is None else contract
    readiness = load_readiness() if readiness is None else readiness
    game = load_game(readiness) if game is None else game
    problems = tc.check_everything(contract, nagoya)
    if problems:
        return ["contract: " + p for p in problems]
    problems = check_header(readiness)
    problems += check_voice(contract, readiness, game)
    problems += check_traction(contract, readiness, game)
    problems += check_plateau_and_haneda(contract)
    return problems


# ---------------------------------------------------------------- reports

TABLE_ZH = {"record": "待錄", "inTable": "已有讀音", "conflict": "撞鍵"}


def ledger(contract, readiness, game):
    entries = sorted(voice_ledger(contract, readiness, game), key=lambda e: (RISKS.index(e["risk"]), e["codes"][0]))
    out = ["| 語音鍵 | 日文讀稿 | 平假名 | 風險 | 原因 | 播報讀音表 | 樞紐 | 站碼 |",
           "|---|---|---|---|---|---|---|---|"]
    for e in entries:
        out.append(f"| {e['key']} | {e['writtenTextJA']} | {e['kana']} | {RISK_ZH[e['risk']]} | {e['reason'] or '—'} | "
                   f"{TABLE_ZH[e['table']]} | {e['hub'] or '—'} | {'、'.join(e['codes'])} |")
    risks = Counter(e["risk"] for e in entries)
    tables = Counter(e["table"] for e in entries)
    shared = [e for e in entries if len(e["codes"]) > 1]
    branch = next(line["branch"] for line in contract["lines"] if line.get("branch"))
    out += [
        "",
        f"- {len(contract['stations'])} 個線別站號 → {len(entries)} 個語音鍵，日文各錄一段，共 {len(entries)} 段；"
        "英文站名 spec 沒有，英文段列在 --pending",
        f"- 合併 {sum(len(e['codes']) - 1 for e in shared)} 列（{len(shared)} 個鍵有兩個以上站碼）："
        + "、".join(f"{e['key']}（{len(e['codes'])}）" for e in sorted(shared, key=lambda e: -len(e["codes"]))),
        f"- 丸ノ内線支線 {branch['stations'][0]}–{branch['stations'][-1]} 在 {branch['joins']} 接本線："
        f"{branch['stations'][-1]} 和 {branch['joins']} 同一個鍵，站碼大小寫照原樣保留",
        f"- 風險：高 {risks['high']}、中 {risks['medium']}、低 {risks['low']}；高、中風險的日文讀稿用平假名",
        "- 高風險：" + "、".join(f"{e['key']}（{e['kana']}）" for e in entries if e["risk"] == "high"),
        "- 同音異寫：" + ("、".join(f"{a}／{b}" for a, b in variants(readiness["voice"]["readings"])) or "無"),
        "- 別張地圖寫法相同、讀法不同：" + ("、".join(f"{ja}（本圖 {k}，{src.split('/')[-1]} {o}）"
                                          for ja, k, o, src in homographs(readiness, game)) or "無"),
        f"- 播報讀音表（CabAnnouncerPronunciation）：已有讀音 {tables['inTable']}、待錄 {tables['record']}、撞鍵 {tables['conflict']}",
        "- 簡報點名但不在本次範圍：" + "、".join(f"{ja}（{k}）" for ja, k in readiness["voice"]["namedOutOfScope"].items()),
    ]
    return "\n".join(out)


def matrix_report(contract, readiness, game):
    ids = [line["id"] for line in contract["lines"]]
    lines = readiness["traction"]["lines"]
    classes = readiness["traction"]["classes"]
    out = ["| 線 | 軌距與供電 | 遊戲的 TrackGauge |", "|---|---|---|"]
    for lid in ids + list(PARTNERS):
        gauge = game_gauge(game["gauges"], lid)
        label = f"`{lid}`" + ("（直通對象）" if lid in PARTNERS else "")
        out.append(f"| {label} | {classes[lines[lid]['class']]['zh']} | {'.' + gauge if gauge else '未登錄'} |")
    short = {lid: lid.split(":")[1] for lid in ids}
    m = matrix(contract, readiness)
    out += ["", "派車相容（列：車的所屬線；欄：要跑的線；✓ 可派，✗ 不可）", "",
            "| | " + " | ".join(short[b] for b in ids) + " |", "|---" * (len(ids) + 1) + "|"]
    for a in ids:
        out.append(f"| {short[a]} | " + " | ".join("✓" if m[(a, b)] is None else "✗" for b in ids) + " |")
    out += ["", "直通四組（軌距與供電都要相同，雙向）："]
    for a, b, la, lb in through_pairs(contract):
        why = dispatch_problem(LINE_CLASS[la], LINE_CLASS[lb])
        out.append(f"- {a} ↔ {b}（{la} ↔ {lb}）：" + ("通過" if why is None else f"不通過，{why}"))
    out += ["", "不相容的原因："]
    seen = set()
    for (a, b), why in m.items():
        pair = tuple(sorted((a, b)))
        if why and pair not in seen and (LINE_CLASS[a], LINE_CLASS[b]) not in seen:
            seen.add(pair)
            seen.add((LINE_CLASS[a], LINE_CLASS[b]))
            seen.add((LINE_CLASS[b], LINE_CLASS[a]))
            out.append(f"- {classes[LINE_CLASS[a]]['zh']} ↔ {classes[LINE_CLASS[b]]['zh']}：{why}")
    blind = gauge_only_blind_spots(contract)
    out += ["", "遊戲只看軌距、看不出供電不同的組合：" + ("、".join(f"{a} ↔ {b}" for a, b in blind) or "無")]
    out += ["", "遊戲 TrackGauge.ofRealLine 還沒登錄的系統：" + ("、".join(unregistered_systems(game)) or "無")]
    for system, by in sorted(systems_needing_line_codes().items()):
        out.append(f"- `{system}` 要依線碼分：" + "；".join(f"{'、'.join(sorted(c))} → {mm} mm" for mm, c in sorted(by.items())))
    stations = {s["code"]: s for s in contract["stations"]}
    out += ["", "轉乘樞紐上的不相容線（同站但不可互派）："]
    for hid, hub in tc.HUBS.items():
        members = {stations[c]["line"] for c in hub[1].split()}
        bad = sorted({tuple(sorted((a, b))) for a in members for b in members if a != b and m[(a, b)]})
        if bad:
            out.append(f"- {hid}：" + "、".join(f"{short[a]}／{short[b]}" for a, b in bad))
    return "\n".join(out)


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--ledger", action="store_true", help="print the Japanese voice recording ledger")
    group.add_argument("--matrix", action="store_true", help="print the gauge, power and through-running matrix")
    group.add_argument("--pending", action="store_true", help="print the pending fields as JSON")
    args = parser.parse_args(arguments)
    try:
        contract = tc.load_contract()
        readiness = load_readiness()
        game = load_game(readiness)
        problems = check_everything(contract, readiness, game)
    except (ValueError, KeyError, TypeError, AttributeError, IndexError, StopIteration, OSError) as exc:
        problems = [f"invalid contract, readiness or game data: {exc}"]
    if problems:
        for problem in problems:
            print(problem, file=sys.stderr)
        return 1
    if args.ledger:
        print(ledger(contract, readiness, game))
    elif args.matrix:
        print(matrix_report(contract, readiness, game))
    elif args.pending:
        print(json.dumps(pending_items(contract, readiness, game), ensure_ascii=False, indent=2))
    else:
        entries = voice_ledger(contract, readiness, game)
        print(f"{len(contract['stations'])} station codes -> {len(entries)} voice keys, "
              f"{len(LINE_CLASS)} lines in {len(CLASSES)} traction classes, {len(tc.THROUGH)} through pairs, "
              f"{len(pending_items(contract, readiness, game))} pending fields: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
