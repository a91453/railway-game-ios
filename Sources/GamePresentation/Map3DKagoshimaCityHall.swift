// Kagoshima City Hall Main Building (鹿兒島市役所本館), the 1937 three-storey
// sand-tiled historic city hall facing the tramway with its Art Deco vertical
// ribs, triple-arch porte-cochere and stepped central tower (28.5 m with mast)
// on the Fukuoka map. Modelled by the local studio from photographs and OSM
// relation 19676112 (the private assets repository's
// `game-art-previews/docs/art/kagoshima-harbor-civic-landmarks-2026-12/revision-2`;
// lessons in `docs/studio/lessons/kagoshima-harbor-civic-landmarks.md`), turned
// 27.6° clockwise (+x along 117.6° facing the tramway) and written by
// `tools/landmarks/glb_to_swift.py --centre --turn -27.6` (``encoded``).

import Map3DMeshData

/// Kagoshima City Hall Main Building (1937).
enum Map3DKagoshimaCityHall {
    /// sandTile, sandTrim, terrazzo, tileWhite, roof, dark, copper, steel:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.houseWalls[4].color,
        Map3DPalette.houseWalls[3].color,
        Map3DPalette.terrazzo,
        Map3DPalette.tileWhite,
        Map3DPalette.roof,
        Map3DPalette.dark,
        Map3DPalette.gymGreen,
        Map3DPalette.steel,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-city-hall", map: "fukuoka",
        // OSM relation 19676112 minimum-bounding-box centre (31.5967920,
        // 130.5571932) plus `--centre` shift (+4.34 m east, -2.53 m north).
        latitude: 31.5967691, longitude: 130.5572390,
        palette: palette,
        glass: [7], floodlit: [3],
        encoded: encoded,
        size: (74.32, 79.55, 28.50))
}

extension Map3DKagoshimaCityHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaCityHallMesh.encoded }
}
