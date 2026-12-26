// The statue of Queen Victoria (維多利亞女王像) at the Causeway Road
// main entrance of Victoria Park, Causeway Bay, Hong Kong, on the
// `hongkong` map: Mario Raggi's 1896 seated bronze (2.49 m tall) on its
// square granite pedestal (2.45 m tall, four blank faces), 4.94 m in
// all — the official surveyed height of the Hong Kong site, kept at
// 1:1 scale. An AI-generated model (Meshy, from a written description
// only, no photograph; the 1896 sculpture is in the public domain),
// simplified and recoloured by the local studio
// (the private assets repository's
// `game-art-previews/docs/art/hk-statue-queen-victoria-2026-12/revision-2`,
// #1120; lessons in `docs/studio/lessons/hk-statue-queen-victoria.md`).
// It faces +x; turned 90° clockwise (`tools/landmarks/glb_to_swift.py
// --centre --turn -90`, ``encoded``) it faces due south (180°), toward
// Causeway Road and Hong Kong Central Library. Decision 1179.

import Map3DMeshData

/// The statue of Queen Victoria in Victoria Park, Hong Kong (decision 1179).
enum Map3DHKQueenVictoriaStatue {
    /// taipeiTempleOpeningDark (bronzeBody), roofSlate (bronzeThrone),
    /// mtrCharcoal (bronzeDark), arcade (bronzeRegalia), trackPaving
    /// (pedestalStone), ballast (pedestalBase): all six existing
    /// ``Map3DPalette`` slots, as the studio's revision-2 README lists
    /// them.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark,
        Map3DPalette.roofSlate,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.arcade,
        Map3DPalette.trackPaving,
        Map3DPalette.ballast,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-statue-queen-victoria", map: "hongkong",
        // OSM node 3049050101 (historic=memorial, memorial=statue; no polygon).
        latitude: 22.2811047, longitude: 114.189378,
        palette: palette,
        floodlit: [0, 1, 3],
        encoded: encoded,
        // Pedestal base 2.16 m east–west by 2.04 m north–south after -90° turn;
        // 4.94 m official height (2.49 m bronze + 2.45 m granite pedestal).
        size: (2.16, 2.04, 4.94))
}

extension Map3DHKQueenVictoriaStatue {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKQueenVictoriaStatueMesh.encoded }
}
