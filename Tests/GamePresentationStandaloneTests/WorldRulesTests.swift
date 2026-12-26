import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2257: the money rules and the deeper economy (GameCore's
/// decisions 1800 and 1802) where the player sets them: the new game's
/// options, the settings, the messages after a demolition, the prices shown
/// and the express switch.
final class WorldRulesTests: XCTestCase {
    private let languages: [DisplayLanguage] = [.english, .traditionalChinese, .japanese]

    // MARK: - The presets and steps

    func testEachPresetIsKnownByItsRules() {
        for preset in WorldRulePreset.allCases {
            guard let rules = preset.modifiers else {
                XCTAssertEqual(preset, .custom)
                continue
            }
            XCTAssertEqual(WorldRulePreset(of: rules), preset)
        }
        XCTAssertEqual(WorldRulePreset(of: WorldRuleModifiers(revenueMultiplierPermille: 1_500)), .custom)
        // Trains never retire yet, so that does not tell two rules apart.
        XCTAssertEqual(WorldRulePreset(of: WorldRuleModifiers(noVehicleRetirement: true)), .standard)
    }

    func testTheStepsAreAllowedAndKeepAValueOfTheirOwn() {
        for value in WorldRuleSteps.revenue { XCTAssertTrue(WorldRuleModifiers.revenueRange.contains(value)) }
        for value in WorldRuleSteps.costs { XCTAssertTrue(WorldRuleModifiers.costRange.contains(value)) }
        for value in WorldRuleSteps.windows { XCTAssertTrue(WorldRuleModifiers.refundWindowRange.contains(value)) }
        XCTAssertEqual(WorldRuleSteps.offering([1, 3], and: 3), [1, 3])
        XCTAssertEqual(WorldRuleSteps.offering([1, 3], and: 2), [1, 2, 3])
        XCTAssertEqual(WorldRuleSteps.shareText(1_250, isCost: true, in: .english), "125%")
        XCTAssertEqual(WorldRuleSteps.shareText(333, isCost: true, in: .english), "33.3%")
        XCTAssertEqual(WorldRuleSteps.shareText(0, isCost: true, in: .traditionalChinese), "免費")
        XCTAssertEqual(WorldRuleSteps.windowText(60, in: .traditionalChinese), "60 秒")
        XCTAssertEqual(WorldRuleSteps.windowText(3_600, in: .english), "1 hour")
        XCTAssertEqual(WorldRuleSteps.windowText(86_400, in: .english), "1 day")
    }

    func testTheRefundSwitchGivesTheUsualShareForAMinute() {
        var rules = WorldRuleModifiers.standard
        XCTAssertFalse(rules.refundsMisbuilds)
        rules.refundsMisbuilds = true
        XCTAssertEqual(rules, .forgivingBuilder)
        rules.refundsMisbuilds = false
        XCTAssertFalse(rules.refundsMisbuilds)
        XCTAssertEqual(rules.misbuildRefundWindowSeconds, 0)
    }

    func testOnlyEasierMoneyRulesCountNoFeats() {
        XCTAssertFalse(WorldRuleModifiers.standard.easesTheGame)
        XCTAssertFalse(WorldRuleModifiers.forgivingBuilder.easesTheGame, "Undo gives it all back anyway")
        XCTAssertTrue(WorldRuleModifiers.sandbox.easesTheGame)
        XCTAssertTrue(WorldRuleModifiers(revenueMultiplierPermille: 1_250).easesTheGame)
        XCTAssertTrue(WorldRuleModifiers(constructionCostMultiplierPermille: 750).easesTheGame)
        XCTAssertTrue(WorldRuleModifiers(maintenanceCostMultiplierPermille: 750).easesTheGame)
        XCTAssertFalse(WorldRuleModifiers(revenueMultiplierPermille: 500, constructionCostMultiplierPermille: 2_000).easesTheGame)
        XCTAssertNil(GameMenuLayout.achievementsNote(unlimitedFunds: false, wholeTaiwan: false, wholeMap: false, in: .english))
        XCTAssertNotNil(GameMenuLayout.achievementsNote(unlimitedFunds: false, easedRules: true, wholeTaiwan: false, wholeMap: false, in: .english))
    }

    // MARK: - A new game

    func testANewGameIsAsItWasUnlessChosenOtherwise() throws {
        let options = NewGameOptions()
        XCTAssertEqual(options.worldRules, .standard)
        XCTAssertFalse(options.economyDepth)
        var world = GameWorld.newGame(eventSeed: 7)
        options.apply(to: &world)
        XCTAssertEqual(world.ruleModifiers, .standard)
        XCTAssertFalse(world.economyDepth)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        XCTAssertNil(json["ruleModifiers"])
        XCTAssertNil(json["economyDepth"])
    }

    func testANewGameTakesTheRulesChosen() throws {
        var options = NewGameOptions()
        options.worldRules = WorldRuleModifiers(revenueMultiplierPermille: 1_500, constructionCostMultiplierPermille: 500)
        options.economyDepth = true
        let kept = try JSONDecoder().decode(NewGameOptions.self, from: JSONEncoder().encode(options))
        XCTAssertEqual(kept, options)
        var world = GameWorld.newGame(eventSeed: 7)
        kept.apply(to: &world)
        XCTAssertEqual(world.ruleModifiers, options.worldRules)
        XCTAssertTrue(world.economyDepth)
        XCTAssertEqual(world.economyDepthState?.seed, 7)
        XCTAssertEqual(world.economyDepthState?.regionMultiplier, 1)
        for language in languages {
            let summary = kept.summary(in: language)
            XCTAssertTrue(summary.contains(WorldRulePreset.custom.title(in: language)), summary)
        }
        // Options kept before this decision had neither.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(options)) as? [String: Any])
        old["worldRules"] = nil
        old["economyDepth"] = nil
        let read = try JSONDecoder().decode(NewGameOptions.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(read.worldRules, .standard)
        XCTAssertFalse(read.economyDepth)
    }

    func testANetworkFromAFriendStartsWithTheStandardMoneyRules() throws {
        var sent = GameWorld.newGame(eventSeed: 7)
        let stops = [
            try sent.buildStation(named: "Low", at: PlanPoint(x: 20_000, y: 500_000)).id,
            try sent.buildStation(named: "High", at: PlanPoint(x: 120_000, y: 500_000)).id,
        ]
        let line = try sent.createLine(named: "Hill", stops: stops).id
        sent.setRuleModifiers(.sandbox)
        sent.setEconomyDepth(true, seed: 5, regionMultiplier: 2)
        // A contract in hand, put straight into the world.
        var contract = GovernmentContract(id: 1, kind: .lowEmission, line: line, reward: Money(900_000_000), offeredDay: 0)
        contract.acceptedAt = GameTime(minutes: 0)
        sent.economyDepthState!.active = [contract]
        sent.economyDepthState!.nextID = 2
        let data = try SaveLibrary.encode(sent, at: Date(timeIntervalSince1970: 0))
        let world = try SharedNetwork(data: data).newGameWorld()
        XCTAssertEqual(world.ruleModifiers, .standard)
        let depth = try XCTUnwrap(world.economyDepthState)
        XCTAssertEqual([Int64(depth.seed), depth.regionMultiplier], [5, 2])
        XCTAssertTrue(depth.active.isEmpty)
    }

    // MARK: - The settings

    @MainActor
    func testTheSettingsSetTheRulesOfTheGameBeingPlayed() throws {
        let session = GameSession(world: .newGame(eventSeed: 7), language: .english)
        XCTAssertFalse(session.worldRulesAreFixed)
        session.setWorldRules(.forgivingBuilder)
        XCTAssertEqual(session.world.ruleModifiers, .forgivingBuilder)
        XCTAssertEqual(session.message?.text, "Money rules: Forgiving building.")
        session.undo()
        XCTAssertEqual(session.world.ruleModifiers, .standard)
        session.setEconomyDepth(true)
        XCTAssertTrue(session.world.economyDepth)
        XCTAssertFalse(session.economyDepthHoldsSomething)
        session.setEconomyDepth(false)
        XCTAssertFalse(session.world.economyDepth)
    }

    @MainActor
    func testAChallengesRulesAreFixed() throws {
        let challenge = try XCTUnwrap(Challenge.sandbox.first)
        let session = GameSession(world: .newGame(challenge: challenge, eventSeed: 7), language: .english)
        XCTAssertTrue(session.worldRulesAreFixed)
        session.setWorldRules(.sandbox)
        session.setEconomyDepth(true)
        XCTAssertEqual(session.world.ruleModifiers, .standard)
        XCTAssertFalse(session.world.economyDepth)
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(session.message?.text, session.worldRulesFixedText)
    }

    @MainActor
    func testFreePlayHasNoDeeperEconomy() throws {
        var world = GameWorld.newGame(eventSeed: 7)
        world.setEconomyMode(.free)
        let session = GameSession(world: world, language: .english)
        session.setEconomyDepth(true)
        XCTAssertFalse(session.world.economyDepth)
        XCTAssertEqual(session.message?.text, EconomyDepthText.managedOnly(in: .english))
    }

    // MARK: - A refund

    /// What the message says came back is what the balance gained.
    @MainActor
    func testADemolitionSaysWhatCameBack() throws {
        var world = try makeWorld(width: 20_480, height: 20_480, balance: 100_000_000)
        world.setEconomyMode(.management)
        world.setRuleModifiers(.forgivingBuilder)
        let from = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: 10_240, y: 4_096))
        try world.buildTrackEdge(from: from, to: to)
        try world.buildStation(named: "Port", at: PlanPoint(x: 6_144, y: 12_000))
        let session = GameSession(world: world, language: .english)
        func check(_ what: String, _ demolish: () -> Void) {
            let before = session.world.economy.balance
            demolish()
            let back = session.world.economy.balance - before
            XCTAssertGreaterThan(back, .zero, what)
            XCTAssertEqual(session.message?.text.hasSuffix(" 75% of the price came back: \(back.moneyText)."), true, "\(what): \(session.message?.text ?? "")")
        }
        XCTAssertTrue(session.placeBuilding(at: PlanPoint(x: 14_000, y: 14_000)))
        let building = try XCTUnwrap(session.world.placedBuildings.first?.id)
        check("building") { session.demolishBuilding(building) }
        session.selectStation(StationID(rawValue: 1))
        check("station") { session.removeSelectedStation() }
        session.selectTool(.network)
        session.setNetworkMode(.remove)
        session.tapNetwork(at: PlanPoint(x: 6_144, y: 4_096), reach: 512)
        check("track") { session.removeNetworkEdge() }
    }

    @MainActor
    func testNothingIsSaidWhereNothingCameBack() throws {
        for (rules, wait) in [(WorldRuleModifiers.standard, Int64(0)), (.sandbox, 0), (.forgivingBuilder, 2)] {
            var world = try makeWorld(width: 20_480, height: 20_480, balance: 100_000_000, speed: .normal)
            world.setRuleModifiers(rules)
            try world.buildStation(named: "Port", at: PlanPoint(x: 6_144, y: 12_000))
            // Two minutes on, the time to change one's mind is over.
            if wait > 0 { try world.advance(ticks: Int(wait) * 60) }
            let session = GameSession(world: world, language: .traditionalChinese)
            session.selectStation(StationID(rawValue: 1))
            session.removeSelectedStation()
            XCTAssertTrue(session.world.stations.isEmpty)
            XCTAssertEqual(session.message?.text.contains("退還"), false, session.message?.text ?? "")
        }
    }

    // MARK: - The prices shown

    func testThePricesShownAreThoseCharged() throws {
        var world = GameWorld.newGame(eventSeed: 7)
        let full = world.freightYardPrice
        XCTAssertEqual(full, Freight.facilityCost)
        world.setRuleModifiers(WorldRuleModifiers(constructionCostMultiplierPermille: 500))
        XCTAssertEqual(world.freightYardPrice, Money(full.amount / 2))
        XCTAssertEqual(world.souvenirShopPrice, Money(Tourism.souvenirCost / 2))
        world.setRuleModifiers(.sandbox)
        XCTAssertEqual(world.freightYardPrice, .zero)
    }

    @MainActor
    func testTheMessageAfterBuildingNamesThePriceCharged() throws {
        var world = try makeWorld(width: 20_480, height: 20_480, balance: Money(Freight.facilityCost.amount * 2))
        world.setRuleModifiers(WorldRuleModifiers(constructionCostMultiplierPermille: 500))
        world.enableFreight()
        try world.buildStation(named: "Port", at: PlanPoint(x: 6_144, y: 12_000))
        let session = GameSession(world: world, language: .english)
        session.selectStation(StationID(rawValue: 1))
        let before = session.world.economy.balance
        session.buildFreightYardAtSelectedStation()
        let paid = before - session.world.economy.balance
        XCTAssertEqual(paid, Money(Freight.facilityCost.amount / 2))
        XCTAssertEqual(session.message?.text, "Port has a freight yard for \(paid.moneyText).")
    }

    /// Where nothing costs anything there is nothing to borrow for.
    func testNoStarterLoanWithoutCosts() {
        for (rules, borrows) in [(WorldRuleModifiers.standard, true), (.sandbox, false)] {
            var world = GameWorld.newGame(eventSeed: 7)
            world.setRuleModifiers(rules)
            var borrowed = false
            for city in OverseasMap.allCases where !borrowed {
                borrowed = RegionalStarterLoan.apply(to: &world, city: city) != nil
            }
            XCTAssertEqual(borrowed, borrows)
        }
    }

    // MARK: - Express cargo

    @MainActor
    func testAYardSendsExpressOnlyInTheDeeperEconomy() throws {
        var world = try makeWorld(width: 20_480, height: 20_480, balance: Money(Freight.facilityCost.amount * 2))
        world.setEconomyMode(.management)
        world.enableFreight()
        let port = try world.buildStation(named: "Port", at: PlanPoint(x: 6_144, y: 12_000)).id
        XCTAssertFalse(world.offersFreightExpress(at: port), "no yard yet")
        try world.buildFreightFacility(at: port)
        XCTAssertFalse(world.offersFreightExpress(at: port), "the deeper economy is off")
        let session = GameSession(world: world, language: .english)
        session.selectStation(port)
        session.setFreightExpressAtSelectedStation(true)
        XCTAssertFalse(session.world.sendsExpress(at: port))
        session.setEconomyDepth(true)
        XCTAssertTrue(session.world.offersFreightExpress(at: port))
        session.setFreightExpressAtSelectedStation(true)
        XCTAssertTrue(session.world.sendsExpress(at: port))
        XCTAssertEqual(session.message?.text, "Port's yard sends express cargo.")
        XCTAssertTrue(session.economyDepthHoldsSomething)
        session.setFreightExpressAtSelectedStation(false)
        XCTAssertFalse(session.world.sendsExpress(at: port))
        for language in languages {
            let help = GameWorld.freightExpressHelp(in: language)
            XCTAssertTrue(help.contains("40") && help.contains("3"), help)
        }
    }

    // MARK: - Three languages

    func testEveryWordIsInThreeLanguages() {
        func check(_ text: (DisplayLanguage) -> String, _ name: String) {
            let texts = languages.map(text)
            XCTAssertEqual(Set(texts).count, 3, "\(name): \(texts)")
            XCTAssertFalse(texts.contains(""), name)
        }
        for preset in WorldRulePreset.allCases {
            check(preset.explanation, preset.rawValue)
        }
        check(EconomyDepthText.explanation, "depth")
        check(EconomyDepthText.managedOnly, "managed only")
        check(EconomyDepthText.turnOffWarning, "turn off")
        check(GameWorld.freightExpressHelp, "express")
        check(GameEconomy.easedRulesUncountedText, "uncounted")
    }
}
