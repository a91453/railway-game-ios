import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2574, a player: "can a double track use a different track out
/// and back? Turning round, the trains still run on the same one." Each
/// test draws a double track as a player does, sets a platform near each
/// end and watches which track the trains take midway, each way.
///
/// The track runs west to east along ``DoubleTrackDeadlockTests/y``, the
/// second 5 m north of it. x grows east and y south: keeping left, a train
/// takes the north track east and the south track west; keeping right, the
/// other way round.
@MainActor
final class DoubleTrackSidesTests: XCTestCase {
    typealias Base = DoubleTrackDeadlockTests

    /// Which track, and which way.
    struct Lane: Hashable, CustomStringConvertible {
        let north: Bool
        let east: Bool
        var description: String { "\(north ? "north" : "south") track \(east ? "east" : "west")" }
    }

    static let keepingLeft: Set<Lane> = [Lane(north: true, east: true), Lane(north: false, east: false)]
    static let keepingRight: Set<Lane> = [Lane(north: false, east: true), Lane(north: true, east: false)]

    /// Rovaniemi's station square, for a map in Finland.
    static let finland = GeoAnchor(latitude: 664_980_000, longitude: 257_210_000)!

    /// A new game with a double track `length` m long drawn from open
    /// ground and a platform set at each end of it with the platform tool:
    /// the east one on the other track where `mixed`.
    func stations(rules: NewGameRules, length: Int64 = 3_000, mixed: Bool = false, finland: Bool = false, crossovers: Bool = true) throws -> GameSession {
        var world = finland ? GameWorld.newGame(anchor: Self.finland, rules: rules) : GameWorld.newGame(rules: rules)
        world.setSpeed(.normal)
        let session = GameSession(world: world, language: .english)
        let west = Base.west, east = west + length * 64
        session.selectTool(.network)
        session.networkBuildsDouble = true
        session.tapNetwork(at: PlanPoint(x: west, y: Base.y), reach: 16)
        session.tapNetwork(at: PlanPoint(x: east, y: Base.y), reach: 16)
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        session.setNetworkMode(.platform)
        if !crossovers { session.stationTemplateCrossovers = .none }
        for (x, y) in [(west + 2_000, Base.y), (east - 2_000, mixed ? Base.y - DoubleTrack.spacing : Base.y)] {
            session.platformStationID = nil
            session.tapNetwork(at: PlanPoint(x: x, y: y), reach: 64)
            session.addNetworkPlatform()
            XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        }
        XCTAssertEqual(session.world.network.platforms.count, 4, "both stations on both tracks")
        return session
    }

    /// A line through the two stations, with `trains` put on by ＋.
    func line(_ session: GameSession, trains: Int) throws -> LineID {
        session.selectTool(.select)
        for station in session.world.stations {
            session.selectStation(station.id)
            session.addSelectedStationToLineDraft()
        }
        session.createLineFromDraft()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        let line = try XCTUnwrap(session.world.lines.first).id
        session.selectLine(line)
        for _ in 0..<trains where (session.world.line(id: line)?.trains.count ?? 0) < trains { session.addTrainToSelectedLine() }
        XCTAssertEqual(session.world.line(id: line)?.trains.count, trains, session.message?.text ?? "")
        return line
    }

    /// What a day on `start` shows, a minute at a time: the lanes trains
    /// took midway between the stations, the minutes some train was
    /// deadlocked, and the trips each train made.
    func day(_ start: GameWorld) throws -> (lanes: [Lane: Int], deadlock: Int, legs: [Int]) {
        var world = start
        world.setSpeed(.normal)
        let platforms = world.network.platforms.compactMap { platform in
            world.trackGeometry(of: platform.edge)?.location(at: (platform.start + platform.end) / 2).position.x
        }
        let middle = try (XCTUnwrap(platforms.min()) + XCTUnwrap(platforms.max())) / 2
        struct Trip: Equatable { let stop: Int?; let edge: TrackEdgeID }
        var counted: [TrainID: Trip] = [:]
        var lanes: [Lane: Int] = [:], deadlock = 0
        var legs: [TrainID: Int] = [:], last: [TrainID: Int] = [:]
        for _ in 0..<GameTime.minutesPerDay {
            try world.advance(ticks: 1)
            if !world.deadlockedTrains().isEmpty { deadlock += 1 }
            for train in world.trains {
                let stop: Int? = switch train.execution {
                case .waitingAtStop(let stop, _)?, .travellingToStop(let stop, _)?: stop
                default: nil
                }
                if let stop, last[train.id] != stop {
                    if last[train.id] != nil { legs[train.id, default: 0] += 1 }
                    last[train.id] = stop
                }
                // The path a train sets off on, read where it crosses the
                // middle: a short line's trains pass it between two ticks.
                guard case .onEdge(let here, _)? = train.position else { continue }
                for traversal in [here] + world.pathAhead(of: train.id) {
                    guard let geometry = world.trackGeometry(of: traversal.edge), let a = geometry.points.first, let b = geometry.points.last,
                          min(a.x, b.x) < middle, middle < max(a.x, b.x) else { continue }
                    let east = (b.x > a.x) == (traversal.direction == .forward)
                    guard counted[train.id] != Trip(stop: last[train.id], edge: traversal.edge) else { continue }
                    counted[train.id] = Trip(stop: last[train.id], edge: traversal.edge)
                    lanes[Lane(north: a.y < Base.y - DoubleTrack.spacing / 2, east: east), default: 0] += 1
                }
            }
        }
        return (lanes, deadlock, world.trains.map { legs[$0.id, default: 0] })
    }

