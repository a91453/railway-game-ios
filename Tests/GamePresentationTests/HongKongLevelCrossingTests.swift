import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1960: Hong Kong's heavy railways have no public level crossing
/// (the last went with the East Rail line's electrification in 1983), so
/// none is laid over its real lines' track: read from Hong Kong's own pack,
/// its base map's roads against its real track.
@MainActor
final class HongKongLevelCrossingTests: XCTestCase {
    /// Hong Kong's railways without the file of real tracks, which has only
    /// Taiwan's: its real lines are then laid along their own shapes, on
    /// the ground wherever they are on no bridge and in no tunnel. As the
    /// game reads them (``HongKongRailwaysTests/railways()``), a line not
    /// bought has no track in the 3D map at all.
    static let laidAlongTheirShapes: RealRailways? = RealRailways.load(overseas: [.hongKong], pack: HongKongRailwaysTests.pack) { name, ext in
        if name == "rail_tracks" { throw CocoaError(.fileNoSuchFile) }
        return try BundledRealData.file(name, ext)
    }.railways

    /// What a square of the map has: its real lines' track on the ground,
    /// where a road on the ground crosses it on the plan (at 30° or more),
    /// and the level crossings laid.
    struct Found {
        var surfaceMetres: Float = 0
        var lightRailLines = 0
        var planCrossings = 0
        var crossings: [Map3DLevelCrossing] = []
    }

