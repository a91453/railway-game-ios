import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1618: decision 1591's seasonal specials in the sights panel
/// (``SeasonalTourismBoard``, ``SeasonalTourismCard``,
/// ``GameSession/seasonalTourismBoard``) and the panel's source.
@MainActor
final class SeasonalTourismPanelTests: XCTestCase {
    private typealias Engine = SeasonalTourismSpecialEngine
    private typealias Spec = SeasonalTourismSpecialSpec

    private static let languages: [DisplayLanguage] = [.english, .traditionalChinese, .japanese]

    private static let pingxi = ["瑞芳", "十分", "平溪", "菁桐"]

    // MARK: - The board

    func testTheMapsCountryComesFirstAndTheOtherIsFoldedAway() {
        let opened = ["Ruifang", "十分", "平溪", "名鉄名古屋", "神宮前", "中部國際空港"]
        for month in 1...12 {
            let all = Engine.board(inMonth: month, openedStationNames: opened)
            let japan = SeasonalTourismBoard(month: month, openedStationNames: opened, mapRegion: .japan)
            XCTAssertEqual(japan.month, month)
            XCTAssertTrue(japan.featured.allSatisfy { $0.spec.region == .japan }, "\(month)")
            XCTAssertTrue(japan.elsewhere.allSatisfy { $0.spec.region != .japan }, "\(month)")
            XCTAssertEqual(japan.featured.map(\.id), all.filter { $0.spec.region == .japan }.map(\.id), "the board's order kept")
            XCTAssertEqual(japan.elsewhere.map(\.id), all.filter { $0.spec.region != .japan }.map(\.id), "the board's order kept")
            XCTAssertEqual(Set(japan.statuses.map(\.id)), Set(all.map(\.id)), "nothing lost or added")
            XCTAssertEqual(japan.statuses.prefix(japan.featured.count).map(\.id), japan.featured.map(\.id))

            let taiwan = SeasonalTourismBoard(month: month, openedStationNames: opened, mapRegion: .taiwan)
            XCTAssertTrue(taiwan.featured.allSatisfy { $0.spec.region == .taiwan })
            XCTAssertTrue(taiwan.featured.contains { $0.id == "tw-blue-train-south-link" }, "the Blue Train runs all year")
            XCTAssertNil(taiwan.emptyText(in: .english))

            let anywhere = SeasonalTourismBoard(month: month, openedStationNames: opened, mapRegion: nil)
            XCTAssertEqual(anywhere.featured, all, "no country of its own: the whole board")
            XCTAssertEqual(anywhere.elsewhere, [])
            XCTAssertNil(anywhere.emptyText(in: .english))
        }
        // The month wraps as the engine's does.
        XCTAssertEqual(SeasonalTourismBoard(month: 13, openedStationNames: [], mapRegion: nil).month, 1)
        XCTAssertEqual(SeasonalTourismBoard(month: 0, openedStationNames: [], mapRegion: nil).month, 12)
    }

