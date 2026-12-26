// Dejima's Front Gate (出島表門) and the Front Gate Bridge (出島表門橋,
// 2017) over the Nakashima River, on the Nagasaki end of the Fukuoka map:
// the gabled tile roof and dark timber of the rebuilt gate on the island's
// stone wall, the white plastered walls either side, and the 38.5 m steel
// girder bridge with its timber deck coming across from Edomachi.
// Modelled by the local studio from photographs, the bridge's design
// drawings and OSM ways 614890565 (the bridge) and 376033160 (the gate)
// (the private assets repository's
// `game-art-previews/docs/art/nagasaki-landmarks-megane-dejima-2026-12/revision-2`,
// #940; lessons in `docs/studio/lessons/nagasaki-landmarks-megane-dejima.md`),
// its +y (the bridge, toward the city) turned onto the bridge's line, 22.0°
// east of north, and written here by `tools/landmarks/glb_to_swift.py
// --centre --turn -22 --raise 1.5` (``encoded``, raised by the 1.5 m its stone
// walls reach down the banks).

import Map3DMeshData

/// Dejima's Front Gate and Front Gate Bridge, Nagasaki. The island's and
/// the Edomachi bank's ground, 3.5 m over the model's foot, is set level
/// with the drawn ground at its ends (``Map3DLandmarkRegistration/deck``),
/// and the map's own footbridge under it is left out.
enum Map3DNagasakiDejimaOmotemon {
    /// wallWhite, roofTile, bridgeSteel, timberDark, woodDeck, stoneWall,
    /// stoneDark: all existing ``Map3DPalette`` slots, as the studio's
    /// README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.slateRoofTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.overheadWire,
        Map3DPalette.timber,
        Map3DPalette.stone,
        Map3DPalette.ballast,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-dejima-omotemon", map: "fukuoka",
        // The studio's origin: 20.04 m along the bridge's line (22.0°)
        // from the gate's ridge, the middle of OSM way 376033160
        // (32.743595, 129.873055), 5 m from the bridge way's middle;
        // moved by `--centre`'s shift (3.48 m west, 0.80 m south of it).
        latitude: 32.7437548, longitude: 129.8730978,
        // The top of the island's stone wall and the Edomachi bank, 2.0 m
        // over the model's ground, raised 1.5 m.
        deck: 3.5,
        palette: palette,
        floodlit: [0, 3],
        encoded: encoded,
        // 25.0 m by 47.0 m turned 22°; the gate's ridge 7.24 m over its
        // ground, the walls' foot 1.5 m under it.
        size: (31.06, 47.79, 8.74))
}

extension Map3DNagasakiDejimaOmotemon {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiDejimaOmotemonMesh.encoded }
}
