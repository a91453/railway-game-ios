// Miyazaki Station (宮崎駅), the elevated 2-island, 4-track hub of JR
// Kyushu's Nippo Main Line (`jrkyushu:NS`) in Miyazaki Prefecture on the
// `fukuoka` map: a 134.77 m by 213.95 m complex (44.20 m tall to the 10F
// stepped west commercial wing) aligned along the real 173.7° station axis,
// featuring the 1993 elevated station facades (white open steel-lattice
// screens, four slate-blue portals with terracotta trim, golden wave ribbon,
// and 1F colonnade), two elevated island platforms with V-shaped butterfly
// canopies, west plaza grand canopy, and the southwest rounded-corner
// stepped commercial building topped by a rooftop railway shrine.
//
// Original low-poly architectural model by the local studio from
// OpenStreetMap outlines (ODbL 1.0) and site photographs (`a91453/
// railway-assets-private-2` `game-art-previews/docs/art/
// jp-station-miyazaki-2026-12/revision-1`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``, origin
// 31.916115, 131.431826 shifted -25.09 m east and -65.77 m north in
// ``RealWorldFrame`` metres). Decision 1227.

import Map3DMeshData

/// Miyazaki Station in Miyazaki Prefecture on Kyushu's map (decision 1227).
enum Map3DMiyazakiStation {
    /// panelGrey (cityConcreteWalls[3]), arcadeShadow (arcade), concretePier
    /// (concrete), steelWhite (cityOfficeWalls[4]), gateBlue (hallRoofs[3]),
    /// finRed (terracottaTile), waveGold (gold), paveDark (cityRoofs[2]),
    /// edgeYellow (hallWalls[4]), soffitSlate (slateRoofTile), umiGrey
    /// (cityOfficeWalls[3]), shrineTimber (timber), windowPane (paneSky,
    /// vertical glazing lit at night): all 13 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.arcade,
        Map3DPalette.concrete,
        Map3DPalette.cityOfficeWalls[4],
        Map3DPalette.hallRoofs[3],
        Map3DPalette.terracottaTile,
        Map3DPalette.gold,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.hallWalls[4],
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityOfficeWalls[3],
        Map3DPalette.timber,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-miyazaki", map: "fukuoka",
        // Studio ENU origin (31.916115, 131.431826) plus `--centre` shift
        // (-25.09 m east, -65.77 m north in RealWorldFrame metres).
        latitude: 31.9155242, longitude: 131.4315605,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing on the stepped commercial wing.
        glass: [12],
        encoded: encoded,
        // Decision 1020 & 1200: a fully elevated station whose two built-in
        // island platforms (10.60 m over 9.50 m rails) replace all generic
        // non-tunnel platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all),
        // 134.77 m east–west by 213.95 m north–south, 44.20 m tall.
        size: (134.77, 213.95, 44.20))
}

extension Map3DMiyazakiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiyazakiStationMesh.encoded }
}
