import Map3DMeshData

/// Decision 2026: the South Gate (麗正門, 南門) of Taipei's old city wall as
/// it was rebuilt in 1966, on its island in the middle of Aiguo West Road:
/// its stone base with an open round arch through it, a blank tablet over the
/// arch on the south only, white battlements, sixteen red columns and a
/// single hip-and-gable roof of green glazed tile with ridges of old gold,
/// and round it the stone wings and the lawn of its island. It takes the
/// place of decision 457's (``Map3DTaipeiLandmark``). Modelled by the local
/// studio on OpenStreetMap's outline (way 245993047, ODbL), its heights read
/// from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.00` (``encoded``). A
/// registered landmark (decision 895).
enum Map3DTaipeiSouthGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-south-gate", map: "taiwan",
        // The studio's origin, the middle of the island's outline.
        latitude: 25.0351268, longitude: 121.5150213,
        // The ground is level here. The studio's street is 2.00 m over its
        // lowest foot; the game draws the streets' sidewalks, which reach a
        // little over the island's edges, 0.26 m over the ground
        // (`sidewalkLift`), so it stands 0.15 m higher, its lowest kerb
        // (0.15 m) and its lawn (0.22 m) clear of them.
        sink: 1.85,
        // The materials have their slots' names.
        palette: [Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
                  Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.limestoneWarm, Map3DPalette.trunk,
                  Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.tunnelLining,
                  Map3DPalette.park],
        floodlit: [1, 2, 7],
        encoded: encoded,
        // 15.26 m over the street, to the tails of the ridge's dragons.
        size: (29.06, 17.78, 17.26))
}

extension Map3DTaipeiSouthGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiSouthGateMesh.encoded }
}
