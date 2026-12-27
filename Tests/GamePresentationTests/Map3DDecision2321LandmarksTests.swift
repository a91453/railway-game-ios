import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2321: the Yingge Ceramics Museum, the Lover's Bridge at Tamsui,
/// Gongtian Temple at Baishatun with its gateway, and the brewery at Suita,
/// from the studio's models: each where it was surveyed; its footings in the
/// drawn ground and its floors clear of it wherever the game began; the
/// streets under the gateway and the bridge with room for a lorry; of the
/// real buildings only its own not drawn again, no tree or lamp of the map's
/// in it; clear of the real lines beside it; its light after dark on its
/// lines and windows.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2321LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid

    private static let museum = Sites.Site(landmark: Map3DYinggeCeramicsMuseum.registration, origin: (24.949306, 121.352028), middle: [-0.63, 0.52],
                                           triangles: (4_422, 1_598), floor: 0)
    private static let bridge = Sites.Site(landmark: Map3DTamsuiLoversBridge.registration, origin: (25.1831, 121.4108), middle: [3.36, 3.85],
                                           triangles: (5_980, 2_592), floor: 0)
    private static let temple = Sites.Site(landmark: Map3DBaishatunGongtianTemple.registration, origin: (24.57145065, 120.709211225), middle: .zero,
                                           triangles: (5_334, 2_274), floor: 0)
    private static let gate = Sites.Site(landmark: Map3DBaishatunGongtianGate.registration, origin: (24.569069375, 120.711656275), middle: .zero,
                                         triangles: (662, 292), floor: 0)
    private static let brewery = Sites.Site(landmark: Map3DSuitaBrewery.registration, origin: (34.76199418377283, 135.5195498301261), middle: .zero,
                                            triangles: (5_544, 2_448), floor: 0)
    private static let taiwans = [museum, bridge, temple, gate]
    private static let sites = taiwans + [brewery]

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin (within the half
    /// metre the registry allows one that was not moved), so each stands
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
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: site.middle == .zero ? 0.34 : 0.01, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on (and from
    /// each of Kansai's six beginnings), no footing is in the air and the
    /// ground is over no floor, step or paving.
    func testTheyStandOnTheGround() throws {
        for site in Self.sites {
            let landmark = site.landmark, half = landmark.size
            let step: Float = half.x > 200 ? 2 : half.x < 20 ? 0.25 : 1
            var spots: [(x: Float, y: Float, foot: Float?, floor: Float)] = []
            let panes = [true, false].flatMap { landmark.model(full: $0).vertices.filter(\.isWindow) }
            for body in [true, false].map({ Solid(landmark.model(full: $0)) }) {
                for x in stride(from: -half.x / 2 - 0.2, to: half.x / 2 + 0.4, by: step) {
                    for y in stride(from: -half.y / 2 - 0.2, to: half.y / 2 + 0.4, by: step) {
                        guard let found = Self.lowest(body, x, y) else { continue }
                        // A footing goes down to its foot; an eave does not.
                        spots.append((x, y, found.bottom < 0.1 ? found.bottom : nil, found.top))
                    }
                }
            }
            var middle: (Float, Float) = (.infinity, -.infinity), feet = Set<Float>()
            var buried = Float.infinity, bare: (Float, Float) = (0, 0), over = -Float.infinity, worst: (Float, Float) = (0, 0), low = Float.infinity, high = -Float.infinity, covered = -Float.infinity
            for step in 0..<(landmark.map == "taiwan" ? 64 : 6) {
                let builder = landmark.map == "taiwan" ? try Sites.scene(site, east: Double(step % 8) * 8, north: Double(step / 8) * 8).builder
                    : try Self.kansai(site, start: step)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle = (min(middle.0, own), max(middle.1, own))
                feet.insert(foot)
                for spot in spots {
                    let ground = builder.steadyGround(x: spot.x, z: -spot.y) - foot
                    (low, high) = (min(low, ground - landmark.sink), max(high, ground - landmark.sink))
                    if let bottom = spot.foot, ground - bottom < buried { (buried, bare) = (ground - bottom, (spot.x, spot.y)) }
                    if ground - spot.floor > over { (over, worst) = (ground - spot.floor, (spot.x, spot.y)) }
                }
                for pane in panes { covered = max(covered, builder.steadyGround(x: pane.x, z: -pane.y) - foot - pane.z) }
            }
            print("DECISION-2321 \(landmark.id): \(spots.count) spots; the ground at its middle \(middle.0) to \(middle.1) m, under it \(low) to \(high) m over the studio's 0; its foot at \(feet.min()!) to \(feet.max()!) m, \(buried) m or more in the ground (at \(bare)); the ground \(over) m over its floors (at \(worst)), \(covered) m over its panes")
            let deep: [String: Float] = [Self.museum.landmark.id: 1.1, Self.bridge.landmark.id: 2.99, Self.temple.landmark.id: 1.5,
                                         Self.gate.landmark.id: 1.5, Self.brewery.landmark.id: 4.1]
            XCTAssertGreaterThan(buried, try XCTUnwrap(deep[landmark.id]), "\(landmark.id): a footing in the air at \(bare)")
            XCTAssertLessThan(over, landmark.id == Self.bridge.landmark.id ? 0 : -0.1, "\(landmark.id): the ground over its floor at \(worst)")
            XCTAssertLessThan(covered, -0.1, "\(landmark.id): the ground over its windows")
            // Level with the harbour's water whichever the beginning, as its
            // southern stairs are to the shops' roof.
            if landmark.id == Self.bridge.landmark.id {
                XCTAssertEqual(try XCTUnwrap(feet.min()), -3, accuracy: 0.001)
                XCTAssertEqual(try XCTUnwrap(feet.max()), -3, accuracy: 0.001)
                XCTAssertEqual(max(abs(low), abs(high)), 0, accuracy: 0.001, "its ground is not level")
            }
        }
    }

    /// The streets for cars: none through a wall, a column or a stair, from
    /// the road's height to a lorry's; under the gateway's lintel and the
    /// bridge's southern stairs that much room or more.
    func testTheStreetsAreClear() throws {
        for site in Self.sites {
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
                                if above - ground < 4.6 || [0.5, 2.5, 4.5].contains(where: { body.holds(p.x, -p.z, ground + $0) }) {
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
            print("DECISION-2321 \(id): of \(streets) stretches of street, under it \(under.sorted()) with \(room) m of room; in the way \(touching)")
            XCTAssertGreaterThan(streets, 3, id)
            XCTAssertEqual(under, id == Self.gate.landmark.id ? ["minor"] : id == Self.bridge.landmark.id ? ["service"] : [], id)
            if !under.isEmpty { XCTAssertGreaterThan(room, 5.8, id) }
            XCTAssertEqual(touching, [:], "\(id): a street through it")
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// the others is in it.
    func testTheirNeighboursAreDrawn() throws {
        for site in Self.taiwans {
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
            print("DECISION-2321 \(id): not drawn \(gone.count), \(partly) of them mostly outside it \(gone); \(stays.count) drawn within \(reach) m, with a corner in it \(within); keeps not there \(lost)")
            let own = [Self.museum.landmark.id: 2, Self.temple.landmark.id: 1, Self.gate.landmark.id: 1]
            let neighbours = [Self.museum.landmark.id: 14, Self.bridge.landmark.id: 2, Self.temple.landmark.id: 20, Self.gate.landmark.id: 5]
            XCTAssertEqual(gone.count, own[id] ?? 0, "\(id): \(gone)")
            XCTAssertEqual(partly, 0, "\(id): a neighbour not drawn: \(gone)")
            XCTAssertGreaterThanOrEqual(stays.count, try XCTUnwrap(neighbours[id]), id)
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            XCTAssertEqual(lost.count, 0, "\(id): \(lost)")
        }
    }

    /// The Lover's Bridge comes down onto the roof of the boardwalk's shops
    /// as the map draws them, wherever the game began: its landing within a
    /// kerb's height of it.
    func testTheBridgeMeetsTheShopsRoof() throws {
        let landmark = Self.bridge.landmark, spot = try XCTUnwrap(landmark.keeps.first)
        var steps: [Float] = []
        for step in stride(from: 0, to: 64, by: 7) {
            var (builder, frame) = try Sites.scene(Self.bridge, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
            let origin = SIMD2(builder.originX, builder.originY)
            let shops = Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings.filter { building in
                let ring = (building.rings.first ?? []).map { builder.point(x: $0.x, y: $0.y, height: 0) }
                return ring.count >= 3 && Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0, of: ring)
            }
            XCTAssertEqual(shops.count, 1, "the shops from \(origin)")
            var alone = builder
            alone.meshes = [:]
            alone.nearMeshes = [:]
            _ = alone.addFootprints(Map3DFootprints(buildings: shops), clearOf: [], takenBy: [])
            let roof = try XCTUnwrap((alone.meshes.values.flatMap(\.vertices) + alone.nearMeshes.values.flatMap(\.vertices)).map(\.y).max())
            // The landing is 3.40 m over the studio's 0.
            steps.append(max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) + 3.40 - roof)
        }
        print("DECISION-2321 \(landmark.id): its southern landing \(steps.min()!) to \(steps.max()!) m over the shops' roof")
        XCTAssertLessThan(try XCTUnwrap(steps.map(abs).max()), 0.25)
    }

    /// The brewery from each of Kansai's beginnings, and its neighbours there.
    func testTheBreweryOnKansaisMap() throws {
        let site = Checks.Site(landmark: Self.brewery.landmark, origin: Self.brewery.origin, shift: (0, 0), faces: Self.brewery.triangles,
                               box: [-119.45, 119.45, -117.13, 117.14], foot: 3.33, covered: 0, bare: 0, own: 5, neighbours: 110)
        try Checks.checkModels([site])
        try Checks.checkGround(site, of: nil)
        try Checks.checkMap(site)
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
            print("DECISION-2321 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and the
    /// real lines beside it, laid where they run, leave it standing.
    func testTheTrackKeepsClear() throws {
        let taiwan = try TRADemoTests.railways(), kansai = try KansaiRailwaysTests.railways()
        for site in Self.sites {
            let id = site.landmark.id
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                let (scene, frame) = try Sites.scene(site)
                var crossed = scene
                let reach = Int(site.landmark.size.x / 2) + 60
                crossed.state.track.trackLines = [(stride(from: -reach, through: reach, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(id), stands, "\(id) \(kind)")
            }
            let (scene, frame) = try Sites.scene(site)
            var builder = scene
            let points = Set(site.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) })
            var nearest: [String: Float] = [:]
            for line in (site.landmark.map == "taiwan" ? taiwan : kansai).lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) where Map3DScene.Builder.distance(.zero, a, b) < 1_500 {
                    let away = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, away)
                    let steps = max(1, Int(((b - a).length / 2).rounded(.up)))
                    builder.state.track.trackLines.append(((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, .surface))
                }
            }
            print("DECISION-2321 \(id): the real lines within 1.5 km, metres from it: \(nearest.sorted { $0.value < $1.value }.map { "\($0.key) \($0.value)" })")
            let clear: [String: (line: String, metres: Float)] = [
                Self.museum.landmark.id: ("sanying|LB", 200), Self.bridge.landmark.id: ("ntdlrt|VB", 650), Self.temple.landmark.id: ("tra_sched|海線", 220),
                Self.gate.landmark.id: ("tra_sched|海線", 85), Self.brewery.landmark.id: ("jrwest|HRK", 40),
            ]
            let closest = try XCTUnwrap(nearest.min { $0.value < $1.value }), wanted = try XCTUnwrap(clear[id])
            XCTAssertEqual(closest.key, wanted.line, id)
            XCTAssertGreaterThan(closest.value, wanted.metres, id)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), "\(id): a real line takes it away")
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
                print("DECISION-2321 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit + glass, 0, name)
                XCTAssertLessThan(lit, 0.3, name)
            }
        }
    }

    // MARK: -

    /// The solid that stands on the ground at a point, seen from below: its
    /// bottom and its top, metres over the foot, whatever is over it (a roof,
    /// a bridge) left out.
    private static func lowest(_ body: Map3DLevel1Batch4LandmarksTests.Solid, _ x: Float, _ y: Float) -> (bottom: Float, top: Float)? {
        var depth = 0, bottom: Float?, top: Float?
        for crossing in body.crossings(x, y).sorted(by: { ($0.height, $0.up ? 1 : 0) < ($1.height, $1.up ? 1 : 0) }) {
            if crossing.up {
                depth -= 1
                if depth == 0 { top = crossing.height }
            } else {
                if depth == 0, let top, crossing.height - top > 0.03 { break }
                if bottom == nil { bottom = crossing.height }
                depth += 1
            }
        }
        guard let bottom, let top else { return nil }
        return (bottom, top)
    }

    /// The scene round `site` from one of Kansai's beginnings, its ground as
    /// the map draws it.
    private static func kansai(_ site: Sites.Site, start: Int) throws -> Map3DScene.Builder {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        XCTAssertEqual(ground.layout.starts.count, 6)
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return builder
    }
}
