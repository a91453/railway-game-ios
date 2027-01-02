import Map3DMeshData

/// Kinkaku-ji in Kyoto (金閣寺, 北山鹿苑寺), decision 2561, the whole precinct:
/// the three-storeyed Golden Pavilion on the north bank of its pond, the
/// phoenix on its roof and its fishing porch over the water, the pond with
/// its five islands, and east of it the Karamon, the Hojo, the Kuri and the
/// study behind them, the bell tower and the outer gate, from the author's
/// own model. Its outlines and place © OpenStreetMap contributors, ODbL 1.0;
/// its ground from the Geospatial Information Authority of Japan's elevation
/// tiles; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.1 --pack`, no
/// `--centre`: its origin is the middle of its footprint already.
enum Map3DKinkakuji {
    static let latitude = 35.0392824104447, longitude = 135.7288942182946

    /// The 64 m corners round it, fitted under the floors of its halls and the
    /// banks of its pond and, beyond, to the elevation tiles: as the map had
    /// them the ground was up to 2.7 m over the halls' floors.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-kinkakuji", latitude: latitude, longitude: longitude, corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-115.04, 88.45, 99.9), (-51.04, 88.45, 98.5), (12.96, 88.45, 101.83), (76.96, 88.45, 103.18), (-115.04, 24.45, 93.79),
        (-51.04, 24.45, 93.13), (12.96, 24.45, 96.17), (76.96, 24.45, 96.51), (-115.04, -39.55, 92.61), (-51.04, -39.55, 94.67),
        (12.96, -39.55, 94.53), (76.96, -39.55, 95.98), (140.96, -39.55, 96.22), (-51.04, -103.55, 94.87), (12.96, -103.55, 95.5),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has its pond's and the one in the hill behind.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kinkakuji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its foot 91.95 m over the sea wherever the ground at its middle (some
        // 95 m), as surveyed: its pond is at 95.4 m, its floors at 96 to 96.8 m.
        baseHeight: 96, sink: 4.05,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.heritageBrick, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform,
            Map3DPalette.playerRoof, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the gold of the pavilion's two upper
        // storeys. Its halls, its roofs and its pond are dark. It has no glass.
        floodlit: [11],
        source: .packed(Map3DKinkakujiMesh.self),
        // The two ticket booths beside its Kuri, mapped apart from it.
        keeps: [(34.9, -7.6), (34.6, -21.1)],
        // Its hull, for the track to keep clear of.
        body: [(-53.78, -57.29), (-97.21, -37.16), (-108.87, 5.27), (-107.26, 24.68), (-95.07, 36.69), (-67.35, 41.31), (33.47, 57.29), (54.07, 57.29),
               (108.87, -14.99), (108.76, -17.63), (108.74, -17.83), (108.7, -18.17), (108.66, -18.36), (106.22, -29.11), (70.99, -38.25)],
        size: (217.74, 114.58, 17.95),
        clearsProps: true)
}
