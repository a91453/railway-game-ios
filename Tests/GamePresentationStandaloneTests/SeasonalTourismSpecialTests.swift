import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1591: the seasonal sightseeing specials' contracts
/// (``SeasonalTourismSpecialSpec``) and the board that reads them
/// (``SeasonalTourismSpecialEngine``).
final class SeasonalTourismSpecialTests: XCTestCase {
    private typealias Engine = SeasonalTourismSpecialEngine
    private typealias Spec = SeasonalTourismSpecialSpec

    private func spec(_ id: String) throws -> Spec {
        try XCTUnwrap(Spec.spec(id), "no contract \(id)")
    }

    // MARK: - Catalog

    func testCatalogHoldsEveryContractOnceWithSaneNumbers() {
        let ids = Spec.catalog.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "ids must be unique")
        XCTAssertEqual(Set(ids), [
            "tw-pingxi-lantern-extras", "tw-shanlan-rice-waves", "tw-midsummer-formosa-steam",
            "tw-blue-train-south-link", "jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal",
            "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
            "hk-mid-autumn-overnight", "fi-christmas-night-train",
        ])
        XCTAssertEqual(Spec.catalog.filter { $0.region == .taiwan }.count, 4)
        XCTAssertEqual(Spec.catalog.filter { $0.region == .japan }.count, 4)
        XCTAssertEqual(Spec.catalog.filter { $0.region == .hongKong }.count, 1)
        XCTAssertEqual(Spec.catalog.filter { $0.region == .rovaniemi }.count, 1)
        for spec in Spec.catalog {
            XCTAssertFalse(spec.months.isEmpty, spec.id)
            XCTAssertTrue(spec.months.allSatisfy { (1...12).contains($0) }, spec.id)
            XCTAssertGreaterThan(spec.peakDemandBasisPoints, Spec.basisPointScale, spec.id)
            XCTAssertLessThanOrEqual(spec.peakDemandBasisPoints, Spec.maximumPeakBasisPoints, spec.id)
            XCTAssertGreaterThan(spec.suggestedExtraRuns, 0, spec.id)
            XCTAssertGreaterThan(spec.baseDailyVisitors, 0, spec.id)
            XCTAssertGreaterThan(spec.seatsPerConsist, 0, spec.id)
            XCTAssertGreaterThanOrEqual(spec.stations.count, 2, spec.id)
            XCTAssertTrue((1...spec.stations.count).contains(spec.requiredStationCount), spec.id)
            XCTAssertEqual(Set(spec.stations.map(\.key)).count, spec.stations.count, "\(spec.id) repeats a station")
        }
    }

    func testContractsKeepTheirRealSeasons() throws {
        XCTAssertEqual(try spec("tw-pingxi-lantern-extras").months, [2])
        XCTAssertEqual(try spec("tw-midsummer-formosa-steam").months, [6, 7, 8])
        XCTAssertEqual(try spec("tw-shanlan-rice-waves").months, [5, 6, 10, 11])
        let blue = try spec("tw-blue-train-south-link")
        XCTAssertEqual(blue.months, Set(1...12))
        XCTAssertTrue(blue.weekendsOnly)
        XCTAssertEqual(try spec("jp-kyoto-arashiyama-seasonal").months, [3, 4, 11])
        XCTAssertEqual(try spec("tw-midsummer-formosa-steam").peakDemandBasisPoints, 13_500)
        XCTAssertEqual(try spec("tw-midsummer-formosa-steam").stations.first?.nameZH, "玉里")
        XCTAssertEqual(try spec("tw-midsummer-formosa-steam").stations.last?.nameZH, "臺東")
        XCTAssertEqual(try spec("tw-shanlan-rice-waves").stations.first?.nameZH, "花蓮")
        XCTAssertEqual(try spec("tw-shanlan-rice-waves").stations.last?.nameZH, "池上")
        XCTAssertEqual(try spec("hk-mid-autumn-overnight").months, [9, 10])
        XCTAssertEqual(try spec("fi-christmas-night-train").months, [12, 1, 2, 3])
        XCTAssertEqual(blue.stations.first?.nameZH, "枋寮")
        XCTAssertEqual(blue.stations.last?.nameZH, "臺東")
    }

    func testEverySuggestedTrainIsOneTheGameDraws() {
        let registered = Set(Map3DTrainRegistry.trains.map(\.id))
        for spec in Spec.catalog {
            XCTAssertNotNil(Map3DShowcase.entry(spec.trainKey), "\(spec.id): \(spec.trainKey) is not in the showcase")
            if spec.region != .taiwan {
                XCTAssertTrue(registered.contains(spec.trainKey), "\(spec.id): \(spec.trainKey) is not a registered train")
            }
        }
        XCTAssertEqual(Spec.spec("tw-midsummer-formosa-steam")?.trainKey, "SUMMER")
        XCTAssertEqual(Spec.spec("tw-shanlan-rice-waves")?.trainKey, "SHANLAN")
        XCTAssertEqual(Spec.spec("tw-blue-train-south-link")?.trainKey, "BLUE")
        XCTAssertEqual(Spec.spec("jp-nagoya-museky-holiday")?.trainKey, "meitetsu2000")
        XCTAssertEqual(Spec.spec("jp-aso-boy-highlands")?.trainKey, "kyushuAsoboy")
        XCTAssertEqual(Spec.spec("jp-yufuin-no-mori-onsen")?.trainKey, "kyushuYufuinNoMori")
        XCTAssertEqual(Spec.spec("hk-mid-autumn-overnight")?.trainKey, "mtrUrbanLine")
        XCTAssertEqual(Spec.spec("fi-christmas-night-train")?.trainKey, "finlandNight")
    }

    func testEveryTextIsWrittenInAllThreeLanguages() {
        let languages: [DisplayLanguage] = [.english, .traditionalChinese, .japanese]
        for spec in Spec.catalog {
            for language in languages {
                XCTAssertFalse(spec.title(in: language).isEmpty, "\(spec.id) title \(language)")
                XCTAssertFalse(spec.summary(in: language).isEmpty, "\(spec.id) summary \(language)")
                XCTAssertFalse(spec.region.title(in: language).isEmpty)
                for stop in spec.stations {
                    XCTAssertFalse(stop.name(in: language).isEmpty, "\(spec.id) station \(language)")
                }
                let status = Engine.status(of: spec, inMonth: spec.sortedMonths[0], stationKeys: [])
                XCTAssertFalse(status.readinessText(in: language).isEmpty)
                XCTAssertFalse(status.forecastText(in: language).isEmpty)
                XCTAssertFalse(status.daysText(in: language).isEmpty)
                XCTAssertFalse(status.phase.title(in: language).isEmpty)
            }
            XCTAssertNotEqual(spec.title.english, spec.title.chinese, spec.id)
            XCTAssertNotEqual(spec.summary.english, spec.summary.japanese, spec.id)
        }
        for phase in [Engine.Phase.inSeason, .nextMonth, .offSeason] {
            for language in languages { XCTAssertFalse(phase.title(in: language).isEmpty) }
        }
    }

    // MARK: - Months

    func testMonthWrapsAroundTheYear() {
        XCTAssertEqual(Engine.month(after: 12), 1)
        XCTAssertEqual(Engine.month(after: 1), 2)
        XCTAssertEqual(Engine.normalizedMonth(0), 12)
        XCTAssertEqual(Engine.normalizedMonth(13), 1)
        XCTAssertEqual(Engine.normalizedMonth(-1), 11)
        XCTAssertEqual(Engine.normalizedMonth(25), 1)
    }

    func testTwelveMonthLookupOfEveryContract() {
        // For every month, what is running and what starts next month.
        let expectedRunning: [Int: Set<String>] = [
            1: ["tw-blue-train-south-link", "jp-nagoya-museky-holiday", "fi-christmas-night-train"],
            2: ["tw-pingxi-lantern-extras", "tw-blue-train-south-link", "fi-christmas-night-train"],
            3: ["tw-blue-train-south-link", "jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal", "jp-aso-boy-highlands",
                "fi-christmas-night-train"],
            4: ["tw-blue-train-south-link", "jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            5: ["tw-shanlan-rice-waves", "tw-blue-train-south-link", "jp-nagoya-museky-holiday",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            6: ["tw-shanlan-rice-waves", "tw-midsummer-formosa-steam", "tw-blue-train-south-link"],
            7: ["tw-midsummer-formosa-steam", "tw-blue-train-south-link", "jp-nagoya-museky-holiday",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            8: ["tw-midsummer-formosa-steam", "tw-blue-train-south-link", "jp-nagoya-museky-holiday",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            9: ["tw-blue-train-south-link", "hk-mid-autumn-overnight"],
            10: ["tw-shanlan-rice-waves", "tw-blue-train-south-link", "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
                 "hk-mid-autumn-overnight"],
            11: ["tw-shanlan-rice-waves", "tw-blue-train-south-link", "jp-kyoto-arashiyama-seasonal",
                 "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            12: ["tw-blue-train-south-link", "jp-nagoya-museky-holiday", "fi-christmas-night-train"],
        ]
        let expectedNext: [Int: Set<String>] = [
            1: ["tw-pingxi-lantern-extras"],
            2: ["jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal", "jp-aso-boy-highlands"],
            3: ["jp-yufuin-no-mori-onsen"],
            4: ["tw-shanlan-rice-waves"],
            5: ["tw-midsummer-formosa-steam"],
            6: ["jp-nagoya-museky-holiday", "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            7: [],
            8: ["hk-mid-autumn-overnight"],
            9: ["tw-shanlan-rice-waves", "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"],
            10: ["jp-kyoto-arashiyama-seasonal"],
            11: ["jp-nagoya-museky-holiday", "fi-christmas-night-train"],
            12: [],
        ]
        for month in 1...12 {
            let all = Engine.statuses(inMonth: month, openedStationNames: [])
            XCTAssertEqual(all.count, Spec.catalog.count)
            let running = Set(all.filter { $0.phase == .inSeason }.map(\.id))
            let next = Set(all.filter { $0.phase == .nextMonth }.map(\.id))
            XCTAssertEqual(running, expectedRunning[month], "month \(month) running")
            XCTAssertEqual(next, expectedNext[month], "month \(month) next")
            let board = Engine.board(inMonth: month, openedStationNames: [])
            XCTAssertEqual(Set(board.map(\.id)), running.union(next), "month \(month) board")
            XCTAssertTrue(board.allSatisfy { $0.phase != .offSeason })
            // Running ones come first.
            let phases = board.map(\.phase)
            XCTAssertEqual(phases, phases.sorted(), "month \(month) order")
        }
    }

    func testPhaseWrapsDecemberIntoJanuary() throws {
        let pingxi = try spec("tw-pingxi-lantern-extras")
        XCTAssertEqual(Engine.phase(of: pingxi, inMonth: 1), .nextMonth)
        XCTAssertEqual(Engine.phase(of: pingxi, inMonth: 2), .inSeason)
        XCTAssertEqual(Engine.phase(of: pingxi, inMonth: 3), .offSeason)
        XCTAssertEqual(Engine.phase(of: pingxi, inMonth: 13), .nextMonth, "13 reads as January")
        let nagoya = try spec("jp-nagoya-museky-holiday")
        XCTAssertEqual(Engine.phase(of: nagoya, inMonth: 11), .nextMonth)
        XCTAssertEqual(Engine.phase(of: nagoya, inMonth: 12), .inSeason)
    }

    // MARK: - Stations

    func testStationCoverageAndEligibility() throws {
        let steam = try spec("tw-midsummer-formosa-steam")
        let none = Engine.status(of: steam, inMonth: 7, stationKeys: [])
        XCTAssertFalse(none.isEligible)
        XCTAssertEqual(none.coverageBasisPoints, 0)
        XCTAssertEqual(none.stationsStillNeeded, 3)
        XCTAssertEqual(none.missingStations.map(\.nameZH), ["玉里", "池上", "關山", "臺東"])
        XCTAssertEqual(none.recommendedConsists, 0)
        XCTAssertEqual(none.expectedExtraVisitors, 0)

        // 台東 matches 臺東; two of four is not enough.
        let two = Engine.status(of: steam, inMonth: 7, stationKeys: Engine.stationKeys(["玉里", "台東"]))
        XCTAssertEqual(two.openedStations.map(\.nameZH), ["玉里", "臺東"])
        XCTAssertEqual(two.coverageBasisPoints, 5_000)
        XCTAssertFalse(two.isEligible)
        XCTAssertEqual(two.stationsStillNeeded, 1)
        XCTAssertEqual(two.recommendedConsists, 0, "no sets for a special that cannot run")
        XCTAssertGreaterThan(two.expectedExtraVisitors, 0)

        let three = Engine.status(of: steam, inMonth: 7, stationKeys: Engine.stationKeys(["Yuli", "Chishang", "臺東"]))
        XCTAssertTrue(three.isEligible)
        XCTAssertEqual(three.coverageBasisPoints, 7_500)
        XCTAssertEqual(three.missingStations.map(\.nameZH), ["關山"])
        XCTAssertEqual(three.readinessText(in: .traditionalChinese), "已滿足行駛條件")

        let all = Engine.status(of: steam, inMonth: 7, stationKeys: Engine.stationKeys(["玉里", "池上", "關山", "臺東"]))
        XCTAssertEqual(all.coverageBasisPoints, 10_000)
        XCTAssertTrue(all.missingStations.isEmpty)
    }

    func testReadinessTextNamesTheMissingStations() throws {
        let pingxi = try spec("tw-pingxi-lantern-extras")
        let status = Engine.status(of: pingxi, inMonth: 2, stationKeys: Engine.stationKeys(["瑞芳", "十分"]))
        XCTAssertEqual(status.readinessText(in: .traditionalChinese), "尚缺 2 站：平溪、菁桐")
        XCTAssertEqual(status.readinessText(in: .english), "Open 2 more of: Pingxi, Jingtong")
        XCTAssertEqual(status.readinessText(in: .japanese), "あと 2 駅を開業：平渓・菁桐")
    }

    func testJapaneseStationsMatchTheirOtherSpellings() throws {
        let nagoya = try spec("jp-nagoya-museky-holiday")
        let keys = Engine.stationKeys(["名鉄名古屋", "神宮前", "中部国際空港"])
        XCTAssertTrue(Engine.status(of: nagoya, inMonth: 1, stationKeys: keys).isEligible)
        let chinese = Engine.stationKeys(["名鐵名古屋", "神宮前", "中部國際空港"])
        XCTAssertTrue(Engine.status(of: nagoya, inMonth: 1, stationKeys: chinese).isEligible)
        let yufuin = try spec("jp-yufuin-no-mori-onsen")
        let kyushu = Engine.stationKeys(["博多", "久留米", "由布院駅"])
        XCTAssertTrue(Engine.status(of: yufuin, inMonth: 5, stationKeys: kyushu).isEligible)
    }

    func testBoardPutsRunnableSpecialsFirstAndFiltersByRegion() {
        let opened = ["玉里", "池上", "關山", "臺東"]
        let board = Engine.board(inMonth: 6, openedStationNames: opened, region: .taiwan)
        XCTAssertEqual(board.map(\.id), [
            "tw-midsummer-formosa-steam", // in season, can run
            "tw-shanlan-rice-waves", // in season, lacks 花蓮 and others
            "tw-blue-train-south-link", // in season, lacks the South-Link
        ])
        XCTAssertTrue(Engine.board(inMonth: 6, openedStationNames: opened, region: .japan)
            .allSatisfy { $0.spec.region == .japan })
    }

    func testBoardReadsTheWorldsMonthAndOpenStations() throws {
        var world = GameWorld(
            bounds: try WorldBounds(width: 16_384 * 64, height: 16_384 * 64),
            economy: GameEconomy(balance: 1_000_000_000_000)
        )
        _ = try world.buildStation(named: "瑞芳", at: PlanPoint(x: 64 * 100, y: 64 * 100))
        _ = try world.buildStation(named: "十分", at: PlanPoint(x: 64 * 140, y: 64 * 100))
        _ = try world.buildStation(named: "平溪", at: PlanPoint(x: 64 * 180, y: 64 * 100))
        let depot = try world.buildStation(named: "菁桐", at: PlanPoint(x: 64 * 220, y: 64 * 100))
        try world.setStationDepot(depot.id, to: true)
        let names = Engine.openedStationNames(in: world)
        XCTAssertEqual(Set(names), ["瑞芳", "十分", "平溪"], "a depot is not an open station")

        let month = Engine.currentMonth(of: world)
        XCTAssertTrue((1...12).contains(month))
        XCTAssertEqual(month, world.clock.now.date.month)
        let board = Engine.board(for: world, region: .taiwan)
        XCTAssertEqual(board.map(\.id), Engine.board(inMonth: month, openedStationNames: names, region: .taiwan).map(\.id))
        let pingxi = try spec("tw-pingxi-lantern-extras")
        let status = Engine.status(of: pingxi, inMonth: 2, stationKeys: Engine.stationKeys(names))
        XCTAssertFalse(status.isEligible, "菁桐 is a depot")
        XCTAssertEqual(status.missingStations.map(\.nameZH), ["菁桐"])
    }

    // MARK: - Arithmetic

    func testExpectedExtraVisitorsInBasisPoints() {
        // 1,200 × 0.35 × 1 = 420.
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: 1_200, peakDemandBasisPoints: 13_500, coverageBasisPoints: 10_000), 420)
        // 1,200 × 0.35 × 0.75 = 315.
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: 1_200, peakDemandBasisPoints: 13_500, coverageBasisPoints: 7_500), 315)
        // Rounded down: 7 × 0.35 = 2.45.
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: 7, peakDemandBasisPoints: 13_500, coverageBasisPoints: 10_000), 2)
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: 1_000, peakDemandBasisPoints: 10_000, coverageBasisPoints: 10_000), 0)
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: 1_000, peakDemandBasisPoints: 5_000, coverageBasisPoints: 10_000), 0, "below 1× is 1×")
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: -5, peakDemandBasisPoints: 20_000, coverageBasisPoints: 10_000), 0)
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: 100, peakDemandBasisPoints: 20_000, coverageBasisPoints: -1), 0)
    }

    func testExtremeInputsAreClampedWithoutOverflow() {
        // Int.max everywhere: base 10^6, peak 3×, coverage 1× → 2,000,000.
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: .max, peakDemandBasisPoints: .max, coverageBasisPoints: .max), 2_000_000)
        XCTAssertEqual(Engine.expectedExtraVisitors(baseDailyVisitors: .min, peakDemandBasisPoints: .min, coverageBasisPoints: .min), 0)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: .max, seatsPerConsist: 1, cap: 8), 8)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: .max, seatsPerConsist: .max, cap: .max), 1)
        XCTAssertEqual(Engine.coverageBasisPoints(opened: .max, total: 4), 10_000)
        XCTAssertEqual(Engine.coverageBasisPoints(opened: 3, total: 0), 0)
    }

    func testRecommendedConsistsRoundUpToWholeSetsAndStopAtTheCap() {
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: 0, seatsPerConsist: 300, cap: 2), 0)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: 1, seatsPerConsist: 300, cap: 2), 1)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: 300, seatsPerConsist: 300, cap: 2), 1)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: 301, seatsPerConsist: 300, cap: 2), 2)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: 5_000, seatsPerConsist: 300, cap: 2), 2)
        XCTAssertEqual(Engine.recommendedConsists(extraVisitors: 100, seatsPerConsist: 0, cap: 2), 0)
    }

    func testEveryContractAtFullCoverageInItsSeason() throws {
        for spec in Spec.catalog {
            let keys = Engine.stationKeys(spec.stations.map(\.nameZH))
            let status = Engine.status(of: spec, inMonth: spec.sortedMonths[0], stationKeys: keys)
            XCTAssertTrue(status.isEligible, spec.id)
            XCTAssertEqual(status.coverageBasisPoints, 10_000, spec.id)
            let expected = spec.baseDailyVisitors * (spec.peakDemandBasisPoints - 10_000) / 10_000
            XCTAssertEqual(status.expectedExtraVisitors, expected, spec.id)
            XCTAssertGreaterThan(status.recommendedConsists, 0, spec.id)
            XCTAssertLessThanOrEqual(status.recommendedConsists, spec.suggestedExtraRuns, spec.id)
        }
        // Pingxi: 6,000 × 0.8 = 4,800 sightseers, 16 sets of 300, capped at 8.
        let pingxi = try spec("tw-pingxi-lantern-extras")
        let status = Engine.status(of: pingxi, inMonth: 2, stationKeys: Engine.stationKeys(pingxi.stations.map(\.nameZH)))
        XCTAssertEqual(status.expectedExtraVisitors, 4_800)
        XCTAssertEqual(status.recommendedConsists, 8)
        XCTAssertEqual(status.forecastText(in: .traditionalChinese), "每日觀光客 +4800 人・建議加開 8 列")
    }
}
