import Map3DMeshData

/// Ginkaku-ji in Kyoto (銀閣寺, 東山慈照寺), decision 2394, the whole precinct:
/// the two-storeyed Kannon hall with the phoenix on its roof, the sand
/// terrace and the cone beside it, the Hojo and the Togudo, the pond in
/// its garden, the hedged way in from the gate, from the author's studio's
/// model. Its outlines and place © OpenStreetMap contributors (way
/// 87960601 and its neighbours), ODbL 1.0; its fronts from photographs. No
/// writing is on it. It was one of the map's sights before it had a model
/// (``AttractionCatalog``).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 7`, no `--centre`: the
/// studio measured from 35.02702, 135.79821 and set the model on the middle
/// of its footprint, 1.55 m east and 13.11 m south of that.
enum Map3DGinkakuji {
    static let latitude = 35.0269022308, longitude = 135.7982270035

    /// The 64 m corners under it: the map's ground climbed 18 m across the
    /// garden, which is level at 92 m (the Geospatial Information Authority
    /// of Japan's elevation tiles) with the mountain behind it. Fitted to
    /// the tiles with every court at least half a metre over them and every
    /// footing in them; the mountain begins at the garden's eastern edge.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-ginkakuji", latitude: latitude, longitude: longitude,
                                            corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-102.9, 123.5, 90.09), (-38.9, 123.5, 91.70), (25.1, 123.5, 100.63),
        (-102.9, 59.5, 87.13), (-38.9, 59.5, 91.57), (25.1, 59.5, 91.25), (89.1, 59.5, 109.36),
        (-102.9, -4.5, 84.14), (-38.9, -4.5, 91.59), (25.1, -4.5, 91.47), (89.1, -4.5, 91.63),
        (-38.9, -68.5, 91.02), (25.1, -68.5, 91.40), (89.1, -68.5, 91.67),
        (25.1, -132.5, 92.61),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has any of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-ginkakuji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its garden 92 m over the sea.
        baseHeight: 91.9, sink: 7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.crown,
            Map3DPalette.embankment, Map3DPalette.ground, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        glass: [8],
        // Lit at night (decision 2242): the white walls and the paper
        // screens. The two old halls' timber and the garden are dark.
        floodlit: [10],
        source: .packed(Map3DGinkakujiMesh.self),
        // The houses along its western wall, not the temple's.
        keeps: [(-56.5, 48.5), (-74.8, 17.6), (-73.3, 3), (-72.1, -9.5), (-76.4, -38.8)],
        body: [(-12.22, -92.14), (-65.16, -42.83), (-67.45, 26.62), (-67.45, 31.45), (-44.55, 70.11), (-29.43, 92.14), (-5.82, 92.14),
               (42.53, 44.03), (67.45, -13.89), (59.45, -46.89), (37.45, -64.89), (-8.21, -92.14)],
        size: (134.90, 184.28, 18.47),
        clearsProps: true)
}
