/// Decision 1941: a mark (a tick) or text drawn on a fill whose colour is
/// data, not the theme's: an aircraft's livery. Black or white, whichever
/// stands out more, by WCAG 2's contrast ratio (``LineBadge/contrastRatio(_:_:)``).
///
/// One of the two is always at least 4.58:1 (the square root of 21), so a
/// mark chosen here keeps AA for text (4.5:1) on any fill. White or the
/// theme's navy would not: on the sky blue livery they give 3.53 and 3.76.
public enum ContrastingMark {
    public static let lightRGB = 0xFFFFFF
    public static let darkRGB = 0x000000

    /// Whether the mark on `fill` (0xRRGGBB) is the dark one.
    public static func isDark(on fill: Int) -> Bool {
        LineBadge.contrastRatio(darkRGB, fill) > LineBadge.contrastRatio(lightRGB, fill)
    }

    /// The mark's colour on `fill`, 0xRRGGBB.
    public static func rgb(on fill: Int) -> Int {
        isDark(on: fill) ? darkRGB : lightRGB
    }
}
