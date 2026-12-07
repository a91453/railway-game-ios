// The modern Art Deco waterfront resort hotel on Lantau's Penny's Bay
// south-west shore (現代海濱度假酒店), south-west of the fairy-tale park on
// the `hongkong` map: a 174.25 m by 155.50 m complex (39.83 m tall, including
// its two low north service wings) with warm-white vertical fins, sky-blue
// curved wing ends and corner bays, blue-grey parapet trim bands and regular
// vertical window strips.
//
// Rebuilt by the local studio in headless Blender from the Hong Kong SAR
// Government Lands Department 3D Visualisation Map non-textured individualised
// models (`10-NW-25B`, main block `BUILDING/B218051890801063C0` plus north low
// wings `B218421892801062G0` and `B217711891301062G0`, CSDI Terms and
// Conditions of Use: https://portal.csdi.gov.hk/csdi-webpage/doc/TNC) and
// checked against OpenStreetMap footprints (ODbL 1.0)
// (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/hk-resort-hotels-2026-12/revision-4`, #1149;
// lessons in `docs/studio/lessons/hk-resort-hotels.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``, without `--centre`)
// so the model stays aligned to the Lands Department anchor
// (22.3089386, 114.0367144). Decision 1198 (decision 1110 §7: neutral
// geographic/architectural naming only, with no character motifs or signage).

import Map3DMeshData

/// Penny's Bay modern Art Deco waterfront resort hotel on Lantau, Hong Kong (decision 1198).
enum Map3DHKResortHotelArtDeco {
    /// concrete (soffits and base), officeWalls0 (officeWalls[0], blue-grey
    /// roof-edge trim bands), paneSkyGlass (paneSky, vertical glazing lit at
    /// night), roof (flat roofs), terrazzo (warm-white walls and vertical
    /// fins), water (sky-blue wing ends, corner bays and pilasters): all six
    /// existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.officeWalls[0],
        Map3DPalette.paneSky,
        Map3DPalette.roof,
        Map3DPalette.terrazzo,
        Map3DPalette.water,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-resort-hotel-artdeco", map: "hongkong",
        // Lands Department GLTF0 anchor (HK1980 821826.31, 818892.25; no `--centre` shift).
        latitude: 22.3089386, longitude: 114.0367144,
        palette: palette,
        // `paneSkyGlass` faces are strictly vertical window strips, lit at night.
        glass: [2],
        encoded: encoded,
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // 0.65 m across the 174.25 m × 155.50 m footprint (8.35–9.00 m; 1.02 m
        // below the highest point from the body's lowest corner). Stand the
        // hotel on the highest ground under its foot and skirt the downhill
        // side in matching concrete.
        plinth: Map3DPalette.concrete,
        // 174.25 m east–west by 155.50 m north–south, 39.83 m tall.
        size: (174.25, 155.50, 39.83))
}

extension Map3DHKResortHotelArtDeco {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKResortHotelArtDecoMesh.encoded }
}
