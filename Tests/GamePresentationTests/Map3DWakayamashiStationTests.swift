import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2121: Nankai's Wakayamashi Station, the studio's model of the
/// station and the complex before it: as it was passed, where it was
/// surveyed, its feet in the ground and its floors and platforms out of it
/// wherever the game began, only its own outlines not drawn again, no
/// street through it, and with the Nankai Main Line bought still standing
/// there, a platform of the game's at each of the line's five tracks.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DWakayamashiStationTests: XCTestCase {
    private static let landmark = Map3DWakayamashiStation.registration
    /// The studio's origin, before the ticket hall, from which it measured
    /// everything, and the way the station's front and tracks run there.
    private static let origin = (latitude: 34.2363901, longitude: 135.1668646)
    private static let bearing = Float(52.125 * Double.pi / 180)
    /// The studio's 0 (the plaza) over the model's foot, and its platforms
    /// over that.
    private static let base: Float = 3, platform: Float = 0.75

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, though it is registered at the middle of its
    /// footprint; only its upright panes are glass.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark, shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.kansai.packFolder)
        XCTAssertEqual(Set(landmark.palette).count, 17, "the studio's seventeen materials keep apart")
        // The yellow lines along the platforms are the near model's only.
        for (full, triangles, colours) in [(true, 4_200, Set(landmark.palette)),
                                           (false, 1_800, Set(landmark.palette).subtracting([Map3DPalette.playerRoof]))] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), colours, name)
            let east = model.vertices.map { $0.x + shift.east }, north = model.vertices.map { $0.y + shift.north }
            let up = model.vertices.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -136.82), (east.max(), 83.13), (north.min(), -61.38), (north.max(), 95.04),
                                    (up.min(), -3), (up.max(), 49.60)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
        }
    }

    /// From each of Kansai's beginnings, and on flat ground, every foot of
    /// it is well in the ground; the entrance hall's floor is over the
    /// ground by less than a step or two, and the ground is under every
    /// platform to its end (it rises 1 m under their western ends).
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark, shift = try Self.shift()
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 60)
        let starts = try KansaiRailwaysTests.ground().layout.starts.indices
        for (start, flat) in starts.map({ ($0, false) }) + [(0, true)] {
            let m = try Map3DKansaiStationsTests.measure(landmark, in: try Map3DKansaiStationsTests.session(start: start, buying: [], flat: flat))
            XCTAssertTrue(m.built)
            XCTAssertNil(m.place.rails, "nothing bought")
            var builder = m.builder
            let place = m.place
            /// The drawn ground over the studio's 0, so far along the tracks
            /// and across them (to the tracks' side) from its origin.
            func ground(_ along: Float, _ across: Float) -> Float {
                let at = Self.east(along, across)
                return builder.drawnGround(x: place.centre.x + at.x - shift.east, z: place.centre.z - at.y + shift.north) - place.ground - Self.base
            }
            let least = try XCTUnwrap(feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min())
            let hall = stride(from: Float(-32), through: -4, by: 4).map { ground($0, -18.7) }
            let platforms = [(-120, 84, 36), (7, 84, 26), (-132, 84, 51.5)].flatMap { (from, to, across) in
                stride(from: Float(from), through: Float(to), by: 4).map { ground($0, Float(across)) }
            }
            print("DECISION-2121 start \(start)\(flat ? ", flat" : ""): feet at least \(least) m in the ground, the ground at its hall \(hall.min()!) to \(hall.max()!) m, at its platforms \(platforms.min()!) to \(platforms.max()!) m over its plaza")
            XCTAssertGreaterThan(least, 1.5, "in the air")
            XCTAssertLessThan(try XCTUnwrap(hall.max()), 0, "the hall's floor in the ground")
            XCTAssertGreaterThan(try XCTUnwrap(hall.min()), -0.5, "the hall's floor in the air")
            XCTAssertLessThan(try XCTUnwrap(platforms.max()), Self.platform - 0.05, "a platform under the ground")
        }
    }

    /// Of the map's buildings its own two outlines (the whole complex and
    /// the ticket hall; the pack holds no other part of it) are not drawn
    /// again. Every neighbour is, the office block at its western corner
    /// and the car park behind that with them, and no street on the ground
    /// runs through it.
    func testOnTheMap() throws {
        let landmark = Self.landmark, shift = try Self.shift()
        let m = try Map3DKansaiStationsTests.measure(landmark, in: try Map3DKansaiStationsTests.session(buying: []))
        var builder = m.builder
        let centre = m.place.centre, frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let edges = Self.edges(landmark.model(full: true), at: centre)
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [Float] = [], drawn: [(middle: SIMD2<Float>, area: Float)] = [], through = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let sides = Array(zip(ring, ring.dropFirst() + ring.prefix(1)))
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - centre.x) < 180, abs(middle.z - centre.z) < 150 else { continue }
            let area = abs(sides.reduce(Float(0)) { $0 + $1.0.x * $1.1.z - $1.1.x * $1.0.z }) / 2
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard triangles(alone) > placed else { gone.append(area); continue }
            drawn.append((SIMD2(middle.x - centre.x + shift.east, centre.z - middle.z + shift.north), area))
            // Each a metre smaller all round: the office block's corner meets
            // the model's edge by less than that.
            let within = ring.map { corner -> Map3DPoint in
                let out = corner - middle, reach = max(hypot(out.x, out.z), 0.01)
                return middle + out * (max(0, reach - 1) / reach)
            }
            if zip(within, within.dropFirst() + within.prefix(1)).contains(where: { Self.apart(edges, $0.0, $0.1) == 0 }) { through += 1 }
        }
        let ground = try KansaiRailwaysTests.ground()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                street = min(street, Self.apart(edges, Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z))) - half)
            }
        }
        print("DECISION-2121 not drawn \(gone) m², \(drawn.count) drawn, \(through) of them touching it, the nearest street's edge \(street) m")
        XCTAssertEqual(gone.count, 2)
        XCTAssertEqual(try XCTUnwrap(gone.max()), 5_758, accuracy: 60, "way 1423806564")
        XCTAssertEqual(try XCTUnwrap(gone.min()), 806, accuracy: 20, "way 475642325")
        XCTAssertGreaterThan(drawn.count, 80)
        for (name, at, area) in [("the office block, way 475642327", SIMD2<Float>(-70.8, -60.7), 973),
                                 ("the car park, way 474126130", SIMD2(-107.2, -76.9), 1_515)] as [(String, SIMD2<Float>, Float)] {
            XCTAssertTrue(drawn.contains { abs($0.middle.x - at.x) < 3 && abs($0.middle.y - at.y) < 3 && abs($0.area - area) < 30 }, name)
        }
        XCTAssertEqual(through, 0, "a neighbour in it")
        XCTAssertGreaterThan(street, 2, "a street in it")
    }

    /// With the Nankai Main Line bought, alone or after JR's Hanwa Line, on
    /// the real ground and on flat ground: it stands where it was, on the
    /// ground and not on the rails, under 5 % of it cut away for the
    /// trains and the game's platforms; the game's own station building is
    /// left out, and each of the five tracks has the game's platform to
    /// stop at. The model's platforms towards the hall, on the side of
    /// JR's line, which is not on sale, are whole but for the last metre
    /// and a half of an edge.
    func testItMakesWayForTheNankaiMainLine() throws {
        for (order, flat) in [(["nankai:NK"], false), (["nankai:NK"], true), (["jrwest:R", "nankai:NK"], false)] {
            let landmark = Self.landmark, shift = try Self.shift(), name = "\(order)\(flat ? ", flat" : "")"
            let session = try Map3DKansaiStationsTests.session(start: 5, buying: order, flat: flat), world = session.world
            let m = try Map3DKansaiStationsTests.measure(landmark, in: session), place = m.place
            Map3DKansaiStationsTests.report(landmark, name, m)
            XCTAssertTrue(m.built, name)
            XCTAssertNil(place.rails, name)
            XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "\(name): moved")
            XCTAssertLessThan(place.share, 0.05, name)
            XCTAssertLessThan(m.nearCut, 0.01, name)
            XCTAssertLessThan(m.farCut, 0.01, name)

            let stop = try XCTUnwrap(world.stations.first { $0.name == "和歌山市" }?.id, name)
            XCTAssertEqual(world.lines.filter { $0.stops.contains(stop) }.count, 1, "\(name): the Nankai Main Line only")
            XCTAssertTrue(m.builder.state.stations.underStationLandmarks.contains(stop), name)
            XCTAssertTrue(m.builder.state.stations.shellRoofed.contains(stop), name)
            XCTAssertTrue(m.builder.state.stations.houseFootprints.allSatisfy { footprint in
                !place.plan.covers(footprint.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(footprint.count)))
            }, "\(name): the game's station building in it")
            let platforms = world.railwaySnapshot().platforms.filter { $0.platform.station == stop }
            XCTAssertEqual(platforms.count, 5, name)
            XCTAssertEqual(m.builder.state.platforms.laidPlatforms.filter { $0.station == stop }.count, 5, name)
            // The tracks' middles, across from the studio's origin.
            let across = platforms.compactMap { platform -> Float? in
                guard let path = Map3DStreetLife.Path(platform.points.map { m.builder.point($0) }) else { return nil }
                let at = path.at(path.length / 2).point
                return Self.across(at.x - place.centre.x + shift.east, place.centre.z - at.z + shift.north)
            }.sorted()
            // The tops of the two, to 1.5 m from the second one's edge (40 m
            // from the origin): the first track's own platform takes the rest
            // of that edge.
            let corners = [(-100, 28), (80, 28), (80, 38.5), (-100, 38.5)].map { (along, across) -> Map3DPoint in
                let at = Self.east(Float(along), Float(across))
                return Map3DPoint(place.centre.x + at.x - shift.east, place.ground + Self.base + Self.platform, place.centre.z - at.y + shift.north)
            }
            var top = Array(landmark.model(full: true).placed(origin: place.centre, ground: place.ground, rotation: 0).vertices.prefix(4))
            for (index, corner) in corners.enumerated() { (top[index].x, top[index].y, top[index].z) = (corner.x, corner.y, corner.z) }
            let cut = place.room.intrusion(of: Map3DMesh(vertices: top, indices: [0, 1, 2, 0, 2, 3]))
            print("DECISION-2121 \(name): tracks \(across) m across, \(place.share * 100) % cut, \(cut) m² of its two inner platforms")
            for (found, wanted) in zip(across, [44.9, 50.9, 56.8, 62.9, 68.9] as [Float]) { XCTAssertEqual(found, wanted, accuracy: 0.5, name) }
            XCTAssertLessThan(cut, 1, "\(name): an inner platform cut")
        }
    }

    // MARK: -

    /// `along` the tracks and `across` them (to their side) as metres east
    /// and north of the studio's origin, and back.
    private static func east(_ along: Float, _ across: Float) -> SIMD2<Float> {
        SIMD2(along * sin(bearing) - across * cos(bearing), along * cos(bearing) + across * sin(bearing))
    }
    private static func across(_ east: Float, _ north: Float) -> Float { north * sin(bearing) - east * cos(bearing) }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try KansaiRailwaysTests.ground())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The model's edges on the ground, each once.
    private static func edges(_ model: LandmarkMesh, at centre: Map3DPoint) -> [(Map3DPoint, Map3DPoint)] {
        var seen = Set<[Int32]>(), edges: [(Map3DPoint, Map3DPoint)] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            for (a, b) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] {
                let ends = [[a.x, a.y], [b.x, b.y]].map { $0.map { Int32(($0 * 100).rounded()) } }.sorted { $0.lexicographicallyPrecedes($1) }
                guard ends[0] != ends[1], seen.insert(ends.flatMap { $0 }).inserted else { continue }
                edges.append((Map3DPoint(centre.x + a.x, 0, centre.z - a.y), Map3DPoint(centre.x + b.x, 0, centre.z - b.y)))
            }
        }
        return edges
    }

    /// How far `a` to `b` is from the nearest of `edges` on the ground, 0
    /// where it crosses one.
    private static func apart(_ edges: [(Map3DPoint, Map3DPoint)], _ a: Map3DPoint, _ b: Map3DPoint) -> Float {
        func side(_ p: Map3DPoint, _ q: Map3DPoint, _ r: Map3DPoint) -> Float { (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x) }
        var least = Float.infinity
        for (c, d) in edges {
            // Too far off to matter: 40 m between their boxes.
            guard max(min(a.x, b.x) - max(c.x, d.x), min(c.x, d.x) - max(a.x, b.x)) < 40,
                  max(min(a.z, b.z) - max(c.z, d.z), min(c.z, d.z) - max(a.z, b.z)) < 40 else { continue }
            if side(a, b, c) * side(a, b, d) < 0, side(c, d, a) * side(c, d, b) < 0 { return 0 }
            least = min(least, Map3DScene.Builder.distance(a, c, d), Map3DScene.Builder.distance(b, c, d),
                        Map3DScene.Builder.distance(c, a, b), Map3DScene.Builder.distance(d, a, b))
        }
        return least
    }
}
