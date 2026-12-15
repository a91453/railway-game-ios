// Decision 1519 (SAVE-MIGRATION-INTEGRITY-CONTRACT-SPEC): the App Store
// 1.0 contract for opening a save of any earlier schema version, checking
// it with a 64-bit FNV-1a checksum, writing it atomically with three
// backup generations, recovering from a damaged primary file, and settling
// a local save against a cloud save without silently losing either.
//
// Data and checks only: nothing here reads or writes a file, changes
// `SavedGame`, its version (130), a fixture in `SaveFixtures/`, a golden
// scenario or a replay. ``SaveMigrationIntegrityEngine`` computes on these
// tables; `SaveMigrationIntegrityTests` holds the sixteen canonical cases
// to their lines, and
// `tools/save-audit/save_migration_integrity_audit.py --check` recomputes
// the same lines from this file with its own port of the engine.
//
// Every number is an integer: versions, bytes (`B`), milliseconds (`ms`),
// seconds since 1970 (`s`), minutes played. A value that is exact
// arithmetic is `exactMath`; one not yet measured on a device is
// `gameDefault` and listed by the audit's `--pending`.

import Foundation

/// Where a contract number comes from.
enum SaveIntegrityProvenance: String, Codable, Equatable, Sendable {
    /// Exact arithmetic or a fixed format width.
    case exactMath
    /// A game default not yet measured on a device.
    case gameDefault
}

/// One named contract number with its unit and provenance.
struct SaveIntegrityTunable: Codable, Equatable, Sendable {
    var key: String
    var value: Int
    var unit: String
    var provenance: SaveIntegrityProvenance
}

/// The schema versions a build can open and the largest file it reads.
struct SaveSchemaBounds: Codable, Equatable, Sendable {
    var minimumSupportedSchemaVersion: Int
    var currentSchemaVersion: Int
    var maxDirectHopCount: Int
    var maxSavePayloadBytes: Int
    var requiredHeaderBytes: Int
}

/// One historical stretch of schema versions migrated as one step.
struct SaveMigrationEpoch: Codable, Equatable, Sendable {
    var id: String
    var fromVersion: Int
    var toVersion: Int
    var title: String
    /// `gameDefault`: the time budget of one version inside this epoch.
    var budgetMsPerVersion: Int
}

/// The four files a save keeps, in the order a load tries them.
enum SaveSlotKind: String, CaseIterable, Codable, Equatable, Sendable {
    case primary = "primary"
    case autosave1 = "autosave-1"
    case autosave2 = "autosave-2"
    case preMigrationBackup = "pre-migration-backup"
}

/// How one slot is written and in which order a load tries it.
struct SaveBackupGenerationRule: Codable, Equatable, Sendable {
    var slot: SaveSlotKind
    var loadOrder: Int
    var rotatesOnEveryCommit: Bool
    var writtenBeforeMigration: Bool
}

/// The four phases of an atomic save, in order.
enum AtomicSavePhase: String, CaseIterable, Codable, Equatable, Sendable {
    case writeTempFile
    case fsyncTempAndVerifyChecksum
    case rotateBackupGeneration
    case atomicRenameToLive
}

/// What the migration planner decides.
enum SaveMigrationPlanOutcome: String, Codable, Equatable, Sendable {
    case upToDate
    case migrate
    case blockedMissingBackup
    case rejectedUnsupportedLegacy
    case rejectedNewerVersionRequiresAppUpdate
    case rejectedInvalidTarget
}

/// One step of a migration chain, inside one epoch.
struct SaveMigrationStep: Codable, Equatable, Sendable {
    var epochID: String
    var fromVersion: Int
    var toVersion: Int
    var budgetMs: Int
}

/// The planner's answer for one source and target version.
struct SaveMigrationPlan: Codable, Equatable, Sendable {
    var outcome: SaveMigrationPlanOutcome
    var steps: [SaveMigrationStep]
    var hopCount: Int
    var estimatedBudgetMs: Int
    var exceedsDegradeDeadline: Bool
}

