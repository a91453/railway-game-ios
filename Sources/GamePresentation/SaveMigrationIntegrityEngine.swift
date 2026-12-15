// Decision 1519 (SAVE-MIGRATION-INTEGRITY-CONTRACT-SPEC): the engine over
// ``SaveMigrationIntegrityRegistry``'s tables.
//
// 1. The schema migration planner and its pre-migration backup guard.
// 2. 64-bit FNV-1a over bytes, the atomic commit and the recovery chain
//    over the live file and its three backup generations.
// 3. The cross-device conflict rule (local save against cloud save).
// 4. The sixteen canonical cases, each formatted as one exact line, and a
//    self-check of the registry.
//
// Integers only (`Int` and `UInt64` with wrapping multiplication); no
// floating point, no clock, no file system, no randomness: the same input
// gives the same answer on every device. The audit
// `tools/save-audit/save_migration_integrity_audit.py` ports these rules
// line for line.

import Foundation

/// The backup ring's checksums (16 hex digits each), `nil` for an empty slot.
struct SaveBackupRing: Codable, Equatable, Sendable {
    var live: String?
    var autosave1: String?
    var autosave2: String?
    var preMigrationBackup: String?

    /// `rotateBackupGeneration`: autosave-2 takes autosave-1, autosave-1
    /// takes the live file; the live file is untouched until the rename.
    func rotated() -> SaveBackupRing {
        SaveBackupRing(live: live, autosave1: live, autosave2: autosave1, preMigrationBackup: preMigrationBackup)
    }

    /// The copy a migration requires before it starts.
    func snapshottingBeforeMigration() -> SaveBackupRing {
        SaveBackupRing(live: live, autosave1: autosave1, autosave2: autosave2, preMigrationBackup: live)
    }

    /// Whether the pre-migration backup holds the live file as it is now.
    var hasPreMigrationBackup: Bool {
        live != nil && preMigrationBackup == live
    }
}

/// Why an atomic commit stopped.
enum AtomicSaveCommitFailure: String, Codable, Equatable, Sendable {
    case tempChecksumMismatch
    case payloadTooLarge
    case interrupted
}

struct AtomicSaveCommitResult: Codable, Equatable, Sendable {
    var completedPhases: [AtomicSavePhase]
    var ring: SaveBackupRing
    var committed: Bool
    var failure: AtomicSaveCommitFailure?
}

enum SaveMigrationIntegrityEngine {
    typealias Registry = SaveMigrationIntegrityRegistry

    // MARK: - 1. Migration planner

    static func planMigration(sourceVersion: Int, targetVersion: Int, hasPreMigrationBackup: Bool) -> SaveMigrationPlan {
        func refused(_ outcome: SaveMigrationPlanOutcome) -> SaveMigrationPlan {
            SaveMigrationPlan(outcome: outcome, steps: [], hopCount: 0, estimatedBudgetMs: 0, exceedsDegradeDeadline: false)
        }
        if targetVersion < Registry.minimumSupportedSchemaVersion || targetVersion > Registry.currentSchemaVersion {
            return refused(.rejectedInvalidTarget)
        }
        if sourceVersion == targetVersion { return refused(.upToDate) }
        if sourceVersion < Registry.minimumSupportedSchemaVersion { return refused(.rejectedUnsupportedLegacy) }
        if sourceVersion > targetVersion { return refused(.rejectedNewerVersionRequiresAppUpdate) }
        if !hasPreMigrationBackup { return refused(.blockedMissingBackup) }

        var steps: [SaveMigrationStep] = []
        var budget = 0
        for epoch in Registry.epochs {
            let from = max(sourceVersion, epoch.fromVersion)
            let to = min(targetVersion, epoch.toVersion)
            guard from < to else { continue }
            let stepBudget = (to - from) * epoch.budgetMsPerVersion + Registry.perStepOverheadMs
            steps.append(SaveMigrationStep(epochID: epoch.id, fromVersion: from, toVersion: to, budgetMs: stepBudget))
            budget += stepBudget
        }
        let hops = targetVersion - sourceVersion
        precondition(hops <= Registry.maxDirectHopCount, "Decision 1519: a chain longer than maxDirectHopCount")
        return SaveMigrationPlan(
            outcome: .migrate, steps: steps, hopCount: hops, estimatedBudgetMs: budget,
            exceedsDegradeDeadline: budget > Registry.migrationDegradeDeadlineMs
        )
    }

