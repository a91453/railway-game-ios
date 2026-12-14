#!/usr/bin/env python3
"""Audit the Tokaido–Sanyo Shinkansen departure board contract (decision 1490).

    python3 -I tools/japan-corridor/departure_board_audit.py --check
    python3 -I tools/japan-corridor/departure_board_audit.py --selftest

Reads `Sources/GamePresentation/ShinkansenDepartureBoardSpec.swift` and
`ShinkansenDepartureBoardEngine.swift` (and, read only, GameCore's
`MultiRegionContracts.swift` for the portals of decision 1245) and checks:

- the corridor has 35 stations, Tokyo to Hakata, ids unique, operating
  kilometres strictly increasing;
- the regions run Tokyo, Nagoya, Kansai, Sanyo, Kyushu in one block each,
  Shin-Kobe is Kansai's and Shin-Iwakuni Kyushu's (`fukuoka`);
- every change of region has its portal mark, between the two stations,
  and the portal joins those two regions in GameCore;
- every three-language name keeps to its language: Japanese has no
  Traditional-only forms and no Latin letters, Traditional Chinese has no
  kana and no Japanese-only forms, English is printable ASCII;
- the down-odd, up-even rule is in the engine, and each class's number
  ranges and car counts are the contract's, with no overlap within a class.

`--selftest` breaks a copy of the sources in each of those ways and checks
the audit catches every one. Standard library only, offline; exits 1 on a
problem.
"""
import argparse
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources" / "GamePresentation" / "ShinkansenDepartureBoardSpec.swift"
ENGINE = ROOT / "Sources" / "GamePresentation" / "ShinkansenDepartureBoardEngine.swift"
CONTRACTS = ROOT / "Sources" / "GameCore" / "World" / "MultiRegionContracts.swift"

REGION_ORDER = ["jpTokyo", "jpNagoya", "jpKansai", "jpSanyo", "fukuoka"]
REGION_RAW = {"jpTokyo": "jp-tokyo", "jpNagoya": "jp-nagoya", "jpKansai": "jp-kansai",
              "jpSanyo": "jp-sanyo", "fukuoka": "fukuoka"}
FIXED_REGIONS = {"shin-kobe": "jpKansai", "shin-iwakuni": "fukuoka", "atami": "jpTokyo",
                 "mishima": "jpNagoya", "maibara": "jpKansai", "nishi-akashi": "jpSanyo"}
PORTALS = ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
# class -> {(first, last) of each number range: cars}
CONTRACT_NUMBERS = {
    "nozomi": {(1, 59): 16, (100, 199): 16, (60, 99): 16, (200, 259): 16},
    "hikari": {(500, 579): 16, (580, 599): 16},
    "kodama": {(700, 799): 16, (830, 879): 8},
    "mizuho": {(600, 619): 8},
    "sakura": {(540, 579): 8},
}
JAPANESE_ONLY = set("浜横静豊戸姫広国徳関児発遅両号狭駅")
TRADITIONAL_ONLY = set("濱橫靜豐戶姬廣國德關兒發誤輛號狹準")

NODE = re.compile(r'node\("([a-z-]+)", ja: "([^"]*)", zhHant: "([^"]*)", en: "([^"]*)", \.(\w+), ([\d_]+)\)')
TRIPLE = re.compile(r'ShinkansenTrilingualName\(ja: "([^"]*)", zhHant: "([^"]*)", en: "([^"]*)"\)')
MARK = re.compile(r'ShinkansenPortalMark\(portalID: "([\w-]+)", eastNodeID: "([\w-]+)", westNodeID: "([\w-]+)",\s*'
                  r'operatingMetres: ([\d_]+)\)')
TEMPLATE = re.compile(r'serviceClass: \.(\w+),\s*numberRanges: \[([^\]]*)\],\s*carCount: (\d+)')
PORTAL = re.compile(r'portal\("([\w-]+)", \.(\w+), \.(\w+),')
PARITY_ENGINE = "trainNumber > 0 && trainNumber % 2 == direction.trainNumberParity"
PARITY_SPEC = re.compile(r"case \.westbound: 1\s*case \.eastbound: 0")


def is_kana(ch):
    code = ord(ch)
    return 0x3040 <= code <= 0x30FF or 0x31F0 <= code <= 0x31FF or 0xFF66 <= code <= 0xFF9F


def is_cjk(ch):
    code = ord(ch)
    return 0x3400 <= code <= 0x9FFF or 0xF900 <= code <= 0xFAFF or 0x20000 <= code <= 0x3FFFF


