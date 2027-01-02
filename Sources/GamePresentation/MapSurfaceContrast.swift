// Decision 2572: text over the map reads at WCAG AA (4.5:1) whatever the map
// shows under it, from snow and white buildings (#FFFFFF) to an unlit night
// (#000000), as the Android app has it (its `Contrast.kt` and
// `AlongThemeContrastTest`, decision 2564).
//
// Liquid Glass alone does not keep that. Measured on an iOS 27.3 Simulator,
// regular glass in the light look is #848484 over black (secondary text
// 1.60:1) and #B9B9B9 in the dark look over white (white text 1.96:1). So a
// veil of the panel's colour can lie between the glass and the words.
//
// Decision 2607 (owner): the glass is clear as the system draws it, and the
// veil is for a player who asks the system for less transparency or more
// contrast. What is not glass (the map's credit, the floating amount) keeps it.

/// The colours of what floats over the map. 0xRRGGBB throughout.
public enum MapSurfaceContrast {
    /// WCAG AA for text of any size the app uses.
    public static let textMinimum = 4.5
    /// How opaque the panel's colour is behind words on the map: 8 % of the
    /// map or the glass shows, Android's 3 to 9 % with high contrast. The least, in whole
    /// percents and with a little room, at which every text colour reads
    /// over white and over black without counting on the glass.
    public static let veilOpacity = 0.92
    /// The strongest tint a label's own colour fills its capsule with.
    public static let strongestTint = 0.16
    /// The lightest and the darkest a map can be.
    public static let extremeMaps = [0xFFFFFF, 0x000000]

    /// Whether the glass over the map has the veil of ``veilOpacity`` under
    /// its words: with Reduce Transparency or Increase Contrast on.
    public static func usesOpaqueVeil(reduceTransparency: Bool, increasedContrast: Bool) -> Bool {
        reduceTransparency || increasedContrast
    }

    /// `rgb` at `opacity` over the opaque `ground`.
    public static func composite(_ rgb: Int, opacity: Double, over ground: Int) -> Int {
        [16, 8, 0].reduce(0) { sum, shift in
            let top = Double(rgb >> shift & 0xFF), under = Double(ground >> shift & 0xFF)
            return sum | Int((top * opacity + under * (1 - opacity)).rounded()) << shift
        }
    }

    /// What `panel` at `opacity` looks like over the lightest and the
    /// darkest map.
    public static func grounds(panel: Int, opacity: Double = veilOpacity) -> [Int] {
        extremeMaps.map { composite(panel, opacity: opacity, over: $0) }
    }

    /// The lowest contrast of `ink` on any of `grounds`.
    public static func lowest(_ ink: Int, on grounds: [Int]) -> Double {
        grounds.map { LineBadge.contrastRatio(ink, $0) }.min() ?? 21
    }

    /// The colour for words on a capsule filled with `tint` at `opacity`,
    /// on a veiled `panel` or a solid one: `tint` itself where it reads on
    /// all of them, else a step at a time toward black (light look) or
    /// white (dark) until it does. For a colour that is data, such as an
    /// aircraft's livery; the theme's own have theirs (`Theme.primaryOnTint`).
    public static func ink(onTintOf tint: Int, panel: Int, isDark: Bool, opacity: Double = strongestTint) -> Int {
        let under = (grounds(panel: panel) + [panel]).map { composite(tint, opacity: opacity, over: $0) }
        let end = isDark ? 0xFFFFFF : 0x000000
        for step in 0..<10 {
            let shade = composite(end, opacity: Double(step) / 10, over: tint)
            if lowest(shade, on: under) >= textMinimum { return shade }
        }
        return end
    }
}
