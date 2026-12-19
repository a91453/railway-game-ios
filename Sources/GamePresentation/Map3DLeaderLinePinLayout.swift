import Foundation

// Decision 1657 (YEO-3): 3D leader-line POI capsule pins with distance-stratified
// fade curves, deterministic anti-overlap thinning, two-tier vertical stagger
// avoidance, leader-line crossing prevention, HUD safe-area clipping and
// cross-frame hysteresis. Pure presentation value types and layout engine:
// GameCore, saved games and UI views are unaffected.

/// Semantic category of a 3D leader-line POI pin, governing default priority
/// tiering and distance-based fade thresholds.
public enum LeaderLinePinKind: Int, CaseIterable, Comparable, Hashable, Sendable {
    /// Route or line badge anchored along a railway corridor.
    case lineBadge = 0
    /// Standard local or suburban station.
    case station = 1
    /// Architectural, cultural or scenic landmark.
    case landmark = 2
    /// Major multi-line interchange or terminal railway hub.
    case majorHub = 3

    public static func < (lhs: LeaderLinePinKind, rhs: LeaderLinePinKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Distance zone of a 3D leader-line POI pin relative to the camera eye.
public enum LeaderLineDistanceBand: Hashable, Sendable {
    /// Close-up view: short stem kept close to the anchor so trains and tracks
    /// stay unobstructed.
    case near
    /// Standard urban overview: classic vertical leader line (24–44 pt) with
    /// full-contrast capsule and light anchor dot.
    case medium
    /// Distant overview: smooth opacity fade-out stratified by POI kind.
    case far
    /// Beyond the kind's maximum display distance (or invalid distance): culled.
    case culled
}

/// Per-kind distance visibility thresholds, in metres.
public struct LeaderLineKindFadeRange: Equatable, Hashable, Sendable {
    /// Camera distance at which opacity begins fading smoothly below `1.0`.
    public var fadeStartMeters: Double
    /// Camera distance at which opacity reaches `0.0` and the pin is culled.
    public var maxDistanceMeters: Double

    public init(fadeStartMeters: Double, maxDistanceMeters: Double) {
        self.fadeStartMeters = fadeStartMeters
        self.maxDistanceMeters = maxDistanceMeters
    }
}

/// Evaluated visual metrics of a leader-line pin at a single camera distance.
public struct LeaderLinePinAppearance: Equatable, Hashable, Sendable {
    /// Distance band classification.
    public let band: LeaderLineDistanceBand
    /// Effective opacity in `0.0 ... 1.0`.
    public let opacity: Double
    /// Base (tier-0) vertical leader-line stem height, in points.
    public let leaderHeight: Double
    /// Ground/world anchor dot radius, in points.
    public let anchorDotRadius: Double
    /// Vertical leader-line stroke width, in points.
    public let lineWidth: Double

    public init(
        band: LeaderLineDistanceBand,
        opacity: Double,
        leaderHeight: Double,
        anchorDotRadius: Double,
        lineWidth: Double
    ) {
        self.band = band
        self.opacity = opacity
        self.leaderHeight = leaderHeight
        self.anchorDotRadius = anchorDotRadius
        self.lineWidth = lineWidth
    }

    /// Sentinel appearance for pins culled due to excessive or invalid distance.
    public static let culled = LeaderLinePinAppearance(
        band: .culled,
        opacity: 0,
        leaderHeight: 0,
        anchorDotRadius: 0,
        lineWidth: 0
    )
}

/// Distance-stratified fade and leader-line height specification.
///
/// - Near (`< nearTransitionEndMeters`): short stem close to the anchor so
///   foreground trains and track geometry stay clear.
/// - Medium (`nearTransitionEndMeters ... fadeStartMeters`): standard vertical
///   leader line (default `28–34 pt`, within the `24–44 pt` urban band) at full
///   opacity with a crisp anchor dot.
/// - Far (`fadeStartMeters ..< maxDistanceMeters`): smooth cubic fade-out where
///   line badges and regular stations fade out earlier while landmarks and major
///   hubs remain readable from farther away; anything at or beyond
///   `maxDistanceMeters` is culled immediately.
public struct LeaderLineDistanceStyle: Equatable, Hashable, Sendable {
    /// Close-up vertical leader stem height, in points.
    public var nearLeaderHeight: Double
    /// Standard urban-overview vertical leader stem height at the start of the
    /// medium band, in points.
    public var mediumLeaderHeight: Double
    /// Urban-overview vertical leader stem height approaching the far fade band,
    /// in points.
    public var farLeaderHeight: Double
    /// Camera distance at which the stem starts growing from `nearLeaderHeight`,
    /// in metres.
    public var nearTransitionStartMeters: Double
    /// Camera distance at which the stem reaches `mediumLeaderHeight` and enters
    /// the medium band, in metres.
    public var nearTransitionEndMeters: Double
    /// Anchor dot radius at close-up distance, in points.
    public var anchorDotRadiusNear: Double
    /// Anchor dot radius at medium urban distance, in points.
    public var anchorDotRadiusMedium: Double
    /// Anchor dot radius in the far fade band, in points.
    public var anchorDotRadiusFar: Double
    /// Vertical leader-line stroke width, in points.
    public var leaderLineWidth: Double
    /// Minimum opacity required for a newly entering pin to be displayed.
    public var minimumVisibleOpacity: Double
    /// Distance fade range for ``LeaderLinePinKind/majorHub``.
    public var majorHubRange: LeaderLineKindFadeRange
    /// Distance fade range for ``LeaderLinePinKind/landmark``.
    public var landmarkRange: LeaderLineKindFadeRange
    /// Distance fade range for ``LeaderLinePinKind/station``.
    public var stationRange: LeaderLineKindFadeRange
    /// Distance fade range for ``LeaderLinePinKind/lineBadge``.
    public var lineBadgeRange: LeaderLineKindFadeRange

    public init(
        nearLeaderHeight: Double = 10.0,
        mediumLeaderHeight: Double = 28.0,
        farLeaderHeight: Double = 34.0,
        nearTransitionStartMeters: Double = 120.0,
        nearTransitionEndMeters: Double = 340.0,
        anchorDotRadiusNear: Double = 2.5,
        anchorDotRadiusMedium: Double = 3.0,
        anchorDotRadiusFar: Double = 2.0,
        leaderLineWidth: Double = 1.0,
        minimumVisibleOpacity: Double = 0.04,
        majorHubRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(fadeStartMeters: 2_600, maxDistanceMeters: 5_000),
        landmarkRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(fadeStartMeters: 2_200, maxDistanceMeters: 4_200),
        stationRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(fadeStartMeters: 1_100, maxDistanceMeters: 2_200),
        lineBadgeRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(fadeStartMeters: 900, maxDistanceMeters: 1_800)
    ) {
        self.nearLeaderHeight = nearLeaderHeight
        self.mediumLeaderHeight = mediumLeaderHeight
        self.farLeaderHeight = farLeaderHeight
        self.nearTransitionStartMeters = nearTransitionStartMeters
        self.nearTransitionEndMeters = nearTransitionEndMeters
        self.anchorDotRadiusNear = anchorDotRadiusNear
        self.anchorDotRadiusMedium = anchorDotRadiusMedium
        self.anchorDotRadiusFar = anchorDotRadiusFar
        self.leaderLineWidth = leaderLineWidth
        self.minimumVisibleOpacity = minimumVisibleOpacity
        self.majorHubRange = majorHubRange
        self.landmarkRange = landmarkRange
        self.stationRange = stationRange
        self.lineBadgeRange = lineBadgeRange
    }

    /// Default urban 3D distance style tuned for `Map3DCamera` (`60 m ... 12 km`).
    public static let `default` = LeaderLineDistanceStyle()

    /// Fade thresholds configured for `kind`.
    public func fadeRange(for kind: LeaderLinePinKind) -> LeaderLineKindFadeRange {
        switch kind {
        case .majorHub: majorHubRange
        case .landmark: landmarkRange
        case .station: stationRange
        case .lineBadge: lineBadgeRange
        }
    }

    /// Evaluates distance band, smooth opacity fade and base leader-line height
    /// for a pin of `kind` at `distanceMeters` from the camera eye.
    ///
    /// Non-finite or negative distances, as well as distances at or above the
    /// kind's `maxDistanceMeters`, return ``LeaderLinePinAppearance/culled``.
    public func evaluate(distanceMeters: Double, kind: LeaderLinePinKind) -> LeaderLinePinAppearance {
        guard distanceMeters.isFinite, distanceMeters >= 0 else { return .culled }
        let range = fadeRange(for: kind)
        guard range.fadeStartMeters.isFinite, range.maxDistanceMeters.isFinite, range.maxDistanceMeters > 0 else {
            return .culled
        }
        let fadeStart = max(0, range.fadeStartMeters)
        let maxDistance = max(fadeStart, range.maxDistanceMeters)
        guard distanceMeters < maxDistance else { return .culled }

        let nearH = Self.nonNegativeFinite(nearLeaderHeight)
        let medH = Self.nonNegativeFinite(mediumLeaderHeight)
        let farH = Self.nonNegativeFinite(farLeaderHeight)
        let nearR = Self.nonNegativeFinite(anchorDotRadiusNear)
        let medR = Self.nonNegativeFinite(anchorDotRadiusMedium)
        let farR = Self.nonNegativeFinite(anchorDotRadiusFar)
        let stroke = Self.nonNegativeFinite(leaderLineWidth)

        let rawNearEnd = Self.nonNegativeFinite(nearTransitionEndMeters)
        let effectiveNearEnd = min(rawNearEnd, fadeStart)
        let effectiveNearStart = min(Self.nonNegativeFinite(nearTransitionStartMeters), effectiveNearEnd)

        let band: LeaderLineDistanceBand
        let opacity: Double
        if distanceMeters > fadeStart {
            band = .far
            let t = (distanceMeters - fadeStart) / (maxDistance - fadeStart)
            opacity = max(0, min(1, 1 - Self.smoothstep(t)))
        } else if distanceMeters < effectiveNearEnd {
            band = .near
            opacity = 1
        } else {
            band = .medium
            opacity = 1
        }

        let leaderHeight: Double
        let dotRadius: Double
        if distanceMeters <= effectiveNearStart {
            leaderHeight = nearH
            dotRadius = nearR
        } else if distanceMeters < effectiveNearEnd {
            let t = Self.smoothstep((distanceMeters - effectiveNearStart) / (effectiveNearEnd - effectiveNearStart))
            leaderHeight = Self.lerp(nearH, medH, t)
            dotRadius = Self.lerp(nearR, medR, t)
        } else if distanceMeters <= fadeStart {
            if fadeStart > effectiveNearEnd {
                let t = Self.smoothstep((distanceMeters - effectiveNearEnd) / (fadeStart - effectiveNearEnd))
                leaderHeight = Self.lerp(medH, farH, t)
                dotRadius = Self.lerp(medR, farR, t)
            } else {
                leaderHeight = medH
                dotRadius = medR
            }
        } else {
            leaderHeight = farH
            dotRadius = farR
        }

        return LeaderLinePinAppearance(
            band: band,
            opacity: opacity,
            leaderHeight: leaderHeight,
            anchorDotRadius: dotRadius,
            lineWidth: stroke
        )
    }

    private static func smoothstep(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private static func nonNegativeFinite(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }
}

/// Screen-projected POI pin input for ``Map3DLeaderLinePinLayout``.
public struct LeaderLinePinCandidate: Equatable, Hashable, Sendable, Identifiable {
    /// Stable unique identifier used for deterministic tie-breaking and
    /// cross-frame hysteresis.
    public let id: String
    /// Semantic category controlling tier priority and fade distance.
    public let kind: LeaderLinePinKind
    /// Projected 2D screen-space anchor point (points from top-left, y down).
    public let anchor: ScreenPoint
    /// Distance from the 3D camera eye to the POI anchor, in metres.
    public let distanceMeters: Double
    /// Estimated rounded-capsule dimensions, in points.
    public let capsuleSize: ScreenSize
    /// Optional prominence score within the same kind tier (higher wins).
    public let priority: Double
    /// Whether this POI is currently selected by the user.
    public let isSelected: Bool
    /// Whether this POI is explicitly pinned.
    public let isPinned: Bool

    public init(
        id: String,
        kind: LeaderLinePinKind,
        anchor: ScreenPoint,
        distanceMeters: Double,
        capsuleSize: ScreenSize,
        priority: Double = 0,
        isSelected: Bool = false,
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.anchor = anchor
        self.distanceMeters = distanceMeters
        self.capsuleSize = capsuleSize
        self.priority = priority
        self.isSelected = isSelected
        self.isPinned = isPinned
    }

    /// Convenience initializer accepting raw `(x, y)` and `(capsuleWidth, capsuleHeight)` values.
    public init(
        id: String,
        kind: LeaderLinePinKind,
        x: Double,
        y: Double,
        distanceMeters: Double,
        capsuleWidth: Double,
        capsuleHeight: Double,
        priority: Double = 0,
        isSelected: Bool = false,
        isPinned: Bool = false
    ) {
        self.init(
            id: id,
            kind: kind,
            anchor: ScreenPoint(x: x, y: y),
            distanceMeters: distanceMeters,
            capsuleSize: ScreenSize(width: capsuleWidth, height: capsuleHeight),
            priority: priority,
            isSelected: isSelected,
            isPinned: isPinned
        )
    }

    /// Estimates a rounded POI capsule's size in screen points from its display
    /// `title` using ``MapLabelPlacement/textWidth(_:size:)``.
    public static func estimateCapsuleSize(
        title: String,
        fontSize: Double = 12,
        badgeWidth: Double = 0,
        horizontalPadding: Double = 16,
        minWidth: Double = 44,
        height: Double = 24
    ) -> ScreenSize {
        let safeFont = fontSize.isFinite && fontSize > 0 ? fontSize : 12
        let safeBadge = badgeWidth.isFinite && badgeWidth > 0 ? badgeWidth : 0
        let safePad = horizontalPadding.isFinite && horizontalPadding > 0 ? horizontalPadding : 0
        let safeMin = minWidth.isFinite && minWidth > 0 ? minWidth : 1
        let safeHeight = height.isFinite && height > 0 ? height : 24
        let rawWidth = MapLabelPlacement.textWidth(title, size: safeFont) + safeBadge + safePad
        return ScreenSize(width: max(safeMin, rawWidth.rounded(.up)), height: safeHeight)
    }
}

/// World-space 3D POI anchor that can be projected through a ``Map3DCamera``
/// into a ``LeaderLinePinCandidate``.
public struct LeaderLinePinWorldAnchor: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let kind: LeaderLinePinKind
    public let position: Map3DPoint
    public let capsuleSize: ScreenSize
    public let priority: Double
    public let isSelected: Bool
    public let isPinned: Bool

    public init(
        id: String,
        kind: LeaderLinePinKind,
        position: Map3DPoint,
        capsuleSize: ScreenSize,
        priority: Double = 0,
        isSelected: Bool = false,
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.capsuleSize = capsuleSize
        self.priority = priority
        self.isSelected = isSelected
        self.isPinned = isPinned
    }
}

/// Tuning parameters for ``Map3DLeaderLinePinLayout``.
public struct LeaderLinePinLayoutConfig: Equatable, Hashable, Sendable {
    /// Distance-based fade and base leader-line height specification.
    public var distanceStyle: LeaderLineDistanceStyle
    /// Minimum horizontal spacing kept between adjacent capsules, in points.
    public var horizontalGutter: Double
    /// Minimum vertical spacing kept between adjacent capsules, in points.
    public var verticalGutter: Double
    /// Minimum vertical stem increment added per stagger tier, in points.
    /// When a capsule plus `verticalGutter` is taller than this step, the engine
    /// automatically uses `capsuleHeight + verticalGutter` so a staggered tier
    /// can cleanly clear an equal-elevation neighbour.
    public var staggerStepHeight: Double
    /// Number of vertical tiers attempted per candidate (`1` = base tier only;
    /// `2` = base tier plus one elevated stagger tier).
    public var maxStaggerTiers: Int
    /// Upper bound on staggered leader-line stem height, in points.
    public var maxLeaderHeight: Double
    /// Horizontal half-width clearance around vertical leader stems when
    /// testing for capsule intersections, in points.
    public var leaderLineClearance: Double
    /// Prevents a vertical leader line from passing through any already-placed
    /// capsule and prevents a newly placed capsule from covering an existing
    /// leader line.
    public var avoidLeaderLineCrossings: Bool
    /// Mild effective-distance advantage (in metres) granted to pins present in
    /// `previouslyVisibleIDs` when competing within the same kind and priority,
    /// eliminating boundary flickering during small camera motions.
    public var hysteresisDistanceMeters: Double
    /// Optional priority hysteresis bonus for pins present in
    /// `previouslyVisibleIDs` (defaults to `0` so discrete priority tiers remain
    /// strict while distance hysteresis absorbs camera jitter).
    public var hysteresisPriorityBonus: Double
    /// Multiplier applied to ``LeaderLineDistanceStyle/minimumVisibleOpacity``
    /// for pins present in `previouslyVisibleIDs` (`0.5` keeps an already-visible
    /// pin fading smoothly before culling, while never exceeding
    /// `maxDistanceMeters`).
    public var hysteresisExitOpacityRatio: Double
    /// Optional hard limit on placed pins (`nil` = collision-driven only).
    public var maxVisibleCount: Int?

    public init(
        distanceStyle: LeaderLineDistanceStyle = .default,
        horizontalGutter: Double = 6.0,
        verticalGutter: Double = 6.0,
        staggerStepHeight: Double = 36.0,
        maxStaggerTiers: Int = 2,
        maxLeaderHeight: Double = 84.0,
        leaderLineClearance: Double = 2.0,
        avoidLeaderLineCrossings: Bool = true,
        hysteresisDistanceMeters: Double = 45.0,
        hysteresisPriorityBonus: Double = 0.0,
        hysteresisExitOpacityRatio: Double = 0.5,
        maxVisibleCount: Int? = nil
    ) {
        self.distanceStyle = distanceStyle
        self.horizontalGutter = horizontalGutter
        self.verticalGutter = verticalGutter
        self.staggerStepHeight = staggerStepHeight
        self.maxStaggerTiers = maxStaggerTiers
        self.maxLeaderHeight = maxLeaderHeight
        self.leaderLineClearance = leaderLineClearance
        self.avoidLeaderLineCrossings = avoidLeaderLineCrossings
        self.hysteresisDistanceMeters = hysteresisDistanceMeters
        self.hysteresisPriorityBonus = hysteresisPriorityBonus
        self.hysteresisExitOpacityRatio = hysteresisExitOpacityRatio
        self.maxVisibleCount = maxVisibleCount
    }

    public static let `default` = LeaderLinePinLayoutConfig()
}

/// A visible 3D leader-line POI pin placed by ``Map3DLeaderLinePinLayout``.
public struct PlacedLeaderLinePin: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let kind: LeaderLinePinKind
    /// Projected anchor point where the ground dot sits, in viewport points.
    public let anchor: ScreenPoint
    /// Top endpoint of the vertical leader line (bottom-centre of the capsule).
    public let leaderTop: ScreenPoint
    /// Vertical stem length (`anchor.y - leaderTop.y`), in points.
    public let leaderHeight: Double
    /// Placed rounded-capsule bounding box, in viewport points.
    public let capsuleFrame: ScreenFrame
    /// Distance from camera eye, in metres.
    public let distanceMeters: Double
    /// Resolved distance band (`.near`, `.medium`, or `.far`).
    public let distanceBand: LeaderLineDistanceBand
    /// Smoothly evaluated opacity in `(0, 1]`.
    public let opacity: Double
    /// Anchor dot radius, in points.
    public let anchorDotRadius: Double
    /// Leader-line stroke width, in points.
    public let lineWidth: Double
    /// Vertical stagger tier used (`0` = base stem height, `1` = elevated, ...).
    public let staggerTier: Int
    /// Whether this pin is selected.
    public let isSelected: Bool
    /// Whether this pin is pinned.
    public let isPinned: Bool
    /// Deterministic priority rank (`0` = highest priority).
    public let priorityRank: Int

    public init(
        id: String,
        kind: LeaderLinePinKind,
        anchor: ScreenPoint,
        leaderTop: ScreenPoint,
        leaderHeight: Double,
        capsuleFrame: ScreenFrame,
        distanceMeters: Double,
        distanceBand: LeaderLineDistanceBand,
        opacity: Double,
        anchorDotRadius: Double,
        lineWidth: Double,
        staggerTier: Int,
        isSelected: Bool,
        isPinned: Bool,
        priorityRank: Int
    ) {
        self.id = id
        self.kind = kind
        self.anchor = anchor
        self.leaderTop = leaderTop
        self.leaderHeight = leaderHeight
        self.capsuleFrame = capsuleFrame
        self.distanceMeters = distanceMeters
        self.distanceBand = distanceBand
        self.opacity = opacity
        self.anchorDotRadius = anchorDotRadius
        self.lineWidth = lineWidth
        self.staggerTier = staggerTier
        self.isSelected = isSelected
        self.isPinned = isPinned
        self.priorityRank = priorityRank
    }
}

/// Deterministic reason a candidate pin was excluded from the visible layout.
public enum LeaderLinePinCullReason: Hashable, Sendable {
    /// Non-finite coordinate/distance/size/priority, negative distance, or
    /// non-positive capsule dimensions.
    case invalidGeometry
    /// Duplicate identifier already represented by a higher-ranked candidate.
    case duplicateID
    /// Camera distance reached or exceeded the kind's fade-out ceiling.
    case beyondMaxDistance
    /// Anchor or capsule fell outside the HUD-cleared safe viewport rectangle.
    case outsideSafeViewport
    /// Collided with higher-priority capsules or leader lines across all tiers.
    case overlapped
    /// Dropped after `maxVisibleCount` visible pins were already placed.
    case capacityLimit
}

/// Record of a candidate excluded during layout.
public struct CulledLeaderLinePin: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let kind: LeaderLinePinKind
    public let reason: LeaderLinePinCullReason

