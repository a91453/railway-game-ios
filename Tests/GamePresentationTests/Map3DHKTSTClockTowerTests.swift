import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2220: the Tsim Sha Tsui Clock Tower and its long pool, the
/// studio's model: the tower's middle over the point it was surveyed at,
/// its pool on the way of bearing 131° before it, on the paving's surveyed
/// height with its foot in the ground all round; of the real buildings only
/// its own outline not drawn again, and no tree in the pool.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHKTSTClockTowerTests: XCTestCase {
    private static let landmark = Map3DHKTSTClockTower.registration
    /// The studio's 0, the paving at the tower's foot, over the model's foot.
    private static let paving: Float = 2.5
    /// The tower's middle, from the middle of the box round it and its pool
    /// (east, north).
    private static let tower = SIMD2<Float>(-12.77, 11.13)
    /// The way from the tower to the pool, bearing 131°, and across it.
    private static let along = SIMD2<Float>(sin(130.9 * .pi / 180), cos(130.9 * .pi / 180))
    private static let across = SIMD2<Float>(along.y, -along.x)

    /// Every triangle kept, near and far in the same box; the needle over
    /// the tower's middle; the pool's water, inside the curb of its 27.85 by
    /// 7.02 m, on the tower's own axis and wholly before it.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.hongKong.packFolder)
        let world = GameWorld.newOverseasGame(try HongKongMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let surveyed = frame.worldPosition(latitude: 22.2935934, longitude: 114.1695386)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual((surveyed.x - middle.x) / metre, Double(Self.tower.x), accuracy: 0.1)
        XCTAssertEqual((middle.y - surveyed.y) / metre, Double(Self.tower.y), accuracy: 0.1)
        for (full, triangles) in [(true, 3_392), (false, 1_394)] {
            let vertices = Self.landmark.model(full: full).vertices
            XCTAssertEqual(Self.landmark.model(full: full).indices.count / 3, triangles)
            for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), Float(-18.58)), (XCTUnwrap(vertices.map(\.x).max()), 18.58),
                                        (XCTUnwrap(vertices.map(\.y).min()), -16.94), (XCTUnwrap(vertices.map(\.y).max()), 16.94),
                                        (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), 51.80)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            let needle = vertices.filter { $0.z > 51.7 }
            XCTAssertFalse(needle.isEmpty)
            for point in needle { XCTAssertLessThan(hypot(point.x - Self.tower.x, point.y - Self.tower.y), 0.3, "\(full)") }
            let water = vertices.filter { $0.color == Map3DPalette.water }.map { SIMD2($0.x, $0.y) - Self.tower }
            let on = water.map { $0.dot(Self.along) }, off = water.map { $0.dot(Self.across) }
            let length = try XCTUnwrap(on.max()) - XCTUnwrap(on.min()), width = try XCTUnwrap(off.max()) - XCTUnwrap(off.min())
            print("DECISION-2220 \(full ? "near" : "far"): the water \(length) by \(width) m, \(on.min() ?? 0) m before the tower")
            XCTAssertEqual(length, 26.76, accuracy: 0.05)
            XCTAssertEqual(width, 6.00, accuracy: 0.05)
            XCTAssertGreaterThan(try XCTUnwrap(on.min()), 5, "the water under the tower")
            XCTAssertEqual(try XCTUnwrap(off.max()) + XCTUnwrap(off.min()), 0, accuracy: 0.4, "the pool off the tower's axis")
        }
    }

    /// A dial on each of its four sides, whose hands and stars are white on
    /// dark, and eight free columns: seen from all round, where the open
    /// shell it replaces had a hole in its back.
    func testItsFourSides() throws {
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain })
            XCTAssertEqual(Set(vertices.map(\.color)), Set(Self.landmark.palette), "\(full)")
            // The dials' middles stand 20.68 m over the paving.
            let dials = vertices.filter { $0.color == Map3DPalette.ground && abs($0.z - Self.paving - 20.68) < 1.5 }
            for side in [Self.along, -Self.along, Self.across, -Self.across] {
                let facing = dials.filter { (SIMD2($0.x, $0.y) - Self.tower).dot(side) > 3 }
                XCTAssertGreaterThan(facing.count, 12, "\(full): no dial on the side of \(side)")
            }
        }
    }

    /// On the paving's surveyed height, though the harbour is 60 m away:
    /// all its foot in the ground, the pool's water and walk 13 to 25 cm
    /// over it from end to end, near and far.
    func testItStandsOnTheGround() throws {
        let (builder, frame) = try Self.scene()
        XCTAssertEqual(builder.surveyedCorners(of: Map3DHKTSTClockTower.ground, frame: frame).count, Map3DHKTSTClockTower.ground.corners.count,
                       "the grid is laid out otherwise")
        let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            let ground = vertices.map { builder.steadyGround(x: $0.x, z: -$0.y) }
            let low = try XCTUnwrap(ground.min()), high = try XCTUnwrap(ground.max())
            let feet = vertices.filter { $0.z < 0.011 }.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }
            func over(_ colour: UInt32) -> [Float] {
                vertices.filter { $0.color == colour && $0.nz > 0.9 && $0.z < Self.paving + 1 }
                    .map { $0.z + foot - builder.steadyGround(x: $0.x, z: -$0.y) }
            }
            let water = over(Map3DPalette.water), walk = over(Map3DPalette.platform)
            let least = try XCTUnwrap(feet.min()), leastWater = try XCTUnwrap(water.min()), leastWalk = try XCTUnwrap(walk.min())
            print("DECISION-2220 \(full ? "near" : "far"): the ground \(low) to \(high) m, \(builder.steadyGround(x: 0, z: 0)) m at its middle; its foot at least \(least) m in it; its water \(leastWater) to \(water.max() ?? 0) m, its walk \(leastWalk) to \(walk.max() ?? 0) m over it")
            XCTAssertGreaterThan(least, 2.4, "\(full): in the air")
            XCTAssertEqual(low, 4.32, accuracy: 0.01)
            XCTAssertLessThan(high, 4.5)
            for (what, over) in [("water", water), ("walk", walk)] {
                XCTAssertGreaterThan(over.min() ?? 0, 0.13, "\(full): the ground over its \(what)")
                XCTAssertLessThan(over.max() ?? 1, 0.25, "\(full): its \(what) in the air")
            }
        }
    }

    /// No street runs through it; of the real buildings round it only its
    /// own outline is not drawn again. The nearest, at the end of the raised
    /// walk along the harbour, is.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground()
        var (builder, frame) = try Self.scene()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets: [(kind: String, clear: Float)] = []
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            var clear = Float.infinity
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                clear = min(clear, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
            if clear < 30 { streets.append(("\(road.kind)", clear)) }
        }
        print("DECISION-2220 streets within 30 m: \(streets)")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
        // The same with only the other landmarks' ground taken.
        let plan = LandmarkPlan(Self.landmark.model(full: false).placed(origin: .zero, ground: 0, rotation: 0))
        var others = builder
        others.state.landmarks.landmarkPlans.removeAll { $0 == plan }
        XCTAssertEqual(others.state.landmarks.landmarkPlans.count, builder.state.landmarks.landmarkPlans.count - 1)
        var gone: [SIMD2<Float>] = [], own: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, clear: Float)] = []
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 80 }) else { continue }
            func isDrawn(_ builder: Map3DScene.Builder) -> Bool {
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                return Self.triangles(alone) > placed
            }
            guard isDrawn(builder) else {
                gone.append(SIMD2(middle.x, -middle.z))
                if isDrawn(others) { own.append(SIMD2(middle.x, -middle.z)) }
                continue
            }
            var clear = Float.infinity
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                clear = min(clear, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
            stays.append((SIMD2(middle.x, -middle.z), clear))
        }
        print("DECISION-2220 not drawn \(gone), \(own) of them for it; drawn within 80 m \(stays)")
        XCTAssertGreaterThan(streets.map(\.clear).min() ?? .infinity, 10, "on a street")
        // The others not drawn are not drawn without it either.
        XCTAssertEqual(own.count, 1, "a neighbour taken")
        XCTAssertLessThan(hypot((own.first ?? .zero).x - Self.tower.x, (own.first ?? .zero).y - Self.tower.y), 1, "its own outline drawn in it")
        XCTAssertEqual(stays.filter { hypot($0.middle.x + 24.8, $0.middle.y + 0.1) < 2 }.count, 1, "the house at the walk's end not drawn")
        XCTAssertGreaterThan(stays.map(\.clear).min() ?? 0, 7, "a neighbour in it")
    }

    /// In a scene as the game builds it, of the 200 m round it, no tree or
    /// lamp of the map's stands in the pool or the tower; those round them
    /// stay.
    func testNoTreeOrLampOfTheMapsStandsInIt() throws {
        let ground = try HongKongMapTests.ground(), (builder, _) = try Self.scene()
        let half = 100 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                               cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                               water: ground.water)
        let props = scene.chunks.flatMap(\.props).map { SIMD2($0.transform[12], -$0.transform[14]) - Self.tower }
        // The tower 8.4 m square and the pool in its walk, on one axis.
        let standing = props.filter { abs($0.dot(Self.across)) < 4 && ($0.dot(Self.along) > -4.2) && $0.dot(Self.along) < 37.2 }
        print("DECISION-2220 props \(props.count) within 100 m, in it \(standing)")
        XCTAssertTrue(standing.isEmpty)
        XCTAssertFalse(props.isEmpty, "nothing round it")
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
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}

private extension SIMD2<Float> {
    func dot(_ other: SIMD2<Float>) -> Float { (self * other).sum() }
}
