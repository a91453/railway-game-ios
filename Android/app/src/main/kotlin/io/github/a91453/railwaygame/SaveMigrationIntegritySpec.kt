package io.github.a91453.railwaygame

/**
 * Decision 2097 (Android 1:1 port of iOS decision 1519,
 * `Sources/GamePresentation/SaveMigrationIntegritySpec.swift`): the contract
 * tables for opening a save of any earlier schema version, checking it with a
 * 64-bit FNV-1a checksum, writing it atomically with three backup generations,
 * recovering from a damaged primary file, and settling a local save against a
 * cloud save without silently losing either.
 *
 * Data and checks only: nothing here reads or writes a file, or changes any
 * save fixture, golden scenario, replay, or GameCore state. Every number is an
 * integer (`Long` / `ULong`).
 */

/** Where a contract number comes from. */
enum class SaveIntegrityProvenance(val rawValue: String) {
    /** Exact arithmetic or a fixed format width. */
    EXACT_MATH("exactMath"),

    /** A game default not yet measured on a device. */
    GAME_DEFAULT("gameDefault"),
}

/** One named contract number with its unit and provenance. */
data class SaveIntegrityTunable(
    val key: String,
    val value: Long,
    val unit: String,
    val provenance: SaveIntegrityProvenance,
)

/** The schema versions a build can open and the largest file it reads. */
data class SaveSchemaBounds(
    val minimumSupportedSchemaVersion: Long,
    val currentSchemaVersion: Long,
    val maxDirectHopCount: Long,
    val maxSavePayloadBytes: Long,
    val requiredHeaderBytes: Long,
)

/** One historical stretch of schema versions migrated as one step. */
data class SaveMigrationEpoch(
    val id: String,
    val fromVersion: Long,
    val toVersion: Long,
    val title: String,
    /** `gameDefault`: the time budget of one version inside this epoch. */
    val budgetMsPerVersion: Long,
)

/** The four files a save keeps, in the order a load tries them. */
enum class SaveSlotKind(val rawValue: String) {
    PRIMARY("primary"),
    AUTOSAVE_1("autosave-1"),
    AUTOSAVE_2("autosave-2"),
    PRE_MIGRATION_BACKUP("pre-migration-backup"),
}

/** How one slot is written and in which order a load tries it. */
data class SaveBackupGenerationRule(
    val slot: SaveSlotKind,
    val loadOrder: Int,
    val rotatesOnEveryCommit: Boolean,
    val writtenBeforeMigration: Boolean,
)

/** The four phases of an atomic save, in order. */
enum class AtomicSavePhase(val rawValue: String) {
    WRITE_TEMP_FILE("writeTempFile"),
    FSYNC_TEMP_AND_VERIFY_CHECKSUM("fsyncTempAndVerifyChecksum"),
    ROTATE_BACKUP_GENERATION("rotateBackupGeneration"),
    ATOMIC_RENAME_TO_LIVE("atomicRenameToLive"),
}

/** What the migration planner decides. */
enum class SaveMigrationPlanOutcome(val rawValue: String) {
    UP_TO_DATE("upToDate"),
    MIGRATE("migrate"),
    BLOCKED_MISSING_BACKUP("blockedMissingBackup"),
    REJECTED_UNSUPPORTED_LEGACY("rejectedUnsupportedLegacy"),
    REJECTED_NEWER_VERSION_REQUIRES_APP_UPDATE("rejectedNewerVersionRequiresAppUpdate"),
    REJECTED_INVALID_TARGET("rejectedInvalidTarget"),
}

/** One step of a migration chain, inside one epoch. */
data class SaveMigrationStep(
    val epochId: String,
    val fromVersion: Long,
    val toVersion: Long,
    val budgetMs: Long,
)

/** The planner's answer for one source and target version. */
data class SaveMigrationPlan(
    val outcome: SaveMigrationPlanOutcome,
    val steps: List<SaveMigrationStep>,
    val hopCount: Long,
    val estimatedBudgetMs: Long,
    val exceedsDegradeDeadline: Boolean,
)

