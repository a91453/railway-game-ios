import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2395: the Taichung MRT's Wenxin Zhongqing (G7) and Fengle Park
/// (G12) stations, and four old places whole within their walls: the Lin
/// Family Garden at Banqiao, the Anping Tree House, the Pingtung Academy and
/// the Taoyuan Martyrs' Shrine: each as it was passed and where it was
/// surveyed; its feet in the ground and its floors out of it wherever the
/// game began; the stations on their line's rails, whichever way they are
/// bought, with nothing in the trains' room and none of the game's own
/// buildings in them; no street through any wall; of the real buildings only
/// their own not drawn again; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2395LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let garden = Sites.Site(landmark: Map3DLinFamilyGarden.registration, origin: (25.01067305053852, 121.45498772957305),
                                           middle: .zero, triangles: (8_390, 3_650), floor: 0)
    private static let treeHouse = Sites.Site(landmark: Map3DAnpingTreeHouse.registration, origin: (23.00390186989828, 120.15977475531818),
                                              middle: .zero, triangles: (4_996, 2_176), floor: 0)
    private static let academy = Sites.Site(landmark: Map3DPingtungAcademy.registration, origin: (22.678875120373696, 120.49281211393136),
                                            middle: .zero, triangles: (5_224, 2_308), floor: 0)
    private static let shrine = Sites.Site(landmark: Map3DTaoyuanMartyrsShrine.registration, origin: (25.006168235798917, 121.32509593595344),
                                           middle: .zero, triangles: (5_998, 2_636), floor: 0)
    private static let precincts = [garden, treeHouse, academy, shrine]
    private static let zhongqing = Sites.Site(landmark: Map3DWenxinZhongqingStation.registration, origin: (24.17362213375438, 120.67058785),
                                              middle: .zero, triangles: (8_456, 3_544), floor: 0)
    private static let fengle = Sites.Site(landmark: Map3DFengleParkStation.registration, origin: (24.1326104004, 120.646605479),
                                           middle: .zero, triangles: (8_476, 3_724), floor: 0)
    private static let sites = [zhongqing, fengle] + precincts

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "taiwan", id)
            let (builder, frame) = try Sites.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.05, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.05, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    // The studio's origin is the middle of its plan, to half a metre.
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.5, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on: no footing
    /// in the air, and the ground over no floor or yard.
    func testTheyStandOnTheGround() throws {
        for site in Self.precincts {
            let landmark = site.landmark, half = landmark.size, step: Float = 3
            var floors: [(x: Float, y: Float, top: Float)] = []
            var feet: [(x: Float, y: Float, bottom: Float)] = []
            for body in [true, false].map({ Solid(landmark.model(full: $0)) }) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: step) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: step) {
                        let heights = body.crossings(x, y).map(\.height)
                        if let bottom = heights.min(), bottom < 0.1 { feet.append((x, y, bottom)) }
                        if let top = heights.max(), !landmark.terraces.contains(where: { $0.holds(x: x, y: y) }) { floors.append((x, y, top)) }
                    }
                }
            }
            var middle: (Float, Float) = (.infinity, -.infinity), low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            var over = -Float.infinity, worst: (Float, Float) = (0, 0)
            for step in 0..<64 {
                let (builder, _) = try Sites.scene(site, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle = (min(middle.0, own), max(middle.1, own))
                foots.insert(foot)
                for spot in feet {
                    let buried = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                    if buried < low { (low, bare) = (buried, (spot.x, spot.y)) }
                }
                for spot in floors {
                    let rise = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.top
                    if rise > over { (over, worst) = (rise, (spot.x, spot.y)) }
                }
            }
            print("DECISION-2395 \(landmark.id): \(feet.count) footings; the ground at its middle \(middle.0) to \(middle.1) m, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare)), the ground \(over) m over a floor (at \(worst))")
            XCTAssertLessThan(over, 0, "\(landmark.id): the ground over a floor at \(worst)")
            XCTAssertGreaterThan(feet.count, 300, landmark.id)
            let deep: [String: Float] = [Self.garden.landmark.id: 0.2, Self.treeHouse.landmark.id: 0.2, Self.academy.landmark.id: 0.2,
                                         Self.shrine.landmark.id: 0.2]
            XCTAssertGreaterThan(low, try XCTUnwrap(deep[landmark.id]), "\(landmark.id): a footing in the air at \(bare)")
        }
    }

    /// The ground as the map lays it, from several beginnings: none over a
    /// floor, a court or a step, no hole beside them, nothing cut away with
    /// nothing over it.
    func testTheLaidGround() throws {
        for site in Self.precincts {
            let landmark = site.landmark, half = landmark.size, pitch: Float = half.x < 60 ? 1.1 : 1.7
            let bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            for (east, north) in [(0.0, 0.0), (24, 40), (48, 16)] {
                var (builder, frame) = try Sites.scene(site, east: east, north: north)
                builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
                if !landmark.terraces.isEmpty { XCTAssertEqual(builder.state.terraces.stands[landmark.id], true, landmark.id) }
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
                let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
                builder.nearMeshes = [:]
                builder.target = .near
                builder.addGround(water: false)
                let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < half.x / 2 + 40 && abs($0.z) < half.y / 2 + 40 } })
                for (body, name) in zip(bodies, ["near", "far"]) {
                    var spots = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = [], bare: [(Float, Float)] = []
                    for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: pitch) {
                        for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: pitch) {
                            let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.last { $0.holds(x: x, y: y) }
                            if let highest = body.crossings(x, y).map(\.height).max() {
                                spots += 1
                                if let ground, ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                                if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) - 0.02 { bare.append((x, y)) }
                            } else if let terrace {
                                if terrace.surface == nil { bare.append((x, y)) }
                            } else if ground == nil {
                                holes.append((x, y))
                            }
                        }
                    }
                    print("DECISION-2395 \(landmark.id) from \(east) \(north) \(name): \(spots) spots, the laid ground \(over) m over their floors at \(worst); \(bare.count) bare \(bare.prefix(4)), \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 1_000, landmark.id)
                    XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
                    XCTAssertEqual(bare.count, 0, "\(landmark.id) \(name): cut with nothing over it")
                    XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
                }
            }
        }
    }

    /// The streets for cars: none through a wall, a column or a stair, nor
    /// under a roof, across the whole of the width they are drawn.
    func testTheStreetsAreClear() throws {
        for site in Self.precincts {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            let (builder, frame) = try Sites.scene(site)
            let bodies = [true, false].map { Solid(site.landmark.model(full: $0)) }
            let foot = max(builder.steadyGround(x: 0, z: 0), site.landmark.baseHeight) - site.landmark.sink
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, room = Float.infinity, under = Set<String>(), touching: [String: Float] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -10...10 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 10)
                            let ground = builder.steadyGround(x: p.x, z: p.z) - foot
                            for body in bodies {
                                guard let above = body.crossings(p.x, -p.z).map(\.height).filter({ $0 > ground + 0.05 }).min() else { continue }
                                under.insert("\(road.kind)")
                                if above - ground < 4.7 || [0.5, 2.5, 4.5].contains(where: { body.holds(p.x, -p.z, ground + $0) }) {
                                    let key = "\(road.kind) near \(Int(p.x)) \(Int(-p.z))"
                                    touching[key] = max(touching[key] ?? 0, half * (1 - abs(Float(across)) / 10))
                                } else {
                                    room = min(room, above - ground)
                                }
                            }
                        }
                    }
                }
            }
            print("DECISION-2395 \(id): of \(streets) stretches of street, under it \(under.sorted()) with \(room) m of room; in the way \(touching)")
            XCTAssertGreaterThan(streets, 3, id)
            XCTAssertEqual(under, [], id)
            XCTAssertEqual(touching, [:], "\(id): a street through it")
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// the others is in it.
    func testTheirNeighboursAreDrawn() throws {
        for site in Self.precincts {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            let (scene, frame) = try Sites.scene(site)
            var builder = scene
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let body = Solid(site.landmark.model(full: true))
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
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter { corner in
                    // One that stands against its wall is not in it.
                    let inner = corner + (middle - corner) * 0.02
                    return !body.crossings(inner.x, -inner.z).isEmpty
                }.count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            let lost = site.landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0.ring) } }
            print("DECISION-2395 \(id): not drawn \(gone.count), \(partly) of them mostly outside it \(gone); \(stays.count) drawn within \(reach) m, with a corner in it \(within); keeps not there \(lost)")
            let own = [Self.garden.landmark.id: 12, Self.treeHouse.landmark.id: 9, Self.academy.landmark.id: 2, Self.shrine.landmark.id: 11]
            XCTAssertEqual(gone.count, try XCTUnwrap(own[id]), "\(id): \(gone)")
            XCTAssertEqual(partly, 0, "\(id): a neighbour not drawn: \(gone)")
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            XCTAssertEqual(lost.count, 0, "\(id): \(lost)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.precincts {
            let (builder, _) = try Sites.scene(site)
            let half = Double(max(site.landmark.size.x, site.landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(site.landmark.model(full: true))
            let standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2395 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line for sale comes near enough to any to move its ground.
    func testTheTrackKeepsClear() throws {
        let railways = try TRADemoTests.railways()
        for site in Self.precincts {
            let id = site.landmark.id
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                let (scene, frame) = try Sites.scene(site)
                var crossed = scene
                let reach = Int(site.landmark.size.x / 2) + 60
                crossed.state.track.trackLines = [(stride(from: -reach, through: reach, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(id), stands, "\(id) \(kind)")
            }
            let (builder, frame) = try Sites.scene(site)
            var nearest: [String: Float] = [:]
            for line in railways.lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, Map3DScene.Builder.distance(.zero, a, b))
                }
            }
            let closest = try XCTUnwrap(nearest.min { $0.value < $1.value })
            print("DECISION-2395 \(id): the nearest real lines, metres from its middle: \(nearest.sorted { $0.value < $1.value }.prefix(4).map { "\($0.key) \($0.value)" })")
            XCTAssertGreaterThan(closest.value, hypot(site.landmark.size.x, site.landmark.size.y) / 2, "\(id): \(closest)")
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
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit), glass = Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)
                print("DECISION-2395 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit + glass, 0, name)
                XCTAssertLessThan(lit, 0.3, name)
            }
        }
    }

    // MARK: - The two stations

    /// A station, the name it is bought by and the edges of its two platforms
    /// beside the tracks, metres east and north of its origin.
    private struct Halt {
        let site: Sites.Site
        let name: String
        let edges: [[SIMD2<Float>]]
        var landmark: Map3DLandmarkRegistration { site.landmark }
    }

    private static let halts = [
        Halt(site: zhongqing, name: "文心中清",
             edges: [[.init(-35.64, 7.34), .init(-0.58, 13.65), .init(34.37, 19.36)], [.init(-34.22, -0.81), .init(0.59, 5.73), .init(35.72, 11.64)]]),
        Halt(site: fengle, name: "豐樂公園",
             edges: [[.init(-21.90, -39.24), .init(-20.56, 39.24)], [.init(-9.00, -39.24), .init(-7.90, 39.24)]]),
    ]

    /// At 16 beginnings, 16 m apart, with nothing bought: every foot goes on
    /// down into the ground, no floor is under it, and each stands on its
    /// line's rails, whole.
    func testTheStationsStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for halt in Self.halts {
            let landmark = halt.landmark, all = [true, false].map { landmark.model(full: $0).vertices }
            let feet = all.flatMap { $0.filter { $0.z < 0.01 } }
            let floors = all[0].filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.05 && $0.z < landmark.sink + 2 }
            var least = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = []
            for step in 0..<16 {
                let world = try Self.world(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
                let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
                var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
                XCTAssertTrue(built.contains(landmark.id), landmark.id)
                let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
                rails.append(try XCTUnwrap(place.rails, "beginning \(step)").drawn)
                cut = max(cut, place.share)
                func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
                least = min(least, feet.map(ground).min()!)
                covered = max(covered, floors.map { ground($0) - $0.z }.max() ?? -.infinity)
            }
            print("DECISION-2395 \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) of it cut away, rails \(rails.min()!)-\(rails.max()!)")
            XCTAssertGreaterThan(least, 0.5, "\(landmark.id): a foot in the air")
            XCTAssertLessThan(covered, 0.15, "\(landmark.id): the ground over a floor")
            XCTAssertLessThan(cut, 0.019, "\(landmark.id): cut away for the trains")
        }
    }

    /// The long building Wenxin Zhongqing's tower stands in is drawn in its
    /// two ends, neither in the model, with 12 m clear before the tower's
    /// stairs; every other building is as the tiles have it.
    func testTheLongBuildingIsDrawnInItsTwoEnds() throws {
        let landmark = Self.zhongqing.landmark, cut = Map3DWenxinZhongqingStation.cut
        let (builder, frame) = try Sites.scene(Self.zhongqing)
        let drawn = Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings
        func local(_ building: Map3DFootprints.Building) -> [SIMD2<Float>] {
            building.rings[0].map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
        }
        func area(_ ring: [SIMD2<Float>]) -> Float {
            abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
        }
        let ends = landmark.keeps.map { spot in
            drawn.map(local).filter { ring in Map3DOceanParkRides.contains(ring.map { (Double($0.x), Double($0.y)) }, x: Double(spot.east), y: Double(spot.north)) }
        }
        XCTAssertEqual(ends.map(\.count), [1, 1])
        XCTAssertFalse(drawn.map(local).contains { ring in
            Map3DOceanParkRides.contains(ring.map { (Double($0.x), Double($0.y)) }, x: 0, y: -20)
        }, "the building still in the tower")
        let areas = ends.joined().map(area)
        print("DECISION-2395 the long building: its ends \(areas) m², of 1011")
        for (area, expected) in zip(areas, [Float(255), 310]) { XCTAssertEqual(area, expected, accuracy: 25) }
        let solids = [true, false].map { Solid(landmark.model(full: $0)) }
        for ring in ends.joined() {
            let low = ring.reduce(ring[0]) { SIMD2(min($0.x, $1.x), min($0.y, $1.y)) }, high = ring.reduce(ring[0]) { SIMD2(max($0.x, $1.x), max($0.y, $1.y)) }
            for x in stride(from: low.x, through: high.x, by: 0.5) {
                for y in stride(from: low.y, through: high.y, by: 0.5)
                where Map3DOceanParkRides.contains(ring.map { (Double($0.x), Double($0.y)) }, x: Double(x), y: Double(y)) {
                    XCTAssertTrue(solids.allSatisfy { $0.crossings(x, y).isEmpty }, "the building in the model at \(x) \(y)")
                }
            }
        }
        // The stairs come down eastward: nothing but the street before them.
        let toward = cut.pieces[1].toward
        for step in 0...22 {
            for across in -4...4 {
                let on = Float(step) / 2 + 1.6, side = Float(across) - 19.8
                let at = SIMD2(on * toward.east - side * toward.north, on * toward.north + side * toward.east)
                XCTAssertFalse(drawn.map(local).contains { ring in
                    Map3DOceanParkRides.contains(ring.map { (Double($0.x), Double($0.y)) }, x: Double(at.x), y: Double(at.y))
                }, "a building before the stairs at \(at)")
            }
        }

        // A ring cut by a line: the half beyond it, a whole one, none.
        let square = [(x: 0.0, y: 0.0), (10, 0), (10, 10), (0, 10)]
        XCTAssertEqual(area(Map3DNeighbourCuts.beyond(square, from: (4, 0), toward: (1, 0)).map { SIMD2(Float($0.x), Float($0.y)) }), 60, accuracy: 0.001)
        XCTAssertEqual(Map3DNeighbourCuts.beyond(square, from: (-1, 0), toward: (1, 0)).count, 4)
        XCTAssertTrue(Map3DNeighbourCuts.beyond(square, from: (11, 0), toward: (1, 0)).isEmpty)
    }

    func testBeforeAnythingIsBought() throws {
        for halt in Self.halts {
            let session = GameSession(world: try Self.world(halt.landmark, east: 0, north: 0), language: .traditionalChinese)
            session.railways = try BundledRealData.railways()
            session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
            try check(halt, session, "nothing", bought: false, cut: 0.019, gaps: halt.name == "文心中清" ? [beside, beside] : [beside, 10...11.5])
        }
    }

    /// Each station by itself, as its pin's card sells it.
    func testBoughtByThemselves() throws {
        for halt in Self.halts {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(halt.name, in: "tmrt")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "tmrt")), session.message?.text ?? "")
            try check(halt, session, "the station alone", bought: true, gaps: halt.name == "文心中清" ? [beside, 5...5.8] : [beside, 10...11.5])
        }
    }

    func testWithTheGreenLine() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        for halt in Self.halts { try check(halt, session, "the Green Line", bought: true, cut: 0.018, gaps: laid(halt)) }
        let near = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: near)
        for halt in Self.halts { try check(halt, near, "the Green Line, in a game begun on it", bought: true, cut: 0.018, gaps: laid(halt)) }
    }

    func testInTheDemo() async throws {
        let session = try await Map3DStudioStationPlacementTests.demo(at: "水安宮", in: "tmrt", laid: true)
        for halt in Self.halts { try check(halt, session, "the demo", bought: true, cut: 0.018, gaps: laid(halt)) }
    }

    /// How far a platform's edge is from the middle of the track of the
    /// trains that stop at it.
    private let beside = (Map3DScene.Builder.stationCarHalf - 0.05)...3.2

    /// The game lays the line's two tracks 5 m apart at every station. The
    /// real ones are nearer at Wenxin Zhongqing, whose south platform's edge
    /// is cut back for the second, and 8.5 m apart at Fengle Park, whose
    /// east platform is a track's width from it.
    private func laid(_ halt: Halt) -> [ClosedRange<Float>] {
        halt.name == "文心中清" ? [beside, 0.1...0.9] : [beside, 5...6]
    }

    /// `cut`: the most of the station that may be cut away for the trains;
    /// `expected`: how far its two platforms may be from their tracks.
    private func check(_ halt: Halt, _ session: GameSession, _ name: String, bought: Bool, cut: Float = 0.0001,
                       gaps expected: [ClosedRange<Float>]) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = halt.landmark, name = "\(landmark.id), \(name)"
        var (builder, built) = try Self.built(landmark, world: world, heights: session.heights, railways: session.railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        let rails = place.rails?.drawn ?? .nan
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        let depth = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: at.x, y: at.y, height: 0)
        let gaps = halt.edges.map { Self.gaps(from: $0, to: place) }
        print("DECISION-2395 \(name): rails \(rails - landmark.sink) m over the street, cut \(place.share), moved \(place.centre.x - origin.x) \(origin.z - place.centre.z), feet \(depth) m in the ground, the platforms \(gaps[0]) and \(gaps[1]) m from their tracks' middles")
        XCTAssertFalse(rails.isNaN, "\(name): no rails under it")
        XCTAssertLessThanOrEqual(place.share, cut, "\(name): cut away for the trains")
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): m² in the trains' room")
        }
        XCTAssertGreaterThan(depth, 0.5, "\(name): a foot in the air")
        for (gap, range) in zip(gaps, expected) {
            XCTAssertGreaterThan(gap.lowerBound, range.lowerBound, "\(name): a train against the platform")
            XCTAssertLessThan(gap.upperBound, range.upperBound, "\(name): a platform too far from its train")
        }

        // The game's station it stands for: its own, and none beside it.
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), bought ? [halt.name] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")
        try Map3DDaqingStationsTests.checkStreets(landmark, &builder, place, frame, "DECISION-2395 \(name)", reach: (60, 60))
        try Map3DDaqingStationsTests.checkBuildings(landmark, &builder, place, frame, "DECISION-2395 \(name)")
    }

    /// How far, least and most, every metre of `edge` is from the middle of
    /// the nearest track drawn there.
    private static func gaps(from edge: [SIMD2<Float>], to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        for (a, b) in zip(edge, edge.dropFirst()) {
            for step in 0...Int(hypot(b.x - a.x, b.y - a.y)) {
                let p = a + (b - a) * (Float(step) / hypot(b.x - a.x, b.y - a.y)), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
                let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
                (least, most) = (min(least, gap), max(most, gap))
            }
        }
        return least...max(least, most)
    }

    /// The scene round a station, its ground levelled as the game's is.
    private static func built(_ landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?,
                              railways: RealRailways?) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realTrackLines = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    /// A new game begun `east` and `north` metres from the station.
    private static func world(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    // MARK: -

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
