#!/usr/bin/env python3
"""Decision 1659: static UI hygiene and concurrency anti-regression guard.

Scans Swift sources (excluding test files) without invoking the Swift compiler
or Xcode, enforcing three ratchet-guarded rules:

1. `hardcoded-currency`:
   Scans `RailwayGameApp/**/*.swift` and `Sources/GamePresentation/**/*.swift`
   for currency-formatting calls that hardcode a specific region currency
   (`.twd`, `.jpy`, `.hkd`, `.eur` / `DisplayCurrency.<case>`) instead of
   following `DisplayCurrency.active` or a currency parameter.
2. `hardcoded-a11y-text`:
   Scans `RailwayGameApp/**/*.swift` for `.accessibilityLabel(Text("..."))`
   with an unlabelled string literal, which routes through the OS locale
   (`LocalizedStringKey`) instead of the in-game language (`Text(verbatim: ...)`
   / `language.text(...)` / `L(...)` / `String(...)`).
3. `unprotected-detached-task`:
   Scans `RailwayGameApp/**/*.swift` for `Task.detached` blocks lacking
   cancellation protection (`Task.isCancelled`, `checkCancellation()`, or
   `withTaskCancellationHandler`).

Existing baseline findings on `main` are tracked in `DEFAULT_ALLOWLIST` with
per-file count ceilings (ratchet: counts may only decrease, never increase,
and any newly affected file fails immediately).

Usage (Python 3 standard library only, safe under `python3 -I`):
    python3 -I tools/ui-checks/ui_hygiene_guard.py                  # report only (exit 0)
    python3 -I tools/ui-checks/ui_hygiene_guard.py --check          # exit 1 on regressions
    python3 -I tools/ui-checks/ui_hygiene_guard.py --selftest       # synthetic self-test suite
    python3 -I tools/ui-checks/ui_hygiene_guard.py --baseline       # emit current baseline JSON
    python3 -I tools/ui-checks/ui_hygiene_guard.py --baseline F --check
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import sys
import tempfile
from typing import Iterable, Mapping, Sequence

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]

RULE_CURRENCY = "hardcoded-currency"
RULE_A11Y_TEXT = "hardcoded-a11y-text"
RULE_DETACHED_TASK = "unprotected-detached-task"
ALL_RULES = (RULE_CURRENCY, RULE_A11Y_TEXT, RULE_DETACHED_TASK)

CURRENCY_SCAN_DIRS = ("RailwayGameApp", "Sources/GamePresentation")
APP_SCAN_DIRS = ("RailwayGameApp",)

SKIP_DIR_NAMES = frozenset({
    ".build",
    ".git",
    "__pycache__",
    "DerivedData",
    "node_modules",
    "Tests",
    "UITests",
})

MONEY_FORMAT_METHODS = (
    "moneyText",
    "wholeText",
    "signedText",
    "centsText",
    "compactText",
    "compactTextWithReference",
    "moneyTextWithReference",
    "roundText",
    "usDollarReferenceText",
    "shortfallTexts",
    "currencyNoteText",
    "shortMoney",
    "cashText",
)

MONEY_CALL_RE = re.compile(
    r"\b(?P<method>" + "|".join(MONEY_FORMAT_METHODS) + r")\s*\("
)
HARDCODED_CURRENCY_ARG_RE = re.compile(
    r"^(?P<label>in|currency)\s*:\s*(?P<value>.+)$",
    re.DOTALL,
)
HARDCODED_CURRENCY_VALUE_RE = re.compile(
    r"^(?:DisplayCurrency\s*)?\.\s*(?P<case>twd|jpy|hkd|eur)$"
)

A11Y_LABEL_RE = re.compile(r"\.\s*accessibilityLabel\s*\(")
TEXT_CALL_RE = re.compile(r"\bText\s*\(")
RAW_OR_QUOTED_LITERAL_RE = re.compile(r'^#*"')

TASK_DETACHED_RE = re.compile(r"\bTask(?:\s*<[^>]+>)?\s*\.\s*detached\b")
CANCEL_IN_BODY_RE = re.compile(
    r"\bTask\s*\.\s*isCancelled\b|\bcheckCancellation\s*\(|\bwithTaskCancellationHandler\b"
)
CANCEL_HANDLER_RE = re.compile(r"\bwithTaskCancellationHandler\b")
DOT_VALUE_RE = re.compile(r"^\s*\.\s*value\b")


@dataclass(frozen=True)
class Finding:
    rule: str
    path: str
    line: int
    column: int
    snippet: str
    detail: str


@dataclass(frozen=True)
class AllowlistEntry:
    max_count: int
    note: str = ""


@dataclass(frozen=True)
class Evaluation:
    counts: dict[str, dict[str, int]]
    violations: list[tuple[str, str, int, int, list[Finding]]]
    tighten: list[tuple[str, str, int, int, str]]


# Per-file ratchet ceilings for known pre-existing occurrences on main.
# Counts may only go down; adding a new file or exceeding any ceiling fails `--check`.
DEFAULT_ALLOWLIST: dict[str, dict[str, AllowlistEntry]] = {
    RULE_CURRENCY: {
        "Sources/GamePresentation/MapAlerts.swift": AllowlistEntry(
            1,
            "Explicit fallback when whole-yen rounding hides a sub-yen shortfall (.centsText(in: .twd))",
        ),
        "Sources/GamePresentation/TrackClosureBusBridgeAdvisor.swift": AllowlistEntry(
            1,
            "Temporary: hardcoded .moneyText(in: .twd) in settlementText; remove once Decision 1655 lands",
        ),
    },
    RULE_A11Y_TEXT: {
        "RailwayGameApp/Views/LinesPanel.swift": AllowlistEntry(
            2,
            "Legacy system-locale accessibilityLabel Text literals (lines 2601 ternary & 4735)",
        ),
        "RailwayGameApp/Views/MiniMapView.swift": AllowlistEntry(
            1,
            "Temporary: collapsedButton uses Text(\"Overview Map\"); tighten to 0 once localized via language.text",
        ),
    },
    RULE_DETACHED_TASK: {
        "RailwayGameApp/App/FrameTimeRecorder.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/App/MapPackDownloader.swift": AllowlistEntry(5, "Legacy baseline"),
        "RailwayGameApp/Views/AmbientModeView.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/EconomyPanel.swift": AllowlistEntry(
            1,
            "Temporary: corridorCompetitionInsight Task.detached lacks cancellation handler",
        ),
        "RailwayGameApp/Views/FrameTimeBenchView.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/LoadChartViews.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/Map3D/Map3DPhotoMode.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift": AllowlistEntry(
            1,
            "Temporary: MiniMap rebuild Task.detached lacks cancellation handler",
        ),
        "RailwayGameApp/Views/Map3D/Map3DSceneStreaming.swift": AllowlistEntry(3, "Legacy baseline"),
        "RailwayGameApp/Views/Map3D/Map3DTrainFeed.swift": AllowlistEntry(2, "Legacy baseline"),
        "RailwayGameApp/Views/MapView.swift": AllowlistEntry(9, "Legacy baseline"),
        "RailwayGameApp/Views/NetworkFlowSheet.swift": AllowlistEntry(
            3,
            "Legacy baseline + TrackClosureBusBridgeAdvisor Task.detached lacking cancellation handler",
        ),
        "RailwayGameApp/Views/PostcardView.swift": AllowlistEntry(2, "Legacy baseline"),
        "RailwayGameApp/Views/SettingsView.swift": AllowlistEntry(2, "Legacy baseline"),
        "RailwayGameApp/Views/SharedNetworkViews.swift": AllowlistEntry(2, "Legacy baseline"),
        "RailwayGameApp/Views/StationPairDrawer.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/StationPanel.swift": AllowlistEntry(2, "Legacy baseline"),
        "RailwayGameApp/Views/StationStampPassportView.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/TrainControls.swift": AllowlistEntry(
            1,
            "Temporary: FreightTonnageShuntingAdvisor Task.detached lacks cancellation handler",
        ),
        "RailwayGameApp/Views/TrainPortraitView.swift": AllowlistEntry(1, "Legacy baseline"),
        "RailwayGameApp/Views/TrainRosterView.swift": AllowlistEntry(1, "Legacy baseline"),
    },
}


# ---------------------------------------------------------------- Swift lexer


def mask_swift(source: str) -> str:
    """Return a same-length string with Swift comments and string bodies masked.

    - Line comments (`// ...`) and nested block comments (`/* ... */`) are
      replaced with spaces while preserving `\\n`.
    - String literals (`"..."`, `\"\"\"...\"\"\"`, `#*"..."#*`, `#*\"\"\"...\"\"\"#*`)
      keep their opening/closing quote delimiters so literal presence stays
      detectable, while masking their non-interpolated character payloads.
    - Code inside Swift string interpolations (`\\(...)` / `\\#(...)`) remains
      unmasked so embedded calls are still audited.
    """
    out = list(source)
    length = len(source)

    def blank(start: int, end: int) -> None:
        for idx in range(start, end):
            if out[idx] != "\n":
                out[idx] = " "

    def scan_code(pos: int, stop_on_rparen: bool = False) -> int:
        paren_depth = 0
        while pos < length:
            ch = source[pos]
            if stop_on_rparen:
                if ch == "(":
                    paren_depth += 1
                    pos += 1
                    continue
                if ch == ")":
                    if paren_depth == 0:
                        return pos + 1
                    paren_depth -= 1
                    pos += 1
                    continue

            # Line comment
            if ch == "/" and pos + 1 < length and source[pos + 1] == "/":
                start = pos
                pos += 2
                while pos < length and source[pos] != "\n":
                    pos += 1
                blank(start, pos)
                continue

            # Nested block comment
            if ch == "/" and pos + 1 < length and source[pos + 1] == "*":
                start = pos
                depth = 1
                pos += 2
                while pos < length and depth > 0:
                    if source[pos] == "/" and pos + 1 < length and source[pos + 1] == "*":
                        depth += 1
                        pos += 2
                    elif source[pos] == "*" and pos + 1 < length and source[pos + 1] == "/":
                        depth -= 1
                        pos += 2
                    else:
                        pos += 1
                blank(start, pos)
                continue

            # String literal (regular, multiline, or extended raw #*"..."#*)
            if ch == "#" or ch == '"':
                quote_pos = pos
                while quote_pos < length and source[quote_pos] == "#":
                    quote_pos += 1
                hashes = quote_pos - pos
                if quote_pos < length and source[quote_pos] == '"':
                    multiline = source.startswith('"""', quote_pos)
                    open_len = 3 if multiline else 1
                    close_delim = ('"""' if multiline else '"') + ("#" * hashes)
                    interp_prefix = "\\" + ("#" * hashes) + "("
                    escape_prefix = "\\" + ("#" * hashes)
                    pos = quote_pos + open_len
                    while pos < length:
                        if source.startswith(close_delim, pos):
                            pos += len(close_delim)
                            break
                        if source.startswith(interp_prefix, pos):
                            blank(pos, pos + len(interp_prefix))
                            pos = scan_code(pos + len(interp_prefix), stop_on_rparen=True)
                            if pos - 1 < length and source[pos - 1] == ")":
                                out[pos - 1] = " "
                            continue
                        if source.startswith(escape_prefix, pos) and pos + len(escape_prefix) < length:
                            end_esc = pos + len(escape_prefix) + 1
                            blank(pos, end_esc)
                            pos = end_esc
                            continue
                        if not multiline and source[pos] == "\n":
                            pos += 1
                            break
                        if out[pos] != "\n":
                            out[pos] = " "
                        pos += 1
                    continue
                if hashes > 0:
                    pos = quote_pos
                    continue

            pos += 1
        return pos

    scan_code(0)
    return "".join(out)


