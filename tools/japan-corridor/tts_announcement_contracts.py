#!/usr/bin/env python3
"""Decision 1487 (JAPAN-CORRIDOR-TTS-ANNOUNCEMENT-SPEC): checks the spoken
forms of Japan's hard station names and the three-language announcement
templates (`tts_announcement_spec.json`).

What it holds the table to:

- itself: one entry per `<regionID>:<jaName>`, readings in hiragana (the
  long-vowel mark and the middle dot allowed), no kana in Chinese, Latin
  English names and ASCII English speech, the counts in `expected`, one
  template per kind and language with exactly the placeholders it fills,
  the Shinkansen's 35 stations region by region with a border portal at
  every change;
- decision 1476's Nagoya Wave 1 (`tools/nagoya-map/nagoya_wave1_spec.json`
  and `NagoyaWave1WiringSpec.swift`) and decision 1478's Tokyo Wave 1 and 2
  (`TokyoWave12WiringSpec.swift`, decision 1477's readiness file): every
  medium- and high-risk voice key an entry, reading for reading, risk for
  risk, row for row, and no entry for a low-risk key;
- the PLATEAU stations, the Kansai and Fukuoka map packs' Shinkansen
  station names, `BorderPortalCatalog.japan` and
  `CabAnnouncerPronunciation`'s tables;
- `JapanCorridorAnnouncementSpec.swift`, field for field;
- every announcement it can make, rendered here the way the Swift renders
  it, in its own language's script only.

    python3 -I tools/japan-corridor/tts_announcement_contracts.py --check
    python3 -I tools/japan-corridor/tts_announcement_contracts.py --summary
    python3 -I tools/japan-corridor/tts_announcement_contracts.py --audit-wiring
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = Path("tools/japan-corridor/tts_announcement_spec.json")
SWIFT_SPEC = Path("Sources/GamePresentation/JapanCorridorAnnouncementSpec.swift")
NAGOYA_JSON = Path("tools/nagoya-map/nagoya_wave1_spec.json")
NAGOYA_SWIFT = Path("Sources/GamePresentation/NagoyaWave1WiringSpec.swift")
TOKYO_JSON = Path("tools/tokyo-map/tokyo_wave12_spec.json")
TOKYO_READINESS = Path("tools/tokyo-map/tokyo_wave12_readiness.json")
TOKYO_SWIFT = Path("Sources/GamePresentation/TokyoWave12WiringSpec.swift")
PORTALS_SWIFT = Path("Sources/GameCore/World/MultiRegionContracts.swift")
ANNOUNCER_SWIFT = Path("Sources/GamePresentation/CabAnnouncerPronunciation.swift")
PACKS = {
    "kansai": Path("RailwayGameApp/Resources/MapPacks/kansai/station_names.json"),
    "fukuoka": Path("RailwayGameApp/Resources/MapPacks/fukuoka/station_names.json"),
}
PACK_SYSTEMS = ("tokaidoshinkansen", "sanyoshinkansen")

REGIONS = ["jp-tokyo", "jp-nagoya", "jp-kansai", "jp-sanyo", "fukuoka"]
SOURCES = ["tokaido-sanyo-shinkansen", "nagoya-wave1", "tokyo-wave12", "outside-wave"]
RISKS = ["high", "medium", "low"]
LANGUAGES = ["ja", "zhHant", "en"]
KINDS = ["approachingStation", "approachingInterchange", "shinkansenThroughBorder", "terminatingStation"]
PLACEHOLDERS = ["{station}", "{transfers}", "{corridor}", "{tunnel}", "{door}"]
RANK = {"high": 0, "medium": 1, "low": 2}
NAGOYA_RISK = {"高": "high", "中": "medium", "低": "low", "high": "high", "medium": "medium", "low": "low"}
Q = r'"((?:[^"\\]|\\.)*)"'


def read(root: Path, path: Path) -> str:
    return (root / path).read_text(encoding="utf-8")


def load_json(root: Path, path: Path):
    return json.loads(read(root, path))


def load_spec(root: Path = ROOT):
    return load_json(root, SPEC)


# MARK: - Scripts


def is_reading(text) -> bool:
    return bool(text) and all(0x3041 <= ord(c) <= 0x3096 or ord(c) in (0x30FC, 0x30FB) for c in text)


def is_kana_only(text) -> bool:
    return bool(text) and all(0x3041 <= ord(c) <= 0x30FF for c in text)


def is_kana(c: str) -> bool:
    v = ord(c)
    return 0x3040 <= v <= 0x30FF or 0x31F0 <= v <= 0x31FF or 0xFF66 <= v <= 0xFF9F


def is_latin_letter(c: str) -> bool:
    v = ord(c)
    return 0x41 <= v <= 0x5A or 0x61 <= v <= 0x7A or 0xFF21 <= v <= 0xFF3A or 0xFF41 <= v <= 0xFF5A


def is_latin_name(text) -> bool:
    return bool(text) and all(0x20 <= ord(c) <= 0x7E or 0xA0 <= ord(c) <= 0x17F for c in text)


def is_ascii(text) -> bool:
    return bool(text) and all(0x20 <= ord(c) <= 0x7E for c in text)


def ascii_folded(text: str) -> str:
    return unicodedata.normalize("NFC", text).translate(str.maketrans("āīūēōĀĪŪĒŌ", "aiueoAIUEO"))


def without_placeholders(text: str) -> str:
    for p in PLACEHOLDERS:
        text = text.replace(p, "")
    return text


def text_of(name: dict, language: str) -> str:
    return name[language]


def corpus(spec, language: str) -> list:
    texts = []
    for entry in spec["entries"]:
        if language == "ja":
            texts += [entry["jaName"], entry["jaHiragana"]]
        elif language == "zhHant":
            texts.append(entry["zhName"])
            if entry.get("zhOverride") is not None:
                texts.append(entry["zhOverride"])
        else:
            texts += [entry["enName"], entry["enDisplay"]]
    for form in spec["templates"]:
        if form["language"] == language:
            texts += [without_placeholders(t) for t in (form["body"], form.get("bodyWithTunnel"), form.get("doorSentence")) if t is not None]
    for rules in spec["languages"]:
        if rules["language"] == language:
            texts += [rules[k] for k in ("leftDoor", "rightDoor", "listSeparator", "listFinalSeparator", "sentenceSeparator")]
    texts += [text_of(line["name"], language) for line in spec["corridors"]]
    texts += [text_of(area["name"], language) for area in spec["areas"]]
    for tunnel in spec["tunnels"]:
        texts += {"ja": [tunnel["jaName"], tunnel["jaSpoken"]], "zhHant": [tunnel["zhName"]], "en": [tunnel["enName"]]}[language]
    return texts


def scalars(spec, language: str) -> set:
    return {ord(c) for text in corpus(spec, language) for c in text}


def is_pure(spec, text: str, language: str) -> bool:
    if not text or "{" in text or "}" in text:
        return False
    if language == "ja":
        foreign = (scalars(spec, "zhHant") - scalars(spec, "ja")) | {ord(c) for c in spec["scriptMarkers"]["zhOnly"]}
        return not any(is_latin_letter(c) or ord(c) in foreign for c in text)
    if language == "zhHant":
        foreign = (scalars(spec, "ja") - scalars(spec, "zhHant")) | {ord(c) for c in spec["scriptMarkers"]["jaOnly"]}
        return not any(is_kana(c) or ord(c) in foreign for c in text)
    return is_ascii(text)


# MARK: - Rendering (the Swift's, line for line)


def entry_for(spec, key):
    return next((e for e in spec["entries"] if e["stationKey"] == key), None)


def spoken(entry: dict, language: str) -> str:
    if language == "ja":
        return entry["jaName"] if entry["jaRisk"] == "low" else entry["jaHiragana"]
    if language == "zhHant":
        return entry["zhOverride"] if entry.get("zhOverride") is not None else entry["zhName"]
    return entry["enDisplay"]


def spoken_text(spec, key, language):
    entry = entry_for(spec, key)
    return None if entry is None else spoken(entry, language)


def joined_list(rules: dict, names: list) -> str:
    if not names:
        return ""
    head = names[:-1]
    return names[-1] if not head else rules["listSeparator"].join(head) + rules["listFinalSeparator"] + names[-1]


def render(spec, kind, key, language, door=None, transfers=(), corridor=None, tunnel=None):
    station = spoken_text(spec, key, language)
    form = next((t for t in spec["templates"] if t["kind"] == kind and t["language"] == language), None)
    rules = next((r for r in spec["languages"] if r["language"] == language), None)
    if station is None or form is None or rules is None:
        return None
    text = form["body"]
    if kind == "approachingInterchange":
        if not transfers:
            return None
        text = text.replace("{transfers}", joined_list(rules, [text_of(t, language) for t in transfers]))
    elif kind == "shinkansenThroughBorder":
        if corridor is None:
            return None
        if tunnel is not None and form.get("bodyWithTunnel") is not None:
            text = form["bodyWithTunnel"].replace("{tunnel}", text_of(tunnel, language))
        text = text.replace("{corridor}", text_of(corridor, language))
    text = text.replace("{station}", station)
    if door is not None and form.get("doorSentence") is not None:
        word = rules["leftDoor"] if door == "left" else rules["rightDoor"]
        text += rules["sentenceSeparator"] + form["doorSentence"].replace("{door}", word)
    return text if is_pure(spec, text, language) else None


def tunnel_spoken(tunnel: dict) -> dict:
    return {"ja": tunnel["jaSpoken"], "zhHant": tunnel["zhName"], "en": tunnel["enName"]}


def through_border(spec, portal_id, region, next_key, language):
    border = next((b for b in spec["borders"] if b["portalID"] == portal_id), None)
    if border is None or region not in (border["fromRegion"], border["toRegion"]):
        return None
    area = next((a for a in spec["areas"] if a["regionID"] == region), None)
    entry = entry_for(spec, next_key)
    if area is None or entry is None or entry["regionID"] != region:
        return None
    tunnel = next((t for t in spec["tunnels"] if t["id"] == border.get("tunnelID")), None)
    return render(spec, "shinkansenThroughBorder", next_key, language, corridor=area["name"],
                  tunnel=tunnel_spoken(tunnel) if tunnel else None)


# MARK: - The table against itself


def placeholders_in(text) -> set:
    return {p for p in PLACEHOLDERS if text is not None and p in text}


def placeholders_agree(form: dict) -> bool:
    door_sentence = form.get("doorSentence")
    door = (placeholders_in(door_sentence) == {"{door}"}) if door_sentence is not None else form["kind"] == "shinkansenThroughBorder"
    body, tunnel = placeholders_in(form["body"]), form.get("bodyWithTunnel")
    if form["kind"] in ("approachingStation", "terminatingStation"):
        return body == {"{station}"} and tunnel is None and door
    if form["kind"] == "approachingInterchange":
        return body == {"{station}", "{transfers}"} and tunnel is None and door
    return (body == {"{station}", "{corridor}"} and placeholders_in(tunnel) == {"{station}", "{corridor}", "{tunnel}"}
            and door_sentence is None)


def script_agrees(text: str, language: str) -> bool:
    text = without_placeholders(text)
    if language == "ja":
        return not any(is_latin_letter(c) for c in text)
    if language == "zhHant":
        return not any(is_kana(c) for c in text)
    return is_ascii(text)


def check_internal(spec) -> list:
    problems = []
    entries = spec["entries"]
    keys, zh_names, en_names = set(), set(), set()
    for entry in entries:
        key = entry.get("stationKey", "?")
        if key in keys:
            problems.append(f"duplicateKey {key}")
        keys.add(key)
        if key != f"{entry['regionID']}:{entry['jaName']}" or entry["regionID"] not in REGIONS:
            problems.append(f"keyMismatch {key}")
        if entry["source"] not in SOURCES or entry["jaRisk"] not in RISKS:
            problems.append(f"keyMismatch {key}")
        for field in ("zhName", "jaName", "enName", "jaHiragana", "enDisplay", "riskReason"):
            if not str(entry.get(field) or "").strip():
                problems.append(f"emptyField {key}.{field}")
        if not is_reading(entry["jaHiragana"]):
            problems.append(f"notReading {key}")
        for name in (entry["zhName"], entry.get("zhOverride")):
            if name is not None and any(is_kana(c) for c in name):
                problems.append(f"zhHasKana {key}")
        if entry.get("zhOverride") == entry["zhName"]:
            problems.append(f"overrideUnchanged {key}")
        if not is_latin_name(entry["enName"]):
            problems.append(f"enNotLatin {key}")
        if not is_ascii(entry["enDisplay"]):
            problems.append(f"enDisplayNotASCII {key}")
        zh = f"{entry['regionID']}:{entry['zhName']}"
        en = f"{entry['regionID']}:{entry['enDisplay'].lower()}"
        if zh in zh_names or en in en_names:
            problems.append(f"nameClash {key}")
        zh_names.add(zh)
        en_names.add(en)
        if (entry["source"] in ("nagoya-wave1", "tokyo-wave12")) != bool(entry["sourceRows"]):
            problems.append(f"keyMismatch {key}.sourceRows")

    expected = spec["expected"]
    if len(entries) != expected["entries"]:
        problems.append(f"countMismatch entries {len(entries)}")
    for source in SOURCES:
        if sum(e["source"] == source for e in entries) != expected["bySource"].get(source):
            problems.append(f"countMismatch source {source}")
    for risk in RISKS:
        if sum(e["jaRisk"] == risk for e in entries) != expected["byRisk"].get(risk):
            problems.append(f"countMismatch risk {risk}")
    if sum(e.get("zhOverride") is not None for e in entries) != expected["zhOverrides"]:
        problems.append("countMismatch zhOverride")

    for language in LANGUAGES:
        if sum(r["language"] == language for r in spec["languages"]) != 1:
            problems.append(f"template languages {language}")
    for kind in KINDS:
        for language in LANGUAGES:
            forms = [t for t in spec["templates"] if t["kind"] == kind and t["language"] == language]
            if len(forms) != 1:
                problems.append(f"template {kind}|{language}")
                continue
            form = forms[0]
            if not placeholders_agree(form):
                problems.append(f"template {kind}|{language}")
            for text in (form["body"], form.get("bodyWithTunnel"), form.get("doorSentence")):
                if text is not None and not script_agrees(text, language):
                    problems.append(f"template {kind}|{language}")
    if len(spec["templates"]) != len(KINDS) * len(LANGUAGES):
        problems.append(f"countMismatch templates {len(spec['templates'])}")

    order = spec["shinkansenOrder"]
    shinkansen = [e["stationKey"] for e in entries if e["source"] == "tokaido-sanyo-shinkansen"]
    if len(set(order)) != len(order) or set(order) != set(shinkansen):
        problems.append("order stations")
    regions = []
    for key in order:
        entry = entry_for(spec, key)
        if entry and (not regions or regions[-1] != entry["regionID"]):
            regions.append(entry["regionID"])
    if regions != REGIONS:
        problems.append("order regions")
    for a, b in zip(regions, regions[1:]):
        if not any({x["fromRegion"], x["toRegion"]} == {a, b} for x in spec["borders"]):
            problems.append(f"border {a}|{b}")

    zh_markers, ja_markers = set(spec["scriptMarkers"]["zhOnly"]), set(spec["scriptMarkers"]["jaOnly"])
    if not zh_markers or not ja_markers or zh_markers & ja_markers:
        problems.append("script markers")
    for entry in entries:
        if set(entry["jaName"]) & zh_markers:
            problems.append(f"script ja|{entry['stationKey']}")
        if set(spoken(entry, "zhHant")) & ja_markers:
            problems.append(f"script zh|{entry['stationKey']}")
    for language, markers in (("ja", zh_markers), ("zhHant", ja_markers)):
        texts = [t for form in spec["templates"] if form["language"] == language
                 for t in (form["body"], form.get("bodyWithTunnel"), form.get("doorSentence")) if t is not None]
        texts += [text_of(c["name"], language) for c in spec["corridors"]] + [text_of(a["name"], language) for a in spec["areas"]]
        texts += [tunnel_spoken(t)[language] for t in spec["tunnels"]]
        for text in texts:
            if set(text) & markers:
                problems.append(f"script {language}|{text}")

    for region in REGIONS:
        if sum(a["regionID"] == region for a in spec["areas"]) != 1:
            problems.append(f"border area {region}")
    tunnels = {t["id"]: t for t in spec["tunnels"]}
    corridors = {c["id"]: c for c in spec["corridors"]}
    for tunnel in spec["tunnels"]:
        if not is_kana_only(tunnel["jaSpoken"]) or any(is_kana(c) for c in tunnel["zhName"]) or not is_ascii(tunnel["enName"]):
            problems.append(f"border tunnel {tunnel['id']}")
        if tunnel.get("portalID") is not None and not any(
            b["portalID"] == tunnel["portalID"] and b.get("tunnelID") == tunnel["id"] for b in spec["borders"]
        ):
            problems.append(f"border tunnel {tunnel['id']}")
    for border in spec["borders"]:
        if border["corridorID"] not in corridors:
            problems.append(f"border {border['portalID']}")
        tunnel_id = border.get("tunnelID")
        if tunnel_id is not None and (tunnel_id not in tunnels or tunnels[tunnel_id].get("portalID") != border["portalID"]):
            problems.append(f"border {border['portalID']}")
    return problems


def check_render(spec) -> list:
    """Every entry in every language and kind, both door sides; every
    border both ways with the first stop beyond it."""
    problems = []
    lines = [c["name"] for c in spec["corridors"]]
    area = spec["areas"][0]["name"]
    tunnel = tunnel_spoken(spec["tunnels"][0])
    for entry in spec["entries"]:
        key = entry["stationKey"]
        for language in LANGUAGES:
            said = spoken(entry, language)
            for kind in KINDS:
                for door in ("left", "right", None):
                    for with_tunnel in ((False, True) if kind == "shinkansenThroughBorder" else (False,)):
                        text = render(spec, kind, key, language, door=door, transfers=lines, corridor=area,
                                      tunnel=tunnel if with_tunnel else None)
                        if text is None or said not in text:
                            problems.append(f"render {kind}|{language}|{key}")
                        elif language == "ja" and entry["jaRisk"] != "low" and entry["jaName"] in text:
                            problems.append(f"render kanji left {key}")
    order = spec["shinkansenOrder"]
    regions = [entry_for(spec, k)["regionID"] for k in order]
    for border in spec["borders"]:
        for entering in (border["fromRegion"], border["toRegion"]):
            leaving = border["toRegion"] if entering == border["fromRegion"] else border["fromRegion"]
            # The first stop in the region entered, coming from the one left.
            step = 1 if REGIONS.index(entering) > REGIONS.index(leaving) else -1
            walk = range(len(order)) if step == 1 else range(len(order) - 1, -1, -1)
            first = next((order[i] for i in walk if regions[i] == entering), None)
            for language in LANGUAGES:
                if first is None or through_border(spec, border["portalID"], entering, first, language) is None:
                    problems.append(f"render border {border['portalID']}|{entering}|{language}")
    return problems


# MARK: - The waves


def parse_nagoya_swift(text: str) -> list:
    rows = []
    body = text[: text.index("static let lines = [")]
    pattern = re.compile(
        r'\.init\(' + Q + r', ' + Q + r', ' + Q + r', ' + Q + r', ' + Q + r', \.(low|medium|high), hub: (?:nil|' + Q + r')(.*)$'
    )
    for line in body.splitlines():
        m = pattern.search(line)
        if not m:
            continue
        code, zh, ja, en, kana, risk, _hub, tail = m.groups()

        def labelled(label, tail=tail):
            found = re.search(label + r': ' + Q, tail)
            return found.group(1) if found else None

        rows.append({
            "code": code, "zh": zh, "ja": ja, "en": en, "kana": kana, "risk": risk,
            "hardReading": "hardReading: true" in tail,
            "zhAlt": labelled("zhAlt"), "enAlt": labelled("enAlt"), "note": labelled("note"),
        })
    return rows


def nagoya_keys(root: Path) -> tuple:
    """Decision 1476's voice keys, from the Swift, the rows checked against
    the JSON; and any disagreement between the two."""
    problems = []
    rows = parse_nagoya_swift(read(root, NAGOYA_SWIFT))
    stations = {s["code"]: s for s in load_json(root, NAGOYA_JSON)["stations"]}
    if len(rows) != len(stations):
        problems.append(f"nagoya rows swift {len(rows)} json {len(stations)}")
    for row in rows:
        s = stations.get(row["code"])
        derived = "high" if s and s.get("hardReading") else (
            "medium" if s and (s.get("note") or s.get("zhAlt") or s.get("enAlt")) else "low")
        if s is None or (s["zh"], s["ja"], s["en"], s["kana"], s.get("enAlt")) != (
            row["zh"], row["ja"], row["en"], row["kana"], row["enAlt"]
        ) or derived != row["risk"]:
            problems.append(f"nagoya swift/json {row['code']}")
    keys, order = {}, []
    for row in rows:
        if row["ja"] not in keys:
            order.append(row["ja"])
            keys[row["ja"]] = {"jaName": row["ja"], "zhKey": row["zh"], "enName": row["en"], "reading": row["kana"],
                               "risks": [], "codes": [], "enAlt": row["enAlt"]}
        keys[row["ja"]]["risks"].append(row["risk"])
        keys[row["ja"]]["codes"].append(row["code"])
    out = []
    for ja in order:
        key = keys[ja]
        key["risk"] = min(key.pop("risks"), key=RANK.get)
        out.append(key)
    return out, problems


def parse_tokyo_swift(text: str) -> list:
    body = text[: text.index("static let lines = [")]
    rows, line_id = [], None
    pattern = re.compile(r'\.init\(' + Q + r', ' + Q + r', ' + Q + r', \.(low|medium|high), ' + Q + r'(.*)$')
    for line in body.splitlines():
        m = re.search(r'id: "([^"]+)", wave:', line)
        if m:
            line_id = m.group(1)
        m = pattern.search(line)
        if m:
            code, ja, kana, risk, canonical, tail = m.groups()
            zh = re.search(r'zhKey: ' + Q, tail)
            en = re.search(r'enName: ' + Q, tail)
            rows.append({"line": line_id, "code": code, "ja": ja, "kana": kana, "risk": risk,
                         "zhKey": zh.group(1) if zh else None, "enName": en.group(1) if en else None})
    return rows


def tokyo_keys(root: Path) -> tuple:
    problems = []
    rows = parse_tokyo_swift(read(root, TOKYO_SWIFT))
    contract = {(s["line"], s["code"]): s["ja"] for s in load_json(root, TOKYO_JSON)["stations"]}
    readiness = load_json(root, TOKYO_READINESS)["voice"]
    if len(rows) != len(contract):
        problems.append(f"tokyo rows swift {len(rows)} json {len(contract)}")
    for row in rows:
        if contract.get((row["line"], row["code"])) != row["ja"]:
            problems.append(f"tokyo swift/json {row['line']}|{row['code']}")
        if readiness["readings"].get(row["ja"]) != row["kana"]:
            problems.append(f"tokyo reading {row['ja']}")
    keys, order = {}, []
    for row in rows:
        if row["ja"] not in keys:
            order.append(row["ja"])
            keys[row["ja"]] = {"key": row["ja"], "reading": row["kana"], "risk": row["risk"], "rows": [],
                               "zhKeys": set(), "enNames": set()}
        keys[row["ja"]]["rows"].append(f"{row['line']}|{row['code']}")
        if row["zhKey"]:
            keys[row["ja"]]["zhKeys"].add(row["zhKey"])
        if row["enName"]:
            keys[row["ja"]]["enNames"].add(row["enName"])
    out = [keys[ja] for ja in order]
    highs = {k["key"] for k in out if k["risk"] == "high"}
    if highs != set(readiness["high"]):
        problems.append("tokyo high keys differ from decision 1477's voice.high")
    return out, problems


def check_wiring(spec, root: Path = ROOT) -> list:
    problems = []
    by_key = {e["stationKey"]: e for e in spec["entries"]}

    nagoya, found = nagoya_keys(root)
    problems += found
    for key in nagoya:
        station_key = f"jp-nagoya:{key['jaName']}"
        entry = by_key.get(station_key)
        if entry is None:
            if key["risk"] != "low":
                problems.append(f"missingWaveEntry {station_key}")
            continue
        if key["risk"] != "low" and entry["source"] != "nagoya-wave1":
            problems.append(f"waveMismatch {station_key} source")
        if key["risk"] == "low" and entry["source"] == "nagoya-wave1":
            problems.append(f"extraWaveEntry {station_key}")
        for field, value in (("jaHiragana", key["reading"]), ("jaRisk", key["risk"]), ("zhName", key["zhKey"]), ("enName", key["enName"])):
            if entry[field] != value:
                problems.append(f"waveMismatch {station_key} {field}")
        if entry["source"] == "nagoya-wave1":
            if entry["sourceRows"] != key["codes"]:
                problems.append(f"waveMismatch {station_key} sourceRows")
            if entry["enDisplay"] != (key["enAlt"] or ascii_folded(key["enName"])):
                problems.append(f"waveMismatch {station_key} enDisplay")
    nagoya_names = {k["jaName"] for k in nagoya}
    for entry in spec["entries"]:
        if entry["source"] == "nagoya-wave1" and (entry["jaName"] not in nagoya_names or entry["regionID"] != "jp-nagoya"):
            problems.append(f"extraWaveEntry {entry['stationKey']}")

    tokyo, found = tokyo_keys(root)
    problems += found
    for key in tokyo:
        station_key = f"jp-tokyo:{key['key']}"
        entry = by_key.get(station_key)
        if entry is None:
            if key["risk"] != "low":
                problems.append(f"missingWaveEntry {station_key}")
            continue
        if key["risk"] != "low" and entry["source"] != "tokyo-wave12":
            problems.append(f"waveMismatch {station_key} source")
        if key["risk"] == "low" and entry["source"] == "tokyo-wave12":
            problems.append(f"extraWaveEntry {station_key}")
        if entry["jaHiragana"] != key["reading"]:
            problems.append(f"waveMismatch {station_key} jaHiragana")
        if entry["jaRisk"] != key["risk"]:
            problems.append(f"waveMismatch {station_key} jaRisk")
        if entry["source"] == "tokyo-wave12" and entry["sourceRows"] != key["rows"]:
            problems.append(f"waveMismatch {station_key} sourceRows")
        if any(zh != entry["zhName"] for zh in key["zhKeys"]):
            problems.append(f"waveMismatch {station_key} zhName")
        if any(en != entry["enName"] for en in key["enNames"]):
            problems.append(f"waveMismatch {station_key} enName")
    tokyo_names = {k["key"] for k in tokyo}
    for entry in spec["entries"]:
        if entry["source"] == "tokyo-wave12" and (entry["jaName"] not in tokyo_names or entry["regionID"] != "jp-tokyo"):
            problems.append(f"extraWaveEntry {entry['stationKey']}")

    out_of_scope = load_json(root, TOKYO_READINESS)["voice"].get("namedOutOfScope", {})
    for entry in spec["entries"]:
        if entry["source"] != "outside-wave":
            continue
        if (entry["regionID"] == "jp-nagoya" and entry["jaName"] in nagoya_names) or (
            entry["regionID"] == "jp-tokyo" and entry["jaName"] in tokyo_names
        ):
            problems.append(f"outsideWaveCollides {entry['stationKey']}")
        if entry["regionID"] == "jp-tokyo" and out_of_scope.get(entry["jaName"]) != entry["jaHiragana"]:
            problems.append(f"waveMismatch {entry['stationKey']} namedOutOfScope")
    return problems


def check_plateau(spec, root: Path = ROOT) -> list:
    problems = []
    by_key = {e["stationKey"]: e for e in spec["entries"]}
    for station in load_json(root, NAGOYA_JSON)["plateau_stations"]:
        if station["region"] not in REGIONS:
            continue
        key = f"{station['region']}:{station['nameJA']}"
        entry = by_key.get(key)
        if entry is None or (entry["zhName"], entry["enName"]) != (station["nameZH"], station["nameEN"]):
            problems.append(f"plateauMismatch {key}")
    return problems


def check_packs(spec, root: Path = ROOT) -> list:
    """The Shinkansen stations the game's map packs already name."""
    problems = []
    shinkansen = {e["zhName"]: e for e in spec["entries"] if e["source"] == "tokaido-sanyo-shinkansen"}
    for pack, path in PACKS.items():
        systems = load_json(root, path).get("systems", {})
        for system in PACK_SYSTEMS:
            for zh, names in systems.get(system, {}).items():
                entry = shinkansen.get(zh)
                if entry is None or (entry["jaName"], entry["enName"]) != (names["ja"], names["en"]):
                    problems.append(f"packMismatch {pack}|{system}|{zh}")
    return problems


