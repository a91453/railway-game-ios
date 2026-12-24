import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1919: laying a real line out for its offer builds each purchase
/// it comes to once, and buying it takes the built world over where the
/// world has not moved on. What is left to do is counted, and compared with
/// building it all again; nothing here reads a clock.
@MainActor
final class RealLineOfferCostTests: XCTestCase {
    private func danhai(balance: Money = Money(100_000_000_000)) throws -> GameSession {
        try RealLineAcquisitionTests.game(round: "ntdlrt:V", balance: balance, side: 1 << 21, heights: true, rules: .simple)
    }

    private func saved(_ world: GameWorld) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(SavedGame(world: world))
    }

    private func bundle(in session: GameSession) throws -> RealLineBundle {
        try XCTUnwrap(session.realLineBundles.first { !$0.isSingle }, "lines sold together")
    }

    // MARK: - Trials

    /// A purchase asked about again is not built again, whether GameCore
    /// took it or refused it; another one is.
    func testAPurchaseTriedAgainIsNotBuiltAgain() throws {
        let session = try danhai()
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        let taken = try XCTUnwrap(offer.offers.first?.trial)
        let other = try XCTUnwrap(offer.offers.last?.acquisition)
        XCTAssertNotEqual(taken.acquisition, other)

        let work = RealLineLayingWork()
        var builds: [String] = []
        for _ in 0..<3 {
            XCTAssertTrue(try work.trial(of: taken.acquisition) { () throws(GameError) in
                builds.append("taken")
                return taken
            } === taken)
            XCTAssertThrowsError(try work.trial(of: other) { () throws(GameError) in
                builds.append("refused")
                throw .invalidTrackGeometry
            }) { XCTAssertEqual($0 as? GameError, .invalidTrackGeometry) }
        }
        XCTAssertEqual(builds, ["taken", "refused"])
        XCTAssertEqual(work.asked, 6)
        XCTAssertEqual(work.built, 2)
    }

    // MARK: - Taking the offer's world over

    /// Lines sold together, bought from their offer: the world the offer
    /// built is taken over for every one of them, and is to the byte what
    /// building them one after another on the player's world leaves.
    func testThePurchaseTakesOverWhatItsOfferBuilt() throws {
        let session = try danhai()
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        let acquisitions = try XCTUnwrap(offer.acquisitions, offer.problem ?? "")
        XCTAssertGreaterThan(acquisitions.count, 1)

        let laying = session.realLineLaying
        var again = session.world
        for (index, line) in offer.offers.enumerated() {
            let trial = try XCTUnwrap(line.trial, "its offer built it")
            let taken = try XCTUnwrap(trial.built(on: again), "on the same world")
            let price = try laying.build(acquisitions[index], in: &again)
            XCTAssertEqual(taken, again)
            XCTAssertEqual(try saved(taken), try saved(again))
            XCTAssertEqual(trial.price, price)
            if index < acquisitions.count - 1 {
                GameSession.readLand(
                    roundStationsOf: &again, population: session.population, places: session.places, water: session.water, coverage: session.coverage
                )
            }
        }
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.network, again.network)
        XCTAssertEqual(session.world.economy, again.economy)
        XCTAssertEqual(session.world.trains, again.trains)
        XCTAssertEqual(session.world.lines, again.lines)
    }

    /// A minute played while the card is open: the offer's world is not the
    /// player's any more, so the purchase is built on the player's.
    func testAWorldThatMovedOnIsBuiltOn() throws {
        let session = try danhai()
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        let acquisitions = try XCTUnwrap(offer.acquisitions, offer.problem ?? "")
        try session.world.advance(ticks: 1)
        XCTAssertNil(offer.offers[0].trial?.built(on: session.world))

        let laying = session.realLineLaying
        var again = session.world
        for (index, acquisition) in acquisitions.enumerated() {
            _ = try laying.build(acquisition, in: &again)
            if index < acquisitions.count - 1 {
                GameSession.readLand(
                    roundStationsOf: &again, population: session.population, places: session.places, water: session.water, coverage: session.coverage
                )
            }
        }
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.clock, again.clock)
        XCTAssertEqual(session.world.network, again.network)
        XCTAssertEqual(session.world.economy, again.economy)
        XCTAssertEqual(session.world.trains, again.trains)
    }

    /// Too little cash: the pricing copy took every step, the player's
    /// world does not; refused as before, naming what the first step it
    /// cannot pay asks.
    func testAPurchaseTheCashDoesNotCoverIsRefusedAsBefore() throws {
        let session = try danhai(balance: Money(50_000_000))
        let offer = session.realLineBundleOffer(for: try bundle(in: session))
        let acquisitions = try XCTUnwrap(offer.acquisitions, offer.problem ?? "")
        XCTAssertNil(offer.offers[0].trial?.built(on: session.world))
        var again = session.world
        var refusal: GameError?
        do throws(GameError) {
            _ = try session.realLineLaying.build(acquisitions[0], in: &again)
        } catch {
            refusal = error
        }
        let before = session.world
        XCTAssertNotNil(refusal)
        XCTAssertFalse(session.acquireRealLines(offer))
        XCTAssertEqual(session.world, before)
    }
}
