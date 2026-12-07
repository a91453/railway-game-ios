// Takeo-Onsen Station (武雄温泉駅), the across-the-platform interchange hub
// between the Nishi-Kyushu Shinkansen (`kyushushinkansen:NK`) and JR Kyushu's
// Relay Kamome (`jrkyushu:RK`) in Saga Prefecture on the `fukuoka` map: a
// 164.97 m by 130.36 m elevated complex (21.66 m tall) along the real 33.40°
// station axis, with the 2022 Mifuneyama-guchi (south) dark-charcoal sloping
// roof, warm vertical timber louver facade and white truss entrance hall, the
// historic Romon-guchi (north) red brick ground storey with warm cream bands,
// patina-green semicircular arched porch and deep-framed glass upper wall, and
// concrete viaduct piers grounding both northeast and southwest wing extensions.
//
// Modelled by the local studio in headless Blender on top of MLIT / Takeo City
// Project PLATEAU 2022 official LOD2 building geometry (PDL 1.0 / CC BY 4.0
// compatible: `3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）
// （https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022）を加工して作成`),
// checked against OpenStreetMap footprints and all 21 game + OSM railway
// corridors (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-takeo-onsen-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-takeo-onsen.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``, without `--centre`)
// so the model stays aligned to the PLATEAU origin (33.1962508, 130.0230564).
// Decision 1192.

import Map3DMeshData

/// Takeo-Onsen Station in Saga Prefecture on Kyushu's map (decision 1192).
enum Map3DTakeoOnsenStation {
    /// roofCharcoal (cityRoofs[2]), slateMetal (slateRoofTile), roofSteel
    /// (cityRoofs[1]), warmTimber (timber), deepTimber (trunk), wallOffWhite
    /// (cityConcreteWalls[4]), concretePier (concrete), platformStone
    /// (terrazzo), northBrick (heritageBrick), creamBand (limestoneWarm),
    /// patinaCanopy (patinaGreen), windowPane (paneSky, vertical glazing lit
    /// at night), arcadeShadow (arcade): all 13 existing ``Map3DPalette``
    /// slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.timber,
        Map3DPalette.trunk,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.heritageBrick,
        Map3DPalette.limestoneWarm,
        Map3DPalette.patinaGreen,
        Map3DPalette.paneSky,
        Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-takeo-onsen", map: "fukuoka",
        // Project PLATEAU Takeo City 2022 official LOD2 origin (no `--centre` shift).
        latitude: 33.1962508, longitude: 130.0230564,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| < 0.05) and draw as
        // night-lit curtain glazing on both south and north elevations.
        glass: [11],
        encoded: encoded,
        // Decision 1020: an elevated station landmark whose viaduct deck sits at
        // 8.40 m, platform paving at 9.60 m (< 10.0 - 0.30 m clearance floor),
        // and lowest track canopies at ≥ 16.56 m (> 10.0 + 6.50 m train room),
        // aligning directly with `kyushushinkansen:NK` and `jrkyushu:RK` on
        // their 10 m viaduct while suppressing the game's generic station house
        // and kit canopy.
        station: Map3DStationLandmark(railHeight: 10),
        // 164.97 m east–west by 130.36 m north–south, 21.66 m tall.
        size: (164.97, 130.36, 21.66))
}

extension Map3DTakeoOnsenStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTakeoOnsenStationMesh.encoded }
}
