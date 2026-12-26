// Decision 1274 (KANSAI-INITIAL-MODELS-AND-LANDMARKS): six landmarks of
// the Kansai map (the `kansai` pack, decision 1262), made by the local
// studio from photographs, OpenStreetMap outlines and the GSI 5 m DEM in
// three pairs (the private assets repository's
// `game-art-previews/docs/art/kansai-landmarks-osaka-tsutenkaku-2026-12/revision-3`,
// `kansai-landmarks-kyoto-kiyomizu-2026-12/revision-2` and
// `kansai-landmarks-fushimi-kobe-2026-12/revision-2`; each reviewed by
// another maker; lessons in `docs/studio/lessons/kansai-landmarks-*.md`
// there) and written by `tools/landmarks/glb_to_swift.py --centre`, each
// turned to its OpenStreetMap outline and raised by the depth its studio
// built below its ground (``encoded``). Every colour is an existing
// ``Map3DPalette`` slot, as the studio's README lists them; no lettering,
// sign or company mark is drawn. Kiyomizu-dera's was replaced by the whole
// temple (decision 2069).
//
// Where each stands and which way it faces was measured anew from
// OpenStreetMap's Kansai extract (osmtoday.com `asia/japan/kansai.pbf`,
// 2026-12-09, ODbL): the middle of the smallest rectangle round its way's
// outline and that rectangle's bearing.

import Map3DMeshData

/// Osaka Castle's main keep (大坂城天守閣, 1931), its 13.3 m stone base
/// and five storeys of white plaster under patina-green roofs, the top one
/// black with gold. OSM way 34619038, 41.55 m along 5.3° by 37.42 m; the
/// studio's model along north, turned here 5.3° clockwise
/// (`--turn -5.3 --raise 4.0`).
enum Map3DOsakaCastleKeep {
    /// stoneBase (trackPaving), stoneBlock (granite), wallWhite
    /// (tileWhite), roofPatina (patinaGreen), roofRidge (slateRoofTile),
    /// topBlack (mtrCharcoal), goldAccent (slatGold).
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.granite,
        Map3DPalette.tileWhite,
        Map3DPalette.patinaGreen,
        Map3DPalette.slateRoofTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.slatGold,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-osaka-castle-keep", map: "kansai",
        // The middle of the turned model's footprint: OSM's rectangle's
        // middle, 0.18 m east of it.
        latitude: 34.6873729, longitude: 135.5258584,
        // Its stone base reaches 4 m into the ground (GSI DEM: 6.36 m of
        // fall under the keep's terrace).
        sink: 4.0,
        palette: palette,
        floodlit: [2, 6],
        encoded: encoded,
        // 37.40 m by 41.50 m turned 5.3°; 52.7 m to the ridge's
        // shachihoko over the 4 m below ground.
        size: (40.71, 44.78, 56.70))
}

/// Tsūtenkaku (通天閣, 1956), Shinsekai: four steel legs astride the
/// street, the shaft in its post-2023 silver, the white-framed signboards
/// (no lettering), the gold observatory and the round sky deck under the
/// 108 m rod. OSM way 254319878, 25.6 m square along 15.6°; turned so
/// (`--turn -15.6 --raise 1.5`).
enum Map3DOsakaTsutenkaku {
    /// pierStone (stone), towerSilver (mtrFrontSilver), steelMid
    /// (mtrRoofSilver), boardWhite (tileWhite), frameDark
    /// (slateRoofTile), paneDark (mtrCharcoal), deckGold (slatGold),
    /// spireBand (paneSky).
    static let palette: [UInt32] = [
        Map3DPalette.stone,
        Map3DPalette.mtrFrontSilver,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.tileWhite,
        Map3DPalette.slateRoofTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.slatGold,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-tsutenkaku", map: "kansai",
        latitude: 34.6525393, longitude: 135.5063099,
        // Its leg footings 1.5 m into the ground (DEM: 0.30 m of fall).
        sink: 1.5,
        palette: palette,
        glass: [5], floodlit: [1], glowing: [6, 7],
        encoded: encoded,
        // 25.6 m by 25.5 m turned 15.6°; 108 m to the rod's tip.
        size: (31.52, 31.44, 109.50))
}

/// Kyoto Tower (京都タワー, 1964) on its nine-storey hotel before Kyoto
/// Station: the dark-banded block, the white candle of a shaft, the
/// red-ringed observation drum and the needle to 131 m. OSM way 120374257
/// (the hotel, 53.03 m along 89.9° by 44.00 m) and node 1494857741 (the
/// tower, 3.5 m north of the hotel's middle, as the model has it); not
/// turned (`--raise 1.5`).
enum Map3DKyotoTower {
    /// As the studio named its materials: stone, tileWhite,
    /// mtrRoofSilver, mtrCharcoal, paneSky, heritageBrick (the aviation
    /// red), roofSlate, overheadWire.
    static let palette: [UInt32] = [
        Map3DPalette.stone,
        Map3DPalette.tileWhite,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.paneSky,
        Map3DPalette.heritageBrick,
        Map3DPalette.roofSlate,
        Map3DPalette.overheadWire,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-kyoto-tower", map: "kansai",
        latitude: 34.9875208, longitude: 135.7593251,
        // The hotel's base 1.5 m into the ground (DEM: 0.55 m of fall).
        sink: 1.5,
        palette: palette,
        glass: [4], floodlit: [1],
        encoded: encoded,
        size: (53.00, 44.00, 132.50))
}

