import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 2484: `rg_world_signal_alerts_json` matches iOS's
/// `GameWorld.routeWaits()`, `deadlockedTrains()`, `heldDepartures()`,
/// `strandedTrains()`, `trafficOverlay()` and `situationAlerts()` field for
/// field, obeys decision 1736's two-phase buffer convention, never mutates the
/// world, and pins the golden JSON fixtures read by Android's
/// `DeadlockBridgeTest`.
final class DeadlockBridgeTests: XCTestCase {
    private struct Location: Decodable, Equatable {
        let worldX, worldY: Int64
        let sceneXMm, sceneZMm: Int64
        let latitudeE7, longitudeE7: Int64?
    }

    private struct Contested: Decodable, Equatable {
        let kind: String
        let nodeId: Int64?
        let edgeId: Int64?
        let start, end: Int64?
        let stationId: Int64?
        let stationName: String?
        let location: Location?
    }

    private struct RouteWaitItem: Decodable, Equatable {
        let trainId: Int64
        let trainName: String
        let lineId: Int64?
        let lineName: String?
        let holderTrainId: Int64
        let holderTrainName: String
        let holderLineId: Int64?
        let holderLineName: String?
        let isDeadlocked, isStuck, isAtPassingPlace: Bool
        let reason: String
        let holderStandingStill: String?
        let stationId: Int64?
        let stationName: String?
        let location, focusLocation: Location?
        let contested: [Contested]
    }

    private struct HeldItem: Decodable, Equatable {
        let trainId: Int64
        let trainName: String
        let lineId: Int64?
        let lineName: String?
        let reason: String
        let targetStationId: Int64
        let targetStationName: String
        let atStationId: Int64?
        let atStationName: String?
        let blockingOtherTrains, isStranded: Bool
        let location: Location?
    }

    private struct Snapshot: Decodable, Equatable {
        let schema, second: Int64
        let trafficControlEnabled: Bool
        let clearedCount, waitingCount, deadlockedCount, heldDepartureCount: Int64
        let strandedTrainIds: [Int64]
        let routeWaits: [RouteWaitItem]
        let heldDepartures: [HeldItem]
    }

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let costs = ConstructionCosts(track: 10, station: 1_000, train: 500)

