// The statue of the Retired Emperor Kameyama (亀山上皇像) in Higashi
// Park, Fukuoka, on the Japan map (the `fukuoka` pack): Yamasaki Chōun's
// 1904 bronze in court dress (sokutai), holding his shaku before him,
// 4.84 m tall on a tall square granite base, 9.50 m in all. An
// AI-generated model (Meshy, from a written description only, no
// photograph), simplified and recoloured by the local studio
// (the private assets repository's
// `game-art-previews/docs/art/fukuoka-statue-kameyama-2026-12/revision-2`,
// #1084; lessons in `docs/studio/lessons/fukuoka-statue-kameyama.md`).
// It faces +x; turned 150.9° anticlockwise (`tools/landmarks/glb_to_swift.py
// --centre --turn 150.9`, ``encoded``) it faces 299° (west-north-west),
// down the steps that climb to it (OSM way 1117398876, 299°) and toward
// Hakata Bay. Decision 1167.

import Map3DMeshData

/// The Retired Emperor Kameyama's statue, Fukuoka (decision 1167).
enum Map3DFukuokaKameyamaStatue {
    /// roofSlate (the bronze), patinaGreen (the shaku, shoulders and
    /// train), mtrCharcoal (the crown, boots and the bronze's own small
    /// base), granite (the base's faces and top), stone (its steps and
    /// mouldings): all existing ``Map3DPalette`` slots, as the studio's
    /// README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.roofSlate,
        Map3DPalette.patinaGreen,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.granite,
        Map3DPalette.stone,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "fukuoka-statue-kameyama", map: "fukuoka",
        // OSM node 5959743185 (亀山上皇立像, artist 山崎朝雲).
        latitude: 33.6052984, longitude: 130.4198664,
        palette: palette,
        floodlit: [0, 1],
        encoded: encoded,
        // The base 3.63 m by 3.66 m turned 60.9° from the map's axes;
        // 9.50 m to the crown.
        size: (4.96, 4.96, 9.50))
}

extension Map3DFukuokaKameyamaStatue {
    static var encoded: [String: String] { Map3DMeshData.Map3DFukuokaKameyamaStatueMesh.encoded }
}
