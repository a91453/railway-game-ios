// What a driver is told of a train: the stop it runs to and how far it is,
// its speed, the curve limits and how late it runs. Decision 2451: moved
// here from GamePresentation's `Map3DDriverHUD` (decision 403),
// `CurveSpeedText` (decision 217) and `PerformanceText`, words apart, so
// that the C interface reads the same. Read from the world each time it is
// shown; never stored, and no rule of the world reads it.

/// The figures of the 3D map's driving display, with no words.
public struct DriverReadout: Hashable, Sendable {
    /// The stop named, with the station's name.
    public enum Place: Hashable, Sendable {
        /// The stop it runs to.
        case next(StationID, name: String)
        /// The stop it stands at.
        case at(StationID, name: String)
    }

    /// A curve limit ahead of the train, and how far ahead it starts.
    public struct LimitAhead: Hashable, Sendable {
        /// km/h.
        public let speed: Int64
        public let metres: Int64

        public init(speed: Int64, metres: Int64) {
            self.speed = speed
            self.metres = metres
        }
    }

    /// A short prompt near a stop.
    public enum Prompt: Hashable, Sendable {
        /// Within ``approachMetres`` of the stop it runs to.
        case approaching(metres: Int64)
        /// Just stood at a stop, with how late it arrived in seconds
        /// (negative when early).
        case arrived(lateness: Int64)
    }

    /// How near the stop the approach prompt shows: 1 km.
    public static let approachMetres: Int64 = 1_000
    /// How long after arriving the arrival prompt shows, in the game's
    /// seconds.
    public static let arrivedSeconds: Int64 = 30
    /// How far ahead a limit is named: 3 km, about the braking distance of
    /// a 300 km/h train.
    public static let limitLookaheadMetres: Int64 = 3_000

    /// The line it runs for; `nil` for none.
    public let line: LineID?
    public let lineName: String?
    public let place: Place?
    /// Metres to the stop it runs to; `nil` while it stands.
    public let metresToNext: Int64?
    /// Seconds behind its timetable (negative when early); `nil` for a
    /// train without a service.
    public let lateness: Int64?
    /// Whole km/h.
    public let speed: Int64
    /// The curve limit it keeps to now, km/h; `nil` where none holds or
    /// with the curve limits off.
    public let limitHere: Int64?
    public let limitAhead: LimitAhead?
    public let prompt: Prompt?

    public var stationName: String? {
        switch place {
        case .next(_, let name)?, .at(_, let name)?: name
        case nil: nil
        }
    }
}

/// A train held to a curve's limit, or braking for one ahead.
public struct CurveLimitReading: Hashable, Sendable {
    /// km/h.
    public let speed: Int64
    /// Whether the curve is still ahead of the train's head.
    public let ahead: Bool

    public init(speed: Int64, ahead: Bool) {
        self.speed = speed
        self.ahead = ahead
    }
}

extension GameWorld {
    /// The name of station `id`, or "#id" if there is none.
    public func stationName(_ id: StationID) -> String {
        station(id: id)?.name ?? "#\(id.rawValue)"
    }

    /// Speed derived from the authoritative running curve, sampled over
    /// the surrounding second. A waiting, held or unplaced train is at rest.
    /// Manual movements convert the kernel's integer distance rate to km/h.
    public func trainSpeedKMH(of id: TrainID) -> Double {
        guard let train = train(id: id), train.movement.rate > 0,
              case .onEdge(let traversal, let offset)? = train.position,
              let edge = network.edge(traversal.edge) else { return 0 }
        if train.movement.remainingEdges.isEmpty, offset >= (train.movement.end ?? edge.length) { return 0 }
        if let execution = train.execution {
            guard case .travellingToStop = execution,
                  let run = train.times?.run, clock.now > run.start, clock.now < run.end,
                  let curve = runCurve(of: run, for: train.performance) else { return 0 }
            let elapsed = (clock.now.seconds - run.start.seconds) * 1000
            let first = max(0, elapsed - 500), last = min(curve.duration, elapsed + 500)
            guard last > first else { return 0 }
            return Double(curve.distance(at: last) - curve.distance(at: first)) * 3600
                / Double(WorldCoordinate.unitsPerMetre * (last - first))
        }
        return Double(train.movement.rate) * 60 / Double(WorldCoordinate.unitsPerMetre * 1000)
    }

