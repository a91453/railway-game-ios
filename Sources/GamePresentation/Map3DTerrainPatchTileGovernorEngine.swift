// Decision 1507 (MAP3D-TERRAIN-PATCH-AND-TILE-GOVERNOR-SPEC): the engine
// that evaluates the contract of `Map3DTerrainPatchTileGovernorSpec.swift`.
//
// Whole numbers only, deterministic, no state: the two-level terrain
// decision (coarse 65 × 65 plus patches, or the full 513 × 513 grid), the
// track profile isolation check, and a simulation of the tile load queue
// with its temporary decode workers. Each result prints one summary line;
// the 16 standard cases compare those lines with the registry, the
// decision's table and `tools/map3d-preview/terrain_patch_tile_governor_audit.py`,
// which recomputes them with the same rules.

import Foundation

/// How a tile's visual heights are stored.
enum Map3DTerrainCompressionMode: String, Sendable, Equatable, Codable, CaseIterable {
    case coarsePlusPatches, fullGrid
}

/// Why a tile fell back to the full grid.
enum Map3DTerrainFallbackReason: String, Sendable, Equatable, Codable, CaseIterable {
    case none, ratioGuard, residualOverflow
}

/// What makes a terrain tile unacceptable.
enum Map3DTerrainTileIssue: String, Sendable, Equatable, Codable, CaseIterable {
    case patchCountMismatch, tileBoundaryTear, tileBoundaryError, coastToleranceExceeded, steepSlopeToleranceExceeded, plainToleranceExceeded
}

/// What the track profile check finds. Only `trackReadsVisualTerrain` is a
/// hard violation; the others ask the visual layer for a fix (retaining
/// wall, abutment, trimmed ground) and never move the track.
enum Map3DTrackIsolationIssue: String, Sendable, Equatable, Codable, CaseIterable {
    case trackReadsVisualTerrain, formationGapNeedsRetainingWall, platformGapNeedsEdgeTrim, bridgeDeckIntrusion, tunnelCoverExposed
}

/// What the tile load simulation finds.
enum Map3DTileLifecycleIssue: String, Sendable, Equatable, Codable, CaseIterable {
    case eventsOutOfOrder, concurrencyExceeded, workersRetainedAfterDrain, buffersRetainedAfterDrain, notDrained
}

struct Map3DTerrainCompressionResult: Sendable, Equatable, Codable {
    let id: String
    let mode: Map3DTerrainCompressionMode
    let reason: Map3DTerrainFallbackReason
    let activePatches: Int
    let compressedPayloadBytes: Int
    let storedPayloadBytes: Int
    let savedBytes: Int
    let savedPermille: Int
    /// The bound of the reconstruction error by class; nil when the tile
    /// has no patch of the class.
    let coastErrorMm: Int?
    let steepSlopeErrorMm: Int?
    let plainErrorMm: Int?
    let edgeErrorMm: Int
    let edgeTearMm: Int
    let issues: [Map3DTerrainTileIssue]

    var accepted: Bool { issues.isEmpty }
}

struct Map3DTrackIsolationResult: Sendable, Equatable, Codable {
    let id: String
    let structure: Map3DTrackStructure
    /// Always the authoritative heights' gradient.
    let gradientPermille: Int
    /// What the gradient would be if read from the visual terrain.
    let visualGradientPermille: Int
    let maxVisualDeltaMm: Int
    let issues: [Map3DTrackIsolationIssue]

    var hardViolation: Bool { issues.contains(.trackReadsVisualTerrain) }
    var needsVisualFix: Bool { issues.contains { $0 != .trackReadsVisualTerrain } }
}

struct Map3DTileLifecycleResult: Sendable, Equatable, Codable {
    let id: String
    let tier: Map3DTileLoadDeviceTier
    let cap: Int
    let peakActive: Int
    let peakWorkers: Int
    let peakBufferBytes: Int
    let throttled: Bool
    let installed: Int
    let discarded: Int
    let failed: Int
    let cancelled: Int
    let rejected: Int
    /// When the queue last became empty with nothing decoding; nil if it
    /// never did.
    let drainMs: Int?
    let residualWorkers: Int
    let residualBufferBytes: Int
    let issues: [Map3DTileLifecycleIssue]
}

/// A standard case with the engine's line.
struct Map3DTerrainGovernorCaseOutcome: Sendable, Equatable {
    let standardCase: Map3DTerrainGovernorStandardCase
    let actual: String?

    var matches: Bool { actual == standardCase.expected }
}

