import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1076 (SMALLSF-STATION-PIDS): tests for the concourse live
/// departure board ("TV mode") model, sorting, empty states and trilingual copy.
final class StationPIDSBoardTests: XCTestCase {
    private func playedDemo(ticks: Int = 30, language: DisplayLanguage = .english) throws -> GameWorld {
        var world = DemoWorld.make(in: language)
        try world.advance(ticks: ticks)
        return world
    }

    private func central(in world: GameWorld) throws -> StationID {
        try XCTUnwrap(world.stations.first { $0.name == "Central" }).id
    }

    func testListsUpcomingDeparturesSoonestFirstWithMetadata() throws {
        let world = try playedDemo()
        let station = try central(in: world)
        let board = StationPIDSBoard(world: world, station: station, language: .english)

        XCTAssertEqual(board.station, station)
        XCTAssertEqual(board.stationName, "Central")
        XCTAssertEqual(board.currentTimeText, world.clock.now.clockText)
        XCTAssertGreaterThan(board.activeLineCount, 0)
        XCTAssertFalse(board.isEmpty)
        XCTAssertNil(board.emptyReason)
        XCTAssertLessThanOrEqual(board.entries.count, StationPIDSBoard.defaultMaxEntries)

        // Verify deterministic soonest-first ordering (boarding first, then secondsAway).
        let keys = board.entries.map { ($0.isBoarding ? 0 : 1, $0.secondsAway) }
        for pair in zip(keys, keys.dropFirst()) {
            XCTAssertTrue(pair.0 <= pair.1, "entries must be sorted soonest first")
        }

        for entry in board.entries {
            XCTAssertFalse(entry.departureTimeText.isEmpty)
            XCTAssertFalse(entry.lineName.isEmpty)
            XCTAssertFalse(entry.trainTypeText.isEmpty)
            XCTAssertFalse(entry.destinationName.isEmpty)
            XCTAssertGreaterThanOrEqual(entry.secondsAway, 0)
        }
    }

    func testMaxEntriesCapAndFooterText() throws {
        let world = try playedDemo()
        let station = try central(in: world)
        let full = StationPIDSBoard(world: world, station: station, language: .english, maxEntries: 50)
        guard full.totalUpcomingCount >= 2 else {
            XCTFail("expected at least 2 upcoming departures at Central, got \(full.totalUpcomingCount)")
            return
        }

        let capped = StationPIDSBoard(world: world, station: station, language: .english, maxEntries: 1)
        XCTAssertEqual(capped.entries.count, 1)
        XCTAssertEqual(capped.totalUpcomingCount, full.totalUpcomingCount)
        XCTAssertEqual(
            capped.footerText(in: .english),
            "Showing next 1 of \(full.totalUpcomingCount) departures"
        )
        XCTAssertEqual(
            capped.footerText(in: .traditionalChinese),
            "顯示最近 1 班（共 \(full.totalUpcomingCount) 班）"
        )
        XCTAssertEqual(
            capped.footerText(in: .japanese),
            "直近 1 本を表示中（全 \(full.totalUpcomingCount) 本）"
        )
        XCTAssertNil(full.footerText(in: .english))
    }

    func testBoardingTrainAppearsFirstWithBoardingStatus() throws {
        var world = DemoWorld.make(in: .english)
        let station = try central(in: world)
        var sawBoarding = false
        for _ in 0..<400 {
            try world.advance(ticks: 1)
            let board = StationPIDSBoard(world: world, station: station, language: .traditionalChinese)
            if let first = board.entries.first, first.isBoarding {
                sawBoarding = true
                XCTAssertEqual(first.status, .boarding)
                XCTAssertEqual(first.status.badgeText(in: .traditionalChinese), "進站中")
                XCTAssertEqual(first.countdownText(in: .traditionalChinese), "現在")
                XCTAssertTrue(first.status.isUrgent)
                XCTAssertFalse(first.status.isDelayed)
                break
            }
        }
        XCTAssertTrue(sawBoarding, "a train should board at Central within 400 ticks")
    }

