import Foundation
@testable import GameCore
import XCTest

/// Building materials (ARCHITECTURE decision 156): a freight yard can send
/// them instead of goods; let off at a yard they stay at its station, and
/// every station gets some by road each midnight, an outside connection
/// its imports besides.
///
/// Expected values are worked out by hand from the rules and written out,
/// never taken from a previous run.
final class BuildingMaterialsTests: XCTestCase {
    private let track = TestLine(tiles: 7)
    private let alpha = StationID(rawValue: 1)
    private let gamma = StationID(rawValue: 2)
    private let main = LineID(rawValue: 1)
    private let blue = TrainID(rawValue: 1)
    private let crawl = TrainPerformance(acceleration: 125, braking: 100, topSpeed: 1)

    /// `FreightTests`' world: Alpha and Gamma 64 m apart, 40,000 industrial
    /// jobs by Alpha, a managed company, a yard at each, the freight line
    /// Goods and one one-car train on it; building materials on, and
    /// Alpha's yard sending them.
    private func world(trains: Int = 1, materials: Bool = true) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts)
        )
        try track.build(in: &world)
        try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        try track.buildStation(named: "Gamma", beside: 5, at: 0, in: &world)
        try world.setLand([LandCell(row: 0, column: 0, use: .industrial, residents: 0, jobs: 40_000)])
        world.setEconomyMode(.management)
        if materials { world.enableBuildingMaterials() } else { world.enableFreight() }
        try world.buildFreightFacility(at: alpha)
        try world.buildFreightFacility(at: gamma)
        if materials { try world.setFreightProduct(at: alpha, to: .materials) }
        try world.createLine(named: "Goods", stops: [alpha, gamma])
        try world.setLinePerformance(main, to: crawl)
        try world.setLineServiceWindow(main, to: .allDay)
        try world.setLineFreight(main, to: true)
        try world.setLineTrainsInService(main, to: TrainsInService(peak: trains, offPeak: trains, low: trains))
        for index in 0..<trains {
            let train = try world.purchaseTrain(named: "T\(index)")
            try world.placeTrain(train.id, at: track.at(1, facingEast: true))
            try world.setTrainMovementRate(train.id, to: 1_024)
            try world.assignTrain(train.id, to: main)
        }
        world.setSpeed(.normal)
        return world
    }

    func testCommandsAreCheckedInOrder() throws {
        var world = try world(materials: false)
        XCTAssertThrowsGameError(try world.setFreightProduct(at: StationID(rawValue: 9), to: .goods), .noFreightFacility(StationID(rawValue: 9)))
        XCTAssertThrowsGameError(try world.setFreightProduct(at: alpha, to: .materials), .buildingMaterialsNotEnabled)
        try world.setFreightProduct(at: alpha, to: .goods)
        XCTAssertEqual(world.materialsSuppliedPerDay(at: alpha), 0)
        world.enableBuildingMaterials()
        try world.setFreightProduct(at: alpha, to: .materials)
        XCTAssertEqual(world.freightFacility(at: alpha)?.product, .materials)
        XCTAssertEqual(world.materialsSuppliedPerDay(at: alpha), 60)

        var off = try GameWorld(bounds: WorldBounds(width: 8_192, height: 4_096), economy: fixtureEconomy(balance: 1_000, costs: testCosts))
        XCTAssertThrowsGameError(try off.setFreightProduct(at: alpha, to: .goods), .freightNotEnabled)
        off.enableBuildingMaterials()
        XCTAssertNotNil(off.freight, "building materials turn freight on")
    }

    /// Every station gets 60 t at each midnight, the first at the start; an
    /// outside connection 600 t more. A station holds at most 5,000 t.
    func testEveryStationGetsMaterialsByRoadEachMidnight() throws {
        var world = try world(trains: 0)
        try world.advance(ticks: 1)
        XCTAssertEqual(world.materialsStock(at: alpha), 60)
        XCTAssertEqual(world.materialsStock(at: gamma), 60)
        try world.advance(ticks: 2 * 1_440)
        XCTAssertEqual(world.materialsStock(at: alpha), 180, "midnights 0, 1 and 2")
        var port = try self.world(trains: 0)
        port.setOutsideConnections(true)
        XCTAssertEqual(port.materialsSuppliedPerDay(at: alpha), 660)
        try port.advance(ticks: 8 * 1_440 + 1)
        // Nine midnights of 660 t is 5,940 t: 5,000 kept, 940 lost.
        XCTAssertEqual(port.materialsStock(at: alpha), 5_000)
        let state = try XCTUnwrap(port.freight)
        XCTAssertEqual(state.materialsSupplied, 2 * 9 * 660)
        XCTAssertEqual(state.materialsLost, 2 * 940)
        XCTAssertTrue(state.isConserved)
        // Decision 1105 (REVIEW-L42 P3-5): full of imports, yet none came
        // by train, so neither station earns decision 1090's bonus.
        XCTAssertEqual(port.materialsByTrain(at: alpha), 0)
        XCTAssertFalse(port.hasAmpleMaterials(at: alpha))
        XCTAssertFalse(port.hasAmpleMaterials(at: gamma))
    }

    /// Alpha's yard sends building materials: the train carries them as
    /// materials, is paid at Gamma as for goods, and they stay at Gamma.
    func testMaterialsAreCarriedPaidForAndKept() throws {
        var world = try world()
        var sawMaterials = false
        for _ in 0..<(6 * 60) {
            try world.advance(ticks: 1)
            let state = try XCTUnwrap(world.freight)
            XCTAssertTrue(state.isConserved, "at \(world.clock.now)")
            if let group = state.loads.first?.groups.first {
                XCTAssertEqual(group.kind, .materials)
                sawMaterials = true
            }
        }
        XCTAssertTrue(sawMaterials)
        let state = try XCTUnwrap(world.freight)
        XCTAssertGreaterThan(state.materialsReceived, 0)
        XCTAssertEqual(state.materialsReceived, state.delivered, "everything let off was materials")
        XCTAssertEqual(world.materialsStock(at: gamma), 60 + state.materialsReceived)
        XCTAssertEqual(world.materialsStock(at: alpha), 60)
        // Decision 1105: Gamma knows which of its tons came by train.
        XCTAssertEqual(world.materialsByTrain(at: gamma), state.materialsReceived)
        XCTAssertEqual(world.materialsByTrain(at: alpha), 0)
        XCTAssertGreaterThan(world.financeReport(.day).current.freightRevenue, .zero)
    }

    /// A station removed loses the materials it held.
    func testRemovingAStationLosesItsMaterials() throws {
        var world = try world(trains: 0)
        try world.advance(ticks: 1)
        try world.removeStation(gamma)
        let state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.materials.map(\.station), [alpha])
        XCTAssertEqual(state.materialsLost, 60)
        XCTAssertTrue(state.isConserved)
    }

    func testLongBatchesMatchSingleTicks() throws {
        var once = try world()
        var stepped = once
        try once.advance(ticks: 26 * 60 + 7)
        for _ in 0..<(26 * 60 + 7) { try stepped.advance(ticks: 1) }
        XCTAssertEqual(once, stepped)
    }

    // MARK: - Saving

    func testAWorldWithoutMaterialsWritesNoneAndAWorldWithThemKeepsThem() throws {
        var goods = try world(materials: false)
        try goods.advance(ticks: 3 * 60)
        let plain = String(decoding: try JSONEncoder().encode(SavedGame(world: goods)), as: UTF8.self)
        XCTAssertFalse(plain.contains("materials") || plain.contains("product") || plain.contains("kind\":\"goods"))

        var world = try world()
        try world.advance(ticks: 5 * 60)
        let data = try JSONEncoder().encode(SavedGame(world: world))
        let loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded, world)
    }

    func testMaterialsWithoutTheSwitchAreRefused() throws {
        var world = try world()
        try world.advance(ticks: 1)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: world))) as? [String: Any])
        var inner = try XCTUnwrap(json["world"] as? [String: Any])
        var freight = try XCTUnwrap(inner["freight"] as? [String: Any])
        freight.removeValue(forKey: "buildingMaterials")
        inner["freight"] = freight
        json["world"] = inner
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    /// Version 39 (decision 156): `world()` run five hours and on to a
    /// minute when its train carries materials. It saves byte for byte and
    /// is the world this build makes.
    func testVersionThirtyNineKeepsItsBuildingMaterials() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SaveFixtures/v39-materials.json")
        var made = try NTScale.$factor.withValue(3) { try world() }
        try made.advance(ticks: 5 * 60)
        while made.freight?.loads.isEmpty ?? true { try made.advance(ticks: 1) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["MATERIALS_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: made)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 39)
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        // Decision 1105 (version 117): a save before it does not say which
        // tons came by train, so all read as come by road.
        XCTAssertGreaterThan(made.materialsByTrain(at: gamma), 0)
        for index in made.freight!.materials.indices { made.freight!.materials[index].byTrain = 0 }
        try XCTAssertSameButRounding(world, made, cents: 3_000)
        let state = try XCTUnwrap(world.freight)
        XCTAssertTrue(state.buildingMaterials)
        XCTAssertEqual(state.loads.first?.groups.first?.kind, .materials)
        XCTAssertEqual(state.facilities.first?.product, .materials)
        XCTAssertTrue(state.isConserved)
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Data(newTaiwanDollars(ofSaveText: String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: #""saveVersion" : 39,"#, with: #""saveVersion" : \#(SavedGame.currentVersion),"#)).utf8))
    }

    // MARK: - The city's growth (decision 157)

    /// A raise takes its new storeys' floor at 200 m² a ton, rounded up; a
    /// new cell is a D1 building's two storeys.
    func testWhatBuildingTakes() {
        XCTAssertEqual(Freight.materials(toRaise: .d1), 31, "4 storeys × 1,536 m² = 6,144 m², 30.72 t")
        XCTAssertEqual(Freight.materials(toRaise: .d2), 93, "12 storeys, 18,432 m², 92.16 t")
        XCTAssertEqual(Freight.materials(toRaise: .d3), 169, "22 storeys, 33,792 m², 168.96 t")
        XCTAssertEqual(Freight.materials(toRaise: .d4), 0)
        XCTAssertEqual(Freight.newCellMaterials, 16, "2 storeys, 3,072 m², 15.36 t")
    }

    /// Turning building materials off loses what the stations hold and what
    /// trains carry of them, and every yard sends goods again.
    /// A station is short of materials the night its town grows without
    /// them (decision 158). A night the towns do not grow (in free play),
    /// or once town growth is off, nobody is short, and the map stops
    /// saying so.
    func testANightWithoutGrowthIsShortOfNothing() throws {
        var world = try world()
        world.setTownGrowth(true)
        // As a managed game left the night its towns last grew.
        world.freight?.lastShort = [alpha]
        XCTAssertTrue(world.isShortOfMaterials(alpha))
        world.setEconomyMode(.free)
        try world.advance(ticks: 1_440)
        XCTAssertFalse(world.isShortOfMaterials(alpha))
        XCTAssertEqual(world.freight?.lastShort, [])

        world.freight?.lastShort = [alpha]
        world.setTownGrowth(false)
        XCTAssertFalse(world.isShortOfMaterials(alpha))
    }

    func testTurningMaterialsOffLosesThem() throws {
        var world = try world()
        while world.freight?.loads.isEmpty ?? true { try world.advance(ticks: 1) }
        let carried = try XCTUnwrap(world.freight?.onBoard)
        let held = try XCTUnwrap(world.freight?.materials.reduce(0) { $0 + $1.tons })
        world.setBuildingMaterials(false)
        let state = try XCTUnwrap(world.freight)
        XCTAssertFalse(state.buildingMaterials)
        XCTAssertEqual(state.materials, [])
        XCTAssertEqual(state.loads, [])
        XCTAssertEqual(state.facilities.map(\.product), [.goods, .goods])
        XCTAssertEqual(state.materialsLost, held)
        XCTAssertEqual(state.lost, carried)
        XCTAssertTrue(state.isConserved)
        // And again on, with nothing.
        world.setBuildingMaterials(true)
        XCTAssertTrue(try XCTUnwrap(world.freight).buildingMaterials)
    }

    // MARK: - Ample building materials growth bonus (decision 1090)

    /// Helper: a managed world with land demand and town growth on, one station
    /// S0 at the middle of cell (5, 5) with 200 residents (80 daily trips),
    /// already seen by town growth and served 100% reaching 2 stations
    /// (`fullRate = 12` thousandths).
    /// The `materialsTons` it holds came by train unless `byTrain` is false
    /// (decision 1105).
    private func growthBonusWorld(enableFreight: Bool = true, enableMaterials: Bool = true, materialsTons: Int64 = 0,
                                  byTrain: Bool = true) throws -> (GameWorld, StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 65_536, height: 65_536),
            economy: fixtureEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        try world.setLand([LandCell(row: 5, column: 5, use: .residential, residents: 200, jobs: 0)])
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        world.setTownGrowth(true)
        let station = try world.buildStation(named: "S0", at: PlanPoint(x: 22_528, y: 22_528))
        if enableMaterials {
            world.enableBuildingMaterials()
        } else if enableFreight {
            world.enableFreight()
        }
        // First midnight registers the station with town growth (80 daily trips).
        world.growLand(reached: [:])
        if materialsTons > 0 {
            _ = world.freight?.storeMaterials(materialsTons, at: station.id, byTrain: byTrain)
        }
        // Mark all 80 trips served before the next midnight.
        let passengerIndex = try XCTUnwrap(world.passengers.firstIndex { $0.station == station.id })
        world.passengers[passengerIndex].arrived = 80
        return (world, station.id)
    }

    /// Decision 1090: pure-integer fixed-point rate boost formula.
    func testAmpleMaterialsGrowthRateFormula() {
        XCTAssertEqual(Freight.ampleMaterialsThreshold, 500)
        XCTAssertEqual(Freight.ampleGrowthBonusPercent, 25)
        XCTAssertEqual(Freight.ampleGrowthRate(from: 0), 0)
        XCTAssertEqual(Freight.ampleGrowthRate(from: -2), 0)
        XCTAssertEqual(Freight.ampleGrowthRate(from: 1), 2, "positive rate always gains at least 1‰")
        XCTAssertEqual(Freight.ampleGrowthRate(from: 4), 5)
        XCTAssertEqual(Freight.ampleGrowthRate(from: 12), 15)
        XCTAssertEqual(Freight.ampleGrowthRate(from: 15), 19)
    }

    /// Decision 1090: freight off or building materials off never activates the
    /// bonus, and growth stays at the baseline rate.
    func testAmpleMaterialsBonusDoesNotApplyWhenFreightOrMaterialsOff() throws {
        var (freightOff, s0) = try growthBonusWorld(enableFreight: false, enableMaterials: false)
        XCTAssertFalse(freightOff.hasAmpleMaterials(at: s0))
        XCTAssertEqual(freightOff.materialsGrowthBonusPercent(at: s0), 0)
        freightOff.growLand(reached: [s0: 2])
        // effective residents = 200 + 200 * 2 = 600; grown(600, 12) = 7 -> 207.
        XCTAssertEqual(freightOff.land.cell(row: 5, column: 5)?.residents, 207)

        var (materialsOff, s1) = try growthBonusWorld(enableFreight: true, enableMaterials: false)
        XCTAssertFalse(materialsOff.hasAmpleMaterials(at: s1))
        XCTAssertEqual(materialsOff.materialsGrowthBonusPercent(at: s1), 0)
        materialsOff.growLand(reached: [s1: 2])
        XCTAssertEqual(materialsOff.land.cell(row: 5, column: 5)?.residents, 207)
    }

    /// Decision 1090: below threshold grows at normal rate; at or above
    /// threshold grows faster; shortage rule stays at a quarter; deterministic.
    func testAmpleMaterialsSpeedsUpGrowthWhileShortageStaysUnchanged() throws {
        // Below threshold (499 t < 500 t): normal rate 12‰ -> +7 residents (207).
        var (below, sBelow) = try growthBonusWorld(materialsTons: Freight.ampleMaterialsThreshold - 1)
        XCTAssertFalse(below.hasAmpleMaterials(at: sBelow))
        XCTAssertEqual(below.materialsGrowthBonusPercent(at: sBelow), 0)
        below.growLand(reached: [sBelow: 2])
        XCTAssertEqual(below.land.cell(row: 5, column: 5)?.residents, 207)

        // At threshold (500 t >= 500 t): boosted rate 15‰ -> +9 residents (209).
        var (ampleA, sAmpleA) = try growthBonusWorld(materialsTons: Freight.ampleMaterialsThreshold)
        var (ampleB, sAmpleB) = try growthBonusWorld(materialsTons: Freight.ampleMaterialsThreshold)
        XCTAssertTrue(ampleA.hasAmpleMaterials(at: sAmpleA))
        XCTAssertEqual(ampleA.materialsGrowthBonusPercent(at: sAmpleA), Freight.ampleGrowthBonusPercent)
        ampleA.growLand(reached: [sAmpleA: 2])
        ampleB.growLand(reached: [sAmpleB: 2])
        XCTAssertEqual(ampleA.land.cell(row: 5, column: 5)?.residents, 209)
        XCTAssertGreaterThan(
            try XCTUnwrap(ampleA.land.cell(row: 5, column: 5)?.residents),
            try XCTUnwrap(below.land.cell(row: 5, column: 5)?.residents)
        )
        XCTAssertEqual(ampleA, ampleB, "ample-materials growth is deterministic")

        // Short of materials (10 t < 16 t newCellMaterials): quarter rate 3‰ -> +2 residents (202).
        var (short, sShort) = try growthBonusWorld(materialsTons: 10)
        XCTAssertFalse(short.hasAmpleMaterials(at: sShort))
        short.growLand(reached: [sShort: 2])
        XCTAssertTrue(short.isShortOfMaterials(sShort))
        XCTAssertEqual(short.land.cell(row: 5, column: 5)?.residents, 202)
    }

    // MARK: - What came by train (decision 1105)

    /// REVIEW-L42 P3-5: a station full of what came by road (an outside
    /// connection's imports, or a quiet station's 60 t a day) grows at the
    /// normal rate; the same tons by train earn the bonus.
    func testOnlyMaterialsThatCameByTrainEarnTheBonus() throws {
        var (road, sRoad) = try growthBonusWorld(materialsTons: Freight.materialsLimit, byTrain: false)
        XCTAssertEqual(road.materialsStock(at: sRoad), 5_000)
        XCTAssertFalse(road.hasAmpleMaterials(at: sRoad))
        XCTAssertEqual(road.materialsGrowthBonusPercent(at: sRoad), 0)
        road.growLand(reached: [sRoad: 2])
        XCTAssertEqual(road.land.cell(row: 5, column: 5)?.residents, 207, "the normal 12‰")

        var (train, sTrain) = try growthBonusWorld(materialsTons: Freight.ampleMaterialsThreshold)
        XCTAssertEqual(train.materialsByTrain(at: sTrain), 500)
        XCTAssertTrue(train.hasAmpleMaterials(at: sTrain))
        train.growLand(reached: [sTrain: 2])
        XCTAssertEqual(train.land.cell(row: 5, column: 5)?.residents, 209, "the ample 15‰")
    }

    /// A train's load pushes out what came by road rather than being lost
    /// at a full station, and the city builds with what came by train first.
    func testATrainsLoadPushesOutRoadMaterialsAndIsUsedFirst() {
        var state = FreightState()
        let station = StationID(rawValue: 1)
        XCTAssertEqual(state.storeMaterials(4_900, at: station), 4_900)
        // 300 t by train: 200 t of road materials make room.
        XCTAssertEqual(state.storeMaterials(300, at: station, byTrain: true), 300)
        XCTAssertEqual(state.materialsTons(at: station), 5_000)
        XCTAssertEqual(state.materialsByTrain(at: station), 300)
        XCTAssertEqual(state.materialsLost, 200)
        // The road's next 60 t find no room.
        XCTAssertEqual(state.storeMaterials(60, at: station), 0)
        XCTAssertEqual(state.materialsLost, 260)
        // The city uses 100 t: by train first.
        state.useMaterials(100, at: station)
        XCTAssertEqual(state.materialsTons(at: station), 4_900)
        XCTAssertEqual(state.materialsByTrain(at: station), 200)
        // 5,000 t by train: 4,800 t kept (the limit less the 200 t by train
        // already there), which push out all 4,700 t of road; 200 t lost.
        XCTAssertEqual(state.storeMaterials(5_000, at: station, byTrain: true), 4_800)
        XCTAssertEqual(state.materialsTons(at: station), 5_000)
        XCTAssertEqual(state.materialsByTrain(at: station), 5_000)
        XCTAssertEqual(state.materialsLost, 260 + 4_700 + 200)
        // Using more than came by train leaves none by train.
        state.useMaterials(4_999, at: station)
        XCTAssertEqual(state.materialsTons(at: station), 1)
        XCTAssertEqual(state.materialsByTrain(at: station), 1)
        state.useMaterials(1, at: station)
        XCTAssertEqual(state.materials, [])
    }

    /// `"byTrain"` is saved when not 0 and read back; a save without it
    /// (before version 117) has none, and more than the station holds is
    /// refused.
    func testWhatCameByTrainIsSaved() throws {
        var world = try world(trains: 0)
        try world.advance(ticks: 1)
        let station = gamma
        _ = world.freight?.storeMaterials(700, at: station, byTrain: true)
        _ = world.freight?.storeMaterials(40, at: station)
        world.freight?.count(700, in: \.materialsReceived)
        world.freight?.count(40, in: \.materialsSupplied)
        let data = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: data).world, world)
        func edited(_ edit: (inout [String: Any]) -> Void) throws -> Data {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            var inner = try XCTUnwrap(json["world"] as? [String: Any])
            var freight = try XCTUnwrap(inner["freight"] as? [String: Any])
            var all = try XCTUnwrap(freight["materials"] as? [[String: Any]])
            XCTAssertEqual(all.count, 2)
            XCTAssertNil(all[0]["byTrain"], "Alpha's 60 t came by road")
            XCTAssertEqual(all[1]["tons"] as? Int, 800)
            XCTAssertEqual(all[1]["byTrain"] as? Int, 700)
            edit(&all[1])
            freight["materials"] = all
            inner["freight"] = freight
            json["world"] = inner
            return try JSONSerialization.data(withJSONObject: json)
        }
        let old = try JSONDecoder().decode(SavedGame.self, from: edited { $0.removeValue(forKey: "byTrain") }).world
        XCTAssertEqual(old.materialsStock(at: station), 800)
        XCTAssertEqual(old.materialsByTrain(at: station), 0)
        XCTAssertFalse(old.hasAmpleMaterials(at: station))
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: edited { $0["byTrain"] = 801 }))
        XCTAssertNoThrow(try JSONDecoder().decode(SavedGame.self, from: edited { $0["byTrain"] = 800 }))
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: edited { $0["byTrain"] = -1 }))
    }

    /// The version 117 fixture (decision 1105): `world()` run six hours, its
    /// train having let materials off at Gamma. Written once, by the build
    /// that introduced the version (`MATERIALS_BY_TRAIN_SAVE_NEW`); every
    /// later build reads it to the same world.
    func testTheVersion117FixtureKeepsWhatCameByTrain() throws {
        var made = try world()
        try made.advance(ticks: 6 * 60)
        XCTAssertGreaterThan(made.materialsByTrain(at: gamma), 0)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SaveFixtures/v117-materials-by-train.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["MATERIALS_BY_TRAIN_SAVE_NEW"] != nil, SavedGame.currentVersion == 117 {
            try encoder.encode(SavedGame(world: made)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 117)
        let loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded, made, "the save is the world this build makes the same way")
        XCTAssertEqual(loaded.materialsByTrain(at: gamma), try XCTUnwrap(loaded.freight).materialsReceived)
        XCTAssertTrue(try XCTUnwrap(loaded.freight).isConserved)
    }
}