    public init(id: String, kind: LeaderLinePinKind, reason: LeaderLinePinCullReason) {
        self.id = id
        self.kind = kind
        self.reason = reason
    }
}

/// Complete deterministic output of a ``Map3DLeaderLinePinLayout`` pass.
public struct LeaderLinePinLayoutResult: Equatable, Hashable, Sendable {
    /// Visible pins ordered from highest to lowest deterministic priority.
    /// Renderers painting back-to-front can iterate `placed.reversed()`.
    public let placed: [PlacedLeaderLinePin]
    /// Excluded candidates with their cull reasons, in deterministic order.
    public let culled: [CulledLeaderLinePin]

    public init(placed: [PlacedLeaderLinePin], culled: [CulledLeaderLinePin]) {
        self.placed = placed
        self.culled = culled
    }

    /// Identifiers of all placed pins, ready to feed into the next frame's
    /// `previouslyVisibleIDs` parameter for hysteresis stability.
    public var visibleIDs: Set<String> {
        Set(placed.map(\.id))
    }

    public static let empty = LeaderLinePinLayoutResult(placed: [], culled: [])
}

/// Pure-value deterministic 3D leader-line POI pin layout engine.
///
/// Ranks candidates by selection > pinned state > POI kind > explicit priority
/// > camera distance (with mild hysteresis from `previouslyVisibleIDs`) > stable
/// identifier, applies kind-stratified distance fade curves, lifts adjacent pins
/// across vertical stagger tiers to avoid capsule collisions and leader-line
/// crossings, enforces HUD safe-area insets, and gracefully culls remaining
/// conflicts.
public enum Map3DLeaderLinePinLayout {
    private static let epsilon = 1e-9

