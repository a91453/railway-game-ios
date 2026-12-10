import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1282 (KANSAI-AIRPORTS-AND-3-TRAINS): Kansai International and
/// Itami on the Kansai map (``AirportCatalog``): where they stand, their
/// runways (decision 1277), the flights to Taiwan that open its map from
/// Kansai's and back (decision 712), and Itami's domestic routes.
/// Decision 1287 (AIRPORTS-AUDIT-168): Kobe's beside them, and each one's
/// domestic part.
@MainActor
final class KansaiAirportsTests: XCTestCase {
    private func kansai() throws -> GameWorld {
        GameWorld.newOverseasGame(try KansaiRailwaysTests.ground())
    }

    private func airport(_ world: GameWorld, _ english: String) throws -> Airport {
        try XCTUnwrap(world.airports.first { $0.englishName == english }, english)
    }

    /// The three are on the Kansai map, after nothing else (the map has no
    /// other airport of the catalogue), with their published runways.
    func testBothAreOnTheKansaiMap() throws {
        let world = try kansai()
        XCTAssertEqual(world.airports.map(\.englishName), ["Kansai International Airport", "Osaka International Airport (Itami)", "Kobe Airport"])
        XCTAssertEqual(try airport(world, "Kansai International Airport").longestRunwayMetres, 4_000)
        XCTAssertEqual(try airport(world, "Osaka International Airport (Itami)").longestRunwayMetres, 3_000)
        let kix = try airport(world, "Kansai International Airport")
        XCTAssertEqual(kix.firstHour, 0)
        XCTAssertEqual(kix.lastHour, 24)
        let itami = try airport(world, "Osaka International Airport (Itami)")
        XCTAssertEqual(itami.firstHour, 7)
        XCTAssertEqual(itami.lastHour, 21)
        // Decision 1287: Kobe's 2,500 m, open 07:00 to 23:00.
        let kobe = try airport(world, "Kobe Airport")
        XCTAssertEqual(kobe.longestRunwayMetres, 2_500)
        XCTAssertEqual(kobe.firstHour, 7)
        XCTAssertEqual(kobe.lastHour, 23)
        // Every wide-body runway (decision 1277): all three take every size.
        for size in AircraftSize.allCases {
            XCTAssertTrue(kix.takes(size) && itami.takes(size) && kobe.takes(size), "\(size)")
        }
        // None is on another map.
        for name in ["關西國際機場", "大阪國際機場（伊丹）", "神戶機場"] {
            XCTAssertFalse(GameWorld.newWholeTaiwanGame().airports.contains { $0.name == name })
            XCTAssertFalse(GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground()).airports.contains { $0.name == name })
        }
    }

    /// Each stands by the airfield the 3D map draws: within the 4 km the
    /// 3D map's aircraft look for their airport in (``Map3DAircraft``).
    func testTheyStandByTheirAirfields() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fields = try RealAirfields(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/kansai/airfields.json"))).fields
        for key in ["kix", "itm", "ukb"] {
            let place = try XCTUnwrap(AirportCatalog.overseasPlaces.first { $0.key == key })
            let field = try XCTUnwrap(fields.first { $0.iata == key.uppercased() }, key)
            let metres = AirportCatalog.metres(from: (place.latitude, place.longitude), to: (field.at.latitude, field.at.longitude))
            XCTAssertLessThan(metres, 2_000, key)
        }
        // Decision 1287: each on its station's OpenStreetMap node (Kansai
        // Airport 6468743342, Osaka Airport 6124550318, Kobe Airport
        // 4044964909); Itami's was 465 m off before.
        for (key, node) in [("kix", (34.435926, 135.243413)), ("itm", (34.791377, 135.442003)), ("ukb", (34.63727, 135.22911))] {
            let place = try XCTUnwrap(AirportCatalog.overseasPlaces.first { $0.key == key })
            XCTAssertLessThan(AirportCatalog.metres(from: (place.latitude, place.longitude), to: node), 25, key)
        }
        XCTAssertEqual(Double(AirportCatalog.metres(from: (34.79556, 135.44167), to: (34.791377, 135.442003))), 465, accuracy: 5)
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
        // Itami's are domestic, Kansai International's to Taiwan are not;
        // decision 1287: its other flights are domestic in their share of
        // 2025 (6,571,307 of 34,096,882 passengers), and Kobe's none is for
        // sale (its flights abroad are charters).
        let itami = try airport(world, "Osaka International Airport (Itami)")
        XCTAssertEqual(itami.domesticShare, 1_000)
        XCTAssertTrue(itami.destinations.allSatisfy(\.isDomestic))
        let kix = try airport(world, "Kansai International Airport")
        XCTAssertFalse(kix.destinations.contains { !$0.isRest && $0.isDomestic })
        XCTAssertEqual(kix.domesticShare, 6_571_307 * 1_000 / 34_096_882)
        XCTAssertFalse(list.contains { $0.airportName == "神戶機場" })
        let kobe = try airport(world, "Kobe Airport")
        XCTAssertEqual(kobe.domesticShare, 3_654_610 * 1_000 / 4_059_855)
    }

    /// The airport's row: Itami's flights all domestic; decision 1287:
    /// Kansai International's and Kobe's both, each kind counted.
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
        let both = try XCTUnwrap(kix.destinationsText(in: .traditionalChinese))
        XCTAssertTrue(both.hasPrefix("國內線 "), both)
        XCTAssertTrue(both.contains("臺北桃園"), both)
        let kobe = try XCTUnwrap(days.first { $0.airport.englishName == "Kobe Airport" })
        XCTAssertGreaterThan(kobe.flights, 80)
        XCTAssertTrue(try XCTUnwrap(kobe.destinationsText(in: .traditionalChinese)).hasPrefix("國內線 "))
        XCTAssertEqual(kobe.airport.title(in: .japanese), "神戸空港")
        XCTAssertEqual(kix.airport.title(in: .japanese), "関西国際空港")
        XCTAssertEqual(itami.airport.title(in: .japanese), "大阪国際空港（伊丹）")
    }
}
