#!/usr/bin/env python3
"""Readiness checks for the Nagoya and Tokai corridor Wave 1 (decision 1472),
on top of the decision 1405/1436 contract.

    python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py            # one line
    python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py --ledger   # voice recording ledger
    python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py --matrix   # transfers, Meijō loop, gauge and power
    python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py --pending  # PLATEAU stations and NGO: ready and pending fields (JSON)

Standard library only, offline: reads nagoya_wave1_spec.json,
nagoya_wave1_readiness.json and two Swift files of the game (read only). The
contract checks run first; prints the problems and exits 1 when any check
fails. Coordinates are never filled in here: a field the spec does not have
is listed as pending.
"""
import argparse
from collections import Counter, deque
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nagoya_wave1_contracts as nc  # noqa: E402

HERE = nc.HERE
ROOT = nc.ROOT
READINESS = HERE / "nagoya_wave1_readiness.json"

# Kept here as well as in the JSON so that an edit to one of them alone is caught.
CLASSES = {
    "cape-dc1500-overhead": (1067, "DC", 1500, "overhead"),
    "standard-dc1500-overhead": (1435, "DC", 1500, "overhead"),
    "standard-dc600-thirdRail": (1435, "DC", 600, "thirdRail"),
}
LINE_CLASS = {
    "meitetsu:TA": "cape-dc1500-overhead",
    "jrcentral:CA": "cape-dc1500-overhead",
    "jrcentral:CF": "cape-dc1500-overhead",
    "kintetsu:E": "standard-dc1500-overhead",
    "nagoyasubway:H": "standard-dc600-thirdRail",
    "nagoyasubway:M": "standard-dc600-thirdRail",
    "aonami:AN": "cape-dc1500-overhead",
}
MIN_SOURCES = 2
# GameCore's TrackGauge cases (TrackGauge.swift) as (rail gauge mm, Shinkansen loading gauge).
GAME_GAUGES = {"cape": (1067, False), "standard": (1435, False), "shinkansen": (1435, True),
               "forest": (762, False), "broad": (1524, False)}
RISKS = ("high", "medium", "low")
RISK_ZH = {"high": "高", "medium": "中", "low": "低"}
# Text in airport.verification that says the AIP itself was not opened (decision 1436).
AIP_NOT_OPENED = ("AIP 原文", "沒有直接開啟")


def load_readiness(path=None):
    path = READINESS if path is None else path
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=nc.unique_object)


# ---------------------------------------------------------------- game sources

def parse_game_gauges(swift):
    """TrackGauge.ofRealLine as {system: rule}; a rule is a gauge name or
    ("byLine", {line codes}, gauge if listed, gauge otherwise). Fail closed on
    any return the parser does not know."""
    source = re.sub(r"//[^\n]*", "", swift)
    body = re.search(r"func\s+ofRealLine\s*\([^)]*\)\s*->\s*TrackGauge\?\s*\{(.*?)\n\s*default:\s*return\s+nil", source, re.S)
    if not body:
        raise ValueError("cannot locate TrackGauge.ofRealLine")
    switch = body[1][body[1].index("switch system"):] if "switch system" in body[1] else None
    if switch is None:
        raise ValueError("TrackGauge.ofRealLine no longer switches on the system")
    rules = {}
    cases = re.findall(r"case\s+((?:\"[^\"]+\"\s*,\s*)*\"[^\"]+\")\s*:\s*(.+?)\s*(?=\n\s*case\s|\Z)", switch, re.S)
    if not cases:
        raise ValueError("TrackGauge.ofRealLine has no cases")
    for names, result in cases:
        result = " ".join(result.split())
        plain = re.fullmatch(r"return \.(\w+)", result)
        listed = re.fullmatch(r"return parts\.count > 1 && \[((?:\"\w+\",\s*)*\"\w+\")\]\.contains\(parts\[1\]\) \? \.(\w+) : \.(\w+)", result)
        single = re.fullmatch(r"return parts\.count > 1 && parts\[1\] == \"(\w+)\" \? \.(\w+) : \.(\w+)", result)
        if plain:
            rule = plain[1]
        elif listed:
            rule = ("byLine", set(re.findall(r"\"(\w+)\"", listed[1])), listed[2], listed[3])
        elif single:
            rule = ("byLine", {single[1]}, single[2], single[3])
        else:
            raise ValueError(f"unknown TrackGauge.ofRealLine return: {result}")
        gauges = [rule] if isinstance(rule, str) else rule[2:]
        for gauge in gauges:
            if gauge not in GAME_GAUGES:
                raise ValueError(f"unknown TrackGauge case .{gauge}")
        for name in re.findall(r"\"([^\"]+)\"", names):
            if name in rules:
                raise ValueError(f"system {name} is listed twice in TrackGauge.ofRealLine")
            rules[name] = rule
    return rules


