// Dispatch tiers (decision 1821). One rule for sending trains out of a depot
// or for how much track a following train claims does not serve a tram whose
// stops are 300 m apart and a line of 150 km with a train every half hour:
// tried on every line, what helped the Hanwa Line's dawn made the North-Link
// and Pingtung Lines' worse (decision 1821 has the numbers). So a line is
// one of three tiers, told apart by its own shape and timetable and never by
// which line it is: how far apart its stops are, how much of its way is
// single track, whether it is a high-speed line, and how often its trains
// leave at the morning peak. A line a player draws, or one of a map still to
// come, falls in a tier the same way.
//
// Nothing is saved: the tier is worked out from the network and the lines
// and kept in `PathMemo`, so new track, a new timetable or other stops change
// it at once.

/// Decision 1821: which of three kinds of line a line is dispatched as (see
/// ``GameWorld/dispatchTier(of:memo:)``).
enum DispatchTier: Hashable, Sendable {
    /// Stops close together, or a ring: metros, trams, city railways.
    case short
    /// Neither of the others: suburban trunk lines, and busy branches of
    /// two or three stops far apart.
    case mid
    /// High-speed lines, single lines, and lines with stops far apart and
    /// few trains.
    case long

    /// Stops closer together than this on average make a short line: 2 km.
    static let shortStopSpacing: Int64 = 2_000 * WorldCoordinate.unitsPerMetre
    /// Stops this far apart on average, with trains ``sparseHeadway`` apart,
    /// make a long line: 5 km.
    static let longStopSpacing: Int64 = 5_000 * WorldCoordinate.unitsPerMetre
    /// Peak departures this far apart are sparse: 10 minutes.
    static let sparseHeadway: Int64 = 10 * GameTime.secondsPerMinute
    /// Single track in one piece at least this long makes a long line, when
    /// it is ``singlePerMille`` of the way or more: 3 km. Shorter, one
    /// train goes there and back on it and none ever crosses another.
    static let singleStretch: Int64 = 3_000 * WorldCoordinate.unitsPerMetre
    /// The least share of the way, in thousandths, that is single track on
    /// a line long for it: a tenth.
    static let singlePerMille: Int64 = 100
    /// The seconds of the day the peak's departures are counted in: 07:00
    /// to 09:00.
    static let peak: Range<Int64> = 7 * GameTime.secondsPerHour ..< 9 * GameTime.secondsPerHour
}

extension GameWorld {
    /// Decision 1821: `line`'s dispatch tier, kept in `memo`. In this order,
    /// the first that holds:
    ///
    /// 1. long: a high-speed line; or a tenth of the way or more single
    ///    track, 3 km or more of it in one piece; or stops 5 km apart or more
    ///    on average and trains 10 minutes apart or more at the peak;
    /// 2. short: a ring, or stops less than 2 km apart on average;
    /// 3. mid: any other, and a line whose journey cannot be driven, of
    ///    which nothing can be told.
    func dispatchTier(of line: ServiceLine, memo: inout PathMemo) -> DispatchTier {
        if let known = memo.lineShapes[line.id]?.tier { return known }
        let tier = workedOutDispatchTier(of: line, memo: &memo)
        memo.lineShapes[line.id, default: PathMemo.LineShape()].tier = tier
        return tier
    }

    /// Decision 1911: between each stop of `line` and the next, whether
    /// more than ``singleHopTrack`` of the way is single track
    /// (``singleTrack(memo:)``), kept in `memo`; none is on a line whose
    /// journey cannot be driven. A line may have double track for most of
    /// its way and single track at one end, so it is asked hop by hop.
    func singleHops(of line: ServiceLine, memo: inout PathMemo) -> [Bool] {
        if let known = memo.lineShapes[line.id]?.singleHops { return known }
        var hops = Array(repeating: false, count: max(0, line.stops.count - 1))
        if let journey = journey(of: line, service: 0) {
            let singles = singleTrack(memo: &memo)
            for (hop, leg) in journey.legs.prefix(hops.count).enumerated() {
                let alone = leg.path.traversals.reduce(Int64(0)) { sum, traversal in
                    singles.contains(traversal.edge) ? sum + (network.edge(traversal.edge)?.length ?? 0) : sum
                }
                hops[hop] = alone > Self.singleHopTrack
            }
        }
        memo.lineShapes[line.id, default: PathMemo.LineShape()].singleHops = hops
        return hops
    }

    /// Decision 1911: whether the trains of `line` run far enough apart for
    /// that decision's rules over double track, kept in `memo`: a line with
    /// runs dispatched as a long one, or whose trains leave ten minutes
    /// apart or more at the peak (``isSparseAtPeak(_:)``), but for a ring
    /// and a high-speed line. The rules send a train out behind another
    /// long before that one is out of the way. With trains every few
    /// minutes they bunch so and fill the terminal: the Airport MRT dropped
    /// seven more runs, and the Tung Chung Line's peak gap was three
    /// minutes longer. A high-speed train is through 28 km in some six
    /// minutes, no time for the terminal to clear: the Taiwan High Speed
    /// Rail had one more run late out of a depot, and the Tokaido
    /// Shinkansen stood deadlocked at Kyoto two minutes longer.
    func isSpreadOut(_ line: ServiceLine, memo: inout PathMemo) -> Bool {
        if let known = memo.lineShapes[line.id]?.isSpreadOut { return known }
        let spread = line.hasRuns && !line.isRing && !line.isHighSpeed
            && (dispatchTier(of: line, memo: &memo) == .long || isSparseAtPeak(line))
        memo.lineShapes[line.id, default: PathMemo.LineShape()].isSpreadOut = spread
        return spread
    }

