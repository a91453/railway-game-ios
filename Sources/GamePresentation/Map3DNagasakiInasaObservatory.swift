// The observatory on the top of Mount Inasa (稲佐山山頂展望台), 333 m
// over Nagasaki's harbour, on the Nagasaki end of the Fukuoka map: the
// round glass drum under its rooftop deck, the spiral ramp round its tower
// up to the roof, on its concrete base on the summit. Modelled by the
// local studio from photographs and OSM way 469891458
// (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/nagasaki-landmarks-peace-inasa-2026-12/revision-2`,
// #943; lessons in `docs/studio/lessons/nagasaki-landmarks-peace-inasa.md`),
// its long side (the studio's +x, drum to ramp tower) turned onto the
// outline's long axis (134.2°, the tower to the north-west), so its
// entrance faces north-east toward the ropeway's summit station, and
// written here by `tools/landmarks/glb_to_swift.py --centre --turn 135.8
// --raise 4.5` (``encoded``, raised by the 4.5 m its base reaches down the
// summit's slope).

import Map3DMeshData

/// The Mount Inasa summit observatory, Nagasaki. Its glass drum lit at
/// night (decision 817).
enum Map3DNagasakiInasaObservatory {
    /// concrete (the base, the roof's stair house), slateRoofTile (the
    /// glass), railTop (the floor bands, railings and the ramp's tower),
    /// cityConcreteSilver (the steel frame, roof and ramp), stone (the
    /// benches): existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.slateRoofTile,
        Map3DPalette.railTop,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.stone,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-inasa-observatory", map: "fukuoka",
        // OSM way 469891458's middle; `--centre` shift (0.86 m east, 1.11 m
        // south of the studio's origin).
        latitude: 32.7526200, longitude: 129.8495080,
        // Its entrance floor on the ground at its middle, its 4.5 m base
        // down the summit (the ground falls 7.5 m under its outline, GSI
        // 5 m DEM).
        sink: 4.5,
        palette: palette,
        glass: [1],
        encoded: encoded,
        // About 32 m by 28 m turned 135.8°; 15 m to the roof's railings
        // over the 4.5 m base.
        size: (27.29, 26.66, 19.50))
}

extension Map3DNagasakiInasaObservatory {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiInasaObservatoryMesh.encoded }
}