def game_gauge(rules, line_id):
    """The TrackGauge case the game lays line `line_id` at; None when the
    game does not know its system."""
    system, _, code = line_id.partition(":")
    rule = rules.get(system)
    if rule is None or isinstance(rule, str):
        return rule
    _, codes, listed, other = rule
    return listed if code in codes else other


def parse_pronunciation(swift):
    """The global ja-JP and en-US spoken-form tables of CabAnnouncerPronunciation,
    Kansai's generated rows included. Fail closed when a block is missing."""
    def block(start, end):
        if start not in swift or end not in swift:
            raise ValueError(f"cannot locate {start!r} in CabAnnouncerPronunciation")
        return swift[swift.index(start):swift.index(end)]
    pair = re.compile(r"^\s*\"([^\"]+)\":\s*\"([^\"]*)\",?\s*$", re.M)
    japanese = dict(pair.findall(block("private static let japaneseOverrides", "// MARK: - en-US")))
    english = dict(pair.findall(block("private static let englishOverrides", "\n}")))
    chinese = dict(pair.findall(block("private static let traditionalChineseOverrides", "private static let kansai")))
    rows = re.findall(r"\(\"([^\"]+)\", \"([^\"]+)\", \"([^\"]+)\", \"([^\"]+)\", \"([^\"]+)\"\)",
                      block("private static let kansai", "private static func withKansai"))
    if not japanese or not rows:
        raise ValueError("CabAnnouncerPronunciation tables are empty")
    for zh, ja, en, spoken_ja, spoken_en in rows:
        for key in (zh, ja, en):
            if key != spoken_ja:
                japanese[key] = spoken_ja
            if key != spoken_en:
                english[key] = spoken_en
    return {"ja": japanese, "en": english, "zh": chinese}


def load_game(contract, readiness, root=ROOT):
    game = nc.load_game(contract, root)
    game["gauges"] = parse_game_gauges((root / readiness["gameGauge"]["source"]).read_text(encoding="utf-8"))
    game["pronunciation"] = parse_pronunciation(
        (root / readiness["voice"]["pronunciationSource"]).read_text(encoding="utf-8"))
    return game


# ---------------------------------------------------------------- voice ledger

def hiragana(text):
    return "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in text)


def station_risk(s):
    if s.get("hardReading"):
        return "high"
    if any(k in s for k in ("note", "zhAlt", "enAlt")):
        return "medium"
    return "low"


def voice_ledger(contract):
    """One entry per recording key: stations that share a Japanese name are one
    station (the contract makes them share a hub, names and reading)."""
    groups = {}
    for s in contract["stations"]:
        groups.setdefault(s["ja"], []).append(s)
    entries = []
    for ja, group in groups.items():
        first = group[0]
        risk = min((station_risk(s) for s in group), key=RISKS.index)
        entries.append({
            "key": first["zh"], "ja": ja, "en": first["en"], "kana": first["kana"],
            "writtenTextJA": first["kana"] if risk != "low" else ja,
            "risk": risk, "hub": first["hub"],
            "codes": [s["code"] for s in group], "lines": sorted({s["line"] for s in group}),
        })
    return entries


