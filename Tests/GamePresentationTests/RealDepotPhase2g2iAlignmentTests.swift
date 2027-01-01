import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1794 (REAL-DEPOTS-PHASE-2G-2I): grade-separated dive-under /
/// fly-over depot lead engine unit tests, plus <= 15.0 m alignment,
/// tree-structure, non-overlap and switch-gating checks for Qingpu, Luzhu,
/// Tomiai and Sendai real OSM depots.
@MainActor
final class RealDepotPhase2g2iAlignmentTests: XCTestCase {
    // MARK: - Shared read-only purchases and parallel offers (decision 2532)

    private enum PurchaseKey: Hashable, Sendable {
        case taoyuanReal
        case taoyuanOwn
        case kyushuReal
        case kyushuDefaultRealistic
        case kyushuDefaultSimple

        var lineID: String {
            switch self {
            case .taoyuanReal, .taoyuanOwn: return "tymc:A"
            case .kyushuReal, .kyushuDefaultRealistic, .kyushuDefaultSimple: return "kyushushinkansen:KS"
            }
        }

        var onRealTracks: Bool {
            switch self {
            case .taoyuanReal, .kyushuReal: return true
            case .taoyuanOwn, .kyushuDefaultRealistic, .kyushuDefaultSimple: return false
            }
        }
    }

    private struct BuiltPurchase {
        let session: GameSession
        let frame: RealWorldFrame
        let offerProblem: String?
        let acquired: Bool
        let message: String
        let grades: [String: Double]
    }

    private struct OfferResult: Sendable {
        let offer: RealLineOffer
        let grades: [String: Double]
    }

    private static var testsRun = 0
    private static var blankTaoyuan: GameSession?
    private static var blankFukuokaRealistic: GameSession?
    private static var blankFukuokaSimple: GameSession?
    private static var purchases: [PurchaseKey: BuiltPurchase] = [:]
    private static var startedKeys: Set<PurchaseKey> = []
    private static var completedKeys: Set<PurchaseKey> = []
    private static var remainingTaoyuanDepots: Set<String> = ["青埔機廠", "蘆竹機廠"]
    private static let offers = TestBuildPool<PurchaseKey, OfferResult>()

    override func setUp() async throws {
        Self.testsRun += 1
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            offers.end()
            purchases = [:]
            startedKeys = []
            completedKeys = []
            blankTaoyuan = nil
            blankFukuokaRealistic = nil
            blankFukuokaSimple = nil
            remainingTaoyuanDepots = ["青埔機廠", "蘆竹機廠"]
            testsRun = 0
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func blankSession(for key: PurchaseKey) throws -> GameSession {
        func prepared(_ make: () throws -> GameSession) throws -> GameSession {
            let session = try make()
            session.perform { (world: inout GameWorld) throws(GameError) -> String in
                world.setUnlimitedFunds(true)
                return ""
            }
            _ = session.realRailwayTraces
            return session.kept()
        }
        switch key {
        case .taoyuanReal, .taoyuanOwn:
            if let blankTaoyuan { return blankTaoyuan }
            let made = try prepared { try RealLineAcquisitionTests.game(round: "tymc:A", side: 1 << 22, heights: true) }
            blankTaoyuan = made
            return made
        case .kyushuReal, .kyushuDefaultRealistic:
            if let blankFukuokaRealistic { return blankFukuokaRealistic }
            let made = try prepared { try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic) }
            blankFukuokaRealistic = made
            return made
        case .kyushuDefaultSimple:
            if let blankFukuokaSimple { return blankFukuokaSimple }
            let made = try prepared { try TimetableCheckupAllBoughtTests.fukuoka(rules: .simple) }
            blankFukuokaSimple = made
            return made
        }
    }

    private static func startOffer(
        _ key: PurchaseKey,
        ahead: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        guard purchases[key] == nil, !startedKeys.contains(key) else { return }
        let base = try blankSession(for: key).copy().kept()
        base.depotsOnRealTracks = key.onRealTracks
        let lineID = key.lineID
        let grades = Dictionary(uniqueKeysWithValues: base.buyableRealLines.filter { $0.id == lineID }.map { ($0.id, $0.rulingGrade) })
        let real = try XCTUnwrap(base.buyableRealLines.first { $0.id == lineID }, "\(lineID) on sale", file: file, line: line)
        let laying = base.realLineLaying
        startedKeys.insert(key)
        offers.start(key, ahead: ahead) { _ in
            OfferResult(offer: laying.offer(for: real), grades: grades)
        }
    }

