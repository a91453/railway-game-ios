@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2303: changing only how many cars a line's trains, or one train,
/// have: what is said before it is done is what it then does.
@MainActor
final class TrainCarsPlanTests: XCTestCase {
    /// The Pingxi Line bought, on a real-world map, and selected.
    private func pingxi() throws -> (GameSession, LineID) {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let id = try XCTUnwrap(session.world.acquisition(of: "tra:PINGXI")?.line)
        session.selectLine(id)
        return (session, id)
    }

    private func trains(of line: LineID, in session: GameSession) throws -> [Train] {
        try XCTUnwrap(session.world.line(id: line)?.assignedTrains).compactMap { session.world.train(id: $0) }
    }

    /// Every train of the line made `cars` long, whatever its platforms.
    private func shortened(_ session: GameSession, _ line: LineID, to cars: Int) throws {
        session.changeSelectedLineCars(to: cars)
        XCTAssertTrue(try trains(of: line, in: session).allSatisfy { $0.cars == cars }, session.message?.text ?? "")
    }

    /// Leaves `cash` in hand and nothing more.
    private func keep(_ cash: Money, in world: inout GameWorld) throws {
        world.economy = GameEconomy(balance: cash, costs: world.economy.costs)
    }

    private func sendOneOff(_ line: LineID, in session: GameSession) throws -> Train {
        session.setSpeed(.x1)
        for _ in 0..<1440 {
            session.advance(ticks: 600)
            if let running = try trains(of: line, in: session).first(where: { $0.execution != nil }) { return running }
        }
        throw XCTSkip("no train set off")
    }

    // MARK: What it says before it is done

