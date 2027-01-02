package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.ProblemReportMail
import io.github.a91453.railwaygame.ui.panels.SUPPORT_EMAIL
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.net.URLDecoder

/**
 * Decision 2585 (Duet 330 P3-2 / REVIEW-L #15): static & behavioral guard
 * ensuring Android diagnostic, problem-report, feedback, and crash text
 * assembly/export pathways always route outgoing payloads through
 * [AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload], with zero
 * unredacted direct export points and locked redaction boundary cases.
 */
class AndroidDiagnosticRedactionGuardTest {
    private val kotlinRoot = File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame")

    private fun loadAllMainKotlinSources(): Map<String, String> {
        val files = kotlinRoot.walkTopDown()
            .filter { it.isFile && it.extension == "kt" }
            .sortedBy { it.relativeTo(kotlinRoot).invariantSeparatorsPath }
            .toList()
        assertTrue("Expected Android main Kotlin sources under ${kotlinRoot.path}", files.size > 100)
        return files.associate { file ->
            file.relativeTo(kotlinRoot).invariantSeparatorsPath to file.readText()
        }
    }

    /** Strips `//` line comments and `/* ... */` block comments without altering code tokens. */
    private fun stripComments(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        val n = source.length
        var inString = false
        var inRawString = false
        var blockDepth = 0
        while (i < n) {
            val ch = source[i]
            val next = if (i + 1 < n) source[i + 1] else '\u0000'
            if (blockDepth > 0) {
                if (ch == '/' && next == '*') {
                    blockDepth += 1
                    i += 2
                } else if (ch == '*' && next == '/') {
                    blockDepth -= 1
                    i += 2
                } else {
                    if (ch == '\n') out.append('\n')
                    i += 1
                }
                continue
            }
            if (inRawString) {
                if (ch == '"' && i + 2 < n && source[i + 1] == '"' && source[i + 2] == '"') {
                    inRawString = false
                    out.append("\"\"\"")
                    i += 3
                } else {
                    out.append(ch)
                    i += 1
                }
                continue
            }
            if (inString) {
                out.append(ch)
                if (ch == '\\' && i + 1 < n) {
                    out.append(next)
                    i += 2
                } else {
                    if (ch == '"') inString = false
                    i += 1
                }
                continue
            }
            if (ch == '"' && i + 2 < n && source[i + 1] == '"' && source[i + 2] == '"') {
                inRawString = true
                out.append("\"\"\"")
                i += 3
                continue
            }
            if (ch == '"') {
                inString = true
                out.append(ch)
                i += 1
                continue
            }
            if (ch == '/' && next == '/') {
                while (i < n && source[i] != '\n') i += 1
                continue
            }
            if (ch == '/' && next == '*') {
                blockDepth = 1
                i += 2
                continue
            }
            out.append(ch)
            i += 1
        }
        return out.toString()
    }

    /**
     * Audits every Kotlin source in `Android/app/src/main/kotlin` for:
     * 1. At least one production caller of [AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload]
     *    outside `AppStoreThermalFrameGuardEngine.kt`.
     * 2. Every problem-report / `mailto:` / `ACTION_SENDTO` file wires the sanitizer.
     * 3. Every `ACTION_SEND` / `EXTRA_TEXT` / clipboard / crash-trace export point either wires
     *    the sanitizer or is an explicitly allowlisted non-diagnostic player-content share that
     *    never touches diagnostic or crash data.
     * 4. Any file assembling diagnostic/exit/crash telemetry that also opens an external export
     *    sink wires the sanitizer.
     */
    private fun auditSources(sources: Map<String, String>): List<String> {
        val problems = mutableListOf<String>()
        var productionSanitizerCallers = 0

        for ((relPath, rawSource) in sources) {
            if (relPath == ENGINE_FILE) continue
            val code = stripComments(rawSource)
            val callsSanitizer = SANITIZER_CALL_RE.containsMatchIn(code)
            if (callsSanitizer) productionSanitizerCallers += 1

            val hasProblemReportExport = PROBLEM_REPORT_EXPORT_RE.containsMatchIn(code)
            if (hasProblemReportExport && !callsSanitizer) {
                problems += "$relPath: problem-report / mailto export does not call $SANITIZER_NAME"
            }

            val hasShareOrClipboardExport = SHARE_OR_CLIPBOARD_RE.containsMatchIn(code)
            val hasCrashTraceAssembly = CRASH_TRACE_RE.containsMatchIn(code)
            val hasDiagnosticTelemetry = DIAGNOSTIC_TELEMETRY_RE.containsMatchIn(code)

            if (hasCrashTraceAssembly && !callsSanitizer) {
                problems += "$relPath: crash stack-trace assembly/export does not call $SANITIZER_NAME"
            }

            if (hasShareOrClipboardExport && !callsSanitizer) {
                if (relPath !in NON_DIAGNOSTIC_PLAYER_SHARE_ALLOWLIST) {
                    problems += "$relPath: unguarded share/clipboard export point lacks $SANITIZER_NAME"
                } else if (hasDiagnosticTelemetry || hasCrashTraceAssembly) {
                    problems += "$relPath: allowlisted player share touches diagnostic/crash data without $SANITIZER_NAME"
                }
            }

            if (hasDiagnosticTelemetry && (hasShareOrClipboardExport || hasProblemReportExport || FILE_EXPORT_RE.containsMatchIn(code)) && !callsSanitizer) {
                problems += "$relPath: diagnostic telemetry file has export sink without $SANITIZER_NAME"
            }
        }

        if (productionSanitizerCallers == 0) {
            problems += "No production caller in Android main invokes $SANITIZER_NAME (orphan redactor)"
        }
        return problems
    }

    @Test
    fun allAndroidMainDiagnosticAndExportPathwaysPassGuard() {
        val sources = loadAllMainKotlinSources()
        assertEquals(emptyList<String>(), auditSources(sources))
        // Pin exact allowlist files still exist so stale allowlist entries cannot linger.
        for (allowed in NON_DIAGNOSTIC_PLAYER_SHARE_ALLOWLIST) {
            assertTrue("Allowlisted share file missing: $allowed", allowed in sources)
        }
    }

    @Test
    fun problemReportMailRedactsSensitiveAndroidPathsAndTokensWhilePreservingCleanInfo() {
        val dirtySubject = "AlongTheLine 1.0.0 (256): crash at /data/user/0/io.github.a91453.railwaygame/files/save.json"
        val dirtyBody = listOf(
            "Version: 1.0.0 (256)",
            "System: Android 16 (API 36)",
            "Device: Google Pixel 9",
            "Time: 08:30:05",
            "  0 RailwayGame 0x104a2b000 +0x1234 3F2504E0-4F89-11D3-9A0C-0305E82C3301",
            "sandbox=/data/user/0/io.github.a91453.railwaygame/files/saves/slot1.json",
            "external=/storage/emulated/0/Download/crash.log",
            "uri=file:///data/data/io.github.a91453.railwaygame/cache/diag.txt",
            "email=player@example.com ip=192.168.1.42 ipv6=fe80::1",
            "deviceUuid=3F2504E0-4F89-11D3-9A0C-0305E82C3301",
            "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123456",
            "api=ghp_1234567890abcdef1234567890abcdef",
            "coords=22.3193,114.1694",
        ).joinToString("\n")

        val uri = ProblemReportMail(SUPPORT_EMAIL, dirtySubject, dirtyBody).uri()
        assertTrue("Recipient address must remain intact", uri.startsWith("mailto:$SUPPORT_EMAIL?subject="))

        val decodedSubject = URLDecoder.decode(uri.substringAfter("subject=").substringBefore("&body="), "UTF-8")
        val decodedBody = URLDecoder.decode(uri.substringAfter("&body="), "UTF-8")

        assertFalse("Subject leaked sandbox path: $decodedSubject", decodedSubject.contains("/data/user/0"))
        assertTrue("Subject should contain redaction placeholder", decodedSubject.contains(AppStoreThermalFrameGuardEngine.REDACTION_PLACEHOLDER))

        for (leaked in listOf(
            "/data/user/0",
            "/storage/emulated/0",
            "file:///data/data",
            "player@example.com",
            "192.168.1.42",
            "fe80::1",
            "eyJhbGciOiJIUzI1NiJ9",
            "ghp_1234567890abcdef1234567890abcdef",
            "22.3193",
            "114.1694",
        )) {
            assertFalse("Problem report body leaked '$leaked':\n$decodedBody", decodedBody.contains(leaked))
        }
        assertFalse("Standalone deviceUuid must be redacted", decodedBody.contains("deviceUuid=3F2504E0"))

        // Clean technical diagnostics & crash stack dSYM UUID must stay intact.
        for (preserved in listOf(
            "Version: 1.0.0 (256)",
            "System: Android 16 (API 36)",
            "Device: Google Pixel 9",
            "Time: 08:30:05",
            "0x104a2b000 +0x1234 3F2504E0-4F89-11D3-9A0C-0305E82C3301",
        )) {
            assertTrue("Technical diagnostic lost '$preserved':\n$decodedBody", decodedBody.contains(preserved))
        }
    }

    @Test
    fun coreRedactionBoundaryCasesCoverAndroidPathsCjkTokensUrlsAndIdempotency() {
        val cases = listOf(
            "/data/user/0/io.github.a91453.railwaygame/files/save.json" to "[REDACTED]",
            "/data/data/io.github.a91453.railwaygame/cache/tmp.bin" to "[REDACTED]",
            "/storage/emulated/0/Android/data/io.github.a91453.railwaygame/files/log.txt" to "[REDACTED]",
            "/sdcard/Download/report.txt" to "[REDACTED]",
            "/proc/self/smaps" to "[REDACTED]",
            "file:///storage/emulated/0/log.txt" to "[REDACTED]",
            "~/Documents/save.json" to "[REDACTED]",
            "C:\\Users\\player\\save.json" to "[REDACTED]",
            "路徑：/data/user/0/app/save.json。" to "路徑：[REDACTED]。",
            "信箱：test@example.com，IP：10.0.0.1；座標：25.0330" to "信箱：[REDACTED]，IP：[REDACTED]；座標：[REDACTED]",
            "path:/data/local/tmp/diag.log" to "path:[REDACTED]",
            "path=/data/local/tmp/diag.log" to "path=[REDACTED]",
            "token=mySecretTokenValue" to "token=[REDACTED]",
            "api_key=abc123456789" to "api_key=[REDACTED]",
            "https://user:pass@example.com/report" to "[REDACTED]",
            "http://192.168.0.10:8080/upload" to "[REDACTED]",
            "https://example.com/dl?access_token=topsecret999" to "https://example.com/dl?access_token=[REDACTED]",
            // Safe public URLs and technical tokens stay intact.
            "https://www.alongthelinegame.com/support" to "https://www.alongthelinegame.com/support",
            "https://www.alongthelinegame.com/privacy" to "https://www.alongthelinegame.com/privacy",
            "1.0.0 (256) Android 16 (API 36) 59.8 fps 08:30:05 25.03 /" to "1.0.0 (256) Android 16 (API 36) 59.8 fps 08:30:05 25.03 /",
            "" to "",
        )
        for ((input, expected) in cases) {
            val actual = AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload(input)
            assertEquals("input=$input", expected, actual)
            assertEquals("idempotent for input=$input", actual, AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload(actual))
        }
    }

    @Test
    fun staticGuardCatchesEverySyntheticUnredactedExportBreach() {
        val cleanCaller = mapOf(
            "SafeReport.kt" to """
                fun export(raw: String): String {
                    val safe = AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload(raw)
                    return "mailto:support@alongthelinegame.com?body=" + safe
                }
            """.trimIndent(),
        )
        assertEquals(emptyList<String>(), auditSources(cleanCaller))

        // Breach 1: Orphan redactor (no production caller anywhere).
        val orphanProblems = auditSources(mapOf("Plain.kt" to "fun ok() = 1"))
        assertTrue(orphanProblems.any { it.contains("orphan redactor") })

        // Breach 2: ProblemReportMail / mailto without sanitizer.
        val unredactedMail = cleanCaller + (
            "BadMail.kt" to """
                fun send(body: String) = "mailto:support@alongthelinegame.com?body=" + body
            """.trimIndent()
            )
        assertTrue(auditSources(unredactedMail).any { it.startsWith("BadMail.kt:") })

        // Breach 3: New ACTION_SEND diagnostic share without sanitizer.
        val unredactedShare = cleanCaller + (
            "BadShare.kt" to """
                fun shareDiag(text: String) = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, text)
            """.trimIndent()
            )
        assertTrue(auditSources(unredactedShare).any { it.startsWith("BadShare.kt:") })

        // Breach 4: Clipboard diagnostic copy without sanitizer.
        val unredactedClipboard = cleanCaller + (
            "BadClipboard.kt" to """
                fun copyDiag(cm: ClipboardManager, clip: ClipData) { cm.setPrimaryClip(clip) }
            """.trimIndent()
            )
        assertTrue(auditSources(unredactedClipboard).any { it.startsWith("BadClipboard.kt:") })

        // Breach 5: Raw crash stackTraceToString export without sanitizer.
        val unredactedStack = cleanCaller + (
            "BadCrash.kt" to """
                fun dump(t: Throwable): String = t.stackTraceToString()
            """.trimIndent()
            )
        assertTrue(auditSources(unredactedStack).any { it.startsWith("BadCrash.kt:") })

        // Breach 6: Allowlisted player share file starting to include diagnostic telemetry without sanitizer.
        val taintedAllowlistedShare = cleanCaller + (
            "ui/panels/RailPassportDetailDialog.kt" to """
                fun share(summary: ProcessExitSummary) =
                    Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, summary.diagnosticLine)
            """.trimIndent()
            )
        assertTrue(
            auditSources(taintedAllowlistedShare).any { it.startsWith("ui/panels/RailPassportDetailDialog.kt:") },
        )

        // Breach 7: Comment mentioning sanitizeDiagnosticPayload cannot fool the guard.
        val commentBypass = cleanCaller + (
            "CommentBypass.kt" to """
                // AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload(text)
                fun shareDiag(text: String) = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, text)
            """.trimIndent()
            )
        assertTrue(auditSources(commentBypass).any { it.startsWith("CommentBypass.kt:") })
    }

    private companion object {
        const val ENGINE_FILE = "AppStoreThermalFrameGuardEngine.kt"
        const val SANITIZER_NAME = "AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload("

        val SANITIZER_CALL_RE = Regex("""\bAppStoreThermalFrameGuardEngine\s*\.\s*sanitizeDiagnosticPayload\s*\(""")
        val PROBLEM_REPORT_EXPORT_RE = Regex("""\b(?:ProblemReportMail|openProblemReport|ACTION_SENDTO)\b|mailto:""")
        val SHARE_OR_CLIPBOARD_RE = Regex("""\b(?:ACTION_SEND|EXTRA_TEXT|ClipboardManager|setPrimaryClip)\b""")
        val CRASH_TRACE_RE = Regex("""\b(?:stackTraceToString|printStackTrace|UncaughtExceptionHandler)\b""")
        val DIAGNOSTIC_TELEMETRY_RE = Regex("""\b(?:diagnosticLine|exitSummary|DeviceMemoryDiagnosticsCard|getHistoricalProcessExitReasons)\b""")
        val FILE_EXPORT_RE = Regex("""\b(?:writeText|EXTRA_STREAM)\b""")

        /**
         * Non-diagnostic player-content sharing surfaces (postcard image + station passport card).
         * Adding any new share or diagnostic export file requires routing through [SANITIZER_NAME].
         */
        val NON_DIAGNOSTIC_PLAYER_SHARE_ALLOWLIST = setOf(
            "ui/panels/NetworkRecordsPanels.kt",
            "ui/panels/RailPassportDetailDialog.kt",
        )
    }
}