def purity(text, language):
    """The problems of `text` as `language` ("ja", "zhHant", "en")."""
    problems = []
    for ch in text:
        if language == "ja":
            if ch in TRADITIONAL_ONLY:
                problems.append(f"ja: Traditional form {ch} in {text!r}")
            elif ch.isascii() and ch.isalpha():
                problems.append(f"ja: Latin letter {ch} in {text!r}")
        elif language == "zhHant":
            if is_kana(ch):
                problems.append(f"zh-Hant: kana {ch} in {text!r}")
            elif ch in JAPANESE_ONLY:
                problems.append(f"zh-Hant: Japanese form {ch} in {text!r}")
        elif not 0x20 <= ord(ch) <= 0x7E:
            kind = "CJK" if is_cjk(ch) or is_kana(ch) else "non-ASCII"
            problems.append(f"en: {kind} {ch} in {text!r}")
    return problems


def audit(spec, engine, contracts):
    """Every problem of the three sources' texts, empty when none."""
    problems = []
    nodes = [(i, ja, zh, en, region, int(km.replace("_", ""))) for i, ja, zh, en, region, km in NODE.findall(spec)]
    ids = [n[0] for n in nodes]
    if len(nodes) != 35:
        problems.append(f"corridor: {len(nodes)} stations, not 35")
    if len(set(ids)) != len(ids):
        problems.append("corridor: a station id is repeated")
    if ids[:1] != ["tokyo"] or ids[-1:] != ["hakata"]:
        problems.append("corridor: does not run Tokyo to Hakata")
    for (a, *_, ka), (b, *_, kb) in zip(nodes, nodes[1:]):
        if kb <= ka:
            problems.append(f"corridor: {b} ({kb} m) is not west of {a} ({ka} m)")
    region_of = {n[0]: n[4] for n in nodes}
    for station, region in FIXED_REGIONS.items():
        if region_of.get(station) != region:
            problems.append(f"region: {station} is {region_of.get(station)}, decision 1245 says {region}")
    blocks = []
    for n in nodes:
        if not blocks or blocks[-1] != n[4]:
            blocks.append(n[4])
    if blocks != REGION_ORDER:
        problems.append(f"region: blocks run {blocks}, not {REGION_ORDER}")

    marks = [(p, e, w, int(km.replace("_", ""))) for p, e, w, km in MARK.findall(spec)]
    if [m[0] for m in marks] != PORTALS:
        problems.append(f"portal: marks {[m[0] for m in marks]}, not {PORTALS}")
    changes = [a[0] for a, b in zip(nodes, nodes[1:]) if a[4] != b[4]]
    if changes != [m[1] for m in marks]:
        problems.append(f"portal: regions change after {changes}, marks are after {[m[1] for m in marks]}")
    km_of = {n[0]: n[5] for n in nodes}
    game_portals = {p: {f, t} for p, f, t in PORTAL.findall(contracts)}
    for portal, east, west, km in marks:
        if east not in km_of or west not in km_of:
            problems.append(f"portal: {portal} names a station the corridor has not")
            continue
        if ids.index(west) != ids.index(east) + 1:
            problems.append(f"portal: {portal} is not between neighbours")
        if not km_of[east] < km < km_of[west]:
            problems.append(f"portal: {portal} at {km} m is not between {east} and {west}")
        if game_portals.get(portal) != {region_of[east], region_of[west]}:
            problems.append(f"portal: {portal} does not join {region_of[east]} and {region_of[west]} in GameCore")

    triples = [(ja, zh, en) for _, ja, zh, en, _, _ in nodes] + TRIPLE.findall(spec)
    if len(triples) < 35 + 13:
        problems.append(f"lexicon: only {len(triples)} three-language names found")
    for ja, zh, en in triples:
        problems += purity(ja, "ja") + purity(zh, "zhHant") + purity(en, "en")

    if PARITY_ENGINE not in engine:
        problems.append("parity: the engine has no down-odd, up-even check")
    if not PARITY_SPEC.search(spec):
        problems.append("parity: westbound is not 1 and eastbound 0 in ShinkansenDirection")

    found = {}
    for service, ranges, cars in TEMPLATE.findall(spec):
        for first, last in re.findall(r"(\d+)\.\.\.(\d+)", ranges):
            found.setdefault(service, {})[(int(first), int(last))] = int(cars)
    if found != CONTRACT_NUMBERS:
        problems.append(f"numbers: templates {found}, contract {CONTRACT_NUMBERS}")
    for service, ranges in found.items():
        spans = sorted(ranges)
        for (a0, a1), (b0, b1) in zip(spans, spans[1:]):
            if b0 <= a1:
                problems.append(f"numbers: {service} {a0}–{a1} overlaps {b0}–{b1}")
    return problems


