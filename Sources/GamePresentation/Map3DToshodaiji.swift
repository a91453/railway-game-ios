import Map3DMeshData

/// Toshodaiji (唐招提寺) in Nara, decision 2404: the great south gate, the
/// gravel walk between its lawns to the golden hall with its open row of
/// eight columns, the lecture hall behind it, the drum tower and the bell,
/// from the author's studio's model. Its outlines © OpenStreetMap
/// contributors, ODbL 1.0; its ground from the Geospatial Information
/// Authority of Japan's elevation tiles; its fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DToshodaiji {
    static let latitude = 34.67535844266784, longitude = 135.78474756827978

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-toshodaiji", map: "kansai", latitude: latitude, longitude: longitude,
        // Its foot 62.64 m over the sea whatever the ground at its middle: the
        // walk and the lawns a hand over the level ground.
        baseHeight: 70, sink: 7.36,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.ground,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.signBracket,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // The white walls behind the columns, lit at night (decision 2242).
        floodlit: [12],
        source: .packed(Map3DToshodaijiMesh.self),
        // The house beside the south wall, which is not modelled.
        keeps: [(46.3, -62.1)],
        size: (82.4, 138.78, 19.92),
        clearsProps: true)

    /// Its precinct, level along the outline of its paving and lawns: the
    /// map's own ground there was up to 0.24 m over them. The map's park is
    /// drawn 0.06 m or so over the bare ground, and 0.2 m under the lawns.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [], level: (64.4, [
            (-41.2, -69.39), (-41.2, -62.11), (-12.2, -57.11), (-12.2, -39.11), (-12.2, -32.11),
            (-13.2, -7.11), (-20.2, 4.89), (-20.2, 32.89), (-20.2, 44.89), (-19.2, 50.89),
            (-14.2, 69.39), (1.8, 69.39), (8.35, 69.39), (9.25, 69.39), (15.8, 69.39),
            (28.8, 69.39), (28.8, 50.89), (37.8, 44.89), (37.8, 32.89), (37.5, 4.89),
            (27.8, -7.11), (26.8, -32.11), (26.8, -39.11), (26.8, -57.11), (41.2, -62.11),
            (41.2, -66.51), (15.8, -69.39), (9.25, -69.39), (8.35, -69.39), (1.8, -69.39),
        ]))
}