/// Decision 2069: Kiyomizu-dera on the Higashiyama hillside (清水寺), the
/// whole temple from the Niomon and the west gate up past the three-storeyed
/// pagoda to the main hall, its stage (清水の舞台) out over the ravine on
/// 13 m of keyaki posts, and Okunoin beyond, fifteen buildings from the
/// studio's model (outlines © OpenStreetMap contributors, ODbL 1.0; heights
/// from the Geospatial Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 17.00 --centre`. The
/// studio measured from the main hall's middle (34.9948327, 135.7849893, OSM
/// way 102164590) and its heights from 115.50 m over the sea; it is
/// registered at the middle of its footprint, 49.37 m west and 18.73 m north
/// of that, so the hall stands where it did.
enum Map3DKyotoKiyomizuDera {
    static let latitude = 34.9950009, longitude = 135.7844481

    /// The precinct's 64 m corners, fitted to the elevation tiles: as the
    /// map had them the temple's shelf in the hillside was one even slope,
    /// the west gate 10 m over the ground and the eastern halls 10 to 13 m
    /// under it.
    static let ground = Map3DSurveyedGround(id: "kansai-kiyomizu-dera", latitude: latitude, longitude: longitude, corners: [
            (-126.2, 92.1, 98.50), (-62.2, 92.1, 98.00), (1.8, 92.1, 103.08), (65.8, 92.1, 113.05), (129.8, 92.1, 124.91),
            (-126.2, 28.1, 95.91), (-62.2, 28.1, 111.62), (1.8, 28.1, 119.97), (65.8, 28.1, 119.73), (129.8, 28.1, 124.36),
            (-126.2, -35.9, 99.97), (-62.2, -35.9, 111.54), (1.8, -35.9, 110.62), (65.8, -35.9, 109.46), (129.8, -35.9, 113.52),
            (-126.2, -99.9, 94.74), (-62.2, -99.9, 84.07), (1.8, -99.9, 78.77), (65.8, -99.9, 97.40), (129.8, -99.9, 125.29),
    ])

    /// timber (the cypress bark), trunk, arcade (plain wood), shopInterior,
    /// ballast (the stage's deck), signBracket, slateRoofTile, rail, steel
    /// (the high stone walls), terracottaTile (the vermilion), heritageBrick,
    /// ground (the plaster), concrete, platform, patinaGreen, slatGold.
    static let palette: [UInt32] = [
        Map3DPalette.timber,
        Map3DPalette.trunk,
        Map3DPalette.arcade,
        Map3DPalette.shopInterior,
        Map3DPalette.ballast,
        Map3DPalette.signBracket,
        Map3DPalette.slateRoofTile,
        Map3DPalette.rail,
        Map3DPalette.steel,
        Map3DPalette.terracottaTile,
        Map3DPalette.heritageBrick,
        Map3DPalette.ground,
        Map3DPalette.concrete,
        Map3DPalette.platform,
        Map3DPalette.patinaGreen,
        Map3DPalette.slatGold,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-kiyomizu-dera", map: "kansai",
        latitude: latitude, longitude: longitude,
        // The studio's 115.50 m is 17 m over the model's foot; the fitted
        // ground at its middle is 0.12 m higher than that.
        sink: 17.12,
        palette: palette,
        floodlit: [3, 9, 10, 11],
        encoded: encoded,
        // The wisteria trellis west of Tamura Hall, Jishu Shrine's worship hall
        // behind the main hall, the west-facing Jizo and the hundred Jizo by
        // Shaka-do.
        keeps: [(-40.5, -10.8), (50.0, 7.3), (110.9, 2.2), (116.4, -18.5)],
        size: (226.55, 114.34, 44.60),
        terraces: ravine + courts)

    /// Where the 64 m ground lies over the foot of a hall or a stair.
    private static let courts: [Map3DLandmarkTerrace] = [
        // The main hall of Shaka (Shaka-do), the hill behind it.
        .init([(112.17, -15.48, 17.72), (112.55, -2.48, 17.72), (100.56, -2.12, 17.72), (100.18, -15.12, 17.72)]),
        // Asakura Hall.
        .init([(1.27, -4.80, 16.50), (2.21, -18.87, 16.50), (22.26, -17.54, 16.50), (21.32, -3.47, 16.50)]),
        // Tamura Hall.
        .init([(-6.76, -14.15, 15.55), (-3.12, -1.98, 15.55), (-15.29, 1.67, 15.55), (-18.93, -10.50, 15.55)]),
        // The sutra hall.
        .init([(-27.08, -6.84, 14.66), (-23.00, 6.45, 14.66), (-41.06, 12.01, 14.66), (-45.14, -1.28, 14.66)]),
        // The foot of the west gate's stairs.
        .init([(-92.02, 17.02, 6.32), (-90.04, 16.31, 6.32), (-87.93, 22.19, 6.32), (-89.91, 22.90, 6.32)], open: [3]),
    ]

