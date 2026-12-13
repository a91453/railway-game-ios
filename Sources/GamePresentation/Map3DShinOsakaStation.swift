// Decision 1284 (KANSAI-4-HERO-STATIONS-INTEGRATE): Shin-Osaka Station
// (新大阪駅) on the Kansai map (`kansai`): JR West's ground-level JR Kyoto
// Line platforms (`jrwest:A`) under their canopies, the Midosuji Line's
// (`osakametro:M`) elevated island platform on its west side, and the
// Tokaido and Sanyo Shinkansen's five fourth-floor platforms (20 to 27)
// under five long roofs over the station body, with the 1964 south
// building: 454.22 m east–west by 399.00 m north–south, 25.08 m tall.
//
// Modelled by the local studio in headless Blender on MLIT's Project
// PLATEAU Osaka City 2025 LOD2 buildings (four merged, PDL 1.0:
// `3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）
// （https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）
// を加工して作成`), OpenStreetMap outlines and site photographs, reviewed by
// another maker (the private assets repository's
// `game-art-previews/docs/art/jp-station-shin-osaka-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-shin-osaka.md` there).
// Written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
// (``encoded``): the studio built it on east, north and up round
// (34.7336642, 135.5001544), its footprint's middle, the JR rails 0.05 m,
// the Midosuji Line's 5.90 m and the Shinkansen's 12.35 m over its foot.

import Map3DMeshData

/// Shin-Osaka Station on the Kansai map (decision 1284).
enum Map3DShinOsakaStation {
    /// aluPanel (cityConcreteWalls[4]), silverFrame (roof), wallCoolGrey
    /// (concreteWalls[0]), roofConcrete (cityConcreteWalls[5]), warmStone
    /// (cityConcreteWalls[3]), steelGrey (steel), roofSteel (cityRoofs[1]),
    /// graniteDark (slateRoofTile), arcadeShadow (arcade), brownSpandrel
    /// (cityRoofs[2]), concretePier (concrete), platformYellow
    /// (hallWalls[4]), windowPane (paneSky, vertical glazing lit at
    /// night): 13 existing ``Map3DPalette`` slots, as the studio's README
    /// lists them.
    static let palette: [UInt32] = [
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.roof,
        Map3DPalette.concreteWalls[0],
        Map3DPalette.cityConcreteWalls[5],
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.steel,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.concrete,
        Map3DPalette.hallWalls[4],
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-shin-osaka", map: "kansai",
        // The studio's origin, its footprint's middle already.
        latitude: 34.7336642, longitude: 135.5001544,
        palette: palette,
        glass: [12],
        encoded: encoded,
        // Its Midosuji Line rails (5.90 m) on the Midosuji Line's viaduct,
        // which the game lays 10 m over the station's ground (decision
        // 1273), what is between its JR platforms (1.10 m, kept) and those
        // rails stretched up to it, the Shinkansen's floor raised as much;
        // the Midosuji Line's and the Shinkansen's platforms are its own,
        // the JR Kyoto Line's stay the game's (it builds some of them).
        // Decision 1384: rails more than 15 m over its ground are the
        // Shinkansen's (the game lays their viaduct 18 m over it, the
        // Midosuji Line's 10 m) and are not the ones its 5.90 m rails
        // are put on: with them bought it stays on the Midosuji Line's.
        station: Map3DStationLandmark(railHeight: 5.9, suppressesPlatforms: .elevated, keepsBelow: 1.2, maxRailAboveGround: 15),
        // On the highest ground under it, a concrete base down to the
        // lowest (the drawn ground rises 2.0 m across it).
        plinth: Map3DPalette.concrete,
        // 454.22 m east–west by 399.00 m north–south, 25.08 m tall.
        size: (454.22, 399.00, 25.08))
}

extension Map3DShinOsakaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShinOsakaStationMesh.encoded }
}
