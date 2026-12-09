import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1270 (SANYO-THROUGH-DEADLOCK): a new game on Fukuoka's map
/// whose player buys the subway, then the Kyushu Shinkansen, then the
/// Sanyo Shinkansen in the first morning, each after 04:00, so each runs
/// from the next day's first train (``LineAcquisition/firstServiceDay(at:)``).
///
/// Build 166 showed the Mizuho and Sakura through trains 6 and 7 marked
/// stuck on the Kokura side at 07:47 of the first day, the game slowed to
/// 10× by itself (decision 1206), no deadlock counted. Bought at 00:00
/// (as every whole-day checkup buys), none of it shows: the lines run
/// that day.
///
/// What it was: the two sets placed at Kokura for the next morning's 06:45
/// and 07:01 were counted against the runs of the day into Kokura, none of
/// which left (the line runs from tomorrow), so they were two too many and
/// waited all day for a siding in Kumamoto's depot, 150 km away, or went
/// there; and a train waiting for a depot siding, in nobody's way, was
/// marked stuck (as the trains standing at platforms every night were).
@MainActor
final class SanyoThroughDeadlockTests: XCTestCase {
    /// The morning's purchases, by the clock second each is made at.
    private static let morning: [(at: Int64, ids: [String])] = [
        (5 * 3_600, ["fksubway:K", "fksubway:H"]),
        (5 * 3_600, ["fksubway:N"]),
        (6 * 3_600, ["kyushushinkansen:KS"]),
        (7 * 3_600, ["sanyoshinkansen:SY"]),
    ]

    /// What a game showed, minute by minute.
    private struct Seen {
        /// Minutes with a train marked stuck, by game day, and the first
        /// of them.
        var stuckMinutes: [Int64: Int] = [:]
        var firstStuck: String?
        /// Of those, the minutes with no deadlock: a train marked stuck
        /// that stands in none.
        var stuckWithoutDeadlock = 0
        /// Minutes with a deadlock among the waiting trains, by game day.
        var deadlockMinutes: [Int64: Int] = [:]
        var deadlocks: [String] = []
        /// Minutes at which asking the held departures and the waits
        /// together (decision 1254) and each by itself differed.
        var sharedDiffers: [String] = []
        var minutes = 0
    }

    private static func clock(_ seconds: Int64) -> String {
        let second = seconds % GameTime.secondsPerDay
        return String(format: "day %d %02d:%02d", seconds / GameTime.secondsPerDay, second / 3_600, second % 3_600 / 60)
    }

