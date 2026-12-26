// Fenqihu's locomotive garage (奮起湖車庫), on the Alishan Forest Railway
// beside Fenqihu station: the forest railway's one timber engine shed, a
// county monument (2009) restored in 2024, where its steam engines are
// shown. Modelled by the local studio from the heritage record's
// measurements (the private assets repository's
// `game-art-previews/docs/art/tw-stations-alishan-beimen-fenqihu-2026-12/revision-3`,
// #916; lessons in `docs/studio/lessons/tw-stations-alishan-beimen-fenqihu.md`;
// research in `docs/research/TW-6-CLASSIC-STATIONS-2026-12-01.md` §6),
// turned 40.41° anticlockwise as OpenStreetMap's way 444356451 lies, and
// written here by `tools/landmarks/glb_to_swift.py --centre --turn 40.41`
// (``encoded``).

import Map3DMeshData

/// The Fenqihu garage: 43.0 × 17.5 m and 7.0 m to the ridge, the 13.7 m
/// timber shed under its galvanised sheet roof with the 3.8 m workshop
/// lean-to along its north-west side, the 6.8 × 4.0 m doorway for two
/// tracks in its south-west gable under the six slatted vents.
enum Map3DFenqihuGarage {
    /// timberMain, timberTrim, roofMetal, concreteBase, ironDark, paneSky:
    /// all colours of the palette (decision 891).
    static let palette: [UInt32] = [
        Map3DPalette.timber, Map3DPalette.timberSiding, Map3DPalette.tinRoofs[2], Map3DPalette.concrete,
        Map3DPalette.mtrCharcoal, Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tw-fenqihu-garage", map: "taiwan",
        // The middle of the smallest rectangle round OpenStreetMap's way
        // 444356451 (44.3 × 18.8 m), 63.8 m east and 42.2 m north of the
        // second batch's Fenqihu origin; its doorway (the model's −X)
        // towards 229.6°, the Chiayi end of the line, as the heritage
        // record has it.
        latitude: 23.5057190, longitude: 120.6955451,
        palette: palette,
        glass: [5],
        encoded: encoded,
        // The model's rectangle (X ±21.5 m, Y ±8.75 m) turned: the
        // Alishan line runs some 6 m clear of its north-west wall, inside
        // its box east and north.
        body: [(-10.70, -20.60), (22.04, 7.27), (10.70, 20.60), (-22.04, -7.27)],
        // No base of its own: where the hillside falls away under it, the
        // default stone base (decision 1053) keeps it level, as its
        // tracks are.
        // 43.0 × 17.5 m turned 40.41° anticlockwise, 7.0 m to the ridge.
        size: (44.09, 41.20, 7.0))
}

extension Map3DFenqihuGarage {
    static var encoded: [String: String] { Map3DMeshData.Map3DFenqihuGarageMesh.encoded }
}
