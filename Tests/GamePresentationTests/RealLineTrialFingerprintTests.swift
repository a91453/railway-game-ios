import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2091: a purchase built for its offer knows the world it was
/// built on by its fingerprint, not by a copy of it. It is taken over where
/// the world is as the offer found it but for the cash, and never where
/// anything else in it changed.
@MainActor
final class RealLineTrialFingerprintTests: XCTestCase {
    private func danhai() throws -> GameSession {
        try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true, rules: .simple)
    }

    private func bundle(in session: GameSession) throws -> RealLineBundle {
        try XCTUnwrap(session.realLineBundles.first { !$0.isSingle }, "lines sold together")
    }

    /// A company with lines, stations and track, its trains out on their
    /// morning runs, and a purchase laid out on it.
    private func played() throws -> (world: GameWorld, trial: RealLineTrial) {
        let session = try danhai()
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        let bought = try XCTUnwrap(offer.offers.first?.trial)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        session.lastLineAcquired = nil
        try session.world.advance(ticks: 7 * 60)
        XCTAssertFalse(session.world.passengers.isEmpty)
        let world = session.world
        return (world, RealLineTrial(
            acquisition: bought.acquisition, price: bought.price, before: WorldFingerprint(of: world), after: world.pricingCopy()
        ))
    }

    func testTheSameWorldIsTakenOver() throws {
        let (world, trial) = try played()
        XCTAssertTrue(trial.built(on: world) == world)

        // Read back from its save, it shares no memory with the first.
        let loaded = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
        XCTAssertTrue(loaded == world)
        XCTAssertTrue(trial.built(on: loaded) == world)

        // Only the cash differs, as between a pricing copy and the player's.
        var richer = world
        richer.economy.earn(Money(12_345))
        XCTAssertTrue(richer != world)
        XCTAssertTrue(trial.built(on: richer) == richer)

        // Changed and changed back.
        var back = world
        back.setKeepLeft(!world.keepLeft)
        XCTAssertTrue(trial.built(on: back) == nil)
        back.setKeepLeft(world.keepLeft)
        XCTAssertTrue(trial.built(on: back) == world)
    }

    /// One change at a time, many of which leave every count in the world,
    /// its clock and its cash as they were.
    func testAWorldChangedInAnyWayIsNotTakenOver() throws {
        let (world, trial) = try played()
        let line = try XCTUnwrap(world.lines.first).id, station = try XCTUnwrap(world.stations.first).id
        let edge = try XCTUnwrap(world.network.edges.first).id
        let running = try XCTUnwrap(world.trains.firstIndex { !$0.timetable.isEmpty })
        // Beside an end of its track, where the ground is read, 1 m off.
        let end = try XCTUnwrap(world.network.nodes.first).position
        let node = WorldCoordinate(x: end.x + 64, y: end.y, z: end.z)
        let changes: [(String, (inout GameWorld) throws -> Void)] = [
            ("a minute played", { try $0.advance(ticks: 1) }),
            ("the speed", { $0.setSpeed($0.clock.runningSpeed == .double ? .normal : .double) }),
            ("paused", { $0.setSpeed($0.clock.isPaused ? .normal : .paused) }),
            ("unlimited funds", { $0.setUnlimitedFunds(true) }),
            ("the fares", { try $0.setFareBaseline(Money(321)) }),
            ("the day pass", { try $0.setDayPass(Money(12_300)) }),
            ("a loan", { $0.accounts.loan = $0.accounts.loan + Money(1) }),
            ("the ledger", { $0.accounts.openedAt = GameTime(minutes: 7) }),
            ("a station's name", { try $0.renameStation(station, to: "另一個名字") }),
            ("a line's name", { try $0.renameLine(line, to: "另一條線") }),
            ("a line's dwell", { try $0.setLineDwell(line, seconds: 77) }),
            ("a line's color", { try $0.setLineColor(line, to: $0.lines[0].color == nil ? LineColor.presets[3] : nil) }),
            ("a line's runs", { $0.lines[0].runs = Array($0.lines[0].runs.dropLast()) }),
            ("a train's cars", { $0.trains[0].cars += 1 }),
            ("a train's timetable", { $0.trains[running].timetable.removeLast() }),
            ("track closed", { try $0.closeTrack(edge) }),
            ("a track node", { try $0.buildTrackNode(at: node) }),
            ("the passengers", { $0.passengers.removeLast() }),
            ("the riders on board", { $0.riders.append(TrainRiders(train: TrainID(rawValue: 9_999), groups: [])) }),
            ("the trips counted", { $0.setLineAccounts($0.lineAccounts == nil) }),
            ("the land", { $0.land.cells.removeLast() }),
            ("a cell of the land", {
                let cell = $0.land.cells[0]
                $0.land.cells[0] = LandCell(
                    row: cell.row, column: cell.column, use: cell.use, residents: cell.residents + 1, jobs: cell.jobs, coverage: cell.coverage
                )
            }),
            ("the ground", { $0.ground = Ground() }),
            ("the traffic control", { try $0.setTrafficControl(!$0.isTrafficControlEnabled) }),
            ("the block sections", { $0.setBlockSections(!$0.blockSections) }),
            ("the demand's tide", { $0.setTidalDemand(!$0.tidalDemand) }),
            ("the lines bought", { $0.acquisitions.removeLast() }),
            ("the deeper economy", { $0.setEconomyDepth(!world.economyDepth) }),
            ("the next bus route", { $0.nextBusRouteID += 1 }),
            ("the next building", { $0.nextPlacedBuildingID += 1 }),
            // Built and gone again: the next station has another number.
            ("the next station", {
                let id = try $0.buildStation(named: "暫時", at: node.plan).id
                try $0.removeStation(id)
            }),
        ]
        for (name, change) in changes {
            var changed = world
            try change(&changed)
            XCTAssertTrue(changed.pricingCopy() != world.pricingCopy(), "\(name): the change is one")
            // With the cash it had, so that only the change stops it.
            changed.economy.settle(world.economy.balance - changed.economy.balance)
            XCTAssertNotEqual(WorldFingerprint(of: changed), WorldFingerprint(of: world), name)
            XCTAssertTrue(trial.built(on: changed) == nil, name)
        }
    }

    /// The one world a trial keeps is the one it built.
    func testATrialKeepsOneWorld() throws {
        let trial = try played().trial
        XCTAssertEqual(Mirror(reflecting: trial).children.filter { $0.value is GameWorld }.map(\.label), ["after"])
    }

    /// Decision 2171: the system's warning lets go of the worlds built for
    /// the card's offer on a device of little memory, and only there. What
    /// the card says stays, and buying from it comes to the same world.
    func testAMemoryWarningLetsGoOfTheTrialsOnATightDevice() async throws {
        let session = try danhai()
        session.offerRealLine(try bundle(in: session).first)
        await session.realLineOfferPrepared()
        let start = session.world, offer = try XCTUnwrap(session.shownRealLineOffer)
        XCTAssertGreaterThan(offer.offers.count, 1, offer.problem ?? "")
        for tier in [DeviceMemoryTier.roomy, .ample] {
            session.memoryRunsShort(on: tier)
            XCTAssertTrue(try XCTUnwrap(session.shownRealLineOffer).offers.allSatisfy { $0.trial != nil }, "\(tier)")
        }

        session.memoryRunsShort(on: .tight)
        let left = try XCTUnwrap(session.shownRealLineOffer, "the card stays open")
        XCTAssertTrue(left.offers.allSatisfy { $0.trial == nil })
        XCTAssertEqual(left.bundle, offer.bundle)
        XCTAssertEqual(left.acquisitions, offer.acquisitions)
        XCTAssertEqual(left.price, offer.price)
        XCTAssertNil(left.problem)
        XCTAssertTrue(session.world == start)
        // Again, or with no card open, it does nothing.
        session.memoryRunsShort(on: .tight)
        XCTAssertNotNil(session.shownRealLineOffer)

        XCTAssertTrue(session.acquireRealLines(left), session.message?.text ?? "")
        let again = session.world
        session.world = start
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertTrue(session.world == again)
    }

    /// Nothing but the card holds them: they go with the warning.
    func testTheWorldsBuiltAreFreed() async throws {
        let session = try danhai()
        session.offerRealLine(try bundle(in: session).first)
        await session.realLineOfferPrepared()
        weak let held = session.shownRealLineOffer?.offers.first?.trial
        XCTAssertNotNil(held)
        session.memoryRunsShort(on: .tight)
        // The task that laid the offer out may still be ending on another
        // thread, its result with it.
        for _ in 0..<200 where held != nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(held)
    }

    /// Warned while the offer is still being laid out, the card shows it
    /// without them; the next offer, laid out with room again, has them.
    func testAnOfferLaidOutUnderAWarningKeepsNoTrials() async throws {
        let session = try danhai()
        let line = try bundle(in: session).first
        session.offerRealLine(line)
        XCTAssertNotNil(session.preparingRealLine)
        session.memoryRunsShort(on: .tight)
        await session.realLineOfferPrepared()
        let offer = try XCTUnwrap(session.shownRealLineOffer)
        XCTAssertNotNil(offer.acquisitions, offer.problem ?? "")
        XCTAssertTrue(offer.offers.allSatisfy { $0.trial == nil })

        session.closeRealLineOffer()
        session.offerRealLine(line)
        await session.realLineOfferPrepared()
        XCTAssertTrue(try XCTUnwrap(session.shownRealLineOffer).offers.allSatisfy { $0.trial != nil })
    }

    /// The offer laid out for a traced line's hint outlives the trace: its
    /// worlds go too, and the hint keeps its price.
    func testAMemoryWarningLetsGoOfTheTracedLinesTrials() throws {
        let session = try danhai()
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        session.tracedSaleQuote = TracedSaleQuote(offer: offer, revision: session.commandRevision, railways: session.railwaysRevision)
        session.memoryRunsShort(on: .ample)
        XCTAssertTrue(try XCTUnwrap(session.tracedSaleQuote).offer.offers.allSatisfy { $0.trial != nil })
        session.memoryRunsShort(on: .tight)
        let quote = try XCTUnwrap(session.tracedSaleQuote)
        XCTAssertTrue(quote.offer.offers.allSatisfy { $0.trial == nil })
        XCTAssertEqual(quote.offer.price, offer.price)
        XCTAssertEqual(quote.revision, session.commandRevision)
    }

    /// Decision 2171: the app hands the session the system's warning (its
    /// side is read from its source, which only Xcode builds).
    func testTheAppHandsTheSessionTheWarning() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/App/RailwayGameApp.swift"), encoding: .utf8)
        XCTAssertTrue(app.contains("UIApplication.didReceiveMemoryWarningNotification"))
        XCTAssertTrue(app.contains("launcher?.session?.memoryRunsShort(on: FrameTimeRecorder.memoryTier)"))
    }

    /// The trials may be let go of, all or some of them, where memory is
    /// short: the lines are built again on the player's world, and it is to
    /// the byte the one they would have been taken over into.
    func testABundleWithoutItsTrialsIsBoughtTheSame() throws {
        let session = try danhai()
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        XCTAssertGreaterThan(offer.offers.count, 1, offer.problem ?? "")
        XCTAssertTrue(offer.offers.allSatisfy { $0.trial != nil })
        let start = session.world

        func bought(keeping kept: (Int) -> Bool) throws -> GameWorld {
            let offers = offer.offers.enumerated().map { index, line in
                var line = line
                if !kept(index) { line.trial = nil }
                return line
            }
            session.world = start
            XCTAssertTrue(session.acquireRealLines(RealLineBundleOffer(bundle: offer.bundle, offers: offers)), session.message?.text ?? "")
            return session.world
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let all = try bought { _ in true }
        for (name, kept) in [("none", { _ in false }), ("the first", { $0 == 0 }), ("the last", { $0 > 0 })] as [(String, (Int) -> Bool)] {
            let again = try bought(keeping: kept)
            XCTAssertTrue(again == all, name)
            XCTAssertEqual(try encoder.encode(SavedGame(world: again)), try encoder.encode(SavedGame(world: all)), name)
        }
    }
}
