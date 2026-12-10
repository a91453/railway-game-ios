// Decision 1284 (KANSAI-4-HERO-STATIONS-INTEGRATE): Hankyu's Osaka-umeda
// Station (阪急大阪梅田駅) on the Kansai map (`kansai`): the terminus of the
// Kyoto Main Line (`hankyu:HK`), its ten platforms and nine tracks on the
// third floor under the multi-span silver roof, the Hankyu Sanbangai and
// Chayamachi-exit base under them and the 17-storey Hankyu Terminal
// Building at its south end: 144.33 m east–west by 275.26 m
// north–south, 76.95 m tall.
//
// Modelled by the local studio in headless Blender on MLIT's Project
// PLATEAU Osaka City 2025 LOD2 buildings (PDL 1.0: `3D都市モデル（Project
// PLATEAU）大阪市（2025）（国土交通省／大阪市）
// （https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）
// を加工して作成`), OpenStreetMap outlines and site photographs, reviewed by
// another maker (the private assets repository's
// `game-art-previews/docs/art/jp-station-hankyu-osaka-umeda-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-hankyu-osaka-umeda.md`
// there). No company mark or lettering is drawn. Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``): the
// studio built it on east, north and up round (34.70523, 135.4983945),
// its footprint's middle, its rails 9.00 m over its foot.

import Map3DMeshData

/// Hankyu's Osaka-umeda Station on the Kansai map (decision 1284).
enum Map3DHankyuOsakaUmedaStation {
    /// warmStone (limestoneWarm), beigePanel (cityOfficeWalls[3]),
    /// concretePier (concrete), warmConcrete (cityConcreteWalls[3]),
    /// coolConcrete (cityConcreteWalls[5]), whiteClad (tileWhite),
    /// silverRoof (roof), metalRoof (tymetroRoof), steelGrey (steel),
    /// slateRoof (cityRoofs[1]), charcoalWall (slateRoofTile),
    /// arcadeShadow (arcade), hankyuMaroon (shopColours[6]), redBrick,
    /// platformDeck (terrazzo), platformSlab (trackPad), tactileStrip
    /// (gold), windowPane (paneSky, vertical glazing lit at night): 18
    /// existing ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.limestoneWarm,
        Map3DPalette.cityOfficeWalls[3],
        Map3DPalette.concrete,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.cityConcreteWalls[5],
        Map3DPalette.tileWhite,
        Map3DPalette.roof,
        Map3DPalette.tymetroRoof,
        Map3DPalette.steel,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.shopColours[6],
        Map3DPalette.redBrick,
        Map3DPalette.terrazzo,
        Map3DPalette.trackPad,
        Map3DPalette.gold,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-hankyu-osaka-umeda", map: "kansai",
        // The studio's origin, its footprint's middle already.
        latitude: 34.7052300, longitude: 135.4983945,
        palette: palette,
        glass: [17],
        encoded: encoded,
        // All ten of its platforms are its own, on its 9.00 m deck: every
        // generic platform slab of the game's Osaka-umeda is left out.
        station: Map3DStationLandmark(railHeight: 9.0, suppressesPlatforms: .all),
        // 144.33 m east–west by 275.26 m north–south, 76.95 m tall.
        size: (144.33, 275.26, 76.95))
}

extension Map3DHankyuOsakaUmedaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHankyuOsakaUmedaStationMesh.encoded }
}
