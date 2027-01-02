import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// The high-speed demo (ARCHITECTURE decision 170, the author's idea of
/// 2026-10-11): the real Taiwan High Speed Rail, bought (decision 2354) in a
/// whole-Taiwan game and running its real day.
final class HighSpeedDemoTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// The app's railways: the line is laid from the data a bought line is
    /// (its runs of `metro_runs.json`, decision 993).
    static func railways() throws -> RealRailways { try BundledRealData.railways() }

    /// The app's heights (decision 281: the line is laid over them).
    static let heights = try? HeightGrid(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_heights.dat")))

    static let population = try? PopulationGrid(
        data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_population.json"))
    )

    static let places = try? PlaceGrid(
        data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_places.json"))
    )

    static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// The demo with the line bought, and not run: the tracks, the stations
    /// and the sets as they stand at midnight. Bought once for every test
    /// that needs it: it takes some twenty seconds in a debug build.
    static let built: Result<(world: GameWorld, tracks: Tracks), Error> = Result {
        let world = try HighSpeedDemo.bought(in: .english, railways: railways(), heights: XCTUnwrap(heights))
        return (world, try Tracks(world: world))
    }

    /// The line's tracks, read off the world: which edges its trains run on
    /// each way, and each way's through track from Nangang to Zuoying.
    struct Tracks {
        /// The twelve stations, north to south.
        let stations: [StationID]
        /// The edges of the line's legs and through ways, and the way along
        /// each its trains run, southbound and northbound.
        private(set) var south: [TrackEdgeID: TrackEdgeDirection] = [:]
        private(set) var north: [TrackEdgeID: TrackEdgeDirection] = [:]
        /// The way from Nangang to Zuoying past every station between, and
        /// back.
        let through: (south: [TrackTraversal], north: [TrackTraversal])
        /// The same as a line, in world units.
        let path: (south: WorldPath, north: WorldPath)
        /// The loops beside each way's through track with a platform.
        private(set) var loops: (south: Set<TrackEdgeID>, north: Set<TrackEdgeID>) = ([], [])

        init(world: GameWorld) throws {
            let line = try XCTUnwrap(world.lines.first)
            // The line runs from its last station to its first.
            let stations = Array(line.stops.reversed())
            self.stations = stations
            let journey = try XCTUnwrap(world.lineJourney(line.id))
            func order(_ stop: Int) -> Int { stations.firstIndex(of: line.stops[stop])! }
            // The edge the train stands on at an end of the line, the way it
            // leaves: a leg's path holds only the edges entered after it.
            var ends: [Bool: TrackTraversal] = [:]
            var here = switch journey.start { case .onEdge(let traversal, _): traversal }
            var heading: Bool?
            for leg in journey.legs {
                let southbound = order(leg.to) > order(leg.from)
                if let heading, heading != southbound { here = here.reversed }
                heading = southbound
                if order(leg.from) == (southbound ? 0 : stations.count - 1) { ends[southbound] = here }
                for traversal in [here] + leg.path.traversals {
                    if southbound { south[traversal.edge] = traversal.direction } else { north[traversal.edge] = traversal.direction }
                }
                here = leg.path.traversals.last ?? here
            }
            func way(from end: TrackTraversal?, to station: StationID?) throws -> [TrackTraversal] {
                let end = try XCTUnwrap(end), station = try XCTUnwrap(station)
                let platform = try XCTUnwrap(world.network.platforms.first { $0.edge == end.edge }), length = try XCTUnwrap(world.network.edge(end.edge)).length
                let start = TrainPosition.onEdge(end, offset: end.direction == .forward ? platform.end : length - platform.start)
                return try XCTUnwrap(world.path(from: start, toStation: station)).traversals
            }
            through = (try way(from: ends[true], to: stations.last), try way(from: ends[false], to: stations.first))
            func drawn(_ way: [TrackTraversal]) throws -> WorldPath {
                WorldPath(try way.flatMap { traversal in
                    let points = try XCTUnwrap(world.trackGeometry(of: traversal.edge)).points.map { WorldVector(x: Double($0.x), y: Double($0.y)) }
                    return traversal.direction == .forward ? points : points.reversed()
                })
            }
            path = (try drawn(through.south), try drawn(through.north))
            for traversal in through.south { south[traversal.edge] = traversal.direction }
            for traversal in through.north { north[traversal.edge] = traversal.direction }
            for station in stations.dropFirst().dropLast() {
                for platform in world.network.platforms(of: station) where world.isPassingLoop(edge: platform.edge) {
                    let geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
                    let at = geometry.location(at: (platform.start + platform.end) / 2).position, point = WorldVector(x: Double(at.x), y: Double(at.y))
                    if path.south.nearest(point).away < path.north.nearest(point).away {
                        loops.south.insert(platform.edge)
                    } else {
                        loops.north.insert(platform.edge)
                    }
                }
            }
        }

        /// The edges only southbound trains run on, and only northbound.
        var southbound: Set<TrackEdgeID> { Set(south.keys).subtracting(north.keys) }
        var northbound: Set<TrackEdgeID> { Set(north.keys).subtracting(south.keys) }

        /// Whether a train travelling `traversal` runs against its track: the
        /// other way than its way's trains along an edge only they run on.
        func isAgainst(_ traversal: TrackTraversal) -> Bool {
            switch (south[traversal.edge], north[traversal.edge]) {
            case (let way?, nil), (nil, let way?): way != traversal.direction
            default: false
            }
        }
    }

    /// The demo as the game opens it, with the people round its stations.
    static let opened: Result<GameWorld, Error> = Result {
        try HighSpeedDemo.make(in: .english, railways: railways(), population: population, places: places, heights: XCTUnwrap(heights))
    }

    // MARK: - The track and the stations

    func testItBuildsTheRealHighSpeedRailsTwelveStations() throws {
        let (world, tracks) = try Self.built.get()
        XCTAssertEqual(
            tracks.stations.map { world.station(id: $0)?.name },
            ["Nangang", "Taipei", "Banqiao", "Taoyuan", "Hsinchu", "Miaoli", "Taichung", "Changhua", "Yunlin", "Chiayi", "Tainan", "Zuoying"]
        )
        XCTAssertEqual(world.stations.count, 16)
        XCTAssertEqual(
            Set(world.stations.filter(\.isDepot).map(\.name)),
            ["Nangang Sidings", "Wuri Depot", "Yanchao Main Workshop", "Zuoying Depot"]
        )
    }

    /// Decisions 221, 993, 2548 and 2576: the depots stand where OpenStreetMap
    /// has the real ones, every siding's platform within a kilometre of the
    /// real yard, matching the bought line's real depots.
    func testItsDepotsStandWhereTheRealOnesDo() throws {
        let (world, _) = try Self.built.get()
        let real: [(name: String, latitude: Double, longitude: Double, sidings: Int)] = [
            ("Nangang Sidings", 25.054325, 121.617250, 10),
            ("Wuri Depot", 24.093566, 120.624164, 10),
            ("Yanchao Main Workshop", 22.7675, 120.3462, 6),
            ("Zuoying Depot", 22.696992, 120.318536, 21),
        ]
        for yard in real {
            let depot = try XCTUnwrap(world.stations.first { $0.name == yard.name })
            let point = WorldVector(HighSpeedDemo.frame.worldPosition(latitude: yard.latitude, longitude: yard.longitude))
            let platforms = world.network.platforms(of: depot.id)
            XCTAssertEqual(platforms.count, yard.sidings, yard.name)
            for platform in platforms {
                let at = try XCTUnwrap(world.trackGeometry(of: platform.edge)).location(at: (platform.start + platform.end) / 2).position
                XCTAssertLessThan((WorldVector(x: Double(at.x), y: Double(at.y)) - point).length / Self.metre, 1_000, yard.name)
            }
        }
        XCTAssertEqual(try XCTUnwrap(world.lines.first).depots.count, 4)
    }

    func testItsStationsStandWhereTheRealOnesDo() throws {
        let (world, tracks) = try Self.built.get()
        let railways = try Self.railways()
        for (id, name) in zip(tracks.stations, HighSpeedDemo.stationNames) {
            let station = try XCTUnwrap(world.station(id: id))
            let real = try XCTUnwrap(railways.stations.first { $0.id == "thsr_sched|\(name)" }).coordinate
            let point = WorldVector(HighSpeedDemo.frame.worldPosition(latitude: real.latitude, longitude: real.longitude))
            // The platform is on the track, which passes the real station
            // within a few hundred metres.
            XCTAssertLessThan((WorldVector(x: Double(station.point.x), y: Double(station.point.y)) - point).length / Self.metre, 500, name)
        }
    }

    /// Decision 281: laid over the app's heights at the heights the real
    /// line's structures ask for (`rail_structures.json`, the High Speed
    /// Rail's): up on the real viaducts, down in the real tunnels, and on
    /// the ground away from them; Nangang, Taipei, Banqiao and Taoyuan under
    /// the ground, Hsinchu to Tainan up on the viaduct.
    func testItsTrackFollowsTheRealStructures() throws {
        let (world, tracks) = try Self.built.get()
        XCTAssertTrue(world.ground.isMapped)
        // The southbound track's kind every 8 m, by the 256 m square it is in.
        let square = 256 * Self.metre
        func key(_ point: WorldVector) -> [Int] { [Int((point.x / square).rounded(.down)), Int((point.y / square).rounded(.down))] }
        var built: [[Int]: [(point: WorldVector, kind: TrackSectionKind)]] = [:]
        for id in tracks.through.south.map(\.edge) {
            let edge = try XCTUnwrap(world.network.edge(id)), geometry = try XCTUnwrap(world.trackGeometry(of: id))
            for span in edge.sectionSpans where span.end > span.start {
                for point in geometry.points(from: span.start, to: span.end) {
                    let vector = WorldVector(x: Double(point.x), y: Double(point.y))
                    built[key(vector), default: []].append((vector, span.kind))
                }
            }
        }
        func kind(at point: WorldVector) -> TrackSectionKind? {
            let (x, y) = (key(point)[0], key(point)[1])
            let near = (x - 1...x + 1).flatMap { i in (y - 1...y + 1).flatMap { j in built[[i, j]] ?? [] } }
            return near.min { ($0.point - point).length < ($1.point - point).length }?.kind
        }
        let path = tracks.path.south
        let carried = try XCTUnwrap(Self.railways().structures).stretches(along: path, frame: HighSpeedDemo.frame, system: "thsr_sched")
        var viaduct = (up: 0, all: 0), tunnel = (down: 0, all: 0), ground = (off: 0, all: 0)
        for distance in stride(from: 0, through: path.length, by: 64 * Self.metre) {
            guard let kind = kind(at: path.point(at: distance)) else { continue }
            let inside = carried.first {
                $0.range.upperBound - $0.range.lowerBound >= TrackRise.shortestCarried
                    && ($0.range.lowerBound + TrackRise.carriedInset...$0.range.upperBound - TrackRise.carriedInset).contains(distance)
            }
            switch inside?.kind {
            case .bridge?:
                viaduct.all += 1
                viaduct.up += [.viaduct, .bridge].contains(kind) ? 1 : 0
            case .tunnel?:
                tunnel.all += 1
                tunnel.down += kind == .tunnel ? 1 : 0
            case nil:
                guard !carried.contains(where: { ($0.range.lowerBound - 200 * Self.metre...$0.range.upperBound + 200 * Self.metre).contains(distance) }) else { continue }
                ground.all += 1
                ground.off += [.viaduct, .tunnel].contains(kind) ? 1 : 0
            }
        }
        // Decision 2354: the bought line's, laid by ``RealLineLaying``
        // within the grade real lines are sold at: every 64 m, 3,806 of
        // 4,316 on the real viaducts up on one. The rest are short bridges
        // between the tunnels of Hsinchu, Miaoli and Taichung, which it
        // runs under; the demo's own track, which had no buyer, climbed to
        // 98% of them.
        XCTAssertGreaterThan(viaduct.all, 4_000)
        XCTAssertGreaterThanOrEqual(Double(viaduct.up), 0.88 * Double(viaduct.all), "\(viaduct)")
        XCTAssertGreaterThan(tunnel.all, 800)
        XCTAssertGreaterThanOrEqual(Double(tunnel.down), 0.85 * Double(tunnel.all), "\(tunnel)")
        // The real line is hardly ever on the ground: 43 places, 11 of them
        // between two such bridges, so under the ground with them.
        XCTAssertGreaterThan(ground.all, 40)
        XCTAssertLessThanOrEqual(ground.off, 11, "\(ground)")
        // The stations' platforms: the four in the north under the ground,
        // the next seven up on the viaduct.
        for index in 0...10 {
            let station = try XCTUnwrap(world.station(id: tracks.stations[index])), name = station.name
            for platform in world.trackPlatforms(of: station.id) {
                let edge = try XCTUnwrap(world.network.edge(platform.edge)), geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
                let middle = (platform.start + platform.end) / 2
                let rail = geometry.height(at: middle)
                let under = try XCTUnwrap(world.groundHeight(at: geometry.location(at: middle).position.plan))
                let kind = try XCTUnwrap(edge.sectionSpans.first { $0.start <= middle && middle <= $0.end }).kind
                if index <= 3 {
                    XCTAssertEqual(kind, .tunnel, name)
                    XCTAssertLessThan(rail - under, -TrackSectionRules.deepestCutting, "\(name) stands \((rail - under) / 64) m down")
                } else {
                    XCTAssertEqual(kind, .viaduct, name)
                    XCTAssertGreaterThan(rail - under, TrackSectionRules.highestFill, "\(name) stands \((rail - under) / 64) m up")
                }
            }
        }
    }

    func testItsTrackIsTheRealAlignmentsLength() throws {
        let (world, tracks) = try Self.built.get()
        func length(_ way: [TrackTraversal]) -> Double {
            Double(way.reduce(0) { $0 + (world.network.edge($1.edge)?.length ?? 0) }) / Self.metre / 1_000
        }
        // From Nangang's platform to Zuoying's: 350.7 km along the real
        // line's shape (`thsr_track.json`, Zuoying's `d`); the two ways as
        // long within a few metres.
        XCTAssertEqual(length(tracks.through.south), 350.7, accuracy: 0.5)
        XCTAssertEqual(length(tracks.through.north), length(tracks.through.south), accuracy: 0.5)
    }

    /// Double track: between the stations the northbound track runs 5 m
    /// beside the southbound one; the game would refuse track closer than
    /// 4 m (``GameError/trackTooClose(_:)``).
    func testItsTwoTracksRunSideBySide() throws {
        let (world, tracks) = try Self.built.get()
        let platforms = tracks.stations.flatMap { world.network.platforms(of: $0) }.compactMap { platform -> WorldVector? in
            world.trackGeometry(of: platform.edge).map { $0.location(at: (platform.start + platform.end) / 2).position }.map { WorldVector(x: Double($0.x), y: Double($0.y)) }
        }
        var apart: [Double] = []
        for traversal in tracks.through.north {
            let geometry = try XCTUnwrap(world.trackGeometry(of: traversal.edge)), at = geometry.location(at: geometry.length / 2).position
            let middle = WorldVector(x: Double(at.x), y: Double(at.y))
            // Not where the tracks part round a station's islands.
            guard platforms.allSatisfy({ ($0 - middle).length > 2_000 * Self.metre }) else { continue }
            apart.append(tracks.path.south.nearest(middle).away / Self.metre)
        }
        XCTAssertGreaterThan(apart.count, 200)
        XCTAssertGreaterThan(apart.min() ?? 0, 4.0)
        XCTAssertLessThan(apart.max() ?? .infinity, 5.5)
    }

    /// HSR-TURNOUT-ZFIGHT (0.6.0 build 151): the 3D map lays the whole
    /// line on the high-speed viaduct, its crossovers, every loop, the
    /// ends' tracks and the depots' sidings too, so no piece of it gets a
    /// railway's ballasted deck level with the high-speed deck beside it
    /// (the two fought on the iPhone).
    func testItsWholeTrackIsLaidOnTheHighSpeedViaduct() throws {
        let world = try Self.built.get().world
        let fast = Map3DScene.Builder.highSpeedTrack(in: world)
        XCTAssertGreaterThan(world.network.edges.count, 1_000)
        XCTAssertEqual(world.network.edges.filter { !fast.contains($0.id) }.map(\.id), [])
    }

    // MARK: - The lines and their sets

    /// The real day's trains on one line (decision 993): each run calls at
    /// its train's stations and passes the others.
    func testItsLineRunsTheRealDaysTrains() throws {
        let (world, tracks) = try Self.built.get()
        XCTAssertEqual(world.lines.count, 1)
        let line = try XCTUnwrap(world.lines.first)
        XCTAssertEqual(Set(line.stops), Set(tracks.stations))
        XCTAssertTrue(line.patterns.isEmpty, "a line with runs has no stopping patterns (decision 133)")
        XCTAssertTrue(line.isHighSpeed, "planned at PERF_HSR: a high-speed line (decision 168)")
        let real = try XCTUnwrap(Self.railways().metroRuns[RealBranchLine.taiwanHighSpeedRail])
        XCTAssertEqual(line.runs.count, real.runs.count)
        XCTAssertEqual(real.runs.filter { !$0.positioning }.count, 169, "the day's real trains")
        // The stations the runs call at: all twelve, the nine and the five
        // of the real day's three kinds of train among them.
        let calls = Set(line.runs.map { run in Set(run.calls.map { tracks.stations.firstIndex(of: line.stops[$0])! }) })
        for kind in [Array(0..<12), [0, 1, 2, 3, 4, 6, 9, 10, 11], [0, 1, 2, 6, 11]] {
            XCTAssertTrue(calls.contains(Set(kind)), "\(kind)")
        }
    }

    /// The rules it runs under: a new game's realistic ones, which the line
    /// is sold with (decisions 993 and 2354), but for traffic control
    /// (decision 197) and the city's requests (decision 183).
    func testItsRulesAreTheBoughtLines() throws {
        let world = try Self.built.get().world
        XCTAssertFalse(world.isTrafficControlEnabled, "decision 197: a minute of the line under it takes too long to work out")
        XCTAssertNil(world.cityRequests)
        XCTAssertTrue(world.blockSections)
        XCTAssertTrue(world.realisticOperation)
        XCTAssertTrue(world.curveSpeedLimits)
        XCTAssertTrue(world.keepLeft)
        XCTAssertTrue(world.realCarLengths)
        XCTAssertTrue(world.doorCrowding)
    }

    /// The line runs the same day again and again: the day's runs and
    /// positioning runs leave as many sets at each station as it began
    /// with.
    func testItsDayEndsWhereItBegan() throws {
        let world = try Self.built.get().world
        let line = try XCTUnwrap(world.lines.first)
        var change = [Int: Int]()
        for run in line.runs {
            change[run.from, default: 0] -= 1
            change[run.to, default: 0] += 1
        }
        XCTAssertTrue(change.values.allSatisfy { $0 == 0 }, "\(change)")
        XCTAssertEqual(line.trains.count, 40)
    }

    func testItsSetsAreTwelveCarHighSpeedSets() throws {
        let world = try Self.built.get().world
        XCTAssertEqual(world.trains.count, 40)
        for train in world.trains {
            XCTAssertEqual(train.type, .highSpeed, train.name)
            XCTAssertEqual(train.cars, 12, train.name)
            XCTAssertEqual(train.performance, .highSpeed, train.name)
        }
    }

    /// At midnight every set stands on a track of its own: ten in Nangang
    /// Sidings, twenty-one in Zuoying Depot, six in Yanchao Main Workshop, and
    /// the remaining three southern sets overflowing onto Zuoying's platforms
    /// (decisions 221, 2548 and 2576), matching the bought line.
    func testEverySetStandsInADepotOnASidingOfItsOwn() throws {
        let world = try Self.built.get().world
        var edges: Set<TrackEdgeID> = [], standing: [String: Int] = [:]
        for train in world.trains {
            guard case .onEdge(let traversal, _)? = train.position, let station = world.stationsStoppedAt(by: train.id).first.flatMap({ world.station(id: $0) }) else {
                XCTFail("\(train.name) stands nowhere"); continue
            }
            XCTAssertTrue(station.isDepot || station.name == "Zuoying", "\(train.name) at \(station.name)")
            XCTAssertTrue(edges.insert(traversal.edge).inserted, "\(train.name): a track of its own")
            standing[station.name, default: 0] += 1
        }
        XCTAssertEqual(standing, ["Nangang Sidings": 10, "Zuoying Depot": 21, "Yanchao Main Workshop": 6, "Zuoying": 3])
    }

    /// Each way keeps to its own track (the author saw the sets of the two
    /// ways run through each other on what was one track): but where the
    /// sets turn back at the ends no leg southbound runs on an edge a leg
    /// northbound does. The line's trains call on the loops, as at the real
    /// side platforms, but at Taipei and Banqiao, whose platforms serve the
    /// through tracks; a train that passes a station goes by on its through
    /// track (decision 228).
    func testEveryLegKeepsToItsWaysTrack() throws {
        let (world, tracks) = try Self.built.get()
        let line = try XCTUnwrap(world.lines.first)
        let journey = try XCTUnwrap(world.lineJourney(line.id))
        XCTAssertEqual(journey.legs.filter { $0.path.distance > 0 }.count, 2 * (line.stops.count - 1))
        let ends = [tracks.stations[0], tracks.stations[11]].map { id in world.station(id: id)!.point }
        for edge in Set(tracks.south.keys).intersection(tracks.north.keys) {
            let geometry = try XCTUnwrap(world.trackGeometry(of: edge)), at = geometry.location(at: geometry.length / 2).position
            let away = ends.map { (WorldVector(x: Double(at.x), y: Double(at.y)) - WorldVector(x: Double($0.x), y: Double($0.y))).length / Self.metre }.min()!
            XCTAssertLessThan(away, 1_500, "\(edge) is run both ways")
        }
        // Where trains pass: at every station but Taipei and Banqiao, where
        // each one stops and Taipei's outer tracks are as good a way through.
        let passed = Set((3...10).flatMap { world.network.platforms(of: tracks.stations[$0]).map(\.edge) })
        let loops = tracks.loops.south.union(tracks.loops.north).intersection(passed)
        XCTAssertEqual(loops.count, 18, "two at each, four at Taichung")
        XCTAssertEqual(loops.intersection(Set((tracks.through.south + tracks.through.north).map(\.edge))), [], "passing on the loops")
        for leg in journey.legs where leg.path.distance > 0 {
            let to = tracks.stations.firstIndex(of: line.stops[leg.to])!, southbound = to > tracks.stations.firstIndex(of: line.stops[leg.from])!
            guard (3...10).contains(to), let last = leg.path.traversals.last else { continue }
            XCTAssertTrue((southbound ? tracks.loops.south : tracks.loops.north).contains(last.edge), "\(HighSpeedDemo.stationNames[to]): stops on the loop")
        }
    }

    /// The platform tracks of the bought line's stations (decisions 993 and
    /// 995): the real four, Taichung's six (decision 1060); the ends one
    /// more or fewer than the real six and eight, as its timetable needs.
    func testItsStationsHaveTheBoughtLinesPlatformTracks() throws {
        let (world, tracks) = try Self.built.get()
        XCTAssertEqual(tracks.stations.map { world.network.platforms(of: $0).count }, [7, 4, 2, 4, 4, 4, 6, 4, 4, 4, 4, 7])
    }

    /// Decision 770: the demo's real island stations (Nangang, Taipei,
    /// Taichung, Zuoying) are laid as islands already, so the island list
    /// offers none of them. Banqiao it offers, as in any game that buys the
    /// line (decision 2354): the real one has two islands and four tracks,
    /// the bought line's two side platforms.
    @MainActor
    func testOnlyBanqiaoIsOfferedAnIslandRebuild() throws {
        let world = try Self.built.get().world
        let session = GameSession(world: world, language: .traditionalChinese)
        XCTAssertEqual(session.islandRebuildList(isRealIsland: { _ in true }).map(\.name), ["Banqiao"])
    }

    /// Decision 217 (the owner's condition): with the curve limits on, the
    /// sets keep to the real day as well as they do with them off: no real
    /// train is ever later (but by the seconds a set held up behind another
    /// loses, decision 228), over an hour and a half from 07:00. Where a real leg's time
    /// fits only without the limits (the drawn curves tighter than the real
    /// ones), the run does without them. The legs' margins (the least real
    /// time against the least time with the limits) go to the log.
    ///
    /// Decision 2354: measured by run, as a set drives several in the time,
    /// and of the real trains. The day's positioning runs carry no one and
    /// have no real times: from Zuoying to Taichung each has an express's
    /// 42 minutes, spread evenly, 504 s from station to station though 62 km
    /// lie between Tainan and Chiayi, and it calls at all four between; no
    /// set can keep to them, limits or not. What they hold up is here: the
    /// real trains behind them.
    func testWithCurveLimitsTheSetsKeepToTheRealDayAsWell() throws {
        let line = try XCTUnwrap(Self.built.get().world.lines.first)
        let day = try XCTUnwrap(Self.railways().metroRuns[RealBranchLine.taiwanHighSpeedRail])
        XCTAssertEqual(day.runs.count, line.runs.count)
        // A run by where and when it ends: when a set leaves late out of a
        // depot, its first departure is moved with it.
        struct Run: Hashable {
            let to: StationID, at: Int64
        }
        func run(_ index: Int) throws -> Run {
            Run(to: line.stops[line.runs[index].to], at: try XCTUnwrap(line.runs[index].times.last).arrival)
        }
        let real = try Set(day.runs.indices.filter { !day.runs[$0].positioning }.map(run))
        let empty = try Set(day.runs.indices.filter { day.runs[$0].positioning }.map(run))
        XCTAssertEqual(real.intersection(empty), [])
        var latest: [Bool: [Run: Int64]] = [:]
        for limits in [false, true] {
            var world = try Self.opened.get()
            world.setCurveSpeedLimits(limits)
            var worst: [Run: Int64] = [:]
            for _ in 0..<90 {
                try world.advance(ticks: 1)
                // The runs: a set out of a depot runs empty at its own pace.
                for train in world.trains where train.execution != nil && !train.isDeadheading {
                    let last = try XCTUnwrap(train.timetable.last), run = Run(to: last.station, at: last.arrival.seconds)
                    XCTAssertTrue(real.contains(run) || empty.contains(run), "\(train.name): a run of the day")
                    guard real.contains(run) else { continue }
                    worst[run] = max(worst[run] ?? 0, world.lateness(of: train.id) ?? 0)
                }
            }
            latest[limits] = worst
        }
        let off = try XCTUnwrap(latest[false]), on = try XCTUnwrap(latest[true])
        XCTAssertGreaterThan(on.count, 20)
        // Decision 228: where a set is held up behind another, the two days
        // part by some seconds.
        for (run, late) in on {
            XCTAssertLessThanOrEqual(late, (off[run] ?? 0) + GameTime.secondsPerMinute, "the run due at \(run.to) at \(run.at / 60) min")
        }
        XCTAssertLessThanOrEqual(on.values.reduce(0, +), off.values.reduce(0, +) + GameTime.secondsPerMinute, "nor is the day as a whole")

        let world = try Self.built.get().world
        var rows: [(String, Int64, Int64, Int64)] = []
        for line in world.lines {
            let journey = try XCTUnwrap(world.lineJourney(line.id, pattern: nil), line.name)
            for leg in journey.legs where leg.path.distance > 0 {
                let real = line.runs.compactMap { run -> Int64? in
                    let calls = run.calls
                    guard let at = calls.firstIndex(of: leg.from), at + 1 < calls.count, calls[at + 1] == leg.to else { return nil }
                    return run.times[at + 1].arrival - run.times[at].departure
                }.min()
                guard let real, let free = RunningCurve.leastSeconds(length: leg.path.distance, performance: line.performance) else { continue }
                rows.append(("\(line.name) \(leg.from)→\(leg.to)", real, free, leg.seconds))
            }
        }
        let report = rows.sorted { $0.1 - $0.3 < $1.1 - $1.3 }.map { row in
            let note = row.3 > row.1 ? (row.2 > row.1 ? " (over even without the limits)" : " (fits only without the limits: relaxed)") : ""
            return "\(row.0): real \(row.1) s, least \(row.2) s off, \(row.3) s with limits, margin \(row.1 - row.3) s\(note)"
        }
        FileHandle.standardError.write(Data(("curve limits, least margins first:\n" + report.joined(separator: "\n") + "\n").utf8))
    }

    /// The game starts with the money of a new game: what the track, the
    /// stations and the sets cost was added to it.
    func testItIsPaidForBeforeItStarts() throws {
        let world = try Self.built.get().world
        XCTAssertEqual(world.economy.balance, NewGameOptions().startingBalance)
    }

    /// Decision 325: its trips pay the real fare between each two of its
    /// twelve stations, in New Taiwan dollars (decision 499), either way; a
    /// depot has none.
    func testItsTripsPayTheRealFares() throws {
        let world = try Self.built.get().world
        let stations = try Self.built.get().tracks.stations
        XCTAssertEqual(world.accounts.highSpeedFares.count, 66, "each two of the twelve")
        func fare(_ from: Int, _ to: Int) -> Int64? { world.tripFare(from: stations[from], to: stations[to], highSpeed: true)?.amount }
        XCTAssertEqual(fare(1, 11), 149_000, "Taipei to Zuoying, NT$1,490")
        XCTAssertEqual(fare(11, 1), 149_000)
        XCTAssertEqual(fare(0, 1), 4_000, "Nangang to Taipei, NT$40")
        XCTAssertEqual(fare(6, 4), 41_000, "Taichung to Hsinchu, NT$410")
        XCTAssertEqual(fare(0, 11), 153_000, "the whole line, NT$1,530")
        let depot = try XCTUnwrap(world.stations.first(where: \.isDepot)).id
        XCTAssertNil(world.accounts.highSpeedFare(between: depot, and: stations[0]))
    }

    /// The table as the reference has it: twelve stations, the same either
    /// way, dearer the farther from each station.
    func testTheRealFareTableHoldsTogether() {
        let table = HighSpeedFares.newTaiwanDollars
        XCTAssertEqual(table.count, HighSpeedDemo.stationNames.count)
        for (i, row) in table.enumerated() {
            XCTAssertEqual(row.count, table.count)
            XCTAssertEqual(row[i], 0)
            for j in row.indices {
                XCTAssertEqual(row[j], table[j][i], "\(i)–\(j) either way")
                if j > i + 1 { XCTAssertGreaterThan(row[j], row[j - 1], "\(i): \(j) is farther") }
                if j < i - 1 { XCTAssertGreaterThan(row[j], row[j + 1], "\(i): \(j) is farther") }
            }
        }
    }

    func testItSavesAndLoads() throws {
        let world = try Self.built.get().world
        let loaded = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
        XCTAssertEqual(loaded, world)
    }

    // MARK: - The game as it opens

    /// At 07:00 every run due by then has sent its set out, both ways.
    func testItOpensAtSevenWithTheSetsOnTheirWay() throws {
        let world = try Self.opened.get()
        let tracks = try Self.built.get().tracks
        XCTAssertEqual(world.clock.now.minute, 7 * 60)
        XCTAssertEqual(world.clock.speed, .normal, "it runs at once, like the other demos")
        XCTAssertEqual(world.stations.count, 16, "twelve and the four depots")
        for line in world.lines {
            for (index, run) in line.runs.enumerated() where run.times[0].departure <= 7 * 3_600 {
                XCTAssertEqual(line.runDays[index], 0, "\(line.name): the run leaving at \(run.times[0].departure / 60) min has gone")
            }
        }
        var ways = (south: 0, north: 0)
        for train in world.trains where train.execution != nil {
            guard case .onEdge(let traversal, _)? = train.position else { continue }
            if tracks.southbound.contains(traversal.edge) { ways.south += 1 }
            if tracks.northbound.contains(traversal.edge) { ways.north += 1 }
        }
        XCTAssertGreaterThanOrEqual(ways.south, 4, "sets on their way south")
        XCTAssertGreaterThanOrEqual(ways.north, 4, "and north")
    }

    func testPeopleLiveRoundItsStationsAndTravelBetweenThem() throws {
        try XCTSkipIf(Self.population == nil, "The population file is not here.")
        let world = try Self.opened.get()
        var total: Int64 = 0
        for station in world.stations where !station.isDepot {
            let hinterland = try XCTUnwrap(world.stationDemand(of: station.id)?.hinterland, station.name)
            XCTAssertGreaterThan(hinterland, 100_000, "\(station.name): the people within 8 km")
            total += hinterland
        }
        XCTAssertGreaterThan(total, 10_000_000, "Taipei, Taichung and Kaohsiung's towns are in it")
        // An hour of the day has passed with the people there: passengers
        // were released at the stations and some have arrived.
        XCTAssertGreaterThan(world.passengers.reduce(0) { $0 + $1.released }, 0)
        XCTAssertGreaterThan(world.passengers.reduce(0) { $0 + $1.arrived }, 0)
    }

    // MARK: - The game launcher

    /// The launcher builds it off the main actor, says so while it does,
    /// and opens the game when it is built.
    @MainActor
    func testTheLauncherBuildsAndOpensIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HighSpeedDemoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let railways = try Self.railways()
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        launcher.population = Self.population
        launcher.places = Self.places
        launcher.baseMap = try BaseMapTiles(
            data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan.pmtiles"), options: .alwaysMapped)
        )
        let task = launcher.openHighSpeedDemo(railways: railways)
        // A second tap while it builds does nothing.
        XCTAssertNil(launcher.openHighSpeedDemo(railways: railways), "one build at a time")
        XCTAssertTrue(launcher.isOpeningHighSpeedDemo)
        XCTAssertNil(launcher.session, "still on the start screen")
        await task?.value
        XCTAssertFalse(launcher.isOpeningHighSpeedDemo)
        XCTAssertEqual(launcher.session?.world.stations.count, 16, "the game is open")
        XCTAssertEqual(launcher.session?.world.lines.first?.isHighSpeed, true)
        // Decision 313, later: its 3D map opens where the 2D map looks.
        Map3DOpenEveryStartTests.assertOpensWhereThe2DMapLooks(try XCTUnwrap(launcher.session?.world), "openHighSpeedDemo")
        try XCTSkipIf(Self.population == nil, "The population file is not here.")
        let taipei = try XCTUnwrap(launcher.session?.world.stations.first { $0.name == "Taipei" })
        XCTAssertGreaterThan(launcher.session?.world.stationDemand(of: taipei.id)?.hinterland ?? 0, 1_000_000, "the people were handed to the build")
        // The roads of all its land were read off the main actor, with the
        // build: the game began with them (its log's first world), and none
        // were left for the main thread as it opened (28 to 58 s on a
        // Simulator, some 2,500 blocks, when they were).
        let start = try XCTUnwrap(launcher.session?.commandLog.start)
        let land = Set(try XCTUnwrap(start.landBlocks))
        XCTAssertGreaterThan(land.count, 1_000)
        let read = try XCTUnwrap(start.roads?.readBlocks)
        XCTAssertEqual(read.intersection(land).count, land.count, "the game begins with the roads of all its land read")
    }

    /// A game the player starts while it builds is not taken over by it.
    @MainActor
    func testAGameStartedWhileItBuildsStays() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HighSpeedDemoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        let task = launcher.openHighSpeedDemo(railways: try Self.railways())
        launcher.openDemo()
        let simple = try XCTUnwrap(launcher.session?.world)
        await task?.value
        XCTAssertFalse(launcher.isOpeningHighSpeedDemo)
        XCTAssertEqual(launcher.session?.world, simple, "the simple demo is still the game being played")
    }

    // MARK: - Report

    /// What the demo is, measured: the track, what it costs, the services
    /// and two days' accounts. Printed, and only on request:
    ///
    ///     HSR_DEMO_REPORT=1 swift test -c release -Xswiftc -enable-testing --filter HighSpeedDemoTests/testReport
    func testReport() throws {
        guard ProcessInfo.processInfo.environment["HSR_DEMO_REPORT"] != nil else { throw XCTSkip("Set HSR_DEMO_REPORT=1.") }
        func say(_ text: String) {
            FileHandle.standardError.write(Data((text + "\n").utf8))
        }
        var clock = Date()
        func lap(_ what: String) {
            say("\(what): \(String(format: "%.2f", Date().timeIntervalSince(clock))) s")
            clock = Date()
        }
        let railways = try Self.railways()
        let heights = try XCTUnwrap(Self.heights)
        clock = Date()
        var world = try HighSpeedDemo.make(in: .english, railways: railways, population: Self.population, places: Self.places, heights: heights)
        lap("make")
        say("at \(world.clock.now.minute / 60):00, balance \(world.economy.balance.moneyText); stations \(world.stations.count), sets \(world.trains.count), edges \(world.network.edges.count), land cells \(world.land.cells.count)")
        for line in world.lines {
            let journey = world.lineJourney(line.id, pattern: nil)
            say("\(line.name): \(line.stops.count) calls, \(line.runs.count) runs, \(line.trains.count) sets, round trip \(journey?.roundTripMinutes ?? -1) min")
        }
        say("hinterlands \(world.stations.map { world.stationDemand(of: $0.id)?.hinterland ?? 0 })")
        let ordinary = world.stations.map { world.stationDemand(of: $0.id)?.dailyTrips ?? 0 }
        say("stations' own daily trips \(ordinary), together \(ordinary.reduce(0, +))")
        // To midnight, then two whole days.
        try world.advance(ticks: Int(1_440 - world.clock.now.minute % 1_440))
        for _ in 1...2 {
            try world.advance(ticks: 1_440)
            lap("day")
            if let last = world.accounts.days.last {
                say("day \(last.day): trips \(last.fareTrips), fares \(last.fareRevenue.moneyText), costs \(last.totalCost.moneyText), balance \(world.economy.balance.moneyText)")
            }
        }
        let released = world.passengers.reduce(0) { $0 + $1.released }
        let arrived = world.passengers.reduce(0) { $0 + $1.arrived }
        let overflowed = world.passengers.reduce(0) { $0 + $1.overflowed }
        let abandoned = world.passengers.reduce(0) { $0 + $1.abandoned }
        say("released \(released), arrived \(arrived), overflowed \(overflowed), abandoned \(abandoned)")
        let data = try JSONEncoder().encode(SavedGame(world: world))
        lap("encode \(data.count / 1_000) kB")
        _ = try JSONDecoder().decode(SavedGame.self, from: data)
        lap("decode")
    }
}