def check_voice(contract, game):
    problems = []
    entries = voice_ledger(contract)
    codes = Counter(c for e in entries for c in e["codes"])
    if sorted(codes) != sorted(s["code"] for s in contract["stations"]) or any(n > 1 for n in codes.values()):
        problems.append("voice ledger: every station must be in exactly one recording key")
    for field in ("key", "ja", "en"):
        for value, n in Counter(e[field] for e in entries).items():
            if n > 1:
                problems.append(f"voice ledger: duplicate {field} {value} across different stations")
    hubs = contract["interchanges"]
    for e in entries:
        if e["hub"] is None:
            continue
        distinct = hubs[e["hub"]].get("distinctNames", {})
        if len(e["codes"]) > 1 and any(c in distinct for c in e["codes"]):
            problems.append(f"voice ledger: {e['ja']} merges a station kept distinct at {e['hub']}")
    for s in contract["stations"]:
        if re.fullmatch(r"[ぁ-ゖァ-ヶー]+", s["ja"]) and hiragana(s["ja"]) != s["kana"]:
            problems.append(f"{s['code']}: kana {s['kana']} is not the reading of {s['ja']}")
    # The cab announcer's spoken-form tables are global, not per map: a Nagoya
    # name that is already a key there is spoken the other map's way.
    tables = game["pronunciation"]
    for e in entries:
        for field, language, wanted in (("ja", "ja", {e["kana"], e["ja"]}), ("key", "ja", {e["kana"], e["ja"]}),
                                        ("en", "en", {e["en"]})):
            spoken = tables[language].get(e[field])
            if spoken is not None and spoken not in wanted:
                problems.append(f"voice: {e['ja']} ({e['codes'][0]}) would be spoken {spoken!r} in {language} "
                                f"by CabAnnouncerPronunciation, not {e['kana']}")
        spoken = tables["zh"].get(e["key"])
        if spoken is not None:
            problems.append(f"voice: {e['key']} is already a zh-TW pronunciation key ({spoken!r}) of another map")
    return problems


# ---------------------------------------------------------------- topology

def line_graph(contract):
    """Line -> {line: [hubs they share]}."""
    by_code = nc.stations_by_code(contract)
    hub_lines = {}
    for line in contract["lines"]:
        for code in line["stations"]:
            hub = by_code[code]["hub"]
            if hub:
                hub_lines.setdefault(hub, set()).add(line["id"])
    graph = {line["id"]: {} for line in contract["lines"]}
    for hub, lines in hub_lines.items():
        for a in lines:
            for b in lines - {a}:
                graph[a].setdefault(b, []).append(hub)
    return graph, hub_lines


def transfers(graph):
    """Fewest changes between every pair of lines (None when unreachable)."""
    result = {}
    for start in graph:
        seen = {start: 0}
        queue = deque([start])
        while queue:
            here = queue.popleft()
            for there in graph[here]:
                if there not in seen:
                    seen[there] = seen[here] + 1
                    queue.append(there)
        result[start] = {other: seen.get(other) for other in graph}
    return result


def loop_order(line):
    """The Meijō Line's stops round the loop: core stops, the closing stops,
    then back to the first."""
    loop = line["loop"]
    return line["stations"] + loop["closingVia"] + [loop["closesAt"]]


def check_topology(contract):
    problems = []
    graph, hub_lines = line_graph(contract)
    for a, row in transfers(graph).items():
        for b, n in row.items():
            if n is None:
                problems.append(f"topology: {b} cannot be reached from {a}")
    for hub, members in contract["interchanges"].items():
        if len(hub_lines.get(hub, ())) < 2 and not members.get("externalLinks"):
            problems.append(f"topology: {hub} joins fewer than two lines and links nowhere")
    for line in contract["lines"]:
        if line["topology"] != "loop":
            continue
        order = loop_order(line)
        numbers = [nc.code_number(c) for c in order]
        total = line["loop"]["totalStations"]
        if (order[0] != order[-1] or numbers[:-1] != sorted(set(numbers[:-1])) or numbers[-2] != total
                or numbers[0] != 1):
            problems.append(f"topology: {line['id']} does not close from {order[-2]} back to {order[0]}")
        hubs = [c for c in line["stations"] if nc.stations_by_code(contract)[c]["hub"]]
        if len(hubs) < 2:
            problems.append(f"topology: {line['id']} loop has fewer than two interchanges")
    return problems


