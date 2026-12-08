import GameCore

/// Decision 686: the track a hand-driven run (``ManualDrive``) goes along,
/// read from the world once when the run is taken over: from behind the
/// train's tail, under its body, and on the way it is to go to its next
/// stop and a little past it. The 3D map lays the followed train on it
/// where the player has driven it; the world's train is not touched.
public struct ManualDriveTrack: Sendable {
    /// How much track past the stopping point is read, in metres: more
    /// than a run may overrun (``ManualDrive/overrunMetres``) and the track
    /// the first car's front half is laid on.
    static let pastStopMetres: Int64 = 120

    public let train: TrainID
    /// The track's points with their heights, tail end first.
    let coordinates: [WorldCoordinate]
    /// How far along the track each point is, in world units, on the
    /// plan (as ``TrainMotion/Trail`` measures).
    let distances: [Double]
    let trail: TrainMotion.Trail
    /// How far along the track the head was at the take-over, in world
    /// units.
    let origin: Double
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
    let leg: (stop: Int, cycle: Int64)?

    private static let units = Double(WorldCoordinate.unitsPerMetre)

    /// The track of `train` in `world`, which has `remaining` world units
    /// of its run left to its stopping point; `nil` for a train not on the
    /// track.
    public init?(train: Train, in world: GameWorld, remaining: Int64) {
        let back = TrainTrackReach.back(of: train, in: world)
        let toStop = TrainTrackReach.front(of: train, in: world, ahead: max(remaining, 1))
        let past = TrainTrackReach.front(of: train, in: world, ahead: max(remaining, 1) + Self.pastStopMetres * WorldCoordinate.unitsPerMetre)
        guard past.count > 1 else { return nil }
        var coordinates: [WorldCoordinate] = []
        var distances: [Double] = []
        for point in back.reversed() + past.dropFirst() {
            if let last = coordinates.last {
                let dx = Double(point.x - last.x), dy = Double(point.y - last.y)
                let step = (dx * dx + dy * dy).squareRoot()
                guard step > 0 else { continue }
                distances.append(distances[distances.count - 1] + step)
            } else {
                distances.append(0)
            }
            coordinates.append(point)
        }
        self.train = train.id
        if case .travellingToStop(let stop, let cycle)? = train.execution { leg = (stop, cycle) } else { leg = nil }
        self.coordinates = coordinates
        self.distances = distances
        trail = TrainMotion.Trail(coordinates.map(TrainMotion.Point.init))
        origin = TrainMotion.Trail(back.map(TrainMotion.Point.init)).length
        stopMetres = TrainMotion.Trail(toStop.map(TrainMotion.Point.init)).length / Self.units
        let totalAhead = max(remaining, 1) + Self.pastStopMetres * WorldCoordinate.unitsPerMetre
        bridgeSpans = TrainTrackReach.bridgeRanges(of: train, in: world, ahead: totalAhead)
        tunnelSpans = TrainTrackReach.tunnelRanges(of: train, in: world, ahead: totalAhead)
        surfaceSpans = TrainTrackReach.surfaceRanges(of: train, in: world, ahead: totalAhead)
        turnoutMetres = TrainTrackReach.turnoutDistances(of: train, in: world, ahead: totalAhead)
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
    func along(metres: Double) -> Double {
        min(max(origin + metres * Self.units, 0), trail.length)
    }

    /// `run` (the world's train as it glides) laid `metres` into the hand
    /// driven run instead: standing there, its body back along the track.
    func run(replacing run: TrainMotion.Run, metres: Double) -> TrainMotion.Run {
        let head = along(metres: metres)
        let tail = max(0, head - run.length - Double(TrainTrackReach.behind))
        let behind = TrainMotion.Trail(trail.points(from: tail, to: head).reversed())
        var heading = run.heading
        if let direction = trail.direction(at: head) { heading = direction }
        return TrainMotion.Run(
            train: run.train, look: run.look, isHighSpeed: run.isHighSpeed, livery: run.livery, trail: behind, lag: 0,
            length: run.length, carPitch: run.carPitch, heading: heading,
            aheadTrail: TrainMotion.Trail(trail.points(from: head, to: head + Double(TrainTrackReach.ahead))),
            bodyEnd: behind.length, freightLoad: run.freightLoad
        )
    }

    /// The track's points, with their heights, under and round a train
    /// `length` world units long whose head is `metres` into the run: its
    /// two ends and its head, and every point of the track between (a
    /// straight has points only at its ends, so these are worked out).
    func body(metres: Double, length: Double) -> [WorldCoordinate] {
        let head = along(metres: metres)
        let from = max(0, head - length - Double(TrainTrackReach.behind)), to = min(trail.length, head + Double(TrainTrackReach.ahead))
        var body = [coordinate(at: from)]
        var index = segment(at: from) + 1
        while index < distances.count, distances[index] < to {
            if distances[index] > from { body.append(coordinates[index]) }
            index += 1
        }
        body.append(coordinate(at: head))
        body.append(coordinate(at: to))
        return body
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
    func coordinate(at distance: Double) -> WorldCoordinate {
        guard coordinates.count > 1 else { return coordinates[0] }
        let index = segment(at: distance)
        let a = coordinates[index], b = coordinates[index + 1]
        let span = distances[index + 1] - distances[index]
        let share = span > 0 ? min(max((distance - distances[index]) / span, 0), 1) : 0
        func between(_ a: Int64, _ b: Int64) -> Int64 { a + Int64((Double(b - a) * share).rounded()) }
        return WorldCoordinate(x: between(a.x, b.x), y: between(a.y, b.y), z: between(a.z, b.z))
    }
}

// MARK: - Decision 1234: the way's grades, and the signal ahead

extension ManualDriveTrack {
    /// How the way climbs under a train `length` world units long (rise
    /// over run, negative falling), one figure every
    /// ``ManualDrive/gradeStepMetres`` of the run from the take-over to
    /// the track's end: from the heights the track was read with, its
    /// head's over its tail's, so a short hump is felt as it is by a
    /// whole train. Empty for a level way.
    func grades(length: Double) -> [Double] {
        let step = ManualDrive.gradeStepMetres * Self.units
        let count = Int(max(0, trail.length - origin) / step) + 1
        let body = max(length, Self.units)
        let grades = (0..<count).map { index -> Double in
            let head = min(origin + Double(index) * step, trail.length), tail = max(0, head - body)
            guard head > tail else { return 0 }
            return Double(coordinate(at: head).z - coordinate(at: tail).z) / (head - tail)
        }
        return grades.contains { $0 != 0 } ? grades : []
    }

    /// The world's train is taken to be on the run's track within this of
    /// it, in metres.
    static let onTrackMetres = 20.0
    /// A clear track that ends within this of the stopping point, in
    /// metres, is clear to it: the two are measured apart (the track on
    /// the plan, the reservation along the rails).
    static let clearToStopMetres = 5.0

    /// How many metres into the run the point of its track nearest
    /// `point` on the plan is; `nil` when that is farther from it than
    /// ``onTrackMetres``.
    func metres(nearest point: WorldCoordinate) -> Double? {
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
    func clearEnd(in world: GameWorld) -> Double? {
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
        let most = Int64(max(0, trail.length - origin)) + 1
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

extension TrainMotion {
    /// Decision 686: these trains with `track`'s train drawn `metres` into
    /// its hand-driven run; the same when it is not among them.
    public func driving(on track: ManualDriveTrack, metres: Double) -> TrainMotion {
        guard let index = runs.firstIndex(where: { $0.train == track.train }) else { return self }
        var runs = runs
        runs[index] = track.run(replacing: runs[index], metres: metres)
        return replacing(runs: runs)
    }
}

extension Map3DTrains.Heights {
    /// Decision 686: these heights with `track`'s train's taken from the
    /// track where it is drawn, `metres` into its hand-driven run.
    public func driving(on track: ManualDriveTrack, metres: Double, length: Double) -> Map3DTrains.Heights {
        replacing(body: track.body(metres: metres, length: length), of: track.train)
    }
}
