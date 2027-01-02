import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2584: "View now" on the seasonal specials' cards
/// (``SeasonalTourismVisit``).
final class SeasonalTourismVisitTests: XCTestCase {
    private typealias Spec = SeasonalTourismSpecialSpec
    private static let languages: [DisplayLanguage] = [.english, .traditionalChinese, .japanese]
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources")
    /// The specials no map of the game has.
    private static let notOpen = ["jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal", "jp-yufuin-no-mori-onsen"]

    private struct Stations: Decodable {
        struct Feature: Decodable {
            struct Properties: Decodable { let name: String? }
            struct Geometry: Decodable { let coordinates: [Double] }
            let properties: Properties
            let geometry: Geometry
        }
        let features: [Feature]
    }

    private func stations(of map: RailDiscoveryRegion) throws -> [Stations.Feature] {
        let path = switch map {
        case .taiwan: "RealRailways"
        case .kyushu: "MapPacks/fukuoka"
        case .kansai: "MapPacks/kansai"
        case .hongKong: "MapPacks/hongkong"
        case .rovaniemi: "MapPacks/rovaniemi"
        }
        let url = Self.resources.appendingPathComponent(path).appendingPathComponent("track_stations.geojson")
        return try JSONDecoder().decode(Stations.self, from: Data(contentsOf: url)).features
    }

    /// A map of `side` metres round `latitude`, `longitude`.
    private func world(_ latitude: Double, _ longitude: Double, side: Int64 = 16_384) throws -> GameWorld {
        var world = GameWorld(
            bounds: try WorldBounds(width: side * 64, height: side * 64),
            economy: GameEconomy(balance: 1_000_000_000_000),
            clock: GameClock(speed: .x1)
        )
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        return world
    }

    @MainActor
    private func visits(_ world: GameWorld) -> [String: SeasonalTourismVisit] {
        GameSession(world: world).seasonalTourismBoard.visits
    }

    // MARK: - The maps' data

    func testEveryRouteIsOnItsMapAndTheOthersAreNotOpen() throws {
        XCTAssertEqual(Set(Spec.catalog.map(\.id)).subtracting(SeasonalTourismRoute.routes.keys), Set(Self.notOpen))
        for spec in Spec.catalog {
            guard let route = SeasonalTourismRoute.routes[spec.id] else {
                // Some station of its own is on no map of the game.
                let names = try RailDiscoveryRegion.allCases.flatMap { try stations(of: $0) }.compactMap(\.properties.name)
                let status = SeasonalTourismSpecialEngine.status(
                    of: spec, inMonth: 1, stationKeys: SeasonalTourismSpecialEngine.stationKeys(names)
                )
                XCTAssertFalse(status.missingStations.isEmpty, "\(spec.id) could be opened now")
                continue
            }
            XCTAssertEqual(SeasonalTourismBoard.mapRegion(of: route.map), spec.region, spec.id)
            XCTAssertEqual(route.places.count, spec.stations.count, spec.id)
            let onMap = try stations(of: route.map)
            for (stop, place) in zip(spec.stations, route.places) {
                let isThere = onMap.contains { feature in
                    guard let name = feature.properties.name else { return false }
                    return stop.matches(normalizedKeys: [RealRailways.stationKey(name)])
                        && abs(feature.geometry.coordinates[0] - place.longitude) < 0.000_01
                        && abs(feature.geometry.coordinates[1] - place.latitude) < 0.000_01
                }
                XCTAssertTrue(isThere, "\(spec.id) \(stop.nameZH)")
            }
        }
        for key in SeasonalTourismRoute.sharedTrainKeys {
            XCTAssertTrue(Spec.catalog.contains { $0.trainKey == key }, key)
        }
    }

    func testTheWordsInAllThreeLanguages() {
        let title = SeasonalTourismVisit.buttonTitle
        XCTAssertEqual([title.english, title.chinese, title.japanese], ["View now", "現在去看", "今すぐ見に行く"])
        XCTAssertNil(SeasonalTourismVisit.ready.note)
        XCTAssertEqual(SeasonalTourismVisit.notOpen.note?.chinese, "這條路線還沒有開放")
        for visit in SeasonalTourismVisit.allCases where visit != .ready {
            XCTAssertEqual(Set(Self.languages.compactMap { visit.note?.text(in: $0) }).count, 3, visit.rawValue)
        }
    }

    // MARK: - The cards

    @MainActor
    func testTheCardSaysWhyItCannotBeSeen() throws {
        let board = GameSession(world: try world(32.79, 130.69)).seasonalTourismBoard
        for (id, canVisit, note) in [
            ("jp-aso-boy-highlands", true, nil),
            ("jp-nagoya-museky-holiday", false, "這條路線還沒有開放"),
            ("jp-kyoto-arashiyama-seasonal", false, "這條路線還沒有開放"),
            ("jp-yufuin-no-mori-onsen", false, "這條路線還沒有開放"),
            ("tw-blue-train-south-link", false, "這條路線在另一張地圖上"),
        ] as [(String, Bool, String?)] {
            let spec = try XCTUnwrap(Spec.spec(id))
            let status = SeasonalTourismSpecialEngine.status(of: spec, inMonth: 1, stationKeys: [])
            let card = SeasonalTourismCard(status: status, visit: try XCTUnwrap(board.visits[id]), in: .traditionalChinese)
            XCTAssertEqual(card.canVisit, canVisit, id)
            XCTAssertEqual(card.visitNote, note, id)
            XCTAssertEqual(card.visitText, "現在去看")
        }
    }

