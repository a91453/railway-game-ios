import GameCore

// Decision 2484: real-time signal waits, deadlocks and held departures through
// the C interface (read-only).
//
// Everything here is derived from GameCore's authoritative single-memo query
// (`GameWorld.heldDeparturesAndRouteWaits()`, decision 1254) and public queries
// (`reservedResources`, `stationsStoppedAt`, `passingPlace`,
// `scheduledTrafficWaits`, `trainGoingFirst`, `trainGoingFirstToPlatform`,
// `strandedTrains`). Nothing mutates the world, saves, or any bridge cache, and
// no manual deadlock-rescue API is fabricated: on iOS deadlocks are resolved
// only automatically by `WorldAdvance` or by the player's normal layout and
// fleet actions.
//
// The snapshot is written as deterministic whole-number UTF-8 JSON (schema 1)
// using `TelemetryJSON` under decision 1736's two-phase buffer convention
// (`AdvisorTelemetryBridge.swift`): no Foundation, no ICU, no floating-point
// numbers in JSON.

// MARK: - Helpers

private func nodeNumber(_ id: TrackNodeID) -> Int64 {
    switch id {
    case .node(let number): Int64(number)
    }
}

private func edgeNumber(_ id: TrackEdgeID) -> Int64 {
    switch id {
    case .edge(let number): Int64(number)
    }
}

private func executionIndices(_ execution: TimetableExecution) -> (stop: Int, cycle: Int64) {
    switch execution {
    case .waitingAtStop(let stop, let cycle), .travellingToStop(let stop, let cycle):
        (stop, cycle)
    }
}

/// Whole-integer world, 3D scene (millimetres from `box.sceneOrigin`), and
/// WGS-84 (`1e-7` degrees when the world has a geo anchor) coordinates.
private func locationJSON(_ coord: WorldCoordinate, in box: WorldBox) -> TelemetryJSON {
    let perMetre = Double(WorldCoordinate.unitsPerMetre)
    let sceneXMm = Int64(((Double(coord.x) - box.sceneOrigin.x) * 1_000.0 / perMetre).rounded())
    let sceneZMm = Int64(((Double(coord.y) - box.sceneOrigin.y) * 1_000.0 / perMetre).rounded())
    let geo = box.frame?.coordinate(of: coord)
    let latitudeE7 = geo.map { Int64(($0.latitude * 10_000_000.0).rounded()) }
    let longitudeE7 = geo.map { Int64(($0.longitude * 10_000_000.0).rounded()) }
    return .object([
        ("worldX", .int(coord.x)),
        ("worldY", .int(coord.y)),
        ("sceneXMm", .int(sceneXMm)),
        ("sceneZMm", .int(sceneZMm)),
        ("latitudeE7", .optional(latitudeE7)),
        ("longitudeE7", .optional(longitudeE7)),
    ])
}

private func squaredDistance(_ a: WorldCoordinate, _ b: WorldCoordinate) -> Double {
    let dx = Double(a.x - b.x)
    let dy = Double(a.y - b.y)
    return dx * dx + dy * dy
}

/// Mirrors iOS `ServiceText.swift` (`standingStill(_:held:)`, decision 497).
private func standingStillReason(
    of id: TrainID,
    world: GameWorld,
    trainByID: [TrainID: Train],
    lineByID: [LineID: ServiceLine],
    held: [TrainID: HeldDeparture]
) -> String? {
    guard let train = trainByID[id], train.position != nil else { return nil }
    if train.movement.rate == 0 { return "stoppedByPlayer" }
    switch held[id] {
    case .noRoute?: return "noRoute"
    case .depotFull?: return "depotFull"
    case nil: break
    }
    guard train.execution == nil else { return nil }
    guard let lineID = world.assignedLine(of: id), let line = lineByID[lineID] else { return "onNoLine" }
    return line.window.contains(minuteOfDay: world.clock.now.minuteOfDay) ? nil : "outOfHours"
}

/// Mirrors iOS `TrafficOverlay.swift` (`waitReason`) and `ServiceText.swift`
/// (`routeWaitText`), classifying every route wait in the same precedence order.
private func waitReason(
    for wait: RouteWait,
    train: Train?,
    world: GameWorld,
    isAtPassingPlace: Bool,
    scheduledWaits: inout [ScheduledTrafficWait]?
) -> String {
    if wait.isDeadlocked { return "deadlock" }
    if wait.contested.isEmpty {
        if let execution = train?.execution {
            let (stop, cycle) = executionIndices(execution)
            if scheduledWaits == nil { scheduledWaits = world.scheduledTrafficWaits() }
            if let scheduled = scheduledWaits?.first(where: {
                $0.train == wait.train && $0.other == wait.holder && $0.stop == stop && $0.cycle == cycle
            }) {
                return scheduled.kind == .overtake ? "standAside" : "meet"
            }
        }
        if world.trainGoingFirstToPlatform(before: wait.train)?.train == wait.holder {
            return "platformQueue"
        }
        if world.trainGoingFirst(before: wait.train) == wait.holder {
            return "yieldTurn"
        }
        return "route"
    }
    if isAtPassingPlace { return "standAside" }
    if case .travellingToStop? = train?.execution { return "following" }
    return "route"
}