    func testEmptyStateWhenNoOperatingLinesServeStation() throws {
        let world = try playedDemo()
        let missingStation = StationID(rawValue: 9_999)
        let board = StationPIDSBoard(world: world, station: missingStation, language: .english)

        XCTAssertTrue(board.isEmpty)
        XCTAssertEqual(board.activeLineCount, 0)
        XCTAssertEqual(board.emptyReason, .noOperatingLines)
        XCTAssertEqual(board.emptyReason?.title(in: .english), "No Operating Lines")
        XCTAssertEqual(board.emptyReason?.title(in: .traditionalChinese), "暫無營運路線")
        XCTAssertEqual(board.emptyReason?.title(in: .japanese), "運行中の路線はありません")
        XCTAssertNotEqual(
            board.emptyReason?.detail(in: .japanese),
            board.emptyReason?.detail(in: .english)
        )
    }

    func testEmptyStateWhenLinesHaveNoUpcomingDepartures() throws {
        // Before any ticks advance, DemoWorld's lines have assigned trains
        // (activeLineCount > 0) but no train has started an active service yet.
        let world = DemoWorld.make(in: .english)
        let station = try central(in: world)
        let board = StationPIDSBoard(world: world, station: station, language: .english)

        XCTAssertTrue(board.isEmpty)
        XCTAssertGreaterThan(board.activeLineCount, 0)
        XCTAssertEqual(board.emptyReason, .noUpcomingDepartures)
        XCTAssertEqual(board.emptyReason?.title(in: .english), "No Upcoming Departures")
        XCTAssertEqual(board.emptyReason?.title(in: .traditionalChinese), "暫無近期發車班次")
        XCTAssertEqual(board.emptyReason?.title(in: .japanese), "発車予定の列車はありません")
        XCTAssertEqual(
            board.emptyReason?.detail(in: .japanese),
            "今後3時間にこの駅を発車する列車はありません。"
        )
    }

    func testUndispatchedFixedTimetableRunListsDeparturesAndExcludesTerminatingArrival() throws {
        var world = DemoWorld.make(in: .english)
        let line = try XCTUnwrap(world.lines.first)
        let now = world.clock.now.seconds
        let start = (now % GameTime.secondsPerDay) + 15 * 60
        let times = (0..<line.stops.count).map {
            LineRunTime(arrival: start + Int64($0) * 300, departure: start + Int64($0) * 300 + 30)
        }
        try world.setLineRuns(line.id, to: [LineRun(from: 0, to: line.stops.count - 1, times: times)])

        let firstStop = line.stops[0]
        let lastStop = line.stops[line.stops.count - 1]

        let originBoard = StationPIDSBoard(world: world, station: firstStop, language: .traditionalChinese)
        let entry = try XCTUnwrap(originBoard.entries.first { $0.line == line.id })
        XCTAssertNil(entry.train)
        XCTAssertEqual(entry.destination, lastStop)
        XCTAssertEqual(entry.status, .onTime)
        XCTAssertFalse(entry.trainTypeText.isEmpty)

        // The terminating stop has no departing service for this one-way run.
        let terminusBoard = StationPIDSBoard(world: world, station: lastStop, language: .traditionalChinese)
        XCTAssertFalse(terminusBoard.entries.contains { $0.line == line.id && $0.train == nil })
    }

