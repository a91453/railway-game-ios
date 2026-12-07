// The waterfront Victorian resort hotel on Lantau's Penny's Bay south-east
// shore (海濱維多利亞度假酒店), south of the fairy-tale park on the `hongkong`
// map: a 286.94 m by 155.44 m complex (40.02 m tall) with steep deep-red tiled
// pitched roofs, corner turrets and dormer gables over warm-white colonnaded
// wings and regular vertical window bands.
//
// Rebuilt by the local studio in headless Blender from the Hong Kong SAR
// Government Lands Department 3D Visualisation Map non-textured individualised
// model (`10-NE-21A`, `BUILDING/B225861878301063C1`, CSDI Terms and Conditions
// of Use: https://portal.csdi.gov.hk/csdi-webpage/doc/TNC) and checked against
// OpenStreetMap footprints (ODbL 1.0) (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/hk-resort-hotels-2026-12/revision-4`, #1149;
// lessons in `docs/studio/lessons/hk-resort-hotels.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``, without `--centre`)
// so the model stays aligned to the Lands Department anchor
// (22.3078093, 114.0438333). Decision 1198 (decision 1110 §7: neutral
// geographic/architectural naming only).

import Map3DMeshData

/// Penny's Bay waterfront Victorian resort hotel on Lantau, Hong Kong (decision 1198).
enum Map3DHKResortHotelVictorian {
    /// concrete (flat roofs), heritageBrick (pitched roofs and turrets),
    /// paneSkyGlass (paneSky, vertical glazing lit at night), slateRoofTile
    /// (eave soffits), terrazzo (warm-white walls and colonnades): all five
    /// existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.heritageBrick,
        Map3DPalette.paneSky,
        Map3DPalette.slateRoofTile,
        Map3DPalette.terrazzo,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-resort-hotel-victorian", map: "hongkong",
        // Lands Department GLTF0 anchor (HK1980 822559.72, 818766.53; no `--centre` shift).
        latitude: 22.3078093, longitude: 114.0438333,
        palette: palette,
        // `paneSkyGlass` faces are strictly vertical window strips, lit at night.
        glass: [2],
        encoded: encoded,
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // 4.06 m across the 286.94 m × 155.44 m waterfront footprint (5.98–10.04 m;
        // 6.03 m below the highest point from the body's lowest seaward corner).
        // Stand the hotel on the highest ground under its foot and skirt the
        // seaward side in matching warm limestone.
        plinth: Map3DPalette.limestoneWarm,
        // 286.94 m east–west by 155.44 m north–south, 40.02 m tall.
        size: (286.94, 155.44, 40.02))
}

extension Map3DHKResortHotelVictorian {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKResortHotelVictorianMesh.encoded }
}
