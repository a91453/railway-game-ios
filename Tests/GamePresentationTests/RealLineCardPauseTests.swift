@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1932: a real line's purchase card pauses a running game while
/// it is open, as the building tools do (decision 99), so the world stays
/// as the offer finds it and Buy takes over what the offer built (decision
/// 1919). Closing the card resumes the game if the card paused it and the
/// player has not touched the speed since.
@MainActor
final class RealLineCardPauseTests: XCTestCase {
    /// A game on the Pingxi Line running at 2×, and the line on sale.
    private func pingxi(speed: GameSpeed = .double, balance: Money = Money(100_000_000_000)) throws -> (session: GameSession, line: RealBranchLine) {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI", balance: balance)
        session.setSpeed(speed)
        XCTAssertEqual(session.world.clock.isPaused, speed == .paused)
        return (session, try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" }, "the Pingxi Line on sale"))
    }

    private func assertRuns(_ session: GameSession, at speed: GameSpeed = .double, _ why: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(session.world.clock.isPaused, why, file: file, line: line)
        XCTAssertEqual(session.world.clock.speed, speed, why, file: file, line: line)
        XCTAssertFalse(session.isPausedForBuilding, why, file: file, line: line)
        let now = session.world.clock.now
        session.advance(realElapsed: .milliseconds(500))
        XCTAssertGreaterThan(session.world.clock.now, now, why, file: file, line: line)
    }

    private func assertStandsStill(_ session: GameSession, _ why: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(session.world.clock.isPaused, why, file: file, line: line)
        let before = session.world
        session.advance(realElapsed: .seconds(5))
        XCTAssertEqual(session.world, before, why, file: file, line: line)
    }

    // MARK: - Opened and closed

    /// Paused from the tap on, while the offer is laid out and while it
    /// shows; cancelled, the game goes on at its own speed.
    func testTheCardPausesARunningGameAndClosingItResumesAtTheSameSpeed() async throws {
        let (session, line) = try pingxi()
        session.offerRealLine(line)
        XCTAssertNil(session.shownRealLineOffer, "still being laid out")
        XCTAssertTrue(session.isPausedForBuilding)
        assertStandsStill(session)

        await session.realLineOfferPrepared()
        XCTAssertNotNil(session.shownRealLineOffer?.acquisitions, session.shownRealLineOffer?.problem ?? "")
        XCTAssertTrue(session.isPausedForBuilding)
        assertStandsStill(session)

        session.closeRealLineOffer()
        assertRuns(session)
    }

    func testAGameThePlayerPausedStaysPausedAfterTheCard() async throws {
        let (session, line) = try pingxi(speed: .paused)
        session.offerRealLine(line)
        XCTAssertFalse(session.isPausedForBuilding, "the player paused it")
        await session.realLineOfferPrepared()
        session.closeRealLineOffer()
        assertStandsStill(session)

        // Nor does buying start it.
        session.offerRealLine(line)
        await session.realLineOfferPrepared()
        XCTAssertTrue(session.acquireRealLines(try XCTUnwrap(session.shownRealLineOffer)), session.message?.text ?? "")
        session.lastLineAcquired = nil
        assertStandsStill(session)
    }

    func testAGamePausedForAnEventStaysPausedAfterTheCard() throws {
        let (session, line) = try pingxi()
        session.pauseForEvent()
        session.offerRealLine(line)
        XCTAssertFalse(session.isPausedForBuilding)
        session.closeRealLineOffer()
        XCTAssertTrue(session.isPausedForEvent)
        assertStandsStill(session)
    }

    // MARK: - Bought

    /// Lines sold together, bought from the card of a running game however
    /// long it was open: the world is the one the offer was laid out on, so
    /// the purchase takes over what the offer built for every line
    /// (``RealLineTrial/built(on:)``, which pays with
    /// ``GameWorld/paid(from:)``). The game goes on once the card that says
    /// so closes.
    func testBuyingFromTheCardTakesOverWhatTheOfferBuiltThenResumes() async throws {
        let session = try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true, rules: .simple)
        let bundle = try XCTUnwrap(session.realLineBundles.first { !$0.isSingle }, "lines sold together")
        session.setSpeed(.double)
        session.offerRealLine(bundle.first)
        let quoted = session.world
        await session.realLineOfferPrepared()
        session.advance(realElapsed: .seconds(30))
        XCTAssertEqual(session.world, quoted, "as the offer found it")

        let offer = try XCTUnwrap(session.shownRealLineOffer)
        XCTAssertGreaterThan(offer.offers.count, 1, offer.problem ?? "")
        // The purchase's own steps: each line's world taken over, and its
        // stations' land read before the next.
        var taken = session.world
        for (index, line) in offer.offers.enumerated() {
            taken = try XCTUnwrap(line.trial?.built(on: taken), "\(line.line.id) is not built again")
            if index < offer.offers.count - 1 {
                GameSession.readLand(
                    roundStationsOf: &taken, population: session.population, places: session.places, water: session.water, coverage: session.coverage
                )
            }
        }
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.network, taken.network)
        XCTAssertEqual(session.world.economy, taken.economy)
        XCTAssertEqual(session.world.trains, taken.trains)
        XCTAssertEqual(session.world.clock.now, quoted.clock.now)

