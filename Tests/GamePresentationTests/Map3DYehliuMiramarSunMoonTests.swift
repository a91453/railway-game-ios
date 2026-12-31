import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2294: the second models of Yehliu's three rocks, the Miramar
/// Ferris wheel, and Sun Moon Lake's Ci'en Pagoda and Lalu Island: as they
/// were passed, each on its ground wherever the game began: the rocks' feet
/// in it, the wheel's anchors in its shopping centre's roof, the pagoda's
/// terraces at the height they were measured at on a level hilltop, the island's rafts over the lake; and the pagoda's woods clear
/// of it. (`Map3DLandmarkRegistryTests` holds their hashes, sizes and
/// budgets.)
final class Map3DYehliuMiramarSunMoonTests: XCTestCase {
    private static let rocks = [Map3DYehliuQueensHead.registration, Map3DYehliuMushroomRocks.rockA, Map3DYehliuMushroomRocks.rockB]
    private static let wheel = Map3DMiramarWheel.registration
    private static let pagoda = Map3DCienPagoda.registration, grove = Map3DCienPagodaGrove.registration
    private static let island = Map3DLaluIsland.registration
    /// The pagoda's height 0, the foot of its steps, over its model's foot
    /// and over the datum.
    private static let steps: Float = 16.00, level: Float = 941.00

