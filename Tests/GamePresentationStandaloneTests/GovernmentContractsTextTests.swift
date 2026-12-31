import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2257: the government's contracts (GameCore's decision 1802) as
/// the economy panel lists them, and the session's commands.
final class GovernmentContractsTextTests: XCTestCase {
    private let languages: [DisplayLanguage] = [.english, .traditionalChinese, .japanese]
    private let hill = LineID(rawValue: 1)

    /// A managed company with the line "Hill" and an airport, on 1 January's
    /// first minute, the deeper economy on.
    private func world() throws -> GameWorld {
        var world = GameWorld.newGame(eventSeed: 7)
        let low = try world.buildStation(named: "Low", at: PlanPoint(x: 20_000, y: 500_000)).id
        let high = try world.buildStation(named: "High", at: PlanPoint(x: 120_000, y: 500_000)).id
        XCTAssertEqual(try world.createLine(named: "Hill", stops: [low, high]).id, hill)
        world.airports = [Airport(
            id: 1, name: "山海機場", englishName: "Shanhai Airport", point: PlanPoint(x: 120_000, y: 506_400), dailyPassengers: 1_000, dailyFlights: 10,
            destinations: [AirDestination(name: "外地", englishName: "Away", isDomestic: false, yearlyPassengers: 1_000_000, yearlyFlights: 1_000)]
        )]
        world.setEconomyDepth(true, seed: 7, regionMultiplier: 1)
        return world
    }

    @discardableResult
    private func contract(_ kind: GovernmentContractKind, in world: inout GameWorld, taken day: Int64? = nil, change: (inout GovernmentContract) -> Void = { _ in }) -> Int {
        let id = world.economyDepthState!.nextID
        var contract = GovernmentContract(
            id: id, kind: kind, line: kind == .airportLink ? nil : hill, airport: kind == .airportLink ? 1 : nil,
            reward: Money(kind == .ruralBranch ? 900_000_000 : 1_500_000_000), offeredDay: day ?? 0
        )
        contract.acceptedAt = day.map { GameTime(minutes: $0 * 1_440 + 600) }
        change(&contract)
        if day == nil { world.economyDepthState!.offer = contract } else { world.economyDepthState!.active.append(contract) }
        world.economyDepthState!.nextID += 1
        return id
    }

    private func board(_ world: GameWorld, _ language: DisplayLanguage = .english) throws -> GovernmentContractsBoard {
        try XCTUnwrap(GovernmentContractsBoard(world: world, language: language))
    }

    func testThereIsNoBoardWithoutTheDeeperEconomy() {
        XCTAssertNil(GovernmentContractsBoard(world: .newGame(eventSeed: 7), language: .english))
    }

    func testTheFirstMonthHasNothingOnOffer() throws {
        let board = try board(try world())
        XCTAssertTrue(board.offers.isEmpty)
        XCTAssertTrue(board.active.isEmpty)
        XCTAssertTrue(board.hasRoom)
        XCTAssertEqual(board.handText, "In hand 0 of 2")
        XCTAssertEqual(board.totalsText, "Subsidies so far \(Money.zero.moneyText)")
        XCTAssertNil(board.punctualityText)
    }

    func testAnOfferSaysWhatMeetsItWhatItPaysAndHowLongItStands() throws {
        var world = try world()
        contract(.airportLink, in: &world)
        let row = try XCTUnwrap(board(world).offers.first)
        XCTAssertEqual(row.title, "Airport link reward: Shanhai Airport")
        XCTAssertTrue(row.detail.contains("36 passenger trains a day for 7 days in a row"), row.detail)
        XCTAssertEqual(row.rewardText, "Pays \(Money(1_500_000_000).moneyText)")
        XCTAssertFalse(row.isActive)
        XCTAssertNil(row.progressText)
        XCTAssertEqual(row.daysLeft, 31, "until February's")
        XCTAssertEqual(row.daysLeftText, "Open for 31 more days")
        let chinese = try XCTUnwrap(board(world, .traditionalChinese).offers.first)
        XCTAssertEqual(chinese.title, "機場聯絡線獎勵：山海機場")
    }

    /// Half of each day's loss, at the average of the last week's days on
    /// record: NT$40,000 and NT$20,000 lost make NT$15,000 a day, 180 days
    /// NT$2,700,000.
    func testARuralBranchsSubsidyIsEstimatedFromLastWeek() throws {
        var world = try world()
        world.setLineAccounts(true)
        contract(.ruralBranch, in: &world)
        XCTAssertNil(world.estimatedRuralSubsidy(of: try XCTUnwrap(world.economyDepthState?.offer), regionMultiplier: 1), "nothing on record")
        XCTAssertFalse(try XCTUnwrap(board(world).offers.first).rewardText.contains("about"))
        world.clock = GameClock(now: GameTime(minutes: 10 * 1_440), speed: .normal)
        for (day, loss) in [(Int64(2), Int64(90_000_000)), (8, 4_000_000), (9, 2_000_000)] {
            var tally = LineTally()
            tally.operatingCost = Money(loss)
            let index = world.lineAccounts!.index(of: hill)
            world.lineAccounts!.lines[index].record(tally, day: day)
        }
        XCTAssertEqual(world.estimatedRuralSubsidy(of: try XCTUnwrap(world.economyDepthState?.offer), regionMultiplier: 1), Money(270_000_000))
        let text = try XCTUnwrap(board(world).offers.first).rewardText
        XCTAssertTrue(text.hasSuffix("; about \(Money(270_000_000).moneyText) at last week's loss"), text)
    }

