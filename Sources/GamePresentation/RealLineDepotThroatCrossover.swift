// A crossover beside a real depot's one turnout (decision 1991). A depot
// whose real lead leaves the double track at a station's throat
// (``RealLineDepotSite/throatTurnout``, decision 1767) is laid with one
// turnout, off the track on the lead's side, where a depot's wye has a
// crossover either side. A train over that lead runs on, away from the
// yard, along the track the lead is on, whichever way that track's trains
// run: out of the Yilan depot it went north up the southbound track and met
// the next train down it head on, and the whole line stood from the first
// morning (docs/decisions/1978.md).

import GameCore

extension RealLineDepotLayout {
    /// Decision 1991: a crossover past a depot's turnout on the side its
    /// lead opens to, from the track the lead is on (`near`, by the
    /// turnout) to the other one (`far`): a train out of the depot whose own
    /// way is the other track gets onto it there, and one coming in on the
    /// other track gets over to the lead.
    struct ThroatCrossover: Hashable, Sendable {
        let near: Double
        let far: Double
        /// Whether the lead, and so `near`, is on the line's first track.
        let onFirst: Bool

        /// Where the line's tracks have a node for it.
        var marks: [Double] { [near, far] }
        var low: Double { min(near, far) }
        var high: Double { max(near, far) }
        /// The stretch of the line it takes, an edge past its ends.
        var reach: ClosedRange<Double> { (low - gap)...(high + gap) }
        /// Whether it runs from the first track, at `low`, to the second.
        var fromFirst: Bool { (near < far) == onFirst }
    }

    /// Decision 1991: the crossover beside a depot's turnout at `j`, whose
    /// lead leaves the track the `way` it does (1 up the line, -1 down it)
    /// off the first track or not: an edge past the turnout, `ramp` long, on
    /// a stretch `isDouble`. `nil` where it finds no room (`isClear`, of a
    /// station, a loop, another turnout or crossover): the depot is then
    /// laid with its turnout only, as before, and nothing already there is
    /// moved for it.
    static func throatCrossover(
        at j: Double, way: Double, onFirst: Bool, ramp: Double,
        isDouble: (ClosedRange<Double>) -> Bool, isClear: (ClosedRange<Double>) -> Bool
    ) -> ThroatCrossover? {
        let near = j - way * gap
        let crossover = ThroatCrossover(near: near, far: near - way * ramp, onFirst: onFirst)
        return isDouble(crossover.reach) && isClear(crossover.reach) ? crossover : nil
    }
}
