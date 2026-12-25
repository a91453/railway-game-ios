import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2058: the building at Umeda with the red big wheel on its roof,
/// the studio's model: over the very ground it was surveyed on, its foot in
/// the ground and its windows upright glass; its own two outlines alone
/// taken from the map; clear of the streets, and standing beside the Osaka
/// Loop Line's viaduct and Hankyu's once they are bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHepFiveFerrisWheelTests: XCTestCase {
    private static let landmark = Map3DHepFiveFerrisWheel.registration
    /// The studio's origin, from which it measured everything, and its
    /// datum there (the ground before the west door) over the model's foot.
    private static let origin = (latitude: 34.70402, longitude: 135.50044)
    private static let datum: Float = 2

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, though it is registered 15 m from the
    /// studio's origin; the wheel 106 m up over the roof, its middle where
    /// OpenStreetMap has it (way 332292139) and its west side out over the
    /// street door.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        let body = try XCTUnwrap(Self.landmark.body).map { SIMD2($0.x, $0.y) }
        for (full, triangles) in [(true, 2_598), (false, 1_086)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -71.40, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 43.55, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -35.99, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 47.99, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -2, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 106, accuracy: 0.011)
            // The cabins at the top of the wheel, one near and two far.
            let top = corners.filter { $0.z > 105.9 }
            let middle = top.reduce(SIMD3<Float>.zero, +) / Float(max(top.count, 1))
            XCTAssertEqual(middle.x, -32.79, accuracy: 0.03)
            XCTAssertEqual(middle.y, -3.94, accuracy: 0.03)
            // The rectangle the track keeps clear of holds all of it but
            // 2.06 m of its north side, beside the Loop Line's viaduct: a
            // track 4 m off that still clears the wall by half a train.
            for (edge, (a, b)) in zip(body, body.dropFirst() + body.prefix(1)).enumerated() {
                let along = b - a
                let least = model.vertices.map { (along.x * ($0.y - a.y) - along.y * ($0.x - a.x)) / (along * along).sum().squareRoot() }.min()
                XCTAssertGreaterThan(try XCTUnwrap(least), edge == 2 ? -2.08 : -0.02, "outside its body")
            }
        }
    }

    /// Its windows, its atrium and its lifts are glass, upright, lit after
    /// dark; nothing else is, the wheel least of all.
    func testOnlyItsWindowsAreGlass() {
        for (full, windows, lifts) in [(true, 34, 22), (false, 24, 14)] {
            let vertices = Self.landmark.model(full: full).vertices
            let panes = vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.001 })
            XCTAssertEqual(panes.count { $0.color == Map3DPalette.signBracket }, windows * 3)
            XCTAssertEqual(panes.count { $0.color == Map3DPalette.paneSky }, lifts * 3)
            XCTAssertEqual(panes.count, (windows + lifts) * 3)
            XCTAssertTrue(panes.allSatisfy { $0.z - Self.datum < 46.6 }, "glass on the wheel")
        }
    }

    /// From each of Kansai's beginnings, its foot, near and far, is in the
    /// ground, a metre and a half out from it too, and the ground is no more
    /// than a hand over its floor anywhere.
    func testItStandsInTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            var least = Float.infinity, most = -Float.infinity
            for full in [true, false] {
                let feet = Self.landmark.model(full: full).vertices.filter { $0.z < 0.011 }
                XCTAssertGreaterThanOrEqual(feet.count, 24)
                for p in feet {
                    let over = builder.steadyGround(x: p.x, z: -p.y) - foot
                    most = max(most, over)
                    least = min(least, over)
                    for step in 0..<8 {
                        let turn = Float(step) * Float.pi / 4
                        least = min(least, builder.steadyGround(x: p.x + 1.5 * cos(turn), z: -(p.y + 1.5 * sin(turn))) - foot)
                    }
                }
            }
            print("DECISION-2058 beginning \(start): its foot \(least) to \(most) m in the ground")
            XCTAssertGreaterThan(least, 1, "beginning \(start)")
            XCTAssertLessThan(most - Self.datum, 0.5, "beginning \(start): the ground over its floor")
        }
    }

    /// No street runs through it, its wheel out over the west door
    /// included; its own outlines (the building, way 161451126, and the
    /// wheel, way 332292139, which the map pack does not have) are not
    /// drawn again and none of the buildings beside it is taken.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2058 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 0, "on a street")
        XCTAssertLessThan(street, 20, "the streets round it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 150 }) else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2058 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 150 m, the nearest \(neighbour) m away")
        // Its own, and Hankyu's terminus, which has a model of its own.
        let hankyu = Map3DHankyuOsakaUmedaStation.registration
        let at = frame.worldPosition(latitude: hankyu.latitude, longitude: hankyu.longitude)
        let terminus = builder.point(x: at.x, y: at.y, height: 0)
        XCTAssertEqual(gone.count { hypot($0.x, $0.y) < 5 }, 1, "its own outline")
        XCTAssertEqual(gone.count { hypot($0.x - terminus.x, $0.y + terminus.z) < 50 }, 1, "Hankyu's")
        XCTAssertEqual(gone.count, 2)
        XCTAssertGreaterThan(stays, 40)
        XCTAssertGreaterThan(neighbour, 2.5, "a building against it")
        XCTAssertLessThan(neighbour, 3.5, "the building 2.8 m off its south side")
    }

    /// The Osaka Loop Line bought, alone and with JR's and Hankyu's Kyoto
    /// lines: the game lays it 3.2 m from the north wall, a train's half
    /// width and more, its viaduct clear of the building and of the wheel
    /// over it, and it stands. (The box round it east and north reaches
    /// over the tracks: without `body` it would go.)
    @MainActor
    func testItStandsBesideTheLoopLine() throws {
        for order in [["jrwest:O"], ["jrwest:A", "jrwest:O", "hankyu:HK"]] {
            let m = try Self.bought(order)
            XCTAssertTrue(m.stands, "\(order)")
            XCTAssertGreaterThan(m.track, 3, "\(order): the trains' room")
            XCTAssertLessThan(m.track, 10, "\(order): the line beside it")
            XCTAssertGreaterThan(m.viaduct, 1.5, "\(order): the viaduct against its wall")
            XCTAssertFalse(m.boxIsClear, "\(order): the measure: the box round it reaches over the tracks")
        }
    }

    // MARK: -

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
        return builder
    }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The scene round it with `order` bought: whether it stands, how far
    /// it is, near or far, seen from above, from the nearest track's middle
    /// and from what is drawn of the lines over the street (metres), and
    /// whether the box round it is clear.
    @MainActor
    private static func bought(_ order: [String]) throws -> (stands: Bool, track: Float, viaduct: Float, boxIsClear: Bool) {
        let session = try KansaiRailwaysTests.kansai(balance: RelayKamomeTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(order, on: session)
        let world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = Set([true, false].flatMap { landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
            .map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        func nearest(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
            points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }
            .map { nearest($0, $1) }.min() ?? .infinity
        // What the lines alone draw over the street beside it: the scene's
        // triangles less the landmark's own, by the scene without it.
        var bare = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: builder.region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        bare.trackCover = Map3DTrackCover(snapshot, builder: &bare)
        _ = bare.addTrack(snapshot)
        bare.addViaducts()
        var viaduct = Float.infinity
        let street = bare.steadyGround(x: centre.x, z: centre.z) + 3
        for mesh in bare.nearMeshes.values {
            for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
                guard corners.contains(where: { $0.y > street && hypot($0.x - centre.x, $0.z - centre.z) < 100 }) else { continue }
                for (a, b) in zip(corners, corners.dropFirst() + corners.prefix(1)) { viaduct = min(viaduct, nearest(a, b)) }
            }
        }
        let box = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: landmark.model(full: true)), origin: centre, rotation: 0)
        let stands = built.contains(landmark.id), boxIsClear = builder.isClearOfTrack(box)
        print("DECISION-2058 \(order): stands \(stands), the nearest track \(track) m, the viaduct \(viaduct) m away, the box round it clear \(boxIsClear)")
        return (stands, track, viaduct, boxIsClear)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
