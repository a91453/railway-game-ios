// Terukuni Shrine Otorii (照國神社大鳥居), the 20 m tall white reinforced-concrete
// Myojin torii spanning the shrine approach 151 m south-east of the Haiden on
// the Fukuoka map. Modelled by the local studio from photographs and OSM node
// 877252402 (the private assets repository's
// `game-art-previews/docs/art/kagoshima-historic-landmarks-2026-12/revision-3`;
// lessons in `docs/studio/lessons/kagoshima-historic-landmarks.md`), turned
// 58.4° anticlockwise (+x along 31.6° perpendicular to the approach, -y facing
// 121.6° toward the city) and written by
// `tools/landmarks/glb_to_swift.py --centre --turn 58.4` (``encoded``).

import Map3DMeshData

/// Terukuni Shrine white concrete Otorii gate in Kagoshima.
enum Map3DKagoshimaTerukuniTorii {
    /// portal, tileWhite: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.portal,
        Map3DPalette.tileWhite,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-terukuni-torii", map: "fukuoka",
        // OSM node 877252402 (31.5939840, 130.5517689; `--centre` shift 0.00 m).
        latitude: 31.5939840, longitude: 130.5517689,
        palette: palette,
        floodlit: [1],
        encoded: encoded,
        size: (19.28, 28.60, 20.00))
}

extension Map3DKagoshimaTerukuniTorii {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaTerukuniToriiMesh.encoded }
}
