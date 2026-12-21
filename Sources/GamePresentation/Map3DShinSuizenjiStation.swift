// JR Shin-Suizenji Station (JR 新水前寺駅), the elevated single-track
// single-side-platform JR Kyushu Hohi Main Line (`jrkyushu:HH`, `HH02`)
// transfer hub directly linked to the Kumamoto City Tram in Kumamoto City
// on the `fukuoka` map: a 113.00 m by 24.00 m station complex aligned along
// the real 44.7° NE Hohi Main Line axis (93.75 m east–west by 88.74 m
// north–south, 12.60 m tall), featuring the three-zone elevated single-side
// platform (far-west curved low concrete parapet and pale screen, open-air
// steel portal frames with full crossed X-bracing and white noise barrier
// wall, and east cantilevered canopy with five staggered octagonal through-
// portholes and banded blue-green end glass screen), the concrete clear-span
// viaduct girder over Suizenji-Ekidori Street and the Kumamoto City Tram,
// the cantilevered dark-slate 2F station box with a wrap-around horizontal
// ribbon window on slender 1F pilotis columns, the iconic two-tone warm-cream
// and dark-brown vertical glazed elevator tower with open 2F terrace stairs,
// and the warm-cream covered transfer footbridge dropping down symmetrical
// kinked brown-roofed staircase canopies clear of the ground tram stop.
//
// Original low-poly architectural model by the local studio from Geospatial
// Information Authority of Japan Optimized Vector Tiles (`optimal_bvmap-v1`
// `RailCL[4]`/`RailCL[7]` 44.7° NE elevated centreline, `BldA[239]`/`[241]`/
// `[237]`/`[318]` footprints, and `RailCL[11]` tram crossing), OpenStreetMap
// footprints (ODbL 1.0, clearing ground tram platforms `way/1467225623`/
// `way/1467225624` and neighbouring buildings), and Wikimedia Commons site
// photographs (`jp-station-shin-suizenji-2026-12/revision-1`, lessons in
// `docs/studio/lessons/jp-station-shin-suizenji.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 45.3 --centre` (``encoded``) so
// the model aligns its local `+X` axis (44.7° NE toward Higo-Ozu) and
// centres its asymmetric envelope (-55.00 m to +58.00 m along track,
// -20.00 m to +4.00 m across, shifted +7.27 m east and -0.41 m north in
// ``RealWorldFrame`` metres from the GSI `RailCL[4]` origin
// 32.7936213, 130.7260073). Decision 1789.

import Map3DMeshData

/// JR Shin-Suizenji Station in Kumamoto City on Kyushu's map (decision 1789).
enum Map3DShinSuizenjiStation {
    /// wingWhite (tileWhite), panelSilver (concreteWalls[2]), warmCream
    /// (limestoneWarm), concrete (concrete), roofSilver (mtrSilver), steel
    /// (steel), baseSlate (roofSlate), towerBrown (trackInsulator), darkTrim
    /// (tymetroDark), paneSky (paneSky, elevator vertical curtain glazing,
    /// vestibule wall, footbridge/terrace glass balustrades, and east glass
    /// screen dark bands lit at night), commPanelGlass (commPanelGlass, 2F
    /// wrap-around horizontal ribbon window, upper elevator glazing, east
    /// glass screen bright bands, and stair side glazing lit at night): all
    /// 11 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.concreteWalls[2],
        Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
        Map3DPalette.mtrSilver,
        Map3DPalette.steel,
        Map3DPalette.roofSlate,
        Map3DPalette.trackInsulator,
        Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-shin-suizenji", map: "fukuoka",
        // GSI RailCL[4] elevated platform centreline origin (32.7936213, 130.7260073)
        // plus `--centre` shift (+7.27 m east, -0.41 m north in RealWorldFrame metres).
        latitude: 32.7936176, longitude: 130.7260850,
        palette: palette,
        // Both `paneSky` (9) and `commPanelGlass` (10) light only strictly
        // vertical windows and glass screens (`abs(n.z) < 0.7`); there are
        // no roof skylights, and horizontal edge caps stay plain.
        glass: [9, 10],
        encoded: encoded,
        // Decision 1020, 1200 & 1789: elevated single-track Hohi Main Line
        // through-station whose 6.60 m viaduct track deck sits flush below the
        // 0.30 m under-rail cutout at `railHeight: 6.8` (placing the built-in
        // 7.70 m side platform at rail + 0.90 m while stretching the 5.10 m
        // clear-span viaduct soffit to 18.60 m > 18.48 m so it clears the
        // Kumamoto City Tram below with 0 m² bridge intrusion). Uses
        // `suppressesPlatforms: .elevated` so any elevated platform is replaced
        // by the built-in side platform without ever touching ground tram stops,
        // and `maxShift: 0` so the ±6 m lateral search never pushes this narrow
        // single-track station (NW wall at Y = +4.00 m) off its own elevated track.
        station: Map3DStationLandmark(railHeight: 6.8, suppressesPlatforms: .elevated, maxShift: 0),
        // 93.75 m east–west by 88.74 m north–south (113.00 × 24.00 m rotated to 44.7° NE), 12.60 m tall.
        size: (93.75, 88.74, 12.60))
}

extension Map3DShinSuizenjiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShinSuizenjiStationMesh.encoded }
}
