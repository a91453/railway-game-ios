import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1777 (REAL-DEPOT-PHASE2G-TAOYUAN-SANYING-HASHIMOTO): alignment,
/// tree-structure, non-overlap and switch-gating checks for the Phase 2g real
/// OSM depot laid in this wave (Sanxia Depot on the Sanying Line).
@MainActor
final class RealDepotPhase2gAlignmentTests: XCTestCase {
    func testSanxiaStandsOnItsRealTracksWithinFifteenMetres() throws {
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks("sanxia")

        let bought = try RealDepotOSMAlignmentTests.bought("sanxia")
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 4)
        XCTAssertEqual(Set(trace.berths.map(\.way)), [1320105952, 1320105951, 1320105950, 1320105949])

        // Every platform lies inside the real Sanxia Depot railway land
        // (OSM landuse=railway way 619043484: 24.9328..24.9397 N,
        // 121.3814..121.3881 E) and stands clear of every other siding.
        let units = Double(WorldCoordinate.unitsPerMetre)
        var centres: [WorldVector] = []
        for platform in platforms {
            let geometry = try XCTUnwrap(bought.world.network.geometry(of: platform.edge))
            let mid = geometry.location(at: (platform.start + platform.end) / 2).position
            centres.append(WorldVector(mid.plan))
            let geo = RealDepotOSMAlignmentTests.geo(mid.plan, in: bought.frame)
            XCTAssertTrue((24.9328...24.9397).contains(geo.latitude), "latitude \(geo.latitude) outside way 619043484")
            XCTAssertTrue((121.3814...121.3881).contains(geo.longitude), "longitude \(geo.longitude) outside way 619043484")
        }
        // No two depot sidings overlap: centres at least RailwayNetwork.trackSpacing (4 m) apart.
        let minSpacing = Double(RailwayNetwork.trackSpacing)
        for i in 0..<centres.count {
            for j in (i + 1)..<centres.count {
                let away = (centres[i] - centres[j]).length
                XCTAssertGreaterThanOrEqual(
                    away, minSpacing,
                    "Sanxia sidings \(i) and \(j) are \(away / units) m apart (< \(minSpacing / units) m)"
                )
            }
        }
    }

    func testSanxiaTraceIsATreeWithNonOverlappingSidings() throws {
        let site = RealLineDepotSite.sanxiaOnRealTracks
        let trace = try XCTUnwrap(site.traced)
        XCTAssertEqual(trace.root, 10596808385)
        XCTAssertEqual(trace.berths.count, 4)
        XCTAssertEqual(site.sidings, trace.berths.count)
        XCTAssertEqual(Set(trace.berths.map(\.way)).count, trace.berths.count)
        XCTAssertEqual(Set(trace.berths.compactMap(\.nodes.first)), [0])

        let length = RealBranchLine.platformLength(cars: 3, of: .b, real: false)
        let need = RealLineDepotLayout.Traced.need(length) / RealLineAcquisition.metre
        for (a, first) in trace.berths.enumerated() {
            var own = Set(first.nodes)
            for (b, second) in trace.berths.enumerated() where a != b {
                let shared = zip(first.nodes, second.nodes).prefix { $0 == $1 }.count
                XCTAssertGreaterThan(shared, 0, "ways \(first.way) and \(second.way) share root prefix")
                XCTAssertTrue(
                    Set(first.nodes.dropFirst(shared)).isDisjoint(with: second.nodes.dropFirst(shared)),
                    "ways \(first.way) and \(second.way) rejoin after parting"
                )
                own.subtract(second.nodes)
            }
            let alone = first.nodes.filter(own.contains).map { (trace.nodes[$0].latitude, trace.nodes[$0].longitude) }
            let metres = zip(alone, alone.dropFirst()).reduce(0) { $0 + TaitungLineSaleTests.metres($1.0, $1.1) }
            XCTAssertGreaterThanOrEqual(metres, need, "way \(first.way) own length \(metres) m < \(need) m")
        }
    }

    func testSanxiaStaysBehindSwitchByDefault() throws {
        XCTAssertTrue(RealLineDepotSite.onRealTracks.contains { $0.line == "sanying:LB" && $0.chinese == "三峽機廠" })
        XCTAssertFalse(RealLineDepotSite.boughtOnRealTracks.contains { $0.line == "sanying:LB" && $0.chinese == "三峽機廠" })
        let defaultSites = RealLineDepotSite.bought(with: "sanying:LB", onRealTracks: false)
        XCTAssertEqual(defaultSites.count, 1)
        XCTAssertNil(defaultSites[0].traced)
        let switchedSites = RealLineDepotSite.bought(with: "sanying:LB", onRealTracks: true)
        XCTAssertEqual(switchedSites.count, 1)
        XCTAssertNotNil(switchedSites[0].traced)
    }
}
