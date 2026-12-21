// JR Miyazaki Airport Station (JR 宮崎空港駅), the elevated stub-end
// terminus (`NS30`) of JR Kyushu's Nippo Main Line south (`jrkyushu:NS`) in
// Miyazaki Prefecture on the `fukuoka` map: a 118.00 m by 21.00 m terminal
// station rotated along the real 96.4° ESE rail axis (119.33 m east–west by
// 23.86 m north–south, 16.00 m tall), featuring a sweeping 20.4° south-leaning
// east aluminium sail with rolled north return, a concrete box girder on twin
// octagonal piers curving along the approach track, blue-framed twin-band
// windbreak glazing (`paneSky` lower screens and `commPanelGlass` upper
// clerestory) beneath a folded shallow-V canopy, a south-facing glazed
// vestibule with twin blue brows, and an enclosed east access stair and
// escalator hall over a triple-jointed granite arch opening toward the
// Miyazaki Airport terminal.
//
// Original low-poly architectural model by the local studio from Geospatial
// Information Authority of Japan Optimized Vector Tiles (`optimal_bvmap-v1`
// station outlines `BldA[16]`/`BldA[33]`/`BldA[42]` and `RailCL` 96.4° ESE
// track axis), OpenStreetMap footprints (ODbL 1.0, clearing airport terminal
// `way/171972290` by 6.02 m), and Wikimedia Commons site photographs
// (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-miyazaki-airport-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-miyazaki-airport.md`). Written
// here by `tools/landmarks/glb_to_swift.py --turn -6.4 --centre` (``encoded``)
// so the model aligns its local `+X` axis (96.4° ESE along the approach) and
// centres its asymmetric envelope (-35.00 m to +83.00 m along track, -8.50 m
// to +12.50 m across, shifted +24.06 m east and -3.59 m north in
// ``RealWorldFrame`` metres from the studio origin 31.8725025, 131.4397613).
// Decision 1780.

import Map3DMeshData

/// JR Miyazaki Airport Station in Miyazaki Prefecture on Kyushu's map (decision 1780).
enum Map3DMiyazakiAirportStation {
    /// wingWhite (tileWhite), panelSilver (concreteWalls[2]), concrete
    /// (concrete), roofSilver (mtrSilver), baseSlate (roofSlate), darkTrim
    /// (tymetroDark), frameBlue (trimBlue), granite (portal), paneSky
    /// (paneSky, elevated windbreak lower screens, terminal end window,
    /// vestibule facade glazing and stair-hall glazing lit at night),
    /// commPanelGlass (commPanelGlass, elevated clerestory band and stair-hall
    /// south clerestory strip lit at night): all 10 existing ``Map3DPalette``
    /// slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.concreteWalls[2],
        Map3DPalette.concrete,
        Map3DPalette.mtrSilver,
        Map3DPalette.roofSlate,
        Map3DPalette.tymetroDark,
        Map3DPalette.trimBlue,
        Map3DPalette.portal,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-miyazaki-airport", map: "fukuoka",
        // Studio origin (31.8725025, 131.4397613) plus `--centre` shift
        // (+24.06 m east, -3.59 m north in RealWorldFrame metres).
        latitude: 31.8724699, longitude: 131.4400186,
        palette: palette,
        // Both `paneSky` (8) and `commPanelGlass` (9) are vertical glazing
        // bands lit at night (thin horizontal cap edges remain `plain`).
        glass: [8, 9],
        encoded: encoded,
        // Decision 1020: elevated stub-end terminus hall (open west, closed
        // east at X = 60.01 m) whose track deck sits at 7.20 m with overhead
        // canopy soffit at 12.96 m; `railHeight: 7.9` is the global minimum
        // intrusion across [7.0, 8.5] on `fukuoka` (4.90% cut vs 15% budget,
        // 0.00 m² left after cut), clearing `below = 0.30 m` under the rails
        // while keeping the game's elevated terminus platforms laid
        // (`suppressesPlatforms: .none`) and suppressing the generic station
        // house and kit canopy.
        station: Map3DStationLandmark(railHeight: 7.9),
        // LANDMARK-PLINTH (decision 1162 & 1227): the airport apron terrain
        // slopes ~1.03 m across the 119.33 m station footprint (4.95 m to
        // 5.98 m). Stand the 29 grounded piers, core, granite arch and stair
        // feet on the high ground (sunk = 0.000 m) and skirt the downhill side
        // cleanly in concrete.
        plinth: Map3DPalette.concrete,
        // 119.33 m east–west by 23.86 m north–south (118.00 × 21.00 m rotated to 96.4°), 16.00 m tall.
        size: (119.33, 23.86, 16.00))
}

extension Map3DMiyazakiAirportStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiyazakiAirportStationMesh.encoded }
}
