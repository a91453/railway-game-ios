// Terukuni Shrine Haiden and cloister (照國神社拜殿), the 1958 copper-roofed
// worship hall, courtyard cloister and main hall at the foot of Shiroyama on
// the Fukuoka map. Modelled by the local studio from photographs and OSM
// relation 19656461 (the private assets repository's
// `game-art-previews/docs/art/kagoshima-historic-landmarks-2026-12/revision-3`;
// lessons in `docs/studio/lessons/kagoshima-historic-landmarks.md`), turned
// 58.4° anticlockwise (+x along 31.6°, -y facing 121.6° along the south-east
// approach) and written by
// `tools/landmarks/glb_to_swift.py --centre --turn 58.4` (``encoded``).

import Map3DMeshData

/// Terukuni Shrine worship hall and cloister in Kagoshima.
enum Map3DKagoshimaTerukuniHaiden {
    /// portal, tileWhite, blushStone, dark, copper, roofSage, blushCream:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.portal,
        Map3DPalette.tileWhite,
        Map3DPalette.houseWalls[6].color,
        Map3DPalette.dark,
        Map3DPalette.gymGreen,
        Map3DPalette.houseWalls[7].color,
        Map3DPalette.houseWalls[1].color,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-terukuni-haiden", map: "fukuoka",
        // OSM relation 19656461 minimum-bounding-box centre (31.5946099,
        // 130.5502669) plus `--centre` shift (+6.98 m east, -4.08 m north).
        latitude: 31.5945730, longitude: 130.5503405,
        palette: palette,
        floodlit: [1],
        encoded: encoded,
        size: (61.95, 63.39, 13.00))
}

extension Map3DKagoshimaTerukuniHaiden {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaTerukuniHaidenMesh.encoded }
}
