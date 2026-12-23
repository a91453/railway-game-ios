import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 181: the company's rank, its seven measures, its
/// titles and the milestones it suggests.
final class CompanyRankTests: XCTestCase {
    func testTheMeasuresAddUpToAThousand() {
        XCTAssertEqual(RankMeasure.allCases.reduce(0) { $0 + $1.maximum }, 1_000)
    }

    func testEachMeasureCountsLinearlyToItsFullMarks() {
        XCTAssertEqual(RankMeasure.bestDay.points(for: 0), 0)
        XCTAssertEqual(RankMeasure.bestDay.points(for: 300_000), 75)
        XCTAssertEqual(RankMeasure.bestDay.points(for: 500_000), 125)
        XCTAssertEqual(RankMeasure.bestDay.points(for: 1_000_000), 250)
        XCTAssertEqual(RankMeasure.bestDay.points(for: 3_000_000), 250)
        XCTAssertEqual(RankMeasure.network.points(for: 30_000), 10)
        XCTAssertEqual(RankMeasure.stations.points(for: 37), 37)
        XCTAssertEqual(RankMeasure.netWorth.points(for: -15_000_000), 0)
        XCTAssertEqual(RankMeasure.netWorth.points(for: 75_000_000_000), 100)
        XCTAssertEqual(RankMeasure.servedPeople.points(for: 1_000_000), 75)
        XCTAssertEqual(RankMeasure.punctuality.points(for: 900), 90)
    }

    func testTheOperatingRatioEarnsMoreTheLowerItIs() {
        let ratio = RankMeasure.operatingRatio
        XCTAssertEqual(ratio.points(for: 400), 100, "60% or less is full marks")
        XCTAssertEqual(ratio.points(for: 600), 100)
        XCTAssertEqual(ratio.points(for: 800), 50)
        XCTAssertEqual(ratio.points(for: 1_000), 0, "costs as large as the takings earn nothing")
        XCTAssertEqual(ratio.points(for: 5_000), 0)
    }

    func testFifteenTiersHaveStrictlyAscendingThresholdsAndNeverDemoteLegacyTitles() {
        XCTAssertEqual(CompanyTitle.allCases.count, 15)
        let expected: [(CompanyTitle, Int, String, String, String)] = [
            (.traineeClerk, 0, "Trainee Station Clerk", "見習站務員", "見習い駅員"),
            (.stationClerk, 40, "Station Clerk", "站務員", "駅員"),
            (.ticketOfficeSupervisor, 80, "Ticket Office Supervisor", "售票組長", "出札主任"),
            (.assistantStationmaster, 130, "Assistant Stationmaster", "副站長", "助役"),
            (.stationmaster, 190, "Stationmaster", "站長", "駅長"),
            (.seniorStationmaster, 250, "Senior Stationmaster", "首席站長", "首席駅長"),
            (.sectionChief, 320, "Section Chief", "段長", "区長"),
            (.operationsChief, 390, "Operations Section Chief", "運務段長", "運輸区長"),
            (.chiefDispatcher, 460, "Chief Dispatcher", "行車調度主任", "輸送指令長"),
            (.divisionDirector, 540, "Division Director", "處長", "部長"),
            (.bureauDirector, 620, "Bureau Director", "局長", "局長"),
            (.deputyGeneralManager, 700, "Deputy General Manager", "副總經理", "副社長"),
            (.generalManager, 790, "General Manager", "總經理", "社長"),
            (.chairman, 880, "Chairman", "董事長", "会長"),
            (.tycoon, 960, "Railway Tycoon", "鐵道大亨", "鉄道王"),
        ]
        XCTAssertEqual(CompanyTitle.allCases, expected.map(\.0))
        XCTAssertEqual(CompanyTitle(score: -10), .traineeClerk)
        XCTAssertEqual(CompanyTitle(score: 1_000), .tycoon)

        for (index, entry) in expected.enumerated() {
            let (title, threshold, en, tc, ja) = entry
            XCTAssertEqual(title.minimumScore, threshold, "\(title)")
            XCTAssertEqual(CompanyTitle(score: threshold), title, "at threshold \(threshold)")
            if index > 0 {
                let previous = expected[index - 1]
                XCTAssertGreaterThan(threshold, previous.1, "strictly ascending at \(title)")
                XCTAssertEqual(CompanyTitle(score: threshold - 1), previous.0, "below threshold \(threshold)")
            }
            XCTAssertEqual(title.title(in: .english), en)
            XCTAssertEqual(title.title(in: .traditionalChinese), tc)
            XCTAssertEqual(title.title(in: .japanese), ja)
            XCTAssertNotEqual(title.title(in: .japanese), en, "no English fallback for \(title)")
        }

        // Every title carried over from the original 11-tier table (decision 181)
        // has a new threshold at or below its old one so existing players never demote.
        let legacyThresholds: [(CompanyTitle, Int)] = [
            (.traineeClerk, 0),
            (.stationClerk, 100),
            (.assistantStationmaster, 200),
            (.stationmaster, 300),
            (.sectionChief, 400),
            (.operationsChief, 500),
            (.divisionDirector, 600),
            (.bureauDirector, 700),
            (.generalManager, 800),
            (.chairman, 900),
            (.tycoon, 960),
        ]
        for (title, oldMinimum) in legacyThresholds {
            XCTAssertLessThanOrEqual(title.minimumScore, oldMinimum, "\(title) must not raise its threshold above \(oldMinimum)")
            XCTAssertGreaterThanOrEqual(CompanyTitle(score: oldMinimum), title)
        }
    }