# ---------------------------------------------------------------- traction

def traction_of(readiness, line_id):
    return CLASSES.get(readiness["traction"]["lines"].get(line_id, {}).get("class"))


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


def check_traction(contract, readiness, game):
    problems = []
    traction = readiness["traction"]
    classes = traction.get("classes") or {}
    if set(classes) != set(CLASSES):
        problems.append("traction.classes must be the three Wave 1 classes")
    for cid, row in classes.items():
        if CLASSES.get(cid) != (row.get("gaugeMm"), row.get("current"), row.get("volts"), row.get("collection")):
            problems.append(f"traction.classes.{cid}: gauge, current, volts or collection differ from the checker")
        if not nc.text_ok(row.get("zh")):
            problems.append(f"traction.classes.{cid}: missing zh")
    lines = traction.get("lines") or {}
    spec_lines = {line["id"]: line for line in contract["lines"]}
    if set(lines) != set(spec_lines):
        problems.append("traction.lines must hold every Wave 1 line once")
    for lid, row in lines.items():
        if row.get("class") != LINE_CLASS.get(lid):
            problems.append(f"traction.lines.{lid}: class {row.get('class')} differs from the checker's {LINE_CLASS.get(lid)}")
        sources = row.get("sources")
        if not isinstance(sources, list) or len(sources) < MIN_SOURCES or not all(nc.text_ok(s) for s in sources):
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
    for name in ("verification",):
        if not nc.text_ok(traction.get(name)):
            problems.append(f"traction.{name} is missing")
    # The game lays a bought real line at TrackGauge.ofRealLine's gauge; one it
    # knows must be the real gauge, never the Shinkansen's.
    for lid in spec_lines:
        gauge = game_gauge(game["gauges"], lid)
        if gauge is None:
            continue
        rail, shinkansen = GAME_GAUGES[gauge]
        if rail != CLASSES[LINE_CLASS[lid]][0] or shinkansen:
            problems.append(f"game gauge: TrackGauge.ofRealLine lays {lid} at .{gauge}, "
                            f"but the line is {CLASSES[LINE_CLASS[lid]][0]} mm")
    return problems


def matrix(contract, readiness):
    """{(a, b): reason or None} for every ordered pair of Wave 1 lines."""
    ids = [line["id"] for line in contract["lines"]]
    lines = readiness["traction"]["lines"]
    return {(a, b): dispatch_problem(lines[a]["class"], lines[b]["class"]) for a in ids for b in ids}


def gauge_only_blind_spots(contract, readiness):
    """Pairs the game's gauge-only guard lets through though their power differs."""
    ids = [line["id"] for line in contract["lines"]]
    out = []
    for i, a in enumerate(ids):
        for b in ids[i + 1:]:
            ca, cb = CLASSES[LINE_CLASS[a]], CLASSES[LINE_CLASS[b]]
            if ca[0] == cb[0] and ca[1:] != cb[1:]:
                out.append((a, b))
    return out


# ---------------------------------------------------------------- PLATEAU and airport

