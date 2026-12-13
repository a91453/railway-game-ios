import Foundation
@testable import GameCore
import XCTest

/// HK-LATE-RUNS: the way to a line's chosen platform keeps left (decision
/// 202) when that takes fewer crossovers than the shortest way.
///
/// The network, worked by hand: double track west to east. The north
/// track runs from node 1 to node 7 (e1, e2, e3, e4, e5, e6, e7); between
/// nodes 3 and 4 it bows north by an S-curve 2,500 units up (e3), a
/// straight (e4) and an S-curve back down (e5), every joint along the
/// straight. The south track runs from node 9 to node 12 (e8, e9, e10). A
/// crossover leaves the north track at node 2 for the south track at node
/// 10 going east (e11), and one comes back up from node 11 to node 8 (e12). The way over the two crossovers
/// and the south track is 533 units (8 m) shorter than the north track's
/// bow, so the shortest way east runs on the south track, against the
/// trains coming west on it, as the South Island Line's northbound trains
/// did between Wong Chuk Hang and Ocean Park. West's platform is on e1,
/// East's on e7.
final class PreferredPlatformKeepLeftTests: XCTestCase {
    static let straight = [2, 3, 4, 5, 6, 7].map { TrackTraversal(edge: .edge($0), direction: .forward) }
    static let overTheCrossovers = [11, 9, 12, 7].map { TrackTraversal(edge: .edge($0), direction: .forward) }

