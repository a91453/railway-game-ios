import Map3DMeshData

/// Kitsuki Castle in Oita (杵築城), decision 2394: the white keep of 1970 on
/// its stone base at the end of the ridge over the mouth of the Yasaka,
/// three storeys with a railed gallery under the top roof, its steps and
/// the small gate before them, from the author's studio's model. Its
/// outlines and place © OpenStreetMap contributors (way 153166700),
/// ODbL 1.0; its fronts from photographs; its ground from the Geospatial
/// Information Authority of Japan's elevation tiles. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 6`, no `--centre`: the
/// studio set the model on the middle of its footprint, 1.67 m south of the
/// keep's own.
enum Map3DKitsukiCastle {
    static let latitude = 33.41472725, longitude = 131.6276818

    /// The end of the ridge, which the map's 64 m ground had lost: at the
    /// keep it was 8 m over the sea, sloping into the river, and the real
    /// one is 25.7 to 28.8 m (the Geospatial Information Authority of
    /// Japan's elevation tiles). Three corners are level half a metre under
    /// its forecourt, for the triangle it stands in; the fourth, down the
    /// north-east side, is as low as leaves the slope a hillside's.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-kitsuki-castle", latitude: latitude, longitude: longitude,
                                            corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-30.3, 48.3, 25.20),
        (-30.3, -15.7, 25.20), (33.7, -15.7, 25.30),
        (33.7, 48.3, 14.00),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has any of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kitsuki-castle", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its forecourt 25.7 m over the sea, the lowest of the real ground
        // round its base.
        baseHeight: 25.7, sink: 6,
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.ground, Map3DPalette.paved,
            Map3DPalette.arcade, Map3DPalette.shopInterior, Map3DPalette.ballast, Map3DPalette.timber,
            Map3DPalette.steel, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.embankment,
            // The latticed windows as the far model has them, one plain pane
            // each: the studio's `rail` grey is in no part of the near one.
            Map3DPalette.arcade,
        ],
        glass: [9],
        // Lit at night (decision 2242): the white plaster walls and gables.
        // The stone base and the roofs are dark.
        floodlit: [2],
        source: .packed(Map3DKitsukiCastleMesh.self),
        body: [(9.88, -13.86), (6.99, -13.59), (3.57, -12.68), (-6.42, -8.05), (-10.26, -4.43), (-10.33, -4.29), (-5.98, 12.02),
               (-1.82, 13.86), (5.24, 11.58), (10.26, 7.77), (10.33, 7.63), (10.12, -12.96)],
        size: (20.66, 27.72, 22.26),
        clearsProps: true)
}
