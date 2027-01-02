// Decision 2558 (P1-6): the rules a control keeps for a finger and for larger
// text, apart from the views so that they are tested without a Simulator. The
// Android app's are in its `AccessibleLayoutPolicy.kt`.

public enum AccessibleLayout {
    /// The smallest side of what a finger is asked to hit, in points.
    public static let minimumTouchTarget = MapStageHUD.minimumTouchTarget

    /// How far past a control drawn `length` long its touch area reaches on
    /// each of two opposite sides to be ``minimumTouchTarget`` long, but
    /// never more than `reach`, where a neighbour is closer than that.
    public static func touchOutset(length: Double, reach: Double = .infinity) -> Double {
        min(reach, max(0, (minimumTouchTarget - length) / 2))
    }

    /// The lines an action button's words may take before they are cut
    /// short: two with larger text, as on Android.
    public static func actionLabelLines(isLargeText: Bool) -> Int {
        isLargeText ? 2 : 1
    }
}
