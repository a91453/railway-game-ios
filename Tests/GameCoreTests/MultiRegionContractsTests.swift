import Foundation
import XCTest
@testable import GameCore

/// Decision 1245: ``RegionID``, ``BorderPortalSpec`` and
/// ``BorderPortalCatalog``, ``RegionStatisticalSnapshot`` and
/// ``PortalHandover``: their names stay as saved, the catalog joins the
/// regions both ways, and each reads back what it wrote and refuses what is
/// out of shape.
final class MultiRegionContractsTests: XCTestCase {
    private func roundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(value)
        XCTAssertEqual(try JSONDecoder().decode(T.self, from: data), value, file: file, line: line)
        XCTAssertEqual(try encoder.encode(JSONDecoder().decode(T.self, from: data)), data, "the same bytes again", file: file, line: line)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: RegionID

    func testRegionNamesStayAsSaved() {
        XCTAssertEqual(RegionID.allCases.map(\.rawValue), [
            "taiwan", "hongKong", "rovaniemi", "fukuoka", "jp-kansai", "jp-nagoya", "jp-tokyo", "jp-sanyo", "jp-hokuriku",
        ])
        XCTAssertEqual(RegionID(rawValue: "fukuoka"), .fukuoka, "Kyushu with Yamaguchi keeps its name")
        XCTAssertEqual(RegionID(rawValue: "jp-kansai"), .jpKansai)
        XCTAssertNil(RegionID(rawValue: "kansai"))
        XCTAssertNil(RegionID(rawValue: "yamaguchi"), "Yamaguchi is Kyushu's map, not a region")
    }

    func testOnlyTheFourMapsTheGameHasAreOpen() {
        XCTAssertEqual(RegionID.allCases.filter(\.isOpenForGameplay), [.taiwan, .hongKong, .rovaniemi, .fukuoka])
        XCTAssertEqual(RegionID.allCases.filter(\.isJapanRegion), [.fukuoka, .jpKansai, .jpNagoya, .jpTokyo, .jpSanyo, .jpHokuriku])
    }

