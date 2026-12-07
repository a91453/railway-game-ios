// Oita Station (大分駅), the fully elevated 4-island, 8-track junction hub
// of JR Kyushu's Nippo (`jrkyushu:NP`, `jrkyushu:NS`) and Hohi (`jrkyushu:HH`)
// Main Lines in Oita Prefecture on the `fukuoka` map: a 302.40 m by 211.19 m
// complex (89.00 m tall to the 21-storey hotel tower parapet) aligned along
// the real -28.6° station axis, featuring the 4 elevated island platforms
// with flat-pitched silver canopies, north 8-storey commercial podium with
// landscaped rooftop garden, railway shrine and weathered grey torii, east
// 21-storey hotel tower, north Funai-Chuo great overhanging canopy with
// timber-slat soffit, and south-side curved promenade and shops.
//
// Original low-poly architectural model by the local studio from
// OpenStreetMap outlines (ODbL 1.0) and site photographs (`a91453/
// railway-assets-private-2` `game-art-previews/docs/art/
// jp-station-oita-2026-12/revision-1`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``, origin
// 33.2328, 131.6064 shifted -7.21 m east and +9.92 m north in
// ``RealWorldFrame`` metres). Decision 1213.

import Map3DMeshData

/// Oita Station in Oita Prefecture on Kyushu's map (decision 1213).
enum Map3DOitaStation {
    /// stoneWhite (cityConcreteWalls[4]), tileWhite, silverRoof (roof),
    /// roofSteel (cityRoofs[1]), slateDark (slateRoofTile), arcadeShadow
    /// (arcade), concretePier (concrete), edgeGold (gold), brickTile
    /// (redBrick), stoneWarm (limestoneWarm), canopySoffit (cityRoofs[2]),
    /// woodSoffit (timberSiding), atriumPanel (cityOfficeWalls[5]), lawn
    /// (park), treeCrown (crown), deckTimber (timber), copperRoof
    /// (patinaGreen), windowPane (paneSky, vertical glazing lit at night):
    /// all 18 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.tileWhite,
        Map3DPalette.roof,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.concrete,
        Map3DPalette.gold,
        Map3DPalette.redBrick,
        Map3DPalette.limestoneWarm,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.timberSiding,
        Map3DPalette.cityOfficeWalls[5],
        Map3DPalette.park,
        Map3DPalette.crown,
        Map3DPalette.timber,
        Map3DPalette.patinaGreen,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-oita", map: "fukuoka",
        // Studio ENU origin (33.2328, 131.6064) plus `--centre` shift
        // (-7.21 m east, +9.92 m north in RealWorldFrame metres).
        latitude: 33.2328887, longitude: 131.6063229,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing on the 1F south arcade, south shops,
        // commercial podium, atrium headbox, hotel core, and north entrance.
        glass: [17],
        encoded: encoded,
        // Decision 1020 & 1200: a fully elevated junction station whose four
        // built-in island platforms (10.60 m over 9.50 m rails) replace all
        // generic non-tunnel platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all),
        // 302.40 m east–west by 211.19 m north–south, 89.00 m tall.
        size: (302.40, 211.19, 89.00))
}

extension Map3DOitaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DOitaStationMesh.encoded }
}
