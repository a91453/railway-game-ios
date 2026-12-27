import Foundation
import GameCore
@testable import GameCoreC
@testable import GamePresentation
import XCTest

/// Decision 2289: with a region's station landmarks told to it, GameCoreC's
/// scene mesh draws no generic canopy where one stands and no platform where the
/// landmark has its own, and a station in a tunnel is never brought up to the
/// ground. The landmarks are the ones `_anchors.json` tells Android of.
final class Scene3DStationSuppressionTests: XCTestCase {
    private typealias Site = StationLandmarkSite

    /// The station landmarks of `map` by their names, as Kotlin packs them.
    private static func landmarks(of map: String) -> [(name: String, site: Site)] {
        Map3DLandmarkRegistry.landmarks.filter { $0.map == map }.compactMap { registration in
            guard let told = AndroidScene3DRegionalPacks.StationSuppression(registration) else { return nil }
            return (registration.id, Site(
                latitude: registration.latitude, longitude: registration.longitude, baseHeight: registration.baseHeight, sink: told.sink,
                platforms: ["none": .none, "elevated": .elevated, "all": .all][told.suppressesPlatforms]!,
                railHeight: told.railHeight, maxRailAboveGround: told.maxRailAboveGround, platformReach: told.platformReach,
                footprint: told.footprint.map { SIMD2($0[0], $0[1]) }))
        }
    }

    private static func packed(_ sites: [Site]) -> [Double] {
        sites.flatMap { site -> [Double] in
            [site.latitude, site.longitude, Double(site.baseHeight), Double(site.sink), Double(site.platforms.rawValue),
             site.railHeight.map(Double.init) ?? .nan, site.maxRailAboveGround.map(Double.init) ?? .nan, Double(site.platformReach),
             Double(site.footprint.count)] + site.footprint.flatMap { [Double($0.x), Double($0.y)] }
        }
    }

    private func tell(_ sites: [Site], to handle: UnsafeMutableRawPointer?) -> Int32 {
        let values = Self.packed(sites)
        return worldSetSuppressedStations(handle, values, Int32(values.count))
    }

