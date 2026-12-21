// JR Hyugashi Station (JR 日向市駅), the elevated 1-island, 2-track
// Miyazaki-cedar timber-ribbed station of JR Kyushu's Nippo Main Line
// (`jrkyushu:NS`, `NS20`) in Hyuga, Miyazaki Prefecture on the `fukuoka`
// map: a 122.27 m by 36.00 m station hall aligned along the real 0.2° N
// Nippo Line axis (36.13 m east–west by 122.27 m north–south, 14.80 m tall),
// featuring Hiroshi Naito's shallow arched slate-grey metal roof with a
// narrow central ridge skylight and warm Hyuga-cedar glulam arch ribs over
// timber ceiling boarding, full-height two-tone glazed curtain walls (darker
// `paneSky` upper band above brighter `commPanelGlass` lower reflection band
// with dark mullions and exposed galvanized Warren V-truss struts), a
// concrete viaduct box girder carrying the built-in island platform with
// central stairwell, portals and benches, deep sloped metal 1F canopies with
// continuous pale rafter fascia strips, and an open 1F east–west free
// passage with cedar-slat soffit grilles.
//
// Original low-poly architectural model by the local studio from Geospatial
// Information Authority of Japan Optimized Vector Tiles (`optimal_bvmap-v1`
// roof outline `BldA[189]` and `RailCL[8]`/`RailCL[9]` 0.2° N twin-track
// centreline), OpenStreetMap footprints (ODbL 1.0), and Wikimedia Commons
// site photographs (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-hyugashi-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-hyugashi.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 89.8 --centre` (``encoded``) so
// the model aligns its local `+X` axis (0.2° N toward Nobeoka) and centres
// its asymmetric north/south and east/west canopy envelope (-59.50 m to
// +62.77 m along track, -18.50 m to +17.50 m across, shifted +0.49 m east
// and +1.66 m north in ``RealWorldFrame`` metres from the GSI twin-track
// centreline origin 32.4257630, 131.6280061). Decision 1788.

import Map3DMeshData

/// JR Hyugashi Station in Hyuga, Miyazaki Prefecture on Kyushu's map (decision 1788).
enum Map3DHyugashiStation {
    /// tileWhite (tileWhite), limestoneWarm (limestoneWarm), concrete
    /// (concrete), steel (steel), cedarWarm (washing[4]), timber (timber),
    /// bunkerWood (counters[1]), roofSlate (roofSlate), slateRoofTile
    /// (slateRoofTile), darkTrim (tymetroDark), paneSky (paneSky, elevated
    /// upper curtain wall and 1F lobby glazing lit at night; horizontal
    /// ridge skylight stays plain), commPanelGlass (commPanelGlass, elevated
    /// lower curtain-wall reflection band lit at night; horizontal skylight
    /// underside stays plain): all 12 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
        Map3DPalette.steel,
        Map3DPalette.washing[4],
        Map3DPalette.timber,
        Map3DPalette.counters[1],
        Map3DPalette.roofSlate,
        Map3DPalette.slateRoofTile,
        Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-hyugashi", map: "fukuoka",
        // GSI twin-track centreline origin (32.4257630, 131.6280061) plus
        // `--centre` shift (+0.49 m east, +1.66 m north in RealWorldFrame metres).
        latitude: 32.4257780, longitude: 131.6280113,
        palette: palette,
        // Both `paneSky` (10) and `commPanelGlass` (11) light only strictly
        // vertical curtain-wall and 1F lobby panes (`abs(n.z) < 0.7`); the
        // horizontal ridge skylight roof top and underside stay plain.
        glass: [10, 11],
        encoded: encoded,
        // Decision 1020 & 1200: elevated Nippo Main Line through-station hall
        // whose 6.80 m viaduct track deck clears the 0.30 m under-rail cutout
        // cleanly at `railHeight: 7.0` while keeping roof glulam ribs above
        // rail + 6.50 m and placing the built-in 7.75 m island platform at
        // rail + 0.75 m, replacing generic non-tunnel platform slabs
        // (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 7.0, suppressesPlatforms: .all),
        // LANDMARK-PLINTH (decision 1162 & 1227): Hyugashi's ground dips
        // ~0.40 m across the 122 m station footprint (6.60..7.00 m). Stand
        // the 1F concourse and 0.12 m lobby glazing sills level with the high
        // side (sunk = 0.000 m) and skirt the downhill piers in concrete.
        plinth: Map3DPalette.concrete,
        // 36.13 m east–west by 122.27 m north–south (122.27 × 36.00 m rotated to 0.2°), 14.80 m tall.
        size: (36.13, 122.27, 14.80))
}

extension Map3DHyugashiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHyugashiStationMesh.encoded }
}