    /// How far ahead a curve is named: 1 km, about the braking distance of
    /// a 130 km/h express.
    public static let curveLimitLookahead: Int64 = 1_000 * WorldCoordinate.unitsPerMetre

    /// The curve limit train `id` keeps to now, where its head is, or else
    /// the first its run brakes for within ``curveLimitLookahead``; `nil`
    /// with the curve limits off, for a train not running a service, and
    /// where no limit below its top speed holds.
    public func curveLimit(of id: TrainID) -> CurveLimitReading? {
        guard curveSpeedLimits, let train = train(id: id), train.execution != nil, case .onEdge(let traversal, let offset)? = train.position,
              let edge = network.edge(traversal.edge) else { return nil }
        let along = traversal.direction == .forward ? offset : edge.length - offset
        if let here = edge.speedLimits.first(where: { $0.start <= along && along < $0.end }), here.speed < train.performance.topSpeed {
            return CurveLimitReading(speed: here.speed, ahead: false)
        }
        guard case .travellingToStop? = train.execution, let run = train.times?.run, clock.now >= run.start, clock.now < run.end,
              let curve = runCurve(of: run, for: train.performance) else { return nil }
        let covered = curve.distance(at: (clock.now.seconds - run.start.seconds) * 1000)
        if let current = run.limits.first(where: { $0.start <= covered && covered < $0.end }) {
            // Its tail is still in the curve behind it.
            return CurveLimitReading(speed: current.speed, ahead: false)
        }
        guard let next = run.limits.first(where: { $0.start > covered }), next.start - covered <= Self.curveLimitLookahead else { return nil }
        return CurveLimitReading(speed: next.speed, ahead: true)
    }

    /// What a driver of train `id` is told now, or `nil` for an unknown
    /// train.
    public func driverReadout(of id: TrainID) -> DriverReadout? {
        guard let train = train(id: id) else { return nil }
        let now = clock.now
        let metre = WorldCoordinate.unitsPerMetre
        var place: DriverReadout.Place?
        var metresToNext: Int64?
        var covered: Int64?
        var prompt: DriverReadout.Prompt?
        switch train.execution {
        case .travellingToStop(let stop, _)?:
            let station = train.timetable[stop].station
            place = .next(station, name: stationName(station))
            if let run = train.times?.run, let curve = runCurve(of: run, for: train.performance) {
                let elapsed = max(0, now.seconds - run.start.seconds)
                let done = elapsed >= run.seconds ? run.length : curve.distance(at: elapsed * 1000)
                covered = done
                let left = max(0, run.length - done) / metre
                metresToNext = left
                if left <= DriverReadout.approachMetres { prompt = .approaching(metres: left) }
            }
        case .waitingAtStop(let stop, let cycle)?:
            let station = train.timetable[stop].station
            place = .at(station, name: stationName(station))
            // Arrived here, not set off from its first stop.
            if stop > 0 || cycle > 0, let arrived = train.times?.arrival, now >= arrived,
               now.seconds - arrived.seconds <= DriverReadout.arrivedSeconds {
                let scheduled = train.timetable[stop].arrival.seconds &+ (train.timetablePeriod ?? 0) &* cycle
                prompt = .arrived(lateness: arrived.seconds - scheduled)
            }
        case nil:
            break
        }
        let here = curveLimit(of: id).flatMap { $0.ahead ? nil : $0.speed }
        var ahead: DriverReadout.LimitAhead?
        if curveSpeedLimits, let covered, let run = train.times?.run {
            // The stretch it is in, and any of the same limit straight
            // after it, are the limit here; the first lower than its top
            // speed past them is the one ahead.
            var through = covered
            for limit in run.limits.sorted(by: { $0.start < $1.start }) where limit.end > covered {
                if limit.start <= through, limit.speed == here {
                    through = max(through, limit.end)
                    continue
                }
                guard limit.start > covered, limit.speed < train.performance.topSpeed else { continue }
                let metres = (limit.start - covered) / metre
                if metres <= DriverReadout.limitLookaheadMetres { ahead = .init(speed: limit.speed, metres: metres) }
                break
            }
        }
        let line = assignedLine(of: id)
        return DriverReadout(
            line: line,
            lineName: line.flatMap { self.line(id: $0)?.name },
            place: place,
            metresToNext: metresToNext,
            lateness: lateness(of: id),
            speed: Int64(trainSpeedKMH(of: id).rounded()),
            limitHere: here,
            limitAhead: ahead,
            prompt: prompt
        )
    }
}