/** The canonical metadata a checksum is taken over. */
data class SaveMetadataSummary(
    val schemaVersion: Long,
    val slot: String,
    val playedMinutes: Long,
    val savedAtUnixSec: Long,
    val payloadBytes: Long,
) {
    /** One line, fields in a fixed order, decimal integers only. */
    val canonicalString: String
        get() = "save-meta|schema=$schemaVersion|slot=$slot|played=$playedMinutes|savedAt=$savedAtUnixSec|bytes=$payloadBytes"
}

/** A damage applied to one slot of the recovery fixture. */
enum class SaveSlotFault(val rawValue: String) {
    NONE("none"),
    CHECKSUM_MISMATCH("checksumMismatch"),
    OVERSIZED("oversized"),
    HEADER_TRUNCATED("headerTruncated"),
    MISSING("missing"),
}

/** What a load finds in one slot. */
enum class SaveSlotVerdict(val rawValue: String) {
    VALID("valid"),
    CHECKSUM_MISMATCH("checksumMismatch"),
    OVERSIZED("oversized"),
    HEADER_TRUNCATED("headerTruncated"),
    MISSING("missing"),
}

/** One slot as a load sees it: its header, size, metadata and stored checksum. */
data class SaveSlotCandidate(
    val slot: SaveSlotKind,
    val isPresent: Boolean,
    val headerBytes: Long,
    val payloadBytes: Long,
    val schemaVersion: Long,
    /** The bytes as read (the canonical metadata, possibly damaged). */
    val contentBytes: ByteArray,
    val storedChecksumHex: String,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is SaveSlotCandidate) return false
        return slot == other.slot &&
            isPresent == other.isPresent &&
            headerBytes == other.headerBytes &&
            payloadBytes == other.payloadBytes &&
            schemaVersion == other.schemaVersion &&
            contentBytes.contentEquals(other.contentBytes) &&
            storedChecksumHex == other.storedChecksumHex
    }

    override fun hashCode(): Int {
        var result = slot.hashCode()
        result = 31 * result + isPresent.hashCode()
        result = 31 * result + headerBytes.hashCode()
        result = 31 * result + payloadBytes.hashCode()
        result = 31 * result + schemaVersion.hashCode()
        result = 31 * result + contentBytes.contentHashCode()
        result = 31 * result + storedChecksumHex.hashCode()
        return result
    }
}

/** What a load decides after checking the slots. */
enum class SaveRecoveryOutcome(val rawValue: String) {
    LOAD_PRIMARY("loadPrimary"),
    CORRUPTED_PRIMARY_FALLBACK_TO_BACKUP("corruptedPrimaryFallbackToBackup"),
    UNRECOVERABLE_REQUIRES_RECOVERY_PROMPT("unrecoverableRequiresRecoveryPrompt"),
}

data class SaveRecoveryDecision(
    val outcome: SaveRecoveryOutcome,
    val selectedSlot: SaveSlotKind?,
    val selectedSchemaVersion: Long?,
    val selectedChecksumHex: String?,
    val verdicts: List<SaveSlotVerdict>,
)

/** The metadata of the recovery fixture's slot, before any fault. */
data class SaveRecoveryFixtureSlot(
    val slot: SaveSlotKind,
    val schemaVersion: Long,
    val playedMinutes: Long,
    val savedAtUnixSec: Long,
)

/** One device's save, as the conflict check compares it. */
data class SaveDeviceSnapshot(
    val device: String,
    val schemaVersion: Long,
    val playedMinutes: Long,
    val savedAtUnixSec: Long,
    val payloadBytes: Long,
) {
    val summary: SaveMetadataSummary
        get() = SaveMetadataSummary(
            schemaVersion = schemaVersion,
            slot = SaveSlotKind.PRIMARY.rawValue,
            playedMinutes = playedMinutes,
            savedAtUnixSec = savedAtUnixSec,
            payloadBytes = payloadBytes,
        )
}

