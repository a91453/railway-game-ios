#!/usr/bin/env python3
"""Decision 1482: audit of the Shinkansen station templates.

Reads `Sources/GamePresentation/Map3DShinkansenStationTemplateSpec.swift`
(and the budget constants of `Map3DShinkansenStationGeometryBuilder.swift`)
as text, without building anything, and checks:

- 23 unique ids: 11 on the Tokaido (JR Central), 12 on the San'yo (JR West:
  10 middle stations, Okayama and Hiroshima);
- each corridor's station order is 1..n;
- the topology of every station, Mihara's pending flag, the tunnel portals
  of Atami and Shin-Kobe (and nowhere else), the 410 m platforms, the
  viaduct heights within 7.5..14.0 m, Hiroshima's tram link;
- every palette colour is opaque ARGB (`0xFFRRGGBB`), the bands JR Central's
  orange and JR West's blue;
- the near and far triangle budgets (4,500 and 650).

Then prints how many stations each topology has.

Usage:
    python3 -I tools/shinkansen-templates/shinkansen_station_templates_audit.py --check
    python3 -I tools/shinkansen-templates/shinkansen_station_templates_audit.py --summary
    python3 -I tools/shinkansen-templates/shinkansen_station_templates_audit.py --selftest
"""

from __future__ import annotations

import argparse
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = ROOT / "Sources/GamePresentation/Map3DShinkansenStationTemplateSpec.swift"
BUILDER = ROOT / "Sources/GamePresentation/Map3DShinkansenStationGeometryBuilder.swift"

TOKAIDO = [
    "tokaido-odawara", "tokaido-atami", "tokaido-mishima", "tokaido-shin-fuji", "tokaido-shizuoka",
    "tokaido-kakegawa", "tokaido-hamamatsu", "tokaido-toyohashi", "tokaido-mikawa-anjo",
    "tokaido-gifu-hashima", "tokaido-maibara",
]
SANYO = [
    "sanyo-shin-kobe", "sanyo-nishi-akashi", "sanyo-himeji", "sanyo-aioi", "sanyo-okayama",
    "sanyo-shin-kurashiki", "sanyo-fukuyama", "sanyo-shin-onomichi", "sanyo-mihara",
    "sanyo-higashi-hiroshima", "sanyo-hiroshima", "sanyo-shin-iwakuni",
]
TOPOLOGIES = {
    "twoSideTwoPassThrough": {
        "tokaido-odawara", "tokaido-mishima", "tokaido-shin-fuji", "tokaido-shizuoka", "tokaido-kakegawa",
        "tokaido-hamamatsu", "tokaido-toyohashi", "tokaido-mikawa-anjo", "tokaido-gifu-hashima",
        "tokaido-maibara", "sanyo-nishi-akashi", "sanyo-aioi", "sanyo-shin-kurashiki", "sanyo-fukuyama",
        "sanyo-shin-onomichi", "sanyo-mihara", "sanyo-higashi-hiroshima",
    },
    "twoSideTunnelBracketedAllStop": {"tokaido-atami", "sanyo-shin-kobe"},
    "mixedIslandSideThreeTrackTwoPassThrough": {"sanyo-himeji", "sanyo-shin-iwakuni"},
    "twoIslandFourTrackAllStop": {"sanyo-okayama", "sanyo-hiroshima"},
}
TRACKS = {
    "twoSideTwoPassThrough": (4, 2),
    "twoSideTunnelBracketedAllStop": (2, 0),
    "mixedIslandSideThreeTrackTwoPassThrough": (5, 2),
    "twoIslandFourTrackAllStop": (4, 0),
}
CORRIDORS = {"jrCentralTokaido": TOKAIDO, "jrWestSanyo": SANYO}
BANDS = {"jrCentral": "0xFFFF7F00", "jrWest": "0xFF0072BC"}
VIADUCT_RANGE = (7.5, 14.0)
PLATFORM_LENGTH = 410.0
NEAR_BUDGET = 4500
FAR_BUDGET = 650

ROW = re.compile(
    r'^\s*row\("(?P<id>[^"]+)",\s*(?P<seq>\d+),\s*"(?P<zh>[^"]+)",\s*"(?P<ja>[^"]+)",\s*"(?P<en>[^"]+)",'
    r'\s*\.(?P<corridor>\w+),\s*\.(?P<topology>\w+),(?P<rest>.*)\),\s*$',
    re.MULTILINE,
)
ARGUMENT = re.compile(r'(\w+):\s*("[^"]*"|\.\w+|[0-9.]+|true|false)')
PALETTE = re.compile(r"static let (\w+) = ShinkansenStationLiveryPalette\((.*?)\n\s*\)", re.DOTALL)
COLOUR = re.compile(r"(\w+):\s*(0x[0-9A-Fa-f_]+)")
DEFAULTS = {"variant": ".standard", "tram": "false"}


