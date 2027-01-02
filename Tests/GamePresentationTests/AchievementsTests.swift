import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 181: the achievements, judged by the game's state,
/// kept on the device and announced at midnight.
final class AchievementsTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("AchievementsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testThereAre41WithUniqueIDsAndBothLanguages() {
        XCTAssertEqual(Achievement.all.count, 41)
        XCTAssertEqual(Set(Achievement.all.map(\.id)).count, 41)
        XCTAssertEqual(Achievement.all.filter(\.needsTourism).count, 4)
        XCTAssertEqual(Achievement.all.filter(\.needsRollingStockEconomics).count, 3)
        for achievement in Achievement.all {
            for language in [DisplayLanguage.english, .traditionalChinese] {
                XCTAssertFalse(achievement.title(in: language).isEmpty)
                XCTAssertFalse(achievement.detail(in: language).isEmpty)
                XCTAssertFalse(achievement.how(in: language).isEmpty)
            }
        }
    }

    /// Decision 396: the list shows each one's Game Center badge, scaled
    /// down into the app's asset catalog from `docs/game-center/achievements`.
    func testEachHasItsBadgeInTheAssetCatalog() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let catalog = root.appendingPathComponent("RailwayGameApp/Resources/Assets.xcassets/Achievements")
        let sets = try FileManager.default.contentsOfDirectory(atPath: catalog.path).filter { $0.hasSuffix(".imageset") }
        XCTAssertEqual(Set(sets), Set(Achievement.all.map { "\($0.imageName).imageset" }))
        for achievement in Achievement.all {
            let original = root.appendingPathComponent("docs/game-center/achievements/\(GameCenterMapping.achievementID(of: achievement)).png")
            XCTAssertTrue(FileManager.default.fileExists(atPath: original.path), achievement.id)
            for scale in [2, 3] {
                let badge = catalog.appendingPathComponent("\(achievement.imageName).imageset/achievement-\(achievement.id)@\(scale)x.png")
                XCTAssertTrue(FileManager.default.fileExists(atPath: badge.path), badge.lastPathComponent)
            }
        }
    }

    func testNothingIsMetByAnEmptyCompany() {
        let facts = AchievementFacts(world: .newGame())
        XCTAssertEqual(Achievement.all.filter { $0.isMet(by: facts) }.map(\.id), [])
    }

    func testCountsAreMetAtTheirThresholdAndShowProgress() throws {
        var facts = AchievementFacts(figures: CompanyFigures(bestDayRiders: 9_999, trackMetres: 10_000, stations: 25))
        let riders = try XCTUnwrap(Achievement.named("riders10k"))
        XCTAssertFalse(riders.isMet(by: facts))
        XCTAssertEqual(riders.progress(of: facts)?.now, 9_999)
        XCTAssertEqual(riders.progress(of: facts)?.need, 10_000)
        facts.figures.bestDayRiders = 10_000
        XCTAssertTrue(riders.isMet(by: facts))
        XCTAssertTrue(try XCTUnwrap(Achievement.named("track10")).isMet(by: facts))
        XCTAssertTrue(try XCTUnwrap(Achievement.named("stations25")).isMet(by: facts))
        XCTAssertFalse(try XCTUnwrap(Achievement.named("stations50")).isMet(by: facts))
        XCTAssertNil(try XCTUnwrap(Achievement.named("ringLine")).progress(of: facts), "a mark had or not")
    }

    func testTheScenariosMarks() throws {
        var facts = AchievementFacts()
        facts.completedScenario = "history.pingxi"
        XCTAssertTrue(try XCTUnwrap(Achievement.named("pingxi")).isMet(by: facts))
        XCTAssertFalse(try XCTUnwrap(Achievement.named("liuMingchuan")).isMet(by: facts))
        XCTAssertFalse(try XCTUnwrap(Achievement.named("challengeGold")).isMet(by: facts))
        facts.completedGold = true
        XCTAssertTrue(try XCTUnwrap(Achievement.named("challengeGold")).isMet(by: facts))
    }

    func testALineRunningBetweenTwoTownsMeetsTheFirstMarks() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 2 * 1_440)
        let facts = AchievementFacts(world: world)
        let met = Set(Achievement.all.filter { $0.isMet(by: facts) }.map(\.id))
        XCTAssertTrue(met.contains("firstFare"))
        XCTAssertFalse(met.contains("ringLine"))
        XCTAssertFalse(met.contains("highSpeed"))
        XCTAssertFalse(met.contains("hub"))
    }

    func testTheRecordsKeepTheDateAndAreReadBack() throws {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        var records = AchievementRecords(file: file)
        XCTAssertEqual(records.count, 0)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let facts = AchievementFacts(figures: CompanyFigures(bestDayRiders: 1_500))
        let unlocked = records.unlock(meeting: facts, at: date)
        XCTAssertEqual(unlocked.map(\.id), ["firstFare", "riders1k"])
        XCTAssertEqual(records.unlock(meeting: facts, at: date).count, 0, "once only")
        let read = AchievementRecords(file: file)
        XCTAssertEqual(read.count, 2)
        XCTAssertEqual(read.unlocked["riders1k"], date)
    }

    func testADamagedFileIsNoneUnlocked() throws {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        try Data("not json".utf8).write(to: file)
        XCTAssertEqual(AchievementRecords(file: file).count, 0)
    }

    func testAnUnlockAfterAFailedReadKeepsTheRecords() throws {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        // Read at launch while the file could not be read (here: before it
        // was written), so it starts with none unlocked.
        var records = AchievementRecords(file: file)
        let first = Date(timeIntervalSince1970: 1_700_000_000)
        var earlier = AchievementRecords(file: file)
        _ = earlier.unlock(meeting: AchievementFacts(figures: CompanyFigures(bestDayRiders: 1)), at: first)
        XCTAssertEqual(records.count, 0)
        let later = Date(timeIntervalSince1970: 1_800_000_000)
        _ = records.unlock(meeting: AchievementFacts(figures: CompanyFigures(bestDayRiders: 1_500)), at: later)
        let read = AchievementRecords(file: file)
        XCTAssertEqual(read.unlocked["firstFare"], first, "the earlier record is kept with its date")
        XCTAssertEqual(read.unlocked["riders1k"], later)
    }

    func testADamagedFileIsMovedAsideNotLost() throws {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        let damagedFile = file.appendingPathExtension("damaged")
        for broken in ["not json", #"{"version":1}"#, #"{"version":0,"unlocked":{}}"#] {
            let raw = Data(broken.utf8)
            try? FileManager.default.removeItem(at: damagedFile)
            try raw.write(to: file)
            var records = AchievementRecords(file: file)
            XCTAssertEqual(records.count, 0, broken)
            _ = records.unlock(meeting: AchievementFacts(figures: CompanyFigures(bestDayRiders: 1)), at: Date(timeIntervalSince1970: 1_800_000_000))
            XCTAssertEqual(AchievementRecords(file: file).count, 1, broken)
            XCTAssertEqual(try Data(contentsOf: damagedFile), raw, broken)
        }
    }

    func testANewerVersionsFileIsNotWrittenOver() throws {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        let newer = Data(#"{"unlocked":{},"version":99}"#.utf8)
        try newer.write(to: file)
        var records = AchievementRecords(file: file)
        XCTAssertEqual(records.unlock(meeting: AchievementFacts(figures: CompanyFigures(bestDayRiders: 1)), at: Date()).count, 1)
        XCTAssertEqual(records.count, 1, "kept until the app quits")
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("damaged").path))
    }

    /// Decision 2591: a file written by a newer version whose payload fields
    /// changed must stay untouched byte-for-byte, never moved to `.damaged`
    /// and never overwritten with v1.
    func testANewerVersionWithChangedSchemaIsLeftUntouchedAndNotMovedAside() throws {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        let newer = Data(#"{"version":99,"marks":[{"code":"firstFare","tier":2}]}"#.utf8)
        try newer.write(to: file)
        var records = AchievementRecords(file: file)
        XCTAssertEqual(records.count, 0)
        XCTAssertEqual(records.unlock(meeting: AchievementFacts(figures: CompanyFigures(bestDayRiders: 1)), at: Date()).count, 1)
        XCTAssertEqual(records.count, 1, "kept until the app quits")
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("damaged").path))
        XCTAssertEqual(AchievementRecords(file: file).count, 0, "never overwritten with v1")
    }

    func testConcurrentWritesSerializeWithoutLosingUnlocks() {
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let samples: [AchievementFacts] = [
            AchievementFacts(figures: CompanyFigures(bestDayRiders: 1)),
            AchievementFacts(figures: CompanyFigures(trackMetres: 10_000)),
            AchievementFacts(figures: CompanyFigures(stations: 25)),
            { var f = AchievementFacts(); f.hasRingLine = true; return f }(),
        ]
        DispatchQueue.concurrentPerform(iterations: 20) { i in
            var records = AchievementRecords(file: file)
            _ = records.unlock(meeting: samples[i % samples.count], at: day)
        }
        let read = AchievementRecords(file: file)
        XCTAssertTrue(Set(["firstFare", "track10", "stations25", "ringLine"]).isSubset(of: Set(read.unlocked.keys)))
    }

    @MainActor
    func testMidnightUnlocksAndTellsTheNewsUnlessItIsADemo() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        var sounds: [SoundCue] = []
        launcher.playSound = { sounds.append($0) }
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 2 * 1_440)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.playSound = launcher.playSound
        session.news.isDemo = true
        launcher.checkAchievements(of: session)
        XCTAssertEqual(launcher.achievements.count, 0, "a demo unlocks nothing")
        session.news.isDemo = false
        launcher.checkAchievements(of: session)
        XCTAssertTrue(launcher.achievements.unlocked.keys.contains("firstFare"))
        XCTAssertEqual(session.news.items.filter { $0.category == .achievement }.count, launcher.achievements.count)
        XCTAssertTrue(session.news.items.contains { $0.text(in: .traditionalChinese).hasPrefix("解鎖成就：第一筆票收") })
        XCTAssertTrue(session.message?.text.hasPrefix("解鎖成就：") ?? false)
        XCTAssertFalse(session.news.items.contains { $0.category == .success }, "the status line is not written twice")
        XCTAssertTrue(sounds.contains(.income))
        let file = directory.appendingPathComponent(AchievementRecords.fileName)
        XCTAssertEqual(AchievementRecords(file: file).count, launcher.achievements.count)
    }

    /// Decision 200: a game with unlimited funds unlocks nothing, read from
    /// the world, so its save opened again counts nothing either; the same
    /// world paying its way does.
    @MainActor
    func testUnlimitedFundsUnlockNothing() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 2 * 1_440)
        var unlimited = world
        unlimited.setUnlimitedFunds(true)
        let reopened = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: unlimited))).world
        launcher.checkAchievements(of: GameSession(world: unlimited, language: .english))
        launcher.checkAchievements(of: GameSession(world: reopened, language: .english))
        XCTAssertEqual(launcher.achievements.count, 0, "unlimited funds")
        launcher.checkAchievements(of: GameSession(world: world, language: .english))
        XCTAssertTrue(launcher.achievements.unlocked.keys.contains("firstFare"), "paying its way")
    }

    /// 2026-11-14: a game on the whole of Taiwan, all open from the start,
    /// unlocks nothing, as the map picker says; and its list says why.
    @MainActor
    func testTheWholeOfTaiwanUnlocksNothing() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        let world = GameWorld.newWholeTaiwanGame()
        XCTAssertTrue(world.isWholeTaiwan)
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        XCTAssertFalse(try newGameLine(through: [towns[0], towns[1]]).isWholeTaiwan)
        launcher.checkAchievements(of: GameSession(world: world, language: .english))
        XCTAssertEqual(launcher.achievements.count, 0, "the whole of Taiwan")
        XCTAssertEqual(GameMenuLayout.achievementsNote(unlimitedFunds: false, wholeTaiwan: true, in: .traditionalChinese), "全台灣地圖不計成就。")
        XCTAssertNil(GameMenuLayout.achievementsNote(unlimitedFunds: false, in: .traditionalChinese))
    }

    /// Decision 181, later: the Pingxi challenge starts on running lines, so
    /// only its own marks can unlock there; the tutorial unlocks nothing; and
    /// the end of the typhoon season needs a railway.
    @MainActor
    func testAPrebuiltChallengeOnlyUnlocksItsOwnMarksAndTheTutorialNone() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 2 * 1_440)
        try world.startScenario(Scenario(id: "history.pingxi", goals: [.equity(Money(1_000_000_000_000))], goldDays: 30, silverDays: 60, deadlineDays: 90))
        let session = GameSession(world: world, language: .english)
        launcher.checkAchievements(of: session)
        XCTAssertEqual(launcher.achievements.count, 0, "the demo's lines are not the player's work")
        XCTAssertEqual(GameLauncher.achievementScope(of: world), ["challengeGold", "pingxi"])
        XCTAssertNil(GameLauncher.achievementScope(of: try newGameLine(through: [towns[0], towns[1]])))

        let plain = GameSession(world: try newGameLine(through: [towns[0], towns[1]]), language: .english)
        plain.startTutorial()
        launcher.checkAchievements(of: plain)
        XCTAssertEqual(launcher.achievements.count, 0, "the tutorial game unlocks nothing")
    }

    func testTheTyphoonSeasonMarkNeedsARailway() throws {
        var empty = GameWorld.newGame()
        try empty.advance(ticks: 300 * 1_440)
        XCTAssertFalse(AchievementFacts(world: empty).typhoonSeasonOverDebtFree)
    }

    func testTheDemoMarkIsKeptWithTheNews() throws {
        var log = NewsLog()
        log.isDemo = true
        let read = try JSONDecoder().decode(NewsLog.self, from: JSONEncoder().encode(log))
        XCTAssertTrue(read.isDemo)
        let plain = try JSONDecoder().decode(NewsLog.self, from: JSONEncoder().encode(NewsLog()))
        XCTAssertFalse(plain.isDemo)
    }
}

