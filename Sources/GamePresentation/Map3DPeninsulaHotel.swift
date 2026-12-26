// The Peninsula Hong Kong (香港半島酒店), the 1928 colonial / Italianate seven-storey
// U-shaped wing around its south-facing forecourt and 1994 twin-crowned tower with
// rooftop helipad (117.7 m) at 22 Salisbury Road, Tsim Sha Tsui, on the Hong Kong
// map. Modelled by the local studio from photographs (the private assets repository's
// `game-art-previews/docs/art/hk-landmarks-peninsula-cfa-2026-12/revision-2`, #865;
// lessons in `docs/studio/lessons/hk-landmarks-peninsula-cfa.md`), turned 4.6°
// anticlockwise (+x along Salisbury Road) and written here by
// `tools/landmarks/glb_to_swift.py --centre --turn 4.6` (``encoded``).

import Map3DMeshData

/// The Peninsula Hong Kong (1928 / 1994).
enum Map3DPeninsulaHotel {
    /// stoneCream, stoneWarm, stoneBase, roofSlate, awningBlue, awningGreen,
    /// paneDark: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.terrazzo,
        Map3DPalette.concrete,
        Map3DPalette.roofSlate,
        Map3DPalette.canopy,
        Map3DPalette.gymGreen,
        Map3DPalette.shadedGlass,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-peninsula-hotel", map: "hongkong",
        // OSM way 709674355 minimum-bounding-box centre (22.2951705, 114.1717798)
        // plus `--centre` shift (+0.59 m east, -0.16 m north).
        latitude: 22.2951691, longitude: 114.1717855,
        palette: palette,
        glass: [6], floodlit: [1],
        encoded: encoded,
        // 88.00 m by 70.00 m turned 4.6° anticlockwise, 117.70 m to the helipad.
        size: (92.16, 76.53, 117.70))
}

extension Map3DPeninsulaHotel {
    static var encoded: [String: String] { Map3DMeshData.Map3DPeninsulaHotelMesh.encoded }
}