    /// A new game on Fukuoka's map under the realistic rules, as the
    /// launcher starts it, played a minute a tick to clock second `until`,
    /// buying `purchases` on the way as a player does.
    private func play(_ purchases: [(at: Int64, ids: [String])], until: Int64) throws -> (session: GameSession, seen: Seen) {
        let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic)
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
            world.setSpeed(.normal)
            return ""
        })
        var left = purchases
        var seen = Seen()
        while session.world.clock.now.seconds < until {
            while let next = left.first, next.at <= session.world.clock.now.seconds {
                left.removeFirst()
                try TimetableCheckupAllBoughtTests.buyAsSold(next.ids, in: session)
            }
            XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
                try world.advance(ticks: 1)
                return ""
            }, session.message?.text ?? "")
            let world = session.world
            guard !world.trains.isEmpty else { continue }
            let now = Self.clock(world.clock.now.seconds)
            let (held, waits) = world.heldDeparturesAndRouteWaits()
            // Decision 1254: asked together, with one memo, they are what
            // each is asked by itself.
            if held != world.heldDepartures() || waits != world.routeWaits() { seen.sharedDiffers.append(now) }
            let stuck = world.situationAlerts(held: held, waits: waits).compactMap { alert -> String? in
                guard case .trainStuck(let id) = alert.kind else { return nil }
                let at = world.stationsStoppedAt(by: id).first.flatMap { world.station(id: $0)?.name } ?? "on the line"
                return "\(world.train(id: id)?.name ?? "?") at \(at)"
            }
            let day = world.clock.now.seconds / GameTime.secondsPerDay
            let deadlocked = waits.contains(where: \.isDeadlocked)
            if !stuck.isEmpty {
                seen.stuckMinutes[day, default: 0] += 1
                if !deadlocked { seen.stuckWithoutDeadlock += 1 }
                if seen.firstStuck == nil { seen.firstStuck = "\(now): \(stuck.joined(separator: ", "))" }
            }
            if deadlocked {
                seen.deadlockMinutes[day, default: 0] += 1
                seen.deadlocks.append(now)
            }
            seen.minutes += 1
        }
        return (session, seen)
    }

    /// The through line's trains standing at its last stop, Kokura,
    /// without a service.
    private func setsAtKokura(_ world: GameWorld) throws -> Int {
        let through = try XCTUnwrap(world.acquisition(of: ShinkansenThroughRuns.realLineID)?.line.flatMap { world.line(id: $0) }, "the through line")
        let kokura = try XCTUnwrap(through.stops.last)
        return through.assignedTrains.count { id in
            world.train(id: id)?.execution == nil && world.stationsStoppedAt(by: id).contains(kokura)
        }
    }

    /// The first morning, to 08:00: nothing is marked stuck, nothing is
    /// deadlocked, and the two sets wait at Kokura for the next morning.
    /// (Before: nine trains marked stuck at 07:47, the through trains 6
    /// and 7 at Kokura among them.)
    func testTheFirstMorningOfLinesBoughtForTomorrow() throws {
        let (session, seen) = try play(Self.morning, until: 8 * 3_600)
        let world = session.world
        XCTAssertEqual(seen.stuckMinutes, [:], "marked stuck first at \(seen.firstStuck ?? "")")
        XCTAssertEqual(seen.deadlocks, [])
        XCTAssertEqual(seen.sharedDiffers, [], "held departures and waits asked together differ from each asked by itself")
        XCTAssertEqual(try setsAtKokura(world), 2, "the sets for the 06:45 and the 07:01 from Kokura")
        for id in ["kyushushinkansen:KS", "sanyoshinkansen:SY", ShinkansenThroughRuns.realLineID] {
            XCTAssertEqual(world.acquisition(of: id)?.firstServiceDay, 1, id)
        }
    }

    /// `TIMETABLE_CHECKUP=1` (some 25 minutes of debug GamePresentation):
    /// the same game to the end of its second day of trains (the day it
    /// was bought, then days 1 and 2). The day it was bought and day 1
    /// have no minute with a train marked stuck or a deadlock. Day 2 has
    /// one, at 12:20, which is not this decision's: the through train into
    /// Kagoshima-Chuo meets the Kyushu Shinkansen's spare set standing at
    /// its platform, which leaves for Sendai's sidings the minute after
    /// (decision 1242 found it in the game bought at 00:00, on the second
    /// day as here; to be mended with that decision's other dispatch
    /// debts, and this budget then lowered to none). No train is marked
    /// stuck but in that deadlock, asking the held departures and the
    /// waits together is asking each by itself every minute, and the first
    /// two through runs out of Kokura left on day 2.
    func testTheFirstTwoDaysOfLinesBoughtForTomorrow() throws {
        guard ProcessInfo.processInfo.environment["TIMETABLE_CHECKUP"] != nil else {
            throw XCTSkip("Set TIMETABLE_CHECKUP=1 for the two whole days (decision 1270).")
        }
        let (session, seen) = try play(Self.morning, until: 3 * GameTime.secondsPerDay)
        let text = "SANYO_THROUGH_DEADLOCK \(seen.minutes) minutes: stuck by day \(seen.stuckMinutes.sorted { $0.key < $1.key }) "
            + "(first \(seen.firstStuck ?? "none"); \(seen.stuckWithoutDeadlock) in no deadlock), deadlocks \(seen.deadlocks), "
            + "shared differs \(seen.sharedDiffers.count)\n"
        FileHandle.standardError.write(Data(text.utf8))
        for day in [Int64(0), 1] {
            XCTAssertEqual(seen.stuckMinutes[day] ?? 0, 0, "day \(day): marked stuck first at \(seen.firstStuck ?? "")")
            XCTAssertEqual(seen.deadlockMinutes[day] ?? 0, 0, "day \(day): deadlocked at \(seen.deadlocks)")
        }
        XCTAssertEqual(seen.stuckWithoutDeadlock, 0, "marked stuck in no deadlock, first at \(seen.firstStuck ?? "")")
        XCTAssertLessThanOrEqual(seen.deadlockMinutes[2] ?? 0, 1, "day 2: deadlocked at \(seen.deadlocks); main has the minute at 12:20 (decision 1242)")
        if seen.deadlockMinutes[2] == nil {
            FileHandle.standardError.write(Data("  better than main: day 2 has no deadlock; make its budget 0 (decision 1270)\n".utf8))
        }
        XCTAssertEqual(seen.sharedDiffers, [], "held departures and waits asked together differ from each asked by itself")
        let world = session.world
        let through = try XCTUnwrap(world.acquisition(of: ShinkansenThroughRuns.realLineID)?.line.flatMap { world.line(id: $0) })
        let kokura = through.stops.count - 1
        let first = through.runs.indices.filter { through.runs[$0].from == kokura }.sorted {
            through.runs[$0].start(onDay: 2) < through.runs[$1].start(onDay: 2)
        }.prefix(2)
        XCTAssertEqual(first.count, 2)
        for run in first {
            XCTAssertEqual(through.runDays[run], 2, "the run from Kokura at \(Self.clock(through.runs[run].start(onDay: 2))) left on day 2")
        }
    }

    /// A train waiting for a depot siding is marked stuck only while
    /// another train waits for it: alone, it stands where it is as on a
    /// siding. A train with no way on is marked either way (decision 497,
    /// P2-7).
    func testATrainWaitingForADepotSidingIsMarkedOnlyInAnothersWay() throws {
        var world = try makeWorld(width: 36_864, height: 12_288, balance: 100_000_000)
        try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        try world.buildTrackNode(at: WorldCoordinate(x: 33_792, y: 4_096))
        try world.buildTrackEdge(from: .node(1), to: .node(2))
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 3_072, y: 8_192)).id
        var placed: [TrainID] = []
        for (name, offset) in [("Parked", Int64(3_072)), ("Other", 20_480)] {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 1_024)
            placed.append(id)
        }
        let (parked, other) = (placed[0], placed[1])
        func stuck(_ held: [TrainID: HeldDeparture], _ waits: [RouteWait]) -> [TrainID] {
            world.situationAlerts(held: held, waits: waits).compactMap { alert in
                if case .trainStuck(let id) = alert.kind { id } else { nil }
            }
        }
        XCTAssertEqual(stuck([parked: .depotFull(depot)], []), [], "in nobody's way")
        XCTAssertEqual(stuck([parked: .noRoute(to: depot)], []), [parked])
        let wait = RouteWait(train: other, holder: parked, contested: [], isDeadlocked: false)
        XCTAssertEqual(stuck([parked: .depotFull(depot)], [wait]), [other, parked], "the train waiting for it, and it")
        XCTAssertEqual(world.standingStill(parked, held: .depotFull(depot))?.text(in: .english), "Depot has no free siding")
    }
}
