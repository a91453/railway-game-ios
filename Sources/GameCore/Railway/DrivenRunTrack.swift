/// The track a run driven by hand goes along (decision 686), read from the
/// world once when the run is taken over: from behind the train's tail,
/// under its body, and on the way it is to go to its next stop and a
/// little past it. Decision 2451: moved here from GamePresentation's
/// `ManualDriveTrack`, which draws trains on it, so that iOS and the C
/// interface read one track by one rule. Measured on the plan, in
/// fractions: for the screens only, never written back into the world.
public struct DrivenRunTrack: Sendable {
    /// How much track past the stopping point is read, in metres: more
    /// than a run may overrun (50 m) and the track the first car's front
    /// half is laid on.
    public static let pastStopMetres: Int64 = 120
    /// How far apart ``grades(length:)`` tells the way's grades, in metres.
    public static let gradeStepMetres = 25.0

    public let train: TrainID
    /// The track's points with their heights, tail end first.
    public let coordinates: [WorldCoordinate]
    /// How far along the track each point is, in world units, on the
    /// plan.
    public let distances: [Double]
    /// How far along the track the head was at the take-over, in world
    /// units.
    public let origin: Double
    /// Metres from there to the stopping point.
    public let stopMetres: Double
    /// Decision 1180: bridge stretches along the run, in metres from `origin`.
    public let bridgeSpans: [ClosedRange<Double>]
    /// Decision 1243 (PR-A2): tunnel stretches along the run, in metres from `origin`.
    public let tunnelSpans: [ClosedRange<Double>]
    /// Decision 1243 (PR-A2): ground/surface stretches along the run, in metres from `origin`.
    public let surfaceSpans: [ClosedRange<Double>]
    /// Decision 1243 (PR-A2): switch/turnout node distances along the run, in metres from `origin`.
    public let turnoutMetres: [Double]
    /// Decision 1234: the stop the world's train ran to at the take-over,
    /// as its timetable counts it, and the trip it was on: while it still
    /// runs to it, the track kept clear for it is the run's
    /// (``clearEnd(in:)``).
    public let leg: (stop: Int, cycle: Int64)?

    private static let units = Double(WorldCoordinate.unitsPerMetre)

    /// How long the track read is, in world units.
    public var length: Double { distances.last ?? 0 }

    /// The track of `train` in `world`, which has `remaining` world units
    /// of its run left to its stopping point, and `behind` world units of
    /// it past the train's tail; `nil` for a train not on the track.
    public init?(train: Train, in world: GameWorld, remaining: Int64, behind: Int64) {
        let totalAhead = max(remaining, 1) + Self.pastStopMetres * WorldCoordinate.unitsPerMetre
        let back = TrainWay.back(of: train, in: world, beyond: behind)
        let toStop = TrainWay.front(of: train, in: world, ahead: max(remaining, 1))
        let past = TrainWay.front(of: train, in: world, ahead: totalAhead)
        guard past.count > 1 else { return nil }
        (coordinates, distances) = Self.measured(back.reversed() + past.dropFirst())
        self.train = train.id
        if case .travellingToStop(let stop, let cycle)? = train.execution { leg = (stop, cycle) } else { leg = nil }
        origin = Self.measured(back).distances.last ?? 0
        stopMetres = (Self.measured(toStop).distances.last ?? 0) / Self.units
        bridgeSpans = TrainWay.bridgeRanges(of: train, in: world, ahead: totalAhead)
        tunnelSpans = TrainWay.tunnelRanges(of: train, in: world, ahead: totalAhead)
        surfaceSpans = TrainWay.surfaceRanges(of: train, in: world, ahead: totalAhead)
        turnoutMetres = TrainWay.turnoutDistances(of: train, in: world, ahead: totalAhead)
    }

