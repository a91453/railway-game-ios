import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2340: the National Museum of Natural Science and the 921
/// Earthquake Museum in Taichung and the Tropic of Cancer marker at Ruisui,
/// from the studio's models: each where it was surveyed; its footings in the
/// drawn ground and its floors clear of it wherever the game began; the
/// Botanical Garden's conservatory on its ground as before; no street
/// through a wall; of the real buildings only their own not drawn again, no
/// tree or lamp of the map's in them; clear of the real lines beside them;
/// their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2340LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests

    private static let museum = Sites.Site(landmark: Map3DNMNSMainHall.registration, origin: (24.1573, 120.6661), middle: [15.89, -33.63],
                                           triangles: (8_496, 3_816), floor: 0)
    private static let quake = Sites.Site(landmark: Map3DEarthquakeMuseum921.registration, origin: (24.0425633, 120.6987393), middle: .zero,
                                          triangles: (8_948, 3_638), floor: 0)
    private static let marker = Sites.Site(landmark: Map3DRuisuiTropicMarker.registration, origin: (23.4655, 121.357833), middle: [4.60, -6.30],
                                           triangles: (2_588, 1_064), floor: 0)
    private static let sites = [museum, quake, marker]

    // MARK: - Read-only shared scenes, tiles and spatial indices (decision 2472)

    private struct SceneKey: Hashable, Sendable {
        let id: String
        let east: Int
        let north: Int
    }

    /// Read-only bundle transferred from worker thread to `@MainActor` cache
    /// once built; callers always mutate a local value copy of `builder`.
    struct SiteScene: @unchecked Sendable {
        let builder: Map3DScene.Builder
        let frame: RealWorldFrame
    }

    private struct SolidKey: Hashable, Sendable {
        let id: String
        let full: Bool
    }

    private static var sharedWater: WaterGrid?
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?
    private static var sharedScenes: [SceneKey: SiteScene] = [:]
    private static var sharedSolids: [SolidKey: FastSolid] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedWater = nil
            sharedBaseMap = nil
            sharedFootprints = nil
            sharedScenes = [:]
            sharedSolids = [:]
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func waterGrid() throws -> WaterGrid {
        if let sharedWater { return sharedWater }
        let url = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")
        let loaded = try WaterGrid(data: Data(contentsOf: url))
        sharedWater = loaded
        return loaded
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let sharedBaseMap { return sharedBaseMap }
        let url = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles")
        let loaded = try BaseMapTiles(data: Data(contentsOf: url, options: .alwaysMapped))
        sharedBaseMap = loaded
        return loaded
    }

    private static func footprintTiles() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let url = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_buildings.pmtiles")
        let loaded = try FootprintTiles(data: Data(contentsOf: url, options: .alwaysMapped))
        sharedFootprints = loaded
        return loaded
    }

    private static func solid(for landmark: Map3DLandmarkRegistration, full: Bool) -> FastSolid {
        let key = SolidKey(id: landmark.id, full: full)
        if let cached = sharedSolids[key] { return cached }
        let built = FastSolid(landmark.model(full: full))
        sharedSolids[key] = built
        return built
    }

    private static func ensureScenes(_ requests: [(landmark: Map3DLandmarkRegistration, east: Int, north: Int)]) throws -> [SiteScene] {
        let water = try waterGrid(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var uniqueMissing: [(key: SceneKey, landmark: Map3DLandmarkRegistration)] = []
        var seen = Set<SceneKey>()
        for req in requests {
            let key = SceneKey(id: req.landmark.id, east: req.east, north: req.north)
            if sharedScenes[key] == nil, seen.insert(key).inserted {
                uniqueMissing.append((key, req.landmark))
            }
        }
        if !uniqueMissing.isEmpty {
            let missing = uniqueMissing
            let built = try parallel(missing.count) { index -> (SceneKey, SiteScene) in
                let item = missing[index]
                let scene = try Self.buildSiteScene(landmark: item.landmark, east: Double(item.key.east), north: Double(item.key.north),
                                                    water: water, heights: heights)
                return (item.key, scene)
            }
            for (key, scene) in built { sharedScenes[key] = scene }
        }
        return requests.map { sharedScenes[SceneKey(id: $0.landmark.id, east: $0.east, north: $0.north)]! }
    }

    private static func originScenes() throws -> [SiteScene] {
        try ensureScenes(sites.map { ($0.landmark, 0, 0) })
    }

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        let origins = try Self.originScenes()
        for (site, scene) in zip(Self.sites, origins) {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "taiwan", id)
            let at = scene.frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = scene.builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.05, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.05, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.01, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on: no footing
    /// in the air, the science museum level at the conservatory's 93 m.
    func testTheyStandOnTheGround() throws {
        struct FootSpot: Sendable { let x, y, bottom: Float }
        struct StepReport: Sendable {
            let siteIndex: Int
            let step: Int
            let own: Float
            let foot: Float
            let low: Float
            let bare: (Float, Float)
        }

        let water = try Self.waterGrid(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let landmarks = Self.sites.map(\.landmark)
        let solids: [(near: FastSolid, far: FastSolid)] = landmarks.map { (Self.solid(for: $0, full: true), Self.solid(for: $0, full: false)) }
        let cachedOrigins = try Self.ensureScenes(landmarks.flatMap { landmark in
            [(landmark, 0, 0), (landmark, 24, 40), (landmark, 48, 16)]
        })
        let prebuilt: [SceneKey: SiteScene] = Dictionary(uniqueKeysWithValues: landmarks.enumerated().flatMap { i, landmark in
            [
                (SceneKey(id: landmark.id, east: 0, north: 0), cachedOrigins[i * 3]),
                (SceneKey(id: landmark.id, east: 24, north: 40), cachedOrigins[i * 3 + 1]),
                (SceneKey(id: landmark.id, east: 48, north: 16), cachedOrigins[i * 3 + 2]),
            ]
        })

        // Collect feet once per site; deduplicating (x, y) while keeping the
        // larger bottom preserves exact minimum depth and tie-breaking order.
        let siteFeet: [(count: Int, spots: [FootSpot])] = try Self.parallel(landmarks.count) { index in
            let landmark = landmarks[index], half = landmark.size, step: Float = half.x < 20 ? 0.25 : 2
            let (near, far) = solids[index]
            var count = 0, primary: [FootSpot] = [], farOnlyOrHigher: [FootSpot] = []
            for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: step) {
                for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: step) {
                    let n = near.minHeight(x, y).flatMap { $0 < 0.1 ? $0 : nil }
                    let f = far.minHeight(x, y).flatMap { $0 < 0.1 ? $0 : nil }
                    if n != nil { count += 1 }
                    if f != nil { count += 1 }
                    switch (n, f) {
                    case let (nv?, fv?):
                        if fv > nv { farOnlyOrHigher.append(FootSpot(x: x, y: y, bottom: fv)) }
                        else { primary.append(FootSpot(x: x, y: y, bottom: nv)) }
                    case let (nv?, nil):
                        primary.append(FootSpot(x: x, y: y, bottom: nv))
                    case let (nil, fv?):
                        farOnlyOrHigher.append(FootSpot(x: x, y: y, bottom: fv))
                    case (nil, nil):
                        break
                    }
                }
            }
            return (count, primary + farOnlyOrHigher)
        }

        let jobs: [(siteIndex: Int, step: Int)] = landmarks.indices.flatMap { i in (0..<64).map { (i, $0) } }
        let reports = try Self.parallel(jobs.count) { jobIndex -> StepReport in
            let (siteIndex, step) = jobs[jobIndex]
            let landmark = landmarks[siteIndex], east = (step % 8) * 8, north = (step / 8) * 8
            let key = SceneKey(id: landmark.id, east: east, north: north)
            let scene: SiteScene
            if let existing = prebuilt[key] {
                scene = existing
            } else {
                scene = try Self.buildSiteScene(landmark: landmark, east: Double(east), north: Double(north),
                                                water: water, heights: heights)
            }
            let builder = scene.builder
            let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
            var low = Float.infinity, bare: (Float, Float) = (0, 0)
            for spot in siteFeet[siteIndex].spots {
                let buried = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                if buried < low { (low, bare) = (buried, (spot.x, spot.y)) }
            }
            return StepReport(siteIndex: siteIndex, step: step, own: own, foot: foot, low: low, bare: bare)
        }

        let bySite = Dictionary(grouping: reports, by: \.siteIndex)
        let deep: [String: Float] = [Self.museum.landmark.id: 0.09, Self.quake.landmark.id: 3, Self.marker.landmark.id: 1.4]
        for (siteIndex, site) in Self.sites.enumerated() {
            let landmark = site.landmark
            var middle: (Float, Float) = (.infinity, -.infinity), low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            for entry in (bySite[siteIndex] ?? []).sorted(by: { $0.step < $1.step }) {
                middle = (min(middle.0, entry.own), max(middle.1, entry.own))
                foots.insert(entry.foot)
                if entry.low < low { (low, bare) = (entry.low, entry.bare) }
            }
            let feetCount = siteFeet[siteIndex].count
            print("DECISION-2340 \(landmark.id): \(feetCount) footings; the ground at its middle \(middle.0) to \(middle.1) m, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feetCount, 1_000, landmark.id)
            XCTAssertGreaterThan(low, try XCTUnwrap(deep[landmark.id]), "\(landmark.id): a footing in the air at \(bare)")
            if landmark.id == Self.museum.landmark.id {
                XCTAssertEqual(middle.0, 93, accuracy: 0.01)
                XCTAssertEqual(middle.1, 93, accuracy: 0.01)
            }
        }
    }

    struct LaidGroundBodyReport: Sendable {
        let name: String
        let spots: Int
        let over: Float
        let worst: (Float, Float)
        let bare: [(Float, Float)]
        let holes: [(Float, Float)]
    }

    struct LaidGroundOffsetReport: Sendable {
        let landmarkID: String
        let hasTerraces: Bool
        let east: Double
        let north: Double
        let terraceStands: Bool?
        let addedLandmark: Bool
        let bodies: [LaidGroundBodyReport]
    }

    struct PrecinctStreetReport: Sendable {
        let id: String
        let streets: Int
        let room: Float
        let under: Set<String>
        let touching: [String: Float]
    }

    nonisolated static func inspectLaidGround(
        landmarks: [Map3DLandmarkRegistration], offsets: [(Int, Int)],
        solids: [(near: FastSolid, far: FastSolid)], scenes: [SiteScene],
        pitch: @escaping @Sendable (Float) -> Float
    ) throws -> [LaidGroundOffsetReport] {
        struct Sample: Sendable {
            let x, y: Float
            let nearHighest: Float?
            let farHighest: Float?
            let hasTerrace, nearBare, farBare: Bool
        }
        let grids: [[Sample]] = try parallel(landmarks.count) { index in
            let landmark = landmarks[index], half = landmark.size, step = pitch(half.x), (near, far) = solids[index]
            var samples: [Sample] = []
            for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: step) {
                for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: step) {
                    let terrace = landmark.terraces.last { $0.holds(x: x, y: y) }
                    let nh = near.maxHeight(x, y), fh = far.maxHeight(x, y)
                    let cutFloor = terrace.flatMap { $0.surface == nil ? $0.floor(x: x, y: y) - 0.02 : nil }
                    samples.append(Sample(x: x, y: y, nearHighest: nh, farHighest: fh, hasTerrace: terrace != nil,
                                          nearBare: cutFloor.map { nh == nil || nh! < $0 } ?? false,
                                          farBare: cutFloor.map { fh == nil || fh! < $0 } ?? false))
                }
            }
            return samples
        }
        return try parallel(landmarks.count * offsets.count) { jobIndex -> LaidGroundOffsetReport in
            let siteIndex = jobIndex / offsets.count, offsetIndex = jobIndex % offsets.count
            let landmark = landmarks[siteIndex], half = landmark.size, (east, north) = offsets[offsetIndex]
            let scene = scenes[jobIndex]
            var builder = scene.builder
            builder.shared = Map3DSharedBuild()
            builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: scene.frame)
            let terraceStands = builder.state.terraces.stands[landmark.id]
            let added = builder.addHongKongLandmarks(frame: scene.frame).contains(landmark.id)
            let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            let laid = FastTops(meshes: builder.nearMeshes.values, limitX: half.x / 2 + 40, limitZ: half.y / 2 + 40)

            var nSpots = 0, nOver = -Float.infinity, nWorst: (Float, Float) = (0, 0), nBare: [(Float, Float)] = [], nHoles: [(Float, Float)] = []
            var fSpots = 0, fOver = -Float.infinity, fWorst: (Float, Float) = (0, 0), fBare: [(Float, Float)] = [], fHoles: [(Float, Float)] = []
            for s in grids[siteIndex] {
                let ground = laid.maxHeight(s.x, -s.y).map { $0 - foot }
                if let nh = s.nearHighest {
                    nSpots += 1
                    if let ground, ground - nh > nOver { (nOver, nWorst) = (ground - nh, (s.x, s.y)) }
                    if s.nearBare { nBare.append((s.x, s.y)) }
                } else if s.hasTerrace { if s.nearBare { nBare.append((s.x, s.y)) } } else if ground == nil { nHoles.append((s.x, s.y)) }
                if let fh = s.farHighest {
                    fSpots += 1
                    if let ground, ground - fh > fOver { (fOver, fWorst) = (ground - fh, (s.x, s.y)) }
                    if s.farBare { fBare.append((s.x, s.y)) }
                } else if s.hasTerrace { if s.farBare { fBare.append((s.x, s.y)) } } else if ground == nil { fHoles.append((s.x, s.y)) }
            }
            return LaidGroundOffsetReport(
                landmarkID: landmark.id, hasTerraces: !landmark.terraces.isEmpty, east: Double(east), north: Double(north),
                terraceStands: terraceStands, addedLandmark: added,
                bodies: [LaidGroundBodyReport(name: "near", spots: nSpots, over: nOver, worst: nWorst, bare: nBare, holes: nHoles),
                         LaidGroundBodyReport(name: "far", spots: fSpots, over: fOver, worst: fWorst, bare: fBare, holes: fHoles)]
            )
        }
    }

    nonisolated static func inspectPrecinctStreets(
        landmarks: [Map3DLandmarkRegistration], origins: [SiteScene],
        solids: [[FastSolid]], tiles: BaseMapTiles, clearance: Float
    ) throws -> [PrecinctStreetReport] {
        try parallel(landmarks.count) { index -> PrecinctStreetReport in
            let landmark = landmarks[index], id = landmark.id, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
            let scene = origins[index], builder = scene.builder, bodies = solids[index]
            let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            let map = Map3DBaseMap(tiles: tiles, frame: scene.frame, region: builder.region, originX: builder.originX, originY: builder.originY)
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
                            let px = p.x, py = -p.z
                            guard bodies.contains(where: { $0.mayHit(px, py) }) else { continue }
                            var cachedGround: Float?
                            for body in bodies where body.mayHit(px, py) {
                                let ground = cachedGround ?? { let g = builder.steadyGround(x: p.x, z: p.z) - foot; cachedGround = g; return g }()
                                guard let hit = body.streetHit(px, py, ground: ground, clearance: clearance) else { continue }
                                under.insert("\(road.kind)")
                                if hit.blocked {
                                    let key = "\(road.kind) near \(Int(p.x)) \(Int(-p.z))"
                                    touching[key] = max(touching[key] ?? 0, half * (1 - abs(Float(across)) / 10))
                                } else { room = min(room, hit.above - ground) }
                            }
                        }
                    }
                }
            }
            return PrecinctStreetReport(id: id, streets: streets, room: room, under: under, touching: touching)
        }
    }

    /// The ground as the map lays it, from several beginnings: none over a
    /// floor, a court or a step, no hole beside them, nothing cut away with
    /// nothing over it.
    func testTheLaidGround() throws {
        let offsets: [(Int, Int)] = [(0, 0), (24, 40), (48, 16)]
        let landmarks = Self.sites.map(\.landmark)
        let solids: [(near: FastSolid, far: FastSolid)] = landmarks.map { (Self.solid(for: $0, full: true), Self.solid(for: $0, full: false)) }
        let scenes = try Self.ensureScenes(landmarks.flatMap { landmark in offsets.map { (landmark, $0.0, $0.1) } })
        let reports = try Self.inspectLaidGround(landmarks: landmarks, offsets: offsets, solids: solids, scenes: scenes) { $0 < 20 ? 0.37 : 1.7 }
        for report in reports {
            XCTAssertEqual(report.terraceStands, true, report.landmarkID)
            XCTAssertTrue(report.addedLandmark, report.landmarkID)
            for body in report.bodies {
                print("DECISION-2340 \(report.landmarkID) from \(report.east) \(report.north) \(body.name): \(body.spots) spots, the laid ground \(body.over) m over their floors at \(body.worst); \(body.bare.count) bare \(body.bare.prefix(4)), \(body.holes.count) holes \(body.holes.prefix(4))")
                XCTAssertGreaterThan(body.spots, 1_000, report.landmarkID)
                XCTAssertLessThan(body.over, 0, "\(report.landmarkID) \(body.name): the laid ground at \(body.worst)")
                XCTAssertEqual(body.bare.count, 0, "\(report.landmarkID) \(body.name): cut with nothing over it")
                XCTAssertEqual(body.holes.count, 0, "\(report.landmarkID) \(body.name): no ground")
            }
        }
    }

    /// The Botanical Garden's conservatory, 60 m from the science museum, on
    /// its own level ground as before, wherever the game began.
    func testTheConservatorysGroundStays() throws {
        let landmark = Map3DNMNSRainforestConservatory.registration, half = landmark.size
        let water = try Self.waterGrid(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let ranges = try Self.parallel(64) { step -> (low: Float, high: Float) in
            let scene = try Self.buildSiteScene(landmark: landmark, east: Double(step % 8) * 8, north: Double(step / 8) * 8,
                                                water: water, heights: heights)
            var low = Float.infinity, high = -Float.infinity
            for x in stride(from: -half.x / 2, through: half.x / 2, by: 2) {
                for y in stride(from: -half.y / 2, through: half.y / 2, by: 2) {
                    let ground = scene.builder.steadyGround(x: x, z: -y)
                    (low, high) = (min(low, ground), max(high, ground))
                }
            }
            return (low, high)
        }
        let low = ranges.map(\.low).min() ?? .infinity, high = ranges.map(\.high).max() ?? -.infinity
        print("DECISION-2340 the conservatory's ground: \(low) to \(high) m")
        XCTAssertEqual(low, 93, accuracy: 0.01)
        XCTAssertEqual(high, 93, accuracy: 0.01)
    }

    /// The streets for cars: none through a wall, a column or a stair, from
    /// the road's height to a lorry's; under the gateway's lintel and the
    /// bridge's southern stairs that much room or more.
    func testTheStreetsAreClear() throws {
        let landmarks = Self.sites.map(\.landmark)
        let origins = try Self.originScenes()
        let tiles = try Self.baseMapTiles()
        let solids: [[FastSolid]] = landmarks.map { [Self.solid(for: $0, full: true), Self.solid(for: $0, full: false)] }
        let reports = try Self.inspectPrecinctStreets(landmarks: landmarks, origins: origins, solids: solids, tiles: tiles, clearance: 4.6)
        for report in reports {
            print("DECISION-2340 \(report.id): of \(report.streets) stretches of street, under it \(report.under.sorted()) with \(report.room) m of room; in the way \(report.touching)")
            XCTAssertGreaterThan(report.streets, 3, report.id)
            XCTAssertEqual(report.under, [], report.id)
            if !report.under.isEmpty { XCTAssertGreaterThan(report.room, 5.8, report.id) }
            XCTAssertEqual(report.touching, [:], "\(report.id): a street through it")
        }
    }

    struct PrecinctNeighbourReport: Sendable {
        let id: String
        let reach: Float
        let addedLandmark: Bool
        let gone: [String]
        let partly: Int
        let staysCount: Int
        let within: [String]
        let lostCount: Int
        let lostLog: String
    }

    nonisolated static func inspectPrecinctNeighbours(
        landmarks: [Map3DLandmarkRegistration], origins: [SiteScene],
        bodies: [FastSolid], footprints: FootprintTiles, cornerInset: Float = 0
    ) throws -> [PrecinctNeighbourReport] {
        try parallel(landmarks.count) { index -> PrecinctNeighbourReport in
            let landmark = landmarks[index], id = landmark.id, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
            let scene = origins[index], body = bodies[index]
            var builder = scene.builder
            builder.shared = Map3DSharedBuild()
            var bare = builder
            bare.target = .near
            let added = builder.addHongKongLandmarks(frame: scene.frame).contains(id)
            builder.target = .near
            let placed = Self.triangles(builder), bareCount = Self.triangles(bare)
            var gone: [String] = [], partly = 0, stays: [(middle: SIMD2<Float>, ring: [Map3DPoint], corners: Int)] = []
            for building in Map3DFootprints(tiles: footprints, frame: scene.frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(before) > bareCount else { continue }
                guard Self.triangles(alone) > placed else {
                    let xs = ring.map(\.x), zs = ring.map(\.z)
                    var spots = 0, on = 0
                    for x in stride(from: try XCTUnwrap(xs.min()) + 0.5, to: try XCTUnwrap(xs.max()), by: 1) {
                        for z in stride(from: try XCTUnwrap(zs.min()) + 0.5, to: try XCTUnwrap(zs.max()), by: 1)
                        where Map3DScene.Builder.comes(Map3DPoint(x, 0, z), within: 0, of: ring) {
                            spots += 1
                            if body.hasCrossing(x, -z) { on += 1 }
                        }
                    }
                    if Float(on) / Float(max(spots, 1)) < 0.6 { partly += 1 }
                    gone.append("(\(middle.x), \(-middle.z)) \(on) of \(spots) m²")
                    continue
                }
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter { corner in
                    let p = cornerInset == 0 ? corner : corner + (middle - corner) * cornerInset
                    return body.hasCrossing(p.x, -p.z)
                }.count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            let lost = landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0.ring) } }
            return PrecinctNeighbourReport(id: id, reach: reach, addedLandmark: added, gone: gone, partly: partly,
                                           staysCount: stays.count, within: within, lostCount: lost.count, lostLog: "\(lost)")
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// the others is in it.
    func testTheirNeighboursAreDrawn() throws {
        let landmarks = Self.sites.map(\.landmark)
        let origins = try Self.originScenes()
        let footprints = try Self.footprintTiles()
        let bodies = landmarks.map { Self.solid(for: $0, full: true) }
        let reports = try Self.inspectPrecinctNeighbours(landmarks: landmarks, origins: origins, bodies: bodies, footprints: footprints)

        let own = [Self.museum.landmark.id: 23, Self.quake.landmark.id: 18, Self.marker.landmark.id: 1]
        let neighbours = [Self.museum.landmark.id: 60, Self.quake.landmark.id: 40, Self.marker.landmark.id: 2]
        let wider = [Self.museum.landmark.id: 3, Self.marker.landmark.id: 1]
        for report in reports {
            XCTAssertTrue(report.addedLandmark, report.id)
            print("DECISION-2340 \(report.id): not drawn \(report.gone.count), \(report.partly) of them mostly outside it \(report.gone); \(report.staysCount) drawn within \(report.reach) m, with a corner in it \(report.within); keeps not there \(report.lostLog)")
            XCTAssertEqual(report.gone.count, own[report.id] ?? 0, "\(report.id): \(report.gone)")
            // The map draws their halls in more pieces than the survey's 9, 10
            // and 1, some a little wider than the model: three at the edges
            // of the museum's western halls, and the plaza at Ruisui.
            XCTAssertEqual(report.partly, wider[report.id] ?? 0, "\(report.id): a neighbour not drawn: \(report.gone)")
            XCTAssertGreaterThanOrEqual(report.staysCount, try XCTUnwrap(neighbours[report.id]), report.id)
            XCTAssertEqual(report.within, [], "\(report.id): a neighbour in it")
            XCTAssertEqual(report.lostCount, 0, "\(report.id): \(report.lostLog)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        struct PropReport: Sendable {
            let id: String
            let propCount: Int
            let standing: [Map3DPoint]
        }

        let landmarks = Self.sites.map(\.landmark)
        let origins = try Self.originScenes()
        let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let baseTiles = try Self.baseMapTiles()
        let bodies = landmarks.map { Self.solid(for: $0, full: true) }
        let reports = try Self.parallel(landmarks.count) { index -> PropReport in
            let landmark = landmarks[index], builder = origins[index].builder, body = bodies[index]
            let half = Double(max(landmark.size.x, landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half,
                                     maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: baseTiles, cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { body.hasCrossing($0.x, -$0.z) }
            return PropReport(id: landmark.id, propCount: props.count, standing: standing)
        }
        for report in reports {
            print("DECISION-2340 \(report.id): \(report.propCount) props round it, \(report.standing.count) in it \(report.standing.prefix(5))")
            XCTAssertTrue(report.standing.isEmpty, "\(report.id): \(report.standing)")
            XCTAssertFalse(report.propCount == 0, "\(report.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line for sale comes near enough to any to move its ground.
    func testTheTrackKeepsClear() throws {
        let railways = try TRADemoTests.railways()
        let origins = try Self.originScenes()
        for (site, scene) in zip(Self.sites, origins) {
            let id = site.landmark.id
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = scene.builder
                let reach = Int(site.landmark.size.x / 2) + 60
                crossed.state.track.trackLines = [(stride(from: -reach, through: reach, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: scene.frame).contains(id), stands, "\(id) \(kind)")
            }
            let builder = scene.builder, frame = scene.frame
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
            print("DECISION-2340 \(id): the nearest real lines, metres from its middle: \(nearest.sorted { $0.value < $1.value }.prefix(4).map { "\($0.key) \($0.value)" })")
            XCTAssertGreaterThan(closest.value, hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 600, "\(id): \(closest)")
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
                print("DECISION-2340 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit + glass, 0, name)
                XCTAssertLessThan(lit, 0.3, name)
            }
        }
    }

    // MARK: -

    /// Exact nonisolated Taiwan counterpart of ``Map3DFerryTerminalsAndHuisTenBoschTests/scene(_:east:north:)``.
    nonisolated static func buildSiteScene(
        landmark: Map3DLandmarkRegistration, east: Double, north: Double, water: WaterGrid, heights: HeightGrid?
    ) throws -> SiteScene {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = GameWorld.newGame(anchor: anchor, land: [], water: water.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: heights)
        builder.state.water.grid = water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return SiteScene(builder: builder, frame: frame)
    }

    nonisolated private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    /// Bit-exact spatial index over a landmark mesh's horizontal projection,
    /// matching ``Map3DLevel1Batch4LandmarksTests/Solid`` without per-query
    /// heap allocations.
    struct FastSolid: Sendable {
        struct Tri: Sendable {
            let minX, maxX, minY, maxY: Float
            let ax, ay, az, dx1, dy1, dz1, dx2, dy2, dz2, area: Float
        }

        let minX, maxX, minY, maxY: Float
        private let cells: [SIMD2<Int32>: [Tri]]

        init(_ model: LandmarkMesh) {
            var loX = Float.infinity, hiX = -Float.infinity, loY = Float.infinity, hiY = -Float.infinity
            var grid: [SIMD2<Int32>: [Tri]] = [:]
            if model.indices.count >= 3 {
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
                    let dx1 = b.x - a.x, dy1 = b.y - a.y, dx2 = c.x - a.x, dy2 = c.y - a.y
                    let area = dx1 * dy2 - dy1 * dx2
                    guard abs(area) > 1e-4 else { continue }
                    let tMinX = min(a.x, min(b.x, c.x)), tMaxX = max(a.x, max(b.x, c.x))
                    let tMinY = min(a.y, min(b.y, c.y)), tMaxY = max(a.y, max(b.y, c.y))
                    loX = min(loX, tMinX); hiX = max(hiX, tMaxX); loY = min(loY, tMinY); hiY = max(hiY, tMaxY)
                    let tri = Tri(minX: tMinX, maxX: tMaxX, minY: tMinY, maxY: tMaxY,
                                  ax: a.x, ay: a.y, az: a.z, dx1: dx1, dy1: dy1, dz1: b.z - a.z,
                                  dx2: dx2, dy2: dy2, dz2: c.z - a.z, area: area)
                    for col in Self.cell(tMinX)...Self.cell(tMaxX) {
                        for row in Self.cell(tMinY)...Self.cell(tMaxY) { grid[SIMD2(col, row), default: []].append(tri) }
                    }
                }
            }
            (minX, maxX, minY, maxY, cells) = (loX, hiX, loY, hiY, grid)
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        func mayHit(_ x: Float, _ y: Float) -> Bool {
            x >= minX && x <= maxX && y >= minY && y <= maxY && cells[SIMD2(Self.cell(x), Self.cell(y))] != nil
        }

        func range(_ x: Float, _ y: Float) -> (min: Float, max: Float)? {
            guard x >= minX, x <= maxX, y >= minY, y <= maxY, let tris = cells[SIMD2(Self.cell(x), Self.cell(y))] else { return nil }
            var lo = Float.infinity, hi = -Float.infinity, hit = false
            for t in tris where x >= t.minX && x <= t.maxX && y >= t.minY && y <= t.maxY {
                let v = ((x - t.ax) * t.dy2 - (y - t.ay) * t.dx2) / t.area
                let w = (t.dx1 * (y - t.ay) - t.dy1 * (x - t.ax)) / t.area
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                let h = t.az + t.dz1 * v + t.dz2 * w
                lo = min(lo, h); hi = max(hi, h); hit = true
            }
            return hit ? (lo, hi) : nil
        }

        func minHeight(_ x: Float, _ y: Float) -> Float? { range(x, y)?.min }
        func maxHeight(_ x: Float, _ y: Float) -> Float? { range(x, y)?.max }

        func hasCrossing(_ x: Float, _ y: Float) -> Bool {
            guard x >= minX, x <= maxX, y >= minY, y <= maxY, let tris = cells[SIMD2(Self.cell(x), Self.cell(y))] else { return false }
            for t in tris where x >= t.minX && x <= t.maxX && y >= t.minY && y <= t.maxY {
                let v = ((x - t.ax) * t.dy2 - (y - t.ay) * t.dx2) / t.area
                let w = (t.dx1 * (y - t.ay) - t.dy1 * (x - t.ax)) / t.area
                if v >= 0, w >= 0, v + w <= 1 { return true }
            }
            return false
        }

        func streetHit(_ x: Float, _ y: Float, ground: Float, clearance: Float) -> (above: Float, blocked: Bool)? {
            guard x >= minX, x <= maxX, y >= minY, y <= maxY, let tris = cells[SIMD2(Self.cell(x), Self.cell(y))] else { return nil }
            var above: Float?, w0 = 0, w1 = 0, w2 = 0
            let h0 = ground + 0.5, h1 = ground + 2.5, h2 = ground + 4.5, minAbove = ground + 0.05
            for t in tris where x >= t.minX && x <= t.maxX && y >= t.minY && y <= t.maxY {
                let v = ((x - t.ax) * t.dy2 - (y - t.ay) * t.dx2) / t.area
                let w = (t.dx1 * (y - t.ay) - t.dy1 * (x - t.ax)) / t.area
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                let h = t.az + t.dz1 * v + t.dz2 * w
                if h > minAbove { above = above.map { min($0, h) } ?? h }
                let delta = t.area > 0 ? 1 : -1
                if h > h0 { w0 += delta }; if h > h1 { w1 += delta }; if h > h2 { w2 += delta }
            }
            guard let above else { return nil }
            return (above, above - ground < clearance || w0 > 0 || w1 > 0 || w2 > 0)
        }
    }

    /// Bit-exact spatial index over laid ground triangles, matching
    /// ``Map3DWenwuTempleTests/Tops`` without temporary corner arrays.
    struct FastTops: Sendable {
        struct Tri: Sendable {
            let minX, maxX, minZ, maxZ: Float
            let ax, ay, az, dx1, dy1, dz1, dx2, dy2, dz2, area: Float
        }

        private let cells: [SIMD2<Int32>: [Tri]]

        init<S: Sequence>(meshes: S, limitX: Float, limitZ: Float) where S.Element == Map3DMesh {
            var grid: [SIMD2<Int32>: [Tri]] = [:]
            for mesh in meshes where mesh.indices.count >= 3 {
                for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
                    guard (abs(a.x) < limitX && abs(a.z) < limitZ) || (abs(b.x) < limitX && abs(b.z) < limitZ) || (abs(c.x) < limitX && abs(c.z) < limitZ) else { continue }
                    let dx1 = b.x - a.x, dz1 = b.z - a.z, dx2 = c.x - a.x, dz2 = c.z - a.z
                    let area = dx1 * dz2 - dz1 * dx2
                    guard abs(area) > 1e-4 else { continue }
                    let tMinX = min(a.x, min(b.x, c.x)), tMaxX = max(a.x, max(b.x, c.x))
                    let tMinZ = min(a.z, min(b.z, c.z)), tMaxZ = max(a.z, max(b.z, c.z))
                    let tri = Tri(minX: tMinX, maxX: tMaxX, minZ: tMinZ, maxZ: tMaxZ,
                                  ax: a.x, ay: a.y, az: a.z, dx1: dx1, dy1: b.y - a.y, dz1: dz1,
                                  dx2: dx2, dy2: c.y - a.y, dz2: dz2, area: area)
                    for col in Self.cell(tMinX)...Self.cell(tMaxX) {
                        for row in Self.cell(tMinZ)...Self.cell(tMaxZ) { grid[SIMD2(col, row), default: []].append(tri) }
                    }
                }
            }
            cells = grid
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        func maxHeight(_ x: Float, _ z: Float) -> Float? {
            guard let tris = cells[SIMD2(Self.cell(x), Self.cell(z))] else { return nil }
            var best: Float?
            for t in tris where x >= t.minX && x <= t.maxX && z >= t.minZ && z <= t.maxZ {
                let v = ((x - t.ax) * t.dz2 - (z - t.az) * t.dx2) / t.area
                let w = (t.dx1 * (z - t.az) - t.dz1 * (x - t.ax)) / t.area
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                let h = t.ay + t.dy1 * v + t.dy2 * w
                best = best.map { max($0, h) } ?? h
            }
            return best
        }
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        try Map3DWuriStationsTests.parallel(count, work)
    }
}
