// Decision 1318. Resolve one airfield's taxi paths together, once per set of
// plans. Only the time used to draw ground movement can change.
// Decision 1399: a taxi hold stops with its nose outside the wingtip of
// the aircraft it waits for; when it moves again is unchanged.
public enum AirportTaxiConflictResolver {
    public typealias FlightID = Map3DAircraft.FlightID

    public struct Flight: Equatable, Sendable {
        public let id: FlightID
        public let kind: Map3DAircraft.Kind
        /// Runway time for priority, in absolute game seconds.
        public let scheduledSecond: Double
        /// The centre line after pushback, in scene metres.
        public let path: [Map3DPoint]
        public let startSecond: Double
        /// Spare seconds after accounting for all movement and the turn.
        public let slack: Double
        public let pushbackFrom: Map3DPoint?
        fileprivate let push: Double
        fileprivate let taxiStart: Double
        fileprivate let finish: Double

        public init(id: FlightID, kind: Map3DAircraft.Kind, scheduledSecond: Double, path: [Map3DPoint],
                    startSecond: Double, slack: Double, pushbackFrom: Map3DPoint? = nil) {
            self.id = id
            self.kind = kind
            self.scheduledSecond = scheduledSecond
            self.path = path
            self.startSecond = startSecond
            self.slack = slack.isFinite ? max(0, slack) : 0
            self.pushbackFrom = pushbackFrom
            if let pushbackFrom, let node = path.first {
                push = Map3DAircraft.Laid.length(of: [pushbackFrom, node])
                taxiStart = startSecond + push / Map3DAircraft.pushSpeed + Map3DAircraft.pushPause
            } else {
                push = 0
                taxiStart = startSecond
            }
            finish = taxiStart + Map3DAircraft.Laid.length(of: path) / Map3DAircraft.taxiSpeed
        }

        /// Preserve Laid.pose's start even on fallback. A departure can
        /// shorten its 25 s line-up, never push its roll into the future.
        init?(_ plan: Map3DAircraft.Laid.Planned) {
            guard let rolled = plan.rolled, plan.path.count > 1 else { return nil }
            let flight = plan.flight
            let budget = Double(Map3DAircraft.taxiMinutes * 60)
            if flight.landing {
                let roll = plan.stop + rolled
                self.init(id: flight.id, kind: flight.kind, scheduledSecond: flight.time, path: plan.path,
                          startSecond: flight.time + roll, slack: budget - roll - plan.total / Map3DAircraft.taxiSpeed)
            } else {
                let travel = plan.push + Map3DAircraft.pushPause + plan.taxi
                self.init(id: flight.id, kind: flight.kind, scheduledSecond: flight.time, path: plan.path,
                          startSecond: flight.time - 25 - travel, slack: min(25, budget - travel), pushbackFrom: plan.parked)
            }
        }

        fileprivate func ground(at second: Double) -> Map3DPoint? {
            guard let node = path.first, second >= startSecond, second < finish else { return nil }
            if let stand = pushbackFrom, second < taxiStart {
                let pushed = (second - startSecond) * Map3DAircraft.pushSpeed
                return pushed < push ? stand + (node - stand) * Float(pushed / push) : node
            }
            return Map3DAircraft.Laid.point(on: path, at: (second - taxiStart) * Map3DAircraft.taxiSpeed).point
        }

        /// Measure from path[0], with pushback at negative distances.
        /// Include the whole turn if either margin reaches across the
        /// pushback node. Extend beyond the last vertex for tail clearance.
        fileprivate func occupancy(_ metres: ClosedRange<Double>) -> Range<Double> {
            let length = Double(Map3DAircraftStudies.dimensions(kind).length)
            func time(_ distance: Double, entering: Bool) -> Double {
                if pushbackFrom != nil, distance < 0 || (distance == 0 && entering) {
                    return startSecond + (push + distance) / Map3DAircraft.pushSpeed
                }
                return taxiStart + distance / Map3DAircraft.taxiSpeed
            }
            let entry = time(metres.lowerBound - (length / 2 + 1.3), entering: true)
            let exit = time(metres.upperBound + 0.7 * length, entering: false)
            return entry..<exit
        }
    }

