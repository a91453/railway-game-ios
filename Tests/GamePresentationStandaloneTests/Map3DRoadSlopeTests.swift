import XCTest
@testable import GamePresentation

/// Decision 2255: roads' heights held to a grade.
final class Map3DRoadSlopeTests: XCTestCase {
    typealias Slope = Map3DRoadSlope

    /// A straight road east from `x`, a node every 2 m, each `height` high there, `grade` its steepest.
    private func road(_ slope: inout Slope, x: Double = 0, z: Double = 0, length: Double, rank: Int = 1, grade: Float = 0.1,
                      cut: Float = 4.5, fill: Float = 2.6, _ height: (Double) -> Float) -> Range<Int> {
        let first = slope.nodes.count
        for s in stride(from: 0, through: length, by: 2) {
            let h = height(s)
            slope.nodes.append(.init(x: x + s, z: z, height: h, low: h - cut, high: h + fill, rank: rank))
            if s > 0 { slope.links.append(.init(from: slope.nodes.count - 2, to: slope.nodes.count - 1, climb: grade * 2, length: 2)) }
        }
        return first..<slope.nodes.count
    }

    private func steepest(_ heights: some Collection<Float>) -> Float {
        zip(heights, heights.dropFirst()).map { abs($0 - $1) / 2 }.max() ?? 0
    }

    func testAGentleRoadKeepsItsHeights() {
        var slope = Slope()
        let all = road(&slope, length: 600) { Float(30 + 3 * sin($0 / 60)) }
        XCTAssertEqual(slope.levelled(), all.map { slope.nodes[$0].height })
    }

    func testAShortSteepBankIsCutAndFilledToTheGrade() {
        // 4 m up over 16 m (25 %), level on both sides.
        for start in stride(from: 100.0, through: 300, by: 20) {
            var slope = Slope()
            let all = road(&slope, length: 500) { Float(min(max(($0 - start) / 16, 0), 1) * 4) }
            let heights = slope.levelled()
            XCTAssertLessThanOrEqual(steepest(heights), 0.12, "a bank at \(start) m")
            XCTAssertEqual(heights[0], 0, accuracy: 0.01, "far from it, as it was")
            XCTAssertEqual(heights[all.upperBound - 1], 4, accuracy: 0.01, "far from it, as it was")
            for index in all {
                XCTAssertGreaterThanOrEqual(heights[index], slope.nodes[index].low - 0.01)
                XCTAssertLessThanOrEqual(heights[index], slope.nodes[index].high + 0.01)
            }
        }
    }

    func testAHillTooSteepToCutIsNoSteeperThanItWas() {
        // 25 % for 300 m: 75 m up, more than cutting and filling take.
        var slope = Slope()
        _ = road(&slope, length: 700) { Float(min(max(($0 - 200) / 300, 0), 1) * 75) }
        let heights = slope.levelled()
        XCTAssertLessThanOrEqual(steepest(heights), 0.255)
        for (height, node) in zip(heights, slope.nodes) { XCTAssertEqual(height, node.height, accuracy: 4.6) }
    }

    /// A hill steeper than cutting and filling can ease keeps its ground: cutting all of it
    /// would sink the road and leave it as steep.
    func testALongSteadyHillKeepsItsGround() {
        var slope = Slope()
        let all = road(&slope, length: 1000, grade: 0.09) { Float($0 / 4) }
        let heights = slope.levelled()
        for index in all where (300.0...700).contains(slope.nodes[index].x) {
            XCTAssertEqual(heights[index], slope.nodes[index].height, accuracy: 0.05, "at \(slope.nodes[index].x) m")
        }
    }

    /// A ridge moves the road no further off than cutting and filling reach.
    func testARidgeLeavesThePlainAlone() {
        var slope = Slope()
        // 20 m up and down again in 64 m each way, at 500 m.
        let all = road(&slope, length: 1000, grade: 0.05) { Float(20 * max(0, 1 - abs($0 - 500) / 64)) }
        let heights = slope.levelled()
        for index in all where abs(slope.nodes[index].x - 500) > 64 + 60 { XCTAssertEqual(heights[index], 0, accuracy: 0.005, "at \(slope.nodes[index].x) m") }
        XCTAssertLessThan(heights[250], 20 - 0.2, "the ridge is cut")
    }

    /// A road cut in two at a tile's edge: both ends at one height, and each half's as the whole
    /// road's, on a hill far steeper than its grade.
    func testTwoPiecesOfARoadMeetWithoutAStep() {
        func hill(_ x: Double) -> Float { Float(x / 4 + 2 * sin(x / 13)) }
        var whole = Slope(), split = Slope()
        _ = road(&whole, length: 800, grade: 0.08) { hill($0) }
        let west = road(&split, length: 400, grade: 0.08) { hill($0) }
        let east = road(&split, x: 400, length: 400, grade: 0.08) { hill($0 + 400) }
        split.links.append(.init(from: west.upperBound - 1, to: east.lowerBound, climb: 0, length: 0))
        let one = whole.levelled(), two = split.levelled()
        XCTAssertEqual(two[west.upperBound - 1], two[east.lowerBound], accuracy: 0.001, "no step where they meet")
        for index in one.indices {
            XCTAssertEqual(two[index < west.upperBound ? index : index + 1], one[index], accuracy: 0.005, "at \(index * 2) m")
        }
    }

