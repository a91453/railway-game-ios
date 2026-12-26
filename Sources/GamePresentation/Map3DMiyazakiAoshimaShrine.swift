// Aoshima Shrine (青島神社) on Aoshima island, south of Miyazaki, on the
// Miyazaki end of the Japan map (the `fukuoka` pack, decision 1128): its
// vermilion shrine gate up stone steps from the shell-sand approach, the
// worship hall with its white walls, silver copper roof, curved eaves and
// karahafu front, the main hall behind it, and the subtropical betel-palm
// forest wrapping the three sides behind. Modelled by the local studio
// from photographs and OSM way 486892124 (the private assets repository's
// `game-art-previews/docs/art/miyazaki-landmark-aoshima-shrine-2026-12/revision-1`,
// #1021; lessons in `docs/studio/lessons/miyazaki-landmark-aoshima-shrine.md`),
// its approach toward -y, turned here so it faces 145° (south-east), down
// the approach to the beach as the shrine does (OSM footway 683097485 and
// the buildings' walls), and written by `tools/landmarks/glb_to_swift.py
// --centre --turn 35 --raise 4.5` (``encoded``, raised by the 4.5 m its
// ground reaches below its sand).

import Map3DMeshData

/// Aoshima Shrine, Aoshima, Miyazaki (decision 1141).
enum Map3DMiyazakiAoshimaShrine {
    /// vermilion posts and fences (heritageBrick), sunlit vermilion
    /// (terracottaTile), gable gold (slatGold), veranda floor (timber),
    /// the halls' copper (mtrRoofSilver), the gate's weathered roofs
    /// (steel), ridges and onita (slateRoofTile), shade (mtrCharcoal),
    /// plaster (tileWhite), shell sand (limestoneWarm), plinths (granite),
    /// paving (mtrSilver), step risers (arcade), kerbs (stone), the ground
    /// under the sand (trackPaving), the forest's four greens
    /// (cityRoofs[3], containers[2], trackLawn, embankment), palm trunks
    /// (trunk), its banks (timberSiding): all existing ``Map3DPalette``
    /// slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.heritageBrick,
        Map3DPalette.terracottaTile,
        Map3DPalette.slatGold,
        Map3DPalette.timber,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.steel,
        Map3DPalette.slateRoofTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.tileWhite,
        Map3DPalette.limestoneWarm,
        Map3DPalette.granite,
        Map3DPalette.mtrSilver,
        Map3DPalette.arcade,
        Map3DPalette.stone,
        Map3DPalette.trackPaving,
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.containers[2],
        Map3DPalette.trackLawn,
        Map3DPalette.embankment,
        Map3DPalette.trunk,
        Map3DPalette.timberSiding,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "miyazaki-aoshima-shrine", map: "fukuoka",
        // Its worship hall (4.8 m behind the studio's origin) on OSM way
        // 486892127, the 20.7 m by 12.7 m hall in the precinct's north-west
        // corner, 31.7 m west and 21.7 m north of the middle of the precinct
        // (way 486892124, 31.8043676, 131.4753018), whose south-east half
        // is the beach front's shops; plus `--centre`'s shift (0.10 m west,
        // 0.59 m north).
        latitude: 31.8045334, longitude: 131.4749953,
        // Its sand on the ground at its middle, its ground 4.5 m below
        // (GSI 5 m DEM: 4.05 m of fall over the precinct).
        sink: 4.5,
        palette: palette,
        floodlit: [0, 1, 2, 8],
        encoded: encoded,
        // The 60 m by 50 m precinct and forest turned 35°; 11.4 m to the
        // forest's top over the 4.5 m below its sand.
        size: (65.50, 64.03, 15.90))
}

extension Map3DMiyazakiAoshimaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiyazakiAoshimaShrineMesh.encoded }
}
