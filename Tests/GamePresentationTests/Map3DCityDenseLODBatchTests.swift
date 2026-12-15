import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1512: ``Map3DCityDenseLODBatchRegistry`` and
/// ``Map3DCityDenseLODBatchEngine``: the four distance tiers and their
/// hysteresis, the hero landmark's reach, batching per pass with the 1,024
/// split, the triple-buffered ring's page-aligned bytes, the four device
/// budgets, the downgrade ladder, and the 12 scenarios and 16 cases
/// verbatim against the decision and the Python audit.
final class Map3DCityDenseLODBatchTests: XCTestCase {
    private typealias Registry = Map3DCityDenseLODBatchRegistry
    private typealias Engine = Map3DCityDenseLODBatchEngine
    private typealias Tier = Map3DCityDenseLODTier

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func text(_ relative: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(relative), encoding: .utf8)
    }

    private func item(_ pass: Map3DCityDenseRenderPass, mesh: Int = 1, tier: Tier = .nearDetailed, material: Int,
                      count: Int, triangles: Int = 1) -> Map3DCityDenseDrawItem {
        .init(pass: pass, meshAssetID: mesh, lodTier: tier, materialBucketID: material, instanceCount: count,
              trianglesPerInstance: triangles)
    }

    // MARK: The registry

    func testTheRegistryHasNoProblems() {
        XCTAssertEqual(Registry.problems(), [])
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.cases.count, 16)
        XCTAssertEqual(Registry.deviceBudgets.map(\.deviceClass), [.gb4, .gb6, .gb8, .gb12Plus])
    }

    func testTheConstantsAreTheContracts() {
        let values = Dictionary(uniqueKeysWithValues: Registry.constants.map { ($0.name, $0.value) })
        XCTAssertEqual(values["nearDetailedMaxMeters"], 350)
        XCTAssertEqual(values["midSimplifiedMaxMeters"], 1_100)
        XCTAssertEqual(values["farMassingMaxMeters"], 2_800)
        XCTAssertEqual(values["lodHysteresisMeters"], 35)
        XCTAssertEqual(values["heroLandmarkReachPermille"], 1_500)
        XCTAssertEqual(values["heroLandmarkCullMeters"], 4_200)
        XCTAssertEqual(values["maxInstancesPerBatch"], 1_024)
        XCTAssertEqual(values["instanceStrideBytes"], 64)
        XCTAssertEqual(values["ringPageAlignmentBytes"], 4_096)
        XCTAssertEqual(values["tripleBufferSlotCount"], 3)
        XCTAssertEqual(Registry.heroLandmarkCullMeters,
                       Registry.farMassingMaxMeters * Registry.heroLandmarkReachPermille / Registry.permilleBase)
        XCTAssertEqual(Registry.shrunkNearRadiusMeters,
                       Registry.nearDetailedMaxMeters * Registry.shrunkNearRadiusPermille / Registry.permilleBase)
        XCTAssertEqual(Registry.instanceStrideBytes, 16 * 4, "a 4 x 4 matrix of 4-byte floats")
        XCTAssertEqual(Registry.fullBatchBytes % Registry.ringPageAlignmentBytes, 0)
    }

    func testOnlyTheMeasuredLimitsAreGameDefaults() {
        let kinds = Dictionary(uniqueKeysWithValues: Registry.constants.map { ($0.name, $0.kind) })
        for name in ["nearDetailedMaxMeters", "midSimplifiedMaxMeters", "farMassingMaxMeters", "lodHysteresisMeters",
                     "maxInstancesPerBatch", "tripleBufferSlotCount", "ringPageAlignmentBytes"] {
            XCTAssertEqual(kinds[name], .gameDefault, name)
        }
        for name in ["heroLandmarkCullMeters", "instanceStrideBytes", "instancesPerPage", "fullBatchBytes", "permilleBase"] {
            XCTAssertEqual(kinds[name], .exactMath, name)
        }
    }

    // MARK: 1. Tiers and hysteresis

    func testTheTierByDistance() {
        let expected: [(Int, Tier)] = [(-5, .nearDetailed), (0, .nearDetailed), (349, .nearDetailed), (350, .midSimplified),
                                       (1_099, .midSimplified), (1_100, .farMassingBox), (2_799, .farMassingBox),
                                       (2_800, .culled), (9_000, .culled)]
        for (distance, tier) in expected {
            XCTAssertEqual(Engine.evaluateTier(distanceMeters: distance, previousTier: nil, isHeroLandmark: false), tier, "\(distance) m")
        }
    }

    func testTheHysteresisBandKeepsTheTierWithin35Metres() {
        let expected: [(Int, Tier, Tier)] = [
            (384, .nearDetailed, .nearDetailed), (385, .nearDetailed, .midSimplified),
            (315, .midSimplified, .midSimplified), (314, .midSimplified, .nearDetailed),
            (1_134, .midSimplified, .midSimplified), (1_135, .midSimplified, .farMassingBox),
            (1_065, .farMassingBox, .farMassingBox), (1_064, .farMassingBox, .midSimplified),
            (2_834, .farMassingBox, .farMassingBox), (2_835, .farMassingBox, .culled),
            (2_765, .culled, .culled), (2_764, .culled, .farMassingBox),
            (1_500, .nearDetailed, .farMassingBox),
        ]
        for (distance, previous, tier) in expected {
            XCTAssertEqual(Engine.evaluateTier(distanceMeters: distance, previousTier: previous, isHeroLandmark: false), tier,
                           "\(distance) m from \(previous)")
        }
    }

    func testASlowDollyAcross350MetresChangesTierOnceEachWay() {
        var tier: Tier? = nil
        var changes = 0
        let path = Array(300...420) + Array((300...420).reversed())
        for distance in path {
            let next = Engine.evaluateTier(distanceMeters: distance, previousTier: tier, isHeroLandmark: false)
            if let tier, tier != next { changes += 1 }
            tier = next
        }
        XCTAssertEqual(changes, 2, "out at 385 m, back at 314 m")

        tier = .nearDetailed
        changes = 0
        for step in 0..<200 {
            let distance = 350 + (step % 2 == 0 ? 20 : -20)
            let next = Engine.evaluateTier(distanceMeters: distance, previousTier: tier, isHeroLandmark: false)
            if tier != next { changes += 1 }
            tier = next
        }
        XCTAssertEqual(changes, 0, "a camera shaking 20 m about the threshold never pops")
    }

    // MARK: Hero landmarks

    func testAHeroLandmarkReachesOneAndAHalfTimesFarther() {
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 2_800, previousTier: nil, isHeroLandmark: true), .farMassingBox)
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 2_800, previousTier: nil, isHeroLandmark: false), .culled)
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 4_199, previousTier: nil, isHeroLandmark: true), .farMassingBox)
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 4_200, previousTier: nil, isHeroLandmark: true), .culled)
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 4_180, previousTier: .culled, isHeroLandmark: true), .farMassingBox,
                       "within its reach it is never culled, hysteresis or not")
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 4_234, previousTier: .farMassingBox, isHeroLandmark: true), .farMassingBox)
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 4_235, previousTier: .farMassingBox, isHeroLandmark: true), .culled)
        XCTAssertEqual(Engine.evaluateTier(distanceMeters: 200, previousTier: nil, isHeroLandmark: true), .nearDetailed)
    }

    // MARK: 2. Batches

    func testBatchesSplitPast1024Instances() {
        let sizes: [(Int, [Int])] = [(1, [1]), (1_024, [1_024]), (1_025, [1_024, 1]), (2_048, [1_024, 1_024]),
                                     (2_049, [1_024, 1_024, 1])]
        for (count, split) in sizes {
            let plan = Engine.batch([item(.opaqueStructure, material: 1, count: count)])
            XCTAssertEqual(plan.batches.map(\.instanceCount), split, "\(count)")
        }
    }

    func testOneKeyMergesAndEachPartOfTheKeySeparates() {
        let merged = Engine.batch([item(.opaqueStructure, material: 1, count: 600), item(.opaqueStructure, material: 1, count: 500)])
        XCTAssertEqual(merged.batches.map(\.instanceCount), [1_024, 76])
        let apart = Engine.batch([
            item(.opaqueStructure, mesh: 1, material: 1, count: 10),
            item(.opaqueStructure, mesh: 2, material: 1, count: 10),
            item(.opaqueStructure, mesh: 1, tier: .midSimplified, material: 1, count: 10),
            item(.opaqueStructure, mesh: 1, material: 2, count: 10),
            item(.opaqueStructure, mesh: 1, tier: .culled, material: 1, count: 10),
        ])
        XCTAssertEqual(apart.batches.count, 4, "mesh, tier and material each make a batch; culled makes none")
        XCTAssertEqual(apart.triangles, 40)
    }

    func testThePassesStayApartAndInOrder() {
        let plan = Engine.batch([
            item(.transparentGlass, mesh: 1, material: 2_001, count: 5),
            item(.rollingStock, mesh: 1, material: 1_001, count: 5),
            item(.opaqueStructure, mesh: 1, material: 1, count: 5),
        ])
        XCTAssertEqual(plan.batches.map(\.pass), [.opaqueStructure, .rollingStock, .transparentGlass])
        for batch in plan.batches {
            XCTAssertEqual(Registry.pass(ofMaterialBucket: batch.materialBucketID), batch.pass)
        }
    }

    func testAMaterialOfAnotherPassIsTurnedAway() {
        let plan = Engine.batch([
            item(.opaqueStructure, material: 2_009, count: 80),
            item(.transparentGlass, material: 101, count: 7),
            item(.rollingStock, material: 3_000, count: 3),
            item(.opaqueStructure, material: -1, count: 2),
            item(.transparentGlass, material: 2_009, count: 80, triangles: 240),
        ])
        XCTAssertEqual(plan.batches.count, 1)
        XCTAssertEqual(plan.rejected.count, 4)
        XCTAssertEqual(plan.rejectedInstances, 92)
        XCTAssertEqual(plan.triangles, 80 * 240)
    }

    // MARK: The ring

    func testTheRingIsPageAlignedAndTripled() {
        XCTAssertEqual(Engine.pageAligned(0), 0)
        XCTAssertEqual(Engine.pageAligned(1), 4_096)
        XCTAssertEqual(Engine.pageAligned(4_096), 4_096)
        XCTAssertEqual(Engine.pageAligned(4_097), 8_192)
        XCTAssertEqual(Engine.batchBytes(instanceCount: 64), 4_096)
        XCTAssertEqual(Engine.batchBytes(instanceCount: 65), 8_192)
        XCTAssertEqual(Engine.batchBytes(instanceCount: 1_024), 65_536)
        let plan = Engine.batch([item(.opaqueStructure, material: 1, count: 1_025)])
        XCTAssertEqual(plan.batches.map(\.byteOffset), [0, 65_536])
        XCTAssertEqual(plan.frameBytes, 69_632)
        XCTAssertEqual(plan.ringBytes, 208_896)
        XCTAssertEqual(plan.ringBytes, plan.frameBytes * Registry.tripleBufferSlotCount)
        for batch in plan.batches { XCTAssertEqual(batch.byteOffset % Registry.ringPageAlignmentBytes, 0) }
    }

    // MARK: 3. The budget gate

    func testEachDevicesSoftAndHardLimits() {
        for budget in Registry.deviceBudgets {
            let device = budget.deviceClass
            func verdict(_ draws: Int, _ triangles: Int, _ ring: Int = 0) -> Map3DCityDenseBudgetVerdict {
                Engine.gate(deviceClass: device, drawCalls: draws, triangles: triangles, ringBytes: ring).verdict
            }
            let (ds, dh, ts, th) = (budget.maxDrawCallsSoft, budget.maxDrawCallsHard, budget.maxTrianglesSoft, budget.maxTrianglesHard)
            XCTAssertEqual(verdict(ds, ts, budget.maxInstanceRingBytesHard), .withinBudget, device.rawValue)
            XCTAssertEqual(verdict(ds + 1, ts), .throttleLodBias, device.rawValue)
            XCTAssertEqual(verdict(ds, ts + 1), .throttleLodBias, device.rawValue)
            XCTAssertEqual(verdict(dh, th), .throttleLodBias, device.rawValue)
            XCTAssertEqual(verdict(dh + 1, ts), .exceededForceBoxFallback, device.rawValue)
            XCTAssertEqual(verdict(ds, th + 1), .exceededForceBoxFallback, device.rawValue)
            XCTAssertEqual(verdict(ds, ts, budget.maxInstanceRingBytesHard + 1), .exceededForceBoxFallback, device.rawValue)
        }
        let limits = Registry.deviceBudgets.map { [$0.maxDrawCallsSoft, $0.maxDrawCallsHard, $0.maxTrianglesSoft, $0.maxTrianglesHard] }
        XCTAssertEqual(limits, [[220, 300, 350_000, 500_000], [320, 420, 550_000, 800_000],
                                [450, 600, 850_000, 1_200_000], [600, 800, 1_200_000, 1_800_000]])
    }

    func testTheLadderIsClimbedInOrder() throws {
        let harbour = try XCTUnwrap(Registry.scenarios.first { $0.slug == "hong-kong-harbour-gb4-downgrade" })
        let outcome = Engine.run(harbour)
        XCTAssertEqual(outcome.initial.verdict, .exceededForceBoxFallback)
        XCTAssertEqual(outcome.applied, [.demoteMidToFarMassing, .shrinkNearRadius, .forceBoxFallback])
        XCTAssertEqual(outcome.final.verdict, .withinBudget)
        let levels = (0...3).map { Engine.measure(harbour, level: $0).0.triangles }
        XCTAssertEqual(levels, levels.sorted(by: >), "each step draws fewer triangles")

        let taipei = try XCTUnwrap(Registry.scenarios.first { $0.slug == "taipei-xinyi-main-station" })
        XCTAssertEqual(Engine.run(taipei).applied, [.demoteMidToFarMassing, .shrinkNearRadius])

        let train = Map3DCityDenseInstanceGroup(pass: .rollingStock, meshAssetID: 1, materialBucketID: 1_001, distanceMeters: 500,
                                                previousTier: nil, isHeroLandmark: false, instanceCount: 1,
                                                trianglesNear: 3, trianglesMid: 2, trianglesFar: 1)
        XCTAssertEqual(Engine.tier(of: train, level: 3), .midSimplified, "the ladder leaves trains alone")
    }

    // MARK: 4. The 12 scenarios and 16 cases, verbatim

    func testEveryScenarioAndCaseMatchesVerbatim() {
        XCTAssertEqual(Engine.mismatches(), [])
        for check in Registry.cases {
            XCTAssertEqual(Engine.outcome(of: check), check.expected, check.id)
        }
        for scenario in Registry.scenarios {
            XCTAssertEqual(Engine.summary(of: Engine.run(scenario)), scenario.expected, scenario.id)
        }
    }

    func testTheDecisionWritesTheSameResults() throws {
        let decision = try text("docs/decisions/1512.md")
        XCTAssertTrue(decision.hasPrefix("### 1512. Map3D 多城市高密建物 LOD 視距分級、GPU 實例批次合併與 Draw Call 預算契約（MAP3D-CITY-DENSE-LOD-GPU-BATCH-SPEC）\n"))
        var lines: [String: String] = [:]
        for line in decision.components(separatedBy: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0].count == 3, parts[0].first == "S" || parts[0].first == "C",
                  parts[0].dropFirst().allSatisfy(\.isNumber) else { continue }
            lines[parts[0]] = parts[1]
        }
        var expected: [String: String] = [:]
        for scenario in Registry.scenarios { expected[scenario.id] = scenario.expected }
        for check in Registry.cases { expected[check.id] = check.expected }
        XCTAssertEqual(lines, expected)
    }

    func testThePythonAuditHoldsTheSameContract() throws {
        let audit = try text("tools/map3d-preview/city_dense_lod_batch_audit.py")
        for constant in Registry.constants {
            let value = String(constant.value)
            XCTAssertTrue(audit.contains("\"\(constant.name)\": (\(value), \"\(constant.kind.rawValue)\")"),
                          "\(constant.name) differs in the audit's CONTRACT")
        }
        for budget in Registry.deviceBudgets {
            let values = [budget.maxDrawCallsSoft, budget.maxDrawCallsHard, budget.maxTrianglesSoft, budget.maxTrianglesHard,
                          budget.maxInstanceRingBytesHard].map(Self.grouped)
            XCTAssertTrue(audit.contains("\"\(budget.deviceClass.rawValue)\": (\(values.joined(separator: ", ")))"),
                          "\(budget.deviceClass.rawValue) differs in the audit's CONTRACT_DEVICES")
        }
        for scenario in Registry.scenarios { XCTAssertTrue(audit.contains("\"\(scenario.slug)\""), scenario.slug) }
    }

    /// `n` with an underscore every three digits, as the audit writes its devices.
    static func grouped(_ n: Int) -> String {
        var digits = String(n)
        var groups: [String] = []
        while digits.count > 3 {
            groups.insert(String(digits.suffix(3)), at: 0)
            digits.removeLast(3)
        }
        groups.insert(digits, at: 0)
        return groups.joined(separator: "_")
    }

    // MARK: Values

    func testTheRegistryRoundTripsAndRunsTheSameTwice() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([Map3DCityDenseViewScenario].self, from: data), Registry.scenarios)
        let cases = try encoder.encode(Registry.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DCityDenseVerificationCase].self, from: cases), Registry.cases)
        XCTAssertEqual(Registry.scenarios.map(Engine.run), Registry.scenarios.map(Engine.run))
        let sendable: any Sendable = Registry.scenarios
        XCTAssertNotNil(sendable)
    }
}