enum Map3DTerrainGovernorEngine {
    typealias Spec = Map3DTerrainGovernorSpec

    static let terrainSummaryKeys = ["mode", "reason", "active", "payload", "saved", "permille", "coast", "steep", "plain", "edge", "tear", "issues"]
    static let trackSummaryKeys = ["structure", "gradient", "visualGradient", "delta", "issues", "hard"]
    static let lifecycleSummaryKeys = ["tier", "cap", "peakActive", "peakWorkers", "peakBuffer", "throttled", "installed", "discarded", "failed", "cancelled", "rejected", "drainMs", "residualWorkers", "residualBuffer", "issues"]

    // MARK: - 1. Two-level terrain

    /// The payload of a coarse grid with `activePatches` patches, without
    /// the 16-byte tile header both modes share.
    static func compressedPayloadBytes(activePatches: Int) -> Int {
        Spec.coarseBytes + activePatches * Spec.patchBytes
    }

    /// Whether a compressed payload must fall back to the full grid: at or
    /// above the ratio threshold of the full grid's bytes. The threshold is
    /// at most 1000 ‰, so a stored tile is never larger than its full grid.
    static func exceedsRatioGuard(compressedPayloadBytes bytes: Int) -> Bool {
        bytes * 1_000 >= Spec.fullGridBytes * Spec.compressionRatioThresholdPermille
    }

    /// A residual of `errorMm` in quanta, rounded half up.
    static func residualQuanta(errorMm: Int) -> Int {
        (errorMm + Spec.halfQuantumMm) / Spec.heightQuantumMm
    }

    static func compress(_ tile: Map3DTerrainTileScenario) -> Map3DTerrainCompressionResult {
        var active = 0
        var total = 0
        var overflow = false
        for bucket in tile.buckets {
            total += bucket.patches
            if bucket.coarseErrorMm > bucket.terrain.toleranceMm {
                active += bucket.patches
                if residualQuanta(errorMm: bucket.coarseErrorMm) > Spec.residualMaxQuanta { overflow = true }
            }
        }
        let compressed = compressedPayloadBytes(activePatches: active)
        let mode: Map3DTerrainCompressionMode
        let reason: Map3DTerrainFallbackReason
        if overflow {
            (mode, reason) = (.fullGrid, .residualOverflow)
        } else if exceedsRatioGuard(compressedPayloadBytes: compressed) {
            (mode, reason) = (.fullGrid, .ratioGuard)
        } else {
            (mode, reason) = (.coarsePlusPatches, .none)
        }
        let stored = mode == .fullGrid ? Spec.fullGridBytes : compressed
        let saved = Spec.fullGridBytes - stored

        var worst: [Map3DTerrainPatchTerrain: Int] = [:]
        for bucket in tile.buckets where bucket.patches > 0 {
            let refined = mode == .fullGrid || bucket.coarseErrorMm > bucket.terrain.toleranceMm
            let bound = refined ? min(bucket.coarseErrorMm, Spec.halfQuantumMm) : bucket.coarseErrorMm
            worst[bucket.terrain] = max(worst[bucket.terrain] ?? 0, bound)
        }

        var issues: [Map3DTerrainTileIssue] = []
        if total != Spec.patchCount { issues.append(.patchCountMismatch) }
        if tile.edgeTearMm > Spec.boundaryTearToleranceMm { issues.append(.tileBoundaryTear) }
        if tile.edgeCoarseErrorMm > Spec.tileBoundaryEdgeToleranceMm { issues.append(.tileBoundaryError) }
        if (worst[.coast] ?? 0) > Spec.coastToleranceMm { issues.append(.coastToleranceExceeded) }
        if (worst[.steepSlope] ?? 0) > Spec.steepSlopeToleranceMm { issues.append(.steepSlopeToleranceExceeded) }
        if (worst[.plain] ?? 0) > Spec.plainToleranceMm { issues.append(.plainToleranceExceeded) }

        return Map3DTerrainCompressionResult(
            id: tile.id, mode: mode, reason: reason, activePatches: active,
            compressedPayloadBytes: compressed, storedPayloadBytes: stored,
            savedBytes: saved, savedPermille: saved * 1_000 / Spec.fullGridBytes,
            coastErrorMm: worst[.coast], steepSlopeErrorMm: worst[.steepSlope], plainErrorMm: worst[.plain],
            edgeErrorMm: tile.edgeCoarseErrorMm, edgeTearMm: tile.edgeTearMm, issues: issues
        )
    }

