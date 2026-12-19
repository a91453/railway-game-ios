import GameCore

/// Decision 1632. One upcoming pair on the diagram, with the ordinary
/// dispatch choice and the optional timed connection evaluated separately.
public struct OvertakeLoopPriorityReport: Equatable, Sendable {
    public let title: String
    public let corridor: String
    public let trains: String
    public let recommendation: String
    public let timing: String
    public let transfer: String?
    public let clearance: String
    public let warning: String?
    let decision: OvertakeDecisionResult
    let connection: OvertakeDecisionResult?
}

public enum OvertakeLoopPriorityAdvisor {
    private typealias Spec = OvertakeLoopPrioritySpec
    private typealias Engine = OvertakeLoopPriorityEngine

    private struct Leg: Hashable {
        let from: StationID
        let to: StationID
    }

    private struct Visit {
        let station: StationID
        let arrival: Int64
        var departure: Int64
        let calls: Bool
        var path: [TrackTraversal] = []
        var platforms: [TrackPlatform]?

        func sharesTrack(with other: Visit) -> Bool {
            path.isEmpty || other.path.isEmpty || path.contains(where: other.path.contains)
        }
    }

    private struct Run {
        let line: LineID
        let train: TrainID?
        let name: String
        let tier: TrainServiceClass
        let speed: Int64
        let length: Int
        let visits: [Visit]
    }

    private struct Passage {
        let run: Run
        let index: Int
        var here: Visit { run.visits[index] }
    }

    /// The caller passes the same value snapshots as the chart. Structured
    /// concurrency keeps cancellation attached to the view's refresh task.
    @concurrent public static func report(for diagram: TrainDiagram?, in world: GameWorld,
                                          language: DisplayLanguage) async -> OvertakeLoopPriorityReport? {
        guard let diagram, diagram.now <= diagram.to, !diagram.trips.isEmpty, !Task.isCancelled else { return nil }
        var legs = Set<Leg>()
        let stops = diagram.stations.map(\.id)
        let window = max(diagram.now, diagram.from)...diagram.to
        for (i, pair) in zip(stops, stops.dropFirst()).enumerated() {
            if diagram.singleTrack.indices.contains(i), diagram.singleTrack[i] { continue }
            legs.insert(Leg(from: pair.0, to: pair.1))
            legs.insert(Leg(from: pair.1, to: pair.0))
        }
        guard !legs.isEmpty else { return nil }
        var byLeg: [Leg: [Passage]] = [:]
        for line in world.lines {
            guard !Task.isCancelled else { return nil }
            let rows = line.isRing ? line.stops + Array(line.stops.prefix(1)) : line.stops
            guard zip(rows, rows.dropFirst()).contains(where: { legs.contains(Leg(from: $0.0, to: $0.1)) }) else { continue }
            let distances = zip(rows, rows.dropFirst()).map { distance($0.0, $0.1, world) }
            let trips = line.id == diagram.line ? diagram.trips : sharedTrips(line, diagram, world)
            let fleetLength = line.trains.compactMap { world.train(id: $0).map(lengthMetres) }.max()
            var lanes: [[StationID]: RunLane] = [:]
            for run in line.runs where run.lane != nil {
                lanes[run.calls(stopCount: line.stops.count).map { rows[$0] }] = run.lane
            }
            for trip in trips where !trip.isEmptyRun {
                guard !Task.isCancelled else { return nil }
                let train = trip.train.flatMap { world.train(id: $0) }
                guard trip.train == nil || train != nil else { continue }
                for points in trip.lines {
                    var visits = visits(points, rows: rows, distances: distances)
                    guard visits.count >= 2 else { continue }
                    let lane = lanes.isEmpty ? nil : lanes[visits.filter(\.calls).map(\.station)]
                    let routes = line.patterns.indices.contains(trip.service - 1)
                        ? line.patterns[trip.service - 1].routePreferences : line.routePreferences
                    if !routes.isEmpty { apply(routes, lane: lane, stops: line.stops, to: &visits) }
                    let tier = tier(of: train, on: line, skips: visits.contains { !$0.calls }, lane: lane)
                    let run = Run(line: line.id, train: trip.train, name: trip.name.isEmpty ? line.name : trip.name,
                                  tier: tier, speed: train?.performance.topSpeed ?? line.performance.topSpeed,
                                  length: train.map(lengthMetres) ?? fleetLength ?? 0, visits: visits)
                    for i in visits.indices.dropLast() where window.contains(visits[i].departure) {
                        let key = Leg(from: visits[i].station, to: visits[i + 1].station)
                        guard legs.contains(key) else { continue }
                        byLeg[key, default: []].append(Passage(run: run, index: i))
                    }
                }
            }
        }

        // A stable order even if several stations have the same departure.
        // Prefer a real loop to an upstream hold at a two-track station.
        var best: (slow: Passage, fast: Passage, end: Int)?
        var bestKey: (Int, Int64, Int64, StationID, StationID)?
        for (leg, group) in byLeg where group.count > 1 {
            guard !Task.isCancelled else { return nil }
            let count = world.trackPlatforms(of: leg.from).count
            guard count >= 2, let first = group.first,
                  group.contains(where: { $0.run.line == diagram.line }),
                  group.contains(where: { $0.run.tier != first.run.tier || $0.run.speed != first.run.speed }) else { continue }
            let ordered = group.sorted {
                if $0.here.arrival != $1.here.arrival { return $0.here.arrival < $1.here.arrival }
                return faster($1.run, than: $0.run)
            }
            for (i, slow) in ordered.enumerated() where slow.here.calls && slow.run.length > 0 {
                guard !Task.isCancelled else { return nil }
                for fast in ordered.dropFirst(i + 1) {
                    let lead = fast.here.arrival - slow.here.departure
                    if lead > Spec.maxUpstreamHoldSec { break }
                    guard !Task.isCancelled else { return nil }
                    guard slow.run.line == diagram.line || fast.run.line == diagram.line,
                          slow.run.train == nil || slow.run.train != fast.run.train,
                          slow.here.sharesTrack(with: fast.here),
                          !fast.run.tier.isFreight, faster(fast.run, than: slow.run) else { continue }
                    let key = (count > 2 ? 0 : 1, slow.here.departure, fast.here.arrival, leg.from, leg.to)
                    if let bestKey, key >= bestKey { break }
                    let end = commonEnd(slow, fast, legs: legs, world: world)
                    let slowEnd = slow.run.visits[slow.index + end].arrival
                    let fastEnd = fast.run.visits[fast.index + end].arrival
                    guard slowEnd > slow.here.departure, fastEnd > fast.here.departure,
                          slowEnd <= diagram.to, fastEnd <= diagram.to else { continue }
                    if diagram.singleTrack.isEmpty, world.parallelTracks(between: leg.from, and: leg.to) < 2 { break }
                    best = (slow, fast, end)
                    bestKey = key
                    break
                }
            }
        }
        guard let best, !Task.isCancelled else { return nil }
        return evaluate(best.slow, best.fast, end: best.end, world: world, language: language)
    }

