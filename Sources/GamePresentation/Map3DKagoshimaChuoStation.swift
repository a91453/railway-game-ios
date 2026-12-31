// Kagoshima-Chuo Station (鹿兒島中央駅), the southern terminus of the Kyushu
// Shinkansen (`kyushushinkansen:KS`) and tram interchange (`kagoshimatram:2`)
// in Kagoshima Prefecture on the `fukuoka` map: a 355.16 m by 244.70 m
// complex (91.00 m tall to the rooftop Ferris wheel's top cabin) aligned
// along the real -9.46° station axis, featuring the 3F elevated Shinkansen
// concourse with twin island platforms and arched silver roof, 2F cross-track
// concourse over the ground-level conventional corridor, east-side commercial
// plaza with notched terrace and 91 m red Ferris wheel, brick-based premium
// annex, west JR hotel, and east/west forecourt promenade canopies.
//
// Original low-poly architectural model by the local studio from
// OpenStreetMap outlines (ODbL 1.0) and site photographs (the
// private assets repository's `game-art-previews/docs/art/
// jp-station-kagoshima-chuo-2026-12/revision-1`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (origin
// 31.5840, 130.5420 shifted -25.35 m east and +15.63 m north in
// ``RealWorldFrame`` metres). Decision 1213.

import Map3DMeshData

/// Kagoshima-Chuo Station in Kagoshima Prefecture on Kyushu's map (decision 1213).
enum Map3DKagoshimaChuoStation {
    /// stoneWhite (cityConcreteWalls[4]), tileWhite, silverPanel (roof),
    /// steelGrey (steel), roofSteel (cityRoofs[1]), slateBand (slateRoofTile),
    /// concretePier (concrete), platformStone (terrazzo), edgeGold (gold),
    /// plazaWall (houseWalls[1]), roseWall (houseWalls[2]), wheelRed
    /// (cityRoofs[5]), brickBase (heritageBrick), windowPane (paneSky,
    /// vertical glazing lit at night): all 14 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.tileWhite,
        Map3DPalette.roof,
        Map3DPalette.steel,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.gold,
        Map3DPalette.houseWalls[1].color,
        Map3DPalette.houseWalls[2].color,
        Map3DPalette.cityRoofs[5].color,
        Map3DPalette.heritageBrick,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-kagoshima-chuo", map: "fukuoka",
        // Studio ENU origin (31.5840, 130.5420) plus `--centre` shift
        // (-25.35 m east, +15.63 m north in RealWorldFrame metres).
        latitude: 31.5841424, longitude: 130.5417289,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing on the Shinkansen hall, cross-track
        // concourse, plaza facades, annex, and hotel.
        glass: [13], glowing: [11],
        source: .packed(Map3DKagoshimaChuoStationMesh.self),
        // Decision 1020 & 1200: an elevated Shinkansen terminus whose built-in
        // island platforms sit at 13.25 m over the 12.0 m rail deck while
        // ground-level conventional platforms and east-side tram tracks remain
        // game-laid (`suppressesPlatforms: .elevated`).
        // Decision 2442: no strip on the one track the model had no
        // platform beside while it was cut for the game's (`unfilled`).
        station: Map3DStationLandmark(railHeight: 12.0, suppressesPlatforms: .elevated, ownsPlatforms: true, clearsGroundPlatforms: true,
                                      unfilled: [(-65.2, -19.4)]),
        // 355.16 m east–west by 244.70 m north–south, 91.00 m tall.
        size: (355.16, 244.70, 91.00))
}
