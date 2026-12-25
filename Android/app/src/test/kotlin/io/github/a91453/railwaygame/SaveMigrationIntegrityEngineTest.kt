package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.SaveMigrationIntegrityAdvisor as Advisor
import io.github.a91453.railwaygame.SaveMigrationIntegrityEngine as Engine
import io.github.a91453.railwaygame.SaveMigrationIntegrityRegistry as Registry

/**
 * Decision 2097: Android 1:1 parity tests for [SaveMigrationIntegrityRegistry],
 * [SaveMigrationIntegrityEngine], and [SaveMigrationIntegrityAdvisor], porting
 * `SaveMigrationIntegrityTests.swift` and `SaveMigrationIntegrityAdvisorTests.swift`
 * and checking constants, enums, canonical lines, digest pin, and trilingual copy
 * directly against the Swift source files and Japanese translation tables.
 */
class SaveMigrationIntegrityEngineTest {

    companion object {
        private const val PINNED_CANONICAL_DIGEST = "980bc9e719e3d0db"
    }

    // Registry

    @Test
    fun registryHoldsTheContract() {
        assertEquals(emptyList<String>(), Engine.selfCheck())
        assertEquals(1L, Registry.MINIMUM_SUPPORTED_SCHEMA_VERSION)
        assertEquals(131L, Registry.CURRENT_SCHEMA_VERSION)
        assertEquals(130L, Registry.MAX_DIRECT_HOP_COUNT)
        assertEquals(33_554_432L, Registry.MAX_SAVE_PAYLOAD_BYTES)
        assertEquals(6, Registry.epochs.size)
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.canonicalCases.size)
        assertEquals(16, Registry.canonicalCases.map { it.id }.toSet().size)
        assertEquals(12, Registry.scenarios.map { it.id }.toSet().size)
        assertEquals(
            listOf("primary", "autosave-1", "autosave-2", "pre-migration-backup"),
            Registry.backupRules.map { it.slot.rawValue },
        )
        assertEquals(
            listOf(
                AtomicSavePhase.WRITE_TEMP_FILE,
                AtomicSavePhase.FSYNC_TEMP_AND_VERIFY_CHECKSUM,
                AtomicSavePhase.ROTATE_BACKUP_GENERATION,
                AtomicSavePhase.ATOMIC_RENAME_TO_LIVE,
            ),
            AtomicSavePhase.entries,
        )
    }

    @Test
    fun deviceNumbersNotYetMeasuredAreGameDefaults() {
        val pending = Registry.tunables
            .filter { it.provenance == SaveIntegrityProvenance.GAME_DEFAULT }
            .map { it.key }
            .toSet()
        assertEquals(
            setOf(
                "autosaveRotationLimit",
                "expectedCompressionRatioPercent",
                "migrationDegradeDeadlineMs",
                "perStepOverheadMs",
            ),
            pending,
        )
        assertEquals(840_000L, Engine.expectedCompressedBytes(2_400_000L))
    }

    // Version bounds

    @Test
    fun versionBoundaries() {
        fun outcome(source: Long): SaveMigrationPlanOutcome =
            Engine.planMigration(source, 130L, hasPreMigrationBackup = true).outcome

        assertEquals(SaveMigrationPlanOutcome.REJECTED_UNSUPPORTED_LEGACY, outcome(0L))
        assertEquals(SaveMigrationPlanOutcome.REJECTED_UNSUPPORTED_LEGACY, outcome(-7L))
        assertEquals(SaveMigrationPlanOutcome.MIGRATE, outcome(1L))
        assertEquals(SaveMigrationPlanOutcome.MIGRATE, outcome(129L))
        assertEquals(SaveMigrationPlanOutcome.UP_TO_DATE, outcome(130L))
        assertEquals(SaveMigrationPlanOutcome.REJECTED_NEWER_VERSION_REQUIRES_APP_UPDATE, outcome(131L))
        assertEquals(SaveMigrationPlanOutcome.REJECTED_NEWER_VERSION_REQUIRES_APP_UPDATE, outcome(Long.MAX_VALUE))
        assertEquals(
            SaveMigrationPlanOutcome.REJECTED_INVALID_TARGET,
            Engine.planMigration(10L, 132L, hasPreMigrationBackup = true).outcome,
        )
        assertEquals(
            SaveMigrationPlanOutcome.REJECTED_INVALID_TARGET,
            Engine.planMigration(10L, 0L, hasPreMigrationBackup = true).outcome,
        )

        val single = Engine.planMigration(129L, 130L, hasPreMigrationBackup = true)
        assertEquals(listOf(SaveMigrationStep("E6", 129L, 130L, 150L)), single.steps)
        assertEquals(1L, single.hopCount)
    }

    @Test
    fun everyChainRisesStrictlyThroughContiguousEpochs() {
        for ((previous, next) in Registry.epochs.zipWithNext()) {
            assertEquals(previous.toVersion, next.fromVersion)
            assertTrue(previous.fromVersion < previous.toVersion)
        }
        for (source in 1L until 130L) {
            val plan = Engine.planMigration(source, 130L, hasPreMigrationBackup = true)
            assertEquals(SaveMigrationPlanOutcome.MIGRATE, plan.outcome)
            assertEquals(source, plan.steps.first().fromVersion)
            assertEquals(130L, plan.steps.last().toVersion)
            assertEquals(130L - source, plan.hopCount)
            assertTrue(plan.hopCount <= Registry.MAX_DIRECT_HOP_COUNT)
            assertEquals(plan.steps.sumOf { it.budgetMs }, plan.estimatedBudgetMs)
            assertFalse(plan.exceedsDegradeDeadline)
            for (step in plan.steps) assertTrue(step.fromVersion < step.toVersion)
            for ((a, b) in plan.steps.zipWithNext()) assertEquals(a.toVersion, b.fromVersion)
        }
        val full = Engine.planMigration(1L, 130L, hasPreMigrationBackup = true)
        assertEquals(listOf("E1", "E2", "E3", "E4", "E5", "E6"), full.steps.map { it.epochId })
        assertEquals(4_680L, full.estimatedBudgetMs)
    }

    @Test
    fun migrationWithoutABackupIsBlocked() {
        for (source in listOf(1L, 64L, 126L, 129L)) {
            val plan = Engine.planMigration(source, 130L, hasPreMigrationBackup = false)
            assertEquals(SaveMigrationPlanOutcome.BLOCKED_MISSING_BACKUP, plan.outcome)
            assertTrue(plan.steps.isEmpty())
        }
        assertEquals(
            SaveMigrationPlanOutcome.UP_TO_DATE,
            Engine.planMigration(130L, 130L, hasPreMigrationBackup = false).outcome,
        )

        val ring = SaveBackupRing(live = Engine.checksumHex("old"), autosave1 = null, autosave2 = null, preMigrationBackup = null)
        assertFalse(ring.hasPreMigrationBackup)
        assertTrue(ring.snapshottingBeforeMigration().hasPreMigrationBackup)
    }

    // Size cap

    @Test
    fun payloadCapIsInclusive() {
        fun verdict(bytes: Long): SaveSlotVerdict {
            val faults = listOf(SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE)
            return Engine.recover(Engine.recoveryCandidates(bytes, faults)).verdicts[0]
        }
        assertEquals(SaveSlotVerdict.VALID, verdict(33_554_432L))
        assertEquals(SaveSlotVerdict.OVERSIZED, verdict(33_554_433L))
        val ring = SaveBackupRing(live = null, autosave1 = null, autosave2 = null, preMigrationBackup = null)
        val summary = "save-meta|schema=130|slot=primary|played=1|savedAt=1|bytes=33554433"
        val refused = Engine.atomicCommit(ring, summary, Engine.checksumHex(summary), 33_554_433L)
        assertEquals(AtomicSaveCommitFailure.PAYLOAD_TOO_LARGE, refused.failure)
        assertEquals(ring, refused.ring)
    }

    // FNV-1a

    @Test
    fun fnv1aKnownVectors() {
        assertEquals("cbf29ce484222325", Engine.checksumHex(""))
        assertEquals("af63dc4c8601ec8c", Engine.checksumHex("a"))
        assertEquals("85944171f73967e8", Engine.checksumHex("foobar"))
        assertEquals("0000000000000000", Engine.hex16(0uL))
        assertEquals("ffffffffffffffff", Engine.hex16(ULong.MAX_VALUE))
    }

    @Test
    fun everySingleByteTamperIsDetected() {
        val summary = SaveMetadataSummary(130L, "primary", 4_800L, 1_765_800_000L, 2_400_000L)
        val bytes = summary.canonicalString.encodeToByteArray()
        val base = Engine.fnv1a64(bytes)
        for (index in bytes.indices) {
            for (bit in 0 until 8) {
                val damaged = bytes.copyOf()
                damaged[index] = (damaged[index].toInt() xor (1 shl bit)).toByte()
                assertNotEquals("byte $index bit $bit", base, Engine.fnv1a64(damaged))
            }
        }
        assertArrayEquals(byteArrayOf(), Engine.tamperLastByte(byteArrayOf()))
    }

    // Atomic commit

    @Test
    fun atomicCommitRotatesAndOnlyRenameReplacesLiveFile() {
        val ring = SaveBackupRing(live = "L", autosave1 = "A1", autosave2 = "A2", preMigrationBackup = "P")
        val next = "save-meta|schema=130|slot=primary|played=4801|savedAt=1765800060|bytes=2400000"
        val hex = Engine.checksumHex(next)

        val done = Engine.atomicCommit(ring, next, hex, 2_400_000L)
        assertTrue(done.committed)
        assertEquals(AtomicSavePhase.entries, done.completedPhases)
        assertEquals(SaveBackupRing(live = hex, autosave1 = "L", autosave2 = "A1", preMigrationBackup = "P"), done.ring)

        val badTemp = Engine.atomicCommit(ring, next, Engine.checksumHex("x"), 2_400_000L)
        assertEquals(AtomicSaveCommitFailure.TEMP_CHECKSUM_MISMATCH, badTemp.failure)
        assertEquals(ring, badTemp.ring)
        assertEquals(listOf(AtomicSavePhase.WRITE_TEMP_FILE), badTemp.completedPhases)

        for (phase in listOf(
            AtomicSavePhase.WRITE_TEMP_FILE,
            AtomicSavePhase.FSYNC_TEMP_AND_VERIFY_CHECKSUM,
            AtomicSavePhase.ROTATE_BACKUP_GENERATION,
        )) {
            val cut = Engine.atomicCommit(ring, next, hex, 2_400_000L, interruptedAfter = phase)
            assertFalse(cut.committed)
            assertEquals(AtomicSaveCommitFailure.INTERRUPTED, cut.failure)
            assertEquals("the live file survives an interruption after $phase", "L", cut.ring.live)
        }
        val afterRename = Engine.atomicCommit(ring, next, hex, 2_400_000L, interruptedAfter = AtomicSavePhase.ATOMIC_RENAME_TO_LIVE)
        assertTrue(afterRename.committed)
    }

    // Recovery chain

    @Test
    fun recoveryFallsThroughFourSlots() {
        fun decide(vararg faults: SaveSlotFault): SaveRecoveryDecision =
            Engine.recover(Engine.recoveryCandidates(2_400_000L, faults.toList()))

        assertEquals(
            SaveRecoveryOutcome.LOAD_PRIMARY,
            decide(SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE).outcome,
        )
        val first = decide(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE)
        assertEquals(SaveRecoveryOutcome.CORRUPTED_PRIMARY_FALLBACK_TO_BACKUP, first.outcome)
        assertEquals(SaveSlotKind.AUTOSAVE_1, first.selectedSlot)
        assertEquals(
            SaveSlotKind.AUTOSAVE_2,
            decide(SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.MISSING, SaveSlotFault.NONE, SaveSlotFault.NONE).selectedSlot,
        )
        val last = decide(SaveSlotFault.OVERSIZED, SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.NONE)
        assertEquals(SaveSlotKind.PRE_MIGRATION_BACKUP, last.selectedSlot)
        assertEquals(126L, last.selectedSchemaVersion)
        val lost = decide(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.MISSING, SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.OVERSIZED)
        assertEquals(SaveRecoveryOutcome.UNRECOVERABLE_REQUIRES_RECOVERY_PROMPT, lost.outcome)
        assertNull(lost.selectedSlot)
        assertEquals(
            listOf(
                SaveSlotVerdict.CHECKSUM_MISMATCH,
                SaveSlotVerdict.MISSING,
                SaveSlotVerdict.HEADER_TRUNCATED,
                SaveSlotVerdict.OVERSIZED,
            ),
            lost.verdicts,
        )
        assertEquals(SaveRecoveryOutcome.UNRECOVERABLE_REQUIRES_RECOVERY_PROMPT, Engine.recover(emptyList()).outcome)
    }

    // Cross-device conflict

    @Test
    fun conflictNeverOverwritesSilently() {
        fun snap(device: String, played: Long, at: Long, schema: Long = 130L) =
            SaveDeviceSnapshot(device, schema, played, at, 2_400_000L)

        assertEquals(
            SaveConflictOutcome.IDENTICAL_NO_OP,
            Engine.resolveConflict(snap("iPhone", 100L, 1_000L), snap("iPad", 100L, 1_000L)).outcome,
        )

        val ahead = Engine.resolveConflict(snap("iPhone", 160L, 2_000L), snap("iPad", 100L, 2_000L))
        assertEquals(SaveConflictOutcome.AUTO_SELECT_NEWER, ahead.outcome)
        assertEquals(SaveConflictSide.LOCAL, ahead.selected)
        assertEquals(listOf(SaveConflictSide.CLOUD), ahead.preservedInBackup)
        assertFalse(ahead.showsComparisonCard)

        val split = Engine.resolveConflict(snap("iPad", 140L, 1_000L), snap("iPhone", 100L, 4_600L))
        assertEquals(SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH, split.outcome)
        assertNull(split.selected)
        assertEquals(listOf(SaveConflictSide.LOCAL, SaveConflictSide.CLOUD), split.preservedInBackup)
        assertTrue(split.showsComparisonCard)
        assertEquals(
            SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH,
            Engine.resolveConflict(snap("iPhone", 100L, 4_600L), snap("iPad", 140L, 1_000L)).outcome,
        )

        assertEquals(
            SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH,
            Engine.resolveConflict(snap("iPhone", 100L, 1_000L), snap("iPad", 100L, 1_200L)).outcome,
        )
        val newer = Engine.resolveConflict(snap("iPhone", 100L, 1_000L), snap("iPad", 300L, 9_000L, schema = 132L))
        assertEquals(SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH, newer.outcome)
    }

    // Canonical lines and scenarios

    @Test
    fun canonicalLinesMatchTheRegistryAndPinnedDigest() {
        for (item in Registry.canonicalCases) {
            assertEquals(item.expectedLine, Engine.line(item.id, item.input))
        }
        assertEquals(PINNED_CANONICAL_DIGEST, Engine.canonicalDigest())
    }

    @Test
    fun scenariosReachTheirOutcomes() {
        for (scenario in Registry.scenarios) {
            assertEquals(scenario.id, scenario.expectedOutcome, Engine.outcome(scenario.input))
        }
    }

    // SaveMigrationIntegrityAdvisor (ported from SaveMigrationIntegrityAdvisorTests.swift)

    private fun entry(
        id: String = "autosave.json",
        version: Long? = 131L,
        bytes: Long? = 1_024L,
        problem: SaveEntryProblem? = null,
        savedAtEpochSec: Double? = 1_700_000_000.0,
        summaryGameSeconds: Long? = null,
    ): SaveIntegrityEntry {
        val kind = if (id == "autosave.json" || id.startsWith("autosave-")) {
            SaveEntryKind.AUTOSAVE
        } else {
            SaveEntryKind.MANUAL
        }
        return SaveIntegrityEntry(
            id = id,
            kind = kind,
            savedAtEpochSec = if (problem == null) savedAtEpochSec else null,
            savedAtLabel = if (problem == null) "Nov 14, 2023, 10:13 PM" else null,
            summaryGameSeconds = summaryGameSeconds,
            problem = problem,
            listedVersion = version,
            listedBytes = bytes,
        )
    }

    @Test
    fun advisorEmptyAndCancelledReturnNull() {
        assertNull(Advisor.report(emptyList(), AdvisorLanguage.ENGLISH))
        assertNull(Advisor.report(listOf(entry()), AdvisorLanguage.ENGLISH, isCancelled = { true }))
    }

    @Test
    fun advisorCurrentSaveAndExactLimitNeedNoMigrationOrBackup() {
        assertEquals(131L, Advisor.CURRENT_VERSION)
        val report = Advisor.report(listOf(entry(bytes = 33_554_432L)), AdvisorLanguage.ENGLISH)
        assertNotNull(report)
        report!!
        assertFalse(report.needsReview)
        assertTrue(report.title.contains("v131"))
        assertEquals("Save v131 · No migration needed", report.rows.first().compatibility)
        assertEquals("Remaining until 32 MiB · 0 B", report.rows.first().capacity)
        assertTrue(report.protection.startsWith("No earlier autosaves"))
        assertTrue(report.backupAdvice.contains("3 backups"))
        assertTrue(report.backupAdvice.contains("2 rotating autosaves"))
    }

    @Test
    fun advisorPreviewUsesEpochsAndStillRequiresSeparateBackup() {
        val entries = listOf(entry(), entry("autosave-2.json"), entry("autosave-1.json"), entry("early.json", version = 1L))
        val report = Advisor.report(entries, AdvisorLanguage.TRADITIONAL_CHINESE)!!
        assertTrue(report.needsReview)
        assertEquals("請先備份，再逐步遷移 · v1 → v30 → v65 → v95 → v115 → v125 → v131", report.rows.last().compatibility)
        assertTrue(report.protection.contains("2 份"))
        val recent = Advisor.report(listOf(entry(version = 126L)), AdvisorLanguage.ENGLISH)!!
        assertEquals("Back up first, then migrate in stages · v126 → v131", recent.rows.first().compatibility)
    }

    @Test
    fun advisorFutureLegacyOversizedAndUnreadableAreReportedIndependently() {
        val entries = listOf(
            entry("future.json", version = null, problem = SaveEntryProblem.NewerVersion(132L)),
            entry("large.json", bytes = 33_554_433L),
            entry("old.json", version = 0L),
            entry("missing.json", version = null, bytes = null, problem = SaveEntryProblem.FileSystem),
        )
        val report = Advisor.report(entries, AdvisorLanguage.ENGLISH)!!
        assertEquals(entries.map { it.id }, report.rows.map { it.id })
        assertTrue(report.rows.all { it.needsReview })
        assertEquals("Save v132 · Update the app to open it.", report.rows[0].compatibility)
        assertEquals("Over the 32 MiB limit by 1 B", report.rows[1].capacity)
        assertEquals("Save v0 · Unsupported version", report.rows[2].compatibility)
        assertEquals("Save version unavailable", report.rows[3].compatibility)
        assertEquals("File size unavailable", report.rows[3].capacity)
        assertNull(report.rows[3].fingerprint)
    }

    @Test
    fun advisorNumberedContinueManualAndProblemFilesDoNotInflateProtection() {
        val entries = listOf(
            entry("autosave-4.json"),
            entry(),
            entry("autosave-3.json", bytes = 33_554_433L),
            entry("autosave-2.json", problem = SaveEntryProblem.NotASave),
            entry("save-a.json"),
        )
        val report = Advisor.report(entries, AdvisorLanguage.ENGLISH)!!
        assertTrue(report.rows.first().name.startsWith("Continue"))
        assertTrue(report.protection.startsWith("Basic protection"))
        assertTrue(report.protection.endsWith("1"))
        assertEquals("Saves to review · 2 of 5", report.summary)
    }

    @Test
    fun advisorMetadataFNVIsStableAcrossLanguagesAndSensitiveToFileSize() {
        for (language in AdvisorLanguage.entries) {
            val first = Advisor.report(
                listOf(entry(version = 130L, bytes = 1_024L, summaryGameSeconds = 0L)),
                language,
            )!!
            val second = Advisor.report(
                listOf(entry(version = 130L, bytes = 1_025L, summaryGameSeconds = 0L)),
                language,
            )!!
            val fingerprint = first.rows.first().fingerprint!!
            assertTrue(fingerprint, fingerprint.endsWith("e6a2b7f2a692ce05"))
            assertNotEquals(fingerprint, second.rows.first().fingerprint)
        }
    }

    @Test
    fun advisorFractionalSecondTimestampMatchesWholeSecondAndGuardsNonFinite() {
        val fractional = entry(version = 130L, bytes = 1_024L, savedAtEpochSec = 1_700_000_000.789, summaryGameSeconds = 0L)
        val nonFinite = entry("bad-date.json", version = 130L, bytes = 1_024L, savedAtEpochSec = Double.POSITIVE_INFINITY, summaryGameSeconds = 0L)
        val overflow = entry("huge-date.json", version = 130L, bytes = 1_024L, savedAtEpochSec = 9_223_372_036_854_775_808.0, summaryGameSeconds = 0L)
        val report = Advisor.report(listOf(fractional, nonFinite, overflow), AdvisorLanguage.ENGLISH)!!
        val fingerprint = report.rows[0].fingerprint!!
        assertTrue(fingerprint, fingerprint.endsWith("e6a2b7f2a692ce05"))
        assertNull(report.rows[1].fingerprint)
        assertNull(report.rows[2].fingerprint)
    }

    @Test
    fun advisorAllThreeLanguagesHaveDistinctNonemptyText() {
        val entries = listOf(
            entry(),
            entry("autosave-1.json"),
            entry("legacy.json", version = 30L),
            entry("large.json", bytes = Long.MAX_VALUE),
        )
        val translations = AdvisorLanguage.entries.map { language ->
            val report = Advisor.report(entries, language)!!
            val texts = mutableListOf(
                report.title,
                report.summary,
                report.protection,
                report.backupAdvice,
                report.atomicWrite,
            )
            for (row in report.rows) {
                texts.add(row.compatibility)
                texts.add(row.capacity)
            }
            assertTrue(texts.all { it.isNotEmpty() })
            texts
        }
        for (index in translations[0].indices) {
            assertEquals("index $index", 3, translations.map { it[index] }.toSet().size)
        }
    }

    // Cross-platform Swift source lock

    private fun swiftText(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    @Test
    fun swiftConstantsDigestAndCanonicalLinesMatchKotlinByteForByte() {
        val spec = swiftText("Sources/GamePresentation/SaveMigrationIntegritySpec.swift")
        val swiftInts = Regex("""static let (\w+) = ([\d_]+)""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        val expectedInts = mapOf(
            "minimumSupportedSchemaVersion" to Registry.MINIMUM_SUPPORTED_SCHEMA_VERSION,
            "currentSchemaVersion" to Registry.CURRENT_SCHEMA_VERSION,
            "maxDirectHopCount" to Registry.MAX_DIRECT_HOP_COUNT,
            "maxSavePayloadBytes" to Registry.MAX_SAVE_PAYLOAD_BYTES,
            "requiredHeaderBytes" to Registry.REQUIRED_HEADER_BYTES,
            "autosaveRotationLimit" to Registry.AUTOSAVE_ROTATION_LIMIT,
            "expectedCompressionRatioPercent" to Registry.EXPECTED_COMPRESSION_RATIO_PERCENT,
            "migrationDegradeDeadlineMs" to Registry.MIGRATION_DEGRADE_DEADLINE_MS,
            "perStepOverheadMs" to Registry.PER_STEP_OVERHEAD_MS,
        )
        assertEquals(expectedInts, swiftInts)

        val offsetHex = Regex("""static let fnvOffsetBasis: UInt64 = 0x([0-9A-Fa-f]+)""").find(spec)!!.groupValues[1].lowercase()
        val primeHex = Regex("""static let fnvPrime: UInt64 = 0x([0-9A-Fa-f]+)""").find(spec)!!.groupValues[1].lowercase()
        assertEquals(offsetHex, Engine.hex16(Registry.FNV_OFFSET_BASIS))
        assertEquals(primeHex, Engine.hex16(Registry.FNV_PRIME))

        val swiftLines = Regex("""expectedLine: "([^"]+)"""").findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(16, swiftLines.size)
        assertEquals(swiftLines, Registry.canonicalCases.map { it.expectedLine })
        assertEquals(swiftLines, Engine.canonicalLines())

        val testsSwift = swiftText("Tests/GamePresentationTests/SaveMigrationIntegrityTests.swift")
        val swiftDigest = Regex("""pinnedCanonicalDigest = "([0-9a-f]+)"""").find(testsSwift)!!.groupValues[1]
        assertEquals(swiftDigest, PINNED_CANONICAL_DIGEST)
        assertEquals(swiftDigest, Engine.canonicalDigest())
    }

    @Test
    fun swiftEnumsAndEpochsMatchKotlinInOrder() {
        val spec = swiftText("Sources/GamePresentation/SaveMigrationIntegritySpec.swift")
        assertEquals(
            listOf("exactMath", "gameDefault"),
            SaveIntegrityProvenance.entries.map { it.rawValue },
        )
        val swiftEnumBodies = Regex("""enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2] }

        fun swiftRawCases(enumName: String): List<String> {
            val body = swiftEnumBodies[enumName] ?: error("missing enum $enumName")
            return Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""").findAll(body)
                .map { it.groupValues[2].ifEmpty { it.groupValues[1] } }
                .toList()
        }

        assertEquals(swiftRawCases("SaveIntegrityProvenance"), SaveIntegrityProvenance.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveSlotKind"), SaveSlotKind.entries.map { it.rawValue })
        assertEquals(swiftRawCases("AtomicSavePhase"), AtomicSavePhase.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveMigrationPlanOutcome"), SaveMigrationPlanOutcome.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveSlotFault"), SaveSlotFault.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveSlotVerdict"), SaveSlotVerdict.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveRecoveryOutcome"), SaveRecoveryOutcome.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveConflictOutcome"), SaveConflictOutcome.entries.map { it.rawValue })
        assertEquals(swiftRawCases("SaveConflictSide"), SaveConflictSide.entries.map { it.rawValue })

        val swiftEpochs = Regex("""SaveMigrationEpoch\(id: "([^"]+)", fromVersion: (\d+), toVersion: (\d+), title: "([^"]+)", budgetMsPerVersion: (\d+)\)""")
            .findAll(spec)
            .map {
                SaveMigrationEpoch(
                    id = it.groupValues[1],
                    fromVersion = it.groupValues[2].toLong(),
                    toVersion = it.groupValues[3].toLong(),
                    title = it.groupValues[4],
                    budgetMsPerVersion = it.groupValues[5].toLong(),
                )
            }
            .toList()
        assertEquals(swiftEpochs, Registry.epochs)
    }

    @Test
    fun advisorTrilingualTemplatesMatchSwiftAndJapaneseTables() {
        val advisorKt = StringsAndWiringTestSources.source("SaveMigrationIntegrityAdvisor.kt")
        val advisorSwift = swiftText("Sources/GamePresentation/SaveMigrationIntegrityAdvisor.swift")
        val translationsDir = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations")
        val japaneseEntries = translationsDir.listFiles { file -> file.name.startsWith("Japanese_") && file.name.endsWith(".swift") }!!
            .flatMap { it.readLines() }
            .filter { '\t' in it }
            .associate { line ->
                val parts = line.split('\t', limit = 2)
                parts[0] to parts[1]
            }

        val expectedTemplates = listOf(
            "No earlier autosaves passed both checks." to "沒有通過版本與大小檢查的較早自動存檔。",
            "Basic protection · Earlier autosaves passing both checks · {0}" to "基本保護 · 通過檢查的較早自動存檔 {0} 份",
            "Rotation covered · Earlier autosaves passing both checks · {0}" to "輪替備份充足 · 通過檢查的較早自動存檔 {0} 份",
            "Save health · Current format v{0}" to "存檔健康度 · 目前格式 v{0}",
            "All save versions and sizes are within limits." to "所有存檔的版本與大小都符合限制。",
            "Saves to review · {0} of {1}" to "需留意 {0} 份，共 {1} 份存檔",
            "For {0} backups, keep {1} rotating autosaves and a separate copy before migration." to "建議保留 {0} 代備份，包含 {1} 份輪替自動存檔和 1 份遷移前另存的副本。",
            "A new save replaces the old file only after writing finishes." to "新存檔寫入完成後，才會整份取代原檔。",
            "Save v{0} · No migration needed" to "存檔 v{0} · 無須遷移",
            "Back up first, then migrate in stages · {0}" to "請先備份，再逐步遷移 · {0}",
            "Save v{0} · Update the app to open it." to "存檔 v{0} · 版本較新，請先更新 App 才能讀取。",
            "Save v{0} · Unsupported version" to "存檔 v{0} · 不支援此版本",
            "Save version unavailable" to "無法確認存檔版本",
            "Over the {0} MiB limit by {1} B" to "超出 {0} MiB 上限 {1} B",
            "Remaining until {0} MiB · {1} B" to "距 {0} MiB 上限還有 {1} B",
            "Metadata fingerprint · {0}" to "存檔摘要指紋 · {0}",
            "File size unavailable" to "無法確認檔案大小",
            "Continue · {0}" to "繼續遊戲 · {0}",
            "Autosave · {0}" to "自動存檔 · {0}",
        )

        val swiftNorm = advisorSwift.replace(Regex("""\\\(\w+(?:\.\w+)*\)"""), "{}")
        val ktNorm = advisorKt.replace(Regex("""\$\{\w+(?:\.\w+)*\}|\$\w+"""), "{}")
        for ((en, zh) in expectedTemplates) {
            val ja = japaneseEntries[en] ?: error("missing Japanese translation for: $en")
            val enAny = en.replace(Regex("""\{\d+\}"""), "{}")
            val zhAny = zh.replace(Regex("""\{\d+\}"""), "{}")
            val jaAny = ja.replace(Regex("""\{\d+\}"""), "{}")
            assertTrue("Swift missing EN: $enAny", swiftNorm.contains(enAny))
            assertTrue("Swift missing ZH: $zhAny", swiftNorm.contains(zhAny))
            assertTrue("Kotlin missing EN: $enAny", ktNorm.contains(enAny))
            assertTrue("Kotlin missing ZH: $zhAny", ktNorm.contains(zhAny))
            assertTrue("Kotlin missing JA: $jaAny", ktNorm.contains(jaAny))
        }
    }

    @Test
    fun specAndEngineArePureIntegerWithoutPlatformImports() {
        for (name in listOf("SaveMigrationIntegritySpec.kt", "SaveMigrationIntegrityEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name)
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
                .replace(Regex("\"[^\"]*\""), "\"\"")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it.startsWith("io.github.a91453.railwaygame.") })
            assertFalse("$name has floating-point", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code))
            assertFalse("$name names platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
        val advisorCode = StringsAndWiringTestSources.source("SaveMigrationIntegrityAdvisor.kt")
            .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("//.*"), "")
        assertFalse(Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(advisorCode))
    }
}
