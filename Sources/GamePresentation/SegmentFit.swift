// Decision 2572: a segmented picker cuts a label that is wider than its
// segment ("Inc…"), and draws it small whatever text size the player chose.
// As the Android app's `AlongSegmentedControl` (decision 2564), choices that
// do not fit side by side go one under the other.

/// Whether a few choices fit side by side in a segmented picker, whose
/// segments are all alike.
public enum SegmentFit {
    /// The words' room inside a segment, each side.
    public static let padding: Double = 8

    public enum Arrangement: Equatable, Sendable {
        /// The system's segmented picker.
        case row
        /// A row for each choice, its words on as many lines as they need.
        case stacked
    }

    /// `labels` are the words' widths as the segmented picker draws them,
    /// `available` the picker's width (`0` before it is measured, when it is
    /// drawn as a row). At the accessibility text sizes always stacked: only
    /// there do the words grow with the player's text.
    public static func arrange(labels: [Double], available: Double, isAccessibilitySize: Bool) -> Arrangement {
        guard !labels.isEmpty else { return .row }
        if isAccessibilitySize { return .stacked }
        guard available > 0 else { return .row }
        let segment = available / Double(labels.count)
        return labels.allSatisfy { $0 + 2 * padding <= segment } ? .row : .stacked
    }
}