enum class SaveConflictOutcome(val rawValue: String) {
    IDENTICAL_NO_OP("identicalNoOp"),
    AUTO_SELECT_NEWER("autoSelectNewer"),
    CONFLICT_ASK_PLAYER_KEEP_BOTH("conflictAskPlayerKeepBoth"),
}

enum class SaveConflictSide(val rawValue: String) {
    LOCAL("local"),
    CLOUD("cloud"),
}

data class SaveConflictDecision(
    val outcome: SaveConflictOutcome,
    val selected: SaveConflictSide?,
    /** The sides kept in a backup slot (never deleted by the decision). */
    val preservedInBackup: List<SaveConflictSide>,
    val showsComparisonCard: Boolean,
    val localChecksumHex: String,
    val cloudChecksumHex: String,
)

/** The input of one canonical case or scenario. */
sealed class SaveIntegrityCaseInput {
    data class Plan(
        val source: Long,
        val target: Long,
        val hasPreMigrationBackup: Boolean,
    ) : SaveIntegrityCaseInput()

    data class Fnv(val text: String) : SaveIntegrityCaseInput()

    data class Tamper(val text: String) : SaveIntegrityCaseInput()

    data class Recovery(
        val payloadBytes: Long,
        val faults: List<SaveSlotFault>,
    ) : SaveIntegrityCaseInput()

    data class Conflict(
        val local: SaveDeviceSnapshot,
        val cloud: SaveDeviceSnapshot,
    ) : SaveIntegrityCaseInput()
}

/** A canonical case and its exact line. */
data class SaveIntegrityCanonicalCase(
    val id: String,
    val input: SaveIntegrityCaseInput,
    val expectedLine: String,
)

/** A real-world save scenario and the outcome it must reach. */
data class SaveIntegrityScenario(
    val id: String,
    val title: String,
    val input: SaveIntegrityCaseInput,
    val expectedOutcome: String,
)

/** Decision 1519's tables (Android 1:1 port, decision 2097). */
object SaveMigrationIntegrityRegistry {
    // Bounds (exactMath)

    const val MINIMUM_SUPPORTED_SCHEMA_VERSION = 1L
    const val CURRENT_SCHEMA_VERSION = 131L
    const val MAX_DIRECT_HOP_COUNT = 130L
    const val MAX_SAVE_PAYLOAD_BYTES = 33_554_432L
    const val REQUIRED_HEADER_BYTES = 24L

    // FNV-1a 64 (exactMath)

    const val FNV_OFFSET_BASIS: ULong = 0xCBF29CE484222325uL
    const val FNV_PRIME: ULong = 0x00000100000001B3uL

    // Pending device numbers (gameDefault)

    const val AUTOSAVE_ROTATION_LIMIT = 2L
    const val EXPECTED_COMPRESSION_RATIO_PERCENT = 35L
    const val MIGRATION_DEGRADE_DEADLINE_MS = 8_000L
    const val PER_STEP_OVERHEAD_MS = 100L

    val bounds = SaveSchemaBounds(
        minimumSupportedSchemaVersion = MINIMUM_SUPPORTED_SCHEMA_VERSION,
        currentSchemaVersion = CURRENT_SCHEMA_VERSION,
        maxDirectHopCount = MAX_DIRECT_HOP_COUNT,
        maxSavePayloadBytes = MAX_SAVE_PAYLOAD_BYTES,
        requiredHeaderBytes = REQUIRED_HEADER_BYTES,
    )

    val tunables: List<SaveIntegrityTunable> = listOf(
        SaveIntegrityTunable("minimumSupportedSchemaVersion", 1L, "version", SaveIntegrityProvenance.EXACT_MATH),
        SaveIntegrityTunable("currentSchemaVersion", 131L, "version", SaveIntegrityProvenance.EXACT_MATH),
        SaveIntegrityTunable("maxDirectHopCount", 130L, "count", SaveIntegrityProvenance.EXACT_MATH),
        SaveIntegrityTunable("maxSavePayloadBytes", 33_554_432L, "B", SaveIntegrityProvenance.EXACT_MATH),
        SaveIntegrityTunable("requiredHeaderBytes", 24L, "B", SaveIntegrityProvenance.EXACT_MATH),
        SaveIntegrityTunable("autosaveRotationLimit", 2L, "count", SaveIntegrityProvenance.GAME_DEFAULT),
        SaveIntegrityTunable("expectedCompressionRatioPercent", 35L, "%", SaveIntegrityProvenance.GAME_DEFAULT),
        SaveIntegrityTunable("migrationDegradeDeadlineMs", 8_000L, "ms", SaveIntegrityProvenance.GAME_DEFAULT),
        SaveIntegrityTunable("perStepOverheadMs", 100L, "ms", SaveIntegrityProvenance.GAME_DEFAULT),
    )

