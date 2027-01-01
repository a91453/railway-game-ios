import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL on Fukuoka's map: the Kyushu Shinkansen's Hakata
/// over the subway, and the Relay Kamome's Shin-Tosu and Takeo-Onsen.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``SharedStationLayoutTests``
/// (CIOPT-19: that class took 635 s of tests, more than a part can hold on
/// a slow runner); its helpers stay there.
@MainActor
final class SharedStationLayoutKyushuTests: XCTestCase {
    private typealias Layout = SharedStationLayoutTests

    // MARK: - Shared purchase prefix and parallel chains (decision 2522)

    private struct Purchase {
        let id: String
        let problem: String?
        let bought: Bool
        let message: String
    }

    private struct Made {
        let session: GameSession
        let laidBy: [TrackPlatform: String]
        let purchases: [Purchase]
    }

    private static let shinkansen = KyushuShinkansenTests.id
    private static let kamome = RelayKamomeTests.id
    private static let nishi = NishiKyushuShinkansenTests.id
    private static let hakataOrders = [
        ["fksubway:K", "fksubway:H", "fksubway:N", shinkansen],
        [shinkansen, "fksubway:N", "fksubway:H", "fksubway:K"],
    ]
    private static let kamomeOrders = [
        ["fksubway:K", "fksubway:H", "fksubway:N", shinkansen, kamome, nishi],
        [kamome, nishi, shinkansen, "fksubway:N", "fksubway:H", "fksubway:K"],
    ]

    @MainActor
    private final class Games {
        private let blank: GameSession
        private var left: [[String]] = hakataOrders + kamomeOrders
        private var made: [[String]: Result<Made, any Error>] = [:]
        private var underWay: Set<[String]> = []
        private var wanted: [[String]: Bool] = [:]
        private let offers = TestBuildPool<[String], RealLineOffer>()

        init() throws {
            blank = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine).kept()
            _ = blank.realRailwayTraces
            made[[]] = .success(Made(session: blank, laidBy: [:], purchases: []))
        }

        private func copy(_ session: GameSession) -> GameSession {
            let copy = blank.copy()
            copy.world = session.world
            copy.buyableRealLinesMemo = session.buyableRealLinesMemo
            return copy
        }

        func prepare(_ orders: [[String]], ahead: [[String]] = []) throws -> [Made] {
            for order in orders { want(order, ahead: false) }
            for order in ahead { want(order, ahead: true) }
            buyWhatIsLaidOut()
            while orders.contains(where: { made[$0] == nil }) {
                offers.wait(forAnyOf: underWay)
                buyWhatIsLaidOut()
            }
            let results = try orders.map { try made[$0]!.get() }
            for order in orders {
                if let index = left.firstIndex(of: order) { left.remove(at: index) }
            }
            made = made.filter { kept, _ in
                kept.isEmpty
                    || underWay.contains { $0.starts(with: kept) }
                    || left.contains { $0.starts(with: kept) }
            }
            return results
        }

        private func want(_ order: [String], ahead: Bool) {
            guard made[order] == nil, !order.isEmpty else { return }
            want(Array(order.dropLast()), ahead: ahead)
            wanted[order] = ahead && wanted[order] != false
            layOut(order)
        }

        private func layOut(_ order: [String]) {
            let beforeKey = Array(order.dropLast())
            guard let ahead = wanted[order], let before = made[beforeKey], let id = order.last else { return }
            do {
                let session = try before.get().session
                let laying = session.realLineLaying
                let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(order): \(id) on sale")
                underWay.insert(order)
                offers.start(order, ahead: ahead) { _ in laying.offer(for: real) }
            } catch {
                made[order] = .failure(error)
                wanted[order] = nil
            }
        }

        private func buyWhatIsLaidOut() {
            for order in Array(underWay) where offers.isMade(order) {
                underWay.remove(order)
                wanted[order] = nil
                let beforeKey = Array(order.dropLast())
                made[order] = Result {
                    let before = try made[beforeKey]!.get()
                    let session = copy(before.session)
                    let offer = try offers.take(order)
                    let bought = session.acquireRealLine(offer)
                    let id = order.last!
                    var laidBy = before.laidBy
                    for platform in session.world.network.platforms where laidBy[platform] == nil {
                        laidBy[platform] = id
                    }
                    let purchase = Purchase(id: id, problem: offer.problem, bought: bought, message: session.message?.text ?? "")
                    return Made(session: session.kept(), laidBy: laidBy, purchases: before.purchases + [purchase])
                }
            }
            for order in Array(wanted.keys) where !underWay.contains(order) { layOut(order) }
        }

