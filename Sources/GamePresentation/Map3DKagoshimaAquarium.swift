// Io World Kagoshima City Aquarium (いおワールドかごしま水族館), the 1997
// five-storey waterfront aquarium with orthogonal pointed-arch metal cross-gables
// (31.0 m), white walls with red horizontal lines and sky-blue tiled two-storey
// podium on the Fukuoka map. Modelled by the local studio from photographs and
// OSM way 196458884 (the private assets repository's
// `game-art-previews/docs/art/kagoshima-harbor-civic-landmarks-2026-12/revision-2`;
// lessons in `docs/studio/lessons/kagoshima-harbor-civic-landmarks.md`), turned
// 1.9° anticlockwise (+x along 88.1° toward Kinko Bay, -x facing the entrance
// plaza) and written by `tools/landmarks/glb_to_swift.py --centre --turn 1.9` (``encoded``).

import Map3DMeshData

/// Io World Kagoshima City Aquarium.
enum Map3DKagoshimaAquarium {
    /// tankSteel, steel, tileWhite, trainRed, aquaBlue, concrete, roof, dark:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tankSteel,
        Map3DPalette.steel,
        Map3DPalette.tileWhite,
        Map3DPalette.trainRed,
        Map3DPalette.tinRoofs[0],
        Map3DPalette.concrete,
        Map3DPalette.roof,
        Map3DPalette.dark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-aquarium", map: "fukuoka",
        // OSM way 196458884 minimum-bounding-box centre (31.5959928,
        // 130.5644817) plus `--centre` shift (+0.60 m east, +1.08 m north).
        latitude: 31.5960026, longitude: 130.5644880,
        palette: palette,
        glass: [7], floodlit: [2],
        encoded: encoded,
        size: (123.31, 84.79, 31.00))
}

extension Map3DKagoshimaAquarium {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaAquariumMesh.encoded }
}
