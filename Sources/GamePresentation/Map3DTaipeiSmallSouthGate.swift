import Map3DMeshData

/// Decision 2033: the Small South Gate (重熙門, 小南門) of Taipei's old city
/// wall as it was rebuilt in 1966, in the middle of the roundabout on Aiguo
/// West Road: its stone base with an open round arch through it, a blank
/// tablet over the arch on the south only, white battlements, sixteen red
/// columns and a single hip-and-gable roof of green glazed tile with ridges
/// of old gold, and round it the stone wings and the lawn of its island. It
/// takes the place of decision 457's (``Map3DTaipeiLandmark``). Modelled by
/// the local studio on OpenStreetMap's outline (way 246651384, ODbL), its
/// heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.00` (``encoded``). A
/// registered landmark (decision 895).
enum Map3DTaipeiSmallSouthGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-small-south-gate", map: "taiwan",
        // The middle of the gate and of its round island, the studio's origin.
        latitude: 25.0369095, longitude: 121.5080853,
        // Its island and base go 1.85 m into the ground, level here, which
        // leaves its kerb over the pavements that reach across it from the
        // streets round it (0.26 m): at the studio's 2.00 they covered it.
        sink: 1.85,
        // The materials have their slots' names.
        palette: [Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
                  Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.limestoneWarm, Map3DPalette.trunk,
                  Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.tunnelLining,
                  Map3DPalette.park, Map3DPalette.slateRoofTile],
        floodlit: [1, 2, 7],
        encoded: encoded,
        // 14.22 m over the studio's street, to the tails of the ridge's dragons.
        size: (20.74, 20.74, 16.22),
        // The base map has the roundabout as a wood, and a street's
        // pavement, with its trees, reaches across the island's edge.
        clearsProps: true)
}

extension Map3DTaipeiSmallSouthGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiSmallSouthGateMesh.encoded }
}
