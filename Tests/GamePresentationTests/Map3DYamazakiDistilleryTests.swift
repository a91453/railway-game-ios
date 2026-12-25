import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2112: the red brick distillery in Shimamoto, Osaka, the studio's
/// model of its 22 buildings on their hillside: over the very ground it was
/// surveyed on, every building's walls down in the ground and none of its
/// lawns, courts and windows under it wherever the game began, its own
/// outlines alone taken from the map, and the lane through it left free.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DYamazakiDistilleryTests: XCTestCase {
    private static let landmark = Map3DYamazakiDistillery.registration
    /// The studio's origin, from which it measured everything, its zero over
    /// the model's foot and over the sea.
    private static let origin = (latitude: 34.892950, longitude: 135.674500)
    private static let datum: Float = 7
    private static let zero: Float = 25.5

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, up to the tops of the two kilns. It is
    /// registered at the middle of its footprint, 25 m from the studio's
    /// origin, and stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(shift.east, 5.41, accuracy: 0.01)
        XCTAssertEqual(shift.north, -24.38, accuracy: 0.01)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 2_988), (false, 1_296)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            let found = try [corners.map(\.x).min(), corners.map(\.x).max(), corners.map(\.y).min(), corners.map(\.y).max(), corners.map(\.z).min(), corners.map(\.z).max()].map { try XCTUnwrap($0) }
            for (found, wanted) in zip(found, [Float(-71.87), 82.70, -121.28, 72.53, -7, 31.30]) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)") }
            // The two kilns side by side on the front block's northern end.
            let tops = corners.filter { $0.z > 31.29 }
            XCTAssertGreaterThan(tops.count, 11)
            XCTAssertTrue(tops.allSatisfy { $0.x > -32 && $0.x < -13 && $0.y > -52 && $0.y < -35 }, "\(tops)")
        }
    }

    /// Its windows are glass, all upright, lit after dark; nothing else is.
    func testOnlyItsWindowsAreGlass() {
        for (full, windows) in [(true, 114), (false, 16)] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertEqual(panes.count, windows * 3)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky })
        }
    }

    /// From each of Kansai's beginnings the 64 m corners under the works are
    /// the surveyed ones and its zero is 25.50 m over the sea; every wall,
    /// near and far, goes on down into the ground, and neither the ground
    /// nor what the base map draws on it is over its lawns, its paving or
    /// its windows.
    func testItStandsOnTheSurveyedGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let models = [true, false].map { Self.landmark.model(full: $0) }
        let walls = Set(models.flatMap { model in Self.spots(of: model) { $0.allSatisfy { $0.z < 0.011 } } })
        let floors = Set(models.flatMap { model in
            Self.spots(of: model) { $0.allSatisfy { $0.nz > 0.99 && Self.paving.contains($0.color) } }
        })
        let windows = Set(models.flatMap { model in Self.spots(of: model) { $0.allSatisfy { $0.layer != LandmarkMesh.plain } } })
        XCTAssertGreaterThan(walls.count, 5_000)
        XCTAssertGreaterThan(floors.count, 500)
        XCTAssertGreaterThan(windows.count, 100)
        var least = Float.infinity, clear = Float.infinity, sill = Float.infinity, seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let corners = builder.surveyedCorners(of: Map3DYamazakiDistillery.ground, frame: frame)
            XCTAssertEqual(corners.count, 9, "every corner listed is one of the grid's")
            for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            XCTAssertEqual(foot + Self.datum, Self.zero, accuracy: 0.02)
            func over(_ p: SIMD3<Float>) -> Float { builder.steadyGround(x: p.x, z: -p.y) - foot - p.z }
            let round = stride(from: Float(-100), through: 100, by: 10).flatMap { x in stride(from: Float(-120), through: 120, by: 10).map { over(SIMD3(x, $0, 0)) } }
            guard seen.insert(round).inserted else { continue }
            least = min(least, walls.map(over).min() ?? 0)
            sill = min(sill, -(windows.map(over).max() ?? 0))
            let areas = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).areas
                .filter { $0.bounds.minX < 80 && $0.bounds.maxX > -80 && $0.bounds.minZ < 100 && $0.bounds.maxZ > -100 }
                .map { (lift: Map3DScene.Builder.lift(of: $0.cover), ring: ($0.rings.first ?? []).map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) }
            for spot in floors {
                let lift = areas.filter { Self.inside(spot.x, spot.y, $0.ring) }.map(\.lift).max() ?? 0
                clear = min(clear, -over(spot) - lift)
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
        print("DECISION-2112 its walls at least \(least) m in the ground, its lawns and paving at least \(clear) m over it, its windows \(sill) m")
        XCTAssertGreaterThan(least, 1.5, "in the air")
        XCTAssertGreaterThan(clear, 0.02, "the map's ground over its own")
        XCTAssertGreaterThan(sill, 0.02, "a window under the ground")
    }

    /// The lane through the works and the streets round it run clear of it;
    /// its own outlines are not drawn again, and of the buildings round it
    /// none is taken, the three works buildings behind it neither.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0, within = 0, street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                streets += 1
                if Map3DScene.Builder.distance(.zero, from, to) < 60 { within += 1 }
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2112 the nearest street's edge \(street) m away of \(streets), \(within) within the works")
        XCTAssertGreaterThan(streets, 10)
        XCTAssertGreaterThan(within, 1, "the lane through the works")
        // The map's lane is a hand off the real one's middle.
        XCTAssertGreaterThan(street, -0.4, "on a street")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, kept = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            if Self.landmark.keeps.contains(where: { Self.inside($0.east, $0.north, ring) }) { kept += 1 }
        }
        print("DECISION-2112 \(gone.count) not drawn, \(stays) drawn within 250 m: \(gone.map { "\($0.x) \($0.y)" })")
        // Of its 22 outlines the lift tower's alone (way 484164712) is not in
        // the map.
        XCTAssertEqual(gone.count, 21, "its own outlines alone")
        XCTAssertEqual(kept, 3)
        XCTAssertGreaterThan(stays, 60)
    }

    /// The real line from Osaka to Kyoto runs 48 m south of it: bought, its
    /// track is laid clear of the works, whose ground stays the surveyed one.
    @MainActor
    func testItStandsBesideTheLineToKyoto() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["jrwest:A"], on: session)
        let landmark = Self.landmark, world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.contains(landmark.id))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min() ?? .infinity
        var levelled = builder
        levelled.levelGround(under: world.railwaySnapshot())
        levelled.fixLevelledSites(frame: frame, under: world.railwaySnapshot())
        let corners = levelled.surveyedCorners(of: Map3DYamazakiDistillery.ground, frame: frame)
        let off = corners.filter { abs(levelled.groundCorner(row: $0.row, column: $0.column) - $0.height) > 0.001 }
        print("DECISION-2112 the line to Kyoto bought: the nearest track \(track) m away, \(off.count) of \(corners.count) corners left to it")
        XCTAssertGreaterThan(track, 25, "the line laid by the works")
        XCTAssertLessThan(track, 150, "the line that passes them")
        XCTAssertEqual(corners.count, 9)
        XCTAssertEqual(off.count, 0, "the track holds a corner under the works")
    }

    // MARK: -

    /// Its lawns and its paths.
    private static let paving: Set = [Map3DPalette.embankment, Map3DPalette.plaza]

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it.
    private static func scene(_ ground: OverseasGround, start: Int) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: world.railwaySnapshot())
        builder.fixLevelledSites(frame: frame, under: world.railwaySnapshot())
        return builder
    }

    /// A point every metre or so of the triangles of `model` that `holds`
    /// takes.
    private static func spots(of model: LandmarkMesh, where holds: ([Map3DVertex]) -> Bool) -> [SIMD3<Float>] {
        var spots: [SIMD3<Float>] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard holds(corners) else { continue }
            let p = corners.map { SIMD3($0.x, $0.y, $0.z) }, u = p[1] - p[0], v = p[2] - p[0]
            let steps = max(1, Int(max((u * u).sum().squareRoot(), (v * v).sum().squareRoot()).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) { spots.append(p[0] + u * (Float(i) / Float(steps)) + v * (Float(j) / Float(steps))) }
            }
        }
        return spots
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
