// The Victorian iron-and-glass terminus station on Lantau's Penny's Bay
// branch line (竹篙灣樂園線終點站), north-east of the fairy-tale park on
// the `hongkong` map: an 84.80 m by 35.40 m curved green-iron arch canopy
// (15.50 m high) with alternating skylight bands, an octagonal patina-green
// east entrance pavilion, limestone terraced podium and open stepped
// concourse, leaving a 7.20 m wide, ≥ 7.35 m high open track corridor along
// its north side for the branch line.
//
// Modelled originally by the local studio in headless Blender from five
// site photographs and OpenStreetMap way 112659018 (ODbL 1.0; no HK Lands
// Department GLTF0 geometry included — tile 10-NE-16C has no station hall
// mesh, only an east footbridge) (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/hk-resort-station-2026-12/revision-1`,
// #1129). Written here by `tools/landmarks/glb_to_swift.py --turn 0`
// (``encoded``, without `--centre`) so the model stays centred on OSM
// way 112659018's verified anchor (22.3153919, 114.0451412).
// Decision 1187 (decision 1110 §7: neutral geographic/railway naming only).

import Map3DMeshData

/// Penny's Bay resort line terminus station on Lantau, Hong Kong (decision 1187).
enum Map3DHKResortStation {
    /// ironGreen (cityRoofs[3]), patinaGreen, roofSilver (officeWalls[1]),
    /// canopyGlass (paneSky, vertical glazing lit at night), limestoneWarm,
    /// terrazzoFloor (terrazzo), slateShadow (slateRoofTile), concreteBase
    /// (concrete): all eight existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.patinaGreen,
        Map3DPalette.officeWalls[1],
        Map3DPalette.paneSky,
        Map3DPalette.limestoneWarm,
        Map3DPalette.terrazzo,
        Map3DPalette.slateRoofTile,
        Map3DPalette.concrete,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-resort-station", map: "hongkong",
        // OSM way 112659018 centre (studio-verified anchor, no `--centre` shift).
        latitude: 22.3153919, longitude: 114.0451412,
        palette: palette,
        // `canopyGlass` vertical window faces (|n.z| < 0.7) on the north-east
        // wing draw as night-lit glazing; sloped roof skylights stay plain sky glass.
        glass: [3],
        encoded: encoded,
        // Decision 1020: a station landmark, so the branch line's tracks and
        // platform run through the open north corridor both before and after
        // the line is acquired, while the game's generic station house and
        // kit canopy are omitted.
        station: Map3DStationLandmark(),
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // ~1.13 m across the 84.8 m × 35.4 m footprint (8.12–9.24 m), which
        // would sink the uphill concourse nearly 1 m below grass. Stand the
        // floor on the highest ground under its foot (all foot vertices lie
        // south of Y = +10.50 m, clear of the north track corridor) and skirt
        // the downhill side in matching warm limestone.
        plinth: Map3DPalette.limestoneWarm,
        // 84.80 m east–west by 35.40 m north–south, 15.50 m tall.
        size: (84.80, 35.40, 15.50))
}

extension Map3DHKResortStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKResortStationMesh.encoded }
}
