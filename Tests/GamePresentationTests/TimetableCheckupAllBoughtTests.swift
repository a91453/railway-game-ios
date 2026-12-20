import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 844's later note (TIMETABLE-CHECKUP-ALL): the worlds
/// ``TimetableCheckupFullTests`` did not play. That class buys each line
/// with a timetable alone in a game; a line bought alone cannot show what
/// happens where two of a player's lines meet. So the lines on sale of a
/// map that **share a station** (and so track, platforms or a depot's
/// approach) are also bought together, under a new game's rules and the
/// realistic ones: on Taiwan the two Danhai light rails and the Liujia
/// and Neiwan lines (Zhuzhong), in Rovaniemi its two lines (also each
/// alone, which nothing played); Hong Kong's three on one track to the
/// airport are ``TimetableCheckupFullTests``'s. Lines that share nothing
/// are played alone only (owner, 2026-11-18: a whole map bought at once
/// costs a nightly job each and showed nothing a line alone does not).
/// Nightly and by hand (`TIMETABLE_CHECKUP=1`; ci.yml's timetable-checkup
/// jobs), each world's whole second day; `TIMETABLE_CHECKUP_ONLY=<name>`
/// plays one (`taiwan ntdlrt:V+ntdlrt:VB simple`,
/// `rovaniemi vr:KJA realistic`, ...).
///
/// Decision 862: those lines are now sold together, so the groups are
/// the game's own bundles (``GameSession/realLineBundles``), and each is
/// bought as a player buys it, in one purchase, in the order the game
/// lays it. The other order, and a line of a group alone, is what a game
/// saved before decision 862 may hold (one line bought then, the rest
/// since), still played, bought one line at a time.
///
/// A line added to a map that shares a station with another is played
/// with it without a change here, and `testEveryLineOnSaleIsPlayed`
/// (always run, a few seconds) is red when a map sells a line no world
/// buys alone, or has a group of lines sharing a station that no world
/// buys together.
@MainActor
final class TimetableCheckupAllBoughtTests: XCTestCase {
    private static let rules: [(String, NewGameRules)] = [("simple", .simple), ("realistic", .realistic)]

    /// The budgets of the lines bought together, one file a map in
    /// `CheckupBudgets/` (decision 910), as ``TimetableCheckupFullTests/budgets``.
    static let budgets = TimetableCheckupBudgets.allBought

    /// The lines on sale in `session` that share a station with another,
    /// in groups, each in the order it is laid, the groups sorted by
    /// their first line: the game's bundles of more than one line
    /// (decision 862; two lines are in one group when a stop of one has
    /// the name of a stop of the other, in the same railway system, or a
    /// third line joins them).
    static func sharingGroups(in session: GameSession) -> [[String]] {
        session.realLineBundles.filter { !$0.isSingle }.map { $0.lines.map(\.id) }.sorted { $0[0] < $1[0] }
    }

