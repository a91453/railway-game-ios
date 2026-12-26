import Map3DMeshData

/// Decision 907: Rovaniemi Church (Rovaniemen kirkko): a steep dark roof
/// over cream walls and the tall spire at one corner. Modelled by the
/// local studio from photographs (the private assets repository's
/// `game-art-previews/docs/art/rovaniemi-landmarks-2026-11/revision-4`,
/// #226), turned 178.2° as OpenStreetMap's outline, its tower to the west,
/// and written here by `tools/landmarks/glb_to_swift.py` (``encoded``).
enum Map3DRovaniemiChurch {
    static let registration = Map3DLandmarkRegistration(
        id: "rovaniemi-church", map: "rovaniemi",
        // The middle of OpenStreetMap's outline.
        latitude: 66.4946115, longitude: 25.7287903,
        // stone (the base), wallCream, roofDark, dark (doors, the porch's
        // roof), glass, gold (the cross).
        palette: [Map3DPalette.stone, Map3DPalette.limestoneWarm, Map3DPalette.slateRoofTile, Map3DPalette.dark,
                  Map3DPalette.paneSky, Map3DPalette.gold],
        glass: [4], glowing: [5],
        encoded: encoded,
        size: (56.83, 29.19, 53.7))
}

extension Map3DRovaniemiChurch {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiChurchMesh.encoded }
}