    func testARegionIsCodedByItsName() throws {
        XCTAssertEqual(try JSONEncoder().encode([RegionID.jpKansai, .fukuoka]), Data(#"["jp-kansai","fukuoka"]"#.utf8))
        XCTAssertThrowsError(try decode(RegionID.self, #""jp-osaka""#))
    }

    // MARK: Portals

    func testTheCatalogHasTheFivePortalsOfJapan() {
        XCTAssertEqual(BorderPortalCatalog.japan.map(\.id), [
            "portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east", "portal-hokuriku-south",
        ])
        XCTAssertEqual(BorderPortalCatalog.all, BorderPortalCatalog.japan)
        XCTAssertTrue(BorderPortalSpec.isUnique(BorderPortalCatalog.all.map(\.id)))
        XCTAssertEqual(BorderPortalCatalog.portal(id: "portal-kanmon")?.connects(.jpSanyo, .fukuoka), true)
        XCTAssertNil(BorderPortalCatalog.portal(id: "portal-seikan"))
        for portal in BorderPortalCatalog.all {
            XCTAssertNotEqual(portal.fromRegion, portal.toRegion, portal.id)
            XCTAssertTrue(portal.fromRegion.isJapanRegion && portal.toRegion.isJapanRegion, portal.id)
            // Every portal is in Japan's main islands' box.
            XCTAssertTrue((300_000_000...460_000_000).contains(portal.position.latitude), portal.id)
            XCTAssertTrue((1_290_000_000...1_460_000_000).contains(portal.position.longitude), portal.id)
        }
    }

    func testThePortalsJoinTheRegionsBothWays() {
        let regions = RegionID.allCases
        for a in regions {
            for b in BorderPortalCatalog.neighbours(of: a) {
                XCTAssertNotEqual(a, b, "no region is its own neighbour")
                XCTAssertTrue(BorderPortalCatalog.neighbours(of: b).contains(a), "\(a) → \(b) both ways")
                XCTAssertEqual(BorderPortalCatalog.portals(between: a, and: b), BorderPortalCatalog.portals(between: b, and: a))
            }
        }
        XCTAssertEqual(BorderPortalCatalog.neighbours(of: .fukuoka), [.jpSanyo])
        XCTAssertEqual(BorderPortalCatalog.neighbours(of: .jpSanyo), [.fukuoka, .jpKansai])
        XCTAssertEqual(BorderPortalCatalog.neighbours(of: .jpKansai), [.jpNagoya, .jpSanyo, .jpHokuriku])
        XCTAssertEqual(BorderPortalCatalog.neighbours(of: .jpNagoya), [.jpKansai, .jpTokyo])
        XCTAssertEqual(BorderPortalCatalog.neighbours(of: .jpTokyo), [.jpNagoya])
        XCTAssertEqual(BorderPortalCatalog.neighbours(of: .jpHokuriku), [.jpKansai])
        for region in [RegionID.taiwan, .hongKong, .rovaniemi] {
            XCTAssertEqual(BorderPortalCatalog.neighbours(of: region), [], "\(region) is reached by air only")
        }
        XCTAssertEqual(BorderPortalCatalog.portals(touching: .jpKansai).map(\.id), [
            "portal-sanyo-kansai", "portal-tokaido-central", "portal-hokuriku-south",
        ])
    }

    func testAPortalsHeadingTurnsRoundTheOtherWay() throws {
        let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: "portal-tokaido-east"))
        XCTAssertEqual(portal.heading(leaving: .jpNagoya), 98)
        XCTAssertEqual(portal.heading(leaving: .jpTokyo), 278)
        XCTAssertNil(portal.heading(leaving: .jpKansai))
        XCTAssertEqual(portal.region(across: .jpTokyo), .jpNagoya)
        XCTAssertNil(portal.region(across: .taiwan))
        let north = try XCTUnwrap(BorderPortalCatalog.portal(id: "portal-hokuriku-south"))
        XCTAssertEqual(north.heading(leaving: .jpHokuriku), 197)
    }

    func testAPortalReadsBackWhatItWrote() throws {
        for portal in BorderPortalCatalog.all { try roundTrip(portal) }
        let json = #"{"id":"portal-test","fromRegion":"jp-kansai","toRegion":"jp-nagoya","latitude":353610561,"longitude":1364133866,"headingDegrees":95,"systemIDs":["tokaidoshinkansen"],"handoverSpeedLimitKmh":285}"#
        let portal = try decode(BorderPortalSpec.self, json)
        XCTAssertNil(portal.tunnelSectionID, "a portal in the open leaves its tunnel out")
        XCTAssertEqual(portal.position, GeoAnchor(latitude: 353_610_561, longitude: 1_364_133_866))
    }

    func testAPortalOutOfShapeIsRefused() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 350_000_000, longitude: 1_360_000_000))
        func make(id: String = "p", from: RegionID = .jpKansai, to: RegionID = .jpNagoya, heading: Int = 90,
                  systems: [String] = ["tokaidoshinkansen"], tunnel: String? = nil, kmh: Int64 = 285) -> BorderPortalSpec? {
            BorderPortalSpec(id: id, fromRegion: from, toRegion: to, position: anchor, headingDegrees: heading,
                             systemIDs: systems, tunnelSectionID: tunnel, handoverSpeedLimitKmh: kmh)
        }
        XCTAssertNotNil(make())
        XCTAssertNil(make(id: ""))
        XCTAssertNil(make(to: .jpKansai), "a region is not its own neighbour")
        XCTAssertNil(make(heading: 360))
        XCTAssertNil(make(heading: -1))
        XCTAssertNil(make(systems: []))
        XCTAssertNil(make(systems: ["a", "a"]))
        XCTAssertNil(make(systems: [""]))
        XCTAssertNil(make(tunnel: ""))
        XCTAssertNil(make(kmh: 0))
        XCTAssertNil(make(kmh: LimitedRunningCurve.maximumSpeed + 1))
        let base = #""id":"p","fromRegion":"jp-kansai","headingDegrees":95,"systemIDs":["s"],"handoverSpeedLimitKmh":285"#
        XCTAssertThrowsError(try decode(BorderPortalSpec.self, "{\(base),\"toRegion\":\"jp-kansai\",\"latitude\":0,\"longitude\":0}"))
        XCTAssertThrowsError(try decode(BorderPortalSpec.self, "{\(base),\"toRegion\":\"jp-tokyo\",\"latitude\":900000001,\"longitude\":0}"))
        XCTAssertThrowsError(try decode(BorderPortalSpec.self, "{\(base),\"toRegion\":\"jp-moon\",\"latitude\":0,\"longitude\":0}"))
        XCTAssertNoThrow(try decode(BorderPortalSpec.self, "{\(base),\"toRegion\":\"jp-tokyo\",\"latitude\":0,\"longitude\":0}"))
    }

    // MARK: Snapshots

    private func fullSnapshot() throws -> RegionStatisticalSnapshot {
        let delays = try XCTUnwrap(RegionStatisticalSnapshot.DelaySpread(
            withinOneMinute: 180, withinFiveMinutes: 12, withinFifteenMinutes: 3, overFifteenMinutes: 1
        ))
        let morning = try XCTUnwrap(RegionStatisticalSnapshot.PeriodMetrics(
            period: .morningPeak, headwaySeconds: 180, seatsPerHour: 24_000, onTimePerMille: 918, averageDelaySeconds: 42, delays: delays
        ))
        let night = try XCTUnwrap(RegionStatisticalSnapshot.PeriodMetrics(
            period: .lateNight, headwaySeconds: 900, seatsPerHour: 3_000, onTimePerMille: 1000, averageDelaySeconds: 0, delays: .empty
        ))
        let line = try XCTUnwrap(RegionStatisticalSnapshot.LineMetrics(lineID: "jr-kyoto-line", periods: [morning, night]))
        let headway = try XCTUnwrap(RegionStatisticalSnapshot.PortalHeadway(
            period: .offPeak, outboundHeadwaySeconds: 600, inboundHeadwaySeconds: 720
        ))
        let flow = try XCTUnwrap(RegionStatisticalSnapshot.PortalFlow(
            portalID: "portal-tokaido-central", outboundPassengers: 120_000, inboundPassengers: 118_500, headways: [headway]
        ))
        return try XCTUnwrap(RegionStatisticalSnapshot(
            regionID: .jpKansai, capturedAtSeconds: 86_400 * 3, dailyRevenue: 52_000_000, dailyOperatingCost: 31_000_000,
            cityGrowthRate: -4, lineMetrics: [line], portalFlows: [flow]
        ))
    }

    func testAnEmptyLedgerHasNothingInIt() throws {
        let empty = RegionStatisticalSnapshot(emptyLedgerFor: .jpKansai)
        XCTAssertEqual(empty.regionID, .jpKansai)
        XCTAssertEqual(empty.capturedAtSeconds, 0)
        XCTAssertEqual(empty.dailyRevenue, .zero)
        XCTAssertEqual(empty.dailyOperatingCost, .zero)
        XCTAssertEqual(empty.cityGrowthRate, 0)
        XCTAssertEqual(empty.lineMetrics, [])
        XCTAssertEqual(empty.portalFlows, [])
        try roundTrip(empty)
        XCTAssertEqual(try decode(RegionStatisticalSnapshot.self, #"{"regionID":"jp-kansai","capturedAtSeconds":0}"#), empty,
                       "everything but the region and its time may be left out")
    }

    func testASnapshotReadsBackWhatItWrote() throws {
        try roundTrip(try fullSnapshot())
        let sparse = try decode(RegionStatisticalSnapshot.self, """
            {"regionID":"fukuoka","capturedAtSeconds":60,"lineMetrics":[{"lineID":"kuko","periods":[{"period":"offPeak","headwaySeconds":300,"seatsPerHour":9000,"onTimePerMille":990}]}],"portalFlows":[{"portalID":"portal-kanmon"}]}
            """)
        XCTAssertEqual(sparse.lineMetrics.first?.periods.first?.delays, .empty)
        XCTAssertEqual(sparse.lineMetrics.first?.periods.first?.averageDelaySeconds, 0)
        XCTAssertEqual(sparse.portalFlows.first?.headways, [])
        XCTAssertEqual(sparse.portalFlows.first?.inboundPassengers, 0)
    }

    func testASnapshotOutOfShapeIsRefused() throws {
        let snapshot = try fullSnapshot()
        let line = try XCTUnwrap(snapshot.lineMetrics.first)
        XCTAssertNil(RegionStatisticalSnapshot(
            regionID: .jpKansai, capturedAtSeconds: -1, dailyRevenue: 0, dailyOperatingCost: 0, cityGrowthRate: 0, lineMetrics: [], portalFlows: []
        ))
        XCTAssertNil(RegionStatisticalSnapshot(
            regionID: .jpKansai, capturedAtSeconds: 0, dailyRevenue: -1, dailyOperatingCost: 0, cityGrowthRate: 0, lineMetrics: [], portalFlows: []
        ))
        XCTAssertNil(RegionStatisticalSnapshot(
            regionID: .jpKansai, capturedAtSeconds: 0, dailyRevenue: 0, dailyOperatingCost: 0, cityGrowthRate: 0, lineMetrics: [line, line], portalFlows: []
        ), "a line once")
        XCTAssertNil(RegionStatisticalSnapshot.LineMetrics(lineID: "x", periods: line.periods.reversed()), "parts of the day in order")
        XCTAssertNil(RegionStatisticalSnapshot.LineMetrics(lineID: "", periods: []))
        XCTAssertNil(RegionStatisticalSnapshot.PeriodMetrics(
            period: .offPeak, headwaySeconds: 60, seatsPerHour: 1, onTimePerMille: 1001, averageDelaySeconds: 0, delays: .empty
        ))
        XCTAssertNil(RegionStatisticalSnapshot.DelaySpread(withinOneMinute: -1, withinFiveMinutes: 0, withinFifteenMinutes: 0, overFifteenMinutes: 0))
        XCTAssertNil(RegionStatisticalSnapshot.PortalFlow(portalID: "p", outboundPassengers: -1, inboundPassengers: 0, headways: []))
        XCTAssertNil(RegionStatisticalSnapshot.PortalHeadway(period: .offPeak, outboundHeadwaySeconds: 0, inboundHeadwaySeconds: -1))
        XCTAssertThrowsError(try decode(RegionStatisticalSnapshot.self, #"{"regionID":"jp-kansai"}"#), "its time is needed")
        XCTAssertThrowsError(try decode(RegionStatisticalSnapshot.self, #"{"regionID":"jp-kansai","capturedAtSeconds":0,"portalFlows":[{"portalID":"a"},{"portalID":"a"}]}"#))
        XCTAssertThrowsError(try decode(RegionStatisticalSnapshot.self, """
            {"regionID":"jp-kansai","capturedAtSeconds":0,"lineMetrics":[{"lineID":"a","periods":[{"period":"offPeak","headwaySeconds":60,"seatsPerHour":1,"onTimePerMille":-1}]}]}
            """))
    }

    // MARK: Handovers

    private func handover(
        aboard: PortalHandover.AboardPassengers = .empty, throttle: Int? = nil, brake: Int? = nil, speed: Int64? = nil, token: String? = nil
    ) -> PortalHandover? {
        PortalHandover(
            portalID: "portal-sanyo-kansai", fromRegion: .jpSanyo, toRegion: .jpKansai, direction: .up, trainNumber: "Nozomi 2",
            serviceTier: "nozomi", rollingStockID: "n700s", carCount: 16, crossingTimeSeconds: 25_200, delaySeconds: -15,
            aboardPassengers: aboard, cameraFollowToken: token, manualDriveThrottle: throttle, brakeStep: brake, speedKmh: speed
        )
    }

    func testAHandoverReadsBackWhatItWrote() throws {
        let hubs = try [
            XCTUnwrap(PortalHandover.HubCount(hubID: "shin-osaka", passengers: 700)),
            XCTUnwrap(PortalHandover.HubCount(hubID: "kyoto", passengers: 300)),
        ]
        let aboard = try XCTUnwrap(PortalHandover.AboardPassengers(total: 1_200, byHub: hubs))
        let driven = try XCTUnwrap(handover(aboard: aboard, throttle: 0, brake: 3, speed: 240, token: "follow-1"))
        try roundTrip(driven)
        XCTAssertTrue(driven.isFollowed)
        let plain = try XCTUnwrap(handover())
        try roundTrip(plain)
        XCTAssertFalse(plain.isFollowed)
        let catalog = try XCTUnwrap(BorderPortalCatalog.portal(id: "portal-sanyo-kansai"))
        XCTAssertTrue(plain.crosses(catalog))
        XCTAssertFalse(plain.crosses(try XCTUnwrap(BorderPortalCatalog.portal(id: "portal-kanmon"))))
    }

    func testAHandoverMayLeaveOutItsDelayPassengersAndCab() throws {
        let read = try decode(PortalHandover.self, """
            {"portalID":"portal-kanmon","fromRegion":"fukuoka","toRegion":"jp-sanyo","direction":"down","trainNumber":"Mizuho 600","serviceTier":"mizuho","rollingStockID":"n700-8000","carCount":8,"crossingTimeSeconds":0}
            """)
        XCTAssertEqual(read.delaySeconds, 0)
        XCTAssertEqual(read.aboardPassengers, .empty)
        XCTAssertNil(read.cameraFollowToken)
        XCTAssertNil(read.manualDriveThrottle)
        XCTAssertNil(read.brakeStep)
        XCTAssertNil(read.speedKmh)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let written = try XCTUnwrap(String(data: encoder.encode(read), encoding: .utf8))
        XCTAssertFalse(written.contains("cameraFollowToken"), "what is not there is not written")
    }

    func testAHandoverOutOfShapeIsRefused() throws {
        XCTAssertNil(handover(throttle: 2, brake: 1), "power and brake together")
        XCTAssertNil(handover(throttle: -1))
        XCTAssertNil(handover(brake: -1))
        XCTAssertNil(handover(speed: -1))
        XCTAssertNil(handover(speed: LimitedRunningCurve.maximumSpeed + 1))
        XCTAssertNil(handover(token: ""))
        let hub = try XCTUnwrap(PortalHandover.HubCount(hubID: "kyoto", passengers: 10))
        XCTAssertNil(PortalHandover.AboardPassengers(total: 9, byHub: [hub]), "the hubs hold at most the total")
        XCTAssertNil(PortalHandover.AboardPassengers(total: 20, byHub: [hub, hub]), "each hub once")
        XCTAssertNil(PortalHandover.AboardPassengers(total: -1, byHub: []))
        XCTAssertNil(PortalHandover.HubCount(hubID: "", passengers: 0))
        XCTAssertNil(PortalHandover(
            portalID: "p", fromRegion: .jpKansai, toRegion: .jpKansai, direction: .up, trainNumber: "1", serviceTier: "s",
            rollingStockID: "r", carCount: 1, crossingTimeSeconds: 0, delaySeconds: 0, aboardPassengers: .empty
        ))
        XCTAssertNil(PortalHandover(
            portalID: "p", fromRegion: .jpKansai, toRegion: .jpSanyo, direction: .up, trainNumber: "1", serviceTier: "s",
            rollingStockID: "r", carCount: 0, crossingTimeSeconds: 0, delaySeconds: 0, aboardPassengers: .empty
        ))
        XCTAssertThrowsError(try decode(PortalHandover.self, """
            {"portalID":"p","fromRegion":"fukuoka","toRegion":"jp-sanyo","direction":"sideways","trainNumber":"1","serviceTier":"s","rollingStockID":"r","carCount":1,"crossingTimeSeconds":0}
            """))
        XCTAssertThrowsError(try decode(PortalHandover.self, """
            {"portalID":"p","fromRegion":"fukuoka","toRegion":"jp-sanyo","direction":"up","trainNumber":"1","serviceTier":"s","rollingStockID":"r","carCount":1,"crossingTimeSeconds":-5}
            """))
    }
}