    /// Buys the bundle of `session` whose lines are `ids`, in one
    /// purchase, as a player does (decision 862).
    static func buyTogether(_ ids: [String], in session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws {
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == ids }, "\(ids) sold together", file: file, line: line)
        let offer = session.realLineBundleOffer(for: bundle)
        XCTAssertTrue(
            session.acquireRealLines(offer), "\(ids) not bought: \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")",
            file: file, line: line
        )
    }

    /// Buys the lines `ids` as a player does, in that order: each with
    /// the lines it is sold with (decision 862), or by itself (decision
    /// 1058: the Nanakuma Line, the Disneyland Resort Line), every one of
    /// them among `ids`.
    static func buyAsSold(_ ids: [String], in session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws {
        for id in ids where session.world.acquisition(of: id) == nil {
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, "\(id) on sale", file: file, line: line)
            XCTAssertTrue(Set(bundle.lines.map(\.id)).isSubset(of: Set(ids)), "\(id) is sold with \(bundle.lines.map(\.id))", file: file, line: line)
            let offer = session.realLineBundleOffer(for: bundle)
            XCTAssertTrue(
                session.acquireRealLines(offer), "\(bundle.lines.map(\.id)) not bought: \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")",
                file: file, line: line
            )
        }
    }

    // MARK: - The games

    private static func session(_ opened: GameWorld, rules: NewGameRules) throws -> GameSession {
        var world = opened
        var options = NewGameOptions()
        options.rules = rules
        options.apply(to: &world)
        try world.mapGround()
        return GameSession(world: world, language: .traditionalChinese)
    }

    /// A game on the whole of Taiwan, as the launcher starts it.
    static func wholeTaiwan(rules: NewGameRules) throws -> GameSession {
        let session = try session(GameWorld.newWholeTaiwanGame(balance: Money(1_000_000_000_000)), rules: rules)
        session.railways = try BundledRealData.railways()
        session.heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        return session
    }

    /// A game on Hong Kong's map, as the launcher starts it.
    static func hongKong(rules: NewGameRules) throws -> GameSession {
        let ground = try HongKongMapTests.ground()
        let session = try session(GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000)), rules: rules)
        session.railways = try HongKongRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// A game on Rovaniemi's map, as the launcher starts it.
    static func rovaniemi(rules: NewGameRules) throws -> GameSession {
        let ground = try RovaniemiRailwaysTests.ground()
        let session = try session(GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000)), rules: rules)
        session.railways = try RovaniemiRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// A game on Fukuoka's map, as the launcher starts it (FUKUOKA-OPEN).
    static func fukuoka(rules: NewGameRules, start: Int = 0) throws -> GameSession {
        let ground = try FukuokaRailwaysTests.ground()
        let session = try session(GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000), start: start), rules: rules)
        session.railways = try FukuokaRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// A game on Kansai's map, as the launcher starts it (decision 1693).
    static func kansai(rules: NewGameRules) throws -> GameSession {
        try KansaiRailwaysTests.kansai(balance: Money(1_000_000_000_000), rules: rules)
    }

    /// Decision 1693: the lines on sale on Kansai's map that
    /// ``TimetableCheckupFullTests`` cannot buy alone in a game round
    /// each (its log says "not played: ... is not on sale"): those sold
    /// only with other lines, or only on Kansai's own map. No night had
    /// played their days until `testKansaiLines`.
    static let kansaiNotAlone: Set<String> = [
        "hankyu:HK", "jrwest:A", "jrwest:HRK", "jrwest:R", "keihan:KH", "kintetsu:A", "nankai:NK", "tokaidoshinkansen:TK",
    ]

    /// The lines of Kansai's map ``TimetableCheckupFullTests`` buys alone
    /// (`CheckupBudgets/Kansai.swift`'s `kansaiFull`, and those with a
    /// budget of nothing).
    static let kansaiAlone: Set<String> = [
        "hanshin:HS", "hanshin:HSN", "jrwest:O", "jrwest:S", "keihan:KHN", "nankai:NKA", "osakametro:M", "sanyoshinkansen:SYK",
    ]

    /// The groups of lines Kansai's map sells in one purchase that hold a
    /// line of ``kansaiNotAlone``, each in the order it is laid, the
    /// groups sorted by their first line.
    static func kansaiGroups(in session: GameSession) -> [[String]] {
        session.realLineBundles.map { $0.lines.map(\.id) }.filter { !kansaiNotAlone.isDisjoint(with: $0) }.sorted { $0[0] < $1[0] }
    }

    /// Buys the lines on sale in `session` whose ids `wanted` holds (every
    /// one when `nil`), in the order of their ids, looking at the list
    /// again after each: a line sharing its first stations with one just
    /// bought is then sold from where they part.
    static func buy(_ wanted: Set<String>? = nil, in session: GameSession, file: StaticString = #filePath, line: UInt = #line) -> [String] {
        var bought: [String] = []
        var refused: Set<String> = []
        while let next = session.buyableRealLines.sorted(by: { $0.id < $1.id }).first(where: {
            !refused.contains($0.id) && (wanted?.contains($0.id) ?? true)
        }) {
            let offer = session.realLineOffer(for: next)
            if session.acquireRealLine(offer) {
                bought.append(next.id)
            } else {
                refused.insert(next.id)
                XCTFail("\(next.id) not bought: \(offer.problem ?? session.message?.text ?? "")", file: file, line: line)
            }
        }
        return bought
    }

    // MARK: - What is on sale against what is played

    /// The lines on sale of each map (the game's list) and the lines the
    /// checkup's single-line worlds buy: every line a player can buy is
    /// bought alone in a world of ``TimetableCheckupFullTests`` or here,
    /// and (by `buy(in:)` buying whatever is on sale) with the rest of
    /// its map. Red when a map sells a line the checkup does not know.
    func testEveryLineOnSaleIsPlayed() throws {
        let railways = try BundledRealData.railways()
        // What TimetableCheckupFullTests' three Taiwan and Hong Kong tests
        // buy alone, by the same rule they list them with.
        let taiwanAlone = Set(railways.metroRuns.keys.filter { !$0.hasPrefix("hkmtr:") && !$0.hasPrefix("vr:") && !$0.contains(" after ") })
            .union(railways.branchRuns.keys.map { "tra:\($0)" })
        let hongKongAlone = Set(try HongKongRailwaysTests.railways().metroRuns.keys.filter { $0.hasPrefix("hkmtr:") })
        let rovaniemiAlone: Set<String> = ["vr:KJA", "vr:MUL"]

        let taiwan = Set(try Self.wholeTaiwan(rules: .simple).buyableRealLines.map(\.id))
        let hongKong = Set(try Self.hongKong(rules: .simple).buyableRealLines.map(\.id))
        let rovaniemi = Set(try Self.rovaniemi(rules: .simple).buyableRealLines.map(\.id))
        let fukuoka = Set(try Self.fukuoka(rules: .simple).buyableRealLines.map(\.id))
        let text = "TIMETABLE_CHECKUP on sale: Taiwan \(taiwan.sorted()), Hong Kong \(hongKong.sorted()), Rovaniemi \(rovaniemi.sorted()), Fukuoka \(fukuoka.sorted())\n"
        FileHandle.standardError.write(Data(text.utf8))
        // Decision 993: the High Speed Rail is on sale only under the
        // realistic rules (block sections), so not in this simple list.
        XCTAssertEqual(taiwan.count, 25, "without the High Speed Rail (decision 993), with the Yilan Line (decision 1093), the Alishan Forest Railway (decision 1149), the North-Link Line (decision 1360), the Taitung Line (decision 1363), the Taichung Metro Green Line (decision 1607), the Kaohsiung Metro Orange Line (decision 1617), the South-Link Line (decision 1601) both metro lines of decision 1640 and the Pingtung Line (decision 1643)")
        XCTAssertFalse(taiwan.contains(RealBranchLine.taiwanHighSpeedRail))
        let realisticTaiwan = Set(try Self.wholeTaiwan(rules: .realistic).buyableRealLines.map(\.id))
        XCTAssertEqual(realisticTaiwan.subtracting(taiwan), [RealBranchLine.taiwanHighSpeedRail], "the High Speed Rail under the realistic rules")
        XCTAssertEqual(realisticTaiwan.subtracting(taiwanAlone), [], "Taiwan lines on sale no world buys alone")
        XCTAssertEqual(hongKong.count, 6)
        XCTAssertEqual(rovaniemi.count, 2)
        XCTAssertEqual(taiwan.subtracting(taiwanAlone), [], "Taiwan lines on sale no world buys alone")
        XCTAssertEqual(hongKong.subtracting(hongKongAlone), [], "Hong Kong lines on sale no world buys alone")
        XCTAssertEqual(rovaniemi.subtracting(rovaniemiAlone), [], "Rovaniemi lines on sale no world buys alone")
        // FUKUOKA-OPEN: Fukuoka's three lines share Hakata and
        // Nakasu-Kawabata, so they are only ever sold together (decision
        // 862, older than the map's opening: no save holds one alone);
        // `testFukuokaLines` plays them together. SHINKANSEN-SALE (decision
        // 975): the Kyushu Shinkansen, another system, is sold alone and
        // shares no track with them (its Hakata platforms stand on its
        // viaduct over the subway's), so `testFukuokaShinkansen` plays it
        // alone. Decision 998: so is the Nishi-Kyushu Shinkansen, a line of
        // its system sharing no station with it, `testNishiKyushuShinkansen`.
        // Decision 1028: and the Relay Kamome, JR Kyushu's conventional
        // line, another system again, `testRelayKamome`. Decision 1029:
        // and JR West's Sanyo Shinkansen, `testSanyoShinkansen`, on sale
        // only under the realistic rules, as the High Speed Rail. Decision
        // Decision 1082: unified 12-station Kyushu Shinkansen (`KS`), retiring
        // `KS2` and the temporary Kumamoto yard.
        // Decision 1041: and the Kumamoto City Tram's Lines A and B, sold
        // together (they share Kengunmachi to Karashimacho), which
        // `testKumamotoTram` plays together. Decision 1102: and the
        // Nagasaki tram's Routes 1 and 3, sold together (they share
        // Akasako to Nagasaki Station), which `testNagasakiTram` plays
        // together. Decision 1119: and the Kagoshima tram's Routes 1 and
        // 2, sold together (they share Kagoshima-ekimae to Takamibaba and
        // Kōrimoto), which `testKagoshimaTram` plays together. Decision
        // 1272: and the Kitakyushu Monorail, sold alone, whose whole day
        // under both rules `KitakyushuMonorailSaleTests` plays.
        XCTAssertEqual(fukuoka, ["fksubway:K", "fksubway:H", "fksubway:N", "kyushushinkansen:KS", "kyushushinkansen:NK", "jrkyushu:RK",
                                 "jrkyushu:HH", "jrkyushu:NP", "jrkyushu:NS", "kumamotocity:A", "kumamotocity:B", "nagasakitram:1", "nagasakitram:3",
                                 "kagoshimatram:1", "kagoshimatram:2", "kitakyushumonorail:KM"])
        let realisticFukuoka = Set(try Self.fukuoka(rules: .realistic).buyableRealLines.map(\.id))
        XCTAssertEqual(realisticFukuoka.subtracting(fukuoka), ["sanyoshinkansen:SY"], "the Sanyo Shinkansen under the realistic rules")
    }

    /// The groups of lines sharing a station on each map, and the worlds
    /// that buy each together: Taiwan's are bought as worked out
    /// (`testTaiwanLinesSharingAStation`), so only their number is pinned;
    /// Hong Kong's is ``TimetableCheckupFullTests``'s `hk TCL+AEL+DRL`,
    /// Rovaniemi's is `testRovaniemiEachLineAndBoth`'s.
    func testEveryGroupSharingAStationIsPlayed() throws {
        let taiwan = Self.sharingGroups(in: try Self.wholeTaiwan(rules: .simple))
        let hongKong = Self.sharingGroups(in: try Self.hongKong(rules: .simple))
        let rovaniemi = Self.sharingGroups(in: try Self.rovaniemi(rules: .simple))
        let fukuoka = Self.sharingGroups(in: try Self.fukuoka(rules: .simple))
        FileHandle.standardError.write(Data("TIMETABLE_CHECKUP sharing a station: Taiwan \(taiwan), Hong Kong \(hongKong), Rovaniemi \(rovaniemi), Fukuoka \(fukuoka)\n".utf8))
        XCTAssertEqual(taiwan, [["ntdlrt:V", "ntdlrt:VB"], ["tra:LIUJIA", "tra:NEIWAN"]])
        XCTAssertEqual(hongKong, [["hkmtr:TCL", "hkmtr:AEL"]], "TimetableCheckupFullTests plays hk TCL+AEL, and with the Disneyland Resort Line after and before (decision 1058)")
        XCTAssertEqual(rovaniemi, [["vr:KJA", "vr:MUL"]])
        XCTAssertEqual(fukuoka.map(Set.init), [["fksubway:K", "fksubway:H"], ["jrkyushu:NP", "jrkyushu:NS"],
                                                ["kagoshimatram:1", "kagoshimatram:2"],
                                                ["kumamotocity:A", "kumamotocity:B"], ["nagasakitram:1", "nagasakitram:3"]],
                       "testFukuokaLines, testNippoLine (decision 1147), testKumamotoTram, testNagasakiTram and testKagoshimaTram play them")
    }

    /// Decision 1693: every line on sale on Kansai's map has its whole
    /// day played: alone (``kansaiAlone``, ``TimetableCheckupFullTests``)
    /// or with the lines it is sold with (`testKansaiLines`). Red when
    /// the map sells a line neither knows.
    func testEveryKansaiLineOnSaleIsPlayed() throws {
        for (label, rules) in Self.rules {
            let session = try Self.kansai(rules: rules)
            let onSale = Set(session.realLineBundles.flatMap { $0.lines.map(\.id) })
            let groups = Self.kansaiGroups(in: session)
            FileHandle.standardError.write(Data("TIMETABLE_CHECKUP Kansai \(label): on sale \(onSale.sorted()), played together \(groups)\n".utf8))
            XCTAssertEqual(onSale.subtracting(groups.flatMap { $0 }).subtracting(Self.kansaiAlone), [], "Kansai lines on sale no world plays (\(label))")
            // The Tokaido Shinkansen and the Haruka are sold under the
            // realistic rules only.
            XCTAssertEqual(Self.kansaiNotAlone.subtracting(onSale).subtracting(rules == .simple ? ["jrwest:HRK", "tokaidoshinkansen:TK"] : []), [], "no longer on sale (\(label))")
        }
    }

    // MARK: - The whole days

    private func wanted(_ name: String) -> Bool {
        let environment = ProcessInfo.processInfo.environment
        if let only = environment["TIMETABLE_CHECKUP_ONLY"] { return only == name }
        if let rules = environment["TIMETABLE_CHECKUP_RULES"] { return name.hasSuffix(" \(rules)") }
        return true
    }

    private func full() throws {
        guard ProcessInfo.processInfo.environment["TIMETABLE_CHECKUP"] != nil else {
            throw XCTSkip("Set TIMETABLE_CHECKUP=1 for every map's lines bought together (decision 844; nightly in ci.yml).")
        }
    }

    private func check(_ name: String, _ world: @autoclosure () throws -> GameWorld) throws {
        guard wanted(name) else { return }
        try TimetableCheckupWorlds.check(name, try world(), day: 1, budget: Self.budgets[name] ?? .init())
    }

    /// Taiwan's lines on sale that share a station, each group bought in
    /// a game round its first line: together, as it is sold (decision
    /// 862), and the other way round one line at a time, as a game saved
    /// before it may have them (the second line bought is laid beside the
    /// first, or sold from where they part: decisions 400, 493, 848).
    func testTaiwanLinesSharingAStation() throws {
        try full()
        let groups = Self.sharingGroups(in: try Self.wholeTaiwan(rules: .simple))
        XCTAssertFalse(groups.isEmpty)
        for group in groups {
            for (ids, together) in [(group, true), (Array(group.reversed()), false)] {
                for (label, rules) in Self.rules {
                    let name = "taiwan \(ids.joined(separator: "+")) \(label)"
                    try check(name, {
                        let round = ids[0].hasPrefix("tra:") ? String(ids[0].dropFirst(4)) : ids[0]
                        let session = try RealLineAcquisitionTests.game(round: round, side: 1 << 21, heights: true, rules: rules)
                        if together {
                            try Self.buyTogether(ids, in: session)
                        } else {
                            for id in ids { XCTAssertEqual(Self.buy([id], in: session), [id], name) }
                        }
                        return session.world
                    }())
                }
            }
        }
    }

    /// Rovaniemi's lines each alone and both, under both rules
    /// (``TimetableCheckupFullTests/testRovaniemiLines`` plays the two
    /// together under the rules a world has before a new game's are set):
    /// together as they are sold (decision 862); the other order and each
    /// alone as a game saved before it may have them.
    func testRovaniemiEachLineAndBoth() throws {
        try full()
        for (label, rules) in Self.rules {
            for ids in [["vr:KJA"], ["vr:MUL"], ["vr:KJA", "vr:MUL"], ["vr:MUL", "vr:KJA"]] {
                let name = "rovaniemi \(ids.joined(separator: "+")) \(label)"
                try check(name, {
                    let session = try Self.rovaniemi(rules: rules)
                    if ids == ["vr:KJA", "vr:MUL"] {
                        try Self.buyTogether(ids, in: session)
                    } else {
                        for id in ids { XCTAssertEqual(Self.buy([id], in: session), [id], name) }
                    }
                    return session.world
                }())
            }
        }
    }

    /// FUKUOKA-OPEN: Fukuoka's three subway lines, bought as a player
    /// buys them, under both rules.
    /// Decision 1058: the Kuko and Hakozaki Lines are sold together (the
    /// real Hakozaki Line's trains run on to Meinohama) and the Nanakuma
    /// Line, which only meets the Kuko Line at Hakata, by itself: the two
    /// alone, the Nanakuma Line alone, and the three with it bought last
    /// (the world the three sold together were) and first.
    func testFukuokaLines() throws {
        try full()
        let pair = Self.sharingGroups(in: try Self.fukuoka(rules: .simple)).first ?? []
        XCTAssertEqual(pair, ["fksubway:K", "fksubway:H"])
        let alone = "fksubway:N"
        for (label, rules) in Self.rules {
            for ids in [pair, [alone], pair + [alone], [alone] + pair] {
                let name = "fukuoka \(ids.joined(separator: "+")) \(label)"
                try check(name, {
                    let session = try Self.fukuoka(rules: rules)
                    try Self.buyAsSold(ids, in: session)
                    return session.world
                }())
            }
        }
    }

    /// Decision 1693: the lines of Kansai's map no game round one line
    /// can buy (``kansaiNotAlone``), each with the lines it is sold with,
    /// bought in one purchase on Kansai's own map as a player buys them,
    /// under both rules (the Shinkansen lines under the realistic ones
    /// only, as they are sold).
    func testKansaiLines() throws {
        try full()
        for (label, rules) in Self.rules {
            let groups = Self.kansaiGroups(in: try Self.kansai(rules: rules))
            XCTAssertFalse(groups.isEmpty)
            for ids in groups {
                let name = "kansai \(ids.joined(separator: "+")) \(label)"
                try check(name, {
                    let session = try Self.kansai(rules: rules)
                    try Self.buyTogether(ids, in: session)
                    return session.world
                }())
            }
        }
    }

    /// SHINKANSEN-SALE (decision 975) & decision 1082
    /// (KYUSHU-SHINKANSEN-KAGOSHIMA): the unified 12-station Kyushu Shinkansen
    /// (`KS`, Hakata to Kagoshima-Chuo), sold on its own on Japan's map,
    /// bought from a new game's land in the north-west, under both rules.
    func testFukuokaShinkansen() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka kyushushinkansen:KS \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules)
                try Self.buyTogether(["kyushushinkansen:KS"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 998: the Nishi-Kyushu Shinkansen bought alone, from a game
    /// begun round Nagasaki.
    func testNishiKyushuShinkansen() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka kyushushinkansen:NK \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules, start: 3)
                try Self.buyTogether(["kyushushinkansen:NK"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1028: the Relay Kamome bought alone, from a new game's
    /// land in the north-west.
    func testRelayKamome() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka jrkyushu:RK \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules)
                try Self.buyTogether(["jrkyushu:RK"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1144: the Hohi Line bought alone, from a new game begun
    /// round Kumamoto.
    func testHohiLine() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka jrkyushu:HH \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules, start: 2)
                try Self.buyTogether(["jrkyushu:HH"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1147: the Nippo Line's two lines, bought together from a
    /// new game begun round Oita.
    func testNippoLine() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka jrkyushu:NP+NS \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules, start: NippoLineTests.oita)
                try Self.buyTogether([NippoLineTests.north, NippoLineTests.south], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1041: the Kumamoto City Tram's Lines A and B, bought
    /// together from a new game begun round Kumamoto, under both rules.
    func testKumamotoTram() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka kumamotocity:A+B \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules, start: 2)
                try Self.buyTogether(["kumamotocity:A", "kumamotocity:B"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1102: the Nagasaki Electric Tramway's Routes 1 and 3,
    /// bought together from a new game begun round Nagasaki, under both
    /// rules.
    func testNagasakiTram() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka nagasakitram:1+3 \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules, start: 3)
                try Self.buyTogether(["nagasakitram:1", "nagasakitram:3"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1119: the Kagoshima City Tram's Routes 1 and 2, bought
    /// together from a new game begun round Kagoshima, under both rules.
    func testKagoshimaTram() throws {
        try full()
        for (label, rules) in Self.rules {
            let name = "fukuoka kagoshimatram:1+2 \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules, start: KagoshimaTramTests.kagoshima)
                try Self.buyTogether(["kagoshimatram:1", "kagoshimatram:2"], in: session)
                return session.world
            }())
        }
    }

    /// Decision 1029: the Sanyo Shinkansen, from a new game's land in the
    /// north-west; SANYO-HAKATA-SHARED (decision 1032) & decision 1082,
    /// bought after the unified Kyushu Shinkansen, whose track at Hakata
    /// it runs onto, the two lines played together.
    func testSanyoShinkansen() throws {
        try full()
        for (label, rules) in Self.rules where rules == .realistic {
            let name = "fukuoka kyushushinkansen:KS+sanyoshinkansen:SY \(label)"
            try check(name, {
                let session = try Self.fukuoka(rules: rules)
                try Self.buyTogether(["kyushushinkansen:KS"], in: session)
                try Self.buyTogether(["sanyoshinkansen:SY"], in: session)
                return session.world
            }())
        }
    }
}