    public struct Hold: Equatable, Sendable {
        public let point: Map3DPoint
        public let interval: Range<Double>
        /// The second to sample in the original plan while stopped.
        public let pathSecond: Double
        fileprivate let cumulativeDelay: Double
    }

    public struct Movement: Equatable, Sendable {
        public let flight: Flight
        public let holds: [Hold]

        /// Pure time mapping for Laid.pose. Once taxiing ends the remaining
        /// slack is spent parked or lined up, back on the original clock.
        public func visualSecond(at second: Double) -> Double {
            guard let hold = holds.last(where: { $0.interval.lowerBound <= second }) else { return second }
            if hold.interval.contains(second) { return hold.pathSecond }
            return second < flight.finish + hold.cumulativeDelay ? second - hold.cumulativeDelay : second
        }

        /// Nil outside the pushback/taxi window. Other phases keep their
        /// existing pose, including a flight without a usable taxi path.
        public func ground(at second: Double) -> Map3DPoint? {
            flight.ground(at: visualSecond(at: second))
        }

        fileprivate func occupied(_ nominal: Range<Double>) -> Range<Double> {
            let before = holds.last { $0.pathSecond < nominal.lowerBound }?.cumulativeDelay ?? 0
            let through = holds.last { $0.pathSecond < nominal.upperBound }?.cumulativeDelay ?? 0
            return (nominal.lowerBound + before)..<(nominal.upperBound + through)
        }
    }

    public struct Conflict: Hashable, Sendable {
        public enum Kind: Sendable { case crossing, sharedEdge, headOn, pushback }
        public let kind: Kind
        public let priority: FlightID
        public let yielding: FlightID
        /// Coincident endpoints denote a junction. Otherwise the shared
        /// edge runs from here to there in the yielding aircraft's direction.
        public let from: Map3DPoint
        public let to: Map3DPoint
        public let reserved: Range<Double>
        public let requested: Range<Double>
        public fileprivate(set) var resolved: Range<Double>
        /// Decision 1399: how far from here the yielding aircraft's nose
        /// waits: the priority aircraft's half wingspan and
        /// ``Map3DAircraft/wingtipClearance``.
        fileprivate let clearing: Double

        fileprivate var releaseDelay: Double {
            let delay = reserved.upperBound - requested.lowerBound
            // At large game times subtraction followed by addition can
            // round down. Never enter one representable instant too early.
            return requested.lowerBound + delay < reserved.upperBound ? delay.nextUp : delay
        }
    }

    public struct Diagnostic: Equatable, Sendable {
        public enum Reason: Sendable { case insufficientSlack, noHoldPoint }
        public let flight: FlightID
        public let reason: Reason
        public let requiredDelay: Double
        public let availableSlack: Double
    }

    public struct Schedule: Equatable, Sendable {
        public let movements: [Movement]
        public let conflicts: [Conflict]
        public let diagnostics: [Diagnostic]
    }

    /// Give each flight once, including competitors across an hour/day
    /// boundary. No frame clock, allocation order or hash value breaks ties.
    public static func resolve(_ flights: [Flight]) -> Schedule {
        var movements: [Movement] = [], conflicts: [Conflict] = [], diagnostics: [Diagnostic] = []
        var paths: [(segments: [Segment], occupied: Range<Double>)] = []
        for flight in flights.sorted(by: precedes) {
            let path = segments(of: flight)
            let span = flight.occupancy(-flight.push...(path.last?.distance(1) ?? 0))
            let window = span.lowerBound..<(span.upperBound + flight.slack)
            var checks: [Conflict] = []
            for (prior, other) in zip(movements, paths) where other.occupied.overlaps(window) {
                checks += encounters(flight, path, prior, other.segments)
            }
            var found: [Conflict] = []
            let movement = schedule(flight, checks, conflicts: &found, diagnostics: &diagnostics)
            for var check in found {
                check.resolved = movement.occupied(check.requested)
                conflicts.append(check)
            }
            movements.append(movement)
            paths.append((path, movement.occupied(span)))
        }
        return Schedule(movements: movements, conflicts: conflicts, diagnostics: diagnostics)
    }

