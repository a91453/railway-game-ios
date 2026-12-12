import GameCore

/// Decision 1334. Lateral distances in metres, positive to the right
/// looking toward the last stop. No scene or world state is required.
enum Map3DTrackLayout: Hashable, Sendable {
    case doubleTrack
    case quad(QuadSection)

    var centres: [Double] {
        switch self {
        case .doubleTrack: return [-QuadGeometry.spacing / QuadGeometry.metre, 0]
        case .quad(let section): return section.centres
        }
    }

    /// Gauge measures the gap between the inner faces of 14 cm rails.
    func rails(gauge: RailGauge) -> [Double] {
        let half = (Double(gauge.millimetres) / 1_000 + 0.14) / 2
        return centres.flatMap { [$0 - half, $0 + half] }
    }

    /// Usable portions of the standard islands, excluding the 1.6 m
    /// clearance on each side. The ordinary 5 m gap leaves only 1.8 m.
    var islands: [ClosedRange<Double>] {
        let offsets = centres
        return zip(offsets, offsets.dropFirst()).compactMap { left, right in
            let start = left + 1.6, end = right - 1.6
            return end - start >= 2 ? start...end : nil
        }
    }

    /// Baseline edges for a common deck, before external structures.
    var deck: ClosedRange<Double> {
        let offsets = centres
        return (offsets[0] - 2.5)...(offsets[offsets.count - 1] + 2.5)
    }

    /// Both lanes of the same direction share a track on the double
    /// side. Keeping the role across the split avoids a lane-index swap.
    private func offset(of track: QuadTrackLaying.Track, order: QuadTrackOrder) -> Double? {
        switch self {
        case .doubleTrack: return centres[track.up ? 0 : 1]
        case .quad(let section): return section.offset(of: track, in: order)
        }
    }

    /// A single track's lateral movement over a reference interval.
    /// A by-line pair must first change order at a separate crossing.
    struct Transition: Sendable {
        let start: Double
        let end: Double
        let interval: ClosedRange<Double>

        init?(
            track: QuadTrackLaying.Track, order: QuadTrackOrder,
            from: Map3DTrackLayout, to: Map3DTrackLayout, over interval: ClosedRange<Double>
        ) {
            if case .byLine = order, from == .doubleTrack || to == .doubleTrack { return nil }
            guard interval.lowerBound.isFinite, interval.upperBound.isFinite, interval.lowerBound < interval.upperBound,
                  let start = from.offset(of: track, order: order), let end = to.offset(of: track, order: order) else { return nil }
            self.start = start
            self.end = end
            self.interval = interval
        }

        func offset(at metres: Double) -> Double {
            let t = min(1, max(0, (metres - interval.lowerBound) / (interval.upperBound - interval.lowerBound)))
            return start + (end - start) * t * t * (3 - 2 * t)
        }

        /// Sample the canonical way once, including both ramp ends and
        /// all its vertices. Only the WorldPath input uses world units.
        /// Each track has its own cumulative length, even on a curve.
        func samples(on path: WorldPath, reverse: Bool = false) -> [Sample]? {
            let unit = Double(WorldCoordinate.unitsPerMetre)
            let length = path.length / unit
            guard length.isFinite, length > 0, interval.lowerBound >= 0, interval.upperBound <= length else { return nil }
            let controls = (path.distances.map { $0 / unit } + [interval.lowerBound, interval.upperBound]).sorted()
            var result: [Sample] = []
            var arc = 0.0
            func point(_ s: Double) -> WorldVector {
                path.point(at: s * unit) * (1 / unit) + path.tangent(at: s * unit).normal * offset(at: s)
            }
            // The midpoint alone misses a symmetric S-curve. Check
            // the quarter points as well before keeping a chord.
            func append(to s: Double, point b: WorldVector) {
                if let last = result.last {
                    let span = s - last.reference
                    guard span > 0 else { return }
                    let a = last.point
                    if span > 0.01 && (span > 16 || [0.25, 0.5, 0.75].contains(where: {
                        point(last.reference + span * $0).distance(toSegment: a, b) > 0.03
                    })) {
                        let mid = last.reference + span / 2
                        append(to: mid, point: point(mid))
                        append(to: s, point: b)
                        return
                    }
                    let step = (b - a).length
                    guard step > 0 else { return }
                    arc += step
                }
                result.append(Sample(reference: s, arc: arc, point: b))
            }
            for s in controls { append(to: s, point: point(s)) }
            if reverse { result.reverse() }
            return result
        }
    }

    /// Both distances use the same origin in either travel direction.
    struct Sample: Hashable, Sendable {
        let reference: Double
        let arc: Double
        let point: WorldVector
    }
}