    /// Projects world-space 3D POI anchors through `camera` into screen-space
    /// ``LeaderLinePinCandidate`` values, skipping anchors behind the camera or
    /// with non-finite coordinates.
    public static func projectCandidates(
        _ anchors: [LeaderLinePinWorldAnchor],
        camera: Map3DCamera
    ) -> [LeaderLinePinCandidate] {
        guard !anchors.isEmpty,
              camera.viewport.width.isFinite, camera.viewport.width > 0,
              camera.viewport.height.isFinite, camera.viewport.height > 0
        else { return [] }

        let matrix = camera.viewProjection
        let eye = camera.eye
        var projected: [LeaderLinePinCandidate] = []
        projected.reserveCapacity(anchors.count)

        for item in anchors {
            guard item.position.x.isFinite, item.position.y.isFinite, item.position.z.isFinite,
                  let screen = camera.screenPoint(of: item.position, through: matrix),
                  screen.x.isFinite, screen.y.isFinite
            else { continue }
            let distance = Double((item.position - eye).length)
            guard distance.isFinite, distance >= 0 else { continue }
            projected.append(
                LeaderLinePinCandidate(
                    id: item.id,
                    kind: item.kind,
                    anchor: ScreenPoint(x: Double(screen.x), y: Double(screen.y)),
                    distanceMeters: distance,
                    capsuleSize: item.capsuleSize,
                    priority: item.priority,
                    isSelected: item.isSelected,
                    isPinned: item.isPinned
                )
            )
        }
        return projected
    }

