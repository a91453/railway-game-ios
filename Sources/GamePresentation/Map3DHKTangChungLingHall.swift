import Map3DMeshData

/// The Tang Chung Ling Ancestral Hall (松嶺鄧公祠) at Lung Yeuk Tau in Fanling,
/// decision 2571, of 1525: three halls one behind the other round two open
/// courts, a recessed porch of two granite columns behind black railings, and
/// three dark ridges turned up at their ends with painted bands and a pair of
/// fish, from the author's own model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outlines © OpenStreetMap
/// contributors, ways 146933508, 146933507 and 146933509, ODbL 1.0; its fronts
/// from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.4 --pack`: the model's
/// origin is the middle of its footprint already, within 6 cm.
enum Map3DHKTangChungLingHall {
    static let latitude = 22.49767678720665, longitude = 114.15280619089074

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tang-chung-ling-ancestral-hall", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 2.05,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.gold, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.playerRim, Map3DPalette.portal, Map3DPalette.rail,
            Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.trainRed,
            Map3DPalette.trunk,
        ],
        // The painted ridges, the eaves and the red boards; it has no glass.
        floodlit: [6, 13],
        source: .packed(Map3DHKTangChungLingHallMesh.self),
        // The front hall, and the middle and rear halls.
        replaces: [(-7.54, 17.57), (2.93, -9.2)],
        // The houses before it and beside it, and the temple behind it.
        keeps: [(3.47, 21.79), (6.45, 14.47), (-7.49, -23.39), (18.3, -1.22)],
        body: [
            (0.91, -24.87), (-0.98, -20.59), (-1.33, -19.72), (-3.31, -14.76), (-9.13, 0.26), (-15.97, 18.85), (-11.44, 22.04),
            (-6.5, 24.05), (-0.94, 24.97), (-0.74, 24.49), (2.5, 16.3), (14.21, -14.4), (15.85, -18.77), (15.32, -19.01),
            (15.18, -19.07), (14.89, -19.19), (14.31, -19.43), (13.21, -19.88), (10.29, -21.07), (3.64, -23.78), (1.75, -24.55),
            (1.45, -24.67),
        ],
        size: (31.82, 49.84, 12.3),
        // Its two courts, which the hillside would fill.
        terraces: [
            Map3DLandmarkTerrace([(1.471, 16.462, 1.45), (-11.808, 11.051, 1.45), (-7.54, 0.577, 1.45), (5.739, 5.989, 1.45)]),
            Map3DLandmarkTerrace([(9.742, -5.954, 1.8), (-3.667, -11.418, 1.8), (-2.169, -15.095, 1.8), (11.24, -9.63, 1.8)]),
        ],
        clearsProps: true)
}
