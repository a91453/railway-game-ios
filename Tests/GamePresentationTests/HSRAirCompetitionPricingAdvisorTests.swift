import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1616: decision 1578's corridor pricing read against the
/// player's network (``HSRAirCompetitionPricingAdvisor``,
/// ``GameWorld/corridorCompetitionInsight(for:in:)``,
/// ``GameWorld/airRouteRailCompetitionHint(for:km:in:)``), and the economy
/// panel's and the air route offer's lines that show it.
@MainActor
final class HSRAirCompetitionPricingAdvisorTests: XCTestCase {
    private static let unitsPerKm = WorldCoordinate.unitsPerMetre * 1_000

    /// A managed world with a station at each of `kms` (kilometres along a
    /// straight line) and one line calling at them all.
    private func world(kms: [Int64], managed: Bool = true) throws -> (world: GameWorld, line: LineID, stops: [StationID]) {
        var world = try GameWorld(
            bounds: WorldBounds(width: WorldBounds.maximumSide, height: 4_096),
            economy: GameEconomy(balance: 10_000_000_000, costs: testCosts)
        )
        var stops: [StationID] = []
        for (index, km) in kms.enumerated() {
            stops.append(try world.buildStation(named: "S\(index)", at: PlanPoint(x: 64_000 + km * Self.unitsPerKm, y: 2_048)).id)
        }
        let line = try world.createLine(named: "Main", stops: stops).id
        if managed { world.setEconomyMode(.management) }
        return (world, line, stops)
    }

    private func insight(_ world: GameWorld, _ rules: FareRules? = nil) throws -> CorridorPricingCompetitionInsight {
        try XCTUnwrap(world.corridorCompetitionInsight(for: rules, in: .english))
    }

    // MARK: No corridor

