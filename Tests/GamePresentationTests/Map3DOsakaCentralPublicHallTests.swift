import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2047: the Osaka City Central Public Hall on Nakanoshima, the
/// studio's model: over the very ground it was surveyed on, its windows
/// glass, all eight of its front steps clear of the ground the map draws and
/// its walls down in it; its own outline alone taken from the map.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DOsakaCentralPublicHallTests: XCTestCase {
    private static let landmark = Map3DOsakaCentralPublicHall.registration
    /// The studio's origin, from which it measured everything, and its datum
    /// there (the ground at the foot of the front steps) over the model's
    /// foot.
    private static let origin = (latitude: 34.69356, longitude: 135.50400)
    private static let datum: Float = 1.60

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box and its two lightning rods. It is
    /// registered at the middle of its footprint, 4.4 m from the studio's
    /// origin, and stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_568), (false, 1_448)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -31.77, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 38.07, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -31.07, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 24.99, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -1.60, accuracy: 0.011)
            let rods = corners.filter { $0.z > 30.2 }
            XCTAssertEqual(try XCTUnwrap(rods.map(\.z).max()), 30.30, accuracy: 0.011)
            for rod in [SIMD2<Float>(-4.48, -2.15), SIMD2(3.52, -2.42)] {
                XCTAssertTrue(rods.contains { hypot($0.x - rod.x, $0.y - rod.y) < 0.02 }, "a lightning rod at \(rod)")
            }
        }
    }

    /// Its windows and the half-round stained glass over the entrance are
    /// glass, upright, lit after dark; nothing else is.
    func testOnlyItsWindowsAreGlass() {
        for (full, windows, stained) in [(true, 292, 15), (false, 114, 7)] {
            let vertices = Self.landmark.model(full: full).vertices
            let panes = vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 })
            XCTAssertEqual(panes.count { $0.color == Map3DPalette.tunnelLining }, windows * 3)
            XCTAssertEqual(panes.count { $0.color == Map3DPalette.paneSky }, stained * 3)
            XCTAssertEqual(panes.count, (windows + stained) * 3)
        }
    }

    /// From each of Kansai's beginnings, none of the front steps is under
    /// the ground as it is laid, near or far, the lowest no taller than a
    /// step down from it, and every wall's foot is down in the ground.
    func testItsStepsAreOverTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            var round: [Float] = []
            for x in stride(from: Float(-40), through: 40, by: 8) {
                for z in stride(from: Float(-40), through: 40, by: 8) { round.append(builder.steadyGround(x: x, z: z)) }
            }
            guard seen.insert(round).inserted else { continue }
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            builder.target = .near
            builder.addGround(water: false)
            let laid = builder.nearMeshes.values.flatMap(Self.triangles(beside:))
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                // The flat of each step, at the front: 15 cm a step.
                var steps: [Int: Set<SIMD2<Float>>] = [:]
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let t: [Map3DVertex] = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    guard t[0].nz > 0.99, t[0].color == Map3DPalette.concrete, t.allSatisfy({ $0.x > 24 }) else { continue }
                    let rise = (t[0].z - Self.datum) / 0.15
                    guard abs(rise - rise.rounded()) < 0.08, (1...8).contains(Int(rise.rounded())) else { continue }
                    steps[Int(rise.rounded()), default: []].formUnion(t.map { SIMD2($0.x, $0.y) })
                }
                XCTAssertEqual(steps.keys.sorted(), Array(1...8), "eight steps")
                var least = Float.infinity, most = -Float.infinity
                for (step, corners) in steps {
                    let west = try XCTUnwrap(corners.map(\.x).min()), east = try XCTUnwrap(corners.map(\.x).max())
                    let south = try XCTUnwrap(corners.map(\.y).min()), north = try XCTUnwrap(corners.map(\.y).max())
                    XCTAssertGreaterThan(north - south, 14, "step \(step) as wide as the front")
                    for along in stride(from: Float(0), through: 1, by: 0.1) {
                        for x in [max(west, east - 0.4) + 0.05, east - 0.05] {
                            let y = south + 0.05 + (north - south - 0.1) * along
                            let under: [Float] = laid.compactMap { Self.height($0, x, -y) }
                            let top = try XCTUnwrap(under.max(), "no ground at the steps")
                            let over = foot + Self.datum + 0.15 * Float(step) - top
                            least = min(least, over - 0.15 * Float(step - 1))
                            if step == 1 { most = max(most, over) }
                            XCTAssertGreaterThan(over, 0.05, "step \(step) under the ground at \(x), \(y)")
                        }
                    }
                }
                let feet = model.vertices.filter { $0.z < 0.02 }
                let buried = try XCTUnwrap(feet.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot - $0.z }.min())
                print("DECISION-2047 \(full ? "near" : "far"): the lowest step \(least) to \(most) m over the ground, the walls \(buried) m in it at least")
                XCTAssertLessThan(most, 0.5, "a tall step up from the street")
                XCTAssertGreaterThan(feet.count, 50)
                XCTAssertGreaterThan(buried, 0.5, "a wall in the air")
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The streets and the rivers run past it and none through it; its own
    /// outline (way 162382613) is not drawn again and none of Nakanoshima's
    /// other buildings is taken.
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
        print("DECISION-2047 the nearest street's edge \(street) m away")
        XCTAssertLessThan(street, 10, "Osaka's own streets")
        XCTAssertGreaterThan(street, 4, "a street through it")
        let banks = map.areas.filter { $0.cover == .water }.flatMap(\.rings).flatMap { zip($0, $0.dropFirst() + $0.prefix(1)) }
        let river = banks.map { a, b in points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z))) }.min() ?? 0 }.min()
        print("DECISION-2047 the nearest bank \(river ?? -1) m away")
        XCTAssertGreaterThan(try XCTUnwrap(river), 25, "the river under it")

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
        print("DECISION-2047 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 1)
        XCTAssertLessThan(try XCTUnwrap(gone.map { hypot($0.x, $0.y) }.max()), 6, "its own outline")
        XCTAssertGreaterThan(stays, 20)
        XCTAssertGreaterThan(neighbour, 10, "a building beside it")
    }

    /// Keihan's two lines bought, the Nakanoshima Line under the river
    /// beside it and the Main Line across the water, their track clears it
    /// and it still stands.
    @MainActor
    func testItStandsWithItsLinesBought() throws {
        let session = try KansaiRailwaysTests.kansai()
        _ = try SharedStationLayoutTests.buy(["keihan:KH", "keihan:KHN"], on: session)
        let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.landmark, world: session.world, heights: session.heights,
                                                                    railways: session.railways)
        XCTAssertTrue(built.contains(Self.landmark.id), "\(built.sorted())")
        let lines = builder.state.track.trackLines
        XCTAssertFalse(lines.isEmpty, "the lines' track laid round it")
        let points = Set(Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) })
        var nearest = Float.infinity
        for line in lines {
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                let from = Map3DPoint(a.x, 0, a.z), to = Map3DPoint(b.x, 0, b.z)
                nearest = min(nearest, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? .infinity)
            }
        }
        print("DECISION-2047 the nearest track \(nearest) m away")
        XCTAssertGreaterThan(nearest, 5, "a track under it")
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

    /// The triangles of a mesh that reach within 120 m of its middle.
    private static func triangles(beside mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).compactMap { at in
            let corners = (0..<3).map { offset -> Map3DPoint in
                let v = mesh.vertices[Int(mesh.indices[at + offset])]
                return Map3DPoint(v.x, v.y, v.z)
            }
            return corners.contains { abs($0.x) < 120 && abs($0.z) < 120 } ? corners : nil
        }
    }

    /// How high a triangle lies over a point of the ground, `nil` where it
    /// does not reach over it.
    private static func height(_ t: [Map3DPoint], _ x: Float, _ z: Float) -> Float? {
        let (a, b, c) = (t[0], t[1], t[2])
        let whole = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
        guard abs(whole) > 1e-6 else { return nil }
        let v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / whole
        let w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / whole
        guard v >= -1e-4, w >= -1e-4, v + w <= 1.0001 else { return nil }
        return a.y + v * (b.y - a.y) + w * (c.y - a.y)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