    private static func precedes(_ a: Flight, _ b: Flight) -> Bool {
        if a.scheduledSecond != b.scheduledSecond { return a.scheduledSecond < b.scheduledSecond }
        let x = a.id, y = b.id
        switch (x.leg, y.leg) {
        case let (l?, r?):
            return (l.route, l.departure, l.outbound ? 1 : 0, l.airport, x.landing ? 1 : 0)
                 < (r.route, r.departure, r.outbound ? 1 : 0, r.airport, y.landing ? 1 : 0)
        case (nil, nil):
            return (x.field, x.hours, x.landing ? 1 : 0, x.index, x.santa ?? -1)
                 < (y.field, y.hours, y.landing ? 1 : 0, y.index, y.santa ?? -1)
        case (nil, _): return true
        case (_, nil): return false
        }
    }

    /// Group overlapping footprints on this path. Do not enter the first
    /// junction until there is space to clear the last one in the group.
    private static func schedule(_ flight: Flight, _ checks: [Conflict], conflicts: inout [Conflict],
                                 diagnostics: inout [Diagnostic]) -> Movement {
        let ordered = checks.sorted { $0.requested.lowerBound < $1.requested.lowerBound }
        var remaining = ordered[...]
        var delay = 0.0, clear = flight.startSecond
        var holds: [Hold] = []
        while let first = remaining.first {
            let entry = first.requested.lowerBound
            // All of pushback must be released together at the stand.
            var exit = max(first.requested.upperBound, flight.taxiStart)
            let start = remaining.startIndex
            while let next = remaining.first, next.requested.lowerBound <= exit {
                exit = max(exit, remaining.removeFirst().requested.upperBound)
            }

            // Each reservation forbids an open interval of delays. Sweep
            // its right endpoints once. A later release can never invalidate
            // an earlier one, including a boundary touched exactly.
            let previous = delay
            var reach = 0.0
            for check in ordered[start..<remaining.startIndex].sorted(by: { $0.releaseDelay < $1.releaseDelay }) {
                let candidate = (check.requested.lowerBound + delay)..<(check.requested.upperBound + delay)
                if candidate.overlaps(check.reserved) {
                    conflicts.append(check)
                    delay = check.releaseDelay
                    reach = max(reach, check.clearing)
                } else if check.requested.overlaps(check.reserved) {
                    conflicts.append(check)
                }
            }
            if delay > previous {
                // Hold upstream, never in the preceding junction or
                // halfway through a pushback. A push waits at its stand.
                // Decision 1399: the entry puts the nose 1.3 m short of
                // the first junction; stop at least 1 m before that, and
                // far enough back that the nose stays out of the wingtip
                // of each aircraft it waits for. Release is unchanged:
                // the hold ends `delay` after the stop, so it reaches the
                // entry `delay` late as before.
                let lead = max(1, reach - 1.3)
                let stop = entry <= flight.taxiStart ? flight.startSecond : max(clear, flight.taxiStart, entry - lead / Map3DAircraft.taxiSpeed)
                guard delay < flight.slack, stop >= clear, stop < entry, let point = flight.ground(at: stop) else {
                    diagnostics.append(Diagnostic(flight: flight.id, reason: delay < flight.slack ? .noHoldPoint : .insufficientSlack,
                                                  requiredDelay: delay, availableSlack: flight.slack))
                    // All or nothing: later flights must see the original
                    // path and time, not reservations from a partial fix.
                    conflicts = checks.filter { $0.requested.overlaps($0.reserved) }
                    return Movement(flight: flight, holds: [])
                }
                holds.append(Hold(point: point, interval: (stop + previous)..<(stop + delay),
                                  pathSecond: stop, cumulativeDelay: delay))
            }
            clear = max(clear, exit)
        }
        return Movement(flight: flight, holds: holds)
    }

    // MARK: - Level path geometry

    private struct Segment {
        let a: Map3DPoint
        let b: Map3DPoint
        let offset: Double
        let length: Double

        func distance(_ t: Double) -> Double { offset + length * t }

