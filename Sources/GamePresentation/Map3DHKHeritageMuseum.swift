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
        sink: 3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.slateRoofTile,
            Map3DPalette.paneSky, Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.tankSteel, Map3DPalette.bridge,
            Map3DPalette.patinaGreen, Map3DPalette.plaza, Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.redBrick,
        ],
        // Its windows, and the pale walls lit at night (decision 2242).
        glass: [5], floodlit: [1, 2],
        source: .packed(Map3DHKHeritageMuseumMesh.self),
        size: (154.22, 154.14, 42.88),
        clearsProps: true)
}