    // MARK: - 2. Track profile isolation

    static func verifyTrackProfileIsolation(_ probe: Map3DTrackProfileProbe) -> Map3DTrackIsolationResult {
        let gradient = (probe.authoritativeEndMm - probe.authoritativeStartMm) * 1_000 / probe.runMm
        let visual = (probe.visualEndMm - probe.visualStartMm) * 1_000 / probe.runMm
        let delta = max(abs(probe.visualStartMm - probe.authoritativeStartMm), abs(probe.visualEndMm - probe.authoritativeEndMm))
        var issues: [Map3DTrackIsolationIssue] = []
        if probe.trackReadsVisualTerrain { issues.append(.trackReadsVisualTerrain) }
        switch probe.structure {
        case .atGrade:
            if delta > Spec.atGradeToleranceMm { issues.append(.formationGapNeedsRetainingWall) }
        case .embankment:
            if delta > Spec.embankmentToleranceMm { issues.append(.formationGapNeedsRetainingWall) }
        case .platform:
            if delta > Spec.platformToleranceMm { issues.append(.platformGapNeedsEdgeTrim) }
        case .bridge:
            if probe.visualStartMm > probe.authoritativeStartMm - Spec.bridgeDeckClearanceMm
                || probe.visualEndMm > probe.authoritativeEndMm - Spec.bridgeDeckClearanceMm {
                issues.append(.bridgeDeckIntrusion)
            }
        case .tunnel:
            if probe.visualStartMm < probe.authoritativeStartMm + Spec.tunnelCoverMm
                || probe.visualEndMm < probe.authoritativeEndMm + Spec.tunnelCoverMm {
                issues.append(.tunnelCoverExposed)
            }
        }
        return Map3DTrackIsolationResult(
            id: probe.id, structure: probe.structure, gradientPermille: gradient,
            visualGradientPermille: visual, maxVisualDeltaMm: delta, issues: issues
        )
    }

    // MARK: - 3. Tile load queue and worker reclamation

    static func simulate(_ scenario: Map3DTileLifecycleScenario) -> Map3DTileLifecycleResult {
        let cap = scenario.tier.maxConcurrentLoads
        let governed = scenario.policy == .governed
        let grace = Spec.workerReclaimGraceMs
        let scratch = Spec.decodeScratchBytesPerWorker

        var inScene = true
        var generation = 0
        var pending: [Int] = []   // generation of each queued tile, oldest first
        var active: [Int] = []    // generation of each decoding tile, oldest first
        var idle: [Int] = []      // when each idle worker became idle
        var installed = 0, discarded = 0, failed = 0, cancelled = 0, rejected = 0
        var peakActive = 0, peakWorkers = 0
        var throttled = false, outOfOrder = false
        var drained = false
        var drainMs: Int?
        var last = 0

        for event in scenario.events {
            let t = event.atMs
            if t < last { outOfOrder = true }
            last = max(last, t)
            if governed { idle.removeAll { $0 + grace <= t } }

            switch event.kind {
            case .enqueue:
                if inScene {
                    pending += Array(repeating: generation, count: event.count)
                } else {
                    rejected += event.count
                }
            case .complete, .decodeFailure:
                let k = min(event.count, active.count)
                for tileGeneration in active.prefix(k) {
                    if event.kind == .decodeFailure {
                        failed += 1
                    } else if tileGeneration == generation && inScene {
                        installed += 1
                    } else {
                        discarded += 1
                    }
                    idle.append(t)
                }
                active.removeFirst(k)
            case .cancel:
                let k = min(event.count, pending.count)
                cancelled += k
                pending.removeLast(k)
            case .switchToNearView:
                cancelled += pending.count
                pending.removeAll()
                if inScene {
                    pending += Array(repeating: generation, count: event.count)
                } else {
                    rejected += event.count
                }
            case .fastCitySwitch:
                cancelled += pending.count
                pending.removeAll()
                generation += 1
                inScene = true
                pending += Array(repeating: generation, count: event.count)
            case .exit3D:
                cancelled += pending.count
                pending.removeAll()
                generation += 1
                inScene = false
            case .enter3D:
                inScene = true
            case .tick:
                break
            }

            while !pending.isEmpty && (!governed || active.count < cap) {
                active.append(pending.removeFirst())
                if !idle.isEmpty { idle.removeLast() }
            }
            if !pending.isEmpty { throttled = true }
            peakActive = max(peakActive, active.count)
            peakWorkers = max(peakWorkers, active.count + idle.count)
            if pending.isEmpty && active.isEmpty {
                if !drained {
                    drained = true
                    drainMs = t
                }
            } else {
                drained = false
            }
        }

        let residual = active.count + idle.count
        var issues: [Map3DTileLifecycleIssue] = []
        if outOfOrder { issues.append(.eventsOutOfOrder) }
        if peakActive > cap { issues.append(.concurrencyExceeded) }
        if drained, let drainMs, last >= drainMs + grace {
            if residual > 0 { issues.append(.workersRetainedAfterDrain) }
            if residual * scratch > 0 { issues.append(.buffersRetainedAfterDrain) }
        }
        if !drained { issues.append(.notDrained) }

        return Map3DTileLifecycleResult(
            id: scenario.id, tier: scenario.tier, cap: cap, peakActive: peakActive,
            peakWorkers: peakWorkers, peakBufferBytes: peakWorkers * scratch, throttled: throttled,
            installed: installed, discarded: discarded, failed: failed, cancelled: cancelled,
            rejected: rejected, drainMs: drainMs, residualWorkers: residual,
            residualBufferBytes: residual * scratch, issues: issues
        )
    }

