import Map3DMeshData

/// The former Taichung City Office (臺中市役所, 1911) at Minquan and Shifu
/// Roads, across from the prefectural hall, decision 2604: the white porch of
/// four Ionic columns on the corner under a dark copper dome with four
/// dormers, and its long wings of red brick in white bands under a dark
/// mansard roof, the author's own model. Its outline and place ©
/// OpenStreetMap contributors, way 569913342, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaichungShiyakusho {
    static let latitude = 24.1382948, longitude = 120.679024

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-shiyakusho", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.88,
        palette: [
            Map3DPalette.paved, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.trunk, Map3DPalette.playerRim,
        ],
        // Its windows; lit at night (decision 2242), the white plaster of the
        // porch, the bands and the drum of the dome.
        glass: [7], floodlit: [0],
        source: .packed(Map3DTaichungShiyakushoMesh.self),
        replaces: [(1.17, -0.86)],
        // The single-storey house behind it.
        keeps: [(5.99, -7.5)],
        body: [
            (-14.74, -8.89), (-6.79, -16.84), (11.74, -0.17), (14.74, 2.83), (14.74, 10.99), (12.28, 16.84),
            (2.32, 16.84),
        ],
        size: (29.48, 33.68, 17.97),
        clearsProps: true)
}
