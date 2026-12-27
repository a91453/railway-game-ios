/// Decision 2303: with the transit tool the 3D map's building bar holds six
/// tools. Whether the one chosen is named beside its icon goes by the room
/// there is, so the bar stays on a small phone's screen: the banner over it
/// says what to do either way, and VoiceOver always says the name.
public enum Map3DBuildBarFit {
    /// The bar's words' height at the usual text size.
    public static let captionHeight: Double = 12
    /// From this wide the tools and their controls stand in one row.
    public static let oneRowWidth: Double = 700
    /// From this wide one row has room for the name whatever the controls.
    static let roomyWidth: Double = 800

    /// The room beside the bar's edges, More and Done, in two rows.
    private static let edges: Double = 24
    private static let roundButtons: Double = 88
    /// How wide the tools were in one row before there were six.
    private static let oneRowRoom: Double = 262
    /// How small the name may be drawn to fit.
    private static let shrink = 0.8

    /// Whether `title` is shown beside its icon on a map `width` wide.
    public static func names(_ title: String, width: Double, isNarrow: Bool, textHeight: Double) -> Bool {
        if !isNarrow, width >= roomyWidth { return true }
        let room = isNarrow ? width - edges - roundButtons : oneRowRoom
        return toolsWidth(naming: title, textHeight: textHeight) <= room
    }

    /// How wide the six tools are with `title` named: each icon in its 36
    /// points or, larger, its own width and the 14 beside it.
    static func toolsWidth(naming title: String, textHeight: Double) -> Double {
        let icon = textHeight * 4 / 3
        let words = title.reduce(0.0) { $0 + ($1.isASCII ? 0.55 : 1) } * textHeight * shrink
        return 5 * max(36, icon + 14) + max(36, 18 + icon + 4 + words) + 5 * 2 + 6
    }
}
