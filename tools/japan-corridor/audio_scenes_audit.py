#!/usr/bin/env python3
"""Decision 1495 (JAPAN-CORRIDOR-AUDIO-SCENES-SPEC): a static audit of the
Japan corridor's soundscape contract, read from the Swift source without
building it.

    python3 -I tools/japan-corridor/audio_scenes_audit.py --check
    python3 -I tools/japan-corridor/audio_scenes_audit.py --selftest

--check reads the decision's five files and fails (exit 1) when:

- the spec or the engine uses a floating-point type or literal, or imports
  Foundation (the mix is whole numbers only, per-mille and hertz);
- the track structures are not exactly the six, the cameras the four, or
  the regions the five (Tokyo, Nagoya, Kansai, Sanyo, Kyushu);
- a structure's table breaks the mix's rules: the long tunnel not the
  most reverberant or hearing the city, a gain outside 0...1000, a wind
  onset not below the reference speed; or a camera inside the train not
  cutting the high notes;
- the melody table misses a region and railway, has one twice, plays one
  longer than 12 s, repeats a style within a region or among the regions'
  Shinkansen, or names a melody not starting with `orig-`;
- any of the five files names a real railway melody or writes a melody's
  notes into the spec, or carries a private path or tool name.

--selftest breaks a copy of the sources in each of those ways, in memory,
and checks that --check catches every one, and that the sources as they
are pass. Standard library only.
"""

import codecs
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

SPEC = "Sources/GamePresentation/JapanCorridorAudioSpec.swift"
ENGINE = "Sources/GamePresentation/JapanCorridorAudioEngine.swift"
TESTS = "Tests/GamePresentationTests/JapanCorridorAudioTests.swift"
AUDIT = "tools/japan-corridor/audio_scenes_audit.py"
DECISION = "docs/decisions/1495.md"
FILES = [SPEC, ENGINE, TESTS, AUDIT, DECISION]

SURFACES = ["ballastOpen", "slabViaduct", "steelTrussBridge", "longTunnel", "undergroundMetro", "streetTramway"]
OPEN_AIR = {"ballastOpen", "slabViaduct", "steelTrussBridge", "streetTramway"}
CAMERAS = ["exteriorTrackside", "aerialOverview", "cabInterior", "passengerSaloon"]
INSIDE = {"cabInterior", "passengerSaloon"}
REGIONS = ["jpTokyo", "jpNagoya", "jpKansai", "jpSanyo", "fukuoka"]
SYSTEMS = ["shinkansen", "jrConventional", "urbanSubway", "privateRailway", "streetTram"]
MAX_SECONDS = 12

# Titles of real railway melodies and their makers, kept as rot13 so this
# file names none of them itself.
_FORBIDDEN_MELODY_REFERENCES = [
    "nzovgvbhf wncna", "frfrentv", "jngre pebja", "ireqr enlb", "tbgn qry ivrag",
    "grgfhjna ngbz", "nfgeb obl", "we-fu", "grvpuvzh", "uneh arj irefvba", "tbgbpuv zrybql",
]
FORBIDDEN_MELODY_REFERENCES = [codecs.decode(t, "rot13") for t in _FORBIDDEN_MELODY_REFERENCES]

# Private paths and tool names, put together here so this file holds none.
PRIVATE_TOKENS = [
    "@" + "claude", "/Us" + "ers/", "chien" + "linyeh", "railway-assets-" + "private",
    "duet-" + "ultra", "SwiftRail" + "Mac", "upd" + "ate/",
]

FLOAT_TYPE = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|TimeInterval)\b")
FLOAT_LITERAL = re.compile(r"(?<![.\w])\d[\d_]*\.\d|\b\d[\d_]*[eE][+-]?\d")


def strip_comments(swift):
    """`swift` without its comments and string literals' contents."""
    swift = re.sub(r"/\*.*?\*/", "", swift, flags=re.S)
    swift = re.sub(r"//[^\n]*", "", swift)
    return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', swift)


def enum_cases(swift, name):
    """The case names of `enum <name>`, in order."""
    match = re.search(r"enum " + name + r"\b[^{]*\{(.*?)\n\}", swift, flags=re.S)
    if not match:
        return None
    return re.findall(r"^\s*case (\w+)", match.group(1), flags=re.M)


def table(swift, type_name):
    """{case: {field: int}} of a `switch self` returning `type_name(...)`."""
    rows = {}
    for case, args in re.findall(r"case \.(\w+):\s*\n\s*" + type_name + r"\(([^)]*)\)", swift):
        rows[case] = {key: int(value.replace("_", "")) for key, value in re.findall(r"(\w+):\s*(-?[\d_]+)", args)}
    return rows


