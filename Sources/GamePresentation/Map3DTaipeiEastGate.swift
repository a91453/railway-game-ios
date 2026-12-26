import Map3DMeshData

/// Decision 2010: the East Gate (景福門, 東門) of Taipei's old city wall as it
/// was rebuilt in 1966, in the middle of the roundabout before the
/// Presidential Office: its stone base with an open round arch through it, a
/// blank tablet over the arch on the east only, white battlements, sixteen
/// red columns and a single hip-and-gable roof of green glazed tile with
/// ridges of old gold, and round it the stone wings and the lawn of its
/// island. It takes the place of decision 457's (``Map3DTaipeiLandmark``).
/// Modelled by the local studio on OpenStreetMap's outlines (ways 209580573
/// and 1298790522, ODbL), its heights read from photographs, and written here
/// by `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.50 --centre`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DTaipeiEastGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-east-gate", map: "taiwan",
        // The studio's origin, the middle of the gate, is 25.0390239,
        // 121.5176771; the footprint's middle, its island's, 1.30 m east
        // and 0.87 m south of it.
        latitude: 25.03901608, longitude: 121.51768999,
        // Its island and base go 1.50 m into the ground, which is level here.
        sink: 1.50,
        // The materials have their slots' names.
        palette: [Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
                  Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.limestoneWarm, Map3DPalette.trunk,
                  Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.tunnelLining,
                  Map3DPalette.park],
        floodlit: [1, 2, 7],
        encoded: encoded,
        // 15.54 m over the street, to the tails of the ridge's dragons.
        size: (29.40, 29.25, 17.04))
}

extension Map3DTaipeiEastGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiEastGateMesh.encoded }
}
