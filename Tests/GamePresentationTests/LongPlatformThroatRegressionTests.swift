@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1861 (LONG-PLATFORM-THROATS): platforms a real train long
/// (decision 1781) hold the whole train, and the ends of the lines listed in
/// ``RealBranchLine/keepsEndsShort(blockSections:)`` stand no deeper than before: a day's
/// timetable went red when a train held an end's turnouts for longer.
@MainActor
final class LongPlatformThroatRegressionTests: XCTestCase {
    private let metre = RealLineAcquisition.metre

    /// The first end's loops reach a platform, its margin and their ramp,
    /// and never further than they did.
    func testAFirstEndReachesNoFurtherThanItsPlatformsNeed() {
        let usual = RealLineLayout.metro
        for length in [66.0, 117, 156] {
            let cut = usual.shortened(toHold: length / 2 * metre)
            XCTAssertEqual(cut.loopReach / metre, length / 2 + 16 + 50, accuracy: 0.001, "\(length) m")
            XCTAssertEqual(cut.loopRamp, usual.loopRamp)
            XCTAssertEqual(cut.endLevels, usual.endLevels)
            XCTAssertGreaterThanOrEqual(cut.loopReach - cut.loopRamp, length / 2 * metre, "the platform lies on the straight")
        }
        XCTAssertEqual(usual.shortened(toHold: 200 * metre).loopReach, usual.loopReach)
    }

    /// The last end's platforms grow back along the line, their far end
    /// where it was, and only where the loops' straight holds them.
    func testALastEndGrowsTowardsTheLine() {
        let usual = RealLineLayout.metro
        for (now, before) in [(66.0, 64.0), (117, 112), (156, 144)] {
            let shift = usual.lastEndShift(half: now / 2 * metre, before: before / 2 * metre)
            XCTAssertEqual(shift / metre, (before - now) / 2, accuracy: 0.001, "\(now) m")
        }
        XCTAssertEqual(usual.lastEndShift(half: 56 * metre, before: 56 * metre), 0, "as long as it was")
        XCTAssertEqual(usual.lastEndShift(half: 95 * metre, before: 80 * metre), 0, "past the straight")
    }

    /// The trunk lines' loops: straight past the platform's margin on every
    /// one, their first two ramps no shorter than before decision 1781.
    func testTrunkLoopsStayStraightBesideTheirPlatforms() throws {
        let session = try YilanLineSaleTests.game()
        let trunk = session.buyableRealLines.filter(\.isTRATrunkLine)
        XCTAssertGreaterThanOrEqual(trunk.count, 5)
        for line in trunk {
            XCTAssertGreaterThanOrEqual(line.trunkLoopLead, 15 * metre, line.id)
            XCTAssertLessThanOrEqual(line.trunkLoopLead, WorldPath.tangentReach, line.id)
            let half = 160 * metre
            let layout = line.stationLayout.holding(half: half + RealWorldDemo.platformMargin + line.trunkLoopLead).ends(of: line, at: "")
            for level in 1...2 {
                XCTAssertGreaterThanOrEqual(layout.ramp(level: level), Double(level) * layout.loopRamp, "\(line.id) level \(level)")
                XCTAssertGreaterThanOrEqual(
                    layout.reach(level: level) - layout.ramp(level: level), half + RealWorldDemo.platformMargin + 15 * metre,
                    "\(line.id) level \(level)"
                )
            }
        }
    }

    /// The lines listed, and those listed only where the world has block
    /// sections.
    func testWhichLinesKeepTheirEndsShort() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, rules: .realistic)
        func kept(_ blockSections: Bool) -> Set<String> {
            Set(session.buyableRealLines.filter { $0.keepsEndsShort(blockSections: blockSections) }.map(\.id))
        }
        XCTAssertEqual(kept(false), ["hanshin:HS", "hanshin:HSN", "kintetsu:A"])
        XCTAssertEqual(kept(true), ["hanshin:HS", "hanshin:HSN", "kintetsu:A", "jrwest:R", "jrwest:S", "jrwest:HRK"])
    }

    func testTheKaohsiungRedLinesEnds() throws {
        try checkEnds(of: "krtc:KR") { try RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true) }
    }

    func testTheHanshinMainLinesEnds() throws {
        try checkEnds(of: "hanshin:HS") { try KansaiRailwaysTests.kansai(rules: .realistic) }
    }

    /// Bought with real car lengths and without (as every line was laid
    /// before decision 1781).
    private func checkEnds(of id: String, game: () throws -> GameSession) throws {
        let real = try ends(of: id, realCarLengths: true, in: game()), before = try ends(of: id, realCarLengths: false, in: game())
        // Every platform holds its real train.
        XCTAssertGreaterThanOrEqual(real.shortest, real.train, "\(id): a train overhangs its platform")
        XCTAssertGreaterThan(real.shortest, before.shortest, "\(id): the platforms are a real train long")
        // The last end's trains stop no further in than they did.
        XCTAssertLessThanOrEqual(real.stop, before.stop + 0.5, "\(id): a train stops deeper in its last end")
        // Neither end's turnouts stand further out.
        XCTAssertLessThanOrEqual(real.firstThroat, before.firstThroat + 0.5, "\(id): the first end's turnouts")
        XCTAssertLessThanOrEqual(real.lastThroat, before.lastThroat + 0.5, "\(id): the last end's turnouts")
    }

    /// In metres: the shortest platform of the line, its train, how far
    /// from the station before it the last end's platforms run, and how far
    /// out from each end its farthest turnout stands.
    private func ends(of id: String, realCarLengths: Bool, in session: GameSession) throws -> (
        shortest: Double, train: Double, stop: Double, firstThroat: Double, lastThroat: Double
    ) {
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            world.setRealCarLengths(realCarLengths)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem, offer.problem ?? "")
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) })
        let names = try XCTUnwrap(session.railways?.metroRuns[id]).stops
        let stops = try names.map { name in try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == name }, name) }
        func plan(_ point: WorldCoordinate) -> WorldVector { WorldVector(x: Double(point.x), y: Double(point.y)) }
        func at(_ index: Int) throws -> WorldVector { WorldVector(try XCTUnwrap(world.station(id: stops[index])).location) }
        func throat(_ index: Int) throws -> Double {
            let centre = try at(index)
            return world.network.nodes.filter { $0.ends.count >= 3 }.map { (plan($0.position) - centre).length / metre }.filter { $0 < 260 }.max() ?? 0
        }
        let lengths = stops.flatMap { world.network.platforms(of: $0) }.map { Double($0.end - $0.start) / metre }
        let neighbour = try at(stops.count - 2)
        let far = world.railwaySnapshot().platforms.filter { $0.platform.station == stops.last }.flatMap(\.points)
            .map { (plan($0) - neighbour).length / metre }
        let result = (
            shortest: try XCTUnwrap(lengths.min()), train: Double(Int64(real.cars) * Train.carPitch(of: real.trainType, real: realCarLengths)) / metre,
            stop: try XCTUnwrap(far.max()), firstThroat: try throat(0), lastThroat: try throat(stops.count - 1)
        )
        print("\(id) real \(realCarLengths): \(result)")
        return result
    }
}
