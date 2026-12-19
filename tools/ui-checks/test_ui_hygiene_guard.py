"""Unit tests for tools/ui-checks/ui_hygiene_guard.py (Decision 1659).

Run safely under isolated Python mode:
    python3 -I -m unittest discover -s tools/ui-checks -p 'test_*.py'
    python3 -I tools/ui-checks/test_ui_hygiene_guard.py
    python3 -m unittest tools/ui-checks/test_ui_hygiene_guard.py
"""

from __future__ import annotations

import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
if str(ROOT / "tools") not in sys.path:
    sys.path.insert(0, str(ROOT / "tools"))

import audit_hygiene  # noqa: E402
import ui_hygiene_guard as guard  # noqa: E402


def _write_files(root: Path, files: dict[str, str]) -> None:
    for rel, content in files.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")


class SwiftMaskingTests(unittest.TestCase):
    def test_masks_comments_and_preserves_newlines_and_length(self) -> None:
        source = (
            "let a = 1 // comment .moneyText(in: .twd)\n"
            "/* outer /* nested Task.detached { } */ outer end */\n"
            "let b = 2\n"
        )
        masked = guard.mask_swift(source)
        self.assertEqual(len(masked), len(source))
        self.assertEqual(masked.count("\n"), source.count("\n"))
        self.assertNotIn("moneyText", masked)
        self.assertNotIn("Task.detached", masked)
        self.assertIn("let a = 1", masked)
        self.assertIn("let b = 2", masked)

    def test_masks_string_bodies_while_keeping_delimiters_and_interpolations(self) -> None:
        source = (
            'let s = "literal .moneyText(in: .twd)"\n'
            'let t = "value: \\(cost.moneyText(in: .jpy))"\n'
            'let r = #"raw \\#\"quote\"# \\#(cost.centsText(in: .hkd))"#\n'
        )
        masked = guard.mask_swift(source)
        self.assertEqual(len(masked), len(source))
        self.assertNotIn(".twd", masked)
        self.assertIn("cost.moneyText(in: .jpy)", masked)
        self.assertIn("cost.centsText(in: .hkd)", masked)


class HardcodedCurrencyRuleTests(unittest.TestCase):
    def test_catches_all_hardcoded_currencies_and_methods(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "Sources/GamePresentation/Sample.swift": """
func check(m: Money, lang: DisplayLanguage) {
    _ = m.moneyText(in: .twd)
    _ = m.moneyText(in: .jpy)
    _ = m.moneyText(in: .hkd)
    _ = m.moneyText(in: .eur)
    _ = m.moneyText(in: DisplayCurrency.twd)
    _ = m.compactText(in: lang, currency: .jpy)
    _ = m.wholeText(in: (.hkd))
    _ = m.signedText(
        in: .eur
    )
    _ = Money.shortfallTexts(required: m, available: m, currency: .twd)
    _ = "Pay \\(m.centsText(in: .hkd))"
}
""",
                    "RailwayGameApp/Views/SampleView.swift": """
let text = balance.cashText(in: language, currency: DisplayCurrency.jpy)
""",
                },
            )
            findings = [f for f in guard.scan_repository(root) if f.rule == guard.RULE_CURRENCY]
            self.assertEqual(len(findings), 11, findings)

    def test_zero_false_positives_on_compliant_calls_comments_strings_and_tests(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "Sources/GamePresentation/Compliant.swift": """
extension Money {
    public func moneyText(in currency: DisplayCurrency) -> String { "" }
    func helper(lang: DisplayLanguage, currency: DisplayCurrency) {
        // _ = moneyText(in: .twd)
        /* _ = centsText(in: .jpy) */
        let doc = "example: cost.moneyText(in: .hkd)"
        _ = self.moneyText
        _ = self.moneyText(in: .active)
        _ = self.moneyText(in: DisplayCurrency.active)
        _ = self.moneyText(in: currency)
        _ = self.compactText(in: lang, currency: currency)
        _ = doc
    }
}
""",
                    "RailwayGameApp/UITests/SampleUITests.swift": "let a = m.moneyText(in: .twd)\n",
                    "Sources/GamePresentation/SampleTests.swift": "let b = m.moneyText(in: .jpy)\n",
                    "Tests/GamePresentationTests/UnitTests.swift": "let c = m.moneyText(in: .hkd)\n",
                },
            )
            findings = [f for f in guard.scan_repository(root) if f.rule == guard.RULE_CURRENCY]
            self.assertEqual(findings, [])


