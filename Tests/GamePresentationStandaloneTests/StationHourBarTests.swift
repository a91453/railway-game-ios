@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1073 (FUSE-HOUR-BAR): 24-hour ridership strip and plain-language
/// operating hint in the station panel.
final class StationHourBarTests: XCTestCase {
    func testLevelThresholdsUseExactPercentagesOfPeak() {
        XCTAssertEqual(StationHourBar.level(for: 0, peak: 0), .empty)
        XCTAssertEqual(StationHourBar.level(for: 0, peak: 1_000), .empty)
        XCTAssertEqual(StationHourBar.level(for: 99, peak: 1_000), .empty)
        XCTAssertEqual(StationHourBar.level(for: 100, peak: 1_000), .low)
        XCTAssertEqual(StationHourBar.level(for: 399, peak: 1_000), .low)
        XCTAssertEqual(StationHourBar.level(for: 400, peak: 1_000), .medium)
        XCTAssertEqual(StationHourBar.level(for: 699, peak: 1_000), .medium)
        XCTAssertEqual(StationHourBar.level(for: 700, peak: 1_000), .high)
        XCTAssertEqual(StationHourBar.level(for: 1_000, peak: 1_000), .high)
    }

    func testAllZeroFlowProducesNoTripsHintAnd24EmptySlots() {
        let flow = StationFlow(
            entries: Array(repeating: 0, count: 24),
            exits: Array(repeating: 0, count: 24),
            isShape: true
        )
        let bar = StationHourBar(flow: flow)
        XCTAssertEqual(bar.slots.count, 24)
        XCTAssertEqual(bar.peak, 0)
        XCTAssertEqual(bar.hint, .noTrips)
        XCTAssertTrue(bar.slots.allSatisfy { $0.level == .empty && $0.trips == 0 })
        XCTAssertEqual(bar.busyHours, [])
        XCTAssertEqual(bar.emptyHours, [0...23])
    }

    func testQuietNightDetectedWhenEveningIsQuietestBand() {
        // Strong morning and midday, very quiet night (20:00-23:59).
        var totals = Array(repeating: Int64(50), count: 24)
        for h in 6..<10 { totals[h] = 1_000 }
        for h in 10..<16 { totals[h] = 600 }
        for h in 16..<20 { totals[h] = 900 }
        for h in 20..<24 { totals[h] = 150 }

        let bar = StationHourBar(totals: totals)
        XCTAssertEqual(bar.peak, 1_000)
        XCTAssertEqual(bar.hint, .quietNight)
        XCTAssertEqual(bar.busyHours, [6...9, 16...19])
        XCTAssertEqual(bar.emptyHours, [0...5])
        XCTAssertEqual(bar.slots[8].level, .high)
        XCTAssertEqual(bar.slots[12].level, .medium)
        XCTAssertEqual(bar.slots[21].level, .low)
        XCTAssertEqual(bar.slots[2].level, .empty)
    }

    func testQuietMiddayDetectedWhenDaytimeLullIsDeepest() {
        var totals = Array(repeating: Int64(20), count: 24)
        for h in 6..<10 { totals[h] = 1_000 }
        for h in 10..<16 { totals[h] = 200 }
        for h in 16..<20 { totals[h] = 1_000 }
        for h in 20..<24 { totals[h] = 500 }

        let bar = StationHourBar(totals: totals)
        XCTAssertEqual(bar.hint, .quietMidday)
    }

    func testQuietMorningDetectedWhenMorningIsQuietestBand() {
        var totals = Array(repeating: Int64(20), count: 24)
        for h in 6..<10 { totals[h] = 200 }
        for h in 10..<16 { totals[h] = 900 }
        for h in 16..<20 { totals[h] = 1_000 }
        for h in 20..<24 { totals[h] = 600 }

        let bar = StationHourBar(totals: totals)
        XCTAssertEqual(bar.hint, .quietMorning)
    }

    func testBalancedHintWhenAllKeyBandsAreHealthy() {
        var totals = Array(repeating: Int64(50), count: 24)
        for h in 6..<10 { totals[h] = 750 }
        for h in 10..<16 { totals[h] = 650 }
        for h in 16..<20 { totals[h] = 1_000 }
        for h in 20..<24 { totals[h] = 600 }

        let bar = StationHourBar(totals: totals)
        XCTAssertEqual(bar.hint, .balanced)
    }

