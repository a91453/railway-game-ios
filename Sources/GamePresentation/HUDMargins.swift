// Decision 382 (TestFlight 85.1, the owner's screenshot of a phone on its
// side): everything that floats over the map keeps one inset inside the
// safe area, on every side. The status bar reached 10 points from the
// trailing edge, the overview map and the zoom buttons 24 (two paddings of
// 12), so the bar stood 14 points past them; and the zoom buttons' foot
// stood 14 points above the tools column's and the expansion button's.

/// The margins of the controls floating over the map, in points.
public enum HUDMargins {
    /// How far inside the safe area (and above the credits' band on a
    /// real-world map) every floating control keeps, on every side: the
    /// status bar, the layer strip, the tools column or dock, the map's
    /// buttons, the overview map and a layer's legend, the station master,
    /// and the map's credit and its attribution button.
    public static let edge: Double = 10
    /// Between the groups stacked in the map's bottom-trailing corner: the
    /// overview map or a layer's legend over the buttons.
    public static let cornerStackGap: Double = 10
    /// Between the 3D button and the zoom buttons beside it (as before).
    public static let zoomGap: Double = 12

    /// The tallest a layer's legend may be in the map's bottom-trailing
    /// corner, in points, so that it stays under what runs down the top of
    /// the map (the status bar, the layer strip with the next step, the
    /// banner) on a map `mapHeight` tall: `top` is how far down that
    /// reaches, `bottom` how far up the corner's foot stands (the safe area
    /// and credits under it), and `buttons` whether the zoom buttons stand
    /// under the legend in the same corner. Never less than `minimum`, a
    /// title and its colour bar. TestFlight 83.1 (an iPhone on its side):
    /// the opened legend reached up behind the status bar and the next
    /// step.
    public static func legendMaximumHeight(mapHeight: Double, top: Double, bottom: Double, buttons: Bool, minimum: Double = 64) -> Double {
        let below = bottom + edge + (buttons ? 44 + cornerStackGap : 0)
        return max(minimum, mapHeight - top - edge - below)
    }

    /// How far above the map view's foot a layer's legend in the
    /// bottom-trailing corner stands while a phone's panel is open (its
    /// buttons in a row under the panel, decision 300), in points, before
    /// the corner's own ``edge``. TestFlight 98.1 (an iPhone on its side,
    /// building): above the dock's height it stood in the middle of the
    /// map, over the track being laid; it goes down to `screenBottom`, the
    /// safe area and the credits' band, unless something at the bottom
    /// stands under it: `legend` is its span across the map (`start` to
    /// `end`, the map's points), `beside` the frames it keeps above (the
    /// map's leading buttons, Undo and Redo), on a map `mapHeight` tall. Never higher than `standard`,
    /// where it stood before, but always above what `above` holds that
    /// stands under it (the station master, taller than the bottom row;
    /// decision 2575: the buttons' row and the map's credits, which large
    /// text moves above the band).
    public static func legendFootUnderPanel(standard: Double, screenBottom: Double, mapHeight: Double,
                                            legendStart: Double, legendEnd: Double, beside: [ScreenFrame],
                                            above: [ScreenFrame] = []) -> Double {
        func under(_ frame: ScreenFrame) -> Bool {
            frame.width > 0 && frame.height > 0 && frame.x < legendEnd && frame.x + frame.width > legendStart
        }
        let foot = min(standard, beside.filter(under).map { mapHeight - $0.y }.reduce(screenBottom, max))
        // Mac playtest A4 (2026-11-08, an iPhone on its side, laying
        // track): the station master stands taller than the row the
        // standard foot clears, and sat over the legend. What `above`
        // holds the legend keeps above even past `standard`.
        return above.filter(under).map { mapHeight - $0.y }.reduce(foot, max)
    }

    /// The four lines the floating controls keep to on a screen `screen`
    /// big, with the safe area `safeArea` and, on a real-world map, the
    /// credits' band `creditsBand` points tall above the safe area's foot.
    public static func lines(screen: ScreenSize, safeArea: ScreenInsets, creditsBand: Double = 0) -> HUDLines {
        HUDLines(
            leading: safeArea.leading + edge,
            trailing: screen.width - safeArea.trailing - edge,
            top: safeArea.top + edge,
            bottom: screen.height - safeArea.bottom - creditsBand - edge
        )
    }
}

/// Where the floating controls' edges are on the screen (``HUDMargins``),
/// in its points from its top-leading corner.
public struct HUDLines: Hashable, Sendable {
    /// The leading line: the status bar's, the layer strip's and the tools
    /// column's leading edge.
    public var leading: Double
    /// The trailing line: the status bar's, the card's, the overview map's
    /// and the map's buttons' trailing edge.
    public var trailing: Double
    /// The top line: the status bar's top.
    public var top: Double
    /// The bottom row's line: the foot of the tools column (or dock), the
    /// expansion button, the station master and the map's buttons.
    public var bottom: Double

    public init(leading: Double, trailing: Double, top: Double, bottom: Double) {
        self.leading = leading
        self.trailing = trailing
        self.top = top
        self.bottom = bottom
    }

    /// The widest the status bar may be: from the leading line to the
    /// trailing one.
    public var statusBarMaxWidth: Double { max(0, trailing - leading) }

    /// The status bar, `size` big as it measures itself, at the top
    /// leading corner and no wider than the lines allow.
    public func statusBar(_ size: ScreenSize) -> ScreenFrame {
        ScreenFrame(x: leading, y: top, width: min(size.width, statusBarMaxWidth), height: size.height)
    }

    /// Something `size` big standing on the bottom row at its leading
    /// end, `after` points from the leading line (beside the tools column).
    public func bottomLeading(_ size: ScreenSize, after: Double = 0) -> ScreenFrame {
        ScreenFrame(x: leading + after, y: bottom - size.height, width: size.width, height: size.height)
    }

    /// Something `size` big standing on the bottom row at its trailing end.
    public func bottomTrailing(_ size: ScreenSize) -> ScreenFrame {
        ScreenFrame(x: trailing - size.width, y: bottom - size.height, width: size.width, height: size.height)
    }

    /// Something `size` big against the trailing line, above `below` with
    /// the corner's gap between them (the overview map over the buttons).
    public func trailing(_ size: ScreenSize, above below: ScreenFrame) -> ScreenFrame {
        ScreenFrame(
            x: trailing - size.width, y: below.y - HUDMargins.cornerStackGap - size.height,
            width: size.width, height: size.height
        )
    }
}
