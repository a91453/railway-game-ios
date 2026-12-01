import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1091 (REF-BUS-TRANSFER-CARD): station panel off-station feeder-bus
/// intelligence card querying RealBuses, RealCoaches, GameWorld.coachStops,
/// and player-built BusRoutes.
final class StationBusTransferCardTests: XCTestCase {
    private let metre = WorldCoordinate.unitsPerMetre
    private let cell = Land.cellLength
    private let taipeiAnchor = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!

    private func makeRealWorld(withStationAt point: PlanPoint? = nil) throws -> (GameWorld, StationID, RealWorldFrame) {
        let bounds = try WorldBounds(width: 64 * cell, height: 64 * cell)
        var world = GameWorld(bounds: bounds, economy: GameEconomy(balance: 200_000_000, costs: .standard))
        world.setGeoAnchor(taipeiAnchor)
        let stationPoint = point ?? CellPosition(row: 32, column: 32).middle
        let station = try world.buildStation(named: "Taipei Main", at: stationPoint)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        return (world, station.id, frame)
    }

    private func coordinate(offsetEastMetres: Double, offsetNorthMetres: Double, from point: PlanPoint, frame: RealWorldFrame) -> RealRailways.Coordinate {
        let x = Double(point.x) + offsetEastMetres * Double(metre)
        let y = Double(point.y) - offsetNorthMetres * Double(metre)
        let coord = frame.coordinate(worldX: x, worldY: y)
        return RealRailways.Coordinate(latitude: coord.latitude, longitude: coord.longitude)
    }

    private func makeRealBusLibrary(
        routes: [(key: String, name: String, headway: Int, estimated: Bool, stops: [(name: String, coord: RealRailways.Coordinate)])]
    ) throws -> RealBusLibrary {
        let scale = 100_000
        let allCoords = routes.flatMap { $0.stops.map(\.coord) }
        let minLon = Int(((allCoords.map(\.longitude).min() ?? 121.5) * Double(scale)).rounded(.down)) - 100
        let maxLon = Int(((allCoords.map(\.longitude).max() ?? 121.5) * Double(scale)).rounded(.up)) + 100
        let minLat = Int(((allCoords.map(\.latitude).min() ?? 25.0) * Double(scale)).rounded(.down)) - 100
        let maxLat = Int(((allCoords.map(\.latitude).max() ?? 25.0) * Double(scale)).rounded(.up)) + 100

        let indexJSON = """
        {
          "schema": 1,
          "scale": \(scale),
          "places": [
            {
              "city": "Taipei",
              "name": "臺北市",
              "file": "taipei.json",
              "source": "tdx",
              "routes": \(routes.count),
              "estimatedHeadways": 0,
              "bounds": [\(minLon), \(minLat), \(maxLon), \(maxLat)]
            }
          ]
        }
        """

        var routeJSONs: [String] = []
        for route in routes {
            let pts = route.stops.count >= 2
                ? route.stops.map(\.coord)
                : [route.stops[0].coord, RealRailways.Coordinate(latitude: route.stops[0].coord.latitude + 0.001, longitude: route.stops[0].coord.longitude)]
            var shapeDeltas: [Int] = []
            var prevLon = 0
            var prevLat = 0
            for pt in pts {
                let lon = Int((pt.longitude * Double(scale)).rounded())
                let lat = Int((pt.latitude * Double(scale)).rounded())
                shapeDeltas.append(lon - prevLon)
                shapeDeltas.append(lat - prevLat)
                prevLon = lon
                prevLat = lat
            }
            var cumMetres: [Int] = [0]
            var run = 0.0
            for (a, b) in zip(pts, pts.dropFirst()) {
                run += a.distance(to: b)
                cumMetres.append(Int(run.rounded()))
            }
            let stopNames = route.stops.map { "\"\($0.name)\"" }.joined(separator: ",")
            let stopMetres = Array(cumMetres.prefix(route.stops.count)).map(String.init).joined(separator: ",")
            let totalMetres = max(cumMetres.last ?? 100, 100)
            routeJSONs.append("""
            {
              "key": "\(route.key)",
              "route": "\(route.key)",
              "name": "\(route.name)",
              "subRoute": "",
              "direction": 0,
              "headway": \(route.headway),
              "headwayEstimated": \(route.estimated ? "true" : "false"),
              "metres": \(totalMetres),
              "shape": [\(shapeDeltas.map(String.init).joined(separator: ","))],
              "stopNames": [\(stopNames)],
              "stopMetres": [\(stopMetres)]
            }
            """)
        }

        let cityJSON = """
        {
          "schema": 1,
          "city": "Taipei",
          "routes": [\(routeJSONs.joined(separator: ","))]
        }
        """
        let cityData = Data(cityJSON.utf8)
        return try RealBusLibrary(index: Data(indexJSON.utf8)) { _, _ in cityData }
    }

