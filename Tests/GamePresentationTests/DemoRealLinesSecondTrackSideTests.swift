import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2379: the demo lays a Taiwan Railway line's second track on the
/// side of the drawn one the real second track is on, not always on the left:
/// down the Taichung Line it is to the west, on the right.
@MainActor
final class DemoRealLinesSecondTrackSideTests: XCTestCase {
    private typealias Report = DemoRealLinesTrackReportTests
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Where `lines` cross the way across `path` at `along`, metres, those to
    /// the right of it positive; only those along it, within 15 m.
    private static func across(_ lines: [[WorldVector]], _ path: WorldPath, at along: Double) -> [Double] {
        let centre = path.point(at: along), way = path.tangent(at: along), right = WorldVector(x: -way.y, y: way.x)
        var found: [Double] = []
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                let from = (a - centre).dot(way), to = (b - centre).dot(way)
                guard (from <= 0) != (to <= 0), abs((b - a).unit.dot(way)) > 0.9 else { continue }
                let aside = (a + (b - a) * (from / (from - to)) - centre).dot(right) / metre
                if abs(aside) <= 15 { found.append(aside) }
            }
        }
        return found.sorted()
    }

    /// The one nearest the drawn line, and the nearest of the others.
    private static func pair(_ tracks: [Double]) -> (own: Double, second: Double)? {
        let near = tracks.sorted { abs($0) < abs($1) }
        guard let own = near.first, let second = near.first(where: { abs($0 - own) > 2 }) else { return nil }
        return (own, second)
    }

    /// The Taichung Line's twelve elevated stations from Fengyuan to Xinwuri,
    /// 16 km, on two maps: one is too small for all of them.
    func testTheTaichungLinesSecondTrackIsOnItsRealSideNorth() async throws {
        try await checkSides(at: "頭家厝", ["豐原", "栗林", "潭子", "頭家厝", "松竹", "太原"])
    }

    func testTheTaichungLinesSecondTrackIsOnItsRealSideSouth() async throws {
        try await checkSides(at: "大慶", ["精武", "臺中", "五權", "大慶", "烏日", "新烏日"])
    }

    /// At the middle of each of `stations`' platforms, the demo laid round
    /// `middle`, the second track is west of the drawn one, as the real one
    /// is, and as near it as tracks 5 m apart can be.
    private func checkSides(at middle: String, _ stations: [String]) async throws {
        let (session, view) = try Report.game(at: middle, in: "tra_sched", half: 7_500)
        let routes = try Report.routes(in: session, view: view).filter { $0.system.id == "tra_sched" }
        let route = try XCTUnwrap(routes.first { route in stations.allSatisfy { name in route.stops.contains { $0.chinese == name } } },
                                  "\(routes.map { "\($0.lineKey) \($0.stops.map(\.chinese))" })")
        let key = route.lineKey
        let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true) { $0.lineKey == key }
        XCTAssertEqual(outcome?.missed, 0)
        let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world))
        let laid = world.network.edges.compactMap { world.trackGeometry(of: $0.id)?.points.map { WorldVector($0.plan) } }
        let real = try XCTUnwrap(session.railways?.tracks).tracks.filter { $0.system == "tra_sched" && !$0.isService }.map { track in
            track.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
        }
        for name in stations {
            let stop = try XCTUnwrap(route.stops.first { $0.chinese == name })
            let middle = (stop.platform.lowerBound + stop.platform.upperBound) / 2
            let way = route.path.tangent(at: middle)
            let game = try XCTUnwrap(Self.pair(Self.across(laid, route.path, at: middle)), "\(name): one track")
            let wanted = try XCTUnwrap(Self.pair(Self.across(real, route.path, at: middle)), "\(name): one real track")
            let off = abs(game.second - wanted.second)
            print(String(format: "DECISION-2379 %@: laid %.2f %.2f, real %.2f %.2f, off %.2f m, way %.2f %.2f", name, game.own, game.second, wanted.own, wanted.second, off, way.x, way.y))
            XCTAssertGreaterThan(game.second, game.own, "\(name): on the left")
            XCTAssertLessThanOrEqual(off, name == "新烏日" ? 3.5 : name == "烏日" ? 0.5 : 1.5, name)
            // Both tracks have a platform there.
            let station = try XCTUnwrap(world.stations.first { $0.name == name }, name)
            XCTAssertEqual(world.network.platforms(of: station.id).count, 2, name)
        }
    }

    /// How far the demo moves the studio's three stations across its tracks.
    func testTheStudiosStationsHardlyMoveAcross() async throws {
        for (name, landmark) in [("大慶", Map3DDaqingTRAStation.registration), ("松竹", Map3DSongzhuTRAStation.registration), ("臺中", Map3DTaichungTRAStation.registration)] {
            let session = try await Map3DStudioStationPlacementTests.demo(at: name, in: "tra_sched", laid: true)
            let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
            let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), own = builder.point(x: at.x, y: at.y, height: 0)
            let moved = hypot(place.centre.x - own.x, place.centre.z - own.z)
            print("DECISION-2379 \(name): moved \(moved) m, share \(place.share), intrusion \(place.intrusion), stands \(place.stands)")
            XCTAssertTrue(place.stands, name)
            // On the left, they moved 4, 4.5 and 3 m, as far as each may.
            XCTAssertLessThanOrEqual(moved, name == "臺中" ? 2.01 : 1.01, name)
        }
    }

    // MARK: - The side alone

    /// A game with the real tracks `real`, each a line of places in the
    /// world, of `system`, sidings or not.
    private static func session(_ real: [(system: String, service: Bool, points: [WorldVector])]) throws -> GameSession {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.18, longitudeDegrees: 120.70)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), session = GameSession(world: world, language: .traditionalChinese)
        let empty = Data(#"{"features":[]}"#.utf8)
        session.railways = try RealRailways(
            lines: empty, stations: empty, names: Data(#"{"systems":{}}"#.utf8),
            tracks: RealRailTracks(tracks: real.map { track in
                let points = track.points.map { point in
                    let at = frame.coordinate(worldX: point.x, worldY: point.y)
                    return RealRailways.Coordinate(latitude: at.latitude, longitude: at.longitude)
                }
                return RealRailTracks.Track(system: track.system, kind: .surface, points: points, heights: points.map { _ in 0 }, isService: track.service)
            })
        )
        return session
    }

    /// A straight stretch from `a` to `b`.
    private static func stretch(_ a: WorldVector, _ b: WorldVector) -> PlayerCommand.TrackStretch {
        let from = a.coordinate(), to = b.coordinate()
        return PlayerCommand.TrackStretch(start: .point(from.plan), end: .point(to.plan), from: from, to: to, curve: .straight,
                                          profile: .uniform, structure: .automatic, ground: [])
    }

    /// Whichever way the stretch runs, the side is the one the game lays a
    /// second track on (``DoubleTrack/beside(_:way:side:distance:)``) where
    /// the real one is; the real tracks drawn either way, their own one
    /// under the stretch.
    func testTheSideIsTheOneTheGameLaysTheSecondTrackOn() throws {
        let metre = Self.metre
        for step in 0..<8 {
            let angle = Double(step) * .pi / 4, way = WorldVector(x: cos(angle), y: sin(angle))
            let a = way * (-500 * metre), b = way * (500 * metre)
            let built = [Self.stretch(a, b)], plan = PlanVector(dx: built[0].to.x - built[0].from.x, dy: built[0].to.y - built[0].from.y)
            for side in PlatformTrackSide.allCases {
                let beside = [a, b].map { WorldVector(DoubleTrack.beside($0.coordinate(), way: plan, side: side, distance: Int64(4.2 * metre)).plan) }
                for second in [beside, beside.reversed()] {
                    let session = try Self.session([("tra_sched", false, [a, b]), ("tra_sched", false, second)])
                    XCTAssertEqual(session.realSecondTrackSide(along: built), side, "way \(step)")
                }
            }
        }
    }

    /// Most places decide, a tie does not; only the real line's own running
    /// tracks beside it count, the nearest of them.
    func testWhatVotes() throws {
        let metre = Self.metre
        // South from the middle of the map, 1 km: west is to the right.
        func line(_ west: Double, _ from: Double = -50, _ to: Double = 1_050) -> [WorldVector] {
            [WorldVector(x: -west * metre, y: from * metre), WorldVector(x: -west * metre, y: to * metre)]
        }
        let built = [Self.stretch(WorldVector(x: 0, y: 0), WorldVector(x: 0, y: 1_000 * metre))]
        let own = ("tra_sched", false, line(0.5))
        for (name, tracks, side) in [
            ("no track at all", [], nil),
            ("only its own", [own], nil),
            ("6 places right, 4 left", [own, ("tra_sched", false, line(4, 0, 600)), ("tra_sched", false, line(-4, 600, 1_000))], .right),
            ("4 places right, 6 left", [own, ("tra_sched", false, line(4, 0, 400)), ("tra_sched", false, line(-4, 400, 1_000))], .left),
            ("5 places each", [own, ("tra_sched", false, line(4, 0, 500)), ("tra_sched", false, line(-4, 500, 1_000))], nil),
            ("the nearest", [own, ("tra_sched", false, line(4)), ("tra_sched", false, line(-9))], .right),
            ("a siding nearer", [own, ("tra_sched", true, line(-3)), ("tra_sched", false, line(8.4))], .right),
            ("another railway nearer", [own, ("thsr_sched", false, line(-3)), ("tra_sched", false, line(8.4))], .right),
            ("further than 15 m", [own, ("tra_sched", false, line(15.5))], nil),
            ("within 15 m", [own, ("tra_sched", false, line(14.5))], .right),
            // Across it at 63° in the middle of the place at 550 m, 5 m off.
            ("a track across", [own, ("tra_sched", false, [WorldVector(x: -105 * metre, y: 500 * metre), WorldVector(x: 95 * metre, y: 600 * metre)])], nil),
        ] as [(String, [(String, Bool, [WorldVector])], PlatformTrackSide?)] {
            let session = try Self.session(tracks.map { (system: $0.0, service: $0.1, points: $0.2) })
            XCTAssertEqual(session.realSecondTrackSide(along: built), side, name)
        }
    }

    /// A second track moved out at a platform: as far off as asked there and
    /// on the stretches next to it, 5 m at the chain's ends, never nearer than
    /// that between, without a kink; an end stretch is not moved.
    func testTheSecondTrackMovedOutAtAPlatform() throws {
        let metre = Self.metre, wide = 8.4 * metre
        let chain = (0..<7).map { Self.stretch(WorldVector(x: 0, y: Double($0) * 100 * metre), WorldVector(x: 0, y: Double($0 + 1) * 100 * metre)) }
        for (side, sign) in [(PlatformTrackSide.right, -1.0), (.left, 1.0)] {
            let session = try Self.session([])
            let beside = try XCTUnwrap(session.parallelChain(beside: chain.map(ChainSegment.init), side: side, in: session.world))
            let moved = try XCTUnwrap(GameSession.widened(beside, side: side, to: [3: wide]))
            func off(_ point: WorldCoordinate) -> Double { Double(point.x) * sign / metre }
            XCTAssertEqual(moved.map { off($0.from) }, [5, 5, 8.4, 8.4, 8.4, 8.4, 5].map { ($0 * metre).rounded() / metre })
            for (stretch, next) in zip(moved, moved.dropFirst()) {
                XCTAssertEqual(stretch.to, next.from)
                let a = try XCTUnwrap(TrackGeometry(from: stretch.from, to: stretch.to, curve: stretch.curve))
                let b = try XCTUnwrap(TrackGeometry(from: next.from, to: next.to, curve: next.curve))
                let out = a.location(at: a.length).direction, on = b.location(at: 0).direction
                XCTAssertLessThan(WorldVector(x: Double(out.dx), y: Double(out.dy)).angle(to: WorldVector(x: Double(on.dx), y: Double(on.dy))), 0.01)
            }
            XCTAssertTrue(moved.flatMap(\.geometryPoints).allSatisfy { off($0) > 4.98 && off($0) < 8.42 })
            XCTAssertEqual(GameSession.widened(beside, side: side, to: [0: wide, 6: wide]), beside)
            XCTAssertEqual(GameSession.widened(beside, side: side, to: [:]), beside)
        }
    }

    /// Nothing built, a stretch of no length and one of a few metres, and a
    /// game without the real tracks: no crash, and an answer only where
    /// there is one.
    func testTheShortestStretches() throws {
        let metre = Self.metre, here = WorldVector(x: 0, y: 0)
        let session = try Self.session([("tra_sched", false, [WorldVector(x: -4 * metre, y: -100 * metre), WorldVector(x: -4 * metre, y: 100 * metre)]),
                                        ("tra_sched", false, [WorldVector(x: 9 * metre, y: 0), WorldVector(x: 9 * metre, y: 0)])])
        let short = [Self.stretch(here, WorldVector(x: 0, y: 3 * metre))]
        XCTAssertNil(session.realSecondTrackSide(along: []))
        XCTAssertNil(session.realSecondTrackSide(along: [Self.stretch(here, here)]))
        XCTAssertEqual(session.realSecondTrackSide(along: short), .right)
        session.railways = nil
        XCTAssertNil(session.realSecondTrackSide(along: short))
    }
}