extension AchievementsTests {
    func testProgressIsReadInKilometresForLengths() throws {
        let facts = AchievementFacts(figures: CompanyFigures(bestDayRiders: 31_200, trackMetres: 12_400))
        XCTAssertEqual(try XCTUnwrap(Achievement.named("track50")).progressText(of: facts), "12.4 / 50.0 km")
        XCTAssertEqual(try XCTUnwrap(Achievement.named("riders100k")).progressText(of: facts), "31,200 / 100,000")
        XCTAssertNil(try XCTUnwrap(Achievement.named("tower")).progressText(of: facts))
    }
}

extension AchievementsTests {
    func testTheTouristsAndBusinessesMarks() throws {
        var facts = AchievementFacts()
        facts.hasTourism = true
        facts.touristsInAYear = 120_000
        facts.bestStars = 450
        facts.bestSouvenirShop = 2
        XCTAssertTrue(try XCTUnwrap(Achievement.named("tourists100k")).isMet(by: facts))
        XCTAssertTrue(try XCTUnwrap(Achievement.named("souvenirShop")).isMet(by: facts))
        XCTAssertFalse(try XCTUnwrap(Achievement.named("fiveStars")).isMet(by: facts))
        XCTAssertEqual(try XCTUnwrap(Achievement.named("fiveStars")).progressText(of: facts), "4.5 / 5.0 ★")
        facts.subsidiaries = 2
        facts.subsidiaryKinds = 2
        facts.bestSubsidiaryProfit = Money(120_000_000)
        XCTAssertTrue(try XCTUnwrap(Achievement.named("firstSubsidiary")).isMet(by: facts))
        XCTAssertFalse(try XCTUnwrap(Achievement.named("allBusinesses")).isMet(by: facts))
        XCTAssertEqual(try XCTUnwrap(Achievement.named("businessProfit")).progressText(of: facts), "\(Money(120_000_000).moneyText) / \(Money(300_000_000).moneyText)")
    }