    /// Project only the other line's timetables. Building its entire diagram
    /// would also recompute its history, marks and traffic-control waits.
    private static func sharedTrips(_ line: ServiceLine, _ chart: TrainDiagram, _ world: GameWorld) -> [TrainDiagram.Trip] {
        let rows = TrainDiagram.Rows(line: line)
        var trips = TrainDiagram.runTrips(of: line, rows: rows, from: chart.now, to: chart.to, now: chart.now)
        for (service, ids) in ([line.trains] + line.patterns.map(\.trains)).enumerated() {
            for id in ids {
                guard !Task.isCancelled else { return [] }
                guard let train = world.train(id: id), !train.isDeadheading else { continue }
                trips += TrainDiagram.trips(of: train, service: service, rows: rows, from: chart.now, to: chart.to)
            }
        }
        return trips
    }

    /// A preference covers the whole leg, including intermediate passes.
    /// Separate local and express paths may serve the same two stations.
    private static func apply(_ routes: [LineRoutePreference], lane: RunLane?, stops: [StationID],
                              to visits: inout [Visit]) {
        var from = 0
        for to in visits.indices.dropFirst() where visits[to].calls {
            defer { from = to }
            let matches = routes.filter { stops[$0.from] == visits[from].station && stops[$0.to] == visits[to].station }
            guard let route = matches.first(where: { $0.lane == lane }) ?? matches.first(where: { $0.lane == nil }) else { continue }
            for i in from..<to { visits[i].path = route.tracks }
            visits[to].platforms = [route.platform] + route.alternates
        }
    }

    private static func lengthMetres(_ train: Train) -> Int {
        let unit = WorldCoordinate.unitsPerMetre
        // Train.length is centre to centre and zero for a single car.
        return Int((Int64(train.cars) * train.carPitch + unit - 1) / unit)
    }

