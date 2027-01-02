import Map3DMeshData

/// The Yau Ma Tei Theatre (油麻地戲院) on Waterloo Road, decision 2578, of 1930:
/// a stepped and curved screen with a half-round louvre over a glass canopy
/// and a recessed entrance of two columns, a tall gable behind, and a long
/// pitched roof with eight ventilators along its ridge between buttressed
/// walls, from the author's own model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 446811353, ODbL 1.0; its front from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --pack`: the model's
/// origin is the middle of its footprint already. It is 4 cm from a pavement,
/// so the place keeps every digit.
enum Map3DHKYauMaTeiTheatre {
    static let latitude = 22.31241105955124, longitude = 114.16919495051869

    /// The ground as the map has it, kept so when the tunnels near it are laid
    /// too: they give the cells over them back to the world's whole metres, and
    /// the theatre would sink 0.4 m with Waterloo Road.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-yau-ma-tei-theatre", latitude: latitude, longitude: longitude, corners: [
            (-21.65, 71.37, 5.45), (42.35, 71.37, 6.052), (-21.65, 7.37, 5.535), (42.35, 7.37, 6.26), (-21.65, -56.63, 5.641), (42.35, -56.63, 6.386),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-yau-ma-tei-theatre", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 1.6,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.forestFloor, Map3DPalette.limestoneWarm,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
        ],
        // Its glass doors; the mouldings of its front, the frame of its louvre,
        // its two columns and the cornices along its sides.
        glass: [5], floodlit: [9],
        source: .packed(Map3DHKYauMaTeiTheatreMesh.self),
        replaces: [(-1.85, -1.45)],
        // The red brick house to its east, and the houses over the back lane.
        keeps: [(47.44, -8.49), (19.52, -33.22), (20.22, -37.28), (9.49, -55.66)],
        body: [
            (-13.19, 20.18), (-12, 13.19), (-10.51, 4.74), (-6.75, -16.56), (-6.05, -20.51), (-6.01, -20.72), (-5.74, -21.59),
            (-4.71, -24.18), (-2.72, -23.88), (-0.16, -23.48), (8.68, -21.92), (11.22, -21.42), (13.07, -21.04), (13.18, -17.37),
            (10.96, -4.78), (9.42, 3.95), (7.23, 16.33), (7.18, 16.61), (5.64, 23.51), (2.16, 24.19), (-10.17, 22.02),
        ],
        size: (26.37, 48.37, 14.15),
        clearsProps: true)
}
