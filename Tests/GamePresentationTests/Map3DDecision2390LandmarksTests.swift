import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2390: Taichung's airport terminal, two shopping centres, the Lin
/// family's mansion at Wufeng and the Gaomei Wetlands' boardwalk, and Hong
/// Kong's Central Plaza over the one drawn before, from the studio's models:
/// each where it was surveyed; its footings in the drawn ground and its
/// floors clear of it wherever the game began; no street through a wall; of
/// the real buildings only their own not drawn again, no tree or lamp of the
/// map's in them; what the real lines do to them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2390LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let airport = Sites.Site(landmark: Map3DTaichungAirport.registration, origin: (24.253843, 120.599673), middle: .zero,
                                          triangles: (6_232, 2_746), floor: 0)
    private static let mall = Sites.Site(landmark: Map3DCaowudaoMall.registration, origin: (24.1512756, 120.663867), middle: .zero,
                                          triangles: (3_376, 1_414), floor: 0)
    private static let twins = Sites.Site(landmark: Map3DTaichungEastTwinMall.registration, origin: (24.134944, 120.691992), middle: .zero,
                                          triangles: (3_398, 1_426), floor: 0)
    private static let mansion = Sites.Site(landmark: Map3DWufengLinMansion.registration, origin: (24.063044966, 120.701184021), middle: .zero,
                                          triangles: (8_400, 3_732), floor: 0)
    private static let wetlands = Sites.Site(landmark: Map3DGaomeiWetlands.registration, origin: (24.3127700981, 120.5500561256), middle: .zero,
                                          triangles: (4_472, 1_912), floor: 0)
    private static let plaza = Sites.Site(landmark: Map3DHKCentralPlaza.registration, origin: (22.2801147, 114.1735806), middle: .zero,
                                          triangles: (5_794, 2_474), floor: 0)
    private static let taiwan = [airport, mall, twins, mansion, wetlands]
    private static let sites = taiwan + [plaza]

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, id == Self.plaza.landmark.id ? Self.plaza.landmark.map : "taiwan", id)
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
    /// in the air.
    func testTheyStandOnTheGround() throws {
        for site in Self.sites {
            let landmark = site.landmark, half = landmark.size, step: Float = half.x < 20 ? 0.25 : 2
            var feet: [(x: Float, y: Float, bottom: Float)] = []
            for body in [true, false].map({ Solid(landmark.model(full: $0)) }) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: step) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: step) {
                        if let bottom = body.crossings(x, y).map(\.height).min(), bottom < 0.1 { feet.append((x, y, bottom)) }
                    }
                }
            }
            var middle: (Float, Float) = (.infinity, -.infinity), low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            for step in 0..<(landmark.map == "taiwan" ? 64 : 1) {
                let (builder, _) = try Sites.scene(site, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle = (min(middle.0, own), max(middle.1, own))
                foots.insert(foot)
                for spot in feet {
                    let buried = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                    if buried < low { (low, bare) = (buried, (spot.x, spot.y)) }
                }
            }
            print("DECISION-2390 \(landmark.id): \(feet.count) footings; the ground at its middle \(middle.0) to \(middle.1) m, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feet.count, 300, landmark.id)
            let deep: [String: Float] = [Self.airport.landmark.id: 0.9, Self.mall.landmark.id: 2.9, Self.twins.landmark.id: 0.4,
                                         Self.mansion.landmark.id: 3.2, Self.wetlands.landmark.id: 0.2, Self.plaza.landmark.id: 2.9]
            XCTAssertGreaterThan(low, try XCTUnwrap(deep[landmark.id]), "\(landmark.id): a footing in the air at \(bare)")
        }
    }

    /// The ground as the map lays it, from several beginnings: none over a
    /// floor, a court or a step, no hole beside them, nothing cut away with
    /// nothing over it.
    func testTheLaidGround() throws {
        for site in Self.sites {
            let landmark = site.landmark, half = landmark.size, pitch: Float = half.x < 20 ? 0.37 : 1.7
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
                    print("DECISION-2390 \(landmark.id) from \(east) \(north) \(name): \(spots) spots, the laid ground \(over) m over their floors at \(worst); \(bare.count) bare \(bare.prefix(4)), \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 1_000, landmark.id)
                    // The foot of the seawall's slope goes into the bank: its
                    // near model's kerb to the ground, the far one's slope 0.3 m.
                    XCTAssertLessThan(over, landmark.id == Self.wetlands.landmark.id ? 0.35 : 0, "\(landmark.id) \(name): the laid ground at \(worst)")
                    XCTAssertEqual(bare.count, 0, "\(landmark.id) \(name): cut with nothing over it")
                    XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
                }
            }
        }
    }

    /// The streets for cars: none through a wall, a column or a stair, from
    /// the road's height to a lorry's. The airport's front road is under
    /// its raised one, whose columns and low wall stand in the outermost
    /// 1.4 m of the 9 m the map draws it, one way, its cars in the middle;
    /// the twins' bridge is over the street between them.
    func testTheStreetsAreClear() throws {
        let covered: [String: Set<String>] = [Self.airport.landmark.id: ["primary", "service"], Self.twins.landmark.id: ["minor"]]
        for site in Self.sites {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            let (builder, frame) = try Sites.scene(site)
            let bodies = [true, false].map { Solid(site.landmark.model(full: $0)) }
            let foot = max(builder.steadyGround(x: 0, z: 0), site.landmark.baseHeight) - site.landmark.sink
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            if id == Self.airport.landmark.id {
                let front = map.roads.filter { road in
                    road.kind == .primary && zip(road.points, road.points.dropFirst()).contains { a, b in
                        let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                        return Map3DScene.Builder.distance(Map3DPoint(-50, 0, 2), from, to) < 8
                    }
                }
                XCTAssertFalse(front.isEmpty, id)
                XCTAssertTrue(front.allSatisfy(\.oneway), "the airport's front road is one way")
            }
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
            print("DECISION-2390 \(id): of \(streets) stretches of street, under it \(under.sorted()) with \(room) m of room; in the way \(touching)")
            XCTAssertGreaterThan(streets, 3, id)
            XCTAssertEqual(under, covered[id] ?? [], id)
            if !under.isEmpty { XCTAssertGreaterThan(room, id == Self.airport.landmark.id ? 4.7 : 5.6, id) }
            if id == Self.airport.landmark.id {
                XCTAssertLessThan(try XCTUnwrap(touching.values.max()), 1.4, "\(id): \(touching)")
            } else {
                XCTAssertEqual(touching, [:], "\(id): a street through it")
            }
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// the others is in it.
    func testTheirNeighboursAreDrawn() throws {
        for site in Self.sites {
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
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter { !body.crossings($0.x, -$0.z).isEmpty }.count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            let lost = site.landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0.ring) } }
            print("DECISION-2390 \(id): not drawn \(gone.count), \(partly) of them mostly outside it \(gone); \(stays.count) drawn within \(reach) m, with a corner in it \(within); keeps not there \(lost)")
            let own = [Self.airport.landmark.id: 7, Self.mall.landmark.id: 1, Self.twins.landmark.id: 3, Self.mansion.landmark.id: 2,
                       Self.wetlands.landmark.id: 9, Self.plaza.landmark.id: 1]
            XCTAssertEqual(gone.count, try XCTUnwrap(own[id]), "\(id): \(gone)")
            XCTAssertEqual(partly, 0, "\(id): a neighbour not drawn: \(gone)")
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
            print("DECISION-2390 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line for sale comes near enough to any to move its ground.
    func testTheTrackKeepsClear() throws {
        let railways = try TRADemoTests.railways()
        for site in Self.taiwan {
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
            print("DECISION-2390 \(id): the nearest real lines, metres from its middle: \(nearest.sorted { $0.value < $1.value }.prefix(4).map { "\($0.key) \($0.value)" })")
            XCTAssertGreaterThan(closest.value, hypot(site.landmark.size.x, site.landmark.size.y) / 2, "\(id): \(closest)")
        }
    }

    /// The Island and East Rail lines bought, which pass Wan Chai under the
    /// streets: Central Plaza still there, on the ground it had.
    func testCentralPlazaStaysWithTheLinesBought() async throws {
        let session = try HongKongMapTests.hongKong(demo: true), lines: Set<String> = ["hkmtr|ISL", "hkmtr|EAL"]
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) { lines.contains($0.lineKey) }
        XCTAssertGreaterThanOrEqual(outcome?.lines ?? 0, 2, session.message?.text ?? "")
        let world = session.world, landmark = Self.plaza.landmark, ground = try HongKongMapTests.ground()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        var after = Map3DScene.Builder(originX: at.x, originY: at.y,
                                       region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                       world: world, heights: ground.heights)
        after.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        after.keepLevelledSitesDry(frame: frame, under: snapshot)
        after.levelGround(under: snapshot)
        after.fixLevelledSites(frame: frame, under: snapshot)
        let (before, _) = try Sites.scene(Self.plaza)
        var moved: Float = 0
        for x in stride(from: -landmark.size.x / 2, through: landmark.size.x / 2, by: 2) {
            for y in stride(from: -landmark.size.y / 2, through: landmark.size.y / 2, by: 2) {
                moved = max(moved, abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y)))
            }
        }
        print("DECISION-2390 \(landmark.id): with the lines bought its ground moves \(moved) m at most")
        XCTAssertLessThan(moved, 0.1)
        XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id))
    }

    /// Central Plaza is drawn once: the tower of decision 925 is gone, and
    /// the skyline's entry (decision 2357) is the new one's, where it stands
    /// and to the top of its mast.
    func testCentralPlazaIsDrawnOnce() throws {
        XCTAssertFalse(Map3DHongKongLandmark.allCases.contains { "\($0)" == "centralPlaza" })
        XCTAssertNil(Map3DHongKongLandmark.encodedMeshes["central-plaza"])
        XCTAssertNil(Map3DHongKongLandmark.encodedMeshes["central-plaza-far"])
        let landmark = Self.plaza.landmark, beacon = try XCTUnwrap(Map3DSkylineBeacons.catalog.first { $0.id == landmark.id })
        XCTAssertEqual(beacon.latitude, landmark.latitude, accuracy: 1e-9)
        XCTAssertEqual(beacon.longitude, landmark.longitude, accuracy: 1e-9)
        for full in [true, false] {
            let top = try XCTUnwrap(landmark.model(full: full).vertices.map(\.z).max())
            XCTAssertEqual(top - landmark.sink, beacon.height, accuracy: 0.05, "the mast's top over the street")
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
                print("DECISION-2390 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit + glass, 0, name)
                XCTAssertLessThan(lit, 0.3, name)
            }
        }
    }

    // MARK: -

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