    func testNoPassengerLineOrFreePlayGivesNothing() throws {
        var empty = try GameWorld(bounds: WorldBounds(width: 40_960, height: 4_096), economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        empty.setEconomyMode(.management)
        XCTAssertNil(empty.corridorCompetitionInsight(in: .english), "no line, no corridor")
        let free = try world(kms: [0, 345], managed: false).world
        XCTAssertNil(free.corridorCompetitionInsight(in: .english), "fares change nothing in free play")
        // A freight line is no corridor.
        var goods = try world(kms: [0, 345])
        goods.world.enableFreight()
        try goods.world.setLineFreight(goods.line, to: true)
        XCTAssertNil(goods.world.corridorCompetitionInsight(in: .english))
    }

    // MARK: Distance, tier and the engine's quote

    func testAHighSpeedLineIsQuotedAtItsMeasuredLengthAgainstFlights() throws {
        var built = try world(kms: [0, 120, 345])
        try built.world.setLinePerformance(built.line, to: .highSpeed)
        let insight = try insight(built.world)
        XCTAssertEqual(insight.line, built.line)
        XCTAssertEqual(insight.km, 345, "stop to stop along the stations")
        XCTAssertEqual(insight.tier, .highSpeedShinkansen)
        XCTAssertEqual(insight.pattern, .allStop, "no pattern passes a station")
        XCTAssertTrue(insight.comparesWithFlights)
        XCTAssertEqual(insight.delaySource, .noRecord)
        XCTAssertEqual(insight.averageDelayMinutes, 0)
        XCTAssertTrue(insight.isPunctual)
        // The engine's own quote of that corridor, at its reference fare.
        let expected = HSRAirCompetitionPricingEngine.quote(HSRAirCompetitionPricingAdvisor.corridorCase(
            tier: .highSpeedShinkansen, pattern: .allStop, km: 345, delayMinutes: 0, railFare: 0
        ))
        XCTAssertEqual(Result<HSRAirCompetitionPricingQuote, HSRAirCompetitionPricingRejection>.success(insight.quote), expected)
        XCTAssertTrue(insight.quote.sharesConserve)
        XCTAssertEqual(insight.railDelayPenaltyMinutes, 0)
        XCTAssertEqual(insight.railTolerancePermille, 1_250, "punctual: room for a premium")
        // The fare is GameCore's own between the two farthest stations.
        let fare = try XCTUnwrap(built.world.tripFare(from: built.stops[0], to: built.stops[2], highSpeed: true))
        XCTAssertEqual(insight.health.fareNow, fare)
        XCTAssertEqual(insight.health.fareProposed, fare)
        XCTAssertEqual(insight.health.fareCeiling, Money(fare.amount * 1_250 / 1_000 / 100 * 100))
        XCTAssertEqual(insight.health.level, .premiumRoom)
        XCTAssertNotNil(insight.texts.air)
        XCTAssertTrue(insight.texts.corridor.contains("345 km"), insight.texts.corridor)
        XCTAssertTrue(insight.texts.delay.contains("No delays recorded yet"), insight.texts.delay)
    }

    func testAPatternThatPassesStationsMakesAFasterHighSpeedService() throws {
        var built = try world(kms: [0, 60, 120, 180, 240, 300])
        try built.world.setLinePerformance(built.line, to: .highSpeed)
        try built.world.addLinePattern(built.line, calling: [0, 2, 5])
        XCTAssertEqual(try insight(built.world).pattern, .superExpress, "passes 3 of the 4 stations between the ends")

        var semi = try world(kms: [0, 60, 120, 180, 240, 300])
        try semi.world.setLinePerformance(semi.line, to: .highSpeed)
        try semi.world.addLinePattern(semi.line, calling: [0, 1, 2, 3, 5])
        XCTAssertEqual(try insight(semi.world).pattern, .semiFast, "passes 1 of 4")
    }

    func testOrdinaryLinesTakeTheirTierFromTheirTrainsAndLength() throws {
        // A short line of standard trains: a local service, set against a
        // parallel line, so nothing is said of flights.
        let local = try insight(try world(kms: [0, 40]).world)
        XCTAssertEqual(local.km, 40)
        XCTAssertEqual(local.tier, .commuterLocal)
        XCTAssertEqual(local.rival, .parallelRail)
        XCTAssertNil(local.texts.air)

        // A pattern that passes a station: a rapid service.
        var rapid = try world(kms: [0, 30, 60])
        try rapid.world.addLinePattern(rapid.line, calling: [0, 2])
        XCTAssertEqual(try insight(rapid.world).tier, .rapidRegional)

        // A train of the Tze-Chiang's fare class: a limited express.
        var express = try world(kms: [0, 100])
        let train = try express.world.purchaseTrain(named: "Tze-Chiang", as: .emu3000).id
        try express.world.assignTrain(train, to: express.line)
        XCTAssertEqual(try insight(express.world).tier, .limitedExpress)

        // Longer than a local service runs (150 km): the next tier that
        // runs that far; longer than a rapid service (300 km), a limited
        // express, now against flights.
        XCTAssertEqual(try insight(try world(kms: [0, 200]).world).tier, .rapidRegional)
        let long = try insight(try world(kms: [0, 345]).world)
        XCTAssertEqual(long.tier, .limitedExpress)
        XCTAssertTrue(long.comparesWithFlights)
    }

    func testTheLongestLineIsTheCorridor() throws {
        var built = try world(kms: [0, 50])
        let far = try built.world.buildStation(named: "Far", at: PlanPoint(x: 64_000 + 400 * Self.unitsPerKm, y: 2_048)).id
        let long = try built.world.createLine(named: "Long", stops: [built.stops[0], far]).id
        XCTAssertEqual(try insight(built.world).line, long)
        XCTAssertEqual(try insight(built.world).km, 400)
    }

    func testEqualLengthUsesLowerIDUntilStopsChange() throws {
        var built = try world(kms: [0, 20, 60])
        let reverse = try built.world.createLine(named: "Reverse", stops: Array(built.stops.reversed())).id
        XCTAssertEqual(try insight(built.world).line, built.line)
        try built.world.setLineStops(built.line, to: [built.stops[0], built.stops[1]])
        XCTAssertEqual(try insight(built.world).line, reverse)
    }

    // MARK: Delays and the fare riders will pay

    func testADelayedCorridorFeelsLongerAndHoldsALowerFare() throws {
        typealias Advisor = HSRAirCompetitionPricingAdvisor
        func quote(_ delay: Int) throws -> HSRAirCompetitionPricingQuote {
            try HSRAirCompetitionPricingEngine.quote(Advisor.corridorCase(
                tier: .highSpeedShinkansen, pattern: .superExpress, km: 515, delayMinutes: delay, railFare: 0
            )).get()
        }
        let onTime = try quote(0), late = try quote(12)
        XCTAssertEqual(late.railDelayPenaltyMinutes, 36, "12 min feels like 36")
        XCTAssertLessThan(late.railTolerancePermille, onTime.railTolerancePermille)
        XCTAssertLessThan(late.railFareCeiling, onTime.railFareCeiling)
        XCTAssertLessThan(late.railShareBps, onTime.railShareBps)
        XCTAssertLessThan(late.railSatisfactionPermille, onTime.railSatisfactionPermille)
        let text = Advisor.delayText(minutes: 12, felt: late.railDelayPenaltyMinutes, source: .finishedTrips(10), in: .english)
        XCTAssertTrue(text.contains("12 min") && text.contains("36 min"), text)
        XCTAssertTrue(Advisor.delayText(minutes: 1, felt: 3, source: .trainsRunning(2), in: .english).hasPrefix("On time"))
    }

    func testAFareAboveTheToleranceIsWarnedAndLosesShare() throws {
        let built = try world(kms: [0, 345])
        let now = try insight(built.world)
        // Twice the standard flat fare: 2,000‰ of the fare charged now, above
        // the punctual tolerance of 1,250‰.
        let dear = try insight(built.world, .flat(Money(FareRules.standardFare.amount * 2)))
        XCTAssertEqual(dear.health.fareProposed.amount, now.health.fareNow.amount * 2)
        XCTAssertEqual(dear.health.level, .overCeiling)
        XCTAssertEqual(dear.quote.railFare, dear.quote.railReferenceFare * 2)
        XCTAssertLessThan(dear.railShareBps, now.railShareBps)
        XCTAssertLessThan(dear.demandPermille, now.demandPermille)
        XCTAssertTrue(dear.texts.health.contains("expect fewer riders"), dear.texts.health)
        // The same fare as now is within what riders will pay.
        XCTAssertEqual(try insight(built.world, .standard).health.level, .premiumRoom)
    }

    // MARK: Flights

    private func anyListing() throws -> AirRouteListing {
        var taiwan = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, balance: Money(10_000_000_000), land: [], rules: .simple)
        taiwan.setEconomyMode(.management)
        return try XCTUnwrap(AirRouteMarket.listings(in: taiwan).first)
    }

