import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2118: Kumamoto Castle's two keeps, the Uto turret with its wing
/// and the long wall, the studio's models in the place of decision 1018's:
/// each as it was passed, over the very ground it was surveyed on; every step
/// of the keep's entrance over the ground, the turret's doors and the long
/// wall's plaster nowhere in it, no stone base off it; the real buildings
/// round them drawn, their own outlines not; and all three standing after
/// the city's trams are bought.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DKumamotoCastleTests: XCTestCase {
    /// One of the three: the studio's origin, how far its base goes under the
    /// studio's 0, that 0 over the sea, and its box from the origin.
    private struct Part {
        let landmark: Map3DLandmarkRegistration
        let origin: (latitude: Double, longitude: Double)
        let base: Float, sea: Float
        let triangles: (near: Int, far: Int)
        let east: ClosedRange<Float>, north: ClosedRange<Float>, top: Float
    }

    private static let keep = Part(landmark: Map3DKumamotoCastleKeep.registration, origin: (32.8061710, 130.7058344), base: 11, sea: 51.79,
                                   triangles: (4_970, 2_206), east: -17.19...20.05, north: -32.90...31.66, top: 34.20)
    private static let uto = Part(landmark: Map3DKumamotoCastleUto.registration, origin: (32.8064256, 130.7047811), base: 9, sea: 43.91,
                                  triangles: (2_198, 978), east: -10.02...13.87, north: -32.32...20.17, top: 23.36)
    private static let wall = Part(landmark: Map3DKumamotoNagabei.registration, origin: (32.8035708, 130.7062753), base: 8, sea: 12.07,
                                   triangles: (1_296, 486), east: -109.98...110.08, north: -45.13...44.86, top: 5.40)
    private static let parts = [keep, uto, wall]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, near and far, though the keeps and the turret
    /// are registered at the middles of their footprints.
    func testTheyStandAsSurveyed() throws {
        for part in Self.parts {
            let shift = try Self.shift(part), id = part.landmark.id
            XCTAssertEqual(part.landmark.map, "fukuoka")
            for (full, triangles) in [(true, part.triangles.near), (false, part.triangles.far)] {
                let model = part.landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                func expect(_ values: [Float], _ range: ClosedRange<Float>, _ name: String) throws {
                    XCTAssertEqual(try XCTUnwrap(values.min()), range.lowerBound, accuracy: 0.02, "\(id) \(name) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), range.upperBound, accuracy: 0.02, "\(id) \(name) \(full)")
                }
                try expect(model.vertices.map { $0.x + shift.east }, part.east, "east")
                try expect(model.vertices.map { $0.y + shift.north }, part.north, "north")
                try expect(model.vertices.map { $0.z - part.base }, -part.base...part.top, "up")
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "\(id): it has no glass")
            }
        }
    }

    /// The ten steps of the keep's entrance, counted on the photographs, are
    /// all there near and far, and no ground the map lays (its park's grass
    /// lies over the land) covers one; the lowest comes down to it.
    func testEveryStepOfTheEntranceIsOverTheGround() throws {
        let shift = try Self.shift(Self.keep), builder = try Self.scene(Self.keep, start: 0), foot = Self.foot(Self.keep, builder)
        for full in [true, false] {
            let model = Self.keep.landmark.model(full: full)
            let treads = Self.level(model).filter { t in
                t.colour == Map3DPalette.portal && t.corners.allSatisfy { (14.8...20.1).contains($0.x + shift.east) && (-25...(-21.8)).contains($0.y + shift.north) }
            }
            let heights = Set(treads.map { Int((($0.corners[0].z - Self.keep.base) * 100).rounded()) }).sorted()
            XCTAssertEqual(heights.count, 10, "\(full)")
            XCTAssertEqual(heights.first, -224)
            XCTAssertEqual(heights.last, -8)
            XCTAssertTrue(zip(heights, heights.dropFirst()).allSatisfy { $1 - $0 == 24 }, "\(heights)")
            let clear = treads.flatMap(\.corners).map { foot + $0.z - Self.laid(builder, $0.x, $0.y) }
            print("DECISION-2118 the steps \(full ? "near" : "far"): \(clear.min() ?? 0) to \(clear.max() ?? 0) m over the ground")
            XCTAssertGreaterThan(try XCTUnwrap(clear.min()), 0, "a step in the ground")
            XCTAssertLessThan(try XCTUnwrap(clear.min()), 0.24, "the lowest step more than a step up")
        }
    }

    /// The turret's doors onto the court (their sills 1.80 and 2.32 m over the
    /// studio's 0) are over the ground, and so are the keeps' gate's floor
    /// (-1.62 m) and the long wall's plaster (2.90 m), wherever along it.
    func testNoDoorAndNoPlasterIsInTheGround() throws {
        let utoShift = try Self.shift(Self.uto), utoGround = try Self.scene(Self.uto, start: 0), utoFoot = Self.foot(Self.uto, utoGround)
        for (x, y, sill) in [(Float(-1.7), Float(-6), Float(1.80)), (-1.7, -18, 1.80), (11.3, 5.05, 2.32)] {
            let clear = utoFoot + Self.uto.base + sill - Self.laid(utoGround, x - utoShift.east, y - utoShift.north)
            print("DECISION-2118 a door's sill \(clear) m over the ground")
            XCTAssertGreaterThan(clear, 1)
            XCTAssertLessThan(clear, 5)
        }
        let keepShift = try Self.shift(Self.keep), keepGround = try Self.scene(Self.keep, start: 0), keepFoot = Self.foot(Self.keep, keepGround)
        for y in [Float(4.6), 8.7, 12.8] {
            let clear = keepFoot + Self.keep.base - 1.62 - Self.laid(keepGround, 12.4 - keepShift.east, y - keepShift.north)
            print("DECISION-2118 the gate's floor \(clear) m over the ground")
            XCTAssertGreaterThan(clear, 1)
            XCTAssertLessThan(clear, 4)
        }
        let wallGround = try Self.scene(Self.wall, start: 0), wallFoot = Self.foot(Self.wall, wallGround)
        var least = Float.infinity, most = -Float.infinity
        for metre in stride(from: Float(-117), through: 117, by: 0.5) {
            for across in [Float(-2.6), 0, 2.3] {
                let at = Self.along(metre, across)
                let clear = wallFoot + Self.wall.base + 2.90 - Self.laid(wallGround, at.x, at.y)
                least = min(least, clear)
                most = max(most, clear)
            }
        }
        print("DECISION-2118 the long wall's stone shows \(least) to \(most) m")
        XCTAssertGreaterThan(least, 0, "the plaster in the ground")
        XCTAssertLessThan(most, 8)
    }

    /// Wherever the game began the ground is one, no part of a stone base is
    /// off it, and the turret stands as far under the keeps as it does there.
    func testNoStoneBaseIsOffTheGround() throws {
        var levels: [String: Float] = [:]
        for part in Self.parts {
            let starts = try Map3DPlacementAuditLandmarksTests.overseas["fukuoka"].map { try $0.get().layout.starts.count } ?? 0
            XCTAssertGreaterThan(starts, 1)
            var first: [Float]?
            for start in 0..<starts {
                let builder = try Self.scene(part, start: start)
                let round = stride(from: Float(-120), through: 120, by: 15).flatMap { x in stride(from: Float(-120), through: 120, by: 15).map { builder.steadyGround(x: x, z: $0) } }
                XCTAssertEqual(first ?? round, round, "one ground whichever the beginning")
                first = round
                guard start == 0 else { continue }
                let foot = Self.foot(part, builder)
                levels[part.landmark.id] = foot + part.base
                for full in [true, false] {
                    let low = part.landmark.model(full: full).vertices.filter { $0.z < 0.01 }
                    XCTAssertGreaterThan(low.count, 3)
                    let deep = low.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }
                    print("DECISION-2118 \(part.landmark.id) \(full): its base \(deep.min() ?? 0) to \(deep.max() ?? 0) m in the ground")
                    XCTAssertGreaterThan(try XCTUnwrap(deep.min()), 1, "\(part.landmark.id) off the ground")
                }
            }
        }
        let keeps = try XCTUnwrap(levels[Self.keep.landmark.id]), turret = try XCTUnwrap(levels[Self.uto.landmark.id])
        XCTAssertEqual(keeps - turret, Self.keep.sea - Self.uto.sea, accuracy: 0.05)
    }

    /// Their own outlines (ways 331477851 and 331477852) are not drawn again,
    /// every other building within 200 m is, the harness turret 2 m from the
    /// long wall's end with them, none of them stands in a model, and no
    /// street of the map runs through one.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        for (part, own) in [(Self.keep, 2), (Self.uto, 2), (Self.wall, 0)] {
            let id = part.landmark.id
            var builder = try Self.scene(part, start: 0)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let points = Array(Set([true, false].flatMap { part.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) }))
            func nearest(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
                points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity
            }

            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, street = Float.infinity
            for road in map.roads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2) + Map3DScene.Builder.sidewalk(of: road.kind)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 250 else { continue }
                    streets += 1
                    street = min(street, nearest(from, to) - half)
                }
            }
            XCTAssertGreaterThan(streets, 5, "Kumamoto's own base map")
            XCTAssertGreaterThan(street, 5, "\(id): a street by it")

            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).isSuperset(of: Self.parts.map(\.landmark.id)))
            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
            for building in try FukuokaBuildingsTests.allBuildings(latitude: part.landmark.latitude, longitude: part.landmark.longitude, reach: 200) {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 200 else { continue }
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    // The city hall is a landmark of its own.
                    if !Self.isCityHall(middle, builder, frame) { gone.append(SIMD2(middle.x, -middle.z)) }
                    continue
                }
                stays += 1
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) { neighbour = min(neighbour, nearest(a, b)) }
            }
            print("DECISION-2118 \(id): the nearest street's edge \(street) m, of \(streets); not drawn \(gone); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
            XCTAssertEqual(gone.count, own, id)
            XCTAssertGreaterThan(stays, 20, id)
            XCTAssertGreaterThan(neighbour, 1, "\(id): a building in it")
        }
    }

    /// The city's trams run some 40 m south of the long wall: bought, their
    /// track is clear of it (of the wall itself, not of the box round it),
    /// and all three stay.
    @MainActor
    func testTheyStandBesideTheTrams() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2)
        _ = try SharedStationLayoutTests.buy([KumamotoTramTests.a], on: session)
        let world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.wall.landmark, world: world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.isSuperset(of: Self.parts.map(\.landmark.id)), "\(built)")
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: Self.wall.landmark.latitude, longitude: Self.wall.landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let line = stride(from: Float(-117), through: 117, by: 1).map { Self.along($0, 0) }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            line.map { Map3DScene.Builder.distance(Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min() ?? .infinity
        print("DECISION-2118 the trams bought: the nearest track \(track) m from the long wall")
        XCTAssertGreaterThan(track, 20, "the tram's track by the wall")
        XCTAssertLessThan(track, 100, "the line that passes it")
    }

    // MARK: -

    /// `metre` along the long wall from its middle (toward 68.6°) and
    /// `across` it (toward the castle), metres east and north.
    private static func along(_ metre: Float, _ across: Float) -> (x: Float, y: Float) {
        (metre * 0.9312 - across * 0.3645, metre * 0.3645 + across * 0.9312)
    }

    private static func isCityHall(_ middle: Map3DPoint, _ builder: Map3DScene.Builder, _ frame: RealWorldFrame) -> Bool {
        let hall = Map3DKumamotoCityHall.registration, at = frame.worldPosition(latitude: hall.latitude, longitude: hall.longitude)
        let there = builder.point(x: at.x, y: at.y, height: 0)
        return hypot(middle.x - there.x, middle.z - there.z) < 90
    }

    /// The triangles of `model` that lie level, each with its colour.
    private static func level(_ model: LandmarkMesh) -> [(colour: UInt32, corners: [Map3DVertex])] {
        stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            return t[0].nz > 0.999 ? (t[0].color, t) : nil
        }
    }

    /// The top of the park's grass `x` east and `y` north of the landmark.
    private static func laid(_ builder: Map3DScene.Builder, _ x: Float, _ y: Float) -> Float {
        builder.steadyGround(x: x, z: -y) + Map3DScene.Builder.lift(of: .park)
    }

    /// The model's foot over the map's datum.
    private static func foot(_ part: Part, _ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - part.landmark.sink }

    /// The scene round it, its middle at the scene's.
    private static func scene(_ part: Part, start: Int) throws -> Map3DScene.Builder {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let at = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: part.landmark.latitude, longitude: part.landmark.longitude)
        let half = 500 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: world.railwaySnapshot())
        return builder
    }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift(_ part: Part) throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: part.origin.latitude, longitude: part.origin.longitude)
        let to = frame.worldPosition(latitude: part.landmark.latitude, longitude: part.landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
