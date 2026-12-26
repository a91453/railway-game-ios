// The statue of Saigō Takamori (西郷隆盛銅像) in Shiroyama-chō,
// Kagoshima, on the Japan map (the `fukuoka` pack): Andō Teru's 1937
// bronze in army uniform with his sword at his left hip, 5.26 m tall, on
// a rough stone base, 8 m in all (Kagoshima City's figures). An
// AI-generated model (Meshy, from Bakkai's photograph on Wikimedia
// Commons, CC BY 3.0), simplified and recoloured by the local studio
// (the private assets repository's
// `game-art-previews/docs/art/kagoshima-statue-saigo-2026-12/revision-2`,
// #1041; lessons in `docs/studio/lessons/kagoshima-statue-saigo.md`).
// It faces +x; turned 34.5° clockwise (`tools/landmarks/glb_to_swift.py
// --centre --turn -34.5`, ``encoded``) it faces 124.5° east of north,
// across National Route 10 at the foot of Shiroyama, square to the
// sidewalk before it (OSM way 1419378899, 34.5°) and to the front of its
// wooded plot (way 304380175, 33.5°). Decision 1148.

import Map3DMeshData

/// The Saigō Takamori statue, Kagoshima (decision 1148).
enum Map3DKagoshimaSaigoStatue {
    /// patinaGreen (the bronze), slateRoofTile (the boots, belt and
    /// sword), trackPaving (the base's tops), ballast (the base's sides),
    /// taipeiTempleOpeningDark (the base's foot): all existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.patinaGreen,
        Map3DPalette.slateRoofTile,
        Map3DPalette.trackPaving,
        Map3DPalette.ballast,
        Map3DPalette.taipeiTempleOpeningDark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-statue-saigo", map: "fukuoka",
        // OSM node 2289002536 (西郷隆盛像, wikidata Q111023721).
        latitude: 31.5952442, longitude: 130.5536284,
        palette: palette,
        floodlit: [0],
        encoded: encoded,
        // The base 3.21 m by 3.00 m turned 34.5°; 8.00 m to the head.
        size: (3.40, 3.27, 8.00))
}

extension Map3DKagoshimaSaigoStatue {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaSaigoStatueMesh.encoded }
}