    /// The expected compressed size of a payload (`gameDefault` ratio).
    static func expectedCompressedBytes(payloadBytes: Int) -> Int {
        payloadBytes * Registry.expectedCompressionRatioPercent / 100
    }

    // MARK: - 2. FNV-1a, atomic commit, recovery

    static func fnv1a64<Bytes: Sequence>(_ bytes: Bytes) -> UInt64 where Bytes.Element == UInt8 {
        var hash = Registry.fnvOffsetBasis
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* Registry.fnvPrime
        }
        return hash
    }

    static func fnv1a64(utf8 text: String) -> UInt64 {
        fnv1a64(text.utf8)
    }

    /// Sixteen lowercase hex digits, zero-padded.
    static func hex16(_ value: UInt64) -> String {
        let digits = Array("0123456789abcdef")
        var out: [Character] = []
        out.reserveCapacity(16)
        for shift in stride(from: 60, through: 0, by: -4) {
            out.append(digits[Int((value >> UInt64(shift)) & 0xF)])
        }
        return String(out)
    }

    static func checksumHex(_ text: String) -> String {
        hex16(fnv1a64(utf8: text))
    }

    /// One-byte damage: the lowest bit of the last byte flipped.
    static func tamperLastByte(_ bytes: [UInt8]) -> [UInt8] {
        guard let last = bytes.last else { return bytes }
        var copy = bytes
        copy[copy.count - 1] = last ^ 0x01
        return copy
    }

    /// The four phases of a save, stopping at the first failure or at
    /// `interruptedAfter` (a crash or a lost battery right after it).
    static func atomicCommit(
        ring: SaveBackupRing, newSummary: String, tempFileChecksumHex: String,
        payloadBytes: Int, interruptedAfter: AtomicSavePhase? = nil
    ) -> AtomicSaveCommitResult {
        var done: [AtomicSavePhase] = []
        var current = ring
        if payloadBytes > Registry.maxSavePayloadBytes {
            return AtomicSaveCommitResult(completedPhases: [], ring: ring, committed: false, failure: .payloadTooLarge)
        }
        for phase in AtomicSavePhase.allCases {
            switch phase {
            case .writeTempFile:
                break
            case .fsyncTempAndVerifyChecksum:
                if tempFileChecksumHex != checksumHex(newSummary) {
                    return AtomicSaveCommitResult(completedPhases: done, ring: ring, committed: false, failure: .tempChecksumMismatch)
                }
            case .rotateBackupGeneration:
                current = current.rotated()
            case .atomicRenameToLive:
                current.live = tempFileChecksumHex
            }
            done.append(phase)
            if phase == interruptedAfter, phase != .atomicRenameToLive {
                return AtomicSaveCommitResult(completedPhases: done, ring: current, committed: false, failure: .interrupted)
            }
        }
        return AtomicSaveCommitResult(completedPhases: done, ring: current, committed: true, failure: nil)
    }

    /// What a load finds in one slot: missing, then size (cheap, from the
    /// file's length), then the header, then the checksum.
    static func verdict(for candidate: SaveSlotCandidate) -> SaveSlotVerdict {
        if !candidate.isPresent { return .missing }
        if candidate.payloadBytes > Registry.maxSavePayloadBytes { return .oversized }
        if candidate.headerBytes < Registry.requiredHeaderBytes { return .headerTruncated }
        if hex16(fnv1a64(candidate.contentBytes)) != candidate.storedChecksumHex { return .checksumMismatch }
        return .valid
    }

    /// Tries the slots in the backup rules' load order.
    static func recover(candidates: [SaveSlotCandidate]) -> SaveRecoveryDecision {
        let ordered = Registry.backupRules.sorted { $0.loadOrder < $1.loadOrder }
        var verdicts: [SaveSlotVerdict] = []
        var chosen: SaveSlotCandidate?
        for rule in ordered {
            let verdictHere: SaveSlotVerdict
            if let candidate = candidates.first(where: { $0.slot == rule.slot }) {
                verdictHere = verdict(for: candidate)
                if verdictHere == .valid, chosen == nil { chosen = candidate }
            } else {
                verdictHere = .missing
            }
            verdicts.append(verdictHere)
        }
        guard let chosen else {
            return SaveRecoveryDecision(
                outcome: .unrecoverableRequiresRecoveryPrompt, selectedSlot: nil,
                selectedSchemaVersion: nil, selectedChecksumHex: nil, verdicts: verdicts
            )
        }
        return SaveRecoveryDecision(
            outcome: chosen.slot == .primary ? .loadPrimary : .corruptedPrimaryFallbackToBackup,
            selectedSlot: chosen.slot, selectedSchemaVersion: chosen.schemaVersion,
            selectedChecksumHex: chosen.storedChecksumHex, verdicts: verdicts
        )
    }

    /// The recovery fixture's four slots with one fault each.
    static func recoveryCandidates(payloadBytes: Int, faults: [SaveSlotFault]) -> [SaveSlotCandidate] {
        precondition(faults.count == Registry.recoveryFixture.count, "Decision 1519: one fault per slot")
        return zip(Registry.recoveryFixture, faults).map { fixture, fault in
            let bytes = fault == .oversized ? Registry.maxSavePayloadBytes + 1 : payloadBytes
            let summary = SaveMetadataSummary(
                schemaVersion: fixture.schemaVersion, slot: fixture.slot.rawValue,
                playedMinutes: fixture.playedMinutes, savedAtUnixSec: fixture.savedAtUnixSec, payloadBytes: bytes
            ).canonicalString
            let original = Array(summary.utf8)
            return SaveSlotCandidate(
                slot: fixture.slot,
                isPresent: fault != .missing,
                headerBytes: fault == .headerTruncated ? Registry.requiredHeaderBytes - 1 : Registry.requiredHeaderBytes,
                payloadBytes: bytes,
                schemaVersion: fixture.schemaVersion,
                contentBytes: fault == .checksumMismatch ? tamperLastByte(original) : original,
                storedChecksumHex: hex16(fnv1a64(original))
            )
        }
    }

    // MARK: - 3. Cross-device conflict

    static func resolveConflict(local: SaveDeviceSnapshot, cloud: SaveDeviceSnapshot) -> SaveConflictDecision {
        let localHex = checksumHex(local.summary.canonicalString)
        let cloudHex = checksumHex(cloud.summary.canonicalString)
        func decision(_ outcome: SaveConflictOutcome, _ selected: SaveConflictSide?, _ kept: [SaveConflictSide]) -> SaveConflictDecision {
            SaveConflictDecision(
                outcome: outcome, selected: selected, preservedInBackup: kept,
                showsComparisonCard: outcome == .conflictAskPlayerKeepBoth,
                localChecksumHex: localHex, cloudChecksumHex: cloudHex
            )
        }
        if localHex == cloudHex { return decision(.identicalNoOp, nil, []) }
        // A save this build cannot read is never chosen or overwritten silently.
        if local.schemaVersion > Registry.currentSchemaVersion || cloud.schemaVersion > Registry.currentSchemaVersion {
            return decision(.conflictAskPlayerKeepBoth, nil, [.local, .cloud])
        }
        if local.playedMinutes > cloud.playedMinutes, local.savedAtUnixSec >= cloud.savedAtUnixSec {
            return decision(.autoSelectNewer, .local, [.cloud])
        }
        if cloud.playedMinutes > local.playedMinutes, cloud.savedAtUnixSec >= local.savedAtUnixSec {
            return decision(.autoSelectNewer, .cloud, [.local])
        }
        return decision(.conflictAskPlayerKeepBoth, nil, [.local, .cloud])
    }

    // MARK: - 4. Canonical lines and self-check

    /// The outcome a scenario names (an outcome's raw value, or a checksum).
    static func outcome(of input: SaveIntegrityCaseInput) -> String {
        switch input {
        case let .plan(source, target, backup):
            return planMigration(sourceVersion: source, targetVersion: target, hasPreMigrationBackup: backup).outcome.rawValue
        case let .fnv(text):
            return checksumHex(text)
        case let .tamper(text):
            let bytes = Array(text.utf8)
            if bytes.isEmpty { return "tamperNotApplicable" }
            return fnv1a64(bytes) != fnv1a64(tamperLastByte(bytes)) ? "tamperDetected" : "tamperMissed"
        case let .recovery(payloadBytes, faults):
            return recover(candidates: recoveryCandidates(payloadBytes: payloadBytes, faults: faults)).outcome.rawValue
        case let .conflict(local, cloud):
            return resolveConflict(local: local, cloud: cloud).outcome.rawValue
        }
    }

    static func line(id: String, input: SaveIntegrityCaseInput) -> String {
        switch input {
        case let .plan(source, target, backup):
            let plan = planMigration(sourceVersion: source, targetVersion: target, hasPreMigrationBackup: backup)
            let path = plan.steps.isEmpty
                ? "-"
                : ([String(plan.steps[0].fromVersion)] + plan.steps.map { String($0.toVersion) }).joined(separator: ">")
            return "\(id) plan \(source)->\(target) backup=\(backup ? "yes" : "no") => \(plan.outcome.rawValue) steps=\(plan.steps.count) hops=\(plan.hopCount) budgetMs=\(plan.estimatedBudgetMs) path=\(path)"
        case let .fnv(text):
            return "\(id) fnv utf8Bytes=\(text.utf8.count) => \(checksumHex(text))"
        case let .tamper(text):
            let bytes = Array(text.utf8)
            return "\(id) tamper utf8Bytes=\(bytes.count) base=\(hex16(fnv1a64(bytes))) tampered=\(hex16(fnv1a64(tamperLastByte(bytes)))) => \(outcome(of: input))"
        case let .recovery(payloadBytes, faults):
            let decision = recover(candidates: recoveryCandidates(payloadBytes: payloadBytes, faults: faults))
            let schema = decision.selectedSchemaVersion.map(String.init) ?? "-"
            return "\(id) recovery bytes=\(payloadBytes) faults=\(faults.map(\.rawValue).joined(separator: ",")) => \(decision.outcome.rawValue) slot=\(decision.selectedSlot?.rawValue ?? "-") schema=\(schema) checksum=\(decision.selectedChecksumHex ?? "-") verdicts=\(decision.verdicts.map(\.rawValue).joined(separator: ","))"
        case let .conflict(local, cloud):
            let decision = resolveConflict(local: local, cloud: cloud)
            func side(_ s: SaveDeviceSnapshot, _ hex: String) -> String {
                "\(s.device)/\(s.schemaVersion)/\(s.playedMinutes)/\(s.savedAtUnixSec)/\(hex)"
            }
            let kept = decision.preservedInBackup.isEmpty ? "-" : decision.preservedInBackup.map(\.rawValue).joined(separator: ",")
            return "\(id) conflict local=\(side(local, decision.localChecksumHex)) cloud=\(side(cloud, decision.cloudChecksumHex)) => \(decision.outcome.rawValue) pick=\(decision.selected?.rawValue ?? "-") keep=\(kept) card=\(decision.showsComparisonCard ? "yes" : "no")"
        }
    }

    static func canonicalLines() -> [String] {
        Registry.canonicalCases.map { line(id: $0.id, input: $0.input) }
    }

    /// FNV-1a of the sixteen lines joined by newlines, pinned by the tests
    /// and recomputed by the audit.
    static func canonicalDigest() -> String {
        checksumHex(canonicalLines().joined(separator: "\n"))
    }

    /// Every way the registry breaks the contract; empty when it holds.
    static func selfCheck() -> [String] {
        var issues: [String] = []
        let b = Registry.bounds
        if b.minimumSupportedSchemaVersion != 1 { issues.append("minimum schema version is not 1") }
        if b.maxDirectHopCount != b.currentSchemaVersion - b.minimumSupportedSchemaVersion {
            issues.append("maxDirectHopCount is not current - minimum")
        }
        if b.maxSavePayloadBytes != 32 * 1_024 * 1_024 { issues.append("maxSavePayloadBytes is not 32 MiB") }
        if b.requiredHeaderBytes != 4 + 4 + 8 + 8 { issues.append("requiredHeaderBytes is not magic+version+length+checksum") }
        if Registry.epochs.count != 6 { issues.append("epochs: \(Registry.epochs.count), not 6") }
        if Registry.epochs.first?.fromVersion != b.minimumSupportedSchemaVersion { issues.append("first epoch does not start at the minimum") }
        if Registry.epochs.last?.toVersion != b.currentSchemaVersion { issues.append("last epoch does not end at the current version") }
        for (previous, next) in zip(Registry.epochs, Registry.epochs.dropFirst()) where previous.toVersion != next.fromVersion {
            issues.append("epochs \(previous.id) and \(next.id) are not contiguous")
        }
        for epoch in Registry.epochs where epoch.fromVersion >= epoch.toVersion || epoch.budgetMsPerVersion <= 0 {
            issues.append("epoch \(epoch.id) is empty or has no budget")
        }
        if Registry.backupRules.map(\.slot) != SaveSlotKind.allCases { issues.append("backup rules are not in slot order") }
        if Registry.backupRules.map(\.loadOrder) != Array(0..<SaveSlotKind.allCases.count) { issues.append("load order is not 0, 1, 2, 3") }
        if Registry.backupRules.filter(\.rotatesOnEveryCommit).count != Registry.autosaveRotationLimit {
            issues.append("rotating slots differ from autosaveRotationLimit")
        }
        if Registry.recoveryFixture.map(\.slot) != SaveSlotKind.allCases { issues.append("recovery fixture is not in slot order") }
        if Registry.scenarios.count != 12 { issues.append("scenarios: \(Registry.scenarios.count), not 12") }
        if Registry.canonicalCases.count != 16 { issues.append("canonical cases: \(Registry.canonicalCases.count), not 16") }
        for scenario in Registry.scenarios where outcome(of: scenario.input) != scenario.expectedOutcome {
            issues.append("\(scenario.id): \(outcome(of: scenario.input)), expected \(scenario.expectedOutcome)")
        }
        for item in Registry.canonicalCases where line(id: item.id, input: item.input) != item.expectedLine {
            issues.append("\(item.id): \(line(id: item.id, input: item.input))")
        }
        let tunableValues = Dictionary(uniqueKeysWithValues: Registry.tunables.map { ($0.key, $0.value) })
        let declared: [(String, Int)] = [
            ("minimumSupportedSchemaVersion", Registry.minimumSupportedSchemaVersion),
            ("currentSchemaVersion", Registry.currentSchemaVersion),
            ("maxDirectHopCount", Registry.maxDirectHopCount),
            ("maxSavePayloadBytes", Registry.maxSavePayloadBytes),
            ("requiredHeaderBytes", Registry.requiredHeaderBytes),
            ("autosaveRotationLimit", Registry.autosaveRotationLimit),
            ("expectedCompressionRatioPercent", Registry.expectedCompressionRatioPercent),
            ("migrationDegradeDeadlineMs", Registry.migrationDegradeDeadlineMs),
            ("perStepOverheadMs", Registry.perStepOverheadMs),
        ]
        for (key, value) in declared where tunableValues[key] != value {
            issues.append("tunable \(key) differs from its constant")
        }
        return issues
    }
}
