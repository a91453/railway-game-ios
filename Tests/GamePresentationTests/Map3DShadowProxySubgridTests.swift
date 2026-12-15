import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1576: ``Map3DShadowProxySubgridRegistry`` and
/// ``Map3DShadowProxySubgridEngine``: the Morton order of the 64 m squares,
/// the shadow proxy buffer and its culled, merged ranges, the body and
/// detail split with its replay, the ledger's hysteresis gate, the 4 ms and
/// 6 ms slices, the 300 km/h lookahead, and the 12 scenarios and 16 cases
/// verbatim against the decision and the Python audit.
final class Map3DShadowProxySubgridTests: XCTestCase {
    private typealias Registry = Map3DShadowProxySubgridRegistry
    private typealias Engine = Map3DShadowProxySubgridEngine

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func text(_ relative: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(relative), encoding: .utf8)
    }

    private func scenario(_ slug: String) throws -> Map3DShadowProxySubgridScenario {
        try XCTUnwrap(Registry.scenarios.first { scenario in scenario.slug == slug }, slug)
    }

    // MARK: The registry

    func testTheRegistryHasNoProblems() {
        XCTAssertEqual(Registry.problems(), [])
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.cases.count, 16)
        XCTAssertEqual(Registry.deviceBudgets.map(\.device), [.gb4, .gb6, .gb8, .gb12Plus])
    }

    func testTheConstantsAreTheContract() {
        let values = Dictionary(uniqueKeysWithValues: Registry.constants.map { constant in (constant.name, constant.value) })
        XCTAssertEqual(values["chunkSizeMeters"], 512)
        XCTAssertEqual(values["subgridCellMeters"], 64)
        XCTAssertEqual(values["subgridCellCount"], 64)
        XCTAssertEqual(values["singleBoxIndices"], 36)
        XCTAssertEqual(values["steppedBoxIndices"], 72)
        XCTAssertEqual(values["maxMergedRanges"], 4)
        XCTAssertEqual(values["hysteresisMiB"], 32)
        XCTAssertEqual(values["dropSliceBudgetUs"], 4_000)
        XCTAssertEqual(values["emergencyDropSliceBudgetUs"], 6_000)
        XCTAssertEqual(values["rebuildSliceBudgetUs"], 6_000)
        XCTAssertEqual(Registry.chunkSizeMeters / Registry.subgridCellsPerSide, Registry.subgridCellMeters, "512 / 8 = 64")
        XCTAssertEqual(Registry.sceneVertexStrideBytes, 3 * 4 + 4 + 4 + 2 * 4 + 4, "Map3DPackedVertex")
        let budgets = Registry.deviceBudgets.map { budget in
            [budget.bodyRadiusMeters, budget.detailRadiusMeters, budget.thresholdMiB, budget.hardCeilingMiB]
        }
        XCTAssertEqual(budgets, [[600, 200, 260, 320], [900, 280, 380, 460], [1_200, 360, 520, 620], [1_600, 480, 720, 860]])
    }

    func testOnlyTheMeasurableValuesAreGameDefaults() {
        let kinds = Dictionary(uniqueKeysWithValues: Registry.constants.map { constant in (constant.name, constant.kind) })
        for name in ["chunkSizeMeters", "subgridCellsPerSide", "subgridCellMeters", "subgridCellCount", "mortonBitsPerAxis",
                     "singleBoxIndices", "steppedBoxIndices", "shadowExtentMinMeters", "shadowExtentMaxMeters"] {
            XCTAssertEqual(kinds[name], .exactMath, name)
        }
        for name in ["maxMergedRanges", "hysteresisMiB", "dropSliceBudgetUs", "emergencyDropSliceBudgetUs",
                     "rebuildSliceBudgetUs", "prefetchLookaheadSeconds", "residencyHysteresisMeters"] {
            XCTAssertEqual(kinds[name], .gameDefault, name)
        }
        let defaults = Registry.constants.filter { constant in constant.kind == .gameDefault }.count
        XCTAssertEqual(Registry.pendingAssumptions.count, defaults + 4 * Registry.deviceBudgets.count)
        XCTAssertTrue(Registry.pendingAssumptions.allSatisfy { line in line.hasSuffix("(gameDefault)") })
        XCTAssertTrue(Registry.pendingAssumptions.contains("gb4.thresholdMiB = 260 MiB (gameDefault)"))
        XCTAssertTrue(Registry.pendingAssumptions.contains("dropSliceBudgetUs = 4000 us (gameDefault)"))
    }

    func testTheBoundariesStillHoldInTheExistingCode() throws {
        for boundary in Registry.boundaries {
            let path = Self.root.appendingPathComponent(boundary.file).path
            guard FileManager.default.fileExists(atPath: path) else { throw XCTSkip("\(boundary.file) is not in this checkout") }
            let source = try text(boundary.file)
            let declared = source.components(separatedBy: "\n").contains { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed.hasPrefix("public static let \(boundary.name)") && trimmed.hasSuffix("= \(boundary.literal)")
            }
            XCTAssertTrue(declared, "\(boundary.symbol) is no longer \(boundary.literal)")
        }
        XCTAssertEqual(Registry.boundaries.first { boundary in boundary.name == "chunkSize" }?.value, Registry.chunkSizeMeters)
        XCTAssertEqual(Registry.boundaries.first { boundary in boundary.name == "cells" }?.value, Registry.subgridCellsPerSide)
        XCTAssertEqual(Registry.boundaries.first { boundary in boundary.name == "nearest" }?.value, Registry.shadowExtentMinMeters)
        XCTAssertEqual(Registry.boundaries.first { boundary in boundary.name == "farthest" }?.value, Registry.shadowExtentMaxMeters)
        XCTAssertEqual(Registry.boundaries.first { boundary in boundary.name == "detailRadius" }?.value, Registry.mapDetailRadiusMeters)
    }

    // MARK: 1. Morton order

    func testMortonIsABijectionOnTheGrid() {
        var seen = Set<Int>()
        for row in 0..<8 {
            for column in 0..<8 {
                guard let code = Engine.mortonEncode(column: column, row: row) else { return XCTFail("\(column), \(row)") }
                XCTAssertTrue((0..<64).contains(code))
                seen.insert(code)
                let back = Engine.mortonDecode(code)
                XCTAssertEqual(back?.column, column)
                XCTAssertEqual(back?.row, row)
            }
        }
        XCTAssertEqual(seen.count, 64)
        XCTAssertNil(Engine.mortonEncode(column: 8, row: 0))
        XCTAssertNil(Engine.mortonEncode(column: 0, row: -1))
        XCTAssertNil(Engine.mortonDecode(64))
        XCTAssertNil(Engine.mortonDecode(-1))
        XCTAssertEqual(Engine.mortonEncode(column: 5, row: 3), 27)
    }

    func testMortonOrderKeepsEachQuadrantTogether() {
        // The first 16 codes are the north-west 4 x 4 quadrant, each 4 a 2 x 2 block.
        for code in 0..<64 {
            guard let square = Engine.mortonDecode(code) else { return XCTFail("\(code)") }
            let quadrant = (square.row / 4) * 2 + square.column / 4
            XCTAssertEqual(code / 16, quadrant, "\(code)")
            let block = (square.row % 4 / 2) * 2 + square.column % 4 / 2
            XCTAssertEqual(code % 16 / 4, block, "\(code)")
        }
    }

    func testTheProxyBufferIsSortedAndContiguous() throws {
        let first = try scenario("taipei-main-station-gb4-follow")
        let chunk = Engine.chunk(first, column: first.originColumn, row: first.originRow)
        XCTAssertEqual(chunk.cells.count, 64)
        XCTAssertEqual(chunk.cells.map(\.mortonCode), Array(0..<64))
        var next = 0
        for cell in chunk.cells {
            XCTAssertEqual(cell.indexStart, next, "slices follow each other with no gap")
            next += cell.indexCount
        }
        XCTAssertEqual(next, chunk.proxyIndices)
        let order = chunk.lots.map { lot in [lot.mortonCode, lot.id] }
        XCTAssertEqual(order, order.sorted { a, b in a.lexicographicallyPrecedes(b) })
        let indices = chunk.lots.reduce(0) { sum, lot in sum + (lot.stepped ? 72 : 36) }
        XCTAssertEqual(indices, chunk.proxyIndices)
        for lot in chunk.lots {
            let cell = chunk.cells[lot.mortonCode]
            XCTAssertTrue(cell.minX <= lot.minX && cell.maxX >= lot.maxX && cell.minZ <= lot.minZ && cell.maxZ >= lot.maxZ)
            XCTAssertLessThanOrEqual(lot.heightMeters, cell.maxHeightMeters)
            XCTAssertTrue((0...512).contains(lot.minX) && (0...512).contains(lot.maxZ))
        }
        XCTAssertLessThan(chunk.proxyBytes, chunk.bodyBytes / 4, "the proxy is a small fraction of the bodies")
    }

    func testEmptySquaresBuildNothing() throws {
        let river = try scenario("riverside-holes-merge-gb6")
        let chunk = Engine.chunk(river, column: river.originColumn, row: river.originRow)
        for row in 0..<8 {
            for column in [3, 4] {
                let code = try XCTUnwrap(Engine.mortonEncode(column: column, row: row))
                XCTAssertEqual(chunk.cells[code].indexCount, 0, "the river's squares are empty")
            }
        }
    }

    // MARK: 1. The shadow pass

    func testTheShadowProxySavesIndicesInEveryScenario() {
        for scenario in Registry.scenarios {
            let shadow = Engine.run(scenario).shadow
            XCTAssertGreaterThan(shadow.baselineIndices, 0, scenario.id)
            XCTAssertLessThanOrEqual(shadow.exactIndices, shadow.drawnIndices, scenario.id)
            XCTAssertGreaterThanOrEqual(shadow.savingsPermille, 900, "\(scenario.id): against today's full meshes")
            XCTAssertTrue((600...850).contains(shadow.bodyOnlySavingsPermille), "\(scenario.id): against the bodies alone")
        }
    }

    func testASmallerShadowSquareChoosesFewerSquares() throws {
        let hover = try scenario("taipei-xinyi-hover-gb6")
        let chunk = Engine.chunk(hover, column: hover.originColumn, row: hover.originRow)
        let x = hover.originColumn * 512 + 256
        let z = hover.originRow * 512 + 256
        var last = -1
        for extent in [100, 220, 400, 700, 1_000, 1_800, 4_000] {
            let chosen = Engine.selectedCells(chunk, x: x, z: z, cover: Engine.cover(extent)).count
            XCTAssertGreaterThanOrEqual(chosen, last, "\(extent) m")
            last = chosen
        }
        let far = Engine.selectedCells(chunk, x: x + 3_000, z: z, cover: Engine.cover(220))
        XCTAssertEqual(far, [], "a square 3 km off chooses nothing")
        XCTAssertEqual(Engine.clampExtent(100), 220)
        XCTAssertEqual(Engine.clampExtent(5_000), 1_800)
    }

    func testMergedRangesStayWithinFourAndCoverEveryChosenSquare() {
        var state: UInt64 = 0x1576
        var cells: [Map3DShadowProxySubgridCell] = []
        var start = 0
        for code in 0..<64 {
            let count = code % 5 == 0 ? 0 : 36 * (1 + code % 3)
            cells.append(.init(mortonCode: code, indexStart: start, indexCount: count, minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeightMeters: 0))
            start += count
        }
        for _ in 0..<200 {
            let drawn = Engine.splitMix(state)
            state = drawn.state
            let selected = (0..<64).filter { code in (drawn.value >> UInt64(code)) & 1 == 1 }
            let merged = Engine.ranges(cells: cells, selected: selected, mode: .mergedRanges)
            let single = Engine.ranges(cells: cells, selected: selected, mode: .singleDrawRange)
            XCTAssertLessThanOrEqual(merged.ranges.count, Registry.maxMergedRanges)
            XCTAssertLessThanOrEqual(single.ranges.count, 1)
            XCTAssertEqual(merged.exactIndices, selected.reduce(0) { sum, code in sum + cells[code].indexCount })
            XCTAssertGreaterThanOrEqual(merged.drawnIndices, merged.exactIndices)
            XCTAssertGreaterThanOrEqual(single.drawnIndices, merged.drawnIndices, "one range never draws less")
            if merged.rawRuns <= Registry.maxMergedRanges {
                XCTAssertEqual(merged.drawnIndices, merged.exactIndices, "nothing merged, nothing wasted")
            }
            for code in selected where cells[code].indexCount > 0 {
                let cell = cells[code]
                XCTAssertTrue(merged.ranges.contains { range in range.start <= cell.indexStart && cell.indexStart + cell.indexCount <= range.end })
            }
            for pair in zip(merged.ranges, merged.ranges.dropFirst()) {
                XCTAssertLessThan(pair.0.end, pair.1.start, "ranges are sorted and apart")
            }
        }
    }

    func testRangesWithManyHolesAgainstOneRange() throws {
        let merged = try scenario("riverside-holes-merge-gb6")
        let single = try scenario("riverside-single-draw-range-gb6")
        let a = Engine.run(merged).shadow
        let b = Engine.run(single).shadow
        XCTAssertEqual(a.exactIndices, b.exactIndices)
        XCTAssertLessThan(a.drawnIndices, b.drawnIndices, "the river's holes are skipped")
        XCTAssertGreaterThan(a.ranges, b.ranges)
    }

    // MARK: 2. Body and detail

    func testTheRadiiOfEachDeviceAndState() {
        for budget in Registry.deviceBudgets {
            let normal = Engine.radii(budget.device, state: .normal)
            let shedding = Engine.radii(budget.device, state: .sheddingActive)
            let emergency = Engine.radii(budget.device, state: .emergencyShedding)
            XCTAssertEqual(normal.body, budget.bodyRadiusMeters)
            XCTAssertEqual(normal.detail, budget.detailRadiusMeters)
            XCTAssertTrue(emergency.body <= shedding.body && shedding.body <= normal.body)
            XCTAssertTrue(emergency.detail <= shedding.detail && shedding.detail <= normal.detail)
            XCTAssertLessThan(normal.detail, normal.body)
            XCTAssertLessThanOrEqual(normal.body, 2_000, "never past Map3DScene.detailRadius")
        }
    }

    func testDroppedDetailReplaysTheSameLots() throws {
        for scenario in Registry.scenarios {
            let chunk = Engine.chunk(scenario, column: scenario.originColumn + 1, row: scenario.originRow)
            let summary = Engine.detailSummary(of: chunk, in: scenario)
            XCTAssertEqual(Engine.replayDigest(summary, in: scenario), chunk.digest, scenario.id)
            XCTAssertEqual(chunk.summaryBytes, 64 + 8 * chunk.lots.count)
            XCTAssertLessThan(chunk.summaryBytes * 100, chunk.detailBytes, "\(scenario.id): the summary is under 1 % of the detail")
        }
        var other = try scenario("taipei-main-station-gb4-follow")
        let chunk = Engine.chunk(other, column: 20, row: 20)
        other.seed ^= 1
        XCTAssertNotEqual(Engine.chunk(other, column: 20, row: 20).digest, chunk.digest, "another seed is other detail")
    }

    // MARK: 3. The ledger

    func testTheGateAtEachDevicesLimits() {
        let mib = Registry.mebibyteBytes
        for budget in Registry.deviceBudgets {
            let device = budget.device
            let threshold = budget.thresholdMiB * mib
            let hard = budget.hardCeilingMiB * mib
            let release = (budget.thresholdMiB - 32) * mib
            XCTAssertEqual(Engine.transition(device, from: .normal, totalBytes: threshold), .normal, "at the threshold is not over")
            XCTAssertEqual(Engine.transition(device, from: .normal, totalBytes: threshold + 1), .sheddingActive)
            XCTAssertEqual(Engine.transition(device, from: .normal, totalBytes: hard + 1), .emergencyShedding)
            XCTAssertEqual(Engine.transition(device, from: .sheddingActive, totalBytes: release + 1), .sheddingActive)
            XCTAssertEqual(Engine.transition(device, from: .sheddingActive, totalBytes: release), .normal)
            XCTAssertEqual(Engine.transition(device, from: .emergencyShedding, totalBytes: hard - 32 * mib + 1), .emergencyShedding)
            XCTAssertEqual(Engine.transition(device, from: .emergencyShedding, totalBytes: hard - 32 * mib), .sheddingActive)
            XCTAssertEqual(Engine.transition(device, from: .emergencyShedding, totalBytes: release), .normal)
        }
    }

    func testTheBandStopsAHoveringSceneFromThrashing() throws {
        let hover = try scenario("threshold-hover-hysteresis-gb6")
        let banded = Engine.run(hover)
        let bare = Engine.run(hover, hysteresisMiB: 0)
        XCTAssertGreaterThan(banded.transitions, 0, "the spikes do cross the threshold")
        XCTAssertGreaterThanOrEqual(bare.transitions, banded.transitions * 3, "with no band the gate flips three times as often")
        XCTAssertLessThan(banded.loads + banded.drops, bare.loads + bare.drops, "and loads and drops less")

        // A ledger swinging 21 MiB about the threshold stays shedding.
        var state = Map3DShadowProxySubgridLedgerState.normal
        var moves = 0
        for step in 0..<100 {
            let next = Engine.transition(.gb6, from: state, totalBytes: (step % 2 == 0 ? 381 : 360) * Registry.mebibyteBytes)
            if next != state { moves += 1 }
            state = next
        }
        XCTAssertEqual(moves, 1)
    }

    func testAnEmergencyShrinksFurtherAndRecovers() throws {
        let spike = try scenario("hong-kong-kowloon-gb4-emergency")
        let run = Engine.run(spike)
        XCTAssertTrue(run.states.contains(.emergencyShedding))
        XCTAssertEqual(run.state, .normal, "back to normal once the spike is gone")
        XCTAssertLessThanOrEqual(run.finalBytes, 260 * Registry.mebibyteBytes)
    }

    // MARK: 4. Frame slices

    func testTheDropSliceStopsAtFourMilliseconds() {
        XCTAssertEqual(Engine.slice([1_500, 1_500, 1_500], budget: 4_000).taken, 2)
        XCTAssertEqual(Engine.slice([1_500, 1_500, 1_000], budget: 4_000).taken, 3, "exactly at the budget fits")
        XCTAssertEqual(Engine.slice([1_500, 3_000, 100], budget: 4_000).taken, 1, "the queue stops at the first that does not fit")
        XCTAssertEqual(Engine.slice([5_000, 100], budget: 4_000).taken, 1, "the first is always taken, so the queue moves")
        XCTAssertEqual(Engine.slice([], budget: 4_000).taken, 0)
        for scenario in Registry.scenarios {
            let run = Engine.run(scenario)
            let budget = run.states.contains(.emergencyShedding) ? Registry.emergencyDropSliceBudgetUs : Registry.dropSliceBudgetUs
            XCTAssertLessThanOrEqual(run.dropUsMax, budget, scenario.id)
            XCTAssertLessThanOrEqual(run.rebuildUsMax, Registry.rebuildSliceBudgetUs, scenario.id)
        }
    }

    func testALongRebuildGoesOnInTheNextFrame() {
        XCTAssertEqual(Engine.rebuildCost(vertices: 201_600), 8_600)
        XCTAssertEqual(Engine.rebuildFrames(vertices: [201_600, 30_000]), [6_000, 4_050])
        let frames = Engine.rebuildFrames(vertices: [400_000, 400_000, 10_000])
        XCTAssertTrue(frames.allSatisfy { spent in spent <= 6_000 })
        XCTAssertEqual(frames.reduce(0, +), [400_000, 400_000, 10_000].reduce(0) { sum, count in sum + Engine.rebuildCost(vertices: count) })
    }

    func testTheLookaheadKeepsDetailAheadOfA300KmhTrain() throws {
        XCTAssertEqual(Engine.lookaheadMeters(speedKmh: 300), 833)
        XCTAssertEqual(Engine.positionMillimetres(speedKmh: 300, frames: 1), 1_333)
        XCTAssertEqual(Engine.positionMillimetres(speedKmh: 300, frames: 3_600), 4_800_000, "no drift over a minute")
        for slug in ["thsr-300kmh-taichung-gb6", "thsr-300kmh-dense-gb4-prefetch"] {
            let train = try scenario(slug)
            let ahead = Engine.run(train)
            let blind = Engine.run(train, lookahead: false)
            XCTAssertEqual(ahead.detailMisses, 0, slug)
            XCTAssertGreaterThan(blind.detailMisses, 0, "\(slug): without the lookahead the detail comes late")
            XCTAssertEqual(ahead.sheddingFrames, 0, "\(slug): the prefetch stays under the threshold")
        }
    }

    // MARK: Verbatim

    func testEveryScenarioAndCaseMatchesVerbatim() {
        XCTAssertEqual(Engine.mismatches(), [])
        for check in Registry.cases {
            XCTAssertEqual(Engine.outcome(of: check), check.expected, check.id)
        }
    }

    func testTheDigestIsTheRegistrysTheDecisionsAndTheAudits() throws {
        let lines = Engine.lines()
        XCTAssertEqual(Engine.digest(of: lines), Registry.expectedDigest)
        let expected = Registry.scenarios.map { scenario in "\(scenario.id) \(scenario.expected)" }
            + Registry.cases.map { check in "\(check.id) \(check.expected)" }
        XCTAssertEqual(lines, expected)
        XCTAssertEqual(Engine.fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(Engine.hex(0xAB), "00000000000000ab")

        let decision = try text("docs/decisions/1576.md")
        XCTAssertTrue(decision.contains("\ndigest=\(Registry.expectedDigest)\n"))
        let audit = try text("tools/map3d-preview/map3d_shadow_proxy_64m_audit.py")
        XCTAssertTrue(audit.contains("EXPECTED_DIGEST = \"\(Registry.expectedDigest)\""))
        for constant in Registry.constants {
            XCTAssertTrue(audit.contains("\"\(constant.name)\": (\(constant.value), \"\(constant.kind.rawValue)\")"), constant.name)
        }
        for scenario in Registry.scenarios {
            XCTAssertTrue(audit.contains("\"\(scenario.slug)\""), scenario.slug)
        }
    }

    func testThePythonAuditComputesTheSameDigest() throws {
        #if os(macOS) || os(Linux)
        let python = "/usr/bin/python3"
        let script = Self.root.appendingPathComponent("tools/map3d-preview/map3d_shadow_proxy_64m_audit.py").path
        guard FileManager.default.isExecutableFile(atPath: python), FileManager.default.fileExists(atPath: script) else {
            throw XCTSkip("no python3 or no audit here")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", "-B", script, "--check"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, output)
        XCTAssertTrue(output.contains("digest=\(Engine.digest(of: Engine.lines()))"), output)
        #else
        throw XCTSkip("no processes here")
        #endif
    }

    func testTheDecisionWritesTheSameLines() throws {
        let decision = try text("docs/decisions/1576.md")
        XCTAssertTrue(decision.hasPrefix("### 1576. Map3D 64 m Morton 建築陰影代理子格、body/detail 雙段分離與 GPU 記憶體帳本／時間切片卸載合約（MAP3D-SHADOW-PROXY-64M-BUDGET-SPEC）\n"))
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

    // MARK: Values

    func testTheTablesRoundTripAndRunTheSameTwice() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let scenarios = try encoder.encode(Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([Map3DShadowProxySubgridScenario].self, from: scenarios), Registry.scenarios)
        let cases = try encoder.encode(Registry.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DShadowProxySubgridCase].self, from: cases), Registry.cases)
        let first = try scenario("thsr-300kmh-taichung-gb6")
        XCTAssertEqual(Engine.run(first), Engine.run(first))
        let sendable: any Sendable = Registry.scenarios
        XCTAssertNotNil(sendable)
    }
}
