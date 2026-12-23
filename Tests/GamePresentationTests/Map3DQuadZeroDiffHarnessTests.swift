import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1338 (QUAD-TRACK-PHASE2B-D0-HARNESS): the zero-change baseline
/// the four-track work (Phase 2B) is held to. Each place's still scene,
/// built twice from the same game and files, hands the GPU the same frame
/// from each fixed camera (``Map3DFrameLedger``): the same chunks in view,
/// the same batches in the same order, each with the same index, instance,
/// vertex and triangle counts, bytes and content; and the scene as a whole
/// the same buffers. The places are the ones the four-track switch must
/// leave alone: a player's own line and a THSR station with passing
/// tracks in Taiwan, Hong Kong's shared corridor, Rovaniemi's broad gauge,
/// Kansai before anything is bought and with JR's Kyoto and Kobe Lines
/// and the Osaka Loop Line (the double-track A and O) bought. Taiwan's
/// two run in every pull request's CI; the overseas four take a minute or
/// so each and run with `MAP3D_D0=1`.
///
/// The negative controls prove the comparison sees what it must: one
/// triangle more, a count one more, a triangle drawn in another chunk's
/// batch (the totals unchanged), one colour step, the same piece twice at
/// two levels, a batch added to one frame and taken from another, and the
/// same batches drawn in another order are each a difference. What they
/// tamper with is the tests' own copy; nothing of it is in the app.
///
/// Against another build (a later PR against `main`): run these with
/// `MAP3D_D0_LEDGER_OUT=<folder>` on `main`, then with
/// `MAP3D_D0_LEDGER_BASE=<folder>` on the branch.
@MainActor
final class Map3DQuadZeroDiffHarnessTests: XCTestCase {
    typealias Ledger = Map3DFrameLedger

    /// A place a scene is built round.
    struct Place {
        let name: String
        /// `nil`: Taiwan's map.
        let map: OverseasMap?
        let latitude: Double, longitude: Double
        /// The real lines bought first, in order.
        let buy: [String]
        /// A line of the player's own across it (Taiwan).
        var playerLine = false
    }

    /// Half the side of the square built round a place, in metres: four
    /// chunks by four, and the camera's view past them empty.
    static let half: Double = 1_024

    /// The fixed cameras, each at the place: oblique from the distance's
    /// own tilt, close at a station's end (the close detail and street
    /// fronts drawn), and straight down from further out.
    static let cameras: [(name: String, camera: Map3DCamera)] = {
        var overhead = Map3DCamera(target: .zero, distance: 1_400, heading: 0, viewport: (402, 874))
        overhead.pitch = 0
        return [
            ("oblique", Map3DCamera(target: .zero, distance: 700, heading: 0.6, viewport: (402, 874))),
            ("stationEnd", Map3DCamera(target: .zero, distance: 160, heading: 2.2, viewport: (402, 874))),
            ("overhead", overhead),
        ]
    }()

    // MARK: - Old against old

    func testTaiwanPlayerLineDrawsTheSameTwice() throws {
        try holds(Self.taichung, built: Self.taichungBuilt.get(), first: Self.taichungScene.get())
    }

    /// THSR Taichung: two platform tracks beside the two through tracks,
    /// drawn from the real railways (none bought).
    func testTaiwanHighSpeedPassingStationDrawsTheSameTwice() throws {
        try holds(Place(name: "taiwan-thsr-taichung", map: nil, latitude: 24.1121, longitude: 120.6159, buy: []))
    }

    /// Tsing Yi, where the Airport Express runs on the Tung Chung Line's
    /// track (decisions 1281, 1289).
    func testHongKongSharedCorridorDrawsTheSameTwice() throws {
        try holds(Place(name: "hongkong-tsing-yi", map: .hongKong, latitude: 22.3585, longitude: 114.1077,
                        buy: [HongKongSharedCorridorTests.local, HongKongSharedCorridorTests.express]), heavy: true)
    }