    /** Six epochs, contiguous, from version 1 to version 131. */
    val epochs: List<SaveMigrationEpoch> = listOf(
        SaveMigrationEpoch("E1", 1L, 30L, "基礎網格", 20L),
        SaveMigrationEpoch("E2", 30L, 65L, "時刻表與車庫", 30L),
        SaveMigrationEpoch("E3", 65L, 95L, "實景地圖與多語", 40L),
        SaveMigrationEpoch("E4", 95L, 115L, "閉塞號誌與票務", 30L),
        SaveMigrationEpoch("E5", 115L, 125L, "多區延伸與編組", 40L),
        SaveMigrationEpoch("E6", 125L, 131L, "1.0 正式結構", 50L),
    )

    /** The live file and its three backup generations, in load order. */
    val backupRules: List<SaveBackupGenerationRule> = listOf(
        SaveBackupGenerationRule(SaveSlotKind.PRIMARY, 0, rotatesOnEveryCommit = false, writtenBeforeMigration = false),
        SaveBackupGenerationRule(SaveSlotKind.AUTOSAVE_1, 1, rotatesOnEveryCommit = true, writtenBeforeMigration = false),
        SaveBackupGenerationRule(SaveSlotKind.AUTOSAVE_2, 2, rotatesOnEveryCommit = true, writtenBeforeMigration = false),
        SaveBackupGenerationRule(SaveSlotKind.PRE_MIGRATION_BACKUP, 3, rotatesOnEveryCommit = false, writtenBeforeMigration = true),
    )

    /** The recovery fixture: what each slot holds before a fault is applied. */
    val recoveryFixture: List<SaveRecoveryFixtureSlot> = listOf(
        SaveRecoveryFixtureSlot(SaveSlotKind.PRIMARY, 130L, 4_800L, 1_765_800_000L),
        SaveRecoveryFixtureSlot(SaveSlotKind.AUTOSAVE_1, 130L, 4_790L, 1_765_799_400L),
        SaveRecoveryFixtureSlot(SaveSlotKind.AUTOSAVE_2, 130L, 4_780L, 1_765_798_800L),
        SaveRecoveryFixtureSlot(SaveSlotKind.PRE_MIGRATION_BACKUP, 126L, 4_700L, 1_765_790_000L),
    )

