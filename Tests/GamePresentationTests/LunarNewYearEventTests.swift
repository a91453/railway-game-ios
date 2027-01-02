@testable import GameCore
@testable import GamePresentation
import Foundation
import XCTest

/// Decision 2588: the Lunar New Year event, by the device's date: its days
/// and those of two real lantern festivals, its three missions, the badges
/// kept beside the saves, and what is said on each map.
final class LunarNewYearEventTests: XCTestCase {
    private var directory: URL!
    private let calendar = WinterEvent.calendar(in: TimeZone(identifier: "Asia/Taipei")!)
    private let maps: [Map3DScenicMapID?] = Map3DScenicMapID.allCases + [nil]

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("LunarNewYearEventTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    private func isOn(_ date: Date) -> Bool { LunarNewYearEvent.isOn(at: date, calendar: calendar) }

    private func records() -> LunarNewYearRecords {
        LunarNewYearRecords(file: directory.appendingPathComponent(LunarNewYearRecords.fileName))
    }

    /// Facts that meet all three missions.
    private var everything: LunarNewYearFacts {
        var facts = LunarNewYearFacts()
        facts.trainsOnTime = 3
        facts.stationsVisited = 5
        facts.minuteOfDay = 20 * 60
        facts.photographedLandmark = true
        return facts
    }

    // MARK: The days

    /// The table is GameCore's own first column, and so are the years round it.
    func testTheNewYearsAreGameCores() {
        for year in 2026...2058 {
            XCTAssertEqual(LunarNewYearEvent.newYearDay(ofYear: year), TaiwanHolidays.lunarDates(ofRealYear: Int64(year))[0], "\(year)")
        }
        XCTAssertEqual(LunarNewYearEvent.newYearDays, TaiwanHolidays.lunarDates.map { $0[0] })
        XCTAssertEqual(Int64(LunarNewYearEvent.firstTableYear), TaiwanHolidays.firstTableYear)
        for year in [1970, 2000, 2024, 2101, 2119, 2120, 2200] {
            XCTAssertEqual(LunarNewYearEvent.newYearDay(ofYear: year), TaiwanHolidays.lunarDates(ofRealYear: Int64(year))[0], "\(year)")
        }
    }

    /// New Year's Eve to the Lantern Festival, each year's own.
    func testTheEventIsNewYearsEveToTheLanternFestival() {
        let expected = [
            2027: "2/5–2/20", 2028: "1/25–2/9", 2029: "2/12–2/27", 2030: "2/2–2/17", 2031: "1/22–2/6", 2032: "2/10–2/25", 2033: "1/30–2/14",
            2034: "2/18–3/5", 2035: "2/7–2/22", 2036: "1/27–2/11", 2037: "2/14–3/1", 2038: "2/3–2/18", 2039: "1/23–2/7", 2040: "2/11–2/26",
            // The New Year on 1 February, its eve in January; and a leap year's.
            2041: "1/31–2/15", 2052: "1/31–2/15", 2053: "2/18–3/5", 2072: "2/18–3/4",
        ]
        for (year, text) in expected {
            XCTAssertEqual(LunarNewYearEvent.window(ofYear: year).periodText, text, "\(year)")
        }
        // Each is the sixteen days the calendar counts, the New Year the second.
        for year in 2025...2120 {
            let window = LunarNewYearEvent.window(ofYear: year), newYear = LunarNewYearEvent.newYearDay(ofYear: year)
            let first = date(year, newYear / 100, newYear % 100)
            for (days, mmdd) in [(-1, window.first), (14, window.last)] {
                let parts = calendar.dateComponents([.year, .month, .day], from: calendar.date(byAdding: .day, value: days, to: first)!)
                XCTAssertEqual([parts.year, parts.month, parts.day], [year, mmdd / 100, mmdd % 100], "\(year) \(days)")
            }
        }
    }

    func testTheEventOf2027RunsFrom5To20February() {
        XCTAssertFalse(isOn(date(2027, 2, 4)))
        XCTAssertFalse(isOn(date(2027, 2, 4, 23, 59, 59)))
        XCTAssertTrue(isOn(date(2027, 2, 5, 0, 0, 0)), "New Year's Eve")
        XCTAssertTrue(isOn(date(2027, 2, 20)), "the Lantern Festival")
        XCTAssertTrue(isOn(date(2027, 2, 20, 23, 59, 59)))
        XCTAssertFalse(isOn(date(2027, 2, 21, 0, 0, 0)))
        XCTAssertFalse(isOn(date(2027, 7, 15)))
        // At the player's own midnight: 07:00 on the 5th in Taipei is 23:00 on the 4th in London.
        let morning = date(2027, 2, 5, 7)
        XCTAssertFalse(LunarNewYearEvent.isOn(at: morning, calendar: WinterEvent.calendar(in: TimeZone(identifier: "UTC")!)))
        let finland = WinterEvent.calendar(in: TimeZone(identifier: "Europe/Helsinki")!)
        XCTAssertTrue(LunarNewYearEvent.isOn(at: morning, calendar: finland), "01:00 on the 5th in Finland")
        XCTAssertFalse(LunarNewYearEvent.isOn(at: date(2027, 2, 5, 5, 59, 59), calendar: finland))
        XCTAssertTrue(LunarNewYearEvent.isOn(at: date(2027, 2, 21, 5, 59, 59), calendar: finland))
    }

    /// In 2027 four days lie between the two; in 2028 they share seven, and
    /// neither puts the other off. Never the winter event.
    func testTheOpeningFestivalMayBeOnToo() {
        for (day, opening) in [(date(2027, 1, 31, 23, 59, 59), true), (date(2027, 2, 1, 0, 0), false), (date(2027, 2, 4, 23, 59, 59), false)] {
            XCTAssertEqual(OpeningEvent.isOn(at: day, calendar: calendar), opening)
            XCTAssertFalse(isOn(day))
        }
        XCTAssertFalse(isOn(date(2028, 1, 24, 23, 59, 59)))
        for day in 25...31 {
            XCTAssertTrue(isOn(date(2028, 1, day)) && OpeningEvent.isOn(at: date(2028, 1, day), calendar: calendar), "1/\(day)")
        }
        XCTAssertTrue(isOn(date(2028, 2, 1)) && !OpeningEvent.isOn(at: date(2028, 2, 1), calendar: calendar))
        XCTAssertEqual(
            (2027...2058).filter { LunarNewYearEvent.window(ofYear: $0).first <= 131 },
            [2028, 2031, 2033, 2036, 2039, 2041, 2042, 2044, 2047, 2050, 2052, 2055, 2058]
        )
        for year in 2025...2120 {
            XCTAssertFalse(WinterEvent.isOn(at: date(year, 1, LunarNewYearEvent.window(ofYear: year).first % 100), calendar: calendar)
                && LunarNewYearEvent.window(ofYear: year).first < 200, "\(year)")
        }
    }

    func testTheDecorationsFollowTheEventAndTheSwitch() {
        XCTAssertTrue(LunarNewYearEvent.showsDecorations(at: date(2027, 2, 10), switchedOn: true, calendar: calendar))
        XCTAssertFalse(LunarNewYearEvent.showsDecorations(at: date(2027, 2, 10), switchedOn: false, calendar: calendar))
        XCTAssertFalse(LunarNewYearEvent.showsDecorations(at: date(2027, 2, 21), switchedOn: true, calendar: calendar))
    }

    /// Each lantern festival on its own map, on its own days, in 2027 alone.
    func testTheLanternFestivalsOf2027() {
        func on(_ date: Date, _ map: Map3DScenicMapID?) -> LanternFestival? { LanternFestival.on(at: date, map: map, calendar: calendar) }
        for (day, isOn) in [
            (date(2027, 2, 19, 23, 59, 59), false), (date(2027, 2, 20, 0, 0), true), (date(2027, 3, 1), true),
            (date(2027, 3, 7, 23, 59, 59), true), (date(2027, 3, 8, 0, 0), false), (date(2028, 2, 25), false),
        ] {
            XCTAssertEqual(on(day, .taiwan), isOn ? .taiwan2027 : nil, "\(day)")
        }
        for (day, isOn) in [
            (date(2027, 2, 4, 23, 59, 59), false), (date(2027, 2, 5, 0, 0), true), (date(2027, 2, 21, 23, 59, 59), true),
            (date(2027, 2, 22, 0, 0), false), (date(2028, 2, 5), false),
        ] {
            XCTAssertEqual(on(day, .fukuoka), isOn ? .nagasaki2027 : nil, "\(day)")
        }
        for map in [Map3DScenicMapID.hongKong, .kansai, .rovaniemi, nil] { XCTAssertNil(on(date(2027, 2, 20), map)) }
        XCTAssertEqual(LanternFestival.taiwan2027.window.periodText, "2/20–3/7")
        XCTAssertEqual(LanternFestival.nagasaki2027.window.periodText, "2/5–2/21")
        XCTAssertTrue(Map3DLandmarkRegistry.landmarks.contains { $0.id == LanternFestival.taiwan2027.landmarkID }, "the station is on the map")
        XCTAssertNotNil(LanternFestival.taiwan2027.card)
        XCTAssertNil(LanternFestival.nagasaki2027.card)
    }

    // MARK: The missions

    func testWhatEachMissionAsks() {
        XCTAssertEqual(LunarNewYearMission.allCases.map(\.id), ["homeward", "lantern", "wander"])
        func met(_ change: (inout LunarNewYearFacts) -> Void) -> [LunarNewYearMission] {
            var facts = LunarNewYearFacts()
            change(&facts)
            return LunarNewYearMission.allCases.filter { $0.isMet(by: facts) }
        }
        XCTAssertEqual(met { _ in }, [])
        XCTAssertEqual(met { $0.trainsOnTime = 2 }, [])
        XCTAssertEqual(met { $0.trainsOnTime = 3 }, [.homeward])
        XCTAssertEqual(met { $0.stationsVisited = 4 }, [])
        XCTAssertEqual(met { $0.stationsVisited = 5 }, [.wander])
        // A landmark by day, and the night alone, are not enough.
        for (minute, isNight) in [(0, true), (359, true), (360, false), (720, false), (1_079, false), (1_080, true), (1_439, true)] {
            XCTAssertEqual(met { $0.photographedLandmark = true; $0.minuteOfDay = minute }, isNight ? [.lantern] : [], "\(minute)")
            XCTAssertEqual(met { $0.minuteOfDay = minute }, [])
        }
        XCTAssertEqual(met { $0 = everything }, LunarNewYearMission.allCases)
    }

    func testHowFarAMissionHasCome() throws {
        var facts = LunarNewYearFacts()
        facts.trainsOnTime = 2
        facts.stationsVisited = 12
        let homeward = try XCTUnwrap(LunarNewYearMission.homeward.progress(of: facts))
        XCTAssertTrue(homeward == (2, 3))
        let wander = try XCTUnwrap(LunarNewYearMission.wander.progress(of: facts))
        XCTAssertTrue(wander == (5, 5), "no more than it asks for")
        XCTAssertNil(LunarNewYearMission.lantern.progress(of: facts))
    }

    func testTheTimeOfDayIsTheGames() {
        let day = GameTime.secondsPerDay
        XCTAssertEqual(LunarNewYearFacts.minuteOfDay(atSecond: 0), 0)
        XCTAssertEqual(LunarNewYearFacts.minuteOfDay(atSecond: 3 * day + 18 * 3_600 - 1), 1_079)
        XCTAssertEqual(LunarNewYearFacts.minuteOfDay(atSecond: 3 * day + 18 * 3_600), 1_080)
        XCTAssertEqual(LunarNewYearFacts.minuteOfDay(atSecond: -1), 1_439)
    }

    /// The trains on time are counted as the opening festival looks for one,
    /// and no further than asked.
    func testTheTrainsOnTimeAreThoseInServiceOnALine() throws {
        XCTAssertEqual(LunarNewYearFacts(world: .newGame(), railways: nil).trainsOnTime, 0)
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 60)
        let assigned = Set(world.lines.flatMap(\.assignedTrains))
        let onTime = world.trains.filter {
            assigned.contains($0.id) && $0.position != nil && (world.lateness(of: $0.id).map { $0 <= CompanyFigures.onTimeSeconds } ?? false)
        }
        XCTAssertGreaterThan(onTime.count, 0)
        XCTAssertEqual(LunarNewYearFacts.trainsOnTime(in: world, upTo: 100), Int64(onTime.count))
        XCTAssertEqual(LunarNewYearFacts.trainsOnTime(in: world, upTo: 0), 0)
        XCTAssertEqual(OpeningFacts.hasLineOnTime(in: world), LunarNewYearFacts.trainsOnTime(in: world, upTo: 1) == 1)
        for train in assigned { try world.unassignTrain(train) }
        XCTAssertEqual(LunarNewYearFacts.trainsOnTime(in: world, upTo: 100), 0, "no line's")
    }