def check(texts):
    """Every way the five files `texts` ({path: text}) break the contract."""
    errors = []
    missing = [path for path in FILES if path not in texts]
    if missing:
        return [f"missing file: {path}" for path in missing]
    spec, engine = texts[SPEC], texts[ENGINE]

    for path in (SPEC, ENGINE):
        code = strip_comments(texts[path])
        for match in FLOAT_TYPE.finditer(code):
            errors.append(f"{path}: floating-point type {match.group(1)}")
        for match in FLOAT_LITERAL.finditer(code):
            errors.append(f"{path}: floating-point literal near {code[match.start():match.start() + 12]!r}")
        if re.search(r"^\s*import Foundation\b", code, flags=re.M):
            errors.append(f"{path}: imports Foundation (the contract is pure values)")
        if "MelodyNote(" in code:
            errors.append(f"{path}: writes a melody's notes (only seeds and styles belong here)")

    code = strip_comments(spec)
    for name, expected in (("TrackAcousticSurface", SURFACES), ("CorridorCameraPerspective", CAMERAS)):
        cases = enum_cases(code, name)
        if cases != expected:
            errors.append(f"{SPEC}: {name} cases {cases}, expected {expected}")

    regions = re.search(r"static let regions: \[RegionID\] = \[([^\]]*)\]", code)
    found = re.findall(r"\.(\w+)", regions.group(1)) if regions else None
    if found != REGIONS:
        errors.append(f"{SPEC}: regions {found}, expected {REGIONS}")

    seconds = re.search(r"static let maxMelodySeconds = (\d+)", code)
    if not seconds or int(seconds.group(1)) > MAX_SECONDS:
        errors.append(f"{SPEC}: maxMelodySeconds is not at most {MAX_SECONDS}")

    profiles = table(code, "TrackAcousticProfile")
    if sorted(profiles) != sorted(SURFACES):
        errors.append(f"{SPEC}: profile table covers {sorted(profiles)}")
    else:
        for surface, row in profiles.items():
            for key, value in row.items():
                if key.endswith("PerMille") and not 0 <= value <= 1000:
                    errors.append(f"{SPEC}: {surface}.{key} = {value} outside 0...1000")
            if row.get("windOnsetKmh", 0) >= row.get("referenceSpeedKmh", 0):
                errors.append(f"{SPEC}: {surface} wind onset not below its reference speed")
            if row.get("rollingFloorPerMille", 0) > row.get("rollingFullPerMille", 0):
                errors.append(f"{SPEC}: {surface} wheels quieter at speed than just moving")
            if surface in OPEN_AIR and row.get("ambientCityPerMille", 0) <= 0:
                errors.append(f"{SPEC}: {surface} is open air but hears no city")
        tunnel = profiles["longTunnel"]
        if tunnel.get("ambientCityPerMille") != 0:
            errors.append(f"{SPEC}: longTunnel hears the city")
        for surface, row in profiles.items():
            if surface != "longTunnel" and row.get("reverbPerMille", 0) >= tunnel.get("reverbPerMille", 0):
                errors.append(f"{SPEC}: {surface} reverberates as much as the long tunnel")
        if profiles["steelTrussBridge"].get("bridgeResonanceFullPerMille", 0) <= max(
            row.get("bridgeResonanceFullPerMille", 0) for s, row in profiles.items() if s != "steelTrussBridge"
        ):
            errors.append(f"{SPEC}: the steel truss bridge does not ring the most")

    cameras = table(code, "CorridorPerspectiveTransmission")
    if sorted(cameras) != sorted(CAMERAS):
        errors.append(f"{SPEC}: camera table covers {sorted(cameras)}")
    else:
        for camera, row in cameras.items():
            for key, value in row.items():
                if not 1 <= value <= 1000:
                    errors.append(f"{SPEC}: {camera}.{key} = {value} outside 1...1000")
        if cameras["exteriorTrackside"].get("lowPassPerMille") != 1000:
            errors.append(f"{SPEC}: the trackside camera filters its own cut-off")
        for camera in INSIDE:
            if cameras[camera].get("lowPassPerMille", 1000) >= 1000:
                errors.append(f"{SPEC}: {camera} does not cut the high notes")

    rows = re.findall(
        r"assignment\(\.(\w+), \.(\w+), \.(\w+), root: (\d+), bpm: (\d+), seconds: (\d+)\)", code
    )
    pairs = [(region, system) for region, system, *_ in rows]
    for region in REGIONS:
        for system in SYSTEMS:
            count = pairs.count((region, system))
            if count != 1:
                errors.append(f"{SPEC}: {region} {system} has {count} melodies, expected 1")
    for region, system, style, root, bpm, secs in rows:
        if region not in REGIONS or system not in SYSTEMS:
            errors.append(f"{SPEC}: melody for {region} {system} outside the corridor")
        if not 1 <= int(secs) <= MAX_SECONDS:
            errors.append(f"{SPEC}: {region} {system} plays {secs} s, more than {MAX_SECONDS}")
        if not 60 <= int(root) <= 84 or not 80 <= int(bpm) <= 144:
            errors.append(f"{SPEC}: {region} {system} note or tempo out of range")
    for region in REGIONS:
        styles = [style for r, _, style, *_ in rows if r == region]
        if len(set(styles)) != len(styles):
            errors.append(f"{SPEC}: {region} repeats a style")
    shinkansen = [style for _, system, style, *_ in rows if system == "shinkansen"]
    if len(set(shinkansen)) != len(shinkansen):
        errors.append(f"{SPEC}: two regions' Shinkansen share a style")
    if '"orig-\\(region.rawValue)-\\(system.rawValue)"' not in spec:
        errors.append(f"{SPEC}: melody keys are not built as orig-<region>-<railway>")
    if 'melodyID.hasPrefix("orig-")' not in spec:
        errors.append(f"{SPEC}: melody keys are not checked for orig-")

    for keyword in ("func evaluateMix(", "func duckingGainPerMille(", "rollingNoiseGainPerMille:"):
        if keyword not in engine:
            errors.append(f"{ENGINE}: does not have {keyword}")
    if "speed == 0" not in strip_comments(engine):
        errors.append(f"{ENGINE}: no standstill rule")

    for path in FILES:
        lowered = texts[path].lower()
        for reference in FORBIDDEN_MELODY_REFERENCES:
            if reference in lowered:
                errors.append(f"{path}: names a real railway melody ({codecs.encode(reference, 'rot13')} in rot13)")
        for token in PRIVATE_TOKENS:
            if token in texts[path]:
                errors.append(f"{path}: carries a private path or tool name")
    return errors


