import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1301: Kansai's Sanyo (`sanyoshinkansen:SYK`) and Tokaido
/// (`tokaidoshinkansen:TK`) Shinkansen sold together as one bundle with
/// Shin-Osaka double-throat through running (`tokaidoshinkansen:THROUGH`,
/// Nozomi/Hikari between Shin-Kobe, Shin-Osaka and Kyoto), Torikai Depot
/// and Shin-Osaka Sidings.
@MainActor
final class KansaiShinkansenThroughTests: XCTestCase {
    static let sanyo = "sanyoshinkansen:SYK"
    static let tokaido = "tokaidoshinkansen:TK"

    // MARK: - Each purchase made once, the days played side by side (decision 2457)

    /// The bundle's card, whether it was bought and the game with it bought.
    private struct Bundle {
        let offer: RealLineBundleOffer
        let trainsBefore: Int
        let isBought: Bool
        let message: String
        let session: GameSession
    }

    /// What the tests ask of a minute of a day played: the trains
    /// deadlocked, described, and whether one was at Shin-Osaka or on its
    /// way there.
    private struct Look: Sendable {
        let stuck: [String]
        let atShinOsaka: Bool
    }

    /// The map opened under the realistic rules, only copied; the bundle
    /// bought on it, only read; and the day with the Tokaido Shinkansen
    /// bought first.
    private static var opened: GameSession?, bundle: Bundle?
    private static var tokaidoFirstDay: (played: PlayedApart<Look>, lines: [LineID])?

    override class func tearDown() {
        MainActor.assumeIsolated {
            tokaidoFirstDay?.played.callOff()
            tokaidoFirstDay = nil
            bundle = nil
            opened = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func realistic() throws -> GameSession {
        let session = try opened ?? KansaiRailwaysTests.kansai(flat: false, rules: .realistic).kept()
        opened = session
        return session.copy()
    }

    private static func boughtTogether() throws -> Bundle {
        if let bundle { return bundle }
        let session = try realistic()
        let sold = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == [sanyo, tokaido] })
        let offer = session.realLineBundleOffer(for: sold), before = session.world.trains.count
        let isBought = session.acquireRealLines(offer)
        let made = Bundle(offer: offer, trainsBefore: before, isBought: isBought, message: session.message?.text ?? "", session: session.kept())
        bundle = made
        return made
    }

    /// The days `KANSAI_SHINKANSEN_DAYS` asks for, or one.
    private static var days: Int {
        ProcessInfo.processInfo.environment["KANSAI_SHINKANSEN_DAYS"].flatMap { Int($0) } ?? 1
    }

