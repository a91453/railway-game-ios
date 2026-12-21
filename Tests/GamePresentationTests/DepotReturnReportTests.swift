import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 535 (PR W): how the lines with runs and depots fare, run only
/// when asked (`DEPOT_RETURN_REPORT=1`, some minutes in a release build;
/// `DEPOT_RETURN_ONLY=<name>` for one (wenhu, tymc, tymc-old, tymc-rebuilt, danhai, ankeng, ankeng-added, sanying, fukuoka,
/// tra, hsr), `DEPOT_RETURN_SIMPLE=1` with traffic control off,
/// and `DEPOT_RETURN_CONTROLLED=1` as well to keep it on). Each is played from where it opens or is bought
/// for 51 hours, minute by minute (HEALTH-110: `DEPOT_RETURN_FAST=1` at the
/// top speed instead, ten minutes a tick, as a player at fast forward
/// plays), and says how many of its second day's
/// runs were not sent out, how many empty runs went into a depot and came
/// out of one, about how far the empty runs drove, the most trains in a
/// deadlock and the most trains that stood at an end station at once. The
/// numbers are in the decision. Decision 681: and how many empty runs went
/// between two stations, neither a depot (the trains decision 666 moves
/// out of the way), with the most one train made in a row; seen once a
/// tick, so at the top speed some are missed. HEALTH-110 added every line on sale and
/// the other demos (`danhai-blue`, `xinbeitou`, `xiaobitan`, `pingxi`,
/// `jiji`, `neiwan`, `shenao`, `liujia`, `shalun`, `demo`, `realworld`;
/// HEALTH-112 `maokong`; HEALTH-114 `ferry-tamsui`, `ferry-gushan`; HEALTH-119 `klrt`),
/// the second day's late trips, and where and when the most trains stood
/// deadlocked; a line without runs or depots reports only those. Decision
/// 735: and the most trains stranded at once (``GameWorld/strandedTrains()``),
/// standing half an hour past their departure with no way asked for.
/// DEADLOCK-HK (decision 816): Hong Kong's South Island and Tung Chung
/// Lines under the realistic rules (`hk-sil-tcl`; by name only `hk-sil`,
/// `hk-tcl`, `hk-airport` and `hk`, see ``testHongKong()``), lines with
/// runs and no depot; `DEPOT_RETURN_SPEED=x60` plays at that speed.
@MainActor
final class DepotReturnReportTests: XCTestCase {
    private func wanted(_ name: String) throws {
        guard ProcessInfo.processInfo.environment["DEPOT_RETURN_REPORT"] != nil else {
            throw XCTSkip("Set DEPOT_RETURN_REPORT=1 to measure the depots (decision 535).")
        }
        if let only = ProcessInfo.processInfo.environment["DEPOT_RETURN_ONLY"], only != name {
            throw XCTSkip("Only \(only).")
        }
    }

    /// Skips unless asked for one of `names`.
    private func wanted(_ name: String, or other: String) throws {
        if (try? wanted(name)) == nil { try wanted(other) }
    }

    func testTheWenhuLine() throws {
        try wanted("wenhu")
        try report("wenhu", Self.resumed() ?? Self.peopled("trtc:BR") ?? Self.bought("trtc:BR"))
    }

    /// Decision 556: the Taoyuan Airport MRT, on a map wide enough for it.
    func testTheTaoyuanAirportLine() throws {
        try wanted("tymc")
        try report("tymc", Self.resumed() ?? Self.peopled("tymc:A") ?? Self.bought("tymc:A", side: 1 << 22))
    }

    /// THSR-SALE (decision 993): the High Speed Rail bought, on a map as
    /// long as Taiwan, its depots past Nangang and Zuoying.
    func testTheHighSpeedRail() throws {
        try wanted("thsr")
        try report("thsr", Self.resumed() ?? Self.bought(ThsrSaleTests.id, side: 1 << 25, balance: Money(1_000_000_000_000)))
    }

    /// Decision 1112: the Taiwan Railway's Yilan Line (decision 1093), on
    /// the map the timetable checkup buys it in.
    func testTheYilanLine() throws {
        try wanted("yilan")
        try report("yilan", Self.resumed() ?? Self.bought(RealBranchLine.yilanLine, side: 1 << 23, balance: Money(1_000_000_000_000)))
    }

    /// HEALTH-119: the Kaohsiung Circular Light Rail (decision 612), a ring.
    func testTheKaohsiungLightRail() throws {
        try wanted("klrt")
        try report("klrt", Self.resumed() ?? Self.bought("krtc:C"))
    }