/// The canonical metadata a checksum is taken over.
struct SaveMetadataSummary: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var slot: String
    var playedMinutes: Int
    var savedAtUnixSec: Int
    var payloadBytes: Int

    /// One line, fields in a fixed order, decimal integers only.
    var canonicalString: String {
        "save-meta|schema=\(schemaVersion)|slot=\(slot)|played=\(playedMinutes)|savedAt=\(savedAtUnixSec)|bytes=\(payloadBytes)"
    }
}

/// A damage applied to one slot of the recovery fixture.
enum SaveSlotFault: String, CaseIterable, Codable, Equatable, Sendable {
    case none
    case checksumMismatch
    case oversized
    case headerTruncated
    case missing
}

/// What a load finds in one slot.
enum SaveSlotVerdict: String, CaseIterable, Codable, Equatable, Sendable {
    case valid
    case checksumMismatch
    case oversized
    case headerTruncated
    case missing
}

/// One slot as a load sees it: its header, size, metadata and stored checksum.
struct SaveSlotCandidate: Codable, Equatable, Sendable {
    var slot: SaveSlotKind
    var isPresent: Bool
    var headerBytes: Int
    var payloadBytes: Int
    var schemaVersion: Int
    /// The bytes as read (the canonical metadata, possibly damaged).
    var contentBytes: [UInt8]
    var storedChecksumHex: String
}

/// What a load decides after checking the slots.
enum SaveRecoveryOutcome: String, Codable, Equatable, Sendable {
    case loadPrimary
    case corruptedPrimaryFallbackToBackup
    case unrecoverableRequiresRecoveryPrompt
}

struct SaveRecoveryDecision: Codable, Equatable, Sendable {
    var outcome: SaveRecoveryOutcome
    var selectedSlot: SaveSlotKind?
    var selectedSchemaVersion: Int?
    var selectedChecksumHex: String?
    var verdicts: [SaveSlotVerdict]
}

/// The metadata of the recovery fixture's slot, before any fault.
struct SaveRecoveryFixtureSlot: Codable, Equatable, Sendable {
    var slot: SaveSlotKind
    var schemaVersion: Int
    var playedMinutes: Int
    var savedAtUnixSec: Int
}

/// One device's save, as the conflict check compares it.
struct SaveDeviceSnapshot: Codable, Equatable, Sendable {
    var device: String
    var schemaVersion: Int
    var playedMinutes: Int
    var savedAtUnixSec: Int
    var payloadBytes: Int

    var summary: SaveMetadataSummary {
        SaveMetadataSummary(
            schemaVersion: schemaVersion, slot: SaveSlotKind.primary.rawValue,
            playedMinutes: playedMinutes, savedAtUnixSec: savedAtUnixSec, payloadBytes: payloadBytes
        )
    }
}

enum SaveConflictOutcome: String, Codable, Equatable, Sendable {
    case identicalNoOp
    case autoSelectNewer
    case conflictAskPlayerKeepBoth
}

enum SaveConflictSide: String, Codable, Equatable, Sendable {
    case local
    case cloud
}

struct SaveConflictDecision: Codable, Equatable, Sendable {
    var outcome: SaveConflictOutcome
    var selected: SaveConflictSide?
    /// The sides kept in a backup slot (never deleted by the decision).
    var preservedInBackup: [SaveConflictSide]
    var showsComparisonCard: Bool
    var localChecksumHex: String
    var cloudChecksumHex: String
}

/// The input of one canonical case or scenario.
enum SaveIntegrityCaseInput: Codable, Equatable, Sendable {
    case plan(source: Int, target: Int, hasPreMigrationBackup: Bool)
    case fnv(text: String)
    case tamper(text: String)
    case recovery(payloadBytes: Int, faults: [SaveSlotFault])
    case conflict(local: SaveDeviceSnapshot, cloud: SaveDeviceSnapshot)
}

