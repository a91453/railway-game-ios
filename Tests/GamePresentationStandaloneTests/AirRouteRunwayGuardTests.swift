import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1277: the catalogue's runways, the air routes' sizes the
/// panels offer by them, and one aircraft at a stand at a time on the 3D
/// map.
@MainActor
final class AirRouteRunwayGuardTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func taiwan() -> GameWorld {
        var world = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, balance: Money(10_000_000_000_000), land: [], rules: .simple)
        world.setEconomyMode(.management)
        return world
    }

    private func listing(_ list: [AirRouteListing], _ airport: String, _ destination: String) throws -> AirRouteListing {
        try XCTUnwrap(list.first { $0.airportName == airport && $0.destination.name == destination }, "\(airport) → \(destination)")
    }

    // MARK: - The catalogue

    /// Every place of the catalogue has its longest runway, and the new
    /// game's airports carry it.
    func testEveryAirportHasItsRunway() {
        for place in AirportCatalog.places + AirportCatalog.overseasPlaces {
            XCTAssertNotNil(AirportCatalog.runways[place.key], place.key)
        }
        XCTAssertEqual(Set(AirportCatalog.runways.keys), Set((AirportCatalog.places + AirportCatalog.overseasPlaces).map(\.key)))
        let world = taiwan()
        XCTAssertFalse(world.airports.isEmpty)
        for airport in world.airports {
            XCTAssertNotNil(airport.longestRunwayMetres, airport.englishName)
        }
        XCTAssertEqual(world.airports.first { $0.englishName == "Lanyu Airport" }?.longestRunwayMetres, 1_123)
    }

    /// Each published figure is near the longest runway the 3D map draws
    /// at that airport (OpenStreetMap's line runs over the paved ends
    /// some figures leave out: Tainan's and Penghu's some 19 % longer).
    /// Iki's and Iwakuni's airfields are not in the map packs.
    func testTheRunwaysAgreeWithTheAirfieldsDrawn() throws {
        let files = ["RailwayGameApp/Resources/BaseMap/taiwan_airfields.json", "RailwayGameApp/Resources/MapPacks/hongkong/airfields.json",
                     "RailwayGameApp/Resources/MapPacks/fukuoka/airfields.json", "RailwayGameApp/Resources/MapPacks/kansai/airfields.json"]
        let fields = try files.flatMap { try RealAirfields(data: Data(contentsOf: Self.root.appendingPathComponent($0))).fields }
        func metres(_ line: [RealAirfields.Point]) -> Double {
            zip(line, line.dropFirst()).reduce(0) { sum, pair in
                let (a, b) = pair
                let east = (b.longitude - a.longitude) * 111_320 * cos((a.latitude + b.latitude) / 2 * .pi / 180)
                let north = (b.latitude - a.latitude) * 111_320
                return sum + (east * east + north * north).squareRoot()
            }
        }
        var checked = 0
        for place in AirportCatalog.places + AirportCatalog.overseasPlaces where !["iki", "iwk"].contains(place.key) {
            let iata = String(place.key.prefix(3)).uppercased()
            let field = try XCTUnwrap(fields.first { $0.iata == iata }, iata)
            let drawn = try XCTUnwrap(field.runways.map { metres($0.line) }.max(), iata)
            let published = Double(try XCTUnwrap(AirportCatalog.runways[place.key]))
            XCTAssertTrue((0.95...1.2).contains(drawn / published), "\(iata): \(Int(drawn)) m drawn, \(Int(published)) m published")
            checked += 1
        }
        // Decision 1282: and Kansai International's and Itami's;
        // decision 1287: and Kobe's.
        XCTAssertEqual(checked, 27)
    }

    /// The sizes' runways are the 3D map's for the types they are drawn
    /// as, so a route's aircraft is drawn as bought.
    func testTheSizesRunwaysAreThe3DMapsFigures() {
        for size in AircraftSize.allCases {
            XCTAssertEqual(Int64(Map3DAircraft.figures(Map3DAircraft.kind(of: size)).runway), size.minimumRunwayMetres, "\(size)")
        }
    }

    // MARK: - The panels

    /// Taitung to Lanyu: only the nineteen-seater; each larger size says
    /// Lanyu's runway is too short, and the panel picks the small one.
    func testAnIslandRouteOffersOnlyWhatItsRunwayTakes() throws {
        let world = taiwan()
        let lanyu = try listing(AirRouteMarket.listings(in: world), "臺東機場", "蘭嶼")
        let estimates = AirRouteMarket.estimates(lanyu, frequency: .real, in: world)
        XCTAssertEqual(estimates.filter { $0.offer != nil }.map(\.size), [.commuter])
        for estimate in estimates where estimate.size != .commuter {
            XCTAssertEqual(estimate.shortRunway?.englishName, "Lanyu Airport", "\(estimate.size)")
        }
        XCTAssertEqual(AirRouteMarket.suggestedSize(estimates), .commuter)
        let wide = try XCTUnwrap(estimates.first { $0.size == .wideBody })
        XCTAssertEqual(wide.refusal(in: .traditionalChinese), "蘭嶼機場跑道太短：這種飛機要 2,500 公尺。")
        XCTAssertEqual(wide.refusal(in: .english), "Lanyu Airport's runway is too short: this aircraft needs 2,500 m.")
        XCTAssertNil(estimates[0].refusal(in: .english))
    }

    /// The real routes of the big airports keep every size: Songshan to
    /// Penghu, Taoyuan to Hong Kong, Songshan to Kinmen (off the map).
    /// Taitung's 2,439 m takes no wide-body jet, so Taitung to Songshan
    /// offers the other three.
    func testTheLongRunwaysKeepEverySize() throws {
        let world = taiwan()
        let list = AirRouteMarket.listings(in: world)
        for (airport, destination) in [("臺北松山機場", "澎湖"), ("桃園機場第二航廈", "香港"), ("臺北松山機場", "金門"), ("高雄國際機場", "香港"),
                                       ("臺中國際機場", "澎湖"), ("臺北松山機場", "東京羽田")] {
            let estimates = AirRouteMarket.estimates(try listing(list, airport, destination), frequency: .real, in: world)
            XCTAssertTrue(estimates.allSatisfy { $0.shortRunway == nil }, "\(airport) → \(destination)")
        }
        let taitung = try listing(list, "臺北松山機場", "臺東")
        let estimates = AirRouteMarket.estimates(taitung, frequency: .real, in: world)
        XCTAssertEqual(estimates.filter { $0.shortRunway != nil }.map(\.size), [.wideBody])
        // Every route for sale has a size it can fly.
        for item in list {
            XCTAssertTrue(AirRouteMarket.estimates(item, frequency: .real, in: world).contains { $0.offer != nil }, item.id)
        }
    }

    /// A route's card lists only the sizes its runways take, with a line
    /// saying why; one both runways take for all sizes has none.
    func testTheCardListsTheSizesTheRunwaysTake() throws {
        let session = GameSession(world: taiwan(), language: .traditionalChinese)
        let list = session.airRouteListings
        XCTAssertTrue(session.buyAirRoute(try listing(list, "臺東機場", "蘭嶼"), size: .commuter, frequency: .real))
        XCTAssertTrue(session.buyAirRoute(try listing(list, "臺北松山機場", "澎湖"), size: .narrowBody, frequency: .real))
        let routes = session.world.airRoutes
        let island = try XCTUnwrap(session.airRouteCard(routes[0].id))
        XCTAssertEqual(island.sizes, [.commuter])
        XCTAssertEqual(island.runwayNote, "更大的飛機要更長的跑道，這條航線的機場沒有。")
        XCTAssertNil(session.airRouteChangePrice(routes[0].id, size: .regional))
        let penghu = try XCTUnwrap(session.airRouteCard(routes[1].id))
        XCTAssertEqual(penghu.sizes, AircraftSize.allCases)
        XCTAssertNil(penghu.runwayNote)
        // Asked anyway, GameCore refuses and says why.
        session.setAirRouteSize(routes[0].id, to: .regional)
        XCTAssertEqual(session.world.airRoute(id: routes[0].id)?.size, .commuter)
        XCTAssertEqual(session.message?.text, "跑道太短，這種飛機要 1,200 公尺。請選小一點的飛機。")
    }

    // MARK: - The stands

    /// A field of `count` stands beside its runway, each joined straight to
    /// it, so every stand takes flights (decision 702).
    private func field(stands count: Int) -> Map3DAircraft.Laid.Field {
        var field = Map3DAircraft.Laid.Field(
            seed: 11, airports: [0],
            stands: (0..<count).map { .init(nose: Map3DPoint(600 + Float($0) * 80, 0, 150), forward: Map3DPoint(0, 0, 1), room: 40) },
            runways: [.init(a: Map3DPoint(0, 0, 0), b: Map3DPoint(3_000, 0, 0), length: 3_000)],
            wide: 0, propeller: 0.5
        )
        field.layTaxiways([])
        return field
    }

    /// However busy, no two aircraft stand at one stand at once: an
    /// island's two stands (decision 702 gave them out every hour, and the
    /// next hour's take-off stood where the last hour's landing still
    /// stood), a few more, and a big field's.
    func testNoTwoAircraftStandAtOneStand() {
        for count in [1, 2, 3, 4, 5, 7, 30] {
            let field = field(stands: count)
            XCTAssertEqual(field.rotation.count, count, "every stand turns")
            let laid = Map3DAircraft.Laid(fields: [field])
            let busy = Map3DAircraft.Traffic(day: 2, landings: [Array(repeating: 4, count: 24)], takeOffs: [Array(repeating: 4, count: 24)])
            var parked = 0
            for second in stride(from: 2.0 * 86_400, to: 3.0 * 86_400, by: 30) {
                let stands = laid.aircraft(second: second, traffic: busy).compactMap(\.stand)
                XCTAssertEqual(stands.count, Set(stands).count, "\(count) stands, at \(second)")
                parked += stands.count
            }
            XCTAssertGreaterThan(parked, 0, "\(count) stands: aircraft still turn round at them")
        }
    }

    /// The three lanes share out the rotation, each stand in one, and an
    /// hour gives out each of its lane's stands once.
    func testTheLanesShareOutTheRotation() {
        let field = field(stands: 10)
        let lanes = (0..<3).map { Map3DAircraft.Laid.lane(of: field, hours: Int64($0)) }
        XCTAssertEqual(lanes.flatMap { $0 }.sorted(), field.rotation.sorted())
        XCTAssertEqual(Map3DAircraft.Laid.lane(of: field, hours: 7), lanes[1])
        XCTAssertEqual(Map3DAircraft.Laid.lane(of: field, hours: -1), lanes[2])
        let traffic = Map3DAircraft.Traffic(day: 0, landings: [Array(repeating: 9, count: 24)], takeOffs: [Array(repeating: 9, count: 24)])
        for hour in 0..<24 {
            let given = Map3DAircraft.Laid.flights(of: field, day: 0, hour: hour, traffic: traffic).compactMap(\.stand)
            XCTAssertEqual(given.count, Set(given).count, "hour \(hour)")
            XCTAssertTrue(Set(given).isSubset(of: lanes[hour % 3]), "hour \(hour)")
        }
    }
}