    /// The ravine under the stage and round to Okunoin, from the elevation
    /// tiles: its points, metres east and north of the middle and over the
    /// model's foot, and its triangles.
    private static let bed: [Float] = [
        33.4, -80.7, 0.5, -5.6, -58.7, 2.3, -8.6, -55.7, 3.9, -8.6, -48.7, 7.4, 16.4, -30.7, 14.1, 80.4, -10.7, 17.3,
        86.4, -17.7, 16.7, 93.4, -37.7, 14.5, 80.4, -62.7, 13.7, 41.4, -80.7, 2.8, 33.4, -84.7, 0.2, -8.6, -61.7, 1.4,
        77.4, -5.7, 18.5, 76.4, -44.7, 0.3, 67.4, -54.7, 8.8, 24.4, -46.7, 0.3, 34.4, -37.7, 11.9, 53.4, -47.7, 0.3,
        62.4, -53.7, 8.4, 49.4, -62.7, 6.9, 64.4, -27.7, 13.0, 40.4, -47.7, 0.5, 69.4, -54.7, 9.6, 85.4, -56.7, 16.2,
        50.4, -34.7, 5.1, 44.4, -33.7, 12.4, 6.4, -39.7, 12.0, 1.4, -47.7, 2.3, 69.4, -25.7, 8.4, 80.4, -31.7, 4.5,
        78.4, -55.7, 8.1, 73.4, -16.7, 15.4, -1.6, -44.7, 8.5, 60.4, -29.7, 12.7, 61.4, -45.7, 0.8, 60.4, -34.7, 4.7,
        46.4, -56.7, 0.3, 59.4, -53.7, 8.4, 15.4, -42.7, 2.6, 48.4, -32.7, 8.8, 45.4, -31.7, 12.8, 80.4, -17.7, 12.2,
        85.4, -22.7, 15.0, 64.4, -30.7, 9.3, 67.4, -23.7, 11.1, 65.4, -24.7, 13.4, 79.4, -46.7, 1.3, 39.4, -74.7, 0.3,
        28.4, -35.7, 9.9, 30.4, -34.7, 12.5, 67.4, -22.7, 11.7, 68.4, -20.7, 14.2, 67.4, -33.7, 5.0, 42.4, -76.7, 4.3,
        91.4, -40.7, 14.2, 91.4, -51.7, 16.2, 36.4, -37.7, 9.2, 34.4, -36.7, 12.1, 42.4, -35.7, 12.1, 46.4, -40.7, 4.3,
        73.4, -56.7, 8.4, 71.4, -56.7, 10.1, 37.4, -42.7, 4.3, 71.4, -57.7, 8.4, 70.4, -57.7, 9.5, 15.4, -33.7, 12.9,
        82.4, -37.7, 3.8, 90.4, -36.7, 13.4, 18.4, -37.7, 6.3, 23.4, -32.7, 11.5, 30.4, -40.7, 5.9, 73.4, -58.7, 10.6,
        -3.6, -49.7, 2.5, 52.4, -30.7, 11.1, 54.4, -29.7, 12.8, 67.4, -21.7, 12.5, 60.4, -53.7, 6.9, 62.4, -54.7, 8.3,
        35.4, -35.7, 10.7, 37.4, -34.7, 12.3, 34.4, -35.7, 12.3, 87.4, -28.7, 12.7, 87.4, -27.7, 14.3, 88.4, -29.7, 14.1,
        90.4, -52.7, 14.8, 79.4, -36.7, 2.6, 49.4, -30.7, 11.4, 65.4, -22.7, 13.8, 50.4, -29.7, 12.8, 2.4, -42.7, 8.1,
        1.4, -42.7, 9.4, 50.4, -61.7, 5.6, 52.4, -60.7, 7.2, 4.4, -57.7, 2.7, 10.4, -62.7, 0.3, 12.4, -46.7, 1.3,
        78.4, -12.7, 15.3, -6.6, -51.7, 5.0, 89.4, -34.7, 11.8, 89.4, -33.7, 13.5, 90.4, -53.7, 16.5, 65.4, -53.7, 6.8,
        64.4, -53.7, 8.3, 26.4, -32.7, 11.8, 27.4, -32.7, 12.8, 90.4, -37.7, 12.1, 22.4, -31.7, 13.1, 11.4, -45.7, 1.7,
        8.4, -38.7, 10.7, 9.4, -37.7, 12.3, 14.4, -34.7, 11.3, 14.4, -33.7, 12.9, 16.4, -33.7, 11.4, -5.6, -54.7, 2.2,
        45.4, -59.7, 1.6, 44.4, -58.7, 0.3, 33.4, -41.7, 6.2, 85.4, -23.7, 13.3, 71.4, -48.7, 4.3, 70.4, -44.7, 0.9,
        20.4, -32.7, 12.9, 21.4, -32.7, 11.4, 74.4, -58.7, 9.6, 76.4, -59.7, 11.7, 76.4, -20.7, 11.8, 80.4, -21.7, 9.9,
        84.4, -19.7, 15.4, 70.4, -19.7, 13.0, 69.4, -20.7, 14.3, 71.4, -20.7, 12.2, 84.4, -20.7, 13.8, 48.4, -34.7, 6.2,
        32.4, -36.7, 10.6, 35.4, -39.7, 8.6, 36.4, -78.7, 1.5, 40.4, -76.7, 1.1, 35.4, -78.7, 1.2, 88.4, -31.7, 12.3,
        82.4, -18.7, 12.9, 48.4, -63.7, 5.2, 48.4, -64.7, 6.5, 47.4, -65.7, 4.9, 77.4, -59.7, 10.7, 79.4, -60.7, 12.9,
        80.4, -59.7, 12.0, 76.4, -53.7, 6.1, 40.4, -78.7, 2.7, 41.4, -77.7, 2.0, -3.6, -46.7, 6.0, -3.6, -45.7, 8.0,
        35.4, -34.7, 11.5, -0.6, -44.7, 6.9, 36.4, -44.7, 2.5, 68.4, -45.7, 0.7, 34.4, -77.7, 0.3, 7.4, -60.7, 2.1,
        84.4, -56.7, 14.3, 82.4, -58.7, 14.5, 84.4, -54.7, 13.3, 68.4, -23.7, 10.1, 31.4, -35.7, 12.3, 57.4, -46.7, 1.4,
    ]
    private static let bedTriangles: [Int] = [
        94, 11, 10, 94, 154, 15, 95, 94, 15, 0, 94, 10, 0, 154, 94, 140, 141, 53, 39, 40, 25, 21, 152, 15, 70, 68, 15, 29, 124, 28,
        45, 20, 28, 2, 1, 113, 68, 38, 15, 38, 95, 15, 136, 134, 154, 0, 136, 154, 135, 147, 53, 135, 134, 146, 147, 135, 146, 134, 47, 154,
        135, 47, 134, 141, 47, 53, 47, 135, 53, 70, 48, 68, 40, 86, 88, 39, 86, 40, 35, 161, 34, 152, 116, 15, 116, 70, 15, 124, 129, 28,
        129, 159, 28, 31, 129, 124, 129, 31, 127, 31, 96, 12, 137, 29, 66, 24, 161, 35, 24, 86, 39, 52, 29, 28, 52, 35, 34, 23, 100, 158,
        148, 72, 27, 1, 93, 113, 93, 95, 27, 72, 93, 27, 93, 72, 113, 9, 147, 146, 147, 9, 53, 115, 47, 141, 114, 115, 141, 154, 115, 15,
        47, 115, 154, 115, 21, 15, 21, 115, 36, 115, 114, 36, 120, 112, 68, 120, 4, 112, 110, 38, 68, 112, 110, 68, 104, 48, 49, 161, 17, 37,
        92, 17, 36, 17, 92, 37, 17, 21, 36, 21, 17, 59, 17, 24, 59, 24, 17, 161, 58, 79, 56, 160, 48, 70, 132, 160, 70, 48, 160, 49,
        62, 116, 152, 21, 62, 152, 62, 21, 59, 58, 62, 59, 62, 58, 56, 16, 132, 70, 116, 16, 70, 96, 5, 12, 41, 31, 124, 31, 41, 96,
        41, 5, 96, 31, 51, 127, 125, 117, 42, 125, 41, 124, 41, 125, 138, 29, 125, 124, 117, 125, 29, 137, 81, 29, 33, 74, 35, 131, 39, 25,
        131, 24, 39, 24, 131, 59, 58, 131, 25, 131, 58, 59, 74, 73, 35, 73, 24, 35, 73, 74, 88, 86, 73, 88, 24, 73, 86, 29, 85, 66,
        52, 85, 29, 119, 85, 52, 123, 122, 71, 156, 23, 158, 144, 30, 142, 30, 123, 142, 123, 30, 122, 46, 30, 158, 145, 30, 46, 30, 156, 158,
        143, 144, 142, 144, 143, 8, 84, 46, 158, 100, 84, 158, 77, 76, 37, 18, 76, 77, 76, 18, 34, 161, 76, 34, 76, 161, 37, 18, 102, 34,
        97, 2, 113, 72, 97, 113, 155, 11, 94, 95, 155, 94, 93, 155, 95, 19, 139, 140, 139, 19, 114, 139, 141, 140, 139, 114, 141, 91, 92, 36,
        114, 91, 36, 19, 91, 114, 48, 69, 68, 150, 104, 49, 150, 79, 40, 104, 150, 40, 133, 62, 56, 62, 133, 116, 16, 133, 56, 133, 16, 116,
        126, 6, 138, 129, 128, 159, 128, 129, 127, 51, 128, 127, 130, 126, 138, 125, 130, 138, 130, 125, 42, 6, 130, 42, 130, 6, 126, 7, 67, 105,
        82, 117, 29, 81, 82, 29, 117, 82, 42, 52, 43, 35, 43, 33, 35, 33, 43, 20, 20, 43, 28, 43, 52, 28, 153, 52, 34, 153, 119, 52,
        119, 13, 85, 13, 46, 66, 85, 13, 66, 157, 144, 8, 156, 157, 23, 157, 30, 144, 30, 157, 156, 54, 105, 66, 46, 54, 66, 54, 7, 105,
        71, 63, 64, 63, 61, 64, 60, 30, 145, 30, 60, 122, 22, 60, 145, 61, 60, 22, 122, 60, 71, 60, 63, 71, 63, 60, 61, 32, 149, 148,
        3, 72, 148, 3, 97, 72, 149, 3, 148, 120, 121, 106, 121, 69, 106, 121, 120, 68, 69, 121, 68, 103, 104, 106, 69, 103, 106, 104, 103, 48,
        103, 69, 48, 38, 107, 95, 108, 107, 38, 95, 107, 27, 110, 109, 38, 109, 108, 38, 111, 109, 110, 65, 110, 112, 65, 111, 110, 4, 65, 112,
        80, 160, 132, 75, 51, 87, 50, 75, 87, 50, 44, 159, 44, 45, 28, 159, 44, 28, 45, 44, 87, 44, 50, 87, 105, 98, 66, 67, 98, 105,
        98, 137, 66, 98, 99, 137, 83, 81, 137, 83, 82, 81, 99, 83, 137, 153, 118, 119, 118, 22, 145, 118, 14, 22, 118, 13, 119, 14, 118, 101,
        118, 153, 101, 118, 145, 46, 13, 118, 46, 84, 55, 46, 55, 54, 46, 107, 89, 27, 16, 57, 132, 57, 80, 132, 57, 16, 56, 26, 107, 108,
        26, 89, 107, 109, 26, 108, 80, 78, 150, 57, 78, 80, 78, 57, 56, 79, 78, 56, 150, 78, 79, 26, 90, 89, 90, 32, 151, 123, 143, 142,
        102, 14, 101, 91, 19, 140, 92, 91, 140, 41, 6, 5, 6, 41, 138, 153, 102, 101, 102, 153, 34, 151, 32, 27, 32, 148, 27, 80, 150, 49,
        128, 75, 159, 75, 50, 159, 75, 128, 51, 98, 67, 7, 99, 98, 7, 55, 84, 100, 90, 151, 27, 89, 90, 27,
    ]