    private static func tier(of train: Train?, on line: ServiceLine, skips: Bool, lane: RunLane?) -> TrainServiceClass {
        if line.isFreight { return .freightLight }
        if line.isHighSpeed || train?.type?.isHighSpeed == true || train?.type == .emu3000
            || train?.type == .taroko || train?.type == .puyuma { return .limitedExpress }
        if lane == .express || TrainDiagramAnomalyAdvisor.isExpress(train?.type, highSpeedLine: false) { return .express }
        return skips ? .rapid : .local
    }

    private static func faster(_ fast: Run, than slow: Run) -> Bool {
        func rank(_ tier: TrainServiceClass) -> Int {
            switch tier {
            case .freightLight, .freightHeavy: 0
            case .local: 1
            case .rapid: 2
            case .express: 3
            case .limitedExpress: 4
            }
        }
        return rank(fast.tier) > rank(slow.tier) || (fast.tier == slow.tier && fast.speed > slow.speed)
    }

    private static func distance(_ a: StationID, _ b: StationID, _ world: GameWorld) -> Int64 {
        guard let p = world.station(id: a)?.point, let q = world.station(id: b)?.point else { return 0 }
        let x = q.x - p.x, y = q.y - p.y
        return UnservedCluster.squareRoot(x * x + y * y) / WorldCoordinate.unitsPerMetre
    }

    /// Collapse a dwell to one call. Fill skipped rows by distance, keeping
    /// them distinct from stops even when their estimated time is identical.
    private static func visits(_ points: [TrainDiagram.Point], rows: [StationID], distances: [Int64]) -> [Visit] {
        var result: [Visit] = []
        var previous: Int?
        for point in points {
            guard let row = Int(exactly: point.place), rows.indices.contains(row), !Task.isCancelled else { return [] }
            if let previous, let last = result.last {
                if previous == row {
                    result[result.count - 1].departure = point.time
                    continue
                }
                let step = row > previous ? 1 : -1
                if abs(row - previous) > 1 {
                    var metres: Int64 = 0
                    var passed: [(StationID, Int64)] = []
                    for i in stride(from: previous, to: row, by: step) {
                        metres += distances[min(i, i + step)]
                        if i + step != row { passed.append((rows[i + step], metres)) }
                    }
                    let duration = point.time - last.departure
                    guard metres > 0, duration > 0 else { return [] }
                    for (station, offset) in passed {
                        let time = last.departure + metres.dividingFullWidth(duration.multipliedFullWidth(by: offset)).quotient
                        result.append(Visit(station: station, arrival: time, departure: time, calls: false))
                    }
                }
            }
            result.append(Visit(station: rows[row], arrival: point.time, departure: point.time, calls: true))
            previous = row
        }
        return result
    }

    /// End at the next possible refuge or the last common station before
    /// a divergence, turnback or terminus. Never compare opposite directions.
    private static func commonEnd(_ slow: Passage, _ fast: Passage, legs: Set<Leg>, world: GameWorld) -> Int {
        let a = slow.run.visits, b = fast.run.visits
        var end = 1
        while slow.index + end + 1 < a.count, fast.index + end + 1 < b.count {
            let i = slow.index + end
            let here = a[i].station, next = a[i + 1].station
            guard world.trackPlatforms(of: here).count < 3, next != a[i - 1].station,
                  next == b[fast.index + end + 1].station, legs.contains(Leg(from: here, to: next)),
                  a[i].sharesTrack(with: b[fast.index + end]) else { break }
            end += 1
        }
        return end
    }