    func testTheAirOfferSaysHowTrainsWouldShareACorridorOf150KmOrMore() throws {
        let listing = try anyListing()
        let plain = try world(kms: [0, 40]).world
        XCTAssertNil(plain.airRouteRailCompetitionHint(for: listing, km: 149, in: .english), "no flight under 150 km")
        XCTAssertNil(plain.airRouteRailCompetitionHint(for: listing, km: 3_001, in: .english), "farther than any train runs")
        // Without a high-speed line: an on-time direct one, the natural curve.
        let natural = try XCTUnwrap(HSRAirCompetitionPricingEngine.naturalRailShareBps(km: 1_300))
        let benchmark = try XCTUnwrap(plain.airRouteRailCompetitionHint(for: listing, km: 1_300, in: .english))
        XCTAssertTrue(benchmark.contains("on-time direct"), benchmark)
        XCTAssertTrue(benchmark.contains("about \((natural + 50) / 100)%"), benchmark)
        XCTAssertTrue(benchmark.contains("planes \((10_000 - natural + 50) / 100)%"), benchmark)
        // With the company's high-speed line: its pattern and its delays.
        var built = try world(kms: [0, 345])
        try built.world.setLinePerformance(built.line, to: .highSpeed)
        let own = try XCTUnwrap(built.world.airRouteRailCompetitionHint(for: listing, km: 345, in: .english))
        XCTAssertTrue(own.contains("like Main"), own)
        let share = try HSRAirCompetitionPricingEngine.quote(HSRAirCompetitionPricingAdvisor.corridorCase(
            tier: .highSpeedShinkansen, pattern: .allStop, km: 345, delayMinutes: 0, railFare: 0
        )).get().railShareBps
        XCTAssertTrue(own.contains("about \((share + 50) / 100)%"), own)
    }

