#!/usr/bin/env python3
"""Audit of decision 1493's corridor landscape specification.

Reads the Swift specification and engine (Sources/GamePresentation/
Map3DCorridorLandscapeSpec.swift and Map3DCorridorLandscapeEngine.swift),
their tests and the decision, without building anything, and checks:

- no colour literal (``rgb(0x...)`` or ``rgbColor(0x...)``): decision 891's
  palette guard; a parcel tone names a ground kind of the palette instead;
- the six corridor biomes, each with exactly one standard profile;
- both rice calendars: 12 months of 8 tone weights, each month summing to
  100 with at least two tones and none over 90, every tone in some month;
- the season of every month 1...12, three months a season;
- the setback, area, corner and bund floors, in the standard values and in
  the floors the Swift checker holds them to;
- no local path, private repository name or account handle in the files.

    python3 -I tools/japan-corridor/corridor_landscape_audit.py --check
    python3 -I tools/japan-corridor/corridor_landscape_audit.py --selftest

Only the standard library is used.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/Map3DCorridorLandscapeSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DCorridorLandscapeEngine.swift"
TESTS = "Tests/GamePresentationTests/Map3DCorridorLandscapeTests.swift"
DECISION = "docs/decisions/1493.md"
AUDIT = "tools/japan-corridor/corridor_landscape_audit.py"
FILES = (SPEC, ENGINE, TESTS, DECISION, AUDIT)
SWIFT = (SPEC, ENGINE, TESTS)

BIOMES = (
    "taiwanWesternPlain",
    "taiwanEastRiftValley",
    "tokaidoFujiTeaHills",
    "tokaidoNobiKansaiUrban",
    "sanyoSetoInlandTunnel",
    "kyushuVolcanicValley",
)
CALENDARS = ("taiwanDoubleRice", "japanSingleRice")
TONES = 8
SEASONS = ("spring", "summer", "autumn", "winter")

# The floors decision 1493 sets: (label in the standard values, floor, kind).
FLOORS = (
    ("viaductTallTreeSetbackCentimetres", 600, "min"),
    ("atGradeSetbackCentimetres", 800, "min"),
    ("minimumAreaSquareMetres", 400, "min"),
    ("maximumVertices", 16, "max"),
    ("minimumInsetCentimetres", 120, "min"),
    ("maximumInsetCentimetres", 200, "max"),
)
# The floors the Swift checker declares, which may not be loosened.
DECLARED = (
    ("floorViaductTallTreeSetbackCentimetres", 600),
    ("floorAtGradeSetbackCentimetres", 800),
    ("floorAreaSquareMetres", 400),
    ("ceilingVertices", 16),
)

# Written in pieces so this file does not match itself.
PRIVATE = (
    "@" + "claude",
    "/Us" + "ers/",
    "chien" + "linyeh",
    "railway-assets" + "-private",
    "duet" + "-ultra",
    "SwiftRail" + "Mac",
    "upd" + "ate/",
)

COLOUR = re.compile(r"\brgb(?:Color)?\(0x", re.IGNORECASE)


def read(texts: dict[str, str] | None = None) -> dict[str, str]:
    if texts is not None:
        return texts
    result = {}
    for name in FILES:
        path = ROOT / name
        result[name] = path.read_text(encoding="utf-8") if path.exists() else ""
    return result


def block(text: str, header: str) -> str:
    """The braces-matched body after the first line matching `header`."""
    match = re.search(header, text)
    if not match:
        return ""
    start = text.find("{", match.end() - 1)
    if start < 0:
        return ""
    depth, index = 0, start
    while index < len(text):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start + 1:index]
        index += 1
    return ""


def table(text: str, name: str) -> list[list[int]] | None:
    """The rows of `static let <name>: [[Int]] = [ ... ]`."""
    match = re.search(r"static let " + re.escape(name) + r": \[\[Int\]\] = \[(.*?)\n\s*\]", text, re.S)
    if not match:
        return None
    rows = re.findall(r"\[([^\[\]]*)\]", match.group(1))
    return [[int(cell) for cell in row.replace(" ", "").split(",") if cell] for row in rows]


def number(text: str, label: str) -> int | None:
    match = re.search(r"\b" + re.escape(label) + r":\s*(-?[\d_]+)", text)
    return int(match.group(1).replace("_", "")) if match else None


def calendar_problems(name: str, rows: list[list[int]] | None) -> list[str]:
    if rows is None:
        return [f"{name}: table not found"]
    problems = []
    if len(rows) != 12:
        problems.append(f"{name}: {len(rows)} months, not 12")
    used = set()
    for month, row in enumerate(rows, start=1):
        if len(row) != TONES:
            problems.append(f"{name} month {month}: {len(row)} tones, not {TONES}")
            continue
        if any(w < 0 or w > 100 for w in row):
            problems.append(f"{name} month {month}: a weight outside 0...100")
        if sum(row) != 100:
            problems.append(f"{name} month {month}: sums to {sum(row)}")
        if sum(1 for w in row if w > 0) < 2:
            problems.append(f"{name} month {month}: one tone only")
        if max(row) > 90:
            problems.append(f"{name} month {month}: one tone over 90")
        used.update(i for i, w in enumerate(row) if w > 0)
    if len(rows) == 12 and len(used) != TONES:
        problems.append(f"{name}: tones {sorted(set(range(TONES)) - used)} never used")
    return problems


def season_problems(spec: str) -> list[str]:
    body = block(spec, r"public enum Map3DCorridorSeason\b[^{]*\{")
    if not body:
        return ["season: enum not found"]
    months: dict[int, str] = {}
    for low, high, season in re.findall(r"case (\d+)\.\.\.(\d+): self = \.(\w+)", body):
        for month in range(int(low), int(high) + 1):
            if month in months:
                return [f"season: month {month} given twice"]
            months[month] = season
    default = re.search(r"default: self = \.(\w+)", body)
    for month in range(1, 13):
        if month not in months:
            if not default:
                return [f"season: month {month} has no season"]
            months[month] = default.group(1)
    problems = []
    for season in SEASONS:
        count = sum(1 for m in range(1, 13) if months[m] == season)
        if count != 3:
            problems.append(f"season: {season} has {count} months, not 3")
    if months.get(1) != "winter" or months.get(7) != "summer":
        problems.append("season: January must be winter and July summer")
    return problems


def audit(texts: dict[str, str] | None = None) -> list[str]:
    texts = read(texts)
    problems: list[str] = []
    for name in FILES:
        if not texts.get(name):
            problems.append(f"{name}: missing or empty")
    spec, engine = texts.get(SPEC, ""), texts.get(ENGINE, "")

    for name in SWIFT:
        for line_number, line in enumerate(texts.get(name, "").splitlines(), start=1):
            if COLOUR.search(line):
                problems.append(f"{name}:{line_number}: colour literal (decision 891)")

    biome_body = block(spec, r"public enum Map3DCorridorBiome\b[^{]*\{")
    cases = re.findall(r"^\s*case (\w+)", biome_body, re.M)
    if tuple(cases) != BIOMES:
        problems.append(f"biomes: {cases}, not {list(BIOMES)}")
    standard = spec[spec.find("static let standard"):] if "static let standard" in spec else ""
    for biome in BIOMES:
        count = len(re.findall(r"biome: \." + biome + r"\b", standard))
        if count != 1:
            problems.append(f"biomes: {biome} has {count} standard profiles")

    calendar_body = block(spec, r"public enum Map3DCorridorCropCalendar\b[^{]*\{")
    calendar_cases = tuple(re.findall(r"^\s*case (\w+)\s*$", calendar_body, re.M))
    if calendar_cases != CALENDARS:
        problems.append(f"calendars: {list(calendar_cases)}, not {list(CALENDARS)}")
    for name in CALENDARS:
        problems += calendar_problems(name, table(spec, name + "Weights"))
    tone_body = block(spec, r"public enum Map3DCorridorParcelTone\b[^{]*\{")
    raw = [int(v) for v in re.findall(r"^\s*case \w+ = (\d+)", tone_body, re.M)]
    if raw != list(range(TONES)):
        problems.append(f"tones: raw values {raw}, not 0...{TONES - 1}")

    problems += season_problems(spec)

    for label, floor, kind in FLOORS:
        value = number(standard, label)
        if value is None:
            problems.append(f"standard: {label} not found")
        elif kind == "min" and value < floor:
            problems.append(f"standard: {label} = {value} under {floor}")
        elif kind == "max" and value > floor:
            problems.append(f"standard: {label} = {value} over {floor}")
    low, high = number(standard, "minimumInsetCentimetres"), number(standard, "maximumInsetCentimetres")
    if low is not None and high is not None and low > high:
        problems.append(f"standard: inset {low} over {high}")
    for label, value in DECLARED:
        match = re.search(r"static let " + label + r" = ([\d_]+)", spec)
        if not match or int(match.group(1).replace("_", "")) != value:
            problems.append(f"floors: {label} must be declared as {value}")
    if not re.search(r"static let insetRangeCentimetres = 120\.\.\.200\b", spec):
        problems.append("floors: insetRangeCentimetres must be 120...200")
    for needle in ("floorViaductTallTreeSetbackCentimetres", "floorAtGradeSetbackCentimetres", "calendarProblems", "layerProblems"):
        if needle not in engine:
            problems.append(f"engine: the checker does not use {needle}")

    for name in FILES:
        text = texts.get(name, "")
        for token in PRIVATE:
            if token.lower() in text.lower():
                problems.append(f"{name}: private identifier {token!r}")
    return problems


def selftest() -> int:
    clean = read()
    found = audit(clean)
    if found:
        print("selftest: the repository's files are not clean:")
        for problem in found:
            print("  " + problem)
        return 1

    def mutate(name: str, old: str, new: str, count: int = 1) -> dict[str, str]:
        if old not in clean[name]:
            raise SystemExit(f"selftest: {old!r} not in {name}")
        changed = dict(clean)
        changed[name] = clean[name].replace(old, new, count)
        return changed

    jp = "        [0, 0, 0, 0, 0, 5, 90, 5],\n"
    cases = [
        ("colour literal", mutate(ENGINE, "public enum Map3DCorridorLandscapeEngine {", "let x = rgb(0x123456)\npublic enum Map3DCorridorLandscapeEngine {")),
        ("biomes:", mutate(SPEC, "    case kyushuVolcanicValley\n", "")),
        ("standard profiles", mutate(SPEC, "biome: .kyushuVolcanicValley", "biome: .taiwanWesternPlain")),
        ("11 months", mutate(SPEC, jp, "")),
        ("sums to 99", mutate(SPEC, jp, "        [0, 0, 0, 0, 0, 5, 89, 5],\n")),
        ("over 90", mutate(SPEC, jp, "        [0, 0, 0, 0, 0, 5, 95, 0],\n")),
        ("7 tones", mutate(SPEC, jp, "        [0, 0, 0, 0, 5, 90, 5],\n")),
        ("viaductTallTreeSetbackCentimetres = 500", mutate(SPEC, "viaductTallTreeSetbackCentimetres: 750", "viaductTallTreeSetbackCentimetres: 500")),
        ("atGradeSetbackCentimetres = 700", mutate(SPEC, "atGradeSetbackCentimetres: 800", "atGradeSetbackCentimetres: 700")),
        ("minimumAreaSquareMetres = 300", mutate(SPEC, "minimumAreaSquareMetres: 400", "minimumAreaSquareMetres: 300")),
        ("maximumVertices = 20", mutate(SPEC, "maximumVertices: 16", "maximumVertices: 20")),
        ("minimumInsetCentimetres = 100", mutate(SPEC, "minimumInsetCentimetres: 120", "minimumInsetCentimetres: 100")),
        ("floorAtGradeSetbackCentimetres", mutate(SPEC, "floorAtGradeSetbackCentimetres = 800", "floorAtGradeSetbackCentimetres = 600")),
        ("autumn has 2 months", mutate(SPEC, "case 9...11: self = .autumn", "case 9...10: self = .autumn")),
        ("tones: raw values", mutate(SPEC, "case rapeseedYellow = 7", "case rapeseedYellow = 8")),
        ("private identifier", mutate(DECISION, "\n", "\n" + "/Us" + "ers/someone\n")),
        ("missing or empty", {**clean, TESTS: ""}),
    ]
    failed = 0
    for needle, texts in cases:
        found = audit(texts)
        if not any(needle in problem for problem in found):
            print(f"selftest: {needle!r} not caught: {found}")
            failed += 1
    good = calendar_problems("good", [[50, 50, 0, 0, 0, 0, 0, 0]] * 6 + [[0, 0, 0, 0, 25, 25, 25, 25]] * 3 + [[0, 0, 50, 50, 0, 0, 0, 0]] * 3)
    if good:
        print(f"selftest: a good calendar was refused: {good}")
        failed += 1
    if failed:
        return 1
    print(f"corridor landscape audit selftest: {len(cases) + 1} cases OK")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="audit the repository's files")
    group.add_argument("--selftest", action="store_true", help="prove the audit catches broken files")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    problems = audit()
    for problem in problems:
        print(problem)
    print(f"corridor landscape audit: {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
