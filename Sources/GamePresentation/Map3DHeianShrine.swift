import Map3DMeshData

/// Heian Shrine in Kyoto (平安神宮), decision 2394, the whole precinct: the
/// Otenmon, the wide white court between its two side halls, the
/// Daigokuden with the two corner towers on their galleries, and the inner
/// shrine behind, vermilion under green tiles, from the author's studio's
/// model. Its outlines and place © OpenStreetMap contributors, ODbL 1.0;
/// its columns from the Agency for Cultural Affairs' records; its fronts
/// from photographs. No writing is on it. The great torii down the avenue
/// and the garden round the precinct are not in it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`, no `--centre`: the
/// studio measured from 35.0160, 135.7824 and set the model on the middle
/// of its footprint, 4.20 m east and 9.80 m north of that.
enum Map3DHeianShrine {
    static let latitude = 35.0160880345, longitude = 135.7824460677

    /// The 64 m corners under it, fitted to the Geospatial Information
    /// Authority of Japan's elevation tiles with every court at least half a
    /// metre over them and every footing in them. The precinct is one level
    /// in the model; the real one climbs 3 m from the gate to the inner
    /// shrine.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-heian-shrine", latitude: latitude, longitude: longitude,
                                            corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-71.5, 112, 49.64), (-7.5, 112, 51.02), (56.5, 112, 50.77),
        (-71.5, 48, 50.67), (-7.5, 48, 51.16), (56.5, 48, 50.77),
        (-71.5, -16, 50.91), (-7.5, -16, 50.87), (56.5, -16, 50.77), (120.5, -16, 51.75),
        (-71.5, -80, 50.27), (-7.5, -80, 50.91), (56.5, -80, 50.91), (120.5, -80, 50.94),
        (-7.5, -144, 50.34), (56.5, -144, 49.83), (120.5, -144, 50.44),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has any of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-heian-shrine", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its court 51.4 m over the sea.
        baseHeight: 51.2, sink: 3,
        palette: [
            Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile,
            Map3DPalette.heritageBrick, Map3DPalette.slatGold, Map3DPalette.paved, Map3DPalette.platform,
            Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.paneSky, Map3DPalette.crown, Map3DPalette.trunk,
            Map3DPalette.limestoneWarm,
        ],
        glass: [9],
        // Lit at night (decision 2242): the vermilion columns, walls and
        // rails. The roofs and the white court are dark.
        floodlit: [2],
        source: .packed(Map3DHeianShrineMesh.self),
        // The buildings at its walls, not the shrine's.
        keeps: [(-74.9, -46.2), (76.6, -45.3), (-39.6, -93.1)],
        body: [(-27.20, -106.60), (-67.32, -84.05), (-67.32, 17.35), (-41.95, 80.62), (-25.55, 106.60), (21.25, 106.60), (37.40, 81.10),
               (67.32, 17.35), (67.32, -84.05), (-20.80, -106.60)],
        size: (134.64, 213.20, 22.02),
        clearsProps: true)
}