def region_raw_values(root: Path) -> dict:
    text = read(root, PORTALS_SWIFT)
    block = text[text.index("public enum RegionID"):]
    block = block[: block.index("\n}")]
    values = {}
    for name, raw in re.findall(r'^\s*case (\w+)(?: = "([^"]+)")?\s*$', block, re.M):
        values[name] = raw or name
    return values


def parse_portals(root: Path) -> dict:
    text = read(root, PORTALS_SWIFT)
    regions = region_raw_values(root)
    portals = {}
    pattern = re.compile(
        r'portal\("([^"]+)", \.(\w+), \.(\w+), [^\[]*?\[([^\]]*)\], tunnel: (nil|"[^"]+"), kmh: \d+\)', re.S
    )
    for pid, a, b, systems, tunnel in pattern.findall(text):
        portals[pid] = {
            "fromRegion": regions.get(a, a), "toRegion": regions.get(b, b),
            "systemIDs": re.findall(r'"([^"]+)"', systems), "tunnelSectionID": None if tunnel == "nil" else tunnel.strip('"'),
        }
    return portals


def check_portals(spec, root: Path = ROOT) -> list:
    problems = []
    portals = parse_portals(root)
    corridors = {c["id"]: c for c in spec["corridors"]}
    for border in spec["borders"]:
        portal = portals.get(border["portalID"])
        if portal is None:
            problems.append(f"border {border['portalID']} not in BorderPortalCatalog")
            continue
        if (portal["fromRegion"], portal["toRegion"], portal["tunnelSectionID"]) != (
            border["fromRegion"], border["toRegion"], border.get("tunnelID")
        ):
            problems.append(f"border {border['portalID']}")
        corridor = corridors.get(border["corridorID"])
        if corridor is None or corridor["systemID"] not in portal["systemIDs"]:
            problems.append(f"border {border['portalID']} system")
    return problems