    static func world(keepLeft: Bool) throws -> (world: GameWorld, line: LineID, preference: LineRoutePreference) {
        var world = try GameWorld(bounds: WorldBounds(width: 40_960, height: 20_480), economy: fixtureEconomy(balance: 1_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)), clock: GameClock(speed: .normal))
        let north: Int64 = 12_288, south: Int64 = 14_336, bow: Int64 = north - 2_500
        for (x, y): (Int64, Int64) in [(1_024, north), (9_216, north), (13_312, north), (26_624, north), (17_408, bow), (22_528, bow), (38_912, north), (30_720, north),
                                       (1_024, south), (13_312, south), (26_624, south), (38_912, south)] {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        // Nodes: 1 West end, 2 the turnout down, 3 and 4 the bow's ends, 5 and
        // 6 its top, 7 East end, 8 the turnout up; 9 to 12 the south track.
        try world.buildTrackEdge(from: .node(1), to: .node(2)) // e1
        try world.buildTrackEdge(from: .node(2), to: .node(3)) // e2
        try world.buildTrackEdge(from: .node(3), to: .node(5), curve: .cubic(PlanPoint(x: 15_360, y: north), PlanPoint(x: 15_360, y: bow))) // e3
        try world.buildTrackEdge(from: .node(5), to: .node(6)) // e4
        try world.buildTrackEdge(from: .node(6), to: .node(4), curve: .cubic(PlanPoint(x: 24_576, y: bow), PlanPoint(x: 24_576, y: north))) // e5
        try world.buildTrackEdge(from: .node(4), to: .node(8)) // e6
        try world.buildTrackEdge(from: .node(8), to: .node(7)) // e7
        try world.buildTrackEdge(from: .node(9), to: .node(10)) // e8
        try world.buildTrackEdge(from: .node(10), to: .node(11)) // e9
        try world.buildTrackEdge(from: .node(11), to: .node(12)) // e10
        try world.buildTrackEdge(from: .node(2), to: .node(10), curve: .cubic(PlanPoint(x: 11_264, y: north), PlanPoint(x: 11_264, y: south))) // e11
        try world.buildTrackEdge(from: .node(11), to: .node(8), curve: .cubic(PlanPoint(x: 28_672, y: south), PlanPoint(x: 28_672, y: north))) // e12
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 16_384)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 36_864, y: 16_384)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(east, on: .edge(7), from: 2_048, to: 4_096)
        world.setKeepLeft(keepLeft)
        let line = try world.createLine(named: "Main", stops: [west, east]).id
        let platform = try XCTUnwrap(world.trackPlatforms(of: east).first)
        let preference = LineRoutePreference(from: 0, to: 1, platform: platform)
        try world.setLineRoutePreferences(line, to: [preference])
        return (world, line, preference)
    }

    static let fromWest = TrainPosition.onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 3_072)

    func testTheNetworkIsAsWorkedByHand() throws {
        let (world, _, _) = try Self.world(keepLeft: true)
        let bowed = try [2, 3, 4, 5, 6].map { try XCTUnwrap(world.network.edge(.edge($0))).length }.reduce(0, +)
        let over = try [11, 9, 12].map { try XCTUnwrap(world.network.edge(.edge($0))).length }.reduce(0, +)
        XCTAssertGreaterThan(bowed, over, "the north track is the longer way")
        XCTAssertLessThan(bowed - over, GameWorld.keepLeftMargin, "but within the margin keeping left allows")
    }

    /// Only the two crossovers count as crossovers: the tracks' own edges
    /// at the turnouts lie alone on their side of a node at one end.
    func testCrossoversCountsTheEdgesBetweenTheTwoTracks() throws {
        let (world, _, _) = try Self.world(keepLeft: true)
        XCTAssertEqual(world.crossovers(on: TrainPath(traversals: Self.straight, end: nil, distance: 0)), 0)
        XCTAssertEqual(world.crossovers(on: TrainPath(traversals: Self.overTheCrossovers, end: nil, distance: 0)), 2)
    }

    /// Keeping left, the way to the chosen platform stays on the north
    /// track; with the rule off it is the shortest, over the crossovers,
    /// as before.
    func testTheWayToTheChosenPlatformKeepsToItsTrack() throws {
        for keepLeft in [true, false] {
            let (world, _, preference) = try Self.world(keepLeft: keepLeft)
            let path = try XCTUnwrap(world.preferredPath(from: Self.fromWest, preference: preference, length: 0))
            XCTAssertEqual(path.traversals, keepLeft ? Self.straight : Self.overTheCrossovers, "keepLeft \(keepLeft)")
        }
    }

    // MARK: - Decision 1322: one crossover either way

    /// Decision 1322: the same two tracks and the same bow, but the train
    /// starts on the south track (West's platform is on e8, where a train
    /// from the east arrives and turns back) and East's platform is on the
    /// north track. It must cross once either way: at its own end (e11,
    /// from node 10 up to node 2) and along the north track, or along the
    /// south track against the trains coming west and over at the far end
    /// (e12), which is the shorter way by less than the margin. As the
    /// Sanyo Shinkansen's trains out of Hakata did for the 56 km to Kokura.
    static let crossingAtOnce = [11, 2, 3, 4, 5, 6, 7].map { TrackTraversal(edge: .edge($0), direction: .forward) }
    static let crossingAtTheFarEnd = [9, 10, 12, 7].map { TrackTraversal(edge: .edge($0), direction: .forward) }

    static func turningBackWorld(keepLeft: Bool) throws -> (world: GameWorld, preference: LineRoutePreference) {
        var world = try GameWorld(bounds: WorldBounds(width: 40_960, height: 20_480), economy: fixtureEconomy(balance: 1_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)), clock: GameClock(speed: .normal))
        let north: Int64 = 12_288, south: Int64 = 14_336, bow: Int64 = north - 2_500
        for (x, y): (Int64, Int64) in [(1_024, north), (9_216, north), (13_312, north), (26_624, north), (17_408, bow), (22_528, bow), (38_912, north), (30_720, north),
                                       (1_024, south), (5_120, south), (13_312, south), (26_624, south), (38_912, south)] {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        // Nodes: 1 to 8 the north track as above; 9 West end of the south
        // track, 10 the turnout up at West, 11, 12 the turnout up at East,
        // 13 its East end.
        try world.buildTrackEdge(from: .node(1), to: .node(2)) // e1
        try world.buildTrackEdge(from: .node(2), to: .node(3)) // e2
        try world.buildTrackEdge(from: .node(3), to: .node(5), curve: .cubic(PlanPoint(x: 15_360, y: north), PlanPoint(x: 15_360, y: bow))) // e3
        try world.buildTrackEdge(from: .node(5), to: .node(6)) // e4
        try world.buildTrackEdge(from: .node(6), to: .node(4), curve: .cubic(PlanPoint(x: 24_576, y: bow), PlanPoint(x: 24_576, y: north))) // e5
        try world.buildTrackEdge(from: .node(4), to: .node(8)) // e6
        try world.buildTrackEdge(from: .node(8), to: .node(7)) // e7
        try world.buildTrackEdge(from: .node(9), to: .node(10)) // e8
        try world.buildTrackEdge(from: .node(10), to: .node(11)) // e9
        try world.buildTrackEdge(from: .node(11), to: .node(12)) // e10
        try world.buildTrackEdge(from: .node(10), to: .node(2), curve: .cubic(PlanPoint(x: 7_168, y: south), PlanPoint(x: 7_168, y: north))) // e11
        try world.buildTrackEdge(from: .node(12), to: .node(8), curve: .cubic(PlanPoint(x: 28_672, y: south), PlanPoint(x: 28_672, y: north))) // e12
        try world.buildTrackEdge(from: .node(12), to: .node(13)) // e13
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 16_384)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 36_864, y: 10_240)).id
        try world.addTrackPlatform(west, on: .edge(8), from: 1_024, to: 3_072)
        try world.addTrackPlatform(east, on: .edge(7), from: 2_048, to: 4_096)
        world.setKeepLeft(keepLeft)
        let line = try world.createLine(named: "Main", stops: [west, east]).id
        let platform = try XCTUnwrap(world.trackPlatforms(of: east).first)
        let preference = LineRoutePreference(from: 0, to: 1, platform: platform)
        try world.setLineRoutePreferences(line, to: [preference])
        return (world, preference)
    }

    static let fromWestOnTheSouthTrack = TrainPosition.onEdge(TrackTraversal(edge: .edge(8), direction: .forward), offset: 3_072)

    func testTheTurningBackNetworkIsAsWorkedByHand() throws {
        let (world, _) = try Self.turningBackWorld(keepLeft: true)
        let atOnce = try [11, 2, 3, 4, 5, 6].map { try XCTUnwrap(world.network.edge(.edge($0))).length }.reduce(0, +)
        let atTheFarEnd = try [9, 10, 12].map { try XCTUnwrap(world.network.edge(.edge($0))).length }.reduce(0, +)
        XCTAssertGreaterThan(atOnce, atTheFarEnd, "crossing at once is the longer way")
        XCTAssertLessThan(atOnce - atTheFarEnd, GameWorld.keepLeftMargin, "but within the margin keeping left allows")
        // One crossover either way: the tie the rule decides.
        XCTAssertEqual(world.crossovers(on: TrainPath(traversals: Self.crossingAtOnce, end: nil, distance: 0)), 1)
        XCTAssertEqual(world.crossovers(on: TrainPath(traversals: Self.crossingAtTheFarEnd, end: nil, distance: 0)), 1)
    }

    /// Keeping left, a train that must cross once either way crosses at
    /// its own end and runs on its own track; with the rule off its way is
    /// the shortest, along the other track, as before.
    func testATrainThatMustCrossOnceCrossesAtItsOwnEnd() throws {
        for keepLeft in [true, false] {
            let (world, preference) = try Self.turningBackWorld(keepLeft: keepLeft)
            let path = try XCTUnwrap(world.preferredPath(from: Self.fromWestOnTheSouthTrack, preference: preference, length: 0))
            XCTAssertEqual(path.traversals, keepLeft ? Self.crossingAtOnce : Self.crossingAtTheFarEnd, "keepLeft \(keepLeft)")
        }
    }

    // MARK: - Decision 1394: accumulated switch penalties

    /// Eastbound, staying on the straight south track costs 17 margins
    /// (850 m): the split and 16 left-hand sidings. The north track bows
    /// 384 m out and back in two S-curves spanning 128 m each. Even their
    /// chords add more than 500 m. Only the last south edge has another
    /// edge alongside at both ends. A stub can make the first north edge
    /// a crossover too. Both paths share the approach to East.
    private static func detourWorld(northCrossover: Bool, extraApproach: Int64 = 0) throws
        -> (world: GameWorld, preference: LineRoutePreference, shortest: TrainPath, kept: TrainPath) {
        let m = WorldCoordinate.unitsPerMetre
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_700 * m + extraApproach, height: 600 * m),
            economy: fixtureEconomy(balance: 1_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .normal)
        )
        func node(_ x: Int64, _ y: Int64) throws -> TrackNodeID {
            try world.buildTrackNode(at: WorldCoordinate(x: x * m, y: y * m))
        }
        let west = try node(0, 512), split = try node(128, 512), merge = try node(1_536, 512)
        let northWest = try node(256, 128), northEast = try node(1_408, 128)
        try world.buildTrackEdge(from: west, to: split) // e1, fromWest starts 48 m along it
        let north = try world.buildTrackEdge(from: split, to: northWest, curve: .cubic(
            PlanPoint(x: 192 * m, y: 512 * m), PlanPoint(x: 192 * m, y: 128 * m)))
        try world.buildTrackEdge(from: northWest, to: northEast)
        try world.buildTrackEdge(from: northEast, to: merge, curve: .cubic(
            PlanPoint(x: 1_472 * m, y: 128 * m), PlanPoint(x: 1_472 * m, y: 512 * m)))
        if northCrossover {
            let stub = try node(192, 128)
            try world.buildTrackEdge(from: stub, to: northWest)
        }
        var south = split
        for i in 0..<16 {
            let x = 320 + Int64(i) * 64
            let turnout = try node(x, 512), siding = try node(x + 32, 510)
            try world.buildTrackEdge(from: south, to: turnout)
            try world.buildTrackEdge(from: turnout, to: siding)
            south = turnout
        }
        try world.buildTrackEdge(from: south, to: merge)
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 1_664 * m + extraApproach, y: 512 * m))
        let approach = try world.buildTrackEdge(from: merge, to: end)
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 1_584 * m + extraApproach, y: 544 * m)).id
        try world.addTrackPlatform(east, on: approach, from: extraApproach + 16 * m, to: extraApproach + 48 * m)
        world.setKeepLeft(true)
        let platform = try XCTUnwrap(world.trackPlatforms(of: east).first)
        let preference = LineRoutePreference(from: 0, to: 1, platform: platform)
        let eligible = Set(world.berths(of: east, length: 0))
        var memo = GameWorld.PathMemo()
        let shortest = try XCTUnwrap(world.path(from: fromWest, toStation: east, length: 0, eligible: eligible, keepingLeft: false, memo: &memo))
        let kept = try XCTUnwrap(world.path(from: fromWest, toStation: east, length: 0, eligible: eligible, keepingLeft: true, memo: &memo))
        XCTAssertEqual(shortest.distance, 1_536 * m + extraApproach)
        XCTAssertNotEqual(kept.traversals, shortest.traversals)
        XCTAssertEqual(kept.traversals.first?.edge, north)
        XCTAssertGreaterThan(kept.distance - shortest.distance, 500 * m)
        XCTAssertEqual(world.crossovers(on: shortest), 1)
        XCTAssertEqual(world.crossovers(on: kept), northCrossover ? 1 : 0)
        return (world, preference, shortest, kept)
    }

    func testEqualCrossoversRejectALongDetour() throws {
        let (world, preference, shortest, kept) = try Self.detourWorld(northCrossover: true)
        XCTAssertGreaterThan(kept.distance - shortest.distance, shortest.distance / 50)
        XCTAssertEqual(world.preferredPath(from: Self.fromWest, preference: preference, length: 0), shortest)
    }

    func testFewerCrossoversStillWinBeyondTheTieLimit() throws {
        let (world, preference, shortest, kept) = try Self.detourWorld(northCrossover: false)
        XCTAssertLessThan(world.crossovers(on: kept), world.crossovers(on: shortest))
        XCTAssertEqual(world.preferredPath(from: Self.fromWest, preference: preference, length: 0), kept)
    }

    func testEqualCrossoversAllowExactlyTwoPercentOnALongLeg() throws {
        let (_, _, short, detour) = try Self.detourWorld(northCrossover: true)
        // Extend only the shared approach until the detour is exactly 2%.
        let extra = (detour.distance - short.distance) * 50 - short.distance
        for adjustment: Int64 in [0, -1] {
            let (world, preference, shortest, kept) = try Self.detourWorld(northCrossover: true, extraApproach: extra + adjustment)
            XCTAssertEqual(world.preferredPath(from: Self.fromWest, preference: preference, length: 0), adjustment == 0 ? kept : shortest)
        }
    }
}
