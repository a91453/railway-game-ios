import Map3DMeshData

/// Ryoan-ji in Kyoto (龍安寺), decision 2561: the rock garden, its fifteen
/// stones in five groups on white gravel inside its tiled earthen walls, the
/// Hojo whose veranda looks on it, the gate beside it, and the corridor to the
/// Kuri's white gable, from the author's own model. Its outlines and place
/// © OpenStreetMap contributors, ODbL 1.0; its ground from the Geospatial
/// Information Authority of Japan's elevation tiles; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`, no `--centre`:
/// its origin is the middle of its footprint already.
enum Map3DRyoanji {
    static let latitude = 35.034492244216835, longitude = 135.71833547921727

    /// The 64 m corners round it, fitted under its gravel and its floors and,
    /// beyond, to the elevation tiles: as the map had them the ground was up
    /// to 6.6 m over them. The hill behind it begins one cell further north.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-ryoanji", latitude: latitude, longitude: longitude, corners: [
        (-47.97, 46.07, 97.05), (16.03, 46.07, 97.05), (-47.97, -17.93, 96.25), (16.03, -17.93, 96.35), (80.03, -17.93, 97),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-ryoanji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its foot 93.3 m over the sea wherever the ground at its middle (some
        // 96.5 m), as surveyed: its gravel is at 97.1 m.
        baseHeight: 100, sink: 6.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.paved,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the white of the Hojo's walls and its
        // gables. The Kuri's gable is the colour of the gravel, which is not to
        // shine, and stays dark with it. It has no glass.
        floodlit: [7],
        source: .packed(Map3DRyoanjiMesh.self),
        // Its neighbours against the Hojo and the Kuri, which are the map's.
        keeps: [(-29.9, 12.6), (33.7, 0.9), (16.1, 14.6)],
        // Its hull, for the track to keep clear of.
        body: [(-27.26, -17.67), (-27.84, -17.54), (-28.84, -3.27), (-24.12, 15.91), (1.02, 17.67), (27.66, 9.77), (28.84, -7.19), (-2.29, -15.92)],
        size: (57.68, 35.34, 17.01),
        clearsProps: true)
}
