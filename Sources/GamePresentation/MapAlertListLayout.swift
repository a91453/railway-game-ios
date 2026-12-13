// Decision 1403: the size of the map's alert list (the badge's list,
// decision 510) in narrow windows and at the largest text sizes. Native:
// the reference has no such list.

/// How wide and tall the list under the map's alert badge is, and how
/// many lines a row's words take. Its width was 280 points whatever the
/// window, which on an iPad's narrowest Split View (320 points, less the
/// map's own edge) ran off the right edge; its height counted 44 points a
/// row, which at the largest text sizes, where a row takes two or three
/// lines, cut a lone row in half.
public enum MapAlertListLayout {
    /// The widest the list is, as before.
    public static let maximumWidth = 280.0
    /// The narrowest it goes before it stops shrinking.
    public static let minimumWidth = 160.0
    /// The badge's and the list's distance from the map's clear edge.
    public static let margin = 8.0
    /// A row's height at ordinary text sizes (one line, touched over 44).
    public static let rowHeight = 44.0
    /// Rows shown before the list scrolls.
    public static let visibleRows = 5
    /// The list's padding above and below its rows.
    public static let verticalPadding = 8.0

    /// The list's width: 280 points, or what the window leaves between the
    /// map's insets and a margin on each side, never below
    /// ``minimumWidth``.
    public static func width(viewportWidth: Double, leadingInset: Double, trailingInset: Double) -> Double {
        let available = viewportWidth - leadingInset - trailingInset - 2 * margin
        return max(minimumWidth, min(maximumWidth, available))
    }

    /// The list's height: its rows as measured (`measured`, before the
    /// first measure 44 points a row), but at most five ordinary rows and
    /// what the window leaves under the badge, never below one row.
    public static func height(rows: Int, measured: Double?, availableHeight: Double) -> Double {
        let estimate = Double(max(1, rows)) * rowHeight + verticalPadding
        let content = measured.map { $0 > 0 ? $0 : estimate } ?? estimate
        let fiveRows = Double(visibleRows) * rowHeight + verticalPadding
        let cap = max(rowHeight + verticalPadding, min(fiveRows, availableHeight))
        return min(content, cap)
    }

    /// How many lines a row's words may take: one at ordinary sizes, as
    /// before; three at the accessibility sizes, so a station's name is
    /// not cut.
    public static func rowLineLimit(accessibilitySize: Bool) -> Int {
        accessibilitySize ? 3 : 1
    }
}
