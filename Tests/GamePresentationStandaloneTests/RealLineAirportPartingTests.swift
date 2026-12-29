@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2386: where Kansai's airport lines leave the main line's track
/// (``RealLineLaying/partingSplit(traced:near:across:theirs:end:in:)``) and
/// which platforms a line calls at on another's
/// (``RealLineLaying/routesOnHosts(_:to:stops:runs:in:)``), asked of the same
/// worlds, made from the same seeds, as Android's `RealLineAirportPartingTest`:
/// both hold the answers to one hash.
final class RealLineAirportPartingTests: XCTestCase {
    /// SplitMix64, as Android's.
    private struct Rng {
        var state: UInt64
        mutating func below(_ n: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) % UInt64(n))
        }
    }

    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// FNV-1a over the rows, a line each.
    private static func hash(_ rows: [String]) -> UInt64 {
        rows.flatMap { Array($0.utf8) + [10] }.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    private static func say(_ at: WorldCoordinate) -> String { "\(at.x):\(at.y):\(at.z)" }

    private struct Street {
        var world: GameWorld
        let traced: WorldPath
        let near: WorldCoordinate
        let across: WorldCoordinate
        var track: Set<TrackEdgeID>
        /// How far along the drawing the two part.
        let parts: Double

        /// Cuts its track where it passes `point`, as a purchase's turnout or
        /// diamond did that was taken back: a plain node stays.
        mutating func cut(at point: WorldVector) throws {
            guard let found = RealLineLaying.onTrack(nearest: point, among: track, in: world) else { return }
            let geometry = try XCTUnwrap(world.trackGeometry(of: found.edge))
            let there = try XCTUnwrap(stride(from: Int64(0), through: geometry.length, by: 32).first { geometry.location(at: $0).position == found.at })
            let node = try world.splitTrackEdge(found.edge, at: there)
            track.remove(found.edge)
            track.formUnion(try XCTUnwrap(world.network.node(node)).ends.map(\.edge))
        }
    }

    /// A double track 5 m between, straight past a station's end, then
    /// turning away from an airport line drawn straight on over its near
    /// track; a third of them with a crossover between the two.
    private static func street(_ index: Int, _ rng: inout Rng) throws -> Street {
        var world = GameWorld(bounds: try WorldBounds(width: 4_194_304, height: 4_194_304), economy: GameEconomy(balance: 1_000_000_000_000, costs: testCosts))
        let way = WorldVector(x: 1, y: Double(rng.below(401) - 200) / 1_000).unit, away: Double = rng.below(2) == 0 ? 1 : -1
        let straight = 3 + rng.below(6), bend = Double(8 + rng.below(56)) * 16, step = 100 * metre
        let base = WorldVector(x: 1_500_000, y: 1_500_000)
        var z: Int64 = 2_000
        var points: [(at: WorldVector, way: WorldVector, z: Int64)] = []
        for k in 0..<(straight + 7) {
            let past = Double(max(0, k - straight))
            points.append((
                base + way * (Double(k) * step) + way.normal * (away * bend * past * past),
                (way * step + way.normal * (away * 2 * bend * past)).unit, z
            ))
            z += Int64(rng.below(161)) - 80
        }
        func lay(_ offset: Double) throws -> (nodes: [TrackNodeID], edges: [TrackEdgeID]) {
            let beside = points.map { (at: $0.at + $0.way.normal * offset, way: $0.way, z: $0.z) }
            var nodes: [TrackNodeID] = [], edges: [TrackEdgeID] = []
            for (k, point) in beside.enumerated() {
                nodes.append(try world.buildTrackNode(at: point.at.coordinate(z: point.z)))
                guard k > 0 else { continue }
                let before = beside[k - 1], reach = (point.at - before.at).length / 3
                edges.append(try world.buildTrackEdge(
                    from: nodes[k - 1], to: nodes[k], curve: .cubic((before.at + before.way * reach).plan, (point.at - point.way * reach).plan), structure: .automatic
                ))
            }
            return (nodes, edges)
        }
        let near = try lay(-away * 2.5 * metre), far = try lay(away * 2.5 * metre)
        var track = Set(near.edges + far.edges)
        if index.isMultiple(of: 3) {
            let a = near.nodes[1], b = far.nodes[2]
            let from = points[1].at - points[1].way.normal * (away * 2.5 * metre), to = points[2].at + points[2].way.normal * (away * 2.5 * metre)
            track.insert(try world.buildTrackEdge(from: a, to: b, curve: .cubic((from + way * (step / 3)).plan, (to - way * (step / 3)).plan), structure: .automatic))
        }
        let start = base - way.normal * (away * 2.5 * metre)
        let traced = WorldPath((0...440).map { start + way * (Double($0) * 5 * metre) })
        func position(_ node: TrackNodeID) throws -> WorldCoordinate { try XCTUnwrap(world.network.node(node)).position }
        let ends = (near: try position(near.nodes[0]), across: try position(far.nodes[0]))
        return Street(world: world, traced: traced, near: ends.near, across: ends.across, track: track, parts: Double(straight) * step)
    }

    func testTheAirportLinesLeaveWhereTheDrawingsPart() throws {
        var rng = Rng(state: 0x2386_0001), rows: [String] = [], found = 0, foundAgain = 0
        for index in 0..<48 {
            var street = try Self.street(index, &rng)
            let m = Self.metre
            typealias Answer = (
                path: WorldPath, first: (at: WorldCoordinate, way: WorldVector), second: (at: WorldCoordinate, way: WorldVector),
                crossed: Set<TrackEdgeID>, crossing: (along: Double, z: Int64)
            )
            func ask(_ street: Street) -> Answer? {
                RealLineLaying.partingSplit(
                    traced: street.traced, near: street.near, across: street.across, theirs: street.track, end: [WorldVector(x: 5, y: 5)], in: street.world
                )
            }
            guard let split = ask(street) else {
                rows.append("\(index) nil")
                continue
            }
            found += 1
            rows.append(
                "\(index) \(Self.say(split.first.at)) \(Self.say(split.second.at)) \(split.crossed.sorted().map(\.number)) "
                    + "\(Int(split.crossing.along.rounded())) \(split.crossing.z) \(split.path.points.count) \(Int(split.path.length.rounded()))"
            )
            // Bought again, its turnouts and its diamond left as plain nodes:
            // at the same ones, or not where it only just crossed no flatter
            // than a diamond may be laid (a few of these; the two real lines
            // are bought again in `KansaiCorridorChainTests` and
            // `KansaiWave2BKeihanNankaiTests`).
            for point in [WorldVector(split.first.at.plan), WorldVector(split.second.at.plan), split.path.point(at: split.crossing.along)] {
                try street.cut(at: point)
            }
            if let again = ask(street) {
                rows.append("\(index) again \(Self.say(again.first.at)) \(Self.say(again.second.at)) \(again.crossed.sorted().map(\.number)) \(Int(again.crossing.along.rounded()))")
                XCTAssertLessThan((WorldVector(again.first.at.plan) - WorldVector(split.first.at.plan)).length, 1 * m, "\(index)")
                XCTAssertLessThan((WorldVector(again.second.at.plan) - WorldVector(split.second.at.plan)).length, 1 * m, "\(index)")
                foundAgain += 1
            } else {
                rows.append("\(index) again nil")
            }
            // The first turns off where the main line does, not short of it;
            // the second from the other track, over the near one.
            let first = street.traced.nearest(WorldVector(split.first.at.plan)), second = street.traced.nearest(WorldVector(split.second.at.plan))
            XCTAssertLessThan(first.away, 1 * m, "\(index)")
            XCTAssertGreaterThan(first.along, street.parts - RealLineLaying.partingTries, "\(index)")
            XCTAssertGreaterThan(second.away, 3 * m, "\(index)")
            XCTAssertGreaterThan(split.crossing.along, 0, "\(index)")
            // And lies on its drawing from there.
            XCTAssertLessThan(split.path.nearest(street.traced.point(at: street.parts + 200 * m)).away, 1, "\(index)")
        }
        XCTAssertEqual([found, foundAgain], Self.partings, rows.joined(separator: "\n"))
        XCTAssertEqual(Self.hash(rows), Self.partingHash, rows.joined(separator: "\n"))
    }

    func testAStopOnAnotherLinesPlatformsTakesItsWays() throws {
        var rng = Rng(state: 0x2386_0002), rows: [String] = []
        for index in 0..<60 {
            var world = GameWorld(bounds: try WorldBounds(width: 4_194_304, height: 4_194_304), economy: GameEconomy(balance: 1_000_000_000_000, costs: testCosts))
            let base = WorldCoordinate(x: 1_000_000, y: 1_000_000)
            var stops: [StationID] = [], platforms: [[TrackPlatform]] = []
            for k in 0..<6 {
                let x = base.x + Int64(k) * 40_000 + Int64(rng.below(20_001)), y = base.y + Int64(rng.below(60_001))
                stops.append(try world.buildStation(named: "S\(k)", at: PlanPoint(x: x, y: y)).id)
                // Edges need not stand there: only what is written of them is read.
                platforms.append((0..<3).map { TrackPlatform(station: stops[k], edge: .edge(10 * k + $0 + 1), start: 64, end: 6_464) })
            }
            var hosts: [ServiceLine] = []
            for h in 0..<(1 + rng.below(2)) {
                let from = rng.below(3), calls = Array(stops[from..<min(6, from + 3 + rng.below(3))])
                let order = rng.below(2) == 0 ? calls : Array(calls.reversed())
                var line = try world.createLine(named: "H\(h)", stops: order)
                for to in order.indices {
                    let here = platforms[try XCTUnwrap(stops.firstIndex(of: order[to]))]
                    for (side, by) in [-1, 1].enumerated() where order.indices.contains(to + by) && rng.below(8) > 0 {
                        line.routePreferences.append(LineRoutePreference(from: to + by, to: to, platform: here[side], alternates: rng.below(2) == 0 ? [here[2]] : []))
                    }
                }
                hosts.append(line)
            }
            let mine = rng.below(2) == 0 ? stops : Array(stops.reversed())
            let runs = (0..<4).map { _ -> LineRun in
                let from = rng.below(6), to = (from + 1 + rng.below(5)) % 6
                let passes = (min(from, to) + 1..<max(from, to)).filter { _ in rng.below(3) == 0 }
                return LineRun(from: from, to: to, times: [], passes: passes)
            }
            for to in 1..<5 {
                let routes = RealLineLaying.routesOnHosts(hosts, to: to, stops: mine, runs: runs, in: world)
                rows.append("\(index) \(to) " + routes.map { route in
                    "\(route.from)>\(route.to) \(route.platform.edge.number) \(route.alternates.map(\.edge.number))"
                }.joined(separator: " "))
                // The next stops each side are always asked for.
                if routes.isEmpty { continue }
                XCTAssertTrue(routes.contains { $0.from == to - 1 }, "\(index)")
                XCTAssertTrue(routes.contains { $0.from == to + 1 }, "\(index)")
            }
        }
        XCTAssertEqual(Self.hash(rows), Self.routeHash, rows.joined(separator: "\n"))
    }

    private static let partings = [43, 38]
    private static let partingHash: UInt64 = 17_784_261_870_809_295_151
    private static let routeHash: UInt64 = 13_669_054_209_567_791_864
}