    /// The same two stations as the platform tool laid them before decision
    /// 2574: one crossover at each, its near switch on the south track.
    func oldStations(rules: NewGameRules, length: Int64 = 3_000, finland: Bool = false) throws -> GameSession {
        let session = try stations(rules: rules, length: length, finland: finland, crossovers: false)
        for (index, way) in [Int64(1), -1].enumerated() {
            let world = session.world
            let platform = try XCTUnwrap(world.network.platforms(of: world.stations[index].id).first {
                world.trackGeometry(of: $0.edge)?.points.first?.y == Base.y
            })
            let geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
            let near = (way > 0 ? platform.end : platform.start) + way * DoubleTrack.crossoverMargin
            let far = geometry.location(at: near + way * DoubleTrack.crossoverReach).position
            let old = try XCTUnwrap(session.crossoverStretch(
                from: WorldCoordinate(x: far.x, y: far.y - DoubleTrack.spacing, z: far.z), to: geometry.location(at: near).position, in: world
            ))
            try session.performCommand(.buildStationCrossovers(world.stations[index].id, [old]))
        }
        return session
    }

    /// The ways the crossovers past each station's end take a train
    /// leaving it, the nearest first, west station then east.
    func ways(_ session: GameSession) throws -> [[StationCrossoverWay]] {
        try zip(session.world.stations.map(\.id), [true, false]).map { station, east in
            let world = session.world
            let platform = try XCTUnwrap(world.network.platforms(of: station).first)
            let geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
            let drawnEast = try XCTUnwrap(geometry.points.first).x < XCTUnwrap(geometry.points.last).x
            let tracks = try XCTUnwrap(session.stationEndTracks(
                of: (platform.edge, platform.start, platform.end), forward: drawnEast == east, station: station, in: world
            ))
            return tracks.own.sorted { $0.middle < $1.middle }.map(\.way)
        }
    }

    /// One train, out and back all day: every trip out on one main and
    /// every trip back on the other.
    func assertOneTrainUsesBothSides(_ session: GameSession, keeping side: Set<Lane>, _ what: String) throws {
        _ = try line(session, trains: 1)
        let day = try day(session.world)
        XCTAssertEqual(Set(day.lanes.keys), side, "\(what): \(day.lanes)")
        XCTAssertEqual(day.deadlock, 0, what)
        XCTAssertGreaterThan(day.legs[0], 100, what)
    }

    // MARK: One train

    func testOneTrainGoesOutAndBackOnDifferentTracks() throws {
        try assertOneTrainUsesBothSides(stations(rules: .simple), keeping: Self.keepingLeft, "simple")
    }

    func testOneTrainGoesOutAndBackOnDifferentTracksUnderRealisticRules() throws {
        try assertOneTrainUsesBothSides(stations(rules: .realistic), keeping: Self.keepingLeft, "realistic")
    }

    /// The far platform tapped on the other track: it makes no difference.
    func testTheTrackTappedMakesNoDifference() throws {
        let same = try stations(rules: .simple), mixed = try stations(rules: .simple, mixed: true)
        for session in [same, mixed] {
            XCTAssertEqual(try ways(session), [[.toRight, .toLeft], [.toRight, .toLeft]], "arriving trains' nearer the station")
        }
        try assertOneTrainUsesBothSides(mixed, keeping: Self.keepingLeft, "simple, mixed")
    }

    func testTheTrackTappedMakesNoDifferenceUnderRealisticRules() throws {
        try assertOneTrainUsesBothSides(stations(rules: .realistic, mixed: true), keeping: Self.keepingLeft, "realistic, mixed")
    }

