import Foundation
import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class AirportApronTurnaroundAdvisorTests: XCTestCase {
    private typealias Advisor = AirportApronTurnaroundAdvisor

    private func world(_ names: [String]) -> GameWorld {
        var world = GameWorld.newGame(balance: Money(10_000_000_000_000), land: [], rules: .simple)
        let destination = AirDestination(name: "香港", englishName: "Hong Kong", isDomestic: false,
                                         yearlyPassengers: 365_000, yearlyFlights: 7_300)
        world.setAirports(names.enumerated().map { index, name in
            let place = AirportCatalog.place(named: name)
            return Airport(id: index + 1, name: name, englishName: place?.english ?? name,
                           point: PlanPoint(x: Int64(100 + index * 100), y: 100),
                           dailyPassengers: 1_000, dailyFlights: 20,
                           firstHour: place?.firstHour ?? 0, lastHour: place?.lastHour ?? 24,
                           destinations: [destination],
                           longestRunwayMetres: place.flatMap { AirportCatalog.runways[$0.key] })
        })
        return world
    }

    private func card(_ world: GameWorld, _ language: DisplayLanguage = .english,
                      counts: [String: Int] = [:]) async throws -> Advisor.Card {
        let snapshot = try XCTUnwrap(Advisor(world: world, language: language))
        return try await snapshot.card(standCounts: counts)
    }

    func testNoAirportHidesCardEvenWithAnOldRoute() throws {
        XCTAssertNil(Advisor(world: world([]), language: .english))
        var game = world(["臺北松山機場"])
        try game.buyAirRoute(from: 1, to: "香港", metres: 810_000, size: .narrowBody)
        game.setAirports([])
        XCTAssertFalse(game.airRoutes.isEmpty)
        XCTAssertNil(Advisor(world: game, language: .japanese))
    }

    func testProfilesAndRunwayLimitedExamplesBeforeBuying() async throws {
        let game = world(["桃園機場第一航廈", "臺北松山機場", "香港國際機場", "關西國際機場", "福岡機場", "中部國際機場", "蘭嶼機場"])
        let result = try await card(game)
        XCTAssertEqual(result.rows.map(\.profile), ["TPE", "TSA", "HKG", "KIX", "FUK", "NGO", "TSA"])
        XCTAssertEqual(result.rows.map(\.minimumSec), [3_060, 2_340, 3_480, 3_120, 2_400, 3_000, 2_340])
        XCTAssertTrue(result.rows.allSatisfy { $0.turnaround.contains("Example") && $0.basedAircraft == 0 })
        XCTAssertEqual(result.rows.first?.code, .codeC)
        XCTAssertEqual(result.rows.first?.lock, .clear)
        XCTAssertTrue(result.rows.first?.turnaround.contains("51 min") == true)
        XCTAssertEqual(result.rows.last?.size, .commuter)
        XCTAssertNil(result.rows.last?.code)
        XCTAssertNil(result.rows.last?.lock)
        XCTAssertNil(result.rows.last?.overnightMargin)
    }

    func testScenarioUsesMapRegionWithoutBorrowingItsHubCapacity() async throws {
        let samples: [(Int64, Int64, String)] = [
            (250_478_000, 1_215_170_000, "TPE"), (222_820_000, 1_141_585_000, "HKG"),
            (335_897_000, 1_304_207_000, "FUK"), (347_034_000, 1_354_976_000, "KIX")
        ]
        for (latitude, longitude, expected) in samples {
            var game = world(["機場"])
            game.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: latitude, longitude: longitude)))
            let result = try await card(game, counts: [expected: 60])
            XCTAssertEqual(result.rows.first?.profile, expected)
            XCTAssertNil(result.rows.first?.overnightMargin)
        }
    }

    func testLargestTypeAtBothEndsButOnlyOneHomeApronAndWorldUnchanged() async throws {
        var game = world(["桃園機場第一航廈", "桃園機場第二航廈", "香港國際機場"])
        let small = try game.buyAirRoute(from: 1, to: "香港", farAirport: 3, metres: 810_000, size: .narrowBody)
        let large = try game.buyAirRoute(from: 2, to: "香港", farAirport: 3, metres: 810_000, size: .wideBody)
        let before = game
        let fleet = small.aircraft + large.aircraft
        let result = try await card(game, counts: ["TPE": fleet - 1, "HKG": 20])
        XCTAssertEqual(result.rows.count, 2)
        let home = try XCTUnwrap(result.rows.first)
        XCTAssertEqual(home.basedAircraft, fleet)
        XCTAssertEqual(home.overnightMargin, -1)
        XCTAssertTrue(home.shortfall)
        XCTAssertEqual(home.code, .codeE)
        XCTAssertEqual(home.lock, .blocked)
        XCTAssertTrue(home.blocked)
        XCTAssertTrue(home.turnaround.contains("76 min"))
        let far = try XCTUnwrap(result.rows.last)
        XCTAssertEqual(far.basedAircraft, 0)
        XCTAssertEqual(far.overnightMargin, 20)
        XCTAssertEqual(far.size, .wideBody)
        XCTAssertEqual(far.lock, .cap(44_250))
        XCTAssertTrue(far.adjacent.contains("44.250 m"))
        XCTAssertTrue(far.turnaround.contains("88 min"))
        XCTAssertEqual(game, before)
    }

    func testMappedStandsAndLocalizedText() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_airfields.json")
        let fields = try RealAirfields(data: Data(contentsOf: file))
        let counts = try await Advisor.standCounts { fields }
        XCTAssertGreaterThan(counts["TSA"] ?? 0, 0)
        XCTAssertNil(counts["CMJ"])
        var game = world(["臺北松山機場"])
        let route = try game.buyAirRoute(from: 1, to: "香港", metres: 810_000, size: .regional)
        for (language, time, name) in [(DisplayLanguage.english, "39 min", "Taipei Songshan Airport"),
                                       (.traditionalChinese, "39 分鐘", "臺北松山機場"), (.japanese, "39分", "台北松山空港")] {
            let result = try await card(game, language, counts: counts)
            let row = try XCTUnwrap(result.rows.first)
            XCTAssertEqual(row.name, name)
            XCTAssertEqual(row.code, .codeC)
            XCTAssertEqual(row.overnightMargin, counts["TSA"].map { $0 - route.aircraft })
            XCTAssertTrue(row.turnaround.contains(time), row.turnaround)
            for text in [result.title, result.note, result.more, row.turnaround, row.adjacent, row.capacity] {
                XCTAssertFalse(text.isEmpty)
                XCTAssertFalse(text.contains("{0}"))
                if language == .japanese { XCTAssertTrue(text.contains(where: { !$0.isASCII && $0.isLetter }), text) }
            }
        }
    }

    func testCancelledSnapshotDoesNotReturnPartialRows() async throws {
        let snapshot = try XCTUnwrap(Advisor(world: world(["福岡機場"]), language: .english))
        let work = Task { @MainActor in try await snapshot.card(standCounts: [:]) }
        work.cancel()
        do {
            _ = try await work.value
            XCTFail("A cancelled task must throw.")
        } catch is CancellationError {}
    }
}
