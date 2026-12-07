// Beppu Station (別府駅), the elevated 2-island, 4-track hot-spring gateway
// station on JR Kyushu's Nippo Main Line (`jrkyushu:NP`) in Oita Prefecture
// on the `fukuoka` map: a 163.73 m by 329.21 m complex (16.40 m tall to the
// gable platform canopy ridges) aligned along the real NNE station axis,
// featuring the under-viaduct 1F commercial hall with outward-canted dark
// timber louver bands and segmented glazed/brick storefronts, south parking
// deck and annex with exposed stair towers, east (Kaigan) white pitched
// canopy with red-brick plaza edge, west (Yamate) flat canopy, and two
// built-in elevated island platforms.
//
// Original low-poly architectural model by the local studio from
// OpenStreetMap outlines (ODbL 1.0) and site photographs (`a91453/
// railway-assets-private-2` `game-art-previews/docs/art/
// jp-station-beppu-2026-12/revision-1`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``, origin
// 33.280006, 131.500312 shifted +5.41 m east and -30.96 m north in
// ``RealWorldFrame`` metres). Decision 1227.

import Map3DMeshData

/// Beppu Station in Oita Prefecture on Kyushu's map (decision 1227).
enum Map3DBeppuStation {
    /// concretePier (concrete), louverDark (cityRoofs[2]), louverWood
    /// (trunk), soffitCream (limestoneWarm), canopyWhite (cityConcreteWalls[4]),
    /// slateGray (slateRoofTile), arcadeShadow (arcade), tileTan
    /// (houseWalls[6]), shopBand (heritageBrick), plazaBrick (redBrick),
    /// edgeGold (gold), windowPane (cityRoofs[1], vertical glazing lit at
    /// night): all 12 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.trunk,
        Map3DPalette.limestoneWarm,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.houseWalls[6].color,
        Map3DPalette.heritageBrick,
        Map3DPalette.redBrick,
        Map3DPalette.gold,
        Map3DPalette.cityRoofs[1].color,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-beppu", map: "fukuoka",
        // Studio ENU origin (33.280006, 131.500312) plus `--centre` shift
        // (+5.41 m east, -30.96 m north in RealWorldFrame metres).
        latitude: 33.2797279, longitude: 131.5003701,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing on the 1F storefronts, south annex, and stairwells.
        glass: [11],
        encoded: encoded,
        // Decision 1020 & 1200: a fully elevated station whose two built-in
        // island platforms (10.60 m over 9.50 m rails) replace all generic
        // non-tunnel platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all),
        // LANDMARK-PLINTH (decision 1162 & 1227): Beppu's coastal terrain slopes
        // ~2.85 m across the station (8.70 m east to 11.56 m west, with one low
        // corner at 7.21 m). Stand the 1F concourse on the high side (11.56 m,
        // leaving 9.92 m to the 21.48 m drawn rails) and skirt the downhill side
        // cleanly in concrete instead of burying the 1F louver walls and canopies.
        plinth: Map3DPalette.concrete,
        // 163.73 m east–west by 329.21 m north–south, 16.40 m tall.
        size: (163.73, 329.21, 16.40))
}

extension Map3DBeppuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DBeppuStationMesh.encoded }
}
