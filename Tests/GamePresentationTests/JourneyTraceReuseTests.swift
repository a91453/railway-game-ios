@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1250: route graph, `PassengerRouteMemo`, `DailyDemandContext`, and
/// single-destination reuse with cooperative cancellation across
/// `journeyTrace(of:)`, `journeyTrace(ofLine:)`, `stationRidership(of:)`,
/// `stationModeShift(of:)`, and `travelDemandMap()`.
final class JourneyTraceReuseTests: XCTestCase {
    private func multiStationNetwork(stationCount: Int) throws -> (world: GameWorld, stations: [StationID], local: LineID, express: LineID, isolated: StationID) {
        let spacing = 22
        let tiles = stationCount * spacing + 10
        let track = TestLine(tiles: tiles)
        var world = try makeWorld(width: Int64(tiles + 4) * TestLine.tile, height: 60 * TestLine.tile, balance: 1_000_000_000_000)
        world.setEconomyMode(.management)
        try track.build(in: &world)

        let kinds: [StationDemandKind] = [.residential, .office, .shopping, .scenic]
        var stations: [StationID] = []
        for index in 0..<stationCount {
            let column = 1 + index * spacing
            let id = try track.buildStation(named: "S\(index + 1)", beside: column, at: 2, in: &world)
            stations.append(id)
            let trips: Int64 = index == 1 ? 0 : Int64(10_000 + (index % 5) * 2_000)
            try world.setStationDemand(id, to: StationDemand(kind: kinds[index % kinds.count], dailyTrips: trips))
        }
        let isolated = try world.buildStation(
            named: "Isolated",
            at: PlanPoint(x: 2 * TestLine.tile, y: 50 * TestLine.tile)
        ).id
        try world.setStationDemand(isolated, to: StationDemand(kind: .office, dailyTrips: 4_000))

        let local = try world.createLine(named: "Local", stops: stations).id
        try world.setLineServiceWindow(local, to: .allDay)
        try world.setLineTargetHeadways(local, to: TargetHeadways(peak: 45, offPeak: 45, low: 45))
        try world.assignTrain(try world.purchaseTrain(named: "L1").id, to: local)

        let expressStops = stride(from: 0, to: stationCount, by: 3).map { stations[$0] }
        let express = try world.createLine(named: "Express", stops: expressStops).id
        try world.setLineServiceWindow(express, to: .allDay)
        try world.setLineTargetHeadways(express, to: TargetHeadways(peak: 40, offPeak: 40, low: 40))
        try world.assignTrain(try world.purchaseTrain(named: "E1").id, to: express)

        world.setOutsideConnections(true)
        let sightIndices = [2, stationCount / 2, stationCount - 2]
        let attractions: [Attraction] = sightIndices.enumerated().compactMap { offset, stationIndex in
            guard stations.indices.contains(stationIndex), let station = world.station(id: stations[stationIndex]) else { return nil }
            return Attraction(
                id: AttractionID(rawValue: offset + 1),
                name: "景點\(offset + 1)",
                englishName: "Sight \(offset + 1)",
                point: PlanPoint(x: station.location.x + 128, y: station.location.y),
                kind: offset % 2 == 0 ? .town : .landmark,
                baseStars: 300
            )
        }
        world.setTourism(attractions)
        try world.setFareRules(.flat(Money(1_800)))
        try world.setDayPass(Money(4_500))
        try world.setModeShift(ModeShift.realistic())
        world.setPassengerRoutingMode(.network)
        return (world, stations, local, express, isolated)
    }

    private func unsharedPairs(of id: StationID, in world: GameWorld) -> [StationDemandPair] {
        guard world.stationDemand(of: id) != nil else { return [] }
        let outbound = world.dailyDemands(from: id)
        var pairs: [StationDemandPair] = []
        for other in world.stations where other.id != id && world.stationDemand(of: other.id) != nil {
            let there = outbound[other.id] ?? 0
            let back = world.dailyDemands(from: other.id)[id] ?? 0
            if there > 0 || back > 0 {
                pairs.append(StationDemandPair(station: other.id, outbound: there, inbound: back))
            }
        }
        return pairs
    }

