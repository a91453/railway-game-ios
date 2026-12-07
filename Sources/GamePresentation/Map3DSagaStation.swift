// Saga Station (佐賀駅), the elevated 2-island, 4-track hub of JR Kyushu's
// Nagasaki Main Line (`jrkyushu:RK` Relay Kamome) in Saga Prefecture on the
// `fukuoka` map: a 333.70 m by 99.62 m complex (16.90 m tall to the V-shaped
// butterfly canopy eaves) aligned along the real +12.0° station axis, with
// the continuous elevated concrete edge beam and smoked-glass acoustic
// curtain wall, under-viaduct 1F commercial arcade, south-square triangular
// timber-lattice canopy, north/south/southeast entrance canopies, and two
// built-in elevated island platforms.
//
// Original low-poly architectural model by the local studio from
// OpenStreetMap outlines (ODbL 1.0) and site photographs (`a91453/
// railway-assets-private-2` `game-art-previews/docs/art/
// jp-station-saga-2026-12/revision-1`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``, origin
// 33.264177, 130.297381 shifted +4.62 m east and -0.43 m north in
// ``RealWorldFrame`` metres). Decision 1227.

import Map3DMeshData

/// Saga Station in Saga Prefecture on Kyushu's map (decision 1227).
enum Map3DSagaStation {
    /// beamCream (limestoneWarm), canopyWhite (cityConcreteWalls[4]),
    /// canopyRoof (concreteWalls[0]), canopyMetal (cityConcreteWalls[3]),
    /// concretePier (concrete), roofSteel (cityRoofs[1]), mullionSlate
    /// (slateRoofTile), arcadeShadow (arcade), canopySoffit (cityRoofs[2]),
    /// latticeTimber (timber), timberDeep (trunk), platformBrick
    /// (terracottaTile), edgeGold (gold), windowPane (paneSky, vertical
    /// glazing lit at night): all 14 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.limestoneWarm,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.concreteWalls[0],
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.concrete,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.timber,
        Map3DPalette.trunk,
        Map3DPalette.terracottaTile,
        Map3DPalette.gold,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-saga", map: "fukuoka",
        // Studio ENU origin (33.264177, 130.297381) plus `--centre` shift
        // (+4.62 m east, -0.43 m north in RealWorldFrame metres).
        latitude: 33.2641731, longitude: 130.2974306,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing on the elevated acoustic wall and 1F storefronts.
        glass: [13],
        encoded: encoded,
        // Decision 1020 & 1200: a fully elevated station whose two built-in
        // island platforms (10.60 m over 9.50 m rails) replace all generic
        // non-tunnel platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all),
        // 333.70 m east–west by 99.62 m north–south, 16.90 m tall.
        size: (333.70, 99.62, 16.90))
}

extension Map3DSagaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DSagaStationMesh.encoded }
}
