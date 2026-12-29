import Map3DMeshData

/// Decision 1965: Rovaniemi's Aalto Center: Lappia Hall with its waves of
/// roof and the city hall with its council chamber, round the paved square
/// between them and the city library, which has a finer model of its own
/// since decision 2396 (``Map3DRovaniemiLibrary``; its parts here were taken
/// out by `tools/landmarks/drop_parts.py`). Modelled by
/// the local studio on the National Land Survey of Finland's Buildings 3D
/// (2022, CC BY 4.0) and OpenStreetMap's outlines (ways 49921713 and
/// 49921959, ODbL), and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.2 --centre --slope=-0.0005,0.0177 --feet-deeper 0.75`.
/// A registered landmark (decision 895).
enum Map3DRovaniemiAaltoCenter {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-aalto-center", map: "rovaniemi",
        // The studio's origin is 66.4967, 25.7224; the footprint's middle
        // 19.59 m east and 1.78 m north of it.
        latitude: 66.49671602, longitude: 25.72284222,
        // The ground rises 3 m from the south to the north: the model rises
        // with it, its floors 0.14 m over the ground.
        sink: 2.35,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.roof, Map3DPalette.concrete,
                  Map3DPalette.arcade, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paneSky,
                  Map3DPalette.timber, Map3DPalette.redBrick],
        glass: [8],
        source: .packed(Map3DRovaniemiAaltoCenterMesh.self),
        // 18.97 m over its square; the rest is the slope and its feet.
        size: (295.96, 161.27, 22.62))
}