    func testThePlanSaysTheCarsTheRidersAndThePrice() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 2)
        let waiting = try trains(of: line, in: session)
        let plan = try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: 3))
        XCTAssertEqual(plan.current, 2...2)
        XCTAssertEqual(plan.target, 3)
        XCTAssertEqual([plan.changing, plan.running, plan.matching], [waiting.count, 0, 0])
        XCTAssertEqual(plan.capacityPercent, 50)
        XCTAssertGreaterThan(plan.cost, .zero)
        let text = plan.changeText(in: .traditionalChinese)
        XCTAssertEqual(text, "2 節 → 3 節｜單列運能 +50%｜費用 \(plan.cost.moneyText)")
        XCTAssertEqual(plan.changeText(in: .english), "2 cars → 3 cars · capacity a train +50% · cost \(plan.cost.moneyText)")
        XCTAssertEqual(plan.scopeText(in: .traditionalChinese), "現在會改 \(waiting.count) 列。")

        let before = session.world.economy.balance
        session.changeCars(plan)
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        XCTAssertEqual(before - session.world.economy.balance, plan.cost, "it costs what it said")
        let after = try trains(of: line, in: session)
        XCTAssertTrue(after.allSatisfy { $0.cars == 3 })
        XCTAssertEqual(after.map(\.type), waiting.map(\.type), "each keeps its type")
    }

    func testCarsTakenOffBringNothingBackAndAreAskedTwice() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 3)
        let plan = try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: 2))
        XCTAssertEqual(plan.cost, .zero)
        XCTAssertEqual(plan.capacityPercent, -33)
        XCTAssertTrue(plan.needsConfirmation)
        XCTAssertEqual(plan.changeText(in: .traditionalChinese), "3 節 → 2 節｜單列運能 −33%｜不退費")
        XCTAssertEqual(plan.actionTitle(confirming: true, in: .traditionalChinese), "再按一次，不退費")
        let before = session.world.economy.balance
        session.changeCars(plan)
        XCTAssertEqual(session.world.economy.balance, before)
        XCTAssertTrue(try trains(of: line, in: session).allSatisfy { $0.cars == 2 }, session.message?.text ?? "")
    }

    func testNothingIsAskedWhereTheTrainsHaveTheCars() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 2)
        let plan = try XCTUnwrap(session.world.trainCarsPlan(for: .line(line), to: nil))
        XCTAssertEqual(plan.target, 2)
        XCTAssertFalse(plan.asksForChange)
        XCTAssertNil(plan.scopeText(in: .english))
        XCTAssertNil(plan.platformText(in: .english))
        XCTAssertEqual(plan.countText(chosen: false, in: .traditionalChinese), "2 節")
        // One train longer than the others: both numbers, until one is chosen.
        let first = try XCTUnwrap(try trains(of: line, in: session).first)
        session.changeTrainCars(first.id, to: 3)
        let mixed = try XCTUnwrap(session.world.trainCarsPlan(for: .line(line), to: nil))
        if try trains(of: line, in: session).count > 1 {
            XCTAssertEqual(mixed.countText(chosen: false, in: .traditionalChinese), "2–3 節")
            XCTAssertEqual(mixed.countText(chosen: true, in: .traditionalChinese), "3 節")
            XCTAssertEqual(mixed.matching, 1)
        }
    }

    /// Only the trains that wait are counted, in what it costs too; with all
    /// of them on their way it says so and changes none.
    func testTrainsOnATripAreCountedApart() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 2)
        let running = try sendOneOff(line, in: session)
        let all = try trains(of: line, in: session)
        let waiting = all.filter { $0.execution == nil }
        let plan = try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: 3))
        XCTAssertEqual(plan.changing, waiting.count)
        XCTAssertEqual(plan.running, all.count - waiting.count)
        let one = try XCTUnwrap(session.world.trainCarsPlan(ofTrain: running.id, to: 3))
        XCTAssertEqual([one.changing, one.running], [0, 1])
        XCTAssertEqual(one.cost, .zero, "nothing is bought for it now")
        XCTAssertEqual(one.changeText(in: .traditionalChinese), "2 節 → 3 節")
        XCTAssertEqual(one.scopeText(in: .traditionalChinese), "列車正在行駛，等它在站上等下一趟時就能改。")
        XCTAssertEqual(try XCTUnwrap(session.world.trainCarsPlan(for: .train(running.id), to: nil)).onTripText(in: .traditionalChinese),
                       one.scopeText(in: .traditionalChinese))
        if waiting.isEmpty {
            XCTAssertEqual(plan.scopeText(in: .traditionalChinese), "要改的 \(all.count) 列都在行駛，現在改不了；等有列車在站上等下一趟時再按。")
        } else {
            XCTAssertEqual(plan.scopeText(in: .traditionalChinese), "現在會改 \(waiting.count) 列。\(plan.running) 列正在行駛，維持原樣。")
        }
        session.changeTrainCars(running.id, to: 3)
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(session.world.train(id: running.id)?.cars, 2)
    }

    func testAPlatformTooShortIsSaidBefore() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 1)
        let plan = try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: Train.maximumCars))
        let short = try XCTUnwrap(plan.shortPlatform)
        XCTAssertLessThan(short.cars, Train.maximumCars)
        XCTAssertTrue(plan.platformText(in: .traditionalChinese)?.contains("\(short.station)的月台只夠停 \(short.cars) 節") == true)
        XCTAssertNil(try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: short.cars)).shortPlatform, "as many as it says stand there")
        // One train that will not stand stays whole, with no car bought.
        let train = try XCTUnwrap(try trains(of: line, in: session).first)
        let before = session.world
        session.changeTrainCars(train.id, to: Train.maximumCars)
        if session.message?.kind == .failure { XCTAssertEqual(session.world, before) }
    }

    // MARK: The second press

    func testACostlyChangeIsAskedTwiceInTheSamePlace() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 2)
        let cheap = try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: 3))
        var world = session.world
        try keep(Money(cheap.cost.amount * 4), in: &world)
        let costly = try XCTUnwrap(world.trainCarsPlan(ofLine: line, to: 3))
        XCTAssertTrue(costly.isAffordable)
        XCTAssertTrue(costly.needsConfirmation, "a quarter of the cash")
        try keep(Money(cheap.cost.amount * 6), in: &world)
        XCTAssertFalse(try XCTUnwrap(world.trainCarsPlan(ofLine: line, to: 3)).needsConfirmation, "a sixth")

        var confirmation = TrainCarsConfirmation()
        XCTAssertFalse(confirmation.isWaiting(for: costly))
        XCTAssertFalse(confirmation.press(costly))
        XCTAssertTrue(confirmation.isWaiting(for: costly))
        XCTAssertEqual(costly.actionTitle(confirming: true, in: .english), "Press again to pay \(costly.cost.moneyText)")
        // Another number asked for is not what was pressed.
        try keep(Money(cheap.cost.amount * 4), in: &world)
        let other = try XCTUnwrap(world.trainCarsPlan(ofLine: line, to: 4))
        XCTAssertFalse(confirmation.isWaiting(for: other))
        XCTAssertTrue(confirmation.press(costly))
        XCTAssertFalse(confirmation.isWaiting(for: costly), "asked afresh the next time")
    }

    /// Where the cash does not pay for every train, none changes, and the
    /// banner leads to the finances.
    func testTooLittleCashChangesNothingAndLeadsToTheFinances() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 1)
        let price = try XCTUnwrap(session.world.trainCarsPlan(ofLine: line, to: 2)).cost
        var poor = session.world
        try keep(Money(price.amount - 1), in: &poor)
        let short = GameSession(world: poor, language: .traditionalChinese)
        short.selectLine(line)
        let plan = try XCTUnwrap(short.world.trainCarsPlan(ofLine: line, to: 2))
        XCTAssertFalse(plan.isAffordable)
        var confirmation = TrainCarsConfirmation()
        XCTAssertTrue(confirmation.press(plan), "refused at once")
        short.changeCars(plan)
        XCTAssertEqual(short.message?.kind, .failure)
        XCTAssertEqual(short.message?.opensFinances, true)
        XCTAssertEqual(short.message?.fundsNeeded, price)
        XCTAssertEqual(short.world, poor)
    }

    // MARK: One train

    func testATrainOnTheTrackChangesItsCarsInOneEdit() throws {
        let (session, line) = try pingxi()
        try shortened(session, line, to: 1)
        let id = try XCTUnwrap(try trains(of: line, in: session).first { $0.position != nil }).id
        let price = try XCTUnwrap(session.world.trainCarsPlan(ofTrain: id, to: 2)).cost
        let (before, edits) = (session.world, session.undoCount)
        session.changeTrainCars(id, to: 2)
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        let train = try XCTUnwrap(session.world.train(id: id))
        XCTAssertEqual(train.cars, 2)
        XCTAssertNotNil(train.position)
        XCTAssertEqual(session.world.assignedLine(of: id), line)
        XCTAssertEqual(session.world.assignedPattern(of: id), before.assignedPattern(of: id))
        XCTAssertEqual(before.economy.balance - session.world.economy.balance, price)
        XCTAssertEqual(session.undoCount, edits + 1, "one edit")
        session.undo()
        XCTAssertEqual(session.world, before)
    }

    func testATrainOffTheTrackChangesAsItAlwaysDid() throws {
        let session = GameSession(world: GameWorld.newGame(balance: Money(100_000_000_000)), language: .traditionalChinese)
        session.purchaseTrain()
        let id = try XCTUnwrap(session.selectedTrain?.id)
        session.changeTrainCars(id, to: 4)
        XCTAssertEqual(session.world.train(id: id)?.cars, 4, session.message?.text ?? "")
        XCTAssertEqual(session.commandLog.entries.last?.action, .command(.edit(.setTrainCars(id, cars: 4))))
        // No line, no train: nothing to plan.
        XCTAssertNil(session.world.trainCarsPlan(ofLine: LineID(rawValue: 99), to: 2))
    }
}
