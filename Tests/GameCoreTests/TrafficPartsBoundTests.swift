@testable import GameCore
import XCTest

/// Decision 2606: what a traffic plan keeps for the next one stays small. A
/// run's timetable has the day's own times in it, so each run is a new key:
/// the points of every run there ever was were kept (up to 20,000), and each
/// table was held by the plan kept for its waits as well as by the parts, so
/// every entry a plan added copied it whole.
final class TrafficPartsBoundTests: XCTestCase {
    /// Decision 366's line (``LocalPassTests``), each train's timetable put
    /// on by an hour 500 times: no two runs of a train are the same.
    func testRunsThatAreOverAreLetGo() throws {
        var world = try LocalPassTests.running(loopBetween: false).world
        // Two minutes in, both the stopping train and the express are under way.
        try world.advance(ticks: 1_200)
        var parts = GameWorld.TrafficParts(), paths = GameWorld.PathMemo()
        var core: GameWorld.TrafficCore?
        var services = 0, seen: Set<GameWorld.TrafficParts.Run> = []
        for round in 0..<500 {
            for index in world.trains.indices {
                world.trains[index].timetable = world.trains[index].timetable.map {
                    ScheduledStop(station: $0.station, arrival: GameTime(seconds: $0.arrival.seconds + 3_600),
                                  departure: GameTime(seconds: $0.departure.seconds + 3_600), reverses: $0.reverses)
                }
            }
            let plan = world.trafficPlan(parts: &parts, paths: &paths, core: &core)
            services = max(services, plan.services.count)
            for service in plan.services {
                seen.insert(GameWorld.TrafficParts.Run(service.train, cycle: service.train.execution?.cycle ?? service.train.trafficVisits.last?.cycle ?? 0))
            }
            let most = max(256, plan.services.count * 4)
            XCTAssertLessThanOrEqual(parts.points.count, most, "round \(round)")
            XCTAssertLessThanOrEqual(parts.nominal.count, most, "round \(round)")
            if round.isMultiple(of: 50) {
                var freshParts = GameWorld.TrafficParts(), freshPaths = GameWorld.PathMemo()
                let fresh = world.trafficPlan(parts: &freshParts, paths: &freshPaths)
                XCTAssertEqual(plan.waits, fresh.waits, "round \(round)")
                XCTAssertEqual(plan.services.map(\.points), fresh.services.map(\.points), "round \(round)")
            }
        }
        XCTAssertGreaterThanOrEqual(services, 2)
        XCTAssertGreaterThanOrEqual(seen.count, 1_000, "each round's runs were new")
    }

    /// The tables are the parts' alone: neither the meets and overtakes kept
    /// nor the plan kept for its waits holds them too, and the next plan
    /// still has them.
    func testTheTablesAreHeldOnce() throws {
        var world = try LocalPassTests.running(loopBetween: true).world
        var memo = GameWorld.DirectionMemo()
        var nominal = 0
        for _ in 0..<120 {
            try world.advance(ticks: 10)
            _ = world.trafficPlan(memo: &memo)
            let core = try XCTUnwrap(memo.trafficCore), kept = try XCTUnwrap(memo.traffic)
            for plan in [core.plan, kept.plan] {
                XCTAssertTrue(plan.tracks.isEmpty && plan.hasSiding.isEmpty && plan.nominal.isEmpty)
                XCTAssertTrue(plan.corridorSpecs.isEmpty && plan.trackSpecs.isEmpty)
            }
            XCTAssertGreaterThanOrEqual(memo.trafficParts.nominal.count, nominal, "none is lost")
            nominal = memo.trafficParts.nominal.count
        }
        XCTAssertGreaterThan(nominal, 0)
        XCTAssertFalse(memo.trafficParts.hasSiding.isEmpty)
        XCTAssertFalse(memo.trafficParts.trackSpecs.isEmpty)
    }
}
