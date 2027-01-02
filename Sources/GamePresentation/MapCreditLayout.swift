// Decision 2572: a real-world map's credit ("© OpenStreetMap · …") is never
// under the controls. The dock and the other controls stand on a band kept
// for it along the map's bottom, which fits two lines at the usual text
// size; at the larger sizes the words needed three, and the dock lay over
// the first. Apple's map put it in the middle of the whole view, also where
// a phone's tools column had moved the legal link toward it.

/// Where the map's credit goes in the band along the bottom, in points.
public enum MapCreditLayout {
    /// The band's height, which the map's controls stand on.
    public static let band: Double = 30
    /// The smallest the words are drawn to fit.
    public static let smallestFont: Double = 9
    /// Between the credit and the map maker's own marks.
    public static let gap: Double = 6

    /// The size to draw the words at: the player's (`preferred`) where they
    /// fit the band, else half a point less at a time until they do, never
    /// under ``smallestFont``. The words are never cut, the licences ask
    /// for them whole. `height` measures them at a size.
    public static func fontSize(preferred: Double, height: (Double) -> Double) -> Double {
        var size = preferred
        while size > smallestFont, height(size) > band {
            size = max(smallestFont, size - 0.5)
        }
        return size
    }

    /// The room along the band between the marks at its two ends (Apple's
    /// logo and its legal link): `marks` are their leading and trailing
    /// edges in a view `width` wide, whose band runs from `leading` to
    /// `trailing` in from its sides.
    public static func lane(width: Double, leading: Double, trailing: Double, marks: [ClosedRange<Double>]) -> ClosedRange<Double> {
        let first = leading, last = max(leading, width - trailing)
        let middle = (first + last) / 2
        let from = marks.filter { ($0.lowerBound + $0.upperBound) / 2 < middle }.map { $0.upperBound + gap }.max() ?? first
        let to = marks.filter { ($0.lowerBound + $0.upperBound) / 2 >= middle }.map { $0.lowerBound - gap }.min() ?? last
        let start = max(first, from)
        return start...max(start, min(last, to))
    }
}
