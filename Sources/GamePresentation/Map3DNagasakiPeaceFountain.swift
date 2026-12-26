// The Fountain of Peace (平和の泉, 1969), at the south end of Nagasaki's
// Peace Park on the axis the Peace Statue looks down, on the Nagasaki end
// of the Fukuoka map: the 18 m round pool, its warm stone kerb and inner
// steps, the white jets rising like a dove's wings, the black stone at its
// front. Modelled by the local studio from photographs and OSM way
// 253834634 (the private assets repository's
// `game-art-previews/docs/art/nagasaki-landmarks-peace-inasa-2026-12/revision-2`,
// #943; lessons in `docs/studio/lessons/nagasaki-landmarks-peace-inasa.md`),
// turned onto the park's axis as the statue is (27° clockwise) and written
// here by `tools/landmarks/glb_to_swift.py --turn -27 --raise 1.0`
// (``encoded``, raised by the 1 m its basin reaches down).

import Map3DMeshData

/// The Fountain of Peace (1969), Nagasaki.
enum Map3DNagasakiPeaceFountain {
    /// stone (the pool's wall, the benches), limestoneWarm (its kerb),
    /// trackPaving (the inner steps), paneSky (the water), slateRoofTile
    /// (the black stone), railTop (the jets): existing ``Map3DPalette``
    /// slots.
    static let palette: [UInt32] = [
        Map3DPalette.stone,
        Map3DPalette.limestoneWarm,
        Map3DPalette.trackPaving,
        Map3DPalette.paneSky,
        Map3DPalette.slateRoofTile,
        Map3DPalette.railTop,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-peace-fountain", map: "fukuoka",
        // OSM way 253834634's middle.
        latitude: 32.7754480, longitude: 129.8630590,
        sink: 1.0,
        palette: palette,
        floodlit: [5],
        encoded: encoded,
        // The 18 m pool, the jets 5.2 m over its 1.0 m foot.
        size: (17.96, 17.96, 6.20))
}

extension Map3DNagasakiPeaceFountain {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiPeaceFountainMesh.encoded }
}
