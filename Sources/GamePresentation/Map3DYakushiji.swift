import Map3DMeshData

/// Yakushiji (薬師寺) in Nara, decision 2404: the golden hall between its two
/// three-storey pagodas, the east one of 730 with the bare timber and the
/// green finial, the west one vermilion, the lecture hall behind them and the
/// cloister round the court, from the author's studio's model. Its outlines
/// © OpenStreetMap contributors, ODbL 1.0; its ground from the Geospatial
/// Information Authority of Japan's elevation tiles; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.1 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DYakushiji {
    static let latitude = 34.66840535039154, longitude = 135.78431156667077

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-yakushiji", map: "kansai", latitude: latitude, longitude: longitude,
        // Its foot 57.8 m over the sea whatever the ground at its middle: the
        // studio's 0, 3.1 m over its foot, is 0.2 m over the level court.
        baseHeight: 70, sink: 12.2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.gold, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.railTop,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.trunk, Map3DPalette.yard,
        ],
        // The vermilion and the bare timbers and the west pagoda's finial,
        // lit at night (decision 2242).
        floodlit: [3, 11, 13],
        source: .packed(Map3DYakushijiMesh.self),
        // The house behind the southern cloister, which is not modelled.
        keeps: [(-16.8, -69.1)],
        size: (127.28, 125.96, 37.22),
        clearsProps: true)

    /// Its court, level: the map's own ground there falls 2.7 m from one end
    /// to the other, up to 0.4 m over its paving.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [], level: (60.7, [
            (-62.74, -62.98), (-63.64, 11.71), (-50.06, 58.4), (-24.58, 62.96), (-24.39, 62.98),
            (19.82, 62.71), (20.01, 62.69), (45.41, 57.84), (62.71, 15.66), (63.64, -61.9),
            (13.71, -62.5),
        ]))
}
