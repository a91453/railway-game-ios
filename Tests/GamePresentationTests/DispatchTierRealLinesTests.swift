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
    /// The tiers of every line on sale on `map`, each bundle the first a
    /// game buys, on the whole map and on flat ground: bought one after
    /// another, or on the real ground, they take a CI shard's whole time
    /// (Kansai's alone seven minutes), and neither the hills nor the lines
    /// beside it change a line's length or where it is single. A bundle
    /// that only finds its way after another is bought after it (`after`).
    /// Printed with what they were told by.
    private func tiers(_ map: RealLineDualGroundTests.Map, after: [String: String] = [:]) throws -> [String: DispatchTier] {
        let session = try RealLineDualGroundTests.game(map, flat: true, everything: true)
        let empty = session.world
        var result: [String: DispatchTier] = [:]
        for ids in session.realLineBundles.map({ $0.lines.map(\.id) }) {
            session.world = empty
            for id in ids.compactMap({ after[$0] }) + [ids[0]] {
                let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, id)
                let offer = session.realLineBundleOffer(for: bundle)
                XCTAssertTrue(session.acquireRealLines(offer), "\(id): \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")")
            }
            try result.merge(tiers(map.rawValue, of: ids, in: session.world)) { first, _ in first }
        }
        return result
    }

    private func tiers(_ name: String, of bought: [String], in world: GameWorld) throws -> [String: DispatchTier] {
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
        FileHandle.standardError.write(Data(text.utf8))
        return result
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