    private static func evaluate(_ slow: Passage, _ fast: Passage, end: Int,
                                 world: GameWorld, language: DisplayLanguage) -> OvertakeLoopPriorityReport? {
        let start = slow.here, finish = slow.run.visits[slow.index + end]
        let platforms = world.trackPlatforms(of: start.station) + world.trackPlatforms(of: finish.station)
        let edges = Set(platforms.map(\.edge))
        var occupied = Set<TrackPlatform>()
        var own = Set<TrackPlatform>()
        for train in world.trains {
            guard !Task.isCancelled else { return nil }
            guard case .onEdge(let head, _)? = train.position,
                  edges.contains(head.edge) || train.trailEdges.contains(where: edges.contains) else { continue }
            for case .span(let span) in world.occupiedResources(of: train.id) where edges.contains(span.edge) {
                for p in platforms where p.edge == span.edge && span.start < p.end && p.start < span.end {
                    if train.id == slow.run.train { own.insert(p) } else { occupied.insert(p) }
                }
            }
        }
        guard let current = profile(start.station, in: world, occupied: occupied, own: own, length: slow.run.length,
                                    slowPlatforms: start.platforms, fastPlatforms: fast.here.platforms),
              let station = world.station(id: finish.station) else { return nil }
        let next = profile(finish.station, in: world, occupied: occupied, own: own, length: slow.run.length, checkIslands: false)
        var metres: Int64 = 0
        for i in slow.index..<(slow.index + end) {
            metres += distance(slow.run.visits[i].station, slow.run.visits[i + 1].station, world)
        }
        let slowTime = Int(finish.arrival - start.departure)
        let fastTime = Int(fast.run.visits[fast.index + end].arrival - fast.here.departure)
        let headway = Int(ServiceLine.minimumHeadwayMinutes * GameTime.secondsPerMinute)
        func trial(transfer: Bool) -> OvertakeDecisionResult {
            Engine.evaluate(OvertakeEvaluationInput(
                caseID: "diagram", corridorName: current.stationName + " → " + station.name,
                slowTrainClass: slow.run.tier, expressTrainClass: fast.run.tier,
                slowTrainLengthM: slow.run.length, distanceToNextRefugeM: Int(metres),
                slowRunToNextRefugeSec: slowTime, expressRunToNextRefugeSec: fastTime,
                slowAvgSpeedKmh: max(1, Int(metres) * 36 / (10 * slowTime)),
                expressAvgSpeedKmh: max(1, Int(metres) * 36 / (10 * fastTime)),
                currentLeadSec: Int(fast.here.arrival - start.departure), minHeadwaySec: headway,
                passAheadMarginSec: Spec.defaultPassAheadMarginSec, switchClearanceSec: Spec.refugeSwitchClearanceSec,
                slowScheduledDwellSec: Int(start.departure - start.arrival),
                expressStopsAtCurrentStation: fast.here.calls,
                expressDwellAtCurrentStationSec: Int(fast.here.departure - fast.here.arrival),
                requestTimedTransfer: transfer, climbGradePermille: 0, climbLengthM: 0,
                currentStation: current, nextRefugeStation: next))
        }
        let decision = trial(transfer: false)
        guard decision.selectedAction != .rejectInput, !Task.isCancelled else { return nil }
        let connection = slow.run.tier.isFreight ? nil : trial(transfer: true)
        return describe(slow, fast, current: current, destination: station.name, decision: decision,
                        connection: connection, language: language)
    }

    /// The world records platform stretches, not dispatch roles. Estimate
    /// the two through tracks by the closest pair (the two inner tracks of
    /// the double-island template). Count distinct edges, never platform faces.
    private static func profile(_ id: StationID, in world: GameWorld, occupied: Set<TrackPlatform>, own: Set<TrackPlatform>,
                                length: Int, slowPlatforms: [TrackPlatform]? = nil, fastPlatforms: [TrackPlatform]? = nil,
                                checkIslands: Bool = true) -> StationRefugeProfile? {
        guard let station = world.station(id: id) else { return nil }
        var seen = Set<TrackEdgeID>()
        let tracks = world.trackPlatforms(of: id).filter { seen.insert($0.edge).inserted }
        guard tracks.count >= 2 else { return nil }
        let centres = tracks.map { world.trackGeometry(of: $0.edge)?.location(at: ($0.start + $0.end) / 2).position }
        var nearest = Int64.max
        var main = [tracks[0], tracks[1]]
        for i in tracks.indices {
            guard let a = centres[i], !Task.isCancelled else { return nil }
            for j in tracks.indices.dropFirst(i + 1) {
                guard let b = centres[j] else { continue }
                let x = a.x - b.x, y = a.y - b.y, z = a.z - b.z
                let gap = x * x + y * y + z * z
                if gap < nearest {
                    nearest = gap
                    main = [tracks[i], tracks[j]]
                }
            }
        }
        let sidings = tracks.filter { !main.contains($0) }
        // A train can stay on its own siding. Its occupied main track
        // cannot be counted as the emergency escape route.
        let blocked = occupied.union(own)
        let free = sidings.filter { !occupied.contains($0) }
        let usable = free.isEmpty ? sidings : free
        let unit = WorldCoordinate.unitsPerMetre
        let effective = Int((usable.map(\.length).max() ?? 0) / unit)
        // Two disjoint island pairs, one with room on both sides.
        var paired = false
        if checkIslands, tracks.count >= Spec.doubleIslandMinTracks, station.operationMode.allowsService {
            for i in main.indices where !blocked.contains(main[i]) {
                guard fastPlatforms?.contains(main[i]) != false else { continue }
                for side in free where side.length / unit >= length {
                    guard slowPlatforms?.contains(side) != false else { continue }
                    guard world.platformChange(from: main[i], to: side)?.kind == .acrossPlatform else { continue }
                    paired = sidings.contains {
                        $0 != side && world.platformChange(from: main[1 - i], to: $0)?.kind == .acrossPlatform
                    }
                    if paired { break }
                }
                if paired { break }
            }
        }
        return StationRefugeProfile(
            stationID: String(id.rawValue), stationName: station.name, totalTracks: tracks.count,
            mainTracks: main.count, occupiedMainTracks: main.filter { blocked.contains($0) }.count,
            sidingTracks: sidings.count, occupiedSidingTracks: sidings.count - free.count,
            sidingEffectiveLengthM: effective, isDoubleIslandPlatform: paired, isPocketSiding: false)
    }

