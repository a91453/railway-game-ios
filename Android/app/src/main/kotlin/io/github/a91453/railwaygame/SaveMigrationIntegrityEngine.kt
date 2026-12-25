package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.SaveMigrationIntegrityRegistry as Registry

/**
 * Decision 2097 (Android 1:1 port of iOS decision 1519,
 * `Sources/GamePresentation/SaveMigrationIntegrityEngine.swift`): the pure
 * deterministic engine over [SaveMigrationIntegrityRegistry]'s tables.
 *
 * 1. The schema migration planner and its pre-migration backup guard.
 * 2. 64-bit FNV-1a over bytes, the atomic commit and the recovery chain
 *    over the live file and its three backup generations.
 * 3. The cross-device conflict rule (local save against cloud save).
 * 4. The sixteen canonical cases, each formatted as one exact line, and a
 *    self-check of the registry.
 *
 * Integers only (`Long` and `ULong` with wrapping multiplication); no floating
 * point, no clock, no file system, no randomness.
 */

/** The backup ring's checksums (16 hex digits each), `null` for an empty slot. */
data class SaveBackupRing(
    val live: String?,
    val autosave1: String?,
    val autosave2: String?,
    val preMigrationBackup: String?,
) {
    /**
     * `rotateBackupGeneration`: autosave-2 takes autosave-1, autosave-1
     * takes the live file; the live file is untouched until the rename.
     */
    fun rotated(): SaveBackupRing = SaveBackupRing(
        live = live,
        autosave1 = live,
        autosave2 = autosave1,
        preMigrationBackup = preMigrationBackup,
    )

    /** The copy a migration requires before it starts. */
    fun snapshottingBeforeMigration(): SaveBackupRing = SaveBackupRing(
        live = live,
        autosave1 = autosave1,
        autosave2 = autosave2,
        preMigrationBackup = live,
    )

    /** Whether the pre-migration backup holds the live file as it is now. */
    val hasPreMigrationBackup: Boolean
        get() = live != null && preMigrationBackup == live
}

/** Why an atomic commit stopped. */
enum class AtomicSaveCommitFailure(val rawValue: String) {
    TEMP_CHECKSUM_MISMATCH("tempChecksumMismatch"),
    PAYLOAD_TOO_LARGE("payloadTooLarge"),
    INTERRUPTED("interrupted"),
}

data class AtomicSaveCommitResult(
    val completedPhases: List<AtomicSavePhase>,
    val ring: SaveBackupRing,
    val committed: Boolean,
    val failure: AtomicSaveCommitFailure?,
)

object SaveMigrationIntegrityEngine {
    // 1. Migration planner

    fun planMigration(
        sourceVersion: Long,
        targetVersion: Long,
        hasPreMigrationBackup: Boolean,
    ): SaveMigrationPlan {
        fun refused(outcome: SaveMigrationPlanOutcome) = SaveMigrationPlan(
            outcome = outcome,
            steps = emptyList(),
            hopCount = 0L,
            estimatedBudgetMs = 0L,
            exceedsDegradeDeadline = false,
        )
        if (targetVersion < Registry.MINIMUM_SUPPORTED_SCHEMA_VERSION ||
            targetVersion > Registry.CURRENT_SCHEMA_VERSION
        ) {
            return refused(SaveMigrationPlanOutcome.REJECTED_INVALID_TARGET)
        }
        if (sourceVersion == targetVersion) return refused(SaveMigrationPlanOutcome.UP_TO_DATE)
        if (sourceVersion < Registry.MINIMUM_SUPPORTED_SCHEMA_VERSION) {
            return refused(SaveMigrationPlanOutcome.REJECTED_UNSUPPORTED_LEGACY)
        }
        if (sourceVersion > targetVersion) {
            return refused(SaveMigrationPlanOutcome.REJECTED_NEWER_VERSION_REQUIRES_APP_UPDATE)
        }
        if (!hasPreMigrationBackup) return refused(SaveMigrationPlanOutcome.BLOCKED_MISSING_BACKUP)

        val steps = mutableListOf<SaveMigrationStep>()
        var budget = 0L
        for (epoch in Registry.epochs) {
            val from = maxOf(sourceVersion, epoch.fromVersion)
            val to = minOf(targetVersion, epoch.toVersion)
            if (from >= to) continue
            val stepBudget = (to - from) * epoch.budgetMsPerVersion + Registry.PER_STEP_OVERHEAD_MS
            steps.add(SaveMigrationStep(epoch.id, from, to, stepBudget))
            budget += stepBudget
        }
        val hops = targetVersion - sourceVersion
        check(hops <= Registry.MAX_DIRECT_HOP_COUNT) {
            "Decision 1519: a chain longer than maxDirectHopCount"
        }
        return SaveMigrationPlan(
            outcome = SaveMigrationPlanOutcome.MIGRATE,
            steps = steps,
            hopCount = hops,
            estimatedBudgetMs = budget,
            exceedsDegradeDeadline = budget > Registry.MIGRATION_DEGRADE_DEADLINE_MS,
        )
    }

