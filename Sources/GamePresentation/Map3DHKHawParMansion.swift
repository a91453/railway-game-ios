import Map3DMeshData

/// Haw Par Mansion (虎豹別墅) on Tai Hang Road, decision 2545, of 1935: two
/// flights of stairs up to a half-round terrace, a veranda of red columns
/// before a brick front, a six-sided corner tower and a square one under two
/// tiers of green eaves, and six columns and three chimneys on its roof, from
/// the author's studio's model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 671185103, ODbL 1.0; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.85 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DHKHawParMansion {
    static let latitude = 22.275336934687978, longitude = 114.19536026327975

    /// The garden terrace it stands on, 59.61 m over the datum as surveyed:
    /// the height file has the towers behind it in it, 15 to 40 m over that.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-haw-par-mansion", latitude: latitude, longitude: longitude, corners: [])
        ground.level = (59.61, [
            (-8.68, -21.03), (22.09, -6.72), (23.79, -4.42), (24.67, 1.83), (23.74, 4.45), (10.9, 16.32), (10.33, 16.74), (4.15, 20.21),
            (3.21, 20.54), (-0.81, 21.26), (-3.27, 20.6), (-17.25, 8.83), (-17.62, 8.47), (-23.99, 0.88), (-24.69, -0.9), (-24.17, -2.74),
            (-22.94, -4.54), (-17.99, -11.83), (-12.43, -20), (-10.75, -21.2),
        ])
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-haw-par-mansion", map: "hongkong", latitude: latitude, longitude: longitude,
        baseHeight: 59.48, sink: 0.78,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.plaza, Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile,
        ],
        glass: [4], floodlit: [9],
        source: .packed(Map3DHKHawParMansionMesh.self),
        // The flats' podium at its south-west corner.
        keeps: [(-25.61, -14.98)],
        body: [
            (-9.95, -18.32), (20.83, -4.01), (21.71, 2.25), (8.87, 14.13), (2.68, 17.6), (-1.34, 18.32), (-15.33, 6.55), (-21.7, -1.05),
            (-20.47, -2.86), (-15.51, -10.15),
        ],
        size: (43.39, 36.62, 26.76),
        clearsProps: true)
}