    // MARK: Keeping right

    /// On a map in Finland, whose trains keep right, the crossovers are
    /// mirrored and a line drawn there keeps right by itself.
    func testFinlandKeepsRight() throws {
        for rules in [NewGameRules.simple, .realistic] {
            let session = try stations(rules: rules, finland: true)
            XCTAssertEqual(try ways(session), [[.toLeft, .toRight], [.toLeft, .toRight]])
            try assertOneTrainUsesBothSides(session, keeping: Self.keepingRight, "Finland, \(rules)")
            XCTAssertTrue(try XCTUnwrap(session.world.lines.first).keepsRight)
        }
    }

    /// Elsewhere, a station whose lines keep right gets its crossovers so.
    func testStationsOfALineKeepingRightAreMirrored() throws {
        let drawn = try stations(rules: .simple, crossovers: false)
        let id = try line(drawn, trains: 1)
        XCTAssertFalse(try XCTUnwrap(drawn.world.line(id: id)).keepsRight, "keeping left, as Taiwan does")
        var world = drawn.world
        try world.setLineKeepsRight(id, to: true)
        let session = GameSession(world: world, language: .english)
        for station in session.world.stations.map(\.id) { session.addStationCrossovers(station) }
        XCTAssertEqual(try ways(session), [[.toLeft, .toRight], [.toLeft, .toRight]])
        let day = try day(session.world)
        XCTAssertEqual(Set(day.lanes.keys), Self.keepingRight, "\(day.lanes)")
        XCTAssertEqual(day.deadlock, 0)
    }

    // MARK: Two and three trains

    func assertNoDeadlock(_ rules: NewGameRules, trains: Int, separated: Bool = true) throws {
        let session = try stations(rules: rules)
        _ = try line(session, trains: trains)
        let day = try day(session.world), what = "\(rules), \(trains) trains: \(day.lanes), \(day.legs)"
        XCTAssertEqual(day.deadlock, 0, what)
        XCTAssertEqual(day.legs.filter { $0 > 100 }.count, trains, "every train runs, \(what)")
        if separated {
            XCTAssertEqual(Set(day.lanes.keys), Self.keepingLeft, what)
        } else {
            XCTAssertEqual(Set(day.lanes.keys.map(\.north)), [true, false], "both mains carry trains, \(what)")
        }
    }

    func testTwoTrains() throws { try assertNoDeadlock(.simple, trains: 2) }
    func testThreeTrains() throws { try assertNoDeadlock(.simple, trains: 3) }
    func testThreeTrainsUnderRealisticRules() throws { try assertNoDeadlock(.realistic, trains: 3) }

    /// Two under realistic rules each keep to a main of their own, there
    /// and back: the last stretch into a terminus is exempt from keeping
    /// to a side (GameCore's Terminus.swift), and on a line of two
    /// stations that is all of it. Never deadlocked, both mains in use.
    func testTwoTrainsUnderRealisticRules() throws { try assertNoDeadlock(.realistic, trains: 2, separated: false) }

    // MARK: Little room

    /// 350 m, room for one crossover at each station: the one that takes
    /// a leaving train to its side, whichever side that is.
    func testShortTrackGetsTheLeavingTrainsCrossover() throws {
        for (finland, way, side) in [(false, StationCrossoverWay.toLeft, Self.keepingLeft), (true, .toRight, Self.keepingRight)] {
            for mixed in [false, true] {
                XCTAssertEqual(try ways(stations(rules: .simple, length: 350, mixed: mixed, finland: finland)), [[way], [way]], "\(finland) \(mixed)")
            }
            try assertOneTrainUsesBothSides(stations(rules: .simple, length: 350, finland: finland), keeping: side, "350 m, Finland \(finland)")
        }
    }

    func testShortTrackUnderRealisticRules() throws {
        try assertOneTrainUsesBothSides(stations(rules: .realistic, length: 350), keeping: Self.keepingLeft, "350 m")
    }

    // MARK: Island stations

    /// Midway on the same track, an island and four tracks get both ways
    /// at each end too, past their own turnouts.
    func testIslandStationsGetBothWays() throws {
        for layout in [StationLayout.doubleIsland, .doubleTwoIslands] {
            let session = try stations(rules: .simple, crossovers: false)
            session.stationTemplateCrossovers = .both
            session.platformStationID = nil
            session.stationLayout = layout
            session.tapNetwork(at: PlanPoint(x: (Base.west + Base.east) / 2, y: Base.y), reach: 64)
            session.addNetworkPlatform()
            XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
            guard case .command(.buildStationLayout(let plan))? = session.commandLog.entries.last?.action else { return XCTFail("\(layout)") }
            XCTAssertEqual(plan.crossovers.count, 4, "\(layout)")
            XCTAssertTrue(session.message?.text.contains("crossover at each end") ?? false, session.message?.text ?? "")
        }
    }

