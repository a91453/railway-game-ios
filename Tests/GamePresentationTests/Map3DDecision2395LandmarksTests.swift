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
    private typealias SiteScene = Map3DDecision2340LandmarksTests.SiteScene
    private typealias FastSolid = Map3DDecision2340LandmarksTests.FastSolid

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

    // MARK: - Read-only shared worlds, scenes, tiles and solids (decision 2472)

    private struct SceneKey: Hashable, Sendable { let id: String; let east: Int; let north: Int }
    private struct SolidKey: Hashable, Sendable { let id: String; let full: Bool }

    private struct StationOrigin: @unchecked Sendable {
        let id: String
        let world: GameWorld
        let builder: Map3DScene.Builder
        let built: Set<String>
    }

    private static var sharedWholeTaiwan: GameSession?
    private static var sharedWater: WaterGrid?
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?
    private static var sharedSiteScenes: [SceneKey: SiteScene] = [:]
    private static var sharedStationOrigins: [String: StationOrigin] = [:]
    private static var sharedSolids: [SolidKey: FastSolid] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedWholeTaiwan = nil
            sharedWater = nil
            sharedBaseMap = nil
            sharedFootprints = nil
            sharedSiteScenes = [:]
            sharedStationOrigins = [:]
            sharedSolids = [:]
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func wholeTaiwan() throws -> GameSession {
        if let sharedWholeTaiwan { return sharedWholeTaiwan }
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        sharedWholeTaiwan = session
        return session
    }

    private static func waterGrid() throws -> WaterGrid {
        if let sharedWater { return sharedWater }
        let loaded = try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
        sharedWater = loaded
        return loaded
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let sharedBaseMap { return sharedBaseMap }
        let loaded = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        sharedBaseMap = loaded
        return loaded
    }

    private static func footprintTiles() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let loaded = try FootprintTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_buildings.pmtiles"), options: .alwaysMapped))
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

    private static func ensureSiteScenes(_ requests: [(landmark: Map3DLandmarkRegistration, east: Int, north: Int)]) throws -> [SiteScene] {
        let water = try waterGrid(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var missing: [(SceneKey, Map3DLandmarkRegistration)] = [], seen = Set<SceneKey>()
        for req in requests {
            let key = SceneKey(id: req.landmark.id, east: req.east, north: req.north)
            if sharedSiteScenes[key] == nil, seen.insert(key).inserted { missing.append((key, req.landmark)) }
        }
        if !missing.isEmpty {
            let list = missing
            let built = try parallel(list.count) { index -> (SceneKey, SiteScene) in
                let (key, landmark) = list[index]
                return (key, try Self.buildSiteScene(landmark: landmark, east: Double(key.east), north: Double(key.north),
                                                     water: water, heights: heights))
            }
            for (key, scene) in built { sharedSiteScenes[key] = scene }
        }
        return requests.map { sharedSiteScenes[SceneKey(id: $0.landmark.id, east: $0.east, north: $0.north)]! }
    }

    private static func stationOrigins(heights: HeightGrid?, railways: RealRailways?) throws -> [StationOrigin] {
        let missing = halts.filter { sharedStationOrigins[$0.landmark.id] == nil }
        if !missing.isEmpty {
            let built = try parallel(missing.count) { index -> StationOrigin in
                let landmark = missing[index].landmark
                let world = try Self.world(landmark, east: 0, north: 0)
                let (builder, ids) = try Self.built(landmark, world: world, heights: heights, railways: railways)
                return StationOrigin(id: landmark.id, world: world, builder: builder, built: ids)
            }
            for item in built { sharedStationOrigins[item.id] = item }
        }
        return halts.map { sharedStationOrigins[$0.landmark.id]! }
    }

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        let origins = try Self.ensureSiteScenes(Self.sites.map { ($0.landmark, 0, 0) })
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
        struct Spot: Sendable { let x, y: Float; let footBottom: Float?; let floorTop: Float? }
        struct StepReport: Sendable {
            let siteIndex: Int; let step: Int; let own: Float; let foot: Float
            let low: Float; let bare: (Float, Float); let over: Float; let worst: (Float, Float)
        }

        let water = try Self.waterGrid(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let landmarks = Self.precincts.map(\.landmark)
        let solids: [(near: FastSolid, far: FastSolid)] = landmarks.map { (Self.solid(for: $0, full: true), Self.solid(for: $0, full: false)) }
        let cachedList = try Self.ensureSiteScenes(landmarks.flatMap { l in [(l, 0, 0), (l, 24, 40), (l, 48, 16)] })
        let prebuilt: [SceneKey: SiteScene] = Dictionary(uniqueKeysWithValues: landmarks.enumerated().flatMap { i, l in
            [(SceneKey(id: l.id, east: 0, north: 0), cachedList[i * 3]),
             (SceneKey(id: l.id, east: 24, north: 40), cachedList[i * 3 + 1]),
             (SceneKey(id: l.id, east: 48, north: 16), cachedList[i * 3 + 2])]
        })

        // Combine near/far feet & floors per unique (x, y) so steadyGround runs
        // once per (x, y) instead of up to 4x, preserving exact min/max & order.
        let siteSpots: [(feetCount: Int, spots: [Spot])] = try Self.parallel(landmarks.count) { index in
            let landmark = landmarks[index], half = landmark.size, step: Float = 3, (near, far) = solids[index]
            var feetCount = 0, primary: [Spot] = [], farStrict: [Spot] = []
            for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: step) {
                for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: step) {
                    let nr = near.range(x, y), fr = far.range(x, y)
                    let nFoot = nr.flatMap { $0.min < 0.1 ? $0.min : nil }, fFoot = fr.flatMap { $0.min < 0.1 ? $0.min : nil }
                    if nFoot != nil { feetCount += 1 }
                    if fFoot != nil { feetCount += 1 }
                    let outsideTerrace = !landmark.terraces.contains { $0.holds(x: x, y: y) }
                    let nFloor = outsideTerrace ? nr?.max : nil, fFloor = outsideTerrace ? fr?.max : nil
                    let footNeedFar = (nFoot == nil && fFoot != nil) || (nFoot != nil && fFoot != nil && fFoot! > nFoot!)
                    let floorNeedFar = (nFloor == nil && fFloor != nil) || (nFloor != nil && fFloor != nil && fFloor! < nFloor!)
                    if nFoot != nil || nFloor != nil {
                        primary.append(Spot(x: x, y: y, footBottom: footNeedFar ? nil : nFoot, floorTop: floorNeedFar ? nil : nFloor))
                    }
                    if footNeedFar || floorNeedFar {
                        farStrict.append(Spot(x: x, y: y, footBottom: footNeedFar ? fFoot : nil, floorTop: floorNeedFar ? fFloor : nil))
                    }
                }
            }
            return (feetCount, primary + farStrict)
        }

        let jobs: [(Int, Int)] = landmarks.indices.flatMap { i in (0..<64).map { (i, $0) } }
        let reports = try Self.parallel(jobs.count) { jobIndex -> StepReport in
            let (siteIndex, step) = jobs[jobIndex], landmark = landmarks[siteIndex]
            let east = (step % 8) * 8, north = (step / 8) * 8
            let scene = try prebuilt[SceneKey(id: landmark.id, east: east, north: north)]
                ?? Self.buildSiteScene(landmark: landmark, east: Double(east), north: Double(north), water: water, heights: heights)
            let builder = scene.builder, own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
            var low = Float.infinity, bare: (Float, Float) = (0, 0), over = -Float.infinity, worst: (Float, Float) = (0, 0)
            for spot in siteSpots[siteIndex].spots {
                let g = builder.steadyGround(x: spot.x, z: -spot.y) - foot
                if let bottom = spot.footBottom {
                    let buried = g - bottom
                    if buried < low { (low, bare) = (buried, (spot.x, spot.y)) }
                }
                if let top = spot.floorTop {
                    let rise = g - top
                    if rise > over { (over, worst) = (rise, (spot.x, spot.y)) }
                }
            }
            return StepReport(siteIndex: siteIndex, step: step, own: own, foot: foot, low: low, bare: bare, over: over, worst: worst)
        }

        let bySite = Dictionary(grouping: reports, by: \.siteIndex)
        let deep: [String: Float] = [Self.garden.landmark.id: 0.2, Self.treeHouse.landmark.id: 0.2,
                                     Self.academy.landmark.id: 0.2, Self.shrine.landmark.id: 0.2]
        for (siteIndex, site) in Self.precincts.enumerated() {
            let landmark = site.landmark
            var middle: (Float, Float) = (.infinity, -.infinity), low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            var over = -Float.infinity, worst: (Float, Float) = (0, 0)
            for entry in (bySite[siteIndex] ?? []).sorted(by: { $0.step < $1.step }) {
                middle = (min(middle.0, entry.own), max(middle.1, entry.own))
                foots.insert(entry.foot)
                if entry.low < low { (low, bare) = (entry.low, entry.bare) }
                if entry.over > over { (over, worst) = (entry.over, entry.worst) }
            }
            let count = siteSpots[siteIndex].feetCount
            print("DECISION-2395 \(landmark.id): \(count) footings; the ground at its middle \(middle.0) to \(middle.1) m, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare)), the ground \(over) m over a floor (at \(worst))")
            XCTAssertLessThan(over, 0, "\(landmark.id): the ground over a floor at \(worst)")
            XCTAssertGreaterThan(count, 300, landmark.id)
            XCTAssertGreaterThan(low, try XCTUnwrap(deep[landmark.id]), "\(landmark.id): a footing in the air at \(bare)")
        }
    }

    /// The ground as the map lays it, from several beginnings: none over a
    /// floor, a court or a step, no hole beside them, nothing cut away with
    /// nothing over it.
    func testTheLaidGround() throws {
        let offsets: [(Int, Int)] = [(0, 0), (24, 40), (48, 16)]
        let landmarks = Self.precincts.map(\.landmark)
        let solids: [(near: FastSolid, far: FastSolid)] = landmarks.map { (Self.solid(for: $0, full: true), Self.solid(for: $0, full: false)) }
        let scenes = try Self.ensureSiteScenes(landmarks.flatMap { l in offsets.map { (l, $0.0, $0.1) } })
        let reports = try Map3DDecision2340LandmarksTests.inspectLaidGround(
            landmarks: landmarks, offsets: offsets, solids: solids, scenes: scenes
        ) { $0 < 60 ? 1.1 : 1.7 }
        for r in reports {
            if r.hasTerraces { XCTAssertEqual(r.terraceStands, true, r.landmarkID) }
            XCTAssertTrue(r.addedLandmark, r.landmarkID)
            for b in r.bodies {
                print("DECISION-2395 \(r.landmarkID) from \(r.east) \(r.north) \(b.name): \(b.spots) spots, the laid ground \(b.over) m over their floors at \(b.worst); \(b.bare.count) bare \(b.bare.prefix(4)), \(b.holes.count) holes \(b.holes.prefix(4))")
                XCTAssertGreaterThan(b.spots, 1_000, r.landmarkID)
                XCTAssertLessThan(b.over, 0, "\(r.landmarkID) \(b.name): the laid ground at \(b.worst)")
                XCTAssertEqual(b.bare.count, 0, "\(r.landmarkID) \(b.name): cut with nothing over it")
                XCTAssertEqual(b.holes.count, 0, "\(r.landmarkID) \(b.name): no ground")
            }
        }
    }

    /// The streets for cars: none through a wall, a column or a stair, nor
    /// under a roof, across the whole of the width they are drawn.
    func testTheStreetsAreClear() throws {
        let landmarks = Self.precincts.map(\.landmark)
        let origins = try Self.ensureSiteScenes(landmarks.map { ($0, 0, 0) })
        let tiles = try Self.baseMapTiles()
        let solids: [[FastSolid]] = landmarks.map { [Self.solid(for: $0, full: true), Self.solid(for: $0, full: false)] }
        let reports = try Map3DDecision2340LandmarksTests.inspectPrecinctStreets(
            landmarks: landmarks, origins: origins, solids: solids, tiles: tiles, clearance: 4.7
        )
        for r in reports {
            print("DECISION-2395 \(r.id): of \(r.streets) stretches of street, under it \(r.under.sorted()) with \(r.room) m of room; in the way \(r.touching)")
            XCTAssertGreaterThan(r.streets, 3, r.id)
            XCTAssertEqual(r.under, [], r.id)
            XCTAssertEqual(r.touching, [:], "\(r.id): a street through it")
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// the others is in it.
    func testTheirNeighboursAreDrawn() throws {
        let landmarks = Self.precincts.map(\.landmark)
        let origins = try Self.ensureSiteScenes(landmarks.map { ($0, 0, 0) })
        let footprints = try Self.footprintTiles()
        let bodies = landmarks.map { Self.solid(for: $0, full: true) }
        // One that stands against its wall is not in it (cornerInset: 0.02).
        let reports = try Map3DDecision2340LandmarksTests.inspectPrecinctNeighbours(
            landmarks: landmarks, origins: origins, bodies: bodies, footprints: footprints, cornerInset: 0.02
        )
        let own = [Self.garden.landmark.id: 12, Self.treeHouse.landmark.id: 9, Self.academy.landmark.id: 2, Self.shrine.landmark.id: 11]
        for r in reports {
            XCTAssertTrue(r.addedLandmark, r.id)
            print("DECISION-2395 \(r.id): not drawn \(r.gone.count), \(r.partly) of them mostly outside it \(r.gone); \(r.staysCount) drawn within \(r.reach) m, with a corner in it \(r.within); keeps not there \(r.lostLog)")
            XCTAssertEqual(r.gone.count, try XCTUnwrap(own[r.id]), "\(r.id): \(r.gone)")
            XCTAssertEqual(r.partly, 0, "\(r.id): a neighbour not drawn: \(r.gone)")
            XCTAssertEqual(r.within, [], "\(r.id): a neighbour in it")
            XCTAssertEqual(r.lostCount, 0, "\(r.id): \(r.lostLog)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        struct PropReport: Sendable { let id: String; let count: Int; let standing: [Map3DPoint] }
        let landmarks = Self.precincts.map(\.landmark)
        let origins = try Self.ensureSiteScenes(landmarks.map { ($0, 0, 0) })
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
            return PropReport(id: landmark.id, count: props.count, standing: props.filter { body.hasCrossing($0.x, -$0.z) })
        }
        for r in reports {
            print("DECISION-2395 \(r.id): \(r.count) props round it, \(r.standing.count) in it \(r.standing.prefix(5))")
            XCTAssertTrue(r.standing.isEmpty, "\(r.id): \(r.standing)")
            XCTAssertFalse(r.count == 0, "\(r.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line for sale comes near enough to any to move its ground.
    func testTheTrackKeepsClear() throws {
        let railways = try TRADemoTests.railways()
        let origins = try Self.ensureSiteScenes(Self.precincts.map { ($0.landmark, 0, 0) })
        for (site, scene) in zip(Self.precincts, origins) {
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
    private struct Halt: Sendable {
        let landmark: Map3DLandmarkRegistration
        let name: String
        let edges: [[SIMD2<Float>]]
    }

    private static let halts = [
        Halt(landmark: zhongqing.landmark, name: "文心中清",
             edges: [[.init(-35.64, 7.34), .init(-0.58, 13.65), .init(34.37, 19.36)], [.init(-34.22, -0.81), .init(0.59, 5.73), .init(35.72, 11.64)]]),
        Halt(landmark: fengle.landmark, name: "豐樂公園",
             edges: [[.init(-21.90, -39.24), .init(-20.56, 39.24)], [.init(-9.00, -39.24), .init(-7.90, 39.24)]]),
    ]

    /// At 16 beginnings, 16 m apart, with nothing bought: every foot goes on
    /// down into the ground, no floor is under it, and each stands on its
    /// line's rails, whole.
    func testTheStationsStandOnTheGroundWhereverTheGameBegan() throws {
        struct StepReport: Sendable {
            let haltIndex: Int; let step: Int; let built: Bool; let rails: Float; let share: Float; let least: Float; let covered: Float
        }

        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let halts = Self.halts
        let feetByHalt = halts.map { h in [true, false].flatMap { h.landmark.model(full: $0).vertices.filter { $0.z < 0.01 } } }
        let floorsByHalt = halts.map { h in
            h.landmark.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > h.landmark.sink - 0.05 && $0.z < h.landmark.sink + 2 }
        }
        let origins = try Self.stationOrigins(heights: heights, railways: railways)
        let firstReports: [StepReport] = try halts.enumerated().map { idx, halt in
            var builder = origins[idx].builder
            let m = try Self.measureStationStep(halt.landmark, world: origins[idx].world, builder: &builder, built: origins[idx].built,
                                                step: 0, feet: feetByHalt[idx], floors: floorsByHalt[idx])
            return StepReport(haltIndex: idx, step: 0, built: m.built, rails: m.rails, share: m.share, least: m.least, covered: m.covered)
        }
        let jobs: [(Int, Int)] = halts.indices.flatMap { i in (1..<16).map { (i, $0) } }
        let restReports = try Self.parallel(jobs.count) { jobIndex -> StepReport in
            let (idx, step) = jobs[jobIndex], landmark = halts[idx].landmark
            let world = try Self.world(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
            let m = try Self.measureStationStep(landmark, world: world, builder: &builder, built: built,
                                                step: step, feet: feetByHalt[idx], floors: floorsByHalt[idx])
            return StepReport(haltIndex: idx, step: step, built: m.built, rails: m.rails, share: m.share, least: m.least, covered: m.covered)
        }
        let byHalt = Dictionary(grouping: firstReports + restReports, by: \.haltIndex)
        for (idx, halt) in halts.enumerated() {
            var least = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = []
            for entry in (byHalt[idx] ?? []).sorted(by: { $0.step < $1.step }) {
                XCTAssertTrue(entry.built, halt.landmark.id)
                rails.append(entry.rails); cut = max(cut, entry.share)
                least = min(least, entry.least); covered = max(covered, entry.covered)
            }
            print("DECISION-2395 \(halt.landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) of it cut away, rails \(rails.min()!)-\(rails.max()!)")
            XCTAssertGreaterThan(least, 0.5, "\(halt.landmark.id): a foot in the air")
            XCTAssertLessThan(covered, 0.15, "\(halt.landmark.id): the ground over a floor")
            XCTAssertLessThan(cut, 0.019, "\(halt.landmark.id): cut away for the trains")
        }
    }

    /// The long building Wenxin Zhongqing's tower stands in is drawn in its
    /// two ends, neither in the model, with 12 m clear before the tower's
    /// stairs; every other building is as the tiles have it.
    func testTheLongBuildingIsDrawnInItsTwoEnds() throws {
        let landmark = Self.zhongqing.landmark, cut = Map3DWenxinZhongqingStation.cut
        let scene = try Self.ensureSiteScenes([(landmark, 0, 0)])[0]
        let builder = scene.builder, frame = scene.frame
        let drawn = Map3DFootprints(tiles: try Self.footprintTiles(), frame: frame, region: builder.region).buildings
        let localRings: [[SIMD2<Float>]] = drawn.map { building in
            building.rings[0].map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
        }
        let doubleRings: [[(Double, Double)]] = localRings.map { $0.map { (Double($0.x), Double($0.y)) } }
        let ringBounds: [(low: SIMD2<Float>, high: SIMD2<Float>)] = localRings.map { ring in
            var low = ring[0], high = ring[0]
            for p in ring.dropFirst() { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }
            return (low, high)
        }
        func area(_ ring: [SIMD2<Float>]) -> Float {
            abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
        }
        let ends = landmark.keeps.map { spot in
            zip(localRings, doubleRings).filter { _, dbl in
                Map3DOceanParkRides.contains(dbl, x: Double(spot.east), y: Double(spot.north))
            }.map(\.0)
        }
        XCTAssertEqual(ends.map(\.count), [1, 1])
        XCTAssertFalse(doubleRings.contains { Map3DOceanParkRides.contains($0, x: 0, y: -20) }, "the building still in the tower")
        let areas = ends.joined().map(area)
        print("DECISION-2395 the long building: its ends \(areas) m², of 1011")
        for (area, expected) in zip(areas, [Float(255), 310]) { XCTAssertEqual(area, expected, accuracy: 25) }
        let solids = [Self.solid(for: landmark, full: true), Self.solid(for: landmark, full: false)]
        for ring in ends.joined() {
            let dbl = ring.map { (Double($0.x), Double($0.y)) }
            let low = ring.reduce(ring[0]) { SIMD2(min($0.x, $1.x), min($0.y, $1.y)) }, high = ring.reduce(ring[0]) { SIMD2(max($0.x, $1.x), max($0.y, $1.y)) }
            for x in stride(from: low.x, through: high.x, by: 0.5) {
                for y in stride(from: low.y, through: high.y, by: 0.5) where Map3DOceanParkRides.contains(dbl, x: Double(x), y: Double(y)) {
                    XCTAssertTrue(solids.allSatisfy { !$0.hasCrossing(x, y) }, "the building in the model at \(x) \(y)")
                }
            }
        }
        // The stairs come down eastward: nothing but the street before them.
        let toward = cut.pieces[1].toward
        for step in 0...22 {
            for across in -4...4 {
                let on = Float(step) / 2 + 1.6, side = Float(across) - 19.8
                let at = SIMD2(on * toward.east - side * toward.north, on * toward.north + side * toward.east)
                let hit = doubleRings.indices.contains { i in
                    let b = ringBounds[i]
                    return at.x >= b.low.x && at.x <= b.high.x && at.y >= b.low.y && at.y <= b.high.y
                        && Map3DOceanParkRides.contains(doubleRings[i], x: Double(at.x), y: Double(at.y))
                }
                XCTAssertFalse(hit, "a building before the stairs at \(at)")
            }
        }

        // A ring cut by a line: the half beyond it, a whole one, none.
        let square = [(x: 0.0, y: 0.0), (10, 0), (10, 10), (0, 10)]
        XCTAssertEqual(area(Map3DNeighbourCuts.beyond(square, from: (4, 0), toward: (1, 0)).map { SIMD2(Float($0.x), Float($0.y)) }), 60, accuracy: 0.001)
        XCTAssertEqual(Map3DNeighbourCuts.beyond(square, from: (-1, 0), toward: (1, 0)).count, 4)
        XCTAssertTrue(Map3DNeighbourCuts.beyond(square, from: (11, 0), toward: (1, 0)).isEmpty)
    }

    func testBeforeAnythingIsBought() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let origins = try Self.stationOrigins(heights: heights, railways: railways)
        let halts = Self.halts, beside = self.beside
        let reports = try Self.parallel(halts.count) { index in
            let halt = halts[index], origin = origins[index]
            var builder = origin.builder
            builder.shared = Map3DSharedBuild()
            return try Self.inspectStationBuilt(
                halt, label: "nothing", world: origin.world, builder: &builder, built: origin.built,
                bought: false, cut: 0.019, expected: halt.name == "文心中清" ? [beside, beside] : [beside, 10...11.5],
                baseTiles: baseTiles, footTiles: footTiles
            )
        }
        for report in reports { assertStationReport(report) }
    }

    /// Each station by itself, as its pin's card sells it.
    func testBoughtByThemselves() throws {
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let halts = Self.halts, beside = self.beside
        let inputs: [(Halt, GameWorld, HeightGrid?, RealRailways?)] = try halts.map { halt in
            let session = try Self.wholeTaiwan().copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(halt.name, in: "tmrt")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "tmrt")), session.message?.text ?? "")
            _ = session.kept()
            return (halt, session.world, session.heights, session.railways)
        }
        let reports = try Self.parallel(inputs.count) { index in
            let (halt, world, heights, railways) = inputs[index]
            var (builder, built) = try Self.built(halt.landmark, world: world, heights: heights, railways: railways)
            return try Self.inspectStationBuilt(
                halt, label: "the station alone", world: world, builder: &builder, built: built,
                bought: true, cut: 0.0001, expected: halt.name == "文心中清" ? [beside, 5...5.8] : [beside, 10...11.5],
                baseTiles: baseTiles, footTiles: footTiles
            )
        }
        for report in reports { assertStationReport(report) }
    }

    func testWithTheGreenLine() throws {
        let session = try Self.wholeTaiwan().copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        _ = session.kept()
        let near = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: near)
        _ = near.kept()
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let halts = Self.halts, expected = halts.map(laid)

        struct Job: Sendable {
            let halt: Halt; let label: String; let world: GameWorld; let snapshot: RailwaySnapshot
            let frame: RealWorldFrame; let heights: HeightGrid?; let railways: RealRailways?
            let shared: Map3DSharedBuild; let expected: [ClosedRange<Float>]
        }
        func jobs(for s: GameSession, label: String) throws -> [Job] {
            let world = s.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
            let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: s.railways)
            return halts.enumerated().map { i, halt in
                Job(halt: halt, label: label, world: world, snapshot: snapshot, frame: frame,
                    heights: s.heights, railways: s.railways, shared: shared, expected: expected[i])
            }
        }
        let allJobs = try jobs(for: session, label: "the Green Line") + jobs(for: near, label: "the Green Line, in a game begun on it")
        let reports = try Self.parallel(allJobs.count) { index in
            let job = allJobs[index]
            var (builder, built) = try Self.built(job.halt.landmark, world: job.world, heights: job.heights, railways: job.railways,
                                                  snapshot: job.snapshot, frame: job.frame, shared: job.shared)
            return try Self.inspectStationBuilt(
                job.halt, label: job.label, world: job.world, builder: &builder, built: built,
                snapshot: job.snapshot, frame: job.frame, bought: true, cut: 0.018, expected: job.expected,
                baseTiles: baseTiles, footTiles: footTiles
            )
        }
        for report in reports { assertStationReport(report) }
    }

    func testInTheDemo() async throws {
        let session = try await Map3DStudioStationPlacementTests.demo(at: "水安宮", in: "tmrt", laid: true).kept()
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let world = session.world, heights = session.heights, railways = session.railways
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
        let halts = Self.halts, expected = halts.map(laid)
        let reports = try Self.parallel(halts.count) { index in
            let halt = halts[index]
            var (builder, built) = try Self.built(halt.landmark, world: world, heights: heights, railways: railways,
                                                  snapshot: snapshot, frame: frame, shared: shared)
            return try Self.inspectStationBuilt(
                halt, label: "the demo", world: world, builder: &builder, built: built,
                snapshot: snapshot, frame: frame, bought: true, cut: 0.018, expected: expected[index],
                baseTiles: baseTiles, footTiles: footTiles
            )
        }
        for report in reports { assertStationReport(report) }
    }

    // MARK: - Station assertions & helpers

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

    private struct StationReport: Sendable {
        let name: String; let landmarkID: String; let haltName: String; let sink: Float
        let built: Bool; let rails: Float; let share: Float; let cut: Float; let movedX: Float; let movedZ: Float
        let depth: Float; let gaps: [ClosedRange<Float>]; let expected: [ClosedRange<Float>]; let intrusions: [Float]
        let bought: Bool; let gameNames: [String]; let gameChecks: [(Bool, Bool)]
        let houseInPlan: Bool; let exitInPlan: Bool
        let streetUnder: Int; let streetLeast: Float
        let buildingsGone: [SIMD2<Float>]; let buildingsDrawn: Int; let buildingConflict: SIMD2<Float>?
    }

    private func assertStationReport(_ r: StationReport) {
        let name = r.name
        XCTAssertTrue(r.built, name)
        print("DECISION-2395 \(name): rails \(r.rails - r.sink) m over the street, cut \(r.share), moved \(r.movedX) \(r.movedZ), feet \(r.depth) m in the ground, the platforms \(r.gaps[0]) and \(r.gaps[1]) m from their tracks' middles")
        XCTAssertFalse(r.rails.isNaN, "\(name): no rails under it")
        XCTAssertLessThanOrEqual(r.share, r.cut, "\(name): cut away for the trains")
        for intrusion in r.intrusions { XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(name): m² in the trains' room") }
        XCTAssertGreaterThan(r.depth, 0.5, "\(name): a foot in the air")
        for (gap, range) in zip(r.gaps, r.expected) {
            XCTAssertGreaterThan(gap.lowerBound, range.lowerBound, "\(name): a train against the platform")
            XCTAssertLessThan(gap.upperBound, range.upperBound, "\(name): a platform too far from its train")
        }
        XCTAssertEqual(r.gameNames, r.bought ? [r.haltName] : [], name)
        for (under, laid) in r.gameChecks {
            XCTAssertTrue(under, name)
            XCTAssertFalse(laid, "\(name): the game's platforms")
        }
        XCTAssertFalse(r.houseInPlan, "\(name): a station house in it")
        XCTAssertFalse(r.exitInPlan, "\(name): an entrance in it")
        print("DECISION-2395 \(name): \(r.landmarkID): streets under it: \(r.streetUnder) places, \(r.streetLeast) m")
        XCTAssertGreaterThan(r.streetLeast, 4.5, "DECISION-2395 \(name): \(r.landmarkID): a street through it")
        if let conflict = r.buildingConflict {
            XCTFail("DECISION-2395 \(name): the building round \(conflict) stands in \(r.landmarkID)")
        }
        print("DECISION-2395 \(name): \(r.landmarkID): buildings gone \(r.buildingsGone), drawn \(r.buildingsDrawn)")
        XCTAssertGreaterThan(r.buildingsDrawn, 20, r.landmarkID)
    }

    nonisolated private static func measureStationStep(
        _ landmark: Map3DLandmarkRegistration, world: GameWorld, builder: inout Map3DScene.Builder, built: Set<String>,
        step: Int, feet: [Map3DVertex], floors: [Map3DVertex]
    ) throws -> (built: Bool, rails: Float, share: Float, least: Float, covered: Float) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let rails = try XCTUnwrap(place.rails, "beginning \(step)").drawn
        func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
        return (built.contains(landmark.id), rails, place.share, feet.map(ground).min()!, floors.map { ground($0) - $0.z }.max() ?? -.infinity)
    }

    nonisolated private static func inspectStationBuilt(
        _ halt: Halt, label: String, world: GameWorld, builder: inout Map3DScene.Builder, built: Set<String>,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil,
        bought: Bool, cut: Float, expected: [ClosedRange<Float>],
        baseTiles: BaseMapTiles, footTiles: FootprintTiles
    ) throws -> StationReport {
        let snapshot = snapshot ?? world.railwaySnapshot(), frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world))
        let landmark = halt.landmark, name = "\(landmark.id), \(label)"
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let rails = place.rails?.drawn ?? .nan
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        let depth = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: at.x, y: at.y, height: 0)
        let gaps = halt.edges.map { Self.gaps(from: $0, to: place) }
        let intrusions = [true, false].map { place.room.intrusion(of: place.mesh(landmark.model(full: $0))) }
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        let gameChecks = games.map { s in (builder.state.stations.underStationLandmarks.contains(s.id), builder.state.platforms.laidPlatforms.contains { $0.station == s.id }) }
        let houseInPlan = builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }
        let exitInPlan = builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }
        let roads = Map3DBaseMap(tiles: baseTiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads.map(\.points)
        let buildings = Map3DFootprints(tiles: footTiles, frame: frame, region: builder.region).buildings
        let (streetUnder, streetLeast) = Map3DWuriStationsTests.inspectStreets(landmark, &builder, place, roads: roads, reach: (60, 60))
        let (gone, drawn, conflict) = Map3DWuriStationsTests.inspectBuildings(landmark, &builder, place, frame, buildings: buildings, limit: 200)
        return StationReport(
            name: name, landmarkID: landmark.id, haltName: halt.name, sink: landmark.sink,
            built: built.contains(landmark.id), rails: rails, share: place.share, cut: cut,
            movedX: place.centre.x - origin.x, movedZ: origin.z - place.centre.z, depth: depth,
            gaps: gaps, expected: expected, intrusions: intrusions, bought: bought, gameNames: games.map(\.name),
            gameChecks: gameChecks, houseInPlan: houseInPlan, exitInPlan: exitInPlan,
            streetUnder: streetUnder, streetLeast: streetLeast, buildingsGone: gone, buildingsDrawn: drawn, buildingConflict: conflict
        )
    }

    nonisolated private static func gaps(from edge: [SIMD2<Float>], to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        for (a, b) in zip(edge, edge.dropFirst()) {
            let len = hypot(b.x - a.x, b.y - a.y)
            for step in 0...Int(len) {
                let p = a + (b - a) * (Float(step) / len), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
                let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
                (least, most) = (min(least, gap), max(most, gap))
            }
        }
        return least...max(least, most)
    }

    // MARK: - Scene builders, spatial indices and worker pool

    nonisolated private static func buildSiteScene(
        landmark: Map3DLandmarkRegistration, east: Double, north: Double, water: WaterGrid, heights: HeightGrid?
    ) throws -> SiteScene {
        try Map3DDecision2340LandmarksTests.buildSiteScene(landmark: landmark, east: east, north: north, water: water, heights: heights)
    }

    nonisolated private static func built(
        _ landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil, shared: Map3DSharedBuild? = nil
    ) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world)), snapshot = snapshot ?? world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        if let shared { builder.shared = shared }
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

    nonisolated private static func warmedShared(
        world: GameWorld, snapshot: RailwaySnapshot, frame: RealWorldFrame, railways: RealRailways?
    ) -> Map3DSharedBuild {
        Map3DWuriStationsTests.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
    }

    nonisolated private static func world(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    nonisolated private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        try Map3DWuriStationsTests.parallel(count, work)
    }
}