    /// ``days`` played from `world`, a minute at a time on a thread of
    /// their own.
    private static func play(_ world: GameWorld, lines: [LineID]) -> PlayedApart<Look> {
        let start = world.clock.now.seconds
        return PlayedApart(world, until: start + Int64(days) * GameTime.secondsPerDay) { played, before in
            watch(played, minute: Int((before - start) / 60), lines: lines)
            var atShinOsaka = false
            let stuck = played.deadlockedTrains().compactMap { id -> String? in
                guard let train = played.train(id: id) else { return nil }
                let stopped = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }
                let next = train.execution.flatMap { exec -> String? in
                    guard train.timetable.indices.contains(exec.stop) else { return nil }
                    return played.station(id: train.timetable[exec.stop].station)?.name
                } ?? "idle"
                if stopped.contains("新大阪") || next == "新大阪" { atShinOsaka = true }
                return "\(train.name)@\(stopped.joined(separator: "/"))->\(next) pos=\(String(describing: train.position)) res=\(train.reservation.count) rem=\(train.movement.remainingEdges.count)"
            }
            return Look(stuck: stuck, atShinOsaka: atShinOsaka)
        }
    }

    /// The day of ``testTheTokaidoBoughtFirstRunsADay()``, begun once.
    private static func dayWithTheTokaidoFirst() throws -> (played: PlayedApart<Look>, lines: [LineID]) {
        if let tokaidoFirstDay { return tokaidoFirstDay }
        let session = try realistic()
        _ = try SharedStationLayoutTests.buy([tokaido, sanyo], on: session)
        let world = session.world
        let lines = try [sanyo, tokaido].map { id in try XCTUnwrap(world.acquisition(of: id)?.line, id) }
        let begun = (played: play(world, lines: lines), lines: lines)
        tokaidoFirstDay = begun
        return begun
    }

    private static func firstDeadlock(_ stuck: [PlayedApart<Look>.Minute], from start: Int64) -> String {
        stuck.first.map { "min=\(($0.before - start) / 60): \($0.look.stuck.joined(separator: " | "))" } ?? ""
    }

    // MARK: -

    /// Buying the Sanyo + Tokaido Shinkansen bundle on Kansai's real ground
    /// builds both depots (Shin-Osaka Sidings and Torikai Depot), shares
    /// Shin-Osaka's six double-throat platforms, creates the 16-car N700S
    /// through service (36 runs/day, 2-min Shin-Osaka dwell, taking 36 runs
    /// off Sanyo), refuses removing either host while through trains run, and
    /// runs a full 24h day with 0 deadlocks.
    func testNozomiAndHikariRunThroughBetweenShinKobeShinOsakaAndKyoto() throws {
        let bundle = try Self.boughtTogether(), session = bundle.session, offer = bundle.offer
        XCTAssertNil(offer.problemText(in: .traditionalChinese), "\(offer.problemText(in: .traditionalChinese) ?? "")")
        XCTAssertTrue(bundle.isBought, bundle.message)

        let world = session.world
        let syAcq = try XCTUnwrap(world.acquisition(of: Self.sanyo))
        let tkAcq = try XCTUnwrap(world.acquisition(of: Self.tokaido))
        let throughAcq = try XCTUnwrap(world.acquisition(of: KansaiShinkansenThroughRuns.realLineID))
        let syLine = try XCTUnwrap(world.line(id: try XCTUnwrap(syAcq.line)))
        let tkLine = try XCTUnwrap(world.line(id: try XCTUnwrap(tkAcq.line)))
        let throughLine = try XCTUnwrap(world.line(id: try XCTUnwrap(throughAcq.line)))

        XCTAssertTrue(throughLine.isHighSpeed)
        XCTAssertEqual(throughLine.stops.compactMap { world.station(id: $0)?.name }, ["新神戶", "新大阪", "京都"])
        XCTAssertEqual(throughLine.runs.count, KansaiShinkansenThroughRuns.runsEachWay * 2)
        XCTAssertEqual(throughLine.runs.filter { $0.from == 0 }.count, KansaiShinkansenThroughRuns.runsEachWay)
        XCTAssertEqual(throughLine.trains.count, 3)

        // Every through run stops at Shin-Osaka for at least 2 minutes.
        for run in throughLine.runs {
            XCTAssertTrue((run.from == 0 && run.to == 2) || (run.from == 2 && run.to == 0))
            let calls = run.calls(stopCount: throughLine.stops.count)
            let pos = try XCTUnwrap(calls.firstIndex(of: 1))
            XCTAssertGreaterThanOrEqual(run.times[pos].departure - run.times[pos].arrival, KansaiShinkansenThroughRuns.shinOsakaDwellSeconds)
        }

        // Sixteen-car N700S sets on the through service.
        for id in throughLine.trains {
            let train = try XCTUnwrap(world.train(id: id))
            XCTAssertEqual(train.type, .highSpeed)
            XCTAssertEqual(train.cars, 16)
        }
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: KansaiShinkansenThroughRuns.realLineID), Map3DN700S.key)

        // Both real depots exist and are attached.
        let depotNames = Set(world.stations.filter(\.isDepot).map(\.name))
        XCTAssertTrue(depotNames.contains("鳥飼車輛基地"), "Torikai Depot built: \(depotNames)")
        XCTAssertTrue(depotNames.contains("新大阪引上線"), "Shin-Osaka Sidings built: \(depotNames)")
        XCTAssertFalse(syLine.depots.isEmpty)
        XCTAssertFalse(tkLine.depots.isEmpty)
        XCTAssertGreaterThanOrEqual(throughLine.depots.count, 2)

        // Removing either host line is refused while the through service runs on its tracks.
        XCTAssertNotNil(session.lineRemovalRefusal(syLine.id))
        XCTAssertNotNil(session.lineRemovalRefusal(tkLine.id))

        // Full 24h day with 0 deadlocks and every line running. While it is
        // played, the other day's lines are bought and that day begins too.
        let day = Self.play(world, lines: [syLine.id, tkLine.id, throughLine.id])
        defer { day.callOff() }
        _ = try Self.dayWithTheTokaidoFirst()
        let (minutes, played) = try day.all()
        XCTAssertEqual(minutes.count, 24 * 60 * Self.days)
        let deadlocked = minutes.filter { !$0.look.stuck.isEmpty }
        let stuck = deadlocked.count, firstDeadlock = Self.firstDeadlock(deadlocked, from: world.clock.now.seconds)
        let summary = [syLine.id, tkLine.id, throughLine.id].map { id -> String in
            let l = played.line(id: id)!
            let sent = zip(l.runs, l.runDays).filter { $0.1 != nil }.count
            return "\(l.name): \(sent)/\(l.runs.count)"
        }.joined(separator: ", ")
        FileHandle.standardError.write(Data("KANSAI_SHINKANSEN_THROUGH: stuck=\(stuck); \(summary)\n".utf8))
        XCTAssertEqual(stuck, 0, "deadlock minutes=\(stuck); first=\(firstDeadlock); \(summary)")
        for id in [syLine.id, tkLine.id, throughLine.id] {
            let after = try XCTUnwrap(played.line(id: id))
            let sent = zip(after.runs, after.runDays).filter { $0.1 != nil }.count
            XCTAssertGreaterThan(sent, 0, "\(after.name): \(summary)")
        }
    }

    /// Decision 1415: the other order, the Tokaido Shinkansen bought on
    /// its own before the Sanyo (the bundle buys the Sanyo first,
    /// ``testNozomiAndHikariRunThroughBetweenShinKobeShinOsakaAndKyoto()``):
    /// the Tokaido lays Shin-Osaka's six tracks in the model's trackways,
    /// the Sanyo ends at its own platforms beside them, and a whole day
    /// runs under the realistic rules with zero Shin-Osaka deadlocks, no
    /// regression against main's pre-existing Kyoto 4-minute congestion
    /// (`min=670`, tracked separately), and every run on both lines sent.
    /// Decision 1723: with the Sanyo's trains toward Shin-Kobe a headway
    /// after the others and Shin-Kobe's 06:00 and 06:07:30 still run,
    /// Shin-Osaka deadlocked seven minutes from 06:18 on every day played;
    /// `KANSAI_SHINKANSEN_DAYS` plays more days than one (Kyoto's four
    /// minutes each), and ``watch(_:minute:lines:)`` prints the trains.
    func testTheTokaidoBoughtFirstRunsADay() throws {
        let (day, lines) = try Self.dayWithTheTokaidoFirst(), days = Self.days
        let (minutes, played) = try day.all()
        XCTAssertEqual(minutes.count, 24 * 60 * days)
        let deadlocked = minutes.filter { !$0.look.stuck.isEmpty }
        let stuck = deadlocked.count, shinOsakaStuck = deadlocked.filter(\.look.atShinOsaka).count
        let firstDeadlock = Self.firstDeadlock(deadlocked, from: minutes.first?.before ?? 0)
        let summary = lines.compactMap { played.line(id: $0) }.map { line in
            "\(line.name): \(zip(line.runs, line.runDays).filter { $0.1 != nil }.count)/\(line.runs.count)"
        }.joined(separator: ", ")
        FileHandle.standardError.write(Data("KANSAI_SHINKANSEN_TOKAIDO_FIRST: stuck=\(stuck); shinOsakaStuck=\(shinOsakaStuck); first=\(firstDeadlock); \(summary)\n".utf8))
        XCTAssertEqual(shinOsakaStuck, 0, "Shin-Osaka deadlock minutes=\(shinOsakaStuck); first=\(firstDeadlock); \(summary)")
        // Baseline on main before Decision 1415 already reports 4 deadlock
        // minutes at Kyoto (min=670) under this reversed purchase order.
        XCTAssertLessThanOrEqual(stuck, 4 * days, "deadlock minutes=\(stuck); first=\(firstDeadlock); \(summary)")
        for id in lines {
            let line = try XCTUnwrap(played.line(id: id))
            XCTAssertEqual(zip(line.runs, line.runDays).filter { $0.1 != nil }.count, line.runs.count, "\(line.name): \(summary)")
        }
    }

    /// `KANSAI_SHINKANSEN_WATCH=<from>-<to>` (minutes from the purchase,
    /// 360 is 06:00 of the first day): each train of the given lines,
    /// where it stands, what it runs next and whom it waits for, minute
    /// by minute; `KANSAI_SHINKANSEN_WATCH_LINE` keeps the lines whose
    /// name holds it. How decision 1723 found what deadlocked Shin-Osaka.
    nonisolated static func watch(_ world: GameWorld, minute: Int, lines: [LineID]) {
        let environment = ProcessInfo.processInfo.environment
        guard let window = environment["KANSAI_SHINKANSEN_WATCH"]?.split(separator: "-").compactMap({ Int($0) }), window.count == 2,
              (window[0]...window[1]).contains(minute) else { return }
        func clock(_ seconds: Int64) -> String {
            let s = seconds % 86_400
            return String(format: "%02d:%02d:%02d", Int(s / 3600), Int(s % 3600 / 60), Int(s % 60))
        }
        let waits = Dictionary(world.routeWaits().map { ($0.train, $0) }, uniquingKeysWith: { a, _ in a })
        var text = "WATCH min=\(minute) \(clock(world.clock.now.seconds))\n"
        for lineID in lines {
            guard let line = world.line(id: lineID) else { continue }
            if environment["KANSAI_SHINKANSEN_WATCH_LINE"].map({ !line.name.contains($0) }) ?? false { continue }
            for id in line.trains {
                guard let train = world.train(id: id) else { continue }
                let at = world.stationsStoppedAt(by: id).compactMap { world.station(id: $0)?.name }
                let edge: String = if case .onEdge(let t, let o)? = train.position { "\(t.edge)\(t.direction == .forward ? "+" : "-")@\(o)" } else { "-" }
                var wait = waits[id].map { "waits for \(world.train(id: $0.holder)?.name ?? "?") on \($0.contested.prefix(2))" } ?? "no wait"
                var memo = GameWorld.DirectionMemo()
                if let departing = world.departureRequest(of: train, memo: &memo) {
                    if case .held(let by) = world.reservingDeparture(departing, memo: &memo) { wait += " departure held by \(world.train(id: by)?.name ?? "?")" }
                    if let cut = world.followerCutOff(by: departing, memo: &memo) { wait += " cutting off \(world.train(id: cut)?.name ?? "?")" }
                }
                if train.execution == nil, line.hasRuns, let index = world.trains.firstIndex(where: { $0.id == id }), !world.isInDepot(train, of: line) {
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
                let tt = train.timetable.map { "\(world.station(id: $0.station)?.name ?? "?")@\(clock($0.departure.seconds))" }.joined(separator: " ")
                text += "  \(line.name) \(train.name) on \(edge) at \(at.joined(separator: "/")) exec \(String(describing: train.execution).prefix(60)) dead \(train.isDeadheading) inDepot \(world.isInDepot(train, of: line)) \(wait) edges \(train.movement.edges.dropFirst(train.movement.cursor).prefix(8).map { "\($0)" }.joined(separator: ",")) tt \(tt.prefix(300))\n"
            }
        }
        FileHandle.standardError.write(Data(text.utf8))
    }

    /// Decision 1341: the bundle's card counts the
    /// through service's trains with the two lines' own (Sanyo 4, Tokaido
    /// 9, through 3): what is paid for and handed over.
    func testTheBundleCountsItsThroughTrains() throws {
        let bundle = try Self.boughtTogether(), offer = bundle.offer
        let acquisitions = try XCTUnwrap(offer.acquisitions)
        let own = acquisitions.reduce(0) { $0 + $1.trains.count }
        let bought = acquisitions.reduce(0) { $0 + $1.trainsBought }
        XCTAssertEqual(bought, own + 3)
        XCTAssertEqual(bought, 16)
        XCTAssertTrue(offer.priceRows(in: .traditionalChinese).contains { $0.label == "16 列車" }, "\(offer.priceRows(in: .traditionalChinese).map(\.label))")
        XCTAssertTrue(offer.priceRows(in: .english).contains { $0.label == "16 trains" })
        XCTAssertTrue(bundle.isBought, bundle.message)
        XCTAssertEqual(bundle.session.world.trains.count - bundle.trainsBefore, bought, "as many trains as the card said")
    }

    /// Both Shinkansen are on sale only under realistic rules (block sections),
    /// matching Taiwan HSR and Kyushu's Sanyo Shinkansen.
    func testOnSaleUnderRealisticRulesOnly() throws {
        let simple = try KansaiRailwaysTests.kansai(rules: .simple)
        let simpleIDs = Set(simple.buyableRealLines.map(\.id))
        XCTAssertFalse(simpleIDs.contains(Self.sanyo))
        XCTAssertFalse(simpleIDs.contains(Self.tokaido))

        let realistic = try Self.realistic()
        let realisticIDs = Set(realistic.buyableRealLines.map(\.id))
        XCTAssertTrue(realisticIDs.contains(Self.sanyo))
        XCTAssertTrue(realisticIDs.contains(Self.tokaido))
    }
}
