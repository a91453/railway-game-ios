import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2497: the Former Kowloon British School, Lui Seng Chun, Mei Ho
/// House and the Kowloon Mosque in Hong Kong and Donglong Temple in Donggang,
/// from the studio's models: where they were surveyed, the ground over none
/// of their floors and no footing in the air, the real lines round them laid
/// too; clear of the streets; of the real buildings only their own not drawn
/// again, no tree or lamp of the map's in them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2497LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private struct Place {
        let site: Sites.Site
        /// Its foot over the datum (as the game begins, wherever that is, and
        /// with the lines laid), how deep its shallowest footing is in the
        /// drawn ground at least, and the real buildings that are its own.
        let foot: ClosedRange<Float>, buried: Float, own: Int
        var landmark: Map3DLandmarkRegistration { site.landmark }
        /// How far over a street what stands over it is at least.
        var clearance: Float { landmark.id == "hk-landmark-lui-seng-chun" ? 3.6 : 4.5 }
        /// How far into the drawn street what stands lower may come: the map
        /// draws Tong Mi Road wider than it is, up to the shophouse's
        /// columns.
        var intoStreet: Float { landmark.id == "hk-landmark-lui-seng-chun" ? 1 : 0 }

        init(_ landmark: Map3DLandmarkRegistration, _ origin: (latitude: Double, longitude: Double), _ faces: (near: Int, far: Int),
             foot: ClosedRange<Float>, buried: Float, own: Int) {
            site = Sites.Site(landmark: landmark, origin: origin, middle: .zero, triangles: faces, floor: 0)
            (self.foot, self.buried, self.own) = (foot, buried, own)
        }
    }

    private static let school = Place(Map3DHKKowloonBritishSchool.registration, (22.301582017895793, 114.17219715505217), (4_998, 2_198), foot: 18.3...18.6, buried: 1.2, own: 1)
    private static let shophouse = Place(Map3DHKLuiSengChun.registration, (22.32483048794985, 114.16505523628462), (4_980, 2_178), foot: 3.9...4.1, buried: 0.9, own: 1)
    private static let house = Place(Map3DHKMeiHoHouse.registration, (22.334013583224625, 114.16369267331406), (5_500, 2_396), foot: 12.7...12.9, buried: 0.9, own: 1)
    private static let mosque = Place(Map3DHKKowloonMosque.registration, (22.29872399423985, 114.1717182331718), (5_496, 2_398), foot: 9.4...9.9, buried: 0.9, own: 1)
    private static let temple = Place(Map3DDonggangDonglongTemple.registration, (22.463160102848384, 120.44826483300618), (5_990, 2_588), foot: -0.35...(-0.15), buried: 0.5, own: 1)
    private static let places = [school, shophouse, house, mosque, temple]

    /// Every triangle kept, near and far in one box, registered at the
    /// studio's origin, the middle of its plan.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.latitude, place.site.origin.latitude, accuracy: 1e-9, id)
            XCTAssertEqual(landmark.longitude, place.site.origin.longitude, accuracy: 1e-9, id)
            for (full, faces) in [(true, place.site.triangles.near), (false, place.site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.1, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Every footing goes down into the drawn ground, whichever of its 64 m
    /// squares the game began on in Taiwan, and with Hong Kong's real lines
    /// laid.
    func testNoFootingShows() async throws {
        for place in Self.places {
            let landmark = place.landmark, half = landmark.size
            var feet: [(x: Float, y: Float, bottom: Float)] = []
            for body in [true, false].map({ Solid(landmark.model(full: $0)) }) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 1.1) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 1.1) {
                        if let bottom = body.crossings(x, y).map(\.height).min(), bottom < landmark.sink - 0.1 { feet.append((x, y, bottom)) }
                    }
                }
            }
            var scenes = try (0..<(landmark.map == "taiwan" ? 64 : 1)).map { try Self.scene(place, east: Double($0 % 8) * 8, north: Double($0 / 8) * 8).builder }
            if landmark.map == "hongkong" { scenes.append(try Self.scene(place, try await Self.bought()).builder) }
            var low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            for builder in scenes {
                let foot = Self.foot(place, builder)
                foots.insert(foot)
                for spot in feet {
                    let buried = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                    if buried < low { (low, bare) = (buried, (spot.x, spot.y)) }
                }
            }
            print("DECISION-2497 \(landmark.id): \(feet.count) footings in \(scenes.count) scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feet.count, 100, landmark.id)
            XCTAssertGreaterThan(low, place.buried, "\(landmark.id): a footing in the air at \(bare)")
            for foot in foots { XCTAssertTrue(place.foot.contains(foot), "\(landmark.id): its foot at \(foot)") }
        }
    }

    /// The ground as the map lays it, its lawns, parks and ponds too, the
    /// lines round them laid or not: under every court and floor, and no hole
    /// beside them.
    func testTheLaidGround() async throws {
        for place in Self.places {
            let landmark = place.landmark, half = landmark.size
            let bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            var scenes = [("as begun", try Self.scene(place))]
            if landmark.map == "hongkong" {
                scenes.append(("bought", try Self.scene(place, try await Self.bought())))
            } else if landmark.map == "taiwan" {
                scenes += try [(24.0, 40.0), (48, 16)].map { ("from \($0)", try Self.scene(place, east: $0.0, north: $0.1)) }
            }
            for (name, scene) in scenes {
                var (builder, frame) = scene
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id) \(name)")
                let foot = Self.foot(place, builder)
                builder.nearMeshes = [:]
                builder.target = .near
                builder.addGround(water: false)
                builder.addTerraceBeds()
                let cover = Map3DBaseMap(tiles: try Sites.baseMap(place.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                _ = builder.addBaseMap(Map3DBaseMap(areas: cover.areas))
                // The court behind Mei Ho House is paved with its walls.
                let paving = builder.state.terraces.walls[landmark.id].map { [$0] } ?? []
                let laid = Tops((Array(builder.nearMeshes.values) + paving).flatMap(Self.corners)
                    .filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
                for (body, level) in zip(bodies, ["near", "far"]) {
                    var spots = 0, covered: [(x: Float, y: Float)] = [], over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = []
                    for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: 0.9) {
                        for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: 0.9) {
                            let ground = laid.heights(x, -y).max().map { $0 - foot }
                            if let highest = body.crossings(x, y).map(\.height).max() {
                                spots += 1
                                if let ground, ground - highest > -0.05 { covered.append((x, y)) }
                                if let ground, ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                            } else if ground == nil {
                                holes.append((x, y))
                            }
                        }
                    }
                    print("DECISION-2497 \(landmark.id) \(name) \(level): \(spots) spots, the laid ground \(over) m over their floors at \(worst), \(covered.count) spots covered \(covered.map { "\(Int($0.x)) \(Int($0.y))" }); \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 250, landmark.id)
                    // The pavement closes over the lowest steps up to the
                    // mosque's front and the school's west one, and over
                    // nothing else.
                    let steps = covered.filter { spot in
                        switch landmark.id {
                        case Self.mosque.landmark.id: spot.x > 15.5
                        case Self.school.landmark.id: spot.x < -11 && spot.y < -14
                        default: false
                        }
                    }
                    XCTAssertEqual(steps.count, covered.count, "\(landmark.id) \(name) \(level): the laid ground over \(covered)")
                    XCTAssertLessThanOrEqual(covered.count, 25, "\(landmark.id) \(name) \(level)")
                    XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name) \(level): no ground")
                }
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it.
    func testTheirNeighboursAreDrawn() throws {
        for place in Self.places {
            let landmark = place.landmark, id = landmark.id, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
            var (builder, frame) = try Self.scene(place)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Solid(landmark.model(full: true))
            var gone: [String] = [], other: [String] = [], stays: [[Map3DPoint]] = [], known: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: try Self.tiles(landmark.map), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                known.append(ring)
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > empty else { continue }
                // Its own stand within its box; one further off is a neighbour,
                // unless it is another landmark's own (St Andrew's Church by
                // the school).
                if Sites.triangles(alone) > placed { stays.append(ring) } else if abs(middle.x) < landmark.size.x / 2, abs(middle.z) < landmark.size.y / 2 { gone.append("(\(middle.x), \(-middle.z))") } else {
                    let others = Map3DLandmarkRegistry.landmarks.contains {
                        guard $0.map == landmark.map, $0.id != id else { return false }
                        let at = frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)
                        let spot = builder.point(x: at.x, y: at.y, height: 0) - middle
                        return abs(spot.x) < $0.size.x / 2 && abs(spot.z) < $0.size.y / 2
                    }
                    if !others { other.append("(\(middle.x), \(-middle.z))") }
                }
            }
            // Wall to wall with it, a neighbour's corner may be a hand's
            // breadth in it, no more.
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
            let unmapped = landmark.keeps.filter { !holds(known, $0) }, lost = landmark.keeps.filter { holds(known, $0) && !holds(stays, $0) }
            print("DECISION-2497 \(id): not drawn \(gone.count) \(gone), further off \(other); \(stays.count) drawn within \(reach) m, \(within.count) with a corner over 0.3 m in it; keeps not there \(lost), not mapped \(unmapped)")
            XCTAssertEqual(gone.count, place.own, id)
            XCTAssertEqual(other, [], "\(id): a neighbour is not drawn")
            XCTAssertGreaterThan(stays.count, landmark.keeps.count, id)
            XCTAssertEqual(within.count, 0, "\(id): a neighbour in it")
            XCTAssertTrue(lost.isEmpty, "\(id): \(lost)")
            XCTAssertTrue(unmapped.isEmpty, "\(id): \(unmapped)")
        }
    }

    /// No street for cars, as wide as the map draws it, comes through any;
    /// the upper storeys of the shophouse reach over the edge of one, as they
    /// do over the pavement.
    func testTheStreetsAreClear() throws {
        for place in Self.places {
            let id = place.landmark.id, (builder, frame) = try Self.scene(place), foot = Self.foot(place, builder)
            let bodies = [true, false].map { Solid(place.landmark.model(full: $0)) }
            let map = Map3DBaseMap(tiles: try Sites.baseMap(place.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var near = 0, touching = Set<String>(), clear = Float.infinity, into: Float = 0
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
                            let ground = builder.steadyGround(x: p.x, z: p.z) - foot
                            let over = (bodies.compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min() ?? .infinity) - ground
                            clear = min(clear, over)
                            if over < place.clearance {
                                touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))")
                                into = max(into, half * (1 - Float(abs(across)) / 15))
                            }
                        }
                    }
                }
            }
            print("DECISION-2497 \(id): \(near) stretches of street round it, \(clear) m clear over them, touching \(touching.sorted()), \(into) m into them")
            XCTAssertGreaterThan(near, 3, id)
            XCTAssertLessThanOrEqual(into, place.intoStreet, id)
            if place.intoStreet == 0 { XCTAssertEqual(touching, [], id) }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for place in Self.places {
            let landmark = place.landmark, (builder, _) = try Self.scene(place)
            let heights = landmark.map == "taiwan" ? try Map3DPlacementAuditLandmarksTests.taiwanHeights.get() : try Self.ground(landmark.map).heights
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(place.site), cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2497 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    /// With the real lines round them laid each still stands, on the same
    /// foot, no track in it.
    func testBesideTheLinesLaid() async throws {
        for place in Self.places where place.landmark.map == "hongkong" {
            let landmark = place.landmark, body = Solid(landmark.model(full: true))
            var (after, frame) = try Self.scene(place, try await Self.bought())
            let foot = Self.foot(place, after), lines = after.state.track.trackLines
            let nearest = lines.flatMap { line in zip(line.points, line.points.dropFirst()).map { ($0, $1, line.kind) } }
                .map { (Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)), "\($2)") }.min { $0.0 < $1.0 }
            print("DECISION-2497 \(landmark.id) bought: its foot \(foot), the nearest track \(nearest.map { "\($0)" } ?? "none")")
            XCTAssertTrue(place.foot.contains(foot), "\(landmark.id): its foot at \(foot)")
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id): gone with the lines laid")
            for line in lines where line.kind != .tunnel {
                XCTAssertTrue(line.points.allSatisfy { body.crossings($0.x, -$0.z).isEmpty }, "\(landmark.id): a track in it")
            }
        }
    }

    /// The real lines nearest each.
    func testTheRealLinesPassThemBy() throws {
        for place in Self.places {
            let landmark = place.landmark, (builder, frame) = try Self.scene(place)
            var nearest: [String: Float] = [:]
            for line in try Self.railways(landmark.map).lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, Map3DScene.Builder.distance(.zero, a, b))
                }
            }
            let closest = nearest.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3)
            print("DECISION-2497 \(landmark.id): the nearest real lines \(closest.map { "\($0.key) \($0.value) m" })")
            XCTAssertFalse(closest.isEmpty, landmark.id)
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for place in Self.places {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Self.scene(place)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(place.landmark.id), stands, "\(place.landmark.id) \(kind)")
            }
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for place in Self.places {
            let landmark = place.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertTrue(colours(Map3DVertex.floodlit).isSubset(of: painted(landmark.floodlit)), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), painted(landmark.glass), name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2497 \(name): floodlit \(lit), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                XCTAssertEqual(lit > 0, !landmark.floodlit.isEmpty, name)
                XCTAssertLessThan(lit, 0.5, name)
            }
        }
    }

    // MARK: -

    private static func foot(_ place: Place, _ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), place.landmark.baseHeight) - place.landmark.sink
    }

    private static func ground(_ map: String) throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[map]).get()
    }

    private static func railways(_ map: String) throws -> RealRailways {
        switch map {
        case "taiwan": try TRADemoTests.railways()
        default: try HongKongRailwaysTests.railways()
        }
    }

    private static func tiles(_ map: String) throws -> FootprintTiles {
        guard map != "taiwan" else { return try LandmarkAlignmentDumpTests.tiles.get() }
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(try XCTUnwrap(OverseasMap.allCases.first { $0.packFolder == map })))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    /// Hong Kong with the real lines within 3.2 km of the shophouse laid,
    /// once for the tests that ask.
    private static var laid: Task<GameWorld, Error>?

    private static func bought() async throws -> GameWorld {
        let task = laid ?? Task { @MainActor () throws -> GameWorld in
            let ground = try ground("hongkong")
            var world = GameWorld.newOverseasGame(ground)
            world.setUnlimitedFunds(true)
            try world.mapGround()
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try HongKongRailwaysTests.railways()
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 3_200 * Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: shophouse.landmark.latitude, longitude: shophouse.landmark.longitude)
            let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            return session.world
        }
        laid = task
        return try await task.value
    }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it: in Taiwan of a game begun so far east and north of it, or of
    /// the world given.
    private static func scene(_ place: Place, _ played: GameWorld? = nil, east: Double = 0,
                              north: Double = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        guard let world = played else {
            var (builder, frame) = try Sites.scene(place.site, east: east, north: north)
            builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
            return (builder, frame)
        }
        let ground = try ground(place.landmark.map), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: place.landmark.latitude, longitude: place.landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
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

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
