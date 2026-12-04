// Decision 1050: what of a line can be driven when its whole round trip
// cannot. A line's journey (LineJourney.swift) is all or nothing: one leg
// with no way on and the line has no journey, so the map drew none of it
// and the line's page said nothing (a player's report of 2026-11-29: a
// line grown to 23 stops vanished from the map). These are the stretches
// between such legs that can be driven, and the legs that cannot. Derived
// from the map on every query and never stored, like the journey.

/// The parts of a line's service that can be driven, and the legs between
/// them that cannot (decision 1050).
public struct LineDrivenParts: Hashable, Sendable {
    /// One leg a train of the service cannot drive, coming from the call
    /// before it: from one of its calls to the next, as indices into the
    /// line's stops, the way the train would drive it (out from the first
    /// call, or back to it).
    public struct Leg: Hashable, Sendable {
        public let from: Int
        public let to: Int

        public init(from: Int, to: Int) {
            self.from = from
            self.to = to
        }
    }

    /// The journeys of the runs of calls between the broken legs, in order
    /// along the line: for a line that is not a ring, each run's round trip
    /// as ``GameWorld/lineJourney(_:pattern:)`` would drive a line calling
    /// only there, or the run driven out only (marked
    /// ``LineJourney/isRing``: it never turns round) when its way back
    /// cannot be driven; on a ring, each run driven the inner way. When the
    /// whole service can be driven, its one journey.
    public let journeys: [LineJourney]
    /// The legs that cannot be driven, in order; empty when the whole
    /// service can.
    public let broken: [Leg]

    public init(journeys: [LineJourney], broken: [Leg]) {
        self.journeys = journeys
        self.broken = broken
    }
}

extension GameWorld {
    /// What of line `id`'s own service, or of its pattern at index
    /// `pattern`, can be driven on this map (decision 1050); `nil` if the
    /// line or pattern does not exist.
    ///
    /// When ``lineJourney(_:pattern:)`` drives the whole service, that one
    /// journey and no broken leg. Otherwise the calls are driven out from
    /// the first, leg by leg, from whichever berth of the run's first call
    /// gets furthest (as ``drive(_:calling:from:routes:)`` drives a leg,
    /// turning round on a platform where traffic control lets it). Where a
    /// leg cannot be driven from where the train came in, that leg is
    /// broken and the run ends; the next starts afresh at the call the run
    /// reached, from each of its berths, or, when none of them drives that
    /// leg either, at the call after it. A run whose round trip cannot be
    /// driven is driven back from where it ended, as far as it can, and
    /// the leg back it stops at is broken too.
    ///
    /// Pure. Costs, beyond one ``lineJourney(_:pattern:)``, one route
    /// search a leg and berth, and a round trip of each run.
    public func lineDrivenParts(_ id: LineID, pattern: Int? = nil) -> LineDrivenParts? {
        guard let line = line(id: id), let service = line.service(pattern) else { return nil }
        return drivenParts(of: line, service: service).parts
    }

