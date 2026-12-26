// Hong Kong Coliseum (香港體育館「紅館」), the 1983 inverted-pyramid cantilevered
// concrete arena with inset dark-slate trapezoidal roof plant room, blue/green gate
// zone bands, and rising white tubular-steel south entrance canopy at 9 Cheong Wan
// Road beside Hung Hom Station (`EventVenueCatalog` `hk03`), on the Hong Kong map.
// Modelled by the local studio from photographs (the private assets repository's
// `game-art-previews/docs/art/hk-landmarks-west-kowloon-coliseum-2026-12/revision-3`,
// #875; lessons in `docs/studio/lessons/hk-landmarks-west-kowloon-coliseum.md`),
// turned 5.4° clockwise to match OSM way 33613733 / 1386601348 and written here by
// `tools/landmarks/glb_to_swift.py --centre --turn -5.4` (``encoded``).

import Map3DMeshData

/// Hong Kong Coliseum (1983).
enum Map3DHKColiseum {
    /// bodyConcrete, trimCream, roofDark, frameWhite, bandBlue, bandGreen, dark:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.roofSlate,
        Map3DPalette.tileWhite,
        Map3DPalette.trimBlue,
        Map3DPalette.gymGreen,
        Map3DPalette.dark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-coliseum", map: "hongkong",
        // OSM way 33613733 / 1386601348 roof centre (22.3014131, 114.1820504),
        // 14.4 m north and 9.5 m east of EventVenueCatalog hk03 (the wider
        // stadium piazza way 102256410); `--centre` shift is (0.00 m, 0.00 m).
        latitude: 22.3014131, longitude: 114.1820504,
        palette: palette,
        floodlit: [1, 3],
        encoded: encoded,
        // 94.00 m by 94.00 m turned 5.4° clockwise, 42.00 m to the roof plant room.
        size: (102.42, 102.42, 42.00))
}

extension Map3DHKColiseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKColiseumMesh.encoded }
}
