import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1824 (REAL-DEPOT-WAVE-E2-AND-R13):
/// - the 8 m crossing clearance read with a tolerance, at the threshold and
///   just under it (`RealLineDepotLayout.Traced.isClear`);
/// - a depot's second real lead checked where the depot is laid
///   (`RealLineDepotTrace.with(secondLead:)`, `validateSecondaryLead`).
@MainActor
final class RealDepotWaveE2Tests: XCTestCase {
    private typealias Traced = RealLineDepotLayout.Traced
    private typealias Level = RealLineDepotTrace.Level
    private let metre = RealLineAcquisition.metre
    private let path = WorldPath([WorldVector(x: 0, y: 0), WorldVector(x: 2_000 * RealLineAcquisition.metre, y: 0)])

    // MARK: - R-13: the crossing clearance

    /// How the lead at `level` crosses a line `main` metres high over
    /// ground `ground` metres high.
    private func sign(_ level: Level, main: Double, ground: Double) -> Int {
        Traced.crossingSign(
            at: WorldVector(x: 700 * metre, y: -5 * metre), level: level, along: path,
            lineHeight: { [metre] _ in main * metre }, ground: { [metre] _ in ground * metre }
        )
    }

    func testCrossingClearanceHoldsExactlyAtEightMetres() {
        XCTAssertEqual(Traced.crossingClearance, 8 * metre)
        XCTAssertTrue(Traced.isClear(Traced.crossingClearance))
        XCTAssertEqual(sign(.surface, main: 8, ground: 0), -1, "under a viaduct exactly 8 m up")
        XCTAssertEqual(sign(.elevated, main: 0, ground: 0), 1, "a bridge 8 m over the ground, the line on it")
        XCTAssertEqual(sign(.tunnel, main: -2, ground: 0), -1, "a tunnel 10 m down, the line 2 m down")
    }

    /// A bridge over a line on the ground stands exactly the clearance over
    /// it, and `(ground + 8 m) - ground` comes out a last digit short of 8 m
    /// for many a ground height: the depot was refused there and laid
    /// where the ground is 0.
    func testCrossingClearanceHoldsWhereTheLastDigitFallsShort() {
        var short = 0
        for tenths in 1...600 {
            let ground = Double(tenths) / 10
            let apart = (ground * metre + Traced.overGround) - ground * metre
            if apart < Traced.crossingClearance { short += 1 }
            XCTAssertEqual(sign(.elevated, main: ground, ground: ground), 1, "ground at \(ground) m, \(apart) units apart")
        }
        XCTAssertGreaterThan(short, 0, "some ground heights put the bare comparison a last digit under 8 m")
        XCTAssertEqual(sign(.surface, main: (8.0).nextDown, ground: 0), -1)
    }

    /// The tolerance is a centimetre of reading, not room to cross in: 2 cm
    /// short of the clearance is refused on every kind of crossing.
    func testCrossingClearanceRefusesSlightlyBelowEightMetres() {
        XCTAssertLessThan(Traced.crossingTolerance, Traced.crossingMargin, "the track laid still clears the line by more than the tolerance")
        XCTAssertFalse(Traced.isClear(Traced.crossingClearance - 2 * Traced.crossingTolerance))
        XCTAssertEqual(sign(.surface, main: 7.98, ground: 0), 0)
        XCTAssertEqual(sign(.elevated, main: 0.02, ground: 0), 0)
        XCTAssertEqual(sign(.tunnel, main: -2.02, ground: 0), 0)
        XCTAssertEqual(sign(.surface, main: 0, ground: 0), 0)
        XCTAssertEqual(sign(.elevated, main: 10, ground: 0), 0)
    }

    private static let site = RealLineDepotSite(
        line: "test:E2", english: "Wave E2 Test Depot", chinese: "第二批測試機廠",
        junction: (0, 0), yard: ((0, 0), (0, 0)), sidings: 1, beyond: nil, compact: true
    )

