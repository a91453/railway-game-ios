#!/usr/bin/env python3
"""Check the Kansai Wave 3 plan against itself and the shipped data (decision 1369).

    python3 -I tools/kansai-map/kansai_wave3_contracts.py [--ledger]
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PACK = ROOT / "RailwayGameApp/Resources/MapPacks/kansai"
SWIFT = ROOT / "Sources/GamePresentation/RealLineSharedCorridor.swift"


def sequence(prefix, first, last):
    return [f"{prefix}{n:02}" for n in range(first, last + 1)]


# Code ranges check order even on lines for which the game has no stations yet.
# Each tuple gives wave, new station bodies charged to that line, and stop codes.
SCOPE = {
    "hankyu:HK": ("base", 0, ["HK-01", "HK-03"] + sequence("HK-", 61, 86)),
    "osakametro:M": ("base", 0, sequence("M", 11, 30)),
    "kitaosaka:NB": ("3A", 5, sequence("M", 6, 11)),
    "hankyu:HKKB": ("3A", 14, ["HK-01K", "HK-02", "HK-03K"] + sequence("HK-", 4, 16)),
    "hankyu:HKTB": ("3A", 16, ["HK-01T", "HK-02T", "HK-03T"] + sequence("HK-", 41, 56)),
    "osakametro:T": ("3A", 24, sequence("T", 11, 36)),
    "osakametro:C": ("3B", 14, sequence("C", 9, 23)),
    "jrwest:H": ("3B", 23, sequence("JR-H", 18, 41)),
    "jrwest:HZ": ("3B", 7, ["JR-H41Z"] + sequence("JR-H", 42, 49)),
    "jrwest:G": ("3B", 20, sequence("JR-G", 47, 69)),
    "osakametro:Y": ("3C", 8, sequence("Y", 11, 21)),
}


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key {key}")
        result[key] = value
    return result


def load_contract(path=HERE / "kansai_wave3_spec.json"):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)


def rows(contract):
    for line in contract["lines"]:
        for stop in line["stations"]:
            yield line["id"], stop


def differences(label, expected, actual):
    return [f"{label} {k}: expected {expected.get(k)!r}, found {actual.get(k)!r}"
            for k in sorted(expected.keys() | actual.keys())
            if k not in expected or k not in actual or expected[k] != actual[k]]


def check_stations(contract):
    problems = []
    if (contract["version"], contract["decision"]) != (1, 1369):
        problems.append("unexpected version or decision")
    if Counter(line["id"] for line in contract["lines"]) != Counter(SCOPE.keys()):
        return problems + ["missing, duplicate or unknown line"]
    for line in contract["lines"]:
        lid = line["id"]
        wave, new, codes = SCOPE[lid]
        stops = line["stations"]
        if line["wave"] != wave or not line["zh"].strip():
            problems.append(f"{lid}: expected wave {wave} and a line name")
        if [s.get("code") for s in stops] != codes:
            problems.append(f"{lid}: wrong code sequence")
        if sum(s.get("status") == "new" for s in stops) != new:
            problems.append(f"{lid}: expected {new} new stations")
        for field in ("code", "stationKey"):
            for value, count in Counter(s.get(field) for s in stops).items():
                if count > 1:
                    problems.append(f"{lid}: duplicate {field} {value}")
    for lid, s in rows(contract):
        where = f"{lid} {s.get('code')}"
        for field in ("stationKey", "canonicalKey", "ja", "en", "kana", "writtenText_ja"):
            text = s.get(field)
            if not isinstance(text, str) or not text or text.strip() != text or not text.isprintable():
                problems.append(f"{where}: invalid {field}")
        if not isinstance(s.get("en"), str) or not re.fullmatch(r"[A-Za-z0-9 .'-]+", s["en"]):
            problems.append(f"{where}: invalid English name")
        if not isinstance(s.get("kana"), str) or not re.fullmatch(r"[ぁ-ゖ]+(?:ー[ぁ-ゖ]+)*", s["kana"]):
            problems.append(f"{where}: kana must be hiragana")
        risk = s.get("risk")
        if risk not in ("低", "中", "高"):
            problems.append(f"{where}: unknown risk")
        # Cosmosquare keeps the phonetic script despite its low risk.
        field = "ja" if risk == "低" and s.get("code") != "C10" else "kana"
        if s.get("writtenText_ja") != s.get(field):
            problems.append(f"{where}: writtenText_ja must match {field}")
        if "lat" not in s or "lon" not in s:
            problems.append(f"{where}: missing coordinates")
            continue
        lat, lon = s["lat"], s["lon"]
        if lid == "osakametro:Y":
            if (lat, lon) != (None, None):
                problems.append(f"{where}: coordinates pending survey")
        elif not (isinstance(lat, float) and 34.5 <= lat <= 35.1
                  and isinstance(lon, float) and 135.1 <= lon <= 135.9):
            problems.append(f"{where}: coordinates outside Kansai study area")
    return problems


def check_shared(contract):
    problems = []
    groups = defaultdict(list)
    existing = set()
    anchor_names = {}
    for ref, (zh, ja, en) in contract["game"]["anchors"].items():
        key = ref.split(":")[0] + "|" + zh
        groups[key].append(ref)
        existing.add(key)
        anchor_names[key] = (ja, en)
    for lid, s in rows(contract):
        if SCOPE[lid][0] == "base":
            existing.add(s["canonicalKey"])
    labels = {}
    for lid, s in rows(contract):
        name, key = s["stationKey"], s["canonicalKey"]
        ref = lid + "|" + s["code"]
        system = "osakametro" if ref == "kitaosaka:NB|M11" else lid.split(":")[0]
        if key != system + "|" + name:
            problems.append(f"{ref}: invalid canonicalKey {key} for {name}")
        groups[key].append(ref)
        # Count T23 against C18 even though T is scheduled first.
        status = "existing" if key in existing else "shared" if s["code"] in ("T23", "HK-02T") else "new"
        if s.get("status") != status:
            problems.append(f"{ref}: expected status {status}")
        label = tuple(s[f] for f in ("ja", "en", "kana", "risk", "writtenText_ja"))
        if key in anchor_names and label[:2] != anchor_names[key]:
            problems.append(f"{ref}: names differ from existing anchor {key}")
        if labels.setdefault(name, label) != label:
            problems.append(f"{ref}: inconsistent names or readings for {name}")
    keys = {s["canonicalKey"] for _, s in rows(contract)}
    shared = {k: sorted(groups[k]) for k in keys if len(groups[k]) > 1}
    recorded = {k: sorted(v) for k, v in contract["shared"].items()}
    problems += differences("shared", recorded, shared)
    if len(keys) != 183 or len(keys - existing) != 131:
        problems.append("expected 183 canonical keys including 131 new stations")
    # Identify each boundary independently by stop codes. A name edit must
    # never turn the separate rule into a comparison of a station to itself.
    by_code = {s["code"]: s["canonicalKey"] for _, s in rows(contract)}
    pairs = [
        [by_code[c] for c in ("HK-01", "JR-G47", "M16", "T20", "Y11", "JR-H44")] + ["hanshin|大阪梅田"],
        [by_code["HK-02"], by_code["M15"]],
        [by_code["HK-56"], by_code["JR-G56"]],
        [by_code["HK-06"], by_code["JR-G50"]],
        [by_code["HK-61"], by_code["M14"]],
        [by_code["Y15"], "hanshin|大阪難波"],
        [by_code["Y15"], "kintetsu|大阪難波"],
        [by_code["JR-G49"], "hanshin|尼崎"],
    ]
    if sorted(map(sorted, pairs)) != sorted(map(sorted, contract["separate"])):
        problems.append("separate rules differ from the station boundaries")
    for group in pairs:
        if len(set(group)) != len(group) or not set(group) <= groups.keys():
            problems.append(f"invalid separate stations {group}")
    return problems


def check_pronunciation(contract):
    problems = []
    names = {s["stationKey"] for _, s in rows(contract)}
    high = {s["stationKey"] for _, s in rows(contract) if s["risk"] == "高"}
    audio = contract["game"]["audioKeys"]
    wave2 = contract["pronunciation"]["wave2"]
    pending = contract["pronunciation"]["pending"]
    if Counter(audio + list(wave2) + pending) != Counter(names):
        problems.append("audioKeys, wave2 and pending must partition the station names")
    if (len(audio), len(wave2), len(pending)) != (59, 0, 121):
        problems.append("expected 59 recorded, 0 Wave 2 and 121 pending names")
    for name, lid in wave2.items():
        if (name, lid) == ("天滿橋", "keihan:KH"):
            continue
        if not any(ref.split("|")[0] == lid and a[0] == name
                   for ref, a in contract["game"]["anchors"].items()):
            problems.append(f"unknown Wave 2 assignment {lid} {name}")
    if (len(high), len(high.intersection(pending))) != (78, 70):
        problems.append("expected 78 high-risk names, 70 pending")
    return problems


def check_levels(contract):
    problems = []
    current = contract["game"]["trackLevels"]
    planned = contract["trackLevels"]
    excluded = contract["undeclared"]
    stops = {lid + "|" + s["stationKey"] for lid, s in rows(contract)}
    stops.update(ref.split("|")[0] + "|" + a[0] for ref, a in contract["game"]["anchors"].items())
    if len(excluded) != 9 or len(set(excluded)) != 9:
        problems.append("expected 9 undeclared stops")
    if planned.keys() & current.keys():
        problems.append("planned levels overlap current declarations")
    for key in excluded:
        if key not in stops or key in planned or key in current:
            problems.append(f"{key} must remain undeclared")
    # Check whole interchanges, including the older lines whose levels must be added.
    required = {
        "大阪梅田": "HKKB HKTB", "東梅田": "T", "西梅田": "Y", "北新地": "HZ",
        "難波": "Y", "京橋": "H HZ", "本町": "M Y C", "天王寺": "T",
        "谷町四丁目": "T C", "尼崎": "A HZ G", "大阪": "G", "森之宮": "C O",
        "弁天町": "O C", "天滿橋": "T",
    }
    systems = {lid.split(":")[1]: lid for lid in [*SCOPE, "jrwest:A", "jrwest:O"]}
    expected = {}
    for name, networks in required.items():
        for network in networks.split():
            key = systems[network] + "|" + name
            if key not in stops:
                problems.append(f"{key}: missing station for track level")
            if network in ("HKKB", "HKTB", "O") or name in ("大阪", "弁天町"):
                level = "elevated"
            elif name in ("京橋", "尼崎"):
                level = "ground"
            else:
                level = "underground"
            upper = (name == "本町" and network != "C") or key in ("osakametro:T|谷町四丁目", "osakametro:C|弁天町")
            expected[key] = [level, -1 if name == "天王寺" else int(upper)]
    problems += differences("planned track level", expected, planned)
    for key, (_, tier) in {**current, **planned}.items():
        if type(tier) is not int:
            problems.append(f"{key}: tier must be an integer")
    return problems


def declared_levels(swift):
    """Read only RealTrackLevel.declared. Reject unknown expressions and duplicate keys."""
    source = re.sub(r"//[^\n]*", "", swift)
    blocks = re.findall(
        r"static\s+let\s+declared\s*:\s*\[String:\s*\(level:\s*RealTrackLevel,\s*tier:\s*Int\)\]"
        r"\s*=\s*\[([^\]]*)\]", source)
    if len(blocks) != 1:
        raise ValueError("cannot locate RealTrackLevel.declared")
    levels = {}
    for row in blocks[0].splitlines():
        if not row.strip():
            continue
        match = re.fullmatch(r'\s*"([^"]+)":\s*\(\.(ground|underground|elevated),\s*(-?\d+)\),?\s*', row)
        if not match or match[1] in levels:
            raise ValueError(f"invalid or duplicate RealTrackLevel.declared row: {row.strip()}")
        levels[match[1]] = [match[2], int(match[3])]
    return levels


def load_game():
    return {
        "lines": load_contract(HERE / "kansai_lines.json")["lines"],
        "index": load_contract(PACK / "cab_stations_index.json"),
        "audio": (PACK / "cab_stations.bin").read_bytes(),
        "trackLevels": declared_levels(SWIFT.read_text(encoding="utf-8")),
    }


def check_lines_in_game(contract, game):
    problems = []
    baseline = contract["game"]
    sections = {}
    anchors = {}
    names = {s["stationKey"] for _, s in rows(contract)} | {"大阪難波"}
    for line in game["lines"]:
        for section in line["sections"]:
            lid = section["system"] + ":" + section["lineID"]
            if lid in sections:
                problems.append(f"kansai_lines.json: duplicate {lid}")
            stations = section["stations"]
            sections[lid] = stations
            if lid in SCOPE:
                continue
            for code, _, ja, zh, en in stations:
                if zh in names:
                    ref = lid + "|" + code
                    if ref in anchors:
                        problems.append(f"kansai_lines.json: duplicate {ref}")
                    anchors[ref] = [zh, ja, en]
    problems += differences("kansai_lines.json", baseline["lines"], {k: len(v) for k, v in sections.items()})
    problems += differences("kansai_lines.json anchor", baseline["anchors"], anchors)
    for line in contract["lines"]:
        lid = line["id"]
        if lid not in sections:
            continue
        actual = [[code, ja, zh, en] for code, _, ja, zh, en in sections[lid]]
        expected = [[s["code"], s["ja"], s["stationKey"], s["en"]] for s in line["stations"]]
        if actual != expected:
            problems.append(f"kansai_lines.json {lid}: station order, codes or names differ")
    return problems


def check_cab_audio(contract, game):
    problems = []
    index, data = game["index"], game["audio"]
    baseline = contract["game"]
    if index["region"] != "kansai" or index["storage"] != "packedBinary":
        problems.append("wrong cab audio pack")
    if len(data) != index["totalBytes"] or hashlib.sha256(data).hexdigest() != baseline["audioSHA256"]:
        problems.append("cab_stations.bin size or SHA256 changed")
    entries = index["entries"]
    counts = Counter(e["language"] for e in entries)
    if len({e["file"] for e in entries}) != len(entries):
        problems.append("duplicate cab audio filename")
    if len(entries) != index["fileCount"] or counts != index["countsByLanguage"] or counts != baseline["countsByLanguage"]:
        problems.append("cab audio file or language counts differ")
    names = {s["stationKey"]: s for _, s in rows(contract)}
    seen = set()
    end = 0
    for e in sorted(entries, key=lambda item: item["offset"]):
        key, lang = e["stationKey"], e["language"]
        if (key, lang) in seen:
            problems.append(f"duplicate cab audio {key} {lang}")
        seen.add((key, lang))
        offset, length = e["offset"], e["length"]
        if offset != end or length <= 0 or length != e["sizeBytes"]:
            problems.append(f"invalid cab audio range {key} {lang}")
        end = offset + length
        if hashlib.sha256(data[offset:end]).hexdigest() != e["sha256"]:
            problems.append(f"cab audio SHA256 mismatch {key} {lang}")
        if key in names:
            s = names[key]
            # The existing recordings use display labels, not the proposed kana scripts.
            field = {"ja-JP": "ja", "en-US": "en"}.get(lang)
            if e["writtenText"].lower() != (s.get(field) or "").lower() or not {key, s["ja"], s["en"]}.issubset(set(e["aliases"])):
                problems.append(f"cab audio script or aliases differ {key} {lang}")
    if end != len(data):
        problems.append("cab audio index does not span the binary")
    for lang in ("ja-JP", "en-US"):
        actual = {key for key in names if (key, lang) in seen}
        for key in sorted(actual.symmetric_difference(baseline["audioKeys"])):
            problems.append(f"cab audio coverage changed {key} {lang}")
    return problems


def check_everything(contract=None, game=None):
    contract = load_contract() if contract is None else contract
    problems = check_stations(contract)
    if problems:
        return problems
    problems += check_shared(contract)
    problems += check_pronunciation(contract)
    problems += check_levels(contract)
    if problems:
        return problems
    game = load_game() if game is None else game
    problems += check_lines_in_game(contract, game)
    problems += check_cab_audio(contract, game)
    problems += differences("RealTrackLevel.declared", contract["game"]["trackLevels"], game["trackLevels"])
    return problems


def ledger(contract):
    table = ["| 分波 | 線 | 區間 | 列 | 既有 | 波內共用 | 新站 |", "|---|---|---|---:|---:|---:|---:|"]
    totals = Counter()
    waves = Counter()
    for line in contract["lines"]:
        stops = line["stations"]
        counts = Counter(s["status"] for s in stops)
        totals.update(counts)
        waves[line["wave"]] += counts["new"]
        table.append(f"| {line['wave']} | {line['zh']} `{line['id']}` | "
                     f"{stops[0]['stationKey']}–{stops[-1]['stationKey']} | {len(stops)} | "
                     f"{counts['existing']} | {counts['shared']} | {counts['new']} |")
    table.append(f"| 合計 | | | {sum(totals.values())} | {totals['existing']} | {totals['shared']} | {totals['new']} |")
    game = contract["game"]
    speech = contract["pronunciation"]
    high = {s["stationKey"] for _, s in rows(contract) if s["risk"] == "高"}
    table += [
        "",
        "- 新站歸帳 " + "、".join(f"{w} {waves[w]} 座" for w in ("3A", "3B", "3C")),
        f"- 層級已宣告 {len(game['trackLevels'])} 條，規劃新增 {len(contract['trackLevels'])} 條",
        f"- 日英語音各有 {len(game['audioKeys'])} 個合約站名，Wave 2 分工 {'、'.join(speech['wave2'])}",
        f"- 高風險 {len(high)} 個，其中待錄 {len(high.intersection(speech['pending']))} 個",
        f"- Wave 3 待錄 {len(speech['pending'])} 個站名（日、英各一份）",
        "、".join(speech["pending"]),
    ]
    return "\n".join(table)


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ledger", action="store_true", help="print the reconciled Markdown ledger")
    args = parser.parse_args(arguments)
    try:
        contract = load_contract()
        problems = check_everything(contract)
    except (ValueError, KeyError, TypeError, AttributeError, OSError) as exc:
        problems = [f"invalid contract or game data: {exc}"]
    if problems:
        for problem in problems:
            print(problem, file=sys.stderr)
        return 1
    if args.ledger:
        print(ledger(contract))
    else:
        counts = Counter(s["status"] for _, s in rows(contract))
        print(f"{len(contract['lines'])} lines, {sum(counts.values())} rows, {counts['new']} new stations: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
