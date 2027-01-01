import Map3DMeshData

/// St Mary's Church (聖馬利亞堂) on Tai Hang Road in Causeway Bay, decision
/// 2533, of 1937: a church under four tiers of green tiled eaves turned up at
/// their corners, its porch of four red columns over stone stairs, its rear
/// gable of red brick with a round window, from the author's studio's model,
/// its shape checked against the Lands Department's 3D Visualisation Map. Its
/// outline © OpenStreetMap contributors, way 182195247, ODbL 1.0; its fronts
/// from photographs. No writing or symbol is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.65 --pack`: the studio's
/// origin is the middle of its footprint already, within 10 cm.
enum Map3DHKStMarysChurch {
    static let latitude = 22.278488143331153, longitude = 114.18873401398874

    /// The ground under it, 12 m over the datum, sloping on past it as the
    /// hill does: a level under it all took the school behind it down 9.3 m
    /// at its near corner, this 4.8.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-st-marys-church", latitude: latitude, longitude: longitude, corners: [
        (-49.27, 70.06, 10), (14.73, 70.06, 10.5),
        (-49.27, 6.06, 12), (14.73, 6.06, 12),
        (14.73, -57.94, 12), (78.73, -57.94, 17),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-st-marys-church", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 0.65,
        palette: [
            Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile,
            Map3DPalette.paneSky, Map3DPalette.timber, Map3DPalette.trainRed, Map3DPalette.arcade,
        ],
        // Its round window and doors, and the pale walls under its eaves.
        glass: [5], floodlit: [2],
        source: .packed(Map3DHKStMarysChurchMesh.self),
        // Itself: its corners' mean is 10.4 m off its middle.
        replaces: [(10.08, -2.49)],
        body: [
            (6.36, -12.74), (10.98, -12.72), (15.09, -8.68), (15.58, -7.92), (16.11, -6.88), (16.87, -5.23), (17.14, -4.26),
            (16.59, -0.46), (15.2, 2.79), (13.14, 4.15), (11.84, 4.75), (-5.9, 12.71), (-14.88, 10.58), (-15.09, 10.39),
            (-17.32, 5.55), (-17.31, 5.31), (-13.03, -2.45), (4.82, -12.09), (6.03, -12.65),
        ],
        size: (34.36, 25.34, 20.32),
        clearsProps: true)
}
