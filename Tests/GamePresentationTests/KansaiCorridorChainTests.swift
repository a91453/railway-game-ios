import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2386: the Kansai Airport Line leaves the Hanwa Line at its own
/// Hineno, and Nankai's Airport Line the Main Line at its own Izumisano,
/// whichever order they are bought in; and the rules by which a line may run
/// on one line's track and then on another's.
@MainActor
final class KansaiCorridorChainTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    private static func bought(_ order: [String], rules: NewGameRules = .realistic) throws -> GameSession {
        let session = try KansaiRailwaysTests.kansai(rules: rules)
        _ = try SharedStationLayoutTests.buy(order, on: session)
        return session
    }

    private static func real(_ name: String, _ line: String, in world: GameWorld) throws -> WorldVector {
        let railways = try KansaiRailwaysTests.railways()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        return try XCTUnwrap(RealLineLaying.realPoint(of: name, system: String(line.prefix { $0 != ":" }), railways: railways, frame: frame))
    }

    /// The metres of `guest`'s own track along the shared stretch that lie
    /// within 60 m of `host`'s, running along it, more than `clear` from
    /// every point of `outside`.
    static func beside(_ guest: String, _ host: String, in world: GameWorld, outside: [WorldVector], clear: Double) throws -> Int {
        let own = Set(try XCTUnwrap(world.acquisition(of: guest)?.track)), theirs = Set(try XCTUnwrap(world.acquisition(of: host)?.track))
        let step = 10 * WorldCoordinate.unitsPerMetre, cell = 60 * WorldCoordinate.unitsPerMetre
        var grid: [SIMD2<Int64>: [WorldVector]] = [:]
        func walk(_ edges: Set<TrackEdgeID>, _ body: (WorldVector) -> Void) {
            for id in edges.sorted() {
                guard let geometry = world.trackGeometry(of: id) else { continue }
                for at in stride(from: Int64(0), through: geometry.length, by: Int64.Stride(step)) { body(WorldVector(geometry.location(at: at).position.plan)) }
            }
        }
        func key(_ point: WorldVector) -> SIMD2<Int64> { SIMD2(Int64((point.x / Double(cell)).rounded(.down)), Int64((point.y / Double(cell)).rounded(.down))) }
        walk(theirs) { grid[key($0), default: []].append($0) }
        var length = 0
        walk(own.subtracting(theirs)) { point in
            guard outside.allSatisfy({ ($0 - point).length > clear * metre }) else { return }
            let at = key(point)
            let near = (Int64(-1)...1).contains { dx in
                (Int64(-1)...1).contains { dy in grid[SIMD2(at.x + dx, at.y + dy)]?.contains { ($0 - point).length < Double(cell) } == true }
            }
            if near { length += 10 }
        }
        return length
    }

    /// Whether every run of `id` can be sent: the line has a way from end to
    /// end both ways, and a train of its own to run it.
    static func checkRuns(_ id: String, in world: GameWorld, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let bought = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, "\(label) \(id)", file: file, line: line)
        XCTAssertNotNil(world.lineJourney(bought.id), "\(label) \(id): from end to end", file: file, line: line)
        XCTAssertFalse(bought.runs.isEmpty, "\(label) \(id)", file: file, line: line)
        XCTAssertFalse(bought.assignedTrains.isEmpty, "\(label) \(id)", file: file, line: line)
        XCTAssertTrue(world.deadlockedTrains().isEmpty, "\(label)", file: file, line: line)
    }

    private static func platforms(_ name: String, in world: GameWorld) throws -> (stations: Int, own: [String: Int]) {
        let stations = world.stations.filter { $0.name == name }
        var own: [String: Int] = [:]
        for station in stations {
            for platform in world.network.platforms(of: station.id) {
                own[world.acquisitions.first { $0.track?.contains(platform.edge) == true }?.realLine ?? "?", default: 0] += 1
            }
        }
        return (stations.count, own)
    }

    /// Decision 2416: with the Hanwa Line owned Haruka runs on it, a
    /// station's straight tracks between the loops: one Hineno, no platforms
    /// of its own there, no track of its own beside the Hanwa Line between
    /// Tennoji and Hineno but the way up at Tennoji, and its leg between the
    /// two named past every loop a Hanwa train stops on.
    func testHarukaRunsOnTheHanwaLine() throws {
        for order in [["jrwest:R", "jrwest:HRK"], ["jrwest:R", "jrwest:S", "jrwest:HRK"], ["nankai:NK", "jrwest:R", "jrwest:S", "jrwest:HRK"]] {
            let world = try Self.bought(order).world, label = "\(order)"
            let hineno = try Self.platforms("日根野", in: world)
            XCTAssertEqual(hineno.stations, 1, label)
            // Without the Kansai Airport Line its own track to the airport
            // begins at Hineno, with two platforms of its own there.
            XCTAssertEqual(hineno.own["jrwest:HRK"], order.contains("jrwest:S") ? nil : 2, "\(label): \(hineno.own)")
            let ends = [try Self.real("天王寺", "jrwest:R", in: world), try Self.real("日根野", "jrwest:R", in: world)]
            XCTAssertEqual(try Self.beside("jrwest:HRK", "jrwest:R", in: world, outside: ends, clear: 1_600), 0, label)
            for id in order { try Self.checkRuns(id, in: world, label) }
            func line(_ id: String) throws -> ServiceLine { try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }) }
            let hanwa = try line("jrwest:R"), haruka = try line("jrwest:HRK")
            func stop(_ name: String, _ line: ServiceLine) throws -> Int { try XCTUnwrap(line.stops.firstIndex { world.station(id: $0)?.name == name }) }
            let a = try stop("天王寺", haruka), b = try stop("日根野", haruka)
            let passing = Set(world.stations.filter { RealBranchLine.hanwaPassingStations.contains($0.name) }.map(\.id))
            XCTAssertEqual(passing.count, 8, label)
            let stopsOn = Set(hanwa.routePreferences.filter { passing.contains(hanwa.stops[$0.to]) }.map(\.platform))
            XCTAssertEqual(stopsOn.count, 16, "\(label): a loop each way at each")
            for station in passing { XCTAssertEqual(world.network.platforms(of: station).count, 4, label) }
            for (from, to) in [(a, b), (b, a)] {
                let way = try XCTUnwrap(haruka.routePreferences.first { $0.from == from && $0.to == to }).tracks.map(\.edge)
                XCTAssertGreaterThan(way.count, 50, label)
                XCTAssertTrue(Set(way).isDisjoint(with: stopsOn.map(\.edge)), label)
                let through = world.network.platforms.filter { passing.contains($0.station) && way.contains($0.edge) }
                XCTAssertEqual(Set(through.map(\.station)), passing, "\(label): on the straight track through each")
            }
        }
    }

    /// Haruka comes past Hineno onto the Kansai Airport Line's
    /// track, whose trains go out of Hineno over the very track it cuts
    /// there: the airport has that line's two platforms alone, and that
    /// line's trains the same way out of Hineno's loops as before.
    func testHarukaJoinsTheAirportLineThatLeavesTheHanwaLine() throws {
        let order = ["jrwest:R", "jrwest:S", "jrwest:HRK"]
        let session = try Self.bought(Array(order.prefix(2)))
        func wayOut() throws -> (route: LineRoutePreference, tracks: [TrackTraversal]) {
            let world = session.world
            let line = try XCTUnwrap(world.acquisition(of: "jrwest:S")?.line.flatMap { world.line(id: $0) }), end = line.stops.count - 1
            let into = try XCTUnwrap(line.routePreferences.first { $0.from == end - 1 && $0.to == end })
            let route = try XCTUnwrap(line.routePreferences.first { $0.from == end && $0.to == end - 1 }, "the platform the way out leads to is named")
            let length = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0)?.length })
            let paths = world.berths(of: line.stops[end], length: length).filter { $0.traversal.edge == into.platform.edge }.compactMap {
                world.preferredPath(from: .onEdge($0.traversal, offset: $0.offset), preference: route, length: length)
            }
            return (route, try XCTUnwrap(paths.min { $0.distance < $1.distance }, "a way out of the loop").traversals)
        }
        // Where the way runs, not how long the game says it is: an edge's
        // length is its samples' whole-unit pieces added up, some 0.6 m each,
        // so the parts of a cut edge measured 0.6 % shorter along the same curve.
        func points(_ tracks: [TrackTraversal]) -> [WorldVector] {
            tracks.flatMap { track -> [WorldVector] in
                let points = session.world.trackGeometry(of: track.edge)?.points.map { WorldVector($0.plan) } ?? []
                return track.direction == .forward ? points : points.reversed()
            }
        }
        let before = try wayOut(), ran = points(before.tracks)
        // A leg that names the way over a track keeps it when that is cut.
        do {
            var world = session.world
            let line = try XCTUnwrap(world.acquisition(of: "jrwest:S")?.line)
            let named = LineRoutePreference(from: before.route.from, to: before.route.to, tracks: before.tracks, platform: before.route.platform)
            try world.setLineRoutePreferences(line, to: [named])
            let cut = try XCTUnwrap(before.tracks.dropFirst().dropLast().max { world.trackGeometry(of: $0.edge)?.length ?? 0 < world.trackGeometry(of: $1.edge)?.length ?? 0 })
            let middle = try XCTUnwrap(world.trackGeometry(of: cut.edge)).length / 2
            var plain = world
            XCTAssertThrowsError(try plain.splitTrackEdge(cut.edge, at: middle)) { XCTAssertTrue(($0 as? GameError).map(RealLineLaying.isOnANamedWalk) == true, "\($0)") }
            _ = try RealLineLaying.splitKeepingWalks(cut.edge, at: middle, in: &world)
            let kept = try XCTUnwrap(world.line(id: line)?.routePreferences.first)
            XCTAssertEqual(kept.platform, named.platform)
            XCTAssertEqual(kept.tracks.count, named.tracks.count + 1)
            XCTAssertFalse(kept.tracks.contains(cut))
        }
        _ = try SharedStationLayoutTests.buy(["jrwest:HRK"], on: session)
        let after = try wayOut()
        XCTAssertEqual(after.route, before.route)
        XCTAssertGreaterThan(after.tracks.count, before.tracks.count, "cut where Haruka comes onto it")
        let runs = points(after.tracks), way = WorldPath(ran), again = WorldPath(runs)
        XCTAssertEqual([runs.first, runs.last], [ran.first, ran.last], "from the same platform to the same one")
        XCTAssertLessThan(try XCTUnwrap(runs.map { way.nearest($0).away }.max()), 0.1 * Self.metre, "the same way")
        XCTAssertLessThan(try XCTUnwrap(ran.map { again.nearest($0).away }.max()), 0.1 * Self.metre, "all of it")
        let world = session.world
        let hineno = try Self.platforms("日根野", in: world)
        XCTAssertEqual(hineno.stations, 1)
        XCTAssertEqual(hineno.own, ["jrwest:R": 4])
        XCTAssertEqual(try Self.platforms("關西機場", in: world).own, ["jrwest:S": 2])
        for id in order { try Self.checkRuns(id, in: world, "\(order)") }
    }

    /// The Kansai Airport Line leaves the Hanwa Line's own track past
    /// Hineno, on Nankai's bridge or not: no platforms of its own there.
    /// After Nankai's two it was refused at first: its turnout onto their
    /// bridge swayed a few centimetres over the track it joins, 16 m short.
    func testTheKansaiAirportLineLeavesTheHanwaLineAtHineno() throws {
        for order in [["jrwest:R", "jrwest:S"], ["nankai:NK", "nankai:NKA", "jrwest:R", "jrwest:S", "jrwest:HRK"]] {
            let world = try Self.bought(order).world, label = "\(order)"
            XCTAssertEqual(world.acquisition(of: "jrwest:S")?.track.map { !$0.isEmpty }, true, label)
            XCTAssertNil(try Self.platforms("日根野", in: world).own["jrwest:S"], label)
            let at = [try Self.real("日根野", "jrwest:R", in: world)]
            XCTAssertEqual(try Self.beside("jrwest:S", "jrwest:R", in: world, outside: at, clear: 1_000), 0, label)
            for id in order { try Self.checkRuns(id, in: world, label) }
        }
    }

    /// Taken up and bought again alone, it stands on the Hanwa Line's
    /// platforms again: its turnouts and its diamond are where they were,
    /// at the plain nodes the first purchase left on that line's track.
    func testTheKansaiAirportLineBoughtAgainAlone() throws {
        try RealLineBoughtAgainTests.boughtAgain(["jrwest:R", "jrwest:S"], removing: ["jrwest:S"]) {
            try KansaiRailwaysTests.kansai(rules: .simple)
        }
    }

    /// The two loops the Kansai Airport Line's trains turn back on at Hineno
    /// are joined on the airport's side only: no train of the Hanwa Line can
    /// be planned to be overtaken on them. Izumisano's are joined both ways.
    func testHinenosTwoLoopsAreOpenToTheAirportOnly() throws {
        for (id, name, open) in [("jrwest:R", "日根野", 2), ("nankai:NK", "泉佐野", 0)] {
            let world = try Self.bought([id]).world
            let station = try XCTUnwrap(world.stations.first { $0.name == name })
            // Away from Osaka: the airport lines run on that way past both.
            let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) })
            let osaka = try XCTUnwrap(["天王寺", "難波"].compactMap { name in world.stations.first { $0.name == name && line.stops.contains($0.id) } }.first)
            let onward = WorldVector(station.location) - WorldVector(osaka.location)
            var short = 0
            for platform in world.network.platforms(of: station.id) {
                let edge = try XCTUnwrap(world.network.edge(platform.edge))
                let ends = try [edge.from, edge.to].map { try XCTUnwrap(world.network.node($0)) }
                    .sorted { WorldVector($0.position.plan).dot(onward) < WorldVector($1.position.plan).dot(onward) }
                XCTAssertGreaterThan(ends[1].ends.count, 1, "\(name): toward the airport")
                if ends[0].ends.count == 1 { short += 1 }
            }
            XCTAssertEqual(world.network.platforms(of: station.id).count, 4, name)
            XCTAssertEqual(short, open, name)
        }
    }

    /// Haruka bought before the Hanwa Line has its own track, and the lines
    /// bought after it are laid as before.
    func testHarukaFirstHasItsOwnTrack() throws {
        for order in [["jrwest:HRK", "jrwest:R", "jrwest:S"], ["jrwest:HRK", "jrwest:S", "jrwest:R"]] {
            let world = try Self.bought(order).world, label = "\(order)"
            XCTAssertEqual(try Self.platforms("日根野", in: world).stations, 1, label)
            for id in order { try Self.checkRuns(id, in: world, label) }
        }
    }

    /// Nankai's Airport Line leaves the Main Line at the one Izumisano,
    /// with no platforms of its own there and none of its track beside the
    /// Main Line's.
    func testNankaisAirportLineLeavesTheMainLineAtIzumisano() throws {
        for order in [["nankai:NK", "nankai:NKA"], ["jrwest:R", "nankai:NKA", "nankai:NK"]] {
            let world = try Self.bought(order).world, label = "\(order)"
            let izumisano = try Self.platforms("泉佐野", in: world)
            XCTAssertEqual(izumisano.stations, 1, "\(label): \(izumisano.own)")
            for id in order { try Self.checkRuns(id, in: world, label) }
            guard order[0] == "nankai:NK" else { continue }
            XCTAssertNil(izumisano.own["nankai:NKA"], "\(label): \(izumisano.own)")
            let at = [try Self.real("泉佐野", "nankai:NK", in: world)]
            XCTAssertEqual(try Self.beside("nankai:NKA", "nankai:NK", in: world, outside: at, clear: 1_500), 0, label)
        }
    }

    /// The rules both platforms lay these lines by, row by row: Android's
    /// `CorridorChainRulesTest` holds its own to the same table.
    func testTheRulesAreAndroidsToo() {
        func say(_ junction: SharedCorridorSpec.Junction) -> String {
            switch junction {
            case .past(let name): "past \(name)"
            case .before(let name): "before \(name)"
            case .tracesMeet(let after, let before): "meet \(after) \(before)"
            case .lineStart: "start"
            case .lineEnd: "end"
            }
        }
        func say(_ spec: SharedCorridorSpec) -> String {
            func lane(_ lane: RealLineLane?) -> String { lane.map { "\($0.beside) \(Int($0.offset)) \(Int(($0.turnCosine * 100).rounded()))" } ?? "-" }
            return "\(spec.host) [\(say(spec.merge))] [\(say(spec.diverge))] calls \(spec.calls.isEmpty ? "-" : spec.calls.joined(separator: "/")) below \(spec.mergesFromBelow) beside \(lane(spec.besideHost)) approach \(lane(spec.approach))"
        }
        var rows: [String] = []
        for id in ["jrwest:R", "jrwest:S", "jrwest:HRK", "nankai:NK", "nankai:NKA", "nagasakitram:5"] {
            let system = String(id.prefix { $0 != ":" }), network = String(id.dropFirst(system.count + 1))
            let specs = RealLineLaying.corridorSpecs(of: id)
            rows += specs.map { "\(id) on \(say($0))" }
            rows += specs.compactMap(\.leavingBeforeItsLastCall).map { "\(id) or \(say($0))" }
            for joined in [true, false] {
                let chains = RealLineLaying.corridorChains(specs) { _, _, _ in joined }
                rows.append("\(id) chains \(joined) \(chains.isEmpty ? "-" : chains.map { $0.map(\.host).joined(separator: "+") }.joined(separator: " "))")
            }
            let line = RealBranchLine(network: network, english: "", chinese: "", stops: [], system: system)
            rows.append("\(id) leaves \(RealBranchLine.leavesAt(system: system, network: network) ?? "-") right \(RealBranchLine.leavesToTheRight(realLine: id)) lane \(line.sharesALane)")
            for name in ["日根野", "泉佐野"] {
                let loops = RealBranchLine.realLoops(system: system, network: network, name: name, end: false) ?? []
                rows.append("\(id) \(name) \(loops.isEmpty ? "-" : loops.map { "\(Int(($0.0 / RealLineAcquisition.metre * 100).rounded()))/\($0.1)/\($0.2)" }.joined(separator: " "))")
            }
        }
        let aside = RealBranchLine.realLoops(system: "jrwest", network: "R", name: "鶴之丘", end: false) ?? []
        rows.append("where Haruka passes 鶴之丘 \(aside.map { "\(Int(($0.0 / RealLineAcquisition.metre * 100).rounded()))/\($0.1)/\($0.2)" }.joined(separator: " "))")
        XCTAssertEqual(rows.joined(separator: "\n"), Self.rules)
    }

    static let rules = """
        jrwest:R chains true -
        jrwest:R chains false -
        jrwest:R leaves - right false lane true
        jrwest:R 日根野 1100/1/false 1800/2/false
        jrwest:R 泉佐野 -
        jrwest:S on nankai:NKA [past 臨空城] [before 關西機場] calls - below false beside nankai:NKA -25 50 approach -
        jrwest:S chains true nankai:NKA
        jrwest:S chains false nankai:NKA
        jrwest:S leaves 日根野 right true lane true
        jrwest:S 日根野 -
        jrwest:S 泉佐野 -
        jrwest:HRK on jrwest:R [meet 天王寺 美章園] [past 日根野] calls 日根野 below true beside jrwest:R 35 92 approach jrwest:R 15 92
        jrwest:HRK on jrwest:S [past 日根野] [end] calls - below false beside - approach -
        jrwest:HRK or jrwest:R [meet 天王寺 美章園] [before 日根野] calls - below true beside jrwest:R 35 92 approach jrwest:R 15 92
        jrwest:HRK chains true jrwest:R+jrwest:S
        jrwest:HRK chains false jrwest:R jrwest:S
        jrwest:HRK leaves - right false lane true
        jrwest:HRK 日根野 -
        jrwest:HRK 泉佐野 -
        nankai:NK chains true -
        nankai:NK chains false -
        nankai:NK leaves - right false lane false
        nankai:NK 日根野 -
        nankai:NK 泉佐野 1100/1/false 1800/2/false
        nankai:NKA on jrwest:S [past 臨空城] [before 關西機場] calls - below false beside - approach -
        nankai:NKA chains true jrwest:S
        nankai:NKA chains false jrwest:S
        nankai:NKA leaves 泉佐野 right true lane true
        nankai:NKA 日根野 -
        nankai:NKA 泉佐野 -
        nagasakitram:5 on nagasakitram:3 [start] [meet 諏訪神社 市役所] calls 螢茶屋/新中川町/新大工町/諏訪神社 below false beside - approach -
        nagasakitram:5 on nagasakitram:1 [past 西濱町] [meet 新地中華街 醫療中心] calls 新地中華街 below false beside - approach -
        nagasakitram:5 chains true nagasakitram:3 nagasakitram:1
        nagasakitram:5 chains false nagasakitram:3 nagasakitram:1
        nagasakitram:5 leaves - right false lane false
        nagasakitram:5 日根野 -
        nagasakitram:5 泉佐野 -
        where Haruka passes 鶴之丘 1100/1/false -1100/1/true
        """
}