    // MARK: Read only

    func testTheWorldAndTheSessionAreOnlyRead() throws {
        var built = try world(kms: [0, 120, 345])
        try built.world.setLinePerformance(built.line, to: .highSpeed)
        let before = built.world
        _ = built.world.corridorCompetitionInsight(for: .flat(Money(3_000)), in: .traditionalChinese)
        let listing = try anyListing()
        _ = built.world.airRouteRailCompetitionHint(for: listing, km: 800, in: .japanese)
        XCTAssertEqual(built.world, before)
        let session = GameSession(world: built.world)
        let sessionBefore = session.world
        XCTAssertEqual(session.corridorCompetitionInsight(for: nil, in: .english), built.world.corridorCompetitionInsight(in: .english))
        XCTAssertNotNil(session.airRouteRailCompetitionHint(for: listing, km: 800, in: .english))
        XCTAssertEqual(session.world, sessionBefore)
    }

    // MARK: The screens

    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    func testTheEconomyPanelShowsTheCorridorBesideTheDistanceFares() throws {
        let text = try source("EconomyPanel.swift")
        let fares = try XCTUnwrap(text.range(of: "private var faresSection: some View {"))
        let next = try XCTUnwrap(text[fares.upperBound...].range(of: "private var dayPassSection:"))
        let section = String(text[fares.lowerBound..<next.lowerBound])
        let demand = try XCTUnwrap(section.range(of: "fareDemandText(.distance(bands), id: \"economy.bandDemand\")"))
        let corridor = try XCTUnwrap(section.range(of: "corridorCompetitionText(inputs)"))
        XCTAssertLessThan(demand.lowerBound, corridor.lowerBound, "under the distance fares' demand")
        XCTAssertTrue(section.contains("proposedRules: .distance(bands)"))
        let task = try XCTUnwrap(section.range(of: ".task(id: refresh)"))
        let background = try XCTUnwrap(section.range(of: "Task.detached"))
        let quote = try XCTUnwrap(section.range(of: "world.corridorCompetitionInsight(for: inputs.proposedRules, in: language)"))
        XCTAssertLessThan(task.lowerBound, background.lowerBound)
        XCTAssertLessThan(background.lowerBound, quote.lowerBound)
        XCTAssertTrue(section.contains("withTaskCancellationHandler"))
        XCTAssertTrue(section.contains("guard !Task.isCancelled"))
        XCTAssertTrue(text.contains(".accessibilityIdentifier(\"economy.corridorCompetition\")"))
        for color in ["case .premiumRoom: Theme.success", "case .withinCeiling: Theme.textSecondary", "case .overCeiling: Theme.warning"] {
            XCTAssertTrue(text.contains(color), color)
        }
        // CRASH101: the block is no ViewThatFits and repeats nothing.
        let block = try XCTUnwrap(text.range(of: "private func corridorCompetitionText("))
        let helper = text[block.lowerBound..<fares.lowerBound]
        XCTAssertFalse(helper.contains("corridorCompetitionInsight("))
        XCTAssertFalse(helper.contains("ViewThatFits"))
        XCTAssertFalse(helper.contains("ForEach"))
    }