    func testTheScoreAndWhatTheNextTitleNeeds() {
        let figures = CompanyFigures(
            bestDayRiders: 30_000, trackMetres: 30_000, stations: 10, netWorth: Money(1_500_000_000), servedPeople: 100_000,
            operatingRatio: 800, punctuality: 1_000
        )
        let rank = CompanyRank(figures: figures)
        // 7 + 10 + 10 + 2 + 7, and the operating ratio's 50 and the trains'
        // 100 at 10 of the 20 stations: 25 + 50.
        XCTAssertEqual(rank.score, 111)
        XCTAssertEqual(rank.title, .ticketOfficeSupervisor)
        XCTAssertEqual(rank.pointsToNextTitle, 19)
        XCTAssertEqual(rank.nextTitleText(in: .traditionalChinese), "再 19 分升為副站長")
        XCTAssertEqual(rank.headline(in: .english), "Ticket Office Supervisor · 111 / 1,000")
        var larger = figures
        larger.stations = 40
        XCTAssertEqual(CompanyRank(figures: larger).parts.first { $0.measure == .punctuality }?.points, 100, "20 stations or more: full marks")
    }

    func testWithoutTakingsOrTrainsTheirMeasuresAreBlank() {
        let rank = CompanyRank(figures: CompanyFigures(bestDayRiders: 0))
        XCTAssertEqual(rank.score, 0)
        let ratio = try? XCTUnwrap(rank.parts.first { $0.measure == .operatingRatio })
        XCTAssertNil(ratio?.value)
        XCTAssertEqual(rank.partText(ratio!, in: .english), "Operating ratio — · 0 / 100")
    }

    func testTheMilestonesAreEachMeasuresNextRungTheRichestFirst() {
        let figures = CompanyFigures(
            bestDayRiders: 31_200, trackMetres: 12_000, stations: 4, netWorth: Money(300_000_000), servedPeople: 40_000,
            operatingRatio: 1_200, punctuality: 1_000
        )
        let milestones = CompanyRank(figures: figures).milestones()
        XCTAssertEqual(milestones.count, 3)
        XCTAssertEqual(milestones.map(\.gain), milestones.map(\.gain).sorted(by: >))
        XCTAssertFalse(milestones.contains { $0.measure == .punctuality }, "full marks need no milestone")
        let riders = try? XCTUnwrap(CompanyRank(figures: figures).milestones(count: 7).first { $0.measure == .bestDay })
        XCTAssertEqual(riders?.target, 50_000)
        XCTAssertEqual(riders?.text(in: .traditionalChinese), "每日旅客 50,000（目前 31,200）")
        let ratio = CompanyRank(figures: figures).milestones(count: 7).first { $0.measure == .operatingRatio }
        XCTAssertEqual(ratio?.target, 900, "a ratio climbs down")
    }

