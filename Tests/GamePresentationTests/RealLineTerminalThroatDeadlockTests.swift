@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1835: a line of two ends both main tracks run into, played two
/// whole days a minute a tick under the realistic rules: no train ever
/// waits in a ring, and every run of both ways of both days goes out. The
/// eight ways an end is laid: two or five platform tracks, trains keeping
/// left or right, a track past the platforms or none. The timetable stands
/// a train on every platform track overnight and sends one in as another
/// leaves, all day.
@MainActor
final class RealLineTerminalThroatDeadlockTests: XCTestCase {
    typealias Fixture = RealLineTerminalThroatFixture

    func testTwoTracksKeepingLeftNoTail() throws { try play(.left, tracks: 2, tail: .none) }
    func testTwoTracksKeepingLeftWithATail() throws { try play(.left, tracks: 2, tail: .single) }
    func testTwoTracksKeepingRightNoTail() throws { try play(.right, tracks: 2, tail: .none) }
    func testTwoTracksKeepingRightWithATail() throws { try play(.right, tracks: 2, tail: .single) }
    func testFiveTracksKeepingLeftNoTail() throws { try play(.left, tracks: 5, tail: .none) }
    func testFiveTracksKeepingLeftWithATail() throws { try play(.left, tracks: 5, tail: .single) }
    func testFiveTracksKeepingRightNoTail() throws { try play(.right, tracks: 5, tail: .none) }
    func testFiveTracksKeepingRightWithATail() throws { try play(.right, tracks: 5, tail: .single) }

    private func play(_ side: Fixture.Side, tracks: Int, tail: RealLineTerminalThroat.Tail) throws {
        let session = try Fixture.session(side, tracks: tracks)
        let offer = Fixture.offer(side, in: session, throats: Fixture.throats(side, tracks: tracks, tail: tail))
        XCTAssertNotNil(offer.acquisition, offer.problem ?? "")
        XCTAssertTrue(session.acquireRealLine(offer))
        var world = session.world
        XCTAssertTrue(world.isTrafficControlEnabled, "the realistic rules' block signals, where a deadlock can be")
        XCTAssertEqual(world.trains.count, 2 * tracks)
        XCTAssertEqual(try XCTUnwrap(world.lines.first).keepsRight, side == .right)

        var deadlocked = 0, firstDeadlock: Int64?, minutes = 0
        for day in Int64(0)..<2 {
            while world.clock.now.seconds < (day + 1) * GameTime.secondsPerDay {
                try world.advance(ticks: 1)
                minutes += 1
                if !world.deadlockedTrains().isEmpty {
                    deadlocked += 1
                    firstDeadlock = firstDeadlock ?? world.clock.now.seconds
                }
            }
            let line = try XCTUnwrap(world.lines.first)
            XCTAssertEqual(RunsNotSent.on(day, of: line, at: world.clock.now), [], "day \(day)")
            for outbound in [true, false] {
                let ways = line.runs.indices.filter { line.runs[$0].isOutbound == outbound }
                XCTAssertFalse(ways.isEmpty)
                XCTAssertTrue(ways.allSatisfy { line.runDays[$0] == day }, "day \(day), \(outbound ? "out" : "back")")
            }
        }
        XCTAssertEqual(minutes, 48 * 60)
        XCTAssertEqual(deadlocked, 0, "minutes with a deadlock, the first at \(firstDeadlock ?? 0) s")
    }
}
