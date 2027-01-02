@testable import GameCore
import XCTest

/// Decision 527: with traffic control off, an empty run of a line with
/// real runs keeps off track its line takes only the other way. On the
/// Sanying line (the author's 97.1 save) empty runs out of the depot
/// crossed onto the track the line's trains take towards Dingpu, met them
/// head on, and with decision 228's spacing each waited for the other for
/// good: twelve trains stood two days and nine stations filled up.
///
/// The double track of ``KeepLeftTests``, keeping left off: the line Main
/// from West to East takes the north track east (the shortest way) and,
/// by its chosen route, the south track west, so the north track is the
/// eastbound one and the south the westbound one.
final class LineDirectionEmptyRunTests: XCTestCase {
    private static let northWest = [6, 4, 2, 1].map { TrackTraversal(edge: .edge($0), direction: .backward) }
    private static let southWest = [7, 5, 3, 1].map { TrackTraversal(edge: .edge($0), direction: .backward) }

    /// The world, traffic control `trafficControl`, Main with a run each
    /// way and its westbound route by the south track, and a train of
    /// Main's at East's berth facing west.
    private func makeWorld(trafficControl: Bool = false) throws -> (world: GameWorld, train: TrainID, west: StationID, east: StationID) {
        var (world, west, east) = try KeepLeftTests.world(keepLeft: false)
        try world.setTrafficControl(trafficControl)
        let line = try world.createLine(named: "Main", stops: [west, east]).id
        let times = [LineRunTime(arrival: 21_600, departure: 21_600), LineRunTime(arrival: 22_200, departure: 22_200)]
        try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: times), LineRun(from: 1, to: 0, times: times)])
        let platform = try XCTUnwrap(world.trackPlatforms(of: west).first)
        try world.setLineRoutePreferences(line, to: [
            LineRoutePreference(from: 1, to: 0, tracks: [TrackTraversal(edge: .edge(8), direction: .backward)] + Self.southWest, platform: platform),
        ])
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: KeepLeftTests.fromEast)
        try world.assignTrain(train, to: line)
        return (world, train, west, east)
    }

    /// The edges the train takes leaving East for West, as an empty run
    /// when `empty`.
    private func leavingEast(_ world: GameWorld, _ id: TrainID, west: StationID, east: StationID, empty: Bool) throws -> [Int] {
        var train = try XCTUnwrap(world.trains.first { $0.id == id })
        train.timetable = [
            ScheduledStop(station: east, arrival: GameTime(seconds: 21_600), departure: GameTime(seconds: 21_600)),
            ScheduledStop(station: west, arrival: GameTime(seconds: 22_200), departure: GameTime(seconds: 22_200)),
        ]
        train.isDeadheading = empty
        train.execution = .waitingAtStop(0, cycle: 0)
        let left = try XCTUnwrap(world.leaving(train, stop: 0, cycle: 0).train)
        return left.movement.remainingEdges.compactMap(\.networkNumber)
    }

    func testTheNorthTrackIsTheEastboundOne() throws {
        let (world, train, _, _) = try makeWorld()
        let line = try XCTUnwrap(world.lines.first)
        let length = try XCTUnwrap(world.trains.first { $0.id == train }).length
        let against = world.oneWayAgainst(line, length: length)
        XCTAssertTrue(Self.northWest.dropLast().allSatisfy(against.contains), "westward along the north track goes against the line")
        XCTAssertTrue(Self.southWest.allSatisfy { !against.contains($0) }, "westward along the south track goes with it")
    }

    /// The shortest way west is the north track; an empty run takes the
    /// south track, the line's westbound one.
    func testAnEmptyRunKeepsToTheLinesWestboundTrack() throws {
        let (world, train, west, east) = try makeWorld()
        XCTAssertEqual(try leavingEast(world, train, west: west, east: east, empty: true).filter { $0 != 8 }, Self.southWest.map { $0.edge.networkNumber! })
    }

    /// A train in service takes its way as before (the line's chosen
    /// routes and decision 228's platforms decide that), and so does an
    /// empty run under traffic control, whose movement authority keeps
    /// trains apart and undoes a deadlock.
    func testOnlyEmptyRunsWithoutTrafficControl() throws {
        let off = try makeWorld()
        XCTAssertEqual(try leavingEast(off.world, off.train, west: off.west, east: off.east, empty: false).filter { $0 != 8 }, Self.northWest.map { $0.edge.networkNumber! })
        let on = try makeWorld(trafficControl: true)
        XCTAssertEqual(try leavingEast(on.world, on.train, west: on.west, east: on.east, empty: true).filter { $0 != 8 }, Self.northWest.map { $0.edge.networkNumber! })
    }

    /// Decision 2576: when a single-lead depot joins the opposing track a
    /// short stub before a crossover, no path avoids `against` altogether.
    /// `lineDirectionPath` falls back to penalising wrong-way traversals so
    /// the empty run crosses onto the right track at the first crossover
    /// instead of running wrong-way all the way to the station.
    func testSingleLeadDepotExitCrossesOverAtFirstCrossover() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 57_344, height: 16_384),
            economy: fixtureEconomy(balance: 1_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .normal)
        )
        // Single-track ends at West and East joining a double-track main line
        // (north = eastbound, south = westbound, as in KeepLeftTests).
        let w0 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 5_120))
        let w1 = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: 5_120))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 13_312, y: 4_096))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 28_672, y: 4_096))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 32_768, y: 4_096))
        let n4 = try world.buildTrackNode(at: WorldCoordinate(x: 40_960, y: 4_096))
        let s1 = try world.buildTrackNode(at: WorldCoordinate(x: 13_312, y: 6_144))
        let s2 = try world.buildTrackNode(at: WorldCoordinate(x: 24_576, y: 6_144))
        let s3 = try world.buildTrackNode(at: WorldCoordinate(x: 40_960, y: 6_144))
        let e0 = try world.buildTrackNode(at: WorldCoordinate(x: 45_056, y: 5_120))
        let e1 = try world.buildTrackNode(at: WorldCoordinate(x: 53_248, y: 5_120))
        // Single-lead depot siding joining n3 facing west (coming from the east).
        let d0 = try world.buildTrackNode(at: WorldCoordinate(x: 36_864, y: 2_048))
        let d1 = try world.buildTrackNode(at: WorldCoordinate(x: 45_056, y: 2_048))

        let eWest = try world.buildTrackEdge(from: w0, to: w1)
        let eWN = try world.buildTrackEdge(from: w1, to: n1, curve: .cubic(PlanPoint(x: 11_264, y: 5_120), PlanPoint(x: 11_264, y: 4_096)))
        let eWS = try world.buildTrackEdge(from: w1, to: s1, curve: .cubic(PlanPoint(x: 11_264, y: 5_120), PlanPoint(x: 11_264, y: 6_144)))
        let eN1 = try world.buildTrackEdge(from: n1, to: n2)
        let eNStub = try world.buildTrackEdge(from: n2, to: n3)
        let eN2 = try world.buildTrackEdge(from: n3, to: n4)
        let eS1 = try world.buildTrackEdge(from: s1, to: s2)
        let eS2 = try world.buildTrackEdge(from: s2, to: s3)
        let eNE = try world.buildTrackEdge(from: n4, to: e0, curve: .cubic(PlanPoint(x: 43_008, y: 4_096), PlanPoint(x: 43_008, y: 5_120)))
        let eSE = try world.buildTrackEdge(from: s3, to: e0, curve: .cubic(PlanPoint(x: 43_008, y: 6_144), PlanPoint(x: 43_008, y: 5_120)))
        let eEast = try world.buildTrackEdge(from: e0, to: e1)
        // Crossover from north track at n2 westward onto south track at s2.
        let eCross = try world.buildTrackEdge(
            from: n2, to: s2,
            curve: .cubic(PlanPoint(x: 26_624, y: 4_096), PlanPoint(x: 26_624, y: 6_144))
        )
        // Depot lead curving from d0 into n3 facing west, plus depot siding d0-d1.
        _ = try world.buildTrackEdge(
            from: n3, to: d0,
            curve: .cubic(PlanPoint(x: 34_816, y: 4_096), PlanPoint(x: 34_816, y: 2_048))
        )
        let eDepot = try world.buildTrackEdge(from: d0, to: d1)

        let west = try world.buildStation(named: "West", at: PlanPoint(x: 5_120, y: 8_192)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 49_152, y: 8_192)).id
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 40_960, y: 512)).id
        try world.setStationDepot(depot, to: true)
        for (station, edge, from, to): (StationID, TrackEdgeID, Int64, Int64) in [
            (west, eWest, 1_024, 7_168), (east, eEast, 1_024, 7_168), (depot, eDepot, 1_024, 7_168),
        ] {
            try world.addTrackPlatform(station, on: edge, from: from, to: to)
        }
        world.setKeepLeft(false)
        try world.setTrafficControl(false)

        let line = try world.createLine(named: "Main", stops: [west, east]).id
        let times = [LineRunTime(arrival: 21_600, departure: 21_600), LineRunTime(arrival: 22_200, departure: 22_200)]
        try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: times), LineRun(from: 1, to: 0, times: times)])
        let eastPlat = try XCTUnwrap(world.trackPlatforms(of: east).first)
        let westPlat = try XCTUnwrap(world.trackPlatforms(of: west).first)
        try world.setLineRoutePreferences(line, to: [
            LineRoutePreference(
                from: 0, to: 1,
                tracks: [eWest, eWN, eN1, eNStub, eN2, eNE, eEast].map { TrackTraversal(edge: $0, direction: .forward) },
                platform: eastPlat
            ),
            LineRoutePreference(
                from: 1, to: 0,
                tracks: [eEast, eSE, eS2, eS1, eWS, eWest].map { TrackTraversal(edge: $0, direction: .backward) },
                platform: westPlat
            ),
        ])

        let train = try world.purchaseTrain(named: "T").id
        let start = TrainPosition.onEdge(TrackTraversal(edge: eDepot, direction: .backward), offset: 7_168)
        try world.placeTrain(train, at: start)
        try world.assignTrain(train, to: line)

        var placed = try XCTUnwrap(world.train(id: train))
        placed.isDeadheading = true
        var memo = GameWorld.PathMemo()
        let against = try XCTUnwrap(world.lineAgainst(for: placed, memo: &memo))
        XCTAssertTrue(against.contains(TrackTraversal(edge: eNStub, direction: .backward)), "unavoidable stub is wrong-way")
        XCTAssertTrue(against.contains(TrackTraversal(edge: eN1, direction: .backward)), "long north track is wrong-way")

        // The plain shortest path stays straight along the wrong-way north track.
        let plain = try XCTUnwrap(world.path(from: start, toStation: west, length: placed.length))
        XCTAssertTrue(plain.traversals.contains(TrackTraversal(edge: eN1, direction: .backward)))
        // Strict forbidden has no solution because the stub eNStub is unavoidable.
        XCTAssertNil(world.path(from: start, toStation: west, length: placed.length, avoiding: Set<TrackResource>(), forbidden: against))
        // Decision 2576 fallback crosses over at eCross onto the westbound south track.
        let rerouted = try XCTUnwrap(world.lineDirectionPath(plain, from: start, toStation: west, for: placed, against: against))
        XCTAssertTrue(rerouted.traversals.contains(TrackTraversal(edge: eCross, direction: .forward)))
        XCTAssertTrue(rerouted.traversals.contains(TrackTraversal(edge: eS1, direction: .backward)))
        XCTAssertFalse(rerouted.traversals.contains(TrackTraversal(edge: eN1, direction: .backward)))
    }
}
