import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL on Fukuoka's map: the Sanyo Shinkansen at the
/// Kyushu Shinkansen's Hakata platforms.
/// A class of its own, apart from ``SharedStationLayoutShinkansenTests``
/// (CIOPT-20: its one test took 525-538 s of the 868-892 s that class
/// took, more than a part can hold beside anything else on a slow runner);
/// the helpers stay in ``SharedStationLayoutTests``.
@MainActor
final class SharedStationLayoutSanyoTests: XCTestCase {
    private typealias Layout = SharedStationLayoutTests

    private static let offers = TestBuildPool<Int, RealLineOffer>()

    override class func tearDown() {
        MainActor.assumeIsolated {
            offers.end()
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private struct Chain {
        let order: [String]
        let session: GameSession
        var step = 0
        var laidBy: [TrackPlatform: String] = [:]
        var purchases: [(id: String, problem: String?, bought: Bool, message: String)] = []
    }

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
        let orders = [
            ["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, kamome, nishi, sanyo],
            [shinkansen, sanyo, kamome, nishi, "fksubway:N", "fksubway:H", "fksubway:K"],
        ]
        // Decision 1120: twice every line's, the Sanyo Shinkansen to
        // Shin-Iwakuni bought last.
        var chains: [Chain] = try {
            let blank = try FukuokaRailwaysTests.fukuoka(balance: Money(2 * RelayKamomeTests.everyLine.amount)).kept()
            _ = blank.realRailwayTraces
            return orders.map { Chain(order: $0, session: blank.copy().kept()) }
        }()
        var underWay = Set<Int>()

        func startNext(of index: Int) throws {
            let chain = chains[index]
            guard chain.step < chain.order.count else { return }
            let id = chain.order[chain.step]
            let real = try XCTUnwrap(chain.session.buyableRealLines.first { $0.id == id }, "\(chain.order): \(id) on sale")
            let laying = chain.session.realLineLaying
            underWay.insert(index)
            Self.offers.start(index, ahead: false) { _ in laying.offer(for: real) }
        }

        defer { Self.offers.end() }
        for index in chains.indices { try startNext(of: index) }
        while !underWay.isEmpty {
            Self.offers.wait(forAnyOf: underWay)
            for index in Array(underWay) where Self.offers.isMade(index) {
                underWay.remove(index)
                let offer = try Self.offers.take(index)
                let id = chains[index].order[chains[index].step]
                let bought = chains[index].session.acquireRealLine(offer)
                _ = chains[index].session.kept()
                chains[index].purchases.append((id, offer.problem, bought, chains[index].session.message?.text ?? ""))
                for platform in chains[index].session.world.network.platforms where chains[index].laidBy[platform] == nil {
                    chains[index].laidBy[platform] = id
                }
                chains[index].step += 1
                try startNext(of: index)
            }
        }

        while !chains.isEmpty {
            let chain = chains.removeFirst()
            let order = chain.order
            for purchase in chain.purchases {
                XCTAssertNil(purchase.problem, "\(order): \(purchase.id)")
                XCTAssertTrue(purchase.bought, "\(order): \(purchase.id): \(purchase.message)")
            }
            let world = chain.session.world
            let laidBy = chain.laidBy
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
}
