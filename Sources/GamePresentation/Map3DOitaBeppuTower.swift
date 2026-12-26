// Beppu Tower (別府タワー), Beppu, Ōita, Tachū Naitō's steel lattice tower
// of 1957, as it looks since its 2023 renewal, on the Ōita end of the
// Japan map (the `fukuoka` pack, decision 1128): its five-storey base in
// pale apricot, mint and sage panels with the fifth storey set back, the
// eight legs narrowing to the ring deck at 28 m, the white shaft, the two
// outward-leaning glass storeys of the observatory, and the lattice mast
// with its cross-arm up to the lightning rod 100 m up. Modelled by the
// local studio from photographs and OSM way 1385316939 and its 19
// `building:part`s (the private assets repository's
// `game-art-previews/docs/art/oita-landmark-beppu-tower-2026-12/revision-2`,
// #1022; lessons in `docs/studio/lessons/oita-landmark-beppu-tower.md`),
// its south face toward -y, turned here so it faces 165° as the tower's
// and its base's walls do (75°, 165°, 255° and 345° in OSM), and written
// by `tools/landmarks/glb_to_swift.py --centre --turn 15 --raise 2.0`
// (``encoded``, raised by the 2 m its base reaches into the ground).

import Map3DMeshData

/// Beppu Tower (1957), Beppu (decision 1141).
enum Map3DOitaBeppuTower {
    /// towerWhite (tileWhite), towerSilver (mtrRoofSilver), steelMid
    /// (steel), paneDark (mtrCharcoal), baseWarm (washing[4]), baseMint
    /// (skyBlue), baseSage (park), baseStone (stone): all existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.steel,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.washing[4],
        Map3DPalette.skyBlue,
        Map3DPalette.park,
        Map3DPalette.stone,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "oita-beppu-tower", map: "fukuoka",
        // The middle of OSM way 1385316939's outline (the tower's feet),
        // the studio's origin.
        latitude: 33.2817106, longitude: 131.5059243,
        // Its base on the ground, 2 m into it (GSI 5 m DEM: 0.09 m of
        // fall under it).
        sink: 2.0,
        palette: palette,
        glass: [3], floodlit: [0],
        encoded: encoded,
        // The 19.6 m square base turned 15°; 100 m to the lightning rod's
        // tip over the 2 m below ground.
        size: (24.00, 24.00, 102.00))
}

extension Map3DOitaBeppuTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DOitaBeppuTowerMesh.encoded }
}