    /// Computes the HUD-cleared safe viewport rectangle, or `nil` when viewport
    /// or inset dimensions are non-finite or leave no positive drawable area.
    public static func safeViewportRect(viewport: ScreenSize, safeInsets: ScreenInsets) -> ScreenFrame? {
        guard viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0,
              safeInsets.top.isFinite, safeInsets.leading.isFinite,
              safeInsets.bottom.isFinite, safeInsets.trailing.isFinite
        else { return nil }

        let leading = max(0, safeInsets.leading)
        let top = max(0, safeInsets.top)
        let trailing = max(0, safeInsets.trailing)
        let bottom = max(0, safeInsets.bottom)
        let width = viewport.width - leading - trailing
        let height = viewport.height - top - bottom
        guard width > 0, height > 0 else { return nil }
        return ScreenFrame(x: leading, y: top, width: width, height: height)
    }

    /// Whether two capsule frames violate `horizontalGutter` and `verticalGutter`.
    public static func capsulesOverlap(
        _ a: ScreenFrame,
        _ b: ScreenFrame,
        horizontalGutter: Double,
        verticalGutter: Double
    ) -> Bool {
        let hGap = horizontalGutter.isFinite ? max(0, horizontalGutter) : 0
        let vGap = verticalGutter.isFinite ? max(0, verticalGutter) : 0
        let separatedHorizontally = (a.x + a.width + hGap <= b.x + epsilon)
            || (b.x + b.width + hGap <= a.x + epsilon)
        let separatedVertically = (a.y + a.height + vGap <= b.y + epsilon)
            || (b.y + b.height + vGap <= a.y + epsilon)
        return !(separatedHorizontally || separatedVertically)
    }

