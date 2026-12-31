import Map3DMeshData

/// The Shin-Aso Bridge (新阿蘇大橋) in Minamiaso, Kumamoto, decision 2300:
/// National Route 325 over the Kurokawa's gorge below the Hohi Line, opened
/// in 2021 in the place of the bridge the 2016 earthquake took: steel spans
/// on short piers from Tateno, then the concrete box that deepens over its
/// two tall piers, 165 m between them, climbing 20 m on its way to Kawayo;
/// from the author's studio's model. Its line and place © OpenStreetMap
/// contributors, ways 838613195 and 998682220, ODbL 1.0; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn=-33.36 --raise 10 --centre`: the
/// studio's origin is 32.8779, 130.98618; it is registered at the middle of
/// its footprint, 3.15 m west and 2.03 m south of that.
enum Map3DShinAsoOhashi {
    static let latitude = 32.8778816, longitude = 130.9861463

    /// The 64 m corners round its two ends, from the elevation tiles
    /// (Geospatial Information Authority of Japan), then brought to the
    /// height of its two roads: the map's ground was 10 m under them, and
    /// the road from Kawayo came down onto the deck at 47 %, with the
    /// hillside over it. The gorge between is the map's.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-shin-aso-ohashi", latitude: latitude, longitude: longitude, corners: [
        (-265.1, 228.7, 363.7), (-201.1, 228.7, 359.4), (-265.1, 164.7, 366.9), (-201.1, 164.7, 364.7), (-201.1, 100.7, 358.4),
        (182.9, -91.3, 366.0), (246.9, -91.3, 390.0), (310.9, -91.3, 401.3),
        (182.9, -155.3, 392.0), (246.9, -155.3, 391.5), (310.9, -155.3, 398.7), (246.9, -219.3, 389.0), (310.9, -219.3, 395.0),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-shin-aso-ohashi", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its foot 250 m over the sea whatever its banks: its deck as
        // surveyed, 368.3 m at Tateno and 388.7 m at Kawayo.
        baseHeight: 400, sink: 150, deck: 128.5,
        deckEnds: [(-209.20, 143.21, 118.30), (216.77, -137.23, 138.70)],
        palette: [
            Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.tankSteel, Map3DPalette.steel,
            Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.ground, Map3DPalette.slatGold,
            Map3DPalette.cityRoof, Map3DPalette.bridge,
        ],
        // Lit at night (decision 2242): its railings and lamp posts, under
        // the lamps that shine along it; its tall piers stay dark.
        floodlit: [6], glowing: [8],
        source: .packed(Map3DShinAsoOhashiMesh.self),
        body: [(-219.89, 140.62), (218.60, -148.08), (226.19, -136.56), (-212.30, 152.14)],
        size: (438.85, 294.72, 147.19),
        clearsProps: true)
}