    /// A line on the ground `ground` metres high, and a lead that climbs
    /// beside it, crosses over it on a bridge and runs on to a siding.
    private func layFlyOver(ground: Double, lineOver: Double = 0) -> (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)? {
        let real = [(200.0, 5.0), (400, 15), (900, 15), (950, 0), (1_000, -15), (1_100, -50), (1_350, -50)]
            .map { WorldVector(x: $0.0 * metre, y: $0.1 * metre) }
        let levels: [Level] = [.surface, .surface, .elevated, .elevated, .elevated, .elevated, .elevated]
        let trace = RealLineDepotTrace(
            root: 1, nodes: levels.map { .init(0, 0, $0) }, berths: [.init(way: 100, nodes: Array(real.indices))]
        )
        let main = (ground + lineOver) * metre
        return RealLineDepotLayout.lay(
            Self.site, traced: trace, real: real, along: path, at: 200 * metre,
            from: (RealLineAcquisition.NodeAt(piece: 0, node: 1), real[0], Int64(main), WorldVector(x: 1, y: 0)),
            lineHeight: { _ in main }, grade: 0.03, first: 2, length: Int64(80 * metre),
            ground: { [metre] _ in ground * metre }, in: .english
        )
    }

    /// The same depot is laid at every ground height, and its bridge keeps
    /// the whole 8 m over the line; with the line half a metre over the
    /// ground the bridge stands 7.5 m over it and it is refused.
    func testFlyOverIsLaidAlikeAtEveryGroundHeight() throws {
        // 0.2 m is a height whose bare difference falls short of 8 m.
        XCTAssertLessThan((0.2 * metre + Traced.overGround) - 0.2 * metre, Traced.crossingClearance)
        for ground in [0.0, 0.2, 3.7, 27.0] {
            let laid = try XCTUnwrap(layFlyOver(ground: ground), "ground at \(ground) m")
            let over = laid.pieces[0].nodes.filter { node in
                let x = Double(node.x), y = Double(node.y)
                return x > 300 * metre && y > -4 * metre && y < 9 * metre
            }
            XCTAssertFalse(over.isEmpty, "the bridge has a node over the line")
            for node in over {
                XCTAssertGreaterThanOrEqual(Double(node.z), ground * metre + Traced.crossingClearance - 1, "ground at \(ground) m")
            }
        }
        XCTAssertNil(layFlyOver(ground: 0.2, lineOver: 0.5))
    }

    // MARK: - The second lead where a depot is laid

    private func layWithSecondLead(_ second: [(x: Double, y: Double)]?, level: Level = .surface, main: Double = 0) -> [RealLineAcquisition.Piece]? {
        let first = [(200.0, 0.0), (350, 12), (500, 30), (600, 60), (850, 60)]
        var trace = RealLineDepotTrace(
            root: 1, nodes: first.map { _ in .init(0, 0, main > 0 ? .elevated : .surface) }, berths: [.init(way: 100, nodes: Array(first.indices))]
        )
        if let second {
            trace = trace.with(secondLead: .init(root: 2, nodes: second.map { _ in .init(0, 0, level) }, joinsWay: 100))
        }
        let real = (first + (second ?? []).map { ($0.x, $0.y) }).map { WorldVector(x: $0.0 * metre, y: $0.1 * metre) }
        XCTAssertEqual(trace.nodes.count, real.count)
        return RealLineDepotLayout.lay(
            Self.site, traced: trace, real: real, along: path, at: 200 * metre,
            from: (RealLineAcquisition.NodeAt(piece: 0, node: 1), real[0], Int64(main * metre), WorldVector(x: 1, y: 0)),
            lineHeight: { [metre] _ in main * metre }, grade: 0.03, first: 2, length: Int64(80 * metre),
            ground: { _ in 0 }, in: .english
        )?.pieces
    }

    func testSecondLeadIsCheckedWhereTheDepotIsLaid() throws {
        let alone = try XCTUnwrap(layWithSecondLead(nil))
        // The far lead, off the same side and back down the line to the yard.
        let clear = try XCTUnwrap(layWithSecondLead([(1_500, 0), (1_350, 12), (1_200, 30), (1_000, 60), (850, 60)]))
        XCTAssertEqual(clear.map(\.nodes), alone.map(\.nodes), "a second lead that stands clear leaves the depot as it was")

        // It leaves on the yard's side, and crosses the line on the way back.
        let across = [(1_500.0, 0.0), (1_350, 20), (1_200, 40), (1_000, 40), (900, -10), (850, -40)].map { (x: $0.0, y: $0.1) }
        XCTAssertNil(layWithSecondLead(across), "a second lead across the line at its height refuses the depot")
        XCTAssertNotNil(layWithSecondLead(across, main: 10), "the same one on the ground under a viaduct 10 m up is laid")
        XCTAssertNil(layWithSecondLead(across, level: .elevated, main: 10), "and on a viaduct of the line's height refused")
    }

