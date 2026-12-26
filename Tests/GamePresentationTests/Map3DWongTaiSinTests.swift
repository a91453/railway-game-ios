import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2243: Wong Tai Sin Temple, the studio's model of the whole
/// precinct and of the arch at its southern entrance: as they were passed,
/// where they were surveyed; the hillside cut away over the terraces, the
/// ponds at their own water and none of it in the air; the streets clear of
/// it, its own outlines not drawn again and the houses beside it left as
/// they were; and the track kept clear of its outline.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DWongTaiSinTests: XCTestCase {
    private static let temple = Map3DWongTaiSin.registration, gate = Map3DWongTaiSinGate.registration
    /// The studio's zero over each model's foot.
    private static let zero: (temple: Float, gate: Float) = (2.60, 2.40)

    /// Every triangle kept, near and far in the same box, the highest of the
    /// temple the ridge of its main hall, where its outline is (OSM way
    /// 264463013).
    func testTheyStandAsSurveyed() throws {
        for (landmark, near, far) in [(Self.temple, 9_464, 4_000), (Self.gate, 2_196, 928)] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.hongKong.packFolder)
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full), vertices = model.vertices, half = landmark.size
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), -half.x / 2), (XCTUnwrap(vertices.map(\.x).max()), half.x / 2),
                                            (XCTUnwrap(vertices.map(\.y).min()), -half.y / 2), (XCTUnwrap(vertices.map(\.y).max()), half.y / 2),
                                            (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), half.z)] {
                    XCTAssertEqual(found, wanted, accuracy: 0.02, "\(landmark.id) \(full)")
                }
                XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.layer == Map3DVertex.floodlit || $0.layer == Map3DVertex.glowing }, "\(landmark.id) has no glass")
            }
        }
        for full in [true, false] {
            let highest = try XCTUnwrap(Self.temple.model(full: full).vertices.max { $0.z < $1.z })
            XCTAssertEqual(highest.x, -30.9, accuracy: 2)
            XCTAssertEqual(highest.y, -3.9, accuracy: 1)
        }
        // The arch before the temple, 107.1 m south and 11.5 m west of it.
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try HongKongMapTests.ground())))
        let from = frame.worldPosition(latitude: Self.temple.latitude, longitude: Self.temple.longitude)
        let to = frame.worldPosition(latitude: Self.gate.latitude, longitude: Self.gate.longitude), metre = Double(WorldCoordinate.unitsPerMetre)
        XCTAssertEqual((to.x - from.x) / metre, -11.52, accuracy: 0.1)
        XCTAssertEqual((to.y - from.y) / metre, 107.08, accuracy: 0.1)
    }

    /// The temple's zero at 22.00 m over the datum; nothing the map lays as
    /// ground over any terrace, slope or pond, all of them the model's own,
    /// and its foot in the ground everywhere, near and far.
    func testTheTempleStandsOnItsHillside() throws {
        let landmark = Self.temple
        let (planned, _) = try Self.scene(of: landmark)
        XCTAssertEqual(planned.state.terraces.stands[landmark.id], true)
        let foot = planned.steadyGround(x: 0, z: 0) - landmark.sink
        XCTAssertEqual(foot + Self.zero.temple, 22, accuracy: 0.05, "the studio's zero")
        let laid = Self.laid(planned)
        let bodies = [true, false].map { Self.tops(landmark.model(full: $0), foot: foot) }
        var spots = 0, cut = 0, buried = -Float.infinity, uncut = -Float.infinity, hanging = -Float.infinity, bare = [0, 0]
        for terrace in landmark.terraces {
            let xs = terrace.ring.map(\.x), ys = terrace.ring.map(\.y)
            for x in stride(from: xs.min()! + 0.17, to: xs.max()!, by: 0.5) {
                for y in stride(from: ys.min()! + 0.17, to: ys.max()!, by: 0.5) where terrace.holds(x: x, y: y) {
                    spots += 1
                    let floor = foot + terrace.floor(x: x, y: y), own = planned.steadyGround(x: x, z: -y)
                    uncut = max(uncut, own - floor)
                    if let top = laid.heights(x, -y).max() { buried = max(buried, top - floor) } else { cut += 1 }
                    for (index, body) in bodies.enumerated() {
                        let heights = body.heights(x, -y)
                        if !heights.contains(where: { $0 > floor - 0.03 }) { bare[index] += 1 }
                        hanging = max(hanging, (heights.min() ?? -.infinity) - own)
                    }
                }
            }
        }
        let walls = try XCTUnwrap(planned.state.terraces.walls[landmark.id])
        print("DECISION-2243 the temple: its zero at \(foot + Self.zero.temple) m; \(spots) spots, \(cut) cut; the ground \(uncut) m over its paving before the cut, \(buried) m after; its foot \(-hanging) m in the ground at least; \(bare) bare; \(walls.triangleCount) triangles of walls, \(planned.state.terraces.cuts.pieces.count) cuts")
        XCTAssertGreaterThan(spots, 30_000)
        XCTAssertGreaterThan(uncut, 1, "the measure: the hillside is over it")
        XCTAssertLessThan(uncut, 1.6, "a pit")
        XCTAssertLessThan(buried, -0.4, "the ground, or the land laid 0.42 m over it, over its paving")
        XCTAssertGreaterThan(-hanging, 2.5, "in the air")
        XCTAssertTrue(bare.allSatisfy { Float($0) < Float(spots) * 0.02 }, "a terrace that is not the model's")
        XCTAssertLessThan(walls.triangleCount, 2_500)
        // Round its edge the ground is over the model's foot all the way.
        let outline = try XCTUnwrap(landmark.body)
        for (a, b) in zip(outline, outline.dropFirst() + outline.prefix(1)) {
            for step in 0..<10 {
                let t = Float(step) / 10, x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                XCTAssertGreaterThan(planned.steadyGround(x: x, z: -y) - foot, Self.zero.temple, "its foundation shows at \(x), \(y)")
            }
        }
    }

    /// The arch's zero on the lowest ground under it: its foundation is
    /// under it all, and its bases, a metre tall, stand clear of it.
    func testTheArchStandsOnTheGround() throws {
        let landmark = Self.gate
        let (builder, _) = try Self.scene(of: landmark)
        let foot = builder.steadyGround(x: 0, z: 0) - landmark.sink
        for full in [true, false] {
            let vertices = landmark.model(full: full).vertices
            let under = vertices.filter { $0.z < 0.011 }.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot - Self.zero.gate }
            let low = try XCTUnwrap(under.min()), high = try XCTUnwrap(under.max())
            print("DECISION-2243 the arch \(full): the ground \(low) to \(high) m over its zero")
            XCTAssertGreaterThan(low, -0.02, "its foundation shows")
            XCTAssertLessThan(high, 0.5, "its bases in the ground")
        }
    }

    /// The map's own ponds there are cut away with the ground and are no
    /// lakes to swim on: the model's water lies in their place.
    func testItsPondsStandInTheLakesPlace() throws {
        let ground = try HongKongMapTests.ground(), landmark = Self.temple
        let (builder, frame) = try Self.scene(of: landmark)
        let map = try Self.map(ground, builder, frame), sunk = map.sinkingLakes(in: builder.state.terraces.ponds)
        let ponds = landmark.terraces.filter { $0.surface == .water }
        XCTAssertEqual(ponds.count, 14)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        let near = map.areas.filter { area in area.isLake && (area.rings.first ?? []).contains { hypot($0.x, $0.z) < 90 } }
        print("DECISION-2243 lakes within 90 m: \(near.count), sunk \(changed.count)")
        XCTAssertEqual(changed.count, near.count, "a lake of the map's left at the ground's height")
        for index in changed {
            for p in try XCTUnwrap(sunk.areas[index].rings.first) {
                XCTAssertTrue(landmark.terraces.contains { terrace in Self.near(terrace, Float(p.x), -Float(p.z), 0.6) }, "the shore at \(p.x), \(-p.z)")
            }
        }
    }

    /// The streets run past them and none through them; of the real buildings
    /// round them only their own outlines are not drawn again, and no house
    /// that is stands in them.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground(), landmark = Self.temple
        var (builder, frame) = try Self.scene(of: landmark)
        let outline = try XCTUnwrap(landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        let arch = Map3DPoint(-11.52, 0, 107.08), archHalf = (x: Self.gate.size.x / 2, z: Self.gate.size.y / 2)
        func clear(of p: Map3DPoint) -> Float {
            let temple = Map3DScene.Builder.comes(p, within: 0, of: outline) ? 0
                : zip(outline, outline.dropFirst() + outline.prefix(1)).map { Map3DScene.Builder.distance(p, $0, $1) }.min() ?? 0
            return min(temple, hypot(max(abs(p.x - arch.x) - archHalf.x, 0), max(abs(p.z - arch.z) - archHalf.z, 0)))
        }
        func clear(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
            let steps = max(1, Int(((b - a).length * 2).rounded(.up)))
            return (0...steps).map { clear(of: a + (b - a) * (Float($0) / Float(steps))) }.min() ?? .infinity
        }
        var streets: [String: Float] = [:]
        for road in try Self.map(ground, builder, frame).roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            let least = zip(road.points, road.points.dropFirst()).map { a, b in
                clear(Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z)))
            }.min() ?? .infinity
            streets["\(road.kind)"] = min(streets["\(road.kind)"] ?? .infinity, least - half)
        }
        print("DECISION-2243 the nearest streets' edges: \(streets.filter { $0.value < 60 })")
        XCTAssertGreaterThan(try XCTUnwrap(streets.values.min()), 2, "a street through them")

        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.isSuperset(of: [landmark.id, Self.gate.id]))
        builder.target = .near
        let placed = Self.triangles(builder)
        let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
        var gone: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, clear: Float)] = []
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let corners = building.rings.first, corners.count >= 3 else { continue }
            let ring = corners.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 150 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let at = SIMD2(middle.x, -middle.z)
            guard Self.triangles(alone) > placed else { gone.append(at); continue }
            stays.append((at, zip(ring, ring.dropFirst() + ring.prefix(1)).map { clear($0, $1) }.min() ?? .infinity))
        }
        print("DECISION-2243 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" })")
        print("DECISION-2243 drawn \(stays.count), within 30 m of them \(stays.filter { $0.clear < 30 }.map { "\($0.middle.x) \($0.middle.y): \($0.clear)" })")
        XCTAssertEqual(gone.count, 12, "its own eleven outlines and the canopy beside it: \(gone)")
        // Their middles as the map pack's outlines have them.
        for (name, x, y) in [("Fung Ming Hall", Float(61.8), Float(15.0)), ("its wing", 65.5, 29.1), ("the clinic", 37.1, -36.2), ("the southern hall", -4.3, -74.1),
                             ("the arcade", -48.1, -60.0), ("a western house", -71.6, -34.0), ("a western house", -59.6, -35.4), ("the small house in the north", -54.1, 59.8)] {
            let nearest = try XCTUnwrap(stays.min { hypot($0.middle.x - x, $0.middle.y - y) < hypot($1.middle.x - x, $1.middle.y - y) })
            XCTAssertLessThan(hypot(nearest.middle.x - x, nearest.middle.y - y), 1, "\(name) is not drawn")
            XCTAssertGreaterThan(nearest.clear, 0, "\(name) stands in the temple")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// on its terraces or under its arch; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let ground = try HongKongMapTests.ground(), (builder, _) = try Self.scene(of: Self.temple)
        let half = 150 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                               cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                               water: ground.water)
        let outline = try XCTUnwrap(Self.temple.body).map { Map3DPoint($0.x, 0, -$0.y) }
        let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
        let standing = props.filter {
            Map3DScene.Builder.comes($0, within: 0, of: outline) || (abs($0.x + 11.52) < Self.gate.size.x / 2 && abs($0.z - 107.08) < Self.gate.size.y / 2)
        }
        print("DECISION-2243 props \(props.count) within 150 m, in them \(standing)")
        XCTAssertTrue(standing.isEmpty)
        XCTAssertFalse(props.isEmpty, "nothing round them")
    }

    /// The track keeps clear of the temple's outline as it bends: a line
    /// through its square or its garden leaves it out and its hillside
    /// whole; one past Fung Ming Hall, inside the box round it, does not,
    /// nor the Kwun Tong Line's tunnel.
    func testTheTrackKeepsClearOfItsOutline() throws {
        let (builder, frame) = try Self.scene(of: Self.temple)
        func stands(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) -> Bool {
            var crossed = builder
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(Self.temple.id)
        }
        XCTAssertFalse(stands(SIMD2(-90, -20), SIMD2(90, -20)), "through the square")
        XCTAssertFalse(stands(SIMD2(30, 90), SIMD2(30, 10)), "through the garden")
        XCTAssertTrue(stands(SIMD2(-90, -20), SIMD2(90, -20), .tunnel), "a tunnel under it")
        XCTAssertTrue(stands(SIMD2(60, -60), SIMD2(60, 30)), "past Fung Ming Hall, inside the box round it")
    }

    // MARK: -

    /// The scene round `landmark`, its middle at the scene's, its ground as
    /// the map draws it and its terraces planned.
    private static func scene(of landmark: Map3DLandmarkRegistration) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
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
        builder.planLandmarkTerraces(snapshot, frame: frame)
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
        }.filter { $0.contains { abs($0.x) < 160 && abs($0.z) < 160 } })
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
