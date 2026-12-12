import GameCore

/// Decision 1315. An even-interval plan for a line's own service after
/// rescheduling. Rates are whole departures per hour **in each direction**.
public struct LineCapacityAdvisor: Hashable, Sendable {
    public struct Frequency: Hashable, Sendable {
        /// No headway until at least one train (one pair on a ring) can run.
        public let headwayMinutes: Int64?

        public var tph: Int64 {
            guard let headwayMinutes else { return 0 }
            return GameTime.secondsPerHour / GameTime.secondsPerMinute / headwayMinutes
        }
    }

    public enum Bottleneck: Hashable, Sendable {
        case minimumHeadway
        /// Inclusive stop indices. Occupancy covers both ways through the
        /// whole block between opportunities to meet, once per round trip.
        case sharedSingleTrack(stops: ClosedRange<Int>, occupancySeconds: Int64)
        /// The paired limit binds. Only the inner lap is public, so the
        /// exact extent of the overlap with the outer lap is unknown.
        case sharedRing
    }

    /// Round trip on an ordinary line, one lap on a ring.
    public let cycleSeconds: Int64
    public let isRing: Bool
    /// Both counts include both directions on a ring.
    public let assignedTrainsets: Int
    public let maximumTrainsets: Int
    public let bottleneck: Bottleneck
    /// Fastest even service with the maximum fleet. Rounding the cycle
    /// across a whole number of trains can widen the corridor's minimum gap.
    public let lineLimit: Frequency
    /// Fastest even service with the assigned fleet, then one more trainset.
    public let current: Frequency
    public let addingOne: Frequency

    /// Minimum separation imposed by the track, before fitting a fleet.
    /// GameCore exposes only the paired fleet limit for a constrained ring.
    public var corridorLimit: Frequency? {
        switch bottleneck {
        case .minimumHeadway:
            return Frequency(headwayMinutes: ServiceLine.minimumHeadwayMinutes)
        case .sharedSingleTrack(_, let seconds):
            let gap = 1 + (seconds - 1) / GameTime.secondsPerMinute
            return Frequency(headwayMinutes: max(ServiceLine.minimumHeadwayMinutes, gap))
        case .sharedRing:
            return nil
        }
    }

    /// Optional vehicle-class comparison only. A ring's reference is per lap
    /// in one direction. Neither number restricts the line's service.
    public let vehicleReferenceTPH: Int64?
    public var referenceFleetCeiling: Int64? {
        vehicleReferenceTPH.flatMap { Self.fleetCeiling(tph: $0, cycleSeconds: cycleSeconds) }
    }

    public var marginalTPH: Int64 { addingOne.tph - current.tph }
    public var headwayReductionMinutes: Int64? {
        guard let before = current.headwayMinutes, let after = addingOne.headwayMinutes else { return nil }
        return before - after
    }

    /// Advisory estimate for a schedule change, never a dispatch deadline.
    public var estimatedTransitionSeconds: Int64 { min(cycleSeconds, 5_400) }

    /// floor(tph × cycleSeconds / 3600). Keep the full product even when
    /// only the quotient fits. Check before dividing and before narrowing.
    public static func fleetCeiling(tph: Int64, cycleSeconds: Int64) -> Int64? {
        guard tph >= 0, cycleSeconds > 0 else { return nil }
        let product = UInt64(tph).multipliedFullWidth(by: UInt64(cycleSeconds))
        let hour = UInt64(GameTime.secondsPerHour)
        guard product.high < hour else { return nil }
        return Int64(exactly: hour.dividingFullWidth(product).quotient)
    }

    init?(
        cycleSeconds: Int64, isRing: Bool, assignedTrainsets: Int, maximumTrainsets: Int,
        bottleneck: Bottleneck, vehicleReferenceTPH: Int64?
    ) {
        guard cycleSeconds > 0, assignedTrainsets >= 0, maximumTrainsets >= 0 else { return nil }
        self.cycleSeconds = cycleSeconds
        self.isRing = isRing
        self.assignedTrainsets = assignedTrainsets
        self.maximumTrainsets = maximumTrainsets
        self.bottleneck = bottleneck
        self.vehicleReferenceTPH = vehicleReferenceTPH.flatMap { $0 >= 0 ? $0 : nil }

        // LineJourney and ServiceLine round up to dispatch minutes. An
        // ordinary train covers both ways, a ring needs a pair (decision 49).
        let minutes = 1 + (cycleSeconds - 1) / GameTime.secondsPerMinute
        func frequency(_ count: Int) -> Frequency {
            let eachWay = Int64(isRing ? count / 2 : count)
            guard eachWay > 0 else { return Frequency(headwayMinutes: nil) }
            let gap = 1 + (minutes - 1) / eachWay
            return Frequency(headwayMinutes: max(ServiceLine.minimumHeadwayMinutes, gap))
        }
        let usable = min(assignedTrainsets, maximumTrainsets)
        lineLimit = frequency(maximumTrainsets)
        current = frequency(usable)
        addingOne = frequency(usable < maximumTrainsets ? usable + 1 : usable)
    }
}

