// The expedition courtyard resort hotel on Lantau's Penny's Bay south-central
// shore (探險庭院度假酒店), south of the fairy-tale park on the `hongkong` map:
// a 206.00 m by 195.94 m U-winged courtyard complex (27.51 m tall) with warm
// sandy-ochre facades, paler cylindrical corner towers, deep-eaved dark brown
// lobby roofs, timber horizontal bands and blue-grey vertical window strips.
//
// Rebuilt by the local studio in headless Blender from the Hong Kong SAR
// Government Lands Department 3D Visualisation Map non-textured individualised
// model (`10-NW-25B`, `BUILDING/B219831875701063C2`, CSDI Terms and Conditions
// of Use: https://portal.csdi.gov.hk/csdi-webpage/doc/TNC) and checked against
// OpenStreetMap footprints (ODbL 1.0) (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/hk-resort-hotels-2026-12/revision-4`, #1149;
// lessons in `docs/studio/lessons/hk-resort-hotels.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``, without `--centre`)
// so the model stays aligned to the Lands Department anchor
// (22.3074309, 114.0382341). Decision 1198 (decision 1110 §7: neutral
// geographic/architectural naming only).

import Map3DMeshData

/// Penny's Bay expedition courtyard resort hotel on Lantau, Hong Kong (decision 1198).
enum Map3DHKResortHotelLodge {
    /// ballast (flat mechanical roofs), cityRoofs2 (cityRoofs[2], curved lobby
    /// roof and deep eaves), paneSkyGlass (paneSky, vertical glazing lit at
    /// night), plaza (warm sandy walls), terrazzo (cylindrical corner towers),
    /// timber (horizontal bands and posts), trunk (under-eave timber soffits):
    /// all seven existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.ballast,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.paneSky,
        Map3DPalette.plaza,
        Map3DPalette.terrazzo,
        Map3DPalette.timber,
        Map3DPalette.trunk,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-resort-hotel-lodge", map: "hongkong",
        // Lands Department GLTF0 anchor (HK1980 821982.75, 818725.16; no `--centre` shift).
        latitude: 22.3074309, longitude: 114.0382341,
        palette: palette,
        // `paneSkyGlass` faces are strictly vertical window strips, lit at night.
        glass: [2],
        encoded: encoded,
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // 1.20 m across the 206.00 m × 195.94 m courtyard footprint (6.43–7.63 m;
        // 2.79 m below the highest point from the body's lowest corner). Stand
        // the hotel on the highest ground under its foot and skirt the downhill
        // side in matching warm limestone terrace stone.
        plinth: Map3DPalette.limestoneWarm,
        // 206.00 m east–west by 195.94 m north–south, 27.51 m tall.
        size: (206.00, 195.94, 27.51))
}

extension Map3DHKResortHotelLodge {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKResortHotelLodgeMesh.encoded }
}
