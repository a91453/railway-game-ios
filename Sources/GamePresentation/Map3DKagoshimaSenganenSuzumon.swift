// Sengan-en Suzumon (仙巖園錫門), the vermilion gate with silver-white tin-tiled
// roofs standing 51 m south-west of the Goten residence on the Fukuoka map.
// Modelled by the local studio from photographs and OSM way 400577223
// (the private assets repository's
// `game-art-previews/docs/art/kagoshima-historic-landmarks-2026-12/revision-3`;
// lessons in `docs/studio/lessons/kagoshima-historic-landmarks.md`), turned
// 3.1° anticlockwise (+x along 86.9°, -y facing south) and written by
// `tools/landmarks/glb_to_swift.py --centre --turn 3.1` (``encoded``).

import Map3DMeshData

/// Sengan-en Suzumon (Tin Gate) in Kagoshima.
enum Map3DKagoshimaSenganenSuzumon {
    /// portal, templeRidge, tankSteel, dark: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.portal,
        Map3DPalette.templeRidge,
        Map3DPalette.tankSteel,
        Map3DPalette.dark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-senganen-suzumon", map: "fukuoka",
        // OSM way 400577223 minimum-bounding-box centre (31.6183811,
        // 130.5798652; `--centre` shift 0.00 m).
        latitude: 31.6183811, longitude: 130.5798652,
        palette: palette,
        floodlit: [1],
        encoded: encoded,
        size: (7.70, 3.84, 4.80))
}

extension Map3DKagoshimaSenganenSuzumon {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaSenganenSuzumonMesh.encoded }
}
