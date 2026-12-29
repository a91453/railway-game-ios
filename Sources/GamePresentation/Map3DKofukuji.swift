import Map3DMeshData

/// Kofukuji (興福寺) in Nara, decision 2414, the middle of the World Heritage
/// temple between the Kintetsu station and Sarusawa Pond: the Central Golden
/// Hall with its two gold ridge ends, the East Golden Hall and the five-storey
/// pagoda, and the white sand courts before them, from the author's studio's
/// model. Its outlines and place © OpenStreetMap contributors, ODbL 1.0; its
/// ground from the Geospatial Information Authority of Japan's elevation
/// tiles; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.1 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DKofukuji {
    static let latitude = 34.68286151634926, longitude = 135.8316469101523

    /// The 64 m corners round it, fitted to the floors its halls stand on
    /// and, beyond, to the elevation tiles: as the map had them the ground
    /// was 1 to 3.6 m under their bases.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-kofukuji", latitude: latitude, longitude: longitude, corners: [
        (-79.2, 28.13, 97), (-79.2, 92.13, 97.1), (-15.2, -35.87, 95.5), (-15.2, 28.13, 95.4), (-15.2, 92.13, 95),
        (48.8, -99.87, 93.2), (48.8, -35.87, 95.2), (48.8, 28.13, 95.1), (112.8, -99.87, 95.8), (112.8, -35.87, 96),
        (112.8, 28.13, 96.5),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kofukuji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its foot 92.35 m over the sea wherever the ground at its middle
        // (some 95 m), as surveyed: its floors are at 95.6 to 96.5 m.
        baseHeight: 110, sink: 17.65,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.portal, Map3DPalette.rail,
            Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the white plaster, the vermilion posts
        // of the Central Golden Hall and the old timber of the other two,
        // under roofs that stay dark. It has no glass.
        floodlit: [6, 11, 14],
        source: .packed(Map3DKofukujiMesh.self),
        // The hut beside its sand court, which stays.
        keeps: [(5.6, 25.4)],
        // Its hull, for the trees to keep off; the octagonal halls, the museum
        // and the rest of the temple are the map's.
        body: [(17.59, -58.32), (-64.09, 30.32), (-64.09, 58.32), (-22.69, 58.32), (1.79, 57.68), (64.09, 21.68), (64.09, -58.32)],
        size: (128.18, 116.64, 53.20),
        // The sand courts, 5 cm under the model's own, for the lawn the map
        // lays over them to be cut away.
        terraces: [
            sand(-2.71, 5.79, -18.72, 19.48), sand(10.09, 64.09, -18.12, 21.68), sand(17.59, 64.09, -58.32, -22.52),
            sand(10.09, 17.39, -40.32, -22.52), sand(-20.61, 1.79, 39.18, 57.68),
        ],
        clearsProps: true, ownsPark: true)

    private static func sand(_ west: Float, _ east: Float, _ south: Float, _ north: Float) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace([(west, south, 3.21), (east, south, 3.21), (east, north, 3.21), (west, north, 3.21)], open: [0, 1, 2, 3])
    }
}
