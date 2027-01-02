import Map3DMeshData

/// Daigo-ji in Fushimi, Kyoto (醍醐寺), decision 2561, its lower precinct up
/// 16 m of hillside from west to east: the vermilion West Gate with the way
/// through it, the Haiden of Seiryu-gu, the Kondo, the five-storeyed pagoda
/// of 951 with its tall finial, the Fudo hall and the Kannon hall, from the
/// author's own model. Its outlines and place © OpenStreetMap contributors,
/// ODbL 1.0; its ground from the Geospatial Information Authority of Japan's
/// elevation tiles; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.3 --pack`, no
/// `--centre`: its origin is the middle of its footprint already.
enum Map3DDaigoji {
    static let latitude = 34.95106189363996, longitude = 135.82223688014645

    /// The 64 m corners round it, fitted under the terraces its six buildings
    /// stand on and, beyond, to the elevation tiles: as the map had them the
    /// ground was up to 7.3 m over those.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-daigoji", latitude: latitude, longitude: longitude, corners: [
        (-52.9, 119.04, 49.58), (-244.9, 55.04, 43.65), (-180.9, 55.04, 45.19), (-116.9, 55.04, 49.38), (-52.9, 55.04, 51.1),
        (11.1, 55.04, 53.7), (139.1, 55.04, 62.84), (203.1, 55.04, 75.53), (-180.9, -8.96, 47.25), (-116.9, -8.96, 48.3),
        (-52.9, -8.96, 51.61), (11.1, -8.96, 54.07), (75.1, -8.96, 56.24), (139.1, -8.96, 62.5), (203.1, -8.96, 61.7),
        (-116.9, -72.96, 49.08), (-52.9, -72.96, 52.3), (11.1, -72.96, 53.52),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-daigoji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its foot 43.7 m over the sea wherever the ground at its middle (some
        // 53.6 m), as surveyed: its terraces are at 46.9 to 62.5 m.
        baseHeight: 55, sink: 11.3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.portal, Map3DPalette.rail,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the vermilion of its gate and halls and
        // the white plaster between their posts, under roofs that stay dark.
        // It has no glass.
        floodlit: [6, 10],
        source: .packed(Map3DDaigojiMesh.self),
        // The little buildings beside the West Gate and the Kondo, which are
        // the map's.
        keeps: [(-166.6, 31.8), (-22.7, 40.5)],
        // Its hull, for the track to keep clear of.
        body: [(-3.02, -60.45), (-75.49, -51.08), (-81.32, -50.31), (-83.26, -50.05), (-185.21, 30.84), (-181.57, 51.92), (-53.6, 60.45), (-48.29, 59.47),
               (185.21, 16.37), (183.17, -1.82), (182.69, -6.08)],
        size: (370.42, 120.90, 47.75),
        clearsProps: true)
}
