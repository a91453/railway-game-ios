// Court of Final Appeal Building / Old Supreme Court (香港終審法院大樓), the 1912
// statutory monument with two-storey granite arcades on all four sides, dark hipped
// roofs, central slate-clad dome with granite lantern and bronze Tudor crown (40.0 m),
// and west pediment crowned by blindfolded Themis facing Statue Square at 8 Jackson
// Road, Central, on the Hong Kong map. Modelled by the local studio from photographs
// (the private assets repository's
// `game-art-previews/docs/art/hk-landmarks-peninsula-cfa-2026-12/revision-2`, #865;
// lessons in `docs/studio/lessons/hk-landmarks-peninsula-cfa.md`), turned 15.7°
// clockwise to match OSM way 42293414 and written here by
// `tools/landmarks/glb_to_swift.py --centre --turn -15.7` (``encoded``).

import Map3DMeshData

/// Hong Kong Court of Final Appeal Building (1912).
enum Map3DCourtOfFinalAppeal {
    /// graniteMain, graniteShade, roofDark, domeSlate, crownBronze, paneDark,
    /// dark: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.granite,
        Map3DPalette.stone,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.trackInsulator,
        Map3DPalette.slatGold,
        Map3DPalette.shadedGlass,
        Map3DPalette.dark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-court-of-final-appeal", map: "hongkong",
        // OSM way 42293414 minimum-bounding-box centre (22.2809120, 114.1603575)
        // plus `--centre` shift (+0.57 m east, -0.17 m north).
        latitude: 22.2809105, longitude: 114.1603630,
        palette: palette,
        glass: [5], floodlit: [0], glowing: [4],
        encoded: encoded,
        // 38.00 m by 70.00 m turned 15.7° clockwise, 40.00 m to the Tudor crown.
        size: (54.37, 77.35, 40.00))
}

extension Map3DCourtOfFinalAppeal {
    static var encoded: [String: String] { Map3DMeshData.Map3DCourtOfFinalAppealMesh.encoded }
}