def sources():
    return SPEC.read_text(encoding="utf-8"), ENGINE.read_text(encoding="utf-8"), CONTRACTS.read_text(encoding="utf-8")


def check():
    problems = audit(*sources())
    for problem in problems:
        print(problem)
    if problems:
        print(f"departure board audit: {len(problems)} problem(s)")
        return 1
    print("departure board audit: OK (35 stations, 4 portals, three languages pure, parity and numbers as the contract)")
    return 0


def selftest():
    spec, engine, contracts = sources()
    failures = []
    if audit(spec, engine, contracts):
        failures.append("the sources themselves do not pass")

    def broken(name, new_spec=spec, new_engine=engine, new_contracts=contracts):
        if new_spec == spec and new_engine == engine and new_contracts == contracts:
            failures.append(f"{name}: the mutation did not change anything")
        elif not audit(new_spec, new_engine, new_contracts):
            failures.append(f"{name}: not caught")

    tokyo_line = next(line for line in spec.splitlines() if 'node("tokyo"' in line)
    broken("Shin-Kobe moved to Sanyo", spec.replace('"Shin-Kobe", .jpKansai', '"Shin-Kobe", .jpSanyo'))
    broken("Shin-Iwakuni moved to Sanyo", spec.replace('"Shin-Iwakuni", .fukuoka', '"Shin-Iwakuni", .jpSanyo'))
    broken("a station dropped", spec.replace(tokyo_line + "\n", ""))
    broken("kilometres out of order", spec.replace("6_800),", "900_000),"))
    broken("kana in Chinese", spec.replace('zhHant: "希望"', 'zhHant: "のぞみ"'))
    broken("Japanese form in Chinese", spec.replace('zhHant: "新橫濱"', 'zhHant: "新横浜"'))
    broken("Traditional form in Japanese", spec.replace('ja: "広島"', 'ja: "廣島"'))
    broken("CJK in English", spec.replace('en: "Hakata"', 'en: "博多"'))
    broken("accented English", spec.replace('en: "Shin-Osaka"', 'en: "Shin-Ōsaka"'))
    broken("parity dropped from the engine", new_engine=engine.replace(PARITY_ENGINE, "trainNumber > 0"))
    broken("parity reversed", spec.replace("case .westbound: 1", "case .westbound: 0"))
    broken("overlapping Nozomi numbers", spec.replace("numberRanges: [60...99]", "numberRanges: [50...99]"))
    broken("Sakura with sixteen cars", spec.replace("numberRanges: [540...579], carCount: 8",
                                                     "numberRanges: [540...579], carCount: 16"))
    broken("a portal mark dropped", spec.replace('portalID: "portal-kanmon"', 'portalID: "portal-elsewhere"'))
    broken("a portal mark outside its segment", spec.replace("operatingMetres: 593_800", "operatingMetres: 580_000"))
    broken("GameCore portal regions changed", new_contracts=contracts.replace(
        'portal("portal-sanyo-kansai", .jpSanyo, .jpKansai', 'portal("portal-sanyo-kansai", .jpSanyo, .jpNagoya'))

    cases = [("のぞみ 1 号", "ja", 0), ("希望 1 號", "zhHant", 0), ("Nozomi 1", "en", 0),
             ("16両", "ja", 0), ("16 輛", "zhHant", 0), ("16 cars", "en", 0),
             ("こだま", "zhHant", 3), ("ｺﾀﾞﾏ", "zhHant", 4), ("博多", "en", 2), ("Nozomi", "ja", 6),
             ("號", "ja", 1), ("号", "zhHant", 1), ("Ō", "en", 1)]
    for text, language, count in cases:
        got = len(purity(text, language))
        if got != count:
            failures.append(f"purity({text!r}, {language}) found {got} problem(s), expected {count}")

    for failure in failures:
        print(failure)
    if failures:
        print(f"departure board audit selftest: {len(failures)} failure(s)")
        return 1
    print("departure board audit selftest: OK (16 mutations caught, 13 purity cases)")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="audit the Swift sources")
    group.add_argument("--selftest", action="store_true", help="check the audit catches broken sources")
    args = parser.parse_args()
    return check() if args.check else selftest()


if __name__ == "__main__":
    sys.exit(main())
