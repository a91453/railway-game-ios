import Map3DMeshData

/// Taipei Guest House (臺北賓館), decision 2524: the governor's residence on
/// Ketagalan Boulevard, its arcades and slate mansards, the west dome and the
/// east belvedere, the porch, and behind it the garden terrace, the west wing
/// and the wooden Japanese house, the author's own model. Its outlines and
/// place © OpenStreetMap contributors, ways 1050800283 to 1050800287, ODbL 1.0;
/// its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.0 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaipeiGuestHouse {
    static let latitude = 25.040208138699246, longitude = 121.51666361077156

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-guest-house", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.06,
        palette: [
            Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terrazzo, Map3DPalette.timber,
            Map3DPalette.trunk,
        ],
        glass: [2],
        // The pale stone of its arcades and cornices; its roofs stay dark.
        floodlit: [8],
        source: .packed(Map3DTaipeiGuestHouseMesh.self),
        // The low building against its west side, way 1050800282, within the
        // cells cleared round its outline.
        keeps: [(-45.5, -4.5)],
        body: [
            (5.81, -36.79), (30.66, -36.3), (31.22, -36.02), (33.73, -34.6), (42.59, -4.9), (41.96, -2.15), (39.91, -0.39), (-22.52, 32.95),
            (-36.66, 37), (-36.72, 36.79), (-42.59, 16.34), (-36.69, -11.76), (-2.38, -34.45),
        ],
        size: (85.07, 73.68, 25.5),
        clearsProps: true)
}
