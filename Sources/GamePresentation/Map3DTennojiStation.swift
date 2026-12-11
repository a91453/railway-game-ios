// Decision 1293 (KANSAI-4-STATIONS-SOUTH-INTEGRATE): JR Tennoji Station
// (天王寺駅) on the Kansai map (`kansai`): on two levels, the Osaka Loop
// and Yamatoji Lines' platforms in the open cutting and the Hanwa Line's
// terminus at street level 5.00 m over it under its folded-plate roofs,
// with the station building and its diagonal-patterned facade, the
// plaza wing at the west end and the concourse over the cutting:
// 332.26 m east–west by 180.13 m north–south, 70.50 m tall.
//
// Modelled by the local studio from OpenStreetMap outlines and track
// lines and site photographs, the cutting's depth from GSI's DEM5A,
// reviewed by another maker twice (the private assets repository's
// `game-art-previews/docs/art/jp-station-tennoji-2026-12/revision-2`,
// lessons in `docs/studio/lessons/jp-station-tennoji.md` there). Written
// here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
// (``encoded``): the studio built it on east, north and up round
// (34.64684, 135.51425), the cutting's rails on its foot and the Hanwa
// Line's 5.00 m over it; `--centre` moved its footprint's middle
// 90.06 m east and 24.27 m north of that.

import Map3DMeshData

/// JR Tennoji Station on the Kansai map (decision 1293).
enum Map3DTennojiStation {
    /// creamPanel (cityOfficeWalls[3]), taupePanel (plant), shadowBay
    /// (arcade), baseStone (stonePink), whiteWall (cityConcreteWalls[4]),
    /// louverDark (slateRoofTile), slateGrey (cityRoofs[1]), roofFlat
    /// (cityRoof), penthouse (cityConcreteWalls[5]), concrete (concrete),
    /// platformDeck (terrazzo), roofMetal (steel), skyStrip
    /// (commPanelGlass), steelWhite (tileWhite), brick (redBrick),
    /// columnPink (houseWalls[6]), windowPane (paneSky) and shaftPane
    /// (slateRoofTile), the two vertical glazings lit at night: 18
    /// existing ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.cityOfficeWalls[3],
        Map3DPalette.plant,
        Map3DPalette.arcade,
        Map3DPalette.stonePink,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.cityRoof,
        Map3DPalette.cityConcreteWalls[5],
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.steel,
        Map3DPalette.commPanelGlass,
        Map3DPalette.tileWhite,
        Map3DPalette.redBrick,
        Map3DPalette.houseWalls[6].color,
        Map3DPalette.paneSky,
        Map3DPalette.slateRoofTile,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-tennoji", map: "kansai",
        // The studio's origin (34.64684, 135.51425) moved by `--centre`.
        latitude: 34.6470580, longitude: 135.5152334,
        palette: palette,
        glass: [16, 17],
        encoded: encoded,
        // Its Hanwa Line rails (5.00 m) on the drawn ones where the game
        // lays them that high, the cutting's platforms (1.10 m) kept as
        // they are; its Hanwa platforms are its own, a station of the
        // game's on the ground or under it (the subway) keeps its own.
        station: Map3DStationLandmark(railHeight: 5.0, suppressesPlatforms: .elevated, keepsBelow: 1.2),
        // On the highest ground under it, a concrete base down to the
        // lowest.
        plinth: Map3DPalette.concrete,
        // 332.26 m east–west by 180.13 m north–south, 70.50 m tall.
        size: (332.26, 180.13, 70.50))
}

extension Map3DTennojiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTennojiStationMesh.encoded }
}
