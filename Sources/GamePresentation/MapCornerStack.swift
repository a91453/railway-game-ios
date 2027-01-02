/// Decision 2575: what stands in the map's bottom-trailing corner over the
/// zoom buttons on a phone on its side: the saved views' button, the name of
/// the place under the camera and the overview map, from the top down. On an
/// iPhone SE with large text the three do not fit between the status bar and
/// the buttons, so the name goes first and then the overview map; the button,
/// the only way to the saved views on the 2D map, always stays.
public struct MapCornerStack: Equatable, Sendable {
    public var showsPlace: Bool
    public var showsMiniMap: Bool

    public init(showsPlace: Bool, showsMiniMap: Bool) {
        self.showsPlace = showsPlace
        self.showsMiniMap = showsMiniMap
    }

    /// The saved views' round button.
    public static let button = ScreenSize(width: 44, height: 44)

    /// What fits with the stack's foot at `foot` and its trailing edge at
    /// `trailing` (the map view's points). `button`, `place` and `miniMap`
    /// are their sizes, `nil` for one there is nothing to show of; `above`
    /// the frames at the top of the map (the status bar, the row under it),
    /// an empty one not laid out yet. Only what stands under a frame keeps
    /// short of it: a folded layer strip at the other side takes nothing.
    public static func fitting(foot: Double, trailing: Double, button: ScreenSize?, place: ScreenSize?,
                               miniMap: ScreenSize?, above: [ScreenFrame]) -> MapCornerStack {
        func fits(_ stack: [ScreenSize?]) -> Bool {
            var bottom = foot
            // From the foot up.
            for size in stack.compactMap({ $0 }) {
                let top = bottom - size.height
                let clear = above.allSatisfy { frame in
                    frame.width <= 0 || frame.height <= 0
                        || frame.x >= trailing || frame.x + frame.width <= trailing - size.width
                        || frame.y + frame.height + gap <= top
                }
                guard clear, top >= 0 else { return false }
                bottom = top - HUDMargins.cornerStackGap
            }
            return true
        }
        if fits([miniMap, place, button]) { return MapCornerStack(showsPlace: true, showsMiniMap: true) }
        if fits([miniMap, button]) { return MapCornerStack(showsPlace: false, showsMiniMap: true) }
        return MapCornerStack(showsPlace: fits([place, button]), showsMiniMap: false)
    }

    /// Between the stack and what is at the top of the map.
    public static let gap: Double = 4
}
