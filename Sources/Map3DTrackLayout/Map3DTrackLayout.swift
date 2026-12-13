import GameCore

/// Decision 1334 & 1366. Lateral distances in metres, positive to the right
/// looking toward the last stop. No scene or world state is required, and
/// `GameCore` is the sole dependency so iOS and Android share identical
/// metric track geometry.
public enum Map3DTrackLayout: Hashable, Sendable {
    case doubleTrack
    case quad(QuadSection)

    // MARK: - Canonical metric constants shared across iOS and Android

    /// Steel rail head width (metres).
    public static let railWidthMetres: Double = 0.14
    /// Steel rail vertical height (metres).
    public static let railHeightMetres: Double = 0.20
    /// Ballast / slab track bed top width per track (metres).
    public static let bedTopWidthMetres: Double = 3.4
    /// Vertical drop from rail top to viaduct concrete deck top (metres).
    public static let bedDropMetres: Double = 0.35
    /// Ballast top relative to rail top on a co-structured concrete deck (metres).
    public static let quadBallastLiftMetres: Double = -0.21
    /// Ballast thickness resting on the `-0.35 m` deck slab (metres).
    public static let quadBallastDepthMetres: Double = 0.14
    /// Rail top vertical lift above raw `TrackGeometry` Z (metres).
    public static let railLiftMetres: Double = 0.85

    /// Lateral shoulder outside the outermost track centreline on a shared deck (metres).
    public static let deckShoulderMetres: Double = 2.5
    /// Concrete deck slab thickness (metres).
    public static let slabDepthMetres: Double = 0.50
    /// Longitudinal main girder width (metres).
    public static let girderWidthMetres: Double = 2.8
    /// Total depth from deck top to girder soffit (metres).
    public static let girderDepthMetres: Double = 1.80
    /// Maximum vertical difference (metres) for tracks to share one co-level deck;
    /// beyond this threshold, tracks automatically split (`3+1` / `2+2`).
    public static let coLevelToleranceMetres: Double = 0.5
    /// Maximum centre-to-centre lateral gap (metres) between adjacent tracks sharing one deck.
    public static let maxAdjacentGapMetres: Double = 18.0

    /// Standard concrete parapet height above deck top (metres).
    public static let parapetHeightMetres: Double = 0.9
    /// Outer parapet / noise barrier thickness (metres).
    public static let parapetWidthMetres: Double = 0.35
    /// Urban opaque sound barrier height above deck top (metres).
    public static let noiseBarrierHeightMetres: Double = 2.0
    /// Longitudinal panel rib spacing on urban sound barriers (metres).
    public static let noiseBarrierPanelSpacingMetres: Double = 4.0

    /// Standard shared pier longitudinal span (metres).
    public static let pierSpanMetres: Double = 32.0
    /// Pier leg dimension along track (metres).
    public static let pierAlongMetres: Double = 1.6
    /// Pier leg dimension across track (metres).
    public static let pierAcrossMetres: Double = 2.2
    /// Pier cap beam vertical depth (metres).
    public static let pierCapDepthMetres: Double = 1.2
    /// Pier cap beam longitudinal thickness (metres).
    public static let pierCapAlongMetres: Double = 1.6
    /// Minimum horizontal clearance around lower tracks under an upper flyover deck (metres).
    public static let lowerTrackClearanceMetres: Double = 3.5

    /// Conventional railway platform edge setback from track centreline (metres).
    public static let platformEdgeClearanceMetres: Double = 1.6
    /// Conventional railway platform top height above rail top (metres).
    public static let platformHeightMetres: Double = 1.15
    /// Default single-face side platform width (metres).
    public static let sidePlatformWidthMetres: Double = 3.2
    /// Minimum drawable island platform net width (metres).
    public static let narrowestPlatformMetres: Double = 2.0
    /// Yellow tactile safety edge strip width (metres).
    public static let platformYellowStripWidthMetres: Double = 0.30
    /// Yellow tactile safety edge strip inset from platform edge (metres).
    public static let platformYellowStripInsetMetres: Double = 0.35
    /// Closed-face safety fence centreline inset from platform edge (metres).
    public static let closedFenceInsetMetres: Double = 0.22
    /// Closed-face safety fence height above platform top (metres).
    public static let closedFenceHeightMetres: Double = 1.15
    /// Closed-face safety fence post spacing along platform (metres).
    public static let closedFencePostSpacingMetres: Double = 2.5

    /// Distance from a track centreline to either rail centreline for `gauge` (metres).
    /// Gauge measures the clear gap between the inner faces of 14 cm rails.
    public static func railHalfSpan(gauge: RailGauge) -> Double {
        (Double(gauge.millimetres) / 1_000 + railWidthMetres) / 2
    }

    public var centres: [Double] {
        switch self {
        case .doubleTrack: return [-QuadSection.spacingMetres, 0]
        case .quad(let section): return section.centres
        }
    }

    /// Gauge measures the gap between the inner faces of 14 cm rails.
    public func rails(gauge: RailGauge) -> [Double] {
        let half = Self.railHalfSpan(gauge: gauge)
        return centres.flatMap { [$0 - half, $0 + half] }
    }

    /// Usable portions of the standard islands, excluding the 1.6 m
    /// clearance on each side. The ordinary 5 m gap leaves only 1.8 m.
    public var islands: [ClosedRange<Double>] {
        let offsets = centres
        return zip(offsets, offsets.dropFirst()).compactMap { left, right in
            let start = left + Self.platformEdgeClearanceMetres
            let end = right - Self.platformEdgeClearanceMetres
            return end - start >= Self.narrowestPlatformMetres ? start...end : nil
        }
    }

    /// Baseline edges for a common deck, before external structures:
    /// `[min(d) - 2.5, max(d) + 2.5]` (Q-L >= 20, Q-I >= 26, Q-II >= 32, Q-III >= 38 m).
    public var deck: ClosedRange<Double> {
        let offsets = centres
        return (offsets[0] - Self.deckShoulderMetres)...(offsets[offsets.count - 1] + Self.deckShoulderMetres)
    }

    /// Both lanes of the same direction share a track on the double
    /// side. Keeping the role across the split avoids a lane-index swap.
    private func offset(of track: QuadTrackRole, order: QuadTrackOrder) -> Double? {
        switch self {
        case .doubleTrack: return centres[track.up ? 0 : 1]
        case .quad(let section): return section.offset(of: track, in: order)
        }
    }

    /// A single track's lateral movement over a reference interval.
    /// A by-line pair must first change order at a separate crossing.
    public struct Transition: Sendable {
        public let start: Double
        public let end: Double
        public let interval: ClosedRange<Double>

        public init?(
            track: QuadTrackRole, order: QuadTrackOrder,
            from: Map3DTrackLayout, to: Map3DTrackLayout, over interval: ClosedRange<Double>
        ) {
            if case .byLine = order, from == .doubleTrack || to == .doubleTrack { return nil }
            guard interval.lowerBound.isFinite, interval.upperBound.isFinite, interval.lowerBound < interval.upperBound,
                  let start = from.offset(of: track, order: order), let end = to.offset(of: track, order: order) else { return nil }
            self.start = start
            self.end = end
            self.interval = interval
        }

        public func offset(at metres: Double) -> Double {
            let t = min(1, max(0, (metres - interval.lowerBound) / (interval.upperBound - interval.lowerBound)))
            return start + (end - start) * t * t * (3 - 2 * t)
        }
    }
}