    /// Whether a vertical leader line at `anchorX` spanning `[leaderTopY, anchorY]`
    /// passes through `capsule` (expanded horizontally by `clearance`).
    public static func leaderLineCrossesCapsule(
        anchorX: Double,
        leaderTopY: Double,
        anchorY: Double,
        capsule: ScreenFrame,
        clearance: Double
    ) -> Bool {
        let pad = clearance.isFinite ? max(0, clearance) : 0
        let minX = capsule.x - pad
        let maxX = capsule.x + capsule.width + pad
        guard anchorX > minX + epsilon && anchorX < maxX - epsilon else { return false }
        let topY = min(leaderTopY, anchorY)
        let bottomY = max(leaderTopY, anchorY)
        let boxTop = capsule.y
        let boxBottom = capsule.y + capsule.height
        return bottomY > boxTop + epsilon && topY < boxBottom - epsilon
    }

    /// Runs a single deterministic layout pass over `candidates`.
    public static func layout(
        candidates: [LeaderLinePinCandidate],
        viewport: ScreenSize,
        safeInsets: ScreenInsets = ScreenInsets(),
        config: LeaderLinePinLayoutConfig = .default,
        previouslyVisibleIDs: Set<String> = []
    ) -> LeaderLinePinLayoutResult {
        guard !candidates.isEmpty else { return .empty }

        let hGutter = nonNegativeFinite(config.horizontalGutter)
        let vGutter = nonNegativeFinite(config.verticalGutter)
        let staggerStep = nonNegativeFinite(config.staggerStepHeight)
        let maxTiers = max(1, config.maxStaggerTiers)
        let maxLeaderH: Double = (config.maxLeaderHeight.isFinite && config.maxLeaderHeight > 0)
            ? config.maxLeaderHeight
            : .infinity
        let lineClearance = nonNegativeFinite(config.leaderLineClearance)
        let hysteresisDist = nonNegativeFinite(config.hysteresisDistanceMeters)
        let hysteresisPrio = nonNegativeFinite(config.hysteresisPriorityBonus)
        let minEnterOpacity = clamp01(config.distanceStyle.minimumVisibleOpacity)
        let exitRatio = clamp01(config.hysteresisExitOpacityRatio)
        let minExitOpacity = minEnterOpacity * exitRatio
        let maxCount = config.maxVisibleCount.map { max(0, $0) }

        let safeRect = safeViewportRect(viewport: viewport, safeInsets: safeInsets)

        var invalid: [LeaderLinePinCandidate] = []
        var ranked: [RankedCandidate] = []
        ranked.reserveCapacity(candidates.count)

        for candidate in candidates {
            guard isValidCandidate(candidate) else {
                invalid.append(candidate)
                continue
            }
            let wasVisible = previouslyVisibleIDs.contains(candidate.id)
            ranked.append(
                RankedCandidate(
                    candidate: candidate,
                    wasVisible: wasVisible,
                    effectivePriority: candidate.priority + (wasVisible ? hysteresisPrio : 0),
                    effectiveDistance: candidate.distanceMeters - (wasVisible ? hysteresisDist : 0)
                )
            )
        }

        // Deterministic strict weak ordering:
        // selected > pinned > kind > effectivePriority > priority > effectiveDistance > distance > id.
        ranked.sort { lhs, rhs in
            if lhs.candidate.isSelected != rhs.candidate.isSelected {
                return lhs.candidate.isSelected
            }
            if lhs.candidate.isPinned != rhs.candidate.isPinned {
                return lhs.candidate.isPinned
            }
            if lhs.candidate.kind != rhs.candidate.kind {
                return lhs.candidate.kind > rhs.candidate.kind
            }
            if lhs.effectivePriority != rhs.effectivePriority {
                return lhs.effectivePriority > rhs.effectivePriority
            }
            if lhs.candidate.priority != rhs.candidate.priority {
                return lhs.candidate.priority > rhs.candidate.priority
            }
            if lhs.effectiveDistance != rhs.effectiveDistance {
                return lhs.effectiveDistance < rhs.effectiveDistance
            }
            if lhs.candidate.distanceMeters != rhs.candidate.distanceMeters {
                return lhs.candidate.distanceMeters < rhs.candidate.distanceMeters
            }
            if lhs.candidate.id != rhs.candidate.id {
                return lhs.candidate.id < rhs.candidate.id
            }
            if lhs.candidate.anchor.x != rhs.candidate.anchor.x {
                return lhs.candidate.anchor.x < rhs.candidate.anchor.x
            }
            if lhs.candidate.anchor.y != rhs.candidate.anchor.y {
                return lhs.candidate.anchor.y < rhs.candidate.anchor.y
            }
            if lhs.candidate.capsuleSize.width != rhs.candidate.capsuleSize.width {
                return lhs.candidate.capsuleSize.width < rhs.candidate.capsuleSize.width
            }
            return lhs.candidate.capsuleSize.height < rhs.candidate.capsuleSize.height
        }

        var placed: [PlacedLeaderLinePin] = []
        var culled: [CulledLeaderLinePin] = []
        var seenIDs = Set<String>()
        seenIDs.reserveCapacity(ranked.count)

        for entry in ranked {
            let candidate = entry.candidate

            guard seenIDs.insert(candidate.id).inserted else {
                culled.append(CulledLeaderLinePin(id: candidate.id, kind: candidate.kind, reason: .duplicateID))
                continue
            }

            let appearance = config.distanceStyle.evaluate(distanceMeters: candidate.distanceMeters, kind: candidate.kind)
            let opacityThreshold = entry.wasVisible ? minExitOpacity : minEnterOpacity
            guard appearance.band != .culled,
                  appearance.opacity > 0,
                  appearance.opacity >= opacityThreshold
            else {
                culled.append(CulledLeaderLinePin(id: candidate.id, kind: candidate.kind, reason: .beyondMaxDistance))
                continue
            }

            if let maxCount, placed.count >= maxCount {
                culled.append(CulledLeaderLinePin(id: candidate.id, kind: candidate.kind, reason: .capacityLimit))
                continue
            }

            guard let safeRect, pointFits(candidate.anchor, inside: safeRect) else {
                culled.append(CulledLeaderLinePin(id: candidate.id, kind: candidate.kind, reason: .outsideSafeViewport))
                continue
            }

            let step = max(staggerStep, candidate.capsuleSize.height + vGutter)
            var didPlace = false
            var sawCollision = false

            for tier in 0 ..< maxTiers {
                let leaderHeight: Double
                if tier == 0 {
                    leaderHeight = min(appearance.leaderHeight, maxLeaderH)
                } else {
                    let candidateHeight = appearance.leaderHeight + Double(tier) * step
                    if candidateHeight > maxLeaderH { break }
                    leaderHeight = candidateHeight
                }

                let leaderTop = ScreenPoint(x: candidate.anchor.x, y: candidate.anchor.y - leaderHeight)
                let capsuleFrame = ScreenFrame(
                    x: candidate.anchor.x - candidate.capsuleSize.width * 0.5,
                    y: leaderTop.y - candidate.capsuleSize.height,
                    width: candidate.capsuleSize.width,
                    height: candidate.capsuleSize.height
                )

                guard frameFits(capsuleFrame, inside: safeRect) else {
                    // Horizontal or top-edge overflow cannot be resolved by lifting higher.
                    break
                }

                var collides = false
                for existing in placed {
                    if capsulesOverlap(capsuleFrame, existing.capsuleFrame, horizontalGutter: hGutter, verticalGutter: vGutter) {
                        collides = true
                        break
                    }
                    if config.avoidLeaderLineCrossings {
                        if leaderLineCrossesCapsule(
                            anchorX: candidate.anchor.x,
                            leaderTopY: leaderTop.y,
                            anchorY: candidate.anchor.y,
                            capsule: existing.capsuleFrame,
                            clearance: lineClearance
                        ) {
                            collides = true
                            break
                        }
                        if leaderLineCrossesCapsule(
                            anchorX: existing.anchor.x,
                            leaderTopY: existing.leaderTop.y,
                            anchorY: existing.anchor.y,
                            capsule: capsuleFrame,
                            clearance: lineClearance
                        ) {
                            collides = true
                            break
                        }
                    }
                }

                if !collides {
                    placed.append(
                        PlacedLeaderLinePin(
                            id: candidate.id,
                            kind: candidate.kind,
                            anchor: candidate.anchor,
                            leaderTop: leaderTop,
                            leaderHeight: leaderHeight,
                            capsuleFrame: capsuleFrame,
                            distanceMeters: candidate.distanceMeters,
                            distanceBand: appearance.band,
                            opacity: appearance.opacity,
                            anchorDotRadius: appearance.anchorDotRadius,
                            lineWidth: appearance.lineWidth,
                            staggerTier: tier,
                            isSelected: candidate.isSelected,
                            isPinned: candidate.isPinned,
                            priorityRank: placed.count
                        )
                    )
                    didPlace = true
                    break
                }
                sawCollision = true
            }

            if !didPlace {
                culled.append(
                    CulledLeaderLinePin(
                        id: candidate.id,
                        kind: candidate.kind,
                        reason: sawCollision ? .overlapped : .outsideSafeViewport
                    )
                )
            }
        }

        if !invalid.isEmpty {
            invalid.sort { ($0.id, $0.kind.rawValue) < ($1.id, $1.kind.rawValue) }
            for item in invalid {
                culled.append(CulledLeaderLinePin(id: item.id, kind: item.kind, reason: .invalidGeometry))
            }
        }

        return LeaderLinePinLayoutResult(placed: placed, culled: culled)
    }

