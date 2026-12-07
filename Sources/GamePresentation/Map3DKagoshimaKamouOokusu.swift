// The Great Camphor Tree of Kamō (蒲生の大クス / 蒲生的大楠) at Kamō
// Hachiman Shrine in Aira, Kagoshima, on the Japan map (the `fukuoka`
// pack): Japan's largest tree, a Special Natural Monument standing
// 30.00 m tall with buttress roots 33.5 m round. An AI-generated model
// (Meshy, from a written description only, no photograph), simplified
// and recoloured by the local studio (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/kagoshima-tree-kamou-ookusu-2026-12/revision-2`,
// #1110; lessons in `docs/studio/lessons/kagoshima-tree-kamou-ookusu.md`).
// Its iconic buttress-root cleft faces +x; turned 90° clockwise
// (`tools/landmarks/glb_to_swift.py --centre --turn -90`, ``encoded``)
// it faces due south (180°), toward the shrine's southern approach.
// On the map's 64 m terrain grid the ground under its root foot falls
// 2.13 m (28.54 to 30.66 m), so it stands on an embankment-coloured
// mossy earth plinth (`plinth: Map3DPalette.embankment`). Decision 1179.

import Map3DMeshData

/// The Great Camphor Tree of Kamō, Aira, Kagoshima (decision 1179).
enum Map3DKagoshimaKamouOokusu {
    /// trunk (barkMain), timberSiding (barkDark), embankment (rootMoss),
    /// crown (foliageSun), trackLawn (foliageMid), cityRoofs[3]
    /// (foliageDeep): all six existing ``Map3DPalette`` slots, as the
    /// studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.trunk,
        Map3DPalette.timberSiding,
        Map3DPalette.embankment,
        Map3DPalette.crown,
        Map3DPalette.trackLawn,
        Map3DPalette.cityRoofs[3].color,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-tree-kamou-ookusu", map: "fukuoka",
        // Kamō Hachiman Shrine precinct, Aira, Kagoshima (蒲生のクス).
        latitude: 31.7657639, longitude: 130.5694417,
        palette: palette,
        encoded: encoded,
        plinth: Map3DPalette.embankment,
        // Crown 33.00 m east–west by 31.09 m north–south after -90° turn;
        // 30.00 m tall.
        size: (33.00, 31.09, 30.00))
}

extension Map3DKagoshimaKamouOokusu {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaKamouOokusuMesh.encoded }
}