    /** The expected compressed size of a payload (`gameDefault` ratio). */
    fun expectedCompressedBytes(payloadBytes: Long): Long =
        payloadBytes * Registry.EXPECTED_COMPRESSION_RATIO_PERCENT / 100L

    // 2. FNV-1a, atomic commit, recovery

    fun fnv1a64(bytes: ByteArray): ULong {
        var hash = Registry.FNV_OFFSET_BASIS
        for (byte in bytes) {
            hash = hash xor (byte.toInt() and 0xFF).toULong()
            hash *= Registry.FNV_PRIME
        }
        return hash
    }

    fun fnv1a64(text: String): ULong = fnv1a64(text.encodeToByteArray())

    /** Sixteen lowercase hex digits, zero-padded. */
    fun hex16(value: ULong): String {
        val digits = "0123456789abcdef"
        val out = CharArray(16)
        var shift = 60
        var index = 0
        while (shift >= 0) {
            out[index] = digits[((value shr shift) and 0xFuL).toInt()]
            shift -= 4
            index += 1
        }
        return String(out)
    }

    fun checksumHex(text: String): String = hex16(fnv1a64(text))

    /** One-byte damage: the lowest bit of the last byte flipped. */
    fun tamperLastByte(bytes: ByteArray): ByteArray {
        if (bytes.isEmpty()) return bytes
        val copy = bytes.copyOf()
        copy[copy.size - 1] = (copy[copy.size - 1].toInt() xor 0x01).toByte()
        return copy
    }

    /**
     * The four phases of a save, stopping at the first failure or at
     * [interruptedAfter] (a crash or a lost battery right after it).
     */
    fun atomicCommit(
        ring: SaveBackupRing,
        newSummary: String,
        tempFileChecksumHex: String,
        payloadBytes: Long,
        interruptedAfter: AtomicSavePhase? = null,
    ): AtomicSaveCommitResult {
        val done = mutableListOf<AtomicSavePhase>()
        var current = ring
        if (payloadBytes > Registry.MAX_SAVE_PAYLOAD_BYTES) {
            return AtomicSaveCommitResult(
                completedPhases = emptyList(),
                ring = ring,
                committed = false,
                failure = AtomicSaveCommitFailure.PAYLOAD_TOO_LARGE,
            )
        }
        for (phase in AtomicSavePhase.entries) {
            when (phase) {
                AtomicSavePhase.WRITE_TEMP_FILE -> Unit
                AtomicSavePhase.FSYNC_TEMP_AND_VERIFY_CHECKSUM -> {
                    if (tempFileChecksumHex != checksumHex(newSummary)) {
                        return AtomicSaveCommitResult(
                            completedPhases = done,
                            ring = ring,
                            committed = false,
                            failure = AtomicSaveCommitFailure.TEMP_CHECKSUM_MISMATCH,
                        )
                    }
                }
                AtomicSavePhase.ROTATE_BACKUP_GENERATION -> {
                    current = current.rotated()
                }
                AtomicSavePhase.ATOMIC_RENAME_TO_LIVE -> {
                    current = current.copy(live = tempFileChecksumHex)
                }
            }
            done.add(phase)
            if (phase == interruptedAfter && phase != AtomicSavePhase.ATOMIC_RENAME_TO_LIVE) {
                return AtomicSaveCommitResult(
                    completedPhases = done,
                    ring = current,
                    committed = false,
                    failure = AtomicSaveCommitFailure.INTERRUPTED,
                )
            }
        }
        return AtomicSaveCommitResult(
            completedPhases = done,
            ring = current,
            committed = true,
            failure = null,
        )
    }

