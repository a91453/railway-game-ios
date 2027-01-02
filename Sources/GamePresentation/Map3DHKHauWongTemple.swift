import Map3DMeshData

/// The Hau Wong Temple (侯王古廟) on Junction Road in Kowloon City, decision
/// 2578, of about 1730: a pavilion of four granite columns under a green
/// hipped roof before a recessed porch, two halls of grey tiles one behind
/// the other with a side hall and annexes, and a forecourt with stone
/// balustrades, a pair of lions and planted beds, from the author's own model,
/// its shape checked against the Lands Department's 3D Visualisation Map. Its
/// outline © OpenStreetMap contributors, way 113146491, ODbL 1.0; its front
/// from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.4 --pack`: the model's
/// origin is the middle of its footprint already, within 6 cm. Its forecourt
/// is 4 cm from a path, so the place keeps every digit.
enum Map3DHKHauWongTemple {
    static let latitude = 22.332735073874925, longitude = 114.18744749139562

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-hau-wong-temple-kowloon-city", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 1.68,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.portal, Map3DPalette.rail,
            Map3DPalette.redBrick, Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trainRed,
        ],
        // The carved boards under its eaves, and its red board, doors and
        // window frames; it has no glass.
        floodlit: [11, 16],
        source: .packed(Map3DHKHauWongTempleMesh.self),
        // The temple, and the small pavilion beside it.
        replaces: [(2.79, 4.45), (5.95, -5.18)],
        // The small gatehouse and the public toilets to its east.
        keeps: [(24.12, -7.37), (30.93, -11.94)],
        body: [
            (-5.06, -12.68), (-13.25, 0.25), (-10.35, 6.51), (-6.9, 8.73), (-0.49, 12.79), (10.8, 6.53), (10.96, 6.38),
            (11.1, 6.18), (11.48, 5.58), (11.67, 5.28), (13.07, 3.06), (13.19, 2.85), (13.25, 2.65), (6.76, -6.48), (-1.36, -11.6),
        ],
        size: (26.5, 25.47, 9.38),
        clearsProps: true)
}
