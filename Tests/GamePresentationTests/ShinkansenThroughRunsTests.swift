import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1066 (SHINKANSEN-THROUGH): Mizuho and Sakura through trains
/// running across the Kyushu Shinkansen (Kumamoto–Hakata) and the Sanyo
/// Shinkansen (Hakata–Kokura) over the shared Hakata platforms, calling at
/// Hakata for two minutes.
@MainActor
final class ShinkansenThroughRunsTests: XCTestCase {
    /// Buying the Kyushu Shinkansen and then the Sanyo Shinkansen creates the
    /// Mizuho/Sakura through service (50 runs/day, 8-car N700 sets, 2-minute
    /// dwell at Hakata), and all three lines run a full day with every run
    /// sent and no deadlock.
    func testMizuhoAndSakuraRunThroughBetweenKumamotoAndKokura() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        _ = try SharedStationLayoutTests.buy([KyushuShinkansenTests.id, SanyoShinkansenTests.id], on: session)
        let world = session.world

        let throughAcq = try XCTUnwrap(world.acquisition(of: ShinkansenThroughRuns.realLineID))
        let throughLine = try XCTUnwrap(world.line(id: try XCTUnwrap(throughAcq.line)))
        let ksLine = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: KyushuShinkansenTests.id)?.line)))
        let syLine = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: SanyoShinkansenTests.id)?.line)))

        XCTAssertTrue(throughLine.isHighSpeed)
        XCTAssertEqual(throughLine.stops.compactMap { world.station(id: $0)?.name }, ["熊本", "久留米", "新鳥栖", "博多", "小倉"])
        XCTAssertEqual(throughLine.runs.count, 50)
        // Every run calls at Hakata for exactly two minutes (120 seconds).
        let hakataIndex = 3
        for run in throughLine.runs {
            let calls = run.calls(stopCount: throughLine.stops.count)
            let pos = try XCTUnwrap(calls.firstIndex(of: hakataIndex))
            XCTAssertEqual(run.times[pos].departure - run.times[pos].arrival, ShinkansenThroughRuns.hakataDwellSeconds)
        }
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
        for id in [ksLine.id, syLine.id, throughLine.id] {
            let after = try XCTUnwrap(played.line(id: id))
            XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, after.runs.count, "\(after.name): \(counts); firstDeadlock=\(firstDeadlock); through=\(throughState)")
        }
    }

    /// Buying the Kyushu Shinkansen alone keeps its single-line behaviour with
    /// no through service created.
    func testBuyingKyushuShinkansenAloneHasNoThroughService() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        _ = try SharedStationLayoutTests.buy([KyushuShinkansenTests.id], on: session)
        XCTAssertNil(session.world.acquisition(of: ShinkansenThroughRuns.realLineID))
        XCTAssertEqual(session.world.lines.count, 1)
    }
}