def pending_items(contract, game):
    """Structured list of what the spec does not settle yet. Derived from the
    spec and the game only; nothing here fills a value in."""
    items = []
    flags = contract["game"]
    stations = contract["stations"]
    items.append({"scope": "stations", "field": "lat/lon",
                  "reason": f"{len(stations)} 個核心站都沒有站點座標（spec 沒有這個欄位）",
                  "resolveWhen": "開名古屋地圖包時用 OSM 軌道中心線量"})
    for p in contract["plateau_stations"]:
        scope = f"plateau:{p['id']}"
        if not flags[p["packFlag"]]:
            items.append({"scope": scope, "field": "map",
                          "reason": f"{p['region']} 沒有地圖包，map 欄還不能填",
                          "resolveWhen": "該區地圖包建立的 PR"})
        items.append({"scope": scope, "field": "groundElevationM",
                      "reason": "spec 沒有站底地面標高",
                      "resolveWhen": "接回時由地圖包的地形量（preflight ground-test）"})
        for level in p["levels"]:
            if level["model"] in ("ground", "elevated", "elevatedUpper") and level.get("modelRailHeightM") is None:
                items.append({"scope": scope, "field": f"levels[{level['tracks']}].modelRailHeightM",
                              "reason": "模型有這組月台但沒有記軌高", "resolveWhen": "接回時在模型裡量"})
            if "mismatch" in level:
                items.append({"scope": scope, "field": f"levels[{level['tracks']}]",
                              "reason": level["mismatch"], "resolveWhen": "遊戲決定這組線畫在哪個高度時"})
        note = p["plateau"].get("note") or ""
        if "接回時" in note:
            items.append({"scope": scope, "field": "plateau.provider", "reason": note,
                          "resolveWhen": "接回時開資料集頁核對"})
        options = p["stationLandmark"]
        if len(options) > 1:
            items.append({"scope": scope, "field": "stationLandmark",
                          "reason": f"{len(options)} 個方案待選：" + "／".join(o["when"] for o in options),
                          "resolveWhen": "看該區地圖怎麼畫這組線"})
    a = contract["airport"]
    position = a["railStationPosition"]
    if position["status"] == "pending":
        items.append({"scope": "airport:NGO", "field": "railStationPosition",
                      "reason": f"{position['station']} 兩個公開座標相差約 {position['differenceM']} m，沒有定案",
                      "resolveWhen": "開圖時用 OSM 軌道中心線和國土地理院地圖定案"})
    for r in a["runways"]:
        if not {"thresholds", "trueBearingDeg"} & set(r):
            items.append({"scope": "airport:NGO", "field": f"runways[{r['designator']}].thresholds",
                          "reason": "spec 只有跑道編號與長寬，沒有兩端座標與真方位",
                          "resolveWhen": "接機場模型前，以 AIP 原文取兩端座標"})
    planned = a.get("plannedRunway")
    if planned and "designator" not in planned:
        items.append({"scope": "airport:NGO", "field": "plannedRunway.designator",
                      "reason": "許可公告沒有寫代替跑道的編號",
                      "resolveWhen": f"代替跑道啟用時（預定 {planned['plannedOpeningBy']} 前）"})
    if all(word in a["verification"] for word in AIP_NOT_OPENED):
        items.append({"scope": "airport:NGO", "field": "elevationM/runwayElevationM",
                      "reason": "標高沒有對過 AIP 原文；跑道端標高只有一個來源",
                      "resolveWhen": "接機場模型前，以 AIP 原文再對一次"})
    if not flags["nagoya_pack_in_game"]:
        unknown = sorted({lid.split(":")[0] for lid in LINE_CLASS if game_gauge(game["gauges"], lid) is None})
        if unknown:
            items.append({"scope": "game", "field": "TrackGauge.ofRealLine",
                          "reason": "遊戲還不認得這些系統，買線時不知道軌距：" + "、".join(unknown),
                          "resolveWhen": "開名古屋地圖包的 PR 補登錄（1,067 或 1,435，依本表）"})
        items.append({"scope": "game", "field": "electrification",
                      "reason": "遊戲的派車只看軌距，近鐵名古屋線（直流 1,500 V 架空）與東山線、名城線（直流 600 V 第三軌）"
                                "同為 1,435 mm，會被當成相容",
                      "resolveWhen": "開圖時讓這兩組軌道不相連，或另加供電檢查"})
    return items


READY_FIELDS = ("registration", "gsi", "bboxM", "triangles", "trackBearings", "levels", "stationLandmark",
                "plateau", "checklist")


