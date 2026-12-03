import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1120 (YAMAGUCHI-LINES): the Sanyo Shinkansen runs on to
/// Shin-Iwakuni, which a game begun on the five prefectures' map, before
/// decision 1115 took in Yamaguchi, does not hold (old saves are not moved,
/// decision 1070 §1). There it is sold as before, Hakata to Kokura
/// (`sanyoshinkansen:SY to 小倉`, the timetable of then); today's map sells
/// the seven stations to Shin-Iwakuni.
@MainActor
final class SanyoShinkansenOldMapTests: XCTestCase {
    /// A game on the five prefectures' map (decision 1070's extent, Japan's
    /// map until decision 1115), as a save of then loads.
    static func fivePrefectures(balance: Money = RelayKamomeTests.everyLine) throws -> GameSession {
        let ground = try FukuokaRailwaysTests.ground()
        let five = try XCTUnwrap(ground.layout.older.last)
        var world = GameWorld.newGame(anchor: five.anchor, bounds: five.bounds, balance: balance, land: [])
        world.setLandOnDemand()
        world.setFarDemand(true)
        try world.openWholeMap()
        try world.mapGround()
        XCTAssertEqual(ground.layout.layout(holding: world), five)
        XCTAssertNil(ground.grown(world), "an old game stays on its own map")
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try FukuokaRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// The old map: Hakata to Kokura with its 138 runs of then, bought onto
    /// the Kyushu Shinkansen's Hakata, its trains standing at Kokura's
    /// tracks as before.
    func testTheOldMapIsSoldHakataToKokura() throws {
        let session = try Self.fivePrefectures()
        _ = try SharedStationLayoutTests.buy([KyushuShinkansenTests.id], on: session)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == SanyoShinkansenTests.id })
        XCTAssertEqual(real.stops, ["博多", "小倉"])
        XCTAssertEqual(real.endsAt, "小倉")
        XCTAssertEqual(real.runsID, "sanyoshinkansen:SY to 小倉")
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: SanyoShinkansenTests.id)?.line)))
        XCTAssertEqual(Set(line.stops.compactMap { world.station(id: $0)?.name }), ["博多", "小倉"])
        XCTAssertEqual(line.runs.count, 138)
        let kokura = try XCTUnwrap(world.stations.first { $0.name == "小倉" }?.id)
        XCTAssertEqual(world.network.platforms(of: kokura).count, 4, "the real tracks 11 to 14")
    }

    /// Today's map: the seven stations to Shin-Iwakuni, not the old line.
    func testTodaysMapSellsTheLineToShinIwakuni() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        _ = try SharedStationLayoutTests.buy([KyushuShinkansenTests.id], on: session)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == SanyoShinkansenTests.id })
        XCTAssertEqual(real.stops, SanyoShinkansenTests.stops)
        XCTAssertNil(real.endsAt)
    }
}
