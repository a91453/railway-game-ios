import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1849 (TOKYO-CORRIDOR-ENGINE-A): two viaducts of a station one
/// over the other, how far a lane's line may turn as the lane says it, and
/// an island held at the shared stations of a line with several lanes.
///
/// The Tokyo lines are not on sale, so the lines here are made up, on flat
/// ground: nothing in them moves when a map's data is refreshed. The last
/// tests hold the lines on sale to the track they had before the decision.
@MainActor
final class TokyoCorridorEngineATests: XCTestCase {
    private typealias Rule = VerticalInterchangeRule
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    // MARK: - Made-up lines

    /// A line to lay: its way and its stops, in metres east and south of
    /// the map's corner of the two.
    private struct Made {
        let system: String
        let network: String
        /// A real line of the system's, which the railways' files must name.
        let colour: String
        let stops: [(name: String, east: Double)]
        /// How far south its way is at each place east.
        let south: (Double) -> Double
        let east: ClosedRange<Double>

        var id: String { "\(system):\(network)" }
        var line: RealBranchLine {
            RealBranchLine(network: network, english: network, chinese: network, stops: stops.map(\.name), system: system, tier: .metro)
        }
    }

    private static let latitude = 23.0, longitude = 120.5

    private static func game(_ lines: [Made]) throws -> GameSession {
        let perNorth = 111_194.9, perEast = 111_194.9 * cos(latitude * .pi / 180)
        func coordinate(_ east: Double, _ south: Double) -> [Double] { [longitude + east / perEast, latitude - south / perNorth] }
        func collection(_ features: [[String: Any]]) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])
        }
        let ways: [[String: Any]] = lines.map { line in
            [
                "type": "Feature", "properties": ["sys": line.system, "name": line.network, "sortKey": 0, "lineKey": line.colour],
                "geometry": ["type": "LineString", "coordinates": stride(from: line.east.lowerBound, through: line.east.upperBound, by: 25).map { coordinate($0, line.south($0)) }],
            ]
        }
        let stations: [[String: Any]] = lines.flatMap { line in
            line.stops.map { stop in
                [
                    "type": "Feature", "properties": ["sys": line.system, "name": stop.name, "lineKey": line.colour],
                    "geometry": ["type": "Point", "coordinates": coordinate(stop.east, line.south(stop.east))],
                ]
            }
        }
        var names: [String: [String: [String: String]]] = [:]
        for line in lines {
            for stop in line.stops { names[line.system, default: [:]][stop.name] = ["en": stop.name, "ja": stop.name] }
        }
        // A train each way every eight minutes, 15 m/s and half a minute's
        // stop at each station.
        let timetables: [[String: Any]] = lines.map { line in
            var runs: [[String: Any]] = []
            for start in stride(from: Int64(5 * 3_600 + 1_800), through: 23 * 3_600, by: 480) {
                for stops in [line.stops, line.stops.reversed()] {
                    var at = start, calls: [[Any]] = []
                    for (index, stop) in stops.enumerated() {
                        if index > 0 { at += Int64(abs(stop.east - stops[index - 1].east) / 15) }
                        let leaves = index == 0 || index == stops.count - 1 ? at : at + 30
                        calls.append([stop.name, at, leaves])
                        at = leaves
                    }
                    runs.append(["train": "\(runs.count + 1)", "days": Array(0..<7), "calls": calls])
                }
            }
            let ends = [line.stops[0].name, line.stops[line.stops.count - 1].name]
            return [
                "id": line.id, "stops": line.stops.map(\.name), "overnight": Dictionary(uniqueKeysWithValues: ends.map { ($0, 2) }),
                "tracks": Dictionary(uniqueKeysWithValues: line.stops.map { ($0.name, 2) }), "runs": runs,
            ]
        }
        let anchor = try XCTUnwrap(GeoAnchor(latitude: Int64(latitude * 10_000_000), longitude: Int64((longitude + 0.04) * 10_000_000)))
        let session = GameSession(
            world: GameWorld.newGame(
                anchor: anchor, bounds: try WorldBounds(width: 1 << 21, height: 1 << 21), balance: Money(1_000_000_000_000), rules: .realistic
            ),
            language: .traditionalChinese
        )
        session.railways = try RealRailways(
            lines: collection(ways), stations: collection(stations), names: JSONSerialization.data(withJSONObject: ["systems": names]),
            metroRuns: RealLineRuns.metroLines(data: JSONSerialization.data(withJSONObject: ["lines": timetables]))
        )
        return session
    }

    /// Buys `lines` in order, laid as `change` has the laying: which laid
    /// each platform.
    private static func buy(_ lines: [Made], on session: GameSession, change: (inout RealLineLaying) -> Void) throws -> [SharedStationLayoutTests.Laid] {
        var laidBy: [TrackPlatform: String] = [:]
        for made in lines {
            var laying = session.realLineLaying
            change(&laying)
            let offer = laying.offer(for: made.line)
            XCTAssertNil(offer.problem, "\(lines.map(\.network)): \(made.network)")
            XCTAssertTrue(session.acquireRealLine(offer), "\(lines.map(\.network)): \(made.network): \(session.message?.text ?? "")")
            for platform in session.world.network.platforms where laidBy[platform] == nil { laidBy[platform] = made.id }
        }
        return SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
    }

    // MARK: - G1: one viaduct over another

    /// A Tokyo Station: the Yamanote Line's viaduct through it, and the
    /// Chuo Line, which comes in from the side, runs along it 2 m off for
    /// its last 300 m, and ends there.
    private static let tokyo = "測試東京"
    private static let yamanote = Made(
        system: "hkmtr", network: "TESTYAMANOTE", colour: "hkmtr|TWL", stops: [("測試上野", 300), (tokyo, 3_300), ("測試品川", 6_300)],
        south: { _ in 0 }, east: 0...6_600
    )
    private static let chuo = Made(
        system: "krtc", network: "TESTCHUO", colour: "krtc|KR", stops: [("測試神田", 300), (tokyo, 3_300)],
        south: { east in
            let t = min(max((3_000 - east) / 2_700, 0), 1)
            return 2 + 600 * t * t * (3 - 2 * t)
        },
        east: 0...3_600
    )

    private static func decks(yamanote: Int = 0, chuo: Int) -> [String: (level: RealTrackLevel, tier: Int)] {
        ["\(Self.yamanote.id)|\(tokyo)": (.elevated, yamanote), "\(Self.chuo.id)|\(tokyo)": (.elevated, chuo)]
    }

    /// The rule: along each other on viaducts, one deck where the tiers
    /// are the same, one over the other the track's clearance apart where
    /// they are not, whatever order the lines are given in.
    func testViaductsOfDifferentTiersStandOneOverTheOther() {
        let rule = Rule.standard, extent = 260 * Self.metre, clearance = Double(TrackStructure.clearance)
        XCTAssertEqual(clearance, 8 * Self.metre)
        let east = WorldVector(x: 1, y: 0)
        func line(_ id: String, tier: Int, level: RealTrackLevel = .elevated, aside: Double = 0, along: Double = 0, way: WorldVector? = nil) -> Rule.Line {
            Rule.Line(id: id, at: WorldVector(x: along * Self.metre, y: aside * Self.metre), way: way ?? east, level: level, tier: tier, extent: extent)
        }
        let yamanote = line("yamanote", tier: 0), chuo = line("chuo", tier: 1, aside: 20)
        XCTAssertEqual(rule.relation(yamanote, chuo), .decked)
        XCTAssertEqual(rule.relation(chuo, yamanote), .decked)
        for lines in [[yamanote, chuo], [chuo, yamanote]] {
            let stood = rule.heights(of: lines)
            XCTAssertEqual(stood.issues, [])
            XCTAssertEqual(stood.storeys, 2)
            XCTAssertEqual(stood.height(of: "yamanote"), 10 * Self.metre)
            XCTAssertEqual(stood.height(of: "chuo"), 10 * Self.metre + clearance)
        }

        // Three abreast on the lower deck stay one height, and a third
        // deck goes over the second, the ground's height under all.
        let whole = [chuo, line("keihin", tier: 0, aside: -15), yamanote, line("tokaido", tier: 0, aside: -30), line("top", tier: 2, aside: 5)]
        let stood = rule.heights(of: whole, ground: 3 * Self.metre)
        XCTAssertEqual(whole.map { stood.height(of: $0.id)! / Self.metre }, [21, 13, 13, 13, 29])
        XCTAssertEqual(stood.storeys, 3)

        // As before: the same tier, whichever it is, is one deck; so are
        // two on the ground and two in a tunnel, whatever their tiers; and
        // lines out of each other's reach are apart.
        XCTAssertEqual(rule.relation(line("a", tier: 1), line("b", tier: 1, aside: 11)), .sideBySide)
        XCTAssertEqual(rule.heights(of: [line("a", tier: 1), line("b", tier: 1, aside: 11)]).storeys, 1)
        for level in [RealTrackLevel.ground, .underground] {
            XCTAssertEqual(rule.relation(line("a", tier: 0, level: level), line("b", tier: 1, level: level, aside: 11)), .sideBySide)
            XCTAssertEqual(rule.heights(of: [line("a", tier: 0, level: level), line("b", tier: 1, level: level, aside: 11)]).storeys, 1)
        }
        XCTAssertEqual(rule.relation(yamanote, line("far", tier: 1, aside: 80)), .apart)
        XCTAssertEqual(rule.relation(yamanote, line("down the line", tier: 1, along: 300)), .apart)
        XCTAssertEqual(rule.relation(yamanote, line("across", tier: 1, way: WorldVector(x: 0, y: 1))), .stacked)
    }

    /// Bought in either order: the Chuo Line's platforms 8 m over the
    /// Yamanote Line's, not moved out beside them; and wherever a track of
    /// the one lies over a track of the other, the clearance between them.
    func testTheChuoLineIsLaidOverTheYamanoteLineInEitherOrder() throws {
        for order in [[Self.yamanote, Self.chuo], [Self.chuo, Self.yamanote]] {
            let said = "\(order.map(\.network))"
            let session = try Self.game(order)
            let laid = try Self.buy(order, on: session) { $0.trackLevels = Self.decks(chuo: 1) }
            let world = session.world
            let stations = world.stations.filter { $0.name == Self.tokyo }
            XCTAssertEqual(stations.count, 1, "\(said): one station")
            let station = try XCTUnwrap(stations.first)
            func heights(_ made: Made) -> Set<Double> {
                Set(laid.filter { $0.station == station.id && $0.line == made.id }.flatMap(\.points).map { Double($0.z) / Self.metre })
            }
            XCTAssertEqual(heights(Self.yamanote), [10], said)
            XCTAssertEqual(heights(Self.chuo), [18], said)
            let pair = try XCTUnwrap(SharedStationLayoutTests.between(Self.yamanote.id, Self.chuo.id, at: station.id, in: laid), said)
            XCTAssertLessThan(pair.distance, 4, "\(said): over each other in the plan, not side by side")

            // Every track of the two: 4 m apart in the plan, or the
            // clearance apart in height.
            let chuo = Set(try XCTUnwrap(world.acquisition(of: Self.chuo.id)?.track)), yamanote = Set(try XCTUnwrap(world.acquisition(of: Self.yamanote.id)?.track))
            func points(_ edges: Set<TrackEdgeID>) -> [WorldCoordinate] {
                edges.sorted().flatMap { id -> [WorldCoordinate] in
                    guard let geometry = world.trackGeometry(of: id), let length = world.network.edge(id)?.length else { return [] }
                    return stride(from: 0, through: length, by: 4 * Int(WorldCoordinate.unitsPerMetre)).map { geometry.location(at: $0).position }
                }
            }
            let below = Dictionary(grouping: points(yamanote)) { $0.x / (8 * WorldCoordinate.unitsPerMetre) }
            var over = 0, least = Double.infinity
            for p in points(chuo) {
                let cell = p.x / (8 * WorldCoordinate.unitsPerMetre)
                for q in (cell - 1...cell + 1).flatMap({ below[$0] ?? [] }) where hypot(Double(p.x - q.x), Double(p.y - q.y)) < 4 * Self.metre {
                    over += 1
                    least = min(least, Double(p.z - q.z) / Self.metre)
                }
            }
            XCTAssertGreaterThan(over, 0, said)
            XCTAssertGreaterThanOrEqual(least, 8, said)
        }
    }

    /// The same two with one tier, as every pair of viaducts was before:
    /// no storeys, one height, and the second moved out an island's width.
    func testViaductsOfOneTierAreStillSideBySide() throws {
        let order = [Self.yamanote, Self.chuo]
        let session = try Self.game(order)
        let laid = try Self.buy(order, on: session) { $0.trackLevels = Self.decks(chuo: 0) }
        let station = try XCTUnwrap(session.world.stations.first { $0.name == Self.tokyo })
        let pair = try XCTUnwrap(SharedStationLayoutTests.between(Self.yamanote.id, Self.chuo.id, at: station.id, in: laid))
        XCTAssertEqual(pair.height, 0, accuracy: 0.5)
        XCTAssertEqual(pair.distance, RealLineAcquisition.islandSpacing / Self.metre, accuracy: 1)
    }

    /// No station on sale asks for a deck: each pair of lines declared at
    /// a station up on viaducts of different tiers crosses there.
    func testNoStationOnSaleIsDecked() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, held: true)
        let railways = try XCTUnwrap(session.railways), frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let traces = try XCTUnwrap(session.realRailwayTraces), laying = session.realLineLaying
        var storeys = 0
        for key in RealTrackLevel.declared.keys.sorted() where !key.hasPrefix("trtc:") {
            let parts = key.split(separator: "|").map(String.init)
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == parts[0] }, key)
            guard let storey = laying.storey(of: line, at: parts[1], railways: railways, frame: frame, traces: traces) else { continue }
            storeys += 1
            XCTAssertTrue(storey.deckEnds.isEmpty, key)
        }
        XCTAssertGreaterThan(storeys, 10)
        XCTAssertFalse(RealTrackLevel.declared.keys.contains { $0.hasSuffix("|東京") }, "Tokyo's lines are declared with their map")
    }

    // MARK: - G3: how far a lane's line may turn

    /// `way` 10 m off a straight line and turned `degrees` off it, kept in
    /// a lane 25 m off: how far it was moved where the two are nearest.
    private func moved(turned degrees: Double, lane: RealLineLane) -> Double {
        let metre = Self.metre, angle = degrees * .pi / 180
        let other = WorldPath([WorldVector(x: -2_000 * metre, y: 0), WorldVector(x: 2_000 * metre, y: 0)])
        let along = WorldVector(x: cos(angle), y: sin(angle)), at = WorldVector(x: 0, y: 10 * metre)
        let way = WorldPath([at - along * (1_000 * metre), at + along * (1_000 * metre)])
        let laid = RealLineLaying.keptInLane(way, beside: other, lane: lane, offset: lane.offset * metre, islands: [], platform: 0)
        return laid.points.map { way.nearest($0).away }.max()! / metre
    }

    /// The lanes on sale turn as they did when the angle was written into
    /// the laying: 60° beside the Kansai Airport Line, 23° beside the
    /// Hanwa Line, 37° beside every other.
    func testTheLanesOnSaleTurnAsBefore() {
        var said: [String: Double] = [:]
        for (line, lanes) in RealBranchLine.declaredLanes {
            for lane in lanes { said["\(line) beside \(lane.beside) \(lane.offset)"] = lane.turnCosine }
        }
        XCTAssertEqual(said, [
            "hkmtr:AEL beside hkmtr:TCL 25.0": 0.8, "hkmtr:DRL beside hkmtr:TCL -45.0": 0.8,
            "jrwest:HRK beside jrwest:A -26.0": 0.8, "jrwest:HRK beside jrwest:O 25.0": 0.8,
            "jrwest:HRK beside jrwest:S 30.0": 0.5, "nankai:NKA beside jrwest:S 25.0": 0.5,
        ])
        // Haruka runs on the Hanwa Line's own track (decision 2416); where it
        // cannot, its lane beside that line is the one it had.
        XCTAssertEqual(SharedCorridorSpec.harukaOnHanwa.besideHost, RealLineLane(beside: "jrwest:R", offset: 35, turnCosine: 0.92))
        XCTAssertEqual(RealBranchLine.lanes(of: "jrwest:HRK").map(\.beside), ["jrwest:A", "jrwest:O", "jrwest:S"], "in the order they are laid")
        XCTAssertEqual(RealBranchLine.lanes(of: "hkmtr:TCL"), [])
        // Hong Kong's are held to an island, as before, and Nankai's
        // Airport Line since decision 2049; Haruka is not.
        XCTAssertEqual(Set(RealBranchLine.declaredLanes.filter { $0.value.contains(where: \.sharesIslands) }.keys), ["hkmtr:AEL", "hkmtr:DRL", "nankai:NKA"])
    }

    /// Each lane moves a way just inside its angle and leaves one just
    /// outside it, whichever line it is beside: the angle is the lane's.
    func testALaneTurnsAsFarAsItSays() throws {
        let besideHanwa = try XCTUnwrap(SharedCorridorSpec.harukaOnHanwa.besideHost)
        for lane in RealBranchLine.lanes(of: "jrwest:HRK").filter({ $0.beside == "jrwest:S" })
            + [besideHanwa, RealLineLane(beside: "test:NEW", offset: 25), RealLineLane(beside: "test:NEW", offset: 25, turnCosine: cos(50 * .pi / 180))] {
            let limit = acos(lane.turnCosine) * 180 / .pi
            XCTAssertGreaterThan(moved(turned: limit - 1, lane: lane), 5, "\(lane) at \(limit - 1)°")
            XCTAssertLessThan(moved(turned: limit + 1, lane: lane), 0.01, "\(lane) at \(limit + 1)°")
        }
        // Beside the Kansai Airport Line or not, only what the lane says.
        XCTAssertLessThan(moved(turned: 50, lane: RealLineLane(beside: "jrwest:S", offset: 30)), 0.01)
        XCTAssertGreaterThan(moved(turned: 30, lane: RealLineLane(beside: "jrwest:R", offset: 35)), 5)
    }

    // MARK: - G4: an island at the shared stations of a line of several lanes

    /// Two lines end to end 700 m apart, and one drawn over both, calling
    /// at a station of each, which crosses from the south of the one to the
    /// north of the other between them.
    private static let west = Made(
        system: "hkmtr", network: "TCL", colour: "hkmtr|TCL", stops: [("測試西", 300), ("測試共用一", 2_300), ("測試西端", 4_300)],
        south: { _ in 0 }, east: 0...4_600
    )
    private static let east = Made(
        system: "osakametro", network: "M", colour: "osakametro|M", stops: [("測試東端", 5_900), ("測試共用二", 7_900), ("測試東", 9_900)],
        south: { _ in 0 }, east: 5_600...10_200
    )
    private static let long = Made(
        system: "krtc", network: "TESTLONG", colour: "krtc|KR",
        stops: [("測試起", 1_100), ("測試共用一", 2_300), ("測試中", 5_100), ("測試共用二", 7_900), ("測試終", 9_100)],
        south: { east in
            func from(_ a: Double, to b: Double, over: ClosedRange<Double>) -> Double {
                let t = min(max((east - over.lowerBound) / (over.upperBound - over.lowerBound), 0), 1)
                return a + (b - a) * t * t * (3 - 2 * t)
            }
            return from(3, to: 38, over: 2_600...3_600) + from(0, to: -76, over: 4_700...5_500) + from(0, to: 35, over: 6_000...7_000)
        },
        east: 800...9_400
    )

    private static func lanes(sharing: Bool) -> [String: [RealLineLane]] {
        [long.id: [
            RealLineLane(beside: west.id, offset: 35, sharesIslands: sharing), RealLineLane(beside: east.id, offset: -35, sharesIslands: sharing),
        ]]
    }

    /// The nearest two tracks of the long line and another at a station,
    /// in metres.
    private func gap(_ name: String, to other: Made, in laid: [SharedStationLayoutTests.Laid], _ world: GameWorld) throws -> Double {
        let station = try XCTUnwrap(world.stations.first { $0.name == name }, name)
        let pair = try XCTUnwrap(SharedStationLayoutTests.between(Self.long.id, other.id, at: station.id, in: laid), name)
        XCTAssertLessThanOrEqual(pair.height, 0.5, "\(name): one height")
        return pair.distance
    }

    /// Asked for, each of its lanes is held to an island at the station it
    /// shares with that lane's line, 11 m between their nearest tracks, on
    /// the right of the one and the left of the other, whichever is bought
    /// first; between the stations it is out in its lanes.
    func testEveryLaneOfALineSharesAnIsland() throws {
        let island = RealLineAcquisition.islandSpacing / Self.metre
        XCTAssertEqual(island, 11)
        for order in [[Self.west, Self.east, Self.long], [Self.long, Self.east, Self.west]] {
            let session = try Self.game(order)
            let laid = try Self.buy(order, on: session) { $0.lanes = Self.lanes(sharing: true) }
            let world = session.world, said = "\(order.map(\.network))"
            XCTAssertEqual(try gap("測試共用一", to: Self.west, in: laid, world), island, accuracy: 0.5, said)
            XCTAssertEqual(try gap("測試共用二", to: Self.east, in: laid, world), island, accuracy: 0.5, said)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], said)
        }
    }

    /// Not asked for, as Haruka does not in any of its lanes, it keeps
    /// its whole lane at the shared stations too.
    func testALaneThatDoesNotAskKeepsItsOffset() throws {
        let order = [Self.west, Self.east, Self.long]
        let session = try Self.game(order)
        let laid = try Self.buy(order, on: session) { $0.lanes = Self.lanes(sharing: false) }
        XCTAssertGreaterThan(try gap("測試共用一", to: Self.west, in: laid, session.world), 25)
        XCTAssertGreaterThan(try gap("測試共用二", to: Self.east, in: laid, session.world), 25)
    }

    /// The way itself, between two shared stations of one lane: held to
    /// the island over the platforms, out in the lane 200 m past them.
    func testTheWayComesInToTheIslandAndGoesBackOut() throws {
        let metre = Self.metre, lane = RealLineLane(beside: "test:HOST", offset: 35, sharesIslands: true)
        let other = WorldPath([WorldVector(x: 0, y: 0), WorldVector(x: 6_000 * metre, y: 0)])
        let way = WorldPath([WorldVector(x: 0, y: 2 * metre), WorldVector(x: 6_000 * metre, y: 2 * metre)])
        let islands = [1_500.0, 4_500].map { (along: $0 * metre, offset: 16 * metre) }
        let laid = RealLineLaying.keptInLane(way, beside: other, lane: lane, offset: 35 * metre, islands: islands, platform: 300 * metre)
        func aside(_ east: Double) -> Double { laid.points.min { abs($0.x - east * metre) < abs($1.x - east * metre) }!.y / metre }
        for east in [1_250.0, 1_500, 1_750, 4_250, 4_500, 4_750] { XCTAssertEqual(aside(east), 16, accuracy: 0.2, "\(east) m") }
        for east in [900.0, 2_100, 3_000, 3_900, 5_100] { XCTAssertEqual(aside(east), 35, accuracy: 0.2, "\(east) m") }
        XCTAssertTrue(laid.points.allSatisfy { $0.y >= 15.8 * metre && $0.y <= 35.2 * metre })
    }

    /// Beside a loop line, whose first station is no end: the island is
    /// the same width off it there as at its others.
    func testALoopLinesFirstStationIsNoEnd() throws {
        var ring = try XCTUnwrap(Self.game([Self.yamanote]).railways?.metroRuns[Self.yamanote.id])
        let own = try XCTUnwrap(Self.game([Self.chuo]).railways?.metroRuns[Self.chuo.id])
        func held(at beside: Int, _ runs: RealLineRuns) -> Double {
            RealLineLaying.laneIsland(at: 1, of: Self.chuo.line, runs: own, beside: beside, besideLine: Self.yamanote.line, besideRuns: runs, side: 1)
        }
        XCTAssertNotEqual(held(at: 0, ring), held(at: 1, ring), "an end has its loops")
        ring.ring = true
        XCTAssertEqual(held(at: 0, ring), held(at: 1, ring))
        XCTAssertEqual(held(at: 2, ring), held(at: 1, ring))
    }
    // MARK: - The lines on sale, laid as before

    /// 64-bit FNV-1a of every node of `acquisition`'s track.
    private static func track(_ acquisition: RealLineAcquisition) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ value: Int64) { hash = (hash ^ UInt64(bitPattern: value)) &* 0x0000_0100_0000_01b3 }
        for piece in acquisition.pieces {
            add(Int64(piece.nodes.count))
            for node in piece.nodes {
                add(node.x)
                add(node.y)
                add(node.z)
            }
        }
        return String(hash, radix: 16)
    }

    /// Lays each line in turn, and buys it where `buying`: its track, to
    /// the unit, is what `main` laid before the decision (measured at
    /// 390623a3). A refresh of a map's own data moves these; a change to
    /// how lines are laid must say why.
    private func laidAsBefore(_ session: GameSession, _ before: [(id: String, track: String)], buying: Bool = true, line: UInt = #line) throws {
        for (id, track) in before {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id, line: line)
            let offer = session.realLineOffer(for: real)
            XCTAssertEqual(try Self.track(XCTUnwrap(offer.acquisition, "\(id): \(offer.problem ?? "")")), track, id, line: line)
            if buying { XCTAssertTrue(session.acquireRealLine(offer), id, line: line) }
        }
    }

    /// Zhuzhong and the Danhai light rail's shared stretch. The Danhai
    /// light rail's two moved with decision 1845: both main tracks run to
    /// the platforms at Kanding and at Fisherman's Wharf (Fisherman's Wharf
    /// restored its two overnight loops on level 2 in decision 1897).
    /// Decision 2409 moved `ntdlrt:V`'s Hongshulin real platform from the
    /// Red Line MRT platform back to the light-rail platform.
    func testTaiwansSharedStationsAreLaidAsBefore() throws {
        try laidAsBefore(
            RealLineAcquisitionTests.game(round: "NEIWAN", side: 1 << 21, heights: true),
            [
                ("tra:LIUJIA", "ac43b5eb8cb16a83"),
                ("tra:NEIWAN", "1ab501fcb68a4e5f"),
            ]
        )
        try laidAsBefore(
            RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true),
            [
                ("ntdlrt:V", "55921c1db3c1afd7"),
                ("ntdlrt:VB", "fb35a0b8f471a413"),
            ]
        )
    }

    /// The three lines on one track, the Tung Chung Line first and the
    /// Airport Express first: the lanes held to an island.
    /// The Tung Chung Line bought first is as laid since decision 1846,
    /// merged beside this one, which lowered its depot's leads at Siu Ho
    /// Wan by half a metre. Decision 2406 drew the Airport Express on its own
    /// one of the pair of tracks, and its bridges and tunnels, which both
    /// lines are laid by, with it: no node of the two lines moved more than
    /// 3 units (5 cm), nor 1 up or down. The Disneyland Line's did not move.
    /// Decision 2409 moved Sunny Bay's `hkmtr:DRL` real platform from the
    /// Tung Chung Line to platform 3. Decision 2493 moved the Tung Chung
    /// Line's second track out round Olympic's platforms; the other two
    /// lines' tracks did not move in either order.
    func testHongKongsLanesAreLaidAsBefore() throws {
        try laidAsBefore(
            HongKongMapTests.hongKong(),
            [
                ("hkmtr:TCL", "ebd52f96bd4e06ee"),
                ("hkmtr:AEL", "14d38f7be904973e"),
                ("hkmtr:DRL", "668af68cfadf7284"),
            ]
        )
        try laidAsBefore(
            HongKongMapTests.hongKong(),
            [
                ("hkmtr:AEL", "5422566c3cc34138"),
                ("hkmtr:TCL", "14511326d0028258"),
                ("hkmtr:DRL", "da239c388b36d0e3"),
            ]
        )
    }

    /// Hakata and Nakasu-Kawabata.
    func testFukuokasSharedStationsAreLaidAsBefore() throws {
        try laidAsBefore(
            FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine),
            [
                ("fksubway:K", "8272108a371db24c"),
                ("fksubway:H", "bea2e48a2b2ddf0b"),
                ("fksubway:N", "2e845930141ef0cd"),
            ]
        )
    }

    /// The Haruka's four lanes, the Nankai Airport Line's one, and the
    /// lines of Shin-Osaka's viaducts, each laid with nothing bought (the
    /// whole map, bought in turn, takes minutes: decision 1849 has it).
    /// The Nankai Airport Line's moved with decision 2049, which holds it
    /// to an island beside the Kansai Airport Line at Rinku Town and the
    /// airport. The Haruka's moved with decision 2236, which lays it level at
    /// 10 m on Sky Gate Bridge R and brings its viaduct down to it, and with
    /// decision 2459, which lays it over the JR Kyoto Line at Senrioka, and
    /// with decision 2549, which lays it 6 m further off that line's drawing,
    /// clear of its fast tracks; the other two are as they were.
    func testKansaisStoreysAndLanesAreLaidAsBefore() throws {
        try laidAsBefore(
            RealLineDualGroundTests.game(.kansai, flat: false, everything: true),
            [
                ("jrwest:HRK", "9b8646655c603156"),
                ("nankai:NKA", "183b371f701715ff"),
                ("osakametro:M", "5b9bbfe04b4b850d"),
                ("tokaidoshinkansen:TK", "456724fc9bd591f"),
            ],
            buying: false
        )
    }

    /// Rovaniemi in both orders. `vr:KJA` moved with decision 2162, which
    /// runs it single-track across the Ounaskoski road-and-rail bridge
    /// (`RealLineTerminalThroatsLapland`); `vr:MUL` is as it was.
    func testRovaniemisSharedStationIsLaidAsBefore() throws {
        try laidAsBefore(
            RovaniemiRailwaysTests.rovaniemi(),
            [
                ("vr:KJA", "e841814a1f0531c0"),
                ("vr:MUL", "ecc42abc45d25f2c"),
            ]
        )
        try laidAsBefore(
            RovaniemiRailwaysTests.rovaniemi(),
            [
                ("vr:MUL", "e1c25a45e042cec"),
                ("vr:KJA", "2085026b1f11f205"),
            ]
        )
    }
}
