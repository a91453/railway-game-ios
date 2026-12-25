import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2086: the rainbow big wheel on the hill by Hirakata-koen, the
/// studio's model: its axle over the very point it was surveyed at and its
/// colours in the real order; all eight legs in the ground and the steps of
/// its boarding decks out of it wherever the game began; no street through
/// it and none of the park's buildings taken; standing over the Keihan Main
/// Line once that is bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHirakataParkFerrisWheelTests: XCTestCase {
    private static let landmark = Map3DHirakataParkFerrisWheel.registration
    /// The studio's datum, the square under the axle, over the model's foot.
    private static let datum: Float = 3.2
    /// Along the wheel's plane (east, north): bearing 345.07°, the studio's
    /// whole-number (−4, 15).
    private static let plane = SIMD2<Float>(-4, 15) / Float(241).squareRoot()

    /// Every triangle kept, each model within two centimetres of where the
    /// studio measured it; 55 m to the top of the wheel, whose axle is over
    /// the point it is registered at.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        XCTAssertEqual(Self.landmark.latitude, 34.8061773)
        XCTAssertEqual(Self.landmark.longitude, 135.6401075)
        for (full, triangles) in [(true, 2_198), (false, 918)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x, $0.y, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -14.06, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 14.06, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -26.68, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 26.68, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -3.2, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 55, accuracy: 0.011)
            // The cabin at the top is over the axle, and the two at the
            // wheel's sides are as far out along its plane.
            let top = corners.filter { $0.z > 54.9 }
            let middle = top.reduce(SIMD3<Float>.zero, +) / Float(max(top.count, 1))
            XCTAssertEqual(middle.x, 0, accuracy: 0.3)
            XCTAssertEqual(middle.y, 0, accuracy: 0.3)
            let along = corners.filter { $0.z > 20 }.map { $0.x * Self.plane.x + $0.y * Self.plane.y }
            XCTAssertEqual(try XCTUnwrap(along.max()), -(try XCTUnwrap(along.min())), accuracy: 0.1)
            XCTAssertGreaterThan(try XCTUnwrap(along.max()), 26.5)
        }
    }

    /// Ten colours in the rainbow's order, twice round the wheel, near and
    /// far; the cabins' windows, near, are the only glass, all upright.
    func testItsRainbowAndItsWindows() {
        let rainbow = Array(Self.landmark.palette.prefix(10))
        for (full, windows) in [(true, 320), (false, 0)] {
            let vertices = Self.landmark.model(full: full).vertices
            let panes = vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertEqual(panes.count, windows * 3)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.001 && $0.color == Map3DPalette.slateRoofTile })

            // The colour out by the cabins, 36 degrees' step by step: each
            // is the next of the ten, and all ten come before one repeats.
            var seen: [Int] = []
            for step in 0..<40 {
                // Between the first cabin, straight up, and the second.
                let angle = (Float(step) * 9) * Float.pi / 180
                let at = SIMD2(sin(angle), cos(angle)) * 26.3
                let near = vertices.filter { rainbow.contains($0.color) }.min {
                    Self.distance($0, at) < Self.distance($1, at)
                }
                if let near, let index = rainbow.firstIndex(of: near.color), seen.last != index { seen.append(index) }
            }
            if seen.count > 1, seen.first == seen.last { seen.removeLast() }
            XCTAssertEqual(seen.count, 20, "\(full): \(seen)")
            let steps = zip(seen, seen.dropFirst() + seen.prefix(1)).map { ($1 - $0 + 10) % 10 }
            XCTAssertEqual(Set(steps).count, 1, "\(full): \(seen)")
            XCTAssertTrue([1, 9].contains(steps.first), "\(full): \(seen)")
        }
    }

    /// From each of Kansai's beginnings, all it stands on, near and far, is
    /// in the ground, the two north legs, where the hill falls away, as well
    /// as the rest; and wherever the hill lies over its square it is cut
    /// away, under every step of the decks and under the cabins as they pass.
    func testItStandsOnItsHillWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let square = Map3DHirakataParkFerrisWheel.square
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                let feet = model.vertices.filter { $0.z < 0.011 }
                XCTAssertGreaterThanOrEqual(feet.count, 40)
                var least = Float.infinity, most = -Float.infinity, north = Float.infinity
                for p in feet {
                    let over = builder.steadyGround(x: p.x, z: -p.y) - foot
                    least = min(least, over)
                    most = max(most, over)
                    if p.x * Self.plane.x + p.y * Self.plane.y > 10 { north = min(north, over) }
                    XCTAssertTrue(square.holds(x: p.x, y: p.y), "a foot off the square")
                }
                // Everything over the datum, where the ground is as it was:
                // over the ground; and on the square, over its paving.
                var hill = Float.infinity, paving = Float.infinity
                for p in model.vertices where p.z > Self.datum {
                    if square.holds(x: p.x, y: p.y) {
                        paving = min(paving, p.z - square.floor(x: p.x, y: p.y))
                    } else {
                        hill = min(hill, p.z + foot - builder.steadyGround(x: p.x, z: -p.y))
                    }
                }
                let treads = stride(from: 0, to: model.indices.count - 2, by: 3).flatMap { at in
                    (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                }.filter { $0.color == Map3DPalette.steel && $0.nz > 0.5 }
                let lowest = try XCTUnwrap(treads.map { $0.z - square.floor(x: $0.x, y: $0.y) }.min())
                print("DECISION-2086 beginning \(start) \(full ? "near" : "far"): its foot \(least) to \(most) m in the ground, the north legs \(north) m; "
                    + "its lowest tread \(lowest) m over the square, the rest \(paving) m; off it \(hill) m over the hill")
                XCTAssertGreaterThan(least, 0.7, "beginning \(start): a leg in the air")
                XCTAssertLessThan(most, 8.5, "beginning \(start): the wall behind the square")
                XCTAssertGreaterThan(lowest, 0, "beginning \(start): a tread in the ground")
                XCTAssertLessThan(lowest, 0.6, "beginning \(start): no step up to the deck")
                XCTAssertGreaterThan(hill, 1, "beginning \(start): a cabin in the hill")
            }
        }
    }

    /// No street runs through it, and every building of the park round it is
    /// drawn, the nearest 2.4 m from its deck: the map has no outline of the
    /// wheel to leave out (node 10122849249 alone).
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
        print("DECISION-2086 the nearest street's edge \(street) m away")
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
        print("DECISION-2086 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 150 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 0, "a building of the park taken")
        XCTAssertGreaterThan(stays, 0)
        XCTAssertGreaterThan(neighbour, 1, "a building against it")
    }

    /// The Keihan Main Line bought: it runs past the foot of the hill, far
    /// from the wheel, which stands.
    @MainActor
    func testItStandsOverTheKeihanMainLine() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["keihan:KH"], on: session)
        let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.landmark, world: session.world, heights: session.heights,
                                                                    railways: session.railways)
        XCTAssertTrue(built.contains(Self.landmark.id))
        let place = try XCTUnwrap(RealWorldFrame(world: session.world)).worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = Set(Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let track = builder.state.track.trackLines.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min()
        print("DECISION-2086 the nearest track \(track ?? -1) m away")
        XCTAssertGreaterThan(try XCTUnwrap(track), 200, "the line at the foot of the hill")
        XCTAssertLessThan(try XCTUnwrap(track), 350, "the line the wheel is seen from")
    }

    // MARK: -

    /// How far a corner is from `at` (along the wheel's plane, and up from
    /// its axle, metres).
    private static func distance(_ corner: Map3DVertex, _ at: SIMD2<Float>) -> Float {
        hypot(corner.x * plane.x + corner.y * plane.y - at.x, corner.z - datum - 28.5 - at.y)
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
