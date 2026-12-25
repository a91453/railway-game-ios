import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1365. Compressed longitudinal distances and test-only boundary
/// stations. Neither the yard nor the two ports enter the map's catalogue.
final class KeihanQuadLayoutTests: XCTestCase {
    private typealias Routes = RealLineQuadRoutes
    private typealias Point = Routes.Point
    private typealias Problem = Routes.Problem

    private struct Layout: Decodable {
        struct Role: Decodable {
            let lane: RunLane
            let up: Bool
        }
        struct Stop: Decodable {
            struct Face: Decodable {
                let faceID, trackKey, boardRule: String
                let maxCars: Int
                let publicNumber: Int?
            }
            let code, form: String
            let trackKeys: [String]
            let faces: [Face]
            let toDirectional: [String: String]?
            let kyotoCrossovers: [[String]]?
        }
        let layoutVersion: String
        let defaultSlotOrder, boundaryStops: [String]
        let stations: [Stop]
        let trackRoles: [String: Role]
        let services: [String: Service]
        struct Service: Decodable {
            let calls, directions: [String]
            let lane: RunLane
        }
    }

    private struct Run: Decodable {
        struct Call: Decodable {
            let code, trackKey: String
            let arrSec, depSec: Int64
            var faceID: String?
        }
        let id, service, direction, origin, destination: String
        let lane: RunLane
        let cars: Int
        let passes: [String]
        var calls: [Call]

        // The general compiler cannot know that a valid shorter walk
        // violates a particular service's stopping pattern.
        func candidate(_ layout: Layout) throws -> Routes.Candidate {
            let k = direction == "K"
            let short = (k ? destination : origin) == "萱島"
            let west = layout.boundaryStops[0], east = layout.boundaryStops[1]
            var codes = [west] + layout.stations.map(\.code) + (short ? [] : [east])
            if !k { codes.reverse() }
            guard let kind = layout.services[service], kind.lane == lane, kind.directions.contains(direction),
                  !short || service == "L", calls.map(\.code) == codes,
                  passes == codes.filter({ $0 != west && $0 != east && !kind.calls.contains($0) }),
                  passes == calls.filter({ $0.faceID == nil }).map(\.code) else { throw Problem.invalidRun(id) }
            let calls = calls.map { c in
                Routes.Call(point: Point(code: c.code, trackKey: c.trackKey), faceID: c.faceID,
                            time: LineRunTime(arrival: c.arrSec, departure: c.depSec))
            }
            return Routes.Candidate(id: id, down: k, lane: lane, cars: cars, calls: calls, days: 0b0111110)
        }
    }

    private struct Diagram: Decodable {
        struct Turn: Decodable {
            let inbound, outbound: String
            let shiftSec, enterSec, leaveSec: Int64
        }
        let layoutVersion: String
        let runs, samples: [Run]
        let turns: [Turn]
    }

    private struct Fixture {
        var world: GameWorld
        let layout: Layout
        let diagram: Diagram
        let line: ServiceLine
        var table: Routes
        let yardIn, yardOut: [TrackTraversal]

        func compile(_ trains: [Routes.Candidate]) throws -> Routes.Plan {
            try table.compile(trains, for: line, in: world, nominal: false)
        }

        mutating func install(_ plan: Routes.Plan) throws {
            try world.setLineRuns(line.id, to: plan.runs)
            try world.setLineRoutePreferences(line.id, to: plan.preferences)
            let installed = try XCTUnwrap(world.line(id: line.id))
            XCTAssertEqual(installed.runs, plan.runs)
            try plan.check(installed.routePreferences, in: world)
        }

        func sample(_ kind: String) throws -> Routes.Candidate {
            try XCTUnwrap(diagram.samples.first { $0.service == kind }).candidate(layout)
        }
    }