    private static var ravine: [Map3DLandmarkTerrace] {
        stride(from: 0, to: bedTriangles.count, by: 3).map { at in
            Map3DLandmarkTerrace(bedTriangles[at..<(at + 3)].map { (bed[$0 * 3], bed[$0 * 3 + 1], bed[$0 * 3 + 2]) }, surface: .bank)
        }
    }
}

/// Decision 2076: Fushimi Inari Taisha (伏見稲荷大社) up the foot of Mount
/// Inari, the whole shrine: the first and second great torii of the
/// approach, the two-storeyed gate (1589), the open hall of worship, the
/// inner hall under its green roof, the main hall and the halls round them,
/// the steps and the great torii behind, the two vermilion tunnels of the
/// Senbon Torii and the hall of worship at their end, from the studio's
/// model (outlines © OpenStreetMap contributors, ODbL 1.0; heights from the
/// Geospatial Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 12.00 --centre`. The
/// studio measured from the gate's middle (34.9671322, 135.7726505, OSM way
/// 105449733) and its heights from 39.90 m over the sea; it is registered at
/// the middle of its footprint, 68.69 m east and 20.31 m south of that, so
/// the gate stands where it did.
enum Map3DKyotoFushimiInari {
    static let latitude = 34.9669497, longitude = 135.7734036

