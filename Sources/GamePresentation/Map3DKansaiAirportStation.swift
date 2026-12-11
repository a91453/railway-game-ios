// Decision 1293 (KANSAI-4-STATIONS-SOUTH-INTEGRATE): Kansai Airport
// Station (関西空港駅) on the Kansai map (`kansai`): the airport island's
// terminus of JR West's Kansai Airport Line and Nankai's Airport Line,
// two island platforms and four tracks on the ground under the
// station-over-the-tracks building, its white eaves, curved roof and
// boat-shaped skylight, beside Terminal 1: 194.33 m east–west by
// 170.68 m north–south, 24.40 m tall.
//
// Modelled by the local studio from OpenStreetMap outlines and track
// lines and site photographs (Tajiri has no PLATEAU city model), reviewed
// by another maker (the private assets repository's
// `game-art-previews/docs/art/jp-station-kansai-airport-2026-12/revision-2`,
// lessons in `docs/studio/lessons/jp-station-kansai-airport.md` there).
// Written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
// (``encoded``): the studio built it on east, north and up round
// (34.43607, 135.24347), its rails on its foot; `--centre` moved its
// footprint's middle 6.32 m west and 15.48 m south of that.

import Map3DMeshData

/// Kansai Airport Station on the Kansai map (decision 1293).
enum Map3DKansaiAirportStation {
    /// panelWhite (tileWhite), roofMetal (steel), roofFlat (tankSteel),
    /// metalWall (slateRoofTile), hallWall (cityConcreteWalls[4]),
    /// deckConcrete (concrete), deckPaving (cityConcreteWalls[3]),
    /// platformDeck (terrazzo), shadowBay (arcade), slotPane
    /// (officeWalls[0]), gateBlue (signs[1]), gateRed (templeWall),
    /// windowPane (paneSky, vertical glazing lit at night): 13 existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.steel,
        Map3DPalette.tankSteel,
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.concrete,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.terrazzo,
        Map3DPalette.arcade,
        Map3DPalette.officeWalls[0],
        Map3DPalette.signs[1],
        Map3DPalette.templeWall,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-kansai-airport", map: "kansai",
        // The studio's origin (34.43607, 135.24347) moved by `--centre`.
        latitude: 34.4359309, longitude: 135.2434012,
        palette: palette,
        glass: [12],
        encoded: encoded,
        // Its rails on its foot, on the ground as it was built; both its
        // island platforms are its own, so the game's station there (JR's
        // and Nankai's, the only lines under it) leaves its slabs out.
        // The airside shuttle is no station of the game's.
        station: Map3DStationLandmark(suppressesPlatforms: .all),
        // On the highest ground under it, a concrete base down to the
        // lowest.
        plinth: Map3DPalette.concrete,
        // 194.33 m east–west by 170.68 m north–south, 24.40 m tall.
        size: (194.33, 170.68, 24.40))
}

extension Map3DKansaiAirportStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKansaiAirportStationMesh.encoded }
}