def find_matching(text: str, open_idx: int, open_ch: str, close_ch: str) -> int:
    depth = 0
    for idx in range(open_idx, len(text)):
        ch = text[idx]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return idx
    return -1


def split_top_level_args(arg_text: str) -> list[str]:
    """Split a masked Swift argument list on top-level commas."""
    parts: list[str] = []
    start = 0
    paren = bracket = brace = 0
    for idx, ch in enumerate(arg_text):
        if ch == "(":
            paren += 1
        elif ch == ")":
            paren = max(0, paren - 1)
        elif ch == "[":
            bracket += 1
        elif ch == "]":
            bracket = max(0, bracket - 1)
        elif ch == "{":
            brace += 1
        elif ch == "}":
            brace = max(0, brace - 1)
        elif ch == "," and paren == 0 and bracket == 0 and brace == 0:
            parts.append(arg_text[start:idx])
            start = idx + 1
    parts.append(arg_text[start:])
    return parts


def unwrap_outer_parens(expr: str) -> str:
    text = expr.strip()
    while text.startswith("(") and text.endswith(")"):
        if find_matching(text, 0, "(", ")") == len(text) - 1:
            text = text[1:-1].strip()
        else:
            break
    return text


def line_and_col(source: str, offset: int) -> tuple[int, int]:
    line = source.count("\n", 0, offset) + 1
    last_nl = source.rfind("\n", 0, offset)
    col = offset - last_nl
    return line, col


