// The Peace Statue (平和祈念像, Seibō Kitamura, 1955) at the north end of
// Nagasaki's Peace Park, on the Nagasaki end of the Fukuoka map: the 9.7 m
// seated bronze figure, its right hand raised to the sky and its left held
// out level, on its 3.9 m stepped granite pedestal, facing down the park's
// axis (207°) toward the Fountain of Peace. Modelled by the local studio
// from photographs and OSM node 1950091467
// (the private assets repository's
// `game-art-previews/docs/art/nagasaki-landmarks-peace-inasa-2026-12/revision-2`,
// #943; lessons in `docs/studio/lessons/nagasaki-landmarks-peace-inasa.md`),
// its front (the studio's -y, south) turned 27° clockwise and written here
// by `tools/landmarks/glb_to_swift.py --turn -27 --raise 1.5` (``encoded``,
// raised so the pedestal's foot down the slope is its 0).

import Map3DMeshData

/// The Peace Statue (1955), Nagasaki.
enum Map3DNagasakiPeaceStatue {
    /// arcade (the pedestal's lower steps), ballast (its upper steps and
    /// top), patinaGreen (the bronze): existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.patinaGreen]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-peace-statue", map: "fukuoka",
        // OSM node 1950091467.
        latitude: 32.7769420, longitude: 129.8639600,
        // The pedestal on the ground at its middle, its 1.5 m foot under
        // it where the park slopes.
        sink: 1.5,
        palette: palette,
        floodlit: [2],
        encoded: encoded,
        // The 9 m square pedestal turned 27°; 13.6 m to the raised hand
        // over the 1.5 m foot.
        size: (11.72, 11.72, 15.10))
}

extension Map3DNagasakiPeaceStatue {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiPeaceStatueMesh.encoded }
}
