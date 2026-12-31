import GameCore
@testable import GamePresentation
import XCTest

final class LineCapacityAdvisorTests: XCTestCase {
    func testReferenceCeilingUsesSecondsAndFloorsOnlyOnce() {
        XCTAssertEqual(LineCapacityAdvisor.fleetCeiling(tph: 42, cycleSeconds: 600), 7)
        XCTAssertEqual(LineCapacityAdvisor.fleetCeiling(tph: 28, cycleSeconds: 1_200), 9)
        XCTAssertEqual(LineCapacityAdvisor.fleetCeiling(tph: 12, cycleSeconds: 281), 0)
        XCTAssertEqual(LineCapacityAdvisor.fleetCeiling(tph: .max, cycleSeconds: 3_600), .max)
        XCTAssertNil(LineCapacityAdvisor.fleetCeiling(tph: .max, cycleSeconds: 3_601))
        XCTAssertNil(LineCapacityAdvisor.fleetCeiling(tph: .max, cycleSeconds: .max))
        XCTAssertNil(LineCapacityAdvisor.fleetCeiling(tph: -1, cycleSeconds: 600))
    }

    private func plan(seconds: Int64, trains: Int, maximum: Int, reference: Int64? = nil) -> LineCapacityAdvisor? {
        LineCapacityAdvisor(
            cycleSeconds: seconds, isRing: false, assignedTrainsets: trains, maximumTrainsets: maximum,
            bottleneck: .minimumHeadway, vehicleReferenceTPH: reference
        )
    }

    func testMissingLineOrInvalidCycleIsUnavailable() throws {
        let world = try makeWorld()
        XCTAssertNil(world.lineCapacityAdvice(LineID(rawValue: 1)))
        XCTAssertNil(LineCapacityAdvisor.fleetCeiling(tph: 42, cycleSeconds: 0))
        XCTAssertNil(plan(seconds: 0, trains: 2, maximum: 5))
        XCTAssertNil(plan(seconds: -1, trains: 2, maximum: 5))
        let empty = try XCTUnwrap(plan(seconds: 600, trains: 0, maximum: 5))
        XCTAssertNil(empty.referenceFleetCeiling)
        XCTAssertNil(empty.current.headwayMinutes)
        XCTAssertEqual(empty.current.tph, 0)
        XCTAssertEqual(empty.marginalTPH, 6)
        XCTAssertNil(empty.headwayReductionMinutes)
    }

    func testClassComparisonDoesNotOverrideTheLineOrLimitTheGain() throws {
        let low = try XCTUnwrap(plan(seconds: 600, trains: 4, maximum: 5, reference: 12))
        let high = try XCTUnwrap(plan(seconds: 600, trains: 4, maximum: 5, reference: 42))
        XCTAssertEqual(low.referenceFleetCeiling, 2)
        XCTAssertEqual(high.referenceFleetCeiling, 7)
        XCTAssertEqual(low.current, high.current)
        XCTAssertEqual(low.addingOne, high.addingOne)
        XCTAssertEqual(low.current.headwayMinutes, 3) // 10 minutes across four trains, rounded up.
        XCTAssertEqual(low.current.tph, 20)
        XCTAssertEqual(low.addingOne.headwayMinutes, ServiceLine.minimumHeadwayMinutes)
        XCTAssertEqual(low.addingOne, low.lineLimit)
        XCTAssertEqual(low.marginalTPH, 10)
        XCTAssertEqual(low.headwayReductionMinutes, 1)
        XCTAssertEqual(low.estimatedTransitionSeconds, 600)
        let short = try XCTUnwrap(plan(seconds: 281, trains: 2, maximum: 2))
        XCTAssertEqual(short.corridorLimit?.tph, 30)
        XCTAssertEqual(short.lineLimit.tph, 20, "two trains cannot evenly cover a five-minute cycle every two minutes")
        XCTAssertEqual(short.marginalTPH, 0)
    }