        // The same sheet now says what was bought.
        XCTAssertNil(session.shownRealLineOffer)
        XCTAssertNotNil(session.lastLineAcquired)
        assertStandsStill(session)
        session.lastLineAcquired = nil
        assertRuns(session)
    }

    /// A purchase the cash does not cover leaves the card open and the game
    /// paused; closing it resumes the game.
    func testARefusedPurchaseKeepsTheCardsPauseUntilItCloses() async throws {
        let (session, line) = try pingxi(balance: Money(1_000_000))
        session.offerRealLine(line)
        await session.realLineOfferPrepared()
        XCTAssertFalse(session.acquireRealLines(try XCTUnwrap(session.shownRealLineOffer)))
        XCTAssertNotNil(session.shownRealLineOffer)
        assertStandsStill(session)
        session.closeRealLineOffer()
        assertRuns(session)
    }

    // MARK: - Never left paused

    func testOpeningAndClosingAgainAndAgainNeverLeavesTheGamePaused() async throws {
        let (session, line) = try pingxi()
        for _ in 0..<5 {
            // Closed before its offer is laid out; the dropped offer, laid
            // out later, opens and pauses nothing.
            session.offerRealLine(line)
            let dropped = session.realLineOfferTask
            session.closeRealLineOffer()
            await dropped?.value
            XCTAssertNil(session.shownRealLineOffer)
            assertRuns(session)
        }
        // Tapped twice, closed once; closed twice.
        session.offerRealLine(line)
        session.offerRealLine(line)
        await session.realLineOfferPrepared()
        XCTAssertNotNil(session.shownRealLineOffer)
        assertStandsStill(session)
        // Opened again over the offer it shows.
        session.offerRealLine(line)
        XCTAssertNil(session.shownRealLineOffer)
        assertStandsStill(session)
        await session.realLineOfferPrepared()
        session.closeRealLineOffer()
        session.closeRealLineOffer()
        assertRuns(session)

        // The offer let go of without the card's own close.
        session.offerRealLine(line)
        await session.realLineOfferPrepared()
        session.shownRealLineOffer = nil
        assertRuns(session)
    }

    /// The demo laying its lines holds the clock; a card closed meanwhile
    /// lets go of its pause once the demo is done.
    func testACardClosedWhileTheDemoLaysItsLinesResumesOnceItIsDone() throws {
        let (session, line) = try pingxi()
        session.offerRealLine(line)
        session.demoRealLinesProgress = DemoRealLines.Progress(done: 0, total: 1)
        session.closeRealLineOffer()
        XCTAssertTrue(session.world.clock.isPaused)
        session.demoRealLinesProgress = nil
        assertRuns(session)
    }

    // MARK: - The player's choice, and the tools

    func testTheSpeedThePlayerChoosesWhileTheCardIsOpenIsKept() throws {
        let (session, line) = try pingxi()
        session.offerRealLine(line)
        session.togglePause()
        session.togglePause()
        session.closeRealLineOffer()
        assertStandsStill(session, "the player paused it last")

        session.setSpeed(.double)
        session.offerRealLine(line)
        session.setSpeed(.fast)
        session.closeRealLineOffer()
        assertRuns(session, at: .fast)
    }

    func testABuildingToolsPauseIsNotTheCardsToEnd() throws {
        let (session, line) = try pingxi()
        session.selectTool(.network)
        session.offerRealLine(line)
        session.closeRealLineOffer()
        XCTAssertTrue(session.isPausedForBuilding)
        assertStandsStill(session, "still building")

        // Played with the tool out, the game goes on after the card.
        session.togglePause()
        session.offerRealLine(line)
        assertStandsStill(session)
        session.closeRealLineOffer()
        assertRuns(session)

        // The tool put away under the card leaves the pause to the card,
        // and one chosen over it takes the pause on.
        session.selectTool(.select)
        session.selectTool(.network)
        session.offerRealLine(line)
        session.selectTool(.select)
        assertStandsStill(session)
        session.selectTool(.building)
        session.closeRealLineOffer()
        assertStandsStill(session)
        session.selectTool(.select)
        assertRuns(session)
    }

    /// A game saved while the card is open goes on when continued.
    func testAGameSavedWithTheCardOpenIsSavedRunning() throws {
        let (session, line) = try pingxi()
        session.offerRealLine(line)
        XCTAssertFalse(session.worldToSave.clock.isPaused)
        XCTAssertEqual(session.worldToSave.clock.speed, .double)
    }

    /// From the trace of a game running with the tool out: the hint's offer
    /// was laid out on a world that ran on, so the card lays it out again
    /// on the one it holds still, which Buy then takes over.
    func testTheTracedLinesCardIsLaidOutOnTheWorldItPaused() async throws {
        let junction = try BundledRealData.station("竹中", in: "tra_sched")
        let session = GameSession(
            world: GameWorld.newGame(anchor: try XCTUnwrap(junction.anchor), balance: Money(100_000_000_000)), language: .traditionalChinese
        )
        session.railways = try BundledRealData.railways()
        session.selectTool(.network)
        session.setNetworkMode(.build)
        session.networkTracesRealRailway = true
        session.networkBuildsDouble = false
        session.networkDoubleChosen = true
        for name in ["竹中", "六家"] {
            let at = try BundledRealData.point(try BundledRealData.station(name, in: "tra_sched").coordinate, in: session.world)
            session.tapNetwork(at: at, reach: NetworkBuilding.minimumSpacing * 2)
        }
        session.setSpeed(.double)
        XCTAssertNotNil(session.tracedSaleHint)
        await session.tracedSaleQuoted()
        XCTAssertNotNil(session.tracedSaleHint?.price)
        session.advance(realElapsed: .milliseconds(500))

        session.offerTracedSaleLine()
        XCTAssertTrue(session.world.clock.isPaused)
        await session.realLineOfferPrepared()
        let offer = try XCTUnwrap(session.shownRealLineOffer)
        XCTAssertNotNil(offer.offers.first?.trial?.built(on: session.world), offer.problem ?? "")
        session.closeRealLineOffer()
        assertRuns(session)
    }
}
