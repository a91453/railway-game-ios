import Map3DMeshData

/// Decision 1965: Rovaniemi's Aalto Center: the city hall with its council
/// chamber and the paved square between it, the city library and Lappia
/// Hall, which have finer models of their own since decisions 2396 and 2404
/// (``Map3DRovaniemiLibrary``, ``Map3DLappiaHall``; their parts here were
/// taken out by `tools/landmarks/drop_parts.py`). Modelled by
/// the local studio on the National Land Survey of Finland's Buildings 3D
/// (2022, CC BY 4.0) and OpenStreetMap's outline (way 49921959, ODbL), and
/// written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.2 --centre --slope=-0.0005,0.0177 --feet-deeper 0.75`.
/// A registered landmark (decision 895).
enum Map3DRovaniemiAaltoCenter {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-aalto-center", map: "rovaniemi",
        // The studio's origin is 66.4967, 25.7224; the footprint's middle
        // 47.07 m east and 13.20 m south of it (19.59 m east and 1.78 m north
        // while Lappia Hall was part of it).
        latitude: 66.49658116, longitude: 25.72346254,
        // The ground rises 3 m from the south to the north: the model rises
        // with it, its floors 0.14 m over the ground.
        sink: 2.04,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.concrete,
                  Map3DPalette.arcade, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paneSky,
                  Map3DPalette.timber, Map3DPalette.redBrick],
        glass: [7],
        source: .packed(Map3DRovaniemiAaltoCenterMesh.self),
        size: (241, 131.3, 18.83))
}
