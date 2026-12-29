import Map3DMeshData

/// The Blue House cluster (藍屋建築群) in Wan Chai, decision 2396: the four
/// storeys of the Blue House on Stone Nullah Lane with its long balconies,
/// the Yellow House and the Orange House round the yard behind, and the
/// bridge and lift tower that join them, from the author's studio's model,
/// its shape checked against the Lands Department's 3D Visualisation Map.
/// Its outlines © OpenStreetMap contributors, ODbL 1.0. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DHKBlueHouse {
    static let latitude = 22.273859474729345, longitude = 114.17425079912475

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-blue-house-wanchai", map: "hongkong", latitude: latitude, longitude: longitude,
        // Its foot 6.94 m over the datum whatever the ground at its middle: the
        // studio's 0, 3 m over its foot, is the surveyed foot of its lift
        // tower, 9.94 m.
        baseHeight: 13, sink: 6.06,
        palette: [
            Map3DPalette.canopy, Map3DPalette.playerRoof, Map3DPalette.terracottaTile, Map3DPalette.paved, Map3DPalette.playerRim,
            Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.steel, Map3DPalette.patinaGreen, Map3DPalette.timber,
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.cityRoof, Map3DPalette.rail, Map3DPalette.ground,
            Map3DPalette.slatGold,
        ],
        // Its windows, and the blue, yellow and orange walls lit at night
        // (decision 2242).
        glass: [6], floodlit: [0, 1, 2],
        source: .packed(Map3DHKBlueHouseMesh.self),
        // The house behind it on King Sing Street.
        keeps: [(-10.1, -19.8)],
        size: (43.88, 29.58, 22.06),
        clearsProps: true)

    /// The 64 m corners round it, in whole metres, fitted to the surveyed
    /// levels of the streets (``StreetLevelGrid``) and of the ground at its
    /// walls: the height file's coarse grid smears the hill to the south over
    /// it, 7 to 9 m over its streets.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-94.2, 73, 4), (-30.2, 73, 7), (33.8, 73, 10), (97.8, 73, 11),
            (-94.2, 9, 26), (-30.2, 9, 10), (33.8, 9, 10), (97.8, 9, 17),
            (-94.2, -55, 35), (-30.2, -55, 10), (33.8, -55, 13), (97.8, -55, 23),
        ])
}