/// A canonical case and its exact line.
struct SaveIntegrityCanonicalCase: Codable, Equatable, Sendable {
    var id: String
    var input: SaveIntegrityCaseInput
    var expectedLine: String
}

/// A real-world save scenario and the outcome it must reach.
struct SaveIntegrityScenario: Codable, Equatable, Sendable {
    var id: String
    var title: String
    var input: SaveIntegrityCaseInput
    var expectedOutcome: String
}

/// Decision 1519's tables.
enum SaveMigrationIntegrityRegistry {
    // MARK: Bounds (exactMath)

    static let minimumSupportedSchemaVersion = 1
    static let currentSchemaVersion = 130
    static let maxDirectHopCount = 129
    static let maxSavePayloadBytes = 33_554_432
    static let requiredHeaderBytes = 24

    // MARK: FNV-1a 64 (exactMath)

    static let fnvOffsetBasis: UInt64 = 0xCBF29CE484222325
    static let fnvPrime: UInt64 = 0x00000100000001B3

    // MARK: Pending device numbers (gameDefault)

    static let autosaveRotationLimit = 2
    static let expectedCompressionRatioPercent = 35
    static let migrationDegradeDeadlineMs = 8_000
    static let perStepOverheadMs = 100

    static let bounds = SaveSchemaBounds(
        minimumSupportedSchemaVersion: minimumSupportedSchemaVersion,
        currentSchemaVersion: currentSchemaVersion,
        maxDirectHopCount: maxDirectHopCount,
        maxSavePayloadBytes: maxSavePayloadBytes,
        requiredHeaderBytes: requiredHeaderBytes
    )

    static let tunables: [SaveIntegrityTunable] = [
        SaveIntegrityTunable(key: "minimumSupportedSchemaVersion", value: 1, unit: "version", provenance: .exactMath),
        SaveIntegrityTunable(key: "currentSchemaVersion", value: 130, unit: "version", provenance: .exactMath),
        SaveIntegrityTunable(key: "maxDirectHopCount", value: 129, unit: "count", provenance: .exactMath),
        SaveIntegrityTunable(key: "maxSavePayloadBytes", value: 33_554_432, unit: "B", provenance: .exactMath),
        SaveIntegrityTunable(key: "requiredHeaderBytes", value: 24, unit: "B", provenance: .exactMath),
        SaveIntegrityTunable(key: "autosaveRotationLimit", value: 2, unit: "count", provenance: .gameDefault),
        SaveIntegrityTunable(key: "expectedCompressionRatioPercent", value: 35, unit: "%", provenance: .gameDefault),
        SaveIntegrityTunable(key: "migrationDegradeDeadlineMs", value: 8_000, unit: "ms", provenance: .gameDefault),
        SaveIntegrityTunable(key: "perStepOverheadMs", value: 100, unit: "ms", provenance: .gameDefault),
    ]

    /// Six epochs, contiguous, from version 1 to version 130.
    static let epochs: [SaveMigrationEpoch] = [
        SaveMigrationEpoch(id: "E1", fromVersion: 1, toVersion: 30, title: "基礎網格", budgetMsPerVersion: 20),
        SaveMigrationEpoch(id: "E2", fromVersion: 30, toVersion: 65, title: "時刻表與車庫", budgetMsPerVersion: 30),
        SaveMigrationEpoch(id: "E3", fromVersion: 65, toVersion: 95, title: "實景地圖與多語", budgetMsPerVersion: 40),
        SaveMigrationEpoch(id: "E4", fromVersion: 95, toVersion: 115, title: "閉塞號誌與票務", budgetMsPerVersion: 30),
        SaveMigrationEpoch(id: "E5", fromVersion: 115, toVersion: 125, title: "多區延伸與編組", budgetMsPerVersion: 40),
        SaveMigrationEpoch(id: "E6", fromVersion: 125, toVersion: 130, title: "1.0 正式結構", budgetMsPerVersion: 50),
    ]

