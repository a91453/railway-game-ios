import GameCore
import XCTest

/// Decision 1050 (a player's report of 2026-11-29: a line grown to 23 stops
/// vanished from the map): what of a line can be driven when one leg
/// cannot, and which leg that is.
final class LineDrivenPartsTests: XCTestCase {
    // A straight line, a station beside every other tile (`TestLine`):
    //
    //       A(1)    B(3)    C(5)    D(7)
    //   o - a - o - b - o - c - o - d - o
    //
    // and, in some tests, the edge into column 4 taken out (with B's
    // platform on it), so A and B are cut off from C and D.
    private let track = TestLine(tiles: 9)
    private let main = LineID(rawValue: 1)

    private func makeWorld(cut: Bool) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 9_216, height: 2_048), economy: GameEconomy(balance: 2_000_000, costs: testCosts),
            clock: GameClock(speed: .paused)
        )
        try track.build(in: &world)
        for (name, x) in [("A", 1), ("B", 3), ("C", 5), ("D", 7)] {
            try track.buildStation(named: name, beside: x, at: 0, in: &world)
        }
        if cut {
            try world.removeTrackPlatform(StationID(rawValue: 2), on: track.edge(4), from: 0)
            try world.removeTrackEdge(track.edge(4))
        }
        try world.createLine(named: "Main", stops: (1...4).map { StationID(rawValue: $0) })
        return world
    }

    func testALineThatCanBeDrivenIsOneJourneyAndNoBrokenLeg() throws {
        let world = try makeWorld(cut: false)
        let parts = try XCTUnwrap(world.lineDrivenParts(main))
        XCTAssertEqual(parts.journeys, [try XCTUnwrap(world.lineJourney(main))])
        XCTAssertEqual(parts.broken, [])
        XCTAssertNil(world.lineDrivenParts(LineID(rawValue: 9)))
    }

    func testTheLegsEitherSideOfACutAreDrivenAndTheCutIsBroken() throws {
        let world = try makeWorld(cut: true)
        XCTAssertNil(world.lineJourney(main))
        let parts = try XCTUnwrap(world.lineDrivenParts(main))
        XCTAssertEqual(parts.broken, [LineDrivenParts.Leg(from: 1, to: 2)])
        // A–B and C–D, each a round trip of its own.
        XCTAssertEqual(parts.journeys.count, 2)
        XCTAssertEqual(parts.journeys.map { $0.legs.map(\.from) }, [[0, 1], [2, 3]])
        XCTAssertEqual(parts.journeys.map { $0.legs.map(\.to) }, [[1, 0], [3, 2]])
        XCTAssertEqual(parts.journeys.map(\.isRing), [false, false])
        // Each as a line calling only there drives it.
        var alone = world
        let ab = try alone.createLine(named: "AB", stops: [StationID(rawValue: 1), StationID(rawValue: 2)]).id
        XCTAssertEqual(parts.journeys[0], alone.lineJourney(ab))
    }

    func testAStationWithNoWayInIsSkipped() throws {
        var world = try makeWorld(cut: false)
        // D's platforms gone: no leg reaches it, nor leaves it.
        try world.removeTrackPlatform(StationID(rawValue: 4), on: track.edge(7), from: TestLine.tile / 2)
        try world.removeTrackPlatform(StationID(rawValue: 4), on: track.edge(8), from: 0)
        try world.setLineStops(main, to: [1, 2, 4, 3].map { StationID(rawValue: $0) })
        XCTAssertNil(world.lineJourney(main))
        let parts = try XCTUnwrap(world.lineDrivenParts(main))
        XCTAssertEqual(parts.broken, [LineDrivenParts.Leg(from: 1, to: 2), LineDrivenParts.Leg(from: 2, to: 3)])
        XCTAssertEqual(parts.journeys.map { $0.legs.map(\.from) }, [[0, 1]])
    }
}
