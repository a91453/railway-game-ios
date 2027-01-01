import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1798 (REAL-DEPOTS-TAIWAN-KLRT-THSR-YANCHAO-E1):
/// - Engine unit tests for looping-back leads outside the main-line corridor
///   (`clearedBeside`), straight-interior tandem platforms on double-ended
///   sidings (`tandemEnd`), and dual-lead geometric clearance validation
///   (`SecondaryLead` / `validateSecondaryLead`).
/// - Real OSM <= 15.0 m alignment, railway-land bounds, non-overlap spacing,
///   tree integrity, tandem capacity and switch-gating checks for Taiwan
///   Wave E1 depots (KLRT, Shisizhang, THSR Wuri, THSR Yanchao, Yilan, Su'aoxin).
@MainActor
final class RealDepotTaiwanWaveE1AlignmentTests: XCTestCase {
    // MARK: - Engine unit tests (positive & negative)

    func testLoopingBackLeadOutsideMainCorridorAllowedWhileCorridorReentryRejected() throws {
        let metre = RealLineAcquisition.metre
        let path = WorldPath([
            WorldVector(x: 0, y: 0),
            WorldVector(x: 2_000 * metre, y: 0),
        ])
        let site = RealLineDepotSite(
            line: "test:LOOP", english: "Loop Test Depot", chinese: "迴圈測試機廠",
            junction: (0, 0), yard: ((0, 0), (0, 0)), sidings: 1, beyond: nil, compact: true
        )
        let startNode = RealLineAcquisition.NodeAt(piece: 0, node: 1)
        let platformLen = Int64(80 * metre)

        // Positive: lead leaves forward (x=500 -> 750) while clearing `beside` (y=100 m >= 18 m),
        // then loops back behind j=500 (to x=350) staying well clear (y=100..120 m) and runs into a siding.
        let loopReal: [WorldVector] = [
            WorldVector(x: 500 * metre, y: 0),
            WorldVector(x: 650 * metre, y: 20 * metre),
            WorldVector(x: 750 * metre, y: 80 * metre),
            WorldVector(x: 600 * metre, y: 120 * metre),
            WorldVector(x: 350 * metre, y: 120 * metre),
            WorldVector(x: 350 * metre, y: 160 * metre),
            WorldVector(x: 600 * metre, y: 160 * metre),
        ]
        let loopTrace = RealLineDepotTrace(
            root: 1,
            nodes: Array(repeating: .init(0, 0, .surface), count: loopReal.count),
            berths: [.init(way: 200, nodes: Array(loopReal.indices))]
        )
        let laid = try XCTUnwrap(RealLineDepotLayout.lay(
            site, traced: loopTrace, real: loopReal, along: path, at: 500 * metre,
            from: (startNode, WorldVector(x: 500 * metre, y: 0), 0, WorldVector(x: 1, y: 0)),
            lineHeight: { _ in 0 }, grade: 0.03, first: 2, length: platformLen,
            ground: { _ in 0 }, in: .english
        ), "perimeter loop well outside `beside` corridor must lay cleanly")
        XCTAssertEqual(laid.depot.platforms.count, 1)

        // Negative 1: point behind j before ever clearing `beside` must still be rejected.
        let behindBeforeClear = RealLineDepotLayout.Traced.placed(
            WorldVector(x: 400 * metre, y: 50 * metre),
            along: path, at: 500 * metre, way: 1, side: 1, clearedBeside: false
        )
        XCTAssertTrue(behindBeforeClear == nil, "point behind j before leaving main corridor must return nil")

        // Negative 2: lead leaves forward, clears `beside`, then loops back INSIDE `beside` behind j -> nil.
        var reenterReal = loopReal
        reenterReal[4] = WorldVector(x: 350 * metre, y: 10 * metre) // inside beside (< 18 m) behind j!
        XCTAssertNil(
            RealLineDepotLayout.lay(
                site, traced: loopTrace, real: reenterReal, along: path, at: 500 * metre,
                from: (startNode, WorldVector(x: 500 * metre, y: 0), 0, WorldVector(x: 1, y: 0)),
                lineHeight: { _ in 0 }, grade: 0.03, first: 2, length: platformLen,
                ground: { _ in 0 }, in: .english
            ),
            "looping back inside the main-line corridor behind the turnout must still be rejected"
        )
    }

