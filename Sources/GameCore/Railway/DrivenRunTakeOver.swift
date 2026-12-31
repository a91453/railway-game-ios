// Taking a run over to drive it by hand (decision 686), as far as the world
// has a say: which trains can be, how far into its run one is, and
// everything the driving is worked out from. Decision 2451: moved here from
// GamePresentation's `ManualDriveSession`, for the C interface to read the
// same. How the train then moves (`ManualDrive`) stays with the screens, and
// what the run comes to is told to ``GameWorld/settleDrivenRun(_:)``.

/// A train's run to its next stop as it is taken over: read from the world
/// once, never written back.
public struct DrivenRunTakeOver: Sendable {
    /// A run is taken over only with this much of it left, in metres: less,
    /// and the next one is waited for.
    public static let shortestMetres: Int64 = 300

    /// The train as the world has it at the take-over.
    public let train: Train
    public let track: DrivenRunTrack
    /// The curve limits still ahead or round the train, in world units from
    /// the take-over (one it is in begins at 0 or before).
    public let limits: [TrackSpeedLimit]
    /// Whole seconds to the timetable's arrival.
    public let scheduled: Int64
    /// How the way climbs under the train, every
    /// ``DrivenRunTrack/gradeStepMetres``; empty for a level way.
    public let grades: [Double]
    public let rail: RailCondition
    /// The speed the timetable's train runs at in each second to its
    /// arrival, m/s.
    public let timetableSpeeds: [Double]
    /// The train's speed now, km/h.
    public let speedKMH: Double
    /// Decision 2511: whether the train's service goes on from the stop
    /// driven to, to another of its timetable.
    public let hasMoreStops: Bool
    /// When the timetable has it leave that stop, on the same clock as
    /// ``GameWorld/clock`` (never a time of day); `nil` where its service
    /// ends. It may leave later, never earlier: held up, or at the last stop
    /// of a repeating timetable that starts again at the same station.
    public let nextDeparture: GameTime?
}

extension GameWorld {
    /// Decision 686: whether train `id` can be driven by hand: it runs to
    /// a timetable (a stop to drive to, and an arrival to keep). The same
    /// trains a run driven by hand is settled for.
    public func canManualDrive(_ id: TrainID) -> Bool { settlesDrivenRuns(of: id) }

    /// Decision 686: how far train `id` is into its run to its next stop:
    /// the run, the world units it has covered and the whole seconds since
    /// it set off; `nil` unless it runs to a stop of its timetable.
    public func manualDriveTakeOver(of id: TrainID) -> (run: ServiceRun, covered: Int64, elapsed: Int64)? {
        guard let train = train(id: id), case .travellingToStop? = train.execution, train.position != nil,
              let run = train.times?.run, let curve = runCurve(of: run, for: train.performance) else { return nil }
        let elapsed = max(0, clock.now.seconds - run.start.seconds)
        guard elapsed < run.seconds else { return nil }
        return (run, min(run.length, curve.distance(at: elapsed * 1000)), elapsed)
    }

    /// Decision 1234: the speed the timetable's train runs `run` at in
    /// each second from `elapsed` seconds into it to its arrival, m/s.
    public func manualDriveTimetableSpeeds(of run: ServiceRun, for performance: TrainPerformance, from elapsed: Int64) -> [Double] {
        guard elapsed >= 0, elapsed < run.seconds, let curve = runCurve(of: run, for: performance) else { return [] }
        var last = curve.distance(at: elapsed * 1_000)
        return ((elapsed + 1)...run.seconds).map { second in
            let now = curve.distance(at: second * 1_000)
            defer { last = now }
            return Double(now - last) / Double(WorldCoordinate.unitsPerMetre)
        }
    }

    /// Everything train `id`'s run to its next stop is driven from, taken
    /// over now, with `behind` world units of track read past its tail;
    /// `nil` while it stands at a stop or is under
    /// ``DrivenRunTakeOver/shortestMetres`` from its next one.
    public func drivenRunTakeOver(of id: TrainID, behind: Int64) -> DrivenRunTakeOver? {
        guard let train = train(id: id), case .travellingToStop(let stop, let cycle)? = train.execution,
              let found = manualDriveTakeOver(of: id) else { return nil }
        let remaining = found.run.length - found.covered
        guard remaining >= DrivenRunTakeOver.shortestMetres * WorldCoordinate.unitsPerMetre,
              let track = DrivenRunTrack(train: train, in: self, remaining: remaining, behind: behind) else { return nil }
        let limits = found.run.limits.compactMap { limit in
            limit.end > found.covered
                ? TrackSpeedLimit(start: limit.start - found.covered, end: limit.end - found.covered, speed: limit.speed) : nil
        }
        let hasMoreStops = train.call(after: stop, cycle: cycle) != nil
        return DrivenRunTakeOver(
            train: train, track: track, limits: limits, scheduled: found.run.seconds - found.elapsed,
            grades: track.grades(length: Double(train.length)), rail: railCondition,
            timetableSpeeds: manualDriveTimetableSpeeds(of: found.run, for: train.performance, from: found.elapsed),
            speedKMH: trainSpeedKMH(of: id),
            hasMoreStops: hasMoreStops, nextDeparture: hasMoreStops ? train.scheduledDeparture(of: stop, cycle: cycle) : nil
        )
    }
}