def parse_rows(text: str) -> list[dict]:
    """Each `row(...)` of the catalogue, its arguments as text."""
    rows = []
    for match in ROW.finditer(text):
        row = {key: match.group(key) for key in ("id", "seq", "zh", "ja", "en", "corridor", "topology")}
        row["seq"] = int(row["seq"])
        arguments = dict(DEFAULTS)
        arguments.update({key: value for key, value in ARGUMENT.findall(match.group("rest"))})
        row["args"] = arguments
        rows.append(row)
    return rows


def parse_palettes(text: str) -> dict[str, dict[str, str]]:
    """Each named palette's colours, as written."""
    return {name: dict(COLOUR.findall(body)) for name, body in PALETTE.findall(text)}


def audit(spec_text: str, builder_text: str) -> list[str]:
    """Every problem found; empty when the templates are sound."""
    problems: list[str] = []
    rows = parse_rows(spec_text)
    ids = [row["id"] for row in rows]
    if len(rows) != 23:
        problems.append(f"{len(rows)} templates, expected 23")
    repeated = sorted({i for i in ids if ids.count(i) > 1})
    if repeated:
        problems.append(f"repeated ids: {repeated}")
    for corridor, expected in CORRIDORS.items():
        on = sorted((row for row in rows if row["corridor"] == corridor), key=lambda row: row["seq"])
        if [row["id"] for row in on] != expected:
            problems.append(f"{corridor}: {[row['id'] for row in on]} is not {expected}")
        if [row["seq"] for row in on] != list(range(1, len(on) + 1)):
            problems.append(f"{corridor}: station order {[row['seq'] for row in on]} is not 1..{len(on)}")
        prefix = "tokaido-" if corridor == "jrCentralTokaido" else "sanyo-"
        for row in on:
            if not row["id"].startswith(prefix):
                problems.append(f"{row['id']}: on {corridor} but not named {prefix}…")
    for row in rows:
        rid, args = row["id"], row["args"]
        if row["corridor"] not in CORRIDORS:
            problems.append(f"{rid}: unknown corridor {row['corridor']}")
        if row["topology"] not in TOPOLOGIES:
            problems.append(f"{rid}: unknown topology {row['topology']}")
        elif rid not in TOPOLOGIES[row["topology"]]:
            problems.append(f"{rid}: topology {row['topology']} is not the specified one")
        for key in ("height", "canopy", "portals", "pending", "concourse", "landmark"):
            if key not in args:
                problems.append(f"{rid}: no {key}")
        try:
            height = float(args.get("height", "nan"))
        except ValueError:
            height = float("nan")
        if not VIADUCT_RANGE[0] <= height <= VIADUCT_RANGE[1]:
            problems.append(f"{rid}: viaduct height {args.get('height')} outside 7.5..14.0")
        tunnel = row["topology"] == "twoSideTunnelBracketedAllStop"
        if (args.get("portals") == ".bothEnds") != tunnel:
            problems.append(f"{rid}: portals {args.get('portals')} on a {row['topology']} station")
        pending = args.get("pending") == "true"
        if pending != (rid == "sanyo-mihara"):
            problems.append(f"{rid}: passingTrackVerificationPending {args.get('pending')}")
        tram = args.get("tram") == "true"
        if tram != (rid == "sanyo-hiroshima"):
            problems.append(f"{rid}: elevatedTramLinkReserved {args.get('tram')}")
        if args.get("landmark", '""') == '""':
            problems.append(f"{rid}: no landmark tag")
        for name in ("zh", "ja", "en"):
            if not row[name].strip():
                problems.append(f"{rid}: empty {name} name")
    hiroshima = next((row for row in rows if row["id"] == "sanyo-hiroshima"), None)
    if hiroshima and "minamoa" not in hiroshima["args"].get("landmark", ""):
        problems.append("sanyo-hiroshima: the landmark tag does not name minamoa")
    if [row["id"] for row in rows if row["args"].get("variant") == ".threeTrackRefugeVariant"] != ["tokaido-mishima"]:
        problems.append("only Mishima carries the three-track refuge variant")
    if not re.search(r"static let sixteenCarPlatformLength = 410\.0\b", spec_text):
        problems.append("sixteenCarPlatformLength is not 410.0")
    if "platformLengthMeters: ShinkansenStationDimensions.sixteenCarPlatformLength" not in spec_text:
        problems.append("the rows do not take the 410 m platform")
    for key, default in (("variant: ShinkansenTopologyVariant", ".standard"), ("tram: Bool", "false")):
        if f"{key} = {default}" not in spec_text:
            problems.append(f"row()'s default for {key} is not {default}, the audit's")
    palettes = parse_palettes(spec_text)
    if set(palettes) != set(BANDS):
        problems.append(f"palettes {sorted(palettes)} are not {sorted(BANDS)}")
    for name, colours in palettes.items():
        if len(colours) != 18:
            problems.append(f"palette {name}: {len(colours)} colours, expected 18")
        for field, value in colours.items():
            if not re.fullmatch(r"0xFF[0-9A-F]{6}", value):
                problems.append(f"palette {name}.{field} {value} is not opaque 0xFFRRGGBB")
        if name in BANDS and colours.get("corridorBand") != BANDS[name]:
            problems.append(f"palette {name}: band {colours.get('corridorBand')} is not {BANDS[name]}")
    for constant, value in (("nearTriangleBudget", NEAR_BUDGET), ("farTriangleBudget", FAR_BUDGET)):
        match = re.search(rf"static let {constant} = ([0-9_]+)", builder_text)
        if not match or int(match.group(1).replace("_", "")) != value:
            problems.append(f"{constant} is not {value}")
    return problems