    /**
     * What a load finds in one slot: missing, then size (cheap, from the
     * file's length), then the header, then the checksum.
     */
    fun verdict(candidate: SaveSlotCandidate): SaveSlotVerdict {
        if (!candidate.isPresent) return SaveSlotVerdict.MISSING
        if (candidate.payloadBytes > Registry.MAX_SAVE_PAYLOAD_BYTES) return SaveSlotVerdict.OVERSIZED
        if (candidate.headerBytes < Registry.REQUIRED_HEADER_BYTES) return SaveSlotVerdict.HEADER_TRUNCATED
        if (hex16(fnv1a64(candidate.contentBytes)) != candidate.storedChecksumHex) {
            return SaveSlotVerdict.CHECKSUM_MISMATCH
        }
        return SaveSlotVerdict.VALID
    }

    /** Tries the slots in the backup rules' load order. */
    fun recover(candidates: List<SaveSlotCandidate>): SaveRecoveryDecision {
        val ordered = Registry.backupRules.sortedBy { it.loadOrder }
        val verdicts = mutableListOf<SaveSlotVerdict>()
        var chosen: SaveSlotCandidate? = null
        for (rule in ordered) {
            val candidate = candidates.firstOrNull { it.slot == rule.slot }
            val verdictHere = if (candidate != null) {
                val evaluated = verdict(candidate)
                if (evaluated == SaveSlotVerdict.VALID && chosen == null) {
                    chosen = candidate
                }
                evaluated
            } else {
                SaveSlotVerdict.MISSING
            }
            verdicts.add(verdictHere)
        }
        if (chosen == null) {
            return SaveRecoveryDecision(
                outcome = SaveRecoveryOutcome.UNRECOVERABLE_REQUIRES_RECOVERY_PROMPT,
                selectedSlot = null,
                selectedSchemaVersion = null,
                selectedChecksumHex = null,
                verdicts = verdicts,
            )
        }
        return SaveRecoveryDecision(
            outcome = if (chosen.slot == SaveSlotKind.PRIMARY) {
                SaveRecoveryOutcome.LOAD_PRIMARY
            } else {
                SaveRecoveryOutcome.CORRUPTED_PRIMARY_FALLBACK_TO_BACKUP
            },
            selectedSlot = chosen.slot,
            selectedSchemaVersion = chosen.schemaVersion,
            selectedChecksumHex = chosen.storedChecksumHex,
            verdicts = verdicts,
        )
    }

    /** The recovery fixture's four slots with one fault each. */
    fun recoveryCandidates(payloadBytes: Long, faults: List<SaveSlotFault>): List<SaveSlotCandidate> {
        require(faults.size == Registry.recoveryFixture.size) {
            "Decision 1519: one fault per slot"
        }
        return Registry.recoveryFixture.zip(faults).map { (fixture, fault) ->
            val bytes = if (fault == SaveSlotFault.OVERSIZED) {
                Registry.MAX_SAVE_PAYLOAD_BYTES + 1L
            } else {
                payloadBytes
            }
            val summary = SaveMetadataSummary(
                schemaVersion = fixture.schemaVersion,
                slot = fixture.slot.rawValue,
                playedMinutes = fixture.playedMinutes,
                savedAtUnixSec = fixture.savedAtUnixSec,
                payloadBytes = bytes,
            ).canonicalString
            val original = summary.encodeToByteArray()
            SaveSlotCandidate(
                slot = fixture.slot,
                isPresent = fault != SaveSlotFault.MISSING,
                headerBytes = if (fault == SaveSlotFault.HEADER_TRUNCATED) {
                    Registry.REQUIRED_HEADER_BYTES - 1L
                } else {
                    Registry.REQUIRED_HEADER_BYTES
                },
                payloadBytes = bytes,
                schemaVersion = fixture.schemaVersion,
                contentBytes = if (fault == SaveSlotFault.CHECKSUM_MISMATCH) {
                    tamperLastByte(original)
                } else {
                    original
                },
                storedChecksumHex = hex16(fnv1a64(original)),
            )
        }
    }

    // 3. Cross-device conflict