    /// Decision 1911: whether `train` is one of a line whose trains run far
    /// apart (``isSpreadOut(_:memo:)``).
    func isOnASpreadOutLine(_ train: Train, memo: inout DirectionMemo) -> Bool {
        guard let line = assignedLine(of: train.id, memo: &memo) else { return false }
        return isSpreadOut(line, memo: &memo.paths)
    }

    /// Decision 1911: how much single track between two stops makes the
    /// way between them single: more than 1 km, longer than a terminal's
    /// throat or a station's crossovers.
    static let singleHopTrack: Int64 = 1_000 * WorldCoordinate.unitsPerMetre

    /// ``dispatchTier(of:memo:)``, worked out.
    private func workedOutDispatchTier(of line: ServiceLine, memo: inout PathMemo) -> DispatchTier {
        if line.isHighSpeed { return .long }
        guard let way = dispatchWay(of: line, memo: &memo) else { return .mid }
        if way.longestSingle >= DispatchTier.singleStretch, way.single * 1_000 >= way.length * DispatchTier.singlePerMille { return .long }
        if way.length >= DispatchTier.longStopSpacing * way.legs, isSparseAtPeak(line) { return .long }
        if line.isRing || way.length < DispatchTier.shortStopSpacing * way.legs { return .short }
        return .mid
    }

    /// The way of a line one way over all its stops, as its tier reads it.
    struct DispatchWay: Hashable {
        /// From stop to stop: one less than the stops, or as many on a ring.
        var legs: Int64 = 0
        var length: Int64 = 0
        /// How much of it is single track (``GameWorld/singleTrack(memo:)``).
        var single: Int64 = 0
        /// The longest single track in one piece.
        var longestSingle: Int64 = 0
    }

    /// Decision 1821: `line`'s way out from its first stop to its last, or
    /// once round a ring, as its journey is driven (``lineJourney(_:pattern:)``),
    /// measured from where a train's head stops to where it stops next;
    /// `nil` when the journey cannot be driven. One way only, so a double
    /// line's length is counted once, as a single line's is.
    func dispatchWay(of line: ServiceLine, memo: inout PathMemo) -> DispatchWay? {
        guard let journey = journey(of: line, service: 0) else { return nil }
        let legs = journey.isRing ? journey.legs[...] : journey.legs.prefix(line.stops.count - 1)
        guard !legs.isEmpty else { return nil }
        let singles = singleTrack(memo: &memo)
        var way = DispatchWay(legs: Int64(legs.count))
        var place = TrainPlacement(position: journey.start, trailEdges: [], length: 0)
        var piece: Int64 = 0
        for (index, leg) in legs.enumerated() {
            if journey.intermediateTurnbacks.contains(index) { place = turnedRound(place) }
            guard case .onEdge(let first, let offset) = place.position else { return nil }
            var left = leg.path.distance
            for (step, traversal) in ([first] + leg.path.traversals).enumerated() where left > 0 {
                guard let edge = network.edge(traversal.edge) else { return nil }
                let run = min(left, step == 0 ? edge.length - offset : edge.length)
                left -= run
                way.length += run
                if singles.contains(traversal.edge) {
                    way.single += run
                    piece += run
                    way.longestSingle = max(way.longestSingle, piece)
                } else if run > 0 {
                    piece = 0
                }
            }
            place = placement(place, after: leg.path)
        }
        return way
    }

    /// Decision 1821: whether `line`'s trains leave its ends
    /// ``DispatchTier/sparseHeadway`` or more apart at the morning peak. By
    /// its timetable, the median time between the runs leaving an end from
    /// 07:00 to 09:00, the shorter of the two ends', on the day of the week
    /// it is shortest; sparse with no two runs from either end. On a line
    /// without a timetable, by its target headway at the peak; one with no
    /// target is not sparse.
    func isSparseAtPeak(_ line: ServiceLine) -> Bool {
        guard line.hasRuns else {
            return (line.targetHeadways.peak ?? 0) * GameTime.secondsPerMinute >= DispatchTier.sparseHeadway
        }
        for end in [0, line.stops.count - 1] {
            let leaving = line.runs.filter { run in
                run.from == end && run.times.first.map { DispatchTier.peak.contains($0.departure) } ?? false
            }
            for weekday in 0..<7 {
                let departures = leaving.filter { $0.days & (1 << weekday) != 0 }.compactMap { $0.times.first?.departure }.sorted()
                let gaps = zip(departures, departures.dropFirst()).map { $1 - $0 }.sorted()
                guard !gaps.isEmpty else { continue }
                // Twice the median, so that of two in the middle needs no
                // rounding.
                let median = gaps[(gaps.count - 1) / 2] + gaps[gaps.count / 2]
                if median < 2 * DispatchTier.sparseHeadway { return false }
            }
        }
        return true
    }
}
