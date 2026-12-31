import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2492: the local history museum of Rovaniemi, Hong Kong City Hall,
/// St Andrew's Church in Tsim Sha Tsui, the Kaohsiung Museum of Fine Arts and
/// the shopping centre on Fuxing Road in Taichung, from the author's models:
/// where they were surveyed, wherever a game in Taiwan began and with the
/// lines round Hong Kong's two laid; the ground over none of their floors but
/// ledges, no footing in the air; the museum's river bank as surveyed; clear
/// of the streets; of the real buildings only their own not drawn again, no
/// tree or lamp of the map's in them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2492LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private struct Site: Sendable {
        let landmark: Map3DLandmarkRegistration
        let origin: (latitude: Double, longitude: Double)
        let faces: (near: Int, far: Int)
        /// Its foot over the sea on the map's ground; how far the beginning
        /// of a game may move that (Taiwan's grid lies otherwise in each).
        let foot: Float
        var within: Float = 0.05
        /// How far its foot may lie from there with the lines round it laid:
        /// the ground of a tunnel's cells is the world's own.
        var bought: Float = 0.05
        /// The real buildings' outlines not drawn again, and at least how
        /// many others round it are.
        let own: Int, neighbours: Int
        /// How far the ground lies over its doorsteps, or over the ledge
        /// round its foot up a slope, at most; 0 where it lies over nothing.
        var ledge: Float = 0
        var checks: Sites.Site { Sites.Site(landmark: landmark, origin: origin, middle: .zero, triangles: faces, floor: 0) }
        /// West, east, south and north of its middle.
        var box: [Float] { [-landmark.size.x / 2, landmark.size.x / 2, -landmark.size.y / 2, landmark.size.y / 2] }
    }

    private static let museum = Site(landmark: Map3DRovaniemiHeritageMuseum.registration, origin: (66.47997523192362, 25.741824367916166),
                                     faces: (5_470, 2_382), foot: 72.67, own: 13, neighbours: 2, ledge: 0.35)
    private static let cityHall = Site(landmark: Map3DHKCityHall.registration, origin: (22.282403821302676, 114.1615014189667),
                                       faces: (6_406, 2_798), foot: 3.98, bought: 0.2, own: 5, neighbours: 5)
    private static let church = Site(landmark: Map3DHKStAndrewsChurch.registration, origin: (22.30211949369266, 114.17251216752265),
                                     faces: (4_962, 2_178), foot: 16.31, own: 1, neighbours: 20)
    private static let gallery = Site(landmark: Map3DKaohsiungMuseumFineArts.registration, origin: (22.65650774773806, 120.2861992221256),
                                      faces: (5_966, 2_450), foot: 2.5, within: 0.15, own: 1, neighbours: 1)
    private static let mall = Site(landmark: Map3DTaichungFuxingMall.registration, origin: (24.135830149594195, 120.68767889203811),
                                   faces: (5_456, 2_400), foot: 70.65, within: 0.2, own: 1, neighbours: 10, ledge: 1.9)
    private static let sites = [museum, cityHall, church, gallery, mall]

    // MARK: - Read-only maps, built once for the class (decision 2513)

    private typealias Crew = Map3DFarViewTests.Crew

    /// What every scene here is laid from.
    private struct Files: Sendable {
        let heights: HeightGrid, water: WaterGrid
        /// The maps that are not Taiwan's, and every map's base map.
        var overseas: [String: OverseasGround] = [:]
        var baseMaps: [String: BaseMapTiles] = [:]
        let buildings: FootprintTiles
    }

    /// The scene round a site, its middle at the scene's, the ground as the
    /// map draws it. Only read: a test that goes on from it takes ``own``.
    private struct Laid: @unchecked Sendable {
        let builder: Map3DScene.Builder
        let frame: RealWorldFrame

        /// The builder as it was laid, for a test to change.
        var own: Map3DScene.Builder {
            var own = builder
            own.shared = Map3DSharedBuild()
            return own
        }

        func foot(of landmark: Map3DLandmarkRegistration) -> Float { max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink }
    }

    /// A site with its model's two bodies, its footings (the lowest of both a
    /// metre apart, where that is one) and its scene with no line laid.
    private struct Stood: @unchecked Sendable {
        let site: Site
        let near: Solid, far: Solid
        let feet: [(x: Float, y: Float, bottom: Float)]
        let laid: Laid
    }

    /// Where a site stands from one beginning, and its footing that is the
    /// least in the ground.
    private struct Beginning: Sendable {
        let foot: Float, low: Float, at: (Float, Float)
    }

    @MainActor
    private final class Shared {
        let files: Files
        let crew = Crew()
        let sites: [Stood]
        private let drawn: [Crew.Job<Map3DScene>]
        private var hongKong: GameWorld?
        private var bought: [String: Crew.Job<Laid>] = [:]

        init() throws {
            var files = Files(heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                              water: try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json")),
                              buildings: try LandmarkAlignmentDumpTests.tiles.get())
            for site in Map3DDecision2492LandmarksTests.sites where files.baseMaps[site.landmark.map] == nil {
                let map = site.landmark.map
                if map != "taiwan" { files.overseas[map] = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[map]).get() }
                files.baseMaps[map] = try Sites.baseMap(site.checks)
            }
            let ready = files, crew = self.crew
            self.files = ready
            let sites = try Map3DDecision2492LandmarksTests.sites.map { site in
                crew.job { _ in
                    let near = Solid(site.landmark.model(full: true)), far = Solid(site.landmark.model(full: false))
                    return Stood(site: site, near: near, far: far, feet: feet(site, [near, far]), laid: try scene(site, ready))
                }
            }.map { try $0.get() }
            self.sites = sites
            // The longest there is to wait for, so begun at once.
            drawn = sites.map { stood in crew.job { try drawnScene(stood, ready, $0) } }
        }

        /// What `work` finds of every site, side by side.
        func each<Found>(_ work: @escaping @Sendable (_ stood: Stood, _ files: Files, _ isCancelled: () -> Bool) throws -> Found) throws -> [(stood: Stood, found: Found)] {
            let files = self.files
            let jobs = sites.map { stood in crew.job { try work(stood, files, $0) } }
            return try zip(sites, jobs).map { ($0, try $1.get()) }
        }

        /// The scenes the game builds round them, with what `work` finds in each.
        func eachDrawn<Found>(_ work: @escaping @Sendable (_ stood: Stood, _ scene: Map3DScene, _ isCancelled: () -> Bool) throws -> Found) throws -> [(stood: Stood, found: Found)] {
            let jobs = try zip(sites, drawn).map { stood, scene in
                let scene = try scene.get()
                return crew.job { try work(stood, scene, $0) }
            }
            return try zip(sites, jobs).map { ($0, try $1.get()) }
        }

        /// The scene round `site` with the real lines round Hong Kong's two
        /// laid; `nil` for the others, which no line comes near
        /// (`testTheRealLinesPassThemBy`).
        func bought(_ site: Site) async throws -> Crew.Job<Laid>? {
            guard site.landmark.map == "hongkong" else { return nil }
            if let job = bought[site.landmark.id] { return job }
            let world: GameWorld
            if let hongKong { world = hongKong } else { world = try await layHongKong() }
            hongKong = world
            let files = self.files
            let job = crew.job { _ in try scene(site, files, world) }
            bought[site.landmark.id] = job
            return job
        }

        private func layHongKong() async throws -> GameWorld {
            let ground = try XCTUnwrap(files.overseas["hongkong"])
            var world = GameWorld.newOverseasGame(ground, start: 0)
            world.setUnlimitedFunds(true)
            try world.mapGround()
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try railways("hongkong")
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            // From Central over the harbour to Tsim Sha Tsui.
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 2_500 * Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: (cityHall.landmark.latitude + church.landmark.latitude) / 2,
                                         longitude: (cityHall.landmark.longitude + church.landmark.longitude) / 2)
            let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            return session.kept().world
        }
    }

    private static var kept: Shared?

    private static func shared() throws -> Shared {
        if let kept { return kept }
        let made = try Shared()
        kept = made
        return made
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            kept?.crew.end()
            kept = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// Every triangle kept, near and far in one box, registered at the
    /// studio's origin: the middle of its plan.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.latitude, site.origin.latitude, accuracy: 1e-9, id)
            XCTAssertEqual(landmark.longitude, site.origin.longitude, accuracy: 1e-9, id)
            for (full, faces) in [(true, site.faces.near), (false, site.faces.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                let ends = [vertices.map(\.x).min(), vertices.map(\.x).max(), vertices.map(\.y).min(), vertices.map(\.y).max(), vertices.map(\.z).min()]
                for (found, wanted) in zip(ends, site.box + [0]) { XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.03, "\(id) \(full)") }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// From each beginning of their maps' games (64 of Taiwan's, whose grid
    /// lies otherwise in each) their feet where they were surveyed and every
    /// footing down in the ground.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let shared = try Self.shared(), files = shared.files
        let jobs = shared.sites.map { stood in
            let starts = files.overseas[stood.site.landmark.map].map { max($0.layout.starts.count, 1) } ?? 64
            return (0..<starts).map { step in
                shared.crew.job { _ in
                    // The first is the one every test looks at.
                    let laid = try step == 0 ? stood.laid : files.overseas[stood.site.landmark.map] == nil
                        ? Self.scene(stood.site, files, east: Double(step % 8) * 8, north: Double(step / 8) * 8) : Self.scene(stood.site, files, start: step)
                    let foot = laid.foot(of: stood.site.landmark)
                    var low = Float.infinity, at: (Float, Float) = (0, 0)
                    for spot in stood.feet {
                        let buried = laid.builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                        if buried < low { (low, at) = (buried, (spot.x, spot.y)) }
                    }
                    return Beginning(foot: foot, low: low, at: at)
                }
            }
        }
        for (stood, jobs) in zip(shared.sites, jobs) {
            let site = stood.site, landmark = site.landmark, feet = stood.feet, beginnings = jobs.count
            var foots = Set<Float>(), low = Float.infinity, at: (Float, Float) = (0, 0)
            for job in jobs {
                let beginning = try job.get()
                foots.insert(beginning.foot)
                if beginning.low < low { (low, at) = (beginning.low, beginning.at) }
            }
            let ends = (least: try XCTUnwrap(foots.min()), most: try XCTUnwrap(foots.max()))
            print("DECISION-2492 \(landmark.id): its foot \(ends.least) to \(ends.most) m from \(beginnings) beginnings, \(feet.count) footings \(low) m or more in the ground, at \(at)")
            XCTAssertEqual(ends.least, site.foot, accuracy: site.within, landmark.id)
            XCTAssertEqual(ends.most, site.foot, accuracy: site.within, landmark.id)
            XCTAssertGreaterThan(feet.count, 5, landmark.id)
            XCTAssertGreaterThan(low, 0.9, "\(landmark.id): a footing in the air at \(at)")
        }
    }

    /// The ground as the map lays it, the lines round them laid or not: none
    /// over a floor, a court or a window, no hole beside them.
    func testTheLaidGround() async throws {
        let shared = try Self.shared()
        var jobs: [(site: Site, name: String, job: Crew.Job<LaidGround>)] = []
        for stood in shared.sites {
            jobs.append((stood.site, "before", shared.crew.job { try Self.laidGround(stood, stood.laid, $0) }))
            guard let bought = try await shared.bought(stood.site)?.get() else { continue }
            jobs.append((stood.site, "bought", shared.crew.job { try Self.laidGround(stood, bought, $0) }))
        }
        for (site, name, job) in jobs { checkLaid(site, name, try job.get()) }
    }

    /// The ground the map lays round a site, against its near and far model.
    private struct LaidGround: Sendable {
        struct Pass: Sendable {
            let full: Bool
            /// How far its lowest pane is over the ground, where it has any.
            var panes: Float?
            var spots = 0, over = -Float.infinity, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0, buried = Float.zero
        }
        let foot: Float, isBuilt: Bool
        var passes: [Pass] = []
    }

    private nonisolated static func laidGround(_ stood: Stood, _ scene: Laid, _ isCancelled: () -> Bool) throws -> LaidGround {
        let landmark = stood.site.landmark, box = stood.site.box, foot = scene.foot(of: landmark)
        var builder = scene.own
        var found = LaidGround(foot: foot, isBuilt: builder.addHongKongLandmarks(frame: scene.frame).contains(landmark.id))
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < box[1] + 70 && abs($0.z) < box[3] + 70 } })
        for (full, body) in [(true, stood.near), (false, stood.far)] {
            var pass = LaidGround.Pass(full: full)
            pass.panes = landmark.model(full: full).vertices.filter { $0.layer == LandmarkMesh.curtain }
                .map { $0.z + foot - (laid.heights($0.x, -$0.y).max() ?? -.infinity) }.min()
            // The highest of it over a point; and whether it is level there,
            // no skirt, which goes down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            for x in stride(from: box[0] - 1.77, to: box[1] + 2, by: 1.5) {
                if isCancelled() { throw CancellationError() }
                for y in stride(from: box[2] - 1.77, to: box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }
                    guard let highest = top(x, y) else {
                        if ground == nil { pass.holes.append((x, y)) }
                        continue
                    }
                    pass.spots += 1
                    guard let ground else { continue }
                    let rise = ground - highest
                    if rise > -0.02, !level(x, y, highest) {
                        pass.toes += 1
                        pass.buried = max(pass.buried, rise)
                    } else if rise > pass.over {
                        (pass.over, pass.worst) = (rise, (x, y))
                    }
                }
            }
            found.passes.append(pass)
        }
        return found
    }

    private func checkLaid(_ site: Site, _ name: String, _ found: LaidGround) {
        let landmark = site.landmark
        XCTAssertEqual(found.foot, site.foot, accuracy: name == "before" ? site.within : site.bought, "\(landmark.id) \(name)")
        XCTAssertTrue(found.isBuilt, "\(landmark.id) \(name)")
        XCTAssertEqual(found.passes.map(\.full), [true, false])
        for pass in found.passes {
            if let panes = pass.panes {
                print("DECISION-2492 \(landmark.id) \(name): its lowest pane \(panes) m over the ground")
                XCTAssertGreaterThan(panes, 0, "\(landmark.id) \(name): a window in the ground")
            }
            print("DECISION-2492 \(landmark.id) \(name) \(pass.full ? "near" : "far"): \(pass.spots) spots, the laid ground \(pass.over) m over their floors at \(pass.worst), over \(pass.toes) spots of their skirts, \(pass.buried) m at most; \(pass.holes.count) holes \(pass.holes.prefix(6))")
            XCTAssertGreaterThan(pass.spots, 150, name)
            XCTAssertLessThan(pass.over, site.ledge, "\(landmark.id) \(name): the laid ground at \(pass.worst)")
            XCTAssertLessThan(pass.toes, max(1, pass.spots / 100), "\(landmark.id) \(name): their skirts")
            XCTAssertLessThan(pass.buried, max(0.5, site.ledge), "\(landmark.id) \(name): a skirt")
            XCTAssertEqual(pass.holes.count, 0, "\(landmark.id) \(name): no ground")
        }
    }

    /// Of the real buildings only `own` are not drawn, nothing of a landmark
    /// is half a metre or more inside one that is, and those each was told to
    /// leave stand do.
    func testTheirNeighboursAreDrawn() throws {
        let found = try Self.shared().each { stood, files, isCancelled in
            let site = stood.site, id = site.landmark.id, reach = max(site.box[1], site.box[3]) + 60, frame = stood.laid.frame, body = stood.near
            var builder = stood.laid.own, bare = stood.laid.own
            let isBuilt = builder.addHongKongLandmarks(frame: frame).contains(id)
            builder.target = .near
            bare.target = .near
            func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
            let placed = triangles(builder), empty = triangles(bare)
            var spots: [Map3DPoint] = []
            for x in stride(from: site.box[0] + 0.1, to: site.box[1], by: 1) {
                for y in stride(from: site.box[2] + 0.1, to: site.box[3], by: 1) where !body.crossings(x, y).isEmpty { spots.append(Map3DPoint(x, 0, -y)) }
            }
            var gone: [String] = [], stays: [[Map3DPoint]] = [], within: [String] = []
            for building in Map3DFootprints(tiles: files.buildings, frame: frame, region: builder.region).buildings {
                if isCancelled() { throw CancellationError() }
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard abs(middle.x) < reach, abs(middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard triangles(before) > empty else { continue }
                guard triangles(alone) > placed else {
                    // Further off than its box it is another landmark's.
                    guard abs(middle.x) < site.box[1], abs(middle.z) < site.box[3] else { continue }
                    gone.append("(\(middle.x), \(-middle.z))")
                    continue
                }
                stays.append(ring)
                let inside = spots.filter { spot in
                    Map3DScene.Builder.comes(spot, within: 0, of: ring)
                        && zip(ring, ring.dropFirst() + ring.prefix(1)).allSatisfy { Map3DScene.Builder.distance(spot, $0, $1) > 0.5 }
                }
                if !inside.isEmpty { within.append("the building at (\(middle.x), \(-middle.z)) drawn in it, at \(inside.prefix(4))") }
            }
            return (isBuilt: isBuilt, gone: gone, stays: stays, within: within)
        }
        for (stood, (isBuilt, gone, stays, within)) in found {
            let site = stood.site, landmark = site.landmark, id = landmark.id
            XCTAssertTrue(isBuilt)
            XCTAssertEqual(within, [], id)
            print("DECISION-2492 \(id): \(gone.count) not drawn \(gone), \(stays.count) drawn")
            XCTAssertEqual(gone.count, site.own, "\(id): \(gone)")
            XCTAssertGreaterThanOrEqual(stays.count, site.neighbours, id)
            for keep in landmark.keeps {
                XCTAssertTrue(stays.contains { Map3DScene.Builder.comes(Map3DPoint(keep.east, 0, -keep.north), within: 0.05, of: $0) }, "\(id): no building at \(keep)")
            }
        }
    }

    /// With the lines round Hong Kong's two laid each still stands, on the
    /// same foot, no train through it.
    func testBesideTheirLines() async throws {
        let shared = try Self.shared()
        for stood in shared.sites {
            let site = stood.site, landmark = site.landmark
            guard let laid = try await shared.bought(site)?.get() else { continue }
            var after = laid.own
            let feet = stood.feet, foot = laid.foot(of: landmark)
            let low = try XCTUnwrap(feet.map { after.steadyGround(x: $0.x, z: -$0.y) - foot - $0.bottom }.min())
            let snapshot = after.world.railwaySnapshot(), body = stood.near
            let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
            let steps = lines.flatMap { zip($0, $0.dropFirst()) }
            let nearest = steps.map { Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)) }.min() ?? .infinity
            print("DECISION-2492 \(landmark.id) bought: its foot \(foot) m, its footings \(low) m or more in the ground, the nearest track \(nearest) m from its middle")
            XCTAssertEqual(foot, site.foot, accuracy: site.bought, landmark.id)
            XCTAssertGreaterThan(low, 0.9, landmark.id)
            XCTAssertLessThan(nearest, 700, "\(landmark.id): no line laid by it")
            XCTAssertTrue(after.addHongKongLandmarks(frame: laid.frame).contains(landmark.id), "\(landmark.id): gone with the lines laid")
            XCTAssertFalse(steps.contains { a, _ in abs(a.x) < 200 && abs(a.z) < 200 && !body.crossings(a.x, -a.z).isEmpty }, "\(landmark.id): a track in it")
        }
    }

    /// No real line of their maps comes within 60 m of one's middle (the
    /// nearest is the Tsuen Wan Line in its tunnel, 70 m from the church): those
    /// that were not laid above too.
    func testTheRealLinesPassThemBy() throws {
        var railways: [String: RealRailways] = [:]
        for stood in try Self.shared().sites {
            let landmark = stood.site.landmark, builder = stood.laid.builder, frame = stood.laid.frame
            var nearest: [String: Float] = [:]
            let real = try railways[landmark.map] ?? Self.railways(landmark.map)
            railways[landmark.map] = real
            for line in real.lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    let distance = Map3DScene.Builder.distance(.zero, a, b)
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, distance)
                }
            }
            let closest = nearest.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3)
            print("DECISION-2492 \(landmark.id): the nearest real lines \(closest.map { "\($0.key) \($0.value) m" })")
            XCTAssertGreaterThan(try XCTUnwrap(closest.first).value, 60, landmark.id)
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        let kinds = [(TrackSectionKind.surface, false), (.tunnel, true)]
        let found = try Self.shared().each { stood, _, _ in
            kinds.map { kind, _ in
                var crossed = stood.laid.own
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                return crossed.addHongKongLandmarks(frame: stood.laid.frame).contains(stood.site.landmark.id)
            }
        }
        for (stood, found) in found {
            XCTAssertEqual(found.count, kinds.count)
            for ((kind, stands), isBuilt) in zip(kinds, found) { XCTAssertEqual(isBuilt, stands, "\(stood.site.landmark.id) \(kind)") }
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses one is free from half a metre over the ground to
    /// five metres.
    func testTheStreets() throws {
        let church = Self.church.landmark.id
        let found = try Self.shared().each { stood, files, isCancelled in
            let landmark = stood.site.landmark, builder = stood.laid.own, frame = stood.laid.frame
            let foot = stood.site.foot, body = stood.near
            let map = Map3DBaseMap(tiles: try XCTUnwrap(files.baseMaps[landmark.map]), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                .cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
            var through: [String: (steps: Int, blocked: Int)] = [:]
            for road in map.groundRoads {
                if isCancelled() { throw CancellationError() }
                // The service road round St Andrew's Church is drawn 0.36 m
                // into the foot of its south transept.
                let half = Float(road.kind.width(ramp: road.isRamp) / 2) - (landmark.id == church ? 0.4 : 0)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01 else { continue }
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        let across = stride(from: Float(-1), through: 1, by: 0.05).map { p + side * $0 }
                        guard across.contains(where: { !body.crossings($0.x, -$0.z).isEmpty }) else { continue }
                        let blocked = across.contains { q in
                            let ground = max(builder.steadyGround(x: q.x, z: q.z) - foot, 0)
                            return [0.5, 1.5, 2.5, 3.5, 4.5, 5].contains { body.holds(q.x, -q.z, ground + $0) }
                        }
                        let key = "\(road.kind) \(Int(p.x / 20) * 20) \(Int(-p.z / 20) * 20)"
                        through[key, default: (0, 0)].steps += 1
                        if blocked { through[key, default: (0, 0)].blocked += 1 }
                    }
                }
            }
            return through
        }
        for (stood, through) in found {
            let landmark = stood.site.landmark
            print("DECISION-2492 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// In the scene as the game builds it nothing of the map's, its grass and
    /// parks among it (drawn some 0.2 m over the bare ground), lies over a
    /// floor, a court or a step under the sky.
    func testNothingOfTheMapsIsDrawnOverTheirFloors() throws {
        let found = try Self.shared().eachDrawn { stood, scene, isCancelled in
            let site = stood.site, body = stood.near
            let near = { (face: [Map3DPoint]) in face.contains { abs($0.x) < site.box[1] + 70 && abs($0.z) < site.box[3] + 70 } }
            let laid = Tops(scene.chunks.flatMap { (Self.corners(of: $0.mesh) + Self.corners(of: $0.close)).filter(near) })
            let foot = stood.laid.foot(of: site.landmark)
            var floors = 0, over: [String] = [], room = Float.infinity
            for x in stride(from: site.box[0] + 0.13, to: site.box[1], by: 0.7) {
                if isCancelled() { throw CancellationError() }
                for y in stride(from: site.box[2] + 0.17, to: site.box[3], by: 0.7) {
                    // Level, and nothing solid on it or over it (the slab
                    // inside the shopping centre's walls is no floor).
                    let sky = body.crossings(x, y).map(\.height).max() ?? 0
                    let own = body.crossings(x, y).filter { spot in
                        spot.up && spot.height > 0.1 && spot.height > sky - 0.01
                            && [(Float(0.04), Float(0)), (0, 0.04)].allSatisfy { east, north in
                                body.crossings(x + east, y + north).contains { $0.up && abs($0.height - spot.height) < 0.001 }
                            }
                    }.map(\.height)
                    guard let floor = own.min() else { continue }
                    floors += 1
                    // The scene holds the landmark too: what is its own is no cover.
                    let whole = body.crossings(x, y).map(\.height)
                    for height in laid.heights(x, -y).map({ $0 - foot }) where !whole.contains(where: { abs($0 - height) < 0.01 }) {
                        if height < floor { room = min(room, floor - height) }
                        if height > floor + 0.005, height < floor + 1.5 { over.append("\(x) \(y): \(height - floor)") }
                    }
                }
            }
            return (floors: floors, over: over, room: room)
        }
        for (stood, (floors, over, room)) in found {
            let site = stood.site, id = site.landmark.id
            print("DECISION-2492 \(id): \(floors) spots of its floors, \(room) m or more over what the map draws, \(over.count) covered \(over.prefix(5))")
            XCTAssertGreaterThan(floors, 40, id)
            XCTAssertLessThanOrEqual(over.count, site.ledge > 0 ? max(3, floors / 50) : 0, "\(id): \(over.prefix(5))")
            // Nearer than this the two flicker through each other from afar.
            if site.ledge == 0 { XCTAssertGreaterThan(room, 0.15, id) }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let found = try Self.shared().eachDrawn { stood, scene, _ in
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            return (props: props, standing: props.filter { !stood.near.crossings($0.x, -$0.z).isEmpty })
        }
        for (stood, (props, standing)) in found {
            let landmark = stood.site.landmark
            print("DECISION-2492 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertTrue(colours(Map3DVertex.floodlit).isSubset(of: Set(landmark.floodlit.map { landmark.palette[$0] })), name)
                XCTAssertFalse(colours(Map3DVertex.floodlit).isEmpty, name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), Set(landmark.glass.map { landmark.palette[$0] }), name)
                XCTAssertFalse(colours(LandmarkMesh.plain).isEmpty, name)
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2492 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.5, name)
            }
        }
    }

    // MARK: -

    private nonisolated static func feet(_ site: Site, _ bodies: [Solid]) -> [(x: Float, y: Float, bottom: Float)] {
        bodies.flatMap { body in
            stride(from: site.box[0] + 0.1, to: site.box[1], by: 1).flatMap { x in
                stride(from: site.box[2] + 0.1, to: site.box[3], by: 1).compactMap { y in
                    body.crossings(x, y).map(\.height).min().flatMap { $0 < 0.1 ? (x, y, $0) : nil }
                }
            }
        }
    }

    private static func railways(_ map: String) throws -> RealRailways {
        switch map {
        case "taiwan": try TRADemoTests.railways()
        case "hongkong": try HongKongRailwaysTests.railways()
        default: try RovaniemiRailwaysTests.railways()
        }
    }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it: in the game `played`; or in a new one, on Taiwan begun `east`
    /// and `north` metres from it (as ``Sites/scene(_:east:north:)``), on
    /// another map from its beginning `start`.
    private nonisolated static func scene(_ site: Site, _ files: Files, _ played: GameWorld? = nil, east: Double = 0, north: Double = 0, start: Int = 0) throws -> Laid {
        let landmark = site.landmark, ground = files.overseas[landmark.map], water = ground.map(\.water) ?? files.water
        var world: GameWorld
        if let played {
            world = played
        } else {
            if let ground {
                world = GameWorld.newOverseasGame(ground, start: start)
            } else {
                let degree = 111_319.49
                let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                                     longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
                let begun = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
                world = GameWorld.newGame(anchor: anchor, land: [], water: files.water.cells(frame: begun, bounds: GameWorld.newGameBounds))
            }
            try world.mapGround()
        }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.map(\.heights) ?? files.heights)
        builder.state.water.grid = water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        // Without its track a builder draws a landmark whatever runs through it.
        if ground != nil { builder.populateTrackLinesForClearance(snapshot) }
        return Laid(builder: builder, frame: frame)
    }

    /// The scene the game builds round one: the ground, the streets, the parks.
    private nonisolated static func drawnScene(_ stood: Stood, _ files: Files, _ isCancelled: () -> Bool) throws -> Map3DScene {
        let builder = stood.laid.builder, map = stood.site.landmark.map, overseas = files.overseas[map]
        return try Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                              baseMap: XCTUnwrap(files.baseMaps[map]), cityTiles: [], heights: overseas.map(\.heights) ?? files.heights,
                              landCover: overseas?.landCover, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid,
                              isCancelled: isCancelled)
    }

    private nonisolated static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