    func testTheAirOfferShowsTheRailLineFrom150Km() throws {
        let text = try source("RealLineAcquisitionCards.swift")
        let sheet = try XCTUnwrap(text.range(of: "struct AirRouteOfferSheet: View {"))
        let body = String(text[sheet.lowerBound...].prefix(3_000))
        XCTAssertTrue(body.contains("if km >= 150, let rail = session.airRouteRailCompetitionHint(for: listing, km: Int(km), in: language)"))
        XCTAssertTrue(body.contains(".accessibilityIdentifier(\"air.offer.railCompetition\")"))
    }

    func testEveryNewSentenceHasJapanese() throws {
        var built = try world(kms: [0, 345])
        try built.world.setLinePerformance(built.line, to: .highSpeed)
        let insight = try XCTUnwrap(built.world.corridorCompetitionInsight(for: .flat(Money(1_000_000)), in: .japanese))
        for line in [insight.texts.corridor, insight.texts.delay, insight.texts.health, insight.texts.air ?? ""] {
            XCTAssertFalse(line.contains("riders") || line.contains("Longest"), line)
            XCTAssertFalse(line.contains("新幹線"), line)
        }
        XCTAssertTrue(insight.texts.corridor.contains("高速鉄道"), insight.texts.corridor)
        XCTAssertTrue(insight.texts.health.contains("利用者が減る見込みです。"), insight.texts.health)
        XCTAssertFalse(insight.texts.health.contains("：利用者が減ります"), insight.texts.health)
        let chinese = try XCTUnwrap(built.world.corridorCompetitionInsight(for: nil, in: .traditionalChinese))
        XCTAssertTrue(chinese.texts.corridor.contains("高速鐵路"), chinese.texts.corridor)
        let listing = try anyListing()
        let airOwnJA = try XCTUnwrap(built.world.airRouteRailCompetitionHint(for: listing, km: 345, in: .japanese))
        XCTAssertTrue(airOwnJA.contains("高速鉄道") && !airOwnJA.contains("新幹線"), airOwnJA)
        let airOwnZH = try XCTUnwrap(built.world.airRouteRailCompetitionHint(for: listing, km: 345, in: .traditionalChinese))
        XCTAssertTrue(airOwnZH.contains("高速鐵路"), airOwnZH)
        let plain = try world(kms: [0, 40]).world
        let airDirectJA = try XCTUnwrap(plain.airRouteRailCompetitionHint(for: listing, km: 500, in: .japanese))
        XCTAssertTrue(airDirectJA.contains("高速鉄道") && !airDirectJA.contains("新幹線"), airDirectJA)
        let airDirectZH = try XCTUnwrap(plain.airRouteRailCompetitionHint(for: listing, km: 500, in: .traditionalChinese))
        XCTAssertTrue(airDirectZH.contains("高速鐵路直達車"), airDirectZH)
    }

    func testCancelledSnapshotReturnsNilAndLiveMatchesSync() async throws {
        var built = try world(kms: [0, 345])
        try built.world.setLinePerformance(built.line, to: .highSpeed)
        let live = await CorridorPricingCompetitionInsight.snapshot(world: built.world, in: .english)
        XCTAssertEqual(live, built.world.corridorCompetitionInsight(in: .english))
        // Pre-cancel the task group before adding the child task so the child
        // deterministically enters `snapshot` with `Task.isCancelled == true`
        // (decision 1818).
        let snapshotWorld = built.world
        let cancelled: CorridorPricingCompetitionInsight? = await withTaskGroup(of: CorridorPricingCompetitionInsight?.self) { group in
            group.cancelAll()
            group.addTask {
                XCTAssertTrue(Task.isCancelled)
                return await CorridorPricingCompetitionInsight.snapshot(world: snapshotWorld, in: .english)
            }
            guard let result = await group.next() else {
                XCTFail("cancelled snapshot task did not run")
                return nil
            }
            return result
        }
        XCTAssertNil(cancelled)
    }
}