    /// The nodes of a second lead stand past every berth's, and no berth
    /// runs over them: the callers put them on the map with the rest.
    func testSecondLeadsNodesStandPastEveryBerths() throws {
        let named: [String: (site: RealLineDepotSite, root: Int64)] = [
            "klrt": (.klrtOnRealTracks, 2_331_624_455), "shisizhang": (.shisizhangOnRealTracks, 4_911_598_147),
            "luzhu": (.luzhuOnRealTracks, 4_450_092_188),
            "hineno": (.hinenoOnRealTracks, 1_521_904_519),
        ]
        XCTAssertEqual(
            Set(RealLineDepotSite.onRealTracks.filter { $0.traced?.secondLead != nil }.map(\.english)),
            Set(named.values.map(\.site.english))
        )
        for (name, entry) in named {
            let trace = try XCTUnwrap(entry.site.traced, name), lead = try XCTUnwrap(trace.secondLead, name)
            XCTAssertEqual(lead.root, entry.root, name)
            XCTAssertNotEqual(lead.root, trace.root, name)
            XCTAssertEqual(trace.secondLeadNodes.count, lead.nodes.count, name)
            XCTAssertEqual(trace.secondLeadNodes.upperBound, trace.nodes.count, name)
            XCTAssertLessThan(try XCTUnwrap(trace.berths.flatMap(\.nodes).max()), trace.secondLeadNodes.lowerBound, name)
            // It reaches the track a train from the first lead runs over.
            let last = try XCTUnwrap(lead.nodes.last)
            let away = trace.berths.map { berth in
                TaitungLineSaleTests.metres((last.latitude, last.longitude), from: berth.nodes.map { (trace.nodes[$0].latitude, trace.nodes[$0].longitude) })
            }.min()
            XCTAssertLessThanOrEqual(try XCTUnwrap(away), 1, "\(name)'s second lead joins the depot's tracks")
        }
    }

    /// Bought on its real map, a depot with a second lead is laid on its real
    /// tracks (a lead that did not stand clear would refuse them), and the
    /// second lead starts on the line.
    private func assertSecondLeadLaid(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let bought = try RealDepotOSMAlignmentTests.bought(name, file: file, line: line)
        let trace = try XCTUnwrap(bought.site.traced, file: file, line: line)
        let lead = try XCTUnwrap(trace.secondLead, file: file, line: line)
        XCTAssertEqual(bought.world.network.platforms(of: bought.depot).count, trace.berths.count, "\(name) stands on its real tracks", file: file, line: line)
        let root = try XCTUnwrap(lead.nodes.first, file: file, line: line)
        let at = WorldVector(bought.frame.worldPosition(latitude: root.latitude, longitude: root.longitude))
        let away = bought.world.network.edges.compactMap { bought.world.network.geometry(of: $0.id)?.points.map { WorldVector($0.plan) } }
            .flatMap { zip($0, $0.dropFirst()).map { at.distance(toSegment: $0, $1) } }.min() ?? .infinity
        XCTAssertLessThanOrEqual(away / Double(WorldCoordinate.unitsPerMetre), RealDepotOSMAlignmentTests.nearest, "\(name)'s second lead leaves the line", file: file, line: line)
    }

    func testKlrtIsLaidWithItsSecondLeadClear() throws { try assertSecondLeadLaid("klrt") }
    func testShisizhangIsLaidWithItsSecondLeadClear() throws { try assertSecondLeadLaid("shisizhang") }
    func testLuzhuIsLaidWithItsSecondLeadClear() throws { try assertSecondLeadLaid("luzhu") }
    func testHinenoIsLaidWithItsSecondLeadClear() throws { try assertSecondLeadLaid("hineno") }
}