    func testTrilingualStatusAndStaticLabelsHaveJapaneseTranslations() {
        let statuses: [StationPIDSBoard.Status] = [
            .boarding,
            .arriving,
            .onTime,
            .delayed(minutes: 4, trainAhead: false),
            .delayed(minutes: 7, trainAhead: true),
        ]
        for status in statuses {
            let en = status.badgeText(in: .english)
            let zh = status.badgeText(in: .traditionalChinese)
            let ja = status.badgeText(in: .japanese)
            XCTAssertFalse(en.isEmpty)
            XCTAssertFalse(zh.isEmpty)
            XCTAssertNotEqual(ja, en, "Japanese translation missing for status \(en)")
        }

        XCTAssertEqual(StationPIDSBoard.Status.onTime.badgeText(in: .traditionalChinese), "準點")
        XCTAssertEqual(StationPIDSBoard.Status.onTime.badgeText(in: .japanese), "定刻")
        XCTAssertEqual(StationPIDSBoard.Status.delayed(minutes: 3, trainAhead: false).badgeText(in: .traditionalChinese), "誤點 3 分")
        XCTAssertEqual(StationPIDSBoard.Status.delayed(minutes: 3, trainAhead: false).badgeText(in: .japanese), "3分遅れ")

        let labelGetters: [(DisplayLanguage) -> String] = [
            StationPIDSBoard.boardTitle(in:),
            StationPIDSBoard.openButtonTitle(in:),
            StationPIDSBoard.concourseSubtitle(in:),
            StationPIDSBoard.closeTitle(in:),
            StationPIDSBoard.departureColumnTitle(in:),
            StationPIDSBoard.lineColumnTitle(in:),
            StationPIDSBoard.destinationColumnTitle(in:),
            StationPIDSBoard.platformColumnTitle(in:),
            StationPIDSBoard.statusColumnTitle(in:),
        ]
        for getter in labelGetters {
            let en = getter(.english)
            let zh = getter(.traditionalChinese)
            let ja = getter(.japanese)
            XCTAssertFalse(en.isEmpty)
            XCTAssertFalse(zh.isEmpty)
            XCTAssertNotEqual(ja, en, "Japanese translation missing for label \(en)")
        }
    }

    func testEntryFormattingAndAccessibilitySummary() {
        let entry = StationPIDSBoard.Entry(
            id: "t1|0|2",
            departureTimeText: "08:15",
            scheduledTimeText: "08:12",
            secondsAway: 45,
            isBoarding: false,
            line: LineID(rawValue: 1),
            lineCode: "R",
            lineName: "Red Line",
            lineColor: nil,
            train: TrainID(rawValue: 1),
            trainName: "T101",
            trainType: nil,
            trainTypeText: "New Tze-Chiang",
            destination: StationID(rawValue: 2),
            destinationName: "Taipei",
            platformNumber: 2,
            status: .delayed(minutes: 3, trainAhead: false)
        )

        XCTAssertEqual(entry.countdownText(in: .english), "< 1 min")
        XCTAssertEqual(entry.countdownText(in: .traditionalChinese), "即將")
        XCTAssertEqual(entry.countdownText(in: .japanese), "まもなく")

        XCTAssertEqual(entry.platformText(in: .english), "Platform 2")
        XCTAssertEqual(entry.platformText(in: .traditionalChinese), "第 2 月台")
        XCTAssertEqual(entry.platformText(in: .japanese), "2番線")

        XCTAssertEqual(entry.destinationText(in: .english), "To Taipei")
        XCTAssertEqual(entry.destinationText(in: .traditionalChinese), "往 Taipei")
        XCTAssertEqual(entry.destinationText(in: .japanese), "Taipei行き")

        let summary = entry.accessibilitySummary(in: .traditionalChinese)
        XCTAssertTrue(summary.contains("08:15"))
        XCTAssertTrue(summary.contains("Red Line"))
        XCTAssertTrue(summary.contains("第 2 月台"))
        XCTAssertTrue(summary.contains("誤點 3 分"))
    }

    // MARK: - Decision 1090 (REF-NIGHT-BOARD-HUD)

    func testDisplayStyleToggleAndTrilingualLabels() {
        XCTAssertEqual(StationPIDSBoard.DisplayStyle.defaultStyle, .splitFlap)
        XCTAssertFalse(StationPIDSBoard.DisplayStyle.storageKey.isEmpty)
        XCTAssertEqual(StationPIDSBoard.DisplayStyle.splitFlap.toggled, .led)
        XCTAssertEqual(StationPIDSBoard.DisplayStyle.led.toggled, .splitFlap)

        for style in StationPIDSBoard.DisplayStyle.allCases {
            XCTAssertFalse(style.symbolName.isEmpty)
            let enTitle = style.title(in: .english)
            let zhTitle = style.title(in: .traditionalChinese)
            let jaTitle = style.title(in: .japanese)
            XCTAssertFalse(enTitle.isEmpty)
            XCTAssertFalse(zhTitle.isEmpty)
            XCTAssertFalse(jaTitle.isEmpty)
            XCTAssertNotEqual(jaTitle, enTitle, "Japanese translation missing for style \(enTitle)")

            let enSwitch = style.switchAccessibilityLabel(in: .english)
            let zhSwitch = style.switchAccessibilityLabel(in: .traditionalChinese)
            let jaSwitch = style.switchAccessibilityLabel(in: .japanese)
            XCTAssertFalse(enSwitch.isEmpty)
            XCTAssertFalse(zhSwitch.isEmpty)
            XCTAssertFalse(jaSwitch.isEmpty)
            XCTAssertNotEqual(jaSwitch, enSwitch, "Japanese translation missing for switch label \(enSwitch)")
        }

        let enNight = StationPIDSBoard.nightHighContrastBadgeTitle(in: .english)
        let zhNight = StationPIDSBoard.nightHighContrastBadgeTitle(in: .traditionalChinese)
        let jaNight = StationPIDSBoard.nightHighContrastBadgeTitle(in: .japanese)
        XCTAssertFalse(enNight.isEmpty)
        XCTAssertFalse(zhNight.isEmpty)
        XCTAssertFalse(jaNight.isEmpty)
        XCTAssertNotEqual(jaNight, enNight)
    }

