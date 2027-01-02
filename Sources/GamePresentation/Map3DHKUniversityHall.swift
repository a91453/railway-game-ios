import Map3DMeshData

/// University Hall (大學堂) at Pok Fu Lam, decision 2579, once Douglas Castle, of
/// 1861: a Gothic mansion of white walls and red tiled roofs between three
/// octagonal turrets, one with a clock, a curved flight of steps up to its porch,
/// arcades on two storeys round it and a chapel with an apse behind, from the
/// author's own model, its shape measured on the Lands Department's 3D
/// Visualisation Map. Its outline © OpenStreetMap contributors, way 421933016,
/// ODbL 1.0; its front from photographs. No writing or arms are on it, and the
/// clock has no numerals.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --centre --pack`: the
/// middle of its plan is 2.43 m west and 0.49 m south of the model's own origin
/// (22.263530200871063, 114.13525349861705), and the place, the outline, the
/// terraces and the clearing moved with it. The ground there is 0.39 m lower, so
/// it sinks 9.81 m, not the 10.2 m it was made for, to stand as high. Its stone
/// base goes 7 m down into the hillside, for the game's hill is the 64 m
/// ground's. It is 2 cm from a drive, so the place keeps every digit.
enum Map3DHKUniversityHall {
    static let latitude = 22.26352577583989, longitude = 114.13522987396355

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-university-hall", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 9.81,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityConcreteWalls[3], Map3DPalette.concrete,
            Map3DPalette.hallWalls[0], Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.signBracket,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        glass: [8], floodlit: [0],
        source: .packed(Map3DHKUniversityHallMesh.self),
        replaces: [(8.845, 0.96)],
        // The small lodge before its door.
        keeps: [(-17.175, 0.24)],
        body: [
            (4.025, 22.41), (6.705, 21.65), (20.675, 29.52), (20.775, 29.33), (24.185, 31.18), (29.925, 31.37),
            (34.165, 23.78), (28.935, -10.14), (1.785, -24.9), (-17.585, -31.1), (-18.075, -31.37), (-18.165, -31.2),
            (-27.525, -27.52), (-34.165, -15.31), (1.765, 21.19),
        ],
        size: (68.33, 62.74, 28.48),
        terraces: [
            // Forecourt.
            Map3DLandmarkTerrace([(28.997, 11.678, 9.8), (25.959, 17.266, 9.8), (15.961, 11.829, 9.8), (21.966, 0.786, 9.8)]),
            // Forecourt behind the stairs.
            Map3DLandmarkTerrace([(20.183, 4.108, 9.8), (15.979, 11.839, 9.8), (13.941, 10.73, 9.8), (18.145, 3, 9.8)]),
            // Way out to the hillside, path.
            Map3DLandmarkTerrace([(28.282, 12.951, 9.775), (36.575, 17.461, 15.628), (35.811, 18.866, 15.628), (27.518, 14.357, 9.775)], surface: .gravel),
            // Way out to the hillside, walls.
            Map3DLandmarkTerrace([(28.282, 12.951, 9.865), (36.575, 17.461, 15.718), (35.811, 18.866, 15.718), (27.518, 14.357, 9.865)], open: [1]),
            // Way out to the hillside, underlay.
            Map3DLandmarkTerrace([(28.282, 12.951, 9.575), (36.575, 17.461, 15.428), (35.811, 18.866, 15.428), (27.518, 14.357, 9.575)], surface: .gravel),
        ],
        clearsProps: true)

    /// A slope of the hillside that would hang over its forecourt, and over the
    /// way out of it: each ring 0.37 m wider than the terraces there.
    static let clearing = Map3DHongKongClearing(slopes: [
        .init(face: 19_474, first: .init(easting: 8_319_403, northing: 8_138_243), rings: [
            [(29.427, 11.662), (26.107, 17.767), (13.439, 10.879), (17.869, 2.731), (22.086, 0.289)],
            [(37.077, 17.313), (35.959, 19.368), (27.016, 14.505), (28.134, 12.449)],
        ]),
    ])
}