    /// The 64 m corners from the gate up the hill, fitted to the elevation
    /// tiles 1.5 m up: as the map had them the hill was one even slope, the
    /// torii tunnels 2 to 5 m over the ground. The corners west of them, by
    /// the railway, are the map's own, and as high as that over the survey.
    static let ground = Map3DSurveyedGround(id: "kansai-fushimi-inari", latitude: latitude, longitude: longitude, corners: [
            (-78.8, 78.8, 40.8), (49.2, 78.8, 51.7), (113.2, 78.8, 48.3), (177.2, 78.8, 55.4), (-78.8, 14.8, 39.5),
            (-14.8, 14.8, 43.6), (49.2, 14.8, 52.9), (113.2, 14.8, 54.0), (177.2, 14.8, 62.9), (-78.8, -49.2, 40.3),
            (-14.8, -49.2, 44.4), (49.2, -49.2, 48.2), (113.2, -49.2, 53.0), (177.2, -49.2, 60.7), (241.2, -49.2, 62.7),
    ])

    /// terracottaTile (the vermilion), heritageBrick, timber (the cypress
    /// bark), trunk, shopInterior, patinaGreen (the green roofs and
    /// lattices), embankment, slateRoofTile, signBracket (the torii's black),
    /// rail, steel, tunnelLining, ground (the plaster), paved, slatGold,
    /// terrazzo, limestoneWarm, concrete, platform, ballast, arcade.
    static let palette: [UInt32] = [
        Map3DPalette.terracottaTile,
        Map3DPalette.heritageBrick,
        Map3DPalette.timber,
        Map3DPalette.trunk,
        Map3DPalette.shopInterior,
        Map3DPalette.patinaGreen,
        Map3DPalette.embankment,
        Map3DPalette.slateRoofTile,
        Map3DPalette.signBracket,
        Map3DPalette.rail,
        Map3DPalette.steel,
        Map3DPalette.tunnelLining,
        Map3DPalette.ground,
        Map3DPalette.paved,
        Map3DPalette.slatGold,
        Map3DPalette.terrazzo,
        Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
        Map3DPalette.platform,
        Map3DPalette.ballast,
        Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-fushimi-inari", map: "kansai",
        latitude: latitude, longitude: longitude,
        // The gate's floor is 12 m over the model's foot and 1.5 m over its
        // surveyed height; the fitted ground at the middle is 3.26 m over
        // that floor.
        sink: 15.26,
        palette: palette,
        floodlit: [0, 14],
        encoded: encoded,
        // A hall of the shrine beside the landing of the steps (way 301527733).
        keeps: [(57.3, 36.8)],
        size: (412.04, 100.53, 38.40),
        terraces: courts + slopes)