def check_plateau_and_airport(contract):
    problems = []
    for p in contract["plateau_stations"]:
        for field in READY_FIELDS:
            if not p.get(field):
                problems.append(f"plateau:{p['id']}: {field} is empty")
        for option in p.get("stationLandmark") or []:
            height = option.get("railHeightM")
            built = [lv for lv in p["levels"] if lv["model"] != "notBuilt"]
            if height is None and any(lv["model"] != "ground" for lv in built):
                problems.append(f"plateau:{p['id']}: a station with raised platforms needs a railHeightM")
    a = contract["airport"]
    for field in ("referencePoint", "elevationM", "runwayElevationM", "runways", "railStation", "railLine",
                  "verifiedOn"):
        if a.get(field) in (None, "", []):
            problems.append(f"airport: {field} is empty")
    if a["runwayElevationM"] < a["elevationM"]:
        problems.append("airport: the runway ends are lower than the aerodrome elevation")
    position = a.get("railStationPosition") or {}
    if position.get("status") not in ("pending", "resolved"):
        problems.append("airport.railStationPosition.status must be pending or resolved")
    elif position["status"] == "resolved" and not (nc.inside(position.get("chosen"), nc.REGION_BOX["jp-nagoya"])
                                                   and nc.text_ok(position.get("resolution"))):
        problems.append("airport.railStationPosition: a resolved position needs its chosen point and how it was measured")
    links = contract["interchanges"]["chubu-airport"]["externalLinks"]
    if f"airport:{a['iata']}" not in links:
        problems.append("chubu-airport interchange does not link the airport")
    return problems


# ---------------------------------------------------------------- everything

def check_header(readiness):
    if (readiness.get("version"), readiness.get("decision"), readiness.get("spec")) != (1, 1472, nc.SPEC.name):
        return ["readiness: unexpected version, decision or spec"]
    if not nc.iso_date(readiness.get("checkedOn")):
        return ["readiness: checkedOn is not a date"]
    return []


def check_everything(contract=None, readiness=None, game=None):
    contract = nc.load_contract() if contract is None else contract
    readiness = load_readiness() if readiness is None else readiness
    game = load_game(contract, readiness) if game is None else game
    problems = nc.check_everything(contract, game)
    if problems:
        return ["contract: " + p for p in problems]
    problems = check_header(readiness)
    problems += check_voice(contract, game)
    problems += check_topology(contract)
    problems += check_traction(contract, readiness, game)
    problems += check_plateau_and_airport(contract)
    return problems


# ---------------------------------------------------------------- reports

def ledger(contract):
    entries = sorted(voice_ledger(contract), key=lambda e: (RISKS.index(e["risk"]), e["codes"][0]))
    out = ["| 語音鍵 | 日文 | 日文讀稿 | 平假名 | 英文 | 風險 | 站碼 |", "|---|---|---|---|---|---|---|"]
    for e in entries:
        out.append(f"| {e['key']} | {e['ja']} | {e['writtenTextJA']} | {e['kana']} | {e['en']} | "
                   f"{RISK_ZH[e['risk']]} | {'、'.join(e['codes'])} |")
    risks = Counter(e["risk"] for e in entries)
    shared = [e for e in entries if len(e["codes"]) > 1]
    out += [
        "",
        f"- {len(contract['stations'])} 個核心站 → {len(entries)} 個語音鍵，日英各錄一段，共 {2 * len(entries)} 段",
        f"- 轉乘站合併 {sum(len(e['codes']) - 1 for e in shared)} 列："
        + "、".join(f"{e['ja']}（{len(e['codes'])} 線）" for e in shared),
        "- 不合併：名鉄名古屋、近鉄名古屋與 JR 名古屋各錄一組（樞紐 nagoya 的 distinctNames）",
        f"- 風險：高 {risks['high']}、中 {risks['medium']}、低 {risks['low']}；高、中風險的日文讀稿用平假名",
        "- 高風險：" + "、".join(f"{e['ja']}（{e['kana']}）" for e in entries if e["risk"] == "high"),
        "- 和遊戲現有的播報讀音表（CabAnnouncerPronunciation）撞鍵：0",
    ]
    return "\n".join(out)


