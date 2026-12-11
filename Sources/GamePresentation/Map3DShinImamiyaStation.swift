// Decision 1293 (KANSAI-4-STATIONS-SOUTH-INTEGRATE): Shin-Imamiya
// Station (新今宮駅) on the Kansai map (`kansai`): two viaducts crossing,
// JR West's Osaka Loop and Yamatoji Lines' two island platforms 6.00 m up
// along it east–west, Nankai's four platforms 14.60 m up across it
// north–south, the transfer concourse between them, its stairs and the
// arched ribs over the JR platforms, the shops and the passage under the
// viaducts: 319.85 m east–west by 237.24 m north–south, 22.20 m tall.
//
// Modelled by the local studio from OpenStreetMap outlines, track and
// road lines and site photographs, reviewed by another maker (the
// private assets repository's
// `game-art-previews/docs/art/jp-station-shin-imamiya-2026-12/revision-2`,
// lessons in `docs/studio/lessons/jp-station-shin-imamiya.md` there).
// Written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
// (``encoded``): the studio built it on east, north and up round
// (34.65020, 135.50050), its JR rails 6.00 m and Nankai's 14.60 m over
// its foot; `--centre` moved its footprint's middle 106.41 m east and
// 33.54 m north of that.

import Map3DMeshData

/// Shin-Imamiya Station on the Kansai map (decision 1293).
enum Map3DShinImamiyaStation {
    /// concrete (concrete), asphaltGrey (cityRoofs[1]), warmDeck
    /// (cityConcreteWalls[3]), roofMetal (steel), skyStrip
    /// (commPanelGlass), steelWhite (tileWhite), creamUnder
    /// (limestoneWarm), columnDark (slateRoofTile), archRust
    /// (heritageBrick), whiteWall (cityConcreteWalls[4]), hallRoof
    /// (cityRoofs[2]), shadowBay (arcade), girderGreen (patinaGreen),
    /// timberWall (timber), accentGreen (cityRoofs[3]), windowPane
    /// (paneSky, vertical glazing lit at night): 16 existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.steel,
        Map3DPalette.commPanelGlass,
        Map3DPalette.tileWhite,
        Map3DPalette.limestoneWarm,
        Map3DPalette.slateRoofTile,
        Map3DPalette.heritageBrick,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.arcade,
        Map3DPalette.patinaGreen,
        Map3DPalette.timber,
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-shin-imamiya", map: "kansai",
        // The studio's origin (34.65020, 135.50050) moved by `--centre`.
        latitude: 34.6505013, longitude: 135.5016620,
        palette: palette,
        glass: [15],
        encoded: encoded,
        // Its JR rails (6.00 m, the line along its middle) on the drawn
        // ones, Nankai's deck raised as much; its elevated platforms are
        // its own, a station of the game's on the ground or under it
        // (the Hankai tram, the subway) keeps its own.
        station: Map3DStationLandmark(railHeight: 6.0, suppressesPlatforms: .elevated),
        // On the highest ground under it, a concrete base down to the
        // lowest.
        plinth: Map3DPalette.concrete,
        // 319.85 m east–west by 237.24 m north–south, 22.20 m tall.
        size: (319.85, 237.24, 22.20))
}

extension Map3DShinImamiyaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShinImamiyaStationMesh.encoded }
}
