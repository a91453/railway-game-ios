import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decisions 938 and 2262: the Tian Tan Buddha with his stairs, Po Lin
/// Monastery and its stone arch on Ngong Ping, the studio's second models:
/// as they were passed, where they were surveyed; every step of the 268 over
/// the hillside, the hill cut away over the terraces and none of them in the
/// air; the streets clear of them, their own outlines not drawn again and
/// the houses beside them left as they were; and the track kept clear.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DTianTanBuddhaTests: XCTestCase {
    /// Each with its studio's zero over its model's foot and over the datum,
    /// and its near and far triangles.
    private static let units: [(landmark: Map3DLandmarkRegistration, zero: Float, level: Float, near: Int, far: Int)] = [
        (Map3DTianTanBuddha.registration, 2.60, 447.00, 9_488, 3_724),
        (Map3DPoLinMonastery.registration, 2.50, 442.20, 9_998, 4_284),
        (Map3DPoLinPaifang.registration, 2.60, 441.00, 2_798, 1_238),
    ]

    /// Every triangle kept, near and far in the same box, the Buddha's head
    /// over his lotus and the great hall's ridge the highest; the three as
    /// far apart as they were surveyed.
    func testTheyStandAsSurveyed() throws {
        for unit in Self.units {
            let landmark = unit.landmark, half = landmark.size
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.hongKong.packFolder)
            for (full, triangles) in [(true, unit.near), (false, unit.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), -half.x / 2), (XCTUnwrap(vertices.map(\.x).max()), half.x / 2),
                                            (XCTUnwrap(vertices.map(\.y).min()), -half.y / 2), (XCTUnwrap(vertices.map(\.y).max()), half.y / 2),
                                            (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), half.z)] {
                    XCTAssertEqual(found, wanted, accuracy: 0.02, "\(landmark.id) \(full)")
                }
                XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "\(landmark.id) has no glass")
            }
        }
        // The Buddha over the middle of his terraces (OSM way 45659816).
        for full in [true, false] {
            let head = try XCTUnwrap(Self.units[0].landmark.model(full: full).vertices.max { $0.z < $1.z })
            XCTAssertEqual(head.x, -35.3, accuracy: 2)
            XCTAssertEqual(head.y, -38.9, accuracy: 3)
        }
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try HongKongMapTests.ground()))), metre = Double(WorldCoordinate.unitsPerMetre)
        let places = Self.units.map { frame.worldPosition(latitude: $0.landmark.latitude, longitude: $0.landmark.longitude) }
        for (place, east, north) in [(places[1], 257.11, 127.56), (places[2], 100.67, 94.32)] {
            XCTAssertEqual((place.x - places[0].x) / metre, east, accuracy: 0.1)
            XCTAssertEqual((places[0].y - place.y) / metre, north, accuracy: 0.1)
        }
    }

    /// The Buddha faces north-east down his stairs, his raised right hand on
    /// his right, the south-east (decision 938).
    func testTheBuddhaFacesDownHisStairs() throws {
        for full in [true, false] {
            let vertices = Self.units[0].landmark.model(full: full).vertices
            // The stairs' foot, the lowest the model stands out of the ground.
            let foot = try XCTUnwrap(vertices.filter { $0.color == Map3DPalette.portal }.max { $0.x + $0.y < $1.x + $1.y })
            XCTAssertGreaterThan(foot.x, 40)
            XCTAssertGreaterThan(foot.y, 40)
            // From his axis: the skin furthest from it at shoulder height.
            let hand = try XCTUnwrap(vertices.filter { $0.color == Map3DPalette.arcade && $0.z > 53 && $0.z < 60 }
                .map { (x: $0.x + 35.3, y: $0.y + 38.9) }.max { hypot($0.x, $0.y) < hypot($1.x, $1.y) })
            XCTAssertGreaterThan(hand.x * 0.68 - hand.y * 0.73, 5, "\(hand)")
        }
    }

    /// Each one's zero at its surveyed level; nothing the map lays as ground
    /// over any terrace, step or paving, near or far; its foot in the ground
    /// everywhere, and no foundation showing round its edge.
    func testTheyStandOnNgongPingsGround() throws {
        for unit in Self.units {
            let landmark = unit.landmark, (planned, _) = try Self.scene(of: landmark)
            XCTAssertEqual(planned.state.terraces.stands[landmark.id], true)
            let foot = planned.steadyGround(x: 0, z: 0) - landmark.sink
            XCTAssertEqual(foot + unit.zero, unit.level, accuracy: 0.05, "\(landmark.id): the studio's zero")
            let laid = Self.laid(planned)
            for full in [true, false] {
                let body = Self.tops(landmark.model(full: full), foot: foot), half = landmark.size
                func covers(_ x: Float, _ y: Float) -> Bool { !body.heights(x, -y).isEmpty }
                var spots = 0, uncut = -Float.infinity, buried = -Float.infinity, over = -Float.infinity, hanging = -Float.infinity, shows = Float.infinity, bare = 0
                var worst = SIMD2<Float>()
                for x in stride(from: -half.x / 2 + 0.13, to: half.x / 2, by: 0.5) {
                    for y in stride(from: -half.y / 2 + 0.17, to: half.y / 2, by: 0.5) {
                        let heights = body.heights(x, -y)
                        guard let top = heights.max(), let bottom = heights.min() else { continue }
                        spots += 1
                        let own = planned.steadyGround(x: x, z: -y)
                        if let terrace = landmark.terraces.first(where: { $0.holds(x: x, y: y) }) {
                            let floor = foot + terrace.floor(x: x, y: y)
                            uncut = max(uncut, own - floor)
                            if let ground = laid.heights(x, -y).max() { buried = max(buried, ground - floor) }
                            if top < floor - 0.03 { bare += 1 }
                            hanging = max(hanging, bottom - own)
                        } else if !landmark.terraces.contains(where: { Self.near($0, x, y, 0.6) }) {
                            // A step or paving of its own, no wall round a cut.
                            if own - top > over { (over, worst) = (own - top, SIMD2(x, y)) }
                        }
                        let edge = [(-0.5, 0), (0.5, 0), (0, -0.5), (0, 0.5)].contains { !covers(x + Float($0.0), y + Float($0.1)) }
                        // An eave or a gate's beam has the ground under it.
                        if edge, bottom < foot + 0.1 { shows = min(shows, own - foot - unit.zero) }
                    }
                }
                print("DECISION-2262 \(landmark.id) \(full): its zero at \(foot + unit.zero) m; \(spots) spots; the ground \(uncut) m over its terraces before the cut, \(buried) m after, \(over) m over the rest at \(worst); its foot \(-hanging) m in the ground; at its edge \(shows) m over its zero; \(bare) bare")
                XCTAssertGreaterThan(spots, 2_500)
                XCTAssertLessThan(buried, -0.1, "\(landmark.id): the ground over its paving")
                XCTAssertLessThan(over, 0.1, "\(landmark.id): the ground over its steps at \(worst)")
                XCTAssertGreaterThan(-hanging, 2, "\(landmark.id): in the air")
                XCTAssertGreaterThan(shows, -0.02, "\(landmark.id): its foundation shows")
                XCTAssertEqual(bare, 0, "\(landmark.id): a terrace that is not the model's")
            }
            let walls = try XCTUnwrap(planned.state.terraces.walls[landmark.id])
            print("DECISION-2262 \(landmark.id): \(walls.triangleCount) triangles of walls, \(planned.state.terraces.cuts.pieces.count) cuts")
            XCTAssertLessThan(walls.triangleCount, 1_000)
        }
    }

    /// The measures behind the fixed corners and the cut: on the ground as
    /// the scene levels it the hillside is over the stairs, and before the
    /// cut it is metres over the great hall's terrace.
    func testTheGroundIsFixedForAReason() throws {
        let (fixed, _) = try Self.scene(of: Self.units[0].landmark), (levelled, _) = try Self.scene(of: Self.units[0].landmark, fixed: false)
        let landmark = Self.units[0].landmark, foot = Self.units[0].level - Self.units[0].zero
        let steps = landmark.model(full: true).vertices.filter { vertex in
            vertex.color == Map3DPalette.portal && vertex.z > 3 && !landmark.terraces.contains { Self.near($0, vertex.x, vertex.y, 0.6) }
        }
        func buried(_ builder: Map3DScene.Builder) -> Int {
            steps.count { builder.steadyGround(x: $0.x, z: -$0.y) > foot + $0.z }
        }
        print("DECISION-2262 the stairs' \(steps.count) corners: \(buried(levelled)) under the levelled ground, \(buried(fixed)) under the fixed")
        for corner in Map3DTianTanBuddha.ground.corners {
            print("DECISION-2262 corner \(corner.east) \(corner.north): \(levelled.steadyGround(x: corner.east, z: -corner.north)) levelled, \(fixed.steadyGround(x: corner.east, z: -corner.north)) fixed at \(corner.height)")
            XCTAssertEqual(fixed.steadyGround(x: corner.east, z: -corner.north), corner.height, accuracy: 0.1)
        }
        XCTAssertGreaterThan(buried(levelled), 0)
    }

    /// No road for cars runs through them; of the real buildings round them
    /// only their own outlines (and the sheds the monastery's southern wall
    /// runs through and the kiosk on the lane) are not drawn again; the small tower beside the stairs
    /// and the houses against the monastery's walls are, and none of them
    /// stands in the models.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground()
        for (unit, own) in zip(Self.units, [1, 16, 0]) {
            let landmark = unit.landmark
            var (builder, frame) = try Self.scene(of: landmark)
            let foot = builder.steadyGround(x: 0, z: 0) - landmark.sink, body = Self.tops(landmark.model(full: true), foot: foot)
            func inside(_ p: Map3DPoint) -> Bool { !body.heights(p.x, p.z).isEmpty }
            var streets: [String: Int] = [:]
            for road in try Self.map(ground, builder, frame).roads {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    let steps = max(1, Int(((to - from).length * 2).rounded(.up)))
                    for step in 0...steps where inside(from + (to - from) * (Float(step) / Float(steps))) { streets["\(road.kind)", default: 0] += 1 }
                }
            }
            print("DECISION-2262 \(landmark.id) streets through it, half metres: \(streets)")

            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).isSuperset(of: Self.units.map(\.landmark.id)))
            builder.target = .near
            let placed = Self.triangles(builder)
            let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
            var gone: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, inside: Int)] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let corners = building.rings.first, corners.count >= 3 else { continue }
                let ring = corners.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 85 else { continue }
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                let at = SIMD2(middle.x, -middle.z)
                guard Self.triangles(alone) > placed else { gone.append(at); continue }
                stays.append((at, ring.filter(inside).count))
            }
            print("DECISION-2262 \(landmark.id) not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" })")
            print("DECISION-2262 \(landmark.id) drawn \(stays.count): \(stays.map { "\($0.middle.x) \($0.middle.y): \($0.inside)" })")
            XCTAssertEqual(gone.count, own, "\(landmark.id): \(gone)")
            // The refectory's eave and the end of a strip of planting are over
            // a corner of the houses beside them.
            XCTAssertTrue(stays.allSatisfy { $0.inside <= (landmark.keeps.isEmpty ? 0 : 1) }, "\(landmark.id): a house in it")
            for keep in landmark.keeps {
                XCTAssertTrue(stays.contains { hypot($0.middle.x - keep.east, $0.middle.y - keep.north) < 1 }, "\(landmark.id): the house at \(keep) is not drawn")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// on them; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let ground = try HongKongMapTests.ground()
        for unit in Self.units {
            let (builder, _) = try Self.scene(of: unit.landmark), half = 110 * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                                   cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                                   water: ground.water)
            let body = Self.tops(unit.landmark.model(full: true), foot: 0)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { !body.heights($0.x, $0.z).isEmpty }
            print("DECISION-2262 \(unit.landmark.id) props \(props.count), in it \(standing)")
            XCTAssertTrue(standing.isEmpty, unit.landmark.id)
            XCTAssertFalse(props.isEmpty, "nothing round it")
        }
    }

    /// A line across the stairs, the courts or the altar leaves that one out
    /// and its ground whole; one past the box along the stairs does not, nor
    /// a tunnel.
    func testTheTrackKeepsClear() throws {
        func stands(_ index: Int, _ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Self.scene(of: Self.units[index].landmark)
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(Self.units[index].landmark.id)
        }
        XCTAssertFalse(try stands(0, SIMD2(-50, 40), SIMD2(60, -40)), "across the stairs")
        XCTAssertTrue(try stands(0, SIMD2(-50, 40), SIMD2(60, -40), .tunnel), "a tunnel under them")
        XCTAssertTrue(try stands(0, SIMD2(30, -62), SIMD2(61, -62)), "past them, inside the box round them")
        XCTAssertFalse(try stands(1, SIMD2(-80, 0), SIMD2(80, 0)), "through the courts")
        XCTAssertFalse(try stands(2, SIMD2(-40, 8), SIMD2(40, 8)), "through the altar")
    }

    // MARK: -

    /// The scene round `landmark`, its middle at the scene's, its ground as
    /// the map draws it (or, not `fixed`, as the scene levels it) and its
    /// terraces planned.
    private static func scene(of landmark: Map3DLandmarkRegistration, fixed: Bool = true) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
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
        if fixed {
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.planLandmarkTerraces(snapshot, frame: frame)
        }
        return (builder, frame)
    }

    private static func map(_ ground: OverseasGround, _ builder: Map3DScene.Builder, _ frame: RealWorldFrame) throws -> Map3DBaseMap {
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        return Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
    }

    /// The ground as the map lays it, its terraces cut.
    private static func laid(_ planned: Map3DScene.Builder) -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 120 && abs($0.z) < 120 } })
    }

    private static func tops(_ model: LandmarkMesh, foot: Float) -> Tops {
        Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
        })
    }

    /// Whether `x` east and `y` north is on `terrace` or within `margin` of it.
    private static func near(_ terrace: Map3DLandmarkTerrace, _ x: Float, _ y: Float, _ margin: Float) -> Bool {
        Map3DScene.Builder.comes(Map3DPoint(x, 0, -y), within: margin, of: terrace.ring.map { Map3DPoint($0.x, 0, -$0.y) })
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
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
}