def matrix_report(contract, readiness, game):
    ids = [line["id"] for line in contract["lines"]]
    lines = readiness["traction"]["lines"]
    classes = readiness["traction"]["classes"]
    out = ["| 線 | 軌距與供電 | 遊戲的 TrackGauge |", "|---|---|---|"]
    for lid in ids:
        gauge = game_gauge(game["gauges"], lid)
        out.append(f"| `{lid}` | {classes[lines[lid]['class']]['zh']} | {'.' + gauge if gauge else '未登錄'} |")
    short = {lid: lid.split(":")[1] for lid in ids}
    m = matrix(contract, readiness)
    out += ["", "派車相容（列：車的所屬線；欄：要跑的線；✓ 可派，✗ 不可）", "",
            "| | " + " | ".join(short[b] for b in ids) + " |", "|---" * (len(ids) + 1) + "|"]
    for a in ids:
        out.append(f"| {short[a]} | " + " | ".join("✓" if m[(a, b)] is None else "✗" for b in ids) + " |")
    out += ["", "不相容的原因："]
    seen = set()
    for (a, b), why in m.items():
        pair = tuple(sorted((a, b)))
        if why and pair not in seen:
            seen.add(pair)
            out.append(f"- {a} ↔ {b}：{why}")
    blind = gauge_only_blind_spots(contract, readiness)
    out += ["", "遊戲只看軌距、看不出供電不同的組合：" + ("、".join(f"{a} ↔ {b}" for a, b in blind) or "無")]
    graph, hub_lines = line_graph(contract)
    out += ["", "轉乘樞紐上的不相容線（同站但不可互派）："]
    for hub, members in sorted(hub_lines.items()):
        bad = sorted({tuple(sorted((a, b))) for a in members for b in members if a != b and m[(a, b)]})
        if bad:
            out.append(f"- {hub}：" + "、".join(f"{a}／{b}" for a, b in bad))
    t = transfers(graph)
    out += ["", "最少轉乘次數", "", "| | " + " | ".join(short[b] for b in ids) + " |", "|---" * (len(ids) + 1) + "|"]
    for a in ids:
        out.append(f"| {short[a]} | " + " | ".join(str(t[a][b]) for b in ids) + " |")
    for line in contract["lines"]:
        if line["topology"] == "loop":
            order = loop_order(line)
            by_code = nc.stations_by_code(contract)
            hubs = [f"{c} {by_code[c]['ja']}" for c in line["stations"] if by_code[c]["hub"]]
            out += ["", f"名城線環狀：{' → '.join(order)}（共 {line['loop']['totalStations']} 站，"
                        f"核心 {len(line['stations'])} 站，回到 {order[-1]} 閉合）；轉乘站 " + "、".join(hubs)]
    return "\n".join(out)


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--ledger", action="store_true", help="print the Japanese and English voice recording ledger")
    group.add_argument("--matrix", action="store_true", help="print the transfer, loop, gauge and power matrix")
    group.add_argument("--pending", action="store_true", help="print the pending fields as JSON")
    args = parser.parse_args(arguments)
    try:
        contract = nc.load_contract()
        readiness = load_readiness()
        game = load_game(contract, readiness)
        problems = check_everything(contract, readiness, game)
    except (ValueError, KeyError, TypeError, AttributeError, IndexError, OSError) as exc:
        problems = [f"invalid contract, readiness or game data: {exc}"]
    if problems:
        for problem in problems:
            print(problem, file=sys.stderr)
        return 1
    if args.ledger:
        print(ledger(contract))
    elif args.matrix:
        print(matrix_report(contract, readiness, game))
    elif args.pending:
        print(json.dumps(pending_items(contract, game), ensure_ascii=False, indent=2))
    else:
        entries = voice_ledger(contract)
        print(f"{len(contract['stations'])} stations -> {len(entries)} voice keys, "
              f"{len(readiness['traction']['lines'])} lines in {len(CLASSES)} traction classes, "
              f"{len(pending_items(contract, game))} pending fields: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