    /// Rovaniemi: the broad gauge.
    func testRovaniemiBroadGaugeDrawsTheSameTwice() throws {
        try holds(Place(name: "rovaniemi", map: .rovaniemi, latitude: 66.4977, longitude: 25.7143, buy: ["vr:KJA"]), heavy: true)
    }

    func testKansaiBeforeAnythingIsBoughtDrawsTheSameTwice() throws {
        try holds(Place(name: "kansai-unbought", map: .kansai, latitude: 34.7025, longitude: 135.4959, buy: []), heavy: true)
    }

    /// Osaka: the double-track A (JR Kyoto and Kobe Lines) and O (Osaka
    /// Loop Line), the lines the four tracks are laid beside.
    func testKansaiDoubleTrackAAndODrawTheSameTwice() throws {
        try holds(Place(name: "kansai-A-O", map: .kansai, latitude: 34.7025, longitude: 135.4959, buy: ["jrwest:A", OsakaLoopLineTests.id]), heavy: true)
    }

    /// Whether the places that take minutes to build (`heavy`) are built:
    /// with `MAP3D_D0=1`, or when ledgers are kept or compared.
    static var buildsEveryPlace: Bool {
        let environment = ProcessInfo.processInfo.environment
        return ["MAP3D_D0", "MAP3D_D0_LEDGER_OUT", "MAP3D_D0_LEDGER_BASE"].contains { !(environment[$0] ?? "").isEmpty }
    }

    /// Built twice, `place`'s scene is the same whole and from each camera.
    /// A `heavy` place (one to four lines bought on an overseas map, a
    /// minute or so) only with ``buildsEveryPlace``: a pull request's CI
    /// runs Taiwan's two and the controls.
    private func holds(_ place: Place, heavy: Bool = false, built given: Built? = nil, first made: Map3DScene? = nil,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        if heavy, !Self.buildsEveryPlace {
            throw XCTSkip("Set MAP3D_D0=1 to build \(place.name) (decision 1338).")
        }
        let built = try given ?? Self.build(place)
        let first = made ?? built.scene(), second = built.scene()
        let totals = Ledger.Totals(first)
        XCTAssertGreaterThan(totals.triangles, 0, "\(place.name): something is built", file: file, line: line)
        XCTAssertEqual(Ledger.Totals.differences(totals, Ledger.Totals(second), scene: place.name), [], file: file, line: line)
        XCTAssertEqual(try Ledger.keep(totals, scene: place.name), [], file: file, line: line)
        let models = Map3DModelPack.standard
        for (name, camera) in Self.cameras {
            let before = Ledger(scene: place.name, camera: name, of: first, camera: camera, models: models)
            let after = Ledger(scene: place.name, camera: name, of: second, camera: camera, models: models)
            // Not an empty comparison: chunks in view and their ground drawn.
            XCTAssertFalse(before.visible.isEmpty, "\(place.name) \(name): chunks in view", file: file, line: line)
            XCTAssertTrue(before.batches.contains { $0.batch == "mesh" && $0.triangles > 0 }, "\(place.name) \(name)", file: file, line: line)
            XCTAssertEqual(before.problems, [], file: file, line: line)
            XCTAssertEqual(Ledger.differences(before, after), [], file: file, line: line)
            XCTAssertEqual(try Ledger.keep(after), [], file: file, line: line)
            print("D0 \(place.name) \(name): \(before.visible.count) chunks in view, \(before.drawCalls) draws, "
                + "\(before.triangles) triangles, \(before.bytes) bytes")
        }
    }

    // MARK: - Building a place

    /// A place's game and the files its scene is built from, as the app
    /// reads them (`Map3DMapLoadReportTests`), round a square of ``half``.
    struct Built {
        let world: GameWorld
        let frame: (region: WorldRegion, originX: Double, originY: Double)
        let tiles: BaseMapTiles
        let city: [CityTileArea]
        let footprints: FootprintTiles
        let heights: HeightGrid?
        let landCover: LandCoverGrid?
        let water: WaterGrid?
        let noBuild: RealNoBuildLand?
        let railways: RealRailways?
        let temples: RealTemples?