extension GameWorld {
    /// Capacity with all assigned main-service trains available, independent
    /// of today's target or service level. Pattern trains belong to their own
    /// services. A fixed timetable has no regular interval to respace.
    public func lineCapacityAdvice(_ id: LineID, vehicleReferenceTPH: Int64? = nil) -> LineCapacityAdvisor? {
        guard let line = line(id: id), !line.hasRuns, let journey = lineJourney(id),
              let maximum = lineMaximumTrains(id) else { return nil }
        return LineCapacityAdvisor(
            cycleSeconds: journey.roundTripSeconds, isRing: line.isRing,
            assignedTrainsets: line.trains.count, maximumTrainsets: maximum,
            bottleneck: capacityBottleneck(of: line, journey: journey, maximum: maximum),
            vehicleReferenceTPH: vehicleReferenceTPH
        )
    }

    /// GameCore decides the hard limit, including opposing laps and the
    /// closing segment. Locate the limiting block only to explain that cap.
    private func capacityBottleneck(
        of line: ServiceLine, journey: LineJourney, maximum: Int
    ) -> LineCapacityAdvisor.Bottleneck {
        let unrestricted = max(1, journey.roundTripMinutes / ServiceLine.minimumHeadwayMinutes)
        let eachWay = line.isRing ? maximum / 2 : maximum
        guard isTrafficControlEnabled, eachWay < unrestricted else { return .minimumHeadway }
        if line.isRing { return .sharedRing }

        let tracks = lineTrackCounts(line.id) ?? []
        let length = line.assignedTrains.compactMap { train(id: $0)?.length }.max() ?? 0
        let passing = line.stops.indices.map { canMeet(on: line, at: $0, length: length) }
        func stopSeconds(_ index: Int) -> Int64 {
            if passing[index] { return 30 } // Decision 62, clearance at a passing endpoint.
            return index == 0 || index == tracks.count ? journey.terminalDwellSeconds : 2 * journey.dwellSeconds
        }

        // Main-service legs are in stop order out and reverse order back.
        // A non-passing intermediate stop belongs to its block just once.
        // Each sum fits in the core-checked round trip: a 30 s clearance
        // replaces a longer dwell, and no leg or dwell is counted twice.
        var tightest = LineCapacityAdvisor.Bottleneck.minimumHeadway
        var longest: Int64 = 0
        var start = 0
        var seconds: Int64 = 0
        for i in tracks.indices where tracks[i] == 1 {
            if i == 0 || tracks[i - 1] != 1 || passing[i] {
                start = i
                seconds = stopSeconds(i)
            }
            seconds += journey.legs[i].seconds + journey.legs[journey.legs.count - 1 - i].seconds
            seconds += stopSeconds(i + 1)
            // Strict comparison keeps the first block in stop order on ties.
            let endsHere = i + 1 == tracks.count || tracks[i + 1] != 1 || passing[i + 1]
            if endsHere, seconds > longest {
                longest = seconds
                tightest = .sharedSingleTrack(stops: start...(i + 1), occupancySeconds: seconds)
            }
        }
        return tightest
    }

    /// Decision 62 requires two distinct platform edges that fit the longest
    /// rostered train and can each reach both neighbours from their berths.
    private func canMeet(on line: ServiceLine, at index: Int, length: Int64) -> Bool {
        let platforms = network.platforms(of: line.stops[index]).filter { $0.length >= length }
        guard Set(platforms.map(\.edge)).count >= 2 else { return false }
        let previous = line.stops[index == 0 ? 1 : index - 1]
        let next = line.stops[index + 1 < line.stops.count ? index + 1 : index - 1]
        func reaches(_ station: StationID) -> Set<TrackEdgeID> {
            Set(platforms.compactMap { platform in
                guard let edge = network.edge(platform.edge) else { return nil }
                let forward = TrainPosition.onEdge(.init(edge: platform.edge, direction: .forward), offset: platform.end)
                let backward = TrainPosition.onEdge(.init(edge: platform.edge, direction: .backward), offset: edge.length - platform.start)
                guard path(from: forward, toStation: station, length: length) != nil
                    || path(from: backward, toStation: station, length: length) != nil else { return nil }
                return platform.edge
            })
        }
        return reaches(previous).intersection(reaches(next)).count >= 2
    }
}
