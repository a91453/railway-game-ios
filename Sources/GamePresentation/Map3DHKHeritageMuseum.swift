import Map3DMeshData

/// The Hong Kong Heritage Museum (香港文化博物館) by the Shing Mun River in
/// Sha Tin, decision 2396: three rows of galleries under orange tiled roofs
/// round a courtyard, the theatre's double ridge and the two stair towers on
/// the river, from the author's studio's model, its shape checked against the
/// Lands Department's 3D Visualisation Map. Its outlines © OpenStreetMap
/// contributors, relation 1846636, ODbL 1.0.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DHKHeritageMuseum {
    static let latitude = 22.377141110469, longitude = 114.185320982223

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-hk-heritage-museum", map: "hongkong", latitude: latitude, longitude: longitude,
        // Its foot 1.85 m over the datum whatever the ground at its middle: the
        // studio's 0, 3 m over its foot, is at the surveyed 4.85 m.
        baseHeight: 8, sink: 6.15,
        palette: [
            Map3DPalette.arcade, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.slateRoofTile,
            Map3DPalette.paneSky, Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.tankSteel, Map3DPalette.bridge,
            Map3DPalette.patinaGreen, Map3DPalette.plaza, Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.redBrick,
        ],
        // Its windows, and the pale walls lit at night (decision 2242).
        glass: [5], floodlit: [1, 2],
        source: .packed(Map3DHKHeritageMuseumMesh.self),
        // The sheds beside it.
        keeps: [(-51.7, 70.2), (48.8, 56.8)],
        size: (154.22, 154.14, 42.88),
        clearsProps: true)

    /// The 64 m corners round it, fitted to the surveyed levels of the
    /// streets (``StreetLevelGrid``, 5.1 to 6 m) and a hand under the ground
    /// at its walls (5.2 m): the map's own levelled ground stands 4 m over
    /// them, and falls to the Shing Mun River's level under its southern
    /// front, whose coarse cells are land here.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-81.9, 98.1, 4.7), (-17.9, 98.1, 4.7), (46.1, 98.1, 6), (110.1, 98.1, 4.7),
            (-81.9, 34.1, 4.8), (-17.9, 34.1, 4.7), (46.1, 34.1, 4.7), (110.1, 34.1, 6),
            (-81.9, -29.9, 4.7), (-17.9, -29.9, 4.7), (46.1, -29.9, 4.7), (110.1, -29.9, 4.7),
            (-81.9, -93.9, 4.7), (-17.9, -93.9, 4.7), (46.1, -93.9, 4.7), (110.1, -93.9, 4.7),
        ],
        land: [(-50, -62), (14, -62), (78, -62), (142, -62), (-50, -126), (14, -126), (78, -126), (142, -126), (78, 2), (142, 2), (142, 66)])
}