    func testNightHighContrastAutoActivationMatchesDayNightCycle() {
        let noon = GameTime(seconds: 12 * 3_600)
        let lateNight = GameTime(seconds: 22 * 3_600)
        let noonNight = StationPIDSBoard.nightStrength(at: noon, place: .taipei)
        let lateNightStrength = StationPIDSBoard.nightStrength(at: lateNight, place: .taipei)

        XCTAssertLessThan(noonNight, StationPIDSBoard.nightThreshold)
        XCTAssertGreaterThanOrEqual(lateNightStrength, StationPIDSBoard.nightThreshold)

        let dayBoard = StationPIDSBoard(
            station: StationID(rawValue: 1),
            stationName: "Taipei",
            currentTimeText: "12:00",
            nightStrength: noonNight,
            activeLineCount: 1,
            entries: []
        )
        XCTAssertFalse(dayBoard.isNight)
        XCTAssertEqual(dayBoard.visualTheme(for: .led), .ledDay)
        XCTAssertFalse(dayBoard.visualTheme(for: .led).isDark)
        XCTAssertFalse(dayBoard.visualTheme(for: .led).isNightHighContrast)
        XCTAssertEqual(dayBoard.visualTheme(for: .splitFlap), .splitFlap)
        XCTAssertTrue(dayBoard.visualTheme(for: .splitFlap).isDark)
        XCTAssertFalse(dayBoard.visualTheme(for: .splitFlap).isNightHighContrast)

        let nightBoard = StationPIDSBoard(
            station: StationID(rawValue: 1),
            stationName: "Taipei",
            currentTimeText: "22:00",
            nightStrength: lateNightStrength,
            activeLineCount: 1,
            entries: []
        )
        XCTAssertTrue(nightBoard.isNight)
        XCTAssertEqual(nightBoard.visualTheme(for: .led), .ledNight)
        XCTAssertTrue(nightBoard.visualTheme(for: .led).isDark)
        XCTAssertTrue(nightBoard.visualTheme(for: .led).isNightHighContrast)
        XCTAssertEqual(nightBoard.visualTheme(for: .splitFlap), .splitFlap)

        // Exact threshold boundary check.
        let justBeforeNight = StationPIDSBoard(
            station: StationID(rawValue: 1),
            stationName: "Taipei",
            currentTimeText: "18:00",
            nightStrength: StationPIDSBoard.nightThreshold - 0.01,
            activeLineCount: 1,
            entries: []
        )
        let atNightThreshold = StationPIDSBoard(
            station: StationID(rawValue: 1),
            stationName: "Taipei",
            currentTimeText: "18:15",
            nightStrength: StationPIDSBoard.nightThreshold,
            activeLineCount: 1,
            entries: []
        )
        XCTAssertFalse(justBeforeNight.isNight)
        XCTAssertEqual(justBeforeNight.visualTheme(for: .led), .ledDay)
        XCTAssertTrue(atNightThreshold.isNight)
        XCTAssertEqual(atNightThreshold.visualTheme(for: .led), .ledNight)
    }

