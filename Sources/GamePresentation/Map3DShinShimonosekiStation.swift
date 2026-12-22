// JR Shin-Shimonoseki Station (JR 新下関駅), the elevated Sanyo Shinkansen
// (`sanyoshinkansen:SY`) Yamaguchi-side gateway through-station main hall in
// Shimonoseki, Yamaguchi Prefecture on the `fukuoka` map: a 110.00 m by
// 45.45 m core station hall rotated along the real 10.2° NNE Shinkansen axis
// (64.21 m east–west by 116.31 m north–south, 18.80 m tall), featuring
// exposed pure-white elevated steel-frame bays with three-tier blue-grey
// windbreak curtain glazing (two `paneSky` upper/middle rows over a bright
// `commPanelGlass` lower reflection strip) and horizontal white louvers at
// both end bays, twin gently sloped silver-grey platform canopies separated
// by a full-length open-air central through-track sky slot, a concrete box
// girder with slanted corbels and a plain dark-framed signboard on the east
// facade, painted-white 1F load-bearing piers, chamfered pale-silver long
// 1F entrance canopies on slender dark-steel columns, warm tan brick and
// deeper grey-brown accent masonry on the east concourse, and a glazed
// concrete entrance hall on the west.
//
// Original low-poly architectural model by the local studio from Geospatial
// Information Authority of Japan Optimized Vector Tiles (`optimal_bvmap-v1`
// twin canopy outlines `BldA[153]`/`BldA[154]` and `RailCL` 10.2° NNE
// Shinkansen axis), OpenStreetMap footprints (ODbL 1.0, clearing east-side
// apartment `way/388983641` by 1.55 m), and Wikimedia Commons site
// photographs (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-shin-shimonoseki-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-shin-shimonoseki.md`). Written
// here by `tools/landmarks/glb_to_swift.py --turn 79.8 --centre` (``encoded``)
// so the model aligns its local `+X` axis (10.2° NNE along Sanyo Shinkansen)
// and centres its asymmetric east/west canopy envelope (-23.45 m to +22.00 m,
// shifted +0.71 m east and -0.13 m north in ``RealWorldFrame`` metres from
// the GSI twin-canopy origin 34.0080633, 130.9492550). Decision 1778.

import Map3DMeshData

/// JR Shin-Shimonoseki Station in Shimonoseki, Yamaguchi Prefecture on Kyushu's map (decision 1778).
enum Map3DShinShimonosekiStation {
    /// frameWhite (tileWhite), wallLight (concreteWalls[2]), concrete
    /// (concrete), roofSilver (mtrSilver), brickTan (timber), brickWarm
    /// (redBrick), trackSlate (roofSlate), darkTrim (tymetroDark), paneSky
    /// (paneSky, elevated upper/middle curtain wall and 1F lobby glazing lit
    /// at night), commPanelGlass (commPanelGlass, elevated lower curtain-wall
    /// daylight band lit at night), brickDark (trackInsulator): all 11
    /// existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.concreteWalls[2],
        Map3DPalette.concrete,
        Map3DPalette.mtrSilver,
        Map3DPalette.timber,
        Map3DPalette.redBrick,
        Map3DPalette.roofSlate,
        Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
        Map3DPalette.trackInsulator,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-shin-shimonoseki", map: "fukuoka",
        // GSI twin-canopy origin (34.0080633, 130.9492550) plus `--centre`
        // shift (+0.71 m east, -0.13 m north in RealWorldFrame metres).
        latitude: 34.0080621, longitude: 130.9492627,
        palette: palette,
        // Both `paneSky` (8) and `commPanelGlass` (9) are strictly vertical
        // curtain-wall / lobby glazing lit at night (no roof skylights).
        glass: [8, 9],
        encoded: encoded,
        // Decision 1020: elevated Sanyo Shinkansen through-station hall whose
        // track deck sits at 10.00 m and twin platform canopy trusses clear
        // 16.90 m with a full-length open-air central slot, leaving the game's
        // elevated Shinkansen platforms laid (`suppressesPlatforms: .none`)
        // while suppressing the generic station house and kit canopy.
        station: Map3DStationLandmark(railHeight: 10.3),
        // 64.21 m east–west by 116.31 m north–south (110.00 × 45.45 m rotated to 10.2°), 18.80 m tall.
        size: (64.21, 116.31, 18.80))
}

extension Map3DShinShimonosekiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShinShimonosekiStationMesh.encoded }
}
