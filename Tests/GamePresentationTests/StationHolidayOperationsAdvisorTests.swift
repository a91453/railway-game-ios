import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class StationHolidayOperationsAdvisorTests: XCTestCase {
    private typealias Advisor = StationHolidayOperationsAdvisor

    private func event(_ region: MultiRegionHolidayRegion, _ month: Int, _ day: Int, year: Int64 = 0) -> Advisor.Event? {
        let today = GameDate(day: GameCalendar.day(year: year, month: month, day: day))
        var calendar = GameWorld(bounds: .standard, economy: GameEconomy(balance: .zero))
        let country = region == .taiwan ? "TW" : region == .hongKong ? "HK" : "JP"
        calendar.setDisruptions(Disruptions(level: .standard, country: country))
        return Advisor.event(region: region, today: today, holidays: calendar.holidays(from: today.day, through: today.day + 8))
    }

    private func service(_ kind: MultiRegionHolidayServiceClass, spares: Int = 6, slots: Int = 4) -> Advisor.Service {
        Advisor.Service(name: "101", serviceClass: kind, baseTrains: 5, firstMinute: 300, lastMinute: 660,
                        singleTrackSeconds: [720, 1440, 900], spareConsists: spares, turnbackSlots: slots,
                        loadPermille: 950, stops: 8)
    }

    func testTaiwanMovingLunarHolidayUsesLongestSectionAndThenSpareCap() throws {
        let spring = try XCTUnwrap(event(.taiwan, 2, 17))
        XCTAssertEqual(spring.mode, .twLunarNewYear)
        XCTAssertEqual(event(.taiwan, 2, 6, year: 1)?.mode, .twLunarNewYear)
        XCTAssertEqual(event(.taiwan, 2, 6, year: 1)?.daysAhead, 0)
        // Same six-hour window, load and train counts as 1527's C03 and C04.
        let block = try XCTUnwrap(Advisor.advisory(event: spring, service: service(.conventionalLimitedExpress),
                                                  language: .traditionalChinese))
        XCTAssertEqual(block.title, "春節 · 今日生效 · 旅客量 1.65×")
        XCTAssertEqual(block.service, "101 · 預估單向 5 班，建議加班 +4 班（閉塞間隔上限 +2 班）")
        XCTAssertEqual(block.operations, "停站 +22 秒 · 延後收班 33 分")
        let spare = try XCTUnwrap(Advisor.advisory(event: spring, service: service(.highSpeedRail, spares: 1),
                                                  language: .traditionalChinese))
        XCTAssertTrue(spare.service.contains("備用編組上限 +1 班"))
        XCTAssertEqual(spare.operations, "停站 +34 秒 · 延後收班 36 分")
        for (month, day, name) in [(10, 10, "國慶日"), (12, 31, "跨年")] {
            let holiday = try XCTUnwrap(event(.taiwan, month, day))
            let row = try XCTUnwrap(Advisor.advisory(event: holiday, service: service(.highSpeedRail), language: .traditionalChinese))
            XCTAssertEqual(row.title, "\(name) · 今日生效 · 旅客量 1.40×")
            XCTAssertEqual(row.operations, "照常收班")
        }
    }

    func testHongKongOvernightAndTurnbackLimit() throws {
        for (month, day, name) in [(9, 26, "Mid-Autumn Festival"), (12, 31, "New Year’s Eve"), (2, 16, "Lunar New Year’s Eve")] {
            let holiday = try XCTUnwrap(event(.hongKong, month, day))
            let row = try XCTUnwrap(Advisor.advisory(event: holiday, service: service(.urbanMetro, slots: 1), language: .english))
            XCTAssertEqual(row.title, "\(name) · Today · Ridership 1.45×")
            XCTAssertTrue(row.service.contains("suggested extras +3 (max +1, turnback tracks)"))
            XCTAssertTrue(row.operations.contains("Overnight until first train"))
        }
    }

    func testJapaneseTravelPeaksAndRegionalLimits() throws {
        for (month, day, name) in [(5, 6, "ゴールデンウィーク"), (8, 13, "お盆")] {
            let holiday = try XCTUnwrap(event(.tokyo, month, day))
            let row = try XCTUnwrap(Advisor.advisory(event: holiday, service: service(.highSpeedRail), language: .japanese))
            XCTAssertEqual(row.title, "\(name) · 本日適用 · 利用者数 1.55×")
            XCTAssertTrue(row.service.contains("閉塞間隔の上限 +2本"))
        }
        let newYear = try XCTUnwrap(event(.kansai, 1, 1))
        let row = try XCTUnwrap(Advisor.advisory(event: newYear, service: service(.urbanMetro), language: .japanese))
        XCTAssertEqual(row.title, "元日 · 本日適用 · 利用者数 1.20×")
        XCTAssertEqual(row.operations, "始発まで終夜運転")
        XCTAssertEqual(event(.kansai, 5, 2)?.mode, .weekendRegular)
        XCTAssertEqual(Advisor.region(for: .kansai), .kansai)
        XCTAssertEqual(Advisor.region(for: .kyushu), .tokyo)
        XCTAssertNil(Advisor.region(for: .rovaniemi))
        let invalid = Advisor.Event(region: .taiwan, mode: .tokyoObonGoldenWeek, occasion: .obon, daysAhead: 0)
        XCTAssertNil(Advisor.advisory(event: invalid, service: service(.highSpeedRail), language: .english))
    }

    func testMaintenanceWindowCapsLastTrain() throws {
        let eve = try XCTUnwrap(event(.tokyo, 12, 31))
        let metro = Advisor.Service(name: "12", serviceClass: .urbanMetro, baseTrains: 12, firstMinute: 300,
                                    lastMinute: 1470, singleTrackSeconds: [], spareConsists: 10, turnbackSlots: 3,
                                    loadPermille: 900, stops: 6)
        let row = try XCTUnwrap(Advisor.advisory(event: eve, service: metro, language: .english))
        XCTAssertEqual(row.operations, "Dwell +51 s · Last train 30 min later")
    }

    func testOnlyTodayOrNearestFestivalThroughDaySeven() throws {
        XCTAssertNil(event(.taiwan, 1, 15))
        XCTAssertNil(event(.tokyo, 4, 24))
        let preview = try XCTUnwrap(event(.tokyo, 4, 25))
        XCTAssertEqual(preview.daysAhead, 7)
        XCTAssertEqual(preview.mode, .tokyoObonGoldenWeek)
        XCTAssertEqual(event(.hongKong, 2, 9)?.daysAhead, 7)
        XCTAssertEqual(event(.hongKong, 2, 9)?.mode, .hkLunarNewYearOvernight)
        let weekend = try XCTUnwrap(event(.taiwan, 1, 6))
        XCTAssertEqual(weekend.mode, .weekendRegular)
        let row = try XCTUnwrap(Advisor.advisory(event: weekend, service: service(.commuterLocal), language: .english))
        XCTAssertEqual(row.title, "Weekend · Today · Ridership 0.70×")
        XCTAssertEqual(row.service, "101 · About 4 trains each way")
        XCTAssertEqual(row.operations, "Usual last train")
    }

    func testThreeLanguagesCoverPreviewAndAllBottlenecks() throws {
        let preview = try XCTUnwrap(event(.tokyo, 4, 25))
        for input in [service(.highSpeedRail), service(.highSpeedRail, spares: 0), service(.highSpeedRail, slots: 1)] {
            for (language, marker) in [(DisplayLanguage.traditionalChinese, "7 天後預告"), (.english, "In 7 days"), (.japanese, "7日後の予告")] {
                let row = try XCTUnwrap(Advisor.advisory(event: preview, service: input, language: language))
                XCTAssertTrue(row.title.contains(marker))
                for text in [row.title, row.service, row.operations] {
                    XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if language != .english {
                        XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), text)
                    }
                }
            }
        }
    }

    private func lineWorld(day: Int64) throws -> GameWorld {
        let start = GameWorld(bounds: .standard, economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
                              clock: GameClock(now: GameTime(seconds: day * GameTime.secondsPerDay)))
        return try LineBuilder.line(through: [PlanPoint(x: 32_768, y: 65_536), PlanPoint(x: 96_000, y: 65_536),
                                              PlanPoint(x: 160_000, y: 65_536)], in: start)
    }

    func testWorldUsesStationCallsMapAndClockWithoutChangingTheWorld() throws {
        var world = try lineWorld(day: 0)
        let line = try XCTUnwrap(world.lines.first)
        let station = line.stops[1]
        XCTAssertNil(Advisor.advisory(world: world, station: station, language: .english))
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: 346_930_000, longitude: 1_355_020_000)))
        let snapshot = world
        let row = try XCTUnwrap(Advisor.advisory(world: world, station: station, language: .english))
        XCTAssertEqual(row.title, "New Year · Today · Ridership 1.15×")
        XCTAssertTrue(row.service.hasPrefix(line.name))
        XCTAssertEqual(world, snapshot)
        let express = LineRun(from: 0, to: 2, times: [
            LineRunTime(arrival: 21_600, departure: 21_600), LineRunTime(arrival: 25_200, departure: 25_200),
        ], passes: [1])
        try world.setLineRuns(line.id, to: [express])
        XCTAssertNil(Advisor.advisory(world: world, station: station, language: .english))
        XCTAssertNotNil(Advisor.advisory(world: world, station: line.stops[0], language: .english))
        try world.unassignTrain(try XCTUnwrap(line.trains.first))
        XCTAssertNil(Advisor.advisory(world: world, station: line.stops[0], language: .english))
    }

    func testWorldSelectsMostFrequentLineAndHidesQuietWeekdays() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_478_000, longitude: 1_215_170_000))
        var world = try lineWorld(day: GameCalendar.day(year: 0, month: 1, day: 15))
        world.setGeoAnchor(anchor)
        let quiet = try XCTUnwrap(world.stations.first)
        XCTAssertNil(Advisor.advisory(world: world, station: quiet.id, language: .english))

        world = try lineWorld(day: GameCalendar.day(year: 0, month: 2, day: 17))
        world.setGeoAnchor(anchor)
        let first = try XCTUnwrap(world.lines.first)
        let second = try world.createLine(named: "102", stops: first.stops)
        let train = try world.purchaseTrain(named: "T2")
        try world.assignTrain(train.id, to: second.id)
        func run(_ start: Int64) -> LineRun {
            LineRun(from: 0, to: 2, times: [start, start + 600, start + 1200].map {
                LineRunTime(arrival: $0, departure: $0)
            })
        }
        try world.setLineRuns(first.id, to: [run(21_600)])
        try world.setLineRuns(second.id, to: [run(21_600), run(25_200)])
        let row = try XCTUnwrap(Advisor.advisory(world: world, station: first.stops[1], language: .traditionalChinese))
        XCTAssertEqual(row.title, "春節 · 今日生效 · 旅客量 0.82×")
        XCTAssertEqual(row.service, "102 · 預估單向 2 班")
    }

    func testServiceClasses() {
        XCTAssertEqual(Advisor.serviceClass(type: .emu3000, highSpeed: false), .conventionalLimitedExpress)
        XCTAssertEqual(Advisor.serviceClass(type: .emu800, highSpeed: false), .commuterLocal)
        XCTAssertEqual(Advisor.serviceClass(type: .c381, highSpeed: false), .urbanMetro)
        XCTAssertEqual(Advisor.serviceClass(type: .apm, highSpeed: false), .openAirLightRail)
        XCTAssertEqual(Advisor.serviceClass(type: nil, highSpeed: true), .highSpeedRail)
    }

    func testStationRowStaysOptionalWrapsAndPrecedesWeather() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/StationOperationsView.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("StationHolidayOperationsAdvisor.advisory(world: world, station: station, language: language)"))
        let start = try XCTUnwrap(source.range(of: "if let holiday, holiday.key == key"))
        let weather = try XCTUnwrap(source.range(of: "WeatherDaysCard(days:"))
        XCTAssertLessThan(start.lowerBound, weather.lowerBound)
        let rowStart = try XCTUnwrap(source.range(of: "private struct HolidayOperationsRow: View"))
        let row = try XCTUnwrap(source[rowStart.upperBound...].components(separatedBy: "\n}").first)
        for expected in [".accessibilityIdentifier(\"station.holidayOperations\")", ".accessibilityElement(children: .combine)",
                         ".monospacedDigit()", ".fixedSize(horizontal: false, vertical: true)", ".foregroundStyle(Theme."] {
            XCTAssertTrue(row.contains(expected), expected)
        }
        for forbidden in ["ViewThatFits", "ForEach", "GeometryReader", ".lineLimit(", ".foregroundColor(", "session."] {
            XCTAssertFalse(row.contains(forbidden), forbidden)
        }
    }
}
