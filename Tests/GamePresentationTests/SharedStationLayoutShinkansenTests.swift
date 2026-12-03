import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL on Fukuoka's map: Kumamoto to Shin-Minamata
/// beside Hakata–Kumamoto.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``SharedStationLayoutTests``
/// (CIOPT-19: that class took 635 s of tests, more than a part can hold on
/// a slow runner); its helpers stay there. The Sanyo Shinkansen's test is
/// ``SharedStationLayoutSanyoTests`` since CIOPT-20.
@MainActor
final class SharedStationLayoutShinkansenTests: XCTestCase {
    private typealias Layout = SharedStationLayoutTests

    /// Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): the unified 12-station
    /// Kyushu Shinkansen (`KS`, Hakata to Kagoshima-Chuo) bought alone and
    /// alongside every other line of Fukuoka's map: one Kumamoto with only
    /// its real four Shinkansen platforms (2面4線, no temporary yard or extra
    /// split-line platforms), and only Shin-Tosu stacked (Relay Kamome under
    /// the Shinkansen viaduct).
    func testKumamotoToShinMinamataStandsBesideHakataKumamoto() throws {
        let shinkansen = KyushuShinkansenTests.id
        let all = ["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, RelayKamomeTests.id, NishiKyushuShinkansenTests.id, SanyoShinkansenTests.id]
        // Decision 1120: twice every line's, the Sanyo Shinkansen to
        // Shin-Iwakuni bought last.
        let session = try FukuokaRailwaysTests.fukuoka(balance: Money(2 * RelayKamomeTests.everyLine.amount))
        let laidBy = try Layout.buy(all, on: session)
        let world = session.world
        let laid = Layout.platforms(of: world, laidBy: laidBy)
        // Only Shin-Tosu, where the Relay Kamome crosses under the
        // Kyushu Shinkansen (`SharedStationLayoutKyushuTests.testTheRelayKamomeMeetsTheKamomeAcrossThePlatform`).
        let stacked = Layout.stacked(laid, in: world)
        XCTAssertTrue(
            stacked.allSatisfy { $0.hasPrefix("新鳥栖: ") && $0.contains(RelayKamomeTests.id) && $0.contains(shinkansen) },
            "\(all): \(stacked)"
        )
        XCTAssertEqual(world.stations.filter { $0.name == "熊本" }.count, 1, "one Kumamoto")
        let kumamoto = try XCTUnwrap(world.stations.first { $0.name == "熊本" }?.id)
        XCTAssertEqual(world.network.platforms(of: kumamoto).count { laidBy[$0] == shinkansen }, 4, "Kumamoto's real 2面4線")
        XCTAssertEqual(world.stations.filter { $0.name == "鹿兒島中央" }.count, 1, "one Kagoshima-Chuo")
        let kagoshima = try XCTUnwrap(world.stations.first { $0.name == "鹿兒島中央" }?.id)
        XCTAssertEqual(world.network.platforms(of: kagoshima).count { laidBy[$0] == shinkansen }, 4, "Kagoshima-Chuo's real 2面4線")
    }
}
