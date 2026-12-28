import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2309: Qingxiu Temple and Heping Power Plant in Hualien, the
/// Tropical Rainforest Conservatory in Taichung and Sojiji in Osaka, from the
/// studio's models: each where it was surveyed, at one height over the sea
/// wherever the game began, its foundations in the drawn ground and its
/// paving clear of it; clear of the streets and the houses beside it, of the
/// real buildings only its own not drawn again, no tree or lamp of the map's
/// in it; its light after dark on its lines and windows; Taiwan's landmarks
/// within their 90 MB (decision 2358).
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DLevel1Batch4LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests

    private static let temple = Sites.Site(landmark: Map3DJianQingxiuTemple.registration, origin: (23.97359838, 121.56463664), middle: .zero,
                                           triangles: (4_192, 1_780), floor: 1.40)
    private static let plant = Sites.Site(landmark: Map3DHepingPowerPlant.registration, origin: (24.306196543878656, 121.76588980285855), middle: .zero,
                                          triangles: (5_516, 2_394), floor: 0)
    private static let glasshouse = Sites.Site(landmark: Map3DNMNSRainforestConservatory.registration, origin: (24.15857275, 120.66835045),
                                               middle: [-26.82, -4.45], triangles: (5_980, 2_688), floor: 0)
    private static let sojiji = Sites.Site(landmark: Map3DSojijiIbaraki.registration, origin: (34.82923160266811, 135.58121582422388), middle: .zero,
                                           triangles: (5_990, 2_600), floor: 3.55)
    private static let taiwans = [temple, plant, glasshouse]
    private static let sites = taiwans + [sojiji]

    /// Its box and foot as ``Map3DDecision2247LandmarksTests`` checks them, on
    /// every beginning of Kansai's map. Its 446 `covered` are the lower court's
    /// paving, 10 cm over the cut ground, which that check calls covered
    /// within 25 cm; ``testTheGroundOverTheCourtsIsCutAway()`` measures them.
    /// Fifteen buildings are the temple's own.
    private static let onKansai = Checks.Site(landmark: sojiji.landmark, origin: sojiji.origin, shift: (0, 0), faces: sojiji.triangles,
                                              box: [-53.30, 53.30, -51.30, 51.30], foot: 8, covered: 446, bare: 0, own: 15, neighbours: 80)

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, id.hasPrefix("tw-") ? "taiwan" : "kansai", id)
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
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on, the three in
    /// Taiwan stand at one height over the sea, no footing in the air; the
    /// ground lies over no floor of the temple's once its court is cut, over
    /// no window of the plant's, and level under all of the conservatory.
    func testTheyStandOnTheGround() throws {
        for site in Self.taiwans {
            let landmark = site.landmark, half = landmark.size
            let bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            let sills = landmark.model(full: true).vertices.filter(\.isWindow).map(\.z).min() ?? .infinity
            var spots: [(x: Float, y: Float, top: Float, foot: Float?, terrace: Float?)] = []
            let step: Float = landmark.id == Self.plant.landmark.id ? 6 : 2
            for x in stride(from: -half.x / 2 + 0.3, to: half.x / 2, by: step) {
                for y in stride(from: -half.y / 2 + 0.3, to: half.y / 2, by: step) {
                    for body in bodies {
                        let heights = body.crossings(x, y).map(\.height)
                        guard let top = heights.max(), let low = heights.min() else { continue }
                        // A footing goes down to its foot; a conveyor does not.
                        spots.append((x, y, top, low < 0.1 ? low : nil, landmark.terraces.first { $0.holds(x: x, y: y) }?.floor(x: x, y: y)))
                    }
                }
            }
            XCTAssertGreaterThan(spots.count, 1_300, landmark.id)
            var middle: (Float, Float) = (.infinity, -.infinity), feet = Set<Float>(), buried = Float.infinity, uncut = -Float.infinity, over = -Float.infinity
            var highest = -Float.infinity, worst: (x: Float, y: Float) = (0, 0)
            for step in 0..<64 {
                let (builder, _) = try Sites.scene(site, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle = (min(middle.0, own), max(middle.1, own))
                feet.insert(foot)
                for spot in spots {
                    let ground = builder.steadyGround(x: spot.x, z: -spot.y) - foot
                    if let low = spot.foot { buried = min(buried, ground - low) }
                    highest = max(highest, ground)
                    uncut = max(uncut, ground - spot.top)
                    let left = (spot.terrace.map { min($0, ground) } ?? ground) - spot.top
                    if left > over { (over, worst) = (left, (spot.x, spot.y)) }
                }
            }
            print("DECISION-2309 \(landmark.id): \(spots.count) spots over 64 beginnings; the ground at its middle \(middle.0) to \(middle.1) m, its foot at \(feet.sorted()) m; its foot \(buried) m or more in the ground, which is \(highest) m over it at most (its sills \(sills) m); the ground \(uncut) m over its paving before the cut, \(over) m after at \(worst)")
            // Set by the survey, whichever the beginning.
            XCTAssertEqual(feet.count, 1, landmark.id)
            XCTAssertEqual(try XCTUnwrap(feet.first), landmark.baseHeight - landmark.sink, accuracy: 0.001, landmark.id)
            XCTAssertGreaterThan(buried, landmark.id == Self.temple.landmark.id ? 2.5 : landmark.id == Self.plant.landmark.id ? 0.3 : -0.001, "\(landmark.id): a footing in the air")
            XCTAssertLessThan(over, -0.04, "\(landmark.id): the ground over its paving at \(worst)")
            XCTAssertLessThan(highest, sills, "\(landmark.id): the ground over its windows")
            // Its terraces are what clears the temple's court.
            XCTAssertEqual(uncut > 0, !landmark.terraces.isEmpty, landmark.id)
            if landmark.id == Self.glasshouse.landmark.id {
                XCTAssertEqual(middle.0, 93, accuracy: 0.001)
                XCTAssertEqual(highest, 0, accuracy: 0.001)
            }
        }
    }

    /// The ground as the map lays it round the two temples: none of it over
    /// their courts and halls, no hole beside them.
    func testTheGroundOverTheCourtsIsCutAway() throws {
        for (site, starts) in [(Self.temple, [(0.0, 0.0), (32, 0), (16, 48), (48, 16)]), (Self.sojiji, [(0, 0)])] {
            let landmark = site.landmark
            for (east, north) in starts {
                var (builder, frame) = try Sites.scene(site, east: east, north: north)
                builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
                XCTAssertEqual(builder.state.terraces.stands[landmark.id], true)
                let walls = try XCTUnwrap(builder.state.terraces.walls[landmark.id])
                let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
                builder.target = .near
                builder.addGround(water: false)
                let laid = Map3DWenwuTempleTests.Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 130 } })
                for full in [true, false] {
                    let body = Solid(landmark.model(full: full))
                    var spots = 0, over = -Float.infinity, bare = 0, holes = 0, worst: (Float, Float) = (0, 0)
                    for x in stride(from: -landmark.size.x / 2 - 1.77, to: landmark.size.x / 2 + 2, by: 0.5) {
                        for y in stride(from: -landmark.size.y / 2 - 1.77, to: landmark.size.y / 2 + 2, by: 0.5) {
                            let top = laid.heights(x, -y).max(), terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                            if let highest = body.crossings(x, y).map(\.height).max() {
                                spots += 1
                                if let top, top - highest - foot > over { (over, worst) = (top - highest - foot, (x, y)) }
                                if let terrace, highest < terrace.floor(x: x, y: y) { bare += 1 }
                            } else if terrace != nil {
                                bare += 1
                            } else if top == nil {
                                holes += 1
                            }
                        }
                    }
                    print("DECISION-2309 \(landmark.id) \(east) \(north) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over them at \(worst); \(bare) bare, \(holes) holes; \(walls.triangleCount) triangles of walls")
                    let name = "\(landmark.id) from \(east) \(north), \(full ? "near" : "far")"
                    XCTAssertGreaterThan(spots, 10_000, name)
                    XCTAssertLessThan(over, -0.4, "\(name): the laid ground at \(worst)")
                    XCTAssertEqual(bare, 0, "\(name): cut with nothing over it")
                    XCTAssertEqual(holes, 0, "\(name): no ground")
                }
            }
        }
    }

    /// Sojiji from each of Kansai's beginnings, and its neighbours there.
    func testSojijiOnKansaisMap() throws {
        try Checks.checkModels([Self.onKansai])
        try Checks.checkGround(Self.onKansai, of: nil)
        try Checks.checkMap(Self.onKansai)
    }

    /// No street for cars runs through any of them (the plant's own pass
    /// under its conveyors); of the real buildings only its own are not drawn
    /// again, and none of the others is in it.
    func testOnTheMap() throws {
        for site in Self.taiwans {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            var (builder, frame) = try Sites.scene(site)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let body = Solid(site.landmark.model(full: true)), foot = max(builder.steadyGround(x: 0, z: 0), site.landmark.baseHeight) - site.landmark.sink
            // Of the plant, what stands from the road's height to a lorry's.
            func inside(_ p: Map3DPoint) -> Bool {
                guard id == Self.plant.landmark.id else { return !body.crossings(p.x, -p.z).isEmpty }
                let ground = builder.steadyGround(x: p.x, z: p.z) - foot
                return [0.5, 2.5, 4.5].contains { body.holds(p.x, -p.z, ground + $0) }
            }
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, touching: [String: Float] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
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
            var gone: [String] = [], partly = 0, stays: [(middle: SIMD2<Float>, ring: [Map3DPoint], corners: Int)] = []
            for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > Sites.triangles(bare) else { continue }
                guard Sites.triangles(alone) > placed else {
                    // How much of it the model stands on, by metres.
                    let xs = ring.map(\.x), zs = ring.map(\.z)
                    var spots = 0, on = 0
                    for x in stride(from: try XCTUnwrap(xs.min()) + 0.5, to: try XCTUnwrap(xs.max()), by: 1) {
                        for z in stride(from: try XCTUnwrap(zs.min()) + 0.5, to: try XCTUnwrap(zs.max()), by: 1)
                        where Map3DScene.Builder.comes(Map3DPoint(x, 0, z), within: 0, of: ring) {
                            spots += 1
                            if !body.crossings(x, -z).isEmpty { on += 1 }
                        }
                    }
                    if Float(on) / Float(max(spots, 1)) < 0.6 { partly += 1 }
                    gone.append("(\(middle.x), \(-middle.z)) \(on) of \(spots) m²")
                    continue
                }
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter(inside).count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            let lost = site.landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0.ring) } }
            print("DECISION-2309 \(id): of \(streets) stretches of street, under it \(touching); not drawn \(gone.count), \(partly) of them mostly outside it \(gone); \(stays.count) drawn within \(reach) m, with a corner in it \(within); keeps not there \(lost)")
            // The conservatory's levelled ground keeps its own building off already.
            let own = [Self.temple.landmark.id: 5, Self.plant.landmark.id: 31], neighbours = [Self.temple.landmark.id: 70, Self.plant.landmark.id: 35]
            XCTAssertGreaterThan(streets, 5, id)
            XCTAssertEqual(touching, [:], "\(id): a street under it")
            XCTAssertEqual(gone.count, own[id] ?? 0, "\(id): \(gone)")
            XCTAssertLessThanOrEqual(partly, id == Self.plant.landmark.id ? 5 : 0, "\(id): neighbours not drawn")
            XCTAssertGreaterThanOrEqual(stays.count, neighbours[id] ?? 7, id)
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            XCTAssertEqual(lost.count, 0, "\(id): \(lost)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let (builder, _) = try Sites.scene(site)
            let half = Double(max(site.landmark.size.x, site.landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let heights = site.landmark.map == "taiwan" ? try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
                : try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[site.landmark.map]).get().heights
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(site.landmark.model(full: true))
            let standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2309 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Sites.scene(site)
                let reach = Int(site.landmark.size.x / 2) + 60
                crossed.state.track.trackLines = [(stride(from: -reach, through: reach, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), painted(landmark.floodlit), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), painted(landmark.glowing), name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), painted(landmark.glass), name)
                XCTAssertTrue(colours(LandmarkMesh.plain).contains(Map3DPalette.slateRoofTile), "\(name): its roofs")
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2309 \(name): floodlit \(share), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    /// Taiwan's landmarks with these three, near and far, as the budget of
    /// `Map3DLandmarkRegistryTests.testTheBudgets` counts them (a shared mesh
    /// once, the truss bridges' pieces with them).
    func testTaiwansLandmarksStayWithinNinetyMegabytes() {
        func bytes(_ models: [LandmarkMesh], shared: Bool) -> Int {
            models.reduce(0) { sum, model in
                let packed = Map3DPackedMesh(model.placed(origin: .zero, ground: 0, rotation: 0))
                return sum + (shared ? packed.budgetBytes : Map3DCompactMesh(packed).budgetBytes)
            }
        }
        var total = 0, seen = Set<String>(), these: [String: Int] = [:]
        for landmark in Map3DLandmarkRegistry.landmarks where landmark.map == "taiwan" {
            if let name = landmark.sharedMesh, !seen.insert(name).inserted { continue }
            let own = bytes([true, false].map { landmark.model(full: $0) }, shared: landmark.sharedMesh != nil)
            total += own
            if Self.taiwans.contains(where: { $0.landmark.id == landmark.id }) { these[landmark.id] = own }
        }
        for bridge in Map3DTrussBridge.allCases {
            for piece in Set(bridge.pieces.map(\.model)) where seen.insert(piece).inserted {
                total += bytes([true, false].map { bridge.model(piece, full: $0) }, shared: true)
            }
        }
        print("DECISION-2309 Taiwan's landmarks \(total) bytes, of them \(these)")
        XCTAssertEqual(these.count, 3)
        XCTAssertLessThanOrEqual(total, 90_000_000)
    }

    // MARK: -

    /// A model's closed shells by the lines up through them: every face over
    /// or under a point, metres over the foot, and whether it looks up.
    /// (Decision 2321's are read with it too.)
    struct Solid {
        private var cells: [SIMD2<Int32>: [(a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>)]] = [:]

        init(_ model: LandmarkMesh) {
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD3($0.x, $0.y, $0.z) }
                let xs = t.map(\.x), ys = t.map(\.y)
                for column in Self.cell(xs.min()!)...Self.cell(xs.max()!) {
                    for row in Self.cell(ys.min()!)...Self.cell(ys.max()!) { cells[SIMD2(column, row), default: []].append((t[0], t[1], t[2])) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        func crossings(_ x: Float, _ y: Float) -> [(height: Float, up: Bool)] {
            (cells[SIMD2(Self.cell(x), Self.cell(y))] ?? []).compactMap { a, b, c in
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area, w = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return (a.z + (b.z - a.z) * v + (c.z - a.z) * w, area > 0)
            }
        }

        /// Whether the point is in one of them.
        func holds(_ x: Float, _ y: Float, _ height: Float) -> Bool {
            crossings(x, y).reduce(0) { $1.height > height ? $0 + ($1.up ? 1 : -1) : $0 } > 0
        }
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
