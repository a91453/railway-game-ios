import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1823: Minquan West Road as the demo's real lines lay it
/// (``GameSession/layDemoRealLines(in:routes:)``): the Red Line's island
/// over the Orange Line's, 12 m between their rails, each island's two
/// tracks as far either side of the real line, and nothing else changed.
@MainActor
final class MinquanWestLayoutTests: XCTestCase {
    private typealias Report = DemoRealLinesTrackReportTests
    private nonisolated static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let name = "民權西路"

    /// What was laid, for the tests that look at the same view.
    private static var views: [String: (session: GameSession, view: WorldRegion)] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated { views = [:] }
        super.tearDown()
    }

    /// The demo laid `half` metres each way round `station`.
    private func laid(at station: String, half: Double, islands: Bool = true) async throws -> (session: GameSession, view: WorldRegion) {
        let key = "\(station) \(half) \(islands)"
        if let laid = Self.views[key] { return laid }
        let (session, view) = try Report.game(at: station, in: "mrt", half: half)
        let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: false, only: nil, islands: islands)
        XCTAssertNotNil(outcome, station)
        Self.views[key] = (session, view)
        return (session, view)
    }

    /// A platform's track: its ends and middle in metres, x east and y
    /// south, and its height.
    private struct Track {
        let from: WorldVector
        let to: WorldVector
        let middle: WorldVector
        let z: Double
        let grade: Double
        let structure: TrackStructure

        var way: WorldVector { (to - from).unit }
        var length: Double { (to - from).length }
    }

    private func tracks(of name: String, in world: GameWorld) throws -> [Track] {
        let station = try XCTUnwrap(world.stations.first { $0.name == name }, name)
        XCTAssertEqual(world.stations.filter { $0.name == name }.count, 1, "one station: \(name)")
        return try world.network.platforms(of: station.id).map { platform in
            let geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
            func at(_ along: Int64) -> (plan: WorldVector, z: Double) {
                let position = geometry.location(at: along).position
                return (WorldVector(position.plan) * (1 / Self.metre), Double(position.z) / Self.metre)
            }
            let from = at(platform.start), to = at(platform.end), middle = at((platform.start + platform.end) / 2)
            return Track(from: from.plan, to: to.plan, middle: middle.plan, z: middle.z, grade: abs(from.z - to.z),
                         structure: try XCTUnwrap(world.network.edge(platform.edge)).structure)
        }.sorted { $0.z > $1.z }
    }

    /// How far apart two tracks beside each other are, square to them.
    private func spacing(_ a: Track, _ b: Track) -> Double {
        let way = a.way.dot(b.way) < 0 ? (a.way - b.way).unit : (a.way + b.way).unit
        return abs((b.middle - a.middle).dot(way.normal))
    }

    // MARK: Declared

    func testTheTwoLinesAreDeclaredStoreysOfItTwelveMetresApart() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: try Report.game(at: Self.name, in: "mrt", half: 500).session.world))
        let red = try XCTUnwrap(RealLineLaying.minquanWestStorey(line: "trtc:R", at: Self.name, frame: frame))
        for branch in ["trtc:O_LUZHOU", "trtc:O_XINZHUANG"] {
            let orange = try XCTUnwrap(RealLineLaying.minquanWestStorey(line: branch, at: Self.name, frame: frame), branch)
            XCTAssertEqual((red.over - orange.over) / Self.metre, 12, branch)
            XCTAssertEqual(orange.stations, red.stations, "one ground for both")
            XCTAssertEqual(orange.level, .underground)
        }
        XCTAssertEqual(red.over / Self.metre, -13)
        XCTAssertEqual(red.level, .underground)
        XCTAssertEqual(RealTrackLevel.declaredLines(at: Self.name), ["trtc:O_LUZHOU", "trtc:O_XINZHUANG", "trtc:R"])
        // No other line, and no other station of these.
        XCTAssertNil(RealLineLaying.minquanWestStorey(line: "trtc:G", at: Self.name, frame: frame))
        for station in ["台北車站", "東門", "古亭", "大橋頭", "圓山"] {
            for line in ["trtc:R", "trtc:O_LUZHOU", "trtc:O_XINZHUANG"] {
                XCTAssertNil(RealLineLaying.minquanWestStorey(line: line, at: station, frame: frame), "\(line) \(station)")
            }
        }
        // The purchase sells none of them, and reads no shared track of theirs.
        XCTAssertTrue(SharedCorridorSpec.declared(of: "trtc:O_XINZHUANG").isEmpty)
        XCTAssertFalse(SharedCorridorSpec.declared.contains(.xinzhuangOnLuzhou))
    }

    func testOnlyMinquanWestRoadHasAnIslandSpacing() {
        XCTAssertEqual(DemoRealLines.islandSpacings.mapValues { $0 / DemoRealLines.metre }, [
            "mrt|R|民權西路": 12.4, "mrt|O_LUZHOU|民權西路": 14.6, "mrt|O_XINZHUANG|民權西路": 14.6,
        ])
        // One island for a change of trains across it: 15 m at most.
        XCTAssertTrue(DemoRealLines.islandSpacings.values.allSatisfy { $0 >= 11 * Self.metre && $0 <= 15 * Self.metre })
    }

    // MARK: Laid

    /// Two islands, one over the other, as the real ones stand: what the
    /// station's own storeys on the 3D map ask (decision 1819), in a view of
    /// it alone, one with its neighbours and one across the river past where
    /// the Orange Line's branches part.
    func testTheTwoIslandsAreLaidAsTheRealOnesCross() async throws {
        for half in [900.0, 1_500, 3_000] {
            let (session, _) = try await laid(at: Self.name, half: half)
            let world = session.world, what = "\(Int(half)) m"
            let four = try tracks(of: Self.name, in: world)
            guard four.count == 4 else { return XCTFail("\(what): \(four.count) platforms: \(four.map(\.z))") }
            XCTAssertTrue(four.allSatisfy { $0.structure == .tunnel }, what)
            let red = Array(four[..<2]), orange = Array(four[2...])
            XCTAssertEqual(red[0].z, red[1].z, accuracy: 0.02, what)
            XCTAssertEqual(orange[0].z, orange[1].z, accuracy: 0.02, what)
            XCTAssertEqual(red[0].z - orange[0].z, 12, accuracy: 0.02, "\(what): between the rails")
            XCTAssertEqual(spacing(red[0], red[1]), 12.4, accuracy: 0.05, "\(what): the Red Line's tracks")
            XCTAssertEqual(spacing(orange[0], orange[1]), 14.6, accuracy: 0.05, "\(what): the Orange Line's tracks")
            XCTAssertTrue(four.allSatisfy { $0.grade < 0.02 && $0.length >= 80 }, "\(what): level, and as long as the platforms")

            // The ways the real lines run (seen from above, x east, y
            // south): the model's within 6°.
            func off(_ track: Track, _ way: WorldVector) -> Double { acos(min(1, abs(track.way.dot(way.unit)))) * 180 / .pi }
            for track in red { XCTAssertLessThan(off(track, WorldVector(x: 0.35837, y: 0.93358)), 6, what) }
            for track in orange { XCTAssertLessThan(off(track, WorldVector(x: 1, y: 0)), 6, what) }
            // The one's middle beside the other's as in the model, which has
            // it 4.39 m east and 68.81 m south and takes 12.5 m: 6.6 m off,
            // the islands standing on the real lines' own ways.
            func middle(_ pair: [Track]) -> WorldVector { (pair[0].middle + pair[1].middle) * 0.5 }
            let apart = middle(red) - middle(orange)
            let away = (apart - WorldVector(x: 4.39, y: 68.81)).length
            XCTAssertLessThan(away, 12.5, "\(what): \(apart)")
            XCTAssertEqual(away, 6.6, accuracy: 0.5, "\(what): \(apart)")
            // Enough ground over the Red Line's rails for its storey.
            for track in red {
                for place in [track.from, track.middle, track.to] {
                    let ground = try XCTUnwrap(world.groundHeight(at: (place * Self.metre).plan))
                    XCTAssertGreaterThan(Double(ground) / Self.metre - track.z, 7.2, what)
                }
            }
            // Drawn as islands, each in its own tunnel.
            let scene = Map3DScene(world: world)
            let drawn = Map3DUndergroundStations(world.railwaySnapshot(), point: scene.point, cover: scene.trackCover)
            let station = try XCTUnwrap(world.stations.first { $0.name == Self.name })
            let here = drawn.platforms.filter { $0.station == station.id }
            XCTAssertEqual(here.count, 4, what)
            XCTAssertTrue(here.allSatisfy(\.island), what)
            // The station built storey by storey stands there, the same one
            // whether the ground is solid or seen through.
            let built = try XCTUnwrap(Map3DMinquanWestStation.placement(of: drawn.platforms.map { ($0.station, $0.line) }, cover: scene.trackCover), what)
            XCTAssertEqual(built.station, station.id, what)
            XCTAssertEqual(built, Map3DMinquanWestStation.placement(of: Map3DXRay.platforms(world.railwaySnapshot(), in: scene).map { ($0.station, $0.line) }, cover: scene.trackCover), what)
            print(String(format: "MINQUAN WEST %@: red %.2f m apart at %.2f, orange %.2f m at %.2f, %.2f m between; %.2f m from the model's place",
                         what, spacing(red[0], red[1]), red[0].z, spacing(orange[0], orange[1]), orange[0].z, red[0].z - orange[0].z, away))
        }
    }

    /// Every line through it calls there and at the stations either side,
    /// on track with no gap, and its trains run.
    func testTheLinesRunOnThroughIt() async throws {
        let (session, view) = try await laid(at: Self.name, half: 3_000)
        let world = session.world
        let routes = try Report.routes(in: session, view: view).filter { $0.stops.contains { $0.chinese == Self.name } }
        XCTAssertEqual(routes.map(\.lineKey).sorted(), ["mrt|O_LUZHOU", "mrt|O_XINZHUANG", "mrt|R"])
        func calls(_ line: ServiceLine) -> [String] { line.stops.compactMap { world.station(id: $0)?.name } }
        for route in routes {
            let stops = route.stops.map(\.chinese)
            XCTAssertTrue(world.lines.contains { calls($0) == stops }, "\(route.lineKey): \(stops) in \(world.lines.map(calls))")
        }
        for measure in Report.measure(routes, in: world) {
            XCTAssertEqual(measure.missed, [], measure.route.lineKey)
            XCTAssertEqual(measure.gaps, [], "\(measure.route.lineKey): \(measure.gaps.map(measure.stations(at:)))")
        }
        // The Orange Line's two branches on one pair of tracks as far as
        // Daqiaotou, as they really are.
        for station in ["中山國小", "大橋頭"] {
            XCTAssertEqual(try tracks(of: station, in: world).count, 2, station)
        }
        let through = world.lines.filter { calls($0).contains(Self.name) }
        XCTAssertEqual(through.count, 3)
        var running = world
        running.setSpeed(.normal)
        // Trains of each of the three lines call here from both sides: seen
        // on its platforms' tracks and off them, hour after hour.
        let edges = Set(world.network.platforms(of: try XCTUnwrap(world.stations.first { $0.name == Self.name }).id).map(\.edge))
        var called: [LineID: Set<TrainID>] = [:], left: [LineID: Set<TrainID>] = [:], late = Set<LineID>()
        for minute in 0..<(8 * 60) {
            try running.advance(ticks: 1)
            for train in running.trains {
                guard let line = through.first(where: { $0.assignedTrains.contains(train.id) }),
                      case .onEdge(let traversal, _)? = train.position else { continue }
                if edges.contains(traversal.edge) {
                    called[line.id, default: []].insert(train.id)
                    if minute >= 7 * 60 { late.insert(line.id) }
                } else if called[line.id]?.contains(train.id) == true {
                    left[line.id, default: []].insert(train.id)
                }
            }
        }
        for line in through {
            XCTAssertGreaterThan(left[line.id]?.count ?? 0, 1, "\(line.name): trains that called and went on")
            XCTAssertTrue(late.contains(line.id), "\(line.name): still calling in the last hour")
        }
    }

    /// Wider views end one of the three lines at a station with a platform
    /// on one track only (Sanchong's in this one, Luzhou's and Xiangshan's
    /// in the wider), where the crossover past it had no room: trains get
    /// there from either track.
    func testTheLinesHaveTrainsWhereverTheViewEndsThem() async throws {
        for half in [4_000.0, 6_000] {
            let (session, _) = try await laid(at: Self.name, half: half)
            let world = session.world
            let station = try XCTUnwrap(world.stations.first { $0.name == Self.name }).id
            let through = world.lines.filter { $0.stops.contains(station) }
            XCTAssertEqual(through.count, 3, "\(Int(half)) m")
            for line in through {
                XCTAssertNil(world.lineBrokenLegs(line.id, in: .english)?.text, "\(Int(half)) m, \(line.name)")
                XCTAssertGreaterThan(line.assignedTrains.count, 1, "\(Int(half)) m, \(line.name)")
            }
            XCTAssertEqual(world.network.platforms(of: station).count, 4, "\(Int(half)) m")
        }
    }

    // MARK: Elsewhere

    /// The stations where other lines meet are laid as before: a view
    /// without Minquan West Road to the last node, and in one with it every
    /// other station's tracks at the spacing they had.
    func testNoOtherStationIsLaidOtherwise() async throws {
        for station in ["台北車站", "忠孝復興", "古亭"] {
            let with = try await laid(at: station, half: 1_200).session.world, without = try await laid(at: station, half: 1_200, islands: false).session.world
            XCTAssertNil(with.stations.first { $0.name == Self.name }, station)
            XCTAssertEqual(with.network, without.network, station)
            XCTAssertEqual(with.stations, without.stations, station)
            XCTAssertEqual(with.lines, without.lines, station)
            XCTAssertEqual(with.trains, without.trains, station)
        }
        let world = try await laid(at: Self.name, half: 3_000).session.world
        for station in world.stations where station.name != Self.name {
            let tracks = try tracks(of: station.name, in: world)
            for (index, track) in tracks.enumerated() {
                let beside = tracks.enumerated().filter { $0.offset != index && abs($0.element.z - track.z) < 1 && abs($0.element.way.dot(track.way)) > 0.97 }
                    .map { spacing(track, $0.element) }
                if let nearest = beside.min() { XCTAssertEqual(nearest, 5, accuracy: 0.3, station.name) }
            }
        }
    }

    /// Over flat ground the lines run on the ground as before, no island in
    /// a tunnel among them.
    func testOnFlatGroundItIsLaidAsBefore() async throws {
        func world(islands: Bool) async throws -> GameWorld {
            let real = try BundledRealData.station(Self.name, in: "mrt")
            var world = GameWorld.newGame(anchor: try XCTUnwrap(real.anchor))
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.railways = try BundledRealData.railways()
            session.news.isDemo = true
            let centre = try BundledRealData.point(real.coordinate, in: world), reach = 900 * Self.metre
            let view = WorldRegion(minX: Double(centre.x) - reach, minY: Double(centre.y) - reach, maxX: Double(centre.x) + reach, maxY: Double(centre.y) + reach)
            _ = await session.layDemoRealLines(in: view, routes: .max, anyWidth: false, only: nil, islands: islands)
            return session.world
        }
        let with = try await world(islands: true), without = try await world(islands: false)
        XCTAssertFalse(with.stations.isEmpty)
        XCTAssertEqual(with.network, without.network)
        XCTAssertEqual(with.lines, without.lines)
    }
}