    func testLongCycleAndRoundingCanImproveHeadwayWithoutChangingWholeTPH() throws {
        let plan = try XCTUnwrap(plan(seconds: 7_201, trains: 3, maximum: 60))
        XCTAssertEqual(plan.estimatedTransitionSeconds, 5_400)
        XCTAssertEqual(plan.current.headwayMinutes, 41)
        XCTAssertEqual(plan.addingOne.headwayMinutes, 31)
        XCTAssertEqual(plan.headwayReductionMinutes, 10)
        XCTAssertEqual(plan.marginalTPH, 0)
    }

    func testRingCountsOnlyCompletePairsAndCanHaveZeroCapacity() throws {
        var world = DemoWorld.make(in: .english)
        try world.setTrafficControl(false)
        let ring = try XCTUnwrap(world.lines.first(where: \.isRing))
        let pair = try XCTUnwrap(world.lineCapacityAdvice(ring.id))
        XCTAssertEqual(pair.current.headwayMinutes, 8)
        XCTAssertEqual(pair.current.tph, 7)
        XCTAssertEqual(pair.addingOne, pair.current)
        let third = try world.purchaseTrain(named: "Third").id
        try world.assignTrain(third, to: ring.id)
        let odd = try XCTUnwrap(world.lineCapacityAdvice(ring.id))
        XCTAssertEqual(odd.current, pair.current)
        XCTAssertEqual(odd.addingOne.headwayMinutes, 4)
        XCTAssertEqual(odd.marginalTPH, 8)

        // Leave just the platforms on one physical circle. The two arcs
        // between stations cannot carry a simultaneous pair of opposed laps.
        let lap = try XCTUnwrap(world.lineJourney(ring.id))
        let circle = Set(lap.legs.flatMap { $0.path.traversals.map(\.edge) })
        for stop in ring.stops {
            for platform in world.trackPlatforms(of: stop) where !circle.contains(platform.edge) {
                try world.removeTrackPlatform(stop, on: platform.edge, from: platform.start)
            }
        }
        try world.setTrafficControl(true)
        let blocked = try XCTUnwrap(world.lineCapacityAdvice(ring.id, vehicleReferenceTPH: 42))
        XCTAssertEqual(blocked.bottleneck, .sharedRing)
        XCTAssertNil(blocked.corridorLimit)
        XCTAssertEqual(blocked.maximumTrainsets, 0)
        XCTAssertEqual(blocked.lineLimit.tph, 0)
        XCTAssertNil(blocked.addingOne.headwayMinutes)
        XCTAssertEqual(blocked.marginalTPH, 0)
    }

    /// Three stops on single track. A siding beside the middle stop only
    /// allows a meet once it too has a platform. The eastern leg is longer.
    private func corridor() throws -> (GameWorld, LineID, StationID) {
        var world = try makeWorld(width: 36_864, height: 12_288, balance: 100_000_000)
        for (x, y) in [(1_024, 4_096), (9_216, 4_096), (25_600, 4_096), (33_792, 4_096),
                       (13_312, 6_144), (21_504, 6_144)] as [(Int64, Int64)] {
            try world.buildTrackNode(at: .init(x: x, y: y))
        }
        for i in 1...3 { try world.buildTrackEdge(from: .node(i), to: .node(i + 1)) }
        try world.buildTrackEdge(from: .node(2), to: .node(5), curve: .cubic(.init(x: 11_264, y: 4_096), .init(x: 11_264, y: 6_144)))
        try world.buildTrackEdge(from: .node(5), to: .node(6))
        try world.buildTrackEdge(from: .node(6), to: .node(3), curve: .cubic(.init(x: 23_552, y: 6_144), .init(x: 23_552, y: 4_096)))
        let west = try world.buildStation(named: "West", at: .init(x: 7_168, y: 8_192)).id
        let middle = try world.buildStation(named: "Middle", at: .init(x: 17_408, y: 8_192)).id
        let east = try world.buildStation(named: "East", at: .init(x: 31_744, y: 8_192)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 5_120, to: 7_168)
        try world.addTrackPlatform(middle, on: .edge(2), from: 7_168, to: 9_216)
        try world.addTrackPlatform(east, on: .edge(3), from: 5_120, to: 7_168)
        let id = try world.createLine(named: "Main", stops: [west, middle, east]).id
        let first = try world.purchaseTrain(named: "First").id
        try world.assignTrain(first, to: id)
        return (world, id, middle)
    }