    fun resolveConflict(local: SaveDeviceSnapshot, cloud: SaveDeviceSnapshot): SaveConflictDecision {
        val localHex = checksumHex(local.summary.canonicalString)
        val cloudHex = checksumHex(cloud.summary.canonicalString)
        fun decision(
            outcome: SaveConflictOutcome,
            selected: SaveConflictSide?,
            kept: List<SaveConflictSide>,
        ) = SaveConflictDecision(
            outcome = outcome,
            selected = selected,
            preservedInBackup = kept,
            showsComparisonCard = outcome == SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH,
            localChecksumHex = localHex,
            cloudChecksumHex = cloudHex,
        )
        if (localHex == cloudHex) {
            return decision(SaveConflictOutcome.IDENTICAL_NO_OP, null, emptyList())
        }
        // A save this build cannot read is never chosen or overwritten silently.
        if (local.schemaVersion > Registry.CURRENT_SCHEMA_VERSION ||
            cloud.schemaVersion > Registry.CURRENT_SCHEMA_VERSION
        ) {
            return decision(
                SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH,
                null,
                listOf(SaveConflictSide.LOCAL, SaveConflictSide.CLOUD),
            )
        }
        if (local.playedMinutes > cloud.playedMinutes && local.savedAtUnixSec >= cloud.savedAtUnixSec) {
            return decision(SaveConflictOutcome.AUTO_SELECT_NEWER, SaveConflictSide.LOCAL, listOf(SaveConflictSide.CLOUD))
        }
        if (cloud.playedMinutes > local.playedMinutes && cloud.savedAtUnixSec >= local.savedAtUnixSec) {
            return decision(SaveConflictOutcome.AUTO_SELECT_NEWER, SaveConflictSide.CLOUD, listOf(SaveConflictSide.LOCAL))
        }
        return decision(
            SaveConflictOutcome.CONFLICT_ASK_PLAYER_KEEP_BOTH,
            null,
            listOf(SaveConflictSide.LOCAL, SaveConflictSide.CLOUD),
        )
    }

    // 4. Canonical lines and self-check

    /** The outcome a scenario names (an outcome's raw value, or a checksum). */
    fun outcome(input: SaveIntegrityCaseInput): String = when (input) {
        is SaveIntegrityCaseInput.Plan ->
            planMigration(input.source, input.target, input.hasPreMigrationBackup).outcome.rawValue
        is SaveIntegrityCaseInput.Fnv ->
            checksumHex(input.text)
        is SaveIntegrityCaseInput.Tamper -> {
            val bytes = input.text.encodeToByteArray()
            if (bytes.isEmpty()) {
                "tamperNotApplicable"
            } else if (fnv1a64(bytes) != fnv1a64(tamperLastByte(bytes))) {
                "tamperDetected"
            } else {
                "tamperMissed"
            }
        }
        is SaveIntegrityCaseInput.Recovery ->
            recover(recoveryCandidates(input.payloadBytes, input.faults)).outcome.rawValue
        is SaveIntegrityCaseInput.Conflict ->
            resolveConflict(input.local, input.cloud).outcome.rawValue
    }

    fun line(id: String, input: SaveIntegrityCaseInput): String = when (input) {
        is SaveIntegrityCaseInput.Plan -> {
            val plan = planMigration(input.source, input.target, input.hasPreMigrationBackup)
            val path = if (plan.steps.isEmpty()) {
                "-"
            } else {
                (listOf(plan.steps[0].fromVersion) + plan.steps.map { it.toVersion }).joinToString(">")
            }
            "$id plan ${input.source}->${input.target} backup=${if (input.hasPreMigrationBackup) "yes" else "no"} => " +
                "${plan.outcome.rawValue} steps=${plan.steps.size} hops=${plan.hopCount} budgetMs=${plan.estimatedBudgetMs} path=$path"
        }
        is SaveIntegrityCaseInput.Fnv -> {
            val utf8Count = input.text.encodeToByteArray().size
            "$id fnv utf8Bytes=$utf8Count => ${checksumHex(input.text)}"
        }
        is SaveIntegrityCaseInput.Tamper -> {
            val bytes = input.text.encodeToByteArray()
            "$id tamper utf8Bytes=${bytes.size} base=${hex16(fnv1a64(bytes))} " +
                "tampered=${hex16(fnv1a64(tamperLastByte(bytes)))} => ${outcome(input)}"
        }
        is SaveIntegrityCaseInput.Recovery -> {
            val decision = recover(recoveryCandidates(input.payloadBytes, input.faults))
            val schema = decision.selectedSchemaVersion?.toString() ?: "-"
            val faultsText = input.faults.joinToString(",") { it.rawValue }
            val verdictsText = decision.verdicts.joinToString(",") { it.rawValue }
            "$id recovery bytes=${input.payloadBytes} faults=$faultsText => " +
                "${decision.outcome.rawValue} slot=${decision.selectedSlot?.rawValue ?: "-"} " +
                "schema=$schema checksum=${decision.selectedChecksumHex ?: "-"} verdicts=$verdictsText"
        }
        is SaveIntegrityCaseInput.Conflict -> {
            val decision = resolveConflict(input.local, input.cloud)
            fun side(s: SaveDeviceSnapshot, hex: String) =
                "${s.device}/${s.schemaVersion}/${s.playedMinutes}/${s.savedAtUnixSec}/$hex"
            val kept = if (decision.preservedInBackup.isEmpty()) {
                "-"
            } else {
                decision.preservedInBackup.joinToString(",") { it.rawValue }
            }
            "$id conflict local=${side(input.local, decision.localChecksumHex)} " +
                "cloud=${side(input.cloud, decision.cloudChecksumHex)} => " +
                "${decision.outcome.rawValue} pick=${decision.selected?.rawValue ?: "-"} " +
                "keep=$kept card=${if (decision.showsComparisonCard) "yes" else "no"}"
        }
    }

