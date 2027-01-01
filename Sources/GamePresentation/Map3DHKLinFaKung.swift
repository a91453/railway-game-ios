import Map3DMeshData

/// Lin Fa Kung (蓮花宮) in Tai Hang, decision 2550, of 1863: the front half of an
/// octagon under two pointed roofs with a round balcony before its door, a
/// plain hall with high gables behind it, a painted band under the eaves, and a
/// stone base down the hillside with a flight of stairs either side, from the
/// author's own model, its shape checked against the Lands Department's
/// 3D Visualisation Map; its stairs and its base are laid to the game's
/// hillside. Its outline © OpenStreetMap contributors, way 545009671, ODbL
/// 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --centre --pack`: the
/// middle of its plan is 1.5 m west and 1.34 m north of the model's origin,
/// and the place, the body, the houses and the terraces move with it.
enum Map3DHKLinFaKung {
    static let latitude = 22.279573951725038, longitude = 114.1929191847119

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-lin-fa-kung", map: "hongkong", latitude: latitude, longitude: longitude,
        // 5.9 under the ground at the model's own origin; here, 1.5 m down the
        // hillside, the ground is 0.47 m lower, and it stands as high as there.
        sink: 5.43,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.gold, Map3DPalette.patinaGreen,
            Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.trainRed, Map3DPalette.trunk,
        ],
        glass: [7], floodlit: [9],
        source: .packed(Map3DHKLinFaKungMesh.self),
        // Itself and the grey brick block at its south-west gable.
        replaces: [(1.15, -0.66), (-4.03, -8)],
        // The small house to its north-east and the one behind it.
        keeps: [(7.11, 8.72), (2.4, -10.78)],
        body: [
            (-3.02, -9.92), (-6.39, -6.92), (-9.83, -0.37), (-5.8, 5.08), (-0.46, 9.92), (5.46, 5.83), (8.15, 3.42),
            (9.84, 0.7), (0.36, -9.91),
        ],
        size: (19.67, 19.84, 15.63),
        // Cut into the hill behind and beside it: its rear court, its north-east
        // court, the landing and the walk at its north-east door, the porch and the
        // landing at its south-west one.
        terraces: [
            Map3DLandmarkTerrace([(2.653, -8.474, 5.9), (11.974, 1.972, 5.9), (11.198, 2.664, 5.9), (1.877, -7.782, 5.9)], surface: .stone),
            Map3DLandmarkTerrace([(9.515, 0.748, 5.9), (11.213, 2.651, 5.9), (4.431, 8.703, 5.9), (2.733, 6.8, 5.9)], surface: .stone),
            Map3DLandmarkTerrace([(2.997, 3.281, 6.56), (4.735, 5.229, 6.56), (2.84, 6.92, 6.56), (1.102, 4.972, 6.56)]),
            Map3DLandmarkTerrace([(1.859, 5.731, 6.56), (2.884, 6.88, 6.56), (1.109, 8.465, 6.56), (0.083, 7.315, 6.56)], open: [2]),
            Map3DLandmarkTerrace([(-3.381, -3.867, 6.15), (-2.729, -3.135, 6.15), (-4.602, -1.464, 6.15), (-5.254, -2.195, 6.15)], open: [3]),
            Map3DLandmarkTerrace([(-4.48, -5.098, 5.85), (-3.328, -3.807, 5.85), (-5.044, -2.275, 5.85), (-6.196, -3.566, 5.85)], open: [2]),
        ],
        clearsProps: true)
}