def compact_snippet(source: str, start: int, end: int, limit: int = 120) -> str:
    raw = " ".join(source[start:end].split())
    if len(raw) > limit:
        return raw[: limit - 1] + "…"
    return raw


def preceding_keyword(masked: str, offset: int) -> str:
    pos = offset - 1
    while pos >= 0 and masked[pos].isspace():
        pos -= 1
    end = pos + 1
    while pos >= 0 and (masked[pos].isalnum() or masked[pos] == "_"):
        pos -= 1
    return masked[pos + 1 : end]


# ---------------------------------------------------------------- File walking


def is_test_swift_path(relative_posix: str) -> bool:
    parts = relative_posix.split("/")
    if any(part in ("Tests", "UITests") for part in parts[:-1]):
        return True
    name = parts[-1]
    return name.endswith(("Tests.swift", "Test.swift"))


def iter_swift_files(root: Path, subdirs: Sequence[str]) -> Iterable[tuple[str, Path]]:
    seen: set[str] = set()
    for sub in subdirs:
        base = root / sub
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            if not path.is_file() or path.is_symlink():
                continue
            rel = path.relative_to(root).as_posix()
            if rel in seen:
                continue
            parts = set(path.relative_to(root).parts[:-1])
            if parts & SKIP_DIR_NAMES:
                continue
            if is_test_swift_path(rel):
                continue
            seen.add(rel)
            yield rel, path


# ---------------------------------------------------------------- Rule scanners


