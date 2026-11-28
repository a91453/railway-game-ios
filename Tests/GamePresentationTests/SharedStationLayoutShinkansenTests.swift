import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL on Fukuoka's map: the Sanyo Shinkansen at the
/// Kyushu Shinkansen's Hakata platforms, and Kumamoto to Shin-Minamata
/// beside Hakata–Kumamoto.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``SharedStationLayoutTests``
/// (CIOPT-19: that class took 635 s of tests, more than a part can hold on
/// a slow runner); its helpers stay there.
@MainActor
final class SharedStationLayoutShinkansenTests: XCTestCase {
    private typealias Layout = SharedStationLayoutTests

    /// Decision 1029: the Sanyo Shinkansen, JR West's, bought after every
    /// other line of Japan's map, and SANYO-HAKATA-SHARED (decision 1032)
    /// right after the Kyushu Shinkansen, before the rest. It shares
    /// Hakata with the Kyushu Shinkansen, the Relay Kamome and the
    /// subway's Kuko and Nanakuma Lines: its trains run onto the Kyushu
    /// Shinkansen's track and stand at its platforms there, on the
    /// station's third floor (the real station's tracks 11 to 16, which
    /// both lines use), with no platform of its own and none over
    /// another's.
    func testTheSanyoShinkansenStandsAtTheKyushuShinkansensPlatforms() throws {
        let sanyo = SanyoShinkansenTests.id, kamome = RelayKamomeTests.id, nishi = NishiKyushuShinkansenTests.id, shinkansen = KyushuShinkansenTests.id
        for order in [["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, kamome, nishi, sanyo], [shinkansen, sanyo, kamome, nishi, "fksubway:N", "fksubway:H", "fksubway:K"]] {
            let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
            let laidBy = try Layout.buy(order, on: session)
            let world = session.world
            let laid = Layout.platforms(of: world, laidBy: laidBy)
            let stacked = Layout.stacked(laid, in: world)
            XCTAssertTrue(stacked.allSatisfy { $0.hasPrefix("新鳥栖: ") && $0.contains(kamome) && $0.contains(shinkansen) }, "\(order): only where the Relay Kamome crosses the Kyushu Shinkansen, \(stacked)")
            let hakata = try XCTUnwrap(world.stations.first { $0.name == "博多" }?.id)
            XCTAssertEqual(world.stations.filter { $0.name == "博多" }.count, 1, "\(order): one Hakata")
            for id in [sanyo, shinkansen, kamome, "fksubway:K", "fksubway:N"] {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                XCTAssertTrue(line.stops.contains(hakata), "\(order): \(id) stops at Hakata")
            }
            XCTAssertEqual(world.network.platforms(of: hakata).filter { laidBy[$0] == sanyo }, [], "\(order): no platform of its own")
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: sanyo)?.line)))
            let kyushu = Set(try XCTUnwrap(world.acquisition(of: shinkansen)?.track))
            let at = line.routePreferences.filter { line.stops[$0.to] == hakata }.flatMap { [$0.platform] + $0.alternates }
            XCTAssertEqual(at.count, 4, "\(order)")
            for platform in at {
                XCTAssertTrue(kyushu.contains(platform.edge), "\(order): the Kyushu Shinkansen's")
                let geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
                let middle = geometry.location(at: (platform.start + platform.end) / 2).position
                let over = (Double(middle.z) - Double(world.groundHeight(at: middle.plan) ?? 0)) / Layout.metre
                XCTAssertGreaterThan(over, 8, "\(order): on its viaduct")
            }
        }
    }

    /// Decision 1030: Kumamoto to Shin-Minamata, sold with Hakata–Kumamoto
    /// and laid after it (a game that has Hakata–Kumamoto is sold it
    /// alone, so this is the only order): its platforms at Kumamoto on the
    /// Kyushu Shinkansen's floor, beside its four, none over another; with
    /// every other line of the map bought before it too.
    func testKumamotoToShinMinamataStandsBesideHakataKumamoto() throws {
        let south = KyushuShinkansenSouthTests.id, shinkansen = KyushuShinkansenTests.id
        let all = ["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, RelayKamomeTests.id, NishiKyushuShinkansenTests.id, SanyoShinkansenTests.id, south]
        for order in [[shinkansen, south], all] {
            let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
            let laidBy = try Layout.buy(order, on: session)
            let world = session.world
            let laid = Layout.platforms(of: world, laidBy: laidBy)
            // Only Shin-Tosu, where the Relay Kamome crosses under the
            // Kyushu Shinkansen (`SharedStationLayoutKyushuTests.testTheRelayKamomeMeetsTheKamomeAcrossThePlatform`).
            let stacked = Layout.stacked(laid, in: world)
            XCTAssertTrue(
                stacked.allSatisfy { $0.hasPrefix("新鳥栖: ") && $0.contains(RelayKamomeTests.id) && $0.contains(shinkansen) },
                "\(order): \(stacked)"
            )
            XCTAssertEqual(world.stations.filter { $0.name == "熊本" }.count, 1, "\(order): one Kumamoto")
            let kumamoto = try XCTUnwrap(world.stations.first { $0.name == "熊本" }?.id)
            let pair = try XCTUnwrap(Layout.between(south, shinkansen, at: kumamoto, in: laid), "\(order)")
            XCTAssertLessThanOrEqual(pair.height, 1, "\(order): one floor")
            XCTAssertGreaterThanOrEqual(pair.distance, 4, "\(order): side by side")
            XCTAssertLessThanOrEqual(pair.distance, 20, "\(order): side by side, one station")
            XCTAssertEqual(world.network.platforms(of: kumamoto).count { laidBy[$0] == shinkansen }, 4, "\(order): Hakata–Kumamoto's four")
        }
    }
}