    private func makeRealCoaches(
        routes: [(key: String, name: String, kind: String, departures: [Int], stops: [(name: String, coord: RealRailways.Coordinate)])]
    ) throws -> RealCoaches {
        let scale = 100_000
        let allCoords = routes.flatMap { $0.stops.map(\.coord) }
        let minLon = Int(((allCoords.map(\.longitude).min() ?? 121.5) * Double(scale)).rounded(.down)) - 100
        let maxLon = Int(((allCoords.map(\.longitude).max() ?? 121.5) * Double(scale)).rounded(.up)) + 100
        let minLat = Int(((allCoords.map(\.latitude).min() ?? 25.0) * Double(scale)).rounded(.down)) - 100
        let maxLat = Int(((allCoords.map(\.latitude).max() ?? 25.0) * Double(scale)).rounded(.up)) + 100

        var routeJSONs: [String] = []
        for route in routes {
            let pts = route.stops.map(\.coord)
            var shapeDeltas: [Int] = []
            var prevLon = 0
            var prevLat = 0
            for pt in pts {
                let lon = Int((pt.longitude * Double(scale)).rounded())
                let lat = Int((pt.latitude * Double(scale)).rounded())
                shapeDeltas.append(lon - prevLon)
                shapeDeltas.append(lat - prevLat)
                prevLon = lon
                prevLat = lat
            }
            var cumMetres: [Int] = [0]
            var run = 0.0
            for (a, b) in zip(pts, pts.dropFirst()) {
                run += a.distance(to: b)
                cumMetres.append(Int(run.rounded()))
            }
            let stopNames = route.stops.map { "\"\($0.name)\"" }.joined(separator: ",")
            let stopMetres = cumMetres.map(String.init).joined(separator: ",")
            let stopCities = route.stops.map { _ in "\"TPE\"" }.joined(separator: ",")
            let stopMinutes = route.stops.enumerated().map { String($0.offset * 15) }.joined(separator: ",")
            let tripMinutes = route.departures.map(String.init).joined(separator: ",")
            let tripDays = route.departures.map { _ in "127" }.joined(separator: ",")
            let totalMetres = max(cumMetres.last ?? 1000, 1000)
            routeJSONs.append("""
            {
              "key": "\(route.key)",
              "route": "\(route.key)",
              "name": "\(route.name)",
              "subRoute": "\(route.name)",
              "direction": 0,
              "kind": "\(route.kind)",
              "operators": ["國光客運"],
              "headsign": "臺北→桃園機場",
              "headsignEn": "Taipei - Taoyuan Airport",
              "metres": \(totalMetres),
              "shape": [\(shapeDeltas.map(String.init).joined(separator: ","))],
              "stopNames": [\(stopNames)],
              "stopMetres": [\(stopMetres)],
              "stopCities": [\(stopCities)],
              "stopMinutes": [\(stopMinutes)],
              "tripMinutes": [\(tripMinutes)],
              "tripDays": [\(tripDays)],
              "fare": 140
            }
            """)
        }

        let json = """
        {
          "schema": 1,
          "scale": \(scale),
          "origin": { "fetched": "2026-10-27" },
          "bounds": [\(minLon), \(minLat), \(maxLon), \(maxLat)],
          "routes": [\(routeJSONs.joined(separator: ","))]
        }
        """
        return try RealCoaches(data: Data(json.utf8))
    }

    // MARK: - Empty & Missing Station

    func testEmptyWhenNoBusesOrCoachesNearby() throws {
        let (world, stationID, _) = try makeRealWorld()
        let card = try XCTUnwrap(StationBusTransferCard.build(world: world, stationID: stationID))
        XCTAssertTrue(card.isEmpty)
        XCTAssertEqual(card.totalStops, 0)
        XCTAssertEqual(card.totalRoutes, 0)
    }

    func testReturnsNilForUnknownStation() throws {
        let (world, _, _) = try makeRealWorld()
        XCTAssertNil(StationBusTransferCard.build(world: world, stationID: StationID(rawValue: 999)))
    }

    // MARK: - Walk Time Estimate