    @MainActor
    func testWhereEachMapStands() throws {
        // Round Taipei: Taiwan's are on the map, but past its small start.
        let taipei = visits(try world(25.0478, 121.517))
        XCTAssertEqual(taipei["tw-blue-train-south-link"], .outsideMap)
        XCTAssertEqual(taipei["hk-mid-autumn-overnight"], .otherMap)
        // The whole island.
        let island = visits(try world(23.7, 121, side: 420_000))
        for spec in Spec.catalog where spec.region == .taiwan { XCTAssertEqual(island[spec.id], .ready, spec.id) }
        XCTAssertEqual(visits(try world(22.2988, 114.1722))["hk-mid-autumn-overnight"], .ready)
        XCTAssertEqual(visits(try world(66.498, 25.705))["fi-christmas-night-train"], .ready)
        // Kansai has Osaka-umeda, but no Arashiyama; and Aso is on Kyushu's.
        let kansai = visits(try world(34.6937, 135.5022))
        for id in Self.notOpen { XCTAssertEqual(kansai[id], .notOpen, id) }
        XCTAssertEqual(kansai["jp-aso-boy-highlands"], .otherMap)
    }

    // MARK: - Going there

    @MainActor
    func testWithNoTrainItFliesToTheFirstStation() throws {
        var hongKong = try world(22.2988, 114.1722)
        let session = GameSession(world: hongKong)
        XCTAssertTrue(session.visitSeasonalSpecial("hk-mid-autumn-overnight"))
        let frame = try XCTUnwrap(RealWorldFrame(world: hongKong))
        let request = try XCTUnwrap(session.cameraRequest)
        let at = frame.coordinate(worldX: Double(request.location.x), worldY: Double(request.location.y))
        XCTAssertEqual(at.latitude, 22.29718, accuracy: 0.000_01, "尖沙咀, with nothing built")
        XCTAssertEqual(at.longitude, 114.172169, accuracy: 0.000_01)

        // A station of the company's comes first.
        let place = frame.worldPosition(latitude: 22.282231, longitude: 114.191849)
        let tinHau = try hongKong.buildStation(named: "天后", at: PlanPoint(x: Int64(place.x), y: Int64(place.y)))
        let built = GameSession(world: hongKong)
        XCTAssertTrue(built.visitSeasonalSpecial("hk-mid-autumn-overnight"))
        XCTAssertEqual(built.cameraRequest?.location, tinHau.point)

        // Nothing to go to: nothing moves.
        for id in ["jp-nagoya-museky-holiday", "tw-blue-train-south-link", "no-such-special"] {
            let stays = GameSession(world: hongKong)
            XCTAssertFalse(stays.visitSeasonalSpecial(id), id)
            XCTAssertNil(stays.cameraRequest, id)
        }
    }

    /// A line of three stations with one train of `type`.
    private func line(_ type: TrainType, named names: [String]) throws -> GameWorld {
        var world = try LineBuilder.line(
            through: [PlanPoint(x: 20_000, y: 8_192), PlanPoint(x: 220_000, y: 8_192), PlanPoint(x: 420_000, y: 8_192)],
            in: try makeWorld(width: 500_000, height: 32_768, balance: 100_000_000, speed: .x1)
        )
        for (station, name) in zip(world.stations.map(\.id), names) { try world.renameStation(station, to: name) }
        try world.setStandingTrainType(TrainID(rawValue: 1), to: type)
        return world
    }

    @MainActor
    func testARunningTrainIsFollowed() throws {
        // The Blue Train, wherever it runs.
        let blue = GameSession(world: try line(.blueTrain, named: ["A", "B", "C"]))
        XCTAssertEqual(blue.seasonalTourismBoard.visits["tw-blue-train-south-link"], .ready)
        XCTAssertTrue(blue.visitSeasonalSpecial("tw-blue-train-south-link"))
        XCTAssertEqual(blue.followedTrainID, TrainID(rawValue: 1))
        XCTAssertNil(blue.cameraRequest, "follows, does not fly")
        // The same train is no Shan-Lan.
        XCTAssertFalse(blue.visitSeasonalSpecial("tw-shanlan-rice-waves"))

        // A railcar is the lantern festival's only on its line.
        let elsewhere = GameSession(world: try line(.dr1000, named: ["A", "B", "C"]))
        XCTAssertEqual(elsewhere.seasonalTourismBoard.visits["tw-pingxi-lantern-extras"], .otherMap)
        XCTAssertFalse(elsewhere.visitSeasonalSpecial("tw-pingxi-lantern-extras"))
        let pingxi = GameSession(world: try line(.dr1000, named: ["瑞芳", "十分", "平溪"]))
        XCTAssertTrue(pingxi.visitSeasonalSpecial("tw-pingxi-lantern-extras"))
        XCTAssertEqual(pingxi.followedTrainID, TrainID(rawValue: 1))

        // Another train there: to the first station, and off the train followed.
        let other = GameSession(world: try line(.blueTrain, named: ["瑞芳", "十分", "平溪"]))
        other.followTrain(TrainID(rawValue: 1))
        XCTAssertTrue(other.visitSeasonalSpecial("tw-pingxi-lantern-extras"))
        XCTAssertNil(other.followedTrainID)
        XCTAssertEqual(other.cameraRequest?.location, other.world.stations.first { $0.name == "瑞芳" }?.point)
    }

    @MainActor
    func testItChangesNothingInTheWorld() throws {
        let session = GameSession(world: try line(.blueTrain, named: ["枋寮", "大武", "金崙"]))
        let before = session.world
        XCTAssertTrue(session.visitSeasonalSpecial("tw-blue-train-south-link"))
        _ = session.seasonalTourismBoard
        XCTAssertEqual(session.world, before)
    }
}
