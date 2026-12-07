// Tosu Station (鳥栖駅), the historic 1903 Meiji-era wooden railway hub
// on JR Kyushu's Relay Kamome (`jrkyushu:RK`) in Saga Prefecture on the
// `fukuoka` map: a 124.32 m by 210.70 m ground-level complex (10.21 m tall)
// aligned along the real station axis, featuring the hipped slate-tiled
// main hall, triangular west gable porch, white brick chimney, pale blue-grey
// panelled facade, dark brown steel west forecourt canopy, and three
// curved open ground-level platforms with cream-painted Meiji steel-rail
// posts and light metal double-pitched canopies.
//
// Modelled by the local studio in headless Blender on top of MLIT / Tosu
// City Project PLATEAU 2025 official LOD2 six-building geometry (PDL 1.0 /
// CC BY 4.0 compatible: `3D都市モデル（Project PLATEAU）鳥栖市（2025）
// （国土交通省／鳥栖市）
// （https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）
// を加工して作成`), checked against OpenStreetMap footprints and all 69
// game + OSM railway corridors (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-tosu-2026-12/revision-1`).
// Written here by `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``,
// without `--centre`) so the model stays aligned to the PLATEAU origin
// (33.3738297, 130.5196440). Decision 1213.

import Map3DMeshData

/// Tosu Station in Saga Prefecture on Kyushu's map (decision 1213).
enum Map3DTosuStation {
    /// slateTile (slateRoofTile), charcoalTrim (cityRoofs[2]), canopyMetal
    /// (cityConcreteWalls[3]), steelFrame (steel), wallOffWhite
    /// (cityConcreteWalls[4]), wallPanel (concreteWalls[0]), railPostCream
    /// (limestoneWarm), concretePier (concrete), platformDeck (slateRoofTile),
    /// platformYellow (hallWalls[4]), windowPane (paneSky, vertical glazing
    /// lit at night), arcadeShadow (arcade): all 12 existing ``Map3DPalette``
    /// slots.
    static let palette: [UInt32] = [
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.steel,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.concreteWalls[0],
        Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
        Map3DPalette.slateRoofTile,
        Map3DPalette.hallWalls[4],
        Map3DPalette.paneSky,
        Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-tosu", map: "fukuoka",
        // Project PLATEAU Tosu City 2025 official LOD2 origin (no `--centre` shift).
        latitude: 33.3738297, longitude: 130.5196440,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing on the main hall, south wing, north
        // corridor, and underpass stair screens.
        glass: [10],
        encoded: encoded,
        // Decision 1020 & 1200: a ground-level station landmark whose three
        // architectural platforms (0.95 m deck, ≥ 4.59 m canopy clearance)
        // replace the game's generic station house, canopies, and surface
        // platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .all),
        // LANDMARK-PLINTH (decision 1162): Kyushu's drawnGround rises 1.0 m
        // (16.0-17.0 m) across the 210.70 m north-south footprint, which
        // would sink the 17.0 m end under grass. Stand on the high side and
        // skirt the low side in concrete (cut clear by `stationRoom`).
        plinth: Map3DPalette.concrete,
        // 124.32 m east–west by 210.70 m north–south, 10.21 m tall.
        size: (124.32, 210.70, 10.21))
}

extension Map3DTosuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTosuStationMesh.encoded }
}
