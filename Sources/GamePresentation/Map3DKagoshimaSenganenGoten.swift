// Sengan-en Goten (仙巖園御殿), the 1884 single-storey shoin-zukuri residence
// facing Kinko Bay and Sakurajima on the Kagoshima end of the Fukuoka map.
// Modelled by the local studio from photographs and OSM relation 9476167
// (the private assets repository's
// `game-art-previews/docs/art/kagoshima-historic-landmarks-2026-12/revision-3`;
// lessons in `docs/studio/lessons/kagoshima-historic-landmarks.md`), turned
// 1.3° clockwise (+x along 91.3°, -y facing south toward the garden) and
// written by `tools/landmarks/glb_to_swift.py --centre --turn -1.3` (``encoded``).

import Map3DMeshData

/// Sengan-en Goten (Shimadzu residence) in Kagoshima.
enum Map3DKagoshimaSenganenGoten {
    /// woodDark, tileWhite, dark, slate: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.tileWhite,
        Map3DPalette.dark,
        Map3DPalette.cityRoofs[1].color,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-senganen-goten", map: "fukuoka",
        // OSM relation 9476167 minimum-bounding-box centre (31.6187939,
        // 130.5801096) plus `--centre` shift (+0.07 m east, +0.08 m north).
        latitude: 31.6187946, longitude: 130.5801103,
        palette: palette,
        floodlit: [1],
        encoded: encoded,
        size: (74.47, 36.23, 6.20))
}

extension Map3DKagoshimaSenganenGoten {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaSenganenGotenMesh.encoded }
}
