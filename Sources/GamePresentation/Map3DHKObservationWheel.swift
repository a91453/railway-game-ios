import Map3DMeshData

/// Decisions 925 and 2274: the Hong Kong Observation Wheel on the Central
/// waterfront, beside the Star Ferry's Central piers, and the whole of its
/// site: the white wheel, 63 m to its top, its two rims with 21 pairs of
/// spokes and 42 red and white cabins hung between them, the two big hub
/// discs, its six legs in three A-frames (the third leaning out to the sea),
/// the boarding deck with its two stairs, awnings and control booth, the row
/// of pointed white tents and the two pavilions. From the author's studio's
/// model: the wheel, its bearing (160.98°), its legs and its pavilions as the
/// Lands Department's 3D Visualisation Map measures them, the outlines of
/// the site © OpenStreetMap contributors (ODbL 1.0), the rest from
/// photographs. No sign, name or logo is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.50`: the studio's
/// origin is the middle of its box, where it is registered; the wheel's
/// axle is 8.42 m west of that. Its two pavilions, stairs and leaning legs
/// are all on the side of the sea.
enum Map3DHKObservationWheel {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-observation-wheel", map: "hongkong",
        latitude: 22.2852905, longitude: 114.1617702,
        // Its paving on the ground at its middle, its bases 2.5 m deep.
        sink: 2.50,
        // white (rims, spokes, legs, discs, awnings and tents), hub, rail,
        // hanger, rimEdge, cabin, cabinFloor (and the pavilions' eaves),
        // pane, base, deck, slat, foundation.
        palette: [Map3DPalette.tileWhite, Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
                  Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.timber, Map3DPalette.arcade],
        // At night the white frame is floodlit, the rims' edges shine and
        // the cabins and booths have their windows lit.
        glass: [7], floodlit: [0], glowing: [4],
        encoded: encoded,
        // The ground its legs, deck, tents and pavilions stand on, askew of
        // the map; the wheel turns out past both ends of it, 12 m up and
        // more.
        body: [(-18.53, 17.35), (-5.62, -20.08), (19.15, -11.55), (6.24, 25.89)],
        size: (39.29, 58.12, 65.65),
        clearsProps: true)
}

extension Map3DHKObservationWheel {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKObservationWheelMesh.encoded }
}
