import Map3DMeshData

/// The Rovaniemi Local History Museum at Pöykkölä (Rovaniemen
/// kotiseutumuseo), decision 2492: the old farm on the bank of the Kemijoki,
/// its white main house with the gabled porch, the long red granary and
/// fifteen log buildings round the yard, from the author's studio's model,
/// on the National Land Survey of Finland's Buildings 3D (2022, CC BY 4.0)
/// and OpenStreetMap's outlines (ODbL 1.0); its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DRovaniemiHeritageMuseum {
    static let latitude = 66.47997523192362, longitude = 25.741824367916166

    /// The bank under it, from the water's edge up to the road. The map's
    /// coarse water has the cells west and north of the yard, which would
    /// hold the yard's corners down at the river's 74 m.
    static let ground = Map3DSurveyedGround(id: "fi-landmark-rovaniemi-heritage-museum", latitude: latitude, longitude: longitude, corners: [
        (-65.3, 105.2, 75.24), (-1.3, 105.2, 76.03), (-129.3, 41.2, 74.91), (-65.3, 41.2, 75.73), (-1.3, 41.2, 76.67),
        (62.7, 41.2, 77.47), (-129.3, -22.8, 75.31), (-65.3, -22.8, 76.25), (-1.3, -22.8, 77.27), (62.7, -22.8, 78.11),
        (126.7, -22.8, 78.64), (-65.3, -86.8, 76.82), (-1.3, -86.8, 77.83), (62.7, -86.8, 78.68), (126.7, -86.8, 79.23),
    ], land: [
        (-124, 164), (-60, 164), (-4, 164), (28, 140), (-124, 108), (-60, 108), (-4, 108), (-132, 100),
        (-68, 100), (-132, 44), (-68, 44), (-132, -20), (-68, -20), (-132, -84), (-68, -84),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-heritage-museum", map: "rovaniemi", latitude: latitude, longitude: longitude,
        sink: 4.4,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Its windows, and the main house's white boards lit at night
        // (decision 2242).
        glass: [4], floodlit: [7],
        source: .packed(Map3DRovaniemiHeritageMuseumMesh.self),
        // The line round its seventeen buildings.
        body: [
            (-22.97, -75.02), (30.13, -66.43), (33.31, -64.66), (75.49, -20.14), (78.48, 21.26), (75.46, 25.95),
            (20.76, 67.19), (9.58, 74.98), (9.41, 75.02), (-34.65, 60.19), (-48.27, 41.89), (-63.32, 17.96),
            (-66.45, 12.03), (-77.26, -35.92), (-78.48, -44.28), (-78.48, -44.44), (-78.46, -44.45),
        ],
        size: (156.86, 149.94, 15.17),
        clearsProps: true)
}