    /// The courts cut into the hillside, just under the model's paving, and
    /// the ground under its flights of steps.
    private static let courts: [Map3DLandmarkTerrace] = ([
        // The stones before the gate.
        [(-79.14, 25.01, 9.65), (-78.69, 35.41, 9.67), (-86.49, 35.11, 9.42)],
        [(-78.69, 35.41, 9.67), (-79.14, 25.01, 9.65), (-78.39, 25.06, 9.67)],
        [(-86.09, 24.81, 9.43), (-101.69, 13.91, 8.92), (-79.09, 14.41, 9.64)],
        [(-101.69, 13.91, 8.92), (-86.09, 24.81, 9.43), (-101.69, 24.41, 8.93)],
        [(-86.49, 35.11, 9.42), (-86.09, 24.81, 9.43), (-79.14, 25.01, 9.65)],
        [(-79.09, 14.41, 9.64), (-79.14, 25.01, 9.65), (-86.09, 24.81, 9.43)],
        // The gate's fourteen steps.
        [(-79.14, 25.01, 9.65), (-79.09, 14.41, 9.64), (-74.29, 14.51, 11.75), (-74.59, 25.21, 11.65)],
        // The outer court, round the hall of worship.
        [(-35.64, 28.66, 12.00), (-32.39, 37.11, 12.00), (-35.99, 36.91, 12.00)],
        [(-32.39, 37.11, 12.00), (-35.64, 28.66, 12.00), (-31.89, 28.70, 12.00)],
        [(-35.19, 17.56, 12.00), (-30.59, 9.11, 12.00), (-30.99, 17.60, 12.00)],
        [(-35.19, 17.56, 12.00), (-64.29, 35.11, 12.00), (-63.69, 7.51, 12.00)],
        [(-35.99, 36.91, 12.00), (-64.29, 35.11, 12.00), (-35.64, 28.66, 12.00)],
        [(-63.69, 7.51, 12.00), (-30.59, 9.11, 12.00), (-35.19, 17.56, 12.00)],
        [(-64.29, 35.11, 12.00), (-35.19, 17.56, 12.00), (-35.64, 28.66, 12.00)],
        // The eleven steps to the inner hall.
        [(-35.64, 28.66, 12.00), (-35.19, 17.56, 12.00), (-30.19, 17.61, 14.16), (-30.64, 28.71, 14.16)],
        // The upper court: the inner and main halls and the halls round them.
        [(-25.69, 29.61, 14.16), (0.81, 50.81, 14.16), (-25.69, 50.31, 14.16)],
        [(0.81, 50.81, 14.16), (16.51, 0.91, 14.16), (15.71, 48.81, 14.16)],
        [(16.51, 0.91, 14.16), (24.71, -21.69, 14.16), (24.51, 0.31, 14.16)],
        [(16.51, 0.91, 14.16), (-4.89, -15.29, 14.16), (5.31, -22.09, 14.16)],
        [(-4.69, -0.09, 14.16), (-27.69, 9.01, 14.16), (-27.69, 0.81, 14.16)],
        [(-4.69, -0.09, 14.16), (16.51, 0.91, 14.16), (0.81, 50.81, 14.16)],
        [(5.31, -22.09, 14.16), (24.71, -21.69, 14.16), (16.51, 0.91, 14.16)],
        [(-4.69, -0.09, 14.16), (-25.69, 29.61, 14.16), (-27.69, 9.01, 14.16)],
        [(16.51, 0.91, 14.16), (-4.69, -0.09, 14.16), (-4.89, -15.29, 14.16)],
        [(0.81, 50.81, 14.16), (-25.69, 29.61, 14.16), (-4.69, -0.09, 14.16)],
        // The twenty-two steps up the hill.
        [(33.61, 42.91, 19.75), (33.91, 34.71, 19.83), (49.11, 34.91, 23.55), (48.71, 43.51, 23.45)],
    ] as [[(x: Float, y: Float, z: Float)]]).map { Map3DLandmarkTerrace($0, surface: .gravel) }

