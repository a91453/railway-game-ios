import Map3DMeshData

/// Decision 1930: Tokyo Tower (東京タワー, 332.9 m over its ground) in Shiba
/// Park, for the Tokyo map (closed still, decision 1855): the open steel
/// lattice on its four piers, with FootTown between its legs, the Main
/// Deck at 120 m, the Top Deck at 224 m, and the seven bands of orange
/// and white above the Main Deck. Modelled by the local studio on
/// OpenStreetMap's outlines (relation 4247312, ways
/// 1244967004–1244967007, ODbL), its taper fitted to a photograph, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre` (``encoded``). Decision 895: a registered landmark.
enum Map3DTokyoTower {
    /// The tower's axis: the mean of its four piers' outlines, which the
    /// studio built it round. `Map3DTokyoTowerTests` holds it there.
    static let axis = (latitude: 35.6585925, longitude: 139.7454545)

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-tokyo-tower", map: "tokyo",
        // The middle of its box, 1.03 m east and 0.45 m south of the
        // axis, where `--centre` put the model's origin.
        latitude: 35.65858846, longitude: 139.74546589,
        // The real one's four piers stand on two levels, the east one at
        // 18.0 m, the others 4 m up the hill. The map's ground is 19.4 m
        // under its middle and 17.4 m at the east pier's far corner: on
        // that lowest ground, or its east side would be in the air; its
        // other piers, 7 m tall, are deeper in the hill, as the real ones
        // are. 0.25 m of this is the walls under its own ground.
        sink: 2.25,
        // towerOrange, shaftRed, towerWhite, shaftGrey, windowPane,
        // pierStone, footWall, footRoof, plantBrown, panelBrown: all
        // existing slots.
        palette: [Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.heritageBrick, Map3DPalette.tileWhite, Map3DPalette.bridge,
                  Map3DPalette.paneSky, Map3DPalette.portal, Map3DPalette.paved, Map3DPalette.cityRoof,
                  Map3DPalette.arcade, Map3DPalette.timberSiding],
        glass: [4], floodlit: [0, 2],
        encoded: encoded,
        // 332.9 m over its ground, its foot 0.25 m under it.
        size: (124.96, 121.69, 333.15))
}

extension Map3DTokyoTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DTokyoTowerMesh.encoded }
}
