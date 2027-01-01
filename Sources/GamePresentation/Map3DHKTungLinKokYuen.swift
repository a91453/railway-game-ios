import Map3DMeshData

/// Tung Lin Kok Yuen (東蓮覺苑) in Happy Valley, decision 2550, a Buddhist nunnery
/// of 1935 up the slope of Shan Kwong Road: a porch of four columns before a
/// gate tower of two roofs, two wings of red brick with triple windows, the
/// hall of its Buddhas under the highest roof behind them and a rear block
/// with pointed corners, from the author's own model, its shape checked
/// against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, way 729961049, ODbL 1.0; its fronts from
/// photographs. No writing or emblem is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --pack`: the model's
/// origin is the middle of its footprint already. Its porch is within 8 cm of
/// a street, a path and the hall beside it, so the place keeps every digit.
enum Map3DHKTungLinKokYuen {
    static let latitude = 22.2668996984402, longitude = 114.1855900560568

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tung-lin-kok-yuen", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 6.9,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.plaza, Map3DPalette.portal,
            Map3DPalette.redBrick, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile,
            Map3DPalette.timber, Map3DPalette.trainRed, Map3DPalette.trunk,
        ],
        glass: [7], floodlit: [10],
        source: .packed(Map3DHKTungLinKokYuenMesh.self),
        // Itself and its porch.
        replaces: [(4.34, 2.78), (-4.6, 23.41)],
        // The memorial hall north of its porch and the small house to its east.
        keeps: [(3.72, 32.29), (14.73, 18.31)],
        body: [
            (13.59, -28.71), (3.92, -16.28), (-8.28, 2.46), (-13.79, 10.96), (-17.42, 17.85), (-18.86, 21.37), (-19.33, 22.52),
            (-18.19, 22.99), (-2.75, 28.72), (8.25, 27.53), (10.78, 21.15), (17.86, -10.92), (19.33, -26.52), (14.93, -28.28),
            (14.14, -28.59),
        ],
        size: (38.66, 57.43, 26.8),
        clearsProps: true)
}
