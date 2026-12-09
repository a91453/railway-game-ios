import Foundation

/// Decision 1261: how far the 3D view's subject moves aside while a panel
/// stands over part of the map, so the panel does not hide the train being
/// followed: the Android version's `computeCameraFramingShift`
/// (`AdaptiveHudPolicy.kt`), with its values. Decision 1263: the 3D view
/// draws through it (``Map3DCamera/framingShift``), easing to it as a
/// panel opens or closes (``eased(toward:elapsed:)``).
public struct CameraFramingShift: Hashable, Sendable {
    /// The screen's arrangement, as the Android version's `HudLayoutMode`.
    public enum Layout: Hashable, Sendable {
        /// A narrow screen: a panel rises from the bottom.
        case narrowBottomSheet
        /// A phone on its side: the tools stand in a column at the edge.
        case phoneLandscapeRail
        /// An iPad or another wide window: a panel at the side, a dock below.
        case wideDock
    }

    /// Across, in the view's −1…1 from left to right (as the Android
    /// version's camera shift, Filament's `setShift`, so 0.22 is 11 % of
    /// the width): negative moves the subject toward the leading edge
    /// (left in a left-to-right language).
    public let x: Double
    /// Up, in the view's −1…1 from bottom to top: positive moves the
    /// subject up, over a panel at the bottom.
    public let y: Double

    public static let none = CameraFramingShift(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// The shift with `panelOpen` (a panel at the trailing side, or at the
    /// bottom of a narrow screen) `panelWidth` points wide over a view
    /// `viewWidth` wide. A wider panel moves the subject further, between
    /// 0.08 and 0.22 (4 % to 11 % of the width); with no panel open it
    /// goes back to the middle.
    public static func shift(
        layout: Layout,
        panelOpen: Bool,
        viewWidth: Double,
        panelWidth: Double,
        rightToLeft: Bool
    ) -> CameraFramingShift {
        guard panelOpen else { return .none }
        if layout == .narrowBottomSheet { return CameraFramingShift(x: 0, y: 0.14) }
        let railMargin = layout == .phoneLandscapeRail ? 64.0 : 16.0
        let covered = min(max((panelWidth + railMargin) / max(viewWidth, 1), 0), 0.48)
        let across = min(max(covered * 0.45, 0.08), 0.22)
        return CameraFramingShift(x: rightToLeft ? across : -across, y: 0)
    }

    /// Decision 1263: the shift for a screen `screenWidth` points wide
    /// with `panelOpen`, laid out as the screen's panels are
    /// (``SidePanelWidth``, decision 1260): a narrow window's panel rises
    /// from the bottom, a phone on its side (`compactHeight`) and a wide
    /// window keep it at the trailing side, ``SidePanelWidth/panel(screenWidth:compactHeight:)``
    /// wide.
    public static func forSidePanel(open panelOpen: Bool, screenWidth: Double, compactHeight: Bool, rightToLeft: Bool) -> CameraFramingShift {
        let layout: Layout = SidePanelWidth.placement(screenWidth: screenWidth, compactHeight: compactHeight) == .bottomDrawer
            ? .narrowBottomSheet
            : compactHeight ? .phoneLandscapeRail : .wideDock
        return shift(layout: layout, panelOpen: panelOpen, viewWidth: screenWidth,
                     panelWidth: SidePanelWidth.panel(screenWidth: screenWidth, compactHeight: compactHeight), rightToLeft: rightToLeft)
    }

    /// Decision 1263: the most the picture moves either way, the Android
    /// version's `setFramingShift` clamp.
    public static let limit = 0.30
    /// Decision 1263: how fast the shown shift closes on the one wanted,
    /// per second (Android's `1 - exp(-dt * 10)`): about 0.3 s, as a
    /// panel comes in (``MotionRule/cardIn``'s 0.28 s).
    public static let easeRate = 10.0
    /// Within this the shown shift lands on the one wanted.
    public static let landing = 0.0005

    /// This shift kept within ``limit``; a value not finite is 0.
    public var clamped: CameraFramingShift {
        func clamp(_ v: Double) -> Double { v.isFinite ? min(max(v, -Self.limit), Self.limit) : 0 }
        return CameraFramingShift(x: clamp(x), y: clamp(y))
    }

    /// Decision 1263: the shift shown `elapsed` seconds after this one,
    /// easing to `goal` (clamped) as the Android version's frame loop does:
    /// `elapsed` taken between 1 ms and 0.1 s, the gap closed by
    /// `1 - exp(-elapsed × easeRate)`, landing within ``landing``. With
    /// `reduceMotion` it is `goal` at once.
    public func eased(toward goal: CameraFramingShift, elapsed: Double, reduceMotion: Bool = false) -> CameraFramingShift {
        let goal = goal.clamped
        guard !reduceMotion else { return goal }
        let step = elapsed.isFinite ? min(max(elapsed, 0.001), 0.1) : 0.016
        let share = 1 - exp(-step * Self.easeRate)
        func ease(_ from: Double, _ to: Double) -> Double {
            let from = from.isFinite ? from : 0
            return abs(to - from) < Self.landing ? to : from + (to - from) * share
        }
        return CameraFramingShift(x: ease(x, goal.x), y: ease(y, goal.y))
    }
}
