import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1887: a plan of several lines drawn as one, priced by
/// `GameWorld`'s own commands and built in one order, all or nothing. Prices
/// are `testCosts`' (100 a 16 m of surface track, 1,000 a station).
final class BlueprintPlanTests: XCTestCase {
    private typealias Shape = BlueprintTrackSegment.Shape
    private typealias StepID = BlueprintExecutionOrder.StepID

    private func world(cash: Money = 1_000_000) throws -> GameWorld {
        try makeWorld(width: 65_536, height: 32_768, balance: cash)
    }

    private func at(_ x: Int64, _ y: Int64, _ z: Int64 = 0) -> WorldCoordinate { WorldCoordinate(x: x, y: y, z: z) }

    /// Two lines that change at Centre: one on two surface tracks joined by
    /// two crossovers, one on a viaduct 10 m over them.
    private struct City {
        var plan = BlueprintPlan()
        let west, centre, east, north, south: BlueprintID
        let up, down, viaduct: BlueprintID
        let crossovers: [BlueprintID]
        let red, blue: BlueprintID
    }

    private func city() -> City {
        var plan = BlueprintPlan()
        let up = plan.addSegment(Shape(from: at(1_024, 8_192), to: at(31_744, 8_192), structure: .surface))
        let down = plan.addSegment(Shape(from: at(1_024, 8_512), to: at(31_744, 8_512), structure: .surface))
        let viaduct = plan.addSegment(Shape(from: at(16_384, 1_024, 640), to: at(16_384, 17_408, 640), structure: .elevated))
        func station(_ name: String, _ x: Int64) -> BlueprintID {
            plan.addStation(named: name, at: PlanPoint(x: x + 1_024, y: 8_352), platforms: [
                BlueprintPlatform(on: .planned(up), from: x - 1_024, to: x + 1_024),
                BlueprintPlatform(on: .planned(down), from: x - 1_024, to: x + 1_024),
            ])
        }
        let west = station("West", 1_024), centre = station("Centre", 14_336), east = station("East", 29_696)
        plan.asOneEdit { plan in
            var station = plan.station(centre)!
            station.platforms.append(BlueprintPlatform(on: .planned(viaduct), from: 6_144, to: 8_192))
            plan.update(station)
        }
        let north = plan.addStation(named: "North", at: PlanPoint(x: 16_640, y: 2_048), platforms: [BlueprintPlatform(on: .planned(viaduct), from: 0, to: 2_048)])
        let south = plan.addStation(named: "South", at: PlanPoint(x: 16_640, y: 16_384), platforms: [BlueprintPlatform(on: .planned(viaduct), from: 14_336, to: 16_384)])
        let crossovers = [
            plan.addJunction(from: .track(.planned(up), distance: 4_096), to: .track(.planned(down), distance: 8_192), structure: .surface),
            plan.addJunction(from: .track(.planned(down), distance: 20_480), to: .track(.planned(up), distance: 24_576), structure: .surface),
        ]
        let red = plan.addLine(named: "Red", stops: [.planned(west), .planned(centre), .planned(east)], color: LineColor(rgb: 0xD55E00))
        let blue = plan.addLine(named: "Blue", stops: [.planned(north), .planned(centre), .planned(south)])
        return City(plan: plan, west: west, centre: centre, east: east, north: north, south: south, up: up, down: down, viaduct: viaduct,
                    crossovers: crossovers, red: red, blue: blue)
    }

    // MARK: - A whole plan