    /// The stations of a map of no real place count themselves; on a real
    /// one only the real ones do, once the real railways are read.
    func testTheStationsVisitedAreYesterdays() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        XCTAssertEqual(LunarNewYearFacts.stationsVisited(in: world, railways: nil), 0, "nobody yesterday")
        try world.advance(ticks: 2 * 1_440)
        let served = StationStamps.served(in: world).count
        XCTAssertGreaterThan(served, 0)
        XCTAssertEqual(LunarNewYearFacts.stationsVisited(in: world, railways: nil), Int64(served))

        let taipei = try BundledRealData.station("臺北", in: "tra_sched")
        let real = GameWorld.newGame(anchor: try XCTUnwrap(taipei.anchor))
        XCTAssertEqual(LunarNewYearFacts.stationsVisited(in: real, railways: nil), 0)
        XCTAssertEqual(LunarNewYearFacts.stationsVisited(in: real, railways: try BundledRealData.railways()), 0)
    }

    // MARK: The badges

    /// Every badge met comes at once, only during the event, once a year.
    func testBadgesAreEarnedDuringTheEventOnceAYear() throws {
        var kept = records()
        XCTAssertEqual(kept.earned, [:], "no file, none earned")
        for day in [date(2027, 2, 4, 23, 59, 59), date(2027, 2, 21, 0, 0)] {
            XCTAssertEqual(kept.earn(meeting: everything, at: day, calendar: calendar), [])
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.file.path))
        var facts = LunarNewYearFacts()
        facts.trainsOnTime = 3
        XCTAssertEqual(kept.earn(meeting: facts, at: date(2027, 2, 5, 0, 0), calendar: calendar), [.homeward])
        XCTAssertFalse(kept.hasAllBadges(year: 2027))
        XCTAssertEqual(kept.earn(meeting: everything, at: date(2027, 2, 6), calendar: calendar), [.lantern, .wander], "the first not again")
        XCTAssertTrue(kept.hasAllBadges(year: 2027))
        XCTAssertEqual(kept.earn(meeting: everything, at: date(2027, 2, 7), calendar: calendar), [])
        XCTAssertEqual(records().earned, [
            "2027.homeward": date(2027, 2, 5, 0, 0), "2027.lantern": date(2027, 2, 6), "2027.wander": date(2027, 2, 6),
        ], "read back")
        // The next year starts again, and keeps this one's.
        XCTAssertEqual(kept.badges(year: 2028), [])
        XCTAssertEqual(kept.earn(meeting: everything, at: date(2028, 1, 25), calendar: calendar), LunarNewYearMission.allCases)
        XCTAssertEqual(records().badges(year: 2027), LunarNewYearMission.allCases)
        XCTAssertEqual(records().earned.count, 6)
    }

    /// What the file holds, for good.
    func testTheFileAsItIsWritten() throws {
        var kept = records()
        _ = kept.earn(meeting: everything, at: date(2027, 2, 5, 8), calendar: calendar)
        XCTAssertEqual(
            try String(contentsOf: kept.file, encoding: .utf8),
            #"{"earned":{"2027.homeward":823478400,"2027.lantern":823478400,"2027.wander":823478400},"version":1}"#
        )
        XCTAssertEqual(kept.file.lastPathComponent, "lunar-new-year.data")
    }

    func testADamagedFileIsMovedAsideNotLost() throws {
        for damaged in ["not json", "", "[]", #"{"version":1}"#, #"{"version":1,"earned":{"2027.wander":"x"}}"#] {
            let file = directory.appendingPathComponent(LunarNewYearRecords.fileName)
            try Data(damaged.utf8).write(to: file)
            var kept = records()
            XCTAssertEqual(kept.earned, [:], damaged)
            var facts = LunarNewYearFacts()
            facts.stationsVisited = 5
            XCTAssertEqual(kept.earn(meeting: facts, at: date(2027, 2, 9), calendar: calendar), [.wander], damaged)
            XCTAssertEqual(try String(contentsOf: file.appendingPathExtension("damaged"), encoding: .utf8), damaged)
            XCTAssertEqual(records().badges(year: 2027), [.wander], damaged)
        }
    }

    func testANewerVersionsFileIsNeverWrittenOver() throws {
        let file = directory.appendingPathComponent(LunarNewYearRecords.fileName)
        let newer = #"{"version":2,"earned":{"2027.wander":5}}"#
        try Data(newer.utf8).write(to: file)
        var kept = records()
        XCTAssertEqual(kept.earned, [:])
        XCTAssertEqual(kept.earn(meeting: everything, at: date(2027, 2, 9), calendar: calendar), LunarNewYearMission.allCases)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("damaged").path))
    }

    func testWhatWasWrittenMeanwhileIsKeptWithTheEarlierDate() {
        var stale = records(), other = records()
        var facts = LunarNewYearFacts()
        facts.trainsOnTime = 3
        _ = other.earn(meeting: facts, at: date(2027, 2, 6), calendar: calendar)
        _ = stale.earn(meeting: everything, at: date(2027, 2, 8), calendar: calendar)
        XCTAssertEqual(stale.earned["2027.homeward"], date(2027, 2, 6))
        XCTAssertEqual(records().earned, stale.earned)
    }

    /// 28 January 2028, both on: one photo by night is a badge of each, each
    /// in its own file, and neither touches the other's.
    func testBothEventsKeepTheirOwn() {
        var opening = OpeningEventRecords(file: directory.appendingPathComponent(OpeningEventRecords.fileName))
        var kept = records()
        let now = date(2028, 1, 28)
        var photo = OpeningFacts(), night = LunarNewYearFacts()
        photo.deed = .photographedLandmark
        night.photographedLandmark = true
        night.minuteOfDay = 19 * 60
        XCTAssertEqual(opening.earn(meeting: photo, at: now, calendar: calendar).map(\.id), ["stamps"])
        XCTAssertEqual(kept.earn(meeting: night, at: now, calendar: calendar), [.lantern])
        XCTAssertNotEqual(opening.file, kept.file)
        XCTAssertEqual(OpeningEventRecords(file: opening.file).earned, ["stamps": now])
        XCTAssertEqual(records().earned, ["2028.lantern": now])
    }

    // MARK: The station master

    private func opening(_ date: Date, told: String? = nil, openingTold: String? = nil, lastToldDay: String? = nil, map: Map3DScenicMapID? = .taiwan)
        -> LunarNewYearStationMaster.Opening? {
        LunarNewYearStationMaster.opening(at: date, told: told, openingTold: openingTold, lastToldDay: lastToldDay, map: map, calendar: calendar)
    }

    func testTheEventIsToldOfOnceAYear() throws {
        XCTAssertNil(opening(date(2027, 2, 4)))
        let told = try XCTUnwrap(opening(date(2027, 2, 5)))
        XCTAssertEqual(told.year, "2027")
        XCTAssertEqual(told.day, "2027-2-5")
        XCTAssertNil(opening(date(2027, 2, 6), told: told.year))
        XCTAssertNotNil(opening(date(2028, 2, 3), told: told.year))
        XCTAssertNil(opening(date(2027, 2, 21)))
    }

    /// While both are on, one a day: the opening festival's first.
    func testOnDaysOfBothTheStationMasterTellsOfOne() throws {
        let first = date(2028, 1, 25)
        XCTAssertNotNil(OpeningStationMaster.announcement(at: first, told: nil, calendar: calendar))
        XCTAssertNil(opening(first), "the opening festival's first")
        let today = LunarNewYearStationMaster.dayKey(at: first, calendar: calendar)
        XCTAssertNil(opening(date(2028, 1, 25, 23), openingTold: "2028", lastToldDay: today), "told of one today")
        XCTAssertEqual(opening(date(2028, 1, 26, 0, 0), openingTold: "2028", lastToldDay: today)?.year, "2028", "the next day")
        XCTAssertNotNil(opening(first, openingTold: "2028", lastToldDay: "2028-1-7"), "told of weeks ago")
        XCTAssertNotNil(opening(date(2028, 2, 1), openingTold: nil), "the opening festival is over")
    }

    /// The day the event ends, and the month, are the year's own.
    func testTheOpeningOfAnotherYear() throws {
        func words(_ date: Date, _ map: Map3DScenicMapID?) throws -> GarageTrainStories.Trilingual {
            try XCTUnwrap(opening(date, openingTold: "2028", map: map)).words
        }
        XCTAssertEqual(try words(date(2028, 1, 26), .hongKong), .init(
            "Everyone is heading home for the New Year. Three small things until 9 February, no hurry.",
            "大家要回家過年了。2 月 9 日前有三件小事，慢慢來。", "みんなが里帰りする季節です。2月9日まで、小さなお願いが3つ。ごゆっくり。"
        ))
        XCTAssertEqual(try words(date(2028, 1, 26), .fukuoka), .init(
            "It is still cold out. Three small things until 9 February, no hurry.",
            "外面還很冷。2 月 9 日前有三件小事，慢慢來。", "まだ寒い日が続きます。2月9日まで、小さなお願いが3つ。ごゆっくり。"
        ), "not February yet, and no dates for Nagasaki's lanterns")
        XCTAssertEqual(try words(date(2034, 2, 20), .kansai).english, "It is February, and still cold out. Three small things until 5 March, no hurry.")
        XCTAssertEqual(try words(date(2034, 3, 1), .kansai).chinese, "外面還很冷。3 月 5 日前有三件小事，慢慢來。")
    }

    /// Five maps, two voices: no New Year on those of Japan and Finland, nor
    /// where there is no real place; Nagasaki's lanterns on Kyushu's alone.
    func testEachMapHasItsOwnWords() throws {
        XCTAssertEqual(maps.map(LunarNewYearVoice.init(map:)), [.homecoming, .homecoming, .february, .february, .february, .february])
        XCTAssertEqual(Map3DScenicMapID.allCases, [.taiwan, .hongKong, .fukuoka, .kansai, .rovaniemi])
        let newYear = ["New Year", "Lunar", "Lantern Festival", "新春", "新年", "過年", "年貨", "元宵", "農曆", "春節", "返鄉", "回家", "正月", "里帰り", "旧正月"]
        for map in maps {
            var said = [LunarNewYearVoice(map: map).title, try XCTUnwrap(opening(date(2027, 2, 5), map: map)).words]
            said += try [2, 1, 0].map { try XCTUnwrap(LunarNewYearStationMaster.word(missionsLeft: $0, map: map)) }
            for language in DisplayLanguage.allCases {
                let text = said.map { $0.text(in: language) }.joined(separator: "\n")
                let isNeutral = LunarNewYearVoice(map: map) == .february
                XCTAssertEqual(newYear.contains { text.contains($0) }, !isNeutral, "\(String(describing: map)) \(language)")
                let nagasaki = ["Nagasaki", "長崎"].contains { text.contains($0) }
                let lanterns = ["lanterns", "燈籠", "ランタン"].contains { text.contains($0) }
                XCTAssertEqual([nagasaki, lanterns], map == .fukuoka ? [true, true] : [false, false], "\(String(describing: map)) \(language)")
            }
            XCTAssertNil(LunarNewYearStationMaster.word(missionsLeft: 3, map: map), "nothing done, nothing to say")
        }
    }

    // MARK: The words

    /// The copy as approved: key, where it is said, Chinese, English,
    /// Japanese. `{mission}` and `{badge}` are the first mission's here.
    /// The Kotlin test reads these lines too: keep them one a line.
    static let approvedCopy = """
    lny.title|twhk|新春返鄉|Homeward for the New Year|新春の里帰り
    lny.title|jpfi|二月的小旅行|A Little February Journey|二月のちいさな旅
    lny.period|all|2/5–2/20|2/5–2/20|2/5–2/20
    lny.master.open|twhk|大家要回家過年了。2 月 20 日前有三件小事，慢慢來。|Everyone is heading home for the New Year. Three small things until 20 February, no hurry.|みんなが里帰りする季節です。2月20日まで、小さなお願いが3つ。ごゆっくり。
    lny.master.open|jpfi|二月了，外面還很冷。2 月 20 日前有三件小事，慢慢來。|It is February, and still cold out. Three small things until 20 February, no hurry.|2月になりました。まだ寒い日が続きます。2月20日まで、小さなお願いが3つ。ごゆっくり。
    lny.master.open.nagasaki|fukuoka|這些天長崎的街上掛滿了燈籠，出門走走也很好。|Nagasaki's streets are hung with lanterns these days. A good time for a walk.|この時期、長崎の街はランタンでいっぱい。散歩にもいい季節です。
    lny.master.mid.2|twhk|車站裡提著年貨的人變多了。還有兩件小事，想做再做。|More people are carrying New Year shopping through the stations. Two small things left, whenever you like.|駅には正月の買い物袋を持った人が増えてきました。残りは2つ。気が向いたときにどうぞ。
    lny.master.mid.1|twhk|只剩一件小事了，不急，過完年也還有幾天。|Just one small thing left. No rush, there are a few days after New Year too.|残りはひとつだけ。急がなくて大丈夫、お正月のあとも少しあります。
    lny.master.mid.2|jpfi|月台上的風還是很冷。還有兩件小事，想做再做。|The wind on the platforms is still cold. Two small things left, whenever you like.|ホームの風はまだ冷たいですね。残りは2つ。気が向いたときにどうぞ。
    lny.master.mid.1|jpfi|只剩一件小事了，不急。|Just one small thing left. No rush.|残りはひとつだけ。急がなくて大丈夫です。
    lny.master.done|twhk|三件都做完了，謝謝你把大家平安送回家。元宵那晚，記得抬頭看看燈。|All three done. Thank you for getting everyone home safely. On the night of the Lantern Festival, look up at the lights.|3つとも完了です。みんなを無事に家まで送ってくれて、ありがとう。元宵の夜は、灯りを見上げてみてください。
    lny.master.done|jpfi|三件都做完了，謝謝你。天氣再冷，車還是準時來。|All three done. Thank you. However cold it gets, the trains still come on time.|3つとも完了です。ありがとう。どんなに寒くても、列車は時間どおりに来ます。
    lny.m1.title|all|送大家回家|Bring Everyone Home|みんなを家へ
    lny.m1.how|all|讓 3 班列車同時準點行駛。|Have 3 trains running on time at once.|3本の列車を同時に定時で走らせる。
    lny.m1.badge|all|返鄉列車長|Homeward Conductor|里帰りの車掌
    lny.m1.cheer|all|每一班都準點，回家的路就近了一點。|Every train on time, and the way home feels a little shorter.|どの列車も定時。家までの道が、少し近くなりました。
    lny.m2.title|all|入夜的燈|Lights After Dark|夜の灯り
    lny.m2.how|all|在遊戲時間晚上 6 點到早上 6 點之間，在 3D 地圖拍下一座地標。|Between 6 pm and 6 am game time, take a photo of a landmark on the 3D map.|ゲーム内の夜6時から朝6時のあいだに、3Dマップでランドマークを1つ撮る。
    lny.m2.badge|all|提燈的人|Lantern Bearer|灯りを持つ人
    lny.m2.cheer|all|夜裡的站前也有人在等車，燈亮著，大家就找得到路。|Someone is always waiting at the station at night. With the lights on, everyone finds the way.|夜の駅前にも列車を待つ人がいます。灯りがあれば、みんな道に迷いません。
    lny.m3.title|all|五站走春|Five Stations to Visit|5つの駅めぐり
    lny.m3.how|all|讓 5 座真實的車站一天內都有乘客上下車。|Have passengers get on or off at 5 real stations in one day.|実在する5つの駅で、1日のうちに乗り降りがあるようにする。
    lny.m3.badge|all|走春的人|New Year Wanderer|新春のそぞろ歩き
    lny.m3.cheer|all|五座車站都有人來來去去，這趟走春很熱鬧。|People coming and going at five stations. A lively start to the year.|5つの駅に人の行き来があります。にぎやかな年の始まりです。
    lny.news.badge|twhk|新春返鄉：完成「{mission}」，獲得徽章「{badge}」。|Homeward for the New Year: {mission} done. Badge earned: {badge}.|新春の里帰り：「{mission}」達成。バッジ「{badge}」を獲得しました。
    lny.news.badge|jpfi|二月的小旅行：完成「{mission}」，獲得徽章「{badge}」。|A Little February Journey: {mission} done. Badge earned: {badge}.|二月のちいさな旅：「{mission}」達成。バッジ「{badge}」を獲得しました。
    lny.footer|all|三件事不分先後。徽章留在這台裝置上，每一局都看得到。|Do them in any order. Badges stay on this device, in every game.|どの順番でもかまいません。バッジはこの端末に残り、どのゲームでも見られます。
    lantern.banner.title|taiwan|2027 台灣燈會在苗栗|The 2027 Taiwan Lantern Festival is in Miaoli|2027年の台湾ランタンフェスティバルは苗栗で
    lantern.banner.sub|taiwan|2 月 20 日到 3 月 7 日，燈會就在苗栗的高鐵站旁邊。有路線經過那裡的話，晚上去看看車站。|From 20 February to 7 March, the lanterns are right beside Miaoli's high-speed station. If a line of yours goes there, have a look at the station at night.|2月20日から3月7日まで、ランタンは苗栗の高速鉄道駅のすぐそば。路線が通っていたら、夜の駅をのぞいてみてください。
    lantern.photo.hint|taiwan|從站前往車站拍，把白色的遮陽百葉和月台的長屋頂放進同一張。入夜後月台的柱子會亮燈。|Shoot from the front of the station, with the white sun louvres and the platforms' long roofs in one frame. After dark the platform columns light up.|駅前から、白い日よけルーバーとホームの長い屋根を1枚に収めて。夜になるとホームの柱に灯りがともります。
    lantern.postcard.title|taiwan|苗栗的高鐵站・燈會季|Miaoli's High-Speed Station in Lantern Season|苗栗の高速鉄道駅・ランタンの季節
    lantern.postcard.desc|taiwan|2027 年的台灣燈會在這座車站旁舉行，2 月 20 日晚上點燈，到 3 月 7 日。|The 2027 Taiwan Lantern Festival is held beside this station, lit on the evening of 20 February and running until 7 March.|2027年の台湾ランタンフェスティバルはこの駅のそばで開催。2月20日の夜に点灯、3月7日まで。
    """

    private func said(_ key: String, _ branch: String) throws -> (DisplayLanguage) -> String {
        let map: Map3DScenicMapID = branch == "jpfi" ? .rovaniemi : .taiwan
        let voice = LunarNewYearVoice(map: map)
        let card = try XCTUnwrap(LanternFestival.taiwan2027.card)
        func mission(_ part: Substring) throws -> LunarNewYearMission {
            LunarNewYearMission.allCases[try XCTUnwrap(Int(part.dropFirst())) - 1]
        }
        let parts = key.split(separator: ".")
        switch key {
        case "lny.title": return voice.title.text(in:)
        case "lny.period": return { _ in LunarNewYearEvent.window(ofYear: 2027).periodText }
        case "lny.master.open": return try XCTUnwrap(opening(date(2027, 2, 5), map: map)).words.text(in:)
        case "lny.master.open.nagasaki":
            let without = try XCTUnwrap(opening(date(2027, 2, 5), map: .kansai)).words
            let with = try XCTUnwrap(opening(date(2027, 2, 5), map: .fukuoka)).words
            return { language in
                XCTAssertTrue(with.text(in: language).hasPrefix(without.text(in: language)))
                return with.text(in: language).dropFirst(without.text(in: language).count).trimmingCharacters(in: .whitespaces)
            }
        case "lny.master.mid.2": return try XCTUnwrap(LunarNewYearStationMaster.word(missionsLeft: 2, map: map)).text(in:)
        case "lny.master.mid.1": return try XCTUnwrap(LunarNewYearStationMaster.word(missionsLeft: 1, map: map)).text(in:)
        case "lny.master.done": return try XCTUnwrap(LunarNewYearStationMaster.word(missionsLeft: 0, map: map)).text(in:)
        case "lny.news.badge": return { voice.news(of: .homeward, in: $0) }
        case "lny.footer": return LunarNewYearMission.footer.text(in:)
        case "lantern.banner.title": return card.title.text(in:)
        case "lantern.banner.sub": return card.detail.text(in:)
        case "lantern.photo.hint": return card.photoHint.text(in:)
        case "lantern.postcard.title": return card.postcardTitle.text(in:)
        case "lantern.postcard.desc": return card.postcardDetail.text(in:)
        default: break
        }
        switch parts.last {
        case "title": return try mission(parts[1]).title.text(in:)
        case "how": return try mission(parts[1]).how.text(in:)
        case "badge": return try mission(parts[1]).badge.text(in:)
        case "cheer": return try mission(parts[1]).cheer.text(in:)
        default: throw CocoaError(.coderValueNotFound, userInfo: [NSLocalizedDescriptionKey: "no words for \(key)"])
        }
    }

    func testTheWordsAreTheCopyInEveryLanguage() throws {
        let rows = Self.approvedCopy.split(separator: "\n").map { $0.split(separator: "|").map(String.init) }
        XCTAssertEqual(rows.count, 32)
        for row in rows {
            XCTAssertEqual(row.count, 5, row[0])
            let words = try said(row[0], row[1])
            for (language, text) in zip([DisplayLanguage.traditionalChinese, .english, .japanese], row[2...]) {
                let mission = LunarNewYearMission.homeward
                let expected = text.replacingOccurrences(of: "{mission}", with: mission.title.text(in: language))
                    .replacingOccurrences(of: "{badge}", with: mission.badge.text(in: language))
                XCTAssertEqual(words(language), expected, "\(row[0]) \(row[1]) \(language)")
            }
        }
    }

    /// App Review Guideline 2.3.10 and the rules for the words players read:
    /// no other platform, no operator's name, nothing of the game's insides.
    func testTheWordsNameNothingTheyShouldNot() {
        let forbidden = ["android", "安卓", "アンドロイド", "google", "play store", "thsr", "台灣高鐵", "台湾高速鉄道", "gamecore", "tick", "紅包", "抽籤", "限時", "hurry up"]
        let text = Self.approvedCopy.lowercased()
        for word in forbidden { XCTAssertFalse(text.contains(word), word) }
    }
}