    /// The slopes from the courts up to the ground round them, the steep one
    /// behind the halls the hill's own: their points, metres east and north
    /// of the middle and over the model's foot, and their triangles.
    private static let bank: [Float] = [
        -16.19, 0.36, 14.16, -18.71, -2.04, 14.51, -12.96, -2.27, 14.87, -30.19, 6.63, 14.51, -32.22, 7.53, 13.52, -32.18, 6.72, 13.54,
        -57.07, 7.83, 12.00, -63.69, 7.51, 12.00, -58.57, 6.26, 12.35, -45.39, 6.89, 12.69, -38.81, 7.21, 13.11, -43.83, 8.47, 12.00,
        -30.59, 9.11, 12.00, -37.21, 8.79, 12.00, -29.79, 9.11, 14.16, -29.99, 13.36, 14.16, -53.92, 37.27, 12.50, -59.87, 36.89, 12.35,
        -58.63, 35.47, 12.00, -41.65, 36.55, 12.00, -35.99, 36.91, 12.00, -36.08, 38.41, 13.59, -32.39, 37.11, 12.00, -30.98, 38.69, 13.74,
        -32.14, 32.91, 12.00, -31.89, 28.70, 12.00, -30.54, 31.27, 13.85, -21.94, 0.58, 14.16, -27.69, 0.81, 14.16, -24.45, -1.82, 14.51,
        -30.79, 13.36, 12.00, -30.19, 17.61, 14.16, -30.99, 17.60, 12.00, -7.22, -2.49, 15.22, -10.44, 0.14, 14.16, -30.64, 28.71, 14.16,
        -64.29, 35.11, 12.00, -42.03, 38.03, 13.27, -47.31, 36.19, 12.00, -51.98, 6.57, 12.35, -52.97, 35.83, 12.00, -50.45, 8.15, 12.00,
        -47.98, 37.65, 12.89, -12.44, 50.56, 14.16, -5.81, 50.69, 14.16, -10.70, 53.09, 14.64, -30.76, 34.98, 13.80, -28.19, 31.70, 14.51,
        -19.06, 50.44, 14.16, -16.53, 52.98, 14.51, -101.69, 24.41, 8.93, -103.29, 25.97, 9.23, -103.29, 19.12, 9.23, -90.39, 12.56, 9.80,
        -84.74, 14.28, 9.46, -90.39, 14.16, 9.28, -77.48, 13.24, 10.69, -74.29, 14.51, 11.75, -79.09, 14.41, 9.64, -74.59, 25.21, 11.65,
        -78.39, 25.06, 9.67, -79.14, 25.01, 9.65, -82.64, 36.86, 10.61, -88.15, 36.65, 10.20, -86.49, 35.11, 9.42, -96.49, 24.54, 9.10,
        -98.11, 26.10, 9.40, -101.69, 13.91, 8.92, -101.69, 19.16, 8.93, -91.29, 24.68, 9.26, -87.75, 26.37, 10.02, -92.93, 26.24, 9.68,
        -83.93, 12.70, 10.18, -77.48, 12.85, 10.69, -103.29, 12.27, 9.22, -86.09, 24.81, 9.43, -96.84, 12.42, 9.43, -96.04, 14.03, 9.10,
        -86.29, 29.96, 9.43, -87.95, 31.51, 10.11, -82.59, 35.26, 9.55, -78.69, 35.41, 9.67, -76.83, 26.31, 11.02, -77.14, 37.07, 11.01,
        -78.54, 30.23, 9.67, -76.98, 31.69, 10.91, 26.99, 2.39, 19.70, 31.69, -4.44, 19.88, 31.81, 1.81, 20.36, 31.44, -16.94, 18.93,
        27.22, -23.32, 17.85, 31.31, -23.19, 18.45, 24.71, -21.69, 14.16, 21.57, -24.26, 17.20, 27.23, -24.14, 17.79, 5.31, -22.09, 14.16,
        0.58, -21.94, 15.92, 4.58, -24.61, 16.19, -4.89, -15.29, 14.16, -7.41, -16.62, 15.38, -3.41, -19.28, 15.65, -4.76, -5.16, 14.16,
        -4.69, -0.09, 14.16, -7.35, -11.91, 15.33, 0.21, -18.69, 14.16, 24.51, 0.31, 14.16, 24.56, -5.19, 14.16, 20.51, 0.61, 14.16,
        16.40, 7.75, 14.16, 16.51, 0.91, 14.16, 23.31, 16.73, 20.06, 16.17, 21.44, 14.16, 16.28, 14.60, 14.16, 23.11, 30.56, 19.85,
        15.94, 35.12, 14.16, 16.05, 28.28, 14.16, 0.95, 53.31, 16.33, -4.88, 53.20, 15.48, 0.81, 50.81, 14.16, 5.78, 50.14, 14.16,
        6.69, 52.54, 17.17, 15.71, 48.81, 14.16, 18.18, 50.69, 18.84, 18.17, 51.00, 18.83, 22.91, 44.39, 19.62, 22.81, 51.31, 19.48,
        23.21, 23.64, 19.95, 23.41, 9.81, 19.73, 23.51, 2.89, 19.23, 26.99, 2.63, 19.72, 31.56, -10.69, 19.41, 18.24, -21.82, 14.16,
        15.90, -24.37, 16.86, 10.24, -24.49, 16.53, 15.82, 41.97, 14.16, 10.74, 49.48, 14.16, 12.43, 51.77, 18.02, 23.01, 37.48, 19.74,
        11.78, -21.96, 14.16, -7.28, -7.20, 15.27, -4.82, -10.22, 14.16, 24.66, -16.19, 14.16, 24.61, -10.69, 14.16, 48.71, 43.51, 23.45,
        49.85, 44.76, 24.08, 44.02, 44.52, 22.65, 38.98, 34.78, 21.07, 33.91, 34.71, 19.83, 38.62, 33.57, 22.02, 33.76, 38.81, 19.79,
        32.56, 38.78, 21.07, 49.11, 34.91, 23.55, 44.04, 34.84, 22.31, 44.50, 33.65, 22.84, 33.61, 42.91, 19.75, 38.64, 43.11, 20.98,
        38.20, 44.29, 21.76, 32.75, 33.49, 21.20, 32.37, 44.06, 20.95, 43.68, 43.31, 22.22, 50.37, 33.73, 24.20, 50.11, 39.24, 24.14,
        48.91, 39.21, 23.50,
    ]
    private static let bankTriangles: [Int] = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 4, 12, 13, 12, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 21, 24, 25, 26,
        27, 28, 29, 3, 14, 12, 30, 31, 32, 2, 33, 34, 26, 25, 35, 36, 18, 17, 21, 37, 19, 15, 31, 30, 38, 19, 37, 30, 12, 15,
        21, 20, 22, 8, 39, 6, 13, 11, 10, 18, 40, 16, 41, 6, 39, 13, 10, 4, 42, 16, 40, 43, 44, 45, 39, 9, 41, 40, 38, 42,
        11, 41, 9, 37, 42, 38, 12, 4, 3, 46, 23, 22, 22, 24, 46, 26, 46, 24, 47, 26, 35, 29, 1, 27, 0, 27, 1, 34, 0, 2,
        48, 43, 49, 45, 49, 43, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 50, 65, 66, 52, 67, 68, 69, 70, 71,
        58, 72, 73, 74, 67, 52, 72, 58, 54, 52, 68, 50, 69, 75, 70, 54, 53, 72, 76, 67, 74, 73, 56, 58, 66, 51, 50, 77, 76, 53,
        77, 67, 76, 71, 66, 65, 55, 77, 53, 65, 69, 71, 78, 70, 75, 79, 70, 78, 78, 64, 79, 64, 63, 79, 64, 80, 62, 80, 81, 62,
        82, 60, 59, 81, 83, 62, 84, 60, 82, 85, 83, 81, 82, 85, 84, 81, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97,
        98, 99, 100, 101, 102, 33, 33, 102, 34, 103, 99, 98, 96, 95, 104, 87, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118,
        119, 120, 116, 121, 122, 123, 122, 124, 125, 115, 126, 113, 112, 127, 110, 128, 86, 129, 106, 130, 87, 92, 90, 89, 131, 132, 93, 97, 133, 95,
        128, 108, 107, 121, 134, 124, 135, 136, 120, 123, 136, 121, 134, 137, 124, 110, 126, 111, 105, 87, 86, 138, 95, 133, 127, 112, 108, 116, 118, 119,
        114, 113, 137, 44, 118, 117, 108, 128, 127, 117, 45, 44, 33, 139, 101, 140, 101, 139, 139, 103, 140, 98, 140, 103, 104, 98, 100, 100, 96, 104,
        133, 132, 138, 131, 138, 132, 93, 92, 131, 94, 90, 92, 141, 92, 89, 120, 119, 135, 89, 130, 141, 136, 135, 121, 130, 142, 141, 124, 122, 121,
        106, 142, 130, 137, 134, 114, 86, 128, 105, 115, 111, 126, 107, 105, 128, 143, 144, 145, 146, 147, 148, 147, 149, 150, 151, 152, 153, 154, 155, 156,
        149, 154, 150, 150, 157, 147, 154, 158, 150, 148, 147, 157, 156, 158, 154, 152, 146, 148, 145, 156, 155, 148, 153, 152, 155, 159, 145, 153, 160, 151,
        159, 143, 145, 161, 151, 160, 162, 151, 161,
    ]
    /// So many of them, round the courts in front, are gravel; the rest are
    /// the hill's.
    private static let gravelled = 76
    private static var slopes: [Map3DLandmarkTerrace] {
        stride(from: 0, to: bankTriangles.count, by: 3).map { at in
            Map3DLandmarkTerrace(bankTriangles[at..<(at + 3)].map { (bank[$0 * 3], bank[$0 * 3 + 1], bank[$0 * 3 + 2]) }, surface: at / 3 < gravelled ? .gravel : .bank)
        }
    }
}

