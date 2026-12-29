import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2386: a line that runs on one line's track and then on
/// another's (Haruka on the Hanwa Line, then on the Kansai Airport Line),
/// and Nankai's Airport Line at the Main Line's own Izumisano, whichever
/// order they are bought in.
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

    /// ① With the Hanwa Line owned Haruka runs on it: one Hineno, and no
    /// track of its own beside the Hanwa Line between Tennoji and Hineno but
    /// the way up at Tennoji. With the Kansai Airport Line on it too, the
    /// three share Hineno's platforms and the airport's; without, or with an
    /// airport line that stands apart from the Hanwa Line (bought before it),
    /// Haruka leaves short of Hineno for two of its own beside the others.
    func testHarukaRunsOnTheHanwaLine() throws {
        for (order, shares) in [
            (["jrwest:R", "jrwest:HRK"], false), (["jrwest:R", "jrwest:S", "jrwest:HRK"], true),
            (["nankai:NK", "jrwest:S", "jrwest:R", "jrwest:HRK"], false),
        ] {
            let world = try Self.bought(order).world, label = "\(order)"
            let hineno = try Self.platforms("日根野", in: world)
            XCTAssertEqual(hineno.stations, 1, label)
            XCTAssertEqual(hineno.own["jrwest:HRK"], shares ? nil : 2, "\(label): \(hineno.own)")
            if shares {
                XCTAssertEqual(hineno.own, ["jrwest:R": 4], label)
                XCTAssertEqual(try Self.platforms("關西機場", in: world).own, ["jrwest:S": 2], label)
            }
            let ends = [try Self.real("天王寺", "jrwest:R", in: world), try Self.real("日根野", "jrwest:R", in: world)]
            XCTAssertEqual(try Self.beside("jrwest:HRK", "jrwest:R", in: world, outside: ends, clear: 1_600), 0, label)
            for id in order { try Self.checkRuns(id, in: world, label) }
        }
    }

    /// The Kansai Airport Line leaves the Hanwa Line's own track past
    /// Hineno, on Nankai's bridge or not: no platforms of its own there.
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

    /// ① Bought before the Hanwa Line it has its own track, and the lines
    /// bought after it are laid as before.
    func testHarukaFirstHasItsOwnTrack() throws {
        for order in [["jrwest:HRK", "jrwest:R", "jrwest:S"], ["jrwest:HRK", "jrwest:S", "jrwest:R"]] {
            let world = try Self.bought(order).world, label = "\(order)"
            XCTAssertEqual(try Self.platforms("日根野", in: world).stations, 1, label)
            for id in order { try Self.checkRuns(id, in: world, label) }
        }
    }

    /// ② Nankai's Airport Line leaves the Main Line at the one Izumisano,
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
        XCTAssertEqual(rows.joined(separator: "\n"), Self.rules)
    }

    static let rules = """
        jrwest:R chains true -
        jrwest:R chains false -
        jrwest:R leaves - right false lane true
        jrwest:R 日根野 1100/1/false 1600/2/false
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
        nankai:NK 泉佐野 1100/1/false 1600/2/false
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
        """
}
