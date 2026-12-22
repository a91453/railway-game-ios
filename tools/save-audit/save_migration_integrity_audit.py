#!/usr/bin/env python3
"""Audits decision 1519's save migration and integrity contract
(docs/decisions/1519.md) without building Swift.

Reads the tables in
`Sources/GamePresentation/SaveMigrationIntegritySpec.swift`
(`SaveMigrationIntegrityRegistry`), the engine in
`Sources/GamePresentation/SaveMigrationIntegrityEngine.swift`, the tests in
`Tests/GamePresentationTests/SaveMigrationIntegrityTests.swift` and the
decision, and checks with its own port of the engine:

- the bounds: minimum 1, current equal to `SavedGame.currentVersion`, the
  hop count current - minimum, 32 MiB = 33,554,432 B, a 24 B header;
  every fixture in `SaveFixtures/` is at most the current version and at
  most 32 MiB;
- the FNV-1a 64 constants and three known vectors;
- six contiguous epochs from the minimum to the current version;
- the backup rules (four slots in load order, two rotating);
- every tunable equals its constant, and the device numbers not yet
  measured are `gameDefault`;
- the twelve scenarios reach their outcomes and the sixteen canonical
  cases their exact lines; the decision quotes the same sixteen lines,
  and the tests pin their digest;
- neither Swift file has a floating-point type, and the engine keeps the
  wrapping multiplication `&*`;
- none of the five files holds a word kept out of this repository.

    python3 -I tools/save-audit/save_migration_integrity_audit.py --check
    python3 -I tools/save-audit/save_migration_integrity_audit.py --selftest
    python3 -I tools/save-audit/save_migration_integrity_audit.py --pending
    python3 -I tools/save-audit/save_migration_integrity_audit.py --lines

`--selftest` damages the files in memory in more than 36 ways and expects
`--check` to catch every one; `--pending` lists the `gameDefault` numbers
still to be measured on a device; `--lines` prints the sixteen lines and
their digest.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GamePresentation/SaveMigrationIntegritySpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/SaveMigrationIntegrityEngine.swift"
TESTS = ROOT / "Tests/GamePresentationTests/SaveMigrationIntegrityTests.swift"
DECISION = ROOT / "docs/decisions/1519.md"
SAVED_GAME = ROOT / "Sources/GameCore/World/SavedGame.swift"
FIXTURES = ROOT / "SaveFixtures"
THIS = Path(__file__).resolve()

HEADING = (
    "### 1519. App Store 1.0 存檔版本相容遷移、雜湊校驗與異常復原契約"
    "（SAVE-MIGRATION-INTEGRITY-CONTRACT-SPEC）"
)
MASK64 = (1 << 64) - 1
EXPECTED_FNV_BASIS = 0xCBF29CE484222325
EXPECTED_FNV_PRIME = 0x00000100000001B3
KNOWN_VECTORS = {"": "cbf29ce484222325", "a": "af63dc4c8601ec8c", "foobar": "85944171f73967e8"}
MUST_BE_GAME_DEFAULT = (
    "autosaveRotationLimit",
    "expectedCompressionRatioPercent",
    "migrationDegradeDeadlineMs",
    "perStepOverheadMs",
)
SLOT_ORDER = ("primary", "autosave1", "autosave2", "preMigrationBackup")
PHASES = ("writeTempFile", "fsyncTempAndVerifyChecksum", "rotateBackupGeneration", "atomicRenameToLive")


def _words() -> tuple[str, ...]:
    """Words kept out of this repository, assembled so this file holds none."""
    parts = (
        ("@", "cla", "ude"),
        ("/Us", "ers/"),
        ("chien", "linyeh"),
        ("railway-assets", "-private"),
        ("railway-reference", "-private"),
        ("duet", "-ultra"),
        ("SwiftRail", "Mac"),
        ("upd", "ate/"),
        ("reference", "_snapshot"),
        ("rail-", "reference"),
        ("site_archive", "_clean"),
    )
    return tuple("".join(p) for p in parts)


# ---------------------------------------------------------------- engine port


def fnv1a64(data: bytes, basis: int = EXPECTED_FNV_BASIS, prime: int = EXPECTED_FNV_PRIME) -> int:
    h = basis
    for byte in data:
        h ^= byte
        h = (h * prime) & MASK64
    return h


def hex16(value: int) -> str:
    return format(value & MASK64, "016x")


def tamper_last_byte(data: bytes) -> bytes:
    if not data:
        return data
    return data[:-1] + bytes([data[-1] ^ 0x01])


def summary(schema: int, slot: str, played: int, saved_at: int, payload: int) -> str:
    return f"save-meta|schema={schema}|slot={slot}|played={played}|savedAt={saved_at}|bytes={payload}"


class Model:
    """The registry as parsed from the Swift file."""

    def __init__(self, spec: str) -> None:
        self.issues: list[str] = []
        self.consts = {name: _int(v) for name, v in re.findall(r"static let (\w+)(?:: \w+)? = (0x[0-9A-Fa-f_]+|[\d_]+)\n", spec)}
        self.slot_raw = dict(re.findall(r'case (\w+) = "([\w-]+)"', spec))
        self.epochs = [
            (eid, int(a), int(b), title, int(ms))
            for eid, a, b, title, ms in re.findall(
                r'SaveMigrationEpoch\(id: "(\w+)", fromVersion: (\d+), toVersion: (\d+), title: "([^"]*)", budgetMsPerVersion: (\d+)\)', spec
            )
        ]
        self.tunables = [
            (k, _int(v), u, p)
            for k, v, u, p in re.findall(
                r'SaveIntegrityTunable\(key: "(\w+)", value: ([\d_]+), unit: "([^"]*)", provenance: \.(\w+)\)', spec
            )
        ]
        self.rules = [
            (slot, int(order), rot == "true", pre == "true")
            for slot, order, rot, pre in re.findall(
                r"SaveBackupGenerationRule\(slot: \.(\w+), loadOrder: (\d+), rotatesOnEveryCommit: (true|false), writtenBeforeMigration: (true|false)\)",
                spec,
            )
        ]
        self.fixture = [
            (slot, int(schema), _int(played), _int(saved))
            for slot, schema, played, saved in re.findall(
                r"SaveRecoveryFixtureSlot\(slot: \.(\w+), schemaVersion: (\d+), playedMinutes: ([\d_]+), savedAtUnixSec: ([\d_]+)\)", spec
            )
        ]
        self.scenarios = re.findall(
            r'SaveIntegrityScenario\(id: "(S\d\d)", title: "([^"]*)", input: (.+), expectedOutcome: "([^"]*)"\),\n', spec
        )
        self.cases = re.findall(r'SaveIntegrityCanonicalCase\(id: "(K\d\d)", input: (.+), expectedLine: "([^"]*)"\),\n', spec)

    def c(self, name: str) -> int:
        if name not in self.consts:
            raise KeyError(f"constant {name} not found")
        return self.consts[name]

    # -- planner

    def plan(self, source: int, target: int, backup: bool) -> tuple[str, list[tuple[str, int, int, int]], int, int]:
        lo, cur = self.c("minimumSupportedSchemaVersion"), self.c("currentSchemaVersion")
        if target < lo or target > cur:
            return "rejectedInvalidTarget", [], 0, 0
        if source == target:
            return "upToDate", [], 0, 0
        if source < lo:
            return "rejectedUnsupportedLegacy", [], 0, 0
        if source > target:
            return "rejectedNewerVersionRequiresAppUpdate", [], 0, 0
        if not backup:
            return "blockedMissingBackup", [], 0, 0
        steps, budget = [], 0
        for eid, a, b, _title, ms in self.epochs:
            f, t = max(source, a), min(target, b)
            if f >= t:
                continue
            sb = (t - f) * ms + self.c("perStepOverheadMs")
            steps.append((eid, f, t, sb))
            budget += sb
        return "migrate", steps, target - source, budget

    # -- recovery

    def candidates(self, payload: int, faults: list[str]) -> list[dict]:
        out = []
        for (slot, schema, played, saved), fault in zip(self.fixture, faults):
            size = self.c("maxSavePayloadBytes") + 1 if fault == "oversized" else payload
            original = summary(schema, self.slot_raw.get(slot, slot), played, saved, size).encode()
            out.append(
                {
                    "slot": slot,
                    "present": fault != "missing",
                    "header": self.c("requiredHeaderBytes") - 1 if fault == "headerTruncated" else self.c("requiredHeaderBytes"),
                    "bytes": size,
                    "schema": schema,
                    "content": tamper_last_byte(original) if fault == "checksumMismatch" else original,
                    "stored": hex16(fnv1a64(original, self.c("fnvOffsetBasis"), self.c("fnvPrime"))),
                }
            )
        return out

    def verdict(self, cand: dict) -> str:
        if not cand["present"]:
            return "missing"
        if cand["bytes"] > self.c("maxSavePayloadBytes"):
            return "oversized"
        if cand["header"] < self.c("requiredHeaderBytes"):
            return "headerTruncated"
        if hex16(fnv1a64(cand["content"], self.c("fnvOffsetBasis"), self.c("fnvPrime"))) != cand["stored"]:
            return "checksumMismatch"
        return "valid"

    def recover(self, payload: int, faults: list[str]) -> tuple[str, dict | None, list[str]]:
        cands = {c["slot"]: c for c in self.candidates(payload, faults)}
        verdicts, chosen = [], None
        for slot, _order, _rot, _pre in sorted(self.rules, key=lambda r: r[1]):
            cand = cands.get(slot)
            v = self.verdict(cand) if cand else "missing"
            if v == "valid" and chosen is None:
                chosen = cand
            verdicts.append(v)
        if chosen is None:
            return "unrecoverableRequiresRecoveryPrompt", None, verdicts
        outcome = "loadPrimary" if chosen["slot"] == "primary" else "corruptedPrimaryFallbackToBackup"
        return outcome, chosen, verdicts

    # -- conflict

    def hexsum(self, text: str) -> str:
        return hex16(fnv1a64(text.encode(), self.c("fnvOffsetBasis"), self.c("fnvPrime")))

    def conflict(self, local: dict, cloud: dict) -> tuple[str, str | None, list[str], str, str]:
        lh = self.hexsum(summary(local["schema"], "primary", local["played"], local["saved"], local["bytes"]))
        ch = self.hexsum(summary(cloud["schema"], "primary", cloud["played"], cloud["saved"], cloud["bytes"]))
        if lh == ch:
            return "identicalNoOp", None, [], lh, ch
        cur = self.c("currentSchemaVersion")
        if local["schema"] > cur or cloud["schema"] > cur:
            return "conflictAskPlayerKeepBoth", None, ["local", "cloud"], lh, ch
        if local["played"] > cloud["played"] and local["saved"] >= cloud["saved"]:
            return "autoSelectNewer", "local", ["cloud"], lh, ch
        if cloud["played"] > local["played"] and cloud["saved"] >= local["saved"]:
            return "autoSelectNewer", "cloud", ["local"], lh, ch
        return "conflictAskPlayerKeepBoth", None, ["local", "cloud"], lh, ch

    # -- cases

    def outcome(self, inp: tuple) -> str:
        kind = inp[0]
        if kind == "plan":
            return self.plan(*inp[1:])[0]
        if kind == "fnv":
            return self.hexsum(inp[1])
        if kind == "tamper":
            data = inp[1].encode()
            if not data:
                return "tamperNotApplicable"
            b, p = self.c("fnvOffsetBasis"), self.c("fnvPrime")
            return "tamperDetected" if fnv1a64(data, b, p) != fnv1a64(tamper_last_byte(data), b, p) else "tamperMissed"
        if kind == "recovery":
            return self.recover(inp[1], inp[2])[0]
        return self.conflict(inp[1], inp[2])[0]

    def line(self, cid: str, inp: tuple) -> str:
        kind = inp[0]
        b, p = self.c("fnvOffsetBasis"), self.c("fnvPrime")
        if kind == "plan":
            _, source, target, backup = inp
            outcome, steps, hops, budget = self.plan(source, target, backup)
            path = "-" if not steps else ">".join([str(steps[0][1])] + [str(s[2]) for s in steps])
            return (
                f"{cid} plan {source}->{target} backup={'yes' if backup else 'no'} => {outcome} "
                f"steps={len(steps)} hops={hops} budgetMs={budget} path={path}"
            )
        if kind == "fnv":
            return f"{cid} fnv utf8Bytes={len(inp[1].encode())} => {self.hexsum(inp[1])}"
        if kind == "tamper":
            data = inp[1].encode()
            return (
                f"{cid} tamper utf8Bytes={len(data)} base={hex16(fnv1a64(data, b, p))} "
                f"tampered={hex16(fnv1a64(tamper_last_byte(data), b, p))} => {self.outcome(inp)}"
            )
        if kind == "recovery":
            _, payload, faults = inp
            outcome, chosen, verdicts = self.recover(payload, faults)
            slot = self.slot_raw.get(chosen["slot"], chosen["slot"]) if chosen else "-"
            schema = str(chosen["schema"]) if chosen else "-"
            checksum = chosen["stored"] if chosen else "-"
            return (
                f"{cid} recovery bytes={payload} faults={','.join(faults)} => {outcome} slot={slot} "
                f"schema={schema} checksum={checksum} verdicts={','.join(verdicts)}"
            )
        _, local, cloud = inp
        outcome, pick, kept, lh, ch = self.conflict(local, cloud)

        def side(s: dict, h: str) -> str:
            return f"{s['device']}/{s['schema']}/{s['played']}/{s['saved']}/{h}"

        return (
            f"{cid} conflict local={side(local, lh)} cloud={side(cloud, ch)} => {outcome} "
            f"pick={pick or '-'} keep={','.join(kept) if kept else '-'} card={'yes' if outcome == 'conflictAskPlayerKeepBoth' else 'no'}"
        )

    def lines(self) -> list[str]:
        return [self.line(cid, parse_input(raw)) for cid, raw, _ in self.cases]


def _int(text: str) -> int:
    return int(text.replace("_", ""), 0)


SNAPSHOT = re.compile(
    r'SaveDeviceSnapshot\(device: "(\w+)", schemaVersion: ([\d_]+), playedMinutes: ([\d_]+), '
    r"savedAtUnixSec: ([\d_]+), payloadBytes: ([\d_]+)\)"
)


def parse_input(raw: str) -> tuple:
    m = re.fullmatch(r"\.plan\(source: (\d+), target: (\d+), hasPreMigrationBackup: (true|false)\)", raw)
    if m:
        return ("plan", int(m[1]), int(m[2]), m[3] == "true")
    m = re.fullmatch(r'\.(fnv|tamper)\(text: "([^"]*)"\)', raw)
    if m:
        return (m[1], m[2])
    m = re.fullmatch(r"\.recovery\(payloadBytes: ([\d_]+), faults: \[([^\]]*)\]\)", raw)
    if m:
        return ("recovery", _int(m[1]), [f.strip().lstrip(".") for f in m[2].split(",")])
    m = re.fullmatch(r"\.conflict\(local: (SaveDeviceSnapshot\(.*?\)), cloud: (SaveDeviceSnapshot\(.*?\))\)", raw)
    if m:
        sides = []
        for part in (m[1], m[2]):
            s = SNAPSHOT.fullmatch(part)
            if not s:
                raise ValueError(f"unreadable snapshot: {part}")
            sides.append({"device": s[1], "schema": _int(s[2]), "played": _int(s[3]), "saved": _int(s[4]), "bytes": _int(s[5])})
        return ("conflict", sides[0], sides[1])
    raise ValueError(f"unreadable input: {raw}")


# ---------------------------------------------------------------- checks


def strip_comments(swift: str) -> str:
    swift = re.sub(r"/\*.*?\*/", "", swift, flags=re.S)
    return re.sub(r"//[^\n]*", "", swift)


def run_checks(t: dict[str, str], fixtures: list[tuple[int, int]]) -> list[str]:
    issues: list[str] = []
    spec, engine, tests, decision, saved_game = t["spec"], t["engine"], t["tests"], t["decision"], t["saved_game"]
    model = Model(spec)
    try:
        c = model.c
        lo, cur, hops, cap, header = (
            c("minimumSupportedSchemaVersion"),
            c("currentSchemaVersion"),
            c("maxDirectHopCount"),
            c("maxSavePayloadBytes"),
            c("requiredHeaderBytes"),
        )
        basis, prime = c("fnvOffsetBasis"), c("fnvPrime")
    except KeyError as err:
        return [str(err)]

    # bounds
    m = re.search(r"static let currentVersion\s*=\s*(\d+)", saved_game)
    saved_version = int(m[1]) if m else None
    if lo != 1:
        issues.append(f"minimumSupportedSchemaVersion is {lo}, not 1")
    if cur != saved_version:
        issues.append(f"currentSchemaVersion is {cur}, SavedGame.currentVersion is {saved_version}")
    if hops != cur - lo:
        issues.append(f"maxDirectHopCount is {hops}, not {cur - lo}")
    if cap != 32 * 1024 * 1024:
        issues.append(f"maxSavePayloadBytes is {cap}, not 33554432")
    if header != 4 + 4 + 8 + 8:
        issues.append(f"requiredHeaderBytes is {header}, not 24")
    for version, size in fixtures:
        if version > cur or version < lo:
            issues.append(f"SaveFixtures holds version {version}, outside {lo}...{cur}")
        if size > cap:
            issues.append(f"SaveFixtures v{version} is {size} B, over the cap")
    if fixtures and max(v for v, _ in fixtures) != cur:
        issues.append("SaveFixtures has no fixture of the current version")

    # FNV
    if basis != EXPECTED_FNV_BASIS:
        issues.append(f"fnvOffsetBasis is {basis:#x}")
    if prime != EXPECTED_FNV_PRIME:
        issues.append(f"fnvPrime is {prime:#x}")
    for text, want in KNOWN_VECTORS.items():
        if hex16(fnv1a64(text.encode(), basis, prime)) != want:
            issues.append(f"FNV-1a of {text!r} is not {want}")

    # epochs
    if len(model.epochs) != 6:
        issues.append(f"epochs: {len(model.epochs)}, not 6")
    if model.epochs:
        if model.epochs[0][1] != lo:
            issues.append("first epoch does not start at the minimum")
        if model.epochs[-1][2] != cur:
            issues.append("last epoch does not end at the current version")
    for prev, nxt in zip(model.epochs, model.epochs[1:]):
        if prev[2] != nxt[1]:
            issues.append(f"epochs {prev[0]} and {nxt[0]} are not contiguous")
    for eid, a, b, _title, ms in model.epochs:
        if a >= b or ms <= 0:
            issues.append(f"epoch {eid} is empty or has no budget")
    for source in range(lo, cur):
        outcome, steps, h, _ = model.plan(source, cur, True)
        versions = [steps[0][1]] + [s[2] for s in steps] if steps else []
        if outcome != "migrate" or versions != sorted(set(versions)) or versions[0] != source or versions[-1] != cur or h > hops:
            issues.append(f"plan {source}->{cur} is not a strictly rising chain")
            break

    # backup rules and phases
    if [r[0] for r in model.rules] != list(SLOT_ORDER) or [r[1] for r in model.rules] != [0, 1, 2, 3]:
        issues.append("backup rules are not primary, autosave-1, autosave-2, pre-migration-backup in load order 0-3")
    if [r[0] for r in model.rules if r[2]] != ["autosave1", "autosave2"]:
        issues.append("the rotating slots are not autosave-1 and autosave-2")
    if [r[0] for r in model.rules if r[3]] != ["preMigrationBackup"]:
        issues.append("only the pre-migration backup is written before a migration")
    if [f[0] for f in model.fixture] != list(SLOT_ORDER):
        issues.append("recovery fixture is not in slot order")
    if model.slot_raw.get("autosave1") != "autosave-1" or model.slot_raw.get("preMigrationBackup") != "pre-migration-backup":
        issues.append("slot raw values changed")
    phase_block = re.search(r"enum AtomicSavePhase[^{]*\{(.*?)\}", spec, re.S)
    phases = tuple(re.findall(r"case (\w+)", phase_block[1])) if phase_block else ()
    if phases != PHASES:
        issues.append(f"atomic save phases are {phases}")

    # tunables
    tunables = {k: (v, u, p) for k, v, u, p in model.tunables}
    for key, (value, _unit, _prov) in tunables.items():
        if key in model.consts and model.consts[key] != value:
            issues.append(f"tunable {key} is {value}, its constant {model.consts[key]}")
    for key in MUST_BE_GAME_DEFAULT:
        if tunables.get(key, (None, None, None))[2] != "gameDefault":
            issues.append(f"{key} must be gameDefault (not measured on a device)")
    if rot := tunables.get("autosaveRotationLimit"):
        if rot[0] != sum(1 for r in model.rules if r[2]):
            issues.append("autosaveRotationLimit differs from the rotating slots")

    # scenarios and canonical lines
    if len(model.scenarios) != 12 or [s[0] for s in model.scenarios] != [f"S{i:02d}" for i in range(1, 13)]:
        issues.append(f"scenarios are not S01...S12 ({len(model.scenarios)})")
    for sid, _title, raw, want in model.scenarios:
        try:
            got = model.outcome(parse_input(raw))
        except (ValueError, KeyError) as err:
            issues.append(f"{sid}: {err}")
            continue
        if got != want:
            issues.append(f"{sid}: outcome {got}, spec says {want}")
    if len(model.cases) != 16 or [k[0] for k in model.cases] != [f"K{i:02d}" for i in range(1, 17)]:
        issues.append(f"canonical cases are not K01...K16 ({len(model.cases)})")
    lines: list[str] = []
    for cid, raw, want in model.cases:
        try:
            got = model.line(cid, parse_input(raw))
        except (ValueError, KeyError) as err:
            issues.append(f"{cid}: {err}")
            continue
        lines.append(got)
        if got != want:
            issues.append(f"{cid}: spec line differs\n    spec:  {want}\n    audit: {got}")
        if got not in decision:
            issues.append(f"{cid}: the decision does not quote the line")
    digest = hex16(fnv1a64("\n".join(lines).encode(), basis, prime))
    pinned = re.search(r'pinnedCanonicalDigest = "([0-9a-f]{16})"', tests)
    if not pinned or pinned[1] != digest:
        issues.append(f"tests pin digest {pinned[1] if pinned else None}, audit computes {digest}")

    # engine and spec code
    for name, text in (("spec", spec), ("engine", engine)):
        code = strip_comments(text)
        if re.search(r"\b(Double|Float|Float32|Float64|CGFloat|Decimal|NSNumber)\b", code):
            issues.append(f"{name}: a floating-point type")
        imports = re.findall(r"^import (\w+)", text, re.M)
        if imports != ["Foundation"]:
            issues.append(f"{name}: imports {imports}, only Foundation allowed")
    if "&*" not in strip_comments(engine):
        issues.append("engine: FNV-1a without the wrapping multiplication &*")
    if "hash ^= UInt64(byte)" not in engine:
        issues.append("engine: FNV-1a does not xor before multiplying")

    # decision
    if not decision.startswith(HEADING + "\n"):
        issues.append("decision heading differs")
    for word in ("exactMath", "gameDefault", "舊版功能與外部專案查核", "SavedGame.currentVersion", "131"):
        if word not in decision:
            issues.append(f"decision does not mention {word}")
    for key, (_v, _u, prov) in tunables.items():
        if prov == "gameDefault" and key not in decision:
            issues.append(f"decision does not list gameDefault {key}")

    # words kept out
    for name, text in t.items():
        if name == "saved_game":
            continue
        for word in _words():
            if word in text:
                issues.append(f"{name}: holds a word kept out of this repository")
    return issues


def load() -> tuple[dict[str, str], list[tuple[int, int]]]:
    texts = {
        "spec": SPEC.read_text(encoding="utf-8"),
        "engine": ENGINE.read_text(encoding="utf-8"),
        "tests": TESTS.read_text(encoding="utf-8"),
        "decision": DECISION.read_text(encoding="utf-8"),
        "saved_game": SAVED_GAME.read_text(encoding="utf-8"),
        "audit": THIS.read_text(encoding="utf-8"),
    }
    fixtures = []
    for path in sorted(FIXTURES.glob("v*.json")):
        m = re.match(r"v(\d+)-", path.name)
        if m:
            fixtures.append((int(m[1]), path.stat().st_size))
    return texts, fixtures


# ---------------------------------------------------------------- self-test


def mutations(t: dict[str, str]) -> list[tuple[str, str, str, str]]:
    """(name, file, old, new): each must make --check fail.

    `file@pos` replaces at one position, `file!` every occurrence.
    """
    spec = t["spec"]
    out: list[tuple[str, str, str, str]] = []
    model = Model(spec)
    for cid, _raw, line in model.cases:
        out.append((f"line {cid}", "spec", f'expectedLine: "{line}"', f'expectedLine: "{line[:-1]}{"0" if line[-1] != "0" else "1"}"'))
    for sid, _title, _raw, want in model.scenarios:
        old = f'id: "{sid}"'
        pos = spec.index(old)
        tail = spec[pos:].index(f'expectedOutcome: "{want}"') + pos
        out.append((f"scenario {sid}", "spec@" + str(tail), f'expectedOutcome: "{want}"', 'expectedOutcome: "wrong"'))
    for eid, a, b, _title, _ms in model.epochs:
        out.append((f"epoch {eid} from", "spec", f'id: "{eid}", fromVersion: {a},', f'id: "{eid}", fromVersion: {a + 1},'))
        out.append((f"epoch {eid} to", "spec", f'id: "{eid}", fromVersion: {a}, toVersion: {b},', f'id: "{eid}", fromVersion: {a}, toVersion: {b - 1},'))
    out += [
        ("minimum version", "spec", "static let minimumSupportedSchemaVersion = 1\n", "static let minimumSupportedSchemaVersion = 2\n"),
        ("current version", "spec", "static let currentSchemaVersion = 132\n", "static let currentSchemaVersion = 133\n"),
        ("hop count", "spec", "static let maxDirectHopCount = 131\n", "static let maxDirectHopCount = 130\n"),
        ("size cap", "spec", "static let maxSavePayloadBytes = 33_554_432\n", "static let maxSavePayloadBytes = 33_554_433\n"),
        ("header", "spec", "static let requiredHeaderBytes = 24\n", "static let requiredHeaderBytes = 16\n"),
        ("fnv basis", "spec", "0xCBF29CE484222325", "0xCBF29CE484222324"),
        ("fnv prime", "spec", "0x00000100000001B3", "0x00000100000001B5"),
        ("tunable provenance", "spec", 'key: "migrationDegradeDeadlineMs", value: 8_000, unit: "ms", provenance: .gameDefault', 'key: "migrationDegradeDeadlineMs", value: 8_000, unit: "ms", provenance: .exactMath'),
        ("tunable value", "spec", 'key: "maxSavePayloadBytes", value: 33_554_432', 'key: "maxSavePayloadBytes", value: 33_554_431'),
        ("rotation slots", "spec", "slot: .autosave2, loadOrder: 2, rotatesOnEveryCommit: true", "slot: .autosave2, loadOrder: 2, rotatesOnEveryCommit: false"),
        ("load order", "spec", "slot: .autosave1, loadOrder: 1,", "slot: .autosave1, loadOrder: 4,"),
        ("phase order", "spec", "    case rotateBackupGeneration\n    case atomicRenameToLive\n", "    case atomicRenameToLive\n    case rotateBackupGeneration\n"),
        ("slot raw value", "spec", 'case autosave1 = "autosave-1"', 'case autosave1 = "autosave-one"'),
        ("floating point", "engine", "    typealias Registry", "    static let drift: Double = 0\n    typealias Registry"),
        ("wrapping multiply", "engine", "hash = hash &* Registry.fnvPrime", "hash = hash * Registry.fnvPrime"),
        ("extra import", "engine", "import Foundation\n", "import Foundation\nimport GameCore\n"),
        ("digest", "tests", 'pinnedCanonicalDigest = "', 'pinnedCanonicalDigest = "0'),
        ("heading", "decision", "### 1519. App Store 1.0", "### 1520. App Store 1.0"),
        ("decision gameDefault", "decision!", "gameDefault", "game default"),
        ("decision exactMath", "decision!", "exactMath", "exact math"),
        ("decision line", "decision", "K16 conflict", "K16 conflicts"),
        ("saved game version", "saved_game", "static let currentVersion = 132", "static let currentVersion = 133"),
        ("forbidden word", "tests", "import XCTest\n", "import XCTest\n// " + _words()[3] + "\n"),
        ("forbidden word 2", "decision", "\n", "\n" + _words()[1] + "\n"),
    ]
    return out


def apply(t: dict[str, str], key: str, old: str, new: str) -> dict[str, str] | None:
    copy = dict(t)
    if key.endswith("!"):
        key = key[:-1]
        if old not in copy[key]:
            return None
        copy[key] = copy[key].replace(old, new)
        return copy
    if "@" in key:
        key, at = key.split("@")
        pos = int(at)
        text = copy[key]
        if not text.startswith(old, pos):
            return None
        copy[key] = text[:pos] + new + text[pos + len(old):]
        return copy
    if old not in copy[key]:
        return None
    copy[key] = copy[key].replace(old, new, 1)
    return copy


def selftest(t: dict[str, str], fixtures: list[tuple[int, int]]) -> list[str]:
    problems = []
    if run_checks(t, fixtures):
        problems.append("the files as they are do not pass --check")
    muts = mutations(t)
    if len(muts) < 36:
        problems.append(f"only {len(muts)} damages, at least 36 wanted")
    caught = 0
    for name, key, old, new in muts:
        damaged = apply(t, key, old, new)
        if damaged is None:
            problems.append(f"damage {name!r}: text not found")
            continue
        if run_checks(damaged, fixtures):
            caught += 1
        else:
            problems.append(f"damage {name!r} not caught")
    for big in (132, 133):
        oversize = fixtures + [(big, 32 * 1024 * 1024 + 1)]
        if not run_checks(t, oversize):
            problems.append(f"an oversized fixture v{big} is not caught")
        else:
            caught += 1
    if not run_checks(t, fixtures + [(0, 100)]):
        problems.append("a fixture of version 0 is not caught")
    else:
        caught += 1
    print(f"selftest: {caught} of {len(muts) + 3} damages caught")
    return problems


# ---------------------------------------------------------------- main


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--lines", action="store_true")
    args = parser.parse_args()
    texts, fixtures = load()

    if args.lines:
        model = Model(texts["spec"])
        lines = model.lines()
        print("\n".join(lines))
        print("digest", hex16(fnv1a64("\n".join(lines).encode())))
        return 0
    if args.pending:
        model = Model(texts["spec"])
        print("gameDefault numbers not yet measured on a device:")
        for key, value, unit, prov in model.tunables:
            if prov == "gameDefault":
                print(f"  {key} = {value} {unit}")
        for eid, a, b, title, ms in model.epochs:
            print(f"  epoch {eid} v{a}->v{b} ({title}).budgetMsPerVersion = {ms} ms")
        return 0
    if args.selftest:
        problems = selftest(texts, fixtures)
        for p in problems:
            print("FAIL", p)
        print("selftest OK" if not problems else f"selftest: {len(problems)} problem(s)")
        return 1 if problems else 0
    issues = run_checks(texts, fixtures)
    for issue in issues:
        print("FAIL", issue)
    if not issues:
        print(f"check OK: 16 canonical lines, 12 scenarios, 6 epochs, {len(fixtures)} save fixtures within bounds")
    return 1 if issues else 0


if __name__ == "__main__":
    sys.exit(main())
