import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2099: the red big wheel on Kobe's waterfront, the studio's
/// model: its axle over the very point it was surveyed at, its colours in
/// the real order out from the axle; all its legs, its stairs and its base
/// in the ground of the quay, its boarding deck out of it wherever
/// the game began, and the harbour clear of it; no street through it and none
/// of its neighbours taken.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DKobeHarborFerrisWheelTests: XCTestCase {
    private static let landmark = Map3DKobeHarborFerrisWheel.registration
    /// The studio's datum, the quay under the axle, over the model's foot.
    private static let datum: Float = 3
    /// The axle over the datum.
    private static let axle: Float = 27
    /// Along the wheel's plane (east, north): bearing 340.35°, the studio's
    /// whole-number (−5, 14).
    private static let plane = SIMD2<Float>(-5, 14) / Float(221).squareRoot()

    /// Every triangle kept, each model within two centimetres of where the
    /// studio measured it; 50 m to the top of the wheel, whose axle is over
    /// the point it is registered at, and 53.8 m to the lightning rod's tip
    /// on the harbour side.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        XCTAssertEqual(Self.landmark.latitude, 34.6786482)
        XCTAssertEqual(Self.landmark.longitude, 135.1852483)
        for (full, triangles) in [(true, 2_390), (false, 1_050)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x, $0.y, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -12.25, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 12.25, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -22.74, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 22.74, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -3, accuracy: 0.011)
            // The rod, on the harbour side (east) of the wheel.
            let tip = try XCTUnwrap(corners.max { $0.z < $1.z })
            XCTAssertEqual(tip.z, 53.8, accuracy: 0.011)
            XCTAssertGreaterThan(tip.x, 1)
            // The top cabin, over the axle, is the wheel's top.
            let top = zip(model.vertices, corners).filter { $0.color == Map3DPalette.terracottaTile && $1.z > 48 }.map(\.1)
            XCTAssertEqual(try XCTUnwrap(top.map(\.z).max()), 50, accuracy: 0.011)
            let along = corners.filter { $0.z > 15 }.map { $0.x * Self.plane.x + $0.y * Self.plane.y }
            XCTAssertEqual(try XCTUnwrap(along.max()), -(try XCTUnwrap(along.min())), accuracy: 0.1)
            XCTAssertGreaterThan(try XCTUnwrap(along.max()), 23)
        }
    }

    /// Out from the axle its spokes are red, then green, yellow and gold,
    /// near and far, and its cabins (32 near, every other one far) have
    /// white roofs; the panes of the cabins and of the small house, near,
    /// are the only glass, all upright to within a centimetre's rounding.
    func testItsColoursAndItsWindows() throws {
        for (full, windows, cabins) in [(true, 136, 32), (false, 0, 16)] {
            let vertices = Self.landmark.model(full: full).vertices
            let panes = vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertEqual(panes.count, windows * 3)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.01 && $0.color == Map3DPalette.slateRoofTile })

            func reach(_ colour: UInt32) throws -> Float { try XCTUnwrap(vertices.filter { $0.color == colour }.map(Self.radius).max()) }
            let green = try reach(Map3DPalette.crown), yellow = try reach(Map3DPalette.playerRoof), gold = try reach(Map3DPalette.slatGold)
            XCTAssertEqual(green, 7.3, accuracy: 0.6)
            XCTAssertEqual(yellow, 12.5, accuracy: 0.6)
            XCTAssertGreaterThan(gold, 17.7)

            // The white out by the cabins (the deck's railing is further
            // out): a roof every so many degrees.
            let roofs = vertices.filter { $0.color == Map3DPalette.paved && (20..<24.5).contains(Self.radius($0)) }.map(Self.angle).sorted()
            var starts = 0
            for (at, angle) in roofs.enumerated() {
                let before = at == 0 ? (roofs.last ?? 0) - 360 : roofs[at - 1]
                if angle - before > 360 / Float(cabins) / 4 { starts += 1 }
            }
            print("DECISION-2099 \(full ? "near" : "far"): spokes green to \(green), yellow to \(yellow), gold to \(gold) m; \(starts) roofs")
            XCTAssertEqual(starts, cabins)
        }
    }

    /// From each of Kansai's beginnings, all it stands on, near and far, is
    /// in the ground of the quay, though that falls to the harbour's level
    /// under it, and its base, its stairs and its deck are out of it.
    func testItStandsOnTheQuayWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                let feet = model.vertices.filter { $0.z < 0.011 }
                XCTAssertGreaterThanOrEqual(feet.count, 40)
                let under = feet.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }
                let least = try XCTUnwrap(under.min()), most = try XCTUnwrap(under.max())
                /// The least any upward face of `colour` is over the ground.
                func clear(_ colour: UInt32) throws -> Float {
                    try XCTUnwrap(model.vertices.filter { $0.color == colour && $0.nz > 0.3 }
                        .map { $0.z + foot - builder.steadyGround(x: $0.x, z: -$0.y) }.min())
                }
                let base = try clear(Map3DPalette.concrete), deck = try clear(Map3DPalette.steel)
                print("DECISION-2099 beginning \(start) \(full ? "near" : "far"): its foot \(least) to \(most) m in the ground; "
                    + "its base \(base) m and its deck \(deck) m over it")
                XCTAssertGreaterThan(least, 2.5, "beginning \(start): a leg in the air")
                XCTAssertLessThan(most, 3.7, "beginning \(start): the quay over its foot")
                XCTAssertGreaterThan(base, 0.05, "beginning \(start): its base under the quay")
                XCTAssertGreaterThan(deck, 1.5, "beginning \(start): its deck in the ground")
                XCTAssertLessThan(deck, 2.1, "beginning \(start): its deck out of reach")
            }
        }
    }

    /// No street runs through it, and every building round it is drawn: the
    /// map has no outline of the wheel to leave out (way 230775845 is no
    /// building).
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
        print("DECISION-2099 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 0, "on a street")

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
        print("DECISION-2099 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 150 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 0, "a building of the waterfront taken")
        XCTAssertGreaterThan(stays, 0)
        XCTAssertGreaterThan(neighbour, 1, "a building against it")
    }

    // MARK: -

    /// How far a corner is from the axle in the wheel's plane, metres, and
    /// its angle round it, degrees.
    private static func radius(_ corner: Map3DVertex) -> Float {
        hypot(corner.x * plane.x + corner.y * plane.y, corner.z - datum - axle)
    }

    private static func angle(_ corner: Map3DVertex) -> Float {
        atan2(corner.x * plane.x + corner.y * plane.y, corner.z - datum - axle) * 180 / .pi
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
        return builder
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