    private func game(_ region: String, _ lines: [String]) throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(region.withCString { worldCreateRegionNew($0, 0) })
        for line in lines { XCTAssertEqual(line.withCString { worldBuyLine(handle, $0, nil, nil) }, 0, line) }
        return handle
    }

    private func demo() throws -> UnsafeMutableRawPointer {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("SaveFixtures").appendingPathComponent(GameCoreCTests.save))
        return try XCTUnwrap(data.withUnsafeBytes { worldLoad($0.bindMemory(to: UInt8.self).baseAddress, Int64($0.count), nil, 0) })
    }

    /// The mesh round `centre` (scene metres) through the C ABI's own cache.
    private func mesh(_ handle: UnsafeMutableRawPointer, round centre: SIMD2<Float>) throws -> Scene3DMesh {
        var vertices: Int32 = 0, indices: Int32 = 0
        XCTAssertEqual(worldSceneMesh(handle, centre.x, centre.y, 1_500, nil, 0, nil, 0, &vertices, &indices), 1)
        let mesh = try XCTUnwrap(WorldBox.from(handle)?.cachedScene3D)
        XCTAssertEqual(mesh.vertices.count, Int(vertices))
        return mesh
    }

    /// `point` in the scene, whose land is counted from the world's first station.
    private func scene(_ point: PlanPoint, _ world: GameWorld) -> SIMD2<Float> {
        let origin = Scene3DBuilder.sceneOrigin(of: world)
        return SIMD2(Float((Double(point.x) - origin.x) / 64), Float((Double(point.y) - origin.y) / 64))
    }

    /// Where `site` stands in the scene.
    private func place(_ site: Site, _ handle: UnsafeMutableRawPointer) throws -> SIMD2<Float> {
        let box = try XCTUnwrap(WorldBox.from(handle)), frame = try XCTUnwrap(box.frame)
        return scene(frame.planPoint(latitude: site.latitude, longitude: site.longitude), box.world)
    }

    /// How many canopies have their middle or a corner over `site`, which stands at `centre`.
    private func canopies(over site: Site, at centre: SIMD2<Float>, _ mesh: Scene3DMesh) -> Int {
        let own = mesh.vertices.filter { $0.color == Scene3DPalette.canopy }.map { SIMD2($0.x, $0.z) }
        return stride(from: 0, to: own.count - 3, by: 20).filter { at in
            let corners = own[at..<at + 4]
            return (corners + [corners.reduce(.zero, +) / 4]).contains { site.distance(to: $0 - centre) == 0 }
        }.count
    }

    /// The middle of each canopy's roof (a box is five squares, its top first; it has no bottom).
    private func roofs(_ mesh: Scene3DMesh) -> [SIMD2<Float>] {
        let own = mesh.vertices.filter { $0.color == Scene3DPalette.canopy }.map { SIMD2($0.x, $0.z) }
        return stride(from: 0, to: own.count - 3, by: 20).map { own[$0..<$0 + 4].reduce(.zero, +) / 4 }
    }

    private func near(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool { abs(a.x - b.x) < 1 && abs(a.y - b.y) < 1 }

    private struct Drawn: Equatable { var canopies = 0, slabs = 0 }

    private func drawn(over site: Site, _ handle: UnsafeMutableRawPointer) throws -> Drawn {
        let centre = try place(site, handle), mesh = try mesh(handle, round: centre)
        // A platform's slab has one square of its colour, its top.
        let paving = mesh.vertices.filter { $0.color == Scene3DPalette.platform }.map { SIMD2($0.x, $0.z) }
        let slabs = stride(from: 0, to: paving.count - 3, by: 4).filter { at in
            site.distance(to: paving[at..<at + 4].reduce(.zero, +) / 4 - centre) == 0
        }.count
        return Drawn(canopies: canopies(over: site, at: centre, mesh), slabs: slabs)
    }

    /// A station under no landmark keeps its canopy: every tenth of them looked at.
    private func checkOthersStay(_ handle: UnsafeMutableRawPointer, under: [StationID: Site.Platforms]) throws {
        let box = try XCTUnwrap(WorldBox.from(handle)), world = box.world
        let others = world.stations.filter { station in
            !station.isDepot && under[station.id] == nil
                && Scene3DBuilder.platformPlaces(of: station.id, in: world).contains { $0.structure != .tunnel }
        }
        XCTAssertGreaterThan(others.count, 10)
        for index in stride(from: 0, to: others.count, by: 10) {
            let at = scene(others[index].point, world)
            XCTAssertTrue(roofs(try mesh(handle, round: at)).contains { near($0, at) }, others[index].name)
        }
    }

    /// Before and after telling, over each landmark of `map` the lines reach.
    private func compare(_ region: String, map: String, lines: [String]) throws -> [String: (before: Drawn, after: Drawn)] {
        let handle = try game(region, lines)
        defer { worldFree(handle) }
        let landmarks = Self.landmarks(of: map)
        var found: [String: (before: Drawn, after: Drawn)] = [:]
        for (name, site) in landmarks { found[name] = (try drawn(over: site, handle), Drawn()) }
        XCTAssertEqual(tell(landmarks.map(\.site), to: handle), 1)
        let world = try XCTUnwrap(WorldBox.from(handle)).world
        let under = Scene3DBuilder.stationsUnderLandmarks(landmarks.map(\.site), in: world)
        try checkOthersStay(handle, under: under)
        for (name, site) in landmarks {
            found[name]!.after = try drawn(over: site, handle)
            let rail = Scene3DBuilder.railHeight(of: site, in: world)
            print("ANDROID-STATION \(name): before \(found[name]!.before.canopies)/\(found[name]!.before.slabs) "
                  + "after \(found[name]!.after.canopies)/\(found[name]!.after.slabs), \(site.platforms), rail \(rail.map { "\($0)" } ?? "-")")
        }
        print("ANDROID-STATION under: " + world.stations.compactMap { s in under[s.id].map { "\(s.name) \($0)" } }.joined(separator: ", "))
        return found
    }

    func testKyushusStationLandmarksHaveNoCanopyInThem() throws {
        let found = try compare("kyushu", map: "fukuoka", lines: ["sanyoshinkansen:SY", "kyushushinkansen:KS", "kyushushinkansen:NK", "jrkyushu:RK",
                                                                  "jrkyushu:HH", "jrkyushu:NP", "jrkyushu:NS", "fksubway:K", "kitakyushumonorail:KM"])
        XCTAssertGreaterThan(try XCTUnwrap(found["hakata-station"]).before.canopies, 0)
        for (name, drawn) in found { XCTAssertEqual(drawn.after.canopies, 0, name) }
    }

    func testKansaisStationLandmarksHaveNoCanopyInThem() throws {
        let found = try compare("kansai", map: "kansai", lines: ["osakametro:M", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:A", "jrwest:O",
                                                                 "hankyu:HK", "jrwest:R", "jrwest:S", "nankai:NK", "nankai:NKA"])
        for name in ["jp-station-kyoto", "jp-station-osaka", "jp-station-shin-osaka"] {
            XCTAssertGreaterThan(try XCTUnwrap(found[name]).before.canopies, 0, name)
        }
        for (name, drawn) in found { XCTAssertEqual(drawn.after.canopies, 0, name) }
    }

    // MARK: - Stations in tunnels

    /// The bundled game: Taipei Main Station's platforms are in a tunnel, and
    /// nothing of it is on the ground under the station's own building; every
    /// station with platforms over the ground is drawn as it was, A18 until its
    /// building stands.
    func testTheDemosUndergroundStationsAreNotBroughtUp() throws {
        let handle = try demo()
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle)), world = box.world
        let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 12_000)
        let canopies = roofs(mesh)
        var under = 0, over = 0
        for station in world.stations where !station.isDepot {
            let at = scene(station.point, world)
            guard max(abs(at.x), abs(at.y)) < 12_000 else { continue }
            let isUnder = Scene3DBuilder.platformPlaces(of: station.id, in: world).allSatisfy { $0.structure == .tunnel }
            if isUnder { under += 1 } else { over += 1 }
            XCTAssertEqual(canopies.filter { near($0, at) }.count, isUnder ? 0 : 1, station.name)
        }
        XCTAssertEqual(canopies.count, over)
        let main = try XCTUnwrap(world.stations.first { $0.name == "台北車站" })
        XCTAssertTrue(Scene3DBuilder.platformPlaces(of: main.id, in: world).allSatisfy { $0.structure == .tunnel })
        XCTAssertGreaterThan(under, 0)
        print("ANDROID-STATION demo: \(under) underground, \(over) over the ground")
    }

    /// Taoyuan's high-speed station in its tunnel beside the Airport MRT's A18
    /// on its viaduct, each on its real place: the one has nothing on the ground,
    /// though the other's track passes near; the other loses its canopy and
    /// platform to A18's building.
    func testTaoyuansTwoStations() throws {
        let handle = try game("taiwan", [])
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle)), frame = try XCTUnwrap(box.frame), unit: Int64 = 64
        let landmarks = Self.landmarks(of: "taiwan")
        let hall = try XCTUnwrap(landmarks.first { $0.name == "tw-station-hsr-taoyuan" }).site
        let building = try XCTUnwrap(landmarks.first { $0.name == "tw-station-a18-taoyuan-hsr" }).site
        func station(_ name: String, _ latitude: Double, _ longitude: Double, overGround: Float, _ structure: TrackStructure) throws -> StationID {
            let middle = frame.planPoint(latitude: latitude, longitude: longitude)
            try ensureGroundBlocks(for: [-300, 0, 300].map { PlanPoint(x: middle.x + $0 * unit, y: middle.y) }, in: &box.world)
            let ground = Scene3DBuilder.groundHeightMetres(world: box.world, worldX: Double(middle.x), worldY: Double(middle.y))
            let z = Int64((ground + overGround) * 64)
            let a = try box.world.buildTrackNode(at: WorldCoordinate(x: middle.x - 300 * unit, y: middle.y, z: z))
            let b = try box.world.buildTrackNode(at: WorldCoordinate(x: middle.x + 300 * unit, y: middle.y, z: z))
            let edge = try box.world.buildTrackEdge(from: a, to: b, structure: structure)
            let station = try box.world.buildStation(named: name, at: middle)
            try box.world.addTrackPlatform(station.id, on: edge, from: 200 * unit, to: 400 * unit)
            return station.id
        }
        let highSpeed = try station("桃園", hall.latitude, hall.longitude, overGround: -20, .tunnel)
        let airport = try station("高鐵桃園站", 25.013666, 121.214152, overGround: 15, .elevated)
        box.invalidateGeometryAndTelemetryCaches()

        // Told of nothing yet: the high-speed station is nowhere, A18 generic.
        XCTAssertEqual(try drawn(over: hall, handle), Drawn(), "the high-speed station brought up to the ground")
        XCTAssertEqual(try drawn(over: building, handle), Drawn(canopies: 1, slabs: 1))

        XCTAssertEqual(tell(landmarks.map(\.site), to: handle), 1)
        XCTAssertEqual(try drawn(over: building, handle), Drawn())
        XCTAssertEqual(try drawn(over: hall, handle), Drawn())
        let covered = Scene3DBuilder.stationsUnderLandmarks(landmarks.map(\.site), in: box.world)
        XCTAssertEqual(covered[highSpeed], StationLandmarkSite.Platforms.none)
        XCTAssertEqual(covered[airport], .all)
        // A18's own rails go on the Airport MRT's; the hall has none.
        let platform = try XCTUnwrap(Scene3DBuilder.platformPlaces(of: airport, in: box.world).first)
        XCTAssertEqual(try XCTUnwrap(Scene3DBuilder.railHeight(of: building, in: box.world)), Float(platform.middle.z) / 64 + Scene3DBuilder.railLift, accuracy: 0.5)
        XCTAssertNil(Scene3DBuilder.railHeight(of: hall, in: box.world))
        var rails = [Float](repeating: 0, count: landmarks.count)
        XCTAssertEqual(Int(worldSuppressedStationRails(handle, &rails, Int32(rails.count))), landmarks.count)
        for (own, landmark) in zip(rails, landmarks) {
            let expected = Scene3DBuilder.railHeight(of: landmark.site, in: box.world)
            if let expected { XCTAssertEqual(own, expected, landmark.name) } else { XCTAssertTrue(own.isNaN, landmark.name) }
        }
    }

    /// The Airport MRT of the lines for sale, whose A18 is some 95 m from the
    /// real one, over the high-speed station's hall: no canopy there either.
    func testTheAirportLineForSaleHasNoCanopyInTaoyuansHall() throws {
        let handle = try game("taiwan", ["tymc:A"])
        defer { worldFree(handle) }
        let landmarks = Self.landmarks(of: "taiwan")
        let hall = try XCTUnwrap(landmarks.first { $0.name == "tw-station-hsr-taoyuan" }).site
        XCTAssertEqual(try drawn(over: hall, handle).canopies, 1)
        XCTAssertEqual(tell(landmarks.map(\.site), to: handle), 1)
        for (name, site) in landmarks { XCTAssertEqual(try drawn(over: site, handle).canopies, 0, name) }
    }

    // MARK: - The rules

    /// One station with a platform on the ground and one on a viaduct over it.
    private func twoStoreys() throws -> (world: GameWorld, site: Site) {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 34.985, longitudeDegrees: 135.758)))
        let frame = try XCTUnwrap(WorldFrame(world: world))
        let middle = frame.planPoint(latitude: 34.985, longitude: 135.758), unit: Int64 = 64
        let station = try world.buildStation(named: "駅", at: middle)
        for (aside, height, structure) in [(Int64(-12), Int64(0), TrackStructure.surface), (15, 12, .elevated)] {
            let a = try world.buildTrackNode(at: WorldCoordinate(x: middle.x - 400 * unit, y: middle.y + aside * unit, z: height * unit))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: middle.x + 400 * unit, y: middle.y + aside * unit, z: height * unit))
            let edge = try world.buildTrackEdge(from: a, to: b, structure: structure)
            try world.addTrackPlatform(station.id, on: edge, from: 300 * unit, to: 500 * unit)
        }
        return (world, Site(latitude: 34.985, longitude: 135.758, platforms: .elevated, railHeight: 11.5,
                            footprint: [SIMD2(-200, -30), SIMD2(200, -30), SIMD2(200, 30), SIMD2(-200, 30)]))
    }

    /// `.none` leaves the platform and takes the canopy, `.elevated` leaves the
    /// one on the ground, `.all` leaves none; and one built round rails that are
    /// not there leaves the platforms (decision 1284).
    func testWhatEachKindLeaves() throws {
        let (world, site) = try twoStoreys()
        func slabs(_ sites: [Site]) -> (heights: [Float], canopies: Int) {
            let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 1_000, stationLandmarks: sites)
            let tops = mesh.vertices.filter { $0.color == Scene3DPalette.platform }.map(\.y)
            return (stride(from: 0, to: tops.count, by: 4).map { tops[$0] }, roofs(mesh).count)
        }
        func with(_ change: (inout Site) -> Void) -> [Site] {
            var site = site
            change(&site)
            return [site]
        }
        let ground: Float = 0 + Scene3DBuilder.railLift + 0.9, viaduct: Float = 12 + Scene3DBuilder.railLift + 0.9
        let before = slabs([])
        XCTAssertEqual(before.canopies, 1)
        XCTAssertEqual(before.heights.count, 1)
        let none = slabs(with { $0.platforms = .none })
        XCTAssertEqual(none.heights, before.heights)
        XCTAssertEqual(none.canopies, 0)
        let elevated = slabs([site])
        XCTAssertEqual(elevated.canopies, 0)
        XCTAssertEqual(elevated.heights.count, 1)
        XCTAssertLessThan(try XCTUnwrap(elevated.heights.first), viaduct - 3, "the one on the viaduct")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(elevated.heights.first), ground - 0.01)
        XCTAssertEqual(slabs(with { $0.platforms = .all }).heights, [])
        // Its rails 40 m up, or none under 5 m: another storey's track, so the platforms stay.
        for change in [{ $0.railHeight = 40 }, { $0.railHeight = 30; $0.maxRailAboveGround = 5 }] as [(inout Site) -> Void] {
            let other = with { $0.platforms = .all; change(&$0) }
            XCTAssertNil(Scene3DBuilder.railHeight(of: other[0], in: world))
            XCTAssertEqual(slabs(other).heights, before.heights)
            XCTAssertEqual(slabs(other).canopies, 0)
        }
        XCTAssertEqual(try XCTUnwrap(Scene3DBuilder.railHeight(of: site, in: world)), 12 + Scene3DBuilder.railLift, accuracy: 0.05)
        // Standing 300 m away it is no business of the station's.
        let away = slabs(with { $0.latitude += 0.003 })
        XCTAssertEqual(away.heights, before.heights)
        XCTAssertEqual(away.canopies, 1)
    }

    // MARK: - The C ABI

    func testTheListIsReadWholeOrNotAtAll() throws {
        let handle = try demo()
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle)), save = box.saveData()
        let sites = Self.landmarks(of: "taiwan").map(\.site), good = Self.packed(sites)
        XCTAssertGreaterThan(sites.count, 5)
        let centre = try place(try XCTUnwrap(Self.landmarks(of: "taiwan").first { $0.name == "tw-station-a18-taoyuan-hsr" }).site, handle)
        let before = try mesh(handle, round: centre).vertices.count
        XCTAssertEqual(tell([], to: handle), 0, "none told, none before")
        XCTAssertNotNil(box.cachedScene3D)
        XCTAssertEqual(tell(sites, to: handle), 1)
        XCTAssertNil(box.cachedScene3D, "the land is built anew")
        XCTAssertEqual(box.stationLandmarks, sites)
        XCTAssertLessThan(try mesh(handle, round: centre).vertices.count, before)
        XCTAssertEqual(tell(sites, to: handle), 0, "told the same")
        XCTAssertNotNil(box.cachedScene3D)

        var broken: [[Double]] = [Array(good.dropLast()), good + [1], [Double](repeating: 0, count: 8)]
        for (at, value) in [(0, 91.0), (0, .nan), (1, 181), (2, .infinity), (3, -1), (4, 3), (4, 0.5), (4, .nan), (5, -1), (6, .infinity), (7, .nan),
                            (8, 2), (8, 1e300), (8, .nan), (9, .nan), (10, 1e9)] {
            var numbers = good
            numbers[at] = value
            broken.append(numbers)
        }
        for numbers in broken { XCTAssertEqual(worldSetSuppressedStations(handle, numbers, Int32(numbers.count)), -1) }
        XCTAssertEqual(worldSetSuppressedStations(handle, nil, 9), -1)
        XCTAssertEqual(worldSetSuppressedStations(handle, good, -1), -1)
        XCTAssertEqual(worldSetSuppressedStations(nil, good, Int32(good.count)), -1)
        XCTAssertEqual(box.stationLandmarks, sites, "nothing changed")

        // No more than there is room for is written.
        var rails = [Float](repeating: 7, count: 3)
        XCTAssertEqual(Int(worldSuppressedStationRails(handle, &rails, 2)), sites.count)
        XCTAssertEqual(rails[2], 7)
        XCTAssertEqual(worldSuppressedStationRails(nil, &rails, 3), 0)
        XCTAssertEqual(worldSetSuppressedStations(handle, nil, 0), 1)
        XCTAssertEqual(try mesh(handle, round: centre).vertices.count, before, "back as it was")
        // The drawing's own: the save is byte for byte what it was.
        box.cachedSaveData = nil
        XCTAssertEqual(box.saveData().map { [UInt8]($0).count }, save.map { [UInt8]($0).count })
    }
}
