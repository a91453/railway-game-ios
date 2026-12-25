import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1254 (`ASYNC-MAP-ALERTS-PASSING-LOOP-AND-WATCHDOG`):
/// verifies bit-identical equivalence, shared query memos, off-main-actor
/// save-open map reads, topology-cached passing-loop hints, and cooperative
/// cancellation.
@MainActor
final class AsyncMapAlertsAndPassingLoopTests: XCTestCase {
    // MARK: - Helpers

    /// Single-track west-to-east line with a passing loop on track 2 and two
    /// opposing trains that deadlock under traffic control, plus an unserved
    /// 4.5-star attraction and a second double-track corridor.
    private func deadlockAndSightWorld() throws -> (
        world: GameWorld,
        singleLine: LineID,
        doubleLine: LineID,
        westTrain: TrainID,
        eastTrain: TrainID,
        doubleTrain: TrainID,
        sightID: AttractionID
    ) {
        var world = try makeWorld(width: 96_000, height: 32_000, balance: 20_000_000, speed: .paused)
        // Single-track corridor: West (e1) -- midEdge (e2) -- East (e3)
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 2_000, y: 12_000))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 8_000, y: 12_000))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 24_000, y: 12_000))
        let n4 = try world.buildTrackNode(at: WorldCoordinate(x: 30_000, y: 12_000))
        let westEdge = try world.buildTrackEdge(from: n1, to: n2)
        _ = try world.buildTrackEdge(from: n2, to: n3)
        let eastEdge = try world.buildTrackEdge(from: n3, to: n4)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 5_000, y: 12_500)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 27_000, y: 12_500)).id
        try world.addTrackPlatform(west, on: westEdge, from: 1_000, to: 5_000)
        try world.addTrackPlatform(east, on: eastEdge, from: 1_000, to: 5_000)

        let singleLine = try world.createLine(named: "Single", stops: [west, east]).id
        let westTrain = try world.purchaseTrain(named: "W1").id
        let eastTrain = try world.purchaseTrain(named: "E1").id
        try world.assignTrain(westTrain, to: singleLine)
        try world.assignTrain(eastTrain, to: singleLine)
        try world.placeTrain(westTrain, at: .onEdge(TrackTraversal(edge: westEdge, direction: .forward), offset: 4_500))
        try world.placeTrain(eastTrain, at: .onEdge(TrackTraversal(edge: eastEdge, direction: .backward), offset: 4_500))
        try world.setTrafficControl(true)

        // Separate double-track corridor: North == South
        let d1 = try world.buildTrackNode(at: WorldCoordinate(x: 2_000, y: 4_000))
        let d2 = try world.buildTrackNode(at: WorldCoordinate(x: 24_000, y: 4_000))
        let d3 = try world.buildTrackNode(at: WorldCoordinate(x: 2_000, y: 5_000))
        let d4 = try world.buildTrackNode(at: WorldCoordinate(x: 24_000, y: 5_000))
        let trackA = try world.buildTrackEdge(from: d1, to: d2)
        let trackB = try world.buildTrackEdge(from: d3, to: d4)
        let north = try world.buildStation(named: "North", at: PlanPoint(x: 4_000, y: 4_500)).id
        let south = try world.buildStation(named: "South", at: PlanPoint(x: 22_000, y: 4_500)).id
        try world.addTrackPlatform(north, on: trackA, from: 1_000, to: 4_000)
        try world.addTrackPlatform(north, on: trackB, from: 1_000, to: 4_000)
        try world.addTrackPlatform(south, on: trackA, from: 18_000, to: 21_000)
        try world.addTrackPlatform(south, on: trackB, from: 18_000, to: 21_000)

        let doubleLine = try world.createLine(named: "Double", stops: [north, south]).id
        let doubleTrain = try world.purchaseTrain(named: "D1").id
        try world.assignTrain(doubleTrain, to: doubleLine)
        try world.placeTrain(doubleTrain, at: .onEdge(TrackTraversal(edge: trackA, direction: .forward), offset: 3_500))

        let sightID = AttractionID(rawValue: 1)
        world.setTourism([
            Attraction(
                id: sightID,
                name: "遠方燈塔",
                englishName: "Far Lighthouse",
                point: PlanPoint(x: 90_000, y: 28_000),
                kind: .town,
                baseStars: 450
            ),
        ])

        // Advance one tick so trains start moving into the deadlock on Single.
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        world.setSpeed(.paused)
        return (world, singleLine, doubleLine, westTrain, eastTrain, doubleTrain, sightID)
    }

    private func makeWait(_ train: TrainID, deadlocked: Bool = false) -> TrafficOverlay.Wait {
        let point = WorldCoordinate(x: 0, y: 0)
        return TrafficOverlay.Wait(
            train: train,
            holder: TrainID(rawValue: 999),
            isDeadlocked: deadlocked,
            contested: .init(),
            from: point,
            to: point,
            heading: PlanVector(dx: 1, dy: 0)
        )
    }

    // MARK: - Part A.1: Shared Query Memo & Depot Sidings Equivalence

    func testDepotSidingsCacheMatchesUncachedAcrossAllEdgesIncludingSharedMultiDepotEdge() throws {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 10_000_000, speed: .paused)
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_000, y: 8_000))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 8_000))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 20_000, y: 8_000))
        let n4 = try world.buildTrackNode(at: WorldCoordinate(x: 30_000, y: 8_000))
        let e1 = try world.buildTrackEdge(from: n1, to: n2)
        let e2 = try world.buildTrackEdge(from: n2, to: n3)
        let e3 = try world.buildTrackEdge(from: n3, to: n4)

        let regular = try world.buildStation(named: "Main", at: PlanPoint(x: 2_000, y: 8_500)).id
        let depotA = try world.buildStation(named: "Depot A", at: PlanPoint(x: 12_000, y: 8_500)).id
        let depotB = try world.buildStation(named: "Depot B", at: PlanPoint(x: 24_000, y: 8_500)).id
        try world.setStationDepot(depotA, to: true)
        try world.setStationDepot(depotB, to: true)
        try world.addTrackPlatform(regular, on: e1, from: 500, to: 3_500)
        try world.addTrackPlatform(depotA, on: e2, from: 500, to: 3_500)
        // Shared edge e2 has platforms of both depotA and depotB, while e3 has depotB only.
        try world.addTrackPlatform(depotB, on: e2, from: 5_000, to: 8_000)
        try world.addTrackPlatform(depotB, on: e3, from: 500, to: 3_500)

        var cache: GameWorld.PathMemo.DepotSidings?
        for edge in [e1, e2, e3] {
            let uncached = world.sidings(except: edge)
            let cachedFirst = world.sidings(except: edge, cache: &cache)
            let cachedSecond = world.sidings(except: edge, cache: &cache)
            XCTAssertEqual(cachedFirst, uncached, "first cached lookup must match uncached for \(edge)")
            XCTAssertEqual(cachedSecond, uncached, "repeated cached lookup must match uncached for \(edge)")
        }
        // Starting on non-depot e1 excludes neither depot: {e2, e3}.
        XCTAssertEqual(world.sidings(except: e1, cache: &cache), [e2, e3])
        // Starting on e3 excludes depotB only, so depotA's e2 remains a siding.
        XCTAssertEqual(world.sidings(except: e3, cache: &cache), [e2])
        // Starting on shared e2 excludes both depotA and depotB: empty.
        XCTAssertEqual(world.sidings(except: e2, cache: &cache), [])
    }

    func testHeldDeparturesAndRouteWaitsMatchesSeparateQueriesColdAndWarm() throws {
        var (world, _, _, _, _, _, _) = try deadlockAndSightWorld()

        // Cold routeMemo (matches freshly decoded save)
        var cold = world
        cold.routeMemo = GameWorld.RouteMemo()
        let coldCombined = cold.heldDeparturesAndRouteWaits()
        XCTAssertEqual(coldCombined.held, cold.heldDepartures())
        XCTAssertEqual(coldCombined.waits, cold.routeWaits())
        XCTAssertEqual(cold.situationAlerts(held: coldCombined.held, waits: coldCombined.waits), cold.situationAlerts())

        // Warm routeMemo (after advancing simulation)
        world.setSpeed(.normal)
        for _ in 0..<5 {
            try world.advance(ticks: 1)
            var emptied = world
            emptied.routeMemo = GameWorld.RouteMemo()
            let combined = world.heldDeparturesAndRouteWaits()
            XCTAssertEqual(combined.held, emptied.heldDepartures())
            XCTAssertEqual(combined.waits, emptied.routeWaits())
            XCTAssertEqual(world.situationAlerts(), emptied.situationAlerts())
        }

        // Traffic control disabled path
        var uncontrolled = world
        try uncontrolled.setTrafficControl(false)
        let offCombined = uncontrolled.heldDeparturesAndRouteWaits()
        XCTAssertEqual(offCombined.held, uncontrolled.heldDepartures())
        XCTAssertEqual(offCombined.waits, uncontrolled.routeWaits())
        XCTAssertEqual(uncontrolled.situationAlerts(held: offCombined.held, waits: offCombined.waits), uncontrolled.situationAlerts())
    }

    // MARK: - Part A.1: Deferred Off-Main-Actor Initial Map Reads & Cancellation

    func testDeferredInitialMapReadsNeverBlockMainActorAndSettleIdentically() async throws {
        let (world, _, _, _, _, _, sightID) = try deadlockAndSightWorld()
        let expectedAlerts = world.situationAlerts()
        let expectedOverlay = world.trafficOverlay()
        let expectedBubbles = MapMarks(world: world, situationAlerts: expectedAlerts).bubbles
        XCTAssertTrue(expectedAlerts.contains(where: { $0.kind == .sightWithoutStation(sightID) }))

        let session = GameSession(world: world, worksOutInitialMapReadsOffTheMainActor: true)

        // Immediately after init: zero synchronous main-actor work.
        XCTAssertEqual(session.situationAlertsWorkedOut, 0)
        XCTAssertEqual(session.trafficReadOnTheMainActor, 0)
        XCTAssertEqual(session.situationAlerts, [])
        XCTAssertEqual(session.trafficOverlay, TrafficOverlay())
        XCTAssertEqual(session.situationAlertsWorkedOut, 0)
        XCTAssertEqual(session.trafficReadOnTheMainActor, 0)

        await session.mapReadsSettled()

        // After settling off the main actor: bit-identical to synchronous reads.
        XCTAssertEqual(session.situationAlertsWorkedOut, 0, "initial alerts must never run on main actor")
        XCTAssertEqual(session.trafficReadOnTheMainActor, 0, "initial traffic read must never run on main actor")
        XCTAssertEqual(session.situationAlerts, expectedAlerts)
        XCTAssertEqual(session.mapBubbles, expectedBubbles)
        XCTAssertEqual(session.trafficOverlay, expectedOverlay)

        // Period rollover without a precomputed tick must also stay off the main actor.
        session.setSpeed(.normal)
        await session.mapReadsSettled()
        for _ in 0..<11 {
            let tick = try XCTUnwrap(session.beginLoopTick())
            let step = try GameSession.advanced(tick.world, by: 1, listening: false)
            XCTAssertTrue(session.finish(tick, with: .success(step)))
        }
        _ = session.situationAlerts
        XCTAssertEqual(session.situationAlertsWorkedOut, 0, "period rollover must not run synchronously on main actor")
        await session.mapReadsSettled()
        XCTAssertEqual(session.situationAlertsWorkedOut, 0)
        XCTAssertEqual(session.situationAlerts, session.world.situationAlerts())
    }

    func testDeferredMapReadsCancelCleanlyOnRapidCommandsAndStopGameLoop() async throws {
        let (world, _, _, _, _, _, _) = try deadlockAndSightWorld()
        let session = GameSession(world: world, worksOutInitialMapReadsOffTheMainActor: true)

        // Rapid commands before initial read settles: superseded tasks cancel cleanly.
        session.setTrafficControl(false)
        _ = session.trafficOverlay
        session.setTrafficControl(true)
        _ = session.trafficOverlay
        session.setTrafficControl(false)
        _ = session.trafficOverlay

        await session.mapReadsSettled()
        XCTAssertEqual(session.situationAlertsWorkedOut, 0)
        XCTAssertEqual(session.trafficReadOnTheMainActor, 0)
        XCTAssertEqual(session.situationAlerts, session.world.situationAlerts())
        XCTAssertEqual(session.trafficOverlay, session.world.trafficOverlay())

        // stopGameLoop cancels in-flight background reads without leaking state.
        session.setTrafficControl(true)
        _ = session.trafficOverlay
        session.stopGameLoop()
        XCTAssertNil(session.situationAlertsTask)
        XCTAssertNil(session.trafficReadTask)
        XCTAssertNil(session.initialTrafficCoveredRevision)

        // Subsequent reads recover cleanly.
        _ = session.situationAlerts
        _ = session.trafficOverlay
        await session.mapReadsSettled()
        XCTAssertEqual(session.situationAlerts, session.world.situationAlerts())
        XCTAssertEqual(session.trafficOverlay, session.world.trafficOverlay())
    }

    // MARK: - Part A.2: PassingLoopHint Topology Caching, Invalidation & Cancellation

    func testPassingLoopHintTopologyCacheHitsAcrossTicksAndInvalidatesOnTopologyEdit() async throws {
        let (world, singleLine, doubleLine, westTrain, _, doubleTrain, _) = try deadlockAndSightWorld()

        // Equivalence against passingPlaceShortfall
        XCTAssertEqual(world.lineTrackCounts(doubleLine), [2])
        XCTAssertEqual(world.lineTrackCounts(singleLine), [1])
        XCTAssertEqual(PassingLoopHint.waitingLine([makeWait(westTrain)], in: world), singleLine)
        XCTAssertNil(PassingLoopHint.waitingLine([makeWait(doubleTrain)], in: world))
        XCTAssertEqual(
            PassingLoopHint.waitingLine([makeWait(doubleTrain), makeWait(westTrain)], in: world),
            singleLine
        )

        let session = GameSession(world: world)

        // First evaluation of double-track waiting train computes topology once and returns nil.
        await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(doubleTrain)])
        XCTAssertNil(session.passingLoopHint)
        XCTAssertEqual(session.passingLoopHintEvaluations, 1)

        // Repeated ticks and speed changes must hit cache with zero recomputations.
        session.setSpeed(.fast)
        for _ in 0..<25 {
            session.advance(realElapsed: GameSession.tickInterval)
            await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(doubleTrain)])
        }
        session.setSpeed(.normal)
        await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(doubleTrain)])
        XCTAssertEqual(session.passingLoopHintEvaluations, 1, "ticks and speed changes must reuse cached passing profile")

        // Entering 3D must gate out passing-loop hint evaluation.
        session.setMap3DOpen(true)
        await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(westTrain)])
        XCTAssertNil(session.passingLoopHint, "3D view must gate out 2D passing-loop hint")
        XCTAssertEqual(session.passingLoopHintEvaluations, 1)

        // Closing 3D allows evaluation of the uncached single-track line off the main actor.
        session.setMap3DOpen(false)
        await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(westTrain)])
        XCTAssertEqual(session.passingLoopHint, singleLine)
        XCTAssertEqual(session.passingLoopHintEvaluations, 2)

        // Topology edit (adding a passing loop and making it a stop) invalidates the cache.
        session.dismissPassingLoopHint()
        session.selectTool(.network)
        session.setNetworkMode(.passingLoop)
        session.tapNetwork(at: PlanPoint(x: 16_000, y: 12_000), reach: 64)
        session.addPassingLoop()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        session.acceptPassingLoopOffer()
        XCTAssertNil(session.passingLoopOffer)

        await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(westTrain)])
        XCTAssertNil(session.passingLoopHint, "stopping at the new passing loop resolves shortfall after cache invalidation")
        XCTAssertEqual(session.passingLoopHintEvaluations, 3)

        // Subsequent ticks with the updated topology hit cache again.
        await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(westTrain)])
        XCTAssertEqual(session.passingLoopHintEvaluations, 3)
    }

    func testPassingLoopHintOffMainActorRespectsTaskCancellation() async throws {
        let (world, _, _, westTrain, _, _, _) = try deadlockAndSightWorld()
        let session = GameSession(world: world)

        let task = Task { @MainActor in
            await session.watchPassingLoopHintOffTheMainActor(waits: [makeWait(westTrain)])
        }
        task.cancel()
        await task.value

        XCTAssertNil(session.passingLoopHint, "cancelled task must not publish hint")
    }

    // MARK: - Parallel Tracks Exactness & Micro-Benchmark

    func testParallelTracksExactAcrossSingleDoubleAndTripleCorridors() throws {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 10_000_000, speed: .paused)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 4_000, y: 8_000)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 28_000, y: 8_000)).id
        let isolated = try world.buildStation(named: "C", at: PlanPoint(x: 16_000, y: 2_000)).id

        XCTAssertEqual(world.parallelTracks(between: a, and: b), 0)
        XCTAssertEqual(world.parallelTracks(between: a, and: a), 0)

        for trackIndex in 1...3 {
            let y = Int64(7_000 + trackIndex * 600)
            let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 2_000, y: y))
            let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 30_000, y: y))
            let edge = try world.buildTrackEdge(from: n1, to: n2)
            try world.addTrackPlatform(a, on: edge, from: 1_000, to: 4_000)
            try world.addTrackPlatform(b, on: edge, from: 24_000, to: 27_000)
            XCTAssertEqual(world.parallelTracks(between: a, and: b), trackIndex)
            XCTAssertEqual(world.parallelTracks(between: b, and: a), trackIndex)
            XCTAssertEqual(world.parallelTracks(between: a, and: isolated), 0)
        }
    }

    func testBenchmarkCachedPassingLoopHintAndSharedAlertQuery() async throws {
        // Build a 24-station, 4-line corridor with depots to measure realistic
        // cache & shared-memo speedups in Debug builds.
        var world = try makeWorld(width: 260_000, height: 48_000, balance: 200_000_000, speed: .paused)
        var lineStops: [[StationID]] = []
        var lineTrains: [TrainID] = []
        for lineIdx in 0..<4 {
            let yBase = Int64(6_000 + lineIdx * 10_000)
            var nodesA: [TrackNodeID] = []
            var nodesB: [TrackNodeID] = []
            for stopIdx in 0..<7 {
                let x = Int64(4_000 + stopIdx * 36_000)
                nodesA.append(try world.buildTrackNode(at: WorldCoordinate(x: x, y: yBase)))
                nodesB.append(try world.buildTrackNode(at: WorldCoordinate(x: x, y: yBase + 1_200)))
            }
            var edgesA: [TrackEdgeID] = []
            var edgesB: [TrackEdgeID] = []
            for i in 0..<6 {
                edgesA.append(try world.buildTrackEdge(from: nodesA[i], to: nodesA[i + 1]))
                edgesB.append(try world.buildTrackEdge(from: nodesB[i], to: nodesB[i + 1]))
            }
            var stops: [StationID] = []
            for stopIdx in 0..<6 {
                let x = Int64(14_000 + stopIdx * 36_000)
                let st = try world.buildStation(named: "L\(lineIdx)S\(stopIdx)", at: PlanPoint(x: x, y: yBase + 600)).id
                try world.addTrackPlatform(st, on: edgesA[stopIdx], from: 6_000, to: 14_000)
                try world.addTrackPlatform(st, on: edgesB[stopIdx], from: 6_000, to: 14_000)
                stops.append(st)
            }
            lineStops.append(stops)
            let lineID = try world.createLine(named: "Line \(lineIdx)", stops: stops).id
            let train = try world.purchaseTrain(named: "T\(lineIdx)").id
            try world.assignTrain(train, to: lineID)
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edgesA[0], direction: .forward), offset: 12_000))
            lineTrains.append(train)
        }
        try world.setTrafficControl(true)
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        world.setSpeed(.paused)
        var coldWorld = world
        coldWorld.routeMemo = GameWorld.RouteMemo()

        let waits = lineTrains.map { makeWait($0) }
        let clock = ContinuousClock()

        let uncachedPassing = clock.measure {
            for _ in 0..<50 {
                _ = PassingLoopHint.waitingLine(waits, in: coldWorld)
            }
        }
        let session = GameSession(world: coldWorld)
        await session.watchPassingLoopHintOffTheMainActor(waits: waits)
        let cachedPassing = clock.measure {
            for _ in 0..<50 {
                session.watchPassingLoopHint(waits: waits)
            }
        }
        XCTAssertEqual(session.passingLoopHintEvaluations, lineStops.count)

        let syncInitTime = clock.measure {
            _ = GameSession(world: coldWorld, worksOutInitialMapReadsOffTheMainActor: false)
        }
        let asyncInitSession = GameSession(world: coldWorld, worksOutInitialMapReadsOffTheMainActor: true)
        let asyncInitTime = clock.measure {
            let s = GameSession(world: coldWorld, worksOutInitialMapReadsOffTheMainActor: true)
            _ = s.situationAlerts
            _ = s.trafficOverlay
            s.stopGameLoop()
        }
        await asyncInitSession.mapReadsSettled()
        XCTAssertEqual(asyncInitSession.situationAlertsWorkedOut, 0)
        XCTAssertEqual(asyncInitSession.trafficReadOnTheMainActor, 0)
        XCTAssertEqual(asyncInitSession.situationAlerts, coldWorld.situationAlerts())

        let separateAlerts = clock.measure {
            _ = coldWorld.heldDepartures()
            _ = coldWorld.routeWaits()
        }
        let sharedAlerts = clock.measure {
            _ = coldWorld.heldDeparturesAndRouteWaits()
        }

        print("[decision-1254-bench] 24st/4lines PassingLoopHint x50: uncached=\(uncachedPassing), cached=\(cachedPassing)")
        print("[decision-1254-bench] 24st/4lines GameSession.init: sync=\(syncInitTime), deferredMainThread=\(asyncInitTime)")
        print("[decision-1254-bench] 24st/4lines cold query: separate=\(separateAlerts), shared=\(sharedAlerts)")
    }
}