    /// Decision 1675: any real line on sale by its id, in the game the
    /// timetable checkup buys it in (``TimetableCheckupWorlds/taiwan(_:rules:)``:
    /// `DEPOT_RETURN_ONLY=line DEPOT_RETURN_LINE=hanshin:HS`; with
    /// `DEPOT_RETURN_MAP=fukuoka`, on the Kyushu map, as the checkup's
    /// `testFukuokaShinkansen` buys the Kyushu Shinkansen; with
    /// `DEPOT_RETURN_MAP=kansai`, on Kansai's, decision 1711), so a line the
    /// checkup shows late can be watched minute by minute
    /// (`DEPOT_RETURN_WATCH`) without a test of its own.
    func testARealLineByItsID() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_ONLY"] == "line" else { throw XCTSkip("Set DEPOT_RETURN_ONLY=line and DEPOT_RETURN_LINE=<real line id>.") }
        try wanted("line")
        let id = try XCTUnwrap(environment["DEPOT_RETURN_LINE"], "Set DEPOT_RETURN_LINE=<real line id>.")
        let rules: NewGameRules = environment["DEPOT_RETURN_SIMPLE"] != nil ? .simple : .realistic
        try report(id, Self.resumed() ?? {
            // Decision 1711: on Kansai's own map, with the lines it is
            // sold with, as `testKansaiLines` buys it.
            if environment["DEPOT_RETURN_MAP"] == "kansai" {
                let session = try TimetableCheckupAllBoughtTests.kansai(rules: rules)
                // Decision 1730: and the depots on their real tracks there.
                session.depotsOnRealTracks = environment["DEPOT_RETURN_REAL_DEPOTS"] != nil
                let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, "\(id) on sale")
                try TimetableCheckupAllBoughtTests.buyTogether(bundle.lines.map(\.id), in: session)
                return session.world
            }
            guard environment["DEPOT_RETURN_MAP"] == "fukuoka" else { return try TimetableCheckupWorlds.taiwan(id, rules: rules) }
            let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: rules)
            session.depotsOnRealTracks = environment["DEPOT_RETURN_REAL_DEPOTS"] != nil
            try TimetableCheckupAllBoughtTests.buyTogether([id], in: session)
            return session.world
        }())
    }

    func testTheGreenMountainLine() throws {
        try wanted("danhai")
        try report("danhai", Self.bought("ntdlrt:V"))
    }

    func testTheAnkengLRT() throws {
        try wanted("ankeng")
        try report("ankeng", Self.bought("ntalrt:K"))
    }

    /// Decision 557: the Ankeng LRT bought as it was before its depot came
    /// with it, run a day, the depot then added from the line's panel at
    /// two in the morning; played 51 hours from there.
    func testTheAnkengLRTWithItsDepotAdded() throws {
        try wanted("ankeng-added")
        let simple = ProcessInfo.processInfo.environment["DEPOT_RETURN_SIMPLE"] != nil
        let (session, id) = try RealLineDepotAdditionTests.ankengBoughtWithoutItsDepot(rules: simple ? .simple : .realistic)
        // A day of the old line; the depot added at two in the morning.
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
            try world.advance(ticks: 26 * 60)
            return ""
        })
        session.selectLine(id)
        XCTAssertTrue(session.addRealDepot(try XCTUnwrap(session.selectedLineRealDepotOffer)), session.message?.text ?? "")
        try report("ankeng-added", session.world)
    }

    /// Decision 605 (continued): the Taoyuan Airport MRT bought as it was
    /// before its expresses came, run a day, and at two in the morning
    /// left as it is (`tymc-old`) or rebuilt from the line's panel
    /// (`tymc-rebuilt`); played 51 hours from there.
    func testTheTaoyuanAirportLineBoughtBefore() throws {
        try wanted("tymc-old")
        let simple = ProcessInfo.processInfo.environment["DEPOT_RETURN_SIMPLE"] != nil
        let (session, _) = try Self.taoyuanAirportBoughtBefore(simple: simple)
        try report("tymc-old", session.world)
    }

    func testTheTaoyuanAirportLineRebuilt() throws {
        try wanted("tymc-rebuilt")
        // The world after the rebuild, saved by `DEPOT_RETURN_SAVE`.
        if let world = try Self.resumed() {
            try report("tymc-rebuilt", world)
            return
        }
        let simple = ProcessInfo.processInfo.environment["DEPOT_RETURN_SIMPLE"] != nil
        let (session, id) = try Self.taoyuanAirportBoughtBefore(simple: simple)
        session.selectLine(id)
        // Decision 652: as a player would, ten minutes at a time until the
        // rebuild can be built now (at most two days): after the last
        // train, with no train's way over the stretch rebuilt. Decision 654:
        // the first night's trains are berthed in the depots even where an
        // empty run stopped on the line holds a berth's way, so it is built
        // at two in the morning (it waited for the third day's 01:10).
        for _ in 0..<288 where session.selectedLineRealRebuildOffer.map({ $0.rebuild == nil || $0.waitsForTheLastTrain }) ?? true {
            XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
                try world.advance(ticks: 10)
                return ""
            })
        }
        print("DEPOT_RETURN tymc-rebuilt: rebuilt at \(session.world.clock.now.seconds / 60) min")
        XCTAssertTrue(session.rebuildRealLine(try XCTUnwrap(session.selectedLineRealRebuildOffer)), session.message?.text ?? "")
        try report("tymc-rebuilt", session.world)
    }

    /// HEALTH-135: Rovaniemi's lines (decision 789), each bought on its
    /// own in a game of that map as the launcher starts it, before the map
    /// opens. `DEPOT_RETURN_SIMPLE` only turns traffic control off here.
    func testRovaniemiKemijarvi() throws {
        try wanted("rovaniemi-kja")
        try report("rovaniemi-kja", Self.rovaniemiBought("vr:KJA"))
    }

    func testRovaniemiMuurola() throws {
        try wanted("rovaniemi-mul")
        try report("rovaniemi-mul", Self.rovaniemiBought("vr:MUL"))
    }

    /// HEALTH-136: both of Rovaniemi's lines bought in one game, the
    /// Kemijärvi line first (the order decision 809 opened).
    func testRovaniemiBothLines() throws {
        try wanted("rovaniemi-both")
        try report("rovaniemi-both", Self.rovaniemiBought("vr:KJA", "vr:MUL"))
    }

    private static func rovaniemiBought(_ ids: String...) throws -> GameWorld {
        let session = try RovaniemiRailwaysTests.rovaniemi()
        for id in ids {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
            let offer = session.realLineOffer(for: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
        }
        return session.world
    }

    /// DEADLOCK-HK (decision 816): Hong Kong's map as the launcher starts
    /// it, under the realistic rules (the simple ones with
    /// `DEPOT_RETURN_SIMPLE`), with lines of the MTR bought as the game
    /// opens: the South Island Line and the Tung Chung Line
    /// (`hk-sil-tcl`), whose trains ended the first night with more at one
    /// end than it has tracks. Only when named: each alone (`hk-sil`,
    /// `hk-tcl`), the three lines of one track to the airport
    /// (`hk-airport`: the Airport Express, the Tung Chung Line and the
    /// Disneyland Resort Line), or the lines `DEPOT_RETURN_HK` names
    /// (`hk`: `DEPOT_RETURN_HK=SIL,TCL`; every line on sale without it).
    func testHongKong() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_REPORT"] != nil else {
            throw XCTSkip("Set DEPOT_RETURN_REPORT=1 to measure the depots (decision 535).")
        }
        let worlds: [String: [String]] = [
            "hk-sil": ["SIL"], "hk-tcl": ["TCL"], "hk-sil-tcl": ["SIL", "TCL"], "hk-airport": ["TCL", "AEL", "DRL"],
            "hk": (environment["DEPOT_RETURN_HK"] ?? "all").split(separator: ",").map(String.init),
        ]
        let name = environment["DEPOT_RETURN_ONLY"] ?? "hk-sil-tcl"
        guard let lines = worlds[name] else { throw XCTSkip("Only \(name).") }
        try report(name, Self.resumed() ?? Self.hongKongBought(lines))
    }

    /// Decision 898: Fukuoka's three lines, sold together, the Nanakuma
    /// Line with its depot at Hashimoto (`fukuoka`; only when named).
    func testFukuoka() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_REPORT"] != nil, environment["DEPOT_RETURN_ONLY"] == "fukuoka" else {
            throw XCTSkip("Set DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=fukuoka to measure Fukuoka's depot (decision 898).")
        }
        try report("fukuoka", Self.resumed() ?? {
            let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: environment["DEPOT_RETURN_SIMPLE"] != nil ? .simple : .realistic)
            try TimetableCheckupAllBoughtTests.buyAsSold(["fksubway:K", "fksubway:H", "fksubway:N"], in: session)
            return session.world
        }())
    }

    /// Decision 1041: the Kumamoto City Tram's Lines A and B, bought
    /// together from the land round Kumamoto, with the Ōe and
    /// Kami-Kumamoto depots (`kumamoto`; only when named).
    func testKumamotoTram() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_REPORT"] != nil, environment["DEPOT_RETURN_ONLY"] == "kumamoto" else {
            throw XCTSkip("Set DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=kumamoto to measure the Kumamoto City Tram's depots (decision 1041).")
        }
        try report("kumamoto", Self.resumed() ?? {
            let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: environment["DEPOT_RETURN_SIMPLE"] != nil ? .simple : .realistic, start: 2)
            try TimetableCheckupAllBoughtTests.buyTogether(["kumamotocity:A", "kumamotocity:B"], in: session)
            return session.world
        }())
    }

    /// Decision 1119: the Kagoshima City Tram's Routes 1 and 2, bought
    /// together in a game round Kagoshima, with their depots past Taniyama
    /// and beside Shinden.
    func testKagoshimaTram() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_REPORT"] != nil, environment["DEPOT_RETURN_ONLY"] == "kagoshima" else {
            throw XCTSkip("Set DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=kagoshima to measure the Kagoshima City Tram's depots (decision 1119).")
        }
        try report("kagoshima", Self.resumed() ?? {
            let session = try TimetableCheckupAllBoughtTests.fukuoka(
                rules: environment["DEPOT_RETURN_SIMPLE"] != nil ? .simple : .realistic, start: KagoshimaTramTests.kagoshima
            )
            try TimetableCheckupAllBoughtTests.buyTogether(["kagoshimatram:1", "kagoshimatram:2"], in: session)
            return session.world
        }())
    }

    /// Decision 1125: the Kyushu Shinkansen, then the Sanyo Shinkansen with
    /// its through trains to Kumamoto, as the checkup's
    /// `testSanyoShinkansen` buys them (`sanyo`; only when named).
    func testSanyoShinkansen() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_REPORT"] != nil, environment["DEPOT_RETURN_ONLY"] == "sanyo" else {
            throw XCTSkip("Set DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=sanyo to measure the Kyushu and Sanyo Shinkansen together (decision 1125).")
        }
        try report("sanyo", Self.resumed() ?? {
            let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic)
            session.depotsOnRealTracks = environment["DEPOT_RETURN_REAL_DEPOTS"] != nil
            try TimetableCheckupAllBoughtTests.buyTogether(["kyushushinkansen:KS"], in: session)
            try TimetableCheckupAllBoughtTests.buyTogether(["sanyoshinkansen:SY"], in: session)
            return session.world
        }())
    }

    static func hongKongBought(_ ids: [String], rules: NewGameRules? = nil, sharingCorridors: Bool = true) throws -> GameWorld {
        let simple = ProcessInfo.processInfo.environment["DEPOT_RETURN_SIMPLE"] != nil
        let ground = try HongKongMapTests.ground()
        var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000))
        var options = NewGameOptions()
        options.rules = rules ?? (simple ? .simple : .realistic)
        options.apply(to: &world)
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        // Decisions 1281 and 1289: lines laid onto the track they run on,
        // as the game lays them; each on its own where asked.
        session.sharesCorridors = sharingCorridors
        session.railways = try HongKongRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        let wanted = ids == ["all"] ? session.buyableRealLines.map(\.id).sorted() : ids.map { "hkmtr:\($0)" }
        for id in wanted {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) is not on sale")
            let offer = session.realLineOffer(for: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
        }
        return session.world
    }

    /// The old line's first day, to two in the morning of the next.
    private static func taoyuanAirportBoughtBefore(simple: Bool) throws -> (session: GameSession, line: LineID) {
        let (session, id) = try RealLineRebuildTests.boughtAsBefore(rules: simple ? .simple : .realistic)
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
            try world.advance(ticks: 26 * 60)
            return ""
        })
        return (session, id)
    }

    func testTheSanyingLine() throws {
        try wanted("sanying")
        try report("sanying", Self.bought("sanying:LB"))
    }

    func testTheBlueCoastLine() throws {
        try wanted("danhai-blue")
        try report("danhai-blue", Self.bought("ntdlrt:VB"))
    }

    func testTheXinbeitouBranch() throws {
        try wanted("xinbeitou")
        try report("xinbeitou", Self.bought("trtc:R_XBT"))
    }

    func testTheXiaobitanBranch() throws {
        try wanted("xiaobitan")
        try report("xiaobitan", Self.bought("trtc:G_XBT"))
    }

    /// The Taiwan Railway branch lines on sale (decision 315).
    func testTheBranchLines() throws {
        for network in ["PINGXI", "JIJI", "NEIWAN", "SHENAO", "LIUJIA", "SHALUN"] {
            let name = network.lowercased()
            guard (try? wanted(name)) != nil else { continue }
            try report(name, Self.bought("tra:\(network)"))
        }
    }

    func testTheDemo() throws {
        try wanted("demo")
        try report("demo", DemoWorld.make(in: .english))
    }

    func testTheRealWorldDemo() throws {
        try wanted("realworld")
        let railways = try BundledRealData.railways()
        let resources = BundledRealData.directory.deletingLastPathComponent()
        let heights = try HeightGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_heights.dat")))
        let water = try WaterGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_water.json")))
        let frame = RealWorldFrame(anchor: RealWorldDemo.anchor, bounds: GameWorld.newGameBounds)
        try report("realworld", RealWorldDemo.make(
            in: .english, railways: railways, water: water.cells(frame: frame, bounds: GameWorld.newGameBounds),
            steep: water.steepCells(frame: frame, bounds: GameWorld.newGameBounds), heights: heights
        ))
    }

    /// HEALTH-112: the Maokong Gondola demo (decision 574) as the
    /// screenshot scene makes it, a new game of Muzha with the gondola
    /// laid; it has no trains, so besides the usual report each day's
    /// riders and whether it stood still.
    func testTheMaokongDemo() throws {
        try wanted("maokong")
        let place = try XCTUnwrap(ScreenshotScene.maokong.place)
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude))
        var world = GameWorld.newGame(anchor: anchor)
        let stops = try XCTUnwrap(RealCableway.maokong.stops(in: world))
        _ = try world.createCableway(stops: stops, legMetres: RealCableway.maokong.legMetres, meetsNear: RealCableway.maokong.meetsNear(in: world))
        let played = try report("maokong", world)
        for cableway in played.cableways {
            let days = cableway.days.map { "day \($0.day) \($0.riders) riders\($0.closed ? " closed" : "")" }
            FileHandle.standardError.write(Data("DEPOT_RETURN maokong cableway \(cableway.id.rawValue): \(days.joined(separator: ", "))\n".utf8))
        }
        XCTAssertEqual(played.cableways.count, 1)
    }

    /// HEALTH-114: the two real ferries (decision 585) as the ferry mode
    /// lays them with its defaults (a boat every 15 minutes, two boats) on
    /// a new game where the screenshot scene stands, with the app's water;
    /// each day's riders and whether no boat sailed.
    func testTheFerries() throws {
        try wanted("ferry-tamsui", or: "ferry-gushan")
        let resources = BundledRealData.directory.deletingLastPathComponent()
        let grid = try WaterGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_water.json")))
        for (name, ferry, scene) in [("ferry-tamsui", RealFerry.tamsuiBali, ScreenshotScene.tamsuiFerry),
                                     ("ferry-gushan", RealFerry.gushanCijin, ScreenshotScene.gushanFerry)] {
            guard (try? wanted(name)) != nil else { continue }
            let place = try XCTUnwrap(scene.place)
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude))
            let frame = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
            var world = GameWorld.newGame(anchor: anchor, water: grid.cells(frame: frame, bounds: GameWorld.newGameBounds),
                                          steep: grid.steepCells(frame: frame, bounds: GameWorld.newGameBounds))
            let piers = try XCTUnwrap(ferry.piers(in: world), "\(name): no shore by a pier")
            _ = try world.createFerryRoute(piers: piers, legMetres: ferry.legMetres, service: .every(minutes: 15), boats: 2)
            let played = try report(name, world)
            for route in played.ferryRoutes {
                let days = route.days.map { "day \($0.day) \($0.riders) riders\($0.closed ? " closed" : "")" }
                FileHandle.standardError.write(Data("DEPOT_RETURN \(name) ferry \(route.id.rawValue): \(days.joined(separator: ", "))\n".utf8))
            }
            XCTAssertEqual(played.ferryRoutes.count, 1)
        }
    }

    func testTheTRADemo() throws {
        try wanted("tra")
        try report("tra", TRADemoTests.opened.get())
    }

    func testTheHighSpeedDemo() throws {
        try wanted("hsr")
        try report("hsr", HighSpeedDemoTests.opened.get())
    }

    /// A game round real line `id` with it bought, under realistic rules
    /// (simple with `DEPOT_RETURN_SIMPLE`), or under `rules`.
    static func bought(_ id: String, rules: NewGameRules? = nil, side: Int64 = 1 << 21, balance: Money = Money(100_000_000_000)) throws -> GameWorld {
        let simple = ProcessInfo.processInfo.environment["DEPOT_RETURN_SIMPLE"] != nil
        // The Taiwan Railway branch lines are found by their network alone.
        let round = id.hasPrefix("tra:") ? String(id.dropFirst(4)) : id
        let session = try RealLineAcquisitionTests.game(round: round, balance: balance, side: side, heights: true, rules: rules ?? (simple ? .simple : .realistic))
        guard let line = session.buyableRealLines.first(where: { $0.id == id }) else {
            throw XCTSkip("\(id) is not on sale")
        }
        // Decision 1694: `DEPOT_RETURN_REAL_DEPOTS=1` lays the depots that
        // have a site on their real tracks there.
        session.depotsOnRealTracks = ProcessInfo.processInfo.environment["DEPOT_RETURN_REAL_DEPOTS"] != nil
        let offer = session.realLineOffer(for: line)
        XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
        return session.world
    }

    /// HEALTH-126: `DEPOT_RETURN_PEOPLED=1` measures the Wenhu line or the
    /// Taoyuan Airport MRT in the game `AirportReportTests` plays instead:
    /// the map's people, places and airports, so the trains carry riders
    /// (the game ``bought(_:rules:side:)`` opens has next to no one to ride
    /// them: the Wenhu line took NT$24,945 in fares a day in it);
    /// `DEPOT_RETURN_NO_AIRPORTS=1` takes the airports out of it.
    static func peopled(_ id: String) throws -> GameWorld? {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DEPOT_RETURN_PEOPLED"] != nil else { return nil }
        var world = try AirportReportTests.bought(
            id, data: RealWorldData.load(pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file), rules: environment["DEPOT_RETURN_SIMPLE"] != nil ? .simple : .realistic
        )
        if environment["DEPOT_RETURN_NO_AIRPORTS"] != nil { world.setAirports([]) }
        return world
    }

    /// Decision 602: `DEPOT_RETURN_FROM=<file>` plays on from a world
    /// `DEPOT_RETURN_SAVE` wrote (`DEPOT_RETURN_SAVE_AT=<clock seconds>`),
    /// to `DEPOT_RETURN_UNTIL=<clock seconds>`, so a deadlock an hour into
    /// the second day is a command of minutes (diagnosing-bugs).
    static func resumed() throws -> GameWorld? {
        guard let path = ProcessInfo.processInfo.environment["DEPOT_RETURN_FROM"] else { return nil }
        return try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: URL(fileURLWithPath: path))).world
    }

    /// Decision 1693: `DEPOT_RETURN_TRIPS=1` adds what the counted day's
    /// trips in service took against their timetable, a line each (the
    /// trip log, decision 223): how late they left their first call, how
    /// much longer than the timetable they took from there to their last,
    /// that for each call between, and how late they came in; then the
    /// game's own time for each leg (the median of the trains that drove
    /// it, wheels rolling to standing) and for each call (arriving to
    /// leaving) beside it. A timetable is the game's own when the second
    /// number is nought: `DEPOT_RETURN_TRIPS=legs` lists every leg.
    static func tripTimes(of world: GameWorld, onDay counted: Int64, label: String) -> String {
        func median(_ values: [Int64]) -> Int64 { values.isEmpty ? 0 : values.sorted()[values.count / 2] }
        func spread(_ values: [Int64]) -> String {
            let sorted = values.sorted()
            guard let least = sorted.first, let most = sorted.last else { return "none" }
            return "\(least)/\(median(sorted))/\(most) s"
        }
        var text = ""
        for line in world.lines.sorted(by: { $0.id.rawValue < $1.id.rawValue }) {
            let trips = world.tripLog.filter {
                $0.line == line.id && !$0.isDeadhead && !$0.isInterrupted && $0.arrival != nil
                    && $0.scheduledDeparture.seconds / GameTime.secondsPerDay == counted
            }
            guard !trips.isEmpty else { continue }
            var leftLate: [Int64] = [], longer: [Int64] = [], aCall: [Int64] = [], cameLate: [Int64] = []
            var legs: [[StationID]: [Int64]] = [:], dwells: [StationID: [Int64]] = [:]
            for trip in trips {
                guard let left = trip.departure, let arrival = trip.arrival else { continue }
                leftLate.append(left.seconds - trip.scheduledDeparture.seconds)
                let more = (arrival.seconds - left.seconds) - (trip.scheduledArrival.seconds - trip.scheduledDeparture.seconds)
                longer.append(more)
                if trip.calls.count > 2 { aCall.append(more / Int64(trip.calls.count - 2)) }
                cameLate.append(arrival.seconds - trip.scheduledArrival.seconds)
                for (from, to) in zip(trip.calls, trip.calls.dropFirst()) {
                    guard let leaves = from.departure else { continue }
                    legs[[from.station, to.station], default: []].append(to.arrival.seconds - leaves.seconds)
                    if let goes = to.departure, to.station != trip.to { dwells[to.station, default: []].append(goes.seconds - to.arrival.seconds) }
                }
            }
            text += "DEPOT_RETURN \(label) trips of \(line.name): \(trips.count); left late \(spread(leftLate)); longer than the timetable \(spread(longer)), "
            text += "a call between \(spread(aCall)); came in late \(spread(cameLate)) (least/median/most); "
            text += "a call takes \(spread(dwells.values.map(median)))\n"
            guard ProcessInfo.processInfo.environment["DEPOT_RETURN_TRIPS"] == "legs" else { continue }
            // The trips that came in two minutes late or more, by when
            // they were due out: where a day's lateness begins.
            let behind = trips.filter { ($0.arrival?.seconds ?? 0) - $0.scheduledArrival.seconds >= 120 }.sorted { $0.scheduledDeparture < $1.scheduledDeparture }
            for trip in behind.prefix(40) {
                let due = trip.scheduledDeparture.seconds % GameTime.secondsPerDay
                let names = [trip.from, trip.to].map { world.station(id: $0)?.name ?? "?" }
                text += "DEPOT_RETURN \(label) behind: \(String(format: "%02d:%02d:%02d", due / 3_600, due % 3_600 / 60, due % 60)) \(names[0]) to \(names[1]), "
                text += "left \((trip.departure?.seconds ?? 0) - trip.scheduledDeparture.seconds) s late, came in \((trip.arrival?.seconds ?? 0) - trip.scheduledArrival.seconds) s late\n"
            }
            for (pair, seconds) in legs.sorted(by: { ($0.key[0].rawValue, $0.key[1].rawValue) < ($1.key[0].rawValue, $1.key[1].rawValue) }) {
                let names = pair.map { world.station(id: $0)?.name ?? "?" }
                text += "DEPOT_RETURN \(label) leg \(names[0]) to \(names[1]): \(spread(seconds)) of \(seconds.count); the call at \(names[1]) \(spread(dwells[pair[1]] ?? []))\n"
            }
        }
        return text
    }

    @discardableResult
    private func report(_ name: String, _ opened: GameWorld) throws -> GameWorld {
        var world = opened
        // The demos open under traffic control; with DEPOT_RETURN_SIMPLE
        // they play without, as the bought lines then do.
        // Decision 549: `DEPOT_RETURN_CONTROLLED=1` keeps it on under
        // simple rules too, as a new game has it.
        let environment = ProcessInfo.processInfo.environment
        if environment["DEPOT_RETURN_SIMPLE"] != nil, environment["DEPOT_RETURN_CONTROLLED"] == nil { try world.setTrafficControl(false) }
        // Decision 618: the high-speed demo opens with realistic operation
        // off; `DEPOT_RETURN_REALISTIC=1` turns it on. (Traffic control
        // cannot be turned on with its sets out on the line;
        // `TrafficControlTimingReportTests` measures it on.)
        if environment["DEPOT_RETURN_REALISTIC"] != nil { world.setRealisticOperation(true) }
        // HEALTH-110: a minute a tick, or ten at the top speed.
        let fast = environment["DEPOT_RETURN_FAST"] != nil
        world.setSpeed(fast ? .fast : .normal)
        // DEADLOCK-HK: `DEPOT_RETURN_SPEED=x60` (a ``GameSpeed``) plays at
        // that speed instead, six seconds a tick as a player watching at
        // 60× plays; the samples are then that speed's ticks.
        let speed = environment["DEPOT_RETURN_SPEED"].flatMap(GameSpeed.init(rawValue:))
        if let speed { world.setSpeed(speed) }
        let label = "\(name)\(fast ? " fast" : "")\(speed.map { " \($0.rawValue)" } ?? "")"
        let started = Date()
        var into: Set<String> = [], outOf: Set<String> = []
        // The empty runs' length: what each had still to go, along the
        // edges ahead of it, when first seen.
        var empty: [String: Int64] = [:]
        // Decision 681: the empty runs between two stations, neither a
        // depot of the line: the trains decision 666 moves out of the way.
        // How many, and the most one train made in a row (with no service
        // and no depot between them), with when and where.
        var madeWay = 0
        var row: [TrainID: (count: Int, since: Int64, calls: [StationID])] = [:]
        var longestRow: (train: String, count: Int, since: Int64, until: Int64, calls: [StationID])?
        var standing: [StationID: Int] = [:]
        var deadlocked = 0
        var deadlockedWhere = ""
        // HEALTH-110: the samples (minutes, or ten-minute ticks) with any
        // train deadlocked, to tell one cleared at once from one that stays.
        var deadlockedSamples = 0
        var lastStuck: [TrainID] = []
        // Decision 735: the trains standing with no way asked for
        // (``GameWorld/strandedTrains()``), which no deadlock names: the
        // most at once, where first, and the samples with any.
        var stranded = 0
        var strandedWhere = ""
        var strandedSamples = 0
        var lastStranded: [TrainID] = []
        var dumpedStuck = false
        let timetabled = world.lines.filter(\.hasRuns)
        let lines = timetabled.filter { !$0.depots.isEmpty }
        let ends = Set(lines.flatMap { [$0.stops.first, $0.stops.last].compactMap(\.self) })
        let start = world.clock.now.seconds
        // The day counted is the one before the day 51 hours on, as before;
        // played on until its runs past midnight have had their last chance
        // (decision 547's `RunsNotSent`).
        // TYMC-A12A13: `DEPOT_RETURN_DAY=<n>` counts game day n instead,
        // for a world resumed from `DEPOT_RETURN_FROM` part way through it.
        let counted = environment["DEPOT_RETURN_DAY"].flatMap { Int64($0) } ?? (start + 51 * 3_600) / GameTime.secondsPerDay - 1
        let until = environment["DEPOT_RETURN_UNTIL"].flatMap { Int64($0) }
        let end = until ?? max(start + 51 * 3_600, RunsNotSent.closed(day: counted, of: timetabled))
        var saveAt = environment["DEPOT_RETURN_SAVE_AT"].flatMap { Int64($0) }
        func clock(_ seconds: Int64) -> String {
            let minutes = seconds % GameTime.secondsPerDay / 60
            return String(format: "day %d %02d:%02d", seconds / GameTime.secondsPerDay, minutes / 60, minutes % 60)
        }
        var hour = start / 3_600
        // WENHU-LATE: `DEPOT_RETURN_LATE=1` counts the counted day's late
        // trips by the hour and the station where each ended (the trains
        // standing at their trip's last call as the count went up), so two
        // builds tell where the extra late trips are. A minute a tick only.
        let byHour = environment["DEPOT_RETURN_LATE"] != nil
        func lateOnCountedDay(_ world: GameWorld) -> Int64 {
            world.lines.reduce(0) { sum, line in sum + (world.lineDays(line.id).first { $0.day == counted }?.tally.lateTrips ?? 0) + ((world.clock.now.seconds - 1) / GameTime.secondsPerDay == counted ? world.lineAccounts?.records(of: line.id)?.pending.lateTrips ?? 0 : 0) }
        }
        var lateSoFar: Int64 = 0
        var lateBy: [String: Int] = [:]
        var sentRuns: Set<String> = []
        // Decision 1322 (HEALTH-168): `DEPOT_RETURN_ATTRIBUTION=1` adds the
        // counted day's ledger line by line (``RunAttribution``): the runs
        // not sent and the late trips each with its run's index, its train
        // and where it lost the time, against the line's accounts; `=all`
        // also the empty runs with what the dispatcher saw, what kept each
        // late trip, and the sets' day. A minute a tick only.
        // `DEPOT_RETURN_ATTRIBUTION_RUNS=<real line>=小倉@11:45,13;…` tells
        // the dispatcher's view of those runs (by first station and time,
        // or by index) minute by minute, as it changes.
        // The observer only reads: the checksum is the same with it.
        var attribution = environment["DEPOT_RETURN_ATTRIBUTION"] != nil ? RunAttribution(counted: counted, world: world) : nil
        let watchedRuns = RunAttribution.watched(environment["DEPOT_RETURN_ATTRIBUTION_RUNS"], day: counted, in: world)
        var lastView: [Int: String] = [:]
        while world.clock.now.seconds < end {
            if let at = saveAt, world.clock.now.seconds >= at, let path = environment["DEPOT_RETURN_SAVE"] {
                try JSONEncoder().encode(SavedGame(world: world)).write(to: URL(fileURLWithPath: path))
                FileHandle.standardError.write(Data("DEPOT_RETURN \(label) saved \(clock(world.clock.now.seconds)) to \(path)\n".utf8))
                saveAt = nil
            }
            let before = attribution == nil ? nil : world
            try world.advance(ticks: 1)
            if let before { attribution?.observe(world, before: before) }
            for (place, watched) in watchedRuns.enumerated() {
                guard let line = world.line(id: watched.line), let view = RunAttribution.readiness(of: watched.run, on: line, day: counted, in: world),
                      lastView[place] != view else { continue }
                lastView[place] = view
                FileHandle.standardError.write(Data("ATTRIBUTION watch \(line.name) run \(watched.run) at \(RunAttribution.clock(world.clock.now.seconds)): \(view)\n".utf8))
            }
            let stuck = world.deadlockedTrains()
            if !stuck.isEmpty { deadlockedSamples += 1 }
            // `DEPOT_RETURN_EPISODES=1`: each deadlock as it begins and ends.
            if environment["DEPOT_RETURN_EPISODES"] != nil, Set(stuck) != Set(lastStuck) {
                let names = stuck.compactMap { id -> String? in
                    guard let train = world.train(id: id) else { return nil }
                    let at = world.stationsStoppedAt(by: id).compactMap { world.station(id: $0)?.name }.joined(separator: "/")
                    return "\(train.name) at \(at.isEmpty ? "line" : at)"
                }
                FileHandle.standardError.write(Data("DEPOT_RETURN \(label) deadlock \(clock(world.clock.now.seconds)): \(names.isEmpty ? "cleared" : names.joined(separator: "; "))\n".utf8))
            }
            // `DEPOT_RETURN_STUCK_MIN=n`: the first deadlock of n trains or
            // more (each one with `DEPOT_RETURN_STUCK_ALL`): where each
            // stands, where it is bound, the way it wants and its timetable.
            if let least = Int(environment["DEPOT_RETURN_STUCK_MIN"] ?? ""), stuck.count >= least, !dumpedStuck || environment["DEPOT_RETURN_STUCK_ALL"] != nil, Set(stuck) != Set(lastStuck) {
                dumpedStuck = true
                var memo = GameWorld.DirectionMemo()
                let requests = world.deadlock(memo: &memo)
                func name(_ id: StationID) -> String { world.station(id: id)?.name ?? "?" }
                func hm(_ seconds: Int64) -> String { String(format: "%02d:%02d", seconds % GameTime.secondsPerDay / 3_600, seconds % 3_600 / 60) }
                var text = "DEPOT_RETURN \(label) stuck \(clock(world.clock.now.seconds)) \(requests.count)\n"
                let waits = Dictionary(world.routeWaits().map { ($0.train, $0) }, uniquingKeysWith: { a, _ in a })
                for id in requests.keys.sorted() {
                    guard let request = requests[id], let train = world.train(id: id) else { continue }
                    // DEADLOCK-D2: whom it waits for and what that train
                    // does, when its departure fell due, whether its leg
                    // names platforms (decision 740) and whether any
                    // platform of the station would take it now.
                    if let wait = waits[id], let holder = world.train(id: wait.holder) {
                        let holderAt = world.stationsStoppedAt(by: holder.id).map(name).joined(separator: "/")
                        let holderEdge: String = if case .onEdge(let t, let o)? = holder.position { "\(t.edge)\(t.direction == .forward ? "+" : "-")@\(o)" } else { "-" }
                        let due = world.departureDue(of: train).map { hm($0.seconds) + String(format: ":%02d", $0.seconds % 60) } ?? "-"
                        let listed = world.listedDepartures(of: request.candidate, memo: &memo.paths) != nil
                        var any = "-"
                        if request.departs { if case .granted = world.takingAnyDeparture(request.candidate, memo: &memo) { any = "granted" } else { any = "held" } }
                        var dispatch = GameWorld.DispatchMemo()
                        text += "    \(train.name) waits for \(holder.name) on \(holderEdge) (\(holderAt.isEmpty ? "line" : holderAt)) exec \(String(describing: holder.execution).prefix(40)) dead \(holder.isDeadheading) spare \(world.isSpare(holder, memo: &dispatch)) rate \(holder.movement.rate); due \(due) listed \(listed) any \(any) following \(world.isFollowing(train, memo: &memo))\n"
                    }
                    let to: String = if case .travellingToStop(let s, _)? = request.candidate.execution { name(request.candidate.timetable[s].station) } else { "-" }
                    let edge: String = if case .onEdge(let t, let o)? = train.position { "\(t.edge)\(t.direction == .forward ? "+" : "-")@\(o)" } else { "-" }
                    let at = world.stationsStoppedAt(by: id).map(name).joined(separator: "/")
                    text += "  \(train.name) on \(edge) (\(at.isEmpty ? "line" : at)) departs \(request.departs) dead \(train.isDeadheading) exec \(String(describing: train.execution).prefix(50)) to \(to) via \(request.candidate.movement.edges.dropFirst(request.candidate.movement.cursor).prefix(12).map { "\($0)" }.joined(separator: ",")) timetable \(train.timetable.map { "\(name($0.station))@\(hm($0.departure.seconds))" }.joined(separator: " ").prefix(220))\n"
                }
                FileHandle.standardError.write(Data(text.utf8))
            }
            lastStuck = stuck
            let standingStranded = world.strandedTrains()
            if !standingStranded.isEmpty { strandedSamples += 1 }
            if standingStranded.count > stranded || (environment["DEPOT_RETURN_EPISODES"] != nil && standingStranded != lastStranded) {
                let places = standingStranded.compactMap { id -> String? in
                    guard let train = world.train(id: id) else { return nil }
                    let at = world.stationsStoppedAt(by: id).compactMap { world.station(id: $0)?.name }.joined(separator: "/")
                    return "\(train.name) at \(at.isEmpty ? "line" : at)"
                }
                if standingStranded.count > stranded {
                    stranded = standingStranded.count
                    strandedWhere = "\(clock(world.clock.now.seconds)): \(places.joined(separator: "; "))"
                }
                // `DEPOT_RETURN_EPISODES=1`: each as it begins and ends.
                if environment["DEPOT_RETURN_EPISODES"] != nil, standingStranded != lastStranded {
                    FileHandle.standardError.write(Data("DEPOT_RETURN \(label) stranded \(clock(world.clock.now.seconds)): \(places.isEmpty ? "cleared" : places.joined(separator: "; "))\n".utf8))
                }
            }
            lastStranded = standingStranded
            // TYMC-A12A13: `DEPOT_RETURN_WATCH=<from>-<to>` (clock seconds):
            // each train at a station whose name has `DEPOT_RETURN_WATCH_AT`
            // in it, what it does, where it stands and whom it waits for.
            if let window = environment["DEPOT_RETURN_WATCH"]?.split(separator: "-").compactMap({ Int64($0) }), window.count == 2,
               (window[0]...window[1]).contains(world.clock.now.seconds) {
                let key = environment["DEPOT_RETURN_WATCH_AT"] ?? "航廈"
                let waits = Dictionary(world.routeWaits().map { ($0.train, $0) }, uniquingKeysWith: { a, _ in a })
                var text = "DEPOT_RETURN \(label) watch \(clock(world.clock.now.seconds))\n"
                for train in world.trains {
                    let at = world.stationsStoppedAt(by: train.id).compactMap { world.station(id: $0)?.name }
                    let next = train.timetable.first { $0.arrival > world.clock.now }.flatMap { world.station(id: $0.station)?.name } ?? "-"
                    let named = (environment["DEPOT_RETURN_WATCH_TRAINS"] ?? "").split(separator: ",").contains { train.name.hasSuffix(" \($0)") }
                    guard named || at.contains(where: { $0.contains(key) }) || (train.execution != nil && next.contains(key)) else { continue }
                    let edge: String = if case .onEdge(let t, let o)? = train.position { "\(t.edge)\(t.direction == .forward ? "+" : "-")@\(o)" } else { "-" }
                    var wait = waits[train.id].map { "waits for \(world.train(id: $0.holder)?.name ?? "?") on \($0.contested.prefix(2))" } ?? "no wait"
                    // Decision 1112: a departure kept by a rule, not by track
                    // (decision 562's cut-off), waits for no route.
                    var memo = GameWorld.DirectionMemo()
                    if let departing = world.departureRequest(of: train, memo: &memo) {
                        if case .held(let by) = world.reservingDeparture(departing, memo: &memo) { wait += " departure held by \(world.train(id: by)?.name ?? "?")" }
                        if let cut = world.followerCutOff(by: departing, memo: &memo) { wait += " cutting off \(world.train(id: cut)?.name ?? "?")" }
                    }
                    // Decision 1693: a train standing with nothing to do, and
                    // what keeps it out of the depot: not one too many there,
                    // no way in, or its way in taken by another train.
                    if train.execution == nil, let line = world.lines.first(where: { $0.trains.contains(train.id) }), line.hasRuns,
                       let index = world.trains.firstIndex(where: { $0.id == train.id }), !world.isInDepot(train, of: line) {
                        var dispatch = GameWorld.DispatchMemo()
                        if !world.runDepotEntryCandidates(of: line, memo: &dispatch).contains(index) {
                            wait += " not sent into a depot"
                        } else if let entry = world.runDepotEntry(of: line, index: index, memo: &dispatch) {
                            if let leaving = entry.leaving, case .held(let by) = world.reservingDeparture(leaving, memo: &dispatch.directions) {
                                wait += " way into the depot held by \(world.train(id: by)?.name ?? "?")"
                            }
                        } else {
                            wait += " no way into a depot"
                        }
                    }
                    let tt = train.timetable.map { "\(world.station(id: $0.station)?.name ?? "?")@\(clock($0.departure.seconds).suffix(5))" }.joined(separator: " ")
                    let ends = train.timetable.first.flatMap { world.station(id: $0.station)?.name } ?? "-"
                    let last = train.timetable.last.flatMap { world.station(id: $0.station)?.name } ?? "-"
                    text += "  \(train.name) on \(edge) at \(at.joined(separator: "/")) exec \(String(describing: train.execution).prefix(40)) dead \(train.isDeadheading) tt \(ends)->\(last) next \(next) \(wait) edges \(train.movement.edges.dropFirst(train.movement.cursor).prefix(8).map { "\($0)" }.joined(separator: ",")) timetable \(tt.prefix(400))\n"
                }
                FileHandle.standardError.write(Data(text.utf8))
            }
            if byHour, world.clock.now.seconds / GameTime.secondsPerDay == counted || world.clock.now.seconds / GameTime.secondsPerDay == counted + 1 {
                let lateNow = lateOnCountedDay(world)
                if lateNow > lateSoFar {
                    let now = world.clock.now.seconds
                    let ended = world.trains.compactMap { train -> String? in
                        guard let last = train.timetable.last, now - last.arrival.seconds > 300,
                              world.stationsStoppedAt(by: train.id).contains(last.station) else { return nil }
                        return "\(world.station(id: last.station)?.name ?? "?") \((now - last.arrival.seconds) / 60) min"
                    }
                    let at = ended.isEmpty ? "?" : ended.joined(separator: ", ")
                    let key = String(format: "%02d ", now % GameTime.secondsPerDay / 3_600) + (ended.first.map { String($0.split(separator: " ").first ?? "?") } ?? "?")
                    lateBy[key, default: 0] += Int(lateNow - lateSoFar)
                    FileHandle.standardError.write(Data("DEPOT_RETURN \(label) late \(clock(now)) +\(lateNow - lateSoFar): \(at)\n".utf8))
                    lateSoFar = lateNow
                }
            }
            if stuck.count > deadlocked {
                deadlocked = stuck.count
                let places = stuck.compactMap { id -> String? in
                    guard let train = world.train(id: id) else { return nil }
                    let at = world.stationsStoppedAt(by: id).compactMap { world.station(id: $0)?.name }
                    if !at.isEmpty { return "\(train.name) at \(at.joined(separator: "/"))" }
                    let next = train.timetable.first { $0.arrival > world.clock.now }.flatMap { world.station(id: $0.station)?.name }
                    return "\(train.name) toward \(next ?? "?")"
                }
                deadlockedWhere = "\(clock(world.clock.now.seconds)): \(places.joined(separator: "; "))"
            }
            if world.clock.now.seconds / 3_600 >= hour + 6 {
                hour = world.clock.now.seconds / 3_600
                FileHandle.standardError.write(Data("DEPOT_RETURN \(label) hour \(hour - start / 3_600): deadlocked now \(stuck.count), \(String(format: "%.0f", Date().timeIntervalSince(started))) s\n".utf8))
            }
            // THSR-SALE: `DEPOT_RETURN_RUNS=1`: each service as it is sent
            // out, from where and when, to where, and which train.
            if environment["DEPOT_RETURN_RUNS"] != nil {
                for line in lines {
                    for id in line.trains {
                        guard let train = world.train(id: id), !train.isDeadheading, train.execution != nil,
                              let first = train.timetable.first, let last = train.timetable.last else { continue }
                        let key = "\(id.rawValue) \(first.departure.seconds)"
                        guard sentRuns.insert(key).inserted else { continue }
                        let names = [first.station, last.station].map { world.station(id: $0)?.name ?? "?" }
                        FileHandle.standardError.write(Data("DEPOT_RETURN \(label) run \(clock(world.clock.now.seconds)): \(train.name) \(names[0])@\(clock(first.departure.seconds).suffix(5)) to \(names[1])@\(clock(last.arrival.seconds).suffix(5))\n".utf8))
                    }
                }
            }
            for line in lines {
                for id in line.trains {
                    guard let train = world.train(id: id), train.isDeadheading,
                          let first = train.timetable.first, let last = train.timetable.last else {
                        // A service ends a row of empty runs made to make way.
                        if world.train(id: id)?.execution != nil { row[id] = nil }
                        continue
                    }
                    let key = "\(id.rawValue) \(first.departure.seconds)"
                    let aside = !line.depots.contains(first.station) && !line.depots.contains(last.station)
                    if !aside { row[id] = nil }
                    if empty[key] == nil, aside {
                        madeWay += 1
                        var made = row[id] ?? (0, world.clock.now.seconds, [first.station])
                        made.count += 1
                        made.calls.append(last.station)
                        row[id] = made
                        if made.count > longestRow?.count ?? 0 {
                            longestRow = (train.name, made.count, made.since, last.arrival.seconds, made.calls)
                        }
                    }
                    if empty[key] == nil {
                        empty[key] = train.movement.edges.dropFirst(train.movement.cursor).reduce(0) { $0 + (world.network.edge($1)?.length ?? 0) }
                        // `DEPOT_RETURN_EMPTY_RUNS=1`: each empty run as it is planned.
                        if environment["DEPOT_RETURN_EMPTY_RUNS"] != nil {
                            let names = [first.station, last.station].map { world.station(id: $0)?.name ?? "?" }
                            FileHandle.standardError.write(Data("DEPOT_RETURN \(label) empty \(clock(world.clock.now.seconds)): \(train.name) \(names[0])@\(clock(first.departure.seconds)) to \(names[1]), \(empty[key]! / Int64(WorldCoordinate.unitsPerMetre)) m\n".utf8))
                        }
                    }
                    if line.depots.contains(last.station) { into.insert(key) }
                    if line.depots.contains(first.station) { outOf.insert(key) }
                }
            }
            for end in ends {
                let count = world.trains.count { world.stationsStoppedAt(by: $0.id).contains(end) }
                standing[end] = max(standing[end] ?? 0, count)
            }
        }
        var missed = 0, runs = 0
        for line in timetabled {
            let ran = try XCTUnwrap(world.line(id: line.id))
            runs += ran.runs.count { $0.runs(onDay: counted) }
            let notSent = RunsNotSent.on(counted, of: ran, at: world.clock.now)
            missed += notSent.count
            // Decision 552: each run not sent out, from where, to where
            // and when it was due to leave.
            for index in notSent {
                let run = ran.runs[index]
                let leaves = run.start(onDay: counted) % GameTime.secondsPerDay
                let names = [run.from, run.to].map { ran.stops.indices.contains($0) ? world.station(id: ran.stops[$0])?.name ?? "?" : "?" }
                FileHandle.standardError.write(Data(String(format: "DEPOT_RETURN \(label): not sent \(names[0]) to \(names[1]) at %02d:%02d\n", leaves / 3_600, leaves % 3_600 / 60).utf8))
            }
        }
        // The counted day's trips and those more than five minutes late
        // at their last call (decision 207), on every line.
        var trips: Int64 = 0, late: Int64 = 0
        for line in world.lines {
            guard let day = world.lineDays(line.id).first(where: { $0.day == counted }) else { continue }
            trips += day.tally.trips
            late += day.tally.lateTrips
        }
        for (key, count) in lateBy.sorted(by: { $0.key < $1.key }) {
            FileHandle.standardError.write(Data("DEPOT_RETURN \(label) late by hour \(key): \(count)\n".utf8))
        }
        if let attribution {
            var text = attribution.ledger(of: world) { RunsNotSent.on(counted, of: $0, at: world.clock.now) }
            if environment["DEPOT_RETURN_ATTRIBUTION"] == "all" { text += attribution.detail(of: world) }
            FileHandle.standardError.write(Data(text.utf8))
        }
        let most = standing.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\(world.station(id: $0.key)?.name ?? "?") \($0.value)" }.joined(separator: ", ")
        let emptyKilometres = empty.values.reduce(0, +) / Int64(WorldCoordinate.unitsPerMetre) / 1_000
        let seconds = String(format: "%.0f", Date().timeIntervalSince(started))
        var summary = "DEPOT_RETURN \(label): second day \(missed) of \(runs) runs not sent out; \(late) of \(trips) trips late; "
        summary += "\(into.count) empty runs into a depot, \(outOf.count) out, \(emptyKilometres) km empty in all; "
        summary += "\(madeWay) empty runs between stations to make way"
        if let longestRow {
            let calls = longestRow.calls.map { world.station(id: $0)?.name ?? "?" }.joined(separator: ">")
            summary += " (most in a row \(longestRow.count): \(longestRow.train), \(clock(longestRow.since)) to \(clock(longestRow.until).suffix(5)), \(calls))"
        }
        summary += "; most standing at the ends: \(most); most deadlocked \(deadlocked)"
        if deadlocked > 0 { summary += " (first \(deadlockedWhere); deadlocked in \(deadlockedSamples) \(fast ? "ten-minute ticks" : speed != nil ? "ticks" : "minutes"))" }
        summary += "; most stranded \(stranded)"
        if stranded > 0 { summary += " (first \(strandedWhere); stranded in \(strandedSamples) \(fast ? "ten-minute ticks" : speed != nil ? "ticks" : "minutes"))" }
        summary += "; \(lines.count) of \(world.lines.count) lines with runs and depots; \(seconds) s\n"
        // Decision 805: `DEPOT_RETURN_CHECKSUM=1` adds a checksum of the
        // world as the report ends (FNV-1a of its JSON, keys sorted), to
        // tell whether a change left a world bit for bit as it was.
        if environment["DEPOT_RETURN_CHECKSUM"] != nil {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var checksum: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in try encoder.encode(world) { checksum = (checksum ^ UInt64(byte)) &* 0x100_0000_01b3 }
            summary += "DEPOT_RETURN \(label) checksum \(String(checksum, radix: 16)) at \(clock(world.clock.now.seconds))\n"
        }
        FileHandle.standardError.write(Data(summary.utf8))
        if environment["DEPOT_RETURN_TRIPS"] != nil { FileHandle.standardError.write(Data(Self.tripTimes(of: world, onDay: counted, label: label).utf8)) }
        // `DEPOT_RETURN_STRICT=1`: fails on a run not sent out, a late trip or a deadlock,
        // so a finding is a command that turns red (diagnosing-bugs).
        if environment["DEPOT_RETURN_STRICT"] != nil, until != nil {
            XCTAssertEqual(deadlocked, 0, "\(label): trains deadlocked, first \(deadlockedWhere)")
            XCTAssertEqual(stranded, 0, "\(label): trains stranded, first \(strandedWhere)")
        } else if environment["DEPOT_RETURN_STRICT"] != nil {
            XCTAssertEqual(missed, 0, "\(label): runs not sent out")
            XCTAssertEqual(late, 0, "\(label): trips more than five minutes late")
            XCTAssertEqual(deadlocked, 0, "\(label): trains deadlocked, first \(deadlockedWhere)")
            XCTAssertEqual(stranded, 0, "\(label): trains stranded, first \(strandedWhere)")
        }
        return world
    }
}