/// Coalesces adjacent contested spans on the same edge sharing the same
/// overlapping station platform (matching iOS `TrafficOverlay.trafficTrack`
/// while preserving station platform attribution), keeping nodes before spans
/// in deterministic `TrackResource` order.
private func contestedResourcesJSON(
    _ resources: [TrackResource],
    in box: WorldBox,
    stationByID: [StationID: Station]
) -> (items: [TelemetryJSON], candidatePoints: [WorldCoordinate]) {
    let world = box.world
    var nodes: [TrackNodeID] = []
    var spans: [TrackSpan] = []
    for resource in resources {
        switch resource {
        case .node(let id): nodes.append(id)
        case .span(let span): spans.append(span)
        }
    }
    nodes.sort()
    spans.sort()

    var items: [TelemetryJSON] = []
    var candidatePoints: [WorldCoordinate] = []

    var lastNode: TrackNodeID?
    for nodeID in nodes {
        if nodeID == lastNode { continue }
        lastNode = nodeID
        let coord = world.trackNode(nodeID)?.position
        if let coord { candidatePoints.append(coord) }
        items.append(.object([
            ("kind", .string("node")),
            ("nodeId", .int(nodeNumber(nodeID))),
            ("location", coord.map { locationJSON($0, in: box) } ?? .null),
        ]))
    }

    var runs: [(edge: TrackEdgeID, start: Int64, end: Int64, station: StationID?)] = []
    for span in spans {
        let station = world.network.platforms(on: span.edge).first {
            $0.start < span.end && span.start < $0.end
        }?.station
        if let last = runs.last, last.edge == span.edge, last.end == span.start, last.station == station {
            runs[runs.count - 1].end = span.end
        } else {
            runs.append((span.edge, span.start, span.end, station))
        }
    }

    for run in runs {
        let coord: WorldCoordinate?
        if let geometry = world.trackGeometry(of: run.edge), geometry.length > 0 {
            let clampedStart = min(max(run.start, 0), geometry.length)
            let clampedEnd = min(max(run.end, clampedStart), geometry.length)
            let mid = clampedStart + (clampedEnd - clampedStart) / 2
            let startCoord = geometry.location(at: clampedStart).position
            let midCoord = geometry.location(at: mid).position
            let endCoord = geometry.location(at: clampedEnd).position
            coord = midCoord
            candidatePoints.append(startCoord)
            candidatePoints.append(midCoord)
            candidatePoints.append(endCoord)
        } else {
            coord = nil
        }
        items.append(.object([
            ("kind", .string("span")),
            ("edgeId", .int(edgeNumber(run.edge))),
            ("start", .int(run.start)),
            ("end", .int(run.end)),
            ("stationId", .optional(run.station.map { Int64($0.rawValue) })),
            ("stationName", .optional(run.station.flatMap { stationByID[$0]?.name })),
            ("location", coord.map { locationJSON($0, in: box) } ?? .null),
        ]))
    }

    return (items, candidatePoints)
}

// MARK: - Snapshot