def announcer_tables(root: Path) -> dict:
    """`CabAnnouncerPronunciation`'s three tables, Kansai's rows merged in
    as its `withKansai` does."""
    text = read(root, ANNOUNCER_SWIFT)

    def block(start, end):
        i = text.index(start)
        return text[i: text.index(end, i)]

    pairs = re.compile(Q + r': ' + Q)
    zh = dict(pairs.findall(block("private static let traditionalChineseOverrides", "\n    ]")))
    kansai = re.findall(r'\(' + r', '.join([Q] * 5) + r'\)', block("private static let kansai:", "\n    ]"))
    ja = dict(pairs.findall(block("private static let japaneseOverrides", "], japanese: true)")))
    en = dict(pairs.findall(block("private static let englishOverrides", "], japanese: false)")))
    for table, japanese in ((ja, True), (en, False)):
        for row in kansai:
            said = row[3] if japanese else row[4]
            for key in row[:3]:
                if key != said:
                    table[key] = said
    return {"ja": ja, "zhHant": zh, "en": en}


def check_announcer(spec, root: Path = ROOT) -> list:
    problems = []
    tables = announcer_tables(root)
    for entry in spec["entries"]:
        for name in (entry["jaName"], entry["zhName"]):
            said = tables["ja"].get(name, name)
            if said not in (name, entry["jaName"], entry["jaHiragana"]):
                problems.append(f"announcerConflict ja|{entry['stationKey']}")
        said = tables["zhHant"].get(entry["zhName"], entry["zhName"])
        if said not in (entry["zhName"], entry.get("zhOverride")):
            problems.append(f"announcerConflict zh|{entry['stationKey']}")
        said = tables["en"].get(entry["enName"], entry["enName"])
        if said not in (entry["enName"], entry["enDisplay"]):
            problems.append(f"announcerConflict en|{entry['stationKey']}")
    return problems


