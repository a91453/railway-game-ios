import Map3DMeshData

/// The Kowloon Union Church (九龍佑寧堂) on Jordan Road, decision 2550, of 1931: a
/// square tower of red brick with battlements over a pointed doorway of
/// granite, a nave under a Chinese tiled roof between two stone-capped gables,
/// a round apse and a low wing along the street, from the author's own
/// model, its shape checked against the Lands Department's 3D Visualisation
/// Map. Its outline © OpenStreetMap contributors, way 457404733, ODbL 1.0; its
/// fronts from photographs. No writing or cross is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --pack`: the model's
/// origin is the middle of its footprint already. Its east wing is 4 cm from
/// the white hall beside it, so the place keeps every digit.
enum Map3DHKKowloonUnionChurch {
    static let latitude = 22.305559019823026, longitude = 114.17264452401048

    /// The ground as the map has it, kept so when the tunnels near it are laid
    /// too: they give the cells over them back to the world's whole metres, and
    /// the church would rise 1.9 m with Jordan Road.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-kowloon-union-church", latitude: latitude, longitude: longitude, corners: [
            (-56.8, 65.88, 9.514), (7.2, 65.88, 10.499), (71.2, 65.88, 11.365),
            (-56.8, 1.88, 10.154), (7.2, 1.88, 10.855), (71.2, 1.88, 11.402),
            (-56.8, -62.12, 10.982), (7.2, -62.12, 11.389), (71.2, -62.12, 11.561),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kowloon-union-church", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 0.85,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.portal, Map3DPalette.slateRoofTile, Map3DPalette.timberSiding,
        ],
        glass: [6],
        source: .packed(Map3DHKKowloonUnionChurchMesh.self),
        replaces: [(-5.8, -0.92)],
        // The white hall to its east and the tower to its south-west.
        keeps: [(15.9, 10.88), (-14.09, -24.27)],
        body: [
            (-5.32, -15.43), (-10.13, -15.32), (-11.53, -11.94), (-15.94, -1.12), (-15.02, 2.46), (-14.56, 2.89),
            (-2.57, 11.66), (-0.68, 12.97), (3.48, 15.35), (13.81, 2.93), (14, 2.64), (15.95, -0.54),
        ],
        size: (31.89, 30.78, 16),
        clearsProps: true)
}
