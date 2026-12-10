import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class RailDiscoveryTests: XCTestCase {
    func testAllFourRegionsHaveValidCuratedSpotsAndTrilingualText() {
        let spots = RailDiscovery.allScenicSpots
        XCTAssertFalse(spots.isEmpty)
        XCTAssertEqual(Set(spots.map(\.id)).count, spots.count, "Every curated spot must have a unique ID.")

        for region in RailDiscoveryRegion.allCases {
            let regionSpots = RailDiscovery.curatedSpots(for: region)
            XCTAssertGreaterThanOrEqual(regionSpots.count, 4, "\(region.rawValue) should have at least 4 curated spots.")
            let bounds = region.coordinateBounds
            for spot in regionSpots {
                XCTAssertEqual(spot.region, region)
                XCTAssertGreaterThanOrEqual(spot.latitude, bounds.minLatitude, "\(spot.id) lat too low")
                XCTAssertLessThanOrEqual(spot.latitude, bounds.maxLatitude, "\(spot.id) lat too high")
                XCTAssertGreaterThanOrEqual(spot.longitude, bounds.minLongitude, "\(spot.id) lon too low")
                XCTAssertLessThanOrEqual(spot.longitude, bounds.maxLongitude, "\(spot.id) lon too high")
                XCTAssertGreaterThanOrEqual(spot.distance, Double(Map3DCamera.nearest), "\(spot.id) distance too close")
                XCTAssertLessThanOrEqual(spot.distance, Double(Map3DCamera.farthest), "\(spot.id) distance too far")
                XCTAssertGreaterThanOrEqual(spot.pitchDegrees, 20)
                XCTAssertLessThanOrEqual(spot.pitchDegrees, 80)

                for lang in DisplayLanguage.allCases {
                    let title = spot.title(in: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                    let guide = spot.guideNote(in: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                    XCTAssertFalse(title.isEmpty, "\(spot.id) title empty in \(lang)")
                    XCTAssertFalse(guide.isEmpty, "\(spot.id) guide empty in \(lang)")
                    XCTAssertFalse(title.contains("舊版"))
                    XCTAssertFalse(guide.contains("舊版"))
                    XCTAssertFalse(title.lowercased().contains("earlier version"))
                    XCTAssertFalse(guide.lowercased().contains("earlier version"))
                }
            }
        }
    }

    func testTrilingualCategoryAndRegionLabelsAreNonEmpty() {
        for lang in DisplayLanguage.allCases {
            for region in RailDiscoveryRegion.allCases {
                XCTAssertFalse(region.name(in: lang).isEmpty)
            }
            for category in RailScenicCategory.allCases {
                XCTAssertFalse(category.title(in: lang).isEmpty)
                XCTAssertFalse(category.symbolName.isEmpty)
            }
            for filter in RailDiscoveryOwnershipFilter.allCases {
                XCTAssertFalse(filter.title(in: lang).isEmpty)
            }
        }
    }

    func testRegionDetectionCoversFourMapsAndBlankMaps() throws {
        let taipeiAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        let hakataAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.5897, longitudeDegrees: 130.4207))
        let hkAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.2820, longitudeDegrees: 114.1585))
        let rovaniemiAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.4979, longitudeDegrees: 25.7058))

        XCTAssertEqual(RailDiscoveryRegion.detect(for: taipeiAnchor), .taiwan)
        XCTAssertEqual(RailDiscoveryRegion.detect(for: hakataAnchor), .kyushu)
        // Decision 1278: Japan's two maps apart: Umeda and Shimonoseki.
        let umedaAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 34.7034, longitudeDegrees: 135.4976))
        let shimonosekiAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.9497, longitudeDegrees: 130.9216))
        XCTAssertEqual(RailDiscoveryRegion.detect(for: umedaAnchor), .kansai)
        XCTAssertEqual(RailDiscoveryRegion.detect(for: shimonosekiAnchor), .kyushu)
        for map in [OverseasMap.fukuoka, .kansai] {
            let start = try XCTUnwrap(GeoAnchor(latitudeDegrees: map.arrival.latitude, longitudeDegrees: map.arrival.longitude))
            XCTAssertEqual(RailDiscoveryRegion.detect(for: start), map == .kansai ? .kansai : .kyushu, "\(map)")
        }
        XCTAssertEqual(RailDiscoveryRegion.detect(for: hkAnchor), .hongKong)
        XCTAssertEqual(RailDiscoveryRegion.detect(for: rovaniemiAnchor), .rovaniemi)

        let bounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        let economy = GameEconomy(balance: 1_000_000_000_000)
        let blankWorld = GameWorld(bounds: bounds, economy: economy)
        XCTAssertNil(RailDiscoveryRegion.detect(for: blankWorld))
        XCTAssertTrue(RailDiscovery.curatedSpots(for: blankWorld).isEmpty)
    }

    func testSearchNormalizationAndCategoryFiltering() throws {
        let bounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        let economy = GameEconomy(balance: 1_000_000_000_000)
        var world = GameWorld(bounds: bounds, economy: economy)
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))

        // Traditional 臺 normalizes to 台 and matches 台北車站三鐵共構.
        let taipeiMatches = RailDiscovery.curatedSpots(for: world, query: "臺北車站")
        XCTAssertTrue(taipeiMatches.contains(where: { $0.id == "tw-taipei-hub" }))

        // English search matches across languages.
        let pingxiMatches = RailDiscovery.curatedSpots(for: world, query: "Shifen")
        XCTAssertEqual(pingxiMatches.map(\.id), ["tw-pingxi-shifen"])

        // Japanese search matches Japanese titles/notes.
        let jaMatches = RailDiscovery.curatedSpots(for: world, query: "クラウドキャノピー")
        XCTAssertEqual(jaMatches.map(\.id), ["tw-kaohsiung-canopy"])

        // Category filter restricts strictly to that category.
        let scenicOnly = RailDiscovery.curatedSpots(for: world, category: .scenic)
        XCTAssertFalse(scenicOnly.isEmpty)
        XCTAssertTrue(scenicOnly.allSatisfy { $0.category == .scenic })
    }

    func testTourSteppingWrapsForwardAndBackward() {
        let spots = RailDiscovery.curatedSpots(for: .hongKong)
        XCTAssertEqual(spots.count, 4)

        var tour = RailDiscoveryTour(spots: spots)
        XCTAssertEqual(tour.currentIndex, 0)
        XCTAssertEqual(tour.progressText, "1 / 4")
        XCTAssertEqual(tour.currentSpot?.id, spots[0].id)

        // Wrap backwards from first to last.
        let wrappedPrev = tour.previous()
        XCTAssertEqual(wrappedPrev?.id, spots[3].id)
        XCTAssertEqual(tour.progressText, "4 / 4")

        // Wrap forwards from last to first.
        let wrappedNext = tour.next()
        XCTAssertEqual(wrappedNext?.id, spots[0].id)
        XCTAssertEqual(tour.progressText, "1 / 4")

        // Direct selection by ID.
        let selected = tour.select(id: spots[2].id)
        XCTAssertEqual(selected?.id, spots[2].id)
        XCTAssertEqual(tour.progressText, "3 / 4")

        // Empty tour is safe.
        var empty = RailDiscoveryTour(spots: [])
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(empty.currentSpot)
        XCTAssertNil(empty.next())
        XCTAssertNil(empty.previous())
        XCTAssertEqual(empty.progressText, "0 / 0")
    }

    func testCuratedSpotBridgesToCameraSpotAndBookmarkDetection() throws {
        let bounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        let economy = GameEconomy(balance: 1_000_000_000_000)
        var world = GameWorld(bounds: bounds, economy: economy)
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        world.setGeoAnchor(anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))

        let taipeiSpot = try XCTUnwrap(RailDiscovery.curatedSpots(for: .taiwan).first(where: { $0.id == "tw-taipei-hub" }))
        XCTAssertTrue(taipeiSpot.isWithinMap(world: world))

        let cameraSpot = taipeiSpot.cameraSpot(in: frame, language: .traditionalChinese)
        XCTAssertEqual(cameraSpot.name, taipeiSpot.titleZH)
        XCTAssertTrue(cameraSpot.savedIn3D)
        XCTAssertEqual(cameraSpot.distance, taipeiSpot.distance, accuracy: 1e-6)

        XCTAssertFalse(RailDiscovery.isBookmarked(taipeiSpot, in: [], frame: frame))
        XCTAssertTrue(RailDiscovery.isBookmarked(taipeiSpot, in: [cameraSpot], frame: frame))
    }

    func testLiveNetworkDiscoveryIncludesPlayerRoutesStationsAndFilters() throws {
        let bounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        let economy = GameEconomy(balance: 1_000_000_000_000)
        var world = GameWorld(bounds: bounds, economy: economy)
        let s1 = try world.buildStation(named: "北門總站", at: PlanPoint(x: 64 * 100, y: 64 * 100))
        let s2 = try world.buildStation(named: "南港展覽", at: PlanPoint(x: 64 * 300, y: 64 * 100))
        let line = try world.createLine(named: "藍線快車", stops: [s1.id, s2.id])
        let train = try world.purchaseTrain(named: "EMU900")
        try world.assignTrain(train.id, to: line.id)

        let allRoutes = RailDiscovery.routes(in: world, railways: nil, language: .traditionalChinese)
        XCTAssertEqual(allRoutes.count, 1)
        XCTAssertEqual(allRoutes[0].name, "藍線快車")
        XCTAssertTrue(allRoutes[0].isAcquired)
        XCTAssertTrue(allRoutes[0].isPlayerBuilt)
        XCTAssertEqual(allRoutes[0].activeTrainCount, 1)
        XCTAssertEqual(allRoutes[0].stationCount, 2)
        XCTAssertTrue(allRoutes[0].statusSummary(in: .traditionalChinese).contains("1 列運行中"))

        let unacquiredRoutes = RailDiscovery.routes(in: world, railways: nil, language: .traditionalChinese, ownership: .unacquired)
        XCTAssertTrue(unacquiredRoutes.isEmpty)

        let ownedStations = RailDiscovery.stations(in: world, railways: nil, language: .traditionalChinese, ownership: .owned)
        XCTAssertEqual(ownedStations.count, 2)
        XCTAssertTrue(ownedStations.allSatisfy { $0.isOwned && $0.activeTrainCount == 1 })

        let searched = RailDiscovery.stations(in: world, railways: nil, language: .traditionalChinese, query: "南港")
        XCTAssertEqual(searched.map(\.name), ["南港展覽"])
    }

    /// The network tab builds its lists once (``RailDiscoveryNetwork``) and
    /// filters that as the player switches All / Operating / Unacquired or
    /// types, rather than projecting every real line again on each tap
    /// (Chien's 0.6.0 (157) report: switching on the Rail Discovery sheet
    /// stutters). The filtered lists must equal the one-off calls, and the
    /// key must not change while the game only runs.
    func testNetworkBuiltOnceFiltersLikeTheOneOffCalls() throws {
        let loaded = RealRailways.load(overseas: [], pack: { _ in nil }) { name, ext in
            try BundledRealData.file(name, ext)
        }
        let railways = try XCTUnwrap(loaded.railways)
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_478_000, longitude: 1_215_170_000))
        var world = GameWorld.newGame(anchor: anchor)
        let center = PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)
        let s1 = try world.buildStation(named: "北門總站", at: center)
        let s2 = try world.buildStation(named: "南港展覽", at: PlanPoint(x: center.x + 64 * 200, y: center.y))
        let line = try world.createLine(named: "藍線快車", stops: [s1.id, s2.id])
        let train = try world.purchaseTrain(named: "EMU900")
        try world.assignTrain(train.id, to: line.id)

        let clock = ContinuousClock()
        var network: RailDiscoveryNetwork?
        let built = clock.measure {
            network = RailDiscoveryNetwork(world: world, railways: railways, language: .traditionalChinese)
        }
        let net = try XCTUnwrap(network)
        XCTAssertGreaterThan(net.routes.count, 1, "Taiwan's real lines on the map are listed")
        XCTAssertGreaterThan(net.stations.count, 2, "Taiwan's real stations on the map are listed")

        var filtered: [RailDiscoveryStation] = []
        let filtering = clock.measure {
            for ownership in RailDiscoveryOwnershipFilter.allCases {
                _ = net.routes(ownership: ownership)
                filtered = net.stations(ownership: ownership, query: "台北")
            }
        }
        print("RailDiscoveryNetwork: build \(built), three filters \(filtering), \(net.routes.count) routes, \(net.stations.count) stations")

        for ownership in RailDiscoveryOwnershipFilter.allCases {
            for query in ["", "台北", "臺北", "Taipei", "南港"] {
                XCTAssertEqual(
                    net.routes(ownership: ownership, query: query),
                    RailDiscovery.routes(in: world, railways: railways, language: .traditionalChinese, ownership: ownership, query: query)
                )
                XCTAssertEqual(
                    net.stations(ownership: ownership, query: query),
                    RailDiscovery.stations(in: world, railways: railways, language: .traditionalChinese, ownership: ownership, query: query)
                )
            }
        }
        XCTAssertFalse(filtered.isEmpty)
        XCTAssertTrue(net.routes(ownership: .owned).allSatisfy(\.isAcquired))
        XCTAssertTrue(net.routes(ownership: .unacquired).allSatisfy { !$0.isAcquired })

        let key = RailDiscoveryNetwork.Key(world: world, railways: railways, language: .traditionalChinese)
        var later = world
        try later.advance(ticks: 60)
        XCTAssertEqual(RailDiscoveryNetwork.Key(world: later, railways: railways, language: .traditionalChinese), key,
                       "The game clock alone does not rebuild the lists")
        XCTAssertNotEqual(RailDiscoveryNetwork.Key(world: world, railways: railways, language: .english), key)
        _ = try later.buildStation(named: "新站", at: PlanPoint(x: center.x, y: center.y + 64 * 200))
        XCTAssertNotEqual(RailDiscoveryNetwork.Key(world: later, railways: railways, language: .traditionalChinese), key,
                          "A new station rebuilds them")
    }

    func testCuratedSpotsWithKnownRegionMatchDetection() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_478_000, longitude: 1_215_170_000))
        let world = GameWorld.newGame(anchor: anchor)
        let region = RailDiscoveryRegion.detect(for: world)
        XCTAssertEqual(region, .taiwan)
        for category in [nil] + RailScenicCategory.allCases.map(Optional.some) {
            XCTAssertEqual(
                RailDiscovery.curatedSpots(for: world, region: region, category: category, query: "台"),
                RailDiscovery.curatedSpots(for: world, category: category, query: "台")
            )
        }
        XCTAssertTrue(RailDiscovery.curatedSpots(for: world, region: nil).isEmpty)
    }

    /// Decision 1256: Hong Kong's lines are 綫 in Chinese, as the lines
    /// for sale write them (港島綫, 機場快綫), in the tour's titles and
    /// guides too; the Japanese text keeps its own 線.
    func testHongKongSpotsWriteLinesAsHongKongDoes() {
        for spot in RailDiscovery.curatedSpots(for: .hongKong) {
            let chinese = spot.title(in: .traditionalChinese) + spot.guideNote(in: .traditionalChinese)
            for line in ["港島", "荃灣", "機場快", "東涌", "東鐵", "屯馬", "南港島", "觀塘", "將軍澳", "迪士尼"] {
                XCTAssertFalse(chinese.contains(line + "線"), "\(spot.id): \(line)線 in \(chinese)")
            }
            XCTAssertFalse(chinese.contains("空港"), "\(spot.id): the Airport Express is 機場快綫 in \(chinese)")
        }
        let central = RailDiscovery.curatedSpots(for: .hongKong).first { $0.id == "hk-victoria-central" }
        XCTAssertEqual(central?.guideNote(in: .traditionalChinese).contains("港島綫"), true)
    }
}