/// Real-time signal waits, deadlocks and held departures of `box`'s world as
/// deterministic whole-number UTF-8 JSON (schema 1).
func signalAlertsJSON(_ box: WorldBox) -> String {
    let world = box.world
    let (held, rawWaits) = world.heldDeparturesAndRouteWaits()
    let waits = rawWaits.sorted { $0.train < $1.train }
    let stranded = world.strandedTrains()
    let strandedSet = Set(stranded)

    let trainByID = Dictionary(uniqueKeysWithValues: world.trains.map { ($0.id, $0) })
    let lineByID = Dictionary(uniqueKeysWithValues: world.lines.map { ($0.id, $0) })
    let stationByID = Dictionary(uniqueKeysWithValues: world.stations.map { ($0.id, $0) })

    // Matches iOS `TrafficOverlay.authorities.count`: placed trains holding a
    // non-empty movement authority under traffic control.
    var clearedCount: Int64 = 0
    if world.isTrafficControlEnabled {
        for train in world.trains where train.position != nil {
            if !world.reservedResources(of: train.id).isEmpty {
                clearedCount += 1
            }
        }
    }

    var scheduledWaits: [ScheduledTrafficWait]?
    var deadlockedCount: Int64 = 0
    let inTheWay = Set(waits.map(\.holder))

    let routeWaitObjects: [TelemetryJSON] = waits.map { wait in
        if wait.isDeadlocked { deadlockedCount += 1 }
        let train = trainByID[wait.train]
        let holder = trainByID[wait.holder]
        let lineID = world.assignedLine(of: wait.train)
        let holderLineID = world.assignedLine(of: wait.holder)
        let passingStation = world.passingPlace(of: wait.train)
        let atStation = passingStation ?? world.stationsStoppedAt(by: wait.train).first
        let reason = waitReason(
            for: wait,
            train: train,
            world: world,
            isAtPassingPlace: passingStation != nil,
            scheduledWaits: &scheduledWaits
        )
        let holderStill = standingStillReason(
            of: wait.holder,
            world: world,
            trainByID: trainByID,
            lineByID: lineByID,
            held: held
        )
        let isStuck = wait.isDeadlocked || holderStill != nil
        let headCoord = train?.position.flatMap { world.location(of: $0)?.position }
        let holderCoord = holder?.position.flatMap { world.location(of: $0)?.position }
        let contested = contestedResourcesJSON(wait.contested, in: box, stationByID: stationByID)

        // Matches iOS `TrafficOverlay.Wait.to`: nearest contested point to the
        // waiting train's head, else holder's head, else waiting train's head.
        let focusCoord: WorldCoordinate?
        if let headCoord {
            focusCoord = contested.candidatePoints.min {
                squaredDistance($0, headCoord) < squaredDistance($1, headCoord)
            } ?? holderCoord ?? headCoord
        } else {
            focusCoord = contested.candidatePoints.first ?? holderCoord
        }

        return .object([
            ("trainId", .int(Int64(wait.train.rawValue))),
            ("trainName", .string(train?.name ?? "#\(wait.train.rawValue)")),
            ("lineId", .optional(lineID.map { Int64($0.rawValue) })),
            ("lineName", .optional(lineID.flatMap { lineByID[$0]?.name })),
            ("holderTrainId", .int(Int64(wait.holder.rawValue))),
            ("holderTrainName", .string(holder?.name ?? "#\(wait.holder.rawValue)")),
            ("holderLineId", .optional(holderLineID.map { Int64($0.rawValue) })),
            ("holderLineName", .optional(holderLineID.flatMap { lineByID[$0]?.name })),
            ("isDeadlocked", .bool(wait.isDeadlocked)),
            ("isStuck", .bool(isStuck)),
            ("isAtPassingPlace", .bool(passingStation != nil)),
            ("reason", .string(reason)),
            ("holderStandingStill", .optional(holderStill)),
            ("stationId", .optional(atStation.map { Int64($0.rawValue) })),
            ("stationName", .optional(atStation.flatMap { stationByID[$0]?.name })),
            ("location", headCoord.map { locationJSON($0, in: box) } ?? .null),
            ("focusLocation", focusCoord.map { locationJSON($0, in: box) } ?? .null),
            ("contested", .array(contested.items)),
        ])
    }

    let waitingCount = Int64(waits.count) - deadlockedCount

    let heldObjects: [TelemetryJSON] = held.keys.sorted().compactMap { id in
        guard let reason = held[id] else { return nil }
        let train = trainByID[id]
        let lineID = world.assignedLine(of: id)
        let atStation = world.stationsStoppedAt(by: id).first
        let headCoord = train?.position.flatMap { world.location(of: $0)?.position }
        let (reasonTag, targetStation): (String, StationID) = switch reason {
        case .noRoute(let station): ("noRoute", station)
        case .depotFull(let depot): ("depotFull", depot)
        }
        return .object([
            ("trainId", .int(Int64(id.rawValue))),
            ("trainName", .string(train?.name ?? "#\(id.rawValue)")),
            ("lineId", .optional(lineID.map { Int64($0.rawValue) })),
            ("lineName", .optional(lineID.flatMap { lineByID[$0]?.name })),
            ("reason", .string(reasonTag)),
            ("targetStationId", .int(Int64(targetStation.rawValue))),
            ("targetStationName", .string(stationByID[targetStation]?.name ?? "#\(targetStation.rawValue)")),
            ("atStationId", .optional(atStation.map { Int64($0.rawValue) })),
            ("atStationName", .optional(atStation.flatMap { stationByID[$0]?.name })),
            ("blockingOtherTrains", .bool(inTheWay.contains(id))),
            ("isStranded", .bool(strandedSet.contains(id))),
            ("location", headCoord.map { locationJSON($0, in: box) } ?? .null),
        ])
    }

    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("second", .int(world.clock.now.seconds)),
        ("trafficControlEnabled", .bool(world.isTrafficControlEnabled)),
        ("clearedCount", .int(clearedCount)),
        ("waitingCount", .int(waitingCount)),
        ("deadlockedCount", .int(deadlockedCount)),
        ("heldDepartureCount", .int(Int64(heldObjects.count))),
        ("strandedTrainIds", .array(stranded.map { .int(Int64($0.rawValue)) })),
        ("routeWaits", .array(routeWaitObjects)),
        ("heldDepartures", .array(heldObjects)),
    ]).text
}

// MARK: - C export

/// Real-time signal waits, deadlocks and held departures as UTF-8 JSON under
/// decision 1736's buffer convention; `-1` for a null handle.
@c(rg_world_signal_alerts_json)
public func worldSignalAlertsJSON(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<CChar>?,
    _ capacity: Int32
) -> Int32 {
    emitTelemetry(WorldBox.from(handle).map { signalAlertsJSON($0) }, to: out, capacity: capacity)
}
