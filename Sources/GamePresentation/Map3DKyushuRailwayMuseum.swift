import Map3DMeshData

/// The Kyushu Railway History Museum at Mojiko (九州鉄道記念館), decision
/// 2394, the whole of its ground: the red brick head office of the Kyushu
/// Railway of 1891, the long roof over its row of old trains, the shed of
/// cut-off cab fronts, the miniature railway's loop and its white station,
/// and the brick gate, from the author's studio's model. Its outlines and
/// place © OpenStreetMap contributors (way 32387701 and its neighbours),
/// ODbL 1.0; its fronts from photographs and the city's and the Agency for
/// Cultural Affairs' records. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`, no `--centre`: the
/// studio measured from 33.94378, 130.9634 and set the model on the middle
/// of its footprint, 125.42 m west and 36.87 m south of that.
enum Map3DKyushuRailwayMuseum {
    static let latitude = 33.9434487905, longitude = 130.9620418922

    /// The 64 m corners under it, fitted to the Geospatial Information
    /// Authority of Japan's elevation tiles with every court at least 0.4 m
    /// over them and every footing in them. The site is one level in
    /// the model; the real one climbs from the tracks at 3.6 m to the head
    /// office at 9.5 m, and it stands between the two.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-kyushu-railway-history-museum", latitude: latitude, longitude: longitude,
                                            corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (4.8, 91.9, 2.66), (68.8, 91.9, 4.05),
        (-123.2, 27.9, 3.11), (-59.2, 27.9, 3.18), (4.8, 27.9, 4.75), (68.8, 27.9, 5.97), (132.8, 27.9, 4.32),
        (-123.2, -36.1, 3.02), (-59.2, -36.1, 6.25), (4.8, -36.1, 6.76), (68.8, -36.1, 8.40), (132.8, -36.1, 8.88),
        (-59.2, -100.1, 12.74), (4.8, -100.1, 12.74),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has any of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kyushu-railway-history-museum", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its courts 7.1 m over the sea.
        baseHeight: 7, sink: 3,
        palette: [
            Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.limestoneWarm, Map3DPalette.arcade,
            Map3DPalette.paneSky, Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.rail, Map3DPalette.tankSteel, Map3DPalette.ballast, Map3DPalette.platform, Map3DPalette.yard,
            Map3DPalette.playerRim, Map3DPalette.slatGold, Map3DPalette.tunnelLining, Map3DPalette.terrazzo,
            Map3DPalette.heritageBrick, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.paved,
        ],
        glass: [4],
        // Lit at night (decision 2242): the brick and its bands, the tiles
        // of the porches; the red trains under the roof (another slot of
        // the same brick) are not.
        floodlit: [0, 1, 2],
        source: .packed(Map3DKyushuRailwayMuseumMesh.self),
        body: [(-50.94, -53.14), (-95.84, -46.11), (-99.19, -39.41), (61.39, 44.13), (78.26, 52.64), (79.86, 53.14), (99.19, 31.71),
               (95.88, 24.45), (87.87, 16.92), (65.51, 3.04), (42.46, -10.31), (-20.27, -42.98)],
        size: (198.38, 106.28, 16.02),
        clearsProps: true)
}
