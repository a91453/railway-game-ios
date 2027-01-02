import Map3DMeshData

/// Tenryu-ji in Arashiyama, Kyoto (天龍寺), decision 2561: the Kuri with its
/// great latticed gable, the large Hojo and the small one west of it, the
/// Hatto standing by itself to the east, and behind them Sogen Pond with its
/// white shore and the rocks of its dry fall, from the author's own model.
/// Its outlines and place © OpenStreetMap contributors, ODbL 1.0; its ground
/// from the Geospatial Information Authority of Japan's elevation tiles; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.1 --pack`, no
/// `--centre`: its origin is the middle of its footprint already.
enum Map3DTenryuji {
    static let latitude = 35.015750557503026, longitude = 135.6738572555503

    /// The 64 m corners round it, fitted under its floors and its pond's shore
    /// and, beyond, to the elevation tiles: as the map had them the ground was
    /// up to 6 m over them.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-tenryuji", latitude: latitude, longitude: longitude, corners: [
        (-87.07, 85.56, 47.94), (-23.07, 85.56, 45.9), (-87.07, 21.56, 43.35), (-23.07, 21.56, 43.55), (40.93, 21.56, 42.41),
        (-87.07, -42.44, 43.6), (-23.07, -42.44, 43.4), (40.93, -42.44, 41.25), (104.93, -42.44, 41.02),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-tenryuji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its foot 38.4 m over the sea wherever the ground at its middle (some
        // 43 m), as surveyed: its floors are at 43.3 to 44.5 m.
        baseHeight: 44.5, sink: 6.1,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform,
            Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the white plaster and paper screens
        // between the timbers, the Kuri's great gable most of all, under roofs
        // that stay dark. It has no glass.
        floodlit: [6],
        source: .packed(Map3DTenryujiMesh.self),
        // The sheds and galleries against its halls, which are the map's.
        keeps: [(2.9, 37.2), (-48.2, 34.8), (42.1, 8.3)],
        // Its hull, for the track to keep clear of.
        body: [(-30.33, -41.85), (-48.22, -38.45), (-54.78, -36.12), (-60.45, -10.98), (-56.76, 9.17), (-34.23, 41.34), (-30.67, 41.85), (-12.7, 41.49),
               (-0.73, 41.12), (60.45, -2.07), (60.45, -26.22)],
        size: (120.90, 83.70, 20.97),
        clearsProps: true)
}