    func testTheMapsCountryIsReadFromItsAnchor() throws {
        XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: .taiwan), .taiwan)
        XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: .kyushu), .japan)
        XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: .kansai), .japan)
        XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: .hongKong), .hongKong)
        XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: .rovaniemi), .rovaniemi)
        XCTAssertNil(SeasonalTourismBoard.mapRegion(of: nil))

        let places: [(String, Int64, Int64, SeasonalTourismRegion?)] = [
            ("Taipei", 250_478_000, 1_215_170_000, .taiwan),
            ("Fukuoka", 335_904_000, 1_304_017_000, .japan),
            ("Osaka", 346_937_000, 1_355_022_000, .japan),
            ("Nagoya", 351_706_000, 1_368_816_000, .japan),
            ("Hong Kong", 223_193_000, 1_141_694_000, .hongKong),
            ("Rovaniemi", 665_039_000, 257_294_000, .rovaniemi),
        ]
        for (name, latitude, longitude, region) in places {
            var world = try world()
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: latitude, longitude: longitude)))
            XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: world), region, name)
            XCTAssertEqual(SeasonalTourismBoard(world: world).mapRegion, region, name)
        }
        XCTAssertNil(SeasonalTourismBoard.mapRegion(of: try world()), "a blank map")
    }

    func testACountryWithNothingThisMonthOrNextSaysSo() {
        let taiwanOnly = Spec.catalog.filter { $0.region == .taiwan }
        let board = SeasonalTourismBoard(month: 4, openedStationNames: [], mapRegion: .japan, catalog: taiwanOnly)
        XCTAssertEqual(board.featured, [])
        XCTAssertFalse(board.elsewhere.isEmpty)
        XCTAssertEqual(board.emptyText(in: .traditionalChinese), "日本本月與下月沒有季節觀光列車。")
        XCTAssertEqual(board.emptyText(in: .english), "No seasonal specials in Japan this month or next.")
        XCTAssertEqual(board.emptyText(in: .japanese), "日本では今月と来月、季節の観光臨時列車がありません。")
        XCTAssertEqual(board.elsewhereTitle(in: .traditionalChinese), "其他地區（\(board.elsewhere.count)）")

        let none = SeasonalTourismBoard(month: 4, openedStationNames: [], mapRegion: nil, catalog: [])
        XCTAssertEqual(none.statuses, [])
        XCTAssertEqual(none.emptyText(in: .english), "No seasonal specials this month or next.")
        XCTAssertEqual(none.featuredCards(in: .english), [])
        XCTAssertEqual(none.elsewhereCards(in: .english), [])
    }

    // MARK: - The cards

    func testACardsLinesFollowTheMonthAndTheStationsOpened() throws {
        let spec = try XCTUnwrap(Spec.spec("tw-pingxi-lantern-extras"))
        func card(month: Int, opened: [String], in language: DisplayLanguage = .traditionalChinese) -> SeasonalTourismCard {
            SeasonalTourismCard(status: Engine.status(of: spec, inMonth: month, stationKeys: Engine.stationKeys(opened)), in: language)
        }

        // January, nothing open: next month, no forecast.
        let early = card(month: 1, opened: [])
        XCTAssertEqual(early.id, spec.id)
        XCTAssertEqual(early.title, "平溪天燈節加班車")
        XCTAssertEqual(early.phaseText, "下月預告")
        XCTAssertFalse(early.isInSeason)
        XCTAssertEqual(early.scheduleText, "每日行駛 · 台灣")
        XCTAssertEqual(early.trainText, "適合車型：DR1000 柴油客車")
        XCTAssertEqual(early.readinessText, "尚缺 4 站：瑞芳、十分、平溪、菁桐")
        XCTAssertFalse(early.isEligible)
        XCTAssertNil(early.forecastText, "nothing open draws no one")
        XCTAssertEqual(early.summary, spec.summary(in: .traditionalChinese))

        // February, three of four: in season, short of 菁桐, a forecast of
        // the sightseers but no extra trains.
        let short = card(month: 2, opened: Array(Self.pingxi.prefix(3)))
        XCTAssertEqual(short.phaseText, "當季進行中")
        XCTAssertTrue(short.isInSeason)
        XCTAssertEqual(short.readinessText, "尚缺 1 站：菁桐")
        XCTAssertFalse(short.isEligible)
        // 6,000 × 0.8 × 0.75 = 3,600.
        XCTAssertEqual(short.forecastText, "每日觀光客 +3600 人・建議加開 0 列")

        // February, all four: ready, 4,800 sightseers and 8 trains.
        let ready = card(month: 2, opened: Self.pingxi)
        XCTAssertEqual(ready.readinessText, "已滿足行駛條件")
        XCTAssertTrue(ready.isEligible)
        XCTAssertEqual(ready.forecastText, "每日觀光客 +4800 人・建議加開 8 列")
        XCTAssertEqual(card(month: 2, opened: Self.pingxi, in: .english).forecastText, "+4800 sightseers a day · 8 extra trains")
        XCTAssertEqual(card(month: 2, opened: Self.pingxi, in: .english).trainText, "Train: DR1000 railcar")
        XCTAssertEqual(card(month: 2, opened: Self.pingxi, in: .japanese).trainText, "車両：DR1000形気動車")
        XCTAssertEqual(card(month: 2, opened: Self.pingxi, in: .japanese).readinessText, "運行条件クリア")

        // The Blue Train runs on weekends.
        let blue = try XCTUnwrap(Spec.spec("tw-blue-train-south-link"))
        let weekend = SeasonalTourismCard(status: Engine.status(of: blue, inMonth: 7, stationKeys: []), in: .english)
        XCTAssertEqual(weekend.scheduleText, "Weekends · Taiwan")
        XCTAssertEqual(weekend.trainText, "Train: Blue Train sightseeing train")
    }

    func testEveryCardIsWrittenInAllThreeLanguages() {
        for month in 1...12 {
            for opened in [[String](), Self.pingxi + ["花蓮", "光復", "瑞穗", "玉里", "池上", "熊本", "肥後大津", "阿蘇"]] {
                let board = SeasonalTourismBoard(month: month, openedStationNames: opened, mapRegion: nil)
                for language in Self.languages {
                    XCTAssertFalse(board.headerText(in: language).isEmpty)
                    XCTAssertFalse(board.footerText(in: language).isEmpty)
                    for card in board.featuredCards(in: language) {
                        for text in [card.title, card.phaseText, card.daysText, card.regionText, card.scheduleText,
                                     card.trainText, card.readinessText, card.summary] {
                            XCTAssertFalse(text.isEmpty, "\(card.id) \(month) \(language)")
                        }
                        if let forecast = card.forecastText { XCTAssertFalse(forecast.isEmpty) }
                    }
                }
            }
        }
        for (english, other) in [(DisplayLanguage.english, DisplayLanguage.traditionalChinese), (.english, .japanese)] {
            let board = SeasonalTourismBoard(month: 4, openedStationNames: [], mapRegion: .taiwan)
            XCTAssertNotEqual(board.headerText(in: english), board.headerText(in: other))
            XCTAssertNotEqual(board.footerText(in: english), board.footerText(in: other))
            XCTAssertNotEqual(board.elsewhereTitle(in: english), board.elsewhereTitle(in: other))
        }
        // Every suggested train has the garage's name, in Japanese too.
        for spec in Spec.catalog {
            let english = SeasonalTourismCard.trainName(key: spec.trainKey, in: .english)
            XCTAssertNotEqual(english, spec.trainKey, "\(spec.id): the garage has no name for \(spec.trainKey)")
            XCTAssertNotEqual(SeasonalTourismCard.trainName(key: spec.trainKey, in: .japanese), english,
                              "\(spec.id): \(english) has no Japanese")
            XCTAssertNotEqual(SeasonalTourismCard.trainName(key: spec.trainKey, in: .traditionalChinese), english)
        }
        XCTAssertEqual(SeasonalTourismCard.trainName(key: "noSuchTrain", in: .english), "noSuchTrain")
    }

    // MARK: - The session

    /// Twenty game minutes before February begins, with 瑞芳, 十分 and 平溪
    /// open and one more station to rename.
    private func world(minutesBeforeFebruary: Int64 = 20) throws -> GameWorld {
        var day: Int64 = 1
        while !(GameDate(day: day).month == 2 && GameDate(day: day - 1).month == 1) {
            day += 1
            XCTAssertLessThan(day, 800)
        }
        var world = GameWorld(
            bounds: try WorldBounds(width: 16_384 * 64, height: 16_384 * 64),
            economy: GameEconomy(balance: 1_000_000_000_000),
            clock: GameClock(now: GameTime(seconds: day * GameTime.secondsPerDay - minutesBeforeFebruary * 60), speed: .fast)
        )
        for (index, name) in ["瑞芳", "十分", "平溪", "Spare"].enumerated() {
            _ = try world.buildStation(named: name, at: PlanPoint(x: 64 * (100 + 40 * Int64(index)), y: 64 * 100))
        }
        return world
    }

    private func pingxi(_ board: SeasonalTourismBoard) throws -> SeasonalTourismSpecialEngine.Status {
        try XCTUnwrap(board.statuses.first { $0.id == "tw-pingxi-lantern-extras" })
    }

    func testTheSessionKeepsTheBoardUntilACommandOrANewMonth() throws {
        let session = GameSession(world: try world(), language: .traditionalChinese)
        session.setSpeed(.fast)
        XCTAssertEqual(session.world.clock.now.date.month, 1)

        let january = session.seasonalTourismBoard
        XCTAssertEqual(session.seasonalTourismBoardsWorkedOut, 1)
        XCTAssertEqual(january.month, 1)
        XCTAssertNil(january.mapRegion, "a map with no anchor")
        XCTAssertEqual(try pingxi(january).phase, .nextMonth)
        XCTAssertEqual(try pingxi(january).missingStations.map(\.nameZH), ["菁桐"])
        XCTAssertEqual(session.seasonalTourismBoard, january)
        XCTAssertEqual(session.seasonalTourismSpecials, january.statuses)
        XCTAssertEqual(session.seasonalTourismBoardsWorkedOut, 1, "read again, not worked out again")

        // Ticks within January: kept.
        var ticks = 0
        while session.world.clock.now.date.month == 1 {
            XCTAssertEqual(session.seasonalTourismBoard, january)
            XCTAssertEqual(session.seasonalTourismBoardsWorkedOut, 1, "none again within the month (\(ticks) ticks)")
            session.advance(ticks: 1)
            ticks += 1
            XCTAssertLessThan(ticks, 10)
        }
        XCTAssertGreaterThan(ticks, 1)

        // February: once, and the lantern festival is in season.
        let february = session.seasonalTourismBoard
        _ = session.seasonalTourismBoard
        XCTAssertEqual(session.seasonalTourismBoardsWorkedOut, 2, "once in the new month")
        XCTAssertEqual(february.month, 2)
        XCTAssertEqual(try pingxi(february).phase, .inSeason)
        XCTAssertFalse(try pingxi(february).isEligible)
        XCTAssertEqual(try pingxi(february).expectedExtraVisitors, 3_600)

        // A command: the spare station renamed 菁桐 opens the last stop.
        let spare = try XCTUnwrap(session.world.stations.first { $0.name == "Spare" })
        session.selectStation(spare.id)
        session.renameSelectedStation(to: "菁桐")
        let ready = session.seasonalTourismBoard
        XCTAssertEqual(session.seasonalTourismBoardsWorkedOut, 3, "again after the command")
        XCTAssertTrue(try pingxi(ready).isEligible)
        XCTAssertEqual(try pingxi(ready).recommendedConsists, 8)
        XCTAssertEqual(ready.featuredCards(in: .traditionalChinese).first { $0.id == "tw-pingxi-lantern-extras" }?.readinessText,
                       "已滿足行駛條件")
        XCTAssertEqual(ready.featured.first?.id, "tw-pingxi-lantern-extras", "in season and ready comes first")

        // Undone: short of 菁桐 again.
        session.undo()
        XCTAssertFalse(try pingxi(session.seasonalTourismBoard).isEligible)
        XCTAssertEqual(session.seasonalTourismBoardsWorkedOut, 4)
    }

    func testTheSessionsBoardPutsTheMapsCountryFirst() throws {
        var world = try world()
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: 346_937_000, longitude: 1_355_022_000)))
        let session = GameSession(world: world, language: .japanese)
        let board = session.seasonalTourismBoard
        XCTAssertEqual(board.mapRegion, .japan)
        XCTAssertTrue(board.featured.allSatisfy { $0.spec.region == .japan })
        XCTAssertTrue(board.elsewhere.contains { $0.id == "tw-pingxi-lantern-extras" }, "Taiwan's, folded away")
        XCTAssertEqual(board, SeasonalTourismBoard(world: session.world, visits: board.visits))
    }

    // MARK: - The panel's source

    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    /// The text of the declaration opened by `opening` (a line at the
    /// file's top level) to its closing brace in the first column.
    private func type(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    func testThePanelShowsTheBoardTheSessionKeeps() throws {
        let text = try String(contentsOf: Self.views.appendingPathComponent("TourismPanel.swift"), encoding: .utf8)
        let panel = try type("struct TourismPanel: View {", in: text)
        // The session's kept board, not the engine worked out in `body`.
        XCTAssertTrue(panel.contains("seasonalSpecials(session.seasonalTourismBoard, language: language)"))
        XCTAssertFalse(text.contains("SeasonalTourismSpecialEngine.board("), "work the board out in the session, not the view")
        XCTAssertFalse(text.contains("SeasonalTourismBoard(world:"), "work the board out in the session, not the view")
        // Decision 2584: "View now" is a button of its own, off when the
        // special cannot be seen, and closes the panel only when it went.
        XCTAssertTrue(panel.contains("if session.visitSeasonalSpecial(card.id) { dismiss() }"))
        XCTAssertTrue(text.contains(".disabled(!card.canVisit)"))
        for identifier in ["\"tourism.seasonalSpecials\"", "\"tourism.special.\\(card.id)\"",
                           "\"tourism.special.\\(card.id).visit\"", "\"tourism.special.\\(card.id).note\"",
                           "\"tourism.specials.elsewhere\""] {
            XCTAssertTrue(text.contains(identifier), identifier)
        }
        // What was there stays.
        for kept in ["\"tourism.row.\\(row.id.rawValue)\"", "\"tourism.shop.\\(row.id.rawValue)\"", "\"tourism.offMap\"",
                     "\"tourism.year\"", "\"tourism.done\"", "struct RailwayMuseumPage: View {"] {
            XCTAssertTrue(text.contains(kept), kept)
        }

        // The card only lays out the words it is handed.
        let card = try type("private struct SeasonalSpecialCard: View {", in: text)
        XCTAssertTrue(card.contains("let card: SeasonalTourismCard"))
        XCTAssertFalse(card.contains("session"), "the card reads no session")
        XCTAssertFalse(card.contains("language.text("), "its words come from SeasonalTourismCard")
        XCTAssertFalse(card.contains("ViewThatFits"), "CRASH101: no ViewThatFits; the layout follows the type size")
        XCTAssertTrue(card.contains("typeSize.isAccessibilitySize"))
        for forbidden in [".foregroundColor(", "Color(red:", "Color(#", "Color(hex"] {
            XCTAssertFalse(card.contains(forbidden), "the theme's colours, not \(forbidden)")
        }
        XCTAssertFalse(text.contains(".foregroundColor("))
    }
}