# MARK: - The Swift


def skip_space(s, i):
    while i < len(s) and s[i] in " \t\n\r":
        i += 1
    return i


def parse_value(s, i):
    i = skip_space(s, i)
    if s[i] == '"':
        j, out = i + 1, []
        while s[j] != '"':
            if s[j] == "\\":
                out.append(s[j + 1])
                j += 2
            else:
                out.append(s[j])
                j += 1
        return "".join(out), j + 1
    if s.startswith("nil", i):
        return None, i + 3
    if s.startswith(".init(", i):
        args, i = parse_args(s, i + 6)
        return {"init": args}, i
    if s[i] == ".":
        m = re.match(r"\.(\w+)", s[i:])
        return ("enum", m.group(1)), i + m.end()
    if s[i] == "[":
        items, i = [], i + 1
        while True:
            i = skip_space(s, i)
            if s[i] == "]":
                return items, i + 1
            value, i = parse_value(s, i)
            items.append(value)
            i = skip_space(s, i)
            if s[i] == ",":
                i += 1
    m = re.match(r"-?\d+", s[i:])
    if m:
        return int(m.group(0)), i + m.end()
    raise ValueError(f"cannot parse Swift value at {s[i:i + 40]!r}")


def parse_args(s, i):
    """`s[i]` is just after `(`: the arguments as (label, value) pairs."""
    args = []
    while True:
        i = skip_space(s, i)
        if s[i] == ")":
            return args, i + 1
        label = None
        m = re.match(r"(\w+):\s", s[i:])
        if m:
            label, i = m.group(1), i + m.end()
        value, i = parse_value(s, i)
        args.append((label, value))
        i = skip_space(s, i)
        if s[i] == ",":
            i += 1


