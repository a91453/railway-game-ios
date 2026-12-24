// Decision 1944: a train's follow bar in a narrow upright window. Followed
// from the cab with a run to drive, six buttons stood beside the train's
// name; in a window 375 points wide they took all of its row and the line's
// badge and the name were gone.

/// Where a train's 3D follow bar puts its buttons.
public enum Map3DFollowBarLayout {
    /// A button's side: Apple's smallest target.
    public static let button = 44.0
    /// The room of the Drive button, its words in it.
    static let driveButton = 80.0
    /// Decision 1966: the room of the cab's rail-level button, its words in it.
    static let lowCabButton = 80.0
    /// The bar's margins, both sides, and the space between its parts.
    static let margins = 24.0
    static let spacing = 6.0
    /// The least room the line's badge and the train's name keep: about ten
    /// characters.
    static let leastTitle = 130.0

    /// The narrowest bar whose name keeps ``leastTitle`` beside every button
    /// a train's bar can have: Drive, the cab's look and its rail-level
    /// view, the announcements, the horn, the photo and the stop.
    ///
    /// Of all of them, whichever show now: the bar does not change its rows,
    /// and move under the finger, as the view changes or a run is offered.
    public static let leastSharedWidth = margins + leastTitle + driveButton + lowCabButton + 5 * button + 9 * spacing

    /// Whether the buttons take a row of their own under the name (all of
    /// them still one tap away) rather than stand beside it: in a narrow
    /// upright window. A phone on its side has the width and not the
    /// height. `barWidth` is 0 before the bar has been measured.
    public static func buttonsTakeOwnRow(compactWidth: Bool, compactHeight: Bool, barWidth: Double) -> Bool {
        compactWidth && !compactHeight && barWidth > 0 && barWidth < leastSharedWidth
    }
}