    func testAWholeCityIsPricedAndBuiltAsDrawn() throws {
        let city = city()
        let before = try world()
        let order = BlueprintExecutionOrder(city.plan)
        let run = order.dryRun(in: before)
        XCTAssertNil(run.problem)
        XCTAssertTrue(run.isReady)
        XCTAssertNil(run.firstUnaffordableStep)
        XCTAssertEqual(run.steps.map(\.id), order.steps.map(\.id))

        let cost = run.estimate.cost
        XCTAssertEqual(cost.stations, 5_000)
        XCTAssertEqual(cost.surfaceTrack, 6_000, "two tracks of 30 lengths")
        XCTAssertEqual(cost.elevatedTrack, 4_800, "16 lengths at three times")
        XCTAssertEqual(cost.undergroundTrack, .zero)
        XCTAssertEqual(cost.waterTrack, .zero)
        XCTAssertEqual(cost.junctions, 800, "two crossovers of four lengths")
        XCTAssertEqual(run.estimate.total, run.steps.last?.cumulativeCost)
        XCTAssertEqual(before, try world(), "a dry run touches nothing")

        var after = before
        let built = try order.build(in: &after)
        XCTAssertEqual(before.economy.balance - after.economy.balance, run.estimate.total)
        XCTAssertEqual(after.stations.map(\.name), ["West", "Centre", "East", "North", "South"])
        XCTAssertEqual(after.lines.map(\.name), ["Red", "Blue"])
        XCTAssertEqual(after.lines.first?.color, LineColor(rgb: 0xD55E00))
        for line in after.lines { XCTAssertNotNil(after.lineJourney(line.id)) }
        XCTAssertEqual(after.network.edges.count, 3 + 2 + 4, "each crossover cuts both tracks")
        XCTAssertEqual(after.trackPlatforms(of: try XCTUnwrap(built.stations[city.centre])).count, 3)
        // It loads again as a save does.
        let saved = try JSONEncoder().encode(SavedGame(world: after))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: saved).world, after)
    }

    func testEveryStepComesAfterWhatItNeeds() throws {
        let city = city()
        let order = BlueprintExecutionOrder(city.plan)
        XCTAssertEqual(order.steps.map(\.id), order.steps.map(\.id).sorted())
        XCTAssertEqual(order.steps.map(\.id.phase), [.station, .station, .station, .station, .station, .track, .track, .track]
            + [.platform, .platform, .platform, .platform, .platform, .junction, .junction, .line, .line])
        var done: Set<StepID> = []
        for step in order.steps {
            XCTAssertTrue(done.isSuperset(of: step.needs), "\(step.id)")
            XCTAssertTrue(done.insert(step.id).inserted)
        }
        let blue = try XCTUnwrap(order.steps.last)
        XCTAssertEqual(blue.needs, [city.centre, city.north, city.south].map { StepID(.platform, $0) })
        let centre = try XCTUnwrap(order.steps.first { $0.id == StepID(.platform, city.centre) })
        XCTAssertEqual(centre.needs, [StepID(.station, city.centre)] + [city.up, city.down, city.viaduct].map { StepID(.track, $0) })
    }

    func testTheSamePlanAlwaysGivesTheSameOrderAndAnswer() throws {
        let plan = city().plan
        let order = BlueprintExecutionOrder(plan)
        let copy = try JSONDecoder().decode(BlueprintPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertEqual(copy, plan)
        XCTAssertEqual(BlueprintExecutionOrder(copy), order)
        XCTAssertEqual(try JSONDecoder().decode(BlueprintExecutionOrder.self, from: JSONEncoder().encode(order)), order)
        let world = try world()
        XCTAssertEqual(order.dryRun(in: world), BlueprintExecutionOrder(copy).dryRun(in: world))
        var a = world, b = world
        try order.build(in: &a)
        try BlueprintExecutionOrder(copy).build(in: &b)
        XCTAssertEqual(a, b)
    }

    // MARK: - Rates

    /// Every structure costs what `GameWorld` quotes for the same edge.
    func testEachStructureCostsWhatTheWorldCharges() throws {
        let cases: [(TrackStructure, Int64, KeyPath<BlueprintCost, Money>, Money)] = [
            (.surface, 0, \.surfaceTrack, 1_600), (.elevated, 640, \.elevatedTrack, 4_800),
            (.bridge, 640, \.elevatedTrack, 6_400), (.tunnel, -1_280, \.undergroundTrack, 8_000),
        ]
        let world = try world()
        for (structure, height, part, price) in cases {
            var plan = BlueprintPlan()
            plan.addSegment(Shape(from: at(1_024, 4_096, height), to: at(17_408, 4_096, height), structure: structure))
            let estimate = BlueprintExecutionOrder(plan).dryRun(in: world).estimate
            XCTAssertEqual(estimate.cost[keyPath: part], price, "\(structure)")
            XCTAssertEqual(estimate.total, price, "\(structure)")
            XCTAssertEqual(estimate.total, try world.trackEdgePrice(from: at(1_024, 4_096, height), to: at(17_408, 4_096, height), structure: structure))
        }
    }

    /// The same tracks and crossover on the build estimate (decision 1311)
    /// and in the network tool cost the same.
    @MainActor
    func testACrossoverCostsWhatTheBuildEstimateSays() throws {
        func stretch(_ y: Int64) -> PlayerCommand.TrackStretch {
            let a = at(1_024, y), b = at(31_744, y)
            return PlayerCommand.TrackStretch(start: .point(a.plan), end: .point(b.plan), from: a, to: b, curve: .straight, profile: .uniform,
                                              structure: .surface, ground: [a.plan, b.plan])
        }
        let session = GameSession(world: try world())
        let quote = session.multiBuildQuote([
            MultiBuildQuote.Step(id: .init(1), .track(stretch(8_192))), MultiBuildQuote.Step(id: .init(2), .track(stretch(8_512))),
            MultiBuildQuote.Step(id: .init(3), .crossover(from: .draft(.init(1)), start: 4_096, to: .draft(.init(2)), end: 8_192, structure: .surface)),
        ])
        var plan = BlueprintPlan()
        let up = plan.addSegment(Shape(from: at(1_024, 8_192), to: at(31_744, 8_192), structure: .surface))
        let down = plan.addSegment(Shape(from: at(1_024, 8_512), to: at(31_744, 8_512), structure: .surface))
        plan.addJunction(from: .track(.planned(up), distance: 4_096), to: .track(.planned(down), distance: 8_192), structure: .surface)
        let run = session.blueprintDryRun(plan)
        XCTAssertNil(quote.failure)
        XCTAssertEqual(run.steps.map(\.cost.total), quote.items.map(\.cost))
        XCTAssertEqual(run.estimate.total, quote.totalCost)
        XCTAssertEqual(session.world, try world())
    }

    /// Flat ground at 0 m with a lake a cell (four lengths) wide under the
    /// track: over it a bridge or a tunnel, each side what the height asks.
    func testTrackAcrossWaterIsCountedApart() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 262_144, height: 262_144), economy: GameEconomy(balance: 1_000_000, costs: testCosts))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: Array(repeating: 0, count: side * side)))])
        try world.setWater([CellPosition(row: 0, column: 2)])
        for (height, structure) in [(1_600, TrackStructure.automatic), (1_600, .bridge), (-1_280, .automatic)] as [(Int64, TrackStructure)] {
            var plan = BlueprintPlan()
            let segment = plan.addSegment(Shape(from: at(1_024, 2_048, height), to: at(17_408, 2_048, height), structure: structure))
            let run = BlueprintExecutionOrder(plan).dryRun(in: world)
            XCTAssertNil(run.problem)
            let cost = run.estimate.cost
            let quoted = try world.trackEdgePrice(from: at(1_024, 2_048, height), to: at(17_408, 2_048, height), structure: structure)
            XCTAssertEqual(cost.total, quoted, "\(structure) at \(height)")
            XCTAssertEqual(cost.surfaceTrack, .zero)
            if height < 0 {
                XCTAssertEqual(cost.waterTrack, 2_000, "four lengths of tunnel")
                XCTAssertEqual(cost.undergroundTrack, 6_000)
            } else {
                // Piers 10 m past the 15 m that are free: one price more a length.
                XCTAssertEqual(cost.waterTrack, 2_000, "four lengths of bridge at four, and their piers")
                XCTAssertEqual(cost.elevatedTrack, structure == .bridge ? 6_000 : 4_800)
            }
            // On the ground the water stops it, and the plan says so.
            var low = try XCTUnwrap(plan.segment(segment))
            low.shape = Shape(from: at(1_024, 2_048), to: at(17_408, 2_048))
            plan.update(low)
            XCTAssertEqual(BlueprintExecutionOrder(plan).dryRun(in: world).problem, BlueprintProblem(item: segment, reason: .refused(.trackOverWater)))
        }
    }

    func testThePiecesOfACostAddUpOnAGuidewayAndUnderAWorldsModifier() throws {
        var world = try world()
        world.setRuleModifiers(WorldRuleModifiers(constructionCostMultiplierPermille: 1_500))
        var plan = BlueprintPlan()
        plan.addSegment(Shape(from: at(1_024, 4_096, 1_600), to: at(17_408, 4_096, 1_600), system: .maglev))
        plan.addStation(named: "Pier", at: PlanPoint(x: 2_048, y: 5_120))
        let order = BlueprintExecutionOrder(plan)
        let cost = order.dryRun(in: world).estimate.cost
        XCTAssertEqual(cost.elevatedTrack, 9_600)
        XCTAssertEqual(cost.guideway, 5_760)
        XCTAssertEqual(cost.surfaceTrack, .zero)
        XCTAssertEqual(cost.stations, 1_500)
        var built = world
        try order.build(in: &built)
        XCTAssertEqual(cost.total, world.economy.balance - built.economy.balance)
    }

    func testBuildingsInTheWayAreCountedApart() throws {
        var world = try world(cash: 1_000_000_000_000)
        world.setEconomyMode(.management)
        let building = try world.placeBuilding(.house, at: PlanPoint(x: 8_192, y: 8_192))
        let fee = world.demolitionCost(of: building)
        XCTAssertGreaterThan(fee, .zero)
        let run = BlueprintExecutionOrder(city().plan).dryRun(in: world)
        XCTAssertEqual(run.estimate.cost.demolition, fee)
        XCTAssertEqual(run.estimate.cost.surfaceTrack, 6_000)
        XCTAssertEqual(run.estimate.total, 16_600 + fee)
    }

    // MARK: - Cash

    func testOneCentShortIsRefusedWholeAndTheExactCashIsEnough() throws {
        let order = BlueprintExecutionOrder(city().plan)
        let total = order.dryRun(in: try world()).estimate.total
        XCTAssertEqual(total, 16_600)
        var exact = try world(cash: total)
        XCTAssertTrue(order.dryRun(in: exact).isReady)
        try order.build(in: &exact)
        XCTAssertEqual(exact.economy.balance, .zero)

        var short = try world(cash: total - 1)
        let run = order.dryRun(in: short)
        XCTAssertFalse(run.isReady)
        XCTAssertNil(run.problem, "only the cash is in the way")
        XCTAssertEqual(run.estimate.total, total, "the whole price all the same")
        XCTAssertEqual(run.estimate.shortfall, 1)
        XCTAssertEqual(run.firstUnaffordableStep?.phase, .junction)
        let before = short
        XCTAssertThrowsError(try order.build(in: &short)) { error in
            guard case .refused(.insufficientFunds)? = (error as? BlueprintProblem)?.reason else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(short, before, "no half-built city")
    }

    func testUnlimitedFundsChargeNothing() throws {
        var world = try world(cash: 0)
        world.setUnlimitedFunds(true)
        let run = BlueprintExecutionOrder(city().plan).dryRun(in: world)
        XCTAssertTrue(run.isReady)
        XCTAssertEqual(run.estimate.cost, BlueprintCost())
    }

    /// The estimate against the ledger of a day GameCore settled with the
    /// lines there and no trains.
    func testTheMonthsUpkeepIsWhatTheLedgerCharges() throws {
        for multiplier in [1_000, 1_500] {
            var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 32_768),
                                      economy: GameEconomy(balance: 1_000_000_000, costs: testCosts), clock: GameClock(speed: .fast))
            world.setRuleModifiers(WorldRuleModifiers(maintenanceCostMultiplierPermille: multiplier))
            world.setAnnualTaxes(true)
            let order = BlueprintExecutionOrder(city().plan)
            XCTAssertEqual(order.dryRun(in: world).estimate.monthlyUpkeepIncrease, .zero, "nothing is settled until the company is managed")
            world.setEconomyMode(.management)
            let month = order.dryRun(in: world).estimate.monthlyUpkeepIncrease
            XCTAssertGreaterThan(month, .zero)

            try order.build(in: &world)
            while world.clock.now.seconds < 2 * GameTime.secondsPerDay + 60 { try world.advance(ticks: 60) }
            let day = try XCTUnwrap(world.accounts.days.first { $0.day == 1 })
            XCTAssertEqual(month, Money(day.totalCost.amount * 30), "at \(multiplier)")
        }
    }

    // MARK: - Editing

    func testUndoAndRedoGoBackAndForthOverEveryEdit() throws {
        var plan = BlueprintPlan()
        XCTAssertFalse(plan.undo())
        XCTAssertFalse(plan.redo())
        var drawn = [plan]
        let a = plan.addStation(named: "A", at: PlanPoint(x: 1, y: 1)); drawn.append(plan)
        let track = plan.addSegment(Shape(from: at(1_024, 1_024), to: at(9_216, 1_024))); drawn.append(plan)
        var station = try XCTUnwrap(plan.station(a))
        station.platforms = [BlueprintPlatform(on: .planned(track), from: 0, to: 2_048)]
        XCTAssertTrue(plan.update(station)); drawn.append(plan)
        plan.removeWithReferences(track); drawn.append(plan)
        XCTAssertEqual(plan.station(a)?.platforms, [])

        for index in drawn.indices.dropLast().reversed() {
            XCTAssertTrue(plan.undo())
            XCTAssertTrue(plan.drawsTheSame(as: drawn[index]), "\(index)")
        }
        XCTAssertTrue(plan.isEmpty)
        XCTAssertFalse(plan.canUndo)
        // Its history is kept with it.
        plan = try JSONDecoder().decode(BlueprintPlan.self, from: JSONEncoder().encode(plan))
        for index in drawn.indices.dropFirst() {
            XCTAssertTrue(plan.redo())
            XCTAssertTrue(plan.drawsTheSame(as: drawn[index]), "\(index)")
        }
        XCTAssertFalse(plan.canRedo)

        // A new edit forgets what was undone, and takes no old number.
        XCTAssertTrue(plan.undo())
        let next = plan.addStation(named: "B", at: PlanPoint(x: 2, y: 2))
        XCTAssertGreaterThan(next, track)
        XCTAssertFalse(plan.canRedo)
        // An edit that changes nothing is none.
        let same = plan
        XCTAssertTrue(plan.update(try XCTUnwrap(plan.station(next))))
        XCTAssertFalse(plan.update(BlueprintStation(id: BlueprintID(rawValue: 99), name: "", point: PlanPoint(x: 0, y: 0), platforms: [])))
        XCTAssertEqual(plan, same)
    }

    func testUndoKeepsTheLatestEdits() {
        var plan = BlueprintPlan()
        for index in 0..<(BlueprintPlan.undoLimit + 5) { plan.addStation(named: "\(index)", at: PlanPoint(x: 0, y: 0)) }
        while plan.undo() {}
        XCTAssertEqual(plan.stations.map(\.name), ["0", "1", "2", "3", "4"])
    }

    func testRemovingAStationMarksItsTrackAndLines() throws {
        let city = city()
        var plan = city.plan
        let impact = BlueprintRemovalImpact(segments: [city.up, city.down, city.viaduct], lines: [city.red, city.blue])
        XCTAssertEqual(plan.impact(ofRemoving: city.centre), impact)
        XCTAssertEqual(plan.remove(city.centre), impact)
        XCTAssertEqual(plan.brokenReferences, [city.red, city.blue].map { BlueprintProblem(item: $0, reason: .missingItem(city.centre)) })
        let run = BlueprintExecutionOrder(plan).dryRun(in: try world())
        XCTAssertEqual(run.problem, plan.brokenReferences.first)
        XCTAssertEqual(run.estimate.cost.stations, 4_000, "the steps before it are priced")
        XCTAssertTrue(plan.undo())
        XCTAssertTrue(plan.drawsTheSame(as: city.plan))

        plan.removeWithReferences(city.centre)
        XCTAssertEqual(plan.brokenReferences, [])
        XCTAssertEqual(plan.line(city.red)?.stops, [.planned(city.west), .planned(city.east)])
        XCTAssertTrue(BlueprintExecutionOrder(plan).dryRun(in: try world()).isReady)
        // Two stops, one gone: the line goes with it, and comes back with it.
        XCTAssertEqual(plan.removeWithReferences(city.north).lines, [city.blue])
        XCTAssertNil(plan.line(city.blue))
        XCTAssertTrue(plan.undo())
        XCTAssertNotNil(plan.line(city.blue))
        XCTAssertNotNil(plan.station(city.north))
    }

    func testRemovingTrackMarksWhatStandsOnIt() throws {
        let city = city()
        var plan = city.plan
        XCTAssertEqual(plan.impact(ofRemoving: city.up), BlueprintRemovalImpact(
            stations: [city.west, city.centre, city.east], junctions: city.crossovers, lines: [city.red, city.blue]
        ))
        XCTAssertTrue(plan.impact(ofRemoving: city.red).isEmpty)
        plan.removeWithReferences(city.up)
        XCTAssertEqual(plan.brokenReferences, [])
        XCTAssertTrue(plan.junctions.isEmpty)
        XCTAssertTrue(BlueprintExecutionOrder(plan).dryRun(in: try world()).isReady, "the other track still carries the line")
    }

    func testAPlanWithNumbersOutOfOrderDoesNotLoad() throws {
        let data = try JSONEncoder().encode(city().plan)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["nextNumber"] = 3
        XCTAssertThrowsError(try JSONDecoder().decode(BlueprintPlan.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    // MARK: - What stops a plan

    func testTheFirstStepRefusedIsNamedAndNothingIsBuilt() throws {
        var plan = city().plan
        let clash = plan.addSegment(Shape(from: at(8_192, 1_024), to: at(8_192, 17_408), structure: .surface))
        let world = try world()
        let run = BlueprintExecutionOrder(plan).dryRun(in: world)
        XCTAssertEqual(run.problem?.item, clash)
        guard case .refused(.trackConflict)? = run.problem?.reason else { return XCTFail("\(String(describing: run.problem))") }
        XCTAssertFalse(run.isReady)
        XCTAssertEqual(run.steps.last?.id, StepID(.track, BlueprintID(rawValue: 3)))
        var live = world
        XCTAssertThrowsError(try BlueprintExecutionOrder(plan).build(in: &live)) { XCTAssertEqual($0 as? BlueprintProblem, run.problem) }
        XCTAssertEqual(live, world)
    }

    func testALineItsTrackDoesNotJoinIsNotOpened() throws {
        let city = city()
        var plan = city.plan
        let lost = plan.addLine(named: "Lost", stops: [.planned(city.west), .planned(city.north)])
        XCTAssertEqual(BlueprintExecutionOrder(plan).dryRun(in: try world()).problem, BlueprintProblem(item: lost, reason: .lineCannotRun))
    }

    // MARK: - On a network that stands

    /// A branch turning out of track that stands, to a new station, with a
    /// line from a station that stands.
    func testAPlanJoinsTheNetworkThatStands() throws {
        var world = try world()
        var first = BlueprintPlan()
        let main = first.addSegment(Shape(from: at(1_024, 8_192), to: at(31_744, 8_192), structure: .surface))
        let old = first.addStation(named: "Old", at: PlanPoint(x: 2_048, y: 8_704), platforms: [BlueprintPlatform(on: .planned(main), from: 0, to: 2_048)])
        let built = try BlueprintExecutionOrder(first).build(in: &world)
        let station = try XCTUnwrap(built.stations[old])
        let edge = try XCTUnwrap(world.network.edges.first)

        var plan = BlueprintPlan()
        let branch = plan.addSegment(Shape(from: at(16_384, 9_216), to: at(24_576, 9_216), structure: .surface))
        let new = plan.addStation(named: "New", at: PlanPoint(x: 23_552, y: 9_728), platforms: [BlueprintPlatform(on: .planned(branch), from: 6_144, to: 8_192)])
        guard case .edge(let number) = edge.id else { return XCTFail() }
        let turnout = plan.addJunction(from: .track(.built(number), distance: 7_168), to: .point(at(16_384, 9_216)), structure: .surface)
        plan.addLine(named: "Branch", stops: [.built(station), .planned(new)])
        // Track that goes on from where the main line ends.
        plan.addSegment(Shape(from: at(31_744, 8_192), to: at(39_936, 8_192), structure: .surface))
        let order = BlueprintExecutionOrder(plan)
        XCTAssertEqual(order.steps.first { $0.id.item == turnout }?.needs, [StepID(.track, branch)])
        let run = order.dryRun(in: world)
        XCTAssertNil(run.problem)
        var after = world
        try order.build(in: &after)
        XCTAssertEqual(world.economy.balance - after.economy.balance, run.estimate.total)
        XCTAssertEqual(after.network.nodes.count, 6, "both joins share the nodes that stand")

        // The player took the track up meanwhile: the plan says which.
        var gone = world
        try gone.removeTrackPlatform(station, on: edge.id, from: 0)
        try gone.removeTrackEdge(edge.id)
        XCTAssertEqual(order.dryRun(in: gone).problem, BlueprintProblem(item: turnout, reason: .missingTrack(edge.id)))
    }
}
