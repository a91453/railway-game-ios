import Map3DMeshData

/// Ninnaji (仁和寺) in Omuro, Kyoto, decision 2414, the middle of the World
/// Heritage temple: from south to north the vermilion middle gate with the
/// way through it, the five-storey pagoda, the Kondo under its great hipped
/// and gabled roof on a raised floor, and the bell tower on its flared skirt,
/// from the author's studio's model. Its outlines and place © OpenStreetMap
/// contributors, ODbL 1.0; its ground from the Geospatial Information
/// Authority of Japan's elevation tiles; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.1 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DNinnaji {
    static let latitude = 35.030371524749626, longitude = 135.71381342206485

    /// The 64 m corners round it, fitted to the floors its four buildings
    /// stand on and, beyond, to the elevation tiles: as the map had them the
    /// ground was 1.5 to 2.2 m under their bases.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-ninnaji", latitude: latitude, longitude: longitude, corners: [
        (-83.51, 57.08, 89.7), (-83.51, 121.08, 95.1), (-19.51, -134.92, 77.9), (-19.51, -70.92, 83.5), (-19.51, 57.08, 88.1),
        (-19.51, 121.08, 91.3), (44.49, -134.92, 77.5), (44.49, -70.92, 82.8), (44.49, -6.92, 85.5), (44.49, 57.08, 87.5),
        (44.49, 121.08, 94.3), (108.49, -70.92, 82.1), (108.49, -6.92, 85.3),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-ninnaji", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its foot 78.3 m over the sea wherever the ground at its middle (some
        // 86 m), as surveyed: its floors are at 82.1 to 90.1 m.
        baseHeight: 100, sink: 21.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): its vermilion posts, the white plaster
        // and the galleries, under roofs that stay dark. It has no glass.
        floodlit: [3, 5, 10, 11],
        source: .packed(Map3DNinnajiMesh.self),
        // Its hull, for the trees to keep off; the other halls of the temple
        // and its houses between them are the map's.
        body: [(-6.89, -92.75), (-58.6, 58.71), (-58.58, 60.98), (-58.49, 68.39), (-58.46, 70.67), (-15.99, 92.75), (10.41, 92.43), (16.61, 92.35), (58.53, -8.35), (58.59, -18.72), (58.6, -21.15), (5.55, -92.67), (3.19, -92.69)],
        size: (117.20, 185.50, 43.22),
        clearsProps: true)
}
