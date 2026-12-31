/// Decision 1942: how the real-world map picker shares an upright window
/// between its map and its list of places. While the player searches, the
/// keyboard takes the lower half of a phone, so the map gives way to the
/// matches; once a place is chosen it takes its half back.
public enum RealWorldPickerLayout {
    /// The map's share of the height while the player looks at the map.
    public static let browsingShare = 0.5
    /// The map's share while a search is open.
    public static let searchingShare = 0.26
    /// The least and the most the map takes while a search is open, in
    /// points: the "+" and the square stay readable, and a tall iPad's map
    /// does not push the matches down.
    public static let searchingHeights: ClosedRange<Double> = 120...200

    /// Whether the map and the list stand side by side. `width` and
    /// `height` are the window's without the keyboard: what the keyboard
    /// leaves of an upright phone is wider than it is tall.
    public static func isSideBySide(width: Double, height: Double) -> Bool {
        width > height
    }

    /// The map's height over the list, in whole points, in the
    /// `containerHeight` the keyboard leaves. Never more than half of it,
    /// however little there is.
    public static func portraitPreviewHeight(containerHeight: Double, isSearching: Bool) -> Double {
        guard containerHeight.isFinite, containerHeight > 0 else { return 0 }
        let half = (containerHeight * browsingShare).rounded()
        guard isSearching else { return half }
        let share = (containerHeight * searchingShare).rounded()
        return min(half, min(max(share, searchingHeights.lowerBound), searchingHeights.upperBound))
    }
}
