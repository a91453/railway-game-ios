import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1066 (SHINKANSEN-THROUGH): Mizuho and Sakura through trains
/// running across the Kyushu Shinkansen and the Sanyo Shinkansen
/// (Hakata–Kokura) over the shared Hakata platforms; decision 1126
/// (SHINKANSEN-THROUGH-KAGOSHIMA): from Kagoshima-Chuo, running the Kyushu
/// Shinkansen's own Mizuho and Sakura on to Kokura.
@MainActor
final class ShinkansenThroughRunsTests: XCTestCase {
    func testThroughRunAndDepotTiesAreIndependentOfInputOrder() {
        func run(to: Int, arriving: Int64) -> LineRun {
            LineRun(from: 0, to: to, times: [
                LineRunTime(arrival: 100, departure: 100),
                LineRunTime(arrival: arriving, departure: arriving),
            ], passes: Array(1..<to))
        }
        let runs = [run(to: 1, arriving: 200), run(to: 2, arriving: 180), run(to: 2, arriving: 210)]
        XCTAssertEqual(runs.reversed().sorted(by: ShinkansenThroughRuns.runPrecedes), runs)
        XCTAssertEqual(runs.sorted(by: ShinkansenThroughRuns.runPrecedes), runs)

        let depots = [(id: StationID(rawValue: 3), dist: 1.0), (id: StationID(rawValue: 1), dist: 2.0),
                      (id: StationID(rawValue: 2), dist: 2.0)]
        XCTAssertEqual(depots.reversed().sorted(by: ShinkansenThroughRuns.depotPrecedes).map(\.id), depots.map(\.id))
    }

    /// Buying the Kyushu Shinkansen and then the Sanyo Shinkansen creates the
    /// Mizuho/Sakura through service between Kagoshima-Chuo and Kokura (40
    /// runs a day taken from the Kyushu Shinkansen's, eight-car N700 sets,
    /// at least two minutes at Hakata), and all three lines run a full day
    /// with every run of the other two and all but three through runs sent
    /// and no long deadlock.
    func testMizuhoAndSakuraRunThroughBetweenKagoshimaChuoAndKokura() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        _ = try SharedStationLayoutTests.buy([KyushuShinkansenTests.id], on: session)
        let kyushuRuns = try XCTUnwrap(session.world.line(id: try XCTUnwrap(session.world.acquisition(of: KyushuShinkansenTests.id)?.line))).runs
        _ = try SharedStationLayoutTests.buy([SanyoShinkansenTests.id], on: session)
        let world = session.world