def swift_table(text: str, name: str) -> list:
    start = text.index(f"static let {name}:")
    start = text.index("= [", start) + 3
    end = text.index("\n    ]", start)
    body, rows, i = text[start:end], [], 0
    while True:
        i = body.find(".init(", i)
        if i < 0:
            return rows
        args, i = parse_args(body, i + 6)
        rows.append(args)


def positional(args):
    return [v for label, v in args if label is None]


def labelled(args):
    return {label: v for label, v in args if label is not None}


def enum_raw_values(text: str, enum: str) -> dict:
    block = text[text.index(f"enum {enum}"):]
    block = block[: block.index("\n}")]
    return {name: raw or name for name, raw in re.findall(r'^\s*case (\w+)(?: = "([^"]+)")?\s*$', block, re.M)}


def localized(value) -> dict:
    return labelled(value["init"])


def swift_spec(root: Path = ROOT, text: str | None = None) -> dict:
    """The Swift's tables as the JSON's shape."""
    text = read(root, SWIFT_SPEC) if text is None else text
    regions = region_raw_values(root)
    sources = enum_raw_values(text, "JapanCorridorEntrySource")
    entries = []
    for args in swift_table(text, "standardEntries"):
        pos, lab = positional(args), labelled(args)
        region = regions[pos[0][1]]
        entries.append({
            "stationKey": f"{region}:{lab['ja']}", "regionID": region, "source": sources[pos[1][1]],
            "zhName": lab["zh"], "jaName": lab["ja"], "enName": lab["en"], "jaHiragana": lab["kana"], "jaRisk": pos[2][1],
            "zhOverride": lab.get("zhOverride"), "enDisplay": lab.get("enDisplay") or lab["en"],
            "riskReason": lab["reason"], "sourceRows": lab.get("rows", []),
        })
    languages = []
    for args in swift_table(text, "standardLanguages"):
        lab = labelled(args)
        lab["language"] = lab["language"][1]
        languages.append(lab)
    templates = []
    for args in swift_table(text, "standardTemplates"):
        pos, lab = positional(args), labelled(args)
        templates.append({"kind": pos[0][1], "language": pos[1][1], "body": lab["body"],
                          "bodyWithTunnel": lab.get("bodyWithTunnel"), "doorSentence": lab["doorSentence"]})
    corridors = []
    for args in swift_table(text, "standardCorridors"):
        lab = labelled(args)
        corridors.append({"id": lab["id"], "systemID": lab["systemID"], "name": localized(lab["name"])})
    areas = []
    for args in swift_table(text, "standardAreas"):
        lab = labelled(args)
        areas.append({"regionID": regions[lab["regionID"][1]], "name": localized(lab["name"])})
    tunnels = [labelled(args) for args in swift_table(text, "standardTunnels")]
    borders = []
    for args in swift_table(text, "standardBorders"):
        lab = labelled(args)
        lab["fromRegion"], lab["toRegion"] = regions[lab["fromRegion"][1]], regions[lab["toRegion"][1]]
        borders.append(lab)

    markers = re.search(r"static let standardScriptMarkers = JapanCorridorScriptMarkers\(\s*zhOnly: " + Q + r",\s*jaOnly: " + Q, text)

    def constant(name):
        return re.search(rf"static let {name}(?:: [^=]+)? = (.+)$", text, re.M).group(1).strip()

    def counts(name, raw):
        return {raw.get(k, k): int(v) for k, v in re.findall(r"\.(\w+): (\d+)", constant(name))}

    return {
        "entries": entries, "languages": languages, "templates": templates, "corridors": corridors,
        "areas": areas, "tunnels": tunnels, "borders": borders,
        "scriptMarkers": {"zhOnly": markers.group(1), "jaOnly": markers.group(2)} if markers else None,
        "expected": {
            "entries": int(constant("expectedEntries")),
            "bySource": counts("expectedBySource", sources),
            "byRisk": counts("expectedByRisk", {}),
            "zhOverrides": int(constant("expectedZhOverrides")),
        },
        "regions": [regions[r] for r in re.findall(r"\.(\w+)", constant("regions"))],
        "placeholders": re.findall(Q, constant("placeholders")),
    }


