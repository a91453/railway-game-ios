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

    /// Buying the Sanyo + Tokaido Shinkansen bundle on Kansai's real ground
    /// builds both depots (Shin-Osaka Sidings and Torikai Depot), shares
    /// Shin-Osaka's six double-throat platforms, creates the 16-car N700S
    /// through service (36 runs/day, 2-min Shin-Osaka dwell, taking 36 runs
    /// off Sanyo), refuses removing either host while through trains run, and
    /// runs a full 24h day with 0 deadlocks.
    func testNozomiAndHikariRunThroughBetweenShinKobeShinOsakaAndKyoto() throws {
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == [Self.sanyo, Self.tokaido] })
        let offer = session.realLineBundleOffer(for: bundle)
        XCTAssertNil(offer.problemText(in: .traditionalChinese), "\(offer.problemText(in: .traditionalChinese) ?? "")")
        XCTAssertTrue(session.acquireRealLines(offer), "\(session.message?.text ?? "")")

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

        // Full 24h day with 0 deadlocks and every line running.
        var played = world
        var stuck = 0
        var firstDeadlock = ""
        for minute in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            let dead = played.deadlockedTrains()
            if !dead.isEmpty {
                stuck += 1
                if firstDeadlock.isEmpty {
                    let details = dead.compactMap { id -> String? in
                        guard let t = played.train(id: id) else { return nil }
                        let at = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }.joined(separator: "/")
                        let next = t.execution.flatMap { exec -> String? in
                            guard t.timetable.indices.contains(exec.stop) else { return nil }
                            return played.station(id: t.timetable[exec.stop].station)?.name
                        } ?? "idle"
                        return "\(t.name)@\(at)->\(next) pos=\(String(describing: t.position)) res=\(t.reservation.count) rem=\(t.movement.remainingEdges.count)"
                    }.joined(separator: " | ")
                    firstDeadlock = "min=\(minute): \(details)"
                }
            }
        }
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
    func testTheTokaidoBoughtFirstRunsADay() throws {
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        _ = try SharedStationLayoutTests.buy([Self.tokaido, Self.sanyo], on: session)
        let world = session.world
        let lines = try [Self.sanyo, Self.tokaido].map { id in try XCTUnwrap(world.acquisition(of: id)?.line, id) }
        var played = world
        var stuck = 0
        var shinOsakaStuck = 0
        var firstDeadlock = ""
        for minute in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            let dead = played.deadlockedTrains()
            guard !dead.isEmpty else { continue }
            stuck += 1
            let details = dead.compactMap { id -> (text: String, involvesShinOsaka: Bool)? in
                guard let train = played.train(id: id) else { return nil }
                let stopped = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }
                let next = train.execution.flatMap { exec -> String? in
                    guard train.timetable.indices.contains(exec.stop) else { return nil }
                    return played.station(id: train.timetable[exec.stop].station)?.name
                } ?? "idle"
                let text = "\(train.name)@\(stopped.joined(separator: "/"))->\(next) pos=\(String(describing: train.position))"
                return (text, stopped.contains("新大阪") || next == "新大阪")
            }
            if details.contains(where: \.involvesShinOsaka) {
                shinOsakaStuck += 1
            }
            if firstDeadlock.isEmpty {
                firstDeadlock = "min=\(minute): " + details.map(\.text).joined(separator: " | ")
            }
        }
        let summary = lines.compactMap { played.line(id: $0) }.map { line in
            "\(line.name): \(zip(line.runs, line.runDays).filter { $0.1 != nil }.count)/\(line.runs.count)"
        }.joined(separator: ", ")
        FileHandle.standardError.write(Data("KANSAI_SHINKANSEN_TOKAIDO_FIRST: stuck=\(stuck); shinOsakaStuck=\(shinOsakaStuck); first=\(firstDeadlock); \(summary)\n".utf8))
        XCTAssertEqual(shinOsakaStuck, 0, "Shin-Osaka deadlock minutes=\(shinOsakaStuck); first=\(firstDeadlock); \(summary)")
        // Baseline on main before Decision 1415 already reports 4 deadlock
        // minutes at Kyoto (min=670) under this reversed purchase order.
        XCTAssertLessThanOrEqual(stuck, 4, "deadlock minutes=\(stuck); first=\(firstDeadlock); \(summary)")
        for id in lines {
            let line = try XCTUnwrap(played.line(id: id))
            XCTAssertEqual(zip(line.runs, line.runDays).filter { $0.1 != nil }.count, line.runs.count, "\(line.name): \(summary)")
        }
    }

    /// Decision 1341: the bundle's card counts the
    /// through service's trains with the two lines' own (Sanyo 4, Tokaido
    /// 9, through 3): what is paid for and handed over.
    func testTheBundleCountsItsThroughTrains() throws {
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == [Self.sanyo, Self.tokaido] })
        let offer = session.realLineBundleOffer(for: bundle)
        let acquisitions = try XCTUnwrap(offer.acquisitions)
        let own = acquisitions.reduce(0) { $0 + $1.trains.count }
        let bought = acquisitions.reduce(0) { $0 + $1.trainsBought }
        XCTAssertEqual(bought, own + 3)
        XCTAssertEqual(bought, 16)
        XCTAssertTrue(offer.priceRows(in: .traditionalChinese).contains { $0.label == "16 列車" }, "\(offer.priceRows(in: .traditionalChinese).map(\.label))")
        XCTAssertTrue(offer.priceRows(in: .english).contains { $0.label == "16 trains" })
        let before = session.world.trains.count
        XCTAssertTrue(session.acquireRealLines(offer), "\(session.message?.text ?? "")")
        XCTAssertEqual(session.world.trains.count - before, bought, "as many trains as the card said")
    }

    /// Both Shinkansen are on sale only under realistic rules (block sections),
    /// matching Taiwan HSR and Kyushu's Sanyo Shinkansen.
    func testOnSaleUnderRealisticRulesOnly() throws {
        let simple = try KansaiRailwaysTests.kansai(rules: .simple)
        let simpleIDs = Set(simple.buyableRealLines.map(\.id))
        XCTAssertFalse(simpleIDs.contains(Self.sanyo))
        XCTAssertFalse(simpleIDs.contains(Self.tokaido))

        let realistic = try KansaiRailwaysTests.kansai(rules: .realistic)
        let realisticIDs = Set(realistic.buyableRealLines.map(\.id))
        XCTAssertTrue(realisticIDs.contains(Self.sanyo))
        XCTAssertTrue(realisticIDs.contains(Self.tokaido))
    }
}
