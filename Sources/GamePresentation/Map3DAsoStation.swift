// JR Aso Station (JR 阿蘇駅), the ground-level non-electrified two-side-
// platform JR Kyushu Hohi Main Line (`jrkyushu:HH`, `HH06`) gateway to Mount
// Aso in Aso City, Kumamoto Prefecture on the `fukuoka` map: a 106.85 m by
// 28.86 m station complex aligned along the real 97.25° ESE Hohi Main Line
// axis (107.49 m east–west by 36.82 m north–south, 8.50 m tall), featuring
// the 2011 Eiji Mitooka charcoal-black timber-and-stucco main station hall
// under steep grey kawara gabled roofs with a projecting central entrance
// gable and smaller west gable dormer, flat-roofed west bus-waiting and east
// dining wings, a continuous low-pitched dark-metal forecourt awning above
// a 0.75 m rubble-stone wainscot base, the 106.85 m Platform 1 canopy with
// warm-timber soffit rafters and tactile yellow paving, and the opposing
// Platform 2 with its weathered volcanic-rust concrete track wall, four-post
// waiting shelter, and blank station-board frame across a 7.50 m open-air
// double-track corridor.
//
// Original low-poly architectural model by the local studio from Geospatial
// Information Authority of Japan Optimized Vector Tiles (`optimal_bvmap-v1`
// `RailCL[3]` / `RailTrCL[2]`–`[3]` 97.25° ESE centreline and `BldA[77]`/
// `[79]`/`[80]`/`[81]`/`[128]` footprints), OpenStreetMap footprints (ODbL
// 1.0, clearing north building `BldA[76]`, east `way/243386474`, and south
// forecourt roads `way/175276703`/`RdCL[21]`/`RdCL[48]`), and Wikimedia
// Commons site photographs (`jp-station-aso-2026-12/revision-1`, lessons in
// `docs/studio/lessons/jp-station-aso.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn -7.25 --centre` (``encoded``) so
// the model aligns its local `+X` axis (97.25° ESE toward Miyaji/Oita) and
// centres its asymmetric envelope (-48.30 m to +58.55 m along track,
// -19.97 m to +8.89 m across, shifted +4.74 m east and -4.85 m north in
// ``RealWorldFrame`` metres from the GSI `RailCL[3]` origin
// 32.9373905, 131.0800559). Decision 1808.

import Map3DMeshData

/// JR Aso Station in Aso City, Kumamoto Prefecture on Kyushu's map (decision 1808).
enum Map3DAsoStation {
    /// charcoalTimber (tymetroDark), darkStucco (commDarkRoof), kawaraTile
    /// (slateRoofTile), kawaraHighlight (mtrSilver), rubbleStone (arcade),
    /// weatheredRust (heritageBrick), warmTimber (timber), steel (steel),
    /// concrete (concrete), tactileYellow (taipeiTempleRidgeGold), paneSky
    /// (paneSky, vertical windows and glazed entry doors lit at night),
    /// commPanelGlass (commPanelGlass, sunlit upper gable horizontal windows
    /// and bright glazed door panels lit at night): all 12 existing
    /// ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tymetroDark,
        Map3DPalette.commDarkRoof,
        Map3DPalette.slateRoofTile,
        Map3DPalette.mtrSilver,
        Map3DPalette.arcade,
        Map3DPalette.heritageBrick,
        Map3DPalette.timber,
        Map3DPalette.steel,
        Map3DPalette.concrete,
        Map3DPalette.taipeiTempleRidgeGold,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-aso", map: "fukuoka",
        // GSI RailCL[3] Hohi Main Line station centreline origin (32.9373905, 131.0800559)
        // plus `--centre` shift (+4.74 m east, -4.85 m north in RealWorldFrame metres).
        latitude: 32.9373470, longitude: 131.0801066,
        palette: palette,
        // Both `paneSky` (10) and `commPanelGlass` (11) are strictly vertical
        // station facade windows and glazed doors (`abs(n.z) < 0.7`); there are
        // no roof skylights.
        glass: [10, 11],
        encoded: encoded,
        // Decision 1020, 1200 & 1808: ground-level non-electrified Hohi Main
        // Line through-station whose built-in Platform 1 (canopied) and
        // Platform 2 (weathered-rust deck + waiting shelter) flank an open
        // 7.50 m double-track pass-through (Y in [-3.10, +4.40 m]) and replace
        // the game's generic station house, canopies, and surface platform
        // slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .all, maxShift: 0),
        // LANDMARK-PLINTH (decision 1162 & 1227): Aso caldera's terrain slopes
        // ~1.33 m across the 107.49 m station footprint (519.98 m to 521.30 m).
        // Stand the grounded station hall, wings, and platforms on the high
        // ground (sunk = 0.000 m) and skirt the downhill side cleanly in concrete.
        plinth: Map3DPalette.concrete,
        // 107.49 m east–west by 36.82 m north–south (106.85 × 28.86 m rotated to 97.25° ESE), 8.50 m tall.
        size: (107.49, 36.82, 8.50))
}

extension Map3DAsoStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DAsoStationMesh.encoded }
}
