import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1177 (0.6.0 (162), the owner: 「全日本無法鋪公車路線」): on a map
/// whose land is read in as it is needed, a street away from every station
/// takes a bus stop. Before, GameSession's bus tool knew a road's cells only
/// where the land was read (round the stations, and in the tiles the company
/// owns), so a map opened whole with no station yet (Kyushu's, Hong Kong's,
/// Taiwan's too) refused every tap: 「點車站開接駁公車，或點路面開市區公車。」
@MainActor
final class JapanBusRoadsTests: XCTestCase {
    private typealias Place = (latitude: Double, longitude: Double)
    private static let hakata: Place = (33.5897, 130.4207)
    private static let kagoshima: Place = (31.5840, 130.5412)
    private static let central: Place = (22.2819, 114.1581)
    private static let taipei: Place = (25.0478, 121.5170)

    private func taiwanBaseMap() throws -> Data {
        let resources = BundledRealData.directory.deletingLastPathComponent()
        return try Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan.pmtiles"), options: .alwaysMapped)
    }

    /// A game on `city`'s map opened whole, no station built and no line
    /// bought, with its people, water and base map, as the launcher starts it.
    private func overseas(_ city: OverseasMap) throws -> GameSession {
        let ground = try OverseasGround(city: city, pack: try XCTUnwrap(HongKongRailwaysTests.pack(city)))
        let world = GameWorld.newOverseasGame(ground, wholeMap: true, balance: Money(100_000_000_000))
        let session = GameSession(world: world, language: .traditionalChinese)
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        session.baseMap = try BaseMapTiles(data: taiwanBaseMap(), cities: ground.baseMaps)
        session.readLandRoundStations()
        session.selectTool(.bus)
        return session
    }

    /// The whole of Taiwan, no station built and no line bought.
    private func taiwan() throws -> GameSession {
        let session = GameSession(world: GameWorld.newWholeTaiwanGame(), language: .traditionalChinese)
        try CommandLogReplay.realWorld.install(
            RealWorldDataSet(population: true, places: true, water: true, heights: true, coverage: true, baseMap: true), in: session
        )
        session.readLandRoundStations()
        session.selectTool(.bus)
        return session
    }

    private func point(_ place: Place, in world: GameWorld) throws -> PlanPoint {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let position = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        return PlanPoint(x: Int64(position.x.rounded()), y: Int64(position.y.rounded()))
    }

    /// Taps within 10 m of one of the base map's bus roads, in the square
    /// `metres` each way round `centre`, nearest rows first.
    private func taps(round centre: PlanPoint, within metres: Int, _ roads: BusRoads) -> [PlanPoint] {
        var found: [PlanPoint] = []
        for dy in stride(from: -metres, through: metres, by: 37) {
            for dx in stride(from: -metres, through: metres, by: 29) {
                let tap = PlanPoint(x: centre.x + Int64(dx) * WorldCoordinate.unitsPerMetre, y: centre.y + Int64(dy) * WorldCoordinate.unitsPerMetre)
                if roads.place(near: tap, within: 10) != nil { found.append(tap) }
            }
        }
        return found
    }

    /// With no station on the map, taps two streets round `place`, opens
    /// the city bus route between them and checks it runs.
    private func opensACityRoute(in session: GameSession, round place: Place, _ name: String) throws {
        XCTAssertTrue(session.world.stations.isEmpty, name)
        XCTAssertEqual(session.world.roads?.cells.count, 0, "\(name): no land is read yet, so GameCore knows no road")
        let centre = try point(place, in: session.world)
        let roads = try XCTUnwrap(session.busRoads, "\(name): its base map has bus roads")
        let reach = Land.cellLength
        let first = try XCTUnwrap(taps(round: centre, within: 150, roads).first, "\(name): a street by the place")
        session.tapBusTool(at: first, reach: reach)
        XCTAssertTrue(session.busDraft.city, "\(name): \(session.message?.text ?? "no message")")
        XCTAssertEqual(session.busDraft.stops.count, 1, name)
        let cells = try XCTUnwrap(session.world.roads).cells
        XCTAssertFalse(cells.isEmpty, "\(name): the streets round the tap are read in")
        XCTAssertTrue(cells.contains(try XCTUnwrap(session.busDraft.stops.first)), "\(name): the stop stands on a road GameCore knows")
        XCTAssertNotNil(roads.place(near: try XCTUnwrap(session.busDraft.stopPoints.first), within: 1), "\(name): and on the street drawn")
        guard case .readLand(BusRoute.stopReach, first)? = session.commandLog.entries.last?.action else {
            return XCTFail("\(name): the land read is logged, so a replay reads it too")
        }

        // A second stop some 400 to 900 m on, whichever street a bus reaches.
        let far = PlanPoint(x: centre.x + 650 * WorldCoordinate.unitsPerMetre, y: centre.y)
        for tap in taps(round: far, within: 250, roads) {
            session.tapBusTool(at: tap, reach: reach)
            if session.busDraft.stops.count == 2, session.busPreview?.canOpen == true { break }
            if session.busDraft.stops.count == 2 { session.tapBusTool(at: try XCTUnwrap(session.busDraft.stopPoints.last), reach: reach) }
        }
        XCTAssertEqual(session.busDraft.stops.count, 2, "\(name): \(session.message?.text ?? "no message")")
        XCTAssertTrue(session.confirmBusRoute(), "\(name): \(session.message?.text ?? "no message")")
        let route = try XCTUnwrap(session.world.busRoutes.last, name)
        XCTAssertNil(route.station, name)
        XCTAssertEqual(route.stops.count, 2, name)
    }

    func testAStreetInKyushuTakesACityBusWithNoStationOnTheMap() throws {
        let session = try overseas(.fukuoka)
        try opensACityRoute(in: session, round: Self.hakata, "Hakata")
    }

    /// The far end of the map, whose streets come from another prefecture's
    /// part of the pack.
    func testAStreetInKagoshimaTakesACityBus() throws {
        let session = try overseas(.fukuoka)
        try opensACityRoute(in: session, round: Self.kagoshima, "Kagoshima")
    }

    func testAStreetInHongKongTakesACityBusWithNoStationOnTheMap() throws {
        let session = try overseas(.hongKong)
        try opensACityRoute(in: session, round: Self.central, "Central")
    }

    func testAStreetInTaiwanTakesACityBusWithNoStationOnTheMap() throws {
        let session = try taiwan()
        try opensACityRoute(in: session, round: Self.taipei, "Taipei")
    }

    /// A tap off every street is still refused, and says what to tap.
    func testATapOffTheStreetsIsStillRefused() throws {
        let session = try overseas(.fukuoka)
        let roads = try XCTUnwrap(session.busRoads)
        let centre = try point(Self.hakata, in: session.world)
        var off: PlanPoint?
        search: for dy in stride(from: -300, through: 300, by: 7) {
            for dx in stride(from: -300, through: 300, by: 7) {
                let tap = PlanPoint(x: centre.x + Int64(dx) * WorldCoordinate.unitsPerMetre, y: centre.y + Int64(dy) * WorldCoordinate.unitsPerMetre)
                if roads.place(near: tap, within: BusRoadNetwork.snapReach + 5) == nil {
                    off = tap
                    break search
                }
            }
        }
        session.tapBusTool(at: try XCTUnwrap(off, "somewhere 30 m from every street"), reach: Land.cellLength)
        XCTAssertFalse(session.busDraft.isBegun)
        XCTAssertEqual(session.message?.text, "點車站開接駁公車，或點路面開市區公車。")
    }
}
