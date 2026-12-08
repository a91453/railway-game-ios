// Sasebo Station (佐世保駅), the elevated western terminus of JR Kyushu's
// Sasebo Line and Matsuura Railway's Nishi-Kyushu Line in Nagasaki
// Prefecture on the `fukuoka` map: a 175.86 m by 152.62 m complex (18.89 m
// tall at the east-exit triple-arch portico) aligned along the real
// -39.81° (azimuth 129.81°) station axis, featuring the warm pink-ochre
// three-arch east portico with red brick keystones, the central
// triple-vault white membrane concourse, arched east-wing bays with dark
// charcoal ribs over recessed 1F commercial arcades, the harbour-side west
// (Minato-guchi) triple-arch facade with semicircular clerestory glazing
// and elevated glass windbreak screens over solid 1F walls, three JR
// elevated island platforms (13.94 m canopy top) and the stepped lower
// Matsuura Railway northwest island platform (12.04 m canopy top), spanned
// by curved silver cross-track steel arch beams over the 7.00 m rail deck.
//
// Modelled by the local studio in headless Blender on top of MLIT / Sasebo
// City Project PLATEAU 2022 official LOD2 three-building geometry (PDL 1.0
// / CC BY 4.0 compatible: `3D都市モデル（Project PLATEAU）佐世保市（2022）
// （国土交通省／佐世保市）
// （https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）
// を加工して作成`), checked against OpenStreetMap footprints and all 23
// elevated railway corridors (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-sasebo-2026-12/revision-1`).
// Written here by `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``,
// without `--centre`) so the model stays aligned to the PLATEAU origin
// (33.1640068, 129.7258043). Decision 1230.

import Map3DMeshData

/// Sasebo Station in Nagasaki Prefecture on Kyushu's map (decision 1230).
enum Map3DSaseboStation {
    /// porticoStone (redBrick), westPinkStone (houseWalls[6]), brickAccent
    /// (heritageBrick), sailCream (houseWalls[1]), limestoneBand
    /// (limestoneWarm), wallPanel (cityConcreteWalls[4]), ribCharcoal
    /// (slateRoofTile), canopySteel (cityRoofs[1]), archSteel (steel),
    /// silverRoof (roof), concretePier (concrete), platformDeck (terrazzo),
    /// platformYellow (hallWalls[4]), arcadeShadow (arcade), windowPane
    /// (paneSky, vertical glazing lit at night): all 15 existing
    /// ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.redBrick,
        Map3DPalette.houseWalls[6].color,
        Map3DPalette.heritageBrick,
        Map3DPalette.houseWalls[1].color,
        Map3DPalette.limestoneWarm,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.steel,
        Map3DPalette.roof,
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.hallWalls[4],
        Map3DPalette.arcade,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-sasebo", map: "fukuoka",
        // Project PLATEAU Sasebo City 2022 official LOD2 origin (no `--centre` shift).
        latitude: 33.1640068, longitude: 129.7258043,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000, Z_min >= 8.14 m)
        // and draw as night-lit elevated glazing on the east-wing band windows,
        // west-gate semicircular clerestories, and west-wing windbreak screens.
        glass: [14],
        encoded: encoded,
        // Decision 1020 & 1200: a fully elevated terminal station whose four
        // built-in island platforms (JR 8.08 m, MR 8.05 m over 7.00 m rails)
        // replace all generic non-tunnel platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 7.0, suppressesPlatforms: .all),
        // LANDMARK-PLINTH (decision 1162 & 1227): Sasebo's harbour-side coastal
        // terrain slopes ~1.00 m across the station (3.00 m harbour side to
        // 4.00 m inland side). Stand the 1F concourse and east portico on the
        // high side and skirt the downhill harbour side cleanly in concrete
        // instead of sinking the 1F arcade nearly 1 m under drawnGround.
        plinth: Map3DPalette.concrete,
        // 175.86 m east–west by 152.62 m north–south, 18.89 m tall.
        size: (175.86, 152.62, 18.89))
}

extension Map3DSaseboStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DSaseboStationMesh.encoded }
}
