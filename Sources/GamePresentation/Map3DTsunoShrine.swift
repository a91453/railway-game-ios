import Map3DMeshData

/// Tsuno Shrine (都農神社) in Miyazaki, decision 2328, the first shrine of
/// Hyuga, the whole of its precinct: the approach from the stone torii on the
/// south over its bridge, the gate up its steps, the worship hall and the
/// main hall behind it with the two small shrines beside them, Kumano Shrine
/// and the Kagura hall on the east, the western court's pond and the wood
/// round them, from the author's studio's model. Its outlines and place
/// © OpenStreetMap contributors, ways 1044613493 and 1044613494, ODbL 1.0;
/// its ground from the Geospatial Information Authority of Japan's elevation
/// tiles; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2`: the studio's origin
/// is the middle of its footprint already.
enum Map3DTsunoShrine {
    static let latitude = 32.2624711822, longitude = 131.5586150112

    /// The precinct's 64 m corners and those round it, fitted to the elevation
    /// tiles: the map had them 3 m too high, with walls up to 5.8 m all round
    /// the courts. The hill behind the main hall still begins inside the
    /// northernmost of them, so there the ground is up to 2 m over the
    /// courts, behind their wall.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-tsuno-shrine", latitude: latitude, longitude: longitude, corners: [
        (-164.0, 226.6, 39.67), (-100.0, 226.6, 40.19), (-36.0, 226.6, 39.46), (28.0, 226.6, 40.18), (92.0, 226.6, 41.08), (156.0, 226.6, 40.91),
        (-164.0, 162.6, 37.77), (-100.0, 162.6, 37.58), (-36.0, 162.6, 37.98), (28.0, 162.6, 41.35), (92.0, 162.6, 40.70), (156.0, 162.6, 40.04),
        (-164.0, 98.6, 32.19), (-100.0, 98.6, 32.95), (-36.0, 98.6, 26.58), (28.0, 98.6, 27.69), (92.0, 98.6, 29.78), (156.0, 98.6, 29.24),
        (-164.0, 34.6, 25.26), (-100.0, 34.6, 25.42), (-36.0, 34.6, 23.80), (28.0, 34.6, 23.30), (92.0, 34.6, 21.46), (156.0, 34.6, 21.18),
        (-164.0, -29.4, 24.71), (-100.0, -29.4, 25.24), (-36.0, -29.4, 22.81), (28.0, -29.4, 22.19), (92.0, -29.4, 20.83), (156.0, -29.4, 20.72),
        (-164.0, -93.4, 24.29), (-100.0, -93.4, 24.13), (-36.0, -93.4, 22.69), (28.0, -93.4, 22.25), (92.0, -93.4, 22.43), (156.0, -93.4, 21.74),
        (-164.0, -157.4, 24.01), (-100.0, -157.4, 22.68), (-36.0, -157.4, 22.15), (28.0, -157.4, 21.25), (92.0, -157.4, 20.92), (156.0, -157.4, 20.28),
        (-164.0, -221.4, 25.63), (-100.0, -221.4, 23.49), (-36.0, -221.4, 22.97), (28.0, -221.4, 21.85), (92.0, -221.4, 21.21), (156.0, -221.4, 20.92),
    ], paths: [
        // Its approach, which OpenStreetMap has as a service road, through
        // each of its three parts: the two streets between them are kept.
        (0, 15, -108, -53), (0, 15, -39, 7), (0, 15, 17, 109),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-tsuno-shrine", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its foot 18 m over the sea wherever the ground at its middle, as
        // surveyed: its courts are at 23 to 27 m.
        baseHeight: 28, sink: 10,
        palette: [
            Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.paved,
            Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.slateRoofTile,
            Map3DPalette.signBracket, Map3DPalette.rail, Map3DPalette.water, Map3DPalette.embankment, Map3DPalette.crown,
            Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.terracottaTile,
        ],
        // Lit at night (decision 2242): the timbers of the halls and the
        // gate, and the gilt of their ridges. It has no glass.
        floodlit: [3, 15],
        source: .packed(Map3DTsunoShrineMesh.self),
        size: (71, 217, 27.20),
        terraces: terraces,
        clearsProps: true)

    /// Its courts, steps and banks, for the ground over them to be cut away:
    /// metres east and north of its middle and over its foot.
    private static let terraces: [Map3DLandmarkTerrace] = [
        Map3DLandmarkTerrace([(-19, 32.6, 5.38), (4.24, 32.6, 5.38), (4.24, 35.19, 6.5)]),
        Map3DLandmarkTerrace([(-19, 32.6, 5.38), (4.24, 35.19, 6.5), (-20, 35.19, 6.5)]),
        Map3DLandmarkTerrace([(7.76, 32.6, 5.38), (29, 32.6, 5.38), (31, 35.19, 6.5)]),
        Map3DLandmarkTerrace([(7.76, 32.6, 5.38), (31, 35.19, 6.5), (7.76, 35.19, 6.5)]),
        Map3DLandmarkTerrace([(-20, 35.19, 6.5), (4.24, 35.19, 6.5), (3.04, 59, 6.5)]),
        Map3DLandmarkTerrace([(-20, 35.19, 6.5), (3.04, 59, 6.5), (-35, 59, 6.5)]),
        Map3DLandmarkTerrace([(7.76, 35.19, 6.5), (31, 35.19, 6.5), (35, 59, 6.5)]),
        Map3DLandmarkTerrace([(7.76, 35.19, 6.5), (35, 59, 6.5), (6.56, 59, 6.5)]),
        Map3DLandmarkTerrace([(-35, 59, 6.5), (3.04, 59, 6.5), (2.84, 83, 6.5)]),
        Map3DLandmarkTerrace([(-35, 59, 6.5), (2.84, 83, 6.5), (-35.99, 83, 6.5)]),
        Map3DLandmarkTerrace([(6.56, 59, 6.5), (35, 59, 6.5), (35, 83, 6.5)]),
        Map3DLandmarkTerrace([(6.56, 59, 6.5), (35, 83, 6.5), (6.36, 83, 6.5)]),
        Map3DLandmarkTerrace([(14.64, -108, 4.5), (18.16, -108, 4.5), (8.56, -53, 4.55)], open: [0]),
        Map3DLandmarkTerrace([(14.64, -108, 4.5), (8.56, -53, 4.55), (5.04, -53, 4.55)], open: [1]),
        Map3DLandmarkTerrace([(4.24, -39, 4.56), (7.76, -39, 4.56), (6.16, 3, 4.72)], open: [0]),
        Map3DLandmarkTerrace([(4.24, -39, 4.56), (6.16, 3, 4.72), (2.64, 3, 4.72)]),
        Map3DLandmarkTerrace([(2.64, 3, 4.72), (6.16, 3, 4.72), (6.06, 4.5, 5.17)]),
        Map3DLandmarkTerrace([(2.64, 3, 4.72), (6.06, 4.5, 5.17), (2.54, 4.5, 5.17)]),
        Map3DLandmarkTerrace([(2.54, 4.5, 5.17), (6.06, 4.5, 5.17), (5.76, 7, 5.29)]),
        Map3DLandmarkTerrace([(2.54, 4.5, 5.17), (5.76, 7, 5.29), (2.24, 7, 5.29)], open: [1]),
        Map3DLandmarkTerrace([(2.54, 17.05, 5.38), (6.06, 17.05, 5.38), (7.76, 32.6, 5.38)], open: [0]),
        Map3DLandmarkTerrace([(2.54, 17.05, 5.38), (7.76, 32.6, 5.38), (4.24, 32.6, 5.38)]),
        Map3DLandmarkTerrace([(4.24, 32.6, 5.38), (7.76, 32.6, 5.38), (7.76, 35.19, 6.5)]),
        Map3DLandmarkTerrace([(4.24, 32.6, 5.38), (7.76, 35.19, 6.5), (4.24, 35.19, 6.5)]),
        Map3DLandmarkTerrace([(4.24, 35.19, 6.5), (7.76, 35.19, 6.5), (6.56, 59, 6.5)]),
        Map3DLandmarkTerrace([(4.24, 35.19, 6.5), (6.56, 59, 6.5), (3.04, 59, 6.5)]),
        Map3DLandmarkTerrace([(3.04, 59, 6.5), (6.56, 59, 6.5), (6.36, 83, 6.5)]),
        Map3DLandmarkTerrace([(3.04, 59, 6.5), (6.36, 83, 6.5), (2.84, 83, 6.5)]),
        Map3DLandmarkTerrace([(1, -108, 4.5), (14.64, -108, 4.5), (5.04, -53, 4.55)]),
        Map3DLandmarkTerrace([(1, -108, 4.5), (5.04, -53, 4.55), (-3, -53, 4.55)]),
        Map3DLandmarkTerrace([(18.16, -108, 4.5), (24.5, -108, 4.5), (18, -53, 4.55)]),
        Map3DLandmarkTerrace([(18.16, -108, 4.5), (18, -53, 4.55), (8.56, -53, 4.55)]),
        Map3DLandmarkTerrace([(-5, -39, 4.56), (4.24, -39, 4.56), (2.64, 3, 4.72)]),
        Map3DLandmarkTerrace([(-5, -39, 4.56), (2.64, 3, 4.72), (-3, 3, 4.72)]),
        Map3DLandmarkTerrace([(7.76, -39, 4.56), (17, -39, 4.56), (12, 3, 4.72)]),
        Map3DLandmarkTerrace([(7.76, -39, 4.56), (12, 3, 4.72), (6.16, 3, 4.72)]),
        Map3DLandmarkTerrace([(-3, 3, 4.72), (2.64, 3, 4.72), (2.54, 4.5, 5.17)]),
        Map3DLandmarkTerrace([(-3, 3, 4.72), (2.54, 4.5, 5.17), (-5, 4.5, 5.17)]),
        Map3DLandmarkTerrace([(6.16, 3, 4.72), (12, 3, 4.72), (13, 4.5, 5.17)]),
        Map3DLandmarkTerrace([(6.16, 3, 4.72), (13, 4.5, 5.17), (6.06, 4.5, 5.17)]),
        Map3DLandmarkTerrace([(-5, 4.5, 5.17), (2.54, 4.5, 5.17), (2.24, 7, 5.29)]),
        Map3DLandmarkTerrace([(-5, 4.5, 5.17), (2.24, 7, 5.29), (-11, 7, 5.29)]),
        Map3DLandmarkTerrace([(6.06, 4.5, 5.17), (13, 4.5, 5.17), (17, 7, 5.29)]),
        Map3DLandmarkTerrace([(6.06, 4.5, 5.17), (17, 7, 5.29), (5.76, 7, 5.29)]),
        Map3DLandmarkTerrace([(-17, 17.05, 5.38), (2.54, 17.05, 5.38), (4.24, 32.6, 5.38)]),
        Map3DLandmarkTerrace([(-17, 17.05, 5.38), (4.24, 32.6, 5.38), (-19, 32.6, 5.38)]),
        Map3DLandmarkTerrace([(6.06, 17.05, 5.38), (25, 17.05, 5.38), (29, 32.6, 5.38)]),
        Map3DLandmarkTerrace([(6.06, 17.05, 5.38), (29, 32.6, 5.38), (7.76, 32.6, 5.38)]),
        Map3DLandmarkTerrace([(-35.99, 83, 6.5), (2.84, 83, 6.5), (2.24, 100, 8.2)]),
        Map3DLandmarkTerrace([(-35.99, 83, 6.5), (2.24, 100, 8.2), (-15, 100, 8.2)]),
        Map3DLandmarkTerrace([(2.84, 83, 6.5), (6.36, 83, 6.5), (5.76, 100, 8.2)]),
        Map3DLandmarkTerrace([(2.84, 83, 6.5), (5.76, 100, 8.2), (2.24, 100, 8.2)]),
        Map3DLandmarkTerrace([(6.36, 83, 6.5), (35, 83, 6.5), (28, 100, 8.2)]),
        Map3DLandmarkTerrace([(6.36, 83, 6.5), (28, 100, 8.2), (5.76, 100, 8.2)]),
        Map3DLandmarkTerrace([(-15, 100, 8.2), (2.24, 100, 8.2), (2.24, 108.99, 14.293)]),
        Map3DLandmarkTerrace([(-15, 100, 8.2), (2.24, 108.99, 14.293), (-11, 108.99, 14.293)]),
        Map3DLandmarkTerrace([(2.24, 100, 8.2), (5.76, 100, 8.2), (5.76, 108.99, 14.293)]),
        Map3DLandmarkTerrace([(2.24, 100, 8.2), (5.76, 108.99, 14.293), (2.24, 108.99, 14.293)]),
        Map3DLandmarkTerrace([(5.76, 100, 8.2), (28, 100, 8.2), (22, 108.99, 14.293)]),
        Map3DLandmarkTerrace([(5.76, 100, 8.2), (22, 108.99, 14.293), (5.76, 108.99, 14.293)]),
    ]
}
