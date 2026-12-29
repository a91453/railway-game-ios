import Map3DMeshData

/// The athletics stadium of Nagai Park (長居陸上競技場) in southern Osaka,
/// decision 2300: two white wings of roof over the main and back stands, the
/// raking eave and the ring of concrete fins under it, two tiers of seats,
/// the red-brown nine-lane track round its turf and a blank screen at either
/// end, as the Hanwa Line's trains pass it 300 m to the west; from the
/// author's studio's model. Its outline and place © OpenStreetMap
/// contributors, ODbL 1.0; its fronts from photographs. No sponsor's name is
/// on it or in the game.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.5 --centre`: the
/// studio's origin is 34.6141101, 135.5185144; it is registered at the
/// middle of its footprint, 0.01 m east and 0.99 m north of that.
enum Map3DNagaiStadium {
    static let latitude = 34.6141190, longitude = 135.5185145

    /// The park round it is level at 9 m; the map's ground there runs from
    /// 8.6 m to 9.2 m, up to a hand's breadth under its track.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-nagai-stadium", latitude: latitude, longitude: longitude, corners: [],
                                            level: (height: 9, outline: outline))

    /// Round its stands and stairs, metres east and north of its middle.
    private static let outline: [(east: Float, north: Float)] = [
        (-111.16, -16.86), (-92.90, -86.65), (-54.19, -128.28), (28.44, -141.64), (62.18, -130.79), (91.47, -101.92), (113.16, -35.69),
        (104.45, 56.06), (79.70, 107.46), (47.16, 135.17), (11.56, 141.64), (-60.24, 121.60), (-86.92, 96.51), (-107.03, 56.57),
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-nagai-stadium", map: "kansai", latitude: latitude, longitude: longitude,
        // The studio's 0, the ground at its middle; its track is 0.61 m over
        // that.
        sink: 2.5,
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.steel,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.playerRim, Map3DPalette.heritageBrick, Map3DPalette.crown,
            Map3DPalette.bridge, Map3DPalette.patinaGreen, Map3DPalette.terracottaTile, Map3DPalette.paneSky, Map3DPalette.ballast,
        ],
        // Lit at night (decision 2242): its fins and the underside of its
        // eave. Its seats' blue (13) is no glass, and its screens stay dark.
        floodlit: [3],
        source: .packed(Map3DNagaiStadiumMesh.self),
        body: outline.map { ($0.east, $0.north) },
        size: (219.28, 283.28, 47.00),
        clearsProps: true)
}