    fun canonicalLines(): List<String> = Registry.canonicalCases.map { line(it.id, it.input) }

    /**
     * FNV-1a of the sixteen lines joined by newlines, pinned by the tests
     * and recomputed by the audit.
     */
    fun canonicalDigest(): String = checksumHex(canonicalLines().joinToString("\n"))

    /** Every way the registry breaks the contract; empty when it holds. */
    fun selfCheck(): List<String> {
        val issues = mutableListOf<String>()
        val b = Registry.bounds
        if (b.minimumSupportedSchemaVersion != 1L) issues.add("minimum schema version is not 1")
        if (b.maxDirectHopCount != b.currentSchemaVersion - b.minimumSupportedSchemaVersion) {
            issues.add("maxDirectHopCount is not current - minimum")
        }
        if (b.maxSavePayloadBytes != 32L * 1_024L * 1_024L) {
            issues.add("maxSavePayloadBytes is not 32 MiB")
        }
        if (b.requiredHeaderBytes != 4L + 4L + 8L + 8L) {
            issues.add("requiredHeaderBytes is not magic+version+length+checksum")
        }
        if (Registry.epochs.size != 6) issues.add("epochs: ${Registry.epochs.size}, not 6")
        if (Registry.epochs.firstOrNull()?.fromVersion != b.minimumSupportedSchemaVersion) {
            issues.add("first epoch does not start at the minimum")
        }
        if (Registry.epochs.lastOrNull()?.toVersion != b.currentSchemaVersion) {
            issues.add("last epoch does not end at the current version")
        }
        for ((previous, next) in Registry.epochs.zipWithNext()) {
            if (previous.toVersion != next.fromVersion) {
                issues.add("epochs ${previous.id} and ${next.id} are not contiguous")
            }
        }
        for (epoch in Registry.epochs) {
            if (epoch.fromVersion >= epoch.toVersion || epoch.budgetMsPerVersion <= 0L) {
                issues.add("epoch ${epoch.id} is empty or has no budget")
            }
        }
        if (Registry.backupRules.map { it.slot } != SaveSlotKind.entries) {
            issues.add("backup rules are not in slot order")
        }
        if (Registry.backupRules.map { it.loadOrder } != SaveSlotKind.entries.indices.toList()) {
            issues.add("load order is not 0, 1, 2, 3")
        }
        if (Registry.backupRules.count { it.rotatesOnEveryCommit }.toLong() != Registry.AUTOSAVE_ROTATION_LIMIT) {
            issues.add("rotating slots differ from autosaveRotationLimit")
        }
        if (Registry.recoveryFixture.map { it.slot } != SaveSlotKind.entries) {
            issues.add("recovery fixture is not in slot order")
        }
        if (Registry.scenarios.size != 12) issues.add("scenarios: ${Registry.scenarios.size}, not 12")
        if (Registry.canonicalCases.size != 16) issues.add("canonical cases: ${Registry.canonicalCases.size}, not 16")
        for (scenario in Registry.scenarios) {
            val actual = outcome(scenario.input)
            if (actual != scenario.expectedOutcome) {
                issues.add("${scenario.id}: $actual, expected ${scenario.expectedOutcome}")
            }
        }
        for (item in Registry.canonicalCases) {
            val actual = line(item.id, item.input)
            if (actual != item.expectedLine) {
                issues.add("${item.id}: $actual")
            }
        }
        val tunableValues = Registry.tunables.associate { it.key to it.value }
        val declared = listOf(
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
        for ((key, value) in declared) {
            if (tunableValues[key] != value) {
                issues.add("tunable $key differs from its constant")
            }
        }
        return issues
    }
}