    /** Twelve real-world scenarios. */
    val scenarios: List<SaveIntegrityScenario> = listOf(
        SaveIntegrityScenario(
            "S01",
            "v130 原版存檔直接開啟",
            SaveIntegrityCaseInput.Plan(130L, 130L, false),
            "upToDate",
        ),
        SaveIntegrityScenario(
            "S02",
            "v1 遠古存檔貫穿六段里程碑",
            SaveIntegrityCaseInput.Plan(1L, 130L, true),
            "migrate",
        ),
        SaveIntegrityScenario(
            "S03",
            "v126 到 v130 單段遷移",
            SaveIntegrityCaseInput.Plan(126L, 130L, true),
            "migrate",
        ),
        SaveIntegrityScenario(
            "S04",
            "未先建立遷移前備份遭攔截",
            SaveIntegrityCaseInput.Plan(126L, 130L, false),
            "blockedMissingBackup",
        ),
        SaveIntegrityScenario(
            "S05",
            "較新版 v131 存檔請玩家更新 App",
            SaveIntegrityCaseInput.Plan(131L, 130L, true),
            "rejectedNewerVersionRequiresAppUpdate",
        ),
        SaveIntegrityScenario(
            "S06",
            "主檔雜湊不符切回 autosave-1",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE),
            ),
            "corruptedPrimaryFallbackToBackup",
        ),
        SaveIntegrityScenario(
            "S07",
            "主檔與前兩代備份皆毀由遷移前備份救回",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.NONE),
            ),
            "corruptedPrimaryFallbackToBackup",
        ),
        SaveIntegrityScenario(
            "S08",
            "四檔全毀請玩家進入復原提示",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.MISSING, SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.OVERSIZED),
            ),
            "unrecoverableRequiresRecoveryPrompt",
        ),
        SaveIntegrityScenario(
            "S09",
            "超過 32 MiB 的異常主檔被拒",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.OVERSIZED, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE),
            ),
            "corruptedPrimaryFallbackToBackup",
        ),
        SaveIntegrityScenario(
            "S10",
            "iPad 離線多玩與 iPhone 較晚存檔分歧",
            SaveIntegrityCaseInput.Conflict(
                local = SaveDeviceSnapshot("iPad", 130L, 4_840L, 1_765_803_000L, 2_400_000L),
                cloud = SaveDeviceSnapshot("iPhone", 130L, 4_800L, 1_765_806_600L, 2_400_000L),
            ),
            "conflictAskPlayerKeepBoth",
        ),
        SaveIntegrityScenario(
            "S11",
            "FNV-1a 已知向量",
            SaveIntegrityCaseInput.Fnv("a"),
            "af63dc4c8601ec8c",
        ),
        SaveIntegrityScenario(
            "S12",
            "單字元竄改偵測",
            SaveIntegrityCaseInput.Tamper("save-meta|schema=130|slot=primary|played=4800|savedAt=1765800000|bytes=2400000"),
            "tamperDetected",
        ),
    )

    /** Sixteen canonical cases and their exact lines. */
    val canonicalCases: List<SaveIntegrityCanonicalCase> = listOf(
        SaveIntegrityCanonicalCase(
            "K01",
            SaveIntegrityCaseInput.Plan(130L, 130L, true),
            "K01 plan 130->130 backup=yes => upToDate steps=0 hops=0 budgetMs=0 path=-",
        ),
        SaveIntegrityCanonicalCase(
            "K02",
            SaveIntegrityCaseInput.Plan(1L, 130L, true),
            "K02 plan 1->130 backup=yes => migrate steps=6 hops=129 budgetMs=4680 path=1>30>65>95>115>125>130",
        ),
        SaveIntegrityCanonicalCase(
            "K03",
            SaveIntegrityCaseInput.Plan(126L, 130L, true),
            "K03 plan 126->130 backup=yes => migrate steps=1 hops=4 budgetMs=300 path=126>130",
        ),
        SaveIntegrityCanonicalCase(
            "K04",
            SaveIntegrityCaseInput.Plan(126L, 130L, false),
            "K04 plan 126->130 backup=no => blockedMissingBackup steps=0 hops=0 budgetMs=0 path=-",
        ),
        SaveIntegrityCanonicalCase(
            "K05",
            SaveIntegrityCaseInput.Plan(131L, 130L, true),
            "K05 plan 131->130 backup=yes => rejectedNewerVersionRequiresAppUpdate steps=0 hops=0 budgetMs=0 path=-",
        ),
        SaveIntegrityCanonicalCase(
            "K06",
            SaveIntegrityCaseInput.Plan(0L, 130L, true),
            "K06 plan 0->130 backup=yes => rejectedUnsupportedLegacy steps=0 hops=0 budgetMs=0 path=-",
        ),
        SaveIntegrityCanonicalCase(
            "K07",
            SaveIntegrityCaseInput.Fnv(""),
            "K07 fnv utf8Bytes=0 => cbf29ce484222325",
        ),
        SaveIntegrityCanonicalCase(
            "K08",
            SaveIntegrityCaseInput.Fnv("a"),
            "K08 fnv utf8Bytes=1 => af63dc4c8601ec8c",
        ),
        SaveIntegrityCanonicalCase(
            "K09",
            SaveIntegrityCaseInput.Tamper("save-meta|schema=130|slot=primary|played=4800|savedAt=1765800000|bytes=2400000"),
            "K09 tamper utf8Bytes=78 base=262766cfb77d616f tampered=262765cfb77d5fbc => tamperDetected",
        ),
        SaveIntegrityCanonicalCase(
            "K10",
            SaveIntegrityCaseInput.Recovery(
                33_554_432L,
                listOf(SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE),
            ),
            "K10 recovery bytes=33554432 faults=none,none,none,none => loadPrimary slot=primary schema=130 checksum=256edbac3a2d4736 verdicts=valid,valid,valid,valid",
        ),
        SaveIntegrityCanonicalCase(
            "K11",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.NONE, SaveSlotFault.NONE, SaveSlotFault.NONE),
            ),
            "K11 recovery bytes=2400000 faults=checksumMismatch,none,none,none => corruptedPrimaryFallbackToBackup slot=autosave-1 schema=130 checksum=6d26c615121c622a verdicts=checksumMismatch,valid,valid,valid",
        ),
        SaveIntegrityCanonicalCase(
            "K12",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.OVERSIZED, SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.NONE),
            ),
            "K12 recovery bytes=2400000 faults=oversized,headerTruncated,checksumMismatch,none => corruptedPrimaryFallbackToBackup slot=pre-migration-backup schema=126 checksum=79894e441e64f3b2 verdicts=oversized,headerTruncated,checksumMismatch,valid",
        ),
        SaveIntegrityCanonicalCase(
            "K13",
            SaveIntegrityCaseInput.Recovery(
                2_400_000L,
                listOf(SaveSlotFault.CHECKSUM_MISMATCH, SaveSlotFault.MISSING, SaveSlotFault.HEADER_TRUNCATED, SaveSlotFault.OVERSIZED),
            ),
            "K13 recovery bytes=2400000 faults=checksumMismatch,missing,headerTruncated,oversized => unrecoverableRequiresRecoveryPrompt slot=- schema=- checksum=- verdicts=checksumMismatch,missing,headerTruncated,oversized",
        ),
        SaveIntegrityCanonicalCase(
            "K14",
            SaveIntegrityCaseInput.Conflict(
                local = SaveDeviceSnapshot("iPhone", 130L, 4_800L, 1_765_800_000L, 2_400_000L),
                cloud = SaveDeviceSnapshot("iPad", 130L, 4_800L, 1_765_800_000L, 2_400_000L),
            ),
            "K14 conflict local=iPhone/130/4800/1765800000/262766cfb77d616f cloud=iPad/130/4800/1765800000/262766cfb77d616f => identicalNoOp pick=- keep=- card=no",
        ),
        SaveIntegrityCanonicalCase(
            "K15",
            SaveIntegrityCaseInput.Conflict(
                local = SaveDeviceSnapshot("iPhone", 130L, 4_800L, 1_765_800_000L, 2_400_000L),
                cloud = SaveDeviceSnapshot("iPad", 130L, 4_860L, 1_765_806_000L, 2_410_000L),
            ),
            "K15 conflict local=iPhone/130/4800/1765800000/262766cfb77d616f cloud=iPad/130/4860/1765806000/fb234a3662457534 => autoSelectNewer pick=cloud keep=local card=no",
        ),
        SaveIntegrityCanonicalCase(
            "K16",
            SaveIntegrityCaseInput.Conflict(
                local = SaveDeviceSnapshot("iPad", 130L, 4_840L, 1_765_803_000L, 2_400_000L),
                cloud = SaveDeviceSnapshot("iPhone", 130L, 4_800L, 1_765_806_600L, 2_400_000L),
            ),
            "K16 conflict local=iPad/130/4840/1765803000/bf8c67766565ffc4 cloud=iPhone/130/4800/1765806600/0d3412899a78f34f => conflictAskPlayerKeepBoth pick=- keep=local,cloud card=yes",
        ),
    )
}
