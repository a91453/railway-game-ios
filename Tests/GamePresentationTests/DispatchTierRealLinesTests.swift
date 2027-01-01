import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1821: the dispatch tier (``GameWorld/dispatchTier(of:memo:)``)
/// of every line on sale of the five maps, each map's lines bought as the
/// game sells them. The tier is worked out from the track the game lays
/// and the timetable, never from which line it is, so this is where a
/// change to either that moves a line to another tier shows; a line a map
/// newly sells is red until it is listed here.
@MainActor
final class DispatchTierRealLinesTests: XCTestCase {
    private static let offers = TestBuildPool<Int, RealLineBundleOffer>()

    override class func tearDown() {
        MainActor.assumeIsolated {
            offers.end()
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// The tiers of every line on sale on `map`, each bundle the first a
    /// game buys, on the whole map and on flat ground: bought one after
    /// another, or on the real ground, they take a CI shard's whole time
    /// (Kansai's alone seven minutes), and neither the hills nor the lines
    /// beside it change a line's length or where it is single. A bundle
    /// that only finds its way after another is bought after it (`after`).
    /// Printed with what they were told by.
    private func tiers(_ map: RealLineDualGroundTests.Map, after: [String: String] = [:]) throws -> [String: DispatchTier] {
        let session = try RealLineDualGroundTests.game(map, flat: true, everything: true).kept()
        _ = session.realRailwayTraces
        let empty = session.world
        let emptyLaying = session.realLineLaying
        let bundles = session.realLineBundles
        let bundleIDs = bundles.map { $0.lines.map(\.id) }

        var indexOf: [String: Int] = [:]
        for (index, ids) in bundleIDs.enumerated() {
            for id in ids { indexOf[id] = index }
        }

        var direct: [Int] = []
        var waitingOn: [Int: [(index: Int, id: String)]] = [:]
        var fallback: [Int] = []
        for (index, ids) in bundleIDs.enumerated() {
            let prereqs = ids.compactMap { after[$0] }
            if prereqs.isEmpty {
                direct.append(index)
            } else if prereqs.count == 1, let prereqIndex = indexOf[prereqs[0]],
                      bundleIDs[prereqIndex].compactMap({ after[$0] }).isEmpty {
                waitingOn[prereqIndex, default: []].append((index, ids[0]))
            } else {
                fallback.append(index)
            }
        }

        // Start bundles that unblock dependents and heavier bundles first
        // so slow lines do not sit alone at the tail.
        let ordered = direct.sorted { lhs, rhs in
            let leftKey = (
                waitingOn[lhs] != nil ? 1 : 0,
                bundles[lhs].lines.contains { $0.trainType == .highSpeed } ? 1 : 0,
                bundles[lhs].lines.count,
                bundles[lhs].lines.reduce(0) { $0 + $1.stops.count }
            )
            let rightKey = (
                waitingOn[rhs] != nil ? 1 : 0,
                bundles[rhs].lines.contains { $0.trainType == .highSpeed } ? 1 : 0,
                bundles[rhs].lines.count,
                bundles[rhs].lines.reduce(0) { $0 + $1.stops.count }
            )
            return leftKey != rightKey ? leftKey > rightKey : lhs < rhs
        }

        var pending = Set<Int>()
        var baseWorld: [Int: GameWorld] = [:]
        var perBundle: [Int: (tiers: [String: DispatchTier], text: String)] = [:]

        defer { Self.offers.end() }
        for index in ordered {
            let bundle = bundles[index]
            pending.insert(index)
            Self.offers.start(index, ahead: false) { _ in emptyLaying.offer(for: bundle) }
        }

        while !pending.isEmpty {
            Self.offers.wait(forAnyOf: pending)
            for index in Array(pending) where Self.offers.isMade(index) {
                pending.remove(index)
                let offer = try Self.offers.take(index)
                let ids = bundleIDs[index]
                let id = ids[0]
                session.world = baseWorld.removeValue(forKey: index) ?? empty
                XCTAssertTrue(session.acquireRealLines(offer), "\(id): \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")")
                _ = session.kept()
                perBundle[index] = try tiersResult(map.rawValue, of: ids, in: session.world)

                if let dependents = waitingOn[index] {
                    let afterWorld = session.world
                    let afterLaying = session.realLineLaying
                    let afterBundles = session.realLineBundles
                    for dependent in dependents {
                        let depBundle = try XCTUnwrap(afterBundles.first { $0.lines.contains { $0.id == dependent.id } }, dependent.id)
                        baseWorld[dependent.index] = afterWorld
                        pending.insert(dependent.index)
                        Self.offers.start(dependent.index, ahead: false) { _ in afterLaying.offer(for: depBundle) }
                    }
                }
            }
        }

        for index in fallback {
            let ids = bundleIDs[index]
            session.world = empty
            for id in ids.compactMap({ after[$0] }) + [ids[0]] {
                let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, id)
                let offer = session.realLineBundleOffer(for: bundle)
                XCTAssertTrue(session.acquireRealLines(offer), "\(id): \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")")
                _ = session.kept()
            }
            perBundle[index] = try tiersResult(map.rawValue, of: ids, in: session.world)
        }

        session.world = empty
        _ = session.kept()

        var result: [String: DispatchTier] = [:]
        for index in bundles.indices {
            let entry = try XCTUnwrap(perBundle[index])
            FileHandle.standardError.write(Data(entry.text.utf8))
            result.merge(entry.tiers) { first, _ in first }
        }
        return result
    }

    private func tiersResult(_ name: String, of bought: [String], in world: GameWorld) throws -> (tiers: [String: DispatchTier], text: String) {
        var memo = GameWorld.PathMemo()
        var result: [String: DispatchTier] = [:]
        var text = ""
        for id in bought.sorted() {
            let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
            let tier = world.dispatchTier(of: line, memo: &memo)
            result[id] = tier
            text += "DISPATCH_TIER \(name) \(id) \(tier): "
            if let way = world.dispatchWay(of: line, memo: &memo) {
                let kilometres = { (units: Int64) in String(format: "%.2f", Double(units) / Double(WorldCoordinate.unitsPerMetre) / 1_000) }
                text += "\(line.stops.count) stops, \(kilometres(way.length)) km, \(kilometres(way.length / way.legs)) km apart, "
                    + "single \(way.single * 100 / max(way.length, 1))% (longest \(kilometres(way.longestSingle)) km), "
            } else {
                text += "no way, "
            }
            text += "\(world.isSparseAtPeak(line) ? "sparse" : "frequent")\(line.isHighSpeed ? ", high speed" : "")\(line.isRing ? ", ring" : "")\n"
        }
        return (result, text)
    }

    private func check(_ found: [String: DispatchTier], short: [String], mid: [String], long: [String], file: StaticString = #filePath, line: UInt = #line) {
        for (tier, ids) in [(DispatchTier.short, short), (.mid, mid), (.long, long)] {
            XCTAssertEqual(found.filter { $0.value == tier }.keys.sorted(), ids.sorted(), "\(tier)", file: file, line: line)
        }
    }

    func testHongKong() throws {
        check(try tiers(.hongKong),
              short: ["hkmtr:SIL"], mid: ["hkmtr:TCL", "hkmtr:EAL_LMC", "hkmtr:TKL_LHP", "hkmtr:DRL"], long: ["hkmtr:AEL"])
    }

    func testKyushu() throws {
        check(
            try tiers(.fukuoka, after: ["sanyoshinkansen:SY": "kyushushinkansen:KS"]),
            short: [
                "fksubway:K", "fksubway:H", "fksubway:N", "kumamotocity:A", "kumamotocity:B", "nagasakitram:1", "nagasakitram:3",
                "kagoshimatram:1", "kagoshimatram:2", "kitakyushumonorail:KM",
            ],
            mid: [],
            long: [
                "kyushushinkansen:KS", "kyushushinkansen:NK", "jrkyushu:RK", "jrkyushu:HH", "jrkyushu:NP", "jrkyushu:NS", "sanyoshinkansen:SY",
            ]
        )
    }

    func testKansai() throws {
        check(
            try tiers(.kansai),
            short: [
                "jrwest:O", "osakametro:M", "hankyu:HK", "jrwest:R", "hanshin:HS", "hanshin:HSN", "kintetsu:A", "keihan:KH", "keihan:KHN", "nankai:NK",
            ],
            mid: ["jrwest:A", "nankai:NKA"],
            long: ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:S", "jrwest:HRK"]
        )
    }

    func testRovaniemi() throws {
        check(try tiers(.rovaniemi), short: [], mid: [], long: ["vr:KJA", "vr:MUL"])
    }

    func testTaiwan() throws {
        check(
            try tiers(.taiwan),
            short: [
                "ntdlrt:V", "ntdlrt:VB", "ntalrt:K", "trtc:R_XBT", "trtc:G_XBT", "trtc:Y", "trtc:BR", "krtc:KR", "krtc:KO", "krtc:C", "tmrt:TG", "sanying:LB",
            ],
            mid: ["tymc:A", "tra:LIUJIA", "tra:SHALUN", RealBranchLine.yilanLine],
            long: [
                "afr:AFR_ALISHAN", RealBranchLine.taiwanHighSpeedRail, "tra:PINGXI", "tra:JIJI", "tra:NEIWAN", "tra:SHENAO",
                RealBranchLine.northLinkLine, RealBranchLine.taitungLine, RealBranchLine.southLinkLine, RealBranchLine.pingtungLine,
            ]
        )
    }
}