    /// The square `half` metres either way of world point `middle`, its
    /// ground and roads laid as ``Map3DScene`` does.
    static func ground(session: GameSession, tiles: BaseMapTiles, frame: RealWorldFrame, middle: (x: Double, y: Double), half: Double) -> Map3DScene.Builder {
        let reach = half * Double(WorldCoordinate.unitsPerMetre), world = session.world, snapshot = world.railwaySnapshot()
        let region = WorldRegion(minX: middle.x - reach, minY: middle.y - reach, maxX: middle.x + reach, maxY: middle.y + reach)
        var builder = Map3DScene.Builder(originX: middle.x, originY: middle.y, region: region, world: world, heights: session.heights)
        builder.state.water.grid = session.water
        if let grid = session.heights?.streetLevels {
            builder.state.streets.levels = Map3DStreetLevels(grid: grid, frame: frame, originX: middle.x, originY: middle.y)
        }
        builder.levelGround(under: snapshot)
        var real = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: middle.x, originY: middle.y)
        real = real.leavingOut(builder.landmarkDecks(frame: frame))
        builder.state.roadGrade = builder.gradeMotorways(of: real)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.state.roadBed = builder.roadBed(of: real)
        builder.addGround(water: false)
        _ = builder.addBaseMap(real)
        _ = builder.addTrack(snapshot)
        return builder
    }

    /// The square's level crossings with each of `railways` on it.
    static func found(_ railways: [RealRailways], session: GameSession, tiles: BaseMapTiles, frame: RealWorldFrame, middle: (x: Double, y: Double),
                      half: Double) -> [Found] {
        let ground = ground(session: session, tiles: tiles, frame: frame, middle: middle, half: half), snapshot = session.world.railwaySnapshot()
        return railways.map { railways in
            var builder = ground
            _ = Map3DScene.realTrains(world: session.world, railways: railways, snapshot: snapshot, builder: &builder)
            builder.addRealLevelCrossings()
            return found(in: builder, half: half)
        }
    }

    private static func found(in builder: Map3DScene.Builder, half: Double) -> Found {
        var found = Found()
        found.crossings = builder.state.streets.crossings
        found.lightRailLines = builder.state.realTrains.realLightRailLines.count
        let side = Float(half)
        /// Whether the piece from `a` to `b` comes into the square.
        func isWithin(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
            min(a.x, b.x) <= side && max(a.x, b.x) >= -side && min(a.z, b.z) <= side && max(a.z, b.z) >= -side
        }
        let track = builder.state.realTrains.realSurfaceLines.flatMap { zip($0, $0.dropFirst()).filter { isWithin($0, $1) } }
        found.surfaceMetres = track.reduce(0) { $0 + Map3DPoint($1.1.x - $1.0.x, 0, $1.1.z - $1.0.z).length }
        for road in builder.state.baseMap.groundRoadLines {
            for (a, b) in zip(road.points, road.points.dropFirst()) where isWithin(a, b) {
                for (p, q) in track where min(a.x, b.x) <= max(p.x, q.x) && max(a.x, b.x) >= min(p.x, q.x)
                    && min(a.z, b.z) <= max(p.z, q.z) && max(a.z, b.z) >= min(p.z, q.z) {
                    guard let hit = Map3DScene.Builder.intersection(a, b, p, q), abs(hit.x) <= side, abs(hit.z) <= side,
                          let way = Map3DPoint(q.x - p.x, 0, q.z - p.z).normalized, let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized,
                          abs(way.x * along.z - way.z * along.x) >= 0.5 else { continue }
                    found.planCrossings += 1
                }
            }
        }
        return found
    }

    /// The squares, 1 km a side, where one of Hong Kong's roads on the
    /// ground crosses a real line laid along its shape (the census): Mong
    /// Kok East, Tsing Yi, Tai Wai (two), Tai Po Market and Tai Wo.
    static let meetings: [(latitude: Double, longitude: Double)] = [
        (22.320492, 114.178115), (22.356429, 114.080984), (22.365412, 114.168402), (22.374394, 114.178115), (22.446230, 114.168402), (22.455207, 114.158687),
    ]

    /// Hong Kong's own lines over its own roads, as the pack has both: none
    /// gets a level crossing, though they meet on the plan.
    func testNoLevelCrossingWhereARoadMeetsARealLine() throws {
        let session = try HongKongMapTests.hongKong(), tiles = try HongKongBaseMapTests.tiles()
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let kinds = [try XCTUnwrap(session.railways), try XCTUnwrap(Self.laidAlongTheirShapes)]
        for place in Self.meetings {
            let middle = frame.worldPosition(latitude: place.latitude, longitude: place.longitude), message = "\(place)"
            let found = Self.found(kinds, session: session, tiles: tiles, frame: frame, middle: middle, half: 500)
            XCTAssertEqual(found.map(\.crossings.count), [0, 0], message)
            XCTAssertGreaterThan(found[1].surfaceMetres, 0, "\(message): the line's track on the ground")
            XCTAssertGreaterThan(found[1].planCrossings, 0, "\(message): a road over it")
        }
    }

    /// Hong Kong's own roads round Tai Wo, twenty each cut square by a
    /// track at the road's own level, where a crossing would be laid: with
    /// a heavy railway's track none is; with a light rail's (decision 1901)
    /// each has its open one, with no post and no yellow hatching.
    func testARealRailwayAcrossARealRoadGetsNoneAndALightRailItsOpenOne() throws {
        let session = try HongKongMapTests.hongKong(), tiles = try HongKongBaseMapTests.tiles()
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = try XCTUnwrap(Self.meetings.last), middle = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        var ground = Self.ground(session: session, tiles: tiles, frame: frame, middle: middle, half: 500)
        XCTAssertEqual(ground.look.streets, .hongKong)
        var track: [[Map3DPoint]] = []
        for road in ground.state.baseMap.groundRoadLines where track.count < 20 && road.kind != .motorway {
            // The road's longest straight piece, well inside the square.
            guard let (a, b) = zip(road.points, road.points.dropFirst()).max(by: { ($0.1 - $0.0).length < ($1.1 - $1.0).length }),
                  (b - a).length > 60, let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { continue }
            let at = (a + b) * 0.5, across = Map3DPoint(-along.z, 0, along.x) * 12
            guard abs(at.x) < 450, abs(at.z) < 450 else { continue }
            let rail = ground.roadGround(at: Map3DBaseMap.Point(x: Double(at.x), z: Double(at.z)), onDeck: false) + Map3DScene.railLift
            track.append([at - across, at + across].map { Map3DPoint($0.x, rail, $0.z) })
        }
        XCTAssertEqual(track.count, 20)

        var railway = ground, lightRail = ground
        railway.state.realTrains.realSurfaceLines = track
        railway.addRealLevelCrossings()
        XCTAssertEqual(railway.state.streets.crossings.count, 0)

        lightRail.state.realTrains.realLightRailLines = track
        lightRail.addRealLevelCrossings()
        let open = lightRail.state.streets.crossings
        XCTAssertGreaterThanOrEqual(open.count, 15, "where a crossing can be laid")
        XCTAssertTrue(open.allSatisfy { $0.isLightRail && $0.gateFeet.isEmpty && $0.region == .hongKong && !$0.isHatched })
        XCTAssertFalse((Array(lightRail.meshes.values) + Array(lightRail.nearMeshes.values)).flatMap(\.vertices)
            .contains { $0.color == Map3DPalette.crossingHatch })
    }

    /// Every square kilometre a real line or track of Hong Kong's runs
    /// through, printed only when asked: `HK_CROSSING_CENSUS=0/1`, or one
    /// part of several run side by side, `HK_CROSSING_CENSUS=2/6`.
    func testCensusOfEveryRealLine() throws {
        guard let value = ProcessInfo.processInfo.environment["HK_CROSSING_CENSUS"] else { throw XCTSkip("set HK_CROSSING_CENSUS=<part>/<parts>") }
        let share = value.split(separator: "/").compactMap { Int($0) }
        guard share.count == 2, share[1] > 0, 0..<share[1] ~= share[0] else { return XCTFail("HK_CROSSING_CENSUS is <part>/<parts>, as 0/1") }
        let session = try HongKongMapTests.hongKong(), tiles = try HongKongBaseMapTests.tiles()
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), railways = try XCTUnwrap(session.railways)
        let metre = Double(WorldCoordinate.unitsPerMetre), side = 1_000 * metre
        struct Square: Hashable { let column: Int, row: Int }
        var squares = Set<Square>()
        let shapes = railways.lines.filter { $0.system.id == "hkmtr" }.map(\.points)
            + (railways.tracks?.tracks.filter { $0.system == "hkmtr" }.map(\.points) ?? [])
        for shape in shapes {
            let points = shape.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            for (a, b) in zip(points, points.dropFirst()) {
                let steps = max(1, Int((((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / (50 * metre)).rounded(.up)))
                for step in 0...steps {
                    let t = Double(step) / Double(steps)
                    // With what a track drawn beside the line may reach.
                    for (dx, dy) in [(0.0, 0.0), (60, 0), (-60, 0), (0, 60), (0, -60)] {
                        squares.insert(Square(column: Int(((a.x + (b.x - a.x) * t + dx * metre) / side).rounded(.down)),
                                              row: Int(((a.y + (b.y - a.y) * t + dy * metre) / side).rounded(.down))))
                    }
                }
            }
        }
        let mine = squares.sorted { ($0.column, $0.row) < ($1.column, $1.row) }.enumerated().filter { $0.offset % share[1] == share[0] }.map(\.element)
        let kinds = [("as read", railways), ("along their shapes", try XCTUnwrap(Self.laidAlongTheirShapes))]
        var totals = Array(repeating: Found(), count: kinds.count)
        for square in mine {
            let middle = (x: (Double(square.column) + 0.5) * side, y: (Double(square.row) + 0.5) * side)
            let at = frame.coordinate(worldX: middle.x, worldY: middle.y)
            for (index, found) in Self.found(kinds.map(\.1), session: session, tiles: tiles, frame: frame, middle: middle, half: 500).enumerated() {
                totals[index].surfaceMetres += found.surfaceMetres
                totals[index].lightRailLines += found.lightRailLines
                totals[index].planCrossings += found.planCrossings
                totals[index].crossings += found.crossings
                guard found.planCrossings > 0 || !found.crossings.isEmpty else { continue }
                print("HKX \(kinds[index].0): \(at.latitude), \(at.longitude): \(Int(found.surfaceMetres)) m, \(found.planCrossings) on the plan, "
                    + "\(found.crossings.count) laid \(found.crossings.map(\.kind))")
            }
        }
        for (kind, total) in zip(kinds, totals) {
            print("HKX TOTAL \(kind.0): \(mine.count) of \(squares.count) squares, \(Int(total.surfaceMetres)) m on the ground, "
                + "\(total.lightRailLines) light rail lines, \(total.planCrossings) on the plan, \(total.crossings.count) laid")
        }
    }
}