    /// `points` without those that repeat the one before on the plan, and
    /// how far along them each is.
    private static func measured(_ points: [WorldCoordinate]) -> (coordinates: [WorldCoordinate], distances: [Double]) {
        var coordinates: [WorldCoordinate] = []
        var distances: [Double] = []
        for point in points {
            if let last = coordinates.last {
                let dx = Double(point.x - last.x), dy = Double(point.y - last.y)
                let step = (dx * dx + dy * dy).squareRoot()
                // A repeated point adds nothing and has no direction.
                guard step > 0 else { continue }
                distances.append(distances[distances.count - 1] + step)
            } else {
                distances.append(0)
            }
            coordinates.append(point)
        }
        return (coordinates, distances)
    }

    /// Decision 1180: whether the train's head is currently crossing a bridge
    /// `metres` into the run.
    public func isOnBridge(at metres: Double) -> Bool {
        bridgeSpans.contains { $0.contains(metres) }
    }

    /// Decision 1243 (PR-A2): whether the train's head is inside a tunnel `metres` into the run.
    public func isInTunnel(at metres: Double) -> Bool {
        tunnelSpans.contains { $0.contains(metres) }
    }

    /// Decision 1243 (PR-A2): whether the train's head is on ground/surface track `metres` into the run.
    public func isOnSurface(at metres: Double) -> Bool {
        surfaceSpans.contains { $0.contains(metres) }
    }

    /// Decision 1243 (PR-A2): whether a turnout node lies between `previousMetres` and `currentMetres`.
    public func crossedTurnout(from previousMetres: Double, to currentMetres: Double) -> Bool {
        guard currentMetres > previousMetres else { return false }
        return turnoutMetres.contains { previousMetres < $0 && $0 <= currentMetres }
    }

    /// How far along the track the head is `metres` into the run, in world
    /// units, held on the track.
    public func along(metres: Double) -> Double {
        min(max(origin + metres * Self.units, 0), length)
    }