        func scene() -> Map3DScene {
            Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: frame, baseMap: tiles,
                       cityTiles: city, footprints: footprints, heights: heights, landCover: landCover,
                       lineBands: Map3DLineBands(world: world, palette: .standard), railways: railways, temples: temples, noBuild: noBuild,
                       water: water)
        }
    }

    static let base = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap")

    static func build(_ place: Place) throws -> Built {
        var world: GameWorld
        var railways: RealRailways?
        let ground: OverseasGround?
        let pack: MapPack?
        if let map = place.map {
            let session: GameSession
            switch map {
            case .hongKong: session = try RealLineDualGroundTests.game(.hongKong, flat: false, everything: true)
            case .rovaniemi: session = try RealLineDualGroundTests.game(.rovaniemi, flat: false)
            case .kansai: session = try RealLineDualGroundTests.game(.kansai, flat: false)
            case .fukuoka: session = try RealLineDualGroundTests.game(.fukuoka, flat: false)
            // No pack is bundled yet (decision 1855), so no place here names it.
            case .tokyo: throw XCTSkip("the Tokyo map has no pack yet")
            }
            try RealLineDualGroundTests.buy(place.buy, in: session)
            world = session.world
            railways = session.railways
            pack = HongKongRailwaysTests.pack(map)
            ground = try OverseasGround(city: map, pack: XCTUnwrap(pack))
        } else {
            world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude)))
            railways = try XCTUnwrap(Map3DRealTrainsTests.railways)
            pack = nil
            ground = nil
        }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        if place.playerLine {
            let across = Int64(1_600 * metre)
            world = try LineBuilder.line(through: [PlanPoint(x: Int64(at.x) - across, y: Int64(at.y) - across / 3),
                                                   PlanPoint(x: Int64(at.x) + across, y: Int64(at.y) + across / 3)], in: world)
        }
        let origin = (x: at.x.rounded(), y: at.y.rounded())
        let region = WorldRegion(minX: origin.x - half * metre, minY: origin.y - half * metre,
                                 maxX: origin.x + half * metre, maxY: origin.y + half * metre)
        let taiwan = try Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped)
        let buildings = try Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped)
        let tiles = try BaseMapTiles(data: taiwan, cities: ground?.baseMaps ?? [])
        let footprints = try FootprintTiles(data: buildings, cities: (pack?.buildingsFiles ?? []).map { try Data(contentsOf: $0, options: .alwaysMapped) })
        var land = try RealNoBuildLand(data: RealWorldDataLoadTests.file("taiwan_no_build", "json"))
        land.airfields = try RealAirfields(data: Data(contentsOf: base.appendingPathComponent("taiwan_airfields.json")))
        if let own = pack?.noBuildLand(airfields: true) { land = land.adding(own) }
        if let ground {
            return Built(world: world, frame: (region, origin.x, origin.y), tiles: tiles, city: [], footprints: footprints,
                         heights: ground.heights, landCover: ground.landCover, water: ground.water, noBuild: land, railways: railways,
                         temples: nil)
        }
        return Built(world: world, frame: (region, origin.x, origin.y), tiles: tiles,
                     city: CityTileArea.areas(in: base.appendingPathComponent("city")), footprints: footprints,
                     heights: try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat")),
                     landCover: try LandCoverGrid(data: RealWorldDataLoadTests.file("taiwan_landcover", "dat")),
                     water: try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json")), noBuild: land, railways: railways,
                     temples: try RealTemples(data: Data(contentsOf: base.appendingPathComponent("taiwan_temples.json"))))
    }

    // MARK: - Negative controls

    /// Taichung Station with a line of the player's across it: built
    /// once for its own test and the controls.
    static let taichung = Place(name: "taiwan-taichung", map: nil, latitude: 24.1372, longitude: 120.6869, buy: [], playerLine: true)
    static let taichungBuilt = Result { try build(taichung) }
    static let taichungScene = Result { try taichungBuilt.get().scene() }
    static let controls = Result { try taichungScene.get().chunks.map(Ledger.Source.init) }

    private func ledger(_ chunks: [Ledger.Source], _ camera: Int = 1) -> Ledger {
        Ledger(scene: "control", camera: Self.cameras[camera].name, chunks: chunks, camera: Self.cameras[camera].camera,
               models: Map3DModelPack.standard)
    }

    /// The chunks drawn in full from the station's end, their places in
    /// `chunks`, with something past their ground.
    private func drawnInFull(_ chunks: [Ledger.Source]) throws -> [Int] {
        let full = ledger(chunks).batches.filter { $0.pass == "chunks" && $0.batch == "mesh" && $0.level == -1 }.map(\.chunk)
        let places = chunks.indices.filter { full.contains(chunks[$0].key) && chunks[$0].mesh.indices.count > chunks[$0].baseIndexCount }
        XCTAssertGreaterThanOrEqual(places.count, 2, "two chunks drawn in full")
        return places
    }

    /// One triangle more in a chunk drawn in full: its mesh draws three
    /// indices more, and the scene has a triangle more.
    func testOneTriangleMoreIsADifference() throws {
        var chunks = try Self.controls.get()
        let before = ledger(chunks), totals = Ledger.Totals(chunks)
        let at = try XCTUnwrap(drawnInFull(chunks).first)
        let corner = chunks[at].mesh.vertices[Int(chunks[at].mesh.indices[0])]
        chunks[at].mesh.appendTriangle([corner, corner, corner])
        let found = Ledger.differences(before, ledger(chunks))
        XCTAssertTrue(found.contains { $0.contains("chunks/\(chunks[at].key)/mesh") && $0.contains("indices") }, "\(found)")
        XCTAssertEqual(Ledger.Totals.differences(totals, Ledger.Totals(chunks), scene: "control").count, 1)
    }

    /// A batch drawing one index or one instance more, and a draw more
    /// (in a pass the ledger knows, and in one it does not).
    func testACountOneMoreIsADifference() throws {
        let before = ledger(try Self.controls.get())
        var more = before
        more.batches[0].indices += 1
        XCTAssertFalse(Ledger.differences(before, more).isEmpty)
        let instanced = try XCTUnwrap(before.batches.firstIndex { $0.instances > 1 }, "an instanced batch")
        more = before
        more.batches[instanced].instances += 1
        XCTAssertTrue(Ledger.differences(before, more).contains { $0.contains("instances") })
        more = before
        var extra = before.batches[0]
        extra.chunk = "99,99"
        more.batches.append(extra)
        XCTAssertTrue(Ledger.differences(before, more).contains { $0.contains("chunks draws") && $0.contains("(+1)") })
        more = before
        extra.pass = "quadDeck"
        more.batches.append(extra)
        XCTAssertTrue(Ledger.differences(before, more).contains { $0.contains("unknown pass quadDeck") })
    }

    /// A triangle drawn in another chunk's batch (as a face of one line
    /// drawn with another's): the draws and triangles are as many as
    /// before, and it is still a difference.
    func testATriangleInAnotherBatchIsADifference() throws {
        var chunks = try Self.controls.get()
        let before = ledger(chunks)
        let full = try drawnInFull(chunks)
        let from = full[0], to = full[1]
        let indices = chunks[from].mesh.indices
        let moved = indices.suffix(3).map { chunks[from].mesh.vertices[Int($0)] }
        chunks[from].mesh = Map3DMesh(vertices: chunks[from].mesh.vertices, indices: Array(indices.dropLast(3)))
        chunks[to].mesh.appendTriangle(moved)
        let after = ledger(chunks)
        XCTAssertEqual(after.drawCalls, before.drawCalls)
        XCTAssertEqual(after.triangles, before.triangles)
        let found = Ledger.differences(before, after)
        XCTAssertTrue(found.contains { $0.contains("chunks/\(chunks[from].key)/mesh") }, "\(found)")
        XCTAssertTrue(found.contains { $0.contains("chunks/\(chunks[to].key)/mesh") }, "\(found)")
    }

    /// One vertex's colour one step redder (on Linux, what stands for one
    /// pixel): every count as before, and still a difference.
    func testOneColourStepIsADifference() throws {
        var chunks = try Self.controls.get()
        let before = ledger(chunks)
        let at = try XCTUnwrap(drawnInFull(chunks).first)
        var vertices = chunks[at].mesh.vertices
        let index = Int(chunks[at].mesh.indices[0])
        vertices[index].color = vertices[index].color & 0xFF == 0xFF ? vertices[index].color - 1 : vertices[index].color + 1
        chunks[at].mesh = Map3DMesh(vertices: vertices, indices: chunks[at].mesh.indices)
        let after = ledger(chunks)
        XCTAssertEqual(after.triangles, before.triangles)
        XCTAssertEqual(after.bytes, before.bytes)
        XCTAssertEqual(Ledger.differences(before, after), ["control stationEnd: chunks/\(chunks[at].key)/mesh: content"])
    }

    /// The same piece twice, at two levels (as two piers at one place on
    /// two decks given one id): wrong in the ledger itself, compared with
    /// anything.
    func testOnePieceTwiceAtTwoLevelsIsADifference() throws {
        let before = ledger(try Self.controls.get())
        var twice = before
        var again = before.batches[0]
        again.level += 1
        twice.batches.append(again)
        XCTAssertFalse(twice.problems.isEmpty)
        XCTAssertFalse(Ledger.differences(twice, twice).isEmpty)
        XCTAssertTrue(Ledger.differences(before, twice).contains { $0.contains("twice") })
    }

    /// A draw more in one frame and one fewer in another are two
    /// differences, never netted to none.
    func testFramesAreNotSetAgainstEachOther() throws {
        let chunks = try Self.controls.get()
        let one = ledger(chunks, 0), two = ledger(chunks, 1)
        var more = one, fewer = two
        var extra = one.batches[0]
        extra.chunk = "99,99"
        more.batches.append(extra)
        fewer.batches.removeLast()
        XCTAssertEqual(more.drawCalls + fewer.drawCalls, one.drawCalls + two.drawCalls)
        XCTAssertFalse(Ledger.differences(one, more).isEmpty)
        XCTAssertFalse(Ledger.differences(two, fewer).isEmpty)
        XCTAssertFalse(Ledger.differences(one, two).isEmpty, "two cameras' frames are not one")
    }

    /// The same batches drawn in another order.
    func testAnotherOrderIsADifference() throws {
        let before = ledger(try Self.controls.get())
        XCTAssertGreaterThan(before.batches.count, 2)
        var swapped = before
        swapped.batches.swapAt(0, 1)
        XCTAssertTrue(Ledger.differences(before, swapped).contains { $0.contains("another order") })
        var view = before
        view.visible.swapAt(0, 1)
        XCTAssertFalse(Ledger.differences(before, view).isEmpty)
    }

    /// The digest is FNV-1a's, the same every run: what a ledger kept by
    /// one build is compared with in another.
    func testTheDigestIsTheSameEveryRun() {
        var digest = Ledger.Digest()
        XCTAssertEqual(digest.hex, "cbf29ce484222325")
        digest.add([UInt64(1)])
        var again = Ledger.Digest()
        again.add([UInt64(1)])
        XCTAssertEqual(digest, again)
        XCTAssertNotEqual(digest.hex, Ledger.Digest().hex)
        XCTAssertEqual(MemoryLayout<Map3DVertex>.size, 40)
        XCTAssertEqual(MemoryLayout<Map3DVertex>.stride, 40)
        XCTAssertEqual(MemoryLayout<Map3DBoxInstance>.size, MemoryLayout<Map3DBoxInstance>.stride)
    }
}
