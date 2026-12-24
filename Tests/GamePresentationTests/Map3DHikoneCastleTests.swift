import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2029: the keep of Hikone Castle in Shiga, the studio's model of
/// the keep, its turret and gallery on their stone walls: over the very
/// ground it was surveyed on; every wall down in the hillside, the northern
/// ones too, and both its doorsteps clear of the ground; its own outline
/// alone taken from the map.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHikoneCastleTests: XCTestCase {
    private static let landmark = Map3DHikoneCastle.registration
    /// The studio's origin, the middle of the outline, from which it
    /// measured everything, and its datum there (the hilltop's ground) over
    /// the model's foot.
    private static let origin = (latitude: 35.2765012, longitude: 136.2518978)
    private static let datum: Float = 10

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it. It is registered at the middle of its
    /// footprint, 3.1 m from the studio's origin, and stands where it would
    /// at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 4_594), (false, 1_700)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -18.96, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 24.20, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -17.90, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 14.43, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -10, accuracy: 0.011, "the northern walls' foot")
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 21.44, accuracy: 0.011, "the roof ornaments' tips")
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, the foot of every wall, near and
    /// far, is well down in the ground, a metre and a half out from it too,
    /// and neither the ground nor the land drawn on it is over a doorstep.
    func testItsWallsReachTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let round = stride(from: -32, through: 32, by: 8).flatMap { x in stride(from: -32, through: 32, by: 8).map { builder.steadyGround(x: Float(x), z: Float($0)) } }
            guard seen.insert(round).inserted else { continue }
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            func over(_ x: Float, _ y: Float) -> Float { builder.steadyGround(x: x, z: -y) - foot }
            for full in [true, false] {
                let corners = Self.landmark.model(full: full).vertices
                // The gallery's and turret's walls, the keep's, the entrance
                // hut's, and near by the two flights of wooden steps.
                for (name, height, north) in [("gallery and turret", Float(0), Float(16)), ("keep", 5, 0), ("entrance", 5.4, 0)] + (full ? [("steps", 7.8, 0)] : []) {
                    let feet = corners.filter { abs($0.z - height) < 0.011 }
                    XCTAssertGreaterThanOrEqual(feet.count, 8, name)
                    var least = Float.infinity
                    for p in feet {
                        least = min(least, over(p.x, p.y))
                        for step in 0..<8 {
                            let turn = Float(step) * Float.pi / 4
                            least = min(least, over(p.x + 1.5 * cos(turn), p.y + 1.5 * sin(turn)))
                        }
                    }
                    print("DECISION-2029 \(full ? "near" : "far") \(name): the foot \(least - height) m in the ground at least")
                    XCTAssertGreaterThan(least - height, 0.5, "\(name) in the air")
                    if north > 0 { XCTAssertGreaterThan(try XCTUnwrap(feet.map(\.y).max()), 15, "the walls down the north slope") }
                }
            }
            // The entrance's door sill is 10.6 m over the foot, the gallery's 11.24 m.
            for (name, x, y, sill) in [("entrance", Float(4.5), Float(-1.4), Float(10.6)), ("gallery", 5.75, 6.6, 11.24)] {
                let clear = sill - over(x, y) - Map3DScene.Builder.lift(of: .wood)
                print("DECISION-2029 the \(name)'s sill \(clear) m over the ground")
                XCTAssertGreaterThan(clear, 0.2, name)
                XCTAssertLessThan(clear, 2.5, name)
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// No street runs near it; its own outline (way 363244224) is not drawn
    /// again and none of the castle's other buildings is taken.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        XCTAssertFalse(map.areas.isEmpty, "Shiga's own base map")
        var street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2029 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 30, "a street on the hilltop")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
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
        print("DECISION-2029 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 1)
        XCTAssertLessThan(try XCTUnwrap(gone.map { hypot($0.x, $0.y) }.max()), 6, "its own outline")
        XCTAssertGreaterThan(stays, 10)
        XCTAssertGreaterThan(neighbour, 10, "a building beside it")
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

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
