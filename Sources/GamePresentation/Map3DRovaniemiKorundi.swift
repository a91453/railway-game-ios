import Map3DMeshData

/// Decision 1965: Korundi House of Culture: the brick post bus garage of 1933
/// with its bay window and east wing, the art museum added to it and the rust
/// brown concert hall in its yard. Modelled by the local studio on the
/// National Land Survey of Finland's Buildings 3D (2022, CC BY 4.0),
/// photographs and OpenStreetMap's outline (way 154893241, ODbL), and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre
/// --slope=-0.0143,0.0109 --feet-deeper 0.25` (``encoded``). A registered
/// landmark (decision 895).
enum Map3DRovaniemiKorundi {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-korundi", map: "rovaniemi",
        // The studio's origin is 66.5009250, 25.7185411; the footprint's middle
        // 0.47 m east and 9.21 m north of it.
        latitude: 66.5010079, longitude: 25.71855171,
        // The ground falls 1 m to the south-east: the model falls with it, its
        // floors 0.11 m over the ground.
        sink: 1.05,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.concrete, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.cityRoof, Map3DPalette.trunk, Map3DPalette.patinaGreen,
                  Map3DPalette.terracottaTile, Map3DPalette.tankSteel, Map3DPalette.arcade, Map3DPalette.ground,
                  Map3DPalette.paneSky],
        glass: [12],
        encoded: encoded,
        // 14.10 m over its ground floor; the rest is the slope and its feet.
        size: (76.94, 122.02, 14.85))
}

extension Map3DRovaniemiKorundi {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiKorundiMesh.encoded }
}
