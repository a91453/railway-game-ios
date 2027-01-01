import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2354: the high-speed demo is the Taiwan High Speed Rail as the
/// player buys it. Bought in a new whole-Taiwan game as the panel buys it,
/// the line, its track, its stations, its depots, its sets and its timetable
/// are the demo's to the last node; whatever changes one changes both.
/// Decision 2548: but for the depots, where the demo keeps the line's own
/// yards (``testTheDemoKeepsTheLinesOwnYards()``); the others here lay it
/// with the bought line's, to hold the rest of it to the line.
@MainActor
final class HighSpeedDemoIsTheBoughtLineTests: XCTestCase {
    /// The demo at midnight, opened as the launcher opens it, and the same
    /// line bought in a game, both with Chinese names. Opened in a session
    /// with the railways, as every game is: that is when each station gets
    /// the riders changing there from the real trains (decision 298).
    private static let worlds: Result<(demo: GameWorld, bought: GameWorld), Error> = Result {
        let demo = try HighSpeedDemo.bought(in: .traditionalChinese, railways: BundledRealData.railways(), heights: XCTUnwrap(HighSpeedDemoTests.heights), realDepots: true)
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: session)
        let opened = GameSession(world: demo, language: .traditionalChinese)
        opened.railways = session.railways
        return (opened.world, session.world)
    }

    func testItsStationsAndTracksAreTheBoughtLines() throws {
        let (demo, bought) = try Self.worlds.get()
        XCTAssertEqual(demo.stations, bought.stations)
        XCTAssertEqual(demo.stations.count { !$0.isDepot && $0.transferPoints > 0 }, 12, "riders change from the real trains at every station")
        XCTAssertEqual(demo.stations.filter(\.isDepot).map(\.name).sorted(), ["南港留置線", "左營機廠", "烏日基地", "燕巢總機廠"].sorted())
        XCTAssertEqual(demo.network.nodes, bought.network.nodes)
        XCTAssertEqual(demo.network.edges, bought.network.edges)
        XCTAssertEqual(demo.network.platforms, bought.network.platforms)
        XCTAssertGreaterThan(demo.network.edges.count, 1_000)
    }

    /// Decision 2548: with traffic control off, as the demo has it, a train
    /// whose nearest depot is full goes to no other, so on the real tracks
    /// the night's last one waits outside Zuoying till morning. The demo has
    /// the line's own yards till then; the line itself is the bought one's.
    func testTheDemoKeepsTheLinesOwnYards() throws {
        let demo = try HighSpeedDemoTests.built.get().world, bought = try Self.worlds.get().bought
        let yards = demo.stations.filter(\.isDepot)
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: yards.map { ($0.name, demo.network.platforms(of: $0.id).count) }),
            ["Nangang Sidings": 10, "Wuri Depot": 10, "Zuoying Depot": 30]
        )
        let (line, whole) = try (XCTUnwrap(demo.lines.first), XCTUnwrap(bought.lines.first))
        XCTAssertEqual(line.runs.map(\.times), whole.runs.map(\.times))
        XCTAssertEqual(line.stops.map { demo.station(id: $0)?.point }, whole.stops.map { bought.station(id: $0)?.point })
        XCTAssertEqual(line.assignedTrains.count, whole.assignedTrains.count)
    }

    func testItsTimetableAndSetsAreTheBoughtLines() throws {
        let (demo, bought) = try Self.worlds.get()
        XCTAssertEqual(demo.lines, bought.lines, "stops, runs, depots and sets")
        XCTAssertEqual(demo.lines.first?.runs.count, 202)
        XCTAssertEqual(demo.trains, bought.trains, "each set's type, cars, performance and siding")
        XCTAssertEqual(demo.trains.count, 40)
    }

    /// The trains run by the same rules, but for the two the demo has its
    /// own way (``HighSpeedDemo``): traffic control and the city's requests.
    func testItsRulesAreTheBoughtLines() throws {
        let (demo, bought) = try Self.worlds.get()
        func rules(_ world: GameWorld) -> [String: Bool] {
            [
                "block sections": world.blockSections, "realistic operation": world.realisticOperation, "curve limits": world.curveSpeedLimits,
                "keep left": world.keepLeft, "real car lengths": world.realCarLengths, "door crowding": world.doorCrowding,
                "flexible dispatch": world.flexDispatch, "stock economics": world.rollingStockEconomics, "tidal demand": world.tidalDemand,
                "real transfers": world.realTransfers,
            ]
        }
        XCTAssertEqual(rules(demo), rules(bought))
        XCTAssertTrue(rules(demo).values.allSatisfy { $0 }, "\(rules(demo))")
        XCTAssertFalse(demo.isTrafficControlEnabled)
        XCTAssertTrue(bought.isTrafficControlEnabled)
        XCTAssertNil(demo.cityRequests)
        XCTAssertNotNil(bought.cityRequests)
    }

    /// Bought for nothing: the money is a new game's, and no monthly fee is
    /// due on it, which a bought line pays.
    func testItIsBoughtForNothing() throws {
        let (demo, bought) = try Self.worlds.get()
        let id = RealBranchLine.taiwanHighSpeedRail
        XCTAssertEqual(demo.economy.balance, NewGameOptions().startingBalance)
        XCTAssertEqual(demo.acquisition(of: id)?.monthlyFee, .zero)
        XCTAssertEqual(demo.acquisition(of: id)?.dailyFee, .zero)
        XCTAssertEqual(bought.acquisition(of: id)?.monthlyFee, RealBranchLine.highSpeedMonthlyFee)
        XCTAssertEqual(demo.acquisition(of: id)?.track, bought.acquisition(of: id)?.track)
        XCTAssertEqual(demo.acquisition(of: id)?.value, bought.acquisition(of: id)?.value)
    }

    /// The launcher's game opens at the morning's peak, with trains on their
    /// way and nothing asked of the player.
    func testItOpensAtTheMorningsPeak() throws {
        let world = try HighSpeedDemoTests.opened.get()
        XCTAssertEqual(world.clock.now.seconds, 7 * 3_600)
        XCTAssertGreaterThan(world.trains.count { $0.execution != nil }, 10)
        XCTAssertNil(world.cityRequests)
    }

    /// Without the High Speed Rail's stations or its day there is no demo,
    /// and the launcher says so.
    func testWithoutItsDataItThrows() throws {
        func file(_ name: String, _ ext: String) throws -> Data { try BundledRealData.file(name, ext) }
        let bare = try RealRailways(
            lines: file("track_lines", "geojson"), stations: file("track_stations", "geojson"), names: file("station_names", "json"), operations: nil
        )
        XCTAssertThrowsError(try HighSpeedDemo.make(in: .english, railways: bare)) { error in
            XCTAssertEqual(error as? HighSpeedDemo.Failure, .noTimetable)
        }
    }
}