    func testRealWeekdayAndWeekendStationFlows() {
        let residential = StationDemand(kind: .residential, dailyTrips: 10_000)
        let weekdayFlow = StationFlow(
            entries: GameWorld.shared(residential.dailyTrips, by: residential.departureShape(tidal: false), tidal: false, weekend: false),
            exits: GameWorld.shared(residential.dailyTrips, by: residential.arrivalShape(tidal: false), tidal: false, weekend: false),
            isShape: true
        )
        let weekdayBar = StationHourBar(flow: weekdayFlow)
        XCTAssertEqual(weekdayBar.slots.count, 24)
        XCTAssertGreaterThan(weekdayBar.peak, 0)
        XCTAssertEqual(weekdayBar.slots[8].level, .high)
        XCTAssertEqual(weekdayBar.slots[18].level, .high)
        XCTAssertEqual(weekdayBar.slots[2].level, .empty)
        XCTAssertEqual(weekdayBar.hint, .quietNight)

        let weekendFlow = StationFlow(
            entries: GameWorld.shared(residential.dailyTrips, by: residential.departureShape(tidal: false), tidal: false, weekend: true),
            exits: GameWorld.shared(residential.dailyTrips, by: residential.arrivalShape(tidal: false), tidal: false, weekend: true),
            isShape: true
        )
        let weekendBar = StationHourBar(flow: weekendFlow)
        // Non-tidal weekend keeps morning (44.7%), midday (75.8%) and night (47.5%) all above 42%.
        XCTAssertEqual(weekendBar.hint, .balanced)

        let tidalWeekendFlow = StationFlow(
            entries: GameWorld.shared(residential.dailyTrips, by: residential.departureShape(tidal: false), tidal: true, weekend: true),
            exits: GameWorld.shared(residential.dailyTrips, by: residential.arrivalShape(tidal: false), tidal: true, weekend: true),
            isShape: true
        )
        let tidalWeekendBar = StationHourBar(flow: tidalWeekendFlow)
        // Tidal weekend (decision 319) starts late: morning averages 31.1% of peak.
        XCTAssertEqual(tidalWeekendBar.hint, .quietMorning)
    }

    func testAllTextsExistInEnglishChineseAndJapaneseWithoutForbiddenTerms() {
        let titleEn = StationHourBar.title(in: .english)
        let titleZh = StationHourBar.title(in: .traditionalChinese)
        let titleJa = StationHourBar.title(in: .japanese)
        XCTAssertNotEqual(titleZh, titleEn)
        XCTAssertNotEqual(titleJa, titleEn)

        for level in StationHourBar.Level.allCases {
            let en = level.title(in: .english)
            let zh = level.title(in: .traditionalChinese)
            let ja = level.title(in: .japanese)
            XCTAssertFalse(en.isEmpty)
            XCTAssertNotEqual(zh, en, "\(level)")
            XCTAssertNotEqual(ja, en, "\(level): Japanese must come from table")
        }

        for hint in StationHourBar.Hint.allCases {
            let en = hint.text(in: .english)
            let zh = hint.text(in: .traditionalChinese)
            let ja = hint.text(in: .japanese)
            XCTAssertFalse(en.isEmpty)
            XCTAssertNotEqual(zh, en, "\(hint)")
            XCTAssertNotEqual(ja, en, "\(hint): Japanese must come from table")
            XCTAssertFalse(hint.symbol.isEmpty)
            for text in [en, zh, ja] {
                XCTAssertFalse(text.contains("舊版"), text)
                XCTAssertFalse(text.contains("高辨識度配色"), text)
            }
        }

        let bar = StationHourBar(totals: Array(repeating: 100, count: 24))
        let detailEn = bar.hourDetail(8, in: .english)
        let detailZh = bar.hourDetail(8, in: .traditionalChinese)
        let detailJa = bar.hourDetail(8, in: .japanese)
        XCTAssertTrue(detailEn.contains("08:00–09:00"), detailEn)
        XCTAssertTrue(detailZh.contains("08:00–09:00"), detailZh)
        XCTAssertNotEqual(detailJa, detailEn)
        XCTAssertTrue(detailJa.contains("08:00–09:00"), detailJa)

        let summaryEn = bar.summaryText(in: .english)
        let summaryZh = bar.summaryText(in: .traditionalChinese)
        let summaryJa = bar.summaryText(in: .japanese)
        XCTAssertNotEqual(summaryZh, summaryEn)
        XCTAssertNotEqual(summaryJa, summaryEn)
    }
}