    func testSharedBidirectionalTrackConsumesOneRoundTripAndLeavesWorldUnchanged() throws {
        var (world, id, _) = try corridor()
        let free = try XCTUnwrap(world.lineCapacityAdvice(id))
        XCTAssertEqual(free.bottleneck, .minimumHeadway)
        XCTAssertGreaterThan(free.marginalTPH, 0)
        try world.setTrafficControl(true)
        let before = world
        let journey = try XCTUnwrap(world.lineJourney(id))
        let shared = try XCTUnwrap(world.lineCapacityAdvice(id, vehicleReferenceTPH: 42))
        XCTAssertEqual(shared.bottleneck, .sharedSingleTrack(stops: 0...2, occupancySeconds: journey.roundTripSeconds))
        XCTAssertEqual(shared.maximumTrainsets, 1)
        XCTAssertEqual(shared.current.headwayMinutes, journey.roundTripMinutes)
        XCTAssertEqual(shared.current.tph, 60 / journey.roundTripMinutes)
        XCTAssertEqual(shared.current, shared.lineLimit)
        XCTAssertEqual(shared.corridorLimit, shared.lineLimit)
        XCTAssertEqual(shared.marginalTPH, 0)
        XCTAssertEqual(shared.headwayReductionMinutes, 0)
        XCTAssertEqual(world.lineCapacityAdvice(id, vehicleReferenceTPH: 42), shared)
        XCTAssertEqual(world, before)
    }

    func testNoRegularForecastForFixedRunsOrABrokenJourney() throws {
        var (world, id, middle) = try corridor()
        try world.setLineRuns(id, to: [LineRun(from: 0, to: 2, times: [
            .init(arrival: 600, departure: 600), .init(arrival: 900, departure: 960),
            .init(arrival: 1_200, departure: 1_200),
        ])])
        XCTAssertNil(world.lineCapacityAdvice(id))
        try world.setLineRuns(id, to: [])
        try world.removeTrackPlatform(middle, on: .edge(2), from: 7_168)
        XCTAssertNil(world.lineCapacityAdvice(id))
    }

    func testPassingPlatformSplitsTheBlockAndExposesTheNarrowerHalf() throws {
        var (world, id, middle) = try corridor()
        try world.addTrackPlatform(middle, on: .edge(5), from: 3_072, to: 5_120)
        try world.setTrafficControl(true)
        let journey = try XCTUnwrap(world.lineJourney(id))
        let east = journey.legs[1].seconds + journey.legs[2].seconds + 120 + 30
        let advice = try XCTUnwrap(world.lineCapacityAdvice(id))
        XCTAssertEqual(advice.bottleneck, .sharedSingleTrack(stops: 1...2, occupancySeconds: east))
        XCTAssertEqual(advice.corridorLimit?.headwayMinutes, (east + 59) / 60)
        XCTAssertEqual(advice.maximumTrainsets, world.lineMaximumTrains(id))
    }

    func testPatternTrainConstrainsPassingButDoesNotJoinTheMainFleet() throws {
        var (world, id, middle) = try corridor()
        try world.addTrackPlatform(middle, on: .edge(5), from: 3_072, to: 3_584)
        let express = try world.addLinePattern(id, calling: [0, 2])
        let longer = try world.purchaseTrain(named: "Express").id
        try world.setTrainCars(longer, to: 2)
        try world.assignTrain(longer, to: id, pattern: express)
        try world.setTrafficControl(true)
        let advice = try XCTUnwrap(world.lineCapacityAdvice(id))
        XCTAssertEqual(advice.assignedTrainsets, 1)
        XCTAssertEqual(advice.bottleneck, .sharedSingleTrack(stops: 0...2, occupancySeconds: advice.cycleSeconds))
    }
}
