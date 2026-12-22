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
    /// The tiers of the lines on sale in `sessions`, games on one map begun
    /// in different places: each game buys, in turn, every bundle on sale
    /// that no game before it bought and that its land reaches, those of
    /// `first` before the others. Printed with what they were told by.
    private func tiers(_ name: String, first: [String] = [], in sessions: [() throws -> GameSession]) throws -> [String: DispatchTier] {
        var result: [String: DispatchTier] = [:]
        var onSale: Set<String> = []
        for open in sessions {
            let session = try open()
            var asked: Set<String> = Set(result.keys)
            var bought: [String] = []
            let bundle = { (ids: [String]?) in
                session.realLineBundles.first { bundle in
                    !bundle.lines.contains { asked.contains($0.id) } && (ids.map { ids in bundle.lines.contains { ids.contains($0.id) } } ?? true)
                }
            }
            while let bundle = first.lazy.compactMap({ bundle([$0]) }).first ?? bundle(nil) {
                asked.formUnion(bundle.lines.map(\.id))
                if session.acquireRealLines(session.realLineBundleOffer(for: bundle)) { bought += bundle.lines.map(\.id) }
            }
            onSale.formUnion(asked)
            try result.merge(tiers(name, of: bought, in: session.world)) { first, _ in first }
        }
        XCTAssertEqual(onSale.subtracting(result.keys), [], "on sale and not bought in any of the games")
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
        check(try tiers("hongkong", in: [{ try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic) }]),
              short: ["hkmtr:SIL"], mid: ["hkmtr:TCL", "hkmtr:EAL_LMC", "hkmtr:TKL_LHP", "hkmtr:DRL"], long: ["hkmtr:AEL"])
    }

    func testKyushu() throws {
        check(
            // Round Fukuoka, Kumamoto, Nagasaki, Oita and Kagoshima, as the
            // checkup buys them. The Sanyo Shinkansen only finds its way
            // into Hakata right after the Kyushu Shinkansen, whose track it
            // runs onto; what those two leave no room for, the second game
            // round Fukuoka buys.
            try tiers("fukuoka", first: ["kyushushinkansen:KS", "sanyoshinkansen:SY"], in: [0, 0, 2, 3, NippoLineTests.oita, KagoshimaTramTests.kagoshima].map { start in
                { try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic, start: start) }
            }),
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
            try tiers("kansai", in: [{ try TimetableCheckupAllBoughtTests.kansai(rules: .realistic) }]),
            short: [
                "jrwest:O", "osakametro:M", "hankyu:HK", "jrwest:R", "hanshin:HS", "hanshin:HSN", "kintetsu:A", "keihan:KH", "keihan:KHN", "nankai:NK",
            ],
            mid: ["jrwest:A", "nankai:NKA"],
            long: ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:S", "jrwest:HRK"]
        )
    }

    func testRovaniemi() throws {
        check(try tiers("rovaniemi", in: [{ try TimetableCheckupAllBoughtTests.rovaniemi(rules: .realistic) }]), short: [], mid: [], long: ["vr:KJA", "vr:MUL"])
    }

    func testTaiwan() throws {
        check(
            try tiers("taiwan", in: [{ try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic) }]),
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
