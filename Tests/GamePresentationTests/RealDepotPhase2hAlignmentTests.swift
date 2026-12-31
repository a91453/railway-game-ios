import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1784 (REAL-DEPOT-PHASE2H-KANSAI-NAGASAKI): alignment,
/// tree-structure, non-overlap and switch-gating checks for the Phase 2h real
/// OSM depots laid in this wave (Hineno Depot on the JR Hanwa Line and
/// Saidaiji Depot on the Kintetsu Nara Line).
@MainActor
final class RealDepotPhase2hAlignmentTests: XCTestCase {
    func testHinenoStandsOnItsRealTracksWithinFifteenMetres() throws {
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks("hineno")

        let bought = try RealDepotOSMAlignmentTests.bought("hineno")
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 19)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [157351437, 157351441, 157351417, 157351431, 157351414, 157351424,
             157351423, 157351421, 157351420, 157351413, 157351429, 157351426,
             157351419, 157351430, 157351440, 157351415, 157351427, 157351412,
             157351418]
        )

        // Every platform lies inside the real Hineno Depot railway land
        // (OSM landuse=railway way 360576809: 34.3802..34.3887 N,
        // 135.3212..135.3304 E) and stands clear of every other siding.
        let units = Double(WorldCoordinate.unitsPerMetre)
        var centres: [WorldVector] = []
        for platform in platforms {
            let geometry = try XCTUnwrap(bought.world.network.geometry(of: platform.edge))
            let mid = geometry.location(at: (platform.start + platform.end) / 2).position
            centres.append(WorldVector(mid.plan))
            let geo = RealDepotOSMAlignmentTests.geo(mid.plan, in: bought.frame)
            XCTAssertTrue((34.3802...34.3887).contains(geo.latitude), "latitude \(geo.latitude) outside way 360576809")
            XCTAssertTrue((135.3212...135.3304).contains(geo.longitude), "longitude \(geo.longitude) outside way 360576809")
        }
        let minSpacing = Double(RailwayNetwork.trackSpacing)
        for i in 0..<centres.count {
            for j in (i + 1)..<centres.count {
                let away = (centres[i] - centres[j]).length
                XCTAssertGreaterThanOrEqual(
                    away, minSpacing,
                    "Hineno sidings \(i) and \(j) are \(away / units) m apart (< \(minSpacing / units) m)"
                )
            }
        }
    }

    /// Decision 2386: Hineno's two loops for the airport line and the depot's
    /// crossovers share the throat: the station keeps its four platforms and
    /// the depot its nineteen (decision 2416).
    func testHinenoKeepsTheAirportLinesLoopsBesideItsDepot() throws {
        let bought = try RealDepotOSMAlignmentTests.bought("hineno"), world = bought.world
        let station = try XCTUnwrap(world.stations.first { $0.name == "日根野" })
        XCTAssertEqual(world.network.platforms(of: station.id).count, 4)
        XCTAssertEqual(world.network.platforms(of: bought.depot).count, 19)
        XCTAssertTrue(world.deadlockedTrains().isEmpty)
    }

    /// Decision 2386: where a depot's crossovers may stand in a station's
    /// throat; `RealLineAcquisitionEngineTest.depotCrossoversInAStationsThroat`
    /// (Android) has the same rows.
    func testACrossoverStandsInAThroatOnlyAcrossFromItsLoops() {
        let metre = RealLineAcquisition.metre
        func marks(side: Double = -1, span: ClosedRange<Double>, platforms: ClosedRange<Double> = 690...846, loops: [(Double, Double, Double, Bool)]) -> [Double]? {
            func along(_ range: ClosedRange<Double>) -> ClosedRange<Double> { range.lowerBound * metre...range.upperBound * metre }
            let station = RealLineDepotLayout.Throat(span: along(span), platforms: along(platforms), loops: loops.map { ($0.0 * metre, $0.1 * metre, $0.2 * metre, $0.3) })
            return RealLineDepotLayout.marks(at: 1_000 * metre, side: side, clearOf: [station])?.map { $0 / metre }
        }
        let plain: [Double] = [870, 970, 1_000, 1_140, 1_170, 1_270]
        // Clear of it, whatever loops it has.
        XCTAssertEqual(marks(span: 674...862, loops: []), plain)
        // In a throat with no loops, or with one on the lead's own side.
        XCTAssertNil(marks(span: 674...968, loops: []))
        XCTAssertNil(marks(span: 674...968, loops: [(674, 918, 11, false), (674, 968, -11, true)]))
        XCTAssertNil(marks(side: 1, span: 674...968, loops: [(674, 918, 11, false)]))
        // Hineno's: across from both loops, its second end on the outer's.
        XCTAssertEqual(marks(span: 674...968, loops: [(674, 918, 11, false), (674, 968, 18, false)]), [870, 968, 1_000, 1_140, 1_170, 1_270])
        XCTAssertEqual(marks(side: 1, span: 674...968, loops: [(674, 968, -11, true)]), [870, 968, 1_000, 1_140, 1_170, 1_270])
        // Past the turnout as well, away from it.
        XCTAssertEqual(marks(span: 1_172...1_600, platforms: 1_300...1_456, loops: [(1_172, 1_600, 11, false)]), [870, 970, 1_000, 1_140, 1_172, 1_270])
        // Never nearer the turnout, nor over the platforms.
        XCTAssertNil(marks(span: 674...972, loops: [(674, 972, 11, false)]))
        XCTAssertNil(marks(span: 674...968, platforms: 690...856, loops: [(674, 968, 11, false)]))
    }

    func testSaidaijiStandsOnItsRealTracksWithinFifteenMetres() throws {
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks("saidaiji")

        let bought = try RealDepotOSMAlignmentTests.bought("saidaiji")
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 9)
        XCTAssertEqual(bought.site.stablesFor, "大阪難波")
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [296426159, 296426165, 296426162, 296426152, 618019975,
             618019970, 618019974, 296426146, 296426167]
        )

        // Every platform lies inside the real Saidaiji Depot railway land
        // (OSM landuse=railway way 161661566: 34.6840..34.6968 N,
        // 135.7791..135.7869 E) and stands clear of every other siding.
        let units = Double(WorldCoordinate.unitsPerMetre)
        var centres: [WorldVector] = []
        for platform in platforms {
            let geometry = try XCTUnwrap(bought.world.network.geometry(of: platform.edge))
            let mid = geometry.location(at: (platform.start + platform.end) / 2).position
            centres.append(WorldVector(mid.plan))
            let geo = RealDepotOSMAlignmentTests.geo(mid.plan, in: bought.frame)
            XCTAssertTrue((34.6840...34.6968).contains(geo.latitude), "latitude \(geo.latitude) outside way 161661566")
            XCTAssertTrue((135.7791...135.7869).contains(geo.longitude), "longitude \(geo.longitude) outside way 161661566")
        }
        let minSpacing = Double(RailwayNetwork.trackSpacing)
        for i in 0..<centres.count {
            for j in (i + 1)..<centres.count {
                let away = (centres[i] - centres[j]).length
                XCTAssertGreaterThanOrEqual(
                    away, minSpacing,
                    "Saidaiji sidings \(i) and \(j) are \(away / units) m apart (< \(minSpacing / units) m)"
                )
            }
        }
    }

    func testHinenoAndSaidaijiTracesAreTreesWithNonOverlappingSidings() throws {
        let cases: [(site: RealLineDepotSite, root: Int64, berths: Int, cars: Int)] = [
            (RealLineDepotSite.hinenoOnRealTracks, 1695506193, 19, 8),
            (RealLineDepotSite.saidaijiOnRealTracks, 4452228786, 9, 8),
        ]
        for entry in cases {
            let trace = try XCTUnwrap(entry.site.traced, entry.site.english)
            XCTAssertEqual(trace.root, entry.root, entry.site.english)
            XCTAssertEqual(trace.berths.count, entry.berths, entry.site.english)
            XCTAssertEqual(entry.site.sidings, trace.berths.count, entry.site.english)
            XCTAssertEqual(Set(trace.berths.map(\.way)).count, trace.berths.count, entry.site.english)
            XCTAssertEqual(Set(trace.berths.compactMap(\.nodes.first)), [0], entry.site.english)

            let length = RealBranchLine.platformLength(cars: entry.cars, of: .b, real: false)
            let need = RealLineDepotLayout.Traced.need(length) / RealLineAcquisition.metre
            for (a, first) in trace.berths.enumerated() {
                var own = Set(first.nodes)
                for (b, second) in trace.berths.enumerated() where a != b {
                    let shared = zip(first.nodes, second.nodes).prefix { $0 == $1 }.count
                    XCTAssertGreaterThan(shared, 0, "\(entry.site.english) ways \(first.way) and \(second.way)")
                    XCTAssertTrue(
                        Set(first.nodes.dropFirst(shared)).isDisjoint(with: second.nodes.dropFirst(shared)),
                        "\(entry.site.english) ways \(first.way) and \(second.way) rejoin after parting"
                    )
                    own.subtract(second.nodes)
                }
                let alone = first.nodes.filter(own.contains).map { (trace.nodes[$0].latitude, trace.nodes[$0].longitude) }
                let metres = zip(alone, alone.dropFirst()).reduce(0) { $0 + TaitungLineSaleTests.metres($1.0, $1.1) }
                XCTAssertGreaterThanOrEqual(metres, need, "\(entry.site.english) way \(first.way) own length \(metres) m < \(need) m")
            }
        }
    }

    /// Saidaiji's real tracks wait behind the switch; Hineno's are what a
    /// purchase lays (decision 2416).
    func testSaidaijiStaysBehindSwitchAndHinenoIsBoughtOnRealTracks() throws {
        for (line, chinese, bought) in [("jrwest:R", "日根野支所", true), ("kintetsu:A", "西大寺檢車區", false)] {
            XCTAssertTrue(RealLineDepotSite.onRealTracks.contains { $0.line == line && $0.chinese == chinese }, line)
            XCTAssertEqual(RealLineDepotSite.boughtOnRealTracks.contains { $0.line == line && $0.chinese == chinese }, bought, line)
            for blockSections in [true, false] {
                let defaultSites = RealLineDepotSite.bought(with: line, onRealTracks: false, blockSections: blockSections)
                XCTAssertEqual(defaultSites.map { $0.traced != nil }, [bought], line)
            }
            let switchedSites = RealLineDepotSite.bought(with: line, onRealTracks: true)
            XCTAssertEqual(switchedSites.map { $0.traced != nil }, [true], line)
        }
        XCTAssertEqual(RealLineDepotSite.saidaijiOnRealTracks.stablesFor, "大阪難波")
    }
}
