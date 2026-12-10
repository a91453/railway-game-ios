// Decision 1284 (KANSAI-4-HERO-STATIONS-INTEGRATE): Osaka Station (大阪駅,
// Osaka Station City) on the Kansai map (`kansai`): JR West's elevated
// through station of the JR Kyoto and Kobe Lines (`jrwest:A`) and the
// Osaka Loop Line, its six island platforms (1 to 11) on a viaduct under
// the 183 m S-curved Great Roof between the 28-storey North Gate Building
// (its terracotta core) and the 27-storey South Gate Building (its silver
// tower, stepped 15-storey hall and curved south-east corner), with the
// two fifth-floor Toki-no-Hiroba truss bridges and the third-floor
// crossing concourse: 365.62 m east–west by 291.88 m north–south, 153.11 m
// tall.
//
// Modelled by the local studio in headless Blender from OpenStreetMap
// outlines and site photographs, the two towers' heights and setbacks
// checked against MLIT's Project PLATEAU Osaka City 2025 LOD2 buildings
// (PDL 1.0: `3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）
// （https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）
// を加工して作成`), reviewed by another maker (the private assets
// repository's `game-art-previews/docs/art/jp-station-osaka-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-osaka.md` there). Written here
// by `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``): the
// studio built it on east, north and up round the station's point
// (34.7025, 135.4961111), its rails 7.00 m over its foot; `--centre`
// moved its footprint's middle 67.07 m west and 0.44 m south of that.

import Map3DMeshData

/// Osaka Station on the Kansai map (decision 1284).
enum Map3DOsakaStation {
    /// whiteClad (tileWhite), creamRoof (tankWhite), concretePier
    /// (concrete), silverPanel (tymetroSilver), warmStone (limestoneWarm),
    /// platformDeck (terrazzo), tanClad (forecourt), terracottaCore
    /// (taipeiTempleWallDarkwood), warmTimber (timber), steelGrey (steel),
    /// silverRoof (roof), mullionSteel (tymetroSteel), arcadeShadow
    /// (arcade), charcoalWall (slateRoofTile), darkLouver (tymetroDark),
    /// skyCanopy (commPanelGlass), windowPane (paneSky, vertical glazing
    /// lit at night), tactileStrip (thirdRailCover): 18 existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.tankWhite,
        Map3DPalette.concrete,
        Map3DPalette.tymetroSilver,
        Map3DPalette.limestoneWarm,
        Map3DPalette.terrazzo,
        Map3DPalette.forecourt,
        Map3DPalette.taipeiTempleWallDarkwood,
        Map3DPalette.timber,
        Map3DPalette.steel,
        Map3DPalette.roof,
        Map3DPalette.tymetroSteel,
        Map3DPalette.arcade,
        Map3DPalette.slateRoofTile,
        Map3DPalette.tymetroDark,
        Map3DPalette.commPanelGlass,
        Map3DPalette.paneSky,
        Map3DPalette.thirdRailCover,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-osaka", map: "kansai",
        // The studio's origin (34.7025, 135.4961111) moved by `--centre`.
        latitude: 34.7024960, longitude: 135.4953782,
        palette: palette,
        glass: [16],
        encoded: encoded,
        // Its six JR platforms are its own, on its 7.00 m viaduct: every
        // generic platform slab of the game's Osaka is left out.
        station: Map3DStationLandmark(railHeight: 7.0, suppressesPlatforms: .all),
        // On the highest ground under it, a concrete base down to the
        // lowest (the drawn ground rises 1.0 m across it).
        plinth: Map3DPalette.concrete,
        // 365.62 m east–west by 291.88 m north–south, 153.11 m tall.
        size: (365.62, 291.88, 153.11))
}

extension Map3DOsakaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaStationMesh.encoded }
}
