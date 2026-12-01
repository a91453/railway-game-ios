import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 428: a game saved without roads turns them on from the bus
/// tool, and then runs buses; the tutorial and the lessons cannot, and a
/// real-world map outside Taiwan whose land came all at once has no roads to
/// read (decision 440: one in Taiwan reads them round its stations).
@MainActor
final class RoadsTurnOnTests: XCTestCase {
    /// `SaveFixtures/`, at the repository root.
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("SaveFixtures", isDirectory: true)

    private func fixture(_ name: String) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: Self.fixtures.appendingPathComponent(name))).world
    }

    /// A save as a build before decision 400 wrote it: `world` with no
    /// `"roads"` key.
    private func savedBeforeRoads(_ world: GameWorld) throws -> GameWorld {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: world))) as? [String: Any])
        var inner = try XCTUnwrap(json["world"] as? [String: Any])
        inner["roads"] = nil
        json["world"] = inner
        return try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: json)).world
    }

    /// The cell a point lies in.
    private func cell(of point: PlanPoint) -> CellPosition {
        CellPosition(row: Int(point.y / Land.cellLength), column: Int(point.x / Land.cellLength))
    }

    /// Turns the roads on in `session`, then opens a bus route from a
    /// station built on the road cell `at` to a stop on the road beside it,
    /// and checks the game saves and reads back as it is.
    private func turnOnAndRunABus(_ session: GameSession, at middle: CellPosition, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertNil(session.world.roads, file: file, line: line)
        XCTAssertFalse(session.allowsBusTool, "no routes without roads", file: file, line: line)
        XCTAssertTrue(session.allows(ConstructionTool.bus), "the tool is there, to turn them on", file: file, line: line)
        XCTAssertEqual(session.roadsOffer, .available, file: file, line: line)

        session.turnOnRoads()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "", file: file, line: line)
        let roads = try XCTUnwrap(session.world.roads, file: file, line: line)
        XCTAssertTrue(roads.cells.contains(middle), "\(middle)", file: file, line: line)
        XCTAssertTrue(session.allowsBusTool, file: file, line: line)
        XCTAssertNil(session.roadsOffer, file: file, line: line)

        let station = try session.performEdit { world throws(GameError) in try world.buildStation(named: "Bus", at: middle.middle) }
        let stop = try XCTUnwrap(
            [(0, 1), (1, 0), (0, -1), (-1, 0), (1, 1), (-1, -1), (1, -1), (-1, 1)]
                .map { CellPosition(row: middle.row + $0.0, column: middle.column + $0.1) }
                .first { session.world.roads?.cells.contains($0) == true },
            "a road beside the station", file: file, line: line
        )
        let outcome = session.perform(.createBusRoute(station.id, stops: [.init(stop)], service: .every(minutes: 15), buses: 1)) { _, _, _ in "" }
        XCTAssertNotNil(outcome, session.message?.text ?? "", file: file, line: line)
        XCTAssertEqual(session.world.busRoutes.count, 1, file: file, line: line)

        let saved = try JSONEncoder().encode(SavedGame(world: session.world))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: saved).world, session.world, "saved and read back", file: file, line: line)
    }

    // MARK: - Blank maps

    /// A blank map bought tile by tile (version 40): its town seed is
    /// kept, but the fixture's land was laid by hand, not drawn from it,
    /// so the seed's towns are not there and the world's middle is taken;
    /// the tile it bought gets its towns' roads from the seed, as when it
    /// was bought with roads on.
    func testABoughtBlankMapsSaveGetsItsTownsRoads() throws {
        let world = try fixture("v40-map-expansion.json")
        let seed = try XCTUnwrap(world.mapExpansion?.townSeed)
        let middle = PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)
        XCTAssertNotEqual(world.startingTowns(), Land.townCentres(seed: seed, in: world.bounds))
        XCTAssertEqual(world.startingTowns(), [middle])
        let session = GameSession(world: world)
        try turnOnAndRunABus(session, at: cell(of: middle))
        let roads = try XCTUnwrap(session.world.roads)
        let tiles = roads.towns.map { MapExpansion.tile(ofCellRow: $0.row, column: $0.column) }
        XCTAssertEqual(Set(tiles), Set(try XCTUnwrap(world.mapExpansion?.owned)), "each tile owned has towns with roads")
        XCTAssertEqual(roads.towns.first, cell(of: middle))
        XCTAssertGreaterThan(roads.towns.count, 1)
    }

    /// A blank map whose save keeps no seed (version 12's towns): the
    /// world's middle, where every blank map's first town is.
    func testABlankMapWithNoSeedStartsAtTheWorldsMiddle() throws {
        let world = try fixture("v12-land-towns.json")
        let middle = PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)
        XCTAssertEqual(world.startingTowns(), [middle])
        XCTAssertNotNil(world.land.cell(row: cell(of: middle).row, column: cell(of: middle).column), "the town is there")
        try turnOnAndRunABus(GameSession(world: world), at: cell(of: middle))
    }

    /// A new game's seed, kept by its demand events, finds its towns; a
    /// seed whose towns have no land is passed over.
    func testTheSeedIsTheOneWhoseTownsAreThere() throws {
        var world = try savedBeforeRoads(GameWorld.newGame(eventSeed: 42))
        XCTAssertNil(world.roads)
        XCTAssertEqual(world.startingTowns(), Land.townCentres(seed: 42, in: world.bounds))
        world.setDemandEvents(seed: 7)
        XCTAssertEqual(world.startingTowns(), Land.townCentres(seed: 42, in: world.bounds), "the weather's seed is 42 still")
        let session = GameSession(world: world)
        try turnOnAndRunABus(session, at: cell(of: Land.townCentres(seed: 42, in: world.bounds)[0]))
        // The same roads a new game of that seed starts with.
        XCTAssertEqual(session.world.roads?.towns, GameWorld.newGame(eventSeed: 42).roads?.towns)
    }

    // MARK: - Real-world maps

    /// A real-world map whose land is read as it is needed: the base map's
    /// roads of its land, read in the same edit.
    func testARealMapsSaveReadsTheBaseMapsRoads() throws {
        var world = GameWorld.newWholeTaiwanGame()
        let frame = RealWorldFrame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds)
        let position = frame.worldPosition(latitude: 25.0478, longitude: 121.5170)
        let taipei = PlanPoint(x: Int64(position.x.rounded()), y: Int64(position.y.rounded()))
        _ = try world.buildStation(named: "Taipei", at: taipei)
        let session = GameSession(world: try savedBeforeRoads(world))
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        session.readLandRoundStations()
        XCTAssertNil(session.world.roads)
        XCTAssertNotNil(session.world.landBlocks)
        XCTAssertEqual(session.roadsOffer, .available)

        session.turnOnRoads()
        let roads = try XCTUnwrap(session.world.roads)
        XCTAssertEqual(roads.towns, [], "a real map's roads are the base map's")
        XCTAssertEqual(roads.readBlocks, Set(try XCTUnwrap(session.world.landBlocks)), "every block of its land read")
        XCTAssertGreaterThan(roads.cells.count, 1_000, "Taipei's streets")
        XCTAssertTrue(session.allowsBusTool)

        // The same edit replays to the same world.
        let report = try JSONDecoder().decode(
            CommandLogReport.self, from: session.commandLogReport(version: "0.9", build: "90", data: [:]).encoded()
        )
        let replay = try CommandLogReplay(report)
        XCTAssertNil(replay.stopped?.reason)
        XCTAssertEqual(replay.session.world, session.world)
    }

    /// Decision 440: a real-world map of Taiwan whose land came all at
    /// once (version 4's demo, at Taipei Station) reads the base map's
    /// roads round its stations, the blocks a map reading its land as it
    /// is needed would read there, and leaves its land as it was.
    func testAnEarlyTaiwanMapReadsTheBaseMapsRoadsRoundItsStations() throws {
        let world = try fixture("v4-real-world-demo-90-minutes.json")
        XCTAssertNotNil(world.geoAnchor)
        XCTAssertNil(world.landBlocks)
        let session = GameSession(world: world)
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        // The data arrives as the app hands it over (logged, decision 193).
        session.readLandRoundStations()
        XCTAssertNil(session.world.roads)
        XCTAssertTrue(session.allows(ConstructionTool.bus))
        XCTAssertEqual(session.roadsOffer, .available)

        session.turnOnRoads()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        let roads = try XCTUnwrap(session.world.roads)
        XCTAssertEqual(roads.towns, [], "a real map's roads are the base map's")
        XCTAssertEqual(roads.readBlocks, GameSession.blocksRoundStations(of: session.world))
        XCTAssertFalse(roads.readBlocks.isEmpty)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let baseMap = try XCTUnwrap(session.baseMap)
        XCTAssertEqual(
            roads.cells, RealRoadCells.read(blocks: roads.readBlocks, tiles: baseMap, frame: frame, bounds: session.world.bounds).roads,
            "the same cells as a map reading its land would get in those blocks"
        )
        XCTAssertGreaterThan(roads.cells.count, 50, "Taipei's streets")
        XCTAssertNil(session.world.landBlocks, "its land is left as it was")
        XCTAssertEqual(session.world.land, world.land)
        XCTAssertTrue(session.allowsBusTool)
        XCTAssertNil(session.roadsOffer)

        // The same edit replays to the same world, and saves and reads back.
        let report = try JSONDecoder().decode(
            CommandLogReport.self, from: session.commandLogReport(version: "0.9", build: "90", data: [:]).encoded()
        )
        let replay = try CommandLogReplay(report)
        XCTAssertNil(replay.stopped?.reason)
        XCTAssertEqual(replay.session.world, session.world)
        let saved = try JSONEncoder().encode(SavedGame(world: session.world))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: saved).world, session.world)

        // A station on one of its roads runs a bus to the road beside it.
        let beside = [(0, 1), (1, 0), (0, -1), (-1, 0)]
        let placed = roads.cells.sorted { ($0.row, $0.column) < ($1.row, $1.column) }.lazy.compactMap { cell -> (StationID, CellPosition)? in
            guard let stop = beside.map({ CellPosition(row: cell.row + $0.0, column: cell.column + $0.1) }).first(where: roads.cells.contains),
                  let station = try? session.performEdit({ world throws(GameError) in try world.buildStation(named: "Bus", at: cell.middle) })
            else { return nil }
            return (station.id, stop)
        }.first
        let (station, stop) = try XCTUnwrap(placed, "a station on a road")
        let outcome = session.perform(.createBusRoute(station, stops: [.init(stop)], service: .every(minutes: 15), buses: 1)) { _, _, _ in "" }
        XCTAssertNotNil(outcome, session.message?.text ?? "")
        XCTAssertEqual(session.world.busRoutes.count, 1)
    }

    /// Decision 440: on such a map a station built later gets the roads
    /// round it with its edit, as a map reading its land does.
    func testAStationBuiltLaterOnAnEarlyTaiwanMapGetsItsRoads() throws {
        // A real-world game of the usual size with its people given at
        // once (Ruifang, as the real-world demo), saved before it had roads.
        let frame = RealWorldFrame(anchor: RealWorldDemo.anchor, bounds: GameWorld.newGameBounds)
        let middle = PlanPoint(x: GameWorld.newGameBounds.width / 2, y: GameWorld.newGameBounds.height / 2)
        var world = GameWorld.newGame(anchor: frame.anchor, land: [LandCell(row: cell(of: middle).row, column: cell(of: middle).column, use: .residential, residents: 100, jobs: 0)])
        XCTAssertNil(world.landBlocks)
        _ = try world.buildStation(named: "Middle", at: middle)
        world = try savedBeforeRoads(world)
        XCTAssertNil(world.roads)
        let session = GameSession(world: world)
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        // The data arrives as the app hands it over (logged, decision 193).
        session.readLandRoundStations()
        XCTAssertNil(session.world.roads)
        XCTAssertEqual(session.roadsOffer, .available)
        session.turnOnRoads()
        let before = try XCTUnwrap(session.world.roads)
        XCTAssertEqual(before.readBlocks, GameSession.blocksRoundStations(of: session.world))
        let corner = PlanPoint(x: Land.blockLength / 2, y: Land.blockLength / 2)
        _ = try session.performEdit { world throws(GameError) in try world.buildStation(named: "Corner", at: corner) }
        let after = try XCTUnwrap(session.world.roads)
        XCTAssertEqual(after.readBlocks, GameSession.blocksRoundStations(of: session.world))
        XCTAssertTrue(after.readBlocks.isStrictSuperset(of: before.readBlocks), "the corner's blocks read with its station")
        XCTAssertNil(session.world.landBlocks)
    }

    /// A real-world map outside Taiwan whose land came all at once: the
    /// base map is Taiwan's alone, so no city roads come; decision 438:
    /// the roads still turn on, empty, for the player to lay their own,
    /// and the bus tool's stops go along those (no base map roads).
    func testAMapOutsideTaiwanTurnsOnOnlyThePlayersOwnRoads() throws {
        var world = try fixture("v4-real-world-demo-90-minutes.json")
        world.setGeoAnchor(GeoAnchor(latitude: 356_812_000, longitude: 1_397_671_000)) // Tokyo Station
        XCTAssertNil(world.landBlocks)
        let session = GameSession(world: world, language: .english)
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        XCTAssertTrue(session.allows(ConstructionTool.bus))
        XCTAssertEqual(session.roadsOffer, .ownRoadsOnly)
        session.turnOnRoads()
        let roads = try XCTUnwrap(session.world.roads)
        XCTAssertTrue(roads.allCells.isEmpty, "no city roads where the base map has none")
        XCTAssertNil(session.roadsOffer)
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertNil(session.busRoads, "stops go along the player's road cells, not the base map's")
        XCTAssertEqual(
            RoadsOffer.ownRoadsOnly.text(in: .english),
            "This map has no roads of its own. Turn roads on, then lay your own in the Transit tool and run buses on them."
        )
        XCTAssertEqual(RoadsOffer.ownRoadsOnly.text(in: .traditionalChinese), "這張地圖沒有現成的道路。打開後，可以在「接駁」工具自己鋪路，再開公車。")
    }

    /// The real railways the Pingxi challenge and the real-world demo are
    /// built on.
    private static func railways() throws -> RealRailways {
        let root = fixtures.deletingLastPathComponent()
        func file(_ name: String) throws -> Data {
            try Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealRailways/\(name)"))
        }
        return try RealRailways(lines: file("track_lines.geojson"), stations: file("track_stations.geojson"), names: file("station_names.json"))
    }

    /// The Pingxi challenge as the launcher builds it: its people given at
    /// once (a few cells stand for the app's population here).
    private func pingxi() throws -> GameWorld {
        let middle = PlanPoint(x: GameWorld.newGameBounds.width / 2, y: GameWorld.newGameBounds.height / 2)
        return PingxiChallenge.make(
            in: .english, railways: try Self.railways(),
            land: [LandCell(row: cell(of: middle).row, column: cell(of: middle).column, use: .residential, residents: 100, jobs: 0)]
        )
    }

    /// Decision 440: a new Pingxi challenge (and the real-world demo it is
    /// built on) starts with roads, read round its stations as the game
    /// begins; its land stays as it came.
    func testANewPingxiChallengeStartsWithItsRoads() throws {
        let world = try pingxi()
        XCTAssertNil(world.landBlocks)
        let roads = try XCTUnwrap(world.roads)
        XCTAssertEqual(roads, RoadGrid(), "none read yet, none to grow from")
        let session = GameSession(world: world)
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        session.readLandRoundStations()
        let read = try XCTUnwrap(session.world.roads)
        XCTAssertEqual(read.readBlocks, GameSession.blocksRoundStations(of: session.world))
        XCTAssertGreaterThan(read.cells.count, 1_000, "the valley's and Ruifang's streets")
        XCTAssertNil(session.world.landBlocks)
        XCTAssertEqual(session.world.land, world.land)
        XCTAssertTrue(session.allowsBusTool)
        XCTAssertNil(session.roadsOffer)
        XCTAssertNotNil(session.world.scenario, "still the challenge")
    }

    /// Decision 440: a Pingxi challenge saved before (the author's of
    /// 2026-10-12) turns them on from the bus tool, as any old save.
    func testAnOldPingxiSaveTurnsItsRoadsOn() throws {
        let world = try savedBeforeRoads(try pingxi())
        XCTAssertNil(world.roads)
        let session = GameSession(world: world)
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        session.readLandRoundStations()
        XCTAssertEqual(session.roadsOffer, .available)
        session.turnOnRoads()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        let roads = try XCTUnwrap(session.world.roads)
        XCTAssertEqual(roads.readBlocks, GameSession.blocksRoundStations(of: session.world))
        XCTAssertGreaterThan(roads.cells.count, 1_000)
    }

    /// Decision 440: Kinmen and Matsu lie outside the whole of Taiwan's
    /// box, so their games are given their people at once; they start with
    /// roads too, read round a station from the base map.
    func testANewKinmenOrMatsuGameStartsWithItsRoads() throws {
        let middle = PlanPoint(x: GameWorld.newGameBounds.width / 2, y: GameWorld.newGameBounds.height / 2)
        // Jincheng on Kinmen, Nangan on Matsu.
        for (latitude, longitude) in [(244_329_000 as Int64, 1_183_171_000 as Int64), (261_597_000, 1_199_516_000)] {
            let anchor = try XCTUnwrap(GeoAnchor(latitude: latitude, longitude: longitude))
            var world = GameWorld.newGame(anchor: anchor, land: [LandCell(row: cell(of: middle).row, column: cell(of: middle).column, use: .residential, residents: 100, jobs: 0)])
            XCTAssertNil(world.landBlocks)
            XCTAssertEqual(world.roads, RoadGrid(), "\(latitude)")
            _ = try world.buildStation(named: "Middle", at: middle)
            let session = GameSession(world: world)
            try CommandLogReplay.realWorld.install(
                RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
            )
            session.readLandRoundStations()
            let roads = try XCTUnwrap(session.world.roads)
            XCTAssertEqual(roads.readBlocks, GameSession.blocksRoundStations(of: session.world), "\(latitude)")
            XCTAssertGreaterThan(roads.cells.count, 300, "the island's streets round the station, \(latitude)")
            XCTAssertNil(session.roadsOffer)
        }
    }

    /// A new real-world game outside Taiwan with its people given: no roads,
    /// and the tool says why.
    func testANewGameOutsideTaiwanHasNoRoads() throws {
        let tokyo = try XCTUnwrap(GeoAnchor(latitude: 356_812_000, longitude: 1_397_671_000))
        let world = GameWorld.newGame(anchor: tokyo, land: [LandCell(row: 128, column: 128, use: .residential, residents: 100, jobs: 0)])
        XCTAssertNil(world.roads)
        XCTAssertEqual(GameSession(world: world).roadsOffer, .ownRoadsOnly)
    }

    /// Which places the base map has roads for: Taiwan, Penghu, Kinmen
    /// and Matsu; not the coast across the strait, nor far away, nor the
    /// open sea the country lookup takes for Taiwan.
    func testTheBaseMapsRoadsAreTaiwans() throws {
        func anchor(_ latitude: Double, _ longitude: Double) throws -> GeoAnchor {
            try XCTUnwrap(GeoAnchor(latitude: Int64((latitude * 10_000_000).rounded()), longitude: Int64((longitude * 10_000_000).rounded())))
        }
        for (latitude, longitude) in [(25.0478, 121.5170), (25.0805, 121.7756), (22.6273, 120.3014), (23.5711, 119.5793), (24.4329, 118.3171), (26.1597, 119.9516)] {
            XCTAssertTrue(RoadsOffer.baseMapHasRoads(at: try anchor(latitude, longitude)), "\(latitude), \(longitude)")
        }
        for (latitude, longitude) in [(24.4798, 118.0894), (35.6812, 139.7671), (51.5074, -0.1278), (0.0, -150.0)] {
            XCTAssertFalse(RoadsOffer.baseMapHasRoads(at: try anchor(latitude, longitude)), "\(latitude), \(longitude)")
        }
    }

    /// Every committed save without roads: a blank map's turn on round
    /// the towns it began with; a real-world map's (version 4's, in
    /// Taiwan) read the base map's round its stations.
    func testEverySaveWithoutRoadsTurnsThemOnOrSaysWhyNot() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.fixtures.path).filter { $0.hasSuffix(".json") }.sorted()
        var turnedOn = 0
        for name in names {
            let world = try fixture(name)
            guard world.roads == nil else { continue }
            let session = GameSession(world: world)
            XCTAssertEqual(session.roadsOffer, .available, name)
            session.turnOnRoads()
            let roads = try XCTUnwrap(session.world.roads, name)
            if world.geoAnchor != nil {
                XCTAssertEqual(roads.towns, [], name)
            } else {
                XCTAssertEqual(Array(roads.towns.prefix(world.startingTowns().count)), world.startingTowns().map(cell(of:)), name)
            }
            turnedOn += 1
        }
        XCTAssertGreaterThan(turnedOn, 70)
    }

    // MARK: - Refused

    func testTheTutorialAndTheLessonsCannotTurnThemOn() throws {
        let tutorial = GameSession(world: try savedBeforeRoads(.newGame()), language: .english)
        tutorial.startTutorial()
        XCTAssertNotNil(tutorial.tutorial)
        var before = tutorial.world
        XCTAssertNil(before.roads)
        XCTAssertNil(tutorial.roadsOffer)
        XCTAssertFalse(tutorial.allows(ConstructionTool.bus))
        tutorial.turnOnRoads()
        XCTAssertEqual(tutorial.world, before)
        XCTAssertEqual(tutorial.message?.kind, .failure)

        let lesson = GameSession(world: try savedBeforeRoads(GameWorld.newGame(lesson: Lesson.all[2])), language: .english)
        XCTAssertNotNil(lesson.lesson)
        before = lesson.world
        XCTAssertNil(lesson.roadsOffer)
        XCTAssertFalse(lesson.allows(ConstructionTool.bus))
        lesson.turnOnRoads()
        XCTAssertEqual(lesson.world, before)
        XCTAssertEqual(lesson.message?.text, "Roads can't be turned on in the tutorial or a lesson.")
    }

    /// A game with roads: GameCore refuses, nothing changes, and the
    /// refusal is logged.
    func testAGameWithRoadsIsRefused() throws {
        let world = GameWorld.newGame()
        let roads = try XCTUnwrap(world.roads)
        var other = world
        XCTAssertEqual(Result { () throws(GameError) in try other.turnOnRoads(towns: [PlanPoint(x: 0, y: 0)]) }.failure, .roadsEnabled)
        XCTAssertEqual(other, world)
        let session = GameSession(world: world, language: .english)
        XCTAssertNil(session.roadsOffer)
        session.turnOnRoads()
        XCTAssertEqual(session.world.roads, roads)
        XCTAssertEqual(session.message?.text, GameError.roadsEnabled.playerMessage(in: .english))
        XCTAssertEqual(session.commandLog.entries.last?.refused, true)
    }

    // MARK: - The command log

    func testTheEditIsWrittenAndReadBackAndReplays() throws {
        let edits: [PlayerCommand.Edit] = [.turnOnRoads(towns: [PlanPoint(x: 1_024, y: 2_048), PlanPoint(x: 0, y: 64)]), .turnOnRoads(towns: [])]
        for edit in edits {
            XCTAssertEqual(try JSONDecoder().decode(PlayerCommand.Edit.self, from: JSONEncoder().encode(edit)), edit)
            XCTAssertEqual(edit.name, "turnOnRoads")
        }
        let session = GameSession(world: try fixture("v12-land-towns.json"))
        session.turnOnRoads()
        session.advance(ticks: 10)
        let report = try JSONDecoder().decode(
            CommandLogReport.self, from: session.commandLogReport(version: "0.9", build: "90", data: [:]).encoded()
        )
        XCTAssertTrue(report.entries.contains { $0.action == .command(.edit(.turnOnRoads(towns: session.world.startingTowns()))) })
        let replay = try CommandLogReplay(report)
        XCTAssertNil(replay.stopped?.reason)
        XCTAssertEqual(replay.session.world, session.world)
    }

    // MARK: - Words

    func testTheToolSaysWhatTheButtonDoesInBothLanguages() {
        for offer in [RoadsOffer.available, .ownRoadsOnly] {
            XCTAssertNotEqual(offer.text(in: .english), offer.text(in: .traditionalChinese))
        }
        XCTAssertEqual(RoadsOffer.available.text(in: .traditionalChinese), "這個存檔還沒有道路。打開後，城鎮的路會慢慢長向車站，就能開公車。")
        XCTAssertTrue(HelpGuide.entries(matching: "道路 公車").contains { $0.id == "roadsAndBuses" })
        XCTAssertTrue(HelpGuide.entries(matching: "road bus").contains { $0.id == "roadsAndBuses" })
        // Decision 438: the city buses and the player's own roads.
        XCTAssertTrue(HelpGuide.entries(matching: "市區公車").contains { $0.id == "roadsAndBuses" })
        XCTAssertTrue(HelpGuide.entries(matching: "鋪路").contains { $0.id == "ownRoads" })
        XCTAssertTrue(HelpGuide.entries(matching: "lay road").contains { $0.id == "ownRoads" })
    }

    /// Overseas real-world maps with loaded city base-map archives (Japan /
    /// Fukuoka, Hong Kong, Rovaniemi) use their real streets for bus routing
    /// and road-end joins rather than falling back to cell-only / own-roads-only,
    /// including split prefecture packs whose single archive does not cover the
    /// whole Kyushu map's midpoint. Unmapped places outside all loaded archives
    /// (Tokyo, Xiamen, London) still stay `.ownRoadsOnly` with no `busRoads`.
    func testOverseasBaseMapsProvideBusRoadsAndAvailableOffer() throws {
        let resources = Self.fixtures.deletingLastPathComponent().appendingPathComponent("RailwayGameApp/Resources", isDirectory: true)
        let taiwan = try Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan.pmtiles"), options: .alwaysMapped)
        let fukuoka = try Data(contentsOf: resources.appendingPathComponent("MapPacks/fukuoka/basemap.pmtiles"), options: .alwaysMapped)
        let hongKong = try Data(contentsOf: resources.appendingPathComponent("MapPacks/hongkong/basemap.pmtiles"), options: .alwaysMapped)
        let rovaniemi = try Data(contentsOf: resources.appendingPathComponent("MapPacks/rovaniemi/basemap.pmtiles"), options: .alwaysMapped)

        let fukuokaOnly = try BaseMapTiles(data: taiwan, cities: [fukuoka])
        let allCities = try BaseMapTiles(data: taiwan, cities: [fukuoka, hongKong, rovaniemi])

        // Whole Kyushu extent anchored at midpoint (~32.51 N), south of fukuoka/basemap.pmtiles (32.93..36.62 N),
        // must still match because the world's geographic bounds intersect the Fukuoka archive.
        let kyushuExtent = MapPack.Extent(north: 34.03, south: 30.98, west: 129.34, east: 131.33)
        let kyushuAnchor = try XCTUnwrap(kyushuExtent.anchor)
        let kyushuBounds = try XCTUnwrap(kyushuExtent.bounds)
        let kyushuWorld = GameWorld.newGame(bounds: kyushuBounds, anchor: kyushuAnchor, land: [])
        XCTAssertTrue(RoadsOffer.baseMapHasRoads(for: kyushuWorld, in: fukuokaOnly))
        let kyushuSession = GameSession(world: kyushuWorld)
        kyushuSession.baseMap = fukuokaOnly
        let kyushuBusRoads = try XCTUnwrap(kyushuSession.busRoads, "Fukuoka must expose real OSM busRoads")
        let frame = try XCTUnwrap(RealWorldFrame(world: kyushuWorld))
        let hakata = frame.worldPosition(latitude: 33.5897, longitude: 130.4207)
        let hakataPlan = PlanPoint(x: Int64(hakata.x.rounded()), y: Int64(hakata.y.rounded()))
        XCTAssertNotNil(kyushuBusRoads.place(near: hakataPlan, within: BusRoadNetwork.stationReach), "Hakata snaps onto real Fukuoka streets")

        // A Fukuoka save without roads offers `.available` (not `.ownRoadsOnly`) once its base map is loaded.
        let fukuokaNoRoads = try savedBeforeRoads(GameWorld.newGame(
            anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.5902, longitudeDegrees: 130.4017)),
            land: [LandCell(row: 128, column: 128, use: .residential, residents: 100, jobs: 0)]
        ))
        let noRoadsSession = GameSession(world: fukuokaNoRoads)
        noRoadsSession.baseMap = fukuokaOnly
        XCTAssertEqual(noRoadsSession.roadsOffer, .available)

        // Hong Kong & Rovaniemi also get `.available` and real `busRoads`.
        for (name, lat, lon) in [("Hong Kong", 22.3159, 113.9365), ("Rovaniemi", 66.4980, 25.7053)] {
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: lat, longitudeDegrees: lon))
            let world = GameWorld.newGame(anchor: anchor, land: [])
            let session = GameSession(world: world)
            session.baseMap = allCities
            XCTAssertTrue(RoadsOffer.baseMapHasRoads(for: world, in: allCities), name)
            XCTAssertNotNil(session.busRoads, name)
        }

        // Unmapped cities outside Taiwan & loaded packs still have no base-map bus roads.
        for (name, lat, lon) in [("Tokyo", 35.6812, 139.7671), ("Xiamen", 24.4798, 118.0894), ("London", 51.5074, -0.1278)] {
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: lat, longitudeDegrees: lon))
            let world = GameWorld.newGame(
                anchor: anchor,
                land: [LandCell(row: 128, column: 128, use: .residential, residents: 100, jobs: 0)]
            )
            let session = GameSession(world: world)
            session.baseMap = allCities
            XCTAssertFalse(RoadsOffer.baseMapHasRoads(for: world, in: allCities), name)
            XCTAssertEqual(session.roadsOffer, .ownRoadsOnly, name)
            XCTAssertNil(session.busRoads, name)
        }
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