def read_texts(root=ROOT):
    return {path: (root / path).read_text(encoding="utf-8") for path in FILES if (root / path).is_file()}


def selftest():
    texts = read_texts()
    assert check(texts) == [], check(texts)

    def broken(path, old, new):
        assert old in texts[path], (path, old)
        return {**texts, path: texts[path].replace(old, new, 1)}

    def assignment_line(seconds_from, seconds_to):
        return broken(SPEC, f"bpm: 120, seconds: {seconds_from})", f"bpm: 120, seconds: {seconds_to})")

    cases = {
        "a Double in the engine": broken(ENGINE, "let profile = surface.profile", "let profile = surface.profile\n        let drift: Double = 0\n        _ = drift"),
        "a float literal in the spec": broken(SPEC, "rollingFloorPerMille: 180,", "rollingFloorPerMille: 180 + Int(0.5),"),
        "Foundation in the spec": broken(SPEC, "import GameCore", "import Foundation\nimport GameCore"),
        "a structure dropped": broken(SPEC, "    case streetTramway\n", "\n"),
        "a camera added": broken(SPEC, "    case passengerSaloon\n", "    case passengerSaloon\n    case roofTop\n"),
        "a region dropped": broken(SPEC, "[.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]", "[.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo]"),
        "a melody of 13 s": assignment_line(8, 13),
        "a melody missing": broken(SPEC, "        assignment(.fukuoka, .streetTram, .glockenspielCrisp, root: 71, bpm: 94, seconds: 5),\n", ""),
        "a style repeated in a region": broken(SPEC, "assignment(.jpTokyo, .streetTram, .mixolydianWarm", "assignment(.jpTokyo, .streetTram, .majorBright"),
        "two Shinkansen alike": broken(SPEC, "assignment(.jpNagoya, .shinkansen, .lydianAiry", "assignment(.jpNagoya, .shinkansen, .majorBright"),
        "the tunnel hears the city": broken(SPEC, "reverbPerMille: 920, ambientCityPerMille: 0,", "reverbPerMille: 920, ambientCityPerMille: 120,"),
        "the metro outechoes the tunnel": broken(SPEC, "reverbPerMille: 740,", "reverbPerMille: 950,"),
        "the cab lets the high notes in": broken(SPEC, "ambientPerMille: 200, lowPassPerMille: 450,", "ambientPerMille: 200, lowPassPerMille: 1_000,"),
        "a gain over 1000": broken(SPEC, "windFullPerMille: 980,", "windFullPerMille: 1_200,"),
        "melody notes written": broken(SPEC, "public var priority: CorridorAudioPriority { .departureMelody }", "public var priority: CorridorAudioPriority { .departureMelody }\n    var notes: [MelodyNote] { [MelodyNote(pitch: 60, start: 0, length: 480)] }"),
        "a real melody named": broken(TESTS, "import XCTest", "import XCTest\n// after " + FORBIDDEN_MELODY_REFERENCES[0].title()),
        "a private path": broken(DECISION, "\n", "\n" + PRIVATE_TOKENS[1] + "someone\n"),
        "a tool mention": broken(ENGINE, "import GameCore", "import GameCore\n// " + PRIVATE_TOKENS[0]),
        "the decision missing": {path: text for path, text in texts.items() if path != DECISION},
    }
    for name, mutated in cases.items():
        assert check(mutated), f"--check missed: {name}"
    print(f"selftest: VERIFIED, the sources pass and all {len(cases)} broken copies are caught")
    return 0


def main(argv):
    if argv[1:] == ["--selftest"]:
        return selftest()
    if argv[1:] == ["--check"]:
        errors = check(read_texts())
        for error in errors:
            print(error)
        if errors:
            print(f"check: {len(errors)} problem(s)")
            return 1
        print(f"check: VERIFIED, {len(SURFACES)} structures, {len(CAMERAS)} cameras, "
              f"{len(REGIONS)} regions x {len(SYSTEMS)} railways of the game's own melodies, whole-number mix")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
