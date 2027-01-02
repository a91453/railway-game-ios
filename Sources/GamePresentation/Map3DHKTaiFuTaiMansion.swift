import Map3DMeshData

/// Tai Fu Tai Mansion (大夫第) in San Tin, decision 2589, of 1865: a scholar's
/// house of grey brick, two halls across a court with side chambers, its
/// entrance set back between walls on granite footings, painted friezes under
/// the eaves and raised ends on its ridges, from the author's own model, its
/// shape checked against the Lands Department's 3D Visualisation Map. Its
/// outline © OpenStreetMap contributors, way 260760041, ODbL 1.0; its front
/// from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.4 --pack`: the model's
/// origin is the middle of its footprint already, within 11 cm.
enum Map3DHKTaiFuTaiMansion {
    static let latitude = 22.499657787153833, longitude = 114.0764355980237

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tai-fu-tai-mansion", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 0.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.playerRim, Map3DPalette.portal, Map3DPalette.rail,
            Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.trainRed,
            Map3DPalette.trunk,
        ],
        // It has no glass: the sky blue is paint on its ridges and friezes. Lit
        // are the granite of its front and door frames and the walls' copings.
        glass: [], floodlit: [3],
        source: .packed(Map3DHKTaiFuTaiMansionMesh.self),
        replaces: [(-4.64, -3.04)],
        // The low house behind it, 3.6 m from its back wall.
        keeps: [(-4.91, -18.72)],
        body: [
            (8.19, -11.99), (-7.74, -11.13), (-9.14, -10.87), (-14.82, -5.14), (-12.1, 9.63), (-11.96, 10.37),
            (-11.64, 11.69), (-11.47, 11.78), (11.52, 7.43), (14.83, 6.41), (14.7, 5.74),
        ],
        size: (29.65, 23.77, 9.04),
        clearsProps: true)
}