/// Kobe Port Tower (神戸ポートタワー, 1963) on Meriken Park's pier: the
/// red hyperboloid of steel tubes round its white core, the five
/// observation floors flaring out at the top and the 2024 roof deck, 108 m
/// to the top. OSM way 99457921, a 26.1 m circle; not turned
/// (`--raise 1.5`).
enum Map3DKobePortTower {
    /// stone, limestoneWarm, mtrCharcoal, tileWhite, mtrRoofSilver,
    /// containers[0] (the tower's red), paneSky.
    static let palette: [UInt32] = [
        Map3DPalette.stone,
        Map3DPalette.limestoneWarm,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.tileWhite,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.containers[0],
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-kobe-port-tower", map: "kansai",
        latitude: 34.6826279, longitude: 135.1867241,
        // Its round base 1.5 m into the ground (DEM: 0.31 m of fall).
        sink: 1.5,
        palette: palette,
        glass: [2], floodlit: [5],
        encoded: encoded,
        size: (26.10, 26.10, 109.50))
}

/// Decision 1639: Togetsukyo (渡月橋) over the Katsura at Arashiyama.
/// The studio's +x runs north along OSM way 519319727 (5.9° east of
/// north after `--turn 84.1`), with the upstream posts on the west.
enum Map3DKyotoTogetsukyo {
    static let palette: [UInt32] = [
        Map3DPalette.trackInsulator,
        Map3DPalette.timberSiding,
        Map3DPalette.portal,
        Map3DPalette.concrete,
        Map3DPalette.slateRoofTile,
        Map3DPalette.tymetroDark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-kyoto-togetsukyo", map: "kansai",
        latitude: 35.0128703, longitude: 135.6777636,
        // The road at the abutments, measured from the riverbed.
        deck: 5.3,
        palette: palette,
        floodlit: [0],
        encoded: encoded,
        size: (27.18, 154.46, 7.25))
}

/// Decision 1647: Tō-ji's five-storied pagoda (東寺五重塔, 1644), Kyoto:
/// unpainted dark-brown timber and slate-grey hon-gawara roofs rising
/// 55.00 m above its stone plinth (0.50 m underground skirt). Centred on
/// OSM way 187657226 (20.52 m by 20.39 m, bearing 0.0°; `--turn 0`).
enum Map3DKyotoTojiPagoda {
    static let palette: [UInt32] = [
        Map3DPalette.slateRoofTile,
        Map3DPalette.portal,
        Map3DPalette.timberSiding,
        Map3DPalette.trackInsulator,
        Map3DPalette.tymetroDark,
        Map3DPalette.concrete,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.patinaGreen,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-kyoto-toji-pagoda", map: "kansai",
        latitude: 34.9798715, longitude: 135.7487227,
        // Its stone plinth reaches 0.50 m below ground (GSI DEM: 0.36 m of fall).
        sink: 0.50,
        palette: palette,
        floodlit: [1],
        encoded: encoded,
        size: (20.40, 20.40, 55.50))
}

extension Map3DOsakaCastleKeep {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaCastleKeepMesh.encoded }
}

extension Map3DOsakaTsutenkaku {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaTsutenkakuMesh.encoded }
}

extension Map3DKyotoTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoTowerMesh.encoded }
}

extension Map3DKyotoKiyomizuDera {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoKiyomizuDeraMesh.encoded }
}

extension Map3DKyotoFushimiInari {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoFushimiInariMesh.encoded }
}

extension Map3DKobePortTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DKobePortTowerMesh.encoded }
}

extension Map3DKyotoTogetsukyo {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoTogetsukyoMesh.encoded }
}

extension Map3DKyotoTojiPagoda {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoTojiPagodaMesh.encoded }
}