    // MARK: - Summary lines

    private static func line(_ subject: String, _ keys: [String], _ values: [String: String]) -> String {
        ([subject] + keys.map { "\($0)=\(values[$0] ?? "?")" }).joined(separator: " ")
    }

    private static func text(_ value: Int?) -> String { value.map(String.init) ?? "-" }

    private static func list<T: RawRepresentable>(_ issues: [T]) -> String where T.RawValue == String {
        issues.isEmpty ? "none" : issues.map(\.rawValue).joined(separator: ",")
    }

    static func summary(_ r: Map3DTerrainCompressionResult) -> String {
        line(r.id, terrainSummaryKeys, [
            "mode": r.mode.rawValue, "reason": r.reason.rawValue, "active": String(r.activePatches),
            "payload": String(r.storedPayloadBytes), "saved": String(r.savedBytes), "permille": String(r.savedPermille),
            "coast": text(r.coastErrorMm), "steep": text(r.steepSlopeErrorMm), "plain": text(r.plainErrorMm),
            "edge": String(r.edgeErrorMm), "tear": String(r.edgeTearMm), "issues": list(r.issues),
        ])
    }

    static func summary(_ r: Map3DTrackIsolationResult) -> String {
        line(r.id, trackSummaryKeys, [
            "structure": r.structure.rawValue, "gradient": String(r.gradientPermille),
            "visualGradient": String(r.visualGradientPermille), "delta": String(r.maxVisualDeltaMm),
            "issues": list(r.issues), "hard": r.hardViolation ? "yes" : "no",
        ])
    }

    static func summary(_ r: Map3DTileLifecycleResult) -> String {
        line(r.id, lifecycleSummaryKeys, [
            "tier": r.tier.rawValue, "cap": String(r.cap), "peakActive": String(r.peakActive),
            "peakWorkers": String(r.peakWorkers), "peakBuffer": String(r.peakBufferBytes),
            "throttled": r.throttled ? "yes" : "no", "installed": String(r.installed),
            "discarded": String(r.discarded), "failed": String(r.failed), "cancelled": String(r.cancelled),
            "rejected": String(r.rejected), "drainMs": text(r.drainMs),
            "residualWorkers": String(r.residualWorkers), "residualBuffer": String(r.residualBufferBytes),
            "issues": list(r.issues),
        ])
    }

    /// The summary line of a terrain tile, track probe or lifecycle id.
    static func summary(forSubject subject: String) -> String? {
        if let tile = Map3DTerrainGovernorRegistry.terrainScenarios.first(where: { $0.id == subject }) {
            return summary(compress(tile))
        }
        if let probe = Map3DTerrainGovernorRegistry.trackProbes.first(where: { $0.id == subject }) {
            return summary(verifyTrackProfileIsolation(probe))
        }
        if let scenario = Map3DTerrainGovernorRegistry.lifecycleScenarios.first(where: { $0.id == subject }) {
            return summary(simulate(scenario))
        }
        return nil
    }

    // MARK: - 4. Standard cases

    static func evaluateStandardCases() -> [Map3DTerrainGovernorCaseOutcome] {
        Map3DTerrainGovernorRegistry.standardCases.map {
            Map3DTerrainGovernorCaseOutcome(standardCase: $0, actual: summary(forSubject: $0.subject))
        }
    }
}
