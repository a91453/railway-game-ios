import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1268 (BUILD-166-REAL-LINE-DUAL-GROUND-FIX): the real lines of
/// each map bought on the real ground and on flat ground (decision 198),
/// and the two Build 166 faults that one map's order or the other ground
/// showed: Kumamoto's Line A refused at Tasakibashi once the Kyushu
/// Shinkansen was bought, and the Alishan Forest Railway refused on flat
/// ground. The maps bought whole, line after line in one world, are
/// classes of their own (`TaiwanEveryLineTests`, `FukuokaEveryLineTests`,
/// ...) so the CI shards can deal them apart.
@MainActor
final class RealLineDualGroundTests: XCTestCase {
    enum Map: String, CaseIterable {
        case taiwan, hongKong, fukuoka, rovaniemi
        /// Decision 1278: Kansai's map, open since KANSAI-OPEN.
        case kansai
    }

    /// A game on `map` as the launcher starts it, with a trillion to
    /// spend: on its real ground (``GameWorld/mapGround()``), or on flat
    /// ground, where the launcher reads none (decision 198). With
    /// `everything`, as a demo starts it: the whole map open and money
    /// without end, so only the ground can refuse a line.
    static func game(_ map: Map, flat: Bool, rules: NewGameRules = .realistic, start: Int = 0, everything: Bool = false) throws -> GameSession {
        let balance = Money(1_000_000_000_000)
        let opened: GameWorld
        switch map {
        case .taiwan: opened = GameWorld.newWholeTaiwanGame(balance: balance)
        case .hongKong: opened = GameWorld.newOverseasGame(try HongKongMapTests.ground(), wholeMap: everything, balance: balance)
        case .fukuoka: opened = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground(), wholeMap: everything, balance: balance, start: start)
        case .rovaniemi: opened = GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground(), wholeMap: everything, balance: balance)
        case .kansai: opened = GameWorld.newOverseasGame(try KansaiRailwaysTests.ground(), wholeMap: everything, balance: balance, start: start)
        }
        var world = opened
        var options = NewGameOptions()
        options.rules = rules
        options.ground = flat ? .flat : .real
        options.apply(to: &world)
        if everything { world.setUnlimitedFunds(true) }
        if !flat { try world.mapGround() }
        let session = GameSession(world: world, language: .traditionalChinese)
        switch map {
        case .taiwan:
            session.railways = try BundledRealData.railways()
            session.water = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
            session.heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        case .hongKong:
            let ground = try HongKongMapTests.ground()
            session.railways = try HongKongRailwaysTests.railways()
            (session.population, session.water, session.heights) = (ground.population, ground.water, ground.heights)
        case .fukuoka:
            let ground = try FukuokaRailwaysTests.ground()
            session.railways = try FukuokaRailwaysTests.railways()
            (session.population, session.water, session.heights) = (ground.population, ground.water, ground.heights)
        case .rovaniemi:
            let ground = try RovaniemiRailwaysTests.ground()
            session.railways = try RovaniemiRailwaysTests.railways()
            (session.population, session.water, session.heights) = (ground.population, ground.water, ground.heights)
        case .kansai:
            let ground = try KansaiRailwaysTests.ground()
            session.railways = try KansaiRailwaysTests.railways()
            (session.population, session.water, session.heights) = (ground.population, ground.water, ground.heights)
        }
        XCTAssertEqual(session.world.ground.isMapped, !flat)
        return session
    }

    /// Buys every line on sale in `session`, as a player buys them (the
    /// game's bundles, decision 862), those holding a line of `first`
    /// first, in that order, then the rest in the game's order, looking at
    /// the list again after each purchase; a bundle refused is offered
    /// again once another is bought (its land may touch the player's
    /// then). Each bundle still refused at the end fails, with the game's
    /// reason; the ids bought.
    @discardableResult
    static func buyEverything(in session: GameSession, first: [String] = [], file: StaticString = #filePath, line: UInt = #line) -> [String] {
        var bought: [String] = []
        var refused: [String: String] = [:]
        func rank(_ bundle: RealLineBundle) -> Int {
            bundle.lines.compactMap { first.firstIndex(of: $0.id) }.min() ?? first.count
        }
        while true {
            let open = session.realLineBundles.enumerated().filter { refused[$0.element.lines[0].id] == nil }
            guard let bundle = open.min(by: { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) })?.element else { break }
            let ids = bundle.lines.map(\.id)
            let offer = session.realLineBundleOffer(for: bundle)
            if session.acquireRealLines(offer) {
                bought += ids
                refused = [:]
            } else {
                refused[ids[0]] = "\(ids): \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")"
            }
        }
        for reason in refused.values.sorted() {
            XCTFail("not bought: \(reason)", file: file, line: line)
        }
        XCTAssertEqual(session.buyableRealLines.map(\.id), [], "nothing left on sale", file: file, line: line)
        for id in bought {
            let ran = session.world.acquisition(of: id).flatMap(\.line).flatMap { session.world.line(id: $0) }
            XCTAssertNotNil(ran, "\(id) has its line", file: file, line: line)
            XCTAssertFalse(ran?.assignedTrains.isEmpty ?? true, "\(id) has its trains", file: file, line: line)
        }
        return bought
    }

    /// Every line of `map` bought in one world on the real ground or on
    /// flat ground (`first` first), timed; for the every-line classes.
    /// With `nightly`, only when `EVERY_LINE=1` (ci.yml's every-line
    /// jobs): Taiwan's and Kyushu's take minutes, too long for a pull
    /// request.
    static func buysEveryLine(
        of map: Map, flat: Bool, first: [String] = [], nightly: Bool = false, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        if nightly, ProcessInfo.processInfo.environment["EVERY_LINE"] == nil {
            throw XCTSkip("Set EVERY_LINE=1 to buy every line of \(map.rawValue) (decision 1268; nightly in ci.yml's every-line jobs).")
        }
        let started = Date()
        let session = try game(map, flat: flat, everything: true)
        let bought = buyEverything(in: session, first: first, file: file, line: line)
        XCTAssertFalse(bought.isEmpty, file: file, line: line)
        XCTAssertEqual(session.world.ground.isMapped, !flat, "the ground as chosen", file: file, line: line)
        let text = "EVERY_LINE \(map.rawValue) \(flat ? "flat" : "real"): \(bought.count) lines, \(session.world.trains.count) trains, "
            + String(format: "%.0f s", Date().timeIntervalSince(started)) + "\n"
        FileHandle.standardError.write(Data(text.utf8))
    }

    /// Buys the lines `ids`, each alone and in that order, failing with
    /// the game's reason where one is refused.
    static func buy(_ ids: [String], in session: GameSession, file: StaticString = #filePath, line at: UInt = #line) throws {
        for id in ids {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) on sale", file: file, line: at)
            let offer = session.realLineOffer(for: line)
            XCTAssertNil(offer.problem, "\(id): \(offer.problem ?? "")", file: file, line: at)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")", file: file, line: at)
        }
    }

    /// Build 166: on Fukuoka's map on its real ground, Kumamoto's Line A
    /// after the Kyushu Shinkansen. The Shinkansen read in the land round
    /// Kumamoto, the Tsuboi River's water with it, and Line A's passing
    /// loop at Tasakibashi, 6 m off its track, was checked for water as
    /// far again as a second track's offset on every side (11 m off) and,
    /// held at the platform's height on the ground, refused: 「這裡放不下待避線。」
    func testKumamotoTramAfterTheKyushuShinkansen() throws {
        let session = try Self.game(.fukuoka, flat: false, start: 2)
        try Self.buy(["kyushushinkansen:KS"], in: session)
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == KumamotoTramTests.a } })
        let offer = session.realLineBundleOffer(for: bundle)
        XCTAssertTrue(session.acquireRealLines(offer), offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")
        XCTAssertNotNil(session.world.acquisition(of: KumamotoTramTests.a))
    }

    /// Build 166: the Alishan Forest Railway on flat ground, on the whole
    /// of Taiwan, every track at 0 m before its crossings are lifted: its
    /// spiral round Dulishan crosses itself, and the game refused it as
    /// crossing another track less than 8 m above or below it.
    func testAlishanOnFlatGround() throws {
        let session = try Self.game(.taiwan, flat: true)
        try Self.buy([AlishanSaleTests.id], in: session)
        XCTAssertNotNil(session.world.acquisition(of: AlishanSaleTests.id))
    }

    /// Decision 1268, a reading for the next ticket, not run by CI
    /// (`SANYO_0747=1`): Fukuoka's subway, the Kagoshima Line's Rapid and
    /// the Kyushu and Sanyo Shinkansen bought at 00:00 under the realistic
    /// rules, played minute by minute to 07:47; prints each Shinkansen
    /// train standing still more than five minutes away from a stop, and
    /// each minute any train is deadlocked, and the Shinkansen's trains
    /// 6 and 7 each minute from 07:30.
    func testSanyoShinkansenTrainsSixAndSevenAt0747() throws {
        guard ProcessInfo.processInfo.environment["SANYO_0747"] != nil else {
            throw XCTSkip("Set SANYO_0747=1 to play Fukuoka's map to 07:47 (decision 1268).")
        }
        let session = try Self.game(.fukuoka, flat: false)
        try Self.buy(["fksubway:K", "fksubway:H", "fksubway:N", "jrkyushu:RK", "kyushushinkansen:KS", "sanyoshinkansen:SY"].filter { id in
            session.buyableRealLines.contains { $0.id == id }
        }, in: session)
        var world = session.world
        // The Kyushu and Sanyo Shinkansen, and the through trains between
        // them (decision 1126), each their own line.
        let shinkansen = Set(world.acquisitions.filter { $0.realLine.hasPrefix("kyushushinkansen:") || $0.realLine.hasPrefix("sanyoshinkansen:") }.compactMap(\.line))
        func say(_ text: String) { FileHandle.standardError.write(Data("SANYO_0747 \(text)\n".utf8)) }
        say("bought \(world.acquisitions.map(\.realLine).sorted()) at minute \(world.clock.now.minute)")
        var still: [TrainID: (since: Int64, at: TrainPosition?)] = [:]
        var deadlocked = 0
        while world.clock.now.minute < 7 * 60 + 47 {
            try world.advance(ticks: 1)
            let minute = world.clock.now.minute, time = String(format: "%02d:%02d", minute / 60 % 24, minute % 60)
            let stuck = world.deadlockedTrains()
            if !stuck.isEmpty {
                deadlocked += 1
                say("\(time) deadlock \(stuck.compactMap { world.train(id: $0)?.name })")
            }
            for line in world.lines where shinkansen.contains(line.id) {
                for id in line.assignedTrains {
                    guard let train = world.train(id: id) else { continue }
                    let standing: Bool
                    if case .waitingAtStop = train.execution { standing = false } else { standing = train.movement.rate == 0 && train.position != nil }
                    if standing, let held = still[id], held.at == train.position {
                        if minute - held.since == 5 { say("\(time) \(line.name) \(train.name) standing since \(held.since / 60 % 24):\(held.since % 60), late \(world.lateness(of: id) ?? 0) s") }
                    } else {
                        still[id] = standing ? (minute, train.position) : nil
                    }
                    if minute >= 7 * 60 + 30, train.name.hasSuffix("列車 6") || train.name.hasSuffix("列車 7") {
                        say("\(time) \(line.name) \(train.name) rate \(train.movement.rate) late \(world.lateness(of: id) ?? 0) s \(String(describing: train.execution))")
                    }
                }
            }
        }
        say("minutes with a deadlock: \(deadlocked)")
    }
}
