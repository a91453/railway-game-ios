import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1364. Actual B1 face rules and B2 calls on a synthetic, flat
/// graph. No acquisition, no change to the timetable sold with the map.
final class QuadWalkTests: XCTestCase {
    typealias Routes = RealLineQuadRoutes
    typealias Point = Routes.Point
    typealias Problem = Routes.Problem

    private struct Layout: Decodable {
        struct Stop: Decodable {
            struct Face: Decodable {
                let faceID, trackKey, boardRule: String
                let operational, daytimeEnabled: Bool
                let maxCars: Int
            }
            let code: String
            let faces: [Face]
        }
        let stations: [Stop]
        let defaultSlotOrder: [String]
        let trackRoles: [String: Role]
        struct Role: Decodable {
            let lane: RunLane
            let up: Bool
        }
        let layoutVersion: String
    }

    private struct Diagram: Decodable {
        struct Run: Decodable {
            struct Call: Decodable {
                let code, trackKey: String
                let arrSec, depSec: Int64
                let faceID: String?
            }
            let id, service, direction: String
            let lane: RunLane
            let cars: Int
            let calls: [Call]
        }
        let layoutVersion: String
        let runs: [Run]
    }

    private struct Fixture {
        var world: GameWorld
        let line: ServiceLine
        var table: Routes
        let trains: [Routes.Candidate]

        func train(_ service: String, down: Bool = true) throws -> Routes.Candidate {
            try XCTUnwrap(trains.first { $0.id.hasPrefix(service + "-") && $0.down == down })
        }

        func compile(_ selected: [Routes.Candidate]? = nil, nominal: Bool = false) throws -> Routes.Plan {
            try table.compile(selected ?? trains, for: line, in: world, nominal: nominal)
        }

        mutating func install(_ plan: Routes.Plan) throws {
            try world.setLineRuns(line.id, to: plan.runs)
            try world.setLineRoutePreferences(line.id, to: plan.preferences)
            let stored = try XCTUnwrap(world.line(id: line.id))
            XCTAssertEqual(stored.runs, plan.runs)
            try plan.check(stored.routePreferences, in: world)
        }
    }