    private static func prewarmAllIfSuiteRun(excluding current: Set<PurchaseKey>) {
        guard testsRun > 1 else { return }
        // Stage prewarming to keep peak concurrent worlds at 3: start the two
        // realistic Kyushu offers alongside Taoyuan, and start the simple-rules
        // Kyushu offer once Taoyuan is done or Kyushu tests begin. Never
        // re-start a key that was already built and released.
        let targets: [PurchaseKey] = current.contains(.taoyuanReal)
            ? [.kyushuReal, .kyushuDefaultRealistic]
            : [.kyushuReal, .kyushuDefaultRealistic, .kyushuDefaultSimple, .taoyuanReal]
        for key in targets where !current.contains(key) && !completedKeys.contains(key) {
            try? startOffer(key, ahead: true)
        }
    }

    private static func releaseTaoyuanIfDone(after depotChinese: String) {
        remainingTaoyuanDepots.remove(depotChinese)
        if remainingTaoyuanDepots.isEmpty {
            purchases[.taoyuanReal] = nil
            purchases[.taoyuanOwn] = nil
            blankTaoyuan = nil
        }
    }

    private static func releaseSimpleKyushu() {
        purchases[.kyushuDefaultSimple] = nil
        blankFukuokaSimple = nil
    }

    private static func bought(
        _ key: PurchaseKey,
        site: RealLineDepotSite,
        alsoPrepare: [PurchaseKey] = [],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> RealDepotOSMAlignmentTests.Bought {
        try startOffer(key, ahead: false, file: file, line: line)
        for extra in alsoPrepare {
            try startOffer(extra, ahead: false, file: file, line: line)
        }
        prewarmAllIfSuiteRun(excluding: Set([key] + alsoPrepare))
        let built: BuiltPurchase
        if let cached = purchases[key] {
            built = cached
        } else {
            let result = try offers.take(key)
            startedKeys.remove(key)
            let session = try blankSession(for: key).copy().kept()
            session.depotsOnRealTracks = key.onRealTracks
            let acquired = session.acquireRealLine(result.offer)
            let message = session.message?.text ?? ""
            _ = session.kept()
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world), file: file, line: line)
            let made = BuiltPurchase(
                session: session,
                frame: frame,
                offerProblem: result.offer.problem,
                acquired: acquired,
                message: message,
                grades: result.grades
            )
            purchases[key] = made
            completedKeys.insert(key)
            built = made
        }
        XCTAssertNil(built.offerProblem, built.offerProblem ?? "", file: file, line: line)
        XCTAssertTrue(built.acquired, built.message, file: file, line: line)
        let depot = try XCTUnwrap(
            built.session.world.stations.first { $0.isDepot && $0.name == site.chinese },
            "\(site.chinese) is laid",
            file: file,
            line: line
        )
        return RealDepotOSMAlignmentTests.Bought(
            world: built.session.world,
            frame: built.frame,
            site: site,
            depot: depot.id,
            session: built.session,
            grades: built.grades
        )
    }

    // MARK: - Grade-separated dive-under / fly-over engine unit tests

    func testGradeSeparatedCrossingAllowsDiveUnderAndFlyOverAndRefusesSameLevel() throws {
        let metre = RealLineAcquisition.metre
        // Straight east-west main line, 2 km long.
        let path = WorldPath([
            WorldVector(x: 0, y: 0),
            WorldVector(x: 2_000 * metre, y: 0),
        ])
        let j = 200 * metre
        let way = 1.0
        let side = 1.0
        let base = HighSpeedDemo.trackOffset
        // Crossing point 500 m past j, 5 m on the opposite side of the main line.
        let opposite = WorldVector(x: 700 * metre, y: -5 * metre)

        // 1. Positive: surface lead crossing under an elevated viaduct (+10 m >= 8 m).
        XCTAssertEqual(
            RealLineDepotLayout.Traced.crossingSign(
                at: opposite, level: .surface, along: path,
                lineHeight: { _ in 10 * metre }, ground: { _ in 0 }
            ),
            -1
        )
        let allowedDiveUnder = RealLineDepotLayout.Traced.placed(
            opposite, along: path, at: j, way: way, side: side, base: base, gradeSeparated: true
        )
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(allowedDiveUnder)), opposite, "grade-separated dive-under keeps real OSM coordinates")

        // 2. Positive: elevated fly-over crossing over a surface main line (+8 m >= 8 m).
        XCTAssertEqual(
            RealLineDepotLayout.Traced.crossingSign(
                at: opposite, level: .elevated, along: path,
                lineHeight: { _ in 0 }, ground: { _ in 0 }
            ),
            1
        )

        // 3. Positive: tunnel lead crossing under a surface main line (-10 m <= -8 m).
        XCTAssertEqual(
            RealLineDepotLayout.Traced.crossingSign(
                at: opposite, level: .tunnel, along: path,
                lineHeight: { _ in 0 }, ground: { _ in 0 }
            ),
            -1
        )

        // 4. Negative: same-level crossing (surface on surface, or elevated on elevated) MUST be rejected.
        XCTAssertEqual(
            RealLineDepotLayout.Traced.crossingSign(
                at: opposite, level: .surface, along: path,
                lineHeight: { _ in 0 }, ground: { _ in 0 }
            ),
            0
        )
        XCTAssertEqual(
            RealLineDepotLayout.Traced.crossingSign(
                at: opposite, level: .elevated, along: path,
                lineHeight: { _ in 10 * metre }, ground: { _ in 0 }
            ),
            0
        )
        let refusedSameLevel = RealLineDepotLayout.Traced.placed(
            opposite, along: path, at: j, way: way, side: side, base: base, gradeSeparated: false
        )
        XCTAssertTrue(refusedSameLevel == nil, "same-level crossing across main line must still return nil")

        // 5. Negative: insufficient vertical clearance (< 8 m overheadClearance) MUST be rejected.
        XCTAssertEqual(
            RealLineDepotLayout.Traced.crossingSign(
                at: opposite, level: .surface, along: path,
                lineHeight: { _ in 6 * metre }, ground: { _ in 0 }
            ),
            0
        )
    }

    func testDiveUnderLayMaintainsOverheadClearanceAndRejectsTooSteepCrossing() throws {
        let metre = RealLineAcquisition.metre
        let path = WorldPath([
            WorldVector(x: 0, y: 0),
            WorldVector(x: 2_000 * metre, y: 0),
        ])
        let site = RealLineDepotSite(
            line: "test:DIVE", english: "Dive Test Depot", chinese: "下穿測試機廠",
            junction: (0, 0), yard: ((0, 0), (0, 0)), sidings: 1, beyond: nil, compact: true
        )
        let platformLen = Int64(80 * metre)
        let startNode = RealLineAcquisition.NodeAt(piece: 0, node: 1)

        // Construct a clean dive-under trace leaving elevated (+10 m) on +y side,
        // descending over 600 m, crossing at surface (0 m) under the viaduct to -y side.
        let feasibleReal: [WorldVector] = [
            WorldVector(x: 200 * metre, y: 5 * metre),
            WorldVector(x: 400 * metre, y: 15 * metre),
            WorldVector(x: 750 * metre, y: 15 * metre),
            WorldVector(x: 800 * metre, y: 0),
            WorldVector(x: 850 * metre, y: -15 * metre),
            WorldVector(x: 950 * metre, y: -50 * metre),
            WorldVector(x: 1_200 * metre, y: -50 * metre),
        ]
        let feasibleTrace = RealLineDepotTrace(
            root: 1,
            nodes: [
                .init(0, 0, .elevated), .init(0, 0, .elevated), .init(0, 0, .elevated),
                .init(0, 0, .surface), .init(0, 0, .surface), .init(0, 0, .surface), .init(0, 0, .surface),
            ],
            berths: [.init(way: 100, nodes: [0, 1, 2, 3, 4, 5, 6])]
        )
        let laid = try XCTUnwrap(RealLineDepotLayout.lay(
            site, traced: feasibleTrace, real: feasibleReal, along: path, at: 200 * metre,
            from: (startNode, WorldVector(x: 200 * metre, y: 5 * metre), Int64(10 * metre), WorldVector(x: 1, y: 0)),
            lineHeight: { _ in 10 * metre }, grade: 0.03, first: 2, length: platformLen,
            ground: { _ in 0 }, in: .english
        ), "feasible dive-under under 10 m viaduct should lay cleanly")
        // Every node inside GameCore's 4 m horizontal trackSpacing envelope of
        // the double-track main line ([0, 5 m] -> (-4 m, 9 m)) must stand at
        // least TrackStructure.overheadClearance (8 m) below the 10 m viaduct.
        let crossingNodes = laid.pieces[0].nodes.filter { node in
            let x = Double(node.x), y = Double(node.y)
            return x > 300 * metre && y > -4 * metre && y < 9 * metre
        }
        XCTAssertFalse(crossingNodes.isEmpty, "laid dive-under must cross the main line")
        for node in crossingNodes {
            XCTAssertLessThanOrEqual(
                Double(node.z), 10 * metre - Double(TrackStructure.overheadClearance),
                "crossing node at x=\(Double(node.x)/metre) m y=\(Double(node.y)/metre) m must clear 10 m viaduct by >= 8 m"
            )
        }

        // Negative: same trace crossing at same level (main line at 0 m ground) -> nil.
        XCTAssertNil(
            RealLineDepotLayout.lay(
                site, traced: feasibleTrace, real: feasibleReal, along: path, at: 200 * metre,
                from: (startNode, WorldVector(x: 200 * metre, y: 5 * metre), 0, WorldVector(x: 1, y: 0)),
                lineHeight: { _ in 0 }, grade: 0.03, first: 2, length: platformLen,
                ground: { _ in 0 }, in: .english
            ),
            "same-level crossing must be rejected by lay()"
        )

        // Negative: dive-under crossing only 150 m past turnout cannot descend 8.5 m at 3% -> nil.
        let tooCloseReal: [WorldVector] = [
            WorldVector(x: 200 * metre, y: 5 * metre),
            WorldVector(x: 310 * metre, y: 15 * metre),
            WorldVector(x: 350 * metre, y: 0),
            WorldVector(x: 400 * metre, y: -15 * metre),
            WorldVector(x: 500 * metre, y: -50 * metre),
            WorldVector(x: 750 * metre, y: -50 * metre),
        ]
        let tooCloseTrace = RealLineDepotTrace(
            root: 1,
            nodes: [
                .init(0, 0, .elevated), .init(0, 0, .elevated),
                .init(0, 0, .surface), .init(0, 0, .surface), .init(0, 0, .surface), .init(0, 0, .surface),
            ],
            berths: [.init(way: 101, nodes: [0, 1, 2, 3, 4, 5])]
        )
        XCTAssertNil(
            RealLineDepotLayout.lay(
                site, traced: tooCloseTrace, real: tooCloseReal, along: path, at: 200 * metre,
                from: (startNode, WorldVector(x: 200 * metre, y: 5 * metre), Int64(10 * metre), WorldVector(x: 1, y: 0)),
                lineHeight: { _ in 10 * metre }, grade: 0.03, first: 2, length: platformLen,
                ground: { _ in 0 }, in: .english
            ),
            "dive-under too close to turnout to descend by overheadClearance at ruling grade must return nil"
        )
    }

    // MARK: - Real OSM depot alignment (<= 15.0 m), bounds & non-overlap

    func testQingpuStandsOnItsRealTracksWithinFifteenMetres() throws {
        defer { Self.releaseTaoyuanIfDone(after: RealLineDepotSite.qingpuOnRealTracks.chinese) }
        let bought = try Self.bought(.taoyuanReal, site: RealLineDepotSite.qingpuOnRealTracks)
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "qingpu",
            bought: bought,
            ownYards: { try Self.bought(.taoyuanOwn, site: RealLineDepotSite.qingpuOnRealTracks) }
        )

        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 10)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [499824866, 499824864, 499824859, 499824857, 499831994,
             499831996, 499831997, 499831998, 499831999, 499832001]
        )

        // Every platform lies inside Qingpu Depot railway land
        // (OSM landuse=railway way 461638223: 25.0221..25.0290 N, 121.2169..121.2240 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 25.0221...25.0290, lon: 121.2169...121.2240, label: "Qingpu"
        )
    }

    func testLuzhuStandsOnItsRealTracksWithinFifteenMetres() throws {
        defer { Self.releaseTaoyuanIfDone(after: RealLineDepotSite.luzhuOnRealTracks.chinese) }
        let bought = try Self.bought(.taoyuanReal, site: RealLineDepotSite.luzhuOnRealTracks)
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "luzhu",
            bought: bought,
            ownYards: { try Self.bought(.taoyuanOwn, site: RealLineDepotSite.luzhuOnRealTracks) }
        )

        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 16)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [1576463744, 1576463718, 1576463706, 1576463735, 1576463710, 1576463713,
             1576463704, 1576463736, 1576463725, 1576463712, 1576463693, 1576463731,
             1576463709, 1576463702, 1576463723, 1576463688]
        )

        // Every platform lies inside Luzhu Depot stabling bank
        // (OSM ways 1576463688..1576463746: 25.0821..25.0848 N, 121.2676..121.2737 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 25.0821...25.0848, lon: 121.2676...121.2737, label: "Luzhu"
        )
    }

    func testTomiaiStandsOnItsRealTracksWithinFifteenMetres() throws {
        let bought = try Self.bought(.kyushuReal, site: RealLineDepotSite.tomiaiOnRealTracks, alsoPrepare: [.kyushuDefaultRealistic])
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "tomiai",
            bought: bought,
            ownYards: { try Self.bought(.kyushuDefaultRealistic, site: RealLineDepotSite.tomiaiOnRealTracks) }
        )

        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 10)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [188589162, 188589156, 188589158, 188589159, 188589155,
             188589153, 188589157, 188589160, 188589167, 188589166]
        )

        // Every platform lies inside Kumamoto General Rolling Stock Depot railway land
        // (OSM landuse=railway way 732086837: 32.7008..32.7131 N, 130.6706..130.6748 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 32.7008...32.7131, lon: 130.6706...130.6748, label: "Tomiai"
        )
    }

    /// Decision 1990: what a purchase lays by default, under either rules:
    /// Kumamoto General Depot on its real tracks, Sendai Sidings beside it
    /// still the game's own yard (its real lead, open toward Sendai only,
    /// leaves the day's runs unsent; docs/decisions/1990.md).
    func testTheKyushuShinkansenIsBoughtWithTomiaiOnItsRealTracks() throws {
        defer { Self.releaseSimpleKyushu() }
        let cases: [(label: String, rules: NewGameRules, key: PurchaseKey)] = [
            ("simple", .simple, .kyushuDefaultSimple),
            ("realistic", .realistic, .kyushuDefaultRealistic),
        ]
        for (label, rules, key) in cases {
            let bought = try Self.bought(
                key,
                site: RealLineDepotSite.tomiaiOnRealTracks,
                alsoPrepare: [.kyushuDefaultSimple, .kyushuDefaultRealistic]
            )
            XCTAssertEqual(bought.world.blockSections, rules == .realistic, label)
            try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
                "tomiai",
                bought: bought,
                ownYards: { try Self.bought(.kyushuDefaultRealistic, site: RealLineDepotSite.tomiaiOnRealTracks) }
            )
            let laid = RealLineDepotSite.bought(with: "kyushushinkansen:KS", onRealTracks: false, blockSections: bought.world.blockSections)
            XCTAssertEqual(laid.filter { $0.traced != nil }.map(\.chinese), ["熊本綜合車輛所", "博多綜合車輛所"], label)
        }
    }

    func testSendaiStandsOnItsRealTracksWithinFifteenMetres() throws {
        let bought = try Self.bought(.kyushuReal, site: RealLineDepotSite.sendaiOnRealTracks, alsoPrepare: [.kyushuDefaultRealistic])
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "sendai",
            bought: bought,
            ownYards: { try Self.bought(.kyushuDefaultRealistic, site: RealLineDepotSite.sendaiOnRealTracks) }
        )

        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 5)
        XCTAssertEqual(bought.site.stablesFor, "鹿兒島中央")
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [1436351409, 909794564, 909794565, 909794568, 909794557]
        )

        // Every platform lies inside Sendai Sidings railway land
        // (OSM landuse=railway way 190517677: 31.7993..31.8081 N, 130.3141..130.3174 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 31.7993...31.8081, lon: 130.3141...130.3174, label: "Sendai"
        )
    }

    func testPhase2g2iTracesAreTreesWithNonOverlappingSidings() throws {
        let cases: [(site: RealLineDepotSite, root: Int64, berths: Int, cars: Int, type: TrainType?)] = [
            (RealLineDepotSite.qingpuOnRealTracks, 4889656895, 10, 4, .b),
            (RealLineDepotSite.luzhuOnRealTracks, 4450092181, 16, 4, .b),
            (RealLineDepotSite.tomiaiOnRealTracks, 1992161849, 10, 8, .highSpeed),
            (RealLineDepotSite.sendaiOnRealTracks, 5745275371, 5, 8, .highSpeed),
        ]
        for entry in cases {
            let trace = try XCTUnwrap(entry.site.traced, entry.site.english)
            XCTAssertEqual(trace.root, entry.root, entry.site.english)
            XCTAssertEqual(trace.berths.count, entry.berths, entry.site.english)
            XCTAssertEqual(entry.site.sidings, trace.berths.count, entry.site.english)
            XCTAssertEqual(Set(trace.berths.map(\.way)).count, trace.berths.count, entry.site.english)
            XCTAssertEqual(Set(trace.berths.compactMap(\.nodes.first)), [0], entry.site.english)

            let length = RealBranchLine.platformLength(cars: entry.cars, of: entry.type, real: true)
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

    func testPhase2g2iDepotsStayBehindSwitchByDefault() throws {
        for (line, chinese) in [
            ("tymc:A", "青埔機廠"),
            ("tymc:A", "蘆竹機廠"),
            ("kyushushinkansen:KS", "川內留置線"),
        ] {
            XCTAssertTrue(RealLineDepotSite.onRealTracks.contains { $0.line == line && $0.chinese == chinese }, chinese)
            XCTAssertFalse(RealLineDepotSite.boughtOnRealTracks.contains { $0.line == line && $0.chinese == chinese }, chinese)
            let defaultMatch = RealLineDepotSite.bought(with: line, onRealTracks: false).first { $0.chinese == chinese }
            XCTAssertNil(defaultMatch?.traced, "\(chinese) stays off by default")
            let switchedMatch = RealLineDepotSite.bought(with: line, onRealTracks: true).first { $0.chinese == chinese }
            XCTAssertNotNil(switchedMatch?.traced, "\(chinese) is traced with switch on")
        }
        XCTAssertEqual(RealLineDepotSite.sendaiOnRealTracks.stablesFor, "鹿兒島中央")
    }

    private static func assertPlatformsInsideBoxAndSpaced(
        _ platforms: [TrackPlatform], in bought: RealDepotOSMAlignmentTests.Bought,
        lat: ClosedRange<Double>, lon: ClosedRange<Double>, label: String,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let units = Double(WorldCoordinate.unitsPerMetre)
        var centres: [WorldVector] = []
        for platform in platforms {
            let geometry = try XCTUnwrap(bought.world.network.geometry(of: platform.edge), file: file, line: line)
            let mid = geometry.location(at: (platform.start + platform.end) / 2).position
            centres.append(WorldVector(mid.plan))
            let geo = RealDepotOSMAlignmentTests.geo(mid.plan, in: bought.frame)
            XCTAssertTrue(lat.contains(geo.latitude), "\(label) latitude \(geo.latitude) outside \(lat)", file: file, line: line)
            XCTAssertTrue(lon.contains(geo.longitude), "\(label) longitude \(geo.longitude) outside \(lon)", file: file, line: line)
        }
        let minSpacing = Double(RailwayNetwork.trackSpacing)
        for i in 0..<centres.count {
            for j in (i + 1)..<centres.count {
                let away = (centres[i] - centres[j]).length
                XCTAssertGreaterThanOrEqual(
                    away, minSpacing,
                    "\(label) sidings \(i) and \(j) are \(away / units) m apart (< \(minSpacing / units) m)",
                    file: file, line: line
                )
            }
        }
    }
}