    func testWalkMinutesEstimate() {
        XCTAssertEqual(StationBusTransferCard.walkMinutes(forMetres: 0), 1)
        XCTAssertEqual(StationBusTransferCard.walkMinutes(forMetres: 60), 1)
        XCTAssertEqual(StationBusTransferCard.walkMinutes(forMetres: 120), 2)
        XCTAssertEqual(StationBusTransferCard.walkMinutes(forMetres: 300), 5)
    }

    // MARK: - City Buses (RealBuses)

    func testCityBusesFilterByRadiusMergeOppositeStopsAndCapBadges() throws {
        let (world, stationID, frame) = try makeRealWorld()
        let stationPoint = try XCTUnwrap(world.station(id: stationID)).point

        let closeEast = coordinate(offsetEastMetres: 80, offsetNorthMetres: 0, from: stationPoint, frame: frame)
        let closeOpposite = coordinate(offsetEastMetres: 100, offsetNorthMetres: 0, from: stationPoint, frame: frame)
        let midSouth = coordinate(offsetEastMetres: 0, offsetNorthMetres: -220, from: stationPoint, frame: frame)
        let tooFar = coordinate(offsetEastMetres: 500, offsetNorthMetres: 0, from: stationPoint, frame: frame)

        // 7 routes at "臺北車站(忠孝)" across two opposite stops 20 m apart,
        // plus 1 stop at 220 m and 1 stop outside 350 m.
        let library = try makeRealBusLibrary(routes: [
            (key: "R262_0", name: "262", headway: 8, estimated: false, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R262_1", name: "262", headway: 12, estimated: true, stops: [("臺北車站(忠孝)", closeOpposite), ("遠方", tooFar)]),
            (key: "R307_0", name: "307", headway: 5, estimated: false, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R202_0", name: "202", headway: 15, estimated: false, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R205_0", name: "205", headway: 18, estimated: false, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R212_0", name: "212", headway: 20, estimated: false, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R232_0", name: "232", headway: 25, estimated: false, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R605_0", name: "605", headway: 30, estimated: true, stops: [("臺北車站(忠孝)", closeEast), ("遠方", tooFar)]),
            (key: "R22_0", name: "22", headway: 30, estimated: true, stops: [("館前路", midSouth), ("遠方", tooFar)]),
        ])

        let card = try XCTUnwrap(StationBusTransferCard.build(
            world: world,
            stationID: stationID,
            realBuses: library,
            radiusMetres: 350,
            in: .traditionalChinese
        ))

        XCTAssertFalse(card.isEmpty)
        XCTAssertEqual(card.groups.map(\.category), [.cityBus])
        let stops = card.groups[0].stops
        XCTAssertEqual(stops.map(\.name), ["臺北車站(忠孝)", "館前路"], "sorted by walking distance; 500 m stop excluded")

        let mainStop = stops[0]
        XCTAssertEqual(mainStop.routes.count, 7, "opposite-side 262 merged and deduplicated")
        XCTAssertEqual(mainStop.visibleRoutes.count, StationBusTransferCard.maxVisibleBadges)
        XCTAssertEqual(mainStop.hiddenRouteCount, 1)
        XCTAssertEqual(mainStop.routes.first?.label, "307", "shortest headway first")
        XCTAssertEqual(mainStop.bestHeadwayMinutes, 5)
        XCTAssertFalse(mainStop.headwayEstimated)
        XCTAssertEqual(mainStop.activityTier, .high)
        XCTAssertTrue((75...85).contains(mainStop.distanceMetres))

        let secondStop = stops[1]
        XCTAssertEqual(secondStop.bestHeadwayMinutes, 30)
        XCTAssertTrue(secondStop.headwayEstimated)
        XCTAssertEqual(secondStop.activityTier, .local)
        XCTAssertTrue(secondStop.frequencyText(in: .traditionalChinese).contains("約每 30 分一班"))
    }

    // MARK: - Intercity Coaches (RealCoaches + CoachStops)

    func testCoachesCombineRealCoachesAndSimulatedCoachStops() throws {
        var (world, stationID, frame) = try makeRealWorld()
        let stationPoint = try XCTUnwrap(world.station(id: stationID)).point

        let terminalCoord = coordinate(offsetEastMetres: 150, offsetNorthMetres: 0, from: stationPoint, frame: frame)
        let airportCoord = coordinate(offsetEastMetres: 5_000, offsetNorthMetres: 0, from: stationPoint, frame: frame)
        let coaches = try makeRealCoaches(routes: [
            (key: "THB1819_0", name: "1819", kind: "freeway", departures: Array(stride(from: 300, to: 1380, by: 20)),
             stops: [("臺北轉運站", terminalCoord), ("桃園機場", airportCoord)]),
            (key: "THB1618_0", name: "1618", kind: "freeway", departures: Array(stride(from: 360, to: 1260, by: 60)),
             stops: [("臺北轉運站", terminalCoord), ("嘉義", airportCoord)]),
        ])

        // Add a matching simulated CoachStop at the same spot + a second standalone hub.
        let hubPoint = PlanPoint(x: stationPoint.x + 155 * metre, y: stationPoint.y)
        let westHubPoint = PlanPoint(x: stationPoint.x - 240 * metre, y: stationPoint.y)
        let hub1 = CoachStop(id: 1, name: "臺北轉運站", point: hubPoint, dailyCoaches: 120, dailyPassengers: 1800, hours: Array(repeating: 5, count: 24))
        let hub2 = CoachStop(id: 2, name: "國光客運西站", point: westHubPoint, dailyCoaches: 30, dailyPassengers: 450, hours: Array(repeating: 1, count: 24))
        world.setCoachStops([hub1, hub2])
        world.coachStops[0].yesterdayRiders = 420

        let card = try XCTUnwrap(StationBusTransferCard.build(
            world: world,
            stationID: stationID,
            realCoaches: coaches,
            radiusMetres: 350,
            in: .traditionalChinese
        ))

        XCTAssertEqual(card.groups.map(\.category), [.intercityCoach])
        let stops = card.groups[0].stops
        XCTAssertEqual(stops.count, 2)
        XCTAssertEqual(stops[0].name, "臺北轉運站")
        XCTAssertEqual(stops[0].routes.map(\.label), ["1819", "1618"])
        XCTAssertEqual(stops[0].dailyDepartures, 120)
        XCTAssertEqual(stops[0].recentRiders, 420)
        XCTAssertEqual(stops[0].activityTier, .high)
        XCTAssertEqual(stops[1].name, "國光客運西站")
        XCTAssertEqual(stops[1].dailyDepartures, 30)
        XCTAssertEqual(stops[1].activityTier, .steady)
    }

    // MARK: - Player Bus Routes & Multi-Category Priority

    func testPlayerBusRoutesAndExecutiveCategoryOrdering() throws {
        var (world, stationID, frame) = try makeRealWorld()
        let stationPoint = try XCTUnwrap(world.station(id: stationID)).point

        world.setEconomyMode(.management)
        world.enableRoads()
        try world.setRoads(
            (32...40).map { CellPosition(row: 32, column: $0) },
            in: [LandBlock(row: 2, column: 2)]
        )
        let activeRoute = try world.createBusRoute(
            to: stationID,
            stops: [CellPosition(row: 32, column: 36), CellPosition(row: 32, column: 34)],
            service: .every(minutes: 10),
            buses: 4
        )
        let suspendedRoute = try world.createBusRoute(
            to: stationID,
            stops: [CellPosition(row: 32, column: 38)],
            service: .every(minutes: 15),
            buses: 0
        )

        let coachPoint = PlanPoint(x: stationPoint.x + 180 * metre, y: stationPoint.y)
        world.setCoachStops([
            CoachStop(id: 1, name: "客運站", point: coachPoint, dailyCoaches: 25, dailyPassengers: 300, hours: Array(repeating: 1, count: 24)),
        ])

        let busCoord = coordinate(offsetEastMetres: 90, offsetNorthMetres: 0, from: stationPoint, frame: frame)
        let farCoord = coordinate(offsetEastMetres: 900, offsetNorthMetres: 0, from: stationPoint, frame: frame)
        let library = try makeRealBusLibrary(routes: [
            (key: "R1_0", name: "紅30", headway: 15, estimated: false, stops: [("站前廣場", busCoord), ("終點", farCoord)]),
        ])

        let card = try XCTUnwrap(StationBusTransferCard.build(
            world: world,
            stationID: stationID,
            realBuses: library,
            radiusMetres: 350,
            in: .english
        ))

        XCTAssertEqual(card.groups.map(\.category), [.playerBus, .intercityCoach, .cityBus])
        let playerStops = card.groups[0].stops
        XCTAssertEqual(playerStops.count, 2)
        XCTAssertEqual(playerStops[0].id, "player:\(activeRoute.id.rawValue)")
        XCTAssertEqual(playerStops[0].activeBuses, 4)
        XCTAssertEqual(playerStops[0].bestHeadwayMinutes, 10)
        XCTAssertEqual(playerStops[0].activityTier, .high)
        XCTAssertEqual(playerStops[1].id, "player:\(suspendedRoute.id.rawValue)")
        XCTAssertNil(playerStops[1].bestHeadwayMinutes)
        XCTAssertEqual(playerStops[1].activityTier, .local)
        XCTAssertEqual(playerStops[1].frequencyText(in: .english), "Suspended (no buses)")
    }

    // MARK: - Trilingual Translations

    func testAllTrilingualStringsTranslateInJapaneseWithoutFallback() {
        let sampleStops: [StationBusTransferCard.Stop] = [
            StationBusTransferCard.Stop(
                id: "p1", category: .playerBus, name: "Stop A", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 100, walkMinutes: 2,
                routes: [StationBusTransferCard.RouteBadge(id: "r1", label: "Feeder 1")],
                bestHeadwayMinutes: 10, activeBuses: 2, activityTier: .high
            ),
            StationBusTransferCard.Stop(
                id: "p2", category: .playerBus, name: "Stop B", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 120, walkMinutes: 2,
                routes: [StationBusTransferCard.RouteBadge(id: "r2", label: "Feeder 2")],
                bestHeadwayMinutes: 10, recentRiders: 120, activeBuses: 3, activityTier: .high
            ),
            StationBusTransferCard.Stop(
                id: "p3", category: .playerBus, name: "Stop C", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 150, walkMinutes: 3, routes: [],
                bestHeadwayMinutes: nil, activeBuses: 0, activityTier: .local
            ),
            StationBusTransferCard.Stop(
                id: "c1", category: .intercityCoach, name: "Hub 1", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 180, walkMinutes: 3, routes: [],
                dailyDepartures: 80, recentRiders: 250, activityTier: .high
            ),
            StationBusTransferCard.Stop(
                id: "c2", category: .intercityCoach, name: "Hub 2", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 200, walkMinutes: 3, routes: [],
                dailyDepartures: 24, activityTier: .steady
            ),
            StationBusTransferCard.Stop(
                id: "b1", category: .cityBus, name: "Bus 1", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 90, walkMinutes: 2,
                routes: [StationBusTransferCard.RouteBadge(id: "b1", label: "307")],
                bestHeadwayMinutes: 8, headwayEstimated: false, activityTier: .high
            ),
            StationBusTransferCard.Stop(
                id: "b2", category: .cityBus, name: "Bus 2", point: PlanPoint(x: 0, y: 0),
                distanceMetres: 210, walkMinutes: 4,
                routes: [StationBusTransferCard.RouteBadge(id: "b2", label: "22")],
                bestHeadwayMinutes: 30, headwayEstimated: true, activityTier: .local
            ),
        ]
        let card = StationBusTransferCard(
            stationID: StationID(rawValue: 1),
            stationName: "Test",
            radiusMetres: 350,
            groups: [StationBusTransferCard.Group(category: .playerBus, stops: sampleStops)]
        )

        XCTAssertNotEqual(StationBusTransferCard.sectionTitle(in: .japanese), StationBusTransferCard.sectionTitle(in: .english))
        XCTAssertNotEqual(card.summaryText(in: .japanese), card.summaryText(in: .english))
        XCTAssertNotEqual(StationBusTransferCard.footerText(in: .japanese), StationBusTransferCard.footerText(in: .english))
        XCTAssertNotEqual(StationBusTransferCard.showMoreText(remaining: 3, in: .japanese), StationBusTransferCard.showMoreText(remaining: 3, in: .english))
        XCTAssertNotEqual(StationBusTransferCard.showLessText(in: .japanese), StationBusTransferCard.showLessText(in: .english))

        for category in StationBusTransferCard.Category.allCases {
            XCTAssertNotEqual(category.title(in: .japanese), category.title(in: .english), "\(category)")
        }
        for tier in [StationBusTransferCard.ActivityTier.local, .steady, .high] {
            XCTAssertNotEqual(tier.badgeText(in: .japanese), tier.badgeText(in: .english), "\(tier)")
        }
        for stop in sampleStops {
            XCTAssertNotEqual(stop.distanceText(in: .japanese), stop.distanceText(in: .english), stop.id)
            XCTAssertNotEqual(stop.frequencyText(in: .japanese), stop.frequencyText(in: .english), stop.id)
        }
    }
}