def scan_hardcoded_currency(rel: str, source: str, masked: str) -> list[Finding]:
    findings: list[Finding] = []
    for match in MONEY_CALL_RE.finditer(masked):
        if preceding_keyword(masked, match.start()) == "func":
            continue
        open_paren = match.end() - 1
        close_paren = find_matching(masked, open_paren, "(", ")")
        if close_paren == -1:
            continue
        args_masked = masked[open_paren + 1 : close_paren]
        for arg in split_top_level_args(args_masked):
            arg_match = HARDCODED_CURRENCY_ARG_RE.match(arg.strip())
            if not arg_match:
                continue
            value = unwrap_outer_parens(arg_match.group("value"))
            val_match = HARDCODED_CURRENCY_VALUE_RE.match(value)
            if not val_match:
                continue
            line, col = line_and_col(source, match.start())
            method = match.group("method")
            case_name = val_match.group("case")
            findings.append(
                Finding(
                    rule=RULE_CURRENCY,
                    path=rel,
                    line=line,
                    column=col,
                    snippet=compact_snippet(source, match.start(), close_paren + 1),
                    detail=(
                        f"{method} hardcodes currency '.{case_name}' instead of "
                        "DisplayCurrency.active or a currency variable"
                    ),
                )
            )
            break
    return findings


def scan_hardcoded_a11y_text(rel: str, source: str, masked: str) -> list[Finding]:
    findings: list[Finding] = []
    for match in A11Y_LABEL_RE.finditer(masked):
        open_paren = match.end() - 1
        close_paren = find_matching(masked, open_paren, "(", ")")
        if close_paren == -1:
            continue
        inner_start = open_paren + 1
        inner_masked = masked[inner_start:close_paren]
        for text_match in TEXT_CALL_RE.finditer(inner_masked):
            text_open = inner_start + text_match.end() - 1
            text_close = find_matching(masked, text_open, "(", ")")
            if text_close == -1 or text_close > close_paren:
                continue
            text_args = split_top_level_args(masked[text_open + 1 : text_close])
            if not text_args:
                continue
            first_arg = text_args[0].lstrip()
            if not RAW_OR_QUOTED_LITERAL_RE.match(first_arg):
                continue
            line, col = line_and_col(source, match.start())
            findings.append(
                Finding(
                    rule=RULE_A11Y_TEXT,
                    path=rel,
                    line=line,
                    column=col,
                    snippet=compact_snippet(source, match.start(), close_paren + 1),
                    detail=(
                        "accessibilityLabel(Text(\"...\")) uses OS LocalizedStringKey "
                        "instead of in-game language (Text(verbatim: language.text(...)) / L(...))"
                    ),
                )
            )
            break
    return findings


def _slice_before_detached(masked: str, end_pos: int, max_lines: int = 5) -> str:
    """Look back up to `max_lines` lines within at most one enclosing block."""
    brace_exits = 0
    lines_seen = 0
    idx = end_pos - 1
    while idx >= 0:
        ch = masked[idx]
        if ch == "}":
            brace_exits -= 1
        elif ch == "{":
            brace_exits += 1
            if brace_exits > 1:
                break
        elif ch == "\n":
            lines_seen += 1
            if lines_seen >= max_lines:
                break
        idx -= 1
    chunk = masked[idx + 1 : end_pos]
    # Stop if another Task.detached appeared in the lookback chunk.
    last_other = chunk.rfind("Task.detached")
    if last_other != -1:
        chunk = chunk[last_other + len("Task.detached") :]
    return chunk


