import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1507: the two-level terrain, track profile isolation and tile
/// load governor contract (`Map3DTerrainGovernorSpec`,
/// `Map3DTerrainGovernorRegistry`, `Map3DTerrainGovernorEngine`).
final class Map3DTerrainPatchTileGovernorTests: XCTestCase {
    private typealias Spec = Map3DTerrainGovernorSpec
    private typealias Engine = Map3DTerrainGovernorEngine
    private typealias Registry = Map3DTerrainGovernorRegistry

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func decision() throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1507.md"), encoding: .utf8)
    }

    private func tile(_ buckets: [Map3DTerrainPatchBucket], edgeErrorMm: Int = 0, tearMm: Int = 0) -> Map3DTerrainTileScenario {
        Map3DTerrainTileScenario(id: "X", region: .taiwan, label: "test", edgeCoarseErrorMm: edgeErrorMm, edgeTearMm: tearMm, buckets: buckets)
    }

    /// A tile with `active` steep patches above tolerance and the rest flat.
    private func tile(activePatches active: Int) -> Map3DTerrainTileScenario {
        tile([
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: active, coarseErrorMm: 3_000),
            Map3DTerrainPatchBucket(terrain: .plain, patches: Spec.patchCount - active, coarseErrorMm: 100),
        ])
    }

    // MARK: - Registry

    func testRegistryIsComplete() {
        XCTAssertEqual(Registry.terrainScenarios.map(\.id), (1...14).map { String(format: "T%02d", $0) })
        XCTAssertEqual(Registry.trackProbes.map(\.id), (1...6).map { String(format: "P%02d", $0) })
        XCTAssertEqual(Registry.lifecycleScenarios.map(\.id), (1...8).map { String(format: "L%02d", $0) })
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { String(format: "C%02d", $0) })
        XCTAssertEqual(Registry.deviceTiers, [.gb4, .gb6, .gb8, .gb12Plus])
        XCTAssertEqual(Set(Registry.terrainScenarios.map(\.region)), Set(Map3DTerrainRegion.allCases))
        for scenario in Registry.terrainScenarios {
            XCTAssertEqual(scenario.buckets.reduce(0) { $0 + $1.patches }, Spec.patchCount, scenario.id)
        }
        for scenario in Registry.lifecycleScenarios {
            let times = scenario.events.map(\.atMs)
            XCTAssertEqual(times, times.sorted(), scenario.id)
        }
        let used = Set(Registry.lifecycleScenarios.flatMap { $0.events.map(\.kind) })
        XCTAssertEqual(used, Set(Map3DTileLoadEventKind.allCases))
        XCTAssertEqual(Set(Registry.lifecycleScenarios.map(\.tier)), Set(Map3DTileLoadDeviceTier.allCases))
        let subjects = Set(Registry.terrainScenarios.map(\.id) + Registry.trackProbes.map(\.id) + Registry.lifecycleScenarios.map(\.id))
        for standardCase in Registry.standardCases {
            XCTAssertTrue(subjects.contains(standardCase.subject), standardCase.id)
        }
    }

    // MARK: - Exact math

    func testGridConstantsAreExact() {
        XCTAssertEqual(Spec.fullGridSamples, Spec.fullGridSide * Spec.fullGridSide)
        XCTAssertEqual(Spec.fullGridSamples, 263_169)
        XCTAssertEqual(Spec.coarseSide, (Spec.fullGridSide - 1) / Spec.coarseStep + 1)
        XCTAssertEqual(Spec.coarseSamples, 65 * 65)
        // Coarse rows land on 0, 8, ..., 512: both edges are coarse rows.
        let coarseRows = Array(stride(from: 0, through: Spec.fullGridSide - 1, by: Spec.coarseStep))
        XCTAssertEqual(coarseRows.count, Spec.coarseSide)
        XCTAssertEqual(coarseRows.last, 512)
        XCTAssertEqual((Spec.fullGridSide - 1) % Spec.coarseStep, 0)
        XCTAssertEqual(Spec.patchCount, Spec.patchesPerSide * Spec.patchesPerSide)
        XCTAssertEqual(Spec.patchSide * Spec.patchesPerSide, Spec.fullGridSide - 1)
        XCTAssertEqual(Spec.patchSide % Spec.coarseStep, 0, "patch borders lie on coarse rows")
        XCTAssertEqual(Spec.patchResidualSamples, 1_024)

        XCTAssertEqual(Spec.fullGridBytes, Spec.fullGridSamples * Spec.sampleBytes)
        XCTAssertEqual(Spec.fullGridBytes, 526_338)
        XCTAssertEqual(Spec.authoritativeGridBytes, Spec.fullGridSamples * Spec.authoritativeSampleBytes)
        XCTAssertEqual(Spec.authoritativeGridBytes, 1_052_676)
        XCTAssertEqual(Spec.coarseBytes, Spec.coarseSamples * Spec.sampleBytes)
        XCTAssertEqual(Spec.patchResidualBytes, Spec.patchResidualSamples * Spec.sampleBytes)
        XCTAssertEqual(Spec.patchBytes, Spec.patchResidualBytes + Spec.patchHeaderBytes)
        XCTAssertEqual(Spec.patchBytes, 2_064)
        XCTAssertEqual(Spec.residualMaxQuanta, Int(Int16.max))
        XCTAssertEqual(Spec.halfQuantumMm, Spec.heightQuantumMm / 2)
        XCTAssertEqual(Spec.decodeScratchBytesPerWorker, Spec.fullGridBytes)
        XCTAssertEqual(Spec.boundaryTearToleranceMm, 0)
        XCTAssertLessThanOrEqual(Spec.compressionRatioThresholdPermille, 1_000)
        for terrain in Map3DTerrainPatchTerrain.allCases {
            XCTAssertLessThanOrEqual(Spec.halfQuantumMm, terrain.toleranceMm, terrain.rawValue)
        }
    }

    func testFallbackEdgesAreDerived() {
        let lastCompressed = (0...Spec.patchCount).last { !Engine.exceedsRatioGuard(compressedPayloadBytes: Engine.compressedPayloadBytes(activePatches: $0)) }
        XCTAssertEqual(lastCompressed, Spec.maxPatchesBeforeFallback)
        XCTAssertEqual(Spec.maxPatchesBeforeFallback, 225)
        let breakEven = (0...Spec.patchCount).first { Engine.compressedPayloadBytes(activePatches: $0) >= Spec.fullGridBytes }
        XCTAssertEqual(breakEven, Spec.breakEvenPatches)
        XCTAssertEqual(Spec.breakEvenPatches, 251)
    }

    func testProvenanceRowsMatchTheConstants() {
        let statics: [(String, Int)] = [
            ("fullGridSide", Spec.fullGridSide), ("fullGridSamples", Spec.fullGridSamples), ("coarseStep", Spec.coarseStep),
            ("coarseSide", Spec.coarseSide), ("coarseSamples", Spec.coarseSamples), ("patchesPerSide", Spec.patchesPerSide),
            ("patchCount", Spec.patchCount), ("patchSide", Spec.patchSide), ("patchResidualSamples", Spec.patchResidualSamples),
            ("sampleBytes", Spec.sampleBytes), ("authoritativeSampleBytes", Spec.authoritativeSampleBytes),
            ("fullGridBytes", Spec.fullGridBytes), ("authoritativeGridBytes", Spec.authoritativeGridBytes),
            ("coarseBytes", Spec.coarseBytes), ("patchHeaderBytes", Spec.patchHeaderBytes),
            ("patchResidualBytes", Spec.patchResidualBytes), ("patchBytes", Spec.patchBytes),
            ("tileHeaderBytes", Spec.tileHeaderBytes), ("residualMaxQuanta", Spec.residualMaxQuanta),
            ("halfQuantumMm", Spec.halfQuantumMm), ("maxPatchesBeforeFallback", Spec.maxPatchesBeforeFallback),
            ("breakEvenPatches", Spec.breakEvenPatches), ("boundaryTearToleranceMm", Spec.boundaryTearToleranceMm),
            ("decodeScratchBytesPerWorker", Spec.decodeScratchBytesPerWorker), ("heightQuantumMm", Spec.heightQuantumMm),
            ("compressionRatioThresholdPermille", Spec.compressionRatioThresholdPermille),
            ("coastToleranceMm", Spec.coastToleranceMm), ("steepSlopeToleranceMm", Spec.steepSlopeToleranceMm),
            ("plainToleranceMm", Spec.plainToleranceMm), ("tileBoundaryEdgeToleranceMm", Spec.tileBoundaryEdgeToleranceMm),
            ("atGradeToleranceMm", Spec.atGradeToleranceMm), ("platformToleranceMm", Spec.platformToleranceMm),
            ("embankmentToleranceMm", Spec.embankmentToleranceMm), ("bridgeDeckClearanceMm", Spec.bridgeDeckClearanceMm),
            ("tunnelCoverMm", Spec.tunnelCoverMm), ("startupFarViewMaxConcurrentLoads", Spec.startupFarViewMaxConcurrentLoads),
            ("gb4MaxConcurrentLoads", Spec.gb4MaxConcurrentLoads), ("gb6MaxConcurrentLoads", Spec.gb6MaxConcurrentLoads),
            ("gb8MaxConcurrentLoads", Spec.gb8MaxConcurrentLoads), ("gb12PlusMaxConcurrentLoads", Spec.gb12PlusMaxConcurrentLoads),
            ("workerReclaimGraceMs", Spec.workerReclaimGraceMs),
        ]
        XCTAssertEqual(Spec.constants.map(\.name), statics.map(\.0))
        for (row, (name, value)) in zip(Spec.constants, statics) {
            XCTAssertEqual(row.value, value, name)
        }
        XCTAssertEqual(Spec.constants.filter { $0.label == .gameDefault }.count, 17)
    }

    // MARK: - Two-level terrain

    func testFallbackGuardAtTheEdgeAndNoExpansion() {
        let edge = Engine.compress(tile(activePatches: 225))
        XCTAssertEqual(edge.mode, .coarsePlusPatches)
        XCTAssertEqual(edge.storedPayloadBytes, 472_850)
        let over = Engine.compress(tile(activePatches: 226))
        XCTAssertEqual(over.mode, .fullGrid)
        XCTAssertEqual(over.reason, .ratioGuard)
        XCTAssertEqual(over.storedPayloadBytes, Spec.fullGridBytes)
        XCTAssertEqual(over.savedBytes, 0)
        for active in 0...Spec.patchCount {
            let result = Engine.compress(tile(activePatches: active))
            XCTAssertLessThanOrEqual(result.storedPayloadBytes, Spec.fullGridBytes, "\(active)")
            XCTAssertEqual(result.mode == .fullGrid, active > Spec.maxPatchesBeforeFallback, "\(active)")
        }
    }

    func testResidualOverflowFallsBack() {
        let cliff = Engine.compress(tile([
            Map3DTerrainPatchBucket(terrain: .steepSlope, patches: 1, coarseErrorMm: 3_276_800),
            Map3DTerrainPatchBucket(terrain: .plain, patches: 255, coarseErrorMm: 0),
        ]))
        XCTAssertEqual(cliff.mode, .fullGrid)
        XCTAssertEqual(cliff.reason, .residualOverflow)
        XCTAssertEqual(cliff.steepSlopeErrorMm, Spec.halfQuantumMm)
    }

    func testSeamTearAndEdgeErrorAreRejected() {
        let flat = [Map3DTerrainPatchBucket(terrain: .plain, patches: 256, coarseErrorMm: 0)]
        XCTAssertTrue(Engine.compress(tile(flat)).accepted)
        XCTAssertEqual(Engine.compress(tile(flat, tearMm: 1)).issues, [.tileBoundaryTear])
        XCTAssertEqual(Engine.compress(tile(flat, edgeErrorMm: Spec.tileBoundaryEdgeToleranceMm)).issues, [])
        XCTAssertEqual(Engine.compress(tile(flat, edgeErrorMm: Spec.tileBoundaryEdgeToleranceMm + 1)).issues, [.tileBoundaryError])
        let seam = Registry.terrainScenarios.first { $0.id == "T10" }!
        XCTAssertFalse(Engine.compress(seam).accepted)
        XCTAssertEqual(Engine.compress(tile([Map3DTerrainPatchBucket(terrain: .plain, patches: 255, coarseErrorMm: 0)])).issues, [.patchCountMismatch])
    }

    func testPatchesTurnOnOnlyAboveTheClassTolerance() {
        for terrain in Map3DTerrainPatchTerrain.allCases {
            let at = Engine.compress(tile([Map3DTerrainPatchBucket(terrain: terrain, patches: 256, coarseErrorMm: terrain.toleranceMm)]))
            XCTAssertEqual(at.activePatches, 0, terrain.rawValue)
            let above = Engine.compress(tile([
                Map3DTerrainPatchBucket(terrain: terrain, patches: 10, coarseErrorMm: terrain.toleranceMm + 1),
                Map3DTerrainPatchBucket(terrain: terrain, patches: 246, coarseErrorMm: 0),
            ]))
            XCTAssertEqual(above.activePatches, 10, terrain.rawValue)
            XCTAssertTrue(above.accepted, terrain.rawValue)
        }
        let sea = Engine.compress(Registry.terrainScenarios.first { $0.id == "T09" }!)
        XCTAssertEqual(sea.activePatches, 0)
        XCTAssertEqual(sea.storedPayloadBytes, Spec.coarseBytes)
        let alishan = Engine.compress(Registry.terrainScenarios.first { $0.id == "T04" }!)
        XCTAssertEqual(alishan.mode, .fullGrid)
    }

    // MARK: - Track profile isolation

    func testTrackReadingVisualTerrainIsAHardViolation() {
        let misread = Map3DTerrainGovernorEngine.verifyTrackProfileIsolation(Registry.trackProbes.first { $0.id == "P02" }!)
        XCTAssertTrue(misread.hardViolation)
        XCTAssertEqual(misread.gradientPermille, 62, "the gradient stays the authoritative one")
        let clean = Map3DTrackProfileProbe(id: "X", label: "test", structure: .atGrade, trackReadsVisualTerrain: true,
                                           authoritativeStartMm: 0, authoritativeEndMm: 0, visualStartMm: 0, visualEndMm: 0, runMm: 1_000)
        XCTAssertEqual(Engine.verifyTrackProfileIsolation(clean).issues, [.trackReadsVisualTerrain])
        for probe in Registry.trackProbes where probe.id != "P02" {
            XCTAssertFalse(Engine.verifyTrackProfileIsolation(probe).hardViolation, probe.id)
        }
    }

    func testVisualGapsAskForVisualFixesOnly() {
        let results = Dictionary(uniqueKeysWithValues: Registry.trackProbes.map { ($0.id, Engine.verifyTrackProfileIsolation($0)) })
        XCTAssertEqual(results["P01"]?.issues, [])
        XCTAssertEqual(results["P03"]?.issues, [.formationGapNeedsRetainingWall])
        XCTAssertEqual(results["P04"]?.issues, [])
        XCTAssertEqual(results["P05"]?.issues, [.tunnelCoverExposed])
        XCTAssertEqual(results["P06"]?.issues, [.platformGapNeedsEdgeTrim])
        XCTAssertEqual(results["P06"]?.visualGradientPermille, -1, "integer division truncates toward zero")
        let intruding = Map3DTrackProfileProbe(id: "X", label: "test", structure: .bridge, trackReadsVisualTerrain: false,
                                               authoritativeStartMm: 10_000, authoritativeEndMm: 10_000,
                                               visualStartMm: 10_000 - Spec.bridgeDeckClearanceMm + 1, visualEndMm: 0, runMm: 1_000)
        XCTAssertEqual(Engine.verifyTrackProfileIsolation(intruding).issues, [.bridgeDeckIntrusion])
    }

    // MARK: - Tile loading

    func testDeviceTiers() {
        XCTAssertEqual(Map3DTileLoadDeviceTier.allCases.map(\.maxConcurrentLoads), [4, 6, 8, 8])
        XCTAssertEqual(Map3DTileLoadDeviceTier.allCases.map(\.nominalMemoryGB), [4, 6, 8, 12])
        XCTAssertEqual([3, 4, 5, 6, 7, 8, 11, 12, 16].map(Map3DTileLoadDeviceTier.forMemoryGB),
                       [.gb4, .gb4, .gb4, .gb6, .gb6, .gb8, .gb8, .gb12Plus, .gb12Plus])
        XCTAssertEqual(Map3DTileLoadDeviceTier.allCases.map(\.maxConcurrentLoads).max(), Spec.startupFarViewMaxConcurrentLoads)
    }

    func testStartupFarViewIsThrottledAtEight() {
        let result = Engine.simulate(Registry.lifecycleScenarios.first { $0.id == "L01" }!)
        XCTAssertEqual(result.cap, 8)
        XCTAssertEqual(result.peakActive, 8)
        XCTAssertTrue(result.throttled)
        XCTAssertEqual(result.peakBufferBytes, 8 * Spec.decodeScratchBytesPerWorker)
        XCTAssertEqual(result.installed, 24)
    }

    func testWorkersAndBuffersReturnToZero() {
        for scenario in Registry.lifecycleScenarios where scenario.policy == .governed {
            let result = Engine.simulate(scenario)
            XCTAssertEqual(result.issues, [], scenario.id)
            XCTAssertEqual(result.residualWorkers, 0, scenario.id)
            XCTAssertEqual(result.residualBufferBytes, 0, scenario.id)
            XCTAssertLessThanOrEqual(result.peakWorkers, result.cap, scenario.id)
        }
        let exitAndReturn = Engine.simulate(Registry.lifecycleScenarios.first { $0.id == "L06" }!)
        XCTAssertEqual(exitAndReturn.peakWorkers, 8, "re-entering 3D does not stack a second pool")
        XCTAssertEqual(exitAndReturn.rejected, 4)
        XCTAssertEqual(exitAndReturn.discarded, 8)
        let citySwitch = Engine.simulate(Registry.lifecycleScenarios.first { $0.id == "L07" }!)
        XCTAssertEqual(citySwitch.discarded, 8, "the old city's decodes are not installed")
        let failure = Engine.simulate(Registry.lifecycleScenarios.first { $0.id == "L05" }!)
        XCTAssertEqual(failure.failed, 3)
    }

    func testWorkersStayDuringTheGracePeriod() {
        let early = Map3DTileLifecycleScenario(id: "X", label: "test", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 0, kind: .enqueue, count: 4),
            Map3DTileLoadEvent(atMs: 100, kind: .complete, count: 4),
            Map3DTileLoadEvent(atMs: 100 + Spec.workerReclaimGraceMs - 1, kind: .tick, count: 0),
        ])
        let result = Engine.simulate(early)
        XCTAssertEqual(result.residualWorkers, 4)
        XCTAssertEqual(result.issues, [], "inside the grace period workers may stay")
        let late = Map3DTileLifecycleScenario(id: "X", label: "test", tier: .gb8, policy: .governed,
                                              events: early.events.dropLast() + [Map3DTileLoadEvent(atMs: 100 + Spec.workerReclaimGraceMs, kind: .tick, count: 0)])
        XCTAssertEqual(Engine.simulate(late).residualWorkers, 0)
        let backwards = Map3DTileLifecycleScenario(id: "X", label: "test", tier: .gb8, policy: .governed, events: [
            Map3DTileLoadEvent(atMs: 100, kind: .enqueue, count: 1),
            Map3DTileLoadEvent(atMs: 50, kind: .complete, count: 1),
        ])
        XCTAssertTrue(Engine.simulate(backwards).issues.contains(.eventsOutOfOrder))
    }

    func testLegacyRetainedPoolIsCaught() {
        let result = Engine.simulate(Registry.lifecycleScenarios.first { $0.id == "L08" }!)
        XCTAssertEqual(result.issues, [.concurrencyExceeded, .workersRetainedAfterDrain, .buffersRetainedAfterDrain])
        XCTAssertEqual(result.residualBufferBytes, 24 * Spec.decodeScratchBytesPerWorker)
    }

    // MARK: - Standard cases

    func testStandardCasesMatchTheRegistry() {
        let outcomes = Engine.evaluateStandardCases()
        XCTAssertEqual(outcomes.count, Map3DTerrainGovernorRegistry.standardCases.count)
        for outcome in outcomes {
            XCTAssertTrue(outcome.matches, "\(outcome.standardCase.id): \(outcome.actual ?? "nil") != \(outcome.standardCase.expected)")
        }
    }

    /// The decision's table holds the same 16 lines the audit tool
    /// recomputes, so the engine, the decision and the tool agree verbatim.
    func testDecisionCarriesTheSameLinesAndConstants() throws {
        let text = try decision()
        XCTAssertTrue(text.hasPrefix("### 1507. "))
        for standardCase in Map3DTerrainGovernorRegistry.standardCases {
            XCTAssertTrue(text.contains("| \(standardCase.id) | \(standardCase.title) | `\(standardCase.expected)` |"), standardCase.id)
        }
        for row in Spec.constants {
            var digits = ""
            for (index, digit) in String(row.value).reversed().enumerated() {
                if index > 0 && index % 3 == 0 { digits.append(",") }
                digits.append(digit)
            }
            let value = String(digits.reversed())
            XCTAssertTrue(text.contains("| `\(row.name)` | \(value) | \(row.unit) | `\(row.label.rawValue)` |"), row.name)
        }
        XCTAssertTrue(text.contains("gameDefault 共 17 項"))
    }

    func testCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let terrain = try decoder.decode([Map3DTerrainTileScenario].self, from: encoder.encode(Registry.terrainScenarios))
        XCTAssertEqual(terrain, Registry.terrainScenarios)
        let probes = try decoder.decode([Map3DTrackProfileProbe].self, from: encoder.encode(Registry.trackProbes))
        XCTAssertEqual(probes, Registry.trackProbes)
        let lifecycles = try decoder.decode([Map3DTileLifecycleScenario].self, from: encoder.encode(Registry.lifecycleScenarios))
        XCTAssertEqual(lifecycles, Registry.lifecycleScenarios)
        let cases = try decoder.decode([Map3DTerrainGovernorStandardCase].self, from: encoder.encode(Registry.standardCases))
        XCTAssertEqual(cases, Registry.standardCases)
        let constants = try decoder.decode([Map3DTerrainGovernorConstant].self, from: encoder.encode(Spec.constants))
        XCTAssertEqual(constants, Spec.constants)
    }
}
