import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1282 (KANSAI-AIRPORTS-AND-3-TRAINS): Kansai International and
/// Itami on the Kansai map (``AirportCatalog``): where they stand, their
/// runways (decision 1277), the flights to Taiwan that open its map from
/// Kansai's and back (decision 712), and Itami's domestic routes.
@MainActor
final class KansaiAirportsTests: XCTestCase {
    private func kansai() throws -> GameWorld {
        GameWorld.newOverseasGame(try KansaiRailwaysTests.ground())
    }

    private func airport(_ world: GameWorld, _ english: String) throws -> Airport {
        try XCTUnwrap(world.airports.first { $0.englishName == english }, english)
    }

    /// Both are on the Kansai map, after nothing else (the map has no
    /// other airport of the catalogue), with their published runways.
    func testBothAreOnTheKansaiMap() throws {
        let world = try kansai()
        XCTAssertEqual(world.airports.map(\.englishName), ["Kansai International Airport", "Osaka International Airport (Itami)"])
        XCTAssertEqual(try airport(world, "Kansai International Airport").longestRunwayMetres, 4_000)
        XCTAssertEqual(try airport(world, "Osaka International Airport (Itami)").longestRunwayMetres, 3_000)
        let kix = try airport(world, "Kansai International Airport")
        XCTAssertEqual(kix.firstHour, 0)
        XCTAssertEqual(kix.lastHour, 24)
        let itami = try airport(world, "Osaka International Airport (Itami)")
        XCTAssertEqual(itami.firstHour, 7)
        XCTAssertEqual(itami.lastHour, 21)
        // Every wide-body runway (decision 1277): both take every size.
        for size in AircraftSize.allCases {
            XCTAssertTrue(kix.takes(size) && itami.takes(size), "\(size)")
        }
        // Neither is on another map.
        for name in ["關西國際機場", "大阪國際機場（伊丹）"] {
            XCTAssertFalse(GameWorld.newWholeTaiwanGame().airports.contains { $0.name == name })
            XCTAssertFalse(GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground()).airports.contains { $0.name == name })
        }
    }

    /// Each stands by the airfield the 3D map draws: within the 4 km the
    /// 3D map's aircraft look for their airport in (``Map3DAircraft``).
    func testTheyStandByTheirAirfields() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fields = try RealAirfields(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/kansai/airfields.json"))).fields
        for key in ["kix", "itm"] {
            let place = try XCTUnwrap(AirportCatalog.overseasPlaces.first { $0.key == key })
            let field = try XCTUnwrap(fields.first { $0.iata == key.uppercased() }, key)
            let metres = AirportCatalog.metres(from: (place.latitude, place.longitude), to: (field.at.latitude, field.at.longitude))
            XCTAssertLessThan(metres, 2_000, key)
        }
    }

    /// Taoyuan's two terminals and Kaohsiung fly to Osaka (tables 50-1 and
    /// 50-2), so they open Kansai's map; on Kansai's, Kansai International
    /// flies to Taiwan with the same figures at both ends and opens
    /// Taiwan's, and Itami, with no flights abroad, does not.
    func testKansaiInternationalFliesToTaiwanBothWays() throws {
        let airports = GameWorld.newWholeTaiwanGame().airports
        XCTAssertEqual(airports.filter { $0.flies(to: .kansai) }.map(\.englishName), [
            "Taoyuan Airport Terminal 1", "Taoyuan Airport Terminal 2", "Kaohsiung International Airport",
        ])
        var world = try kansai()
        XCTAssertEqual(world.airports.filter { $0.flies(to: AirMap.taiwan) }.map(\.name), ["關西國際機場"])
        XCTAssertFalse(world.airports.contains { $0.flies(to: .hongKong) || $0.flies(to: .fukuoka) })
        let place = try XCTUnwrap(AirportCatalog.overseasPlaces.first { $0.key == "kix" })
        XCTAssertEqual(place.routes.map(\.to), ["tpe", "khh"])
        for route in place.routes {
            let taiwan = AirportCatalog.places.filter { $0.key.hasPrefix(route.to) }.flatMap(\.routes).first { $0.to == "osa" }
            XCTAssertEqual(taiwan?.passengers, route.passengers, route.to)
            XCTAssertEqual(taiwan?.flights, route.flights, route.to)
        }
        let here = OverseasMap.kansai.rawValue
        let routes = AirRoutes(cities: [.kansai], opened: [here], here: here)
        let kix = try XCTUnwrap(world.airports.firstIndex { $0.englishName == "Kansai International Airport" })
        let itami = try XCTUnwrap(world.airports.firstIndex { $0.englishName == "Osaka International Airport (Itami)" })
        world.airports[itami].yesterdayRiders = 5_000
        XCTAssertEqual(routes.earned(in: world), [], "Itami flies only within Japan")
        world.airports[kix].yesterdayRiders = 499
        XCTAssertEqual(routes.earned(in: world), [])
        world.airports[kix].yesterdayRiders = 500
        XCTAssertEqual(routes.earned(in: world), [.taiwan])
    }

    /// Itami's flights are all domestic, its four to Kyushu named and for
    /// sale, flown the great-circle distance to Kyushu's airports; Kansai
    /// International's two to Taiwan are for sale with every size.
    func testTheirRoutesForSale() throws {
        var world = try kansai()
        world.setEconomyMode(.management)
        let list = AirRouteMarket.listings(in: world)
        XCTAssertEqual(list.filter { $0.airportName == "大阪國際機場（伊丹）" }.map(\.destination.name), ["福岡", "鹿兒島", "熊本", "長崎"])
        XCTAssertEqual(list.filter { $0.airportName == "關西國際機場" }.map(\.destination.name), ["臺北桃園", "高雄"])
        for item in list {
            XCTAssertNil(item.farAirport, item.id)
            let metres = try XCTUnwrap(item.metres, item.id)
            XCTAssertTrue((400_000...2_000_000).contains(metres), "\(item.id): \(metres) m")
            let estimates = AirRouteMarket.estimates(item, frequency: .real, in: world)
            XCTAssertTrue(estimates.allSatisfy { $0.shortRunway == nil }, item.id)
            XCTAssertTrue(estimates.contains { $0.offer != nil }, item.id)
        }
        // Itami to Fukuoka about 480 km, Kansai to Taoyuan about 1,700 km.
        let fukuoka = try XCTUnwrap(list.first { $0.destination.name == "福岡" }?.metres)
        XCTAssertEqual(Double(fukuoka), 480_000, accuracy: 25_000)
        let taoyuan = try XCTUnwrap(list.first { $0.destination.name == "臺北桃園" }?.metres)
        XCTAssertEqual(Double(taoyuan), 1_700_000, accuracy: 60_000)
        // Itami's are domestic, Kansai International's to Taiwan are not.
        let itami = try airport(world, "Osaka International Airport (Itami)")
        XCTAssertEqual(itami.domesticShare, 1_000)
        XCTAssertTrue(itami.destinations.allSatisfy(\.isDomestic))
        let kix = try airport(world, "Kansai International Airport")
        XCTAssertFalse(kix.destinations.contains(where: \.isDomestic))
    }

    /// The airport's row: Itami's flights all domestic, Kansai
    /// International's all abroad, as the other airports of Japan on
    /// their maps.
    func testTheirDaysSayWhereTheyFly() throws {
        let world = try kansai()
        let days = world.airportDays()
        let kix = try XCTUnwrap(days.first { $0.airport.englishName == "Kansai International Airport" })
        let itami = try XCTUnwrap(days.first { $0.airport.englishName == "Osaka International Airport (Itami)" })
        XCTAssertGreaterThan(kix.flights, 400)
        XCTAssertGreaterThan(itami.flights, 250)
        let text = try XCTUnwrap(itami.destinationsText(in: .traditionalChinese))
        XCTAssertTrue(text.hasPrefix("都是國內線。"), text)
        XCTAssertTrue(text.contains("福岡"), text)
        let abroad = try XCTUnwrap(kix.destinationsText(in: .traditionalChinese))
        XCTAssertTrue(abroad.hasPrefix("都是國際及兩岸航線。"), abroad)
        XCTAssertEqual(kix.airport.title(in: .japanese), "関西国際空港")
        XCTAssertEqual(itami.airport.title(in: .japanese), "大阪国際空港（伊丹）")
    }
}