def _slice_after_detached(masked: str, start_pos: int, max_lines: int = 15) -> str:
    """Look ahead in the same enclosing block until scope end or next Task.detached."""
    depth = 0
    lines_seen = 0
    length = len(masked)
    idx = start_pos
    while idx < length:
        ch = masked[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            if depth == 0:
                break
            depth -= 1
        elif ch == "\n":
            lines_seen += 1
            if lines_seen >= max_lines and depth == 0:
                break
        if depth == 0 and masked.startswith("Task.detached", idx):
            break
        idx += 1
    return masked[start_pos:idx]


def scan_unprotected_detached_tasks(rel: str, source: str, masked: str) -> list[Finding]:
    findings: list[Finding] = []
    length = len(masked)
    for match in TASK_DETACHED_RE.finditer(masked):
        idx = match.end()
        while idx < length and masked[idx].isspace():
            idx += 1

        brace_open = -1
        call_end = -1
        if idx < length and masked[idx] == "(":
            paren_close = find_matching(masked, idx, "(", ")")
            if paren_close == -1:
                continue
            inside_brace = masked.find("{", idx, paren_close)
            if inside_brace != -1:
                brace_open = inside_brace
                call_end = paren_close
            else:
                after_paren = paren_close + 1
                while after_paren < length and masked[after_paren].isspace():
                    after_paren += 1
                if after_paren < length and masked[after_paren] == "{":
                    brace_open = after_paren
        elif idx < length and masked[idx] == "{":
            brace_open = idx

        if brace_open == -1:
            continue
        brace_close = find_matching(masked, brace_open, "{", "}")
        if brace_close == -1:
            continue
        if call_end == -1:
            call_end = brace_close

        body = masked[brace_open : brace_close + 1]
        if CANCEL_IN_BODY_RE.search(body):
            continue

        before = _slice_before_detached(masked, match.start(), max_lines=5)
        if CANCEL_HANDLER_RE.search(before):
            continue

        # Only when a detached task keeps a Task handle (i.e. NOT immediately
        # chained with `.value`) can a following `withTaskCancellationHandler`
        # cancel that detached task.
        tail = masked[call_end + 1 :]
        chained_value = bool(DOT_VALUE_RE.match(tail))
        if not chained_value:
            after = _slice_after_detached(masked, call_end + 1, max_lines=15)
            if CANCEL_HANDLER_RE.search(after):
                continue

        line, col = line_and_col(source, match.start())
        line_end = source.find("\n", match.start())
        if line_end == -1:
            line_end = len(source)
        findings.append(
            Finding(
                rule=RULE_DETACHED_TASK,
                path=rel,
                line=line,
                column=col,
                snippet=compact_snippet(source, match.start(), line_end),
                detail=(
                    "Task.detached lacks Task.isCancelled / checkCancellation() "
                    "inside its body and is not wired to withTaskCancellationHandler"
                ),
            )
        )
    return findings


def scan_repository(root: Path) -> list[Finding]:
    """Scan the repository at `root` and return all findings in deterministic order."""
    findings: list[Finding] = []
    source_cache: dict[str, str] = {}
    masked_cache: dict[str, str] = {}

    def read_source(rel: str, path: Path) -> str:
        text = source_cache.get(rel)
        if text is None:
            text = path.read_text(encoding="utf-8")
            source_cache[rel] = text
        return text

    def read_masked(rel: str, source: str) -> str:
        masked = masked_cache.get(rel)
        if masked is None:
            masked = mask_swift(source)
            masked_cache[rel] = masked
        return masked

    for rel, path in iter_swift_files(root, CURRENCY_SCAN_DIRS):
        source = read_source(rel, path)
        if MONEY_CALL_RE.search(source):
            findings.extend(scan_hardcoded_currency(rel, source, read_masked(rel, source)))

    for rel, path in iter_swift_files(root, APP_SCAN_DIRS):
        source = read_source(rel, path)
        need_a11y = bool(A11Y_LABEL_RE.search(source))
        need_detached = bool(TASK_DETACHED_RE.search(source))
        if not (need_a11y or need_detached):
            continue
        masked = read_masked(rel, source)
        if need_a11y:
            findings.extend(scan_hardcoded_a11y_text(rel, source, masked))
        if need_detached:
            findings.extend(scan_unprotected_detached_tasks(rel, source, masked))

    findings.sort(key=lambda item: (ALL_RULES.index(item.rule), item.path, item.line, item.column))
    return findings


# ---------------------------------------------------------------- Ratchet & baseline


def evaluate_findings(
    findings: Sequence[Finding],
    allowlist: Mapping[str, Mapping[str, AllowlistEntry]] = DEFAULT_ALLOWLIST,
) -> Evaluation:
    grouped: dict[str, dict[str, list[Finding]]] = {rule: {} for rule in ALL_RULES}
    for item in findings:
        grouped[item.rule].setdefault(item.path, []).append(item)

    counts: dict[str, dict[str, int]] = {
        rule: {path: len(items) for path, items in sorted(by_path.items())}
        for rule, by_path in grouped.items()
    }

    violations: list[tuple[str, str, int, int, list[Finding]]] = []
    tighten: list[tuple[str, str, int, int, str]] = []

    for rule in ALL_RULES:
        rule_allow = allowlist.get(rule, {})
        all_paths = sorted(set(counts[rule]) | set(rule_allow))
        for path in all_paths:
            actual = counts[rule].get(path, 0)
            entry = rule_allow.get(path)
            allowed = entry.max_count if entry is not None else 0
            if actual > allowed:
                violations.append((rule, path, actual, allowed, grouped[rule][path]))
            elif actual < allowed:
                note = entry.note if entry is not None else ""
                tighten.append((rule, path, actual, allowed, note))

    return Evaluation(counts=counts, violations=violations, tighten=tighten)


def build_baseline_payload(findings: Sequence[Finding]) -> dict[str, object]:
    rules_map: dict[str, dict[str, int]] = {rule: {} for rule in ALL_RULES}
    for item in findings:
        bucket = rules_map[item.rule]
        bucket[item.path] = bucket.get(item.path, 0) + 1
    return {
        "schemaVersion": 1,
        "rules": {
            rule: dict(sorted(rules_map[rule].items()))
            for rule in ALL_RULES
        },
    }


def load_baseline_file(path: Path) -> dict[str, dict[str, AllowlistEntry]]:
    raw = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(raw, dict) or not isinstance(raw.get("rules"), dict):
        raise ValueError(f"{path}: expected JSON object with a 'rules' mapping")
    parsed: dict[str, dict[str, AllowlistEntry]] = {rule: {} for rule in ALL_RULES}
    for rule, entries in raw["rules"].items():
        if rule not in parsed:
            raise ValueError(f"{path}: unknown rule {rule!r}")
        if not isinstance(entries, dict):
            raise ValueError(f"{path}: rule {rule!r} must map file paths to counts")
        for rel, spec in entries.items():
            if isinstance(spec, int) and not isinstance(spec, bool) and spec >= 0:
                parsed[rule][rel] = AllowlistEntry(spec)
            elif isinstance(spec, dict) and isinstance(spec.get("max"), int) and spec["max"] >= 0:
                parsed[rule][rel] = AllowlistEntry(spec["max"], str(spec.get("note", "")))
            else:
                raise ValueError(f"{path}: invalid ceiling for {rule}:{rel!r}: {spec!r}")
    return parsed


def format_report(evaluation: Evaluation, *, check_mode: bool, strict_ratchet: bool) -> str:
    lines: list[str] = ["ui_hygiene_guard summary (Decision 1659):"]
    for rule in ALL_RULES:
        total = sum(evaluation.counts[rule].values())
        files = len(evaluation.counts[rule])
        lines.append(f"  - {rule}: {total} finding(s) across {files} file(s)")

    if evaluation.violations:
        lines.append("")
        lines.append(f"FAIL: {len(evaluation.violations)} file(s) exceeded ratchet ceiling:")
        for rule, path, actual, allowed, items in evaluation.violations:
            lines.append(f"  [{rule}] {path}: found {actual}, allowed {allowed}")
            for item in items:
                lines.append(f"    - line {item.line}:{item.column}: {item.snippet}")
                lines.append(f"      {item.detail}")
    else:
        lines.append("")
        status = "PASS" if check_mode else "OK"
        lines.append(f"{status}: 0 regressions above ratchet ceilings.")

    if evaluation.tighten:
        lines.append("")
        tag = "FAIL (strict-ratchet)" if strict_ratchet else "NOTE (ratchet-tighten)"
        lines.append(
            f"{tag}: {len(evaluation.tighten)} allowlist entry/entries can be tightened:"
        )
        for rule, path, actual, allowed, note in evaluation.tighten:
            suffix = f" ({note})" if note else ""
            lines.append(f"  [{rule}] {path}: actual {actual} < allowed {allowed}{suffix}")

    return "\n".join(lines)


# ---------------------------------------------------------------- Self-test


def _write_tree(root: Path, files: Mapping[str, str]) -> None:
    for rel, content in files.items():
        target = root / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")


def selftest() -> bool:
    """Inject violating and compliant samples into temporary trees and verify 100% accuracy."""
    cases: list[tuple[str, bool, str]] = []

    def check_case(name: str, condition: bool, detail: str = "") -> None:
        cases.append((name, condition, detail))

    # 1. Rule 1: hardcoded currency violations vs compliant calls, comments, strings, tests
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp)
        _write_tree(
            tree,
            {
                "Sources/GamePresentation/BadCurrency.swift": """
import GameCore
struct BadCurrency {
    func bad(price: Money, language: DisplayLanguage) -> [String] {
        let a = price.moneyText(in: .twd)
        let b = price.moneyText(in: DisplayCurrency.jpy)
        let c = price.compactText(in: language, currency: .hkd)
        let d = price.centsText(
            in: .eur
        )
        let e = "Cost: \\(price.wholeText(in: .twd))"
        let f = price.signedText(in: (.jpy))
        return [a, b, c, d, e, f]
    }
}
""",
                "Sources/GamePresentation/GoodCurrency.swift": """
import GameCore
struct GoodCurrency {
    func moneyText(in currency: DisplayCurrency) -> String { "" }
    func good(price: Money, language: DisplayLanguage, currency: DisplayCurrency) -> [String] {
        // price.moneyText(in: .twd)
        /* nested /* comment price.moneyText(in: .jpy) */ still comment .centsText(in: .hkd) */
        let literal = "price.moneyText(in: .twd) and .compactText(in: language, currency: .eur)"
        let a = price.moneyText
        let b = price.moneyText(in: .active)
        let c = price.moneyText(in: currency)
        let d = price.compactText(in: language, currency: DisplayCurrency.active)
        let e = price.centsText(in: currency)
        return [literal, a, b, c, d, e]
    }
}
""",
                "RailwayGameApp/UITests/CurrencyUITests.swift": """
let ignoredInUITest = price.moneyText(in: .twd)
""",
                "Sources/GamePresentation/CurrencyHelperTests.swift": """
let ignoredInUnitTest = price.moneyText(in: .jpy)
""",
            },
        )
        found = scan_repository(tree)
        bad_lines = [f.line for f in found if f.rule == RULE_CURRENCY and f.path.endswith("BadCurrency.swift")]
        good_hits = [f for f in found if f.rule == RULE_CURRENCY and not f.path.endswith("BadCurrency.swift")]
        check_case(
            "currency: catches 6 hardcoded variants",
            len(bad_lines) == 6,
            f"lines={bad_lines}",
        )
        check_case(
            "currency: 0 false positives on compliant code, comments, strings, tests",
            len(good_hits) == 0,
            f"unexpected={good_hits}",
        )

    # 2. Rule 2: hardcoded system-locale .accessibilityLabel(Text("..."))
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp)
        _write_tree(
            tree,
            {
                "RailwayGameApp/Views/BadA11y.swift": '''
import SwiftUI
struct BadA11y: View {
    let count = 3
    var body: some View {
        VStack {
            Text("x").accessibilityLabel(Text("Overview Map"))
            Text("y").accessibilityLabel(
                Text(
                    "Show on Map First",
                    comment: "button"
                )
            )
            Text("z").accessibilityLabel(Text("""
                Multiline label
                """))
            Text("w").accessibilityLabel(Text(#"Raw Label"#))
            Text("q").accessibilityLabel(Text("Items: \\(count)"))
            Text("t").accessibilityLabel(count > 0 ? Text("Has Items") : Text("Empty"))
        }
    }
}
''',
                "RailwayGameApp/Views/GoodA11y.swift": '''
import SwiftUI
struct GoodA11y: View {
    let title = "Map"
    var body: some View {
        // .accessibilityLabel(Text("Commented out"))
        let doc = ".accessibilityLabel(Text(\\"In a string\\"))"
        return VStack {
            Text(doc).accessibilityLabel(Text(verbatim: language.text("Overview Map", "小地圖")))
            Text("a").accessibilityLabel(Text(verbatim: "Overview Map"))
            Text("b").accessibilityLabel(Text(L("overview.map")))
            Text("c").accessibilityLabel(Text(String(title)))
            Text("d").accessibilityLabel(Text(title))
        }
    }
}
''',
                "RailwayGameApp/UITests/A11yUITests.swift": '''
let ignored = view.accessibilityLabel(Text("Test Label"))
''',
            },
        )
        found = scan_repository(tree)
        bad_hits = [f for f in found if f.rule == RULE_A11Y_TEXT and f.path.endswith("BadA11y.swift")]
        good_hits = [f for f in found if f.rule == RULE_A11Y_TEXT and not f.path.endswith("BadA11y.swift")]
        check_case(
            "a11y: catches 6 unlocalized Text literal variants (including ternary)",
            len(bad_hits) == 6,
            f"count={len(bad_hits)}",
        )
        check_case(
            "a11y: 0 false positives on verbatim/L/String/comments/strings/tests",
            len(good_hits) == 0,
            f"unexpected={good_hits}",
        )

    # 3. Rule 3: unprotected Task.detached vs cancellation-protected patterns
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp)
        _write_tree(
            tree,
            {
                "RailwayGameApp/Views/BadDetached.swift": """
func bareValue() async {
    let result = await Task.detached(priority: .userInitiated) {
        heavyWork()
    }.value
    guard !Task.isCancelled else { return }
    use(result)
}

func bareFireAndForget() {
    Task.detached {
        heavyWork()
    }
}

func bareValueFollowedByUnrelatedHandler() async {
    let first = await Task.detached(priority: .utility) {
        heavyWork()
    }.value
    let second = Task.detached(priority: .utility) {
        guard !Task.isCancelled else { return 0 }
        return heavyWork()
    }
    _ = await withTaskCancellationHandler {
        await second.value
    } onCancel: {
        second.cancel()
    }
    use(first)
}
""",
                "RailwayGameApp/Views/GoodDetached.swift": """
func withBodyIsCancelled() async {
    let res = await Task.detached(priority: .userInitiated) {
        guard !Task.isCancelled else { return 0 }
        return heavyWork()
    }.value
    use(res)
}

func withBodyCheckCancellation() async throws {
    let res = try await Task.detached {
        try Task.checkCancellation()
        return heavyWork()
    }.value
    use(res)
}

func withTrailingCancellationHandler() async {
    let handle = Task.detached(priority: .userInitiated) {
        heavyWork()
    }
    let res = await withTaskCancellationHandler {
        await handle.value
    } onCancel: {
        handle.cancel()
    }
    use(res)
}

func withOuterCancellationHandler() async {
    await withTaskCancellationHandler {
        await Task.detached(priority: .utility) {
            heavyWork()
        }.value
    } onCancel: { }
}

func inCommentsAndStrings() {
    // Task.detached { heavyWork() }
    /* Task.detached { heavyWork() } */
    let s = "Task.detached { heavyWork() }"
    use(s)
}
""",
            },
        )
        found = scan_repository(tree)
        bad_hits = [f for f in found if f.rule == RULE_DETACHED_TASK and f.path.endswith("BadDetached.swift")]
        good_hits = [f for f in found if f.rule == RULE_DETACHED_TASK and not f.path.endswith("BadDetached.swift")]
        check_case(
            "detached: catches 3 unprotected patterns (including post-.value check and unrelated handler)",
            len(bad_hits) == 3,
            f"lines={[h.line for h in bad_hits]}",
        )
        check_case(
            "detached: 0 false positives on protected patterns, comments, strings",
            len(good_hits) == 0,
            f"unexpected={good_hits}",
        )

    # 4. Ratchet evaluation & baseline round-trip
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp)
        _write_tree(
            tree,
            {
                "Sources/GamePresentation/Legacy.swift": "let a = m.moneyText(in: .twd)\n",
                "RailwayGameApp/Views/LegacyView.swift": "let v = x.accessibilityLabel(Text(\"Old\"))\n",
            },
        )
        findings = scan_repository(tree)
        baseline_path = tree / "baseline.json"
        baseline_path.write_text(json.dumps(build_baseline_payload(findings), indent=2), encoding="utf-8")
        loaded = load_baseline_file(baseline_path)
        ev_equal = evaluate_findings(findings, loaded)
        check_case(
            "ratchet: exact baseline match passes with 0 violations and 0 tighten notes",
            not ev_equal.violations and not ev_equal.tighten,
            f"violations={ev_equal.violations}, tighten={ev_equal.tighten}",
        )

        # Tighten: remove one legacy finding -> passes normal check, flagged by strict-ratchet
        (tree / "Sources/GamePresentation/Legacy.swift").write_text("let a = m.moneyText\n", encoding="utf-8")
        ev_reduced = evaluate_findings(scan_repository(tree), loaded)
        check_case(
            "ratchet: reducing findings passes normal check and reports tighten opportunity",
            not ev_reduced.violations and len(ev_reduced.tighten) == 1,
            f"violations={ev_reduced.violations}, tighten={ev_reduced.tighten}",
        )

        # Regression: add a new violation in a new file -> fails check
        (tree / "Sources/GamePresentation/NewFile.swift").write_text("let b = m.moneyText(in: .jpy)\n", encoding="utf-8")
        ev_regressed = evaluate_findings(scan_repository(tree), loaded)
        check_case(
            "ratchet: new violation in new file triggers failure",
            len(ev_regressed.violations) == 1 and ev_regressed.violations[0][1].endswith("NewFile.swift"),
            f"violations={ev_regressed.violations}",
        )

        # Regression: exceed ceiling in allowlisted file -> fails check
        (tree / "RailwayGameApp/Views/LegacyView.swift").write_text(
            'let v = x.accessibilityLabel(Text("Old"))\nlet w = y.accessibilityLabel(Text("New"))\n',
            encoding="utf-8",
        )
        ev_exceed = evaluate_findings(scan_repository(tree), loaded)
        exceed_paths = {v[1] for v in ev_exceed.violations}
        check_case(
            "ratchet: exceeding ceiling in allowlisted file triggers failure",
            "RailwayGameApp/Views/LegacyView.swift" in exceed_paths,
            f"exceed_paths={exceed_paths}",
        )

    # 5. Hygiene check on this tool's own source using shared tools/audit_hygiene.py
    tools_dir = str(ROOT / "tools")
    if tools_dir not in sys.path:
        sys.path.insert(0, tools_dir)
    import audit_hygiene  # noqa: E402

    own_source = Path(__file__).read_text(encoding="utf-8")
    check_case(
        "hygiene: ui_hygiene_guard.py contains no forbidden private tokens",
        not audit_hygiene.contains_forbidden(own_source),
        "contains_forbidden returned True",
    )

    failures = 0
    for name, ok, detail in cases:
        marker = "PASS" if ok else "FAIL"
        suffix = f" ({detail})" if detail and not ok else ""
        print(f"  [{marker}] {name}{suffix}")
        if not ok:
            failures += 1
    print(f"selftest: {len(cases)} case(s), {failures} failure(s)")
    return failures == 0


