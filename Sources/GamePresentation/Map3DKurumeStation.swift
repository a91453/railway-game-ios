// Kurume Station (久留米駅), the Chikugo-region elevated hub on the Kyushu
// Shinkansen (`kyushushinkansen:KS`) alongside JR Kyushu's Kagoshima and
// Kyudai Main Lines in Fukuoka Prefecture on the `fukuoka` map: a 118.52 m
// by 210.53 m complex (23.37 m tall) aligned along the real station axis,
// with twin red-brick semicircular arched entrance halls at Suitengu-guchi
// (west) and Machinaka-guchi (east) framed by warm limestone springer bands
// and keystones, radial silver-framed arched curtain glazing, curved glass
// entrance canopies, the elevated Shinkansen curved blue-green glass vault
// and silver-white north/south cladding with open end portals, a barrel-roofed
// concourse bridge over the ground-level conventional lines, and a warm-timber
// louvered southeast annex.
//
// Modelled by the local studio in headless Blender on top of MLIT / Kurume
// City Project PLATEAU 2020 official LOD2 building geometry (PDL 1.0 / CC BY
// 4.0 compatible: `3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）
// （https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020）を加工して作成`),
// checked against OpenStreetMap footprints and all 32 game + OSM railway
// corridors (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-kurume-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-kurume.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``, without `--centre`)
// so the model stays aligned to the PLATEAU origin (33.3205899, 130.5014194).
// Decision 1197.

import Map3DMeshData

/// Kurume Station in Fukuoka Prefecture on Kyushu's map (decision 1197).
enum Map3DKurumeStation {
    /// archBrick (heritageBrick), stoneBand (limestoneWarm), shellWhite
    /// (cityConcreteWalls[4]), silverPanel (roof), roofSteel (cityRoofs[1]),
    /// roofCharcoal (cityRoofs[2]), slateMetal (slateRoofTile), vaultTeal
    /// (patinaGreen), canopyTint (officeWalls[0]), warmTimber (timber),
    /// concretePier (concrete), platformStone (terrazzo), windowPane (paneSky,
    /// vertical glazing lit at night), arcadeShadow (arcade): all 14 existing
    /// ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.heritageBrick,
        Map3DPalette.limestoneWarm,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.roof,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.patinaGreen,
        Map3DPalette.officeWalls[0],
        Map3DPalette.timber,
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.paneSky,
        Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-kurume", map: "fukuoka",
        // Project PLATEAU Kurume City 2020 official LOD2 origin (no `--centre` shift).
        latitude: 33.3205899, longitude: 130.5014194,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| < 0.05) and draw as
        // night-lit curtain glazing on both arched entrances and Shinkansen halls.
        glass: [12],
        encoded: encoded,
        // Decision 1020: an elevated station landmark whose Shinkansen viaduct
        // deck sits at 9.90 m, platforms 11/12 at 11.20 m (below the 11.5 - 0.30 m
        // clearance floor when stretched onto Kyushu Shinkansen's drawn viaduct),
        // and lowest track roof at 21.20 m (> 11.5 + 6.50 m train room), aligning
        // directly with `kyushushinkansen:KS` while suppressing the game's
        // generic station house and kit canopy.
        station: Map3DStationLandmark(railHeight: 11.5),
        // 118.52 m east–west by 210.53 m north–south, 23.37 m tall.
        size: (118.52, 210.53, 23.37))
}

extension Map3DKurumeStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKurumeStationMesh.encoded }
}