        /// Parameter intervals along both lines. A single point covers
        /// interior crossings, T-junctions and shared vertices. Project
        /// collinear segments too, even if only part of an edge is shared.
        func intersection(_ other: Segment) -> (ClosedRange<Double>, ClosedRange<Double>)? {
            let x = Double(b.x) - Double(a.x), z = Double(b.z) - Double(a.z)
            let u = Double(other.b.x) - Double(other.a.x), v = Double(other.b.z) - Double(other.a.z)
            let dx = Double(other.a.x) - Double(a.x), dz = Double(other.a.z) - Double(a.z)
            let cross = x * v - z * u
            // Field.onGround samples the same line in opposite orders.
            // Allow a centimetre of Float rounding at both endpoints.
            let offset = dx * z - dz * x
            let aligned = abs(cross) <= 0.001 * length * other.length
                && abs(offset) <= 0.01 * length && abs(offset - cross) <= 0.01 * length
            if !aligned {
                guard cross != 0 else { return nil }
                let t = (dx * v - dz * u) / cross, s = (dx * z - dz * x) / cross
                guard t >= 0, t <= 1, s >= 0, s <= 1 else { return nil }
                return (t...t, s...s)
            }
            let (axis, step, delta) = abs(x) >= abs(z) ? (x, u, dx) : (z, v, dz)
            let p = delta / axis, q = (delta + step) / axis
            let lo = max(0, min(p, q)), hi = min(1, max(p, q))
            guard lo <= hi else { return nil }
            let r = -delta / step, s = (axis - delta) / step
            let start = max(0, min(r, s)), end = min(1, max(r, s))
            guard start <= end else { return nil }
            return (lo...hi, start...end)
        }
    }

    private static func segments(of flight: Flight) -> [Segment] {
        var result: [Segment] = []
        let points = flight.pushbackFrom.map { [$0] + flight.path } ?? flight.path
        var offset = -flight.push
        for (a, b) in zip(points, points.dropFirst()) {
            let length = Double(Map3DPoint(b.x - a.x, 0, b.z - a.z).length)
            guard length > 0 else { continue }
            result.append(Segment(a: a, b: b, offset: offset, length: length))
            offset += length
        }
        return result
    }

    private static func encounters(_ flight: Flight, _ path: [Segment], _ prior: Movement, _ other: [Segment]) -> [Conflict] {
        var seen: Set<Conflict> = [], checks: [Conflict] = []
        let clearing = Double(Map3DAircraftStudies.dimensions(prior.flight.kind).wingspan) / 2 + Map3DAircraft.wingtipClearance
        for a in path {
            for b in other {
                guard let (t, s) = a.intersection(b) else { continue }
                let here = a.distance(t.lowerBound)...a.distance(t.upperBound)
                let there = b.distance(s.lowerBound)...b.distance(s.upperBound)
                let requested = flight.occupancy(here)
                let reserved = prior.occupied(prior.flight.occupancy(there))
                // An already clear edge must not force a hold farther
                // upstream. Keep later encounters reachable after waiting.
                guard reserved.upperBound > requested.lowerBound,
                      reserved.lowerBound < requested.upperBound + flight.slack else { continue }
                let kind: Conflict.Kind
                if t.lowerBound < t.upperBound {
                    let opposed = (a.b.x - a.a.x) * (b.b.x - b.a.x) + (a.b.z - a.a.z) * (b.b.z - b.a.z) < 0
                    kind = opposed ? .headOn : .sharedEdge
                } else if (flight.pushbackFrom != nil && here.lowerBound <= 0)
                            || (prior.flight.pushbackFrom != nil && there.lowerBound <= 0) {
                    kind = .pushback
                } else {
                    kind = .crossing
                }
                let check = Conflict(kind: kind, priority: prior.flight.id, yielding: flight.id,
                                     from: a.a + (a.b - a.a) * Float(t.lowerBound), to: a.a + (a.b - a.a) * Float(t.upperBound),
                                     reserved: reserved, requested: requested, resolved: requested, clearing: clearing)
                // Consecutive segments can report the same vertex. Keep
                // path order, independent of the set's hash seed.
                if seen.insert(check).inserted { checks.append(check) }
            }
        }
        return checks
    }
}
