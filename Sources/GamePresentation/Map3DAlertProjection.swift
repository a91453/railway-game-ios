import Foundation
import GameCore

/// Playable 3D (Step 1): projects ``MapMarks/Bubble`` alerts into 3D screen
/// space, combining the old 3D city's world-anchored status bubbles with the
/// new version's ``MapClutter`` urgency grouping and overflow badge.
public enum Map3DAlertProjection {
    /// A world-anchored alert ready to be projected each camera frame.
    public struct Anchor: Equatable, Sendable {
        public let bubble: MapMarks.Bubble
        public let position: Map3DPoint

        public init(bubble: MapMarks.Bubble, position: Map3DPoint) {
            self.bubble = bubble
            self.position = position
        }
    }

    /// One alert bubble placed on the 3D viewport, plus how many extra alerts
    /// share the same station/place (`more`).
    public struct Placed: Equatable, Sendable, Identifiable {
        public let bubble: MapMarks.Bubble
        public let more: Int
        public let x: Float
        public let y: Float
        public let distanceMetres: Float

        public var id: MapAlert.ID { bubble.alert.id }

        public init(bubble: MapMarks.Bubble, more: Int, x: Float, y: Float, distanceMetres: Float) {
            self.bubble = bubble
            self.more = more
            self.x = x
            self.y = y
            self.distanceMetres = distanceMetres
        }
    }

    /// Result of projecting alerts for a single camera frame: on-map bubbles
    /// capped for clarity plus folded overflow bubbles behind the corner badge.
    public struct Layout: Equatable, Sendable {
        public let onMap: [Placed]
        public let folded: [MapMarks.Bubble]

        public static let empty = Layout(onMap: [], folded: [])

        public init(onMap: [Placed], folded: [MapMarks.Bubble]) {
            self.onMap = onMap
            self.folded = folded
        }
    }

    /// How high above the ground/rail surface a 3D alert bubble floats, metres.
    public static let liftMetres: Float = 26
    /// Maximum distance from the camera eye for an alert to float over its 3D
    /// world position; farther alerts fold cleanly into the corner badge.
    public static let maxDistanceMetres: Float = 4_500
    /// Maximum simultaneous floating bubbles in 3D to keep the railway clear.
    public static let maxOnMap = 4

    /// Builds 3D world anchors for `bubbles` using `space` and `ground`.
    public static func anchors(
        for bubbles: [MapMarks.Bubble],
        space: Map3DPick.Space,
        ground: Map3DPick.Ground
    ) -> [Anchor] {
        bubbles.map { bubble in
            let flat = space.point(WorldCoordinate(x: bubble.alert.location.x, y: bubble.alert.location.y))
            let y = ground(flat.x, flat.z) + liftMetres
            return Anchor(bubble: bubble, position: Map3DPoint(flat.x, y, flat.z))
        }
    }

    /// Projects `anchors` through `camera`, grouping alerts at the same place
    /// via ``MapClutter/arrange(_:markedSights:limit:)`` so urgent nearby alerts
    /// float cleanly on screen and everything else folds into the corner badge.
    public static func layout(
        anchors: [Anchor],
        camera: Map3DCamera,
        clearTop: Float = 84,
        clearBottom: Float = 84,
        clearLeading: Float = 24,
        clearTrailing: Float = 24,
        maxDistance: Float = maxDistanceMetres,
        limit: Int = maxOnMap
    ) -> Layout {
        guard !anchors.isEmpty, camera.viewport.width > 0, camera.viewport.height > 0 else {
            return .empty
        }
        let matrix = camera.viewProjection
        let eye = camera.eye
        let minX = clearLeading
        let maxX = camera.viewport.width - clearTrailing
        let minY = clearTop
        let maxY = camera.viewport.height - clearBottom

        // First collect all on-screen nearby anchors and off-screen anchors separately.
        var visibleByID: [MapAlert.ID: (x: Float, y: Float, dist: Float)] = [:]
        var visibleBubbles: [MapMarks.Bubble] = []
        var offscreenBubbles: [MapMarks.Bubble] = []

        for anchor in anchors {
            let delta = anchor.position - eye
            let dist = delta.length
            if dist <= maxDistance,
               let pt = camera.screenPoint(of: anchor.position, through: matrix),
               pt.x >= minX, pt.x <= maxX, pt.y >= minY, pt.y <= maxY {
                visibleByID[anchor.bubble.alert.id] = (pt.x.rounded(), pt.y.rounded(), dist)
                visibleBubbles.append(anchor.bubble)
            } else {
                offscreenBubbles.append(anchor.bubble)
            }
        }

        let arrangedVisible = MapClutter.arrange(visibleBubbles, markedSights: [], limit: limit)
        let onMap: [Placed] = arrangedVisible.onMap.compactMap { group in
            guard let pos = visibleByID[group.top.alert.id] else { return nil }
            return Placed(bubble: group.top, more: group.more, x: pos.x, y: pos.y, distanceMetres: pos.dist)
        }

        // Combine overflow from on-screen groups + off-screen alerts, urgency-sorted.
        let foldedRaw = arrangedVisible.folded + offscreenBubbles
        let folded = foldedRaw.enumerated()
            .sorted { (MapClutter.urgency($0.element.alert.kind), $0.offset) < (MapClutter.urgency($1.element.alert.kind), $1.offset) }
            .map(\.element)

        return Layout(onMap: onMap, folded: folded)
    }
}
