import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2019: the Umekoji roundhouse of the Kyoto Railway Museum, the
/// studio's model of the 20-track shed round its turntable: over the very
/// ground it was surveyed on; its yard and the turntable's pit open to the
/// sky and no wall of it in the air; the streets and the real buildings
/// round it left as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DUmekojiRoundhouseTests: XCTestCase {
    private static let landmark = Map3DUmekojiRoundhouse.registration
    /// The studio's origin, the middle of the turntable, from which it
    /// measured everything, and its datum there over the model's foot.
    private static let origin = (latitude: 34.9866058, longitude: 135.7429710)
    private static let datum: Float = 2.8

    /// Every triangle kept (and the near model's lightning rod, 14 of them,
    /// in the far one), and each model within two centimetres of where the
    /// studio measured it: its box, the pit's floor round its middle. It is registered at the middle of
    /// its footprint, 17 m from the turntable, and stands where it would at
    /// the turntable.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles, west, south, east, north) in [(true, 5_178, Float(-75.57), Float(-31.35), Float(55.20), Float(59.17)),
                                                            (false, 1_962, -75.38, -31.04, 55.11, 59.18)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), west, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), south, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), east, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), north, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 22.7, accuracy: 0.011, "the lightning rod's tip")
            let floor = corners.filter { hypot($0.x, $0.y) < 10 && abs($0.z - 0.06) < 0.011 }
            XCTAssertGreaterThan(floor.count, 16, "the pit's floor round the turntable's middle")
            XCTAssertTrue(model.vertices.contains { $0.layer == LandmarkMesh.curtain }, "its windows light at night")
        }
    }

    /// From each of Kansai's beginnings, whatever the map lays as ground
    /// (the land and roads on it too) is under the pit's floor and the yard,
    /// and the foot of every wall, near and far, is in the ground.
    func testTheYardAndThePitAreOpenWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let shift = try Self.shift()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            let round = stride(from: -64, through: 64, by: 16).flatMap { x in stride(from: -44, through: 44, by: 11).map { builder.steadyGround(x: Float(x), z: Float($0)) } }
            guard seen.insert(round).inserted else { continue }
            for full in [true, false] {
                let feet = Self.landmark.model(full: full).vertices.filter { $0.z < 0.01 }
                let over = feet.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }
                print("DECISION-2019 \(full ? "near" : "far"): \(feet.count) corners at the foot, \(over.min() ?? 0) to \(over.max() ?? 0) m in the ground")
                XCTAssertGreaterThan(try XCTUnwrap(over.min()), 2, "a wall's foot near the open air")
                // The yard's floor is 3.6 m over the foot, the shed's sills 4.5 m.
                XCTAssertLessThan(try XCTUnwrap(over.max()), 3.4, "the ground over the yard's edge or a wall's sill")
            }

            builder.target = .near
            builder.addGround(water: false)
            let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
            // The turntable's middle, from the middle of the footprint.
            let (east, north) = (-shift.east, -shift.north)
            for (name, radii, floor) in [("pit", Float(0)...9.9, Float(0.06)), ("yard", 11.3...30.3, 0.8)] {
                var most = -Float.infinity, spots = 0
                for x in stride(from: -radii.upperBound, through: radii.upperBound, by: 0.5) {
                    for y in stride(from: -radii.upperBound, through: radii.upperBound, by: 0.5) where radii.contains(hypot(x, y)) {
                        guard let top = laid.heights(east + x, -(north + y)).max() else { return XCTFail("no ground at \(x), \(y)") }
                        most = max(most, top - foot - Self.datum - floor)
                        spots += 1
                    }
                }
                print("DECISION-2019 the \(name): the ground \(-most) m under its floor at least, \(spots) spots")
                XCTAssertLessThan(most, -0.1, "the ground over the \(name)'s floor")
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The rectangle track is kept clear of holds the whole model, and the
    /// real San'in Main Line (way 290375275), which passes the box round it
    /// within 3 m, is well clear of the rectangle.
    func testATrackOnTheRealLineBesideItLeavesItStanding() throws {
        let body = try XCTUnwrap(Self.landmark.body)
        func out(_ x: Float, _ y: Float) -> Float {
            zip(body, body.dropFirst() + body.prefix(1)).map { a, b in
                ((x - a.x) * (b.y - a.y) - (y - a.y) * (b.x - a.x)) / hypot(b.x - a.x, b.y - a.y)
            }.max() ?? 0
        }
        for full in [true, false] {
            XCTAssertLessThan(try XCTUnwrap(Self.landmark.model(full: full).vertices.map { out($0.x, $0.y) }.max()), 0.05)
        }
        for (x, y) in [(Float(68.4), Float(48)), (83, 21)] {
            XCTAssertGreaterThan(out(x, y), 15, "the line at \(x), \(y)")
        }
    }

    /// The streets run past it and none through it; the shed's own outline is
    /// not drawn again and none of the museum's other buildings is taken.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
        var street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2019 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 0, "a street through it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], kept = 0, stays = 0, neighbour = Float.infinity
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
            if Self.landmark.keeps.contains(where: { hypot(middle.x - $0.east, -middle.z - $0.north) < 4 }) { kept += 1 }
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2019 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(stays, 60)
        XCTAssertGreaterThan(neighbour, 1, "a building in it")
        // The shed's own outline (way 45408134) goes, those it bends round
        // do not. Decision 2328: the museum's own hall and entrance
        // (relation 15752395) go too, for the landmark that stands there now.
        let museums = [SIMD2<Float>(-99.2, -91.3), SIMD2(-3.5, 67.8)]
        XCTAssertEqual(gone.filter { at in !museums.contains { hypot(at.x - $0.x, at.y - $0.y) < 1 } }.count, 1)
        XCTAssertEqual(gone.count, 3)
        XCTAssertEqual(kept, 2)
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

    /// Each triangle's corners.
    private static func corners(_ mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }

    /// Triangles seen from above, by the 8 m squares they reach.
    private struct Tops {
        private var cells: [SIMD2<Int32>: [[Map3DPoint]]] = [:]

        init(_ triangles: [[Map3DPoint]]) {
            for corners in triangles where corners.contains(where: { abs($0.x) < 130 && abs($0.z) < 130 }) {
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
