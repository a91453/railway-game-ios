import GameCore
import XCTest

/// Decision 1139 (ROUTE-BLOCK-REASON): why no train of a line drives a leg
/// decision 1050 found broken (``GameWorld/lineBlocks(_:pattern:)``), one
/// world for each reason the route search can fail for.
final class LineBlockReasonTests: XCTestCase {
    // A straight line along row 1 (`TestLine`), its nodes at columns 0 to
    // `tiles - 1`, and stations beside some columns.
    private let main = LineID(rawValue: 1)

    private func makeWorld(tiles: Int = 9, stations: [(String, Int)]) throws -> (GameWorld, TestLine, [StationID]) {
        let track = TestLine(tiles: tiles)
        var world = try GameWorld(
            bounds: WorldBounds(width: Int64(max(tiles + 1, 12)) * TestLine.tile, height: 8 * TestLine.tile),
            economy: GameEconomy(balance: 2_000_000, costs: testCosts), clock: GameClock(speed: .paused)
        )
        try track.build(in: &world)
        let ids = try stations.map { name, x in try track.buildStation(named: name, beside: x, at: 0, in: &world) }
        return (world, track, ids)
    }

    private func node(at x: Int64, _ y: Int64, in world: inout GameWorld) throws -> TrackNodeID {
        try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
    }

    func testALineThatRunsHasNoBlocks() throws {
        var (world, _, ids) = try makeWorld(stations: [("A", 1), ("B", 3), ("C", 5)])
        try world.createLine(named: "Main", stops: ids)
        XCTAssertEqual(world.lineBlocks(main), [])
        XCTAssertNil(world.lineBlocks(LineID(rawValue: 9)))
    }

    func testAStationWithNoPlatformIsSaid() throws {
        var (world, track, ids) = try makeWorld(stations: [("A", 1), ("B", 3), ("C", 5), ("D", 7)])
        try world.removeTrackPlatform(ids[3], on: track.edge(7), from: TestLine.tile / 2)
        try world.removeTrackPlatform(ids[3], on: track.edge(8), from: 0)
        try world.createLine(named: "Main", stops: [ids[0], ids[1], ids[3], ids[2]])
        XCTAssertEqual(world.lineBlocks(main), [
            LineBlock(leg: .init(from: 1, to: 2), reason: .noPlatform(ids[3])),
            LineBlock(leg: .init(from: 2, to: 3), reason: .noPlatform(ids[3])),
        ])
    }

    func testTrackThatDoesNotJoinIsSaid() throws {
        var (world, track, ids) = try makeWorld(stations: [("A", 1), ("B", 3), ("C", 5), ("D", 7)])
        try world.removeTrackPlatform(ids[1], on: track.edge(4), from: 0)
        try world.removeTrackEdge(track.edge(4))
        try world.createLine(named: "Main", stops: ids)
        XCTAssertEqual(world.lineBlocks(main), [LineBlock(leg: .init(from: 1, to: 2), reason: .notJoined)])
    }

    func testClosedTrackIsSaidWithTheEdge() throws {
        var (world, track, ids) = try makeWorld(stations: [("A", 1), ("B", 3), ("C", 7)])
        try world.closeTrack(track.edge(5))
        try world.createLine(named: "Main", stops: ids)
        XCTAssertEqual(world.lineBlocks(main), [LineBlock(leg: .init(from: 1, to: 2), reason: .closedTrack(track.edge(5)))])
        // Open again, the line runs.
        try world.openTrack(track.edge(5))
        XCTAssertEqual(world.lineBlocks(main), [])
    }

    func testADepotInTheWayIsSaid() throws {
        var (world, _, ids) = try makeWorld(tiles: 11, stations: [("A", 1), ("B", 3), ("Yard", 5), ("C", 7)])
        try world.setStationDepot(ids[2], to: true)
        try world.createLine(named: "Main", stops: [ids[0], ids[1], ids[3]])
        XCTAssertEqual(world.lineBlocks(main), [LineBlock(leg: .init(from: 1, to: 2), reason: .throughDepot(ids[2]))])
    }

    func testAPlatformThatDoesNotLeadOnIsSaid() throws {
        // A and B on row 1, which ends at column 4; B has a second platform
        // on a track of its own along row 2, which runs on to C at column 7
        // and never meets row 1 (decision 1050's 保安).
        var (world, _, ids) = try makeWorld(tiles: 5, stations: [("A", 1), ("B", 3)])
        let y = TestLine.centre(0, 2).y
        let west = try node(at: TestLine.centre(2, 2).x, y, in: &world)
        let east = try node(at: TestLine.centre(8, 2).x, y, in: &world)
        let mid = try node(at: TestLine.centre(4, 2).x, y, in: &world)
        let platform = try world.buildTrackEdge(from: west, to: mid)
        let onward = try world.buildTrackEdge(from: mid, to: east)
        try world.addTrackPlatform(ids[1], on: platform, from: TestLine.tile / 2, to: TestLine.tile * 3 / 2)
        let c = try world.buildStation(named: "C", at: TestLine.centre(7, 3)).id
        try world.addTrackPlatform(c, on: onward, from: TestLine.tile * 2, to: TestLine.tile * 3)
        try world.createLine(named: "Main", stops: [ids[0], ids[1], c])
        XCTAssertEqual(world.lineBlocks(main), [LineBlock(leg: .init(from: 1, to: 2), reason: .platformDoesNotLeadOn)])
    }

    func testTurningBackWithoutTrafficControlIsSaid() throws {
        // A, C and B in that order along the line: past B to C, then back.
        var (world, _, ids) = try makeWorld(stations: [("A", 1), ("B", 3), ("C", 5)])
        try world.createLine(named: "Main", stops: [ids[0], ids[2], ids[1]])
        XCTAssertFalse(world.isTrafficControlEnabled)
        XCTAssertEqual(world.lineBlocks(main), [LineBlock(leg: .init(from: 1, to: 2), reason: .turnsRoundWithoutTrafficControl)])
        // Under traffic control a train turns back at C.
        try world.setTrafficControl(true)
        XCTAssertEqual(world.lineBlocks(main), [])
    }

    func testAJunctionFacingTheOtherWayIsSaid() throws {
        // A branch leaves row 1 at column 5 back towards the west, curving
        // down to row 3: a train from B, going east, cannot take it there.
        var (world, track, ids) = try makeWorld(stations: [("A", 1), ("B", 3)])
        let far = try node(at: TestLine.centre(1, 3).x, TestLine.centre(0, 3).y, in: &world)
        let branch = try world.buildTrackEdge(
            from: track.node(5), to: far, curve: .cubic(TestLine.centre(3, 1), TestLine.centre(1, 2))
        )
        let c = try world.buildStation(named: "C", at: TestLine.centre(2, 4)).id
        let length = try XCTUnwrap(world.network.edge(branch)).length
        try world.addTrackPlatform(c, on: branch, from: length - TestLine.tile, to: length)
        try world.createLine(named: "Main", stops: [ids[0], ids[1], c])
        XCTAssertEqual(world.lineBlocks(main), [LineBlock(leg: .init(from: 1, to: 2), reason: .facesTheOtherWay)])
    }
}
