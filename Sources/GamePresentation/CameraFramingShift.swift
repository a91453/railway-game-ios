/// Decision 1261: how far the 3D view's subject moves aside while a panel
/// stands over part of the map, so the panel does not hide the train being
/// followed: the Android version's `computeCameraFramingShift`
/// (`AdaptiveHudPolicy.kt`), with its values. Not yet applied: the 3D view
/// takes it once the screen's panel layout (decision 1260) tells it which
/// panel is open and how wide; until then it is this rule and its tests.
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

    /// Across, as a share of the view's width: negative moves the subject
    /// toward the leading edge (left in a left-to-right language).
    public let x: Double
    /// Down, as a share of the view's height: positive moves the subject up,
    /// over a panel at the bottom.
    public let y: Double

    public static let none = CameraFramingShift(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// The shift with `panelOpen` (a panel at the trailing side, or at the
    /// bottom of a narrow screen) `panelWidth` points wide over a view
    /// `viewWidth` wide. A wider panel moves the subject further, between
    /// 8 % and 22 % of the width; with no panel open it goes back to the
    /// middle.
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
}
