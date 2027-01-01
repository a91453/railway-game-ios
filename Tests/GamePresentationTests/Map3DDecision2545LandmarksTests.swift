import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2545: the Old Wan Chai Post Office, Haw Par Mansion in Tai Hang,
/// the Hong Kong Museum of History, the Former North Kowloon Magistracy and
/// the Old Yau Ma Tei Police Station, from the studio's models: where they
/// were surveyed, the ground over none of their floors and no footing in the
/// air, the real lines round them laid too; clear of the streets and of Hong
/// Kong's footbridges; of the real buildings only their own not drawn again,
/// no tree or lamp of the map's in them; the ground under the landmarks beside
/// them as it was; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
///
/// The worlds and scenes are made once, read by every test and let go when
/// the class is done; a test that changes one changes its own copy.
@MainActor
final class Map3DDecision2545LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops
    private typealias Scene = (builder: Map3DScene.Builder, frame: RealWorldFrame)

    private struct Place {
        let site: Sites.Site
        /// Its foot over the datum, how deep its shallowest footing is in the
        /// drawn ground at least, and the real buildings that are its own.
        let foot: ClosedRange<Float>, buried: Float, own: Int
        var landmark: Map3DLandmarkRegistration { site.landmark }
        var id: String { landmark.id }

        /// `middle`: the middle of its plan from the studio's origin, metres
        /// east and north, where it is registered.
        init(_ landmark: Map3DLandmarkRegistration, _ origin: (latitude: Double, longitude: Double), middle: SIMD2<Float> = .zero,
             _ faces: (near: Int, far: Int), foot: ClosedRange<Float>, buried: Float, own: Int) {
            site = Sites.Site(landmark: landmark, origin: origin, middle: middle, triangles: faces, floor: 0)
            (self.foot, self.buried, self.own) = (foot, buried, own)
        }
    }

    private static let postOffice = Place(Map3DHKOldWanChaiPostOffice.registration, (22.274304222708146, 114.17327893508505), (4_360, 1_836),
                                          foot: 13.19...13.21, buried: 0.5, own: 1)
    private static let hawPar = Place(Map3DHKHawParMansion.registration, (22.275336934687978, 114.19536026327975), (5_486, 2_400),
                                      foot: 58.82...58.84, buried: 0.5, own: 1)
    private static let museum = Place(Map3DHKMuseumOfHistory.registration, (22.30193409626395, 114.177420828503), (6_000, 2_636),
                                      foot: 4.5...4.53, buried: 0.4, own: 5)
    private static let magistracy = Place(Map3DHKNorthKowloonMagistracy.registration, (22.335464903092127, 114.16281426663862), middle: [-0.005, 2.635], (5_960, 2_616),
                                          foot: 18.87...18.89, buried: 0.2, own: 1)
    private static let police = Place(Map3DHKOldYauMaTeiPoliceStation.registration, (22.309575495011718, 114.16869725900487), (5_970, 2_606),
                                      foot: 5.2...5.23, buried: 0.5, own: 1)
    private static let places = [postOffice, hawPar, museum, magistracy, police]
    private static let island = Set([postOffice.id, hawPar.id])
    /// How far over a street what stands over it is at least.
    private static let clearance: Float = 4.5

    /// Every triangle kept, near and far in one box, each where it was
    /// surveyed.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id, (builder, frame) = try Self.scene(place)
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            let at = frame.worldPosition(latitude: place.site.origin.latitude, longitude: place.site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -place.site.middle.x, accuracy: 0.01, "\(id): east")
            XCTAssertEqual(-origin.z, -place.site.middle.y, accuracy: 0.01, "\(id): north")
            for (full, faces) in [(true, place.site.triangles.near), (false, place.site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.3, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Every footing goes down into the drawn ground, wherever in a 64 m
    /// square the scene is laid from, and with the real lines laid.
    func testNoFootingShows() async throws {
        for place in Self.places {
            let landmark = place.landmark, half = landmark.size
            var feet: [(x: Float, y: Float, bottom: Float)] = []
            for body in Self.bodies(place) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 0.5) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 0.5) {
                        // What starts over the ground is a porch or an eave.
                        if let bottom = body.crossings(x, y).map(\.height).min(), bottom < max(landmark.sink - 0.1, 0.01) { feet.append((x, y, bottom)) }
                    }
                }
            }
            var low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            func look(_ scene: Scene, east: Float, north: Float) {
                let foot = scene.builder.steadyGround(x: -east, z: north) - landmark.sink
                foots.insert(foot)
                for spot in feet {
                    let under = scene.builder.steadyGround(x: spot.x - east, z: north - spot.y) - foot - spot.bottom
                    if under < low { (low, bare) = (under, (spot.x, spot.y)) }
                }
            }
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                look(try Self.lay(place, try Self.begun(), east: east, north: north), east: Float(east), north: Float(north))
            }
            look(try await Self.bought(place), east: 0, north: 0)
            print("DECISION-2545 \(place.id): \(feet.count) footings in 17 scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feet.count, 200, place.id)
            XCTAssertGreaterThan(low, place.buried, "\(place.id): a footing in the air at \(bare)")
            for foot in foots { XCTAssertTrue(place.foot.contains(foot), "\(place.id): its foot at \(foot)") }
        }
    }

    /// The ground as the map lays it, its lawns and parks too, the lines round
    /// them laid or not: under every floor, and no hole beside them.
    func testTheLaidGround() async throws {
        for place in Self.places {
            let half = place.landmark.size
            for (name, scene) in [("as begun", try Self.scene(place)), ("bought", try await Self.bought(place))] {
                var (builder, frame) = scene
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id) \(name)")
                let foot = Self.foot(place, builder)
                builder.nearMeshes = [:]
                builder.target = .near
                builder.addGround(water: false)
                builder.addTerraceBeds()
                let cover = try Self.map(place, scene)
                _ = builder.addBaseMap(Map3DBaseMap(areas: cover.areas))
                // The magistracy's courts are paved where its hillside is cut.
                let yards = builder.state.terraces.walls[place.id].map { [$0] } ?? []
                let laid = Tops((Array(builder.nearMeshes.values) + yards).flatMap(Self.corners)
                    .filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
                for (body, level) in zip(Self.bodies(place), ["near", "far"]) {
                    var spots = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = []
                    for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: 0.9) {
                        for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: 0.9) {
                            let ground = laid.heights(x, -y).max().map { $0 - foot }
                            if var highest = body.crossings(x, y).map(\.height).max() {
                                spots += 1
                                // A spot on the very line of a wall may meet only its footing: what stands a hand's breadth beside it counts.
                                if let ground, ground - highest > -0.05 {
                                    let beside = [(0.05, 0), (-0.05, 0), (0, 0.05), (0, -0.05)].flatMap { (east: Float, north: Float) in body.crossings(x + east, y + north).map(\.height) }
                                    highest = max(highest, beside.max() ?? highest)
                                }
                                if let ground, ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                            } else if ground == nil {
                                holes.append((x, y))
                            }
                        }
                    }
                    print("DECISION-2545 \(place.id) \(name) \(level): \(spots) spots, the laid ground \(over) m over its floors at \(worst); \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 120, place.id)
                    XCTAssertLessThan(over, -0.05, "\(place.id) \(name) \(level): the laid ground over its floor at \(worst)")
                    XCTAssertEqual(holes.count, 0, "\(place.id) \(name) \(level): no ground")
                }
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it.
    func testTheirNeighboursAreDrawn() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
            var (builder, frame) = try Self.scene(place)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Self.bodies(place)[0]
            var gone: [[Map3DPoint]] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: try Self.tiles(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }, middle = Self.middle(ring)
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > empty else { continue }
                if Sites.triangles(alone) > placed { stays.append(ring) } else { gone.append(ring) }
            }
            // A neighbour's corner may be a hand's breadth in it, no more.
            let within = stays.filter { ring in
                ring.contains { corner in
                    [(0.3, 0), (-0.3, 0), (0, 0.3), (0, -0.3)].allSatisfy { (east: Float, south: Float) in
                        !body.crossings(corner.x + east, -(corner.z + south)).isEmpty
                    }
                }
            }
            func holds(_ rings: [[Map3DPoint]], _ spot: (east: Float, north: Float)) -> Bool {
                rings.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) }
            }
            print("DECISION-2545 \(id): not drawn \(gone.map { Self.middle($0) }.map { "(\($0.x), \(-$0.z))" }); \(stays.count) drawn within \(reach) m, \(within.count) with a corner over 0.3 m in it")
            XCTAssertEqual(gone.count, place.own, "\(id): only its own are not drawn")
            for ring in gone {
                let middle = Self.middle(ring)
                XCTAssertTrue(abs(middle.x) < landmark.size.x / 2 && abs(middle.z) < landmark.size.y / 2, "\(id): a neighbour at \(middle) is not drawn")
            }
            XCTAssertGreaterThan(stays.count, landmark.keeps.count, id)
            XCTAssertEqual(within.count, 0, "\(id): a neighbour in it")
            for spot in landmark.keeps { XCTAssertTrue(holds(stays, spot), "\(id): the house at \(spot)") }
        }
    }

    /// No street for cars, as wide as the map draws it, comes through any, and
    /// none of Hong Kong's footbridges, their stairs or the slopes' walls.
    func testTheStreetsAndFootbridgesAreClear() throws {
        for place in Self.places {
            let id = place.id, scene = try Self.scene(place), (builder, frame) = scene, foot = Self.foot(place, builder), bodies = Self.bodies(place)
            let map = try Self.map(place, scene)
            var near = 0, touching = Set<String>(), clear = Float.infinity
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 150 else { continue }
                    near += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -15...15 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 15)
                            let over = (bodies.compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min() ?? .infinity) - (builder.steadyGround(x: p.x, z: p.z) - foot)
                            clear = min(clear, over)
                            if over < Self.clearance { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            XCTAssertGreaterThan(near, 3, id)
            XCTAssertEqual(touching, [], id)

            let heights = try XCTUnwrap(try Self.ground().heights), bridges = try XCTUnwrap(heights.footbridges)
            var walks = builder
            walks.nearMeshes = [:]
            walks.closeMeshes = [:]
            walks.addHongKongWalkways(footbridges: bridges, slopes: heights.slopes, frame: frame)
            // A slope's face lies on the ground, under its floors
            // (``testTheLaidGround``); what rises over that is a bridge or a wall.
            let drawn = (Array(walks.nearMeshes.values) + Array(walks.closeMeshes.values)).flatMap(Self.corners)
            let standing = drawn.filter { triangle in
                triangle.contains { $0.y > walks.steadyGround(x: $0.x, z: $0.z) + 0.5 }
            }
            let closest = standing.flatMap { $0 }.map { hypot($0.x, $0.z) }.min() ?? .infinity
            // A triangle in it: one that has a point between its floor and
            // its roof there.
            let inside = standing.filter { triangle in
                let middle = (triangle[0] + triangle[1] + triangle[2]) * (1 / 3)
                return (triangle + [middle]).contains { corner in
                    let heights = bodies[0].crossings(corner.x, -corner.z).map { $0.height + foot }
                    return heights.contains { $0 > corner.y } && heights.contains { $0 < corner.y }
                }
            }
            print("DECISION-2545 \(id): \(near) stretches of street round it, \(clear) m clear over them; \(drawn.count) triangles of footbridges and slopes, \(standing.count) over the ground, the nearest corner \(closest) m from its middle, \(inside.count) in it")
            XCTAssertFalse(drawn.isEmpty, "\(id): footbridges and slopes")
            XCTAssertEqual(inside.count, 0, "\(id): a footbridge or a wall in it")
        }
    }

    /// The post office's ground is listed before the Blue House's, whose
    /// corners it shares two of: every corner of the ground drawn under the
    /// Blue House is still at the height decision 2396 gave it, and it stands
    /// where it stood. So does Mei Ho House, below the magistracy, which cuts
    /// its courts out of the hill and levels none of it.
    func testTheLandmarksBesideThemStay() throws {
        let blueHouse = Map3DHKBlueHouse.registration, outline = Map3DHKBlueHouse.ground.corners.filter { abs($0.east) < 40 }
        XCTAssertEqual(outline.count, 6)
        let (west, east) = (outline.map(\.east).min()!, outline.map(\.east).max()!), (south, north) = (outline.map(\.north).min()!, outline.map(\.north).max()!)
        XCTAssertTrue(-blueHouse.size.x / 2 - 3 > west && blueHouse.size.x / 2 + 3 < east && -blueHouse.size.y / 2 - 3 > south && blueHouse.size.y / 2 + 3 < north,
                      "the corners round it hold all the ground under it")
        let (blue, _) = try Self.lay(blueHouse, try Self.begun())
        for corner in outline {
            XCTAssertEqual(blue.steadyGround(x: corner.east, z: -corner.north), corner.height, accuracy: 0.05, "the Blue House: the corner at \(corner)")
        }
        XCTAssertEqual(max(blue.steadyGround(x: 0, z: 0), blueHouse.baseHeight) - blueHouse.sink, 6.94, accuracy: 0.001)
        let meiHo = Map3DHKMeiHoHouse.registration, (beside, _) = try Self.lay(meiHo, try Self.begun())
        XCTAssertEqual(max(beside.steadyGround(x: 0, z: 0), meiHo.baseHeight) - meiHo.sink, 12.789, accuracy: 0.001)
        XCTAssertNil(Map3DSurveyedGrounds.grounds.first { $0.id == Self.magistracy.id })
        let grounds = Map3DSurveyedGrounds.grounds.map(\.id)
        XCTAssertLessThan(try XCTUnwrap(grounds.firstIndex(of: Self.postOffice.id)), try XCTUnwrap(grounds.firstIndex(of: blueHouse.id)))
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for place in Self.places {
            let (builder, _) = try Self.scene(place)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(place.site), cityTiles: [], heights: try Self.ground().heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { !Self.bodies(place)[0].crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2545 \(place.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(place.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(place.id): nothing round it")
        }
    }

    /// With the real lines round them laid each still stands, on the same
    /// foot, no track in it.
    func testBesideTheLinesLaid() async throws {
        for place in Self.places {
            var (after, frame) = try await Self.bought(place)
            let before = Self.foot(place, try Self.scene(place).builder), foot = Self.foot(place, after), lines = after.state.track.trackLines
            var nearest: [String: Float] = [:]
            for line in lines {
                for (a, b) in zip(line.points, line.points.dropFirst()) {
                    nearest["\(line.kind)"] = min(nearest["\(line.kind)"] ?? .infinity, Map3DScene.Builder.distance(.zero, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)))
                }
            }
            print("DECISION-2545 \(place.id) bought: its foot \(foot) (\(before) before), the nearest track \(nearest)")
            XCTAssertEqual(foot, before, accuracy: 0.001, "\(place.id): its foot moved")
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id): gone with the lines laid")
            for line in lines where line.kind != .tunnel {
                XCTAssertTrue(line.points.allSatisfy { Self.bodies(place)[0].crossings($0.x, -$0.z).isEmpty }, "\(place.id): a track in it")
            }
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for place in Self.places {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Self.scene(place)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(place.id), stands, "\(place.id) \(kind)")
            }
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for place in Self.places {
            let landmark = place.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(place.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), painted(landmark.floodlit), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), painted(landmark.glass), name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2545 \(name): floodlit \(lit), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                XCTAssertGreaterThan(lit, 0, name)
                XCTAssertLessThan(lit, 0.2, name)
            }
        }
    }

    // MARK: - Made once, let go at the end

    private static var solids: [String: [Solid]] = [:]
    private static var world: GameWorld?
    private static var laid: [Bool: Task<GameWorld, Error>] = [:]
    private static var scenes: [String: Scene] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            (world, laid) = (nil, [:])
            solids = [:]
            scenes = [:]
        }
        super.tearDown()
    }

    /// Its near and far models.
    private static func bodies(_ place: Place) -> [Solid] {
        if let made = solids[place.id] { return made }
        let made = [true, false].map { Solid(place.landmark.model(full: $0)) }
        solids[place.id] = made
        return made
    }

    private static func ground() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["hongkong"]).get()
    }

    private static func tiles() throws -> FootprintTiles {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    /// The real map round one, its service roads cut off at the surveyed
    /// places as the scene draws it, or as it is mapped.
    private static func map(_ place: Place, _ scene: Scene, cut: Bool = true) throws -> Map3DBaseMap {
        let (builder, frame) = scene
        let map = Map3DBaseMap(tiles: try Sites.baseMap(place.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        return cut ? map.cuttingServiceRoads(at: builder.surveyedPaths(frame: frame)) : map
    }

    /// Hong Kong as the game begins.
    private static func begun() throws -> GameWorld {
        if let world { return world }
        var made = GameWorld.newOverseasGame(try ground())
        try made.mapGround()
        world = made
        return made
    }

    /// Hong Kong with the real lines laid within 2.5 km of the middle of the
    /// two on the island or of the three in Kowloon, and the scene round one.
    private static func bought(_ place: Place) async throws -> Scene {
        if let scene = scenes["bought \(place.id)"] { return scene }
        let isIsland = island.contains(place.id)
        let task = laid[isIsland] ?? Task { @MainActor () throws -> GameWorld in
            let ground = try ground()
            var world = try begun()
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try HongKongRailwaysTests.railways()
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 2_500 * Double(WorldCoordinate.unitsPerMetre)
            let at = isIsland ? frame.worldPosition(latitude: 22.2748, longitude: 114.1843) : frame.worldPosition(latitude: 22.3187, longitude: 114.1701)
            let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            return session.world
        }
        laid[isIsland] = task
        let scene = try lay(place, try await task.value)
        scenes["bought \(place.id)"] = scene
        return scene
    }

    private static func scene(_ place: Place) throws -> Scene {
        if let scene = scenes[place.id] { return scene }
        let scene = try lay(place, try begun())
        scenes[place.id] = scene
        return scene
    }

    /// The scene round one, the ground as the map draws it, its middle so far
    /// east and north of the landmark.
    private static func lay(_ place: Place, _ world: GameWorld, east: Double = 0, north: Double = 0) throws -> Scene {
        try lay(place.landmark, world, east: east, north: north)
    }

    private static func lay(_ landmark: Map3DLandmarkRegistration, _ world: GameWorld, east: Double = 0, north: Double = 0) throws -> Scene {
        let ground = try ground(), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre), half = 400 * metre
        var at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        // The world's y runs south.
        (at.x, at.y) = (at.x + east * metre, at.y - north * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        builder.populateTrackLinesForClearance(snapshot)
        return (builder, frame)
    }

    private static func foot(_ place: Place, _ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), place.landmark.baseHeight) - place.landmark.sink
    }

    private static func middle(_ ring: [Map3DPoint]) -> Map3DPoint {
        ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