    private struct RankedCandidate {
        let candidate: LeaderLinePinCandidate
        let wasVisible: Bool
        let effectivePriority: Double
        let effectiveDistance: Double
    }

    private static func isValidCandidate(_ candidate: LeaderLinePinCandidate) -> Bool {
        candidate.anchor.x.isFinite
            && candidate.anchor.y.isFinite
            && candidate.distanceMeters.isFinite
            && candidate.distanceMeters >= 0
            && candidate.capsuleSize.width.isFinite
            && candidate.capsuleSize.height.isFinite
            && candidate.capsuleSize.width > 0
            && candidate.capsuleSize.height > 0
            && candidate.priority.isFinite
    }

    private static func pointFits(_ point: ScreenPoint, inside bounds: ScreenFrame) -> Bool {
        point.x >= bounds.x - epsilon
            && point.y >= bounds.y - epsilon
            && point.x <= bounds.x + bounds.width + epsilon
            && point.y <= bounds.y + bounds.height + epsilon
    }

    private static func frameFits(_ frame: ScreenFrame, inside bounds: ScreenFrame) -> Bool {
        frame.x >= bounds.x - epsilon
            && frame.y >= bounds.y - epsilon
            && frame.x + frame.width <= bounds.x + bounds.width + epsilon
            && frame.y + frame.height <= bounds.y + bounds.height + epsilon
    }

    private static func nonNegativeFinite(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }

    private static func clamp01(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}
