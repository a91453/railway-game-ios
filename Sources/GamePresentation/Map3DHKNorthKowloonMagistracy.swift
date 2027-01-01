import Map3DMeshData

/// The Former North Kowloon Magistracy (前北九龍裁判法院) in Sham Shui Po,
/// decision 2545, of 1960: a tall porch of six square columns over two
/// flights of stairs, plain wings of narrow windows either side of it and a
/// terrace beside it, from the author's studio's model, its shape checked
/// against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, ways 189786271 and 839864030, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --centre --pack`: the
/// studio's origin is 2.64 m south of the middle of its plan, and the place,
/// the body and the terraces move with it. The hill is 0.77 m higher there,
/// so it is sunk as much deeper than the studio's 8.70 m and stands where the
/// studio has it.
enum Map3DHKNorthKowloonMagistracy {
    static let latitude = 22.335488573700033, longitude = 114.1628142180797

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-north-kowloon-magistracy", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 9.47,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.terrazzo,
        ],
        glass: [9], floodlit: [7],
        source: .packed(Map3DHKNorthKowloonMagistracyMesh.self),
        replaces: [(0.08, -2.69)],
        body: [
            (-15.25, 2.37), (-21.36, 18.02), (-17.26, 19.62), (-19.8, 26.13), (-3.97, 32.32), (-1.42, 25.8), (1.79, 27.05),
            (21.36, -23.12), (15.07, -25.59), (16.06, -28.15), (5.35, -32.31), (4.35, -29.76), (-1.8, -32.16), (-5.36, -23.02),
            (-5.55, -23.1), (-8.05, -16.71), (-8.68, -16.96), (-9.02, -16.09), (-12, -17.24), (-18.82, 0.23), (-15.84, 1.38),
            (-16.1, 2.04),
        ],
        size: (42.71, 64.63, 33.17),
        // Cut into the hill: its forecourt and its side door to the street,
        // the terrace beside it, and the lane behind it with its ramp.
        terraces: [
            Map3DLandmarkTerrace([(-18.793, 0.211, 4), (-11.996, -17.221, 4), (-4.767, -14.402, 4), (-11.563, 3.03, 4)], open: [0]),
            Map3DLandmarkTerrace([(-8.545, -15.392, 4), (-5.548, -23.079, 4), (-2.194, -21.771, 4), (-5.191, -14.085, 4)], open: [0]),
            Map3DLandmarkTerrace([(-19.773, 26.125, 9.4), (-16.584, 17.945, 9.4), (0.538, 24.62, 9.4), (-2.652, 32.8, 9.4)]),
            Map3DLandmarkTerrace([(11.129, -4.738, 4), (20.065, -27.658, 4), (27.146, -24.897, 4), (18.21, -1.977, 4)], surface: .stone),
            Map3DLandmarkTerrace([(13.527, -23.552, 4), (15.779, -29.328, 4), (20.083, -27.65, 4), (17.831, -21.874, 4)], surface: .stone),
            Map3DLandmarkTerrace([(-0.132, 24.144, 9.3), (11.136, -4.757, 4), (18.217, -1.996, 4), (6.949, 26.905, 9.3)], surface: .stone),
        ],
        clearsProps: true)
}
