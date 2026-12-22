@testable import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class TractionPowerNeutralSectionAdvisorTests: XCTestCase {
    private typealias Advisor = TractionPowerNeutralSectionAdvisor

    private func fleet(_ place: String, types: [TrainType]) throws -> GameWorld {
        var world = try makeWorld(balance: 10_000_000)
        world.setGeoAnchor(try XCTUnwrap(RealWorldPlace.all.first { $0.id == place }?.anchor))
        for (number, type) in types.enumerated() {
            try world.purchaseTrain(named: "T\(number)", as: type)
        }
        return world
    }

    private func report(_ world: GameWorld, _ language: DisplayLanguage = .english) async throws -> Advisor.Report {
        let result = await Advisor.report(in: world, language: language)
        return try XCTUnwrap(result)
    }

    func testEmptyFleetIsHiddenEvenOnARealMap() async throws {
        var world = try makeWorld()
        let blank = await Advisor.report(in: world, language: .english)
        XCTAssertNil(blank)
        world.setGeoAnchor(RealWorldPlace.standard.anchor)
        let empty = await Advisor.report(in: world, language: .traditionalChinese)
        XCTAssertNil(empty)
    }

    func testTaiwanCountsUnplacedSetsOnceAndUsesLongestFormationOfEachFamily() async throws {
        var world = try fleet("tra-taipei", types: [.e500ChuKuang, .c381, .dr3100, .r100ChuKuang])
        world.setRealCarLengths(true)
        let emu = try world.purchaseTrain(named: "Express", as: .emu3000)
        let hsr = try world.purchaseTrain(named: "HSR", as: .highSpeed)
        try world.setTrainCars(emu.id, to: 12)
        try world.setTrainCars(hsr.id, to: 12)
        let before = world
        let result = try await report(world)
        XCTAssertEqual(result.supplies.map(\.system), [.dc750ThirdRail, .ac25k60Hz, .nonElectrified])
        XCTAssertEqual(result.supplies.map(\.count), [1, 3, 2])
        let qidu = try XCTUnwrap(result.crossings.first { $0.id == "tra-qidu" })
        // 12 × 20.3 m, rounded up once, plus 60 m. Compare with the
        // independent decision 1501 Python calculation for this formation.
        XCTAssertEqual(qidu.breakerOpenMetres, 304)
        XCTAssertEqual(qidu.minimumEntryKmh, 29)
        XCTAssertTrue(qidu.detail?.contains("Express") == true)
        XCTAssertEqual(qidu.blockers[.dc750ThirdRail], [.missingPantograph, .missingACTransformer])
        XCTAssertNil(qidu.blockers[.nonElectrified])
        let highSpeed = try XCTUnwrap(result.crossings.first { $0.id == "thsr-hsinchu-miaoli" })
        XCTAssertEqual(highSpeed.breakerOpenMetres, 380)
        XCTAssertEqual(highSpeed.minimumEntryKmh, 35)
        XCTAssertTrue(highSpeed.detail?.contains("HSR") == true)
        let end = try XCTUnwrap(result.crossings.first { $0.id == "sandiaoling" })
        XCTAssertEqual(end.blockers[.ac25k60Hz], [.needsSelfPower])
        XCTAssertNil(end.blockers[.nonElectrified])
        XCTAssertNil(end.breakerOpenMetres)
        XCTAssertEqual(world, before)
    }

    func testChangingCarCountChangesTheEstimateWithoutChangingTheSupply() async throws {
        var world = try fleet("tra-taipei", types: [.emu3000])
        let short = try await report(world)
        XCTAssertEqual(short.crossings.first?.minimumEntryKmh, 17)
        XCTAssertEqual(short.crossings.first?.breakerOpenMetres, 76)
        let train = try XCTUnwrap(world.trains.first)
        try world.setTrainCars(train.id, to: 12)
        let long = try await report(world)
        XCTAssertEqual(long.supplies, short.supplies)
        XCTAssertEqual(long.crossings.first?.minimumEntryKmh, 27)
        XCTAssertEqual(long.crossings.first?.breakerOpenMetres, 252)
        try world.setTrainPerformance(train.id, to: train.performance.withTopSpeed(26))
        let limited = try await report(world)
        XCTAssertNil(limited.crossings.first?.minimumEntryKmh)
        XCTAssertTrue(limited.crossings.first?.warning?.contains("speed limit") == true)
    }

    func testKyushuUsesAcquiredStockAndKeepsThe415ExampleSeparate() async throws {
        var world = try fleet("fukuoka", types: [.keikyuNew1000, .dr1000])
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        let a = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let b = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        let line = try world.createLine(named: "Relay", stops: [a, b])
        let train = try world.purchaseTrain(named: "Relay")
        try world.assignTrain(train.id, to: line.id)
        world.acquisitions.append(LineAcquisition(realLine: "jrkyushu:RK", line: line.id, day: 0, value: .zero))
        let result = try await report(world)
        XCTAssertEqual(result.supplies.map(\.system), [.dc1500Overhead, .ac20k60Hz, .nonElectrified])
        let moji = try XCTUnwrap(result.crossings.first)
        XCTAssertEqual(moji.id, "moji")
        XCTAssertEqual(moji.minimumEntryKmh, 30)
        XCTAssertEqual(moji.breakerOpenMetres, 480)
        XCTAssertTrue(moji.detail?.contains("Reference train · 415") == true)
        XCTAssertEqual(moji.blockers[.ac20k60Hz], [.unsupportedVoltage(volts: 1_500)])
        XCTAssertEqual(moji.blockers[.dc1500Overhead], [.missingACTransformer])
        XCTAssertNil(moji.blockers[.nonElectrified])
        XCTAssertTrue(moji.warning?.contains("1500 V") == true)
    }

    func testKansaiAndChubuDistinguishThirdRailsAndGroundSwitching() async throws {
        let osaka = try await report(fleet("osaka", types: [.b, .keikyuNew1000, .dr1000]))
        let ikoma = try XCTUnwrap(osaka.crossings.first { $0.id == "ikoma" })
        XCTAssertEqual(ikoma.blockers[.dc750ThirdRail], [.missingPantograph, .unsupportedVoltage(volts: 1_500), .boundaryClosed])
        XCTAssertEqual(ikoma.blockers[.dc1500Overhead]?.first, .missingThirdRailShoe)
        XCTAssertEqual(ikoma.blockers[.nonElectrified], [.boundaryClosed])
        XCTAssertNotNil(ikoma.warning)
        XCTAssertNil(ikoma.minimumEntryKmh)
        XCTAssertEqual(osaka.crossings.first { $0.id == "tsuruga-minamiimajo" }?.minimumEntryKmh, 39)
        let nagoya = try await report(fleet("nagoya", types: [.b, .highSpeed]))
        XCTAssertEqual(nagoya.supplies.map(\.system), [.dc600ThirdRail, .ac25k60Hz])
        XCTAssertEqual(nagoya.crossings.first?.blockers[.dc600ThirdRail]?.last, .boundaryClosed)
        let fuji = try XCTUnwrap(nagoya.crossings.first { $0.id == "fujikawa" })
        XCTAssertNil(fuji.blockers[.ac25k60Hz])
        XCTAssertNil(fuji.minimumEntryKmh)
        XCTAssertNil(fuji.breakerOpenMetres)
        XCTAssertTrue(fuji.detail?.contains("Ground switching") == true)
    }

    func testKantoDeadSectionAndFrequencyChange() async throws {
        let result = try await report(fleet("tokyo", types: [.keikyuNew1000, .highSpeed]))
        let toride = try XCTUnwrap(result.crossings.first { $0.id == "toride-fujishiro" })
        XCTAssertEqual(toride.minimumEntryKmh, 21)
        XCTAssertEqual(toride.breakerOpenMetres, 700)
        XCTAssertEqual(toride.blockers[.dc1500Overhead], [.missingACTransformer])
        let change = try XCTUnwrap(result.crossings.first { $0.id == "karuizawa-sakudaira" })
        XCTAssertEqual(change.blockers[.ac25k60Hz], [.unsupportedFrequency(hertz: 50)])
        XCTAssertNil(change.minimumEntryKmh)
    }

    func testHokkaidoAndBlankMapsDoNotBorrowOtherRegionsBoundaries() async throws {
        var world = try fleet("sapporo", types: [.highSpeed, .dr1000])
        let train = try world.purchaseTrain(named: "Local")
        try world.setTrainPerformance(train.id, to: .local)
        let north = try await report(world)
        XCTAssertEqual(north.supplies.map(\.system), [.ac20k50Hz, .ac25k50Hz, .nonElectrified])
        XCTAssertTrue(north.crossings.isEmpty)
        world.setGeoAnchor(nil)
        let blank = try await report(world)
        XCTAssertEqual(blank.supplies.map(\.count), [1, 2])
        XCTAssertNil(blank.supplies.last?.system)
        XCTAssertTrue(blank.crossings.isEmpty)
    }

    func testTrilingualReportsAreNonemptyAndDoNotChangeTheWorld() async throws {
        let world = try fleet("tra-taipei", types: [.emu3000, .c381])
        let before = world
        var titles = Set<String>()
        var warnings = Set<String>()
        for language in DisplayLanguage.allCases {
            let result = try await report(world, language)
            let title = Advisor.title(in: language)
            XCTAssertFalse(title.isEmpty)
            titles.insert(title)
            XCTAssertFalse(result.heading.isEmpty)
            XCTAssertFalse(result.caption.isEmpty)
            XCTAssertTrue(result.supplies.allSatisfy { !$0.label.isEmpty })
            for crossing in result.crossings {
                XCTAssertFalse(crossing.title.isEmpty)
                XCTAssertFalse(crossing.supply.isEmpty)
                XCTAssertFalse(try XCTUnwrap(crossing.detail).isEmpty)
                XCTAssertFalse(try XCTUnwrap(crossing.warning).isEmpty)
            }
            warnings.insert(try XCTUnwrap(result.crossings.first?.warning))
        }
        XCTAssertEqual(titles.count, 3)
        XCTAssertEqual(warnings.count, 3)
        XCTAssertEqual(world, before)
    }

    func testCancelledReadPublishesNothing() async throws {
        let world = try fleet("tra-taipei", types: [.emu3000])
        let task = Task { await Advisor.report(in: world, language: .english) }
        task.cancel()
        let result = await task.value
        XCTAssertNil(result)
    }

    func testAllRegisteredRealStockModelKeysHaveElectrificationSupply() {
        let farKeys = Set(Map3DTrainRegistry.sets.compactMap(\.far))
        // Generic freight wagons, guided transit guideways and the Peak Tram funicular
        // do not map to a single conventional railway electrification system.
        let nonConventionalKeys: Set<String> = [
            Map3DFreightWagons.emptyKey, Map3DFreightWagons.bulkKey,
            Map3DFreightWagons.cementKey, Map3DFreightWagons.mixedKey,
            Map3DGuidedMonorail.key, Map3DGuidedMaglev.key, Map3DGuidedSkyrail.key,
            Map3DHKPeakTram.key,
        ]
        let missing = Map3DTrainRegistry.sets
            .map(\.key)
            .filter { !farKeys.contains($0) && !nonConventionalKeys.contains($0) }
            .filter { Advisor.supply(forModelKey: $0) == nil }
        XCTAssertEqual(missing, [], "Every registered real-stock 3D model key must have a supply classification")

        let expected: [(String, ElectrificationSystem)] = [
            (Map3DAonami1000.key, .dc1500Overhead),
            (Map3DKintetsu2610.key, .dc1500Overhead),
            (Map3DKintetsu5200.key, .dc1500Overhead),
            (Map3DKintetsu5820.key, .dc1500Overhead),
            (Map3DKintetsu80000.key, .dc1500Overhead),
            (Map3DKintetsu9020.key, .dc1500Overhead),
            (Map3DMeitetsu2000.key, .dc1500Overhead),
            (Map3DMeitetsu2200.key, .dc1500Overhead),
            (Map3DMeitetsu3500.key, .dc1500Overhead),
            (Map3DJREastE235.key, .dc1500Overhead),
            (Map3DJREastE2331000.key, .dc1500Overhead),
            (Map3DJREastE2330.key, .dc1500Overhead),
            (Map3DJREastE2333000.key, .dc1500Overhead),
            (Map3DTokyoMetro1000.key, .dc600ThirdRail),
            (Map3DTokyoMetro2000.key, .dc600ThirdRail),
            (Map3DKeio5000.key, .dc1500Overhead),
            (Map3DKeikyu2100.key, .dc1500Overhead),
            (Map3DOdakyu5000.key, .dc1500Overhead),
            (Map3DTokyu2020.key, .dc1500Overhead),
            (Map3DKeikyuNew1000.key, .dc1500Overhead),
            (Map3DKeihan3000.key, .dc1500Overhead),
            (Map3DKeihan13000.key, .dc1500Overhead),
            (Map3DNankai12000.key, .dc1500Overhead),
            (Map3DFukuokaKaizukaLine.key, .dc1500Overhead),
            (Map3DN700ST.key, .ac25k60Hz),
            ("emu700", .ac25k60Hz),
            ("pushPullE1000", .ac25k60Hz),
            ("E500CK", .ac25k60Hz),
            ("MINGRI", .ac25k60Hz),
            ("STAR", .ac25k60Hz),
            ("HAIFENG", .ac25k60Hz),
            ("SHANLAN", .ac25k60Hz),
            (Map3DKyushuTamatebako.key, .nonElectrified),
            (Map3DKyushuYufuinNoMori.key, .nonElectrified),
            (Map3DKyushuKawasemiYamasemi.key, .nonElectrified),
            (Map3DKyushu783.key, .ac20k60Hz),
            ("dieselExpress", .nonElectrified),
            ("R100CK", .nonElectrified),
            ("R200CK", .nonElectrified),
            ("BLUE", .nonElectrified),
            ("SUMMER", .nonElectrified),
            ("STEAM", .nonElectrified),
            (Map3DMTRAirportLine.expressKey, .dc1500Overhead),
            (Map3DMTRAirportLine.tungChungKey, .dc1500Overhead),
            (Map3DMTRUrbanLine.key, .dc1500Overhead),
            (Map3DMTRSouthIslandLine.key, .dc1500Overhead),
            (Map3DMTRDisneylandLine.key, .dc1500Overhead),
            (Map3DMTREastRailLine.key, .ac25k50Hz),
            (Map3DMTRTuenMaLine.key, .ac25k50Hz),
            (Map3DFinlandSr2.key, .ac25k50Hz),
            (Map3DFinlandSr3.key, .ac25k50Hz),
            (Map3DFinlandSleeper.key, .ac25k50Hz),
            (Map3DFinlandSleeper.sr3Key, .ac25k50Hz),
            ("wenhu", .dc750ThirdRail),
            (Map3DTrainSet.wenhuVAL256Key, .dc750ThirdRail),
            (Map3DTrainSet.wenhu370Key, .dc750ThirdRail),
            (Map3DTrainSet.taoyuanAirport2000Key, .dc750ThirdRail),
            (Map3DNagasakiTram.Unit.type3000.key, .dc600Tramway),
            (Map3DNagasakiTram.Unit.type5000.key, .dc600Tramway),
            (Map3DNagasakiTram.Unit.type6000.key, .dc600Tramway),
            (Map3DKagoshimaTram.Unit.type1000.key, .dc600Tramway),
            (Map3DKagoshimaTram.Unit.type7000.key, .dc600Tramway),
            (Map3DKagoshimaTram.Unit.type7500.key, .dc600Tramway),
        ]
        for (key, system) in expected {
            XCTAssertEqual(Advisor.supply(forModelKey: key), system, "Unexpected supply for \(key)")
        }
    }

    func testHongKongAndFinlandAcquiredLinesAreClassifiedWithoutUnknownStock() async throws {
        var world = try makeWorld(balance: 10_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        let a = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let b = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        for realLine in ["hkmtr:TWL", "hkmtr:SIL", "hkmtr:DRL", "hkmtr:EAL", "hkmtr:TML", "vr:IC"] {
            let line = try world.createLine(named: realLine, stops: [a, b])
            let train = try world.purchaseTrain(named: "T-\(realLine)")
            try world.assignTrain(train.id, to: line.id)
            world.acquisitions.append(LineAcquisition(realLine: realLine, line: line.id, day: 0, value: .zero))
        }
        let result = try await report(world)
        XCTAssertFalse(result.supplies.contains { $0.system == nil }, "No acquired HK or Finland stock should be unclassified")
        let counts = Dictionary(uniqueKeysWithValues: result.supplies.compactMap { row in
            row.system.map { ($0, row.count) }
        })
        XCTAssertEqual(counts[.dc1500Overhead], 3)
        XCTAssertEqual(counts[.ac25k50Hz], 3)
    }
}
