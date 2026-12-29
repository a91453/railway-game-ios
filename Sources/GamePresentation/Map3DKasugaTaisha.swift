import Map3DMeshData

/// Kasuga Taisha (春日大社) in Nara, decision 2396: the four main halls side
/// by side behind the middle gate, the vermilion corridors round them with
/// their green lattices, the south gate, the treasure house on its stilts and
/// the offering and dance halls, from the author's studio's model. Its
/// outlines © OpenStreetMap contributors, ODbL 1.0; its ground from the
/// Geospatial Information Authority of Japan's elevation tiles; its fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 10 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DKasugaTaisha {
    static let latitude = 34.681390399771544, longitude = 135.8483715058366

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kasuga-taisha", map: "kansai", latitude: latitude, longitude: longitude,
        // Its foot 136.35 m over the sea whatever the ground at its middle: the
        // studio's 0, 10 m over its foot, is where its four courts lie
        // nearest the survey's elevation tiles.
        baseHeight: 150, sink: 13.65,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk,
            Map3DPalette.tunnelLamp,
        ],
        // The windows of its reception, and its vermilion timbers lit at
        // night (decision 2242).
        glass: [6], floodlit: [11],
        source: .packed(Map3DKasugaTaishaMesh.self),
        size: (71.84, 86.12, 25.73),
        terraces: terraces,
        clearsProps: true)

    /// The 64 m corners round it, in whole metres, fitted to the survey's
    /// elevation tiles and to its courts together: the map's own levelled
    /// ground stands some 3 m over the survey here.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-68.7, 63.3, 148), (-4.7, 63.3, 153), (59.3, 63.3, 162),
            (-68.7, -0.7, 145), (-4.7, -0.7, 147), (59.3, -0.7, 157),
            (-68.7, -64.7, 138), (-4.7, -64.7, 143), (59.3, -64.7, 153),
        ])

    /// Its four courts from the south gate up to the main halls, for the
    /// slope over their eastern ends to be cut away: metres east and north of
    /// its middle and over its foot, a hand under the model's paving.
    static let terraces: [Map3DLandmarkTerrace] = [
        level(11.52, [(-28, -41.9), (-28.9, -27.75), (32.95, -24.1), (33.9, -38.1)]),
        level(13.32, [(-29.6, -27.8), (-31.4, 2.1), (31.4, 5.95), (33, -24.1)]),
        level(15.62, [(-31.7, 2.1), (-32.4, 13.6), (29.9, 17.3), (30.4, 5.9)]),
        level(16.72, [(-32.4, 13.6), (-34, 39.6), (21.2, 42.9), (22.7, 16.9)]),
    ]

    private static func level(_ height: Float, _ ring: [(x: Float, y: Float)]) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) })
    }
}
