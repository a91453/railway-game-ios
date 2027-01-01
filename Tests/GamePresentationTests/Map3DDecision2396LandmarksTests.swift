import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2396: Rovaniemi's city library, the Blue House, the Cross Bay
/// Link and the Heritage Museum of Hong Kong, Miyazaki Shrine, Kasuga Taisha
/// and Kimii-dera, from the studio's models: where they were surveyed, at one
/// height over the sea from each of their maps' beginnings, before the lines
/// round them are laid and after; the ground over none of their floors, courts
/// and stairs and no hole beside them; clear of the streets; the map's road on
/// the bridge's own deck; of the real buildings only their own not drawn
/// again, no tree or lamp of the map's in them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2396LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let library = Checks.Site(landmark: Map3DRovaniemiLibrary.registration, origin: (66.496500888, 25.722552552), shift: (0, 0),
        faces: (3_490, 1_406), box: [-49.12, 49.12, -29.73, 29.73], foot: 84.81, covered: 0, bare: 0, own: 3, neighbours: 0)
    private static let blueHouse = Checks.Site(landmark: Map3DHKBlueHouse.registration, origin: (22.273859474729345, 114.17425079912475), shift: (0, 0),
        faces: (3_488, 1_524), box: [-21.94, 21.94, -14.79, 14.79], foot: 6.94, covered: 0, bare: 0, own: 10, neighbours: 30)
    private static let link = Checks.Site(landmark: Map3DHKCrossBayLink.registration, origin: (22.293350, 114.261090), shift: (0, 0),
        faces: (4_028, 1_684), box: [-121.91, 121.75, -65.91, 65.54], foot: -4, covered: 0, bare: 0, own: 0, neighbours: 0)
    private static let museum = Checks.Site(landmark: Map3DHKHeritageMuseum.registration, origin: (22.377141110469, 114.185320982223), shift: (0, 0),
        faces: (5_994, 2_634), box: [-77.11, 77.11, -77.07, 77.07], foot: 1.85, covered: 0, bare: 0, own: 2, neighbours: 5)
    private static let miyazaki = Checks.Site(landmark: Map3DMiyazakiJingu.registration, origin: (31.937800798478182, 131.42358613094294), shift: (0, 0),
        faces: (4_998, 2_178), box: [-37.02, 37.02, -99.13, 99.13], foot: 6.26, covered: 0, bare: 0, own: 3, neighbours: 5)
    private static let kasuga = Checks.Site(landmark: Map3DKasugaTaisha.registration, origin: (34.681390399771544, 135.8483715058366), shift: (0, 0),
        faces: (5_988, 2_624), box: [-35.92, 35.92, -43.06, 43.06], foot: 136.35, covered: 0, bare: 0, own: 18, neighbours: 5)
    private static let kimiidera = Checks.Site(landmark: Map3DKimiidera.registration, origin: (34.184659212465526, 135.18970724612925), shift: (0, 0),
        faces: (5_460, 2_396), box: [-68.75, 68.75, -69.30, 69.30], foot: 1.8, covered: 0, bare: 0, own: 8, neighbours: 10)
    private static let sites = [library, blueHouse, link, museum, miyazaki, kasuga, kimiidera]

    // MARK: - Read-only scenes, built once for the class (decision 2537)

    private typealias Crew = Map3DFarViewTests.Crew

    /// What every scene here is laid from, by its map.
    private struct Files: Sendable {
        var grounds: [String: OverseasGround] = [:]
        var baseMaps: [String: BaseMapTiles] = [:]
        var buildings: [String: FootprintTiles] = [:]
    }

    /// The scene round a landmark, its middle at the scene's, the ground as
    /// the map draws it and its cuts planned. Only read: a test that goes on
    /// from it takes ``own``.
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

    /// A site with its model's two bodies and its scene with no line laid.
    private struct Stood: @unchecked Sendable {
        let site: Checks.Site
        let near: Solid, far: Solid
        let laid: Laid
    }

    /// Each thing once for the tests that ask, side by side on the crew's
    /// threads; a test run by itself has only what it asks for built.
    @MainActor
    private final class Shared {
        let files: Files
        let crew = Crew()
        private var stood: [String: Crew.Job<Stood>] = [:]
        private var props: [String: Crew.Job<[Map3DPoint]>] = [:]
        private var worlds: [String: GameWorld]?

        init() throws {
            var files = Files()
            for site in sites where files.grounds[site.landmark.map] == nil {
                let map = site.landmark.map
                files.grounds[map] = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[map]).get()
                files.baseMaps[map] = try Sites.baseMap(Sites.Site(landmark: site.landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0))
                let pack = try XCTUnwrap(HongKongRailwaysTests.pack(try XCTUnwrap(OverseasMap.allCases.first { $0.packFolder == map })))
                let buildings = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
                files.buildings[map] = try FootprintTiles(data: try XCTUnwrap(buildings.first), cities: Array(buildings.dropFirst()))
            }
            self.files = files
        }

        func stand(_ site: Checks.Site) throws -> Stood { try begin(site).get() }

        func standAll() throws -> [Stood] { try sites.map(begin).map { try $0.get() } }

        private func begin(_ site: Checks.Site) -> Crew.Job<Stood> {
            if let job = stood[site.landmark.id] { return job }
            let files = self.files
            let job = crew.job { _ in
                Stood(site: site, near: Solid(site.landmark.model(full: true)), far: Solid(site.landmark.model(full: false)),
                      laid: try scene(site.landmark, files))
            }
            stood[site.landmark.id] = job
            return job
        }

        /// What `work` finds of every one of `sites`, side by side.
        func each<Found>(_ sites: [Checks.Site] = sites,
                         _ work: @escaping @Sendable (_ stood: Stood, _ files: Files, _ isCancelled: () -> Bool) throws -> Found) throws -> [(site: Checks.Site, found: Found)] {
            let files = self.files
            let jobs = try sites.map(begin).map { try $0.get() }.map { stood in crew.job { try work(stood, files, $0) } }
            return try zip(sites, jobs).map { ($0, try $1.get()) }
        }

        /// What `work` finds of every one of `sites` and of its scene with the
        /// lines round it laid, side by side. That scene holds the ground
        /// under every line of its map, so it is let go of with the work.
        func eachBought<Found>(_ sites: [Checks.Site], _ work: @escaping @Sendable (_ stood: Stood, _ bought: Laid, _ isCancelled: () -> Bool) throws -> Found) async throws -> [(site: Checks.Site, found: Found)] {
            let worlds = try await layLines(), files = self.files
            let jobs = try sites.map { site in
                let stood = try stand(site), world = try XCTUnwrap(worlds[site.landmark.map])
                return crew.job { try work(stood, scene(site.landmark, files, world), $0) }
            }
            return try zip(sites, jobs).map { ($0, try $1.get()) }
        }

        /// Where the trees and lamps stand in the scene the game builds round
        /// each: the longest there is to wait for.
        @discardableResult
        func beginProps() throws -> [Crew.Job<[Map3DPoint]>] {
            try standAll().map { stood in
                let id = stood.site.landmark.id
                if let job = props[id] { return job }
                let files = self.files
                let job = crew.job { try drawnProps(stood, files, $0) }
                props[id] = job
                return job
            }
        }

        /// Every map's world with the real lines round its landmarks laid. One
        /// map's game at a time, let go of once its lines are laid: four at
        /// once held 0.9 GB more.
        @discardableResult
        func layLines() async throws -> [String: GameWorld] {
            if let worlds { return worlds }
            var laid: [String: GameWorld] = [:]
            for site in sites where laid[site.landmark.map] == nil { laid[site.landmark.map] = try await layLines(on: site.landmark.map) }
            worlds = laid
            return laid
        }

        private func layLines(on map: String) async throws -> GameWorld {
            let ground = try XCTUnwrap(files.grounds[map])
            // Kyushu's from Miyazaki, whose land the Nippō Line runs over.
            var world = GameWorld.newOverseasGame(ground, start: map == "fukuoka" ? 7 : 0)
            world.setUnlimitedFunds(true)
            try world.mapGround()
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try railways(map)
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            // The Kemijärvi and Oulu lines past the library and the Nippō Line
            // past Miyazaki Shrine bought whole, as a player buys them; Hong
            // Kong's laid between the stations round each. Nothing comes
            // within 1.8 km of the two of Kansai's.
            for id in ["rovaniemi": ["vr:KJA", "vr:MUL"], "fukuoka": ["jrkyushu:NS"]][map] ?? [] {
                let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) not in \(session.buyableRealLines.map(\.id))")
                XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
            }
            if map == "hongkong" { try await layHongKong(in: session) }
            return session.kept().world
        }

        private func layHongKong(in session: GameSession) async throws {
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            for site in sites where site.landmark.map == "hongkong" {
                let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude), reach = 2_500 * Double(WorldCoordinate.unitsPerMetre)
                let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
                let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
                XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            }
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
    /// studio's origin: the middle of its plan, the bridge's 0.2 m from it.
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
                for (found, wanted) in zip(ends, site.box + [0]) { XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, "\(id) \(full)") }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// From each of their maps' beginnings the same ground, and their feet
    /// where they were surveyed.
    func testOneGroundWhereverTheGameBegan() throws {
        let shared = try Self.shared(), files = shared.files
        // Each site's beginnings side by side; the first is the scene every
        // other test looks at.
        let jobs = try shared.standAll().map { stood in
            let site = stood.site, landmark = site.landmark
            return (site: site, beginnings: (0..<max(files.grounds[landmark.map]?.layout.starts.count ?? 0, 1)).map { start in
                shared.crew.job { _ in
                    let laid = try start == 0 ? stood.laid : Self.scene(landmark, files, start: start), builder = laid.builder
                    return (foot: laid.foot(of: landmark), ground: stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4).flatMap { x in
                        stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4).map { builder.steadyGround(x: x, z: -$0) }
                    })
                }
            })
        }
        for (site, beginnings) in jobs {
            let landmark = site.landmark
            var seen = Set<[Float]>()
            for beginning in beginnings {
                let (foot, ground) = try beginning.get()
                XCTAssertEqual(foot, site.foot, accuracy: 0.05, landmark.id)
                seen.insert(ground)
            }
            XCTAssertEqual(seen.count, 1, landmark.id)
            print("DECISION-2396 \(landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every one of \(beginnings.count) beginnings")
        }
    }

    /// Of the library's three not drawn again two are the halls of the square
    /// it stands on (``Map3DRovaniemiAaltoCenter``), its own.
    func testTheLibraryOnTheMap() throws { try checkMap(Self.library) }
    func testTheBlueHouseOnTheMap() throws { try checkMap(Self.blueHouse) }
    func testTheCrossBayLinkOnTheMap() throws { try checkMap(Self.link) }
    func testTheHeritageMuseumOnTheMap() throws { try checkMap(Self.museum) }
    func testMiyazakiShrineOnTheMap() throws { try checkMap(Self.miyazaki) }
    func testKasugaTaishaOnTheMap() throws { try checkMap(Self.kasuga) }
    func testKimiideraOnTheMap() throws { try checkMap(Self.kimiidera) }

    /// Of the real buildings only `own` are not drawn, and nothing of the
    /// landmark is half a metre or more inside one that is.
    private func checkMap(_ site: Checks.Site) throws {
        let landmark = site.landmark, id = landmark.id
        let shared = try Self.shared(), stood = try shared.stand(site), frame = stood.laid.frame
        var builder = stood.laid.own
        let outlines = try Self.outlines(landmark, shared.files, builder, frame)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
        builder.target = .near
        let placed = Sites.triangles(builder), body = stood.near
        var spots: [Map3DPoint] = []
        for x in stride(from: site.box[0] + 0.1, to: site.box[1], by: 1) {
            for y in stride(from: site.box[2] + 0.1, to: site.box[3], by: 1) where !body.crossings(x, y).isEmpty { spots.append(Map3DPoint(x, 0, -y)) }
        }
        var gone: [String] = [], stays = 0
        for (building, ring) in outlines {
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x) < max(site.box[1], -site.box[0]) + 60, abs(middle.z) < max(site.box[3], -site.box[2]) + 60 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Sites.triangles(alone) > placed else {
                gone.append("(\(middle.x), \(-middle.z))")
                continue
            }
            stays += 1
            let inside = spots.filter { spot in
                Map3DScene.Builder.comes(spot, within: 0, of: ring)
                    && zip(ring, ring.dropFirst() + ring.prefix(1)).allSatisfy { Map3DScene.Builder.distance(spot, $0, $1) > 0.5 }
            }
            XCTAssertEqual(inside.count, 0, "\(id): the building at (\(middle.x), \(-middle.z)) drawn in it, at \(inside.prefix(4))")
        }
        print("DECISION-2396 \(id): \(gone.count) not drawn \(gone), \(stays) drawn")
        XCTAssertEqual(gone.count, site.own, id)
        XCTAssertGreaterThanOrEqual(stays, site.neighbours, id)
    }

    /// The real buildings round it, each with its outline in the scene.
    private static func outlines(_ landmark: Map3DLandmarkRegistration, _ files: Files, _ builder: Map3DScene.Builder,
                                 _ frame: RealWorldFrame) throws -> [(building: Map3DFootprints.Building, ring: [Map3DPoint])] {
        let tiles = try XCTUnwrap(files.buildings[landmark.map])
        return Map3DFootprints(tiles: tiles, frame: frame, region: builder.region).buildings.compactMap { building in
            guard let outline = building.rings.first, outline.count >= 3 else { return nil }
            return (building, outline.map { builder.point(x: $0.x, y: $0.y, height: 0) })
        }
    }

    /// The buildings each was told to leave stand.
    func testTheirNeighboursStay() throws {
        for site in Self.sites where !site.landmark.keeps.isEmpty {
            let landmark = site.landmark
            let shared = try Self.shared(), laid = try shared.stand(site).laid, frame = laid.frame
            var builder = laid.own
            let real = try Self.outlines(landmark, shared.files, builder, frame)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
            builder.target = .near
            let placed = Sites.triangles(builder)
            for keep in landmark.keeps {
                let found = real.filter { Map3DScene.Builder.comes(Map3DPoint(keep.east, 0, -keep.north), within: 0.05, of: $0.ring) }.map(\.building)
                XCTAssertFalse(found.isEmpty, "\(landmark.id): no building at \(keep)")
                for building in found {
                    var alone = builder
                    alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                    XCTAssertGreaterThan(Sites.triangles(alone), placed, "\(landmark.id): the building at \(keep) not drawn")
                }
            }
        }
    }

    /// The ground as the map lays it, the lines round them laid or not: none
    /// over a floor or a court, no hole beside them, nothing cut away with
    /// nothing over it.
    func testTheLaidGround() async throws {
        let found = try await Self.shared().eachBought(Self.sites.filter { $0.landmark.id != Self.link.landmark.id }) { stood, bought, isCancelled in
            [("before", try Self.laidGround(stood, stood.laid, isCancelled)), ("bought", try Self.laidGround(stood, bought, isCancelled))]
        }
        for (site, found) in found {
            XCTAssertEqual(found.map(\.0), ["before", "bought"])
            for (name, ground) in found { checkLaid(site, name, ground) }
        }
    }

    /// The ground the map lays round a site, against its near and far model.
    private struct LaidGround: Sendable {
        struct Pass: Sendable {
            let full: Bool
            /// How far its lowest pane is over the ground, where it has any.
            var panes: Float?
            var spots = 0, over = -Float.infinity, bare: [(Float, Float)] = [], holes: [(Float, Float)] = [], hill = 0
            var worst: (Float, Float) = (0, 0), toes = 0, buried = Float.zero
        }
        let stands: Bool?, foot: Float, isBuilt: Bool
        var passes: [Pass] = []
    }

    private nonisolated static func laidGround(_ stood: Stood, _ scene: Laid, _ isCancelled: () -> Bool) throws -> LaidGround {
        let site = stood.site, landmark = site.landmark, foot = scene.foot(of: landmark)
        var builder = scene.own
        let stands = builder.state.terraces.stands[landmark.id]
        var found = LaidGround(stands: stands, foot: foot, isBuilt: builder.addHongKongLandmarks(frame: scene.frame).contains(landmark.id))
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
        for (full, body) in [(true, stood.near), (false, stood.far)] {
            var pass = LaidGround.Pass(full: full)
            pass.panes = landmark.model(full: full).vertices.filter { $0.layer == LandmarkMesh.curtain }
                .map { $0.z + foot - (laid.heights($0.x, -$0.y).max() ?? -.infinity) }.min()
            // The highest of it over a point; and whether it is level there, no
            // batter or the toe of a bank, which go down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            // The stone batter under the pagoda's court of Kimii-dera, which
            // the hillside runs up against.
            func batter(_ x: Float, _ y: Float) -> Bool { landmark.id == Map3DKimiidera.registration.id && (47...55).contains(x) && (18...60).contains(y) }
            for x in stride(from: site.box[0] - 1.77, to: site.box[1] + 2, by: 1.5) {
                if isCancelled() { throw CancellationError() }
                for y in stride(from: site.box[2] - 1.77, to: site.box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                    if let highest = top(x, y) {
                        pass.spots += 1
                        if let ground {
                            let rise = ground - highest
                            if rise > -0.02, batter(x, y) {
                                pass.hill += 1
                            } else if rise > -0.02, !level(x, y, highest) {
                                pass.toes += 1
                                pass.buried = max(pass.buried, rise)
                            } else if rise > pass.over {
                                (pass.over, pass.worst) = (rise, (x, y))
                            }
                        }
                        // A millimetre for rounding: a court and the model's paving are one plane.
                        if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) - 0.001 { pass.bare.append((x, y)) }
                    } else if terrace != nil {
                        pass.bare.append((x, y))
                    } else if ground == nil {
                        pass.holes.append((x, y))
                    }
                }
            }
            found.passes.append(pass)
        }
        return found
    }

    private func checkLaid(_ site: Checks.Site, _ name: String, _ found: LaidGround) {
        let landmark = site.landmark
        XCTAssertEqual(found.stands, landmark.terraces.isEmpty ? nil : true)
        XCTAssertEqual(found.foot, Self.foot(site, bought: name == "bought"), accuracy: 0.05, "\(landmark.id) \(name)")
        XCTAssertTrue(found.isBuilt, "\(landmark.id) \(name)")
        XCTAssertEqual(found.passes.map(\.full), [true, false])
        for pass in found.passes {
            if let panes = pass.panes {
                print("DECISION-2396 \(landmark.id) \(name): its lowest pane \(panes) m over the ground")
                XCTAssertGreaterThan(panes, 0, "\(landmark.id) \(name): a window in the ground")
            }
            let (spots, over, worst, toes, buried, hill, bare, holes) = (pass.spots, pass.over, pass.worst, pass.toes, pass.buried, pass.hill, pass.bare, pass.holes)
            print("DECISION-2396 \(landmark.id) \(name) \(pass.full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over their floors at \(worst), over \(toes) spots of their banks' toes, \(buried) m at most, and over \(hill) of a batter; \(bare.count) bare \(bare.prefix(6)), \(holes.count) holes \(holes.prefix(6))")
            XCTAssertGreaterThan(spots, 250, name)
            XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
            // Kimii-dera's hill stands over the footings beside its stairs.
            XCTAssertLessThan(buried, landmark.id == Self.kimiidera.landmark.id ? 12 : 2.2, "\(landmark.id) \(name): a bank's toe")
            XCTAssertLessThan(toes, max(1, spots * 3 / 100), "\(landmark.id) \(name): the banks' toes")
            XCTAssertLessThan(hill, 80, "\(landmark.id) \(name): the pagoda's batter")
            XCTAssertEqual(bare.count, 0, "\(landmark.id) \(name): cut with nothing over it")
            XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
        }
    }

    /// Its foot with the lines laid: the Kemijärvi line, 58 m from the library's
    /// middle, levels the ground there 1.14 m higher, and the library stands up
    /// on it as every landmark that is given no height of its own.
    private static func foot(_ site: Checks.Site, bought: Bool) -> Float { foot(site, bought: bought, library: library.landmark.id) }

    private nonisolated static func foot(_ site: Checks.Site, bought: Bool, library: String) -> Float {
        bought && site.landmark.id == library ? 85.95 : site.foot
    }

    /// Every footing of theirs goes down into the drawn ground, the cuts for
    /// their courts too.
    func testNoFootingShows() async throws {
        let library = Self.library.landmark.id
        let found = try await Self.shared().eachBought(Self.sites.filter { $0.landmark.id != Self.link.landmark.id }) { stood, bought, _ in
            [("before", stood.laid), ("bought", bought)].map { name, laid in
                (name, Self.footings(stood, laid, Self.foot(stood.site, bought: name == "bought", library: library)))
            }
        }
        for (site, name, found) in found.flatMap({ site, found in found.map { (site, $0.0, $0.1) } }) {
            let landmark = site.landmark
            XCTAssertEqual(found.map(\.full), [true, false])
            for (full, spots, low, at) in found.map({ ($0.full, $0.spots, $0.low, $0.at) }) {
                print("DECISION-2396 \(landmark.id) \(name) \(full ? "near" : "far"): \(spots) footings, \(low) m or more in the ground, at \(at)")
                XCTAssertGreaterThan(spots, 100, landmark.id)
                XCTAssertGreaterThan(low, 0, "\(landmark.id): a footing in the air at \(at)")
            }
        }
    }

    /// The footings of a near or a far model, and the one least in the ground.
    private struct Footings: Sendable {
        let full: Bool
        var spots = 0, low = Float.infinity, at: (Float, Float) = (0, 0)
    }

    private nonisolated static func footings(_ stood: Stood, _ laid: Laid, _ foot: Float) -> [Footings] {
        let box = stood.site.box
        return [(true, stood.near), (false, stood.far)].map { full, body in
            var found = Footings(full: full)
            for x in stride(from: box[0] + 0.1, to: box[1], by: 1) {
                for y in stride(from: box[2] + 0.1, to: box[3], by: 1) {
                    guard let bottom = body.crossings(x, y).map(\.height).min(), bottom < 0.1 else { continue }
                    found.spots += 1
                    let depth = laid.builder.steadyGround(x: x, z: -y) - foot - bottom
                    if depth < found.low { (found.low, found.at) = (depth, (x, y)) }
                }
            }
            return found
        }
    }

    /// The map's two carriageways over Junk Bay run on the model's own, from
    /// end to end and all their width but the outermost 0.8 m (1.6 m in
    /// the last 15 m, by the feet of the arches), where the model's parapets stand: their tops over everything of its deck,
    /// by no more than a road bridge's slab at the ends, where the arched deck
    /// is 0.65 m lower than at its middle.
    func testTheRoadCrossesOnTheCrossBayLink() throws {
        let deck = Map3DHKCrossBayLink.deck, landmark = Self.link.landmark
        let shared = try Self.shared(), stood = try shared.stand(Self.link), frame = stood.laid.frame
        var builder = stood.laid.own
        let map = Map3DBaseMap(tiles: try XCTUnwrap(shared.files.baseMaps[landmark.map]), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        _ = builder.addBaseMap(map)
        let bridge = try XCTUnwrap(deck.placed(frame: frame, origin: (builder.originX, builder.originY)))
        for (full, body) in [(true, stood.near), (false, stood.far)] {
            var least = Float.infinity, most = -Float.infinity, lanes: [Int: Set<Int>] = [:], worst: (Float, Float) = (0, 0)
            for road in map.bridges {
                let half = road.kind.width(ramp: road.isRamp) / 2, lift = Map3DScene.Builder.lift(of: road.kind)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), steps = max(1, Int((to - from).length / 2))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps)), off = p - bridge.middle
                        let station = off.dot(bridge.along), side = off.dot(bridge.across)
                        guard abs(station) < deck.half - 1, abs(side) < deck.width else { continue }
                        lanes[side < 7 ? 0 : 1, default: []].insert(Int(station / 10))
                        XCTAssertEqual(side, side < 7 ? 1.6 : 12.4, accuracy: 0.6, "off the model's carriageway \(station) m along")
                        let edge: Float = abs(station) > deck.half - 15 ? 1.6 : 0.8
                        for across in stride(from: edge - half, through: half - edge, by: 0.4) {
                            let q = p + bridge.across * across
                            guard let top = body.crossings(q.x, -q.z).map({ $0.height + Self.link.foot }).filter({ $0 < 36 }).max() else {
                                XCTFail("nothing of the deck \(station) m along, \(side + across) m across")
                                continue
                            }
                            let raised = builder.roadRise(at: Map3DBaseMap.Point(x: Double(q.x), z: Double(q.z)),
                                                          along: (Double(bridge.along.x), Double(bridge.along.z)), onDeck: true)
                            XCTAssertTrue(raised.onBridge)
                            let over = builder.drawnGround(x: q.x, z: q.z) + raised.rise + lift - top
                            if over < least { (least, worst) = (over, (station, side + across)) }
                            most = max(most, over)
                        }
                    }
                }
            }
            print("DECISION-2396 the Cross Bay Link \(full ? "near" : "far"): the road's top \(least) (at \(worst)) to \(most) m over the model, \(lanes.sorted { $0.key < $1.key }.map { "carriageway \($0.key): \($0.value.count) stretches of 10 m" })")
            XCTAssertGreaterThan(least, 0, "the model through the road at \(worst)")
            XCTAssertLessThan(most, 0.9, "the road in the air over the model's deck")
            XCTAssertEqual(lanes.count, 2, "\(lanes.keys)")
            XCTAssertTrue(lanes.values.allSatisfy { $0.count > 18 }, "\(lanes)")
        }
        XCTAssertTrue(builder.standsOnArchBridge(x: bridge.middle.x, z: bridge.middle.z), "a pier of the map's under it")
    }

    /// With the lines round them laid each still stands, on the same foot, its
    /// ground as before, no train through it. The East Rail Line runs past the
    /// Heritage Museum's north-western corner, and the ground's corner out
    /// there, held by the track, is the world's again, up the museum's wall
    /// (over none of its floors, `testTheLaidGround`).
    func testBesideTheirLines() async throws {
        let shared = try Self.shared()
        // The longest wait of the class: the scenes `testNoTreeOrLampOfTheMapsStandsInThem`
        // asks for are built during it.
        try shared.beginProps()
        let museum = Self.museum.landmark.id
        let beside = try await shared.eachBought(Self.sites) { stood, bought, _ in
            Self.besideLines(stood, bought, isMuseum: stood.site.landmark.id == museum)
        }
        for (site, found) in beside {
            let landmark = site.landmark
            for (by, x, y) in found.onTheMuseum { XCTAssertLessThan(by, 0.05, "\(landmark.id) at \((x, y))") }
            print("DECISION-2396 \(landmark.id) bought: the ground moved \(found.moved) m at \(found.at), the nearest track \(found.nearest) m from its middle")
            XCTAssertEqual(found.foot, Self.foot(site, bought: true), accuracy: 0.05, landmark.id)
            XCTAssertLessThan(found.moved, [Self.museum.landmark.id: 7.5, Self.library.landmark.id: 1.6][landmark.id] ?? 0.05, landmark.id)
            if landmark.map != "kansai" { XCTAssertLessThan(found.nearest, 700, "\(landmark.id): no line laid by it") }
            XCTAssertTrue(found.isBuilt, "\(landmark.id): gone with the lines laid")
            XCTAssertFalse(found.isCrossed, "\(landmark.id): a track in it")
        }
    }

    /// A site with the lines round it laid, against before.
    private struct BesideLines: Sendable {
        /// How far the ground moved, and where the most.
        var moved = Float.zero, at: (Float, Float) = (0, 0)
        /// Every spot of the Heritage Museum but its north-western corner.
        var onTheMuseum: [(by: Float, x: Float, y: Float)] = []
        var nearest = Float.infinity, foot = Float.zero, isBuilt = false, isCrossed = false
    }

    private nonisolated static func besideLines(_ stood: Stood, _ bought: Laid, isMuseum: Bool) -> BesideLines {
        let site = stood.site, landmark = site.landmark, before = stood.laid.builder
        var after = bought.own, found = BesideLines()
        for x in stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4) {
            for y in stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4) {
                let by = abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y))
                if by > found.moved { (found.moved, found.at) = (by, (x, y)) }
                if isMuseum, x > -16 || y < 32, abs(x) < 78, abs(y) < 78 { found.onTheMuseum.append((by, x, y)) }
            }
        }
        let snapshot = after.world.railwaySnapshot(), body = stood.near
        let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
        let steps = lines.flatMap { zip($0, $0.dropFirst()) }
        found.nearest = steps.map { Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)) }.min() ?? .infinity
        found.foot = bought.foot(of: landmark)
        found.isBuilt = after.addHongKongLandmarks(frame: bought.frame).contains(landmark.id)
        found.isCrossed = steps.contains { a, _ in abs(a.x) < 200 && abs(a.z) < 200 && !body.crossings(a.x, -a.z).isEmpty }
        return found
    }

    /// No real line of their maps comes within 60 m of one's middle, nor over
    /// any of it: those that were not laid above too.
    func testTheRealLinesPassThemBy() throws {
        for stood in try Self.shared().standAll() {
            let landmark = stood.site.landmark, builder = stood.laid.builder, frame = stood.laid.frame, body = stood.near
            var nearest: [String: Float] = [:]
            for line in try Self.railways(landmark.map).lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    let distance = Map3DScene.Builder.distance(.zero, a, b)
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, distance)
                    guard distance < 200 else { continue }
                    for step in 0...20 {
                        let p = a + (b - a) * (Float(step) / 20)
                        XCTAssertTrue(body.crossings(p.x, -p.z).isEmpty, "\(landmark.id): \(line.lineKey) through it")
                    }
                }
            }
            let closest = nearest.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3)
            print("DECISION-2396 \(landmark.id): the nearest real lines \(closest.map { "\($0.key) \($0.value) m" })")
            XCTAssertGreaterThan(try XCTUnwrap(closest.first).value, 60, landmark.id)
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for stood in try Self.shared().standAll() {
            let site = stood.site, frame = stood.laid.frame
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = stood.laid.own
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses one is free from half a metre over the ground to five
    /// metres, but for a kerb's width before the Blue House. (The Cross Bay Link's road is no street but a bridge, below.)
    func testTheStreets() throws {
        let blueHouse = Self.blueHouse.landmark.id
        let found = try Self.shared().each { stood, files, isCancelled in
            let site = stood.site, landmark = site.landmark, builder = stood.laid.own, frame = stood.laid.frame
            let foot = site.foot, body = stood.near
            let map = Map3DBaseMap(tiles: try XCTUnwrap(files.baseMaps[landmark.map]), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                .cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
            var through: [String: (steps: Int, blocked: Int)] = [:]
            for road in map.groundRoads {
                if isCancelled() { throw CancellationError() }
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01 else { continue }
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        let across = stride(from: Float(-1), through: 1, by: 0.05).map { p + side * $0 }
                        guard across.contains(where: { !body.crossings($0.x, -$0.z).isEmpty }) else { continue }
                        // A road is drawn as wide as its kind: the Blue House's
                        // arcade stands in the outermost 0.8 m of the one before it.
                        let kerb: Float = landmark.id == blueHouse ? 0.8 : 0
                        let blocked = across.contains { q in
                            guard (q - p).length <= half - kerb else { return false }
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
        for (site, through) in found {
            let landmark = site.landmark
            print("DECISION-2396 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let shared = try Self.shared()
        for (stood, job) in zip(try shared.standAll(), try shared.beginProps()) {
            let landmark = stood.site.landmark, props = try job.get()
            let body = stood.near, standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2396 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            // Round the Cross Bay Link there is only the sea.
            XCTAssertEqual(props.isEmpty, landmark.id == Self.link.landmark.id, "\(landmark.id): \(props.count) round it")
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
                // Kimii-dera's few panes are in its near model alone.
                XCTAssertEqual(colours(LandmarkMesh.curtain), !full && landmark.id == Self.kimiidera.landmark.id ? [] : Set(landmark.glass.map { landmark.palette[$0] }), name)
                XCTAssertFalse(colours(LandmarkMesh.plain).isEmpty, name)
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2396 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.5, name)
            }
        }
    }

    // MARK: -

    private static func railways(_ map: String) throws -> RealRailways {
        switch map {
        case "hongkong": try HongKongRailwaysTests.railways()
        case "fukuoka": try FukuokaRailwaysTests.railways()
        case "kansai": try KansaiRailwaysTests.railways()
        default: try RovaniemiRailwaysTests.railways()
        }
    }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it and its cuts planned: in the game `played`, or in a new one
    /// from its map's beginning `start`.
    private nonisolated static func scene(_ landmark: Map3DLandmarkRegistration, _ files: Files, _ played: GameWorld? = nil, start: Int = 0) throws -> Laid {
        let ground = try XCTUnwrap(files.grounds[landmark.map])
        var world = played ?? GameWorld.newOverseasGame(ground, start: start)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return Laid(builder: builder, frame: frame)
    }

    /// Where the trees and lamps stand in the scene the game builds round one.
    private nonisolated static func drawnProps(_ stood: Stood, _ files: Files, _ isCancelled: () -> Bool) throws -> [Map3DPoint] {
        let builder = stood.laid.builder, map = stood.site.landmark.map
        let scene = try Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: XCTUnwrap(files.baseMaps[map]), cityTiles: [], heights: XCTUnwrap(files.grounds[map]).heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid, isCancelled: isCancelled)
        return scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
    }

    private nonisolated static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
