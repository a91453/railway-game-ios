@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1991: the crossover beside a real depot's one turnout at a
/// station's throat (``RealLineDepotLayout/ThroatCrossover``), and what it
/// changes on the lines laid with one.
@MainActor
final class RealLineDepotThroatCrossoverTests: XCTestCase {
    private static let metre = RealLineAcquisition.metre

    // MARK: - Where it goes

    /// On the side the lead opens to, an edge past the turnout, from the
    /// lead's own track there to the other one further on: whichever way
    /// the lead runs and whichever track it leaves.
    func testItLiesPastTheTurnoutOnTheSideTheLeadOpensTo() throws {
        let j = 5_000 * Self.metre, ramp = 100 * Self.metre, gap = RealLineDepotLayout.gap
        for way in [1.0, -1] {
            for onFirst in [true, false] {
                let crossover = try XCTUnwrap(RealLineDepotLayout.throatCrossover(
                    at: j, way: way, onFirst: onFirst, ramp: ramp, isDouble: { _ in true }, isClear: { _ in true }
                ))
                let label = "way \(way), on the first track \(onFirst)"
                XCTAssertEqual(crossover.near, j - way * gap, label)
                XCTAssertEqual(crossover.far, j - way * (gap + ramp), label)
                XCTAssertEqual(crossover.high - crossover.low, ramp, label)
                // Its reach meets the turnout and goes no further that way.
                XCTAssertEqual(way > 0 ? crossover.reach.upperBound : crossover.reach.lowerBound, j, label)
                // The end by the turnout is on the lead's track, the other
                // end on the other one.
                let lowOnFirst = crossover.fromFirst
                XCTAssertEqual(crossover.near == crossover.low ? lowOnFirst : !lowOnFirst, onFirst, label)
            }
        }
    }

    /// Only on double track, and only where nothing else stands.
    func testItIsLeftOutWhereItFindsNoRoom() {
        let j = 5_000 * Self.metre, ramp = 100 * Self.metre
        func crossover(double: ClosedRange<Double>, busy: [ClosedRange<Double>]) -> RealLineDepotLayout.ThroatCrossover? {
            RealLineDepotLayout.throatCrossover(
                at: j, way: 1, onFirst: false, ramp: ramp,
                isDouble: { double.contains($0.lowerBound) && double.contains($0.upperBound) },
                isClear: { reach in !busy.contains { $0.overlaps(reach) } }
            )
        }
        let line = 0...(10_000 * Self.metre)
        XCTAssertNotNil(crossover(double: line, busy: []))
        // The second track's ramp ends 100 m short of the turnout, as at Hualien.
        XCTAssertNil(crossover(double: (j - 100 * Self.metre)...line.upperBound, busy: []))
        // A station's loop there.
        XCTAssertNil(crossover(double: line, busy: [(j - 400 * Self.metre)...(j - 150 * Self.metre)]))
        // One past its reach leaves it be.
        XCTAssertNotNil(crossover(double: line, busy: [(j - 400 * Self.metre)...(j - 161 * Self.metre)]))
    }

    // MARK: - On the lines

    /// Every depot with its one turnout at a station's throat, by its name
    /// in ``RealDepotOSMAlignmentTests/sites``, and whether it has a
    /// crossover beside it: Yilan's and Su'aoxin's stand on the open double
    /// track; the others' turnouts stand between a station's loops and the
    /// second track's ramp, or have a second lead laid, and find no room.
    private static let depots: [(name: String, hasOne: Bool)] = [
        ("yilanDepot", true), ("yilanSuaoxin", true), ("hualien", false), ("taitung", false), ("shisizhang", false), ("thsrZuoying", false),
    ]

    func testEveryDepotWithAThroatTurnoutIsLookedAt() {
        XCTAssertEqual(
            RealLineDepotSite.onRealTracks.filter(\.throatTurnout).map(\.chinese).sorted(),
            Self.depots.compactMap { RealDepotOSMAlignmentTests.sites[$0.name]?.site.chinese }.sorted()
        )
    }

    func testYilanAndSuaoxinHaveOne() throws {
        try Self.depots.filter(\.hasOne).forEach { try look(at: $0.name, hasOne: true) }
    }

    func testHualienAndTaitungAreLaidWithoutOne() throws {
        try ["hualien", "taitung"].forEach { try look(at: $0, hasOne: false) }
    }

    func testShisizhangAndZuoyingAreLaidWithoutOne() throws {
        try ["shisizhang", "thsrZuoying"].forEach { try look(at: $0, hasOne: false) }
    }

    /// Lays the line of the depot `name` with it on its real tracks: one
    /// crossover beside its turnout, or none. Where it has one, its end by
    /// the turnout is on the track the lead leaves, 30 m from there, and its
    /// other end on the other track 100 m further on, away from the lead.
    private func look(at name: String, hasOne: Bool) throws {
        let entry = try XCTUnwrap(RealDepotOSMAlignmentTests.sites[name]), session = try entry.game()
        session.depotsOnRealTracks = true
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == entry.lines[0] }, name)
        let offer = session.realLineOffer(for: real)
        let pieces = try XCTUnwrap(offer.acquisition, offer.problem ?? name).pieces
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let junction = frame.worldPosition(latitude: entry.site.junction.latitude, longitude: entry.site.junction.longitude)
        let turnout = WorldVector(x: junction.x, y: junction.y)
        func away(_ node: WorldCoordinate) -> Double { (WorldVector(node.plan) - turnout).length / Self.metre }
        // One edge from one track of the line's to another, near by.
        let crossovers = pieces.filter { $0.start != nil && $0.end != nil && $0.nodes.count == 2 && $0.nodes.allSatisfy { away($0) < 200 } }
        XCTAssertEqual(crossovers.count, hasOne ? 1 : 0, name)
        guard hasOne, let crossover = crossovers.first, let start = crossover.start, let end = crossover.end else { return }
        // The lead: the piece that leaves the line at the turnout and ends
        // in the yard.
        let lead = try XCTUnwrap(pieces.first { $0.start != nil && $0.end == nil && away($0.nodes[0]) < 10 }, name)
        let leaves = try XCTUnwrap(lead.start)
        let byTurnout = away(crossover.nodes[0]) < away(crossover.nodes[1])
        let (near, far) = byTurnout ? (start, end) : (end, start)
        XCTAssertEqual(near.piece, leaves.piece, "\(name): its near end is on the lead's track")
        XCTAssertNotEqual(far.piece, leaves.piece, "\(name): its far end is on the other one")
        let distances = crossover.nodes.map(away).sorted()
        XCTAssertEqual(distances[0], 30, accuracy: 6, name)
        XCTAssertEqual(distances[1], 130, accuracy: 6, name)
        // On the other side of the turnout from the yard.
        let farEnd = WorldVector(crossover.nodes[byTurnout ? 1 : 0].plan) - turnout, ahead = WorldVector(lead.nodes[1].plan) - turnout
        XCTAssertLessThan(farEnd.dot(ahead), 0, "\(name): away from the lead")
    }
}
