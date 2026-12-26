// Kaikyo Yume Tower (海峡ゆめタワー, 1996), Shimonoseki, on the Japan
// map (the `fukuoka` pack, decision 1115): the 153 m glass tower of four
// tapering glass wings round deep grooves with white steel X braces in
// them, and its glass ball, the observatory, 23 m across at the top,
// under the lightning rod. Modelled by the local studio from
// photographs, OSM way 550189992 (`height` 153) and GSI's 5 m DEM
// (the private assets repository's
// `game-art-previews/docs/art/yamaguchi-landmarks-kanmon-yume-2026-12/revision-2`,
// #1009; lessons in `docs/studio/lessons/yamaguchi-landmarks-kanmon-yume.md`),
// its four wings to the photographs' proportions rather than OSM's
// simplified 13.8 m by 12.6 m outline. Its +x along the outline's long
// side (39.9° east of north), written here by `tools/landmarks/glb_to_swift.py
// --turn 50.1 --raise 1.5` (``encoded``, raised by the 1.5 m its base
// reaches down).

import Map3DMeshData

/// Kaikyo Yume Tower, Shimonoseki (decision 1133).
enum Map3DYamaguchiKaikyoYumeTower {
    /// trackPaving (the base under the ground), stone (the base),
    /// mtrCharcoal (the grooves' shade, the lobby glass), roofSlate (the
    /// grooves' walls, the shaded glass), steel (the wings' and the
    /// ball's glass), mtrRoofSilver (the ribs, rings and the rod),
    /// tileWhite (the X braces): all existing ``Map3DPalette`` slots, as
    /// the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.stone,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.roofSlate,
        Map3DPalette.steel,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.tileWhite,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "yamaguchi-kaikyo-yume-tower", map: "fukuoka",
        // The middle of OSM way 550189992 (the tower's outline).
        latitude: 33.9498014, longitude: 130.9297391,
        // Its base on the ground at its middle (GSI 5 m DEM: 2.95–2.96 m,
        // the reclaimed waterfront), 1.5 m down.
        sink: 1.5,
        palette: palette,
        glass: [4], floodlit: [6],
        encoded: encoded,
        // 23 m by 23 m turned 50.1°; 153 m to the rod over the 1.5 m base.
        size: (29.15, 29.19, 154.50))
}

extension Map3DYamaguchiKaikyoYumeTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiKaikyoYumeTowerMesh.encoded }
}
