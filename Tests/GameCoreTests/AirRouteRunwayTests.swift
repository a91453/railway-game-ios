import Foundation
@testable import GameCore
import XCTest

/// Decision 1277: an air route flies only aircraft both its airports'
/// runways take (``Airport/longestRunwayMetres``,
/// ``AircraftSize/minimumRunwayMetres``).
final class AirRouteRunwayTests: XCTestCase {
    private let terminal = PlanPoint(x: 31_000, y: 26_768)
    private let island = PlanPoint(x: 95_000, y: 26_768)
    private let toIsland = AirDestination(name: "離島", englishName: "Island", isDomestic: true, yearlyPassengers: 1_000_000, yearlyFlights: 7_300)
    private let toHome = AirDestination(name: "機場", englishName: "Airport", isDomestic: true, yearlyPassengers: 1_000_000, yearlyFlights: 7_300)
    private let hongKong = AirDestination(name: "香港", englishName: "Hong Kong", isDomestic: false, yearlyPassengers: 3_000_000, yearlyFlights: 21_900)

    /// A managed company with NT$10 billion: a long-runway airport (3,660
    /// m, Taoyuan's) and an island's strip of `islandRunway` metres.
    private func world(mainRunway: Int64? = 3_660, islandRunway: Int64? = 1_123) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 131_072, height: 65_536),
                                  economy: fixtureEconomy(balance: Money(1_000_000_000_000), costs: testCosts))
        world.setEconomyMode(.management)
        world.setAirports([
            Airport(id: 1, name: "機場", englishName: "Airport", point: terminal, dailyPassengers: 16_000, dailyFlights: 150,
                    destinations: [hongKong, toIsland], longestRunwayMetres: mainRunway),
            Airport(id: 2, name: "離島", englishName: "Island", point: island, dailyPassengers: 3_000, dailyFlights: 40,
                    firstHour: 7, lastHour: 21, destinations: [toHome], longestRunwayMetres: islandRunway),
        ])
        return world
    }

    func testTheSizesNeedTheRunwaysThe3DMapDrawsThemOn() {
        XCTAssertEqual(AircraftSize.allCases.map(\.minimumRunwayMetres), [0, 1_200, 1_800, 2_500])
        let airport = Airport(id: 1, name: "蘭嶼", englishName: "Lanyu", point: terminal, dailyPassengers: 90, dailyFlights: 6, longestRunwayMetres: 1_123)
        XCTAssertEqual(AircraftSize.allCases.filter { airport.takes($0) }, [.commuter])
        let unknown = Airport(id: 1, name: "蘭嶼", englishName: "Lanyu", point: terminal, dailyPassengers: 90, dailyFlights: 6)
        XCTAssertEqual(AircraftSize.allCases.filter { unknown.takes($0) }, AircraftSize.allCases, "no runway figure, no limit")
    }

    /// The far airport's runway counts as the airport's own, whichever end
    /// the route is bought from.
    func testAnIslandsShortRunwayRefusesTheLargerSizesAtEitherEnd() throws {
        var world = try world()
        for size in [AircraftSize.regional, .narrowBody, .wideBody] {
            let before = world
            XCTAssertThrowsError(try world.buyAirRoute(from: 1, to: "離島", farAirport: 2, size: size)) {
                XCTAssertEqual($0 as? GameError, .runwayTooShort(airport: 2, size: size))
            }
            XCTAssertThrowsError(try world.airRouteOffer(from: 2, to: "機場", farAirport: 1, size: size)) {
                XCTAssertEqual($0 as? GameError, .runwayTooShort(airport: 2, size: size))
            }
            XCTAssertEqual(world, before)
        }
        XCTAssertNoThrow(try world.buyAirRoute(from: 1, to: "離島", farAirport: 2, size: .commuter))
    }

    /// A route abroad from the short strip is refused at its own end.
    func testTheAirportsOwnRunwayIsChecked() throws {
        let world = try world(mainRunway: 2_439)
        XCTAssertThrowsError(try world.airRouteOffer(from: 1, to: "香港", metres: 810_000, size: .wideBody)) {
            XCTAssertEqual($0 as? GameError, .runwayTooShort(airport: 1, size: .wideBody))
        }
        XCTAssertNoThrow(try world.airRouteOffer(from: 1, to: "香港", metres: 810_000, size: .narrowBody))
    }

    func testLongRunwaysTakeEverySize() throws {
        let world = try world(islandRunway: 2_605)
        for size in AircraftSize.allCases {
            XCTAssertNoThrow(try world.airRouteOffer(from: 1, to: "離島", farAirport: 2, size: size), "\(size)")
            XCTAssertNoThrow(try world.airRouteOffer(from: 1, to: "香港", metres: 810_000, size: size), "\(size)")
        }
        // A world whose airports say nothing of their runways (a save of
        // before) refuses nothing either.
        let unknown = try self.world(mainRunway: nil, islandRunway: nil)
        for size in AircraftSize.allCases {
            XCTAssertNoThrow(try unknown.airRouteOffer(from: 1, to: "離島", farAirport: 2, size: size), "\(size)")
        }
    }

    /// Changing to a size a runway does not take is refused and changes
    /// nothing; a size both take is bought as before.
    func testAnotherSizeMustFitBothRunways() throws {
        var world = try world(islandRunway: 1_900)
        let route = try world.buyAirRoute(from: 1, to: "離島", farAirport: 2, size: .regional)
        XCTAssertEqual(world.airRouteShortRunway(route, size: .wideBody), 2)
        XCTAssertNil(world.airRouteShortRunway(route, size: .narrowBody))
        let before = world
        XCTAssertThrowsError(try world.setAirRouteSize(route.id, to: .wideBody)) {
            XCTAssertEqual($0 as? GameError, .runwayTooShort(airport: 2, size: .wideBody))
        }
        XCTAssertEqual(world, before)
        try world.setAirRouteSize(route.id, to: .narrowBody)
        XCTAssertEqual(world.airRoute(id: route.id)?.size, .narrowBody)
    }

    /// A route bought before the runways were known keeps flying, and
    /// keeps its size: only a change is checked.
    func testARouteBoughtBeforeKeepsItsAircraft() throws {
        var world = try world(mainRunway: nil, islandRunway: nil)
        let route = try world.buyAirRoute(from: 1, to: "離島", farAirport: 2, size: .wideBody)
        let airports = world.airports.map { airport in
            Airport(id: airport.id, name: airport.name, englishName: airport.englishName, point: airport.point,
                    dailyPassengers: airport.dailyPassengers, dailyFlights: airport.dailyFlights, firstHour: airport.firstHour,
                    lastHour: airport.lastHour, destinations: airport.destinations, longestRunwayMetres: airport.id == 2 ? 1_123 : 3_660)
        }
        world.setAirports(airports)
        XCTAssertEqual(world.airRoute(id: route.id)?.size, .wideBody)
        XCTAssertNoThrow(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))))
        XCTAssertNoThrow(try world.setAirRouteFrequency(route.id, to: .reduced), "only the size is checked")
        XCTAssertThrowsError(try world.setAirRouteSize(route.id, to: .narrowBody)) {
            XCTAssertEqual($0 as? GameError, .runwayTooShort(airport: 2, size: .narrowBody))
        }
        try world.setAirRouteSize(route.id, to: .commuter)
    }

    // MARK: - Saves

    /// An airport saved before decision 1277 has no runway and loads with
    /// none; one with a runway keeps it; nothing is written for none.
    func testTheRunwayIsReadWhenPresentAndOtherwiseNone() throws {
        let old = #"{"id":1,"name":"蘭嶼","englishName":"Lanyu","x":10,"y":20,"dailyPassengers":90,"dailyFlights":6}"#
        let decoded = try JSONDecoder().decode(Airport.self, from: Data(old.utf8))
        XCTAssertNil(decoded.longestRunwayMetres)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self).contains("runway"))
        let withRunway = Airport(id: 1, name: "蘭嶼", englishName: "Lanyu", point: terminal, dailyPassengers: 90, dailyFlights: 6, longestRunwayMetres: 1_123)
        XCTAssertEqual(try JSONDecoder().decode(Airport.self, from: JSONEncoder().encode(withRunway)), withRunway)
    }

    /// The map's figures outside 1 to 6,000 m are left out; a save holding
    /// one is refused.
    func testARunwayOutOfRangeIsLeftOutOrRefused() throws {
        var world = try world(islandRunway: 0)
        XCTAssertNil(world.airports[1].longestRunwayMetres)
        world.setAirports(world.airports.map { airport in
            Airport(id: airport.id, name: airport.name, englishName: airport.englishName, point: airport.point,
                    dailyPassengers: airport.dailyPassengers, dailyFlights: airport.dailyFlights, firstHour: airport.firstHour,
                    lastHour: airport.lastHour, destinations: airport.destinations, longestRunwayMetres: 9_000)
        })
        XCTAssertTrue(world.airports.allSatisfy { $0.longestRunwayMetres == nil })
        let saved = String(decoding: try JSONEncoder().encode(SavedGame(world: try self.world())), as: UTF8.self)
        XCTAssertTrue(saved.contains(#""runway":1123"#))
        let broken = saved.replacingOccurrences(of: #""runway":1123"#, with: #""runway":0"#)
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: Data(broken.utf8)))
    }
}