    // MARK: Old saves

    /// A station with decision 571's one crossover is offered the other in
    /// one tap, whichever way the old one goes, and then a train goes out
    /// and back on different tracks; one undo takes it away.
    func testOldStationsAreCompletedInOneTap() throws {
        for finland in [false, true] {
            let session = try oldStations(rules: .simple, finland: finland)
            XCTAssertEqual(try ways(session).map(\.count), [1, 1])
            for station in session.world.stations.map(\.id) {
                let offer = try XCTUnwrap(session.stationCrossoverOffer(for: station))
                XCTAssertTrue(offer.completes)
                XCTAssertEqual(offer.count, 1)
                XCTAssertNil(offer.problem)
                XCTAssertTrue(session.stationCrossoverButtonText(offer).contains("Add crossovers the other way"))
                let before = session.world.network, balance = session.world.economy.balance
                session.addStationCrossovers(station)
                XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
                XCTAssertEqual(session.world.economy.balance, balance - offer.cost)
                XCTAssertNil(session.stationCrossoverOffer(for: station), "nothing more to lay")
                let after = session.world.network
                session.undo()
                XCTAssertEqual(session.world.network, before)
                XCTAssertNotNil(session.stationCrossoverOffer(for: station), "offered again")
                session.redo()
                XCTAssertEqual(session.world.network, after)
            }
            XCTAssertEqual(try ways(session).map(Set.init), [[.toLeft, .toRight], [.toLeft, .toRight]])
            try assertOneTrainUsesBothSides(session, keeping: finland ? Self.keepingRight : Self.keepingLeft, "completed, Finland \(finland)")
        }
    }

    func testOldStationsCompletedTakeThreeTrains() throws {
        for rules in [NewGameRules.simple, .realistic] {
            let session = try oldStations(rules: rules)
            for station in session.world.stations.map(\.id) { session.addStationCrossovers(station) }
            _ = try line(session, trains: 3)
            let day = try day(session.world)
            XCTAssertEqual(day.deadlock, 0, "\(rules): \(day.lanes)")
            XCTAssertEqual(day.legs.filter { $0 > 100 }.count, 3, "\(rules): \(day.legs)")
            XCTAssertEqual(Set(day.lanes.keys.map(\.north)), [true, false], "\(rules): \(day.lanes)")
        }
    }

    /// The command log of a whole game of it, old crossovers and new, read
    /// back from its report, builds the same world.
    func testCommandLogReplays() throws {
        for finland in [false, true] {
            let old = try oldStations(rules: .simple, finland: finland)
            old.addStationCrossovers(old.world.stations[0].id)
            let new = try stations(rules: .simple, finland: finland)
            for session in [old, new] {
                _ = try line(session, trains: 2)
                let report = try JSONDecoder().decode(
                    CommandLogReport.self, from: session.commandLogReport(version: "0.5.0", build: "1", data: [:]).encoded()
                )
                let replay = try CommandLogReplay(report)
                XCTAssertNil(replay.stopped?.reason)
                XCTAssertEqual(replay.session.world, session.world)
            }
        }
    }

    /// A log from before this decision does not say which side a new line
    /// keeps to: it is read as it was, and the line keeps left even on a
    /// map in Finland, as it did.
    func testAnOlderLogsLineKeepsLeft() throws {
        let session = try stations(rules: .simple, finland: true)
        _ = try line(session, trains: 1)
        let text = try XCTUnwrap(session.commandLog.entries.compactMap { entry -> String? in
            guard case .command(let command) = entry.action else { return nil }
            return String(data: try JSONEncoder().encode(command), encoding: .utf8)
        }.first { $0.contains("\"keepsRight\":true") }, "a new one says it")
        let older = text.replacingOccurrences(of: ",\"keepsRight\":true", with: "").replacingOccurrences(of: "\"keepsRight\":true,", with: "")
        XCTAssertFalse(older.contains("keepsRight"), older)
        let read = try JSONDecoder().decode(PlayerCommand.self, from: Data(older.utf8))
        let fresh = try stations(rules: .simple, finland: true)
        try fresh.performCommand(read)
        XCTAssertFalse(try XCTUnwrap(fresh.world.lines.first).keepsRight)
    }
}
