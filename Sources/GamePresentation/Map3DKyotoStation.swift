// Decision 1284 (KANSAI-4-HERO-STATIONS-INTEGRATE): Kyoto Station (京都駅)
// on the Kansai map (`kansai`): the 1997 station building along Karasuma
// exit (its aluminium frame, blue curtain-wall glass, the central canyon
// and its skyway, the hotel and the department store), the ground-level
// JR platforms (0, 2 and 3, 4 to 10) of the JR Kyoto Line (`jrwest:A`)
// behind it and the Tokaido Shinkansen's elevated platforms 11 to 14
// under their long roofs on the Hachijo side: 509.63 m east–west by
// 217.43 m north–south, 67.88 m tall.
//
// Modelled by the local studio in headless Blender on MLIT's Project
// PLATEAU Kyoto City 2025 LOD2 buildings (PDL 1.0: `3D都市モデル（Project
// PLATEAU）京都市（2025）（国土交通省／京都市）
// （https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025）
// を加工して作成`), OpenStreetMap outlines and site photographs, reviewed by
// another maker (the private assets repository's
// `game-art-previews/docs/art/jp-station-kyoto-2026-12/revision-2`, lessons
// in `docs/studio/lessons/jp-station-kyoto.md` there). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre`: the
// studio built it on east, north and up round (34.9854853, 135.7585846),
// its Shinkansen rails 11.50 m over its foot; `--centre` moved its
// footprint's middle 3.36 m east and 10.45 m south of that.

import Map3DMeshData

/// Kyoto Station on the Kansai map (decision 1284).
enum Map3DKyotoStation {
    /// aluPanel (cityConcreteWalls[4]), silverFrame (roof), wallCoolGrey
    /// (concreteWalls[0]), roofConcrete (cityConcreteWalls[5]), warmStone
    /// (cityConcreteWalls[3]), steelGrey (steel), roofSteel (cityRoofs[1]),
    /// graniteDark (slateRoofTile), arcadeShadow (arcade), concretePier
    /// (concrete), platformYellow (hallWalls[4]), skyCanopy
    /// (officeWalls[0]), windowPane (paneSky) and curtainPane
    /// (hallRoofs[3]), the two vertical glazings lit at night: 14 existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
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
        Map3DPalette.concrete,
        Map3DPalette.hallWalls[4],
        Map3DPalette.officeWalls[0],
        Map3DPalette.paneSky,
        Map3DPalette.hallRoofs[3],
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-kyoto", map: "kansai",
        // The studio's origin (34.9854853, 135.7585846) moved by `--centre`.
        latitude: 34.9853914, longitude: 135.7586214,
        palette: palette,
        glass: [12, 13],
        source: .packed(Map3DKyotoStationMesh.self),
        // Its Shinkansen platforms 11 to 14 stand 11.50 m up; the JR
        // Kyoto Line's on the ground stay the game's (it builds 0 and 2
        // to 10, not the San'in Line's or Kintetsu's).
        // Decision 2442: no strip on the one track the model had no
        // platform beside while it was cut for the game's (`unfilled`).
        station: Map3DStationLandmark(railHeight: 11.5, suppressesPlatforms: .elevated, ownsPlatforms: true, clearsGroundPlatforms: true,
                                      unfilled: [(-16.7, -69.0)]),
        // On the highest ground under it, a concrete base down to the
        // lowest (Kyoto's ground falls 2.7 m across it to the south).
        plinth: Map3DPalette.concrete,
        // 509.63 m east–west by 217.43 m north–south, 67.88 m tall.
        size: (509.63, 217.43, 67.88))
}
