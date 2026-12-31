import Foundation

// Decision 2515: landmarks that touch one another. The map is a metre to the
// metre only at the latitude its game began at (``RealWorldFrame``): on the
// whole of Taiwan's, laid round 23.6° north, what stands 300 m apart in
// Taichung is laid 301.4 m apart, and a bridge drawn at its own size would
// stop that short of the hall it comes onto. So the members of such a group
// are laid from one of them, as far from it as they really are, each still at
// its own coordinates everywhere else.

enum Map3DLandmarkGroups {
    /// The landmark each member is laid from, by the member's id.
    static let laidFrom: [String: Map3DLandmarkRegistration] = [
        Map3DTaichungConventionCenter.registration.id: Map3DShuinanSkybridge.registration,
        Map3DShuinanTransitHub.registration.id: Map3DShuinanSkybridge.registration,
    ]

    /// The buildings with streets on their own floors, which the map has as
    /// bridges: the transit hub's bus ramps on its first and second decks.
    /// Those over their plan are left out, as under a landmark bridge
    /// (``Map3DScene/Builder/landmarkDecks(frame:)``); drawn, they came out
    /// through its walls and its roof.
    static let carriesRoads: Set<String> = [Map3DShuinanTransitHub.registration.id]
}

extension RealWorldFrame {
    /// Where the landmark `id` at `latitude` and `longitude` is laid: at its
    /// coordinates, or, of a group (``Map3DLandmarkGroups``), its real
    /// distance from the one it is laid from.
    func worldPosition(ofLandmark id: String, latitude: Double, longitude: Double) -> (x: Double, y: Double) {
        let own = worldPosition(latitude: latitude, longitude: longitude)
        guard let first = Map3DLandmarkGroups.laidFrom[id] else { return own }
        let from = worldPosition(latitude: first.latitude, longitude: first.longitude)
        let metre = cos(first.latitude * .pi / 180) / cos(anchor.latitudeDegrees * .pi / 180)
        return (from.x + (own.x - from.x) * metre, from.y + (own.y - from.y) * metre)
    }
}