def summary(spec_text: str) -> str:
    """A Markdown table of the topologies and their stations."""
    rows = parse_rows(spec_text)
    lines = ["| topology | tracks | through | stations | ids |", "| --- | --: | --: | --: | --- |"]
    for topology, (tracks, through) in TRACKS.items():
        on = [row["id"] for row in rows if row["topology"] == topology]
        lines.append(f"| `{topology}` | {tracks} | {through} | {len(on)} | {', '.join(on)} |")
    lines.append(f"| total | | | {len(rows)} | |")
    return "\n".join(lines)


class AuditTests(unittest.TestCase):
    """The audit passes on the repository and fails on broken copies."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = SPEC.read_text(encoding="utf-8")
        cls.builder = BUILDER.read_text(encoding="utf-8")

    def test_the_repository_passes(self) -> None:
        self.assertEqual(audit(self.spec, self.builder), [])
        self.assertEqual(len(parse_rows(self.spec)), 23)

    def test_a_repeated_id_fails(self) -> None:
        broken = self.spec.replace('row("tokaido-maibara"', 'row("tokaido-odawara"', 1)
        self.assertTrue(any("repeated" in p for p in audit(broken, self.builder)))

    def test_mihara_must_stay_pending(self) -> None:
        line = next(l for l in self.spec.splitlines() if 'row("sanyo-mihara"' in l)
        broken = self.spec.replace(line, line.replace("pending: true", "pending: false"))
        self.assertTrue(any("sanyo-mihara" in p for p in audit(broken, self.builder)))

    def test_a_portal_on_a_plain_station_fails(self) -> None:
        line = next(l for l in self.spec.splitlines() if 'row("tokaido-odawara"' in l)
        broken = self.spec.replace(line, line.replace("portals: .none", "portals: .bothEnds"))
        self.assertTrue(any("tokaido-odawara" in p for p in audit(broken, self.builder)))

    def test_a_translucent_or_wrong_band_fails(self) -> None:
        broken = self.spec.replace("corridorBand: 0xFF0072BC", "corridorBand: 0x800072BC")
        problems = audit(broken, self.builder)
        self.assertTrue(any("jrWest" in p for p in problems))

    def test_a_raised_budget_fails(self) -> None:
        broken = self.builder.replace("nearTriangleBudget = 4_500", "nearTriangleBudget = 6_000")
        self.assertTrue(any("nearTriangleBudget" in p for p in audit(self.spec, broken)))

    def test_a_missing_station_fails(self) -> None:
        line = next(l for l in self.spec.splitlines() if 'row("sanyo-aioi"' in l)
        problems = audit(self.spec.replace(line + "\n", ""), self.builder)
        self.assertTrue(any("22 templates" in p for p in problems))

    def test_the_summary_counts_every_station(self) -> None:
        table = summary(self.spec)
        self.assertIn("| `twoSideTwoPassThrough` | 4 | 2 | 17 |", table)
        self.assertIn("| total | | | 23 | |", table)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="audit the templates (the default)")
    group.add_argument("--summary", action="store_true", help="print the topology table only")
    group.add_argument("--selftest", action="store_true", help="run the audit's own tests")
    options = parser.parse_args(argv)
    if options.selftest:
        suite = unittest.defaultTestLoader.loadTestsFromTestCase(AuditTests)
        return 0 if unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful() else 1
    spec_text = SPEC.read_text(encoding="utf-8")
    if options.summary:
        print(summary(spec_text))
        return 0
    problems = audit(spec_text, BUILDER.read_text(encoding="utf-8"))
    print(summary(spec_text))
    print()
    if problems:
        print(f"{len(problems)} problems:")
        for problem in problems:
            print(f"- {problem}")
        return 1
    print("0 problems: 23 templates (Tokaido 11, San'yo 12), budgets near 4,500 / far 650.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