    /// The live file and its three backup generations, in load order.
    static let backupRules: [SaveBackupGenerationRule] = [
        SaveBackupGenerationRule(slot: .primary, loadOrder: 0, rotatesOnEveryCommit: false, writtenBeforeMigration: false),
        SaveBackupGenerationRule(slot: .autosave1, loadOrder: 1, rotatesOnEveryCommit: true, writtenBeforeMigration: false),
        SaveBackupGenerationRule(slot: .autosave2, loadOrder: 2, rotatesOnEveryCommit: true, writtenBeforeMigration: false),
        SaveBackupGenerationRule(slot: .preMigrationBackup, loadOrder: 3, rotatesOnEveryCommit: false, writtenBeforeMigration: true),
    ]

    /// The recovery fixture: what each slot holds before a fault is applied.
    static let recoveryFixture: [SaveRecoveryFixtureSlot] = [
        SaveRecoveryFixtureSlot(slot: .primary, schemaVersion: 130, playedMinutes: 4_800, savedAtUnixSec: 1_765_800_000),
        SaveRecoveryFixtureSlot(slot: .autosave1, schemaVersion: 130, playedMinutes: 4_790, savedAtUnixSec: 1_765_799_400),
        SaveRecoveryFixtureSlot(slot: .autosave2, schemaVersion: 130, playedMinutes: 4_780, savedAtUnixSec: 1_765_798_800),
        SaveRecoveryFixtureSlot(slot: .preMigrationBackup, schemaVersion: 126, playedMinutes: 4_700, savedAtUnixSec: 1_765_790_000),
    ]

    /// Twelve real-world scenarios.
    static let scenarios: [SaveIntegrityScenario] = [
        SaveIntegrityScenario(id: "S01", title: "v130 原版存檔直接開啟", input: .plan(source: 130, target: 130, hasPreMigrationBackup: false), expectedOutcome: "upToDate"),
        SaveIntegrityScenario(id: "S02", title: "v1 遠古存檔貫穿六段里程碑", input: .plan(source: 1, target: 130, hasPreMigrationBackup: true), expectedOutcome: "migrate"),
        SaveIntegrityScenario(id: "S03", title: "v126 到 v130 單段遷移", input: .plan(source: 126, target: 130, hasPreMigrationBackup: true), expectedOutcome: "migrate"),
        SaveIntegrityScenario(id: "S04", title: "未先建立遷移前備份遭攔截", input: .plan(source: 126, target: 130, hasPreMigrationBackup: false), expectedOutcome: "blockedMissingBackup"),
        SaveIntegrityScenario(id: "S05", title: "較新版 v131 存檔請玩家更新 App", input: .plan(source: 131, target: 130, hasPreMigrationBackup: true), expectedOutcome: "rejectedNewerVersionRequiresAppUpdate"),
        SaveIntegrityScenario(id: "S06", title: "主檔雜湊不符切回 autosave-1", input: .recovery(payloadBytes: 2_400_000, faults: [.checksumMismatch, .none, .none, .none]), expectedOutcome: "corruptedPrimaryFallbackToBackup"),
        SaveIntegrityScenario(id: "S07", title: "主檔與前兩代備份皆毀由遷移前備份救回", input: .recovery(payloadBytes: 2_400_000, faults: [.checksumMismatch, .headerTruncated, .checksumMismatch, .none]), expectedOutcome: "corruptedPrimaryFallbackToBackup"),
        SaveIntegrityScenario(id: "S08", title: "四檔全毀請玩家進入復原提示", input: .recovery(payloadBytes: 2_400_000, faults: [.checksumMismatch, .missing, .headerTruncated, .oversized]), expectedOutcome: "unrecoverableRequiresRecoveryPrompt"),
        SaveIntegrityScenario(id: "S09", title: "超過 32 MiB 的異常主檔被拒", input: .recovery(payloadBytes: 2_400_000, faults: [.oversized, .none, .none, .none]), expectedOutcome: "corruptedPrimaryFallbackToBackup"),
        SaveIntegrityScenario(id: "S10", title: "iPad 離線多玩與 iPhone 較晚存檔分歧", input: .conflict(local: SaveDeviceSnapshot(device: "iPad", schemaVersion: 130, playedMinutes: 4_840, savedAtUnixSec: 1_765_803_000, payloadBytes: 2_400_000), cloud: SaveDeviceSnapshot(device: "iPhone", schemaVersion: 130, playedMinutes: 4_800, savedAtUnixSec: 1_765_806_600, payloadBytes: 2_400_000)), expectedOutcome: "conflictAskPlayerKeepBoth"),
        SaveIntegrityScenario(id: "S11", title: "FNV-1a 已知向量", input: .fnv(text: "a"), expectedOutcome: "af63dc4c8601ec8c"),
        SaveIntegrityScenario(id: "S12", title: "單字元竄改偵測", input: .tamper(text: "save-meta|schema=130|slot=primary|played=4800|savedAt=1765800000|bytes=2400000"), expectedOutcome: "tamperDetected"),
    ]