        func end() {
            offers.end()
            made = [:]
            underWay = []
            wanted = [:]
        }
    }

    private static var opened: Games?

    private static func games() throws -> Games {
        if let opened { return opened }
        let made = try Games()
        opened = made
        return made
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            opened?.end()
            opened = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// SHINKANSEN-SALE (decision 975): the Kyushu Shinkansen bought after
    /// the subway's three lines and before them. Hakata stays one station,
    /// on two levels as the real one is: the Shinkansen's platforms up on
    /// its real viaduct, the subway's in their tunnels under the ground,
    /// some 30 m between them; so Hakata is the one station of the map
    /// two purchases stand at different heights at (decision 875's rule
    /// is for lines that could stand side by side, which a viaduct and a
    /// tunnel cannot), and no platform lies over another of it. Before,
    /// bought after the subway the line was refused (「這段軌道會與另一段
    /// 軌道交叉，但兩者的高度差不到 8 公尺」): its Hakata was moved beside
    /// the Kuko Line's platforms, found none of its real viaduct there,
    /// came down to them and met the Kuko Line's track at one level.
    func testTheKyushuShinkansensHakataStandsOverTheSubways() throws {
        let shinkansen = Self.shinkansen
        let built = try Self.games().prepare(Self.hakataOrders, ahead: Self.kamomeOrders)
        for (order, item) in zip(Self.hakataOrders, built) {
            for purchase in item.purchases {
                XCTAssertNil(purchase.problem, "\(order): \(purchase.id)")
                XCTAssertTrue(purchase.bought, "\(order): \(purchase.id): \(purchase.message)")
            }
            let laidBy = item.laidBy
            let world = item.session.world
            let laid = Layout.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Layout.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Layout.uneven(laid, in: world), ["博多"], "\(order): the Shinkansen over the subway at Hakata, every other station level")
            let stations = world.stations.filter { $0.name == "博多" }
            XCTAssertEqual(stations.count, 1, "\(order): one Hakata")
            let hakata = try XCTUnwrap(stations.first?.id)
            for id in [shinkansen, "fksubway:K", "fksubway:N"] {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                XCTAssertTrue(line.stops.contains(hakata), "\(order): \(id) stops at Hakata")
            }
            for platform in world.network.platforms(of: hakata) {
                let geometry = try XCTUnwrap(world.trackGeometry(of: platform.edge))
                let middle = geometry.location(at: (platform.start + platform.end) / 2).position
                let over = (Double(middle.z) - Double(world.groundHeight(at: middle.plan) ?? 0)) / Layout.metre
                if laidBy[platform] == shinkansen {
                    XCTAssertGreaterThan(over, 8, "\(order): the Shinkansen's platform on its viaduct")
                    // Decision 1023: at a real viaduct's height (Hakata's
                    // rails 12.3 m up), not the 16 m of a station stood up.
                    XCTAssertLessThan(over, 12, "\(order): the Shinkansen's platform at a real viaduct's height")
                } else {
                    XCTAssertLessThan(over, -4, "\(order): the subway's platform under the ground")
                }
            }
            XCTAssertEqual(world.network.platforms(of: hakata).filter { laidBy[$0] == shinkansen }.count, 6, "\(order): its six tracks (decision 995)")
            // The subway's two lines there as they stand without it.
            let subway = try XCTUnwrap(Layout.between("fksubway:K", "fksubway:N", at: hakata, in: laid), "\(order)")
            XCTAssertLessThanOrEqual(subway.height, 0.5, "\(order): the subway's two lines at one height")
            let pair = try XCTUnwrap(Layout.between(shinkansen, "fksubway:K", at: hakata, in: laid), "\(order)")
            XCTAssertGreaterThanOrEqual(pair.distance, 8, "\(order): beside the Kuko Line's in plan, not over it")
            XCTAssertGreaterThan(pair.height, 16, "\(order): two levels")
        }
    }

    /// Decision 1028: the Relay Kamome, JR Kyushu's conventional line,
    /// bought after the subway's lines and both Shinkansen lines and
    /// before them. It shares Hakata with all but the Hakozaki Line,
    /// Shin-Tosu with the Kyushu Shinkansen and Takeo-Onsen with the
    /// Nishi-Kyushu Shinkansen, each one station, no platform over
    /// another. At Takeo-Onsen the two stand at one height across one
    /// island (its track 10, the Kamome's 11), a minute's change across
    /// the platform (decision 912), as the real one's. Hakata is on two
    /// levels as before (the subway under the ground, JR's two lines on
    /// their viaducts, the Relay Kamome's 10 m up beside the Shinkansen's:
    /// the real station's second and third floors), and Shin-Tosu too, whose two
    /// lines cross square to each other (83°): since decision 1022 lays
    /// the Shinkansen's platforms along the real ones, over the
    /// conventional line's, the two cross one over the other, the one
    /// station where a platform stands over another (lines that cross
    /// cannot stand beside each other): the Relay Kamome's on the ground
    /// under the Shinkansen's viaduct, as the real station's, bought
    /// before or after it.
    func testTheRelayKamomeMeetsTheKamomeAcrossThePlatform() throws {
        let kamome = Self.kamome, nishi = Self.nishi, shinkansen = Self.shinkansen
        let built = try Self.games().prepare(Self.kamomeOrders)
        for (order, item) in zip(Self.kamomeOrders, built) {
            for purchase in item.purchases {
                XCTAssertNil(purchase.problem, "\(order): \(purchase.id)")
                XCTAssertTrue(purchase.bought, "\(order): \(purchase.id): \(purchase.message)")
            }
            let laidBy = item.laidBy
            let world = item.session.world
            let laid = Layout.platforms(of: world, laidBy: laidBy)
            let stacked = Layout.stacked(laid, in: world)
            XCTAssertTrue(stacked.allSatisfy { $0.hasPrefix("新鳥栖: ") && $0.contains(kamome) && $0.contains(shinkansen) }, "\(order): only where the lines cross, \(stacked)")
            XCTAssertEqual(Layout.uneven(laid, in: world), ["博多", "新鳥栖"], "\(order): every other station level")
            let shinTosu = try XCTUnwrap(world.stations.first { $0.name == "新鳥栖" }?.id)
            let under = try XCTUnwrap(laid.filter { $0.station == shinTosu && $0.line == kamome }.flatMap(\.points).map(\.z).max())
            let over = try XCTUnwrap(laid.filter { $0.station == shinTosu && $0.line == shinkansen }.flatMap(\.points).map(\.z).min())
            // Either way the Relay Kamome under the Shinkansen's viaduct,
            // as the real one. Bought after the Shinkansen it was stood up
            // over the company's track (decision 809, decision 1028 §6)
            // until decision 1029 left the subway under the ground out of
            // its viaduct Hakata's company track.
            XCTAssertGreaterThanOrEqual(Double(over - under), 8 * Layout.metre, "\(order): the Relay Kamome under the Shinkansen's viaduct at Shin-Tosu")
            for (name, ids) in [("博多", [kamome, shinkansen, "fksubway:K", "fksubway:N"]), ("新鳥栖", [kamome, shinkansen]), ("武雄溫泉", [kamome, nishi])] {
                let stations = world.stations.filter { $0.name == name }
                XCTAssertEqual(stations.count, 1, "\(order): one \(name)")
                let station = try XCTUnwrap(stations.first?.id)
                for id in ids {
                    let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                    XCTAssertTrue(line.stops.contains(station), "\(order): \(id) stops at \(name)")
                }
            }
            let takeo = try XCTUnwrap(world.stations.first { $0.name == "武雄溫泉" }?.id)
            let pair = try XCTUnwrap(Layout.between(kamome, nishi, at: takeo, in: laid), "\(order)")
            XCTAssertLessThanOrEqual(pair.height, 0.5, "\(order): Takeo-Onsen's two lines at one height")
            let platforms = world.network.platforms(of: takeo)
            let relay = platforms.filter { laidBy[$0] == kamome }, shinkansenPlatforms = platforms.filter { laidBy[$0] == nishi }
            XCTAssertEqual(relay.count, 1, "\(order): the Relay Kamome's one track")
            XCTAssertEqual(shinkansenPlatforms.count, 2, "\(order): the Kamome's two")
            let across = try relay.flatMap { a in try shinkansenPlatforms.map { b in try XCTUnwrap(world.platformChange(from: a, to: b)).kind } }
            XCTAssertTrue(across.contains(.acrossPlatform), "\(order): across the platform to a Kamome's track, \(across)")
        }
    }
}