# ---------------------------------------------------------------- CLI


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Static UI hygiene and concurrency anti-regression guard (Decision 1659)."
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Exit 1 if any rule exceeds its ratchet allowlist ceiling",
    )
    parser.add_argument(
        "--selftest",
        action="store_true",
        help="Run built-in self-test with synthetic violating and compliant Swift samples",
    )
    parser.add_argument(
        "--baseline",
        nargs="?",
        const="-",
        default=None,
        metavar="FILE",
        help=(
            "Without FILE: print current per-file baseline JSON to stdout. "
            "With FILE: load ratchet allowlist ceilings from FILE."
        ),
    )
    parser.add_argument(
        "--strict-ratchet",
        action="store_true",
        help="With --check, also exit 1 if any allowlist ceiling is higher than actual count",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print machine-readable JSON report instead of human summary",
    )
    parser.add_argument(
        "--root",
        default=str(ROOT),
        help="Repository root directory to scan (default: this repository)",
    )
    options = parser.parse_args(argv)

    if options.selftest:
        return 0 if selftest() else 1

    root = Path(options.root).resolve()
    findings = scan_repository(root)

    if options.baseline == "-":
        if options.check:
            parser.error("--baseline without FILE emits baseline JSON and cannot be combined with --check")
        print(json.dumps(build_baseline_payload(findings), indent=2, sort_keys=True))
        return 0

    allowlist = (
        load_baseline_file(Path(options.baseline))
        if options.baseline is not None
        else DEFAULT_ALLOWLIST
    )
    evaluation = evaluate_findings(findings, allowlist)

    if options.json:
        payload = {
            "counts": evaluation.counts,
            "violations": [
                {
                    "rule": rule,
                    "path": path,
                    "actual": actual,
                    "allowed": allowed,
                    "findings": [
                        {
                            "line": f.line,
                            "column": f.column,
                            "snippet": f.snippet,
                            "detail": f.detail,
                        }
                        for f in items
                    ],
                }
                for rule, path, actual, allowed, items in evaluation.violations
            ],
            "tighten": [
                {
                    "rule": rule,
                    "path": path,
                    "actual": actual,
                    "allowed": allowed,
                    "note": note,
                }
                for rule, path, actual, allowed, note in evaluation.tighten
            ],
        }
        print(json.dumps(payload, indent=2, sort_keys=True))
    else:
        print(
            format_report(
                evaluation,
                check_mode=options.check,
                strict_ratchet=options.strict_ratchet,
            )
        )

    if options.check:
        if evaluation.violations:
            return 1
        if options.strict_ratchet and evaluation.tighten:
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
