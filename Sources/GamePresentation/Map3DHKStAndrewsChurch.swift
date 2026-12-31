import Map3DMeshData

/// St Andrew's Church (聖安德烈堂) on Nathan Road, Hong Kong, decision 2492,
/// of 1906: red brick with white bands and copings, the square tower at its
/// south-west corner, the four tall lights of its west window and the green
/// roofs of nave and transepts, from the author's studio's model. Its outline
/// © OpenStreetMap contributors, way 692802846, ODbL 1.0; its heights and
/// proportions checked against the 3D Visualisation Map, Lands Department,
/// Government of the Hong Kong SAR; its fronts from photographs. No writing
/// or emblem is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.86 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DHKStAndrewsChurch {
    static let latitude = 22.30211949369266, longitude = 114.17251216752265

    /// The 64 m corners under it, as the map levels them with no track by.
    /// They stay with the lines of Tsim Sha Tsui in their tunnels round it:
    /// the ground of the tunnels' cells, the world's own, would be 1.7 m
    /// lower at its west end and 2.8 m higher at its east.
    static let ground = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-st-andrews-church", latitude: latitude, longitude: longitude, corners: [
            (-43.17, 64.63, 17.99), (20.83, 64.63, 18.66), (-43.17, 0.63, 19.78), (20.83, 0.63, 22), (-43.17, -63.37, 20.54), (20.83, -63.37, 21),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-st-andrews-church", map: OverseasMap.hongKong.packFolder, latitude: latitude, longitude: longitude,
        // The studio's 0 is the low side of its hillside, 3.1 m under the
        // ground at its middle.
        sink: 4.96,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.redBrick,
            Map3DPalette.slateRoofTile, Map3DPalette.timber,
        ],
        // Its windows, and its white stone lit at night (decision 2242); not
        // the brick.
        glass: [4], floodlit: [6],
        source: .packed(Map3DHKStAndrewsChurchMesh.self),
        size: (29.79, 19.53, 19.54),
        clearsProps: true)
}
