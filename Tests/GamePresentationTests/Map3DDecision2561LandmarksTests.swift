import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2561: five of Kyoto's World Heritage temples and shrines,
/// Kinkaku-ji, Ryoan-ji, Tenryu-ji, Daigo-ji and Shimogamo Shrine, from the
/// author's own models: where they were surveyed, to the last digit, every
/// shell of them closed; the ground over none of their floors, shores and
/// gravel and no footing in the air, the real lines laid too; clear of the
/// streets; of the real buildings only their own not drawn again, no tree or
/// lamp of the map's in them and no other landmark; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
///
/// The worlds and scenes are made once, read by every test and let go when
/// the class is done; a test that changes one changes its own copy.
@MainActor
final class Map3DDecision2561LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops
    private typealias Scene = (builder: Map3DScene.Builder, frame: RealWorldFrame)

    private struct Place {
        let site: Sites.Site
        /// Its foot over the sea, how deep its shallowest footing is in the
        /// drawn ground at least, and the real buildings that are its own.
        let foot: Float, buried: Float, own: Int
        var landmark: Map3DLandmarkRegistration { site.landmark }
        var id: String { landmark.id }

        init(_ landmark: Map3DLandmarkRegistration, _ origin: (latitude: Double, longitude: Double), _ faces: (near: Int, far: Int),
             foot: Float, buried: Float, own: Int) {
            site = Sites.Site(landmark: landmark, origin: origin, middle: .zero, triangles: faces, floor: 0)
            (self.foot, self.buried, self.own) = (foot, buried, own)
        }
    }

    private static let kinkakuji = Place(Map3DKinkakuji.registration, (35.0392824104447, 135.7288942182946), (5_996, 2_634), foot: 91.95, buried: 1, own: 10)
    private static let ryoanji = Place(Map3DRyoanji.registration, (35.034492244216835, 135.71833547921727), (5_476, 2_364), foot: 93.3, buried: 1, own: 4)
    private static let tenryuji = Place(Map3DTenryuji.registration, (35.015750557503026, 135.6738572555503), (5_992, 2_618), foot: 38.4, buried: 1, own: 7)
    private static let daigoji = Place(Map3DDaigoji.registration, (34.95106189363996, 135.82223688014645), (5_992, 2_636), foot: 43.7, buried: 1, own: 6)
    private static let shimogamo = Place(Map3DShimogamoShrine.registration, (35.038867152, 135.772959014), (5_996, 2_602), foot: 58.13, buried: 0.9, own: 17)
    private static let places = [kinkakuji, ryoanji, tenryuji, daigoji, shimogamo]
    /// How far over a street what stands over it is at least.
    private static let clearance: Float = 4.5

    /// Every triangle kept, near and far in one box, registered where each
    /// was surveyed with every digit of it.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.map, "kansai", id)
            XCTAssertEqual(landmark.latitude, place.site.origin.latitude, id)
            XCTAssertEqual(landmark.longitude, place.site.origin.longitude, id)
            for (full, faces) in [(true, place.site.triangles.near), (false, place.site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
            let far = Set(landmark.model(full: false).vertices.map(\.color)), near = Set(landmark.model(full: true).vertices.map(\.color))
            XCTAssertTrue(far.isSubset(of: near), "\(id): a colour only its far model has")
        }
    }

    /// Every shell of them is closed: each side of a triangle is another's
    /// too, the other way round, so no wall or roof has a hole in it.
    func testTheirShellsAreClosed() {
        struct Corner: Hashable { let x: Int32, y: Int32, z: Int32 }
        struct Side: Hashable { let from: Corner, to: Corner }
        for place in Self.places {
            for full in [true, false] {
                let model = place.landmark.model(full: full)
                let corners = model.vertices.map { Corner(x: Int32(($0.x * 100).rounded()), y: Int32(($0.y * 100).rounded()), z: Int32(($0.z * 100).rounded())) }
                var open: [Side: Int] = [:]
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let triangle = (0..<3).map { corners[Int(model.indices[at + $0])] }
                    for side in 0..<3 {
                        let (from, to) = (triangle[side], triangle[(side + 1) % 3])
                        guard from != to else { continue }
                        open[Side(from: from, to: to), default: 0] += 1
                        open[Side(from: to, to: from), default: 0] -= 1
                    }
                }
                let holes = open.filter { $0.value != 0 }
                XCTAssertEqual(holes.count, 0, "\(place.id) \(full ? "near" : "far"): a side of one triangle only, \(holes.first.map { "\($0)" } ?? "")")
            }
        }
    }

    /// Each stands on ground its listed corners fix, every one of them on a
    /// corner of the map's grid, and none levels any.
    func testTheirGroundIsFixedCornerByCorner() throws {
        for place in Self.places {
            let ground = try XCTUnwrap(Map3DSurveyedGrounds.grounds.first { $0.id == place.id }, place.id), (builder, frame) = try Self.scene(place)
            XCTAssertNil(ground.level, place.id)
            let fixed = builder.surveyedCorners(of: ground, frame: frame)
            XCTAssertEqual(fixed.count, ground.corners.count, "\(place.id): a corner off the grid")
            for (corner, listed) in zip(fixed, ground.corners) {
                XCTAssertEqual(builder.state.levels.height(row: corner.row, column: corner.column), listed.height, "\(place.id): \(listed)")
                XCTAssertEqual(builder.steadyGround(x: listed.east, z: -listed.north), listed.height, accuracy: 0.4, "\(place.id): \(listed)")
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
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 1.1) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 1.1) {
                        if let bottom = body.crossings(x, y).map(\.height).min(), bottom < 0.1 { feet.append((x, y, bottom)) }
                    }
                }
            }
            var low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            func look(_ scene: Scene, east: Float, north: Float) {
                let foot = Self.foot(place, scene.builder, x: -east, z: north)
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
            print("DECISION-2561 \(place.id): \(feet.count) footings in 17 scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feet.count, 150, place.id)
            XCTAssertGreaterThan(low, place.buried, "\(place.id): a footing in the air at \(bare)")
            for foot in foots { XCTAssertEqual(foot, place.foot, accuracy: 0.02, "\(place.id): its foot") }
        }
    }

    /// The ground as the map lays it, its lawns, woods and ponds too, the
    /// lines round them laid or not: under every floor, shore and bed of
    /// gravel, and no hole beside them.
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
                _ = builder.addBaseMap(Map3DBaseMap(areas: try Self.map(place, scene).areas))
                let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners)
                    .filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
                for (body, level) in zip(Self.bodies(place), ["near", "far"]) {
                    var spots = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = []
                    for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: 0.9) {
                        for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: 0.9) {
                            let ground = laid.heights(x, -y).max().map { $0 - foot }
                            if let highest = body.crossings(x, y).map(\.height).max() {
                                spots += 1
                                if let ground, ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                            } else if ground == nil {
                                holes.append((x, y))
                            }
                        }
                    }
                    print("DECISION-2561 \(place.id) \(name) \(level): \(spots) spots, the laid ground \(over) m over its floors at \(worst); \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 700, place.id)
                    XCTAssertLessThan(over, -0.05, "\(place.id) \(name) \(level): the laid ground over its floor at \(worst)")
                    XCTAssertEqual(holes.count, 0, "\(place.id) \(name) \(level): no ground")
                }
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, as the plan
    /// of each says without a list (``Map3DLandmarkRegistration/replaces``),
    /// every one each was told to leave stands, and none of those drawn has a
    /// corner in it.
    func testTheirNeighboursAreDrawn() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
            XCTAssertTrue(landmark.replaces.isEmpty, id)
            var (builder, frame) = try Self.scene(place)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Self.bodies(place)[0]
            var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: try Self.tiles(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > empty else { continue }
                if Sites.triangles(alone) > placed { stays.append(ring) } else { gone.append(middle) }
            }
            let within = stays.filter { $0.contains { !body.crossings($0.x, -$0.z).isEmpty } }
            print("DECISION-2561 \(id): not drawn \(gone.count) \(gone.map { "(\($0.x), \(-$0.z))" }); \(stays.count) drawn within \(reach) m, \(within.count) with a corner in it")
            XCTAssertEqual(gone.count, place.own, "\(id): only its own are not drawn")
            for middle in gone { XCTAssertFalse(body.crossings(middle.x, -middle.z).isEmpty, "\(id): a neighbour at \(middle) is not drawn") }
            XCTAssertGreaterThan(stays.count, 10, id)
            XCTAssertEqual(within.count, 0, "\(id): a neighbour in it")
            for spot in landmark.keeps {
                XCTAssertTrue(stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) }, "\(id): the house at \(spot)")
            }
        }
    }

    /// No street for cars, as wide as the map draws it, comes through any:
    /// over the lane to Daigo-ji's West Gate there are only its eaves.
    func testTheStreetsAreClear() throws {
        for place in Self.places {
            let id = place.id, scene = try Self.scene(place), builder = scene.builder, foot = Self.foot(place, builder)
            var near = 0, touching = Set<String>(), clear = Float.infinity
            for road in try Self.map(place, scene).groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 250 else { continue }
                    near += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -5...5 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 5)
                            let over = (Self.bodies(place).compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min() ?? .infinity) - (builder.steadyGround(x: p.x, z: p.z) - foot)
                            clear = min(clear, over)
                            if over < Self.clearance { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            print("DECISION-2561 \(id): \(near) stretches of street round it, \(clear) m clear over them, touching \(touching.sorted())")
            XCTAssertGreaterThan(near, 3, id)
            XCTAssertEqual(touching, [], id)
            XCTAssertEqual(clear.isFinite, place.id == Self.daigoji.id, "\(id): something of it over a street")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them, and between Daigo-ji's halls, stay. Ducks swim
    /// where the map has a pond, Kinkaku-ji's and Tenryu-ji's too.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for place in Self.places {
            let (builder, _) = try Self.scene(place)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(place.site), cityTiles: [], heights: try Self.ground().heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let fowl = Set(Map3DScene.Builder.waterfowlModels.values)
            let props = scene.chunks.flatMap(\.props).filter { !fowl.contains($0.model) }.map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let standing = props.filter { !Self.bodies(place)[0].crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2561 \(place.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(place.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(place.id): nothing round it")
        }
    }

    /// No other landmark stands in any: their boxes' half diagonals together
    /// are less than how far apart they are.
    func testNoOtherLandmarkStandsInThem() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: try Self.begun())), metre = Double(WorldCoordinate.unitsPerMetre)
        func middle(_ landmark: Map3DLandmarkRegistration) -> (x: Double, y: Double) {
            frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        }
        for place in Self.places {
            let at = middle(place.landmark), half = Double(hypot(place.landmark.size.x, place.landmark.size.y)) / 2
            var nearest = (id: "", apart: Double.infinity, gap: Double.infinity)
            for other in Map3DLandmarkRegistry.landmarks where other.map == "kansai" && other.id != place.id {
                let to = middle(other), apart = hypot(to.x - at.x, to.y - at.y) / metre
                let gap = apart - half - Double(hypot(other.size.x, other.size.y)) / 2
                if gap < nearest.gap { nearest = (other.id, apart, gap) }
            }
            print("DECISION-2561 \(place.id): nearest \(nearest.id), \(nearest.apart) m, \(nearest.gap) m between their boxes")
            XCTAssertGreaterThan(nearest.gap, 0, "\(place.id): \(nearest.id)")
        }
    }

    /// The real lines pass them by: none on the map is within a kilometre of
    /// their middles, and with the nearest of them bought each stands on the
    /// same foot and the same ground as before.
    func testTheRealLinesPassThemBy() async throws {
        for place in Self.places {
            let (before, frame) = try Self.scene(place)
            var nearest: [String: Float] = [:]
            for line in try KansaiRailwaysTests.railways().lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return before.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, Map3DScene.Builder.distance(.zero, a, b))
                }
            }
            let closest = nearest.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3)
            var (after, _) = try await Self.bought(place)
            var moved = Float.zero
            for x in stride(from: -place.landmark.size.x / 2, through: place.landmark.size.x / 2, by: 4) {
                for y in stride(from: -place.landmark.size.y / 2, through: place.landmark.size.y / 2, by: 4) {
                    moved = max(moved, abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y)))
                }
            }
            let lines = after.state.track.trackLines
            let drawn = lines.flatMap { line in zip(line.points, line.points.dropFirst()).map { Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)) } }.min()
            print("DECISION-2561 \(place.id): the nearest real lines \(closest.map { "\($0.key) \($0.value) m" }); bought, the nearest track of its scene \(drawn.map { "\($0) m" } ?? "none"), its ground moved \(moved) m")
            XCTAssertGreaterThan(try XCTUnwrap(closest.first).value, 1_000, place.id)
            XCTAssertNil(drawn, "\(place.id): a track in its scene")
            XCTAssertEqual(Self.foot(place, after), Self.foot(place, before), accuracy: 0.001, "\(place.id): its foot moved")
            XCTAssertLessThan(moved, 0.01, "\(place.id): its ground moved")
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id): gone with the lines laid")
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
            XCTAssertFalse(landmark.floodlit.isEmpty, place.id)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(place.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), [], name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2561 \(name): floodlit \(lit) of it")
                XCTAssertGreaterThan(lit, 0, name)
                XCTAssertLessThan(lit, 0.2, name)
            }
        }
    }

    // MARK: - Made once, let go at the end

    private static var solids: [String: [Solid]] = [:]
    private static var world: GameWorld?
    private static var laid: Task<GameWorld, Error>?
    private static var scenes: [String: Scene] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            (world, laid) = (nil, nil)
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

    private static func foot(_ place: Place, _ builder: Map3DScene.Builder, x: Float = 0, z: Float = 0) -> Float {
        max(builder.steadyGround(x: x, z: z), place.landmark.baseHeight) - place.landmark.sink
    }

    private static func ground() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
    }

    private static func tiles() throws -> FootprintTiles {
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    /// The real map round one.
    private static func map(_ place: Place, _ scene: Scene) throws -> Map3DBaseMap {
        Map3DBaseMap(tiles: try Sites.baseMap(place.site), frame: scene.frame, region: scene.builder.region,
                     originX: scene.builder.originX, originY: scene.builder.originY)
    }

    /// Kansai as the game begins.
    private static func begun() throws -> GameWorld {
        if let world { return world }
        var made = GameWorld.newOverseasGame(try ground())
        try made.mapGround()
        world = made
        return made
    }

    /// Kansai with the lines nearest them bought, Keihan's and Hankyu's main
    /// lines and the Tokaido Shinkansen, and the scene round one.
    private static func bought(_ place: Place) async throws -> Scene {
        if let scene = scenes["bought \(place.id)"] { return scene }
        let task = laid ?? Task { @MainActor () throws -> GameWorld in
            let session = try KansaiRailwaysTests.kansai(balance: Money(10_000_000_000_000), rules: .realistic)
            for id in ["keihan:KH", "hankyu:HK", "tokaidoshinkansen:TK"] {
                let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
                XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), "\(id): \(session.message?.text ?? "")")
            }
            return session.world
        }
        laid = task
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
        let ground = try ground(), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre), half = 400 * metre
        var at = frame.worldPosition(latitude: place.landmark.latitude, longitude: place.landmark.longitude)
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

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
