import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1519: ``SaveMigrationIntegrityRegistry`` and
/// ``SaveMigrationIntegrityEngine``: the version bounds, the six epochs,
/// the pre-migration backup guard, the 32 MiB cap, FNV-1a 64, the atomic
/// commit, the four-slot recovery chain, the cross-device conflict rule,
/// and the sixteen canonical lines that
/// `tools/save-audit/save_migration_integrity_audit.py` recomputes.
final class SaveMigrationIntegrityTests: XCTestCase {
    private typealias Registry = SaveMigrationIntegrityRegistry
    private typealias Engine = SaveMigrationIntegrityEngine

    /// FNV-1a of the sixteen canonical lines joined by newlines; the audit
    /// computes the same digest with its own port of the engine.
    private static let pinnedCanonicalDigest = "980bc9e719e3d0db"

    // MARK: - Registry

    func testRegistryHoldsTheContract() {
        XCTAssertEqual(Engine.selfCheck(), [])
        XCTAssertEqual(Registry.minimumSupportedSchemaVersion, 1)
        XCTAssertEqual(Registry.currentSchemaVersion, 131)
        XCTAssertEqual(Registry.maxDirectHopCount, 130)
        XCTAssertEqual(Registry.maxSavePayloadBytes, 33_554_432)
        XCTAssertEqual(Registry.epochs.count, 6)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.canonicalCases.count, 16)
        XCTAssertEqual(Set(Registry.canonicalCases.map(\.id)).count, 16)
        XCTAssertEqual(Set(Registry.scenarios.map(\.id)).count, 12)
        XCTAssertEqual(Registry.backupRules.map(\.slot.rawValue), ["primary", "autosave-1", "autosave-2", "pre-migration-backup"])
        XCTAssertEqual(AtomicSavePhase.allCases, [.writeTempFile, .fsyncTempAndVerifyChecksum, .rotateBackupGeneration, .atomicRenameToLive])
    }

    func testDeviceNumbersNotYetMeasuredAreGameDefaults() {
        let pending = Set(Registry.tunables.filter { $0.provenance == .gameDefault }.map(\.key))
        XCTAssertEqual(pending, ["autosaveRotationLimit", "expectedCompressionRatioPercent", "migrationDegradeDeadlineMs", "perStepOverheadMs"])
        XCTAssertEqual(Engine.expectedCompressedBytes(payloadBytes: 2_400_000), 840_000)
    }

    // MARK: - Version bounds

    func testVersionBoundaries() {
        func outcome(_ source: Int) -> SaveMigrationPlanOutcome {
            Engine.planMigration(sourceVersion: source, targetVersion: 130, hasPreMigrationBackup: true).outcome
        }
        XCTAssertEqual(outcome(0), .rejectedUnsupportedLegacy)
        XCTAssertEqual(outcome(-7), .rejectedUnsupportedLegacy)
        XCTAssertEqual(outcome(1), .migrate)
        XCTAssertEqual(outcome(129), .migrate)
        XCTAssertEqual(outcome(130), .upToDate)
        XCTAssertEqual(outcome(131), .rejectedNewerVersionRequiresAppUpdate)
        XCTAssertEqual(outcome(Int.max), .rejectedNewerVersionRequiresAppUpdate)
        XCTAssertEqual(Engine.planMigration(sourceVersion: 10, targetVersion: 132, hasPreMigrationBackup: true).outcome, .rejectedInvalidTarget)
        XCTAssertEqual(Engine.planMigration(sourceVersion: 10, targetVersion: 0, hasPreMigrationBackup: true).outcome, .rejectedInvalidTarget)

        let single = Engine.planMigration(sourceVersion: 129, targetVersion: 130, hasPreMigrationBackup: true)
        XCTAssertEqual(single.steps, [SaveMigrationStep(epochID: "E6", fromVersion: 129, toVersion: 130, budgetMs: 150)])
        XCTAssertEqual(single.hopCount, 1)
    }

    func testEveryChainRisesStrictlyThroughContiguousEpochs() {
        for (previous, next) in zip(Registry.epochs, Registry.epochs.dropFirst()) {
            XCTAssertEqual(previous.toVersion, next.fromVersion)
            XCTAssertLessThan(previous.fromVersion, previous.toVersion)
        }
        for source in 1..<130 {
            let plan = Engine.planMigration(sourceVersion: source, targetVersion: 130, hasPreMigrationBackup: true)
            XCTAssertEqual(plan.outcome, .migrate)
            XCTAssertEqual(plan.steps.first?.fromVersion, source)
            XCTAssertEqual(plan.steps.last?.toVersion, 130)
            XCTAssertEqual(plan.hopCount, 130 - source)
            XCTAssertLessThanOrEqual(plan.hopCount, Registry.maxDirectHopCount)
            XCTAssertEqual(plan.estimatedBudgetMs, plan.steps.map(\.budgetMs).reduce(0, +))
            XCTAssertFalse(plan.exceedsDegradeDeadline)
            for step in plan.steps { XCTAssertLessThan(step.fromVersion, step.toVersion) }
            for (a, b) in zip(plan.steps, plan.steps.dropFirst()) { XCTAssertEqual(a.toVersion, b.fromVersion) }
        }
        let full = Engine.planMigration(sourceVersion: 1, targetVersion: 130, hasPreMigrationBackup: true)
        XCTAssertEqual(full.steps.map(\.epochID), ["E1", "E2", "E3", "E4", "E5", "E6"])
        XCTAssertEqual(full.estimatedBudgetMs, 4_680)
    }

    func testMigrationWithoutABackupIsBlocked() {
        for source in [1, 64, 126, 129] {
            let plan = Engine.planMigration(sourceVersion: source, targetVersion: 130, hasPreMigrationBackup: false)
            XCTAssertEqual(plan.outcome, .blockedMissingBackup)
            XCTAssertTrue(plan.steps.isEmpty)
        }
        // Opening a current save needs no backup.
        XCTAssertEqual(Engine.planMigration(sourceVersion: 130, targetVersion: 130, hasPreMigrationBackup: false).outcome, .upToDate)

        let ring = SaveBackupRing(live: Engine.checksumHex("old"), autosave1: nil, autosave2: nil, preMigrationBackup: nil)
        XCTAssertFalse(ring.hasPreMigrationBackup)
        XCTAssertTrue(ring.snapshottingBeforeMigration().hasPreMigrationBackup)
    }

    // MARK: - Size cap

    func testThePayloadCapIsInclusive() {
        func verdict(_ bytes: Int) -> SaveSlotVerdict {
            let decision = Engine.recover(candidates: Engine.recoveryCandidates(payloadBytes: bytes, faults: [.none, .none, .none, .none]))
            return decision.verdicts[0]
        }
        XCTAssertEqual(verdict(33_554_432), .valid)
        XCTAssertEqual(verdict(33_554_433), .oversized)
        let ring = SaveBackupRing(live: nil, autosave1: nil, autosave2: nil, preMigrationBackup: nil)
        let summary = "save-meta|schema=130|slot=primary|played=1|savedAt=1|bytes=33554433"
        let refused = Engine.atomicCommit(ring: ring, newSummary: summary, tempFileChecksumHex: Engine.checksumHex(summary), payloadBytes: 33_554_433)
        XCTAssertEqual(refused.failure, .payloadTooLarge)
        XCTAssertEqual(refused.ring, ring)
    }

    // MARK: - FNV-1a

    func testFNV1aKnownVectors() {
        XCTAssertEqual(Engine.checksumHex(""), "cbf29ce484222325")
        XCTAssertEqual(Engine.checksumHex("a"), "af63dc4c8601ec8c")
        XCTAssertEqual(Engine.checksumHex("foobar"), "85944171f73967e8")
        XCTAssertEqual(Engine.hex16(0), "0000000000000000")
        XCTAssertEqual(Engine.hex16(UInt64.max), "ffffffffffffffff")
    }

    func testEverySingleByteTamperIsDetected() {
        let summary = SaveMetadataSummary(schemaVersion: 130, slot: "primary", playedMinutes: 4_800, savedAtUnixSec: 1_765_800_000, payloadBytes: 2_400_000)
        let bytes = Array(summary.canonicalString.utf8)
        let base = Engine.fnv1a64(bytes)
        for index in bytes.indices {
            for bit in 0..<8 {
                var damaged = bytes
                damaged[index] ^= UInt8(1 << bit)
                XCTAssertNotEqual(Engine.fnv1a64(damaged), base, "byte \(index) bit \(bit)")
            }
        }
        XCTAssertEqual(Engine.tamperLastByte([]), [])
    }

    // MARK: - Atomic commit

    func testAtomicCommitRotatesAndOnlyTheRenameReplacesTheLiveFile() {
        let ring = SaveBackupRing(live: "L", autosave1: "A1", autosave2: "A2", preMigrationBackup: "P")
        let next = "save-meta|schema=130|slot=primary|played=4801|savedAt=1765800060|bytes=2400000"
        let hex = Engine.checksumHex(next)

        let done = Engine.atomicCommit(ring: ring, newSummary: next, tempFileChecksumHex: hex, payloadBytes: 2_400_000)
        XCTAssertTrue(done.committed)
        XCTAssertEqual(done.completedPhases, AtomicSavePhase.allCases)
        XCTAssertEqual(done.ring, SaveBackupRing(live: hex, autosave1: "L", autosave2: "A1", preMigrationBackup: "P"))

        let badTemp = Engine.atomicCommit(ring: ring, newSummary: next, tempFileChecksumHex: Engine.checksumHex("x"), payloadBytes: 2_400_000)
        XCTAssertEqual(badTemp.failure, .tempChecksumMismatch)
        XCTAssertEqual(badTemp.ring, ring)
        XCTAssertEqual(badTemp.completedPhases, [.writeTempFile])

        for phase in [AtomicSavePhase.writeTempFile, .fsyncTempAndVerifyChecksum, .rotateBackupGeneration] {
            let cut = Engine.atomicCommit(ring: ring, newSummary: next, tempFileChecksumHex: hex, payloadBytes: 2_400_000, interruptedAfter: phase)
            XCTAssertFalse(cut.committed)
            XCTAssertEqual(cut.failure, .interrupted)
            XCTAssertEqual(cut.ring.live, "L", "the live file survives an interruption after \(phase)")
        }
        let afterRename = Engine.atomicCommit(ring: ring, newSummary: next, tempFileChecksumHex: hex, payloadBytes: 2_400_000, interruptedAfter: .atomicRenameToLive)
        XCTAssertTrue(afterRename.committed)
    }

    // MARK: - Recovery chain

    func testRecoveryFallsThroughFourSlots() {
        func decide(_ faults: [SaveSlotFault]) -> SaveRecoveryDecision {
            Engine.recover(candidates: Engine.recoveryCandidates(payloadBytes: 2_400_000, faults: faults))
        }
        XCTAssertEqual(decide([.none, .none, .none, .none]).outcome, .loadPrimary)
        let first = decide([.checksumMismatch, .none, .none, .none])
        XCTAssertEqual(first.outcome, .corruptedPrimaryFallbackToBackup)
        XCTAssertEqual(first.selectedSlot, .autosave1)
        XCTAssertEqual(decide([.headerTruncated, .missing, .none, .none]).selectedSlot, .autosave2)
        let last = decide([.oversized, .headerTruncated, .checksumMismatch, .none])
        XCTAssertEqual(last.selectedSlot, .preMigrationBackup)
        XCTAssertEqual(last.selectedSchemaVersion, 126)
        let lost = decide([.checksumMismatch, .missing, .headerTruncated, .oversized])
        XCTAssertEqual(lost.outcome, .unrecoverableRequiresRecoveryPrompt)
        XCTAssertNil(lost.selectedSlot)
        XCTAssertEqual(lost.verdicts, [.checksumMismatch, .missing, .headerTruncated, .oversized])
        // A slot the caller did not hand over counts as missing.
        XCTAssertEqual(Engine.recover(candidates: []).outcome, .unrecoverableRequiresRecoveryPrompt)
    }

    // MARK: - Cross-device conflict

    func testConflictNeverOverwritesSilently() {
        func snap(_ device: String, _ played: Int, _ at: Int, schema: Int = 130) -> SaveDeviceSnapshot {
            SaveDeviceSnapshot(device: device, schemaVersion: schema, playedMinutes: played, savedAtUnixSec: at, payloadBytes: 2_400_000)
        }
        XCTAssertEqual(Engine.resolveConflict(local: snap("iPhone", 100, 1_000), cloud: snap("iPad", 100, 1_000)).outcome, .identicalNoOp)

        let ahead = Engine.resolveConflict(local: snap("iPhone", 160, 2_000), cloud: snap("iPad", 100, 2_000))
        XCTAssertEqual(ahead.outcome, .autoSelectNewer)
        XCTAssertEqual(ahead.selected, .local)
        XCTAssertEqual(ahead.preservedInBackup, [.cloud])
        XCTAssertFalse(ahead.showsComparisonCard)

        // iPad played 40 minutes offline; the iPhone saved later with less play.
        let split = Engine.resolveConflict(local: snap("iPad", 140, 1_000), cloud: snap("iPhone", 100, 4_600))
        XCTAssertEqual(split.outcome, .conflictAskPlayerKeepBoth)
        XCTAssertNil(split.selected)
        XCTAssertEqual(split.preservedInBackup, [.local, .cloud])
        XCTAssertTrue(split.showsComparisonCard)
        XCTAssertEqual(Engine.resolveConflict(local: snap("iPhone", 100, 4_600), cloud: snap("iPad", 140, 1_000)).outcome, .conflictAskPlayerKeepBoth)

        // Same play, different content: ask.
        XCTAssertEqual(Engine.resolveConflict(local: snap("iPhone", 100, 1_000), cloud: snap("iPad", 100, 1_200)).outcome, .conflictAskPlayerKeepBoth)
        // A save from a newer build is never chosen or replaced silently.
        let newer = Engine.resolveConflict(local: snap("iPhone", 100, 1_000), cloud: snap("iPad", 300, 9_000, schema: 132))
        XCTAssertEqual(newer.outcome, .conflictAskPlayerKeepBoth)
    }

    // MARK: - Canonical cases and scenarios

    func testCanonicalLinesMatchTheRegistryAndTheAudit() {
        for item in Registry.canonicalCases {
            XCTAssertEqual(Engine.line(id: item.id, input: item.input), item.expectedLine)
        }
        XCTAssertEqual(Engine.canonicalDigest(), Self.pinnedCanonicalDigest)
    }

    func testScenariosReachTheirOutcomes() {
        for scenario in Registry.scenarios {
            XCTAssertEqual(Engine.outcome(of: scenario.input), scenario.expectedOutcome, scenario.id)
        }
    }

    func testCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cases = try JSONDecoder().decode([SaveIntegrityCanonicalCase].self, from: encoder.encode(Registry.canonicalCases))
        XCTAssertEqual(cases, Registry.canonicalCases)
        let scenarios = try JSONDecoder().decode([SaveIntegrityScenario].self, from: encoder.encode(Registry.scenarios))
        XCTAssertEqual(scenarios, Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode(SaveSchemaBounds.self, from: encoder.encode(Registry.bounds)), Registry.bounds)
    }
}