    private func unsharedLineJourneyTrace(_ id: LineID, in world: GameWorld) -> JourneyTrace? {
        guard let line = world.line(id: id) else { return nil }
        var stops: [StationID] = []
        for stop in line.stops where !stops.contains(stop) { stops.append(stop) }
        var days: [StationID: [StationID: Int64]] = [:]
        func day(_ station: StationID) -> [StationID: Int64] {
            if let known = days[station] { return known }
            let worked = world.dailyDemands(from: station)
            days[station] = worked
            return worked
        }
        var pairs: [(from: StationID, pair: StationDemandPair)] = []
        for (index, stop) in stops.enumerated() {
            let later = Set(stops.dropFirst(index + 1))
            guard !later.isEmpty, world.stationDemand(of: stop) != nil else { continue }
            let outbound = day(stop)
            for other in world.stations where other.id != stop && world.stationDemand(of: other.id) != nil && later.contains(other.id) {
                let there = outbound[other.id] ?? 0
                let back = day(other.id)[stop] ?? 0
                if there > 0 || back > 0 {
                    pairs.append((from: stop, pair: StationDemandPair(station: other.id, outbound: there, inbound: back)))
                }
            }
        }
        return JourneyTrace(line: id, pairs: pairs)
    }

    private func unsharedTravelDemandMap(in world: GameWorld) -> TravelDemandMap {
        var days: [StationID: [StationID: Int64]] = [:]
        for station in world.stations where world.stationDemand(of: station.id) != nil {
            days[station.id] = world.dailyDemands(from: station.id)
        }
        var trips: [TravelDemandMap.Cell: [Int64]] = [:]
        for station in world.stations {
            guard let demand = world.stationDemand(of: station.id) else { continue }
            var entries = Array(repeating: Int64(0), count: 24)
            var exits = entries
            let outbound = days[station.id] ?? [:]
            for other in world.stations where other.id != station.id && world.stationDemand(of: other.id) != nil {
                let there = outbound[other.id] ?? 0
                let back = days[other.id]?[station.id] ?? 0
                let leaving = world.hourlyDemand(of: there, from: station.id, to: other.id)
                let coming = world.hourlyDemand(of: back, from: other.id, to: station.id)
                for hour in 0..<24 {
                    entries[hour] += leaving[hour]
                    exits[hour] += coming[hour]
                }
            }
            let flow: StationFlow
            if entries.allSatisfy({ $0 == 0 }), exits.allSatisfy({ $0 == 0 }) {
                let weekend = world.isShapeWeekend
                let tide = world.tidalDemand && !weekend
                flow = StationFlow(
                    entries: GameWorld.shared(demand.dailyTrips, by: demand.departureShape(tidal: tide), tidal: world.tidalDemand, weekend: weekend),
                    exits: GameWorld.shared(demand.dailyTrips, by: demand.arrivalShape(tidal: tide), tidal: world.tidalDemand, weekend: weekend),
                    isShape: true
                )
            } else {
                flow = StationFlow(entries: entries, exits: exits, isShape: false)
            }
            let cell = TravelDemandMap.cell(atX: station.location.x, y: station.location.y)
            var hours = trips[cell] ?? Array(repeating: 0, count: 24)
            for hour in 0..<24 {
                hours[hour] += flow.entries[hour]
            }
            trips[cell] = hours
        }
        return TravelDemandMap(trips: trips)
    }

