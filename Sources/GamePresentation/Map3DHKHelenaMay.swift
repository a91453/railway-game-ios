import Map3DMeshData

/// The Helena May (梅夫人婦女會主樓) on Garden Road in Central, decision 2533,
/// of 1916: a pale front of five arches below and five shallower ones above
/// between two wings, a curved gable over its door and an open porch at its
/// north-west corner, from the author's studio's model, its shape checked
/// against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, way 116915359, ODbL 1.0; its front from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.56 --pack`: the studio's
/// origin is the middle of its footprint already, within 6 cm.
enum Map3DHKHelenaMay {
    static let latitude = 22.277479474379078, longitude = 114.15846946013225

    /// The ground under it, 40.43 m over the datum as surveyed, and the
    /// hillside to its west and south no lower than it must be: a level
    /// under the whole house took Garden Road beside it down 14.6 m and the
    /// flyover behind it 17.3 m; so they go down 7.0 and 7.7 m. What of the
    /// hillside is over its floors is cut away (``terrace``).
    static let ground = Map3DSurveyedGround(id: "hk-landmark-helena-may", latitude: latitude, longitude: longitude, corners: [
        (-69.42, 54.28, 48), (-5.42, 54.28, 40.43),
        (-69.42, -9.72, 48), (-5.42, -9.72, 40.43), (58.58, -9.72, 40.43),
        (-5.42, -73.72, 51), (58.58, -73.72, 51),
    ])

    /// The yard round its west wing, cut into the hillside: its edge 1.5 m
    /// off the walls, and under the house to the east.
    private static let terrace = Map3DLandmarkTerrace([
        (-17.3, -16, 5.4), (-8.5, -15.7, 5.4), (-7, -13.3, 5.4), (-5, -9, 5.4), (-5, 5, 5.4), (-7.5, 8.2, 5.4),
        (-9, 10.1, 5.4), (-16.6, 8.3, 5.4), (-19.3, 6.9, 5.4), (-20.2, 2.7, 5.4), (-18.4, -10.5, 5.4),
    ], open: [5, 6], surface: .stone)

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-helena-may", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 5.4,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terrazzo,
        ],
        // Its windows, and the stone round its arches, its sills and bands.
        glass: [4], floodlit: [3],
        source: .packed(Map3DHKHelenaMayMesh.self),
        // The house behind it, along the flyover.
        keeps: [(20.69, -8.42)],
        body: [
            (-15.15, -14.31), (-16.33, -12.06), (-16.76, -10.25), (-18.57, 2.5), (-17.68, 5.74), (-15.78, 6.68), (9.41, 12.76),
            (15.74, 14.24), (15.82, 14.22), (17.45, 11.8), (18.27, 8.31), (18.48, 2.84), (18.44, 0.49), (16.22, -10.75),
            (10.74, -12.03), (-8.95, -14.13),
        ],
        size: (37.05, 28.55, 22.49),
        terraces: [terrace],
        clearsProps: true)
}
