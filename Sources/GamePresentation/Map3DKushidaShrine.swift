import Map3DMeshData

/// Kushida Shrine in Hakata (櫛田神社), decision 2394, the whole precinct: the
/// two-storeyed gate and the hall behind its cloister under green copper,
/// the Hakata wall, the tall festival float in its open shed, the museum,
/// the great ginkgo and the eight small torii, from the author's studio's
/// model. Its outlines and place © OpenStreetMap contributors (way
/// 45779975), ODbL 1.0; its fronts from photographs. No writing is on it.
/// It was one of the map's sights before it had a model
/// (``AttractionCatalog``).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`, no `--centre`: the
/// studio measured from 33.593, 130.4105 and set the model on the middle of
/// its footprint, 18.23 m east and 8.51 m north of that.
enum Map3DKushidaShrine {
    static let latitude = 33.5930764166, longitude = 130.4106965559

    /// The 64 m corners under it, fitted to the Geospatial Information
    /// Authority of Japan's elevation tiles with its paving at least half a
    /// metre over them and every footing in them.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-kushida-shrine", latitude: latitude, longitude: longitude,
                                            corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-87.5, 80, 3.82), (-23.5, 80, 4.64),
        (-87.5, 16, 3.00), (-23.5, 16, 4.72), (40.5, 16, 4.69),
        (-87.5, -48, 2.42), (-23.5, -48, 4.45), (40.5, -48, 4.01), (104.5, -48, 4.83),
        (-23.5, -112, 3.89), (40.5, -112, 3.92),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has any of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kushida-shrine", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its paving 5.2 m over the sea, as the street at its gate.
        baseHeight: 4.9, sink: 3,
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen, Map3DPalette.rail, Map3DPalette.arcade,
            Map3DPalette.timber, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.concrete,
            Map3DPalette.steel, Map3DPalette.embankment, Map3DPalette.slatGold, Map3DPalette.paneSky,
            Map3DPalette.trunk, Map3DPalette.terrazzo, Map3DPalette.water,
        ],
        glass: [11],
        // Lit at night (decision 2242): the timber walls of its halls and
        // gates, and the brick of the Hakata wall. The roofs are dark.
        floodlit: [4, 5],
        source: .packed(Map3DKushidaShrineMesh.self),
        // The shops and houses at its walls, not the shrine's.
        keeps: [(-12.1, 52.5), (-27.7, 49.1), (-36.7, 43.3), (-60.9, 31.6), (-62.7, 22.2), (-43.3, 39.3), (-51.4, 35.4),
                (-46.2, -12.3), (-52.6, -15.7), (-58.7, -2.9), (-78.8, -13.5), (-38.8, -24.8), (-51.6, -34.5), (-43.8, -41.4),
                (-40.7, -45.6), (-36.5, -48.5), (23.3, -41.6), (42.8, -50.6), (34, -52.7), (61, -37.2), (55.4, -40.2),
                (19.2, -54.2), (-3.7, -61.2), (-30.2, -53.5), (-25.9, -56.5)],
        body: [(-17.69, -60.67), (-22.08, -60.50), (-58.08, 3.59), (-62.55, 13.61), (-62.51, 15.84), (-7.63, 58.07), (-3.87, 60.67),
               (-1.91, 59.11), (21.50, 34.90), (39.15, 16.22), (62.55, -17.14), (10.08, -59.48)],
        size: (125.10, 121.34, 18.29),
        clearsProps: true)
}