    private func fixture() throws -> Fixture {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tools/kansai-map")
        let layout = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: folder.appendingPathComponent("quad_jrwest_a.json")))
        let diagram = try JSONDecoder().decode(Diagram.self, from: Data(contentsOf: folder.appendingPathComponent("quad_jrwest_a_daytime_runs.json")))
        XCTAssertEqual(layout.layoutVersion, diagram.layoutVersion)
        XCTAssertEqual(layout.defaultSlotOrder, ["ED", "LD", "LU", "EU"])
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_048_576, height: 65_536),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .normal)
        )
        var stations: [Routes.Station] = []
        var rails: [Point: Routes.Rail] = [:]
        var connections: [Routes.Link: Routes.Connection] = [:]
        func x(_ index: Int) -> Int64 { 1_024 + Int64(index) * 20_480 }
        for (i, stop) in layout.stations.enumerated() {
            let station = try world.buildStation(named: stop.code, at: PlanPoint(x: x(i) + 8_192, y: 9_216))
            stations.append(Routes.Station(code: stop.code, id: station.id, localDown: "LD", localUp: "LU"))
        }
        // Station edges are 256 m long with 64 m between. A38 has L
        // loops and A54 has E stopping branches. Each joins the main
        // through a separate S-curve at each end. Lay every edge eastward.
        struct Span {
            let point: Point
            let west, east: TrackNodeID
            let y: Int64
        }
        for (row, key) in layout.defaultSlotOrder.enumerated() {
            let y = 4_096 + Int64(row) * 768
            var previous: [Span] = []
            for (i, stop) in layout.stations.enumerated() {
                var keys = [key]
                if stop.code == "JR-A38", key.hasPrefix("L") { keys.append(key + "_LOOP") }
                if stop.code == "JR-A54", key.hasPrefix("E") { keys.append(key + "_STOP") }
                var here: [Span] = []
                for name in keys {
                    let role = try XCTUnwrap(layout.trackRoles[name])
                    let height = name == key ? y : y + 256
                    let point = Point(code: stop.code, trackKey: name)
                    let west = try world.buildTrackNode(at: WorldCoordinate(x: x(i), y: height))
                    let east = try world.buildTrackNode(at: WorldCoordinate(x: x(i) + 16_384, y: height))
                    let edge = try world.buildTrackEdge(from: west, to: east)
                    var face: Routes.Face?
                    if let rule = stop.faces.first(where: { $0.trackKey == name }) {
                        let platform = TrackPlatform(station: stations[i].id, edge: edge, start: 512, end: 15_872)
                        let open = rule.operational && rule.daytimeEnabled && rule.boardRule == "open"
                        if open { try world.addTrackPlatform(platform.station, on: edge, from: platform.start, to: platform.end) }
                        face = Routes.Face(id: rule.faceID, platform: platform, daytimeEnabled: open, maxCars: rule.maxCars)
                    }
                    rails[point] = Routes.Rail(track: .init(lane: role.lane, up: role.up), edge: edge, entry: role.up ? west : east, face: face)
                    for before in previous {
                        let mid = x(i) - 2_048
                        let curve: TrackCurve = height == before.y ? .straight : .cubic(PlanPoint(x: mid, y: before.y), PlanPoint(x: mid, y: height))
                        let link = try world.buildTrackEdge(from: before.east, to: west, curve: curve)
                        let pair = role.up ? Routes.Link(from: before.point, to: point) : Routes.Link(from: point, to: before.point)
                        connections[pair] = Routes.Connection(edges: [link])
                    }
                    here.append(Span(point: point, west: west, east: east, y: height))
                }
                previous = here
            }
        }
        let line = try world.createLine(named: "Core", stops: Array(stations.map(\.id).reversed()))
        let table = Routes(stations: stations, rails: rails, connections: connections)
        let trains = try diagram.runs.filter { ["S", "R", "P"].contains($0.service) }.map { run -> Routes.Candidate in
            XCTAssertTrue(["D", "U"].contains(run.direction))
            let calls = try run.calls.map { call -> Routes.Call in
                var point = Point(code: call.code, trackKey: call.trackKey)
                var faceID = call.faceID
                // B2's capacity trial shares S faces with R at these
                // stations. The basic diagram explicitly schedules R on
                // P's L faces. The compiler itself never substitutes one.
                if run.service == "R", ["JR-A46", "JR-A47"].contains(call.code) {
                    XCTAssertEqual(call.trackKey, "E" + run.direction)
                    point = Point(code: call.code, trackKey: "L" + run.direction)
                    faceID = try XCTUnwrap(rails[point]?.face?.id)
                }
                return Routes.Call(point: point, faceID: faceID, time: LineRunTime(arrival: call.arrSec, departure: call.depSec))
            }
            return Routes.Candidate(id: run.id, down: run.direction == "D", lane: run.lane, cars: run.cars, calls: calls)
        }
        return Fixture(world: world, line: line, table: table, trains: trains)
    }

    private func route(_ plan: Routes.Plan, _ from: Int, _ to: Int, _ lane: RunLane?) throws -> LineRoutePreference {
        try XCTUnwrap(plan.preferences.first { $0.from == from && $0.to == to && $0.lane == lane })
    }

    func testDaytimeBothOrdersAndAllThreeKeys() throws {
        var f = try fixture()
        // Decision 2549: the line is declared, with these trains' lanes.
        XCTAssertEqual(QuadTrackSpec.declared.map(\.line), ["jrwest:A"])
        XCTAssertEqual(QuadTrackSpec.declared(of: "jrwest:A")?.express, .outer)
        let plan = try f.compile(nominal: true)
        XCTAssertEqual(plan.runs.count, 140)
        XCTAssertEqual(plan.runs.reduce(0) { $0 + $1.times.count - 1 }, 2_100)
        XCTAssertEqual(plan.preferences.filter { $0.lane == nil }.count, 64)
        XCTAssertEqual(plan.preferences.filter { $0.lane == .local }.count, 78)
        XCTAssertEqual(plan.preferences.filter { $0.lane == .express }.count, 14)
        try f.install(plan)
        let original = try f.world.createLine(named: "Source", stops: Array(f.line.stops.reversed()))
        let normal = try f.table.compile(f.trains, for: original, in: f.world)
        for (a, b) in zip(normal.runs, plan.runs) {
            XCTAssertEqual(a.times, b.times)
            XCTAssertEqual(a.lane, b.lane)
            XCTAssertEqual(a.calls.map { 32 - $0 }, b.calls)
            XCTAssertEqual(a.passes.map { 32 - $0 }, b.passes)
        }
        for (from, to, way) in [(17, 16, "D"), (16, 17, "U")] {
            for lane in [RunLane?.none, .local, .express] {
                let leg = try route(plan, from, to, lane)
                let other = try route(normal, 32 - from, 32 - to, lane)
                XCTAssertEqual(leg.tracks, other.tracks)
                XCTAssertEqual(leg.platform, other.platform)
                let key = (lane == .express ? "E" : "L") + way
                let start = Point(code: way == "D" ? "JR-A46" : "JR-A47", trackKey: key)
                let end = Point(code: way == "D" ? "JR-A47" : "JR-A46", trackKey: key)
                XCTAssertEqual(leg.tracks.first?.edge, f.table.rails[start]?.edge)
                XCTAssertEqual(leg.platform, f.table.rails[end]?.face?.platform)
                XCTAssertTrue(leg.tracks.allSatisfy { $0.direction == (way == "D" ? .forward : .backward) })
            }
        }
        for leg in plan.preferences {
            let start = try XCTUnwrap(leg.tracks.first)
            XCTAssertEqual(leg.tracks.last?.edge, leg.platform.edge)
            let path = try XCTUnwrap(f.world.preferredPath(from: .onEdge(start, offset: 15_872), preference: leg, length: 1_024))
            XCTAssertEqual(path.traversals, Array(leg.tracks.dropFirst()))
        }
    }

    func testSharedDirectLegRequiresAnUnlanedTrainAndUsesOnlyLocalRails() throws {
        let f = try fixture()
        let fast = try f.train("S")
        let rapid = try f.train("R")
        let basic = try f.compile([fast, rapid], nominal: true)
        XCTAssertFalse(basic.preferences.contains { $0.lane == nil && abs($0.to - $0.from) > 1 })
        var calls = Array(rapid.calls[7...15])
        for i in 1..<8 {
            let second = calls[i].time.departure
            calls[i].faceID = nil
            calls[i].time = LineRunTime(arrival: second, departure: second)
        }
        let shared = Routes.Candidate(id: "shared", down: true, lane: nil, cars: 8, calls: calls)
        let plan = try f.compile([fast, rapid, shared], nominal: true)
        let common = try route(plan, 25, 17, nil)
        XCTAssertEqual(common.tracks.count, 17)
        XCTAssertEqual(common.tracks.first?.edge, f.table.rails[calls[0].point]?.edge)
        XCTAssertEqual(common.platform, f.table.rails[calls[8].point]?.face?.platform)
        XCTAssertEqual(try route(plan, 25, 17, .express), try route(basic, 25, 17, .express))
        let wrong = Routes.Candidate(id: "wrong", down: true, lane: nil, cars: 8, calls: fast.calls)
        XCTAssertThrowsError(try f.compile([wrong])) { XCTAssertEqual($0 as? Problem, .wrongTrack(wrong.id, fast.calls[0].point)) }
    }

    func testSevenPassesStillTraverseEachOuterRailAndAshiyaUsesItsBranch() throws {
        let f = try fixture()
        for down in [true, false] {
            let train = try f.train("S", down: down)
            let plan = try f.compile([train])
            let leg = try route(plan, down ? 25 : 17, down ? 17 : 25, .express)
            let key = down ? "ED" : "EU"
            let codes = down ? Array(38...46) : Array((38...46).reversed())
            let expected = try codes.map { try XCTUnwrap(f.table.rails[Point(code: "JR-A\($0)", trackKey: key)]?.edge) }
            XCTAssertEqual(leg.tracks.count, 17)
            XCTAssertEqual(stride(from: 0, to: 17, by: 2).map { leg.tracks[$0].edge }, expected)
            XCTAssertEqual(plan.runs[0].times.count, 8)
            XCTAssertEqual(plan.runs[0].passes.filter { (18...24).contains($0) }, codes.dropFirst().dropLast().map { 63 - $0 })
            let branch = Point(code: "JR-A54", trackKey: key + "_STOP")
            XCTAssertEqual(plan.preferences.first { $0.to == 9 }?.platform.edge, f.table.rails[branch]?.edge)
            for (a, b) in zip(plan.preferences, plan.preferences.dropFirst()) {
                XCTAssertEqual(a.tracks.last, b.tracks.first)
            }
        }
    }

    func testDispatchFromTakatsukiTraversesTheWholeWalk() throws {
        var f = try fixture()
        var train = try f.train("S")
        train.calls = Array(train.calls[7...15])
        for i in train.calls.indices {
            let second = Int64(600 + i * 60)
            train.calls[i].time = LineRunTime(arrival: second, departure: second)
        }
        let plan = try f.compile([train])
        let leg = try route(plan, 25, 17, .express)
        let first = try XCTUnwrap(leg.tracks.first)
        try f.world.setTrafficControl(true)
        try f.world.setLineServiceWindow(f.line.id, to: .allDay)
        let id = try f.world.purchaseTrain(named: "S").id
        try f.world.placeTrain(id, at: .onEdge(first, offset: 15_872))
        try f.world.setTrainContinuation(id, along: [], stoppingAt: 15_872)
        try f.world.setTrainMovementRate(id, to: 1_024)
        try f.world.assignTrain(id, to: f.line.id)
        try f.install(plan)
        f.world.setSpeed(.x1)
        var seen: [TrackTraversal] = []
        for _ in 0..<1_200 {
            try f.world.advance(ticks: 10)
            if case .onEdge(let traversal, _)? = f.world.train(id: id)?.position, seen.last != traversal {
                seen.append(traversal)
            }
            if f.world.stationsStoppedAt(by: id) == [leg.platform.station] { break }
        }
        XCTAssertEqual(seen, leg.tracks)
        XCTAssertEqual(f.world.stationsStoppedAt(by: id), [leg.platform.station])
    }

    func testRejectWrongFirstTrackDirectionBrokenWalkAndPlatformOnly() throws {
        let f = try fixture()
        var train = try f.train("S")
        train.calls = Array(train.calls[7...15])
        let plan = try f.compile([train])
        let leg = try route(plan, 25, 17, .express)
        let key = Routes.Key(leg)
        func reject(_ tracks: [TrackTraversal], _ error: Problem) {
            let changed = LineRoutePreference(from: leg.from, to: leg.to, tracks: tracks, platform: leg.platform, lane: leg.lane)
            XCTAssertThrowsError(try plan.check([changed], in: f.world)) { XCTAssertEqual($0 as? Problem, error) }
        }
        let local = try XCTUnwrap(f.table.rails[Point(code: "JR-A38", trackKey: "LD")])
        var bad = leg.tracks
        bad[0] = TrackTraversal(edge: local.edge, direction: .forward)
        reject(bad, .wrongStart(key))
        reject(Array(leg.tracks.dropFirst()), .wrongStart(key))
        reject(Array(leg.tracks.dropLast()), .wrongEnd(key))
        bad = leg.tracks
        bad[1] = bad[1].reversed
        reject(bad, .illegalTransition(bad[0], bad[1].edge))
        reject([leg.tracks[0], leg.tracks[16]], .illegalTransition(leg.tracks[0], leg.tracks[16].edge))
        let alone = leg.toPlatformAlone(leg.platform)
        XCTAssertThrowsError(try plan.check([alone], in: f.world)) { XCTAssertEqual($0 as? Problem, .emptyWalk(key)) }
    }

    func testBadStationOrderTimeDirectionAndMissingCrossover() throws {
        let f = try fixture()
        let train = try f.train("S")
        var bad = train
        bad.calls.remove(at: 8)
        XCTAssertThrowsError(try f.compile([bad])) { XCTAssertEqual($0 as? Problem, .invalidRun(train.id)) }
        bad = train
        bad.calls[8].time = .init(arrival: 0, departure: 0)
        XCTAssertThrowsError(try f.compile([bad])) { XCTAssertEqual($0 as? Problem, .invalidRun(train.id)) }
        bad = train
        bad.calls[0].point = Point(code: "JR-A31", trackKey: "LD")
        XCTAssertThrowsError(try f.compile([bad])) { XCTAssertEqual($0 as? Problem, .wrongTrack(train.id, bad.calls[0].point)) }
        bad = train
        bad.calls[8].point = Point(code: "JR-A39", trackKey: "EU")
        XCTAssertThrowsError(try f.compile([bad])) { XCTAssertEqual($0 as? Problem, .wrongTrack(train.id, bad.calls[8].point)) }

        // Request B2's shared R/S face without an authorized L-to-E approach.
        var rapid = try f.train("R")
        rapid.calls[15].point = Point(code: "JR-A46", trackKey: "ED")
        rapid.calls[15].faceID = "A46-ED"
        let link = Routes.Link(from: rapid.calls[14].point, to: rapid.calls[15].point)
        XCTAssertThrowsError(try f.compile([rapid])) { XCTAssertEqual($0 as? Problem, .missingConnection(rapid.id, link)) }
    }

    func testIdenticalWalkMergesButDifferentWalkOrPrimaryReportsBothTrains() throws {
        let f = try fixture()
        for down in [true, false] {
            let rapid = try f.train("R", down: down)
            let calls = rapid.calls.filter { ["JR-A37", "JR-A38"].contains($0.point.code) }
            let first = Routes.Candidate(id: "main", down: down, lane: .local, cars: 8, calls: calls)
            var second = Routes.Candidate(id: "loop", down: down, lane: .local, cars: 8, calls: calls)
            let merged = try f.compile([first, second])
            XCTAssertEqual(merged.runs.count, 2)
            XCTAssertEqual(merged.preferences.count, 1)
            let i = down ? 1 : 0
            let loop = Point(code: "JR-A38", trackKey: down ? "LD_LOOP" : "LU_LOOP")
            second.calls[i].point = loop
            second.calls[i].faceID = try XCTUnwrap(f.table.rails[loop]?.face?.id)
            let a = try XCTUnwrap(merged.preferences.first)
            let b = try XCTUnwrap(f.compile([second]).preferences.first)
            XCTAssertNotEqual(a.tracks, b.tracks)
            XCTAssertEqual(a.platform == b.platform, !down)
            XCTAssertThrowsError(try f.compile([first, second])) {
                XCTAssertEqual($0 as? Problem, .conflict("main", "loop", a, b))
            }
            let common = Routes.Candidate(id: "common", down: down, lane: nil, cars: 8, calls: calls)
            XCTAssertThrowsError(try f.compile([first, common])) {
                XCTAssertEqual($0 as? Problem, .conflictingLanes("main", "common", merged.runs[0].calls))
            }
        }
    }

    func testClosedUnverifiedPeakAndShortFacesCannotBeStops() throws {
        let f = try fixture()
        for number in [41, 48, 57, 62] {
            var train = try f.train("S")
            let i = number - 31
            train.calls[i].faceID = "A\(number)-ED"
            XCTAssertThrowsError(try f.compile([train])) {
                XCTAssertEqual($0 as? Problem, .unavailableFace(train.id, train.calls[i].point))
            }
        }
        let calls = try f.train("R").calls.filter { ["JR-A47", "JR-A48"].contains($0.point.code) }
        var long = Routes.Candidate(id: "long", down: true, lane: .local, cars: 12, calls: calls)
        long.calls[1].faceID = "A48-LD"
        XCTAssertThrowsError(try f.compile([long])) { XCTAssertEqual($0 as? Problem, .unavailableFace(long.id, long.calls[1].point)) }
    }

    func testAlternatesRequireBothConnectionsAndRespectTheLimit() throws {
        var f = try fixture()
        var train = try f.train("R")
        let loop = Point(code: "JR-A38", trackKey: "LD_LOOP")
        train.calls[7].alternates = [loop]
        let plan = try f.compile([train])
        let leg = try route(plan, 26, 25, .local)
        XCTAssertEqual(leg.alternates, [try XCTUnwrap(f.table.rails[loop]?.face?.platform)])
        let exit = Routes.Link(from: loop, to: train.calls[8].point)
        f.table.connections[exit] = nil
        XCTAssertThrowsError(try f.compile([train])) { XCTAssertEqual($0 as? Problem, .missingConnection(train.id, exit)) }
        train.calls[7].alternates = Array(repeating: loop, count: LineRoutePreference.maximumAlternates + 1)
        XCTAssertThrowsError(try f.compile([train])) {
            XCTAssertEqual($0 as? Problem, .tooManyAlternates(train.id, train.calls[7].point, LineRoutePreference.maximumAlternates + 1))
        }
    }
}