    func testJourneyTraceRidershipAndTravelMapMatchBaselineBeforeAndAfterMemo() throws {
        let (baseWorld, stations, local, express, isolated) = try multiStationNetwork(stationCount: 6)
        for mode in [PassengerRoutingMode.network, .direct] {
            var world = baseWorld
            world.setPassengerRoutingMode(mode)

            for stage in ["pre-advance", "post-advance"] {
                if stage == "post-advance" {
                    world.setSpeed(.normal)
                    try world.advance(ticks: 1)
                }
                var fresh = world
                fresh.passengerRouteMemo = PassengerRouteMemo()
                let context = world.dailyDemandContext()
                if mode == .network && stage == "post-advance" {
                    XCTAssertNotNil(context.precomputedMemo)
                } else {
                    XCTAssertNil(context.precomputedMemo)
                }
                for station in [stations[0], stations[1], stations[4], isolated] {
                    let expectedPairs = unsharedPairs(of: station, in: fresh)
                    XCTAssertEqual(world.stationDemandPairs(of: station), expectedPairs, "\(mode) \(stage) pairs \(station)")
                    let expectedTrace = JourneyTrace(station: station, pairs: expectedPairs)
                    XCTAssertEqual(world.journeyTrace(of: station), expectedTrace, "\(mode) \(stage) trace \(station)")
                    XCTAssertEqual(world.journeyTrace(of: station) { true }, expectedTrace, "\(mode) \(stage) cancellable trace \(station)")

                    let ridership = world.stationRidership(of: station)
                    let sharedRidership = try XCTUnwrap(world.stationRidership(of: station, context: context) { true })
                    XCTAssertEqual(sharedRidership, ridership, "\(mode) \(stage) ridership \(station)")
                    XCTAssertEqual(ridership, fresh.stationRidership(of: station), "\(mode) \(stage) fresh ridership \(station)")
                    XCTAssertEqual(ridership.pairs, expectedPairs, "\(mode) \(stage) ridership pairs \(station)")
                }
                for line in [local, express] {
                    let expected = unsharedLineJourneyTrace(line, in: fresh)
                    XCTAssertEqual(world.journeyTrace(ofLine: line), expected, "\(mode) \(stage) line \(line)")
                }
                let expectedMap = unsharedTravelDemandMap(in: fresh)
                XCTAssertEqual(world.travelDemandMap(), expectedMap, "\(mode) \(stage) travelDemandMap")
                XCTAssertEqual(world.travelDemandMap { true }, expectedMap, "\(mode) \(stage) cancellable travelDemandMap")
            }
        }
    }