    /// The last point at or before `distance` along the track, short of
    /// the last one.
    private func segment(at distance: Double) -> Int {
        var low = 0, high = max(distances.count - 2, 0)
        while low < high {
            let middle = (low + high + 1) / 2
            if distances[middle] <= distance { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The track `distance` along it, with its height there.
    public func coordinate(at distance: Double) -> WorldCoordinate {
        guard coordinates.count > 1 else { return coordinates[0] }
        let index = segment(at: distance)
        let a = coordinates[index], b = coordinates[index + 1]
        let span = distances[index + 1] - distances[index]
        let share = span > 0 ? min(max((distance - distances[index]) / span, 0), 1) : 0
        func between(_ a: Int64, _ b: Int64) -> Int64 { a + Int64((Double(b - a) * share).rounded()) }
        return WorldCoordinate(x: between(a.x, b.x), y: between(a.y, b.y), z: between(a.z, b.z))
    }

    /// The track's points, with their heights, from `start` to `end` along
    /// it: those two and `head`, and every point of the track between (a
    /// straight has points only at its ends, so these are worked out).
    /// `start` first, `head` and `end` last.
    public func body(from start: Double, to end: Double, head: Double) -> [WorldCoordinate] {
        var body = [coordinate(at: start)]
        var index = segment(at: start) + 1
        while index < distances.count, distances[index] < end {
            if distances[index] > start { body.append(coordinates[index]) }
            index += 1
        }
        body.append(coordinate(at: head))
        body.append(coordinate(at: end))
        return body
    }
}

// MARK: - Decision 1234: the way's grades, and the signal ahead

extension DrivenRunTrack {
    /// How the way climbs under a train `length` world units long (rise
    /// over run, negative falling), one figure every
    /// ``gradeStepMetres`` of the run from the take-over to
    /// the track's end: from the heights the track was read with, its
    /// head's over its tail's, so a short hump is felt as it is by a
    /// whole train. Empty for a level way.
    public func grades(length: Double) -> [Double] {
        let step = Self.gradeStepMetres * Self.units
        let count = Int(max(0, self.length - origin) / step) + 1
        let body = max(length, Self.units)
        let grades = (0..<count).map { index -> Double in
            let head = min(origin + Double(index) * step, self.length), tail = max(0, head - body)
            guard head > tail else { return 0 }
            return Double(coordinate(at: head).z - coordinate(at: tail).z) / (head - tail)
        }
        return grades.contains { $0 != 0 } ? grades : []
    }

    /// The world's train is taken to be on the run's track within this of
    /// it, in metres.
    public static let onTrackMetres = 20.0
    /// A clear track that ends within this of the stopping point, in
    /// metres, is clear to it: the two are measured apart (the track on
    /// the plan, the reservation along the rails).
    public static let clearToStopMetres = 5.0

    /// How many metres into the run the point of its track nearest
    /// `point` on the plan is; `nil` when that is farther from it than
    /// ``onTrackMetres``.
    public func metres(nearest point: WorldCoordinate) -> Double? {
        var nearest = Double.infinity, along = origin
        for index in coordinates.indices.dropLast() {
            let a = coordinates[index], b = coordinates[index + 1]
            let abx = Double(b.x - a.x), aby = Double(b.y - a.y), apx = Double(point.x - a.x), apy = Double(point.y - a.y)
            let span = abx * abx + aby * aby
            let share = span > 0 ? min(max((apx * abx + apy * aby) / span, 0), 1) : 0
            let dx = apx - abx * share, dy = apy - aby * share
            let distance = dx * dx + dy * dy
            guard distance < nearest else { continue }
            nearest = distance
            along = distances[index] + (distances[index + 1] - distances[index]) * share
        }
        let reach = Self.onTrackMetres * Self.units
        return nearest <= reach * reach ? (along - origin) / Self.units : nil
    }

    /// Decision 1234: how many metres into the run the track the world
    /// keeps clear for its train ends: under traffic control, where what
    /// the train has reserved of its way stops short of its stop (a train
    /// ahead holds the rest: a signal at danger). `nil` when it is clear
    /// to the stopping point, and whenever the world does not say:
    /// traffic control off, or its train no longer on its way to the
    /// stop the run is driven to (it has arrived there, so the way was
    /// clear).
    ///
    /// The world's train goes on by its timetable while the player
    /// drives, so the clear track is counted from where it is now, on
    /// along the way it is to go, as far as its reservation is unbroken.
    public func clearEnd(in world: GameWorld) -> Double? {
        guard world.isTrafficControlEnabled, let leg, let train = world.train(id: train),
              case .travellingToStop(leg.stop, cycle: leg.cycle)? = train.execution,
              let position = train.position, case .onEdge(var traversal, var start) = position,
              let head = world.location(of: position), let headMetres = metres(nearest: head.position) else { return nil }
        var reserved: [TrackEdgeID: [TrackSpan]] = [:]
        for case .span(let span) in world.reservedResources(of: train.id) { reserved[span.edge, default: []].append(span) }
        guard !reserved.isEmpty else { return nil }
        var clear: Int64 = 0
        var path = world.pathAhead(of: train.id).makeIterator()
        // No farther than the track read for the run.
        let most = Int64(max(0, length - origin)) + 1
        while clear < most, let length = world.trackGeometry(of: traversal.edge)?.length {
            // The edge's reserved spans, the way it is travelled.
            let spans = (reserved[traversal.edge] ?? [])
                .map { traversal.direction == .forward ? (from: $0.start, to: $0.end) : (from: length - $0.end, to: length - $0.start) }
                .sorted { $0.from < $1.from }
            var reach = start
            for span in spans where span.to > reach {
                guard span.from <= reach else { break }
                reach = span.to
            }
            clear += max(0, min(reach, length) - start)
            guard reach >= length else { break }
            let ways = world.transitions(after: traversal)
            // The track's end is no signal: the way is clear to it.
            guard let next = path.next().flatMap({ planned in ways.first { $0 == planned } }) ?? ways.first else { return nil }
            traversal = next
            start = 0
        }
        let end = headMetres + Double(clear) / Self.units
        return end < stopMetres - Self.clearToStopMetres ? end : nil
    }
}