def check_swift_sync(spec, root: Path = ROOT, text: str | None = None) -> list:
    problems = []
    swift = swift_spec(root, text)
    json_entries = {e["stationKey"]: e for e in spec["entries"]}
    swift_entries = {e["stationKey"]: e for e in swift["entries"]}
    if [e["stationKey"] for e in spec["entries"]] != [e["stationKey"] for e in swift["entries"]]:
        problems.append("swift entries order")
    for key in sorted(set(json_entries) | set(swift_entries)):
        a, b = json_entries.get(key), swift_entries.get(key)
        if a is None or b is None:
            problems.append(f"swift entry {key} only in {'swift' if a is None else 'json'}")
            continue
        for field in b:
            if a.get(field) != b[field]:
                problems.append(f"swift entry {key} {field}")
    for name in ("languages", "templates", "corridors", "areas", "tunnels", "borders", "scriptMarkers", "expected"):
        if spec[name] != swift[name]:
            problems.append(f"swift {name}")
    if swift["regions"] != REGIONS:
        problems.append("swift regions")
    if swift["placeholders"] != PLACEHOLDERS:
        problems.append("swift placeholders")
    if [e["stationKey"] for e in spec["entries"] if e["source"] == "tokaido-sanyo-shinkansen"] != spec["shinkansenOrder"]:
        problems.append("swift shinkansenOrder")
    return problems


