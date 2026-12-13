import GameCore

// Decision 1366 (QUAD-TRACK-PHASE2B-D6): pure Swift cross-section and role
// primitives extracted into the shared `Map3DTrackLayout` target so both iOS
// (`GamePresentation`) and Android (`GameCoreC`) compile against one canonical
// definition with strictly zero Foundation / UIKit / Metal / ICU dependencies.

/// How a line's four tracks are shared out (decision 1307).
public enum TrackArrangement: Hashable, Sendable {
    /// By direction: a fast and a stopping track each way, the lanes of
    /// one line (``RunLane``).
    case directional
    /// By line: two double lines side by side sharing their stations,
    /// each its own ``ServiceLine`` with no lanes.
    case byLine
}

/// Which pair of a directional four-track line the fast trains run on.
public enum ExpressSide: Hashable, Sendable {
    /// Outside, the stopping trains inside (JR West's Kyoto and Kobe
    /// Lines): the line's old double track is the stopping pair.
    case outer
    /// Inside, the stopping trains outside (the Keihan Main Line): the
    /// line's old double track is the fast pair.
    case inner
}

/// A physical track slot in a four-track corridor, identified by its lane and
/// travel direction (`up == true` toward the line's last stop).
public struct QuadTrackRole: Hashable, Sendable {
    public let lane: RunLane
    public let up: Bool

    public init(lane: RunLane, up: Bool) {
        self.lane = lane
        self.up = up
    }
}

/// Decision 1334. Physical roles in increasing offset order, looking
/// toward the last stop. A pair by line needs an explicit left-hand
/// line, since neither line is the inner pair there.
public enum QuadTrackOrder: Hashable, Sendable {
    case directional(ExpressSide)
    case byLine(left: RunLane)

    public var slots: [QuadTrackRole] {
        let forward = QuadTrackRole(lane: .express, up: true)
        let reverse = QuadTrackRole(lane: .express, up: false)
        let localForward = QuadTrackRole(lane: .local, up: true)
        let localReverse = QuadTrackRole(lane: .local, up: false)
        switch self {
        case .directional(.outer): return [forward, localForward, localReverse, reverse]
        case .directional(.inner): return [localForward, forward, reverse, localReverse]
        case .byLine(left: .express): return [forward, reverse, localForward, localReverse]
        case .byLine(left: .local): return [localForward, localReverse, forward, reverse]
        }
    }
}

/// Standard four-track sections in metres, centred on the midpoint of
/// the old double track. Unlike the anchored Phase 2A cross-section,
/// even the track at zero moves when the middle gap takes an island.
public enum QuadSection: Hashable, Sendable {
    case through, singleIsland, twinIslands, tripleIslands

    /// Standard two-track centre-to-centre spacing in metres (5 m).
    public static let spacingMetres: Double = 5.0
    /// Standard island-platform track centre-to-centre spacing in metres (11 m).
    public static let islandMetres: Double = 11.0

    public var centres: [Double] {
        let middle = -Self.spacingMetres / 2
        let halfGap = (self == .singleIsland || self == .tripleIslands ? Self.islandMetres : Self.spacingMetres) / 2
        let outer = halfGap + (self == .twinIslands || self == .tripleIslands ? Self.islandMetres : Self.spacingMetres)
        return [middle - outer, middle - halfGap, middle + halfGap, middle + outer]
    }

    public func offset(of track: QuadTrackRole, in order: QuadTrackOrder) -> Double? {
        order.slots.firstIndex(of: track).map { centres[$0] }
    }
}