    func testStraightInteriorTandemBerthHandlesDoubleEndedCurvedTurnoutTail() throws {
        let metre = RealLineAcquisition.metre
        let path = WorldPath([
            WorldVector(x: 0, y: 0),
            WorldVector(x: 2_000 * metre, y: 0),
        ])
        let site = RealLineDepotSite(
            line: "test:TANDEM", english: "Double Ended Tandem Depot", chinese: "雙頭縱列測試機廠",
            junction: (0, 0), yard: ((0, 0), (0, 0)), sidings: 1, beyond: nil, compact: true
        )
        let startNode = RealLineAcquisition.NodeAt(piece: 0, node: 1)
        let platformLen = Int64(48 * metre) // 2-car LRT platform

        // A 220 m straight siding whose final 15 m curves sideways into a far turnout:
        // straight interior [300..520] = 220 m -> trimmed to [300..505] -> tandem platform ~180 m
        // holding 3+ LRT trains instead of falling back to 1 train.
        let real: [WorldVector] = [
            WorldVector(x: 100 * metre, y: 0),
            WorldVector(x: 220 * metre, y: 20 * metre),
            WorldVector(x: 300 * metre, y: 50 * metre),
            WorldVector(x: 520 * metre, y: 50 * metre),
            WorldVector(x: 535 * metre, y: 48 * metre), // 15 m far-end turnout bend
        ]
        let trace = RealLineDepotTrace(
            root: 1,
            nodes: Array(repeating: .init(0, 0, .surface), count: real.count),
            berths: [.init(way: 300, nodes: Array(real.indices))]
        )
        let laid = try XCTUnwrap(RealLineDepotLayout.lay(
            site, traced: trace, real: real, along: path, at: 100 * metre,
            from: (startNode, WorldVector(x: 100 * metre, y: 0), 0, WorldVector(x: 1, y: 0)),
            lineHeight: { _ in 0 }, grade: 0.03, first: 2, length: platformLen,
            tandem: true, ground: { _ in 0 }, in: .english
        ), "double-ended siding with curved 15 m far turnout must lay cleanly")
        let length = try XCTUnwrap(laid.depot.lengths?.first)
        XCTAssertGreaterThanOrEqual(
            Double(length) / metre, 150.0,
            "straight interior tandem platform should recover >= 150 m instead of collapsing to 48 m"
        )
        XCTAssertGreaterThanOrEqual(
            GameWorld.stablingSlots(platform: length, length: Int64(16 * metre)), 3,
            "straight interior tandem platform should hold >= 3 two-car sets"
        )
        // Final edge reaches the real far end and keeps >= shortestEdge (30 m).
        let piece = try XCTUnwrap(laid.pieces.first)
        let lastNode = try XCTUnwrap(piece.nodes.last)
        XCTAssertEqual((WorldVector(lastNode.plan) - real[4]).length / metre, 0, accuracy: 0.1)
        let finalEdgeLength = piece.distances[piece.distances.count - 1] - piece.distances[piece.distances.count - 2]
        XCTAssertGreaterThanOrEqual(finalEdgeLength, RealWorldDemo.shortestEdge - 1)
    }