    /// Review J: "In Business" and "Group" name a department store, a
    /// hotel and an amusement park; a temple and a night market are
    /// businesses too (decision 361 and its sequel) but count towards
    /// neither, so a temple, a night market and a hotel are not a group.
    func testATempleOrANightMarketIsNotOneOfTheNamedBusinesses() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 1_000_000_000_000))
        world.setEconomyMode(.management)
        // Decision 689: a sight is built only where tourists come.
        world.setTourism([Attraction(id: AttractionID(rawValue: 1), name: "x", englishName: "x", point: PlanPoint(x: 120_000, y: 2_000), kind: .town, baseStars: 300)])
        try world.placeBuilding(.temple, at: PlanPoint(x: 20_000, y: 20_000))
        try world.placeBuilding(.nightMarket, at: PlanPoint(x: 40_000, y: 20_000))
        var facts = AchievementFacts(world: world)
        XCTAssertFalse(try XCTUnwrap(Achievement.named("firstSubsidiary")).isMet(by: facts))
        try world.placeBuilding(.hotel, at: PlanPoint(x: 60_000, y: 20_000))
        facts = AchievementFacts(world: world)
        XCTAssertTrue(try XCTUnwrap(Achievement.named("firstSubsidiary")).isMet(by: facts))
        XCTAssertFalse(try XCTUnwrap(Achievement.named("allBusinesses")).isMet(by: facts))
        try world.placeBuilding(.departmentStore, at: PlanPoint(x: 80_000, y: 20_000))
        try world.placeBuilding(.amusementPark, at: PlanPoint(x: 100_000, y: 40_000))
        XCTAssertTrue(try XCTUnwrap(Achievement.named("allBusinesses")).isMet(by: AchievementFacts(world: world)))
    }

    func testAWorldWithAttractionsIsRead() throws {
        var world = GameWorld.newGame(eventSeed: 1)
        world.setTourism(nil)
        XCTAssertFalse(AchievementFacts(world: world).hasTourism)
        world.foundAttractions(seed: 1)
        let facts = AchievementFacts(world: world)
        XCTAssertTrue(facts.hasTourism)
        XCTAssertGreaterThan(facts.bestStars, 0)
        XCTAssertEqual(facts.touristsInAYear, 0)
    }
}

