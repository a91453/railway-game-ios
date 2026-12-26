import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2252: the Changhua Roundhouse, the studio's model of the whole
/// yard: over the very ground it was surveyed on, its turntable's pit and
/// its tracks open to the sky wherever the game began, no street through it,
/// of the real buildings only its own outlines not drawn again, and the main
/// line beside it leaving it standing.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets;
/// `Map3DRoundhouseStockTests` its parked locomotives.)
final class Map3DChanghuaRoundhouseTests: XCTestCase {
    private static let landmark = Map3DChanghuaRoundhouse.registration
    private static let models = [true, false].map { landmark.model(full: $0) }
    /// The studio's origin (the middle of the box round way 220285047).
    private static let origin = (latitude: 24.0858608, longitude: 120.5401168)
    private static let datum = Map3DChanghuaRoundhouse.datum
    /// The pit's radius (way 220285048) and its floor, the studio's metres.
    private static let pit: Float = 9.8, pitFloor: Float = 0.22

    /// Every triangle kept, near and far in one box, a centimetre or two from
    /// where the studio measured it; its pit round the middle of
    /// OpenStreetMap's turntable, twelve smokejacks over the stalls and two
    /// oil tanks; only its upright panes lit at night.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        // Registered where the middle of its footprint is from the studio's
        // origin, in metres on the ground.
        XCTAssertEqual((landmark.latitude - Self.origin.latitude) * 110_759.58, Double(Map3DChanghuaRoundhouse.middle.y), accuracy: 0.02)
        XCTAssertEqual((landmark.longitude - Self.origin.longitude) * 101_712.67, Double(Map3DChanghuaRoundhouse.middle.x), accuracy: 0.02)
        let focus = LandmarkMesh.roundhouseFocus
        for (model, triangles) in zip(Self.models, [8_592, 3_388]) {
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map {
                SIMD3($0.x + Map3DChanghuaRoundhouse.middle.x, $0.y + Map3DChanghuaRoundhouse.middle.y, $0.z - Self.datum)
            }
            for (found, wanted) in try [(XCTUnwrap(corners.map(\.x).min()), Float(-42.94)), (XCTUnwrap(corners.map(\.x).max()), 42.53),
                                        (XCTUnwrap(corners.map(\.y).min()), -49.90), (XCTUnwrap(corners.map(\.y).max()), 28.96),
                                        (XCTUnwrap(corners.map(\.z).min()), -1.60), (XCTUnwrap(corners.map(\.z).max()), 11.16)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02)
            }
            // The pit's floor.
            let floor = model.vertices.filter { $0.color == Map3DPalette.redBrick && $0.nz > 0.9 && abs($0.z - Self.datum - Self.pitFloor) < 0.011 }
            let round = floor.map { hypot($0.x - focus.x, $0.y - focus.y) }
            XCTAssertGreaterThan(floor.count, 24)
            XCTAssertEqual(try XCTUnwrap(round.max()), Self.pit, accuracy: 0.5)
            // One smokejack a stall, on its bearing.
            let bounds = LandmarkMesh.roundhouseStallBounds
            let caps = model.vertices.filter { $0.z - Self.datum > 11 }
            let stalls = Set(caps.map { cap in
                let bearing = atan2(cap.y - focus.y, cap.x - focus.x) * 180 / .pi
                return bounds.dropFirst().firstIndex { bearing < $0 } ?? 0
            })
            XCTAssertEqual(stalls, Set(1...12))
            // The oil tanks (ways 307109027 and 307109028), 9 m high.
            for (east, north) in [(Float(-28.86), Float(-42.75)), (-38.17, -45.34)] {
                let x = east - Map3DChanghuaRoundhouse.middle.x, y = north - Map3DChanghuaRoundhouse.middle.y
                let tank = model.vertices.filter { hypot($0.x - x, $0.y - y) < 4.9 }
                XCTAssertEqual(try XCTUnwrap(tank.map(\.z).max()) - Self.datum, 9.04, accuracy: 0.02)
            }
            let panes = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.color == Map3DPalette.slateRoofTile && abs($0.nz) < 0.02 })
        }
    }

    /// The map's 64 m ground lies a little differently under it in each game:
    /// at every one of 64 beginnings, 8 m apart, the ground is under the
    /// pit's floor and its yard, and the foot of all of it is in the ground.
    func testThePitAndTheYardAreOpenWhereverTheGameBegan() throws {
        let landmark = Self.landmark, focus = LandmarkMesh.roundhouseFocus
        let feet = Set(Self.models.flatMap(\.vertices).filter { $0.z < 0.01 }.map { SIMD2($0.x, $0.y) })
        XCTAssertGreaterThan(feet.count, 100)
        var pit: [SIMD2<Float>] = []
        for x in stride(from: -Self.pit, through: Self.pit, by: 1.4) {
            for y in stride(from: -Self.pit, through: Self.pit, by: 1.4) where hypot(x, y) <= Self.pit { pit.append(SIMD2(focus.x + x, focus.y + y)) }
        }
        var least = Float.infinity, most = -Float.infinity, over = -Float.infinity
        for step in 0..<64 {
            var (builder, centre) = try Self.scene(east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            let near = Self.models[0]
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
            let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
            XCTAssertNil(footing.plinth)
            func ground(_ p: SIMD2<Float>) -> Float { builder.drawnGround(x: centre.x + p.x, z: centre.z - p.y) - footing.ground }
            let foot = feet.map(ground)
            least = min(least, foot.min() ?? 0)
            most = max(most, foot.max() ?? 0)
            over = max(over, pit.map(ground).max() ?? 0)
        }
        print("DECISION-2252 its feet \(least) to \(most) m in the ground; the ground under the pit's floor by \(Self.datum + Self.pitFloor - over) m at least")
        XCTAssertGreaterThan(least, 0.5, "in the air")
        // The yard's edge is 0.84 m over the studio's 0.
        XCTAssertLessThan(most, Self.datum + 0.6, "the ground over its yard")
        XCTAssertLessThan(over, Self.datum + Self.pitFloor - 0.05, "the ground over the pit's floor")
    }

    /// No street through it; of the real buildings, only those that are its
    /// own not drawn again, and none of the others in it.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let landmark = Self.landmark
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        let points = Set(Self.models.flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var clear = Float.infinity, streets = 0
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                streets += 1
                clear = min(clear, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 200 else { continue }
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
        print("DECISION-2252 the nearest street's edge \(clear) m away of \(streets); not drawn \(gone); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        // The shed, its rear annexe, the observation deck, the guardhouse and
        // a tank; the depot's own office and stores beside it stay.
        XCTAssertEqual(gone.count, 5, "\(gone)")
        XCTAssertGreaterThan(streets, 5)
        XCTAssertGreaterThan(clear, 1, "on a street")
        XCTAssertGreaterThan(stays, 60)
        XCTAssertGreaterThan(neighbour, 0.5, "a building in it")
    }

    /// Its outline holds all of it; the main line 25 m past it leaves it
    /// standing, a track through its yard does not, a tunnel under it does.
    func testTheTrackKeepsClearOfIt() throws {
        let landmark = Self.landmark
        let outline = try XCTUnwrap(landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        XCTAssertTrue(Self.models.flatMap(\.vertices).allSatisfy { Map3DScene.Builder.comes(Map3DPoint($0.x, 0, -$0.y), within: 0.01, of: outline) })
        let (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        func stands(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) -> Bool {
            var crossed = builder
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(landmark.id)
        }
        // The Mountain and Coast lines' two tracks (ways 796686558 and
        // 109806489), as OpenStreetMap has them beside it.
        for line in [[SIMD2<Float>(-68.3, -211.2), SIMD2(-15, -133.6), SIMD2(79.9, 2.9), SIMD2(128.4, 52.7), SIMD2(223.6, 120.3)],
                     [SIMD2(-39.7, -185.5), SIMD2(56.8, -38.6), SIMD2(101.2, 20.8), SIMD2(146.5, 62.9), SIMD2(215.9, 110.2)]] {
            for (a, b) in zip(line, line.dropFirst()) { XCTAssertTrue(stands(a, b), "the main line past it") }
        }
        XCTAssertFalse(stands(SIMD2(-100, -20), SIMD2(100, -20)), "over the turntable")
        XCTAssertFalse(stands(SIMD2(0, -100), SIMD2(0, 100)), "through the stalls")
        XCTAssertTrue(stands(SIMD2(0, -100), SIMD2(0, 100), .tunnel), "a tunnel under it")
    }

    // MARK: -

    /// The scene in a game begun `east` and `north` metres from it, its
    /// ground as the map draws it, and the landmark's middle there.
    private static func scene(east: Double, north: Double) throws -> (Map3DScene.Builder, Map3DPoint) {
        let degree = 111_319.49
        let latitude = landmark.latitude + north / degree
        let longitude = landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))
        let (first, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: latitude, longitude: longitude, half: 300)
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds), grid = try water.get()
        var world = GameWorld.newGame(anchor: anchor, land: [], water: grid.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = Map3DScene.Builder(originX: first.originX, originY: first.originY, region: first.region, world: world,
                                         heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        builder.state.water.grid = grid
        builder.levelGround(under: world.railwaySnapshot())
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (builder, builder.point(x: place.x, y: place.y, height: 0))
    }

    private static let water = Result {
        try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
