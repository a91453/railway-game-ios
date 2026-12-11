// Decision 1293 (KANSAI-4-STATIONS-SOUTH-INTEGRATE): Nankai's Namba
// Station (南海難波駅) on the Kansai map (`kansai`): the Nankai Main and
// Koya Lines' elevated terminus, nine platforms and the cross platform at
// its head under long roofs on the third floor, the 1932 Nankai Building
// with its arched screen and roof clock on the north, the 147 m hotel
// tower over it and the shopping arcade on the viaduct to the south:
// 273.53 m east–west by 454.56 m north–south, 147.00 m tall.
//
// Modelled by the local studio from OpenStreetMap outlines and track
// lines and site photographs, reviewed by another maker (the private
// assets repository's
// `game-art-previews/docs/art/jp-station-nankai-namba-2026-12/revision-2`,
// lessons in `docs/studio/lessons/jp-station-nankai-namba.md` there).
// Written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
// (``encoded``): the studio built it on east, north and up round
// (34.66314, 135.50208), its rails 10.00 m over its foot; `--centre`
// moved its footprint's middle 37.08 m west and 23.12 m south of that.

import Map3DMeshData

/// Nankai's Namba Station on the Kansai map (decision 1293).
enum Map3DNankaiNambaStation {
    /// ivoryStone (limestoneWarm), corniceWhite (tileWhite), roofConcrete
    /// (concrete), slateEdge (slateRoofTile), shopShadow (arcade),
    /// platformDeck (terrazzo), shedRoof (steel), silverClad
    /// (tymetroSilver), baseWall (forecourt), roofPavilion (patinaGreen),
    /// windowPane (paneSky, vertical glazing lit at night): 11 existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.limestoneWarm,
        Map3DPalette.tileWhite,
        Map3DPalette.concrete,
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.terrazzo,
        Map3DPalette.steel,
        Map3DPalette.tymetroSilver,
        Map3DPalette.forecourt,
        Map3DPalette.patinaGreen,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-nankai-namba", map: "kansai",
        // The studio's origin (34.66314, 135.50208) moved by `--centre`.
        latitude: 34.6629323, longitude: 135.5016750,
        palette: palette,
        glass: [10],
        encoded: encoded,
        // Its rails 10.00 m up on the terminus's viaduct; its elevated
        // platforms are its own, a station of the game's on the ground or
        // under it (the Midosuji Line's Namba) keeps its own.
        station: Map3DStationLandmark(railHeight: 10.0, suppressesPlatforms: .elevated),
        // On the highest ground under it, a concrete base down to the
        // lowest.
        plinth: Map3DPalette.concrete,
        // 273.53 m east–west by 454.56 m north–south, 147.00 m tall.
        size: (273.53, 454.56, 147.00))
}

extension Map3DNankaiNambaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DNankaiNambaStationMesh.encoded }
}