    private static func describe(_ slow: Passage, _ fast: Passage, current: StationRefugeProfile,
                                 destination: String, decision: OvertakeDecisionResult,
                                 connection: OvertakeDecisionResult?, language: DisplayLanguage) -> OvertakeLoopPriorityReport? {
        func label(_ passage: Passage) -> String {
            let kind = switch passage.run.tier {
            case .freightLight, .freightHeavy: language.text("Freight", "貨列")
            case .local: language.text("Local", "區間車")
            case .rapid: language.text("Rapid", "快速")
            case .express: language.text("Express", "急行")
            case .limitedExpress: language.text("Limited express", "特急")
            }
            return "\(passage.run.name) (\(kind))"
        }
        let action: String
        switch decision.selectedAction {
        case .escapeToNextRefuge: action = language.text("Run ahead to \(destination)", "先跑到\(destination)")
        case .passThroughRefuge, .timedTransferRefuge: action = language.text("Wait here for the faster train", "在本站待避，讓快車先行")
        case .skipToNextLongSiding: action = language.text("Use the longer siding at \(destination)", "改到\(destination)的長副線待避")
        case .holdAtUpstreamStation: action = language.text("Hold at the previous station", "在前一站等候")
        case .rejectInput: return nil
        }
        let margin = decision.expressClearMarginSec
        let signed = margin > 0 ? "+\(margin)" : "\(margin)"
        let hold = decision.slowExtraHoldSec
        let transfer = connection.map { trial in
            trial.flags.contains(.crossPlatformTransferGuaranteed)
                ? language.text("Cross-platform connection possible with \(trial.slowExtraHoldSec) s of extra waiting.",
                                "慢車多等 \(trial.slowExtraHoldSec) 秒，可在同一月台對側接續。")
                : language.text("No cross-platform connection for this pair.", "這兩班車無法在同一月台對側接續。")
        }
        let length = slow.run.length
        let siding = current.sidingEffectiveLengthM
        let available = current.mainTracks - current.occupiedMainTracks
        let warning: String?
        if decision.flags.contains(.emergencyMainTrackViolated) {
            warning = language.text("All main tracks are occupied. Keep one clear for emergencies.",
                                    "正線已滿，須保留一股緊急逃生正線。")
        } else if current.sidingTracks == 0 {
            warning = language.text("No siding at this station.", "本站無待避副線。")
        } else if current.sidingTracks == current.occupiedSidingTracks {
            warning = language.text("All sidings are occupied.", "待避副線已滿。")
        } else if length > siding {
            warning = language.text("The train is too long for the siding.", "列車超過待避副線有效長。")
        } else {
            warning = nil
        }
        let time = GameTime(seconds: slow.here.departure).clockText
        return OvertakeLoopPriorityReport(
            title: language.text("Overtaking margins and connections", "待避線緩急接續與超越餘裕顧問"),
            corridor: "\(time) · \(current.stationName) → \(destination)",
            trains: language.text("\(label(slow)) followed by \(label(fast))", "\(label(slow)) 在前，\(label(fast)) 在後"),
            recommendation: action,
            timing: language.text("Run-ahead margin \(signed) s · Extra wait \(hold) s",
                                  "先跑餘裕 \(signed) 秒 · 額外等候 \(hold) 秒"),
            transfer: transfer,
            clearance: language.text("Estimates · Train \(length) m · Siding \(siding) m · Free main tracks \(available)",
                                     "估算 · 車長 \(length) 公尺 · 副線有效長 \(siding) 公尺 · 空正線 \(available) 股"),
            warning: warning, decision: decision, connection: connection)
    }
}