    /// Every triangle kept, near and far in one box. A rock's origin is
    /// its neck, not its box's middle.
    func testTheyStandAsSurveyed() throws {
        typealias Box = (west: Float, east: Float, south: Float, north: Float, top: Float)
        let passed: [(landmark: Map3DLandmarkRegistration, near: Int, far: Int, box: Box)] = [
            (Self.rocks[0], 1_694, 716, (-1.24, 0.62, -0.78, 0.60, 2.70)),
            (Self.rocks[1], 614, 274, (-0.78, 0.98, -1.08, 0.66, 1.95)),
            (Self.rocks[2], 678, 272, (-0.95, 0.86, -0.86, 0.74, 1.65)),
            (Self.wheel, 6_852, 2_992, (-39.97, 39.97, -7.84, 7.84, 85.73)),
            (Self.pagoda, 5_972, 2_590, (-22.30, 22.30, -21.87, 21.87, 62.00)),
            (Self.island, 2_510, 1_010, (-39.44, 39.44, -10.735, 10.735, 10.10)),
        ]
        for (landmark, near, far, box) in passed {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1, landmark.id)
            XCTAssertEqual(landmark.map, "taiwan", landmark.id)
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, "\(landmark.id) \(full)")
                for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), box.west), (XCTUnwrap(vertices.map(\.x).max()), box.east),
                                            (XCTUnwrap(vertices.map(\.y).min()), box.south), (XCTUnwrap(vertices.map(\.y).max()), box.north),
                                            (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), box.top)] {
                    XCTAssertEqual(found, wanted, accuracy: 0.011, "\(landmark.id) \(full)")
                }
            }
        }
    }

    /// Decision 2242: the wheel's legs and spokes floodlit, its two rims
    /// shining and its cabins' windows lit; the pagoda's brick, balconies,
    /// brackets and finial floodlit, its eaves dark; the rocks and the island
    /// dark.
    func testTheirLights() {
        for full in [true, false] {
            func colours(_ landmark: Map3DLandmarkRegistration, _ layer: Float) -> Set<UInt32> {
                Set(landmark.model(full: full).vertices.filter { $0.layer == layer }.map(\.color))
            }
            XCTAssertEqual(colours(Self.wheel, Map3DVertex.floodlit), [Map3DPalette.tankSteel], "\(full)")
            XCTAssertEqual(colours(Self.wheel, Map3DVertex.glowing), [Map3DPalette.heritageBrick], "\(full)")
            XCTAssertEqual(colours(Self.wheel, LandmarkMesh.curtain), [Map3DPalette.slateRoofTile, Map3DPalette.paneSky], "\(full)")
            XCTAssertEqual(colours(Self.pagoda, Map3DVertex.floodlit),
                           [Map3DPalette.timber, Map3DPalette.tileWhite, Map3DPalette.patinaGreen, Map3DPalette.slatGold], "\(full)")
            XCTAssertTrue(colours(Self.pagoda, LandmarkMesh.plain).contains(Map3DPalette.signBracket), "\(full): its eaves")
            for landmark in Self.rocks + [Self.island] {
                XCTAssertTrue(landmark.model(full: full).vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "\(landmark.id) \(full)")
            }
            for landmark in [Self.wheel, Self.pagoda] {
                let model = landmark.model(full: full)
                print("DECISION-2294", landmark.id, full ? "near" : "far", "floodlit", Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit),
                      "glowing", Map3DLandmarkNightLightingTests.share(model, Map3DVertex.glowing))
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At every one of 64 beginnings, 8 m apart, the
    /// foot of each rock is in the ground all round, and the ground is not
    /// up to its head.
    func testTheRocksStandInTheGround() throws {
        for rock in Self.rocks {
            let ground = [true, false].flatMap { rock.model(full: $0).vertices.filter { $0.z < 0.01 } }
            XCTAssertGreaterThan(ground.count, 8)
            var least = Float.infinity, most = -Float.infinity
            for step in 0..<64 {
                let (builder, _) = try Self.scene(rock, step: step, half: 100)
                let foot = builder.steadyGround(x: 0, z: 0) - rock.sink
                for corner in ground {
                    let deep = builder.steadyGround(x: corner.x, z: -corner.y) - foot
                    (least, most) = (min(least, deep), max(most, deep))
                }
            }
            print("DECISION-2294 \(rock.id): its foot \(least) to \(most) m in the ground")
            XCTAssertGreaterThan(least, 0, "\(rock.id): a gap under it")
            XCTAssertLessThan(most, 0.5, "\(rock.id): sunk")
        }
    }

    /// The shopping centre under the wheel is drawn (its outline's middle is
    /// not under the wheel's), its roof just under the wheel's platform and
    /// the wheel's anchors in it.
    func testTheWheelStandsOnItsRoof() throws {
        let wheel = Self.wheel
        var spread: (Float, Float) = (.infinity, -.infinity)
        for step in 0..<64 {
            var (builder, frame) = try Self.scene(wheel, step: step, half: 300)
            builder.target = .near
            var centre = builder
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(wheel.id))
            let foot = try XCTUnwrap(builder.state.landmarks.placedGround[wheel.id])
            XCTAssertEqual(foot, wheel.baseHeight - wheel.sink, accuracy: 0.001)
            let placed = builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
            let tiles = try FootprintTiles(data: Data(contentsOf: Self.maps.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
            let anchors = [true, false].flatMap { wheel.model(full: $0).vertices.filter { $0.z < 0.01 } }
            XCTAssertGreaterThan(anchors.count, 8)
            var under = 0
            for building in Map3DFootprints(tiles: tiles, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3,
                      Self.holds(outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }, 0, 0) else { continue }
                under += 1
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                XCTAssertGreaterThan(alone.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }, placed, "the shopping centre is not drawn")
                // Every anchor in the roof, not beside it over the street.
                centre.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                let top = Tops(centre.nearMeshes.values.flatMap(Self.corners).filter(Self.isLevel))
                let roofs = try anchors.map { try XCTUnwrap(top.heights($0.x, -$0.y).filter { $0 > foot }.max(), "\(step): no roof under an anchor") }
                let (low, high) = try (XCTUnwrap(roofs.min()), XCTUnwrap(roofs.max())), platform = foot + wheel.sink
                spread = (min(spread.0, low), max(spread.1, high))
                XCTAssertGreaterThan(low, foot + 0.5, "\(step): its anchors over the roof")
                XCTAssertLessThan(high, platform, "\(step): the roof over its platform")
                XCTAssertLessThan(platform - low, 0.5, "\(step): its platform in the air")
            }
            XCTAssertEqual(under, 1, "the shopping centre")
        }
        print("DECISION-2294 the shopping centre's roof \(spread.0) to \(spread.1) m, the wheel's platform \(wheel.baseHeight) m, its anchors \(wheel.baseHeight - wheel.sink) m")
    }

    /// At every one of 64 beginnings and on the map of the whole island, the
    /// pagoda's steps start 941 m over the datum, and the hilltop is level
    /// a hand under them, all round its terraces and over the forecourt, so
    /// that its foundations are in the ground and nothing of it is covered.
    func testThePagodaStandsAtOneHeight() throws {
        let landmark = Self.pagoda, foot = landmark.baseHeight - landmark.sink
        XCTAssertEqual(foot + Self.steps, Self.level, accuracy: 0.001)
        let height = try XCTUnwrap(Map3DCienPagoda.ground.level).height
        XCTAssertEqual(height, Self.level - 0.1, accuracy: 0.001)
        for step in 0..<65 {
            let (builder, frame) = try step < 64 ? Self.scene(landmark, step: step, half: 150) : Self.wholeIsland(landmark, half: 150)
            var ground: (Float, Float) = (.infinity, -.infinity), slopes: (Float, Float) = (.infinity, -.infinity)
            for x in stride(from: Float(-24), through: 24, by: 2) {
                for y in stride(from: Float(-30), through: 23, by: 1) {
                    let here = builder.steadyGround(x: x, z: -y)
                    ground = (min(ground.0, here), max(ground.1, here))
                }
            }
            for x in stride(from: Float(-140), through: 140, by: 4) {
                for y in stride(from: Float(-140), through: 140, by: 4) {
                    let here = builder.steadyGround(x: x, z: -y)
                    slopes = (min(slopes.0, here), max(slopes.1, here))
                }
            }
            if step % 9 == 0 || step == 64 { print("DECISION-2294 the pagoda \(step): level \(ground.0) to \(ground.1) m, the hill round it \(slopes.0) to \(slopes.1) m") }
            XCTAssertEqual(ground.0, height, accuracy: 0.01, "\(step)")
            XCTAssertEqual(ground.1, height, accuracy: 0.01, "\(step)")
            var standing = builder
            XCTAssertTrue(standing.addHongKongLandmarks(frame: frame).isSuperset(of: [landmark.id, Self.grove.id]), "\(step)")
            XCTAssertEqual(try XCTUnwrap(standing.state.landmarks.placedGround[landmark.id]), foot, accuracy: 0.001, "\(step)")
        }
    }

    /// Its woods beside it, not in it, near and far: of the grove made round
    /// the first model, the trees that stood where the terraces and steps
    /// are now are gone, those on the lake's side are not.
    func testThePagodasWoodsStandClearOfIt() throws {
        let landmark = Self.pagoda, grove = Self.grove
        let (builder, frame) = try Self.scene(landmark, step: 0, half: 100)
        let place = frame.worldPosition(latitude: grove.latitude, longitude: grove.longitude)
        let at = builder.point(x: place.x, y: place.y, height: 0)
        for (full, triangles) in [(true, 1_022), (false, 486)] {
            let model = grove.model(full: full), body = Self.tops(landmark.model(full: full), foot: 0)
            XCTAssertEqual(model.indices.count / 3, triangles)
            var inside = 0, north = 0
            for index in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let c = (0..<3).map { model.vertices[Int(model.indices[index + $0])] }.map { SIMD2(at.x + $0.x, -at.z + $0.y) }
                if c.allSatisfy({ $0.y > 22 }) { north += 1 }
                for i in 0...8 {
                    for j in 0...(8 - i) {
                        let p = c[0] + (c[1] - c[0]) * (Float(i) / 8) + (c[2] - c[0]) * (Float(j) / 8)
                        if !body.heights(p.x, -p.y).isEmpty { inside += 1 }
                    }
                }
            }
            XCTAssertEqual(inside, 0, "\(full): the woods in it")
            XCTAssertGreaterThan(north, 40, "\(full): the woods on the lake's side")
        }
    }

    /// The lake's bed under the island is level wherever the game began, its
    /// foot in it, and every one of its seven rafts, near and far, over the
    /// water the map draws on it.
    func testTheIslandsRaftsFloat() throws {
        let landmark = Self.island, water = Map3DScene.Builder.lift(of: .water)
        let models = [landmark.model(full: true), landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        var uneven: Float = 0, least = Float.infinity
        for step in 0..<64 {
            let (builder, _) = try Self.scene(landmark, step: step, half: 150)
            let middle = builder.steadyGround(x: 0, z: 0), foot = middle - landmark.sink
            var bed: (Float, Float) = (.infinity, -.infinity)
            for corner in feet {
                let ground = builder.steadyGround(x: corner.x, z: -corner.y)
                bed = (min(bed.0, ground), max(bed.1, ground))
                least = min(least, ground - foot)
            }
            // And the lake round it: its own level is no step in the bed.
            for (x, y) in [(-140, 0), (140, 0), (0, -140), (0, 140), (-70, -70), (70, 70)] as [(Float, Float)] {
                let ground = builder.steadyGround(x: x, z: -y)
                bed = (min(bed.0, ground), max(bed.1, ground))
            }
            uneven = max(uneven, bed.1 - bed.0)
        }
        print("DECISION-2294 the lake's bed uneven by at most \(uneven) m, the island's foot at least \(least) m in it")
        XCTAssertGreaterThan(least, 0.3, "the island out of the lake's bed")
        XCTAssertLessThan(uneven, 0.1, "the lake's bed is not level under and round it")
        // The rafts' timber frames: joined corners, seven groups of them.
        for (model, full) in zip(models, [true, false]) {
            let frames = model.parts().filter { part in
                part.contains { model.vertices[$0].color == Map3DPalette.cityRoofs[2].color && model.vertices[$0].z < landmark.sink + 0.6 }
            }.map { part in part.map { model.vertices[$0] } }
            let tops = frames.compactMap { $0.map(\.z).max() }
            print("DECISION-2294 \(full ? "near" : "far"): \(frames.count) frames, their tops \(tops.map { $0 - landmark.sink - water }) m over the water")
            XCTAssertGreaterThanOrEqual(frames.count, 7, "\(full)")
            XCTAssertTrue(tops.allSatisfy { $0 - landmark.sink > water + 0.15 }, "\(full): a raft under the water")
        }
    }

    // MARK: -

    private static let maps = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    private static let waterGrid = Result {
        try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }

    /// The scene round `landmark`, its middle at the scene's, in a game begun
    /// at one of 64 places 8 m apart round it, its ground as the map draws it
    /// and its terraces planned.
    private static func scene(_ landmark: Map3DLandmarkRegistration, step: Int, half: Double) throws -> (Map3DScene.Builder, RealWorldFrame) {
        let degree = 111_319.49, east = Double(step % 8) * 8, north = Double(step / 8) * 8
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        let bounds = GameWorld.newGameBounds
        return try scene(landmark, half: half, world: GameWorld.newGame(
            anchor: anchor, land: [], water: try waterGrid.get().cells(frame: RealWorldFrame(anchor: anchor, bounds: bounds), bounds: bounds)))
    }

    private static func wholeIsland(_ landmark: Map3DLandmarkRegistration, half: Double) throws -> (Map3DScene.Builder, RealWorldFrame) {
        try scene(landmark, half: half, world: GameWorld.newWholeTaiwanGame())
    }

    private static func scene(_ landmark: Map3DLandmarkRegistration, half: Double, world begun: GameWorld) throws -> (Map3DScene.Builder, RealWorldFrame) {
        var world = begun
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = half * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        let snapshot = world.railwaySnapshot()
        builder.state.water.grid = try waterGrid.get()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, frame)
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }

    private static func isLevel(_ corners: [Map3DPoint]) -> Bool {
        corners.allSatisfy { abs($0.y - corners[0].y) < 0.01 }
    }

    private static func tops(_ model: LandmarkMesh, foot: Float) -> Tops {
        Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
        })
    }

    private static func holds(_ ring: [Map3DPoint], _ x: Float, _ z: Float) -> Bool {
        Map3DOceanParkRides.contains(ring.map { (x: Double($0.x), y: Double($0.z)) }, x: Double(x), y: Double(z))
    }

    /// Triangles seen from above, by the 8 m squares they reach.
    private struct Tops {
        private var cells: [SIMD2<Int32>: [[Map3DPoint]]] = [:]

        init(_ triangles: [[Map3DPoint]]) {
            for corners in triangles {
                let xs = corners.map(\.x), zs = corners.map(\.z)
                for column in Self.cell(xs.min()!)...Self.cell(xs.max()!) {
                    for row in Self.cell(zs.min()!)...Self.cell(zs.max()!) { cells[SIMD2(column, row), default: []].append(corners) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        /// The heights of every triangle over (or under) a point.
        func heights(_ x: Float, _ z: Float) -> [Float] {
            (cells[SIMD2(Self.cell(x), Self.cell(z))] ?? []).compactMap { t in
                let (a, b, c) = (t[0], t[1], t[2])
                let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / area
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return a.y + (b.y - a.y) * v + (c.y - a.y) * w
            }
        }
    }
}
