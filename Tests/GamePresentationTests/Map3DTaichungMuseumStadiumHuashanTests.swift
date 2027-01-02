import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2296: the National Taiwan Museum of Fine Arts and the
/// Intercontinental Baseball Stadium in Taichung, and Huashan 1914 Creative
/// Park in Taipei, from the studio's models: each where it was surveyed,
/// its foundations in the drawn ground and its paving clear of it wherever
/// the game began; clear of the streets and the houses beside it, of the real
/// buildings only its own not drawn again, no tree or lamp of the map's in
/// it; its light after dark on its lines and windows.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DTaichungMuseumStadiumHuashanTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let museum = Sites.Site(landmark: Map3DNTMoFA.registration, origin: (24.141325, 120.663565), middle: .zero,
                                           triangles: (5_984, 2_600), floor: 0.34)
    private static let stadium = Sites.Site(landmark: Map3DIntercontinentalBaseball.registration, origin: (24.19971785, 120.6847864),
                                            middle: [-8.07, 1.87], triangles: (7_472, 3_272), floor: 2.45)
    private static let huashan = Sites.Site(landmark: Map3DHuashan1914.registration, origin: (25.04457612, 121.52878523), middle: [-0.93, -2.47],
                                            triangles: (9_286, 3_976), floor: 0.24)
    private static let sites = [museum, stadium, huashan]

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertNotNil(Map3DLandmarkRegistry.registration(id), id)
            let (builder, frame) = try Sites.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.05, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.05, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
        // The camphor works' and the winery's outline holds all of it.
        let body = try XCTUnwrap(Self.huashan.landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        for full in [true, false] {
            XCTAssertTrue(Self.huashan.landmark.model(full: full).vertices.allSatisfy { Map3DScene.Builder.comes(Map3DPoint($0.x, 0, -$0.y), within: 0.02, of: body) })
        }
    }

    /// After dark: the museum's pale stone, the stadium's white roof and
    /// red arches (not its light towers, whose pale side is their back), and
    /// every window; Huashan by its windows alone.
    func testTheirLights() {
        let lit: [(Sites.Site, floodlit: Set<UInt32>, glowing: Set<UInt32>, dark: Set<UInt32>)] = [
            (Self.museum, [Map3DPalette.limestoneWarm, Map3DPalette.terrazzo], [], [Map3DPalette.cityRoof, Map3DPalette.rail, Map3DPalette.slateRoofTile]),
            (Self.stadium, [Map3DPalette.ground, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick], [],
             [Map3DPalette.playerRoof, Map3DPalette.crown, Map3DPalette.redBrick, Map3DPalette.platform]),
            (Self.huashan, [], [], [Map3DPalette.patinaGreen, Map3DPalette.concrete, Map3DPalette.terracottaTile, Map3DPalette.limestoneWarm]),
        ]
        for (site, floodlit, glowing, dark) in lit {
            for full in [true, false] {
                let model = site.landmark.model(full: full), vertices = model.vertices, name = "\(site.landmark.id) \(full)"
                func colours(_ layer: Float) -> Set<UInt32> { Set(vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), floodlit, name)
                XCTAssertEqual(colours(Map3DVertex.glowing), glowing, name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), [Map3DPalette.paneSky], name)
                XCTAssertTrue(colours(LandmarkMesh.plain).isSuperset(of: dark), name)
                print("DECISION-2296 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)) of it")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on, the drawn
    /// ground lies over every footing, and under every floor once the
    /// museum's terraces are cut.
    func testTheyStandOnTheGround() throws {
        for site in Self.sites {
            let landmark = site.landmark, half = landmark.size
            let bodies = [true, false].map { Self.tops(landmark.model(full: $0), at: .zero) }
            var spots: [(x: Float, y: Float, top: Float, terrace: Float?)] = []
            for x in stride(from: -half.x / 2 + 0.3, to: half.x / 2, by: 2) {
                for y in stride(from: -half.y / 2 + 0.3, to: half.y / 2, by: 2) {
                    for body in bodies {
                        guard let top = body.heights(x, -y).max() else { continue }
                        spots.append((x, y, top, landmark.terraces.first { $0.holds(x: x, y: y) }?.floor(x: x, y: y)))
                    }
                }
            }
            XCTAssertGreaterThan(spots.count, 5_000)
            var middle: (Float, Float) = (.infinity, -.infinity), buried = Float.infinity, uncut = -Float.infinity, over = -Float.infinity
            var worst: (x: Float, y: Float) = (0, 0), covered = 0
            for step in 0..<64 {
                let (builder, _) = try Sites.scene(site, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle = (min(middle.0, own), max(middle.1, own))
                var here = 0
                for spot in spots {
                    let ground = builder.steadyGround(x: spot.x, z: -spot.y) - foot
                    buried = min(buried, ground)
                    uncut = max(uncut, ground - spot.top)
                    let left = (spot.terrace.map { min($0, ground) } ?? ground) - spot.top
                    if left > over { (over, worst) = (left, (spot.x, spot.y)) }
                    if left > 0.05 { here += 1 }
                }
                covered = max(covered, here)
            }
            print("DECISION-2296 \(landmark.id): over 64 beginnings the ground at its middle \(middle.0) to \(middle.1) m; its foot \(buried) m or more in the ground; the ground \(uncut) m over its paving before the cut, \(over) m after at \(worst), \(covered) of \(spots.count) spots covered at most")
            XCTAssertGreaterThan(buried, 0.3, "\(landmark.id): its footings show")
            XCTAssertLessThan(over, 0, "\(landmark.id): the ground over its paving")
        }
    }

    /// The museum's ground as the map lays it: nothing over the forecourt or
    /// the halls, no hole beside them.
    func testTheGroundOverTheMuseumIsCutAway() throws {
        let landmark = Self.museum.landmark
        for (east, north) in [(0.0, 0.0), (32, 0), (16, 48), (48, 16)] {
            var (builder, frame) = try Sites.scene(Self.museum, east: east, north: north)
            builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
            XCTAssertEqual(builder.state.terraces.stands[landmark.id], true)
            let walls = try XCTUnwrap(builder.state.terraces.walls[landmark.id])
            let foot = builder.steadyGround(x: 0, z: 0) - landmark.sink
            builder.target = .near
            builder.addGround(water: false)
            let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < 200 && abs($0.z) < 200 } })
            for full in [true, false] {
                let body = Self.tops(landmark.model(full: full), at: Map3DPoint(0, foot, 0))
                var spots = 0, over = -Float.infinity, bare = 0, holes = 0
                for x in stride(from: Float(-122.3), to: 122, by: 1) {
                    for y in stride(from: Float(-86.3), to: 86, by: 1) {
                        let top = laid.heights(x, -y).max(), terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                        if let highest = body.heights(x, -y).max() {
                            spots += 1
                            if let top { over = max(over, top - highest) }
                            if let terrace, highest < foot + terrace.floor(x: x, y: y) { bare += 1 }
                        } else if terrace != nil {
                            bare += 1
                        } else if top == nil {
                            holes += 1
                        }
                    }
                }
                print("DECISION-2296 the museum \(east) \(north) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over them; \(bare) bare, \(holes) holes; \(walls.triangleCount) triangles of walls")
                XCTAssertGreaterThan(spots, 20_000)
                XCTAssertLessThan(over, 0, "the ground over its paving")
                XCTAssertEqual(bare, 0, "cut where the model has no paving")
                XCTAssertEqual(holes, 0, "a hole beside it")
            }
        }
    }

    /// No street for cars runs through any of them; of the real buildings
    /// only its own are not drawn again (the museum's as the map has it, in
    /// ten pieces, one of them a shed half in its northern garden), and none
    /// of the others is in it.
    func testOnTheMap() throws {
        for (site, own) in [(Self.museum, 10), (Self.stadium, 4), (Self.huashan, 37)] {
            let id = site.landmark.id
            var (builder, frame) = try Sites.scene(site)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let body = Self.tops(site.landmark.model(full: true), at: .zero)
            func inside(_ p: Map3DPoint) -> Bool { !body.heights(p.x, p.z).isEmpty }
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, touching: [String: Float] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        for way in [side, side * -1] {
                            // How far in from the road's edge the model is over it.
                            guard let deep = (0...20).last(where: { inside(p + way * (1 - Float($0) / 20)) }) else { continue }
                            let key = "\(road.kind) near \(Int(p.x)) \(Int(-p.z))"
                            touching[key] = max(touching[key] ?? 0, Float(deep) / 20 * half)
                        }
                    }
                }
            }
            builder.target = .near
            let placed = Sites.triangles(builder)
            var gone: [String] = [], least: Float = 1, stays: [(middle: SIMD2<Float>, ring: [Map3DPoint], corners: Int)] = []
            for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 230 else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > Sites.triangles(bare) else { continue }
                // Nor is the shopping centre east of the ballpark, a landmark
                // of its own since decision 2477.
                if id == Self.stadium.landmark.id, Map3DScene.Builder.comes(Map3DPoint(144.24, 0, 29.76), within: 0, of: ring) { continue }
                // Nor is the dome south of it, one since decision 2604.
                if id == Self.stadium.landmark.id, abs(middle.x + 0.76) < 45, abs(middle.z - 146.92) < 50 { continue }
                guard Sites.triangles(alone) > placed else {
                    // How much of it the model stands on, by metres.
                    let xs = ring.map(\.x), zs = ring.map(\.z)
                    var spots = 0, on = 0
                    for x in stride(from: try XCTUnwrap(xs.min()) + 0.5, to: try XCTUnwrap(xs.max()), by: 1) {
                        for z in stride(from: try XCTUnwrap(zs.min()) + 0.5, to: try XCTUnwrap(zs.max()), by: 1)
                        where Map3DScene.Builder.comes(Map3DPoint(x, 0, z), within: 0, of: ring) {
                            spots += 1
                            if inside(Map3DPoint(x, 0, z)) { on += 1 }
                        }
                    }
                    least = min(least, Float(on) / Float(max(spots, 1)))
                    gone.append("(\(Int(middle.x)), \(Int(-middle.z))) \(on) of \(spots) m²")
                    continue
                }
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter(inside).count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            print("DECISION-2296 \(id): of \(streets) stretches of street, under it \(touching); not drawn \(gone.count) \(gone); \(stays.count) drawn within 230 m, with a corner in it \(within)")
            XCTAssertGreaterThan(streets, 0, id)
            XCTAssertTrue(touching.isEmpty, "\(id): on a street")
            XCTAssertEqual(gone.count, own, "\(id): \(gone)")
            XCTAssertGreaterThan(least, id == Self.museum.landmark.id ? 0.2 : 0.6, "\(id): a neighbour taken with it: \(gone)")
            XCTAssertGreaterThan(stays.count, 5, id)
            XCTAssertTrue(within.isEmpty, "\(id): a building in it")
            for spot in site.landmark.keeps {
                XCTAssertTrue(stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.01, of: $0.ring) }, "\(id): the neighbour at \(spot)")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let (builder, _) = try Sites.scene(site)
            let half = 170 * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Self.tops(site.landmark.model(full: true), at: .zero)
            let standing = props.filter { !body.heights($0.x, $0.z).isEmpty }
            print("DECISION-2296 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it (the railway and
    /// the metro beside Huashan) does not; nor does a line across a corner of
    /// the box round Huashan, clear of the park itself.
    func testTheTrackKeepsClear() throws {
        func stands(_ site: Sites.Site, _ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Sites.scene(site)
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id)
        }
        for site in Self.sites {
            XCTAssertFalse(try stands(site, [-160, 0], [160, 0]), "\(site.landmark.id): through it")
            XCTAssertTrue(try stands(site, [-160, 0], [160, 0], .tunnel), "\(site.landmark.id): a tunnel under it")
        }
        XCTAssertTrue(try stands(Self.huashan, [-150, -10], [-50, -110]), "past Huashan's south-western side, inside its box")
    }

    // MARK: -

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }

    private static func tops(_ model: LandmarkMesh, at foot: Map3DPoint) -> Tops {
        Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint(foot.x + $0.x, foot.y + $0.z, foot.z - $0.y) }
        })
    }
}
