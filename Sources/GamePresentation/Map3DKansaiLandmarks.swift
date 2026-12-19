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
// sign or company mark is drawn.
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
        encoded: encoded,
        size: (53.00, 44.00, 132.50))
}

/// Kiyomizu-dera's main hall (清水寺本堂, 1633) on the Higashiyama
/// hillside: its deep cypress-bark roof, the wings either side and the
/// stage (清水の舞台) out over the valley on its 13 m grid of keyaki
/// posts and tie beams. OSM ways 102164590 (the hall, 43.62 m along 81.0°)
/// and 340294693 (the stage); the studio's model faces south from the
/// hall's middle, turned here 9° anticlockwise so it faces 171°
/// (`--turn 9 --raise 4.0`), its footprint's middle 2.96 m south of the
/// hall's.
enum Map3DKyotoKiyomizuDera {
    /// trackPaving, granite, timberSiding, timber, limestoneWarm,
    /// mtrCharcoal, slateRoofTile, patinaGreen, trackInsulator (the bark
    /// roof), trackSlab.
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.granite,
        Map3DPalette.timberSiding,
        Map3DPalette.timber,
        Map3DPalette.limestoneWarm,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.slateRoofTile,
        Map3DPalette.patinaGreen,
        Map3DPalette.trackInsulator,
        Map3DPalette.trackSlab,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-kiyomizu-dera", map: "kansai",
        latitude: 34.9947964, longitude: 135.7849699,
        // The stage's posts and the hillside's stone footing reach 4 m
        // below the valley floor the posts stand on (DEM: 12.99 m of fall
        // under the hall and its stage).
        sink: 4.0,
        palette: palette,
        encoded: encoded,
        // 39.16 m by 40.06 m turned 9°; the ridge 31 m over the posts'
        // feet, over the 4 m below.
        size: (43.45, 43.67, 35.00))
}

/// Fushimi Inari Taisha's tower gate (伏見稲荷大社楼門, 1589) and, behind
/// it up the hill, the two rows of vermilion torii of the Senbon Torii as
/// their first stretch. OSM way 105449733 (the gate, 29.27 m along 176.5°
/// by 11.43 m, facing west to 266.5°); the studio's gate faces south from
/// its middle with the torii to its north, turned here 86.5° clockwise
/// (`--turn -86.5 --raise 1.5`), so the torii run east of it and the
/// footprint's middle is 11.88 m east of the gate's.
enum Map3DKyotoFushimiInari {
    /// stone, granite, heritageBrick (the vermilion), tileWhite,
    /// cityRoofs[3] (the green lattices), terracottaTile, mtrCharcoal,
    /// cityRoofs[2], slatGold, arcade.
    static let palette: [UInt32] = [
        Map3DPalette.stone,
        Map3DPalette.granite,
        Map3DPalette.heritageBrick,
        Map3DPalette.tileWhite,
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.terracottaTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.slatGold,
        Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-fushimi-inari", map: "kansai",
        latitude: 34.9671315, longitude: 135.7727819,
        // The gate's stone base and the torii's footings 1.5 m into the
        // ground.
        sink: 1.5,
        palette: palette,
        encoded: encoded,
        // 29.26 m wide, 38.35 m with the torii, turned 86.5°.
        size: (39.36, 29.90, 17.18))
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