class HardcodedA11yTextRuleTests(unittest.TestCase):
    def test_catches_unlocalized_text_literals_in_accessibility_label(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "RailwayGameApp/Views/BadLabels.swift": '''
struct BadLabels {
    func build(flag: Bool, count: Int) {
        a.accessibilityLabel(Text("Overview Map"))
        b.accessibilityLabel(
            Text(
                "Show on Map First",
                comment: "preview"
            )
        )
        c.accessibilityLabel(Text("""
            Multiline
            """))
        d.accessibilityLabel(Text(#"Raw"#))
        e.accessibilityLabel(Text("Count: \\(count)"))
        f.accessibilityLabel(flag ? Text("Hide from Map") : Text("Show on Map"))
    }
}
''',
                },
            )
            findings = [f for f in guard.scan_repository(root) if f.rule == guard.RULE_A11Y_TEXT]
            self.assertEqual(len(findings), 6, findings)

    def test_zero_false_positives_on_verbatim_l_string_and_non_app_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "RailwayGameApp/Views/GoodLabels.swift": '''
struct GoodLabels {
    func build(language: DisplayLanguage, title: String) {
        // x.accessibilityLabel(Text("Overview Map"))
        let sample = ".accessibilityLabel(Text(\\"Overview Map\\"))"
        a.accessibilityLabel(Text(verbatim: language.text("Show", "顯示")))
        b.accessibilityLabel(Text(verbatim: "Overview Map"))
        c.accessibilityLabel(Text(L("overview.map")))
        d.accessibilityLabel(Text(String(title)))
        e.accessibilityLabel(Text(title))
        _ = sample
    }
}
''',
                    "RailwayGameApp/UITests/LabelUITests.swift": 'x.accessibilityLabel(Text("UITest"))\n',
                    "Sources/GamePresentation/NotApp.swift": 'x.accessibilityLabel(Text("Outside App"))\n',
                },
            )
            findings = [f for f in guard.scan_repository(root) if f.rule == guard.RULE_A11Y_TEXT]
            self.assertEqual(findings, [])


class UnprotectedDetachedTaskRuleTests(unittest.TestCase):
    def test_catches_unprotected_detached_tasks(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "RailwayGameApp/Views/Unprotected.swift": """
func postValueOnlyCheck() async {
    let x = await Task.detached(priority: .userInitiated) {
        compute()
    }.value
    guard !Task.isCancelled else { return }
    apply(x)
}

func bareOperationArg() async {
    let y = await Task.detached(priority: .utility, operation: {
        compute()
    }).value
    apply(y)
}

func fireAndForget() {
    Task<Void, Never>.detached {
        compute()
    }
}

func unrelatedLaterCancellationHandler() async {
    let leaked = await Task.detached(priority: .utility) {
        compute()
    }.value
    let protectedTask = Task.detached(priority: .utility) {
        compute()
    }
    let ok = await withTaskCancellationHandler {
        await protectedTask.value
    } onCancel: {
        protectedTask.cancel()
    }
    apply(leaked, ok)
}
""",
                },
            )
            findings = [f for f in guard.scan_repository(root) if f.rule == guard.RULE_DETACHED_TASK]
            # 4 unprotected; `protectedTask` in the last function IS protected.
            self.assertEqual(len(findings), 4, findings)

    def test_zero_false_positives_on_cancellation_protected_patterns(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "RailwayGameApp/Views/Protected.swift": """
func insideIsCancelled() async {
    let x = await Task.detached(priority: .userInitiated) {
        guard !Task.isCancelled else { return 0 }
        return compute()
    }.value
    apply(x)
}

func insideCheckCancellation() async throws {
    let x = try await Task.detached {
        try Task.checkCancellation()
        return compute()
    }.value
    apply(x)
}

func trailingCancellationHandler() async {
    let handle = Task.detached(priority: .userInitiated) {
        compute()
    }
    let x = await withTaskCancellationHandler {
        await handle.value
    } onCancel: {
        handle.cancel()
    }
    apply(x)
}

func wrappingCancellationHandler() async {
    await withTaskCancellationHandler {
        _ = await Task.detached(priority: .utility) {
            compute()
        }.value
    } onCancel: { }
}

func commentsAndStrings() {
    // Task.detached { compute() }
    /* Task.detached { compute() } */
    let text = "Task.detached { compute() }"
    _ = text
}
""",
                    "RailwayGameApp/UITests/DetachedUITests.swift": "Task.detached { compute() }\n",
                },
            )
            findings = [f for f in guard.scan_repository(root) if f.rule == guard.RULE_DETACHED_TASK]
            self.assertEqual(findings, [])


