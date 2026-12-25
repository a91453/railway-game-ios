import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2130: Tsui Sing Lau in Ping Shan, Hong Kong, the studio's model:
/// the pagoda's axis over the very point it was surveyed at, its door to
/// bearing 145°, three storeys each smaller than the one below, on the
/// surveyed ground with its paving over it and its foot in it; clear of the
/// lanes and of every neighbour, its own outline alone not drawn again.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DTsuiSingLauTests: XCTestCase {
    private static let landmark = Map3DTsuiSingLau.registration
    /// The studio's 0, the yard, over the model's foot.
    private static let yard: Float = 1.5
    /// The pagoda's axis, from the middle of its yard (east, north).
    private static let axis = SIMD2<Float>(-1.62, 0.015)
    /// The way out of its door, bearing 145°.
    private static let door = SIMD2<Float>(sin(145 * .pi / 180), cos(145 * .pi / 180))

    /// A point of the model as the studio measured it: east and north of the
    /// axis, up from the yard.
    private static func surveyed(_ v: Map3DVertex) -> SIMD3<Float> { SIMD3(v.x - axis.x, v.y - axis.y, v.z - yard) }

    /// Every triangle kept, and near and far within 2 cm of the studio's
    /// box about the point it was surveyed at, though it is registered at
    /// the middle of its yard.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.hongKong.packFolder)
        let world = GameWorld.newOverseasGame(try HongKongMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let way = frame.worldPosition(latitude: 22.448811, longitude: 114.006119)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual((way.x - middle.x) / metre, Double(Self.axis.x), accuracy: 0.01)
        XCTAssertEqual((middle.y - way.y) / metre, Double(Self.axis.y), accuracy: 0.01)
        for (full, triangles) in [(true, 3_108), (false, 1_126)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let points = model.vertices.map(Self.surveyed)
            for (found, wanted) in try [(XCTUnwrap(points.map(\.x).min()), Float(-6.25)), (XCTUnwrap(points.map(\.x).max()), 9.49),
                                        (XCTUnwrap(points.map(\.y).min()), -7.01), (XCTUnwrap(points.map(\.y).max()), 6.98),
                                        (XCTUnwrap(points.map(\.z).min()), -1.50), (XCTUnwrap(points.map(\.z).max()), 13.27)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            // The finial, the highest of it, is over the axis.
            let top = points.filter { $0.z > 13.2 }
            XCTAssertFalse(top.isEmpty)
            XCTAssertLessThan(try XCTUnwrap(top.map { hypot($0.x, $0.y) }.max()), 0.4, "\(full)")
        }
    }

    /// Three green glazed edges, each roof smaller than the one below; the
    /// red frames on the door's side of the pagoda alone and the way in in
    /// the middle of it; nothing of it glass.
    func testItsStoreysAndItsDoor() throws {
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain })
            let reaches = try [Float(4.6)...5.1, 8.0...8.4, 11.3...11.8].map { storey -> Float in
                let edge = vertices.filter { $0.color == Map3DPalette.patinaGreen }.map(Self.surveyed).filter { storey.contains($0.z) }
                return try XCTUnwrap(edge.map { hypot($0.x, $0.y) }.max(), "no edge at \(storey)")
            }
            XCTAssertEqual(reaches[0], 3.5, accuracy: 0.1)
            XCTAssertEqual(reaches[1], 3.0, accuracy: 0.1)
            XCTAssertEqual(reaches[2], 2.8, accuracy: 0.1)
            // Over the terrace wall and the pots, the frames of the windows.
            let frames = vertices.filter { $0.color == Map3DPalette.terracottaTile }.map(Self.surveyed).filter { $0.z > 4 }
            XCTAssertFalse(frames.isEmpty)
            for point in frames { XCTAssertGreaterThan(point.x * Self.door.x + point.y * Self.door.y, 0, "a red frame on the back") }
            // The dark of the doorway, the lowest storey's.
            let opening = vertices.filter { $0.color == Map3DPalette.signBracket }.map(Self.surveyed).filter { (0.5...3.2).contains($0.z) }
            XCTAssertFalse(opening.isEmpty)
            for point in opening {
                XCTAssertGreaterThan(point.x * Self.door.x + point.y * Self.door.y, 1.8, "its door on another side")
                XCTAssertLessThan(abs(point.x * Self.door.y - point.y * Self.door.x), 0.75, "its door out of the middle")
            }
        }
    }

    /// The ground under the yard is the surveyed 5 m, level to a few
    /// centimetres, its paving over that and all its foot in it, near and
    /// far; the lanes at its foot are no longer in deep cuttings.
    func testItStandsOnTheSurveyedGround() throws {
        let (builder, frame) = try Self.scene()
        let corners = builder.surveyedCorners(of: Map3DTsuiSingLau.ground, frame: frame)
        XCTAssertEqual(corners.count, Map3DTsuiSingLau.ground.corners.count, "the grid is laid out otherwise")
        let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            let ground = vertices.map { builder.steadyGround(x: $0.x, z: -$0.y) }
            let low = try XCTUnwrap(ground.min()), high = try XCTUnwrap(ground.max())
            let feet = vertices.filter { $0.z < 0.011 }.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }
            let paving = vertices.filter { abs($0.z - Self.yard - 0.08) < 0.011 && $0.nz > 0.9 }.map { $0.z + foot - builder.steadyGround(x: $0.x, z: -$0.y) }
            XCTAssertGreaterThan(paving.count, 8)
            let least = try XCTUnwrap(feet.min()), over = try (XCTUnwrap(paving.min()), XCTUnwrap(paving.max()))
            print("DECISION-2130 \(full ? "near" : "far"): the ground \(low) to \(high) m, its foot at least \(least) m in it, its paving \(over.0) to \(over.1) m over it")
            XCTAssertEqual(low, 5, accuracy: 0.2)
            XCTAssertEqual(high, 5, accuracy: 0.2)
            XCTAssertGreaterThan(least, 1.2, "in the air")
            XCTAssertGreaterThan(over.0, 0.13, "the ground over its paving")
            XCTAssertLessThan(over.1, 0.40, "its paving in the air")
        }
        let levels = try XCTUnwrap(HongKongMapTests.ground().heights?.streetLevels)
        // On each of the two lanes round it, where they pass its yard.
        for (name, east, north) in [("the lane before its door", 4.0, -9.0), ("the lane behind it", -9.0, 3.0)] {
            let street = try XCTUnwrap(levels.target(latitude: Self.landmark.latitude + north / 111_399, longitude: Self.landmark.longitude + east / 102_954), name)
            let ground = builder.steadyGround(x: Float(east), z: Float(-north))
            print("DECISION-2130 \(name): the street \(street.level) m, the ground \(ground) m")
            XCTAssertLessThan(abs(street.level - ground), 1.6, name)
        }
    }

    /// No lane runs through it, its own outline (way 114393168's building)
    /// is the one not drawn again, and every other round it stays.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground()
        var (builder, frame) = try Self.scene()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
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

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 60 }) else { continue }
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
        print("DECISION-2130 the nearest lane's edge \(street) m away; not drawn \(gone); \(stays) drawn within 60 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(street, 0.3, "on a lane")
        XCTAssertEqual(gone.count, 1, "a neighbour taken")
        XCTAssertLessThan(hypot((gone.first ?? .zero).x, (gone.first ?? .zero).y), 5, "its own outline drawn in it")
        XCTAssertGreaterThanOrEqual(stays, 14)
        XCTAssertGreaterThan(neighbour, 4)
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, on the ground as the
    /// map draws it.
    private static func scene() throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try HongKongMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