    /// ``lineDrivenParts(_:pattern:)`` of `line`'s service `service`, and,
    /// for each broken leg a train came to the leg's first call by (decision
    /// 1139), where it stood there: the end of the legs it drove before.
    /// A leg no train came to (none of the call's berths drives it) has
    /// none.
    func drivenParts(of line: ServiceLine, service: Int) -> (parts: LineDrivenParts, arrivals: [LineDrivenParts.Leg: TrainPlacement]) {
        if let whole = journey(of: line, service: service) {
            return (LineDrivenParts(journeys: [whole], broken: []), [:])
        }
        let routes = line.routes(ofService: service)
        let calls = line.isRing ? line.ringCalls(.inner) : line.calls(ofService: service)
        guard calls.count >= 2 else { return (LineDrivenParts(journeys: [], broken: []), [:]) }
        var journeys: [LineJourney] = []
        var broken: [LineDrivenParts.Leg] = []
        var arrivals: [LineDrivenParts.Leg: TrainPlacement] = [:]
        func breaks(_ from: Int, _ to: Int, arriving arrival: TrainPlacement? = nil) {
            let leg = LineDrivenParts.Leg(from: from, to: to)
            if !broken.contains(leg) {
                broken.append(leg)
                if let arrival { arrivals[leg] = arrival }
            }
        }
        var first = 0
        while first < calls.count - 1 {
            let run = Array(calls[first...])
            var best: DrivenOut?
            for berth in berths(of: line.stops[run[0]], length: 0) {
                let start = TrainPlacement(position: .onEdge(berth.traversal, offset: berth.offset), trailEdges: [], length: 0)
                let out = driveOut(line, calling: run, from: start, routes: routes)
                if out.legs.count > (best?.legs.count ?? 0) { best = out }
            }
            guard let out = best else {
                breaks(run[0], run[1])
                first += 1
                continue
            }
            let reached = first + out.legs.count
            if reached < calls.count - 1 { breaks(calls[reached], calls[reached + 1], arriving: out.end) }
            if !line.isRing, let roundTrip = roundTrip(of: line, calling: Array(calls[first...reached]), routes: routes) {
                journeys.append(roundTrip)
            } else {
                journeys.append(oneWay(out, of: line))
                if !line.isRing {
                    let back = driveOut(line, calling: Array(calls[first...reached].reversed()), from: turnedRound(out.end), routes: routes)
                    if !back.legs.isEmpty { journeys.append(oneWay(back, of: line)) }
                    if first + back.legs.count < reached {
                        breaks(calls[reached - back.legs.count], calls[reached - back.legs.count - 1], arriving: back.end)
                    }
                }
            }
            first = reached
        }
        return (LineDrivenParts(journeys: journeys, broken: broken), arrivals)
    }

    /// Legs a train drives one after another from `start` (see
    /// ``driveOut(_:calling:from:routes:)``).
    private struct DrivenOut {
        let start: TrainPlacement
        var legs: [LineLeg] = []
        var turnbacks: [Int] = []
        var end: TrainPlacement
    }

    /// `out` as a journey that never turns round (``LineJourney/isRing``),
    /// for the map.
    private func oneWay(_ out: DrivenOut, of line: ServiceLine) -> LineJourney {
        let seconds = out.legs.reduce(Int64(0)) { $0.addingReportingOverflow($1.seconds).overflow ? $0 : $0 + $1.seconds }
        return LineJourney(
            start: out.start.position, legs: out.legs, roundTripSeconds: seconds, isRing: true, intermediateTurnbacks: out.turnbacks,
            dwellSeconds: dwellSeconds(of: line)
        )
    }

    /// The legs of `line` calling at `calls` (indices into its stops) that
    /// a train at `start` drives out, one after another, as far as it can:
    /// each as ``drive(_:calling:from:routes:)`` drives it, up to the first
    /// it cannot, and where it then stands.
    private func driveOut(_ line: ServiceLine, calling calls: [Int], from start: TrainPlacement, routes: [LineRoutePreference]) -> DrivenOut {
        var out = DrivenOut(start: start, end: start)
        for (from, to) in zip(calls, calls.dropFirst()) {
            var placement = out.end
            var chosen = linePath(line, from: from, to: to, start: placement.position, length: placement.length, routes: routes)
            var turns = false
            if chosen == nil, isTrafficControlEnabled, !out.legs.isEmpty {
                let reverse = turnedRound(placement)
                if let path = linePath(line, from: from, to: to, start: reverse.position, length: reverse.length, routes: routes) {
                    placement = reverse
                    chosen = path
                    turns = true
                }
            }
            guard let path = chosen else { break }
            var seconds: Int64 = 0
            if path.distance > 0 {
                guard let least = plannedSeconds(length: path.distance, line: line, limits: speedLimits(from: placement, along: path, below: line.performance.topSpeed)) else { break }
                seconds = least
            }
            if turns { out.turnbacks.append(out.legs.count) }
            out.legs.append(LineLeg(from: from, to: to, path: path, seconds: seconds))
            out.end = self.placement(placement, after: path)
        }
        return out
    }
}
