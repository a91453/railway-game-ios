// The former Bungo-Mori roundhouse (旧豊後森機関庫, 1934, Kusu, Oita) and
// its 18.5 m turntable, on the Oita part of the Fukuoka map (decision
// 1135): the owner's earlier version's roundhouse and turntable bridge
// (`item_0b7296fe8458392569167aac.glb`,
// `item_aab2ad157d178e8bb55736a7.glb`) laid on OpenStreetMap's fan (way
// 332691978, ODbL) and coloured from photographs, by
// `tools/landmarks/bungo_mori_roundhouse.py`, written here by
// `tools/landmarks/glb_to_swift.py` (``encoded``).

import Map3DMeshData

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
        latitude: 33.281095, longitude: 131.158469,
        palette: palette,
        glass: [5],
        encoded: encoded,
        // Decision 1162: the ground under the fan falls 1.4 m (GSI 5 m
        // DEM) and the map's 64 m ground 1.0-1.4 m: the yard stands level
        // on the highest of it, the stalls, the pit and the tracks on a
        // base of grass (the GSI aerial photograph: gravel tracks in
        // grass), capped under them, down to the lowest (LANDMARK-PLINTH).
        // Decision 1135's 1.1 m skirt with the floor on the ground at the
        // middle left the yard, the pit and the stalls' floor up to 0.8 m
        // under the ground on its uphill side.
        plinth: Map3DPalette.cover(.grass),
        // The fan (12 open stalls, 1,921 m² against OpenStreetMap's
        // 1,928 m²) and the flush turntable pit north-west of it, the
        // smokejacks' caps 10.7 m over the floor.
        size: (70.67, 61.36, 10.7))
}

extension Map3DBungoMoriRoundhouse {
    static var encoded: [String: String] { Map3DMeshData.Map3DBungoMoriRoundhouseMesh.encoded }
}