    func testAWorldIsMeasured() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 3 * 1_440 + 720)
        let figures = CompanyFigures(world: world)
        XCTAssertEqual(figures.stations, 2)
        XCTAssertGreaterThan(figures.trackMetres, 5_000, "the two towns are 5.4 km apart")
        XCTAssertGreaterThan(figures.bestDayRiders, 0)
        XCTAssertGreaterThan(figures.servedPeople, 0)
        XCTAssertNotNil(figures.operatingRatio)
        XCTAssertNotNil(figures.punctuality)
        let rank = CompanyRank(figures: figures)
        XCTAssertEqual(rank.score, rank.parts.reduce(0) { $0 + $1.points })
    }

    func testThePeopleServedAreCountedOnce() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let one = try newGameLine(through: [towns[0], towns[1]])
        let alone = CompanyFigures.servedPeople(in: one)
        let land = one.land.totals(within: Land.catchmentRadius, of: one.stations[0].location).residents
            + one.land.totals(within: Land.catchmentRadius, of: one.stations[1].location).residents
        XCTAssertGreaterThan(alone, 0)
        XCTAssertLessThanOrEqual(alone, land)
    }

    func testTheNextTownIsSaidFromTheNearestStation() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        let town = try XCTUnwrap(UnservedCluster.largest(in: world))
        let text = town.suggestionText(in: world, language: .traditionalChinese)
        XCTAssertTrue(world.stations.contains { text.hasPrefix($0.name) }, text)
        XCTAssertTrue(text.contains("公里，約 "), text)
        XCTAssertTrue(town.suggestionText(in: .newGame(), language: .english).hasPrefix("A town of about"))
    }

    // MARK: - Decision 1804: Monotonic 15-tier company ranks

    /// Score dips never demote a previously reached title; score stays truthful
    /// and points-to-next measures from the actual score to the held title's next.
    func testMonotonicHighestTitleNeverDemotesWhileScoreStaysTruthful() {
        // Score = 111 (Ticket Office Supervisor), but player previously reached Senior Stationmaster (250).
        let dipped = CompanyFigures(
            bestDayRiders: 30_000, trackMetres: 30_000, stations: 10, netWorth: Money(1_500_000_000), servedPeople: 100_000,
            operatingRatio: 800, punctuality: 1_000
        )
        let rank = CompanyRank(figures: dipped, highestTitle: .seniorStationmaster)
        XCTAssertEqual(rank.score, 111)
        XCTAssertEqual(rank.earnedTitle, .ticketOfficeSupervisor)
        XCTAssertEqual(rank.title, .seniorStationmaster)
        XCTAssertEqual(rank.headline(in: .english), "Senior Stationmaster · 111 / 1,000")
        XCTAssertEqual(rank.pointsToNextTitle, CompanyTitle.sectionChief.minimumScore - 111)
        XCTAssertEqual(rank.nextTitleText(in: .traditionalChinese), "再 209 分升為段長")

        let badge = StationMasterTitle(rank: rank)
        XCTAssertEqual(badge.title, .seniorStationmaster)
        XCTAssertEqual(badge.progress, 0, accuracy: 1e-9)

        let postcard = NetworkPostcard(world: .newGame(), companyName: "Test Rail", in: .traditionalChinese, highestTitle: .seniorStationmaster)
        XCTAssertTrue(postcard.subtitle.hasSuffix(" ・ 首席站長"), postcard.subtitle)

        // Reaching a higher score than highestTitle still advances immediately.
        let climbed = CompanyRank(figures: dipped, highestTitle: .stationClerk)
        XCTAssertEqual(climbed.title, .ticketOfficeSupervisor)

        // Tycoon stays at the top even if score drops.
        let topDipped = CompanyRank(figures: dipped, highestTitle: .tycoon)
        XCTAssertEqual(topDipped.title, .tycoon)
        XCTAssertNil(topDipped.pointsToNextTitle)
        XCTAssertEqual(StationMasterTitle(rank: topDipped).progress, 1, accuracy: 1e-9)
    }

    /// `.news.json` persists `highestCompanyTitle` across save/load while older
    /// sidecars without the key (or with unrecognized future IDs) fall back smoothly.
    func testNewsLogSidecarPersistsHighestTitleAndRemainsBackwardCompatible() throws {
        // Fresh NewsLog omits highestCompanyTitle.
        let plainData = try JSONEncoder().encode(NewsLog())
        let plainText = String(decoding: plainData, as: UTF8.self)
        XCTAssertFalse(plainText.contains("highestCompanyTitle"))
        XCTAssertNil(try JSONDecoder().decode(NewsLog.self, from: plainData).highestCompanyTitle)

        // Every one of the 15 titles round-trips via NewsLog.
        for title in CompanyTitle.allCases {
            var log = NewsLog()
            log.highestCompanyTitle = title
            let encoded = try JSONEncoder().encode(log)
            let decoded = try JSONDecoder().decode(NewsLog.self, from: encoded)
            XCTAssertEqual(decoded.highestCompanyTitle, title)
        }

        // Legacy `.news.json` without `highestCompanyTitle` decodes cleanly as `nil`
        // and falls back to the computed title.
        let legacyJSON = #"{"items":[],"nextID":1,"readThrough":0,"version":1}"#
        let legacy = try JSONDecoder().decode(NewsLog.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.highestCompanyTitle)
        let fallbackRank = CompanyRank(
            figures: CompanyFigures(stations: 50, punctuality: 1_000),
            highestTitle: legacy.highestCompanyTitle
        )
        XCTAssertEqual(fallbackRank.title, fallbackRank.earnedTitle)

        // Future unknown title identifier does not corrupt the news log and round-trips verbatim (decision 1818, L2-03).
        let futureJSON = #"{"highestCompanyTitle":"futureRank99","items":[{"category":"goal","chinese":"保留","day":1,"english":"Keep","id":1}],"nextID":2,"readThrough":0,"version":1}"#
        let future = try JSONDecoder().decode(NewsLog.self, from: Data(futureJSON.utf8))
        XCTAssertNil(future.highestCompanyTitle)
        XCTAssertEqual(future.unrecognizedCompanyTitleIdentifier, "futureRank99")
        XCTAssertEqual(future.items.count, 1)
        let futureReencoded = try JSONEncoder().encode(future)
        let futureObject = try XCTUnwrap(JSONSerialization.jsonObject(with: futureReencoded) as? [String: Any])
        XCTAssertEqual(futureObject["highestCompanyTitle"] as? String, "futureRank99")
        let futureReloaded = try JSONDecoder().decode(NewsLog.self, from: futureReencoded)
        XCTAssertEqual(futureReloaded, future)
        XCTAssertNil(futureReloaded.highestCompanyTitle)
        XCTAssertEqual(futureReloaded.unrecognizedCompanyTitleIdentifier, "futureRank99")

        // Integer rawValue compatibility fallback.
        let rawIntJSON = #"{"highestCompanyTitle":5,"items":[],"nextID":1,"readThrough":0,"version":1}"#
        let rawInt = try JSONDecoder().decode(NewsLog.self, from: Data(rawIntJSON.utf8))
        XCTAssertEqual(rawInt.highestCompanyTitle, .seniorStationmaster)

        // Full SaveLibrary `.news.json` sidecar round-trip.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rank-sidecar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SaveLibrary(directory: directory)
        var savedLog = NewsLog()
        savedLog.highestCompanyTitle = .chiefDispatcher
        let entry = try library.save(.newGame(), news: savedLog, as: .manual, at: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(library.news(for: entry).highestCompanyTitle, .chiefDispatcher)
    }

    /// Decision 1818 (L2-03): damaged `.news.json` sidecars still salvage
    /// `highestCompanyTitle` (including future unknown identifiers) so
    /// monotonic titles survive corrupted items or newer sidecar versions,
    /// and older builds do not overwrite an unrecognized future title at midnight.
    @MainActor
    func testSaveLibrarySalvagesHighestTitleFromDamagedSidecarAndPreservesUnknownFutureTitle() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rank-salvage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SaveLibrary(directory: directory)
        let entry = try library.save(.newGame(), as: .manual, at: Date(timeIntervalSince1970: 2_000))
        let newsURL = directory.appendingPathComponent(SaveLibrary.newsFile(of: entry.id))

        // 1. Corrupted `items` payload (wrong type) still rescues known `highestCompanyTitle`.
        let corruptItems = #"{"version":1,"items":"broken","nextID":1,"readThrough":0,"highestCompanyTitle":"bureauDirector"}"#
        try Data(corruptItems.utf8).write(to: newsURL)
        let salvagedKnown = library.news(for: entry)
        XCTAssertTrue(salvagedKnown.items.isEmpty)
        XCTAssertEqual(salvagedKnown.highestCompanyTitle, .bureauDirector)

        // 2. Out-of-order item IDs (rejected by full NewsLog decode) still rescue integer rawValue title.
        let outOfOrder = #"{"version":1,"items":[{"id":1,"day":1,"category":"goal"},{"id":2,"day":2,"category":"goal"}],"nextID":3,"readThrough":0,"highestCompanyTitle":11}"#
        try Data(outOfOrder.utf8).write(to: newsURL)
        let salvagedInt = library.news(for: entry)
        XCTAssertTrue(salvagedInt.items.isEmpty)
        XCTAssertEqual(salvagedInt.highestCompanyTitle, .deputyGeneralManager)

        // 3. Newer sidecar `version` with an unknown future title salvages and round-trips the raw string.
        let newerVersion = #"{"version":9,"items":[],"nextID":1,"readThrough":0,"highestCompanyTitle":"futureRank99"}"#
        try Data(newerVersion.utf8).write(to: newsURL)
        let salvagedFuture = library.news(for: entry)
        XCTAssertTrue(salvagedFuture.items.isEmpty)
        XCTAssertNil(salvagedFuture.highestCompanyTitle)
        XCTAssertEqual(salvagedFuture.unrecognizedCompanyTitleIdentifier, "futureRank99")
        let resaved = try library.save(.newGame(), news: salvagedFuture, as: .manual, at: Date(timeIntervalSince1970: 3_000))
        let resavedData = try Data(contentsOf: directory.appendingPathComponent(SaveLibrary.newsFile(of: resaved.id)))
        let resavedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: resavedData) as? [String: Any])
        XCTAssertEqual(resavedJSON["highestCompanyTitle"] as? String, "futureRank99")

        // 4. Midnight settlement must not overwrite an unrecognized future title with a lower known title.
        let launcher = GameLauncher(library: library, language: .english)
        var sounds: [SoundCue] = []
        launcher.playSound = { sounds.append($0) }
        let session = GameSession(world: .newGame(), language: .english)
        session.playSound = launcher.playSound
        session.restoreNews(salvagedFuture)
        let midRank = CompanyRank(figures: CompanyFigures(stations: 50, punctuality: 1_000))
        XCTAssertGreaterThan(midRank.earnedTitle, .traineeClerk)
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: session, rank: midRank))
        XCTAssertNil(session.news.highestCompanyTitle)
        XCTAssertEqual(session.news.unrecognizedCompanyTitleIdentifier, "futureRank99")
        XCTAssertTrue(sounds.isEmpty)

        // 5. Completely unparseable garbage falls back cleanly to an empty NewsLog.
        try Data("not json at all".utf8).write(to: newsURL)
        let garbage = library.news(for: entry)
        XCTAssertEqual(garbage, NewsLog())
    }

    /// Decision 1856: a damaged field or item costs only itself.
    func testADamagedNewsLogKeepsEveryFieldThatCanBeRead() throws {
        func recovered(_ json: String) -> NewsLog { NewsLog.recovering(from: Data(json.utf8)) }
        let good = #"{"id":4,"day":9,"category":"goal","english":"Four"}"#
        let old = #"{"id":2,"day":5,"category":"goal","english":"Two"}"#

        // One item of a kind a later build added, one of the wrong type.
        let items = recovered(
            #"{"version":1,"items":[\#(good),{"id":3,"day":8,"category":"laterKind"},7,\#(old)],"nextID":5,"readThrough":2,"highestCompanyTitle":"chairman"}"#
        )
        XCTAssertEqual(items.items.map(\.id), [4, 2])
        XCTAssertEqual(items.unread, 1)
        XCTAssertEqual(items.highestCompanyTitle, .chairman)

        // The counters, the version and the baseline damaged.
        var counters = recovered(
            #"{"version":"one","items":[\#(good),\#(old)],"nextID":"x","readThrough":-9,"baseline":3,"isDemo":true,"highestCompanyTitle":"tycoon"}"#
        )
        XCTAssertEqual(counters.items.map(\.id), [4, 2])
        XCTAssertEqual(counters.unread, 0)
        XCTAssertNil(counters.baseline)
        XCTAssertTrue(counters.isDemo)
        XCTAssertEqual(counters.highestCompanyTitle, .tycoon)
        XCTAssertEqual(counters.add(day: 10, .goal, english: "Next", chinese: nil).id, 5)
        XCTAssertEqual(try JSONDecoder().decode(NewsLog.self, from: JSONEncoder().encode(counters)), counters, "written back whole")

        // An absurd counter, out of order items, no items at all.
        XCTAssertEqual(recovered(#"{"version":1,"items":[\#(good)],"nextID":9223372036854775807,"readThrough":0}"#).items.count, 1)
        XCTAssertTrue(recovered(#"{"version":1,"items":[\#(old),\#(good)],"nextID":5,"readThrough":0}"#).items.isEmpty)
        XCTAssertEqual(recovered(#"{"highestCompanyTitle":"laterTitle"}"#).recordedTitle, .later("laterTitle"))
        // The title itself damaged takes nothing else with it.
        XCTAssertEqual(recovered(#"{"version":1,"items":[\#(good)],"nextID":5,"readThrough":0,"highestCompanyTitle":[1]}"#).items.count, 1)
        XCTAssertEqual(recovered("[]"), NewsLog())
    }

    /// Decision 1856: an exported file's damaged log keeps the title too.
    func testAnExportedFilesDamagedNewsLogKeepsTheTitle() throws {
        var log = NewsLog()
        log.highestCompanyTitle = .generalManager
        let data = try SaveLibrary.encode(.newGame(), news: log, at: Date(timeIntervalSince1970: 1_000))
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var news = try XCTUnwrap(file["news"] as? [String: Any])
        news["items"] = "broken"
        file["news"] = news
        let read = try SaveLibrary.decodeWithNews(JSONSerialization.data(withJSONObject: file))
        XCTAssertEqual(read.news?.highestCompanyTitle, .generalManager)
    }

    /// Decision 1856: which of two titles is higher, and that raising one in
    /// a file leaves the rest of it as it was, a later build's fields too.
    func testRaisingTheTitleOfANewsFile() throws {
        typealias Title = NewsLog.RecordedTitle
        XCTAssertNil(Title.higher(nil, nil))
        XCTAssertEqual(Title.higher(.known(.stationmaster), nil), .known(.stationmaster))
        XCTAssertEqual(Title.higher(.known(.tycoon), .known(.stationmaster)), .known(.tycoon))
        XCTAssertEqual(Title.higher(.known(.stationmaster), .known(.tycoon)), .known(.tycoon))
        XCTAssertEqual(Title.higher(.known(.tycoon), .later("x")), .later("x"))
        XCTAssertEqual(Title.higher(.later("x"), .known(.tycoon)), .later("x"))
        XCTAssertEqual(Title.higher(.later("x"), .later("y")), .later("x"))

        let later = Data(#"{"version":9,"items":[{"new":1}],"extra":{"a":true},"day":9007199254740993,"highestCompanyTitle":"stationmaster"}"#.utf8)
        XCTAssertNil(NewsLog.raisingTitle(of: later, to: .known(.stationClerk)), "never lowered")
        XCTAssertNil(NewsLog.raisingTitle(of: later, to: .known(.stationmaster)))
        let raised = try XCTUnwrap(NewsLog.raisingTitle(of: later, to: .known(.chairman)))
        XCTAssertEqual(
            String(decoding: raised, as: UTF8.self),
            #"{"day":9007199254740993,"extra":{"a":true},"highestCompanyTitle":"chairman","items":[{"new":1}],"version":9}"#
        )
        let fresh = try XCTUnwrap(NewsLog.raisingTitle(of: nil, to: .later("laterTitle")))
        XCTAssertEqual(try JSONDecoder().decode(NewsLog.self, from: fresh).recordedTitle, .later("laterTitle"))
    }

    /// Crossing multiple tiers in a single day posts exactly one promotion notice
    /// (naming the highest newly reached title), one status line and one chime;
    /// later dips and recoveries stay silent.
    @MainActor
    func testMidnightPromotionCrossingMultipleTiersEmitsOneNoticeAndStaysMonotonic() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rank-promo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .japanese)
        var sounds: [SoundCue] = []
        launcher.playSound = { sounds.append($0) }

        let session = GameSession(world: .newGame(), language: .japanese)
        session.playSound = launcher.playSound

        // Jump straight from Trainee Station Clerk (0) to Operations Section Chief (417, crossing 7 tiers at once).
        let highFigures = CompanyFigures(
            bestDayRiders: 400_000, trackMetres: 150_000, stations: 25,
            netWorth: Money(30_000_000_000), servedPeople: 500_000, operatingRatio: 700, punctuality: 900
        )
        let highRank = CompanyRank(figures: highFigures)
        XCTAssertEqual(highRank.score, 417)
        XCTAssertEqual(highRank.earnedTitle, .operationsChief)

        let promoted = launcher.checkCompanyRankPromotion(of: session, rank: highRank)
        XCTAssertEqual(promoted, highRank.earnedTitle)
        XCTAssertEqual(session.news.highestCompanyTitle, highRank.earnedTitle)
        XCTAssertEqual(session.news.items.count, 1, "crossing multiple tiers in one day emits exactly one news item")
        XCTAssertEqual(session.news.items.first?.category, .achievement)
        XCTAssertFalse(session.news.items.contains { $0.category == .success }, "status line must not duplicate into news")
        XCTAssertEqual(sounds, [.goalMet])

        let expectedEnglish = CompanyRank.promotionText(to: highRank.earnedTitle, in: .english)
        let expectedChinese = CompanyRank.promotionText(to: highRank.earnedTitle, in: .traditionalChinese)
        let expectedJapanese = CompanyRank.promotionText(to: highRank.earnedTitle, in: .japanese)
        XCTAssertEqual(session.message?.text, expectedJapanese)
        XCTAssertEqual(session.news.items.first?.text(in: .english), expectedEnglish)
        XCTAssertEqual(session.news.items.first?.text(in: .traditionalChinese), expectedChinese)
        XCTAssertEqual(session.news.items.first?.text(in: .japanese), expectedJapanese)
        XCTAssertEqual(expectedJapanese, "運輸区長に昇格しました。")
        XCTAssertFalse(expectedJapanese.contains(highRank.earnedTitle.title(in: .english)), "no English title leak in Japanese news")

        // Score drops back to Station Clerk (40+): stays monotonic, 0 notifications.
        let droppedRank = CompanyRank(figures: CompanyFigures(stations: 50), highestTitle: session.news.highestCompanyTitle)
        XCTAssertEqual(droppedRank.earnedTitle, .stationClerk)
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: session, rank: droppedRank))
        XCTAssertEqual(session.news.highestCompanyTitle, highRank.earnedTitle)
        XCTAssertEqual(session.news.items.count, 1)
        XCTAssertEqual(sounds, [.goalMet])

        // Score recovers to the same high tier: 0 duplicate notifications.
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: session, rank: highRank))
        XCTAssertEqual(session.news.items.count, 1)
        XCTAssertEqual(sounds, [.goalMet])

        // Climbing strictly higher to Railway Tycoon (960+): 1 new notification.
        let tycoonRank = CompanyRank(
            figures: CompanyFigures(
                bestDayRiders: 1_000_000, trackMetres: 300_000, stations: 100,
                netWorth: Money(150_000_000_000), servedPeople: 2_000_000, operatingRatio: 600, punctuality: 1_000
            ),
            highestTitle: session.news.highestCompanyTitle
        )
        XCTAssertEqual(launcher.checkCompanyRankPromotion(of: session, rank: tycoonRank), .tycoon)
        XCTAssertEqual(session.news.highestCompanyTitle, .tycoon)
        XCTAssertEqual(session.news.items.count, 2)
        XCTAssertEqual(sounds, [.goalMet, .goalMet])
    }

    /// Demo maps, unlimited-funds games, tutorials and scenarios never trigger
    /// promotion notifications or mutate `highestCompanyTitle`.
    @MainActor
    func testDemoUnlimitedTutorialAndScenarioSkipPromotionNotifications() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rank-skip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        var sounds: [SoundCue] = []
        launcher.playSound = { sounds.append($0) }
        let highRank = CompanyRank(figures: CompanyFigures(stations: 90, punctuality: 1_000))
        XCTAssertGreaterThan(highRank.earnedTitle, .traineeClerk)

        // Demo map (`isDemo == true`)
        let demo = GameSession(world: .newGame(), language: .english)
        demo.playSound = launcher.playSound
        demo.news.isDemo = true
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: demo, rank: highRank))
        XCTAssertNil(demo.news.highestCompanyTitle)
        XCTAssertTrue(demo.news.items.isEmpty)
        XCTAssertNil(demo.message)
        XCTAssertTrue(sounds.isEmpty)

        // Unlimited funds
        var unlimitedWorld = GameWorld.newGame()
        unlimitedWorld.setUnlimitedFunds(true)
        let unlimited = GameSession(world: unlimitedWorld, language: .english)
        unlimited.playSound = launcher.playSound
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: unlimited, rank: highRank))
        XCTAssertNil(unlimited.news.highestCompanyTitle)

        // Tutorial
        let tutorial = GameSession(world: .newGame(), language: .english)
        tutorial.playSound = launcher.playSound
        tutorial.startTutorial()
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: tutorial, rank: highRank))
        XCTAssertNil(tutorial.news.highestCompanyTitle)

        // Scenario
        var scenarioWorld = GameWorld.newGame()
        try scenarioWorld.startScenario(Scenario(id: "test.rankSkip", goals: [.equity(Money(1_000_000_000))], goldDays: 30, silverDays: 60, deadlineDays: 90))
        let scenario = GameSession(world: scenarioWorld, language: .english)
        scenario.playSound = launcher.playSound
        XCTAssertNil(launcher.checkCompanyRankPromotion(of: scenario, rank: highRank))
        XCTAssertNil(scenario.news.highestCompanyTitle)
        XCTAssertTrue(sounds.isEmpty)
    }

    /// 5A trademark guardrail: none of the 15 titles or rank/promotion strings
    /// contain prohibited real-world operator or brand trademarks in any language.
    func testAllFifteenTitlesAndPromotionCopyPassFiveATrademarkGuardrail() {
        for language in DisplayLanguage.allCases {
            for title in CompanyTitle.allCases {
                let name = title.title(in: language)
                XCTAssertEqual(
                    TrainAppearanceOverrideEngine.trademarkViolations(in: name), [],
                    "5A trademark violation in title \(title) (\(language)): \(name)"
                )
                let promo = CompanyRank.promotionText(to: title, in: language)
                XCTAssertEqual(
                    TrainAppearanceOverrideEngine.trademarkViolations(in: promo), [],
                    "5A trademark violation in promotionText \(title) (\(language)): \(promo)"
                )
                let rank = CompanyRank(figures: CompanyFigures(), highestTitle: title)
                for text in [rank.headline(in: language), rank.nextTitleText(in: language)] {
                    XCTAssertEqual(
                        TrainAppearanceOverrideEngine.trademarkViolations(in: text), [],
                        "5A trademark violation in rank copy \(title) (\(language)): \(text)"
                    )
                }
            }
        }
    }
}