    func testSecondaryLeadValidationAcceptsClearAndGradeSeparatedAndRejectsSameLevelCrossing() throws {
        let metre = RealLineAcquisition.metre
        let path = WorldPath([
            WorldVector(x: 0, y: 0),
            WorldVector(x: 2_000 * metre, y: 0),
        ])
        // Positive 1: same-side clear secondary lead (like KLRT south lead).
        let sameSideReal = [
            WorldVector(x: 200 * metre, y: 0),
            WorldVector(x: 350 * metre, y: 12 * metre),
            WorldVector(x: 500 * metre, y: 30 * metre),
        ]
        let sameSide = RealLineDepotTrace.SecondaryLead(
            root: 2331624455,
            nodes: Array(repeating: .init(0, 0, .surface), count: sameSideReal.count),
            joinsWay: 501281475
        )
        let okSame = try XCTUnwrap(RealLineDepotLayout.Traced.validateSecondaryLead(
            sameSide, along: path, real: sameSideReal, lineHeight: { _ in 0 }, ground: { _ in 0 }
        ))
        XCTAssertEqual(okSame.way, 1)
        XCTAssertEqual(okSame.side, 1)
        XCTAssertFalse(okSame.gradeSeparatedCrossing)

        // Positive 2: grade-separated dive-under secondary lead (surface under 10 m elevated main).
        let diveReal = [
            WorldVector(x: 200 * metre, y: 5 * metre),
            WorldVector(x: 400 * metre, y: 15 * metre),
            WorldVector(x: 600 * metre, y: 15 * metre),
            WorldVector(x: 800 * metre, y: -5 * metre),
            WorldVector(x: 950 * metre, y: -40 * metre),
        ]
        let diveLead = RealLineDepotTrace.SecondaryLead(
            root: 1026600782,
            nodes: [
                .init(0, 0, .elevated), .init(0, 0, .elevated), .init(0, 0, .elevated),
                .init(0, 0, .surface), .init(0, 0, .surface),
            ],
            joinsWay: 500427297
        )
        let okDive = try XCTUnwrap(RealLineDepotLayout.Traced.validateSecondaryLead(
            diveLead, along: path, real: diveReal, lineHeight: { _ in 10 * metre }, ground: { _ in 0 }
        ))
        XCTAssertTrue(okDive.gradeSeparatedCrossing)

        // Negative: same-level crossing secondary lead MUST be rejected.
        XCTAssertNil(
            RealLineDepotLayout.Traced.validateSecondaryLead(
                diveLead, along: path, real: diveReal, lineHeight: { _ in 0 }, ground: { _ in 0 }
            ),
            "same-level crossing secondary lead must be rejected"
        )
    }

    // MARK: - Shared real-depot purchases & parallel offer pool (decision 2529)

    private struct Purchase: Hashable, Sendable {
        let lines: [String]
        let onRealTracks: Bool
    }

    private enum Offer: Sendable {
        case one(RealLineOffer)
        case bundle(RealLineBundleOffer)
    }

    private struct Pending {
        let session: GameSession
        let site: RealLineDepotSite
        let grades: [String: Double]
    }

    private struct Prepared {
        let bought: RealDepotOSMAlignmentTests.Bought
        let problem: String?
        let ok: Bool
        let message: String
    }

    private static let classDepots = ["klrt", "shisizhang", "thsrWuri", "thsrYanchao", "yilanDepot", "yilanSuaoxin"]
    private static let offers = TestBuildPool<Purchase, Offer>()
    private static var pending: [Purchase: Pending] = [:]
    private static var shared: [Purchase: (prepared: Prepared, waiting: Set<String>)] = [:]
    private static var completed: Set<Purchase> = []
    private static var firstPurchase: Purchase?
    private static var isAhead = false