    func testJourneyTraceRidershipAndTravelMapStopEarlyWhenCancelled() async throws {
        let (initialWorld, stations, local, _, _) = try multiStationNetwork(stationCount: 8)
        var world = initialWorld
        let station = stations[0]

        // Immediate cancellation returns nil before starting graph or searches.
        XCTAssertNil(world.journeyTrace(of: station) { false })
        XCTAssertNil(world.journeyTrace(ofLine: local) { false })
        XCTAssertNil(world.stationRidership(of: station) { false })
        XCTAssertNil(world.travelDemandMap { false })

        // Verify structured cancellation forwarding through Task.detached +
        // withTaskCancellationHandler (mirroring MapView and StationPanel).
        let snapshot = world
        let traceTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                snapshot.journeyTrace(ofLine: local) { !Task.isCancelled }
            }
            return await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
        }
        traceTask.cancel()
        let cancelledTrace = await traceTask.value
        XCTAssertNil(cancelledTrace)

        let travelTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                snapshot.travelDemandMap { !Task.isCancelled }
            }
            return await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
        }
        travelTask.cancel()
        let cancelledTravel = await travelTask.value
        XCTAssertNil(cancelledTravel)

        let panelTask = Task {
            let worker = Task.detached(priority: .userInitiated) { () -> (StationRidership, ModeShiftSummary?)? in
                guard let context = snapshot.dailyDemandContext(shouldContinue: { !Task.isCancelled }),
                      let ridership = snapshot.stationRidership(of: station, context: context, shouldContinue: { !Task.isCancelled }) else {
                    return nil
                }
                let modeShift = snapshot.stationModeShift(of: station, context: context, shouldContinue: { !Task.isCancelled })
                guard !Task.isCancelled else { return nil }
                return (ridership, modeShift)
            }
            return await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
        }
        panelTask.cancel()
        let cancelledPanel = await panelTask.value
        XCTAssertNil(cancelledPanel)

        // Mid-flight cancellation checks on station trace, line trace, and travel demand map.
        var fullStationChecks = 0
        XCTAssertNotNil(world.journeyTrace(of: station) {
            fullStationChecks += 1
            return true
        })
        for stopAt in [max(2, fullStationChecks / 2), fullStationChecks - 2] {
            var checks = 0
            XCTAssertNil(world.journeyTrace(of: station) {
                checks += 1
                return checks < stopAt
            })
            XCTAssertEqual(checks, stopAt)
            XCTAssertLessThan(checks, fullStationChecks)
        }

        var fullLineChecks = 0
        XCTAssertNotNil(world.journeyTrace(ofLine: local) {
            fullLineChecks += 1
            return true
        })
        for stopAt in [max(2, fullLineChecks / 2), fullLineChecks - 2] {
            var checks = 0
            XCTAssertNil(world.journeyTrace(ofLine: local) {
                checks += 1
                return checks < stopAt
            })
            XCTAssertEqual(checks, stopAt)
            XCTAssertLessThan(checks, fullLineChecks)
        }

        var fullMapChecks = 0
        XCTAssertNotNil(world.travelDemandMap {
            fullMapChecks += 1
            return true
        })
        for stopAt in [max(2, fullMapChecks / 2), fullMapChecks - 2] {
            var checks = 0
            XCTAssertNil(world.travelDemandMap {
                checks += 1
                return checks < stopAt
            })
            XCTAssertEqual(checks, stopAt)
            XCTAssertLessThan(checks, fullMapChecks)
        }

        // Unknown line returns nil cleanly; station without demand returns empty trace without work.
        XCTAssertNil(world.journeyTrace(ofLine: LineID(rawValue: 99)))
        let noDemand = try world.buildStation(named: "NoDemand", at: PlanPoint(x: 10 * TestLine.tile, y: 50 * TestLine.tile)).id
        XCTAssertEqual(world.journeyTrace(of: noDemand).arcs, [])
    }

    func testLargeNetworkJourneyTraceRidershipAndTravelDemandReuseContextAndMemo() throws {
        var (world, stations, _, express, _) = try multiStationNetwork(stationCount: 14)
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        let focus = stations[0]

        let clock = ContinuousClock()
        var fastTrace = JourneyTrace(station: focus, pairs: [])
        let fastTraceTime = clock.measure { fastTrace = world.journeyTrace(of: focus) }

        var fastLineTrace: JourneyTrace?
        let fastLineTime = clock.measure { fastLineTrace = world.journeyTrace(ofLine: express) }

        var fastRidership = StationRidership(flow: nil, pairs: [])
        var fastModeShift: ModeShiftSummary?
        let fastPanelTime = clock.measure {
            let context = world.dailyDemandContext()
            fastRidership = world.stationRidership(of: focus, context: context) { true }!
            fastModeShift = world.stationModeShift(of: focus, context: context)
        }

        var fastTravel = TravelDemandMap(trips: [:])
        let fastTravelTime = clock.measure { fastTravel = world.travelDemandMap() }

        // Also verify pre-memo (cleared passengerRouteMemo) still speeds up single-station & line traces.
        var uncached = world
        uncached.passengerRouteMemo = PassengerRouteMemo()
        var preMemoTrace = JourneyTrace(station: focus, pairs: [])
        let preMemoTraceTime = clock.measure { preMemoTrace = uncached.journeyTrace(of: focus) }

        var baselinePairs: [StationDemandPair] = []
        let unsharedTraceTime = clock.measure { baselinePairs = unsharedPairs(of: focus, in: uncached) }
        let baselineTrace = JourneyTrace(station: focus, pairs: baselinePairs)

        var baselineLineTrace: JourneyTrace?
        let unsharedLineTime = clock.measure { baselineLineTrace = unsharedLineJourneyTrace(express, in: uncached) }

        var baselineTravel = TravelDemandMap(trips: [:])
        let unsharedTravelTime = clock.measure { baselineTravel = unsharedTravelDemandMap(in: uncached) }

        print("[DECISION-1250-BENCH 15 stations] trace(memo)=\(fastTraceTime) trace(no-memo)=\(preMemoTraceTime) unshared=\(unsharedTraceTime); lineTrace(memo)=\(fastLineTime) unshared=\(unsharedLineTime); panel(memo)=\(fastPanelTime); travel(memo)=\(fastTravelTime) unshared=\(unsharedTravelTime)")

        XCTAssertEqual(fastTrace, baselineTrace)
        XCTAssertEqual(preMemoTrace, baselineTrace)
        XCTAssertEqual(fastLineTrace, baselineLineTrace)
        XCTAssertEqual(fastRidership.pairs, baselinePairs)
        XCTAssertNotNil(fastModeShift)
        XCTAssertEqual(fastTravel, baselineTravel)

        XCTAssertLessThan(fastTraceTime, unsharedTraceTime)
        XCTAssertLessThan(preMemoTraceTime, unsharedTraceTime)
        XCTAssertLessThan(fastLineTime, unsharedLineTime)
        XCTAssertLessThan(fastTravelTime, unsharedTravelTime)
    }
}