    private func fixture(crossingHeight: Int64 = 640) throws -> Fixture {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tools/kansai-map")
        let layout = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: folder.appendingPathComponent("quad_keihan_kh.json")))
        let diagram = try JSONDecoder().decode(Diagram.self, from: Data(contentsOf: folder.appendingPathComponent("quad_keihan_kh_daytime_runs.json")))
        XCTAssertEqual(layout.layoutVersion, diagram.layoutVersion)
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_048_576, height: 65_536),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .normal)
        )
        let west = layout.boundaryStops[0], east = layout.boundaryStops[1]
        let codes = [west] + layout.stations.map(\.code) + [east]
        let mapping = try XCTUnwrap(layout.stations.first?.toDirectional)
        var stations: [Routes.Station] = []
        var rails: [Point: Routes.Rail] = [:]
        var connections: [Routes.Link: Routes.Connection] = [:]

        func node(_ x: Int64, _ y: Int64, _ z: Int64) throws -> TrackNodeID {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y, z: z))
        }
        func join(_ a: TrackNodeID, _ b: TrackNodeID) throws -> TrackEdgeID {
            let p = try XCTUnwrap(world.trackNode(a)).position
            let q = try XCTUnwrap(world.trackNode(b)).position
            let mid = (p.x + q.x) / 2
            let curve: TrackCurve = p.y == q.y ? .straight : .cubic(PlanPoint(x: mid, y: p.y), PlanPoint(x: mid, y: q.y))
            return try world.buildTrackEdge(from: a, to: b, curve: curve, structure: .automatic, gauge: .standard)
        }
        // Each edge is laid eastward, including the O pair. KH03 and
        // the west port are ordered by source, not by running direction.
        var x: Int64 = 1_024
        for (i, code) in codes.enumerated() {
            let stop = layout.stations.first { $0.code == code }
            let source = i <= 1
            let keys = source ? layout.stations[0].trackKeys : layout.defaultSlotOrder
            let station = try world.buildStation(named: code, at: PlanPoint(x: x + 8_192, y: 6_144))
            stations.append(.init(code: code, id: station.id, localDown: source ? "N_K" : "B_K", localUp: source ? "N_O" : "B_O"))
            for (row, key) in keys.enumerated() {
                let role = try XCTUnwrap(layout.trackRoles[key])
                let point = Point(code: code, trackKey: key)
                // Beyond KH16 the two lanes use the same pair of rails.
                if code == east && role.lane == .local { continue }
                let y = 4_096 + Int64(row) * 768
                let z: Int64 = source ? -640 : 640
                let start = try node(x, y, z)
                let end = try node(x + 16_384, y, z)
                let edge = try join(start, end)
                let rule = stop?.faces.first { $0.trackKey == key }
                var face: Routes.Face?
                if stop == nil || rule != nil {
                    let platform = TrackPlatform(station: station.id, edge: edge, start: 512, end: 15_872)
                    let open = rule?.boardRule == "open" || stop == nil
                    if open { try world.addTrackPlatform(station.id, on: edge, from: platform.start, to: platform.end) }
                    let suffix = code == east ? String(key.suffix(1)) : key
                    face = .init(id: rule?.faceID ?? code + "-" + suffix, platform: platform, daytimeEnabled: open, maxCars: rule?.maxCars ?? 8)
                }
                let entry = role.up ? start : end
                rails[point] = .init(track: .init(lane: role.lane, up: role.up), edge: edge, entry: entry, face: face)
                if code == east {
                    let local = Point(code: code, trackKey: role.up ? "B_K" : "B_O")
                    rails[local] = .init(track: .init(lane: .local, up: role.up), edge: edge, entry: entry, face: face)
                }
            }
            x += code == "KH03" ? 104_448 : code == "KH16" ? 24_576 : 20_480
        }

        func edge(_ point: Point) throws -> TrackEdge {
            try XCTUnwrap(world.trackEdge(try XCTUnwrap(rails[point]).edge))
        }
        for (a, b) in zip(codes, codes.dropFirst()) {
            for key in (a == west || a == "KH03" ? layout.stations[0].trackKeys : layout.defaultSlotOrder) {
                let p = Point(code: a, trackKey: key)
                let q = Point(code: b, trackKey: a == "KH03" ? try XCTUnwrap(mapping[key]) : key)
                let start = try edge(p).to
                let end = try edge(q).from
                var links: [TrackEdgeID]
                if a == "KH03" {
                    // Exit ramp, separate crossing spans, then the eastern ramp.
                    let u = try XCTUnwrap(world.trackNode(start)).position
                    let v = try XCTUnwrap(world.trackNode(end)).position
                    let z: Int64 = key.hasPrefix("Y") ? crossingHeight : 0
                    let left = try node(u.x + 51_200, u.y, z)
                    let right = try node(v.x - 28_672, v.y, z)
                    links = try [join(start, left), join(left, right), join(right, end)]
                } else {
                    links = [try join(start, end)]
                }
                let up = try XCTUnwrap(rails[p]).track.up
                let link = up ? Routes.Link(from: p, to: q) : Routes.Link(from: q, to: p)
                if !up { links.reverse() }
                connections[link] = .init(edges: links)
            }
        }

        // The outer leads descend alongside the elevated continuation,
        // then converge below it. Reversal is on the common stub only.
        let one = Point(code: "KH16", trackKey: "B_K"), four = Point(code: "KH16", trackKey: "B_O")
        let origin = try XCTUnwrap(world.trackNode(try edge(one).to)).position
        let throat = try node(origin.x + 36_864, origin.y + 1_152, 0)
        let berth = try node(origin.x + 53_248, origin.y + 1_152, 0)
        let stub = try join(throat, berth)
        func lead(_ point: Point) throws -> [TrackTraversal] {
            let rail = try edge(point)
            let y = try XCTUnwrap(world.trackNode(rail.to)).position.y
            let low = try node(origin.x + 28_672, y, 0)
            return try [rail.id, join(rail.to, low), join(low, throat), stub].map { TrackTraversal(edge: $0, direction: .forward) }
        }
        let yardIn = try lead(one)
        let yardOut = try lead(four).reversed().map(\.reversed)
        let line = try world.createLine(named: "KH", stops: stations.map(\.id))
        let table = Routes(stations: stations, rails: rails, connections: connections)
        return Fixture(world: world, layout: layout, diagram: diagram, line: line, table: table, yardIn: yardIn, yardOut: yardOut)
    }

    func testK1OrderedRailsOpenFacesAndGradeSeparatedPortal() throws {
        let f = try fixture()
        let slots = f.layout.defaultSlotOrder
        XCTAssertEqual(slots, ["B_K", "A_K", "A_O", "B_O"])
        XCTAssertEqual(f.table.connections.count, 4 * (13 + 2))
        let core = f.layout.stations
        XCTAssertEqual(core.count, 14)
        XCTAssertEqual(core[0].trackKeys, ["N_K", "N_O", "Y_K", "Y_O"])
        XCTAssertEqual(core[0].faces.map(\.publicNumber), [1, 2, 3, 4])
        for (i, stop) in core.enumerated() {
            let full = ["KH03", "KH04", "KH11", "KH16"].contains(stop.code)
            let station = f.table.stations[i + 1]
            XCTAssertEqual(f.world.network.platforms(of: station.id).count, full ? 4 : 2, stop.code)
            if i == 0 { continue }
            let rails = try slots.map { try XCTUnwrap(f.table.rails[Point(code: stop.code, trackKey: $0)]) }
            XCTAssertEqual(rails.map(\.track), QuadTrackOrder.directional(.inner).slots)
            if full {
                XCTAssertEqual(stop.faces.map(\.publicNumber), [1, 2, 3, 4])
                XCTAssertEqual(stop.faces.map(\.trackKey), slots)
            }
            for rail in rails {
                let enabled = full || rail.track.lane == .local
                XCTAssertEqual(rail.face?.daytimeEnabled == true, enabled, stop.code)
                XCTAssertEqual(rail.face != nil, enabled || stop.code == "KH07")
            }
        }
        XCTAssertEqual(core[4].form, "twinIslands")
        XCTAssertEqual(core[4].faces.map(\.boardRule), ["open", "closed", "closed", "open"])
        var nodes = Set<TrackNodeID>()
        for (source, slot) in [("N_K", "B_K"), ("Y_K", "A_K"), ("Y_O", "A_O"), ("N_O", "B_O")] {
            let a = Point(code: "KH03", trackKey: source), b = Point(code: "KH04", trackKey: slot)
            let link = slot.hasSuffix("K") ? Routes.Link(from: a, to: b) : Routes.Link(from: b, to: a)
            let edges = try XCTUnwrap(f.table.connections[link]).edges
            XCTAssertEqual(edges.count, 3)
            let bridge = try XCTUnwrap(f.world.trackEdge(edges[1]))
            for id in [bridge.from, bridge.to] {
                XCTAssertTrue(nodes.insert(id).inserted)
                XCTAssertEqual(f.world.trackNode(id)?.position.z, source.hasPrefix("Y") ? 640 : 0)
            }
        }
    }

    func testK1PortalOneUnitBelowClearanceIsRejected() {
        XCTAssertThrowsError(try fixture(crossingHeight: TrackStructure.clearance - 1)) { error in
            guard case .trackConflict? = error as? GameError else { return XCTFail("Expected a crossing conflict, got \(error)") }
        }
    }

    func testK1NeyagawaReversalCannotExitOnThree() throws {
        let f = try fixture()
        for leg in [f.yardIn, f.yardOut] {
            for (a, b) in zip(leg, leg.dropFirst()) {
                XCTAssertTrue(f.world.transitions(after: a).contains(b))
            }
        }
        XCTAssertEqual(f.yardIn.first?.edge, f.table.rails[Point(code: "KH16", trackKey: "B_K")]?.edge)
        XCTAssertEqual(f.yardIn.last?.reversed, f.yardOut.first)
        XCTAssertEqual(f.yardOut.last?.edge, f.table.rails[Point(code: "KH16", trackKey: "B_O")]?.edge)
        let exit = try XCTUnwrap(f.yardOut.dropLast().last)
        let three = try XCTUnwrap(f.table.rails[Point(code: "KH16", trackKey: "A_O")])
        XCTAssertFalse(f.world.transitions(after: exit).contains { $0.edge == three.edge })
        for way in ["K", "O"] {
            let a = try XCTUnwrap(f.table.rails[Point(code: "KyotoPort", trackKey: "A_" + way)])
            let b = try XCTUnwrap(f.table.rails[Point(code: "KyotoPort", trackKey: "B_" + way)])
            XCTAssertEqual(a.edge, b.edge)
            XCTAssertFalse((f.yardIn + f.yardOut).contains { $0.edge == a.edge })
        }
    }

    func testK2FiveCyclesAndEveryDirectedWalk() throws {
        var f = try fixture()
        let trains = try f.diagram.runs.map { try $0.candidate(f.layout) }
        let plan = try f.table.compile(trains, for: f.line, in: f.world)
        XCTAssertEqual(plan.runs.count, 60)
        XCTAssertEqual(plan.runs.reduce(0) { $0 + $1.times.count - 1 }, 440)
        XCTAssertEqual(plan.preferences.filter { $0.lane == .local }.count, 30)
        XCTAssertEqual(plan.preferences.filter { $0.lane == .express }.count, 14)
        XCTAssertEqual(plan.preferences.filter { $0.lane == nil }.count, 30)
        try f.install(plan)
        for k in [true, false] {
            let group = trains.filter { $0.down == k }
            XCTAssertEqual(group.filter { $0.lane == .express }.count, 20)
            XCTAssertEqual(group.filter { $0.lane == .local }.count, 10)
            let times = try group.map { train in
                try XCTUnwrap(train.calls.first { $0.point.code == "KH04" }).time.departure
            }.sorted()
            let phases: [Int64] = k ? [1, 7, 9, 13, 19, 21] : [0, 6, 10, 12, 18, 22]
            for cycle in 0..<5 {
                let base = Int64(43_200 + 1_440 * cycle)
                XCTAssertEqual(Array(times[(6 * cycle)..<(6 * cycle + 6)]), phases.map { base + 60 * $0 })
            }
        }
        for (input, compiled) in zip(f.diagram.runs, plan.runs) {
            XCTAssertEqual(compiled.passes.map { f.table.stations[$0].code }, input.passes)
            XCTAssertEqual(compiled.times.count, input.calls.count - input.passes.count)
        }
        for leg in plan.preferences {
            let first = try XCTUnwrap(leg.tracks.first)
            let path = try XCTUnwrap(f.world.preferredPath(from: .onEdge(first, offset: 15_872), preference: leg, length: 1_024))
            XCTAssertEqual(path.traversals, Array(leg.tracks.dropFirst()))
        }
    }

    func testK2MoriguchishiExchangeAndShortTurnTimes() throws {
        let f = try fixture()
        let trains = try f.diagram.runs.map { try $0.candidate(f.layout) }
        let plan = try f.compile(trains)
        func event(_ run: LineRun, at station: Int) throws -> LineRunTime {
            let i = try XCTUnwrap(run.calls.firstIndex(of: station))
            return run.times[i]
        }
        let byID = Dictionary(uniqueKeysWithValues: zip(trains.map(\.id), plan.runs))
        for i in 0..<5 {
            let base = Int64(43_200 + i * 1_440)
            let slow = try XCTUnwrap(byID["L-K-\(base + 60)"])
            let fast = try XCTUnwrap(byID["Q-K-\(base + 540)"])
            XCTAssertLessThan(try event(slow, at: 2).departure, try event(fast, at: 2).departure)
            let l = try event(slow, at: 9), q = try event(fast, at: 9)
            XCTAssertGreaterThanOrEqual(q.departure - l.arrival, 120)
            XCTAssertGreaterThanOrEqual(l.departure - q.arrival, 225)
            XCTAssertLessThan(q.departure, l.departure)
        }
        XCTAssertEqual(f.diagram.turns.count, 5)
        for turn in f.diagram.turns {
            let into = try XCTUnwrap(byID[turn.inbound]), back = try XCTUnwrap(byID[turn.outbound])
            XCTAssertEqual(into.to, 14)
            XCTAssertEqual(back.from, 14)
            let a = try event(into, at: 14).arrival
            let b = try event(back, at: 14).departure + turn.shiftSec
            XCTAssertGreaterThanOrEqual(turn.enterSec - a, 180)
            XCTAssertGreaterThanOrEqual(turn.leaveSec - turn.enterSec, 240)
            XCTAssertGreaterThanOrEqual(b - turn.leaveSec, 180)
        }
    }

    func testK2TenKindsAndAllInnerPassEdges() throws {
        let f = try fixture()
        let counts = ["L": 14, "C": 8, "Q": 4, "Qm": 3, "X": 3, "F": 3, "Fm": 2, "T": 2, "I": 2, "Z": 2]
        XCTAssertEqual(Set(f.diagram.samples.map(\.service)), Set(counts.keys))
        for sample in f.diagram.samples {
            let train = try sample.candidate(f.layout)
            let plan = try f.compile([train])
            let run = try XCTUnwrap(plan.runs.first)
            XCTAssertEqual(run.times.count - 2, counts[sample.service])
            XCTAssertEqual(run.passes.map { f.table.stations[$0].code }, sample.passes)
            var wrongStops = sample
            let i = try XCTUnwrap(sample.calls.firstIndex { $0.code == "KH11" })
            wrongStops.calls[i].faceID = sample.calls[i].faceID == nil ? "KH11-" + sample.calls[i].trackKey : nil
            XCTAssertThrowsError(try wrongStops.candidate(f.layout)) {
                XCTAssertEqual($0 as? Problem, .invalidRun(sample.id))
            }
            var invalid = train
            invalid.calls[1].faceID = "wrong face"
            XCTAssertThrowsError(try f.compile([invalid])) {
                XCTAssertEqual($0 as? Problem, .unavailableFace(train.id, invalid.calls[1].point))
            }
            if ["T", "F", "X"].contains(sample.service) {
                XCTAssertTrue(sample.passes.contains("KH16"))
                let legs = plan.preferences.filter { $0.from >= 2 }
                var walk = try [XCTUnwrap(legs.first?.tracks.first)]
                for leg in legs { walk += leg.tracks.dropFirst() }
                let expected = try f.table.stations.dropFirst(2).map { station in
                    try XCTUnwrap(f.table.rails[Point(code: station.code, trackKey: "A_K")]).edge
                }
                XCTAssertEqual(walk.count, 27)
                XCTAssertEqual(stride(from: 0, to: 27, by: 2).map { walk[$0].edge }, expected)
                XCTAssertTrue(walk.allSatisfy { $0.direction == .forward })
            }
        }
    }

    func testK2RejectClosedAbsentAndTruncatedCalls() throws {
        let f = try fixture()
        for way in ["K", "O"] {
            let sample = try XCTUnwrap(f.diagram.runs.first { $0.service == "T" && $0.direction == way })
            let train = try sample.candidate(f.layout)
            for code in ["KH05", "KH06", "KH07", "KH08", "KH09", "KH10", "KH12", "KH13", "KH14", "KH15"] {
                var wrong = train
                let i = try XCTUnwrap(wrong.calls.firstIndex { $0.point.code == code })
                wrong.calls[i].faceID = code + "-A_" + way
                XCTAssertThrowsError(try f.compile([wrong])) {
                    XCTAssertEqual($0 as? Problem, .unavailableFace(train.id, wrong.calls[i].point))
                }
            }
        }
        var t = try XCTUnwrap(f.diagram.samples.first { $0.service == "T" })
        var endOnPass = try t.candidate(f.layout)
        endOnPass.calls.removeLast()
        XCTAssertThrowsError(try f.compile([endOnPass])) { XCTAssertEqual($0 as? Problem, .invalidRun(t.id)) }
        for code in ["KH16", "KH04"] {
            let i = try XCTUnwrap(t.calls.firstIndex { $0.code == code })
            t.calls = Array(t.calls[...i])
            XCTAssertThrowsError(try t.candidate(f.layout)) { XCTAssertEqual($0 as? Problem, .invalidRun(t.id)) }
        }
    }

    // Inject a single same-direction turnout only in a variant trial.
    // It cannot be inferred from the A-to-A crossing at Moriguchishi.
    private func authorize(_ link: Routes.Link, in f: inout Fixture) throws {
        let a = try XCTUnwrap(f.table.rails[link.from])
        let b = try XCTUnwrap(f.table.rails[link.to])
        XCTAssertEqual(a.track.up, b.track.up)
        XCTAssertNotEqual(a.track.lane, b.track.lane)
        let left = try XCTUnwrap(f.world.trackEdge(a.track.up ? a.edge : b.edge)).to
        let right = try XCTUnwrap(f.world.trackEdge(a.track.up ? b.edge : a.edge)).from
        let p = try XCTUnwrap(f.world.trackNode(left)).position
        let q = try XCTUnwrap(f.world.trackNode(right)).position
        let mid = (p.x + q.x) / 2
        let curve = TrackCurve.cubic(PlanPoint(x: mid, y: p.y), PlanPoint(x: mid, y: q.y))
        let edge = try f.world.buildTrackEdge(from: left, to: right, curve: curve, structure: .automatic, gauge: .standard)
        f.table.connections[link] = .init(edges: [edge], crossover: edge)
    }

    func testK2MoriguchishiAndKayashimaVariantsRequireTheirOwnTurnout() throws {
        for kind in ["C", "Q"] {
            var f = try fixture()
            XCTAssertEqual(f.layout.stations[8].kyotoCrossovers, [["A_K", "A_O"]])
            let regular = try f.sample(kind)
            var calls = regular.calls
            let change = try XCTUnwrap(calls.firstIndex { $0.point.code == (kind == "C" ? "KH10" : "KH16") })
            for i in change..<calls.count {
                let code = calls[i].point.code
                let key = kind == "Q" ? "B_K" : (["KH03", "OsakaPort"].contains(code) ? "Y_O" : "A_O")
                calls[i].point = Point(code: code, trackKey: key)
                if calls[i].faceID != nil { calls[i].faceID = try XCTUnwrap(f.table.rails[calls[i].point]?.face?.id) }
            }
            let variant = Routes.Candidate(id: kind + "-peak", down: regular.down, lane: regular.lane, cars: regular.cars, calls: calls)
            let link = Routes.Link(from: calls[change - 1].point, to: calls[change].point)
            XCTAssertThrowsError(try f.compile([variant])) { XCTAssertEqual($0 as? Problem, .missingConnection(variant.id, link)) }
            try authorize(link, in: &f)
            let original = try f.compile([regular])
            let other = try f.compile([variant])
            let a = try XCTUnwrap(original.preferences.first { $0.from == 9 }) // KH11
            let b = try XCTUnwrap(other.preferences.first { $0.from == 9 })
            XCTAssertEqual(Routes.Key(a), Routes.Key(b))
            XCTAssertNotEqual(a.tracks, b.tracks)
            XCTAssertThrowsError(try f.compile([regular, variant])) {
                XCTAssertEqual($0 as? Problem, .conflict(regular.id, variant.id, a, b))
            }
            XCTAssertThrowsError(try f.compile([variant, regular])) {
                XCTAssertEqual($0 as? Problem, .conflict(variant.id, regular.id, b, a))
            }
            if kind == "Q" {
                let exit = Routes.Link(from: calls[change].point, to: calls[change + 1].point)
                f.table.connections[exit] = nil
                XCTAssertThrowsError(try f.compile([variant])) { XCTAssertEqual($0 as? Problem, .missingConnection(variant.id, exit)) }
            }
        }
    }

    func testK2DispatchFromKyobashiPastFencedFaceToContinuation() throws {
        var f = try fixture()
        var train = try f.sample("T")
        train.calls.removeFirst(2) // Start at KH04. Keep the entire run beyond KH16.
        for i in train.calls.indices {
            let second = Int64(600 + i * 60)
            train.calls[i].time = .init(arrival: second, departure: second)
        }
        let plan = try f.compile([train])
        let leg = try XCTUnwrap(plan.preferences.first)
        let start = try XCTUnwrap(leg.tracks.first)
        let fenced = try XCTUnwrap(f.table.rails[Point(code: "KH07", trackKey: "A_K")])
        let end = try XCTUnwrap(f.table.rails[Point(code: "KyotoPort", trackKey: "A_K")]?.face)
        XCTAssertEqual(leg.platform, end.platform)
        XCTAssertEqual(plan.runs.first?.calls, [2, 15])
        try f.world.setTrafficControl(true)
        try f.world.setLineServiceWindow(f.line.id, to: .allDay)
        let id = try f.world.purchaseTrain(named: "T").id
        try f.world.setTrainCars(id, to: train.cars)
        try f.world.placeTrain(id, at: .onEdge(start, offset: 15_872))
        try f.world.setTrainContinuation(id, along: [], stoppingAt: 15_872)
        try f.world.setTrainMovementRate(id, to: 1_024)
        try f.world.assignTrain(id, to: f.line.id)
        try f.install(plan)
        f.world.setSpeed(.x1)
        var seen: [TrackTraversal] = []
        for _ in 0..<1_800 {
            try f.world.advance(ticks: 10)
            let active = try XCTUnwrap(f.world.train(id: id))
            if case .onEdge(let traversal, _)? = active.position {
                if traversal != seen.last { seen.append(traversal) }
                if traversal.edge == fenced.edge {
                    XCTAssertEqual(active.execution, .travellingToStop(1))
                    XCTAssertTrue(f.world.stationsStoppedAt(by: id).isEmpty)
                    XCTAssertTrue(f.world.riders(of: id).isEmpty)
                }
            }
            if f.world.stationsStoppedAt(by: id) == [end.platform.station] { break }
        }
        XCTAssertTrue(seen.contains { $0.edge == fenced.edge })
        XCTAssertEqual(seen, leg.tracks)
        XCTAssertEqual(f.world.stationsBesideWholeTrain(id), [end.platform.station])
    }
}