extension AchievementsTests {
    func testTheRollingStockMarksAndWhereTheyAreListed() throws {
        var facts = AchievementFacts()
        facts.trainTypes = 3
        facts.longestTrainCars = 8
        facts.rollingStockCost = Money(360_000_000)
        XCTAssertFalse(try XCTUnwrap(Achievement.named("mixedFleet")).isMet(by: facts), "not where trains are priced flat")
        facts.hasRollingStockEconomics = true
        XCTAssertTrue(try XCTUnwrap(Achievement.named("mixedFleet")).isMet(by: facts))
        facts.hasRollingStockEconomics = false
        XCTAssertFalse(try XCTUnwrap(Achievement.named("longTrain")).isMet(by: facts))
        XCTAssertEqual(try XCTUnwrap(Achievement.named("fleetInvestment")).progressText(of: facts), "\(Money(360_000_000).moneyText) / \(Money(1_500_000_000).moneyText)")
        let mixed = try XCTUnwrap(Achievement.named("mixedFleet"))
        XCTAssertTrue(mixed.isListed(for: nil), "the start screen lists every one")
        XCTAssertFalse(mixed.isListed(for: facts))
        facts.hasRollingStockEconomics = true
        XCTAssertTrue(mixed.isListed(for: facts))
        XCTAssertTrue(try XCTUnwrap(Achievement.named("firstFare")).isListed(for: facts))
    }