    override class func tearDown() {
        MainActor.assumeIsolated {
            offers.end()
            pending = [:]
            shared = [:]
            completed = []
            firstPurchase = nil
            isAhead = false
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func depots(for lines: [String]) -> Set<String> {
        Set(classDepots.filter { RealDepotOSMAlignmentTests.sites[$0]?.lines == lines })
    }

    private static func startOffer(
        for name: String, onRealTracks: Bool, ahead: Bool, file: StaticString, line: UInt
    ) throws -> Purchase {
        let entry = try XCTUnwrap(
            RealDepotOSMAlignmentTests.sites[name],
            "\(name) is not one of \(RealDepotOSMAlignmentTests.sites.keys.sorted())",
            file: file, line: line
        )
        let key = Purchase(lines: entry.lines, onRealTracks: onRealTracks)
        if ahead, completed.contains(key) { return key }
        guard shared[key] == nil, pending[key] == nil else {
            if !ahead, pending[key] != nil, !offers.isMade(key) {
                offers.start(key, ahead: false) { _ in throw TestBuildPool<Purchase, Offer>.NeverStarted(key: key) }
            }
            return key
        }
        let session = try entry.game().kept()
        session.depotsOnRealTracks = onRealTracks
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let ids = entry.lines
        let grades = Dictionary(uniqueKeysWithValues: session.buyableRealLines.filter { ids.contains($0.id) }.map { ($0.id, $0.rulingGrade) })
        let laying = session.realLineLaying
        let work: TestBuildPool<Purchase, Offer>.Work
        if ids.count == 1 {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == ids[0] }, "\(ids[0]) on sale", file: file, line: line)
            work = { _ in .one(laying.offer(for: real)) }
        } else {
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.first.id == ids[0] }, "\(ids[0]) on sale", file: file, line: line)
            work = { _ in .bundle(laying.offer(for: bundle)) }
        }
        pending[key] = Pending(session: session, site: entry.site, grades: grades)
        offers.start(key, ahead: ahead, work)
        return key
    }

    private static func boughtOnce(
        _ name: String, onRealTracks: Bool = true, file: StaticString = #filePath, line: UInt = #line
    ) throws -> RealDepotOSMAlignmentTests.Bought {
        let entry = try XCTUnwrap(
            RealDepotOSMAlignmentTests.sites[name],
            "\(name) is not one of \(RealDepotOSMAlignmentTests.sites.keys.sorted())",
            file: file, line: line
        )
        let key = try startOffer(for: name, onRealTracks: onRealTracks, ahead: false, file: file, line: line)

        // When a second distinct real-depot purchase starts, the full class is
        // running: lay out the remaining Wave E1 lines ahead in parallel.
        if onRealTracks, !isAhead {
            if let first = firstPurchase {
                if first != key {
                    isAhead = true
                    for later in ["thsrWuri", "yilanDepot", "shisizhang", "klrt"] {
                        _ = try startOffer(for: later, onRealTracks: true, ahead: true, file: file, line: line)
                    }
                }
            } else {
                firstPurchase = key
            }
        }

        let held: (prepared: Prepared, waiting: Set<String>)
        if let existing = shared[key] {
            held = existing
        } else {
            let offer = try offers.take(key)
            let state = try XCTUnwrap(pending.removeValue(forKey: key), file: file, line: line)
            let session = state.session
            let problem: String?, ok: Bool
            switch offer {
            case .one(let one):
                problem = one.problem
                ok = session.acquireRealLine(one)
            case .bundle(let bundle):
                problem = bundle.problem
                ok = session.acquireRealLines(bundle)
            }
            _ = session.kept()
            let world = session.world
            let frame = try XCTUnwrap(RealWorldFrame(world: world), file: file, line: line)
            let depot = try XCTUnwrap(
                world.stations.first { $0.isDepot && $0.name == state.site.chinese },
                "\(state.site.chinese) is laid",
                file: file, line: line
            )
            let bought = RealDepotOSMAlignmentTests.Bought(
                world: world, frame: frame, site: state.site, depot: depot.id, session: session, grades: state.grades
            )
            let prepared = Prepared(bought: bought, problem: problem, ok: ok, message: session.message?.text ?? "")
            held = (prepared, depots(for: entry.lines))
        }

        XCTAssertNil(held.prepared.problem, held.prepared.problem ?? "", file: file, line: line)
        XCTAssertTrue(held.prepared.ok, held.prepared.message, file: file, line: line)

        let remaining = held.waiting.subtracting([name])
        if remaining.isEmpty {
            shared[key] = nil
            completed.insert(key)
        } else {
            shared[key] = (held.prepared, remaining)
        }
        return try held.prepared.bought.with(entry.site, file: file, line: line)
    }

    // MARK: - Taiwan Wave E1 real OSM depots alignment (<= 15.0 m), bounds & spacing

    func testKlrtStandsOnItsRealTracksWithinFifteenMetresAndHoldsTwentySets() throws {
        let bought = try Self.boughtOnce("klrt")
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "klrt", bought: bought, ownYards: { try Self.boughtOnce("klrt", onRealTracks: false) }
        )
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 7)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [501281478, 501281476, 1342616485, 1153379542, 1153379543, 1153379544, 1153379545]
        )
        // Tandem capacity holds >= 20 two-car LRT sets in BOTH standard and real car lengths.
        let stdCap = bought.world.depotStablingCapacity(bought.depot, length: Int64(16 * RealLineAcquisition.metre))
        let realCap = bought.world.depotStablingCapacity(bought.depot, length: Train.carPitch(of: .c, real: true))
        XCTAssertGreaterThanOrEqual(stdCap, 20, "KLRT real depot standard tandem capacity \(stdCap) < 20")
        XCTAssertGreaterThanOrEqual(realCap, 20, "KLRT real depot real-length tandem capacity \(realCap) < 20")

        // Every platform lies inside Qianzhen Light Rail Depot (22.6065..22.6115 N, 120.3248..120.3268 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 22.6065...22.6115, lon: 120.3248...120.3268, label: "KLRT"
        )
    }

    func testShisizhangStandsOnItsRealTracksWithinFifteenMetres() throws {
        let bought = try Self.boughtOnce("shisizhang")
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "shisizhang", bought: bought, ownYards: { try Self.boughtOnce("shisizhang", onRealTracks: false) }
        )
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 15)
        XCTAssertEqual(bought.site.stablesFor, "大坪林")
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [663357087, 663361068, 663361069, 663361070, 663361071, 663361073, 663361072,
             500792132, 663361074, 663361075, 663361076, 663361077, 663361078, 663361085, 663357088]
        )

        // Every platform lies inside Shisizhang Depot (24.9827..24.9866 N, 121.5279..121.5322 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 24.9827...24.9866, lon: 121.5279...121.5322, label: "Shisizhang"
        )
    }

    func testThsrWuriStandsOnItsRealTracksWithinFifteenMetres() throws {
        let bought = try Self.boughtOnce("thsrWuri")
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "thsrWuri", bought: bought, ownYards: { try Self.boughtOnce("thsrWuri", onRealTracks: false) }
        )
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 10)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [500427294, 500427293, 500427292, 500427291, 88380577,
             500427290, 88380576, 500427301, 500427302, 500427303]
        )

        // Every platform lies inside THSR Wuri Depot railway land
        // (OSM landuse=railway way 88380574: 24.0902..24.0969 N, 120.6197..120.6309 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 24.0902...24.0969, lon: 120.6197...120.6309, label: "THSR Wuri"
        )
    }

    func testThsrYanchaoStandsOnItsRealTracksWithinFifteenMetres() throws {
        let bought = try Self.boughtOnce("thsrYanchao")
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "thsrYanchao", bought: bought, ownYards: { try Self.boughtOnce("thsrYanchao", onRealTracks: false) }
        )
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = bought.world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 6)
        XCTAssertEqual(
            Set(trace.berths.map(\.way)),
            [104823126, 104823099, 870561412, 870561411, 870561410, 870561409]
        )

        // Every platform lies inside THSR Yanchao Main Workshop (22.7600..22.7700 N, 120.3440..120.3500 E).
        try Self.assertPlatformsInsideBoxAndSpaced(
            platforms, in: bought, lat: 22.7600...22.7700, lon: 120.3440...120.3500, label: "THSR Yanchao"
        )
    }

    func testYilanDepotAndSuaoxinStandOnTheirRealTracksWithinFifteenMetres() throws {
        let yilan = try Self.boughtOnce("yilanDepot")
        let suaoxin = try Self.boughtOnce("yilanSuaoxin")
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "yilanDepot", bought: yilan, ownYards: { try Self.boughtOnce("yilanDepot", onRealTracks: false) }
        )
        try RealDepotOSMAlignmentTests.assertStandsOnItsRealTracks(
            "yilanSuaoxin", bought: suaoxin, ownYards: { try Self.boughtOnce("yilanSuaoxin", onRealTracks: false) }
        )

        let yilanPlatforms = yilan.world.network.platforms(of: yilan.depot)
        XCTAssertEqual(yilanPlatforms.count, 4)
        try Self.assertPlatformsInsideBoxAndSpaced(
            yilanPlatforms, in: yilan, lat: 24.7515...24.7586, lon: 121.7570...121.7602, label: "Yilan Depot"
        )

        let suaoxinPlatforms = suaoxin.world.network.platforms(of: suaoxin.depot)
        XCTAssertEqual(suaoxinPlatforms.count, 3)
        try Self.assertPlatformsInsideBoxAndSpaced(
            suaoxinPlatforms, in: suaoxin, lat: 24.6065...24.6110, lon: 121.8265...121.8305, label: "Su'aoxin Yard"
        )
    }

    func testTaiwanWaveE1DepotsStayBehindSwitchByDefault() throws {
        for (line, chinese) in [
            ("krtc:C", "輕軌機廠"),
            ("trtc:Y", "十四張機廠"),
            (RealBranchLine.yilanLine, "宜蘭機務分段"),
            (RealBranchLine.yilanLine, "蘇澳新調車場"),
        ] {
            XCTAssertTrue(RealLineDepotSite.onRealTracks.contains { $0.line == line && $0.chinese == chinese }, chinese)
            XCTAssertFalse(RealLineDepotSite.boughtOnRealTracks.contains { $0.line == line && $0.chinese == chinese }, chinese)
            // Decision 1858: with block sections and without.
            for blockSections in [true, false] {
                let defaultMatch = RealLineDepotSite.bought(with: line, onRealTracks: false, blockSections: blockSections).first { $0.chinese == chinese }
                XCTAssertNotNil(defaultMatch, "\(chinese) exists in default sites")
                XCTAssertNil(defaultMatch?.traced, "\(chinese) stays off by default")
                let switchedMatch = RealLineDepotSite.bought(with: line, onRealTracks: true, blockSections: blockSections).first { $0.chinese == chinese }
                XCTAssertNotNil(switchedMatch?.traced, "\(chinese) is traced with switch on")
            }
        }
    }

    /// Decision 2548: the High Speed Rail is bought with its three depots on
    /// their real tracks, the laying's switch on or off, each once: Yanchao's,
    /// which the line's own yards have no place for, too. Where the purchase
    /// falls back to the line's own yards they are the three of before.
    func testTheHighSpeedRailIsBoughtWithItsThreeRealDepotsOnce() {
        let line = ThsrSaleTests.id
        for onRealTracks in [false, true] {
            for blockSections in [true, false] {
                let sites = RealLineDepotSite.bought(with: line, onRealTracks: onRealTracks, blockSections: blockSections)
                XCTAssertEqual(sites.map(\.chinese), ["南港留置線", "烏日基地", "左營機廠", "燕巢總機廠"])
                XCTAssertEqual(sites.map(\.sidings), [10, 10, 21, 6])
                // Nangang's, past the line's end, is still the game's own.
                XCTAssertEqual(sites.map { $0.traced?.root }, [nil, 13619922440, 4920208447, 1209083585])
            }
        }
        XCTAssertEqual(RealLineDepotSite.sites(of: line).map(\.chinese), ["南港留置線", "烏日基地", "左營機廠"])
        // No other line is bought with a depot its own yards do not have.
        for other in Set(RealLineDepotSite.all.map(\.line)) where other != line {
            XCTAssertEqual(
                RealLineDepotSite.bought(with: other, onRealTracks: false).map(\.chinese), RealLineDepotSite.sites(of: other).map(\.chinese), other
            )
        }
    }

    /// Decision 2548: the line's four depots named in the game's three
    /// languages, as the stations they are laid as.
    func testTheHighSpeedRailsDepotsAreNamedInThreeLanguages() {
        let sites = RealLineDepotSite.bought(with: ThsrSaleTests.id, onRealTracks: false)
        XCTAssertEqual(sites.map { $0.name(in: .english) }, ["Nangang Sidings", "Wuri Depot", "Zuoying Depot", "Yanchao Main Workshop"])
        XCTAssertEqual(sites.map { $0.name(in: .traditionalChinese) }, ["南港留置線", "烏日基地", "左營機廠", "燕巢總機廠"])
        XCTAssertEqual(sites.map { $0.name(in: .japanese) }, ["南港留置線", "烏日車両基地", "左営車両基地", "燕巣総合工場"])
        XCTAssertTrue(sites.allSatisfy { $0.name(in: .english) == $0.english && $0.name(in: .traditionalChinese) == $0.chinese })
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
