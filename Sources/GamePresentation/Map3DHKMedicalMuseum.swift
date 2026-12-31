import Map3DMeshData

/// The Hong Kong Museum of Medical Sciences (香港醫學博物館) on Caine Lane in
/// Mid-Levels, decision 2519: the Bacteriological Institute of 1906, red
/// brick with curved gables, open arcades at its corners and a tiled roof
/// with two dormers, from the author's studio's model, its shape checked
/// against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, way 319658129, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.2 --wide-roofs-as
/// limestoneWarm:terrazzo:3 --pack`: the studio's origin is the middle of its
/// footprint already.
enum Map3DHKMedicalMuseum {
    static let latitude = 22.283459233753884, longitude = 114.1486214854213

    /// The terrace it stands on, level, 55.16 m over the datum: the map's own
    /// ground runs 10 m up from its front to its back and covers the steps to
    /// its door. The Island line is in its tunnel 430 m off.
    static let ground = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-medical-museum", latitude: latitude, longitude: longitude, corners: [])
        ground.level = (55.16, [
            (-14.68, 2.16), (3.24, -14.48), (14.81, -2.02), (-3.11, 14.62),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-medical-museum", map: "hongkong", latitude: latitude, longitude: longitude,
        // The studio's 0 is 49.11 m over the datum, 6.05 m under the ground.
        sink: 9.25,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.redBrick, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo,
        ],
        // Its windows, and its stone bands, gables and arches; the flat roofs
        // behind the gables stay dark (``Map3DPalette/terrazzo``).
        glass: [4], floodlit: [3],
        source: .packed(Map3DHKMedicalMuseumMesh.self),
        // Itself: its corners' mean is 4.6 m off its middle.
        replaces: [(-2.53, -3.79)],
        body: [
            (4.31, -13), (5.12, -12.31), (5.64, -11.75), (6.16, -11.19), (12.6, -4.14), (13.28, -3.34),
            (11.58, -0.61), (11.51, -0.52), (2.68, 8.98), (2.64, 9.02), (-0.65, 12.08), (-0.79, 12.2),
            (-4.31, 13), (-5.12, 12.31), (-5.61, 11.87), (-5.75, 11.72), (-7.57, 9.76), (-10.56, 6.54),
            (-12.25, 4.72), (-12.66, 4.19), (-13.28, 3.34), (-6.44, -4.97), (-4.48, -6.79),
        ],
        size: (26.56, 26.00, 22.61),
        clearsProps: true)
}