    /// Sixteen canonical cases and their exact lines.
    static let canonicalCases: [SaveIntegrityCanonicalCase] = [
        SaveIntegrityCanonicalCase(id: "K01", input: .plan(source: 130, target: 130, hasPreMigrationBackup: true), expectedLine: "K01 plan 130->130 backup=yes => upToDate steps=0 hops=0 budgetMs=0 path=-"),
        SaveIntegrityCanonicalCase(id: "K02", input: .plan(source: 1, target: 130, hasPreMigrationBackup: true), expectedLine: "K02 plan 1->130 backup=yes => migrate steps=6 hops=129 budgetMs=4680 path=1>30>65>95>115>125>130"),
        SaveIntegrityCanonicalCase(id: "K03", input: .plan(source: 126, target: 130, hasPreMigrationBackup: true), expectedLine: "K03 plan 126->130 backup=yes => migrate steps=1 hops=4 budgetMs=300 path=126>130"),
        SaveIntegrityCanonicalCase(id: "K04", input: .plan(source: 126, target: 130, hasPreMigrationBackup: false), expectedLine: "K04 plan 126->130 backup=no => blockedMissingBackup steps=0 hops=0 budgetMs=0 path=-"),
        SaveIntegrityCanonicalCase(id: "K05", input: .plan(source: 131, target: 130, hasPreMigrationBackup: true), expectedLine: "K05 plan 131->130 backup=yes => rejectedNewerVersionRequiresAppUpdate steps=0 hops=0 budgetMs=0 path=-"),
        SaveIntegrityCanonicalCase(id: "K06", input: .plan(source: 0, target: 130, hasPreMigrationBackup: true), expectedLine: "K06 plan 0->130 backup=yes => rejectedUnsupportedLegacy steps=0 hops=0 budgetMs=0 path=-"),
        SaveIntegrityCanonicalCase(id: "K07", input: .fnv(text: ""), expectedLine: "K07 fnv utf8Bytes=0 => cbf29ce484222325"),
        SaveIntegrityCanonicalCase(id: "K08", input: .fnv(text: "a"), expectedLine: "K08 fnv utf8Bytes=1 => af63dc4c8601ec8c"),
        SaveIntegrityCanonicalCase(id: "K09", input: .tamper(text: "save-meta|schema=130|slot=primary|played=4800|savedAt=1765800000|bytes=2400000"), expectedLine: "K09 tamper utf8Bytes=78 base=262766cfb77d616f tampered=262765cfb77d5fbc => tamperDetected"),
        SaveIntegrityCanonicalCase(id: "K10", input: .recovery(payloadBytes: 33_554_432, faults: [.none, .none, .none, .none]), expectedLine: "K10 recovery bytes=33554432 faults=none,none,none,none => loadPrimary slot=primary schema=130 checksum=256edbac3a2d4736 verdicts=valid,valid,valid,valid"),
        SaveIntegrityCanonicalCase(id: "K11", input: .recovery(payloadBytes: 2_400_000, faults: [.checksumMismatch, .none, .none, .none]), expectedLine: "K11 recovery bytes=2400000 faults=checksumMismatch,none,none,none => corruptedPrimaryFallbackToBackup slot=autosave-1 schema=130 checksum=6d26c615121c622a verdicts=checksumMismatch,valid,valid,valid"),
        SaveIntegrityCanonicalCase(id: "K12", input: .recovery(payloadBytes: 2_400_000, faults: [.oversized, .headerTruncated, .checksumMismatch, .none]), expectedLine: "K12 recovery bytes=2400000 faults=oversized,headerTruncated,checksumMismatch,none => corruptedPrimaryFallbackToBackup slot=pre-migration-backup schema=126 checksum=79894e441e64f3b2 verdicts=oversized,headerTruncated,checksumMismatch,valid"),
        SaveIntegrityCanonicalCase(id: "K13", input: .recovery(payloadBytes: 2_400_000, faults: [.checksumMismatch, .missing, .headerTruncated, .oversized]), expectedLine: "K13 recovery bytes=2400000 faults=checksumMismatch,missing,headerTruncated,oversized => unrecoverableRequiresRecoveryPrompt slot=- schema=- checksum=- verdicts=checksumMismatch,missing,headerTruncated,oversized"),
        SaveIntegrityCanonicalCase(id: "K14", input: .conflict(local: SaveDeviceSnapshot(device: "iPhone", schemaVersion: 130, playedMinutes: 4_800, savedAtUnixSec: 1_765_800_000, payloadBytes: 2_400_000), cloud: SaveDeviceSnapshot(device: "iPad", schemaVersion: 130, playedMinutes: 4_800, savedAtUnixSec: 1_765_800_000, payloadBytes: 2_400_000)), expectedLine: "K14 conflict local=iPhone/130/4800/1765800000/262766cfb77d616f cloud=iPad/130/4800/1765800000/262766cfb77d616f => identicalNoOp pick=- keep=- card=no"),
        SaveIntegrityCanonicalCase(id: "K15", input: .conflict(local: SaveDeviceSnapshot(device: "iPhone", schemaVersion: 130, playedMinutes: 4_800, savedAtUnixSec: 1_765_800_000, payloadBytes: 2_400_000), cloud: SaveDeviceSnapshot(device: "iPad", schemaVersion: 130, playedMinutes: 4_860, savedAtUnixSec: 1_765_806_000, payloadBytes: 2_410_000)), expectedLine: "K15 conflict local=iPhone/130/4800/1765800000/262766cfb77d616f cloud=iPad/130/4860/1765806000/fb234a3662457534 => autoSelectNewer pick=cloud keep=local card=no"),
        SaveIntegrityCanonicalCase(id: "K16", input: .conflict(local: SaveDeviceSnapshot(device: "iPad", schemaVersion: 130, playedMinutes: 4_840, savedAtUnixSec: 1_765_803_000, payloadBytes: 2_400_000), cloud: SaveDeviceSnapshot(device: "iPhone", schemaVersion: 130, playedMinutes: 4_800, savedAtUnixSec: 1_765_806_600, payloadBytes: 2_400_000)), expectedLine: "K16 conflict local=iPad/130/4840/1765803000/bf8c67766565ffc4 cloud=iPhone/130/4800/1765806600/0d3412899a78f34f => conflictAskPlayerKeepBoth pick=- keep=local,cloud card=yes"),
    ]
}
