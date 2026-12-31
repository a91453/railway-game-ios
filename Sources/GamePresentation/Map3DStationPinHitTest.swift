/// Decision 1946: which of the 3D map's station pins (``Map3DTransitMarks``:
/// stations, bus stops, piers and cable car stations) a finger means. All in
/// screen points, the unit the pins are laid out in.
///
/// A pin is touched over at least 44 by 44 points, and pins stand as little
/// as ``Map3DTransitMarks/minSeparationPoints`` apart, so close pins' touch
/// areas overlap. There the pin drawn nearest the finger is meant, not the
/// one that happens to be drawn last. A tap beyond every pin's touch area is
/// no pin's: it goes to the map under them.
public enum Map3DStationPinHitTest {
    /// How far a pin is touched from its middle on each side, where it is not
    /// drawn larger: half of Apple's smallest target, 44 points. No more: a
    /// touch here is kept from the trains and buildings under the pins.
    public static let reach: Double = 22

    /// How high a pin is drawn, and how wide one without its name is.
    public static let drawnHeight: Double = 24
    /// The narrowest a pin with its name is drawn: its icon and one letter.
    public static let leastNamedWidth: Double = 36

    /// The least a pin is drawn, for its button's touch area.
    public static func leastDrawnWidth(named: Bool) -> Double {
        named ? leastNamedWidth : drawnHeight
    }

    /// A pin as drawn: the middle of its bottom edge stands at its foot.
    public struct Body: Equatable, Sendable, Identifiable {
        public let id: String
        public let minX: Double
        public let minY: Double
        public let maxX: Double
        public let maxY: Double

        public init(id: String, footX: Double, footY: Double, width: Double, height: Double) {
            self.id = id
            minX = footX - width / 2
            maxX = footX + width / 2
            minY = footY - height
            maxY = footY
        }

        /// Whether a finger at the point touches it: on it, or within
        /// `reach` of its middle both ways.
        public func isTouched(atX x: Double, y: Double, reach: Double = Map3DStationPinHitTest.reach) -> Bool {
            abs(x - (minX + maxX) / 2) <= max(reach, (maxX - minX) / 2)
                && abs(y - (minY + maxY) / 2) <= max(reach, (maxY - minY) / 2)
        }

        /// The square of how far the point is from it, 0 on it.
        func distanceSquared(toX x: Double, y: Double) -> Double {
            let dx = max(minX - x, 0, x - maxX)
            let dy = max(minY - y, 0, y - maxY)
            return dx * dx + dy * dy
        }
    }

    /// The pin a finger at the point means: of those it touches, the one
    /// drawn nearest it. Where it is on two at once, the later in `pins`,
    /// which is drawn over the other and so is the one seen there. `nil`
    /// beyond every pin's reach, however near the nearest is.
    public static func pin(atX x: Double, y: Double, among pins: [Body], reach: Double = Map3DStationPinHitTest.reach) -> String? {
        var best: (id: String, distance: Double)?
        for pin in pins where pin.isTouched(atX: x, y: y, reach: reach) {
            let distance = pin.distanceSquared(toX: x, y: y)
            if let nearest = best, distance > nearest.distance { continue }
            best = (pin.id, distance)
        }
        return best?.id
    }
}