    private func load(_ data: Data) throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(data.withUnsafeBytes {
            worldLoad($0.bindMemory(to: UInt8.self).baseAddress, Int64($0.count), nil, 0)
        })
        let raw = UInt(bitPattern: handle)
        addTeardownBlock {
            if let ptr = UnsafeMutableRawPointer(bitPattern: raw) {
                worldFree(ptr)
            }
        }
        return handle
    }

    private func loadWorld(_ world: GameWorld) throws -> UnsafeMutableRawPointer {
        try load(JSONEncoder().encode(SavedGame(world: world)))
    }

    private func openFixture(_ name: String) throws -> UnsafeMutableRawPointer {
        try load(Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/\(name).json")))
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func world(_ handle: UnsafeMutableRawPointer) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: save(handle)).world
    }

    private func rawJSON(_ handle: UnsafeMutableRawPointer?) -> Data? {
        let length = worldSignalAlertsJSON(handle, nil, 0)
        guard length >= 0 else {
            XCTAssertEqual(length, -1)
            return nil
        }
        var buffer = [CChar](repeating: 0x55, count: Int(length) + 1)
        XCTAssertEqual(worldSignalAlertsJSON(handle, &buffer, length + 1), length)
        XCTAssertEqual(buffer[Int(length)], 0)
        return Data(buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) })
    }

    private func snapshot(_ handle: UnsafeMutableRawPointer) throws -> Snapshot {
        try JSONDecoder().decode(Snapshot.self, from: XCTUnwrap(rawJSON(handle)))
    }

    // MARK: - Minimal test worlds

    private func stand(
        _ world: inout GameWorld,
        named name: String,
        edge: TrackTraversal,
        offset: Int64,
        cars: Int = 2,
        rate: Int64 = 1_024
    ) throws -> TrainID {
        let id = try world.purchaseTrain(named: name).id
        try world.setTrainCars(id, to: cars)
        try world.placeTrain(id, at: .onEdge(edge, offset: offset))
        try world.setTrainContinuation(id, along: [], stoppingAt: offset)
        try world.setTrainMovementRate(id, to: rate)
        return id
    }

    /// Two lines sharing a single track with no passing place (`C ── A ── B`),
    /// matching `SharedSingleTrackTests`: at minute 4 both trains are mutually
    /// deadlocked; at minute 5 the dispatcher turns the through train back short.
    private func sharedSingleTrackDeadlockWorld() throws -> (world: GameWorld, shuttle: TrainID, through: TrainID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 36_864, height: 8_192),
            economy: GameEconomy(balance: 1_000_000, costs: Self.costs),
            clock: GameClock(speed: .normal)
        )
        for x in [Int64(1_024), 17_408, 33_792] {
            _ = try world.buildTrackNode(at: WorldCoordinate(x: x, y: 4_096))
        }
        _ = try world.buildTrackEdge(from: .node(2), to: .node(3)) // e1: A -> B
        _ = try world.buildTrackEdge(from: .node(2), to: .node(1)) // e2: A -> C
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 3_072, y: 6_144)).id
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 17_408, y: 6_144)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 31_744, y: 6_144)).id
        let length = try XCTUnwrap(world.trackEdge(.edge(1))?.length)
        try world.addTrackPlatform(a, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(b, on: .edge(1), from: length - 3_072, to: length - 1_024)
        try world.addTrackPlatform(c, on: .edge(2), from: length - 3_072, to: length - 1_024)
        try world.setTrafficControl(true)

        func makeLine(name: String, trainName: String, stops: [StationID], at traversal: TrackTraversal) throws -> TrainID {
            let line = try world.createLine(named: name, stops: stops).id
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
            let train = try stand(&world, named: trainName, edge: traversal, offset: 3_072)
            try world.assignTrain(train, to: line)
            return train
        }

        let shuttle = try makeLine(name: "Shuttle", trainName: "Local 1", stops: [a, b], at: .init(edge: .edge(1), direction: .forward))
        let through = try makeLine(name: "Through", trainName: "Express 2", stops: [c, a, b], at: .init(edge: .edge(2), direction: .backward))
        try world.advance(ticks: 4)
        return (world, shuttle, through)
    }

    /// Single track `W ── M(loop) ── E` with a geo anchor (Taipei area):
    /// - `mover` departs W eastbound at t=60s and holds movement authority on e1/e2;
    /// - `waiter` stands at E facing west, due at t=120s, waiting on a route held by `mover` (non-deadlocked);
    /// - optional `stoppedHolder`: stops `mover` (`rate = 0`) so `waiter` is blocked by a standing-still holder.
    private func singleTrackSignalWaitWorld(stopHolder: Bool = false) throws -> (world: GameWorld, mover: TrainID, waiter: TrainID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 36_864, height: 12_288),
            economy: GameEconomy(balance: 1_000_000, costs: Self.costs),
            clock: GameClock(speed: .normal)
        )
        world.setGeoAnchor(GeoAnchor(latitude: 250_485_450, longitude: 1_215_141_220))
        let points: [(Int64, Int64)] = [
            (1_024, 4_096), (9_216, 4_096), (25_600, 4_096), (33_792, 4_096), (13_312, 6_144), (21_504, 6_144),
        ]
        for (x, y) in points { _ = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        _ = try world.buildTrackEdge(from: .node(1), to: .node(2))
        _ = try world.buildTrackEdge(from: .node(2), to: .node(3))
        _ = try world.buildTrackEdge(from: .node(3), to: .node(4))
        _ = try world.buildTrackEdge(from: .node(2), to: .node(5), curve: .cubic(.init(x: 11_264, y: 4_096), .init(x: 11_264, y: 6_144)))
        _ = try world.buildTrackEdge(from: .node(5), to: .node(6))
        _ = try world.buildTrackEdge(from: .node(6), to: .node(3), curve: .cubic(.init(x: 23_552, y: 6_144), .init(x: 23_552, y: 4_096)))

        let west = try world.buildStation(named: "W", at: PlanPoint(x: 3_072, y: 8_192)).id
        let middle = try world.buildStation(named: "M", at: PlanPoint(x: 17_408, y: 8_192)).id
        let east = try world.buildStation(named: "E", at: PlanPoint(x: 31_744, y: 8_192)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(middle, on: .edge(2), from: 7_168, to: 9_216)
        try world.addTrackPlatform(middle, on: .edge(5), from: 3_072, to: 5_120)
        try world.addTrackPlatform(east, on: .edge(3), from: 5_120, to: 7_168)

        // Standalone timetabled services on single track with passing loop at M:
        // - `mover` departs W at 60s bound for M (main berth e2 is free!) at slow speed,
        //   so at t=120s it is still moving along e1..e2 with movement authority.
        // - `waiter` stands on M's passing loop (e5, facing west), due at 120s bound for W:
        //   it does not block `mover`, and waits on the route `mover` holds (non-deadlocked).
        let mover = try stand(&world, named: "Eastbound 101", edge: .init(edge: .edge(1), direction: .forward), offset: 3_072, rate: 64)
        let waiter = try stand(&world, named: "Westbound 102", edge: .init(edge: .edge(5), direction: .backward), offset: 5_120, rate: 256)
        try world.setTrainTimetable(mover, to: [
            ScheduledStop(station: west, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 60)),
            ScheduledStop(station: middle, arrival: GameTime(seconds: 600), departure: GameTime(seconds: 660)),
        ])
        try world.setTrainTimetable(waiter, to: [
            ScheduledStop(station: middle, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 120)),
            ScheduledStop(station: west, arrival: GameTime(seconds: 660), departure: GameTime(seconds: 720)),
        ])
        try world.startTrainService(mover)
        try world.startTrainService(waiter)
        try world.setTrafficControl(true)
        // Advance 2 minutes: mover left at 60s holding e1..e2; waiter is due at 120s and blocked by mover.
        try world.advance(ticks: 2)
        if stopHolder {
            try world.setTrainMovementRate(mover, to: 0)
        }
        return (world, mover, waiter)
    }

    /// Terminus F facing away from M with no path to M (`HeldDeparture.noRoute`).
    private func heldNoRouteWorld(stranded: Bool) throws -> (world: GameWorld, heldTrain: TrainID, middle: StationID, terminus: StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 40_960, height: 12_288),
            economy: GameEconomy(balance: 1_000_000, costs: Self.costs),
            clock: GameClock(speed: .normal)
        )
        world.setGeoAnchor(GeoAnchor(latitude: 250_485_450, longitude: 1_215_141_220))
        for (x, y) in [(1_024, 4_096), (9_216, 4_096), (25_600, 4_096), (33_792, 4_096), (35_840, 4_096)] as [(Int64, Int64)] {
            _ = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        for edge in 1...4 { _ = try world.buildTrackEdge(from: .node(edge), to: .node(edge + 1)) }
        let west = try world.buildStation(named: "W", at: PlanPoint(x: 3_072, y: 8_192)).id
        let middle = try world.buildStation(named: "M", at: PlanPoint(x: 17_408, y: 8_192)).id
        let east = try world.buildStation(named: "E", at: PlanPoint(x: 31_744, y: 8_192)).id
        let terminus = try world.buildStation(named: "F", at: PlanPoint(x: 35_840, y: 8_192)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(middle, on: .edge(2), from: 7_168, to: 9_216)
        try world.addTrackPlatform(east, on: .edge(3), from: 5_120, to: 7_168)
        try world.addTrackPlatform(terminus, on: .edge(4), from: 512, to: 1_536)

        let eastTrain = try stand(&world, named: "Eastbound", edge: .init(edge: .edge(1), direction: .forward), offset: 3_072)
        let heldTrain = try stand(&world, named: "Stranded 9", edge: .init(edge: .edge(4), direction: .forward), offset: 1_536, cars: 1)
        try world.setTrainTimetable(eastTrain, to: [
            ScheduledStop(station: west, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 60)),
            ScheduledStop(station: east, arrival: GameTime(seconds: 660), departure: GameTime(seconds: 720)),
        ])
        try world.setTrainTimetable(heldTrain, to: [
            ScheduledStop(station: terminus, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 120)),
            ScheduledStop(station: middle, arrival: GameTime(seconds: 400), departure: GameTime(seconds: 460)),
        ])
        try world.startTrainService(eastTrain)
        try world.startTrainService(heldTrain)
        try world.setTrafficControl(true)
        try world.advance(ticks: stranded ? 32 : 3)
        return (world, heldTrain, middle, terminus)
    }

    /// Two-siding depot filled by T0 + T1 while T2 remains at A (`HeldDeparture.depotFull`).
    private func heldDepotFullWorld() throws -> (world: GameWorld, stationA: StationID, depot: StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 106_496, height: 16_384),
            economy: GameEconomy(balance: 100_000_000, costs: Self.costs),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 40_960, y: 8_192))
        let junction = try world.buildTrackNode(at: WorldCoordinate(x: 57_344, y: 8_192))
        let pa1 = try world.buildTrackNode(at: WorldCoordinate(x: 98_304, y: 10_240))
        let pa2 = try world.buildTrackNode(at: WorldCoordinate(x: 98_304, y: 6_144))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 7_168))
        let d1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 6_144))
        let d2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 5_120))
        _ = try world.buildTrackEdge(from: start, to: n1)
        _ = try world.buildTrackEdge(from: n1, to: junction)
        _ = try world.buildTrackEdge(from: junction, to: pa1)
        _ = try world.buildTrackEdge(from: junction, to: pa2)
        _ = try world.buildTrackEdge(from: n1, to: k)
        _ = try world.buildTrackEdge(from: k, to: d1)
        _ = try world.buildTrackEdge(from: k, to: d2)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(b, on: .edge(1), from: 1_024, to: 9_216)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 77_824, y: 8_192)).id
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 8_192, y: 2_048)).id
        for (station, edges) in [(a, [3, 4]), (depot, [6, 7])] {
            for edge in edges {
                let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
                try world.addTrackPlatform(station, on: .edge(edge), from: length - 10_240, to: length - 2_048)
            }
        }
        try world.setStationDepot(depot, to: true)
        func run(_ from: Int, _ to: Int, at minute: Int64) -> LineRun {
            LineRun(from: from, to: to, times: [
                LineRunTime(arrival: minute * 60, departure: minute * 60),
                LineRunTime(arrival: (minute + 10) * 60, departure: (minute + 10) * 60),
            ])
        }
        var lines: [LineID] = []
        for name in ["Up", "Down"] {
            let line = try world.createLine(named: name, stops: [b, a]).id
            try world.setLineRuns(line, to: [run(0, 1, at: 360), run(1, 0, at: 360), run(0, 1, at: 1_320), run(1, 0, at: 1_320)])
            try world.setLineDepots(line, to: [depot])
            lines.append(line)
        }
        for (name, edge, line) in [("T0", 7, lines[0]), ("T1", 3, lines[0]), ("T2", 4, lines[1])] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            let id = try stand(&world, named: name, edge: .init(edge: .edge(edge), direction: .forward), offset: length - 2_048, cars: 2, rate: 4_096)
            try world.assignTrain(id, to: line)
        }
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        try world.advance(ticks: 30)
        return (world, a, depot)
    }

    // MARK: - 1:1 parity checker against GameWorld + GamePresentation

    private func assertParity(_ snapshot: Snapshot, with world: GameWorld, _ label: String, line: UInt = #line) {
        let (held, waits) = world.heldDeparturesAndRouteWaits()
        let deadlocked = world.deadlockedTrains()
        let stranded = world.strandedTrains()
        let overlay = world.trafficOverlay()

        XCTAssertEqual(snapshot.schema, 1, label, line: line)
        XCTAssertEqual(snapshot.second, world.clock.now.seconds, label, line: line)
        XCTAssertEqual(snapshot.trafficControlEnabled, world.isTrafficControlEnabled, label, line: line)
        XCTAssertEqual(snapshot.clearedCount, Int64(overlay.authorities.count), label, line: line)
        XCTAssertEqual(snapshot.deadlockedCount, Int64(deadlocked.count), label, line: line)
        XCTAssertEqual(snapshot.waitingCount, Int64(waits.count - deadlocked.count), label, line: line)
        XCTAssertEqual(snapshot.heldDepartureCount, Int64(held.count), label, line: line)
        XCTAssertEqual(snapshot.strandedTrainIds, stranded.map { Int64($0.rawValue) }, label, line: line)

        XCTAssertEqual(snapshot.routeWaits.map(\.trainId), waits.map { Int64($0.train.rawValue) }, label, line: line)
        for (item, wait) in zip(snapshot.routeWaits, waits) {
            XCTAssertEqual(item.trainId, Int64(wait.train.rawValue), label, line: line)
            XCTAssertEqual(item.trainName, world.train(id: wait.train)?.name ?? "#\(wait.train.rawValue)", label, line: line)
            XCTAssertEqual(item.holderTrainId, Int64(wait.holder.rawValue), label, line: line)
            XCTAssertEqual(item.holderTrainName, world.train(id: wait.holder)?.name ?? "#\(wait.holder.rawValue)", label, line: line)
            XCTAssertEqual(item.lineId, world.assignedLine(of: wait.train).map { Int64($0.rawValue) }, label, line: line)
            XCTAssertEqual(item.holderLineId, world.assignedLine(of: wait.holder).map { Int64($0.rawValue) }, label, line: line)
            XCTAssertEqual(item.isDeadlocked, wait.isDeadlocked, label, line: line)
            let expectedStill = world.standingStill(wait.holder)
            XCTAssertEqual(item.isStuck, wait.isDeadlocked || expectedStill != nil, label, line: line)
            if let overlayWait = overlay.waits.first(where: { $0.train == wait.train }) {
                XCTAssertEqual(item.location?.worldX, overlayWait.from.x, label, line: line)
                XCTAssertEqual(item.location?.worldY, overlayWait.from.y, label, line: line)
            }
            // Every raw TrackNodeID and TrackSpan in wait.contested is covered losslessly.
            let rawNodes: [Int64] = wait.contested.compactMap {
                if case .node(.node(let n)) = $0 { return Int64(n) }
                return nil
            }.sorted()
            let jsonNodes = item.contested.filter { $0.kind == "node" }.compactMap(\.nodeId)
            XCTAssertEqual(jsonNodes, rawNodes, label, line: line)

            let jsonSpans = item.contested.filter { $0.kind == "span" }
            for resource in wait.contested {
                if case .span(let span) = resource, case .edge(let edgeNum) = span.edge {
                    let covered = jsonSpans.contains {
                        $0.edgeId == Int64(edgeNum) && ($0.start ?? .max) <= span.start && ($0.end ?? .min) >= span.end
                    }
                    XCTAssertTrue(covered, "\(label): raw span \(span) must be covered by coalesced contested spans", line: line)
                }
            }
        }

        let sortedHeldKeys = held.keys.sorted()
        XCTAssertEqual(snapshot.heldDepartures.map(\.trainId), sortedHeldKeys.map { Int64($0.rawValue) }, label, line: line)
        for (item, trainID) in zip(snapshot.heldDepartures, sortedHeldKeys) {
            guard let reason = held[trainID] else { continue }
            switch reason {
            case .noRoute(let station):
                XCTAssertEqual(item.reason, "noRoute", label, line: line)
                XCTAssertEqual(item.targetStationId, Int64(station.rawValue), label, line: line)
                XCTAssertEqual(item.targetStationName, world.station(id: station)?.name ?? "#\(station.rawValue)", label, line: line)
            case .depotFull(let depot):
                XCTAssertEqual(item.reason, "depotFull", label, line: line)
                XCTAssertEqual(item.targetStationId, Int64(depot.rawValue), label, line: line)
                XCTAssertEqual(item.targetStationName, world.station(id: depot)?.name ?? "#\(depot.rawValue)", label, line: line)
            }
            XCTAssertEqual(item.isStranded, stranded.contains(trainID), label, line: line)
        }
    }

    // MARK: - Tests

    /// Decision 1736's two-phase buffer convention: NULL handle returns -1,
    /// undersized buffer writes NUL at index 0 only and never past capacity,
    /// and querying mutates zero bytes of the saved world.
    func testNullHandleAndBufferConvention() throws {
        var sentinel = [CChar](repeating: 0x55, count: 64)
        XCTAssertEqual(worldSignalAlertsJSON(nil, nil, 0), -1)
        XCTAssertEqual(worldSignalAlertsJSON(nil, &sentinel, 64), -1)
        XCTAssertTrue(sentinel.allSatisfy { $0 == 0x55 }, "null handle must not touch output buffer")
        XCTAssertNil(rawJSON(nil))

        let (deadlockedWorld, _, _) = try sharedSingleTrackDeadlockWorld()
        let handle = try loadWorld(deadlockedWorld)
        let before = save(handle)

        let length = worldSignalAlertsJSON(handle, nil, 0)
        XCTAssertGreaterThan(length, 0)
        for capacity in [Int32(-1), 0, 1, length / 2, length, length + 1] {
            var buffer = [CChar](repeating: 0x55, count: Int(length) + 17)
            XCTAssertEqual(worldSignalAlertsJSON(handle, &buffer, capacity), length, "capacity \(capacity)")
            let written = capacity > length ? Int(length) + 1 : capacity > 0 ? 1 : 0
            XCTAssertTrue(buffer[written...].allSatisfy { $0 == 0x55 }, "no writes past \(written) for capacity \(capacity)")
            if written > 0 {
                XCTAssertEqual(buffer[written - 1], 0, "NUL-terminated for capacity \(capacity)")
            }
        }
        XCTAssertEqual(save(handle), before, "signal alerts query must be strictly read-only")
    }

    func testHealthyWorldsAndCommittedFixturesMatchIOS() throws {
        let taiwan = try XCTUnwrap(worldCreateTaiwanNew(1))
        let rawTaiwan = UInt(bitPattern: taiwan)
        addTeardownBlock {
            if let ptr = UnsafeMutableRawPointer(bitPattern: rawTaiwan) {
                worldFree(ptr)
            }
        }
        let taiwanSnap = try snapshot(taiwan)
        XCTAssertEqual(taiwanSnap.waitingCount, 0)
        XCTAssertEqual(taiwanSnap.deadlockedCount, 0)
        XCTAssertEqual(taiwanSnap.heldDepartureCount, 0)
        XCTAssertTrue(taiwanSnap.routeWaits.isEmpty)
        XCTAssertTrue(taiwanSnap.heldDepartures.isEmpty)
        XCTAssertTrue(taiwanSnap.strandedTrainIds.isEmpty)
        assertParity(taiwanSnap, with: try world(taiwan), "taiwan-new")

        for fixture in ["v16-assets-closed-year", "v93-term-loans"] {
            let handle = try openFixture(fixture)
            let before = save(handle)
            let snap = try snapshot(handle)
            assertParity(snap, with: try world(handle), fixture)
            XCTAssertEqual(save(handle), before, "\(fixture): read-only")
        }
    }

    func testSingleTrackMutualDeadlockMatchesIOS1to1AndRecovers() throws {
        let (deadlocked, shuttle, through) = try sharedSingleTrackDeadlockWorld()
        XCTAssertEqual(deadlocked.deadlockedTrains(), [shuttle, through])

        let handle = try loadWorld(deadlocked)
        let snap = try snapshot(handle)
        assertParity(snap, with: deadlocked, "single-track-deadlock")
        XCTAssertEqual(snap.deadlockedCount, 2)
        XCTAssertEqual(snap.waitingCount, 0)
        XCTAssertEqual(snap.routeWaits.count, 2)
        XCTAssertEqual(snap.routeWaits.map(\.reason), ["deadlock", "deadlock"])
        XCTAssertEqual(snap.routeWaits.map(\.trainName), ["Local 1", "Express 2"])
        XCTAssertEqual(snap.routeWaits.map(\.lineName), ["Shuttle", "Through"])
        XCTAssertEqual(snap.routeWaits.map(\.holderTrainName), ["Express 2", "Local 1"])
        XCTAssertTrue(snap.routeWaits.allSatisfy { $0.isDeadlocked && $0.isStuck && !$0.contested.isEmpty })
        // Blank map has no geoAnchor -> WGS-84 coordinates are nil while world/scene coords are present.
        XCTAssertTrue(snap.routeWaits.allSatisfy { $0.location != nil && $0.location?.latitudeE7 == nil && $0.focusLocation != nil })
        // Contested spans include station A's platform attribution.
        let contestedStations = Set(snap.routeWaits.flatMap(\.contested).compactMap(\.stationName))
        XCTAssertTrue(contestedStations.contains("A"), "expected station A in contested spans, got \(contestedStations)")

        // Advance 1 minute: dispatcher turns the through train back short -> deadlock clears.
        XCTAssertEqual(worldAdvance(handle, 1), 1)
        let after = try snapshot(handle)
        assertParity(after, with: try world(handle), "after-dispatcher-recovery")
        XCTAssertEqual(after.deadlockedCount, 0)
    }

    func testNonDeadlockedSignalWaitAndStandingStillHolderAndGeoCoords() throws {
        // Normal non-deadlocked route wait while mover holds movement authority.
        let (movingWorld, mover, waiter) = try singleTrackSignalWaitWorld(stopHolder: false)
        let movingHandle = try loadWorld(movingWorld)
        let movingSnap = try snapshot(movingHandle)
        assertParity(movingSnap, with: movingWorld, "signal-wait-moving-holder")
        XCTAssertEqual(movingSnap.deadlockedCount, 0)
        XCTAssertEqual(movingSnap.waitingCount, 1)
        XCTAssertGreaterThanOrEqual(movingSnap.clearedCount, 1)
        let waitItem = try XCTUnwrap(movingSnap.routeWaits.first)
        XCTAssertEqual(waitItem.trainId, Int64(waiter.rawValue))
        XCTAssertEqual(waitItem.holderTrainId, Int64(mover.rawValue))
        XCTAssertFalse(waitItem.isDeadlocked)
        XCTAssertFalse(waitItem.isStuck)
        XCTAssertNil(waitItem.holderStandingStill)
        XCTAssertNotEqual(waitItem.reason, "deadlock")
        XCTAssertFalse(waitItem.contested.isEmpty)
        // Geo-anchored world emits exact WGS-84 coordinates matching RealWorldFrame.
        let location = try XCTUnwrap(waitItem.location)
        let latE7 = try XCTUnwrap(location.latitudeE7)
        let lonE7 = try XCTUnwrap(location.longitudeE7)
        let frame = try XCTUnwrap(RealWorldFrame(world: movingWorld))
        let expectedGeo = frame.coordinate(worldX: Double(location.worldX), worldY: Double(location.worldY))
        XCTAssertEqual(Double(latE7) / 10_000_000.0, expectedGeo.latitude, accuracy: 1e-6)
        XCTAssertEqual(Double(lonE7) / 10_000_000.0, expectedGeo.longitude, accuracy: 1e-6)

        // Same setup with mover stopped by player (rate = 0): not deadlocked, but holderStandingStill = stoppedByPlayer & isStuck = true.
        let (stoppedWorld, _, _) = try singleTrackSignalWaitWorld(stopHolder: true)
        let stoppedHandle = try loadWorld(stoppedWorld)
        let stoppedSnap = try snapshot(stoppedHandle)
        assertParity(stoppedSnap, with: stoppedWorld, "signal-wait-stopped-holder")
        let stoppedWait = try XCTUnwrap(stoppedSnap.routeWaits.first)
        XCTAssertFalse(stoppedWait.isDeadlocked)
        XCTAssertEqual(stoppedWait.holderStandingStill, "stoppedByPlayer")
        XCTAssertTrue(stoppedWait.isStuck)
    }

    func testHeldDeparturesNoRouteStrandedAndDepotFull() throws {
        // 1) noRoute, before 30 min stranding threshold
        let (freshHeld, heldTrain, middle, terminus) = try heldNoRouteWorld(stranded: false)
        let freshHandle = try loadWorld(freshHeld)
        let freshSnap = try snapshot(freshHandle)
        assertParity(freshSnap, with: freshHeld, "held-no-route-fresh")
        XCTAssertEqual(freshSnap.deadlockedCount, 0)
        XCTAssertEqual(freshSnap.heldDepartureCount, 1)
        XCTAssertTrue(freshSnap.strandedTrainIds.isEmpty)
        let freshItem = try XCTUnwrap(freshSnap.heldDepartures.first)
        XCTAssertEqual(freshItem.trainId, Int64(heldTrain.rawValue))
        XCTAssertEqual(freshItem.reason, "noRoute")
        XCTAssertEqual(freshItem.targetStationId, Int64(middle.rawValue))
        XCTAssertEqual(freshItem.targetStationName, "M")
        XCTAssertEqual(freshItem.atStationId, Int64(terminus.rawValue))
        XCTAssertEqual(freshItem.atStationName, "F")
        XCTAssertFalse(freshItem.isStranded)

        // 2) noRoute past 30 min stranding threshold
        let (strandedWorld, strandedTrain, _, _) = try heldNoRouteWorld(stranded: true)
        let strandedHandle = try loadWorld(strandedWorld)
        let strandedSnap = try snapshot(strandedHandle)
        assertParity(strandedSnap, with: strandedWorld, "held-no-route-stranded")
        XCTAssertEqual(strandedSnap.strandedTrainIds, [Int64(strandedTrain.rawValue)])
        XCTAssertEqual(strandedSnap.heldDepartures.first?.isStranded, true)

        // 3) depotFull (decision 280 / 497 / 1270)
        let (depotWorld, stationA, depot) = try heldDepotFullWorld()
        let depotHandle = try loadWorld(depotWorld)
        let depotSnap = try snapshot(depotHandle)
        assertParity(depotSnap, with: depotWorld, "held-depot-full")
        XCTAssertEqual(depotSnap.deadlockedCount, 0)
        XCTAssertEqual(depotSnap.heldDepartureCount, 1)
        let depotItem = try XCTUnwrap(depotSnap.heldDepartures.first)
        XCTAssertEqual(depotItem.reason, "depotFull")
        XCTAssertEqual(depotItem.targetStationId, Int64(depot.rawValue))
        XCTAssertEqual(depotItem.targetStationName, "Depot")
        XCTAssertEqual(depotItem.atStationId, Int64(stationA.rawValue))
        XCTAssertEqual(depotItem.atStationName, "A")
        XCTAssertFalse(depotItem.blockingOtherTrains)

        // 4) Traffic control off: noRoute still reported, depotFull clears (HeldDeparture.swift parity).
        var noTrafficNoRoute = freshHeld
        try noTrafficNoRoute.setTrafficControl(false)
        let noTcNoRouteSnap = try snapshot(try loadWorld(noTrafficNoRoute))
        assertParity(noTcNoRouteSnap, with: noTrafficNoRoute, "no-tc-no-route")
        XCTAssertFalse(noTcNoRouteSnap.trafficControlEnabled)
        XCTAssertEqual(noTcNoRouteSnap.clearedCount, 0)
        XCTAssertEqual(noTcNoRouteSnap.heldDepartureCount, 1)

        var noTrafficDepot = depotWorld
        try noTrafficDepot.setTrafficControl(false)
        let noTcDepotSnap = try snapshot(try loadWorld(noTrafficDepot))
        assertParity(noTcDepotSnap, with: noTrafficDepot, "no-tc-depot-full")
        XCTAssertFalse(noTcDepotSnap.trafficControlEnabled)
        XCTAssertEqual(noTcDepotSnap.heldDepartureCount, 0)
    }

    // MARK: - Golden samples for Android Kotlin cross-platform parity

    /// Golden JSON files read by Android's `DeadlockBridgeTest.kt` without the
    /// native library; `DEADLOCK_JSON_NEW=1` regenerates them from GameCoreC.
    func testAndroidsSamplesAreWhatTheInterfaceSays() throws {
        let folder = Self.root.appendingPathComponent("Android/app/src/test/resources/deadlock")
        let taiwan = try XCTUnwrap(worldCreateTaiwanNew(1))
        let rawTaiwan = UInt(bitPattern: taiwan)
        addTeardownBlock {
            if let ptr = UnsafeMutableRawPointer(bitPattern: rawTaiwan) {
                worldFree(ptr)
            }
        }
        let samples: [(String, Data?)] = [
            ("empty.json", rawJSON(taiwan)),
            ("deadlock.json", rawJSON(try loadWorld(try sharedSingleTrackDeadlockWorld().world))),
            ("signal-wait.json", rawJSON(try loadWorld(try singleTrackSignalWaitWorld(stopHolder: false).world))),
            ("signal-wait-stopped-holder.json", rawJSON(try loadWorld(try singleTrackSignalWaitWorld(stopHolder: true).world))),
            ("held-no-route.json", rawJSON(try loadWorld(try heldNoRouteWorld(stranded: true).world))),
            ("held-depot-full.json", rawJSON(try loadWorld(try heldDepotFullWorld().world))),
        ]
        for (name, raw) in samples {
            let text = try XCTUnwrap(raw, name) + Data("\n".utf8)
            let file = folder.appendingPathComponent(name)
            if ProcessInfo.processInfo.environment["DEADLOCK_JSON_NEW"] == "1" {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try text.write(to: file)
            }
            XCTAssertEqual(try Data(contentsOf: file), text, "\(name): DEADLOCK_JSON_NEW=1 writes it anew")
        }
    }
}