# MARK: - Entry points


def all_problems(spec, root: Path = ROOT) -> list:
    return (check_internal(spec) + check_render(spec) + check_wiring(spec, root) + check_plateau(spec, root)
            + check_packs(spec, root) + check_portals(spec, root) + check_announcer(spec, root) + check_swift_sync(spec, root))


def summary(spec) -> str:
    entries = spec["entries"]
    lines = [f"{len(entries)} entries, decision {spec['decision']}"]
    for region in REGIONS:
        rows = [e for e in entries if e["regionID"] == region]
        risks = ", ".join(f"{r} {sum(e['jaRisk'] == r for e in rows)}" for r in RISKS)
        lines.append(f"  {region}: {len(rows)} ({risks})")
    for source in SOURCES:
        lines.append(f"  source {source}: {sum(e['source'] == source for e in entries)}")
    overrides = [f"{e['zhName']}→{e['zhOverride']}" for e in entries if e.get("zhOverride")]
    lines.append("  zhOverride: " + "、".join(overrides))
    lines.append(f"  templates {len(spec['templates'])}, tunnels {len(spec['tunnels'])}, borders {len(spec['borders'])}")
    return "\n".join(lines)


def audit_wiring(spec, root: Path = ROOT) -> str:
    by_key = {e["stationKey"]: e for e in spec["entries"]}
    out = []
    nagoya, _ = nagoya_keys(root)
    tokyo, _ = tokyo_keys(root)
    for wave, region, keys, name in (("Nagoya Wave 1 (1476)", "jp-nagoya", nagoya, "jaName"), ("Tokyo Wave 1+2 (1478)", "jp-tokyo", tokyo, "key")):
        at_risk = [k for k in keys if k["risk"] != "low"]
        covered = [k for k in at_risk if f"{region}:{k[name]}" in by_key]
        out.append(f"{wave}: {len(keys)} voice keys, {len(at_risk)} medium/high, {len(covered)} in the table")
        for k in at_risk:
            entry = by_key.get(f"{region}:{k[name]}")
            reading = k.get("reading")
            mark = "ok" if entry and entry["jaHiragana"] == reading and entry["jaRisk"] == k["risk"] else "MISSING/DIFFERS"
            out.append(f"  {k[name]} {reading} {k['risk']} {mark}")
    return "\n".join(out)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true", help="run every check; exit 1 on a problem")
    parser.add_argument("--summary", action="store_true", help="counts by region, source and risk")
    parser.add_argument("--audit-wiring", action="store_true", help="each wave key at risk and its entry")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args(argv)
    spec = load_spec(args.root)
    if args.summary:
        print(summary(spec))
    if args.audit_wiring:
        print(audit_wiring(spec, args.root))
    if args.check or not (args.summary or args.audit_wiring):
        problems = all_problems(spec, args.root)
        for problem in problems:
            print(problem)
        if problems:
            print(f"{len(problems)} problem(s)", file=sys.stderr)
            return 1
        print(f"OK: {len(spec['entries'])} entries, {len(spec['templates'])} templates, every check passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