    func testPerSecondCountdownBoundariesAndClockWithSeconds() {
        func makeEntry(secondsAway: Int64, isBoarding: Bool = false) -> StationPIDSBoard.Entry {
            StationPIDSBoard.Entry(
                id: "e-\(secondsAway)-\(isBoarding)",
                departureTimeText: "21:30",
                secondsAway: secondsAway,
                isBoarding: isBoarding,
                line: LineID(rawValue: 1),
                lineCode: "T",
                lineName: "Western Main",
                trainTypeText: "Tze-Chiang",
                destination: StationID(rawValue: 2),
                destinationName: "Taichung",
                platformNumber: 3,
                status: isBoarding ? .boarding : (secondsAway < 60 ? .arriving : .onTime)
            )
        }

        let boarding = makeEntry(secondsAway: 0, isBoarding: true)
        XCTAssertEqual(boarding.countdownPhase, .boarding)
        XCTAssertTrue(boarding.countdownPhase.shouldPulse)
        XCTAssertEqual(boarding.liveCountdownText(in: .english), "Now")
        XCTAssertEqual(boarding.liveCountdownText(in: .traditionalChinese), "現在")

        let zero = makeEntry(secondsAway: 0)
        XCTAssertEqual(zero.countdownPhase, .imminent)
        XCTAssertTrue(zero.countdownPhase.shouldPulse)
        XCTAssertEqual(zero.liveCountdownText(in: .english), "Arriving")
        XCTAssertEqual(zero.liveCountdownText(in: .traditionalChinese), "即將進站")
        XCTAssertEqual(zero.liveCountdownText(in: .japanese), "まもなく到着")

        let negative = makeEntry(secondsAway: -10)
        XCTAssertEqual(negative.liveCountdownText(in: .traditionalChinese), "即將進站")

        let imminent = makeEntry(secondsAway: 45)
        XCTAssertEqual(imminent.countdownPhase, .imminent)
        XCTAssertTrue(imminent.countdownPhase.shouldPulse)
        XCTAssertEqual(imminent.liveCountdownText(in: .english), "00:45")
        XCTAssertEqual(imminent.liveCountdownText(in: .traditionalChinese), "00:45")

        let edge59 = makeEntry(secondsAway: 59)
        XCTAssertEqual(edge59.countdownPhase, .imminent)
        XCTAssertEqual(edge59.liveCountdownText(in: .english), "00:59")

        let edge60 = makeEntry(secondsAway: 60)
        XCTAssertEqual(edge60.countdownPhase, .approaching)
        XCTAssertFalse(edge60.countdownPhase.shouldPulse)
        XCTAssertEqual(edge60.liveCountdownText(in: .english), "01:00")

        let ninety = makeEntry(secondsAway: 90)
        XCTAssertEqual(ninety.countdownPhase, .approaching)
        XCTAssertEqual(ninety.liveCountdownText(in: .traditionalChinese), "01:30")

        let edge599 = makeEntry(secondsAway: 599)
        XCTAssertEqual(edge599.countdownPhase, .approaching)
        XCTAssertEqual(edge599.liveCountdownText(in: .english), "09:59")

        let edge600 = makeEntry(secondsAway: 600)
        XCTAssertEqual(edge600.countdownPhase, .scheduled)
        XCTAssertFalse(edge600.countdownPhase.shouldPulse)
        XCTAssertEqual(edge600.liveCountdownText(in: .english), "10 min")
        XCTAssertEqual(edge600.liveCountdownText(in: .traditionalChinese), "10 分")
        XCTAssertEqual(edge600.liveCountdownText(in: .japanese), "10分")

        XCTAssertEqual(StationPIDSBoard.clockWithSecondsText(for: GameTime(seconds: 5)), "00:00:05")
        XCTAssertEqual(StationPIDSBoard.clockWithSecondsText(for: GameTime(seconds: 8 * 3_600 + 15 * 60 + 30)), "08:15:30")
        XCTAssertEqual(StationPIDSBoard.clockWithSecondsText(for: GameTime(seconds: 23 * 3_600 + 59 * 60 + 59)), "23:59:59")
        XCTAssertEqual(StationPIDSBoard.clockWithSecondsText(for: GameTime(seconds: GameTime.secondsPerDay + 65)), "00:01:05")
    }
}
