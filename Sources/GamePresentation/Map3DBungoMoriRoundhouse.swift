// The former Bungo-Mori roundhouse (旧豊後森機関庫, 1934, Kusu, Oita) and
// its 18.5 m turntable, on the Oita part of the Fukuoka map (decision
// 1135): the owner's earlier version's roundhouse and turntable bridge
// (SwiftRailMac `item_0b7296fe8458392569167aac.glb`,
// `item_aab2ad157d178e8bb55736a7.glb`) laid on OpenStreetMap's fan (way
// 332691978, ODbL) and coloured from photographs, by
// `tools/landmarks/bungo_mori_roundhouse.py`, written here by
// `tools/landmarks/glb_to_swift.py` (``encoded``).

/// The former Bungo-Mori roundhouse (1934), Kusu.
enum Map3DBungoMoriRoundhouse {
    /// wall, opening, roof, stack, oxide, glass, gravel: all existing
    /// ``Map3DPalette`` slots (the tool's `MATERIALS`).
    static let palette: [UInt32] = [
        Map3DPalette.mtrCharcoal,
        Map3DPalette.dark,
        Map3DPalette.cityRoof,
        Map3DPalette.tankSteel,
        Map3DPalette.heritageBrick,
        Map3DPalette.steel,
        Map3DPalette.ballast,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-bungo-mori-roundhouse", map: "fukuoka",
        // The middle of the box round the fan and its turntable.
        latitude: 33.2810911, longitude: 131.1584664,
        // The ground under the fan falls 1.4 m (GSI 5 m DEM): the model
        // stands on a 1.1 m skirt of its own, its floor on the ground at
        // its middle.
        sink: 1.1,
        palette: palette,
        encoded: encoded,
        // The fan (12 open stalls, 1,921 m² against OpenStreetMap's
        // 1,928 m²) and the flush turntable pit north-west of it, the
        // smokejacks' caps 11.8 m over the skirt's foot.
        size: (71.34, 60.58, 11.8))
}