    func testAContractInHandShowsItsProgressAndItsDays() throws {
        var world = try world()
        contract(.ruralBranch, in: &world, taken: 0) { $0.shortDays = 2; $0.runsToday = 5; $0.progress = 88; $0.earned = Money(1_000_000) }
        contract(.lowEmission, in: &world, taken: 0) { $0.progress = 15 }
        world.clock = GameClock(now: GameTime(minutes: 91 * 1_440), speed: .normal)
        let board = try board(world)
        XCTAssertFalse(board.hasRoom)
        XCTAssertEqual(board.handText, "In hand 2 of 2")
        let rural = board.active[0], clean = board.active[1]
        // Days 1 to 180; on day 91 the 90 days from it on are left.
        XCTAssertEqual(rural.daysLeft, 90)
        XCTAssertEqual(rural.progress, 500)
        XCTAssertEqual(rural.progressText, "Today 5 / 16 runs · 88 days met")
        XCTAssertEqual(rural.earnedText, "Earned so far \(Money(1_000_000).moneyText)")
        XCTAssertEqual(rural.warning, "Too few trains for 2 days: it ends after 3 in a row.")
        XCTAssertEqual(clean.daysLeft, 30)
        XCTAssertEqual(clean.progress, 500)
        XCTAssertEqual(clean.progressText, "15 / 30 days in a row")
        XCTAssertNil(clean.warning)
        XCTAssertTrue(clean.accessibilityText.contains(clean.title) && clean.accessibilityText.contains("30 days left"))
    }

    func testTheDayItIsTakenDoesNotCount() throws {
        var world = try world()
        contract(.lowEmission, in: &world, taken: 0)
        XCTAssertEqual(try board(world).active[0].daysLeft, GovernmentContracts.days(of: .lowEmission))
    }

    @MainActor
    func testTakingOnAndTurningDown() throws {
        var world = try world()
        let id = contract(.lowEmission, in: &world)
        let session = GameSession(world: world, language: .english)
        session.acceptGovernmentContract(id)
        XCTAssertEqual(session.world.economyDepthState?.active.map(\.id), [id])
        XCTAssertNil(session.world.economyDepthState?.offer)
        XCTAssertEqual(session.message?.text, "Contract taken on, starting tomorrow. Low-emission grant: Hill.")
        XCTAssertTrue(session.economyDepthHoldsSomething)
        session.declineGovernmentContract(id)
        XCTAssertEqual(session.world.economyDepthState?.active.count, 0)
        XCTAssertEqual(session.message?.text, "Contract given up. Low-emission grant: Hill.")
        let other = GameSession(world: world, language: .english)
        other.declineGovernmentContract(id)
        XCTAssertNil(other.world.economyDepthState?.offer)
        XCTAssertEqual(other.message?.text, "Contract turned down. Low-emission grant: Hill.")
    }

    @MainActor
    func testAThirdContractIsRefusedInItsOwnWords() throws {
        var world = try world()
        contract(.ruralBranch, in: &world, taken: 0)
        contract(.lowEmission, in: &world, taken: 0)
        let id = contract(.airportLink, in: &world)
        let session = GameSession(world: world, language: .english)
        session.acceptGovernmentContract(id)
        XCTAssertEqual(session.world.economyDepthState?.active.count, 2)
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(session.message?.text, GovernmentContractsBoard.fullText(in: .english))
    }

    func testTheLastResultsComeFirstAndAMetOneIsCelebrated() throws {
        let before = try world()
        var after = before
        for day in Int64(0)..<7 {
            var met = GovernmentContract(id: Int(day) + 1, kind: .airportLink, airport: 1, reward: Money(5_000_000), offeredDay: 0)
            met.acceptedAt = GameTime(minutes: 0)
            if day == 6 { met.earned = Money(5_000_000) }
            after.economyDepthState!.record(met, succeeded: day == 6, day: day)
        }
        let results = try board(after).results
        XCTAssertEqual(results.map(\.id), [7, 6, 5, 4, 3])
        XCTAssertEqual(results[0].text, "Met on day 7: \(Money(5_000_000).moneyText)")
        XCTAssertEqual(results[1].text, "Not met by day 6")
        XCTAssertEqual(GoalPulse.met(from: before, to: after, in: .english), ["Airport link reward: Shanhai Airport"])
    }

    func testEveryKindIsInThreeLanguages() throws {
        for kind in GovernmentContractKind.allCases {
            var world = try world()
            contract(kind, in: &world)
            let rows = try languages.map { try XCTUnwrap(board(world, $0).offers.first) }
            XCTAssertEqual(Set(rows.map(\.title)).count, 3, "\(rows.map(\.title))")
            XCTAssertEqual(Set(rows.map(\.detail)).count, 3, "\(rows.map(\.detail))")
            XCTAssertEqual(Set(rows.map(\.rewardText)).count, 3, "\(rows.map(\.rewardText))")
        }
        for text in [GovernmentContractsBoard.title, GovernmentContractsBoard.emptyText, GovernmentContractsBoard.fullText, GovernmentContractsBoard.help] {
            XCTAssertEqual(Set(languages.map { text($0) }).count, 3)
        }
    }
}