    func testAWorldPricingItsTrainsIsRead() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        world.setRollingStockEconomics(true)
        let facts = AchievementFacts(world: world)
        XCTAssertTrue(facts.hasRollingStockEconomics)
        XCTAssertEqual(facts.trainTypes, 1)
        XCTAssertEqual(facts.longestTrainCars, 4)
    }
}

extension AchievementsTests {
    /// Decision 180's later fix: the three rolling-stock marks are had only
    /// where trains are priced by type. A challenge or an old save prices
    /// them flat, but a train there still takes ten cars or a type, free.
    @MainActor
    func testTheRollingStockMarksAreNotHadWhereTrainsArePricedFlat() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        world.setRollingStockEconomics(false)
        let train = try world.purchaseTrain(named: "Long").id
        try world.setTrainCars(train, to: 10)
        XCTAssertEqual(AchievementFacts(world: world).longestTrainCars, 10)
        launcher.checkAchievements(of: GameSession(world: world, language: .english))
        XCTAssertNil(launcher.achievements.unlocked["longTrain"], "not listed in this game, so not had in it")

        world.setRollingStockEconomics(true)
        launcher.checkAchievements(of: GameSession(world: world, language: .english))
        XCTAssertNotNil(launcher.achievements.unlocked["longTrain"])
    }
}

extension AchievementsTests {
    /// "Five Stars" reads a sight's rating as the game shows it, with the
    /// quarter star of each hotel near it (decision 174).
    func testTheBestStarsCountTheHotelsNearASight() throws {
        var world = try makeWorld(width: 40_960, height: 8_192, balance: Money(100_000_000))
        let sight = Attraction(id: AttractionID(rawValue: 1), name: "古蹟", englishName: "Sight",
                               point: PlanPoint(x: 30_000, y: 4_096), kind: .town, baseStars: 375)
        world.setTourism([sight])
        try world.placeBuilding(.hotel, at: PlanPoint(x: 30_000, y: 6_000))
        let rated = world.stars(of: try XCTUnwrap(world.attraction(id: sight.id)))
        XCTAssertEqual(rated, 400)
        XCTAssertEqual(AchievementFacts(world: world).bestStars, rated)
    }

    /// A ring's length runs back from its last stop to its first.
    func testARingLineIsMeasuredAllTheWayRound() throws {
        var world = try makeWorld(width: 131_072, height: 131_072, balance: Money(100_000_000))
        var stops: [StationID] = []
        for (index, (x, y)) in [(1_000, 1_000), (65_000, 1_000), (65_000, 65_000)].enumerated() {
            stops.append(try world.buildStation(named: "S\(index)", at: PlanPoint(x: Int64(x), y: Int64(y))).id)
        }
        let line = try world.createLine(named: "Ring", stops: stops)
        XCTAssertEqual(AchievementFacts(world: world).longestLineMetres, 2_000)
        try world.setLineRing(line.id, to: true)
        XCTAssertEqual(AchievementFacts(world: world).longestLineMetres, 2_000 + 1_414)
    }
}
