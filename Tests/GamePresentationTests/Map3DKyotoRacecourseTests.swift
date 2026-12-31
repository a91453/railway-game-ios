import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2077: Kyoto's racecourse, the studio's model of its two
/// grandstands, its sunken parade ring and the footbridge to the round hall
/// by Yodo Station: as it was passed, where it was surveyed, the ring's
/// track, lawn and steps all in the open though they lie 3 m under the
/// ground the map draws, its own three outlines alone taken from the map,
/// and still there once the Keihan Main Line beside it is bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DKyotoRacecourseTests: XCTestCase {
    private static let landmark = Map3DKyotoRacecourse.registration
    /// The studio's origin, from which it measured everything, and how deep
    /// the model's bases go under its ground there.
    private static let origin = (latitude: 34.90667, longitude: 135.72500), base: Float = 5.5
    /// The registered middle from that origin, metres east and north.
    private static let shift = (east: Float(76.34), north: Float(99.03))

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual(Float((to.x - from.x) / metre), Self.shift.east, accuracy: 0.02)
        XCTAssertEqual(Float(-(to.y - from.y) / metre), Self.shift.north, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_756), (false, 1_564)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            func box(_ name: String, _ expected: [Float], where picked: (Map3DVertex) -> Bool) throws {
                let points = model.vertices.filter(picked).map { SIMD3($0.x + Self.shift.east, $0.y + Self.shift.north, $0.z - Self.base) }
                let found = try [points.map(\.x).min(), points.map(\.x).max(), points.map(\.y).min(), points.map(\.y).max(),
                                 points.map(\.z).min(), points.map(\.z).max()].map { try XCTUnwrap($0, name) }
                for (found, wanted) in zip(found, expected) { XCTAssertEqual(found, wanted, accuracy: full ? 0.06 : 0.4, "\(name) \(full)") }
            }
            try box("the whole", [-107.52, 260.21, -39.96, 238.03, -5.50, 35.80]) { _ in true }
            try box("the ring's track", [48.82, 138.45, 155.54, 223.22, -2.85, -2.85]) { $0.color == Map3DPalette.redBrick }
            try box("the older stand's roof", [-70.43, 45.30, -37.34, 63.05, 29.55, 34.00]) { $0.color == Map3DPalette.park }
            // Its glass alone, all upright, is lit at night.
            XCTAssertTrue(model.vertices.allSatisfy { ($0.layer == LandmarkMesh.plain) == ($0.color != Map3DPalette.slateRoofTile) })
        }
    }

    /// From each of Kansai's beginnings nothing the map lays as ground is
    /// over a tread, a floor or the parade ring's track and lawn, near and
    /// far, each foot is well down in the ground, and the ring's cut has its
    /// edge inside the model.
    func testNothingOfItIsUnderTheGround() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let terrace = try XCTUnwrap(Self.landmark.terraces.first)
        XCTAssertEqual(Self.landmark.terraces.count, 1)
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let round = stride(from: Float(-130), through: 130, by: 20).flatMap { y in
                stride(from: Float(-180), through: 180, by: 20).map { builder.steadyGround(x: $0, z: -y) }
            }
            guard seen.insert(round).inserted else { continue }
            XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            let laid = try Self.laid(builder, ground)
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                var floors: [[Map3DPoint]] = [], deepest = Float.infinity
                for v in model.vertices where v.z < 0.01 { deepest = min(deepest, builder.steadyGround(x: v.x, z: -v.y) - foot) }
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    if t[0].nz > 0.9, t.contains(where: { $0.z < Self.base + 3 }) { floors.append(t.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }) }
                }
                let tops = Tops(floors)
                var spots = 0, cut = 0, least = Float.infinity, ring = 0, bare = 0
                for x in stride(from: Float(-183.5), through: 183.5, by: 0.5) {
                    for y in stride(from: Float(-138.5), through: 138.5, by: 0.5) {
                        let inside = terrace.holds(x: x, y: y)
                        let floor = tops.heights(x, -y).max()
                        if inside { ring += 1; if floor == nil { bare += 1 } }
                        guard let floor else { continue }
                        spots += 1
                        guard let top = laid.heights(x, -y).max() else { cut += 1; XCTAssertTrue(inside, "a cut outside the ring at \(x), \(y)"); continue }
                        least = min(least, floor - top)
                    }
                }
                print("DECISION-2077 \(full ? "near" : "far"): \(spots) spots of low floors, \(cut) over the cut, else \(least) m over the ground at least; feet \(deepest) m in the ground at least; \(bare) of the ring's \(ring) spots bare")
                XCTAssertGreaterThan(least, 0.05, "the ground over a floor")
                XCTAssertGreaterThan(deepest, 3, "a foot in the air")
                XCTAssertGreaterThan(ring, 18_000)
                XCTAssertEqual(cut, ring - bare, "the whole ring is cut")
                XCTAssertLessThan(bare, full ? 1 : 60, "the cut beyond the model")
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// Of the buildings its own three outlines alone are not drawn again
    /// (ways 1279323717, 383394838 and 1575751239); the one beside its ring
    /// (way 1412956663) and every other are, none under it, and no road is.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0, street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                streets += 1
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2077 the nearest road's edge \(street) m away of \(streets)")
        XCTAssertGreaterThan(streets, 20, "Kyoto's own base map")
        XCTAssertGreaterThan(street, 0.4, "a road under it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [SIMD2<Float>] = [], inside = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 340 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays.append(SIMD2(middle.x, -middle.z))
            inside += points.filter { Self.inside($0.x, $0.y, ring) }.count
        }
        print("DECISION-2077 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays.count) drawn within 340 m")
        func holds(_ list: [SIMD2<Float>], _ x: Float, _ y: Float) -> Bool { list.contains { hypot($0.x - x, $0.y - y) < 3 } }
        XCTAssertEqual(gone.count, 3, "its own outlines alone")
        XCTAssertTrue(holds(gone, 75.5, 60.9), "the newer stand")
        XCTAssertTrue(holds(gone, -118.6, -40.5), "the older stand")
        XCTAssertTrue(holds(gone, 4.1, 96.8), "the parade ring")
        XCTAssertTrue(holds(stays, 58.6, 160.9), "the gate building beside the ring")
        XCTAssertGreaterThan(stays.count, 100)
        XCTAssertEqual(inside, 0, "a corner of it in a building beside it")
    }

    /// The Keihan Main Line bought runs through the corner of the box north
    /// and east round it, not through its ``Map3DLandmarkRegistration/body``:
    /// it stands on, its ring cut out as before.
    func testItStandsBesideTheKeihanMainLine() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine)
        _ = try SharedStationLayoutTests.buy(["keihan:KH"], on: session)
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        var builder = try Self.scene(ground, start: 0, world: world)
        XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true)
        XCTAssertFalse(builder.state.terraces.cuts.isEmpty)
        _ = builder.addTrack(snapshot)
        let points = Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }
        var nearest = Float.infinity, boxed = 0
        for line in builder.state.track.trackLines {
            for p in line.points where abs(p.x) < 400 && abs(p.z) < 400 {
                nearest = min(nearest, points.map { hypot($0.x - p.x, $0.y + p.z) }.min() ?? .infinity)
                if abs(p.x) < Self.landmark.size.x / 2 + 4, abs(p.z) < Self.landmark.size.y / 2 + 4 { boxed += 1 }
            }
        }
        print("DECISION-2077 the Keihan Main Line \(nearest) m away, \(boxed) of its points in the box round it")
        XCTAssertGreaterThan(boxed, 0, "the line no longer needs `body`")
        XCTAssertGreaterThan(nearest, 20)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(Self.landmark.id))
    }

    // MARK: -

    /// The ground as the map lays it round the two, its terrace cut, and the
    /// base map's land on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in map.areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 200 && abs($0.z) < 150 } })
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
    private static func scene(_ ground: OverseasGround, start: Int, world played: GameWorld? = nil) throws -> Map3DScene.Builder {
        var world = played ?? GameWorld.newOverseasGame(ground, start: start)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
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