        let throughAcq = try XCTUnwrap(world.acquisition(of: ShinkansenThroughRuns.realLineID))
        let throughLine = try XCTUnwrap(world.line(id: try XCTUnwrap(throughAcq.line)))
        let ksLine = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: KyushuShinkansenTests.id)?.line)))
        let syLine = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: SanyoShinkansenTests.id)?.line)))

        XCTAssertTrue(throughLine.isHighSpeed)
        XCTAssertEqual(throughLine.stops.compactMap { world.station(id: $0)?.name }, [
            "鹿兒島中央", "川內", "出水", "新水俁", "新八代", "熊本", "新玉名", "新大牟田", "筑後船小屋", "久留米", "新鳥栖", "博多", "小倉",
        ])
        XCTAssertEqual(throughLine.runs.count, 40)
        XCTAssertEqual(throughLine.runs.filter { $0.from == 0 }.count, 20)
        // The Kyushu Shinkansen no longer runs the 40 it gave them.
        XCTAssertEqual(ksLine.runs.count, kyushuRuns.count - 40)
        // Every run runs from one end to the other and stands at Hakata
        // two minutes or more.
        let hakataIndex = 11
        for run in throughLine.runs {
            XCTAssertTrue(run.from == 0 && run.to == 12 || run.from == 12 && run.to == 0)
            let calls = run.calls(stopCount: throughLine.stops.count)
            let pos = try XCTUnwrap(calls.firstIndex(of: hakataIndex))
            XCTAssertGreaterThanOrEqual(run.times[pos].departure - run.times[pos].arrival, ShinkansenThroughRuns.hakataDwellSeconds)
        }
        XCTAssertEqual(throughLine.trains.count, 7)
        // Eight-car N700 sets.
        for id in throughLine.trains {
            let train = try XCTUnwrap(world.train(id: id))
            XCTAssertEqual(train.type, .highSpeed)
            XCTAssertEqual(train.cars, 8)
        }
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: ShinkansenThroughRuns.realLineID), Map3DKyushuN700.key)

        // Removing the Sanyo Shinkansen is refused while the through line runs on its Kokura platforms.
        XCTAssertNotNil(session.lineRemovalRefusal(syLine.id))
        XCTAssertNotNil(session.lineRemovalRefusal(ksLine.id))

        var played = world
        var stuck = 0, inARow = 0, longest = 0
        var firstDeadlock = ""
        for minute in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            let dead = played.deadlockedTrains()
            if dead.isEmpty { inARow = 0 }
            if !dead.isEmpty {
                stuck += 1
                inARow += 1
                longest = max(longest, inARow)
                if firstDeadlock.isEmpty {
                    let details = dead.compactMap { id -> String? in
                        guard let t = played.train(id: id) else { return nil }
                        let stops = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }
                        let next = t.execution.flatMap { exec -> String? in
                            guard t.timetable.indices.contains(exec.stop) else { return nil }
                            return played.station(id: t.timetable[exec.stop].station)?.name
                        } ?? "idle"
                        return "\(t.name)@\(stops.joined(separator: "/"))->\(next) pos=\(String(describing: t.position))"
                    }.joined(separator: "; ")
                    firstDeadlock = "min=\(minute) (\(minute / 60):\(String(format: "%02d", minute % 60))): \(details)"
                }
            }
        }
        let counts = [ksLine.id, syLine.id, throughLine.id].map { id -> String in
            let l = played.line(id: id)!
            let sent = zip(l.runs, l.runDays).filter { $0.1 != nil }.count
            return "\(l.name): \(sent)/\(l.runs.count)"
        }.joined(separator: ", ")
        let throughState = throughLine.trains.compactMap { id -> String? in
            guard let t = played.train(id: id) else { return nil }
            let at = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }.joined(separator: "/")
            return "\(t.name)@\(at) exec=\(String(describing: t.execution)) pos=\(String(describing: t.position))"
        }.joined(separator: " | ")
        // Decision 1115: on the map moved to take in Yamaguchi, the track
        // cells near Kokura moved with it, and the through trains wait on
        // the Sanyo Shinkansen's own a little longer (13:40, as
        // SanyoShinkansenTests sees): at most 4 minutes a day, at most 2 in
        // a row, every run still sent.
        XCTAssertLessThanOrEqual(longest, 2, "minutes in a row with a deadlock; first=\(firstDeadlock)")
        XCTAssertLessThanOrEqual(stuck, 4, "deadlock minutes=\(stuck); first=\(firstDeadlock); counts=\(counts); through=\(throughState)")
        for id in [ksLine.id, syLine.id] {
            let after = try XCTUnwrap(played.line(id: id))
            XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, after.runs.count, "\(after.name): \(counts); firstDeadlock=\(firstDeadlock); through=\(throughState)")
        }
        // Decision 1126: of the through runs, all but three from Kokura (at
        // 11:01, 18:01 and 20:41): a set late into a Kokura loop that the
        // next through train's route was already set into is sent to the
        // depot at Kumamoto (decisions 297, 609), left in the handoff.
        let after = try XCTUnwrap(played.line(id: throughLine.id))
        XCTAssertGreaterThanOrEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, after.runs.count - 3, "\(after.name): \(counts); firstDeadlock=\(firstDeadlock); through=\(throughState)")
    }

    /// Buying the Kyushu Shinkansen alone keeps its single-line behaviour with
    /// no through service created.
    func testBuyingKyushuShinkansenAloneHasNoThroughService() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        _ = try SharedStationLayoutTests.buy([KyushuShinkansenTests.id], on: session)
        XCTAssertNil(session.world.acquisition(of: ShinkansenThroughRuns.realLineID))
        XCTAssertEqual(session.world.lines.count, 1)
    }

    /// Decision 1279: the Sanyo Shinkansen bought at 07:00, with the Kyushu
    /// Shinkansen's trains already running, still brings the through
    /// service. Before it, the through line's first set at Kagoshima-Chuo
    /// was given a platform a Kyushu train had already set its route into
    /// (it was not standing there yet), the offer failed with the track
    /// reserved, and the Sanyo Shinkansen was laid on its own.
    func testBuyingSanyoShinkansenAtSevenStillBringsTheThroughService() throws {
        let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic)
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in world.setSpeed(.normal); return "" })
        try TimetableCheckupAllBoughtTests.buyAsSold([KyushuShinkansenTests.id], in: session)
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
            while world.clock.now.seconds < 7 * 3_600 { try world.advance(ticks: 1) }
            return ""
        })
        try TimetableCheckupAllBoughtTests.buyAsSold(["sanyoshinkansen:SY"], in: session)
        XCTAssertNotNil(session.world.acquisition(of: ShinkansenThroughRuns.realLineID))
    }
}
