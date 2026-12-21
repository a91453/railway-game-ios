// JR Shin-Tosu Station (JR 新鳥栖駅), the elevated Kyushu Shinkansen
// (`kyushushinkansen:KS`) through station and orthogonal interchange above
// JR Kyushu's Nagasaki Main Line (`jrkyushu:RK` Relay Kamome) in Saga
// Prefecture on the `fukuoka` map: a 91.20 m by 39.32 m station hall rotated
// along the real 154.1° Shinkansen axis (75.20 m east–west by 99.22 m
// north–south, 22.50 m tall), featuring twin streamlined white C-shaped
// boomerang perimeter frames curving at the north end and cantilevering to a
// sharp wingtip at the south, full-height blue-grey glass curtain walls with
// pale silver mullions and white Λ-bracing, three staggered diagonal-cut
// white wing bands, a recessed dark-framed 1F concourse with concrete columns
// and white forecourt canopy, a slightly arched silver-grey metal roof with
// dark corrugated soffit and twin longitudinal skylights, and interior white
// Y-shaped branching tree steel columns carrying a white Warren space-frame
// roof truss over the full-width elevated 2-island 4-track Shinkansen
// through-clearance corridor.
//
// Original low-poly architectural model by the local studio from OpenStreetMap
// `way/846318340` (ODbL 1.0), Geospatial Information Authority of Japan
// Optimized Vector Tiles (`RailCL` / `RailTrCL`), and Wikimedia Commons site
// photographs (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-shin-tosu-2026-12/revision-1`,
// lessons in `docs/studio/lessons/jp-station-shin-tosu.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn -64.1` (``encoded``, without
// `--centre`) so the model aligns its local `+X` axis (154.1° SSE along
// Kyushu Shinkansen) and stays centred on OSM `way/846318340`
// (33.3703684, 130.4911351). Decision 1774.

import Map3DMeshData

/// JR Shin-Tosu Station in Saga Prefecture on Kyushu's map (decision 1774).
enum Map3DShinTosuStation {
    /// wingWhite (tileWhite), wallLight (concreteWalls[2]), concrete
    /// (concrete), roofSilver (mtrSilver), trackSlate (roofSlate), darkTrim
    /// (tymetroDark), paneSky (paneSky, vertical glazing lit at night),
    /// commPanelGlass (commPanelGlass, upper daylight strip and roof
    /// skylights): all 8 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.concreteWalls[2],
        Map3DPalette.concrete,
        Map3DPalette.mtrSilver,
        Map3DPalette.roofSlate,
        Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-shin-tosu", map: "fukuoka",
        // OpenStreetMap `way/846318340` centre (no `--centre` shift needed).
        latitude: 33.3703684, longitude: 130.4911351,
        palette: palette,
        // `paneSky` vertical curtain walls draw as night-lit glazing;
        // `commPanelGlass` roof skylights stay plain.
        glass: [6],
        encoded: encoded,
        // Decision 1020: elevated Shinkansen through-station hall whose
        // viaduct box-girder soffit sits at 7.50 m, track deck top at 10.50 m
        // (stretched below drawn rail - 0.30 m on Kyushu Shinkansen's ~17 m
        // viaduct), and lowest roof truss chord at 17.20 m (clearing
        // rail + 6.50 m train room at 10.7 m railHeight), leaving the game's
        // 2-island 4-track Shinkansen platforms and ground-level Relay Kamome
        // platforms laid (`suppressesPlatforms: .none`) while suppressing the
        // generic station house and kit canopy.
        station: Map3DStationLandmark(railHeight: 10.7),
        // 75.20 m east–west by 99.22 m north–south (91.20 × 39.32 m rotated to 154.1°), 22.50 m tall.
        size: (75.20, 99.22, 22.50))
}

extension Map3DShinTosuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShinTosuStationMesh.encoded }
}
