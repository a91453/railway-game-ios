import Map3DMeshData

/// Kau Yan Church (救恩堂) on High Street in Sai Ying Pun, decision 2571, of
/// 1932: a tall gable with stepped lancet windows over a porch and a broad
/// flight of steps, a slate roof between cut corners, and a square tower with
/// a tall spire, on a stone terrace along Western Street, from the author's
/// own model, its shape checked against the Lands Department's 3D
/// Visualisation Map. Its outline © OpenStreetMap contributors, way 182534741,
/// ODbL 1.0; its fronts from photographs. No writing or cross is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --pack`: the model's
/// origin is the middle of its footprint already, within 6 cm. Its terrace is
/// 0.42 m from the school beside it, so the place keeps every digit.
enum Map3DHKKauYanChurch {
    static let latitude = 22.285453560634142, longitude = 114.14085664028642

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kau-yan-church", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 4.5,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.portal,
            Map3DPalette.shutterGrey, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.timberSiding,
        ],
        // Its porch, its gate and the balustrade round its terrace.
        glass: [6], floodlit: [3],
        source: .packed(Map3DHKKauYanChurchMesh.self),
        replaces: [(0.9, 6.78)],
        // The school to its east.
        keeps: [(12.77, -16.42)],
        body: [
            (6.46, -22.85), (-5.46, -22.62), (-6.02, -22.6), (-9.77, -21.88), (-9.98, -16.52), (-9.97, -16.12), (-9.91, -13.73),
            (-8.64, 22.88), (10.1, 22.4), (9.39, -5.84), (6.8, -22.73),
        ],
        size: (20.08, 45.73, 41.72),
        // Cut into the hill: its west and south-west courts, the gate and the
        // doorway on Western Street, the passage under its steps and its mouth, and
        // the small court to its east.
        terraces: [
            Map3DLandmarkTerrace([(-9.267, -17.601, 5.9), (-2.019, -17.784, 5.9), (-1.73, -6.358, 5.9), (-8.978, -6.175, 5.9)], open: [2]),
            Map3DLandmarkTerrace([(-9.326, -19.941, 5.9), (-4.757, -20.056, 5.9), (-4.698, -17.707, 5.9), (-9.266, -17.591, 5.9)], open: [0, 1]),
            Map3DLandmarkTerrace([(-9.605, -16.152, 5.9), (-9.22, -16.162, 5.9), (-9.164, -13.933, 5.9), (-9.549, -13.923, 5.9)], open: [0, 2, 3]),
            Map3DLandmarkTerrace([(-9.508, -12.294, 5.9), (-9.123, -12.303, 5.9), (-9.083, -10.734, 5.9), (-9.468, -10.724, 5.9)], open: [0, 2, 3]),
            Map3DLandmarkTerrace([(-1.993, -16.355, 5.9), (3.126, -16.484, 5.9), (3.182, -14.265, 5.9), (-1.937, -14.135, 5.9)], open: [0, 1, 2, 3]),
            Map3DLandmarkTerrace([(3.116, -16.484, 5.89), (3.535, -16.494, 5.89), (3.592, -14.275, 5.89), (3.172, -14.264, 5.89)], open: [0, 1, 2, 3], surface: .stone),
            Map3DLandmarkTerrace([(3.515, -16.494, 5.89), (8.894, -16.63, 5.89), (9.006, -12.181, 5.89), (3.628, -12.045, 5.89)], surface: .stone),
        ],
        clearsProps: true)
}