class RatchetAndCLITests(unittest.TestCase):
    def _run_cli(self, argv: list[str]) -> tuple[int, str]:
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = guard.main(argv)
        return rc, buf.getvalue()

    def test_baseline_roundtrip_ratchet_and_json_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_files(
                root,
                {
                    "Sources/GamePresentation/Legacy.swift": "let a = cost.moneyText(in: .twd)\n",
                    "RailwayGameApp/Views/Legacy.swift": 'let v = x.accessibilityLabel(Text("Old"))\n',
                },
            )
            rc, baseline_out = self._run_cli(["--root", str(root), "--baseline"])
            self.assertEqual(rc, 0)
            payload = json.loads(baseline_out)
            self.assertEqual(payload["schemaVersion"], 1)
            self.assertEqual(
                payload["rules"][guard.RULE_CURRENCY],
                {"Sources/GamePresentation/Legacy.swift": 1},
            )

            baseline_file = root / "baseline.json"
            baseline_file.write_text(baseline_out, encoding="utf-8")

            # Exact match passes even with --strict-ratchet
            rc, out = self._run_cli(
                ["--root", str(root), "--baseline", str(baseline_file), "--check", "--strict-ratchet"]
            )
            self.assertEqual(rc, 0, out)
            self.assertIn("PASS: 0 regressions", out)

            # Removing legacy issue passes normal --check (with tighten note) and fails --strict-ratchet
            (root / "Sources/GamePresentation/Legacy.swift").write_text("let a = cost.moneyText\n", encoding="utf-8")
            rc, out = self._run_cli(["--root", str(root), "--baseline", str(baseline_file), "--check"])
            self.assertEqual(rc, 0, out)
            self.assertIn("NOTE (ratchet-tighten)", out)

            rc_strict, out_strict = self._run_cli(
                ["--root", str(root), "--baseline", str(baseline_file), "--check", "--strict-ratchet"]
            )
            self.assertEqual(rc_strict, 1, out_strict)

            # Adding a new regression fails --check and reports in --json
            (root / "RailwayGameApp/Views/NewReg.swift").write_text("Task.detached { work() }\n", encoding="utf-8")
            rc_fail, json_out = self._run_cli(
                ["--root", str(root), "--baseline", str(baseline_file), "--check", "--json"]
            )
            self.assertEqual(rc_fail, 1)
            report = json.loads(json_out)
            self.assertEqual(len(report["violations"]), 1)
            self.assertEqual(report["violations"][0]["rule"], guard.RULE_DETACHED_TASK)

    def test_baseline_without_file_rejects_check_flag(self) -> None:
        with contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as ctx:
                guard.main(["--baseline", "--check"])
        self.assertEqual(ctx.exception.code, 2)

    def test_selftest_succeeds(self) -> None:
        rc, out = self._run_cli(["--selftest"])
        self.assertEqual(rc, 0, out)
        self.assertIn("0 failure(s)", out)

    def test_repository_passes_strict_ratchet(self) -> None:
        rc, out = self._run_cli(["--check", "--strict-ratchet"])
        self.assertEqual(rc, 0, out)
        self.assertIn("PASS: 0 regressions", out)


class HygieneTests(unittest.TestCase):
    def test_guard_files_contain_no_forbidden_private_tokens(self) -> None:
        paths = [
            ROOT / "tools/ui-checks/ui_hygiene_guard.py",
            ROOT / "tools/ui-checks/test_ui_hygiene_guard.py",
            ROOT / "docs/decisions/1659.md",
        ]
        for path in paths:
            if not path.is_file():
                continue
            text = path.read_text(encoding="utf-8")
            self.assertFalse(
                audit_hygiene.contains_forbidden(text),
                f"{path.relative_to(ROOT)} triggered tools/audit_hygiene.py",
            )


if __name__ == "__main__":
    unittest.main()