    func testAHeldHeightStaysAndASideRoadFollowsTheRoadItMeets() {
        var slope = Slope()
        // A main road over a 3 m bump, and a lane that leaves it on the bump.
        let main = road(&slope, length: 400, rank: 9, grade: 0.06) { Float(3 * max(0, 1 - abs($0 - 200) / 20)) }
        let lane = road(&slope, x: 200, z: 0, length: 200, rank: 1) { _ in 3 }
        slope.meetings.append(.init(node: lane.lowerBound, first: main.lowerBound + 100, second: main.lowerBound + 101, share: 0))
        slope.nodes[lane.upperBound - 1].low = 3
        slope.nodes[lane.upperBound - 1].high = 3
        let heights = slope.levelled()
        XCTAssertLessThan(heights[main.lowerBound + 100], 2.5, "the bump is cut")
        XCTAssertEqual(heights[lane.lowerBound], heights[main.lowerBound + 100], accuracy: 0.001, "the lane meets the road")
        XCTAssertEqual(heights[lane.upperBound - 1], 3, "held")
        XCTAssertLessThanOrEqual(steepest(heights[lane]), 0.12)
        XCTAssertLessThanOrEqual(steepest(heights[main]), 0.08)
    }

    /// A chunk built apart sees only the roads round it.
    func testAPartOfTheRoadsGivesTheSameHeights() {
        func hills(_ x: Double) -> Float { Float(9 * sin(x / 37) + 5 * sin(x / 11)) }
        var whole = Slope(), part = Slope()
        _ = road(&whole, length: 1200) { hills($0) }
        _ = road(&part, x: 400, length: 500) { hills($0 + 400) }
        let all = whole.levelled(), some = part.levelled()
        for index in 0..<some.count where part.nodes[index].x >= 400 + Slope.block + Slope.blockMargin && part.nodes[index].x <= 900 - Slope.block - Slope.blockMargin {
            XCTAssertEqual(some[index], all[index + 200], "at \(part.nodes[index].x) m")
        }
    }

    func testALonePeakAndPitAreLevelledAndASlopeIsNot() {
        let along = (0...100).map { Double($0) * 2 }
        let slope = along.map { Float($0 * 0.3) }
        XCTAssertEqual(Slope.withoutSpikes(slope, along: along), slope, "a steady slope, however steep")
        var spiked = [Float](repeating: 10, count: along.count)
        spiked[40] = 13; spiked[41] = 13; spiked[70] = 7
        let level = Slope.withoutSpikes(spiked, along: along)
        XCTAssertLessThanOrEqual(level.max()!, 10 + Slope.spikeKept + 0.001)
        XCTAssertGreaterThanOrEqual(level.min()!, 10 - Slope.spikeKept - 0.001)
        var hill = [Float](repeating: 10, count: along.count)
        for index in 30...50 { hill[index] = 14 }
        XCTAssertEqual(Slope.withoutSpikes(hill, along: along), hill, "a rise 40 m long is a hill")
    }

    /// Decision 2435: each height looked at once gives, to the bit, what looking all round
    /// each height gives.
    func testSpikesAreTheSameAsLookedForAllRoundEachHeight() {
        func opened(_ levels: [Float], _ along: [Double]) -> [Float] {
            var out = [Float](repeating: -.infinity, count: levels.count)
            for start in levels.indices {
                for step in [1, -1] {
                    var end = start, lowest = levels[start]
                    while levels.indices.contains(end + step), abs(along[end + step] - along[start]) <= Slope.spikeWidth {
                        end += step
                        lowest = min(lowest, levels[end])
                    }
                    for index in min(start, end)...max(start, end) { out[index] = max(out[index], lowest) }
                }
            }
            return out
        }
        func allRound(_ levels: [Float], _ along: [Double]) -> [Float] {
            let flat = zip(levels, opened(levels, along)).map { min($0, $1 + Slope.spikeKept) }
            return zip(flat, opened(flat.map { -$0 }, along)).map { max($0, -$1 - Slope.spikeKept) }
        }
        XCTAssertEqual(Slope.withoutSpikes([], along: []), [])
        XCTAssertEqual(Slope.withoutSpikes([7], along: [3]), [7])
        var seed: UInt64 = 2435
        func next() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 33) / Double(1 << 31)
        }
        var changed = 0
        for road in 0..<300 {
            // Samples 0 (two pieces' shared end) to 32 m apart, some just at the width; heights
            // often equal, 0 and under it.
            var along: [Double] = [], levels: [Float] = [], at = -40.0
            for _ in 0..<(1 + Int(next() * 60)) {
                along.append(at)
                at += [0, 2, 5, 10, 20, next() * 8, next() * 32][Int(next() * 7)]
                levels.append(road % 2 == 0 ? Float(Int(next() * 5) - 2) : Float(next() * 6 - 3))
            }
            let level = Slope.withoutSpikes(levels, along: along)
            XCTAssertEqual(level.map(\.bitPattern), allRound(levels, along).map(\.bitPattern), "road \(road)")
            if level != levels { changed += 1 }
        }
        XCTAssertGreaterThan(changed, 200, "roads with spikes")
    }
}
