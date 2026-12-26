// The upper shrine of Usa Jingū (宇佐神宮上宮), Usa, Ōita, the head
// shrine of the Hachiman shrines, on the Ōita end of the Japan map (the
// `fukuoka` pack, decision 1128): the three national-treasure main halls
// side by side in the Hachiman style, each two cypress-bark gabled roofs
// with a gutter between, the two-storeyed vermilion Nanchū-rōmon gate in
// front of the middle hall, and the vermilion cloister with its white
// walls and lattice windows round the south, east and west. Modelled by
// the local studio from photographs and OSM way 753603152
// (the private assets repository's
// `game-art-previews/docs/art/oita-landmark-usa-jingu-2026-12/revision-2`,
// #1025; lessons in `docs/studio/lessons/oita-landmark-usa-jingu.md`),
// its gate toward -y, turned here so it faces 173.1° as the halls' fronts
// do in OSM, and written by `tools/landmarks/glb_to_swift.py --centre
// --turn 6.9 --raise 2.0` (``encoded``, raised by the 2 m its stone base
// reaches into the ground).

import Map3DMeshData

/// The upper shrine of Usa Jingū, Usa (decision 1141).
enum Map3DOitaUsaJingu {
    /// vermilion timber (heritageBrick, terracottaTile), cypress bark
    /// (timberSiding), ridges (trackInsulator), wood (timber), plaster
    /// (tileWhite), the fence (limestoneWarm), the stone base and steps
    /// (granite, stone, trackPaving), shade (mtrCharcoal), the lattice
    /// windows (patinaGreen): all existing ``Map3DPalette`` slots, as the
    /// studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.heritageBrick,
        Map3DPalette.terracottaTile,
        Map3DPalette.timberSiding,
        Map3DPalette.trackInsulator,
        Map3DPalette.timber,
        Map3DPalette.tileWhite,
        Map3DPalette.limestoneWarm,
        Map3DPalette.granite,
        Map3DPalette.stone,
        Map3DPalette.trackPaving,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.patinaGreen,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "oita-usa-jingu", map: "fukuoka",
        // The middle of OSM way 753603152's outline (33.5234527,
        // 131.3771779), the halls, moved 1.67 m toward 173.1°: the
        // studio's halls stand that far north of their origin (their
        // posts and porches 1.67 m north of the outline's walls); plus
        // `--centre`'s shift (0.33 m south).
        latitude: 33.5234348, longitude: 131.3771801,
        // Its stone base on the ground at its middle, 2 m into it (GSI
        // 5 m DEM: 0.3 m of fall under the halls).
        sink: 2.0,
        palette: palette,
        floodlit: [1, 5],
        encoded: encoded,
        // The 35.4 m by 24.2 m halls, gate and cloister turned 6.9°;
        // 12.4 m to the gate's ridge ends over the 2 m below ground.
        size: (37.26, 26.37, 14.44))
}

extension Map3DOitaUsaJingu {
    static var encoded: [String: String] { Map3DMeshData.Map3DOitaUsaJinguMesh.encoded }
}
