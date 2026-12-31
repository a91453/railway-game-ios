import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 1283 (ANDROID-PHASE5A-BRIDGE): a paused line's earlier service
/// lives through a save and a reload beside it (the paused lines' file),
/// and the read-only questions for a followed train and for the world's
/// region answer what GameCore and GamePresentation answer.
final class Phase5ABridgeTests: XCTestCase {
    private static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The Taoyuan Airport MRT at 16:40, a line with a real timetable.
    private func fixture() throws -> Data {
        try Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json"))
    }

    private func load(_ data: Data, file: StaticString = #filePath, line: UInt = #line) throws -> UnsafeMutableRawPointer {
        var error = [CChar](repeating: 0, count: 512)
        let handle = data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), &error, Int64(error.count))
        }
        return try XCTUnwrap(handle, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), file: file, line: line)
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func pausedLines(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSuspendedExport(handle, nil, 0))
        XCTAssertGreaterThan(count, 0)
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSuspendedExport(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func read(_ file: Data, into handle: UnsafeMutableRawPointer) -> Int32 {
        file.withUnsafeBytes { bytes in
            worldSuspendedImport(handle, bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count))
        }
    }

    private func world(_ handle: UnsafeMutableRawPointer) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: save(handle)).world
    }

    private func edited(_ file: Data, _ change: (inout [String: Any]) -> Void) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
        change(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    // MARK: - Taiwan new games (decision 1446)

    func testTaiwanNewGameMatchesRealisticRulesInBothModes() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_414_751, longitude: 1_213_111_694))
        let bounds = try WorldBounds(width: 4_194_304, height: 4_194_304)
        // An explicit empty map, so newGame does not found random towns.
        let expected = GameWorld.newGame(anchor: anchor, bounds: bounds, land: [], rules: .realistic)
        for mode in [Int32(1), 0] {
            let handle = try XCTUnwrap(worldCreateTaiwanNew(mode))
            defer { worldFree(handle) }
            let actual = try world(handle)
            XCTAssertEqual(actual.geoAnchor, anchor)
            XCTAssertEqual(actual.bounds, bounds)
            XCTAssertEqual(actual.economy.balance.amount, 15_000_000_000)
            XCTAssertEqual(actual.economy.costs, expected.economy.costs)
            XCTAssertEqual(actual.clock.now.seconds, 7 * 3_600)
            XCTAssertEqual(actual.clock.speed, .x10)
            XCTAssertTrue(actual.ground.isMapped)
            XCTAssertTrue(actual.ground.isEmpty)
            XCTAssertTrue(actual.land.isEmpty)
            XCTAssertEqual(actual.landBlocks, expected.landBlocks)
            XCTAssertEqual(actual.terrain, expected.terrain)
            XCTAssertEqual(actual.roads, expected.roads)
            XCTAssertEqual(actual.mapExpansion, expected.mapExpansion)
            XCTAssertEqual(actual.wholeMapOpen, expected.wholeMapOpen)

            XCTAssertEqual(actual.accounts.mode, mode == 0 ? .free : expected.accounts.mode)
            XCTAssertEqual(actual.economy.unlimitedFunds, mode == 0 ? true : expected.economy.unlimitedFunds)
            XCTAssertEqual(actual.annualTaxes, expected.annualTaxes)
            XCTAssertEqual(actual.accounts.fareBaseline, expected.accounts.fareBaseline)
            XCTAssertEqual(actual.accounts.fareRules, expected.accounts.fareRules)
            XCTAssertEqual(actual.isTrafficControlEnabled, expected.isTrafficControlEnabled)
            XCTAssertEqual(actual.keepLeft, expected.keepLeft)
            XCTAssertEqual(actual.realCarLengths, expected.realCarLengths)
            XCTAssertEqual(actual.rollingStockEconomics, expected.rollingStockEconomics)
            XCTAssertEqual(actual.lineAccounts, expected.lineAccounts)
            XCTAssertEqual(actual.flexDispatch, expected.flexDispatch)
            XCTAssertEqual(actual.doorCrowding, expected.doorCrowding)
            XCTAssertEqual(actual.realisticOperation, expected.realisticOperation)
            XCTAssertEqual(actual.blockSections, expected.blockSections)
            XCTAssertEqual(actual.curveSpeedLimits, expected.curveSpeedLimits)
            XCTAssertEqual(actual.switchInterlocking, expected.switchInterlocking)

            XCTAssertEqual(actual.passengerRoutingMode, expected.passengerRoutingMode)
            XCTAssertEqual(actual.passengerPatience, expected.passengerPatience)
            XCTAssertEqual(actual.modeShift, expected.modeShift)
            XCTAssertEqual(actual.realTransfers, expected.realTransfers)
            XCTAssertEqual(actual.weeklyDemand, expected.weeklyDemand)
            XCTAssertEqual(actual.tidalDemand, expected.tidalDemand)
            XCTAssertEqual(actual.distanceDemand, expected.distanceDemand)
            XCTAssertEqual(actual.farDemand, expected.farDemand)
            XCTAssertEqual(actual.outsideConnections, expected.outsideConnections)
            XCTAssertEqual(actual.busSubsidies, expected.busSubsidies)
            XCTAssertEqual(actual.busSatisfactionFeedback, expected.busSatisfactionFeedback)
            XCTAssertEqual(actual.transitDisruptions, expected.transitDisruptions)
            XCTAssertEqual(actual.demandEvents?.seed, expected.demandEvents?.seed)
            XCTAssertEqual(actual.disruptions, expected.disruptions)
            XCTAssertEqual(actual.townGrowth, expected.townGrowth)
            XCTAssertEqual(actual.landDemand, expected.landDemand)
            XCTAssertEqual(actual.cityBuildings, expected.cityBuildings)
            XCTAssertEqual(actual.cityDemand, expected.cityDemand)
            XCTAssertEqual(actual.cityFootprints, expected.cityFootprints)
            XCTAssertEqual(actual.areaBuyOut, expected.areaBuyOut)
            XCTAssertEqual(actual.freight?.buildingMaterials, expected.freight?.buildingMaterials)
            XCTAssertEqual(actual.cityRequests?.seed, expected.cityRequests?.seed)

            // These lists and the requests they generate depend on map data.
            XCTAssertNil(actual.tourism)
            XCTAssertEqual(actual.demandEvents?.sites, [])
            XCTAssertEqual(actual.demandEvents?.venues, [])
            XCTAssertTrue(actual.airports.isEmpty)
        }
    }

    /// A new Taiwan game with Bannan line bought, run every 6 minutes.
    private func bannanGame(managementMode: Int32 = 0) throws -> (handle: UnsafeMutableRawPointer, line: Int32, spent: Int64) {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(managementMode))
        var spent: Int64 = 0, index: Int32 = -1
        XCTAssertEqual(worldBuyLine(handle, "trtc:BL", &spent, &index), rgStatusOk)
        XCTAssertGreaterThanOrEqual(index, 0)
        XCTAssertEqual(worldLineSetHeadway(handle, index, 6), rgStatusOk)
        return (handle, index, spent)
    }

    func testBannanPurchaseAndServiceInBothModes() throws {
        for mode in [Int32(1), 0] {
            let game = try bannanGame(managementMode: mode)
            defer { worldFree(game.handle) }
            let bought = try world(game.handle)
            let line = try XCTUnwrap(bought.lines.first)
            XCTAssertEqual(game.line, 0)
            XCTAssertEqual(line.code?.text, "BL")
            XCTAssertEqual(line.stops.count, 7)
            XCTAssertEqual(line.trains.count, 4)
            XCTAssertEqual(line.targetHeadways, TargetHeadways(peak: 6, offPeak: 6, low: 8))
            if mode == 1 {
                XCTAssertGreaterThan(game.spent, 0)
                XCTAssertEqual(game.spent, bought.accounts.assets.reduce(Int64(0)) { $0 + $1.cost.amount })
                XCTAssertFalse(bought.landDemand, "An empty managed map needs the catalog's station demand")
            } else {
                XCTAssertEqual(game.spent, 0)
                XCTAssertTrue(bought.landDemand)
            }
            XCTAssertEqual(bought.economy.balance.amount, 15_000_000_000 - game.spent)
            XCTAssertEqual(line.stops.compactMap { bought.stationDemand(of: $0)?.dailyTrips },
                           [6_500, 8_000, 13_500, 18_000, 14_500, 15_000, 10_000])

            XCTAssertEqual(worldAdvance(game.handle, 240), 1)
            XCTAssertEqual(worldSeconds(game.handle), 7 * 3_600 + 240)
            XCTAssertEqual(worldAdvance(game.handle, 360), 1)
            let running = try world(game.handle)
            XCTAssertEqual(running.clock.now.seconds, 7 * 3_600 + 600)
            XCTAssertTrue(running.trains.contains { $0.position != bought.train(id: $0.id)?.position })
            XCTAssertTrue(line.stops.contains { running.passengerLedger(of: $0).released > 0 })
        }
    }

    func testBannanPurchaseLeavesOnDemandLandInCharge() throws {
        let fresh = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(fresh) }
        var source = try world(fresh)
        source.setLandOnDemand()
        let handle = try load(JSONEncoder().encode(SavedGame(world: source)))
        defer { worldFree(handle) }
        XCTAssertEqual(worldBuyLine(handle, "trtc:BL", nil, nil), rgStatusOk)
        let bought = try world(handle)
        XCTAssertTrue(bought.landDemand)
        XCTAssertNotNil(bought.landBlocks)
        XCTAssertTrue(bought.stations.allSatisfy { bought.stationDemand(of: $0.id) == nil })
    }

    // MARK: - Paused lines through a save

    func testATimetableLineResumesItsHoursAfterAReload() throws {
        var source = try JSONDecoder().decode(SavedGame.self, from: fixture()).world
        let id = source.lines[0].id
        XCTAssertTrue(source.lines[0].hasRuns)
        let window = ServiceWindow.hours(open: 300, close: 1500)
        let hours = LineRunHours(first: 6 * 3600, last: 22 * 3600)
        try source.setLineServiceWindow(id, to: window)
        try source.setLineRunHours(id, to: hours)
        let handle = try load(JSONEncoder().encode(SavedGame(world: source)))

        XCTAssertEqual(worldLineSetOperating(handle, 0, 0), rgStatusOk)
        XCTAssertEqual(worldSuspendedCount(handle), 1)
        XCTAssertEqual(worldLineSuspended(handle, 0), 1)
        let paused = save(handle)
        let file = pausedLines(handle)
        worldFree(handle)
        let pausedLine = try JSONDecoder().decode(SavedGame.self, from: paused).world.lines[0]
        XCTAssertNotEqual(pausedLine.window, window, "the save itself holds the paused service")

        // Without the file (as before decision 1283) the hours are lost.
        let bare = try load(paused)
        defer { worldFree(bare) }
        XCTAssertEqual(worldSuspendedCount(bare), 0)
        XCTAssertEqual(worldLineSetOperating(bare, 0, 1), rgStatusOk)
        XCTAssertEqual(try world(bare).lines[0].window, .allDay)
        XCTAssertNil(try world(bare).lines[0].runHours)

        // With it, the line resumes as it ran.
        let reloaded = try load(paused)
        defer { worldFree(reloaded) }
        XCTAssertEqual(read(file, into: reloaded), 1)
        XCTAssertEqual(worldLineSuspended(reloaded, 0), 1)
        XCTAssertEqual(worldLineSetOperating(reloaded, 0, 1), rgStatusOk)
        let resumed = try world(reloaded).lines[0]
        XCTAssertEqual(resumed.window, window)
        XCTAssertEqual(resumed.runHours, hours)
        XCTAssertEqual(worldSuspendedCount(reloaded), 0, "nothing is kept once it runs again")
        XCTAssertEqual(worldLineSuspended(reloaded, 0), 0)
    }

    func testAHeadwayLineResumesItsHeadwaysAfterAReload() throws {
        let game = try bannanGame()
        let before = try world(game.handle).lines[Int(game.line)]
        XCTAssertEqual(before.targetHeadways, TargetHeadways(peak: 6, offPeak: 6, low: 8))

        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 0), rgStatusOk)
        XCTAssertEqual(try world(game.handle).lines[Int(game.line)].targetHeadways, .none)
        let paused = save(game.handle)
        let file = pausedLines(game.handle)
        worldFree(game.handle)

        let bare = try load(paused)
        defer { worldFree(bare) }
        XCTAssertEqual(worldLineSetOperating(bare, game.line, 1), rgStatusOk)
        XCTAssertEqual(try world(bare).lines[Int(game.line)].targetHeadways, .none, "before decision 1283 the headways were lost")

        let reloaded = try load(paused)
        defer { worldFree(reloaded) }
        XCTAssertEqual(read(file, into: reloaded), 1)
        XCTAssertEqual(worldLineSetOperating(reloaded, game.line, 1), rgStatusOk)
        let after = try world(reloaded).lines[Int(game.line)]
        XCTAssertEqual(after.targetHeadways, before.targetHeadways)
        XCTAssertEqual(after.trainsInService, before.trainsInService)
        XCTAssertEqual(after.window, before.window)
        XCTAssertEqual(worldSuspendedCount(reloaded), 0)

        // Decision 1296: a save with no paused line emits no sidecar (returns 0).
        XCTAssertEqual(worldSuspendedExport(reloaded, nil, 0), 0)
        // Legacy sidecars with an empty `lines` array still import cleanly as 0.
        let emptyLegacy = try edited(file) { $0["lines"] = [] }
        let reloadedForEmpty = try load(paused)
        defer { worldFree(reloadedForEmpty) }
        XCTAssertEqual(read(emptyLegacy, into: reloadedForEmpty), 0)
        XCTAssertEqual(worldSuspendedCount(reloadedForEmpty), 0)
    }

    func testAFileFromAnotherSaveOrOutOfShapeChangesNothing() throws {
        let handle = try load(fixture())
        XCTAssertEqual(worldLineSetOperating(handle, 0, 0), rgStatusOk)
        let paused = save(handle)
        let file = pausedLines(handle)
        XCTAssertEqual(read(file, into: handle), rgSuspendedOtherSave, "the handle was read from the fixture, not from the paused save")
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        XCTAssertEqual(worldAdvance(handle, 1), 1)
        let later = try load(save(handle))
        defer { worldFree(later) }
        worldFree(handle)
        XCTAssertEqual(read(file, into: later), rgSuspendedOtherSave)
        XCTAssertEqual(worldSuspendedCount(later), 0)

        let made = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(made) }
        XCTAssertEqual(read(file, into: made), rgSuspendedOtherSave, "a world made here was read from no save")

        let reloaded = try load(paused)
        defer { worldFree(reloaded) }
        XCTAssertEqual(read(Data("not json".utf8), into: reloaded), rgSuspendedUnreadable)
        XCTAssertEqual(worldSuspendedImport(reloaded, nil, 0), rgSuspendedUnreadable)
        XCTAssertEqual(worldSuspendedImport(nil, nil, 0), rgSuspendedUnreadable)
        XCTAssertEqual(read(try edited(file) { $0["format"] = 2 }, into: reloaded), rgSuspendedUnreadable)
        XCTAssertEqual(read(file, into: reloaded), 1)

        // All or nothing: a value GameCore refuses keeps what was read before.
        func entry(_ change: (inout [String: Any]) -> Void) throws -> Data {
            try edited(file) { object in
                var lines = object["lines"] as? [[String: Any]] ?? []
                change(&lines[0])
                object["lines"] = lines
            }
        }
        XCTAssertEqual(read(try entry { $0["window"] = ["open": 5000, "close": 5001] }, into: reloaded), rgSuspendedUnreadable)
        XCTAssertEqual(read(try entry { $0["runHours"] = ["first": 50_000, "last": 100] }, into: reloaded), rgSuspendedUnreadable)
        XCTAssertEqual(read(try entry { $0["targetHeadways"] = ["peak": 1] }, into: reloaded), rgSuspendedUnreadable)
        XCTAssertEqual(read(try edited(file) { object in
            let lines = object["lines"] as? [[String: Any]] ?? []
            object["lines"] = lines + lines
        }, into: reloaded), rgSuspendedUnreadable, "a line twice")
        XCTAssertEqual(worldSuspendedCount(reloaded), 1)
        XCTAssertEqual(worldLineSuspended(reloaded, 0), 1)

        // A line the world does not have is skipped.
        XCTAssertEqual(read(try entry { $0["line"] = 999 }, into: reloaded), 0)
        XCTAssertEqual(worldSuspendedCount(reloaded), 0)
    }

    func testPausingTwiceOrSettingAHeadwayLeavesNothingBehind() throws {
        let game = try bannanGame()
        defer { worldFree(game.handle) }
        let before = try world(game.handle).lines[Int(game.line)]

        // A second pause keeps the service from before the first.
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 0), rgStatusOk)
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 0), rgStatusOk)
        XCTAssertEqual(worldSuspendedCount(game.handle), 1)
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 1), rgStatusOk)
        XCTAssertEqual(try world(game.handle).lines[Int(game.line)].targetHeadways, before.targetHeadways)
        XCTAssertEqual(worldSuspendedCount(game.handle), 0)

        // A headway set while paused runs the line again: the old service is
        // forgotten, and the next pause resumes to the new one.
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 0), rgStatusOk)
        XCTAssertEqual(worldLineSuspended(game.handle, game.line), 1)
        XCTAssertEqual(worldLineSetHeadway(game.handle, game.line, 10), rgStatusOk)
        XCTAssertEqual(worldLineSuspended(game.handle, game.line), 0)
        XCTAssertEqual(worldSuspendedCount(game.handle), 0)
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 0), rgStatusOk)
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 1), rgStatusOk)
        XCTAssertEqual(try world(game.handle).lines[Int(game.line)].targetHeadways, TargetHeadways(peak: 10, offPeak: 10, low: 12))
        XCTAssertEqual(worldSuspendedCount(game.handle), 0)
        XCTAssertEqual(worldSuspendedExport(game.handle, nil, 0), 0, "no sidecar is emitted when no lines are paused")

        XCTAssertEqual(worldSuspendedCount(nil), 0)
        XCTAssertEqual(worldLineSuspended(game.handle, 99), 0)
        XCTAssertEqual(worldSuspendedExport(nil, nil, 0), 0)
    }

    /// Decision 1296 (SUSPENDED-SIDECAR-ALWAYS-WRITTEN): `rg_world_suspended_export`
    /// returns 0 whenever no lines are paused, so callers do not write an empty
    /// `lines:[]` sidecar on every save.
    func testExportReturnsZeroWhenNoLinesAreSuspended() throws {
        let loaded = try load(fixture())
        defer { worldFree(loaded) }
        XCTAssertEqual(worldSuspendedExport(loaded, nil, 0), 0)
        var scratch = [UInt8](repeating: 0xAA, count: 64)
        XCTAssertEqual(worldSuspendedExport(loaded, &scratch, Int64(scratch.count)), 0)
        XCTAssertTrue(scratch.allSatisfy { $0 == 0xAA }, "nothing written when export returns 0")

        let fresh = try XCTUnwrap(worldCreateTaiwanNew(0))
        defer { worldFree(fresh) }
        XCTAssertEqual(worldSuspendedExport(fresh, nil, 0), 0)

        // Pausing emits a sidecar; resuming returns to 0.
        XCTAssertEqual(worldLineSetOperating(loaded, 0, 0), rgStatusOk)
        XCTAssertGreaterThan(worldSuspendedExport(loaded, nil, 0), 0)
        XCTAssertEqual(worldLineSetOperating(loaded, 0, 1), rgStatusOk)
        XCTAssertEqual(worldSuspendedExport(loaded, nil, 0), 0)
    }

    /// Decision 1296 (SUSPENDED-IMPORT-FINGERPRINT-NEVER-CLEARED): once a loaded
    /// world is mutated (via speed change, tick advance, dispatch change, or buying
    /// a line), its loaded-save fingerprint is cleared so a stale sidecar from the
    /// original load is rejected with `rgSuspendedOtherSave`.
    func testImportRejectedAfterWorldMutation() throws {
        let source = try load(fixture())
        XCTAssertEqual(worldLineSetOperating(source, 0, 0), rgStatusOk)
        let paused = save(source)
        let sidecar = pausedLines(source)
        worldFree(source)

        // 1. Speed change invalidates the loaded fingerprint.
        let afterSpeed = try load(paused)
        defer { worldFree(afterSpeed) }
        XCTAssertEqual(worldSetSpeed(afterSpeed, 10), 1)
        XCTAssertEqual(read(sidecar, into: afterSpeed), rgSuspendedOtherSave)
        XCTAssertEqual(worldSuspendedCount(afterSpeed), 0)

        // 2. Advancing the simulation invalidates the loaded fingerprint.
        let afterAdvance = try load(paused)
        defer { worldFree(afterAdvance) }
        XCTAssertEqual(worldAdvance(afterAdvance, 1), 1)
        XCTAssertEqual(read(sidecar, into: afterAdvance), rgSuspendedOtherSave)
        XCTAssertEqual(worldSuspendedCount(afterAdvance), 0)

        // 3. Resuming after an initial import invalidates the fingerprint, so
        //    re-importing the old sidecar cannot resurrect the cleared snapshot.
        let afterResume = try load(paused)
        defer { worldFree(afterResume) }
        XCTAssertEqual(read(sidecar, into: afterResume), 1)
        XCTAssertEqual(worldLineSetOperating(afterResume, 0, 1), rgStatusOk)
        XCTAssertEqual(worldSuspendedCount(afterResume), 0)
        XCTAssertEqual(read(sidecar, into: afterResume), rgSuspendedOtherSave)
        XCTAssertEqual(worldSuspendedCount(afterResume), 0)

        // 4. Buying a catalog line (invalidateGeometryAndTelemetryCaches) also
        //    invalidates the loaded fingerprint.
        let game = try bannanGame()
        XCTAssertEqual(worldLineSetOperating(game.handle, game.line, 0), rgStatusOk)
        let bannanPaused = save(game.handle)
        let bannanSidecar = pausedLines(game.handle)
        worldFree(game.handle)

        let afterBuy = try load(bannanPaused)
        defer { worldFree(afterBuy) }
        var spent: Int64 = 0, builtIndex: Int32 = -1
        XCTAssertEqual(worldBuyLine(afterBuy, "ntalrt:K", &spent, &builtIndex), rgStatusOk)
        XCTAssertEqual(read(bannanSidecar, into: afterBuy), rgSuspendedOtherSave)
        XCTAssertEqual(worldSuspendedCount(afterBuy), 0)
    }

    // MARK: - Following a train

    func testAFollowedTrainIsWhereTheMapAndTheFollowBarSayItIs() throws {
        let data = try fixture()
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let handle = try load(data)
        defer { worldFree(handle) }
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        world.setSpeed(.x10)
        for _ in 0..<180 {
            XCTAssertEqual(worldAdvance(handle, 1), 1)
            try world.advance(ticks: 1)
        }

        let count = Int(worldTrains3D(handle, nil, 0))
        var scene = [Float](repeating: 0, count: count * train3DStride)
        XCTAssertEqual(Int(worldTrains3D(handle, &scene, Int32(count))), count)
        var flat = [Double](repeating: 0, count: count * trainStride)
        XCTAssertEqual(Int(worldTrains(handle, &flat, Int32(count))), count)
        var moving = 0, checkedNext = 0
        for index in 0..<count {
            let id = Int64(scene[index * train3DStride])
            var follow = [Double](repeating: -9, count: trainFollowStride)
            XCTAssertEqual(Int(worldTrainFollow(handle, id, &follow, Int32(trainFollowStride))), trainFollowStride)
            let train = try XCTUnwrap(world.train(id: TrainID(rawValue: Int(id))))
            XCTAssertEqual(follow[0], Double(id))
            for axis in 1...4 {
                XCTAssertEqual(Float(follow[axis]), scene[index * train3DStride + axis], accuracy: 1e-3, "axis \(axis) of train \(id)")
            }
            XCTAssertEqual(follow[5], flat[index * trainStride + 3], accuracy: 1e-9)
            XCTAssertEqual(follow[6], world.trainSpeedKMH(of: train.id), accuracy: 1e-9)
            XCTAssertEqual(follow[7], trainState(train))
            XCTAssertEqual(follow[8], world.assignedLine(of: train.id).flatMap { line in world.lines.firstIndex { $0.id == line } }.map(Double.init) ?? -1)
            XCTAssertEqual(follow[13], Double(train.cars))
            if follow[6] > 1 { moving += 1 }

            if case .waitingAtStop(let stop, _)? = train.execution {
                XCTAssertEqual(follow[15], 1)
                XCTAssertEqual(follow[9], world.stations.firstIndex { $0.id == train.timetable[stop].station }.map(Double.init))
            } else {
                XCTAssertEqual(follow[15], 0)
            }
            if case .travellingToStop? = train.execution, let card = world.trainCard(of: train.id, in: .english),
               let next = card.nextStop {
                XCTAssertEqual(world.stations[Int(follow[10])].name, next, "train \(id)")
                XCTAssertEqual((Int64(follow[11]) - world.clock.now.seconds) / 60, card.nextStopMinutes)
                checkedNext += 1
            }
        }
        XCTAssertGreaterThan(moving, 0, "some trains run")
        XCTAssertGreaterThan(checkedNext, 0, "some trains run to a next stop")

        var follow = [Double](repeating: 0, count: trainFollowStride)
        XCTAssertEqual(worldTrainFollow(handle, 999_999, &follow, Int32(trainFollowStride)), 0)
        XCTAssertEqual(worldTrainFollow(handle, Int64(scene[0]), nil, 16), 0)
        XCTAssertEqual(worldTrainFollow(handle, Int64(scene[0]), &follow, 4), 4, "a shorter buffer takes the first fields")
        XCTAssertEqual(worldTrainFollow(nil, 1, &follow, 16), 0)
    }

    // MARK: - The turnouts a followed train crosses (decision 1980)

    /// West to east, one track of four edges: a and b meet at a plain joint,
    /// so do c and d; between b and c a siding leaves the track, a turnout.
    /// The first train stands at the west end and runs to the east end; the
    /// second stands on the siding.
    private func turnoutWorld() throws -> (world: GameWorld, edges: [TrackEdgeID], runner: TrainID, other: TrainID) {
        let one = Money(1)
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384, height: 8_192),
            economy: GameEconomy(balance: Money(1_000_000), costs: ConstructionCosts(track: one, station: one, train: one, car: one)),
            clock: GameClock(speed: .x10)
        )
        var nodes: [TrackNodeID] = []
        for x in [1_024, 3_072, 5_120, 7_168, 9_216] as [Int64] {
            nodes.append(try world.buildTrackNode(at: WorldCoordinate(x: x, y: 4_096)))
        }
        var edges: [TrackEdgeID] = []
        for (from, to) in zip(nodes, nodes.dropFirst()) {
            edges.append(try world.buildTrackEdge(from: from, to: to))
        }
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 7_168, y: 4_864))
        let siding = try world.buildTrackEdge(
            from: nodes[2], to: end, curve: .cubic(PlanPoint(x: 6_144, y: 4_096), PlanPoint(x: 6_144, y: 4_864))
        )
        XCTAssertEqual(nodes.map { world.network.node($0)?.ends.count }, [1, 2, 3, 2, 1])

        let runner = try world.purchaseTrain(named: "Runner").id
        try world.placeTrain(runner, at: .onEdge(TrackTraversal(edge: edges[0], direction: .forward), offset: 1_600))
        try world.setTrainMovementRate(runner, to: 12_000)
        try world.setTrainContinuation(runner, along: edges.dropFirst().map { TrackTraversal(edge: $0, direction: .forward) })
        let other = try world.purchaseTrain(named: "Other").id
        try world.placeTrain(other, at: .onEdge(TrackTraversal(edge: siding, direction: .forward), offset: 1_600))
        return (world, edges, runner, other)
    }

    /// The turnouts `train` has crossed, read as the followed train.
    private func turnouts(_ handle: UnsafeMutableRawPointer, _ train: TrainID, file: StaticString = #filePath, line: UInt = #line) -> Int {
        var fields = [Double](repeating: -9, count: trainFollowCountedStride)
        let written = worldTrainFollow(handle, Int64(train.rawValue), &fields, Int32(trainFollowCountedStride))
        XCTAssertEqual(Int(written), trainFollowCountedStride, file: file, line: line)
        return Int(fields[16])
    }

    /// Advances both until the train's head is on `edge`, looking at it as
    /// the followed train each tick unless `looks` is off; gives the counts
    /// seen.
    @discardableResult
    private func run(
        _ handle: UnsafeMutableRawPointer, _ world: inout GameWorld, _ train: TrainID, to edge: TrackEdgeID, looks: Bool = true
    ) throws -> [Int] {
        var seen: [Int] = []
        for _ in 0..<2_000 {
            if case .onEdge(let traversal, _)? = world.train(id: train)?.position, traversal.edge == edge { return seen }
            XCTAssertEqual(worldAdvance(handle, 1), 1)
            try world.advance(ticks: 1)
            if looks { seen.append(turnouts(handle, train)) }
        }
        XCTFail("the train never reached edge \(edge)")
        return seen
    }

    func testAFollowedTrainCountsATurnoutAndNoPlainJoint() throws {
        var (world, edges, runner, _) = try turnoutWorld()
        let handle = try load(JSONEncoder().encode(SavedGame(world: world)))
        defer { worldFree(handle) }
        let before = save(handle)

        XCTAssertEqual(turnouts(handle, runner), 0, "the first look only takes where it is")
        XCTAssertEqual(turnouts(handle, runner), 0, "looking again counts nothing")
        XCTAssertEqual(save(handle), before, "the count is no part of the save")

        XCTAssertEqual(Set(try run(handle, &world, runner, to: edges[1])), [0], "a joint of two edges")
        try run(handle, &world, runner, to: edges[2])
        XCTAssertEqual(turnouts(handle, runner), 1, "the turnout, once")
        XCTAssertEqual(turnouts(handle, runner), 1)
        XCTAssertEqual(Set(try run(handle, &world, runner, to: edges[3])), [1], "a joint of two edges after it")

        // Another reader's shorter call has the same first fields and no count.
        var counted = [Double](repeating: -9, count: trainFollowCountedStride), short = counted
        XCTAssertEqual(worldTrainFollow(handle, Int64(runner.rawValue), &counted, Int32(trainFollowCountedStride)), 17)
        XCTAssertEqual(worldTrainFollow(handle, Int64(runner.rawValue), &short, Int32(trainFollowStride)), 16)
        XCTAssertEqual(Array(counted.prefix(16)), Array(short.prefix(16)))
        XCTAssertEqual(short[16], -9)
    }

    func testAnotherTrainStartsTheCountAgain() throws {
        var (world, edges, runner, other) = try turnoutWorld()
        let handle = try load(JSONEncoder().encode(SavedGame(world: world)))
        defer { worldFree(handle) }
        XCTAssertEqual(turnouts(handle, runner), 0)
        try run(handle, &world, runner, to: edges[2])
        XCTAssertEqual(turnouts(handle, runner), 1)

        XCTAssertEqual(turnouts(handle, other), 0, "on an edge at the turnout, but it crossed nothing")
        XCTAssertEqual(turnouts(handle, other), 0)
        XCTAssertEqual(turnouts(handle, runner), 0, "back to the first, from 0")
    }

    func testReadingOtherTrainsLeavesTheFollowedTrainsCountAlone() throws {
        var (world, edges, runner, other) = try turnoutWorld()
        let handle = try load(JSONEncoder().encode(SavedGame(world: world)))
        defer { worldFree(handle) }
        XCTAssertEqual(turnouts(handle, runner), 0)
        // As the app asks each train's line and lateness between two looks.
        func readEveryTrain() {
            var fields = [Double](repeating: 0, count: trainFollowStride)
            for id in [runner, other] {
                XCTAssertEqual(worldTrainFollow(handle, Int64(id.rawValue), &fields, Int32(trainFollowStride)), 16)
            }
            XCTAssertEqual(worldTrainFollow(handle, 999_999, &fields, Int32(trainFollowStride)), 0)
        }
        readEveryTrain()
        try run(handle, &world, runner, to: edges[1])
        try run(handle, &world, runner, to: edges[2], looks: false)
        readEveryTrain()
        XCTAssertEqual(turnouts(handle, runner), 1)
    }

    func testStoppingToFollowEndsTheCount() throws {
        var (world, edges, runner, _) = try turnoutWorld()
        let handle = try load(JSONEncoder().encode(SavedGame(world: world)))
        defer { worldFree(handle) }
        XCTAssertEqual(turnouts(handle, runner), 0)
        try run(handle, &world, runner, to: edges[1])
        var fields = [Double](repeating: 0, count: trainFollowCountedStride)
        XCTAssertEqual(worldTrainFollow(handle, -1, &fields, Int32(trainFollowCountedStride)), 0)
        // It crosses the turnout with no one following it.
        try run(handle, &world, runner, to: edges[2], looks: false)
        XCTAssertEqual(turnouts(handle, runner), 0, "followed anew from where it is now")
        XCTAssertEqual(Set(try run(handle, &world, runner, to: edges[3])), [0])
    }

    /// The count grows on the very ticks iOS's detector hears a turnout, on
    /// a real line: one train is followed until it has crossed one at speed
    /// (or for a quarter of an hour), then the next.
    func testTheCountGrowsWhereTheIOSDetectorHearsATurnout() throws {
        let data = try fixture()
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let handle = try load(data)
        defer { worldFree(handle) }
        XCTAssertEqual(worldSetSpeed(handle, 60), 1)
        world.setSpeed(.x60)
        var detector = RailEventDetector()
        var time = 0.0, heard = 0
        for train in world.trains.filter({ $0.position != nil }).map(\.id) where heard < 3 {
            var last = 0
            for _ in 0..<150 {
                XCTAssertEqual(worldAdvance(handle, 1), 1)
                try world.advance(ticks: 1)
                // Ten seconds a tick, so no cue is held back by its cooldown.
                time += 10
                guard world.train(id: train)?.position != nil else { break }
                let cues = detector.step(
                    world: world, followedTrainID: train, isMap3DOpen: true, inCab: false, at: time, compressorRoll: { 1 }
                )
                let hears = cues.contains { if case .turnoutCross = $0 { true } else { false } }
                let now = turnouts(handle, train)
                if world.trainSpeedKMH(of: train) >= RailEventDetector.turnoutMinSpeedKMH {
                    XCTAssertEqual(now - last, hears ? 1 : 0, "train \(train)")
                } else {
                    XCTAssertFalse(hears)
                    XCTAssertTrue((0...1).contains(now - last))
                }
                last = now
                if hears {
                    heard += 1
                    break
                }
            }
        }
        XCTAssertEqual(heard, 3, "three trains cross a turnout at speed")
    }

    // MARK: - The world's region

    private func region(_ handle: UnsafeMutableRawPointer?) -> (fields: [Int64], id: String) {
        var fields = [Int64](repeating: -1, count: regionInfoStride)
        var id = [CChar](repeating: 0, count: 64)
        _ = worldRegion(handle, &fields, Int32(regionInfoStride), &id, Int32(id.count))
        return (fields, String(decoding: id.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    private func world(anchor: GeoAnchor?, bounds: WorldBounds) throws -> Data {
        var world = GameWorld(bounds: bounds, economy: GameEconomy(balance: Money(0), costs: ConstructionCosts(track: Money(1), station: Money(1), train: Money(1), car: Money(1))))
        world.setGeoAnchor(anchor)
        return try JSONEncoder().encode(SavedGame(world: world))
    }

    func testTaiwanAndABlankMap() throws {
        let data = try fixture()
        let source = try JSONDecoder().decode(SavedGame.self, from: data).world
        let handle = try load(data)
        defer { worldFree(handle) }
        let taiwan = region(handle)
        XCTAssertEqual(taiwan.id, RegionID.taiwan.rawValue)
        XCTAssertEqual(taiwan.fields, [1, 0, 1, source.bounds.width, source.bounds.height,
                                       source.geoAnchor?.latitude ?? 0, source.geoAnchor?.longitude ?? 0, 0, 0])
        var out = [Double](repeating: 0, count: regionPortalStride)
        XCTAssertEqual(worldRegionPortal(handle, 0, &out, Int32(regionPortalStride), nil, 0, nil, 0), 0, "Taiwan has no portal")

        let made = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(made) }
        XCTAssertEqual(region(made).id, RegionID.taiwan.rawValue)

        let blank = try load(world(anchor: nil, bounds: WorldBounds(width: 64_000, height: 64_000)))
        defer { worldFree(blank) }
        XCTAssertEqual(region(blank).id, "")
        XCTAssertEqual(region(blank).fields, [0, 0, 0, 64_000, 64_000, 0, 0, 0, 0])
        XCTAssertEqual(worldRegion(nil, nil, 0, nil, 0), 0)
    }

    /// Every map outside Taiwan, as each of its layouts lies (decisions
    /// 969 and 991), is the region GamePresentation says it is.
    func testEveryOverseasMapIsItsRegion() throws {
        for map in OverseasMap.allCases where OverseasMaps.open.contains(map) {
            let manifest = try Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(map.packFolder)/pack.json"))
            let layout = try XCTUnwrap(MapPack.Layout(manifest: manifest), "\(map)")
            for each in [layout] + layout.older {
                let handle = try load(world(anchor: each.anchor, bounds: each.bounds))
                defer { worldFree(handle) }
                let answer = region(handle)
                XCTAssertEqual(answer.id, map.regionID.rawValue, "\(map)")
                XCTAssertEqual(answer.fields[0], 1)
                XCTAssertEqual(answer.fields[1], map.regionID.isJapanRegion ? 1 : 0)
                XCTAssertEqual(answer.fields[2], map.regionID.isOpenForGameplay ? 1 : 0)
                XCTAssertEqual(answer.fields[7], Int64(BorderPortalCatalog.portals(touching: map.regionID).count))
                XCTAssertEqual(answer.fields[8], Int64(BorderPortalCatalog.neighbours(of: map.regionID).count))
            }
        }
    }

    func testKansaiPortalsLieWhereTheirMapPutsThem() throws {
        let manifest = try Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/kansai/pack.json"))
        let layout = try XCTUnwrap(MapPack.Layout(manifest: manifest))
        let data = try world(anchor: layout.anchor, bounds: layout.bounds)
        let source = try JSONDecoder().decode(SavedGame.self, from: data).world
        let handle = try load(data)
        defer { worldFree(handle) }
        let frame = try XCTUnwrap(RealWorldFrame(world: source))
        var originX = 0.0, originY = 0.0
        XCTAssertEqual(worldSceneOrigin(handle, &originX, &originY), 1)

        let portals = BorderPortalCatalog.portals(touching: .jpKansai)
        XCTAssertFalse(portals.isEmpty)
        for (index, portal) in portals.enumerated() {
            var out = [Double](repeating: -9, count: regionPortalStride)
            var id = [CChar](repeating: 0, count: 128), to = [CChar](repeating: 0, count: 64)
            XCTAssertEqual(Int(worldRegionPortal(handle, Int32(index), &out, Int32(regionPortalStride), &id, 128, &to, 64)), regionPortalStride)
            XCTAssertEqual(String(decoding: id.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), portal.id)
            XCTAssertEqual(String(decoding: to.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self),
                           portal.region(across: .jpKansai)?.rawValue)
            let latitude = Double(portal.position.latitude) / 10_000_000, longitude = Double(portal.position.longitude) / 10_000_000
            XCTAssertEqual(out[0], latitude)
            XCTAssertEqual(out[1], longitude)
            let place = frame.worldPosition(latitude: latitude, longitude: longitude)
            let upm = Double(WorldCoordinate.unitsPerMetre)
            XCTAssertEqual(out[2], (place.x - originX) / upm, accuracy: 0.05)
            XCTAssertEqual(out[3], (place.y - originY) / upm, accuracy: 0.05)
            XCTAssertEqual(out[4], Double(try XCTUnwrap(portal.heading(leaving: .jpKansai))))
            XCTAssertEqual(out[5], Double(portal.handoverSpeedLimitKmh))
            XCTAssertEqual(out[6], portal.tunnelSectionID == nil ? 0 : 1)
            let inside = (0...Double(source.bounds.width)).contains(place.x) && (0...Double(source.bounds.height)).contains(place.y)
            XCTAssertEqual(out[7], inside ? 1 : 0, portal.id)
        }
        var out = [Double](repeating: 0, count: regionPortalStride)
        XCTAssertEqual(worldRegionPortal(handle, Int32(portals.count), &out, Int32(regionPortalStride), nil, 0, nil, 0), 0)
        XCTAssertEqual(worldRegionPortal(handle, -1, &out, Int32(regionPortalStride), nil, 0, nil, 0), 0)
    }
}
