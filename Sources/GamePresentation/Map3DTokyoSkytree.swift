import Map3DMeshData

/// Decision 1928: Tokyo Skytree (東京スカイツリー, 634 m) at Oshiage, on
/// the Tokyo map (decision 1855: not open yet): the open steel lattice that
/// turns from a triangle at its foot to a circle, the core column seen
/// through it, the Tembo Deck at 350 m, the Tembo Galleria at 450 m and the
/// antenna over them. Modelled by the local studio on OpenStreetMap's
/// outline (way 557938593, ODbL) and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``). Its height is near the most the encoding holds: 63,425 of
/// 65,535 cm. Decision 895: a registered landmark.
enum Map3DTokyoSkytree {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-tokyo-skytree", map: "tokyo",
        // The tower's axis is at 35.7100443, 139.8107108. A triangle's box
        // is not centred on it: the middle of the box, where a registered
        // landmark stands, is 2.12 m east and 4.22 m north of the axis.
        latitude: 35.7100822, longitude: 139.8107342,
        sink: 0.25,
        // white, clad, pale, core, steel, dark, glass: all existing slots.
        palette: [Map3DPalette.ground, Map3DPalette.officeWalls[1], Map3DPalette.concreteWalls[2], Map3DPalette.officeWalls[0],
                  Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.paneSky],
        // The two decks' windows and the hall's at the foot; the decks'
        // cladding and the antenna floodlit, the lattice dark at night.
        glass: [6], floodlit: [1, 2, 4],
        encoded: encoded,
        // A point in the west of Tokyo Solamachi (relation 7967788) and of
        // its podium (way 362351420), 77 m west and 5 m south of the axis
        // and 29 m from the nearest wall of either: the shopping town the
        // tower stands inside of stays.
        keeps: [(east: -79.5, north: -8.9)],
        // 634 m over its ground floor, its feet 0.25 m under it.
        size: (62.61, 63.85, 634.25))
}

extension Map3DTokyoSkytree {
    static var encoded: [String: String] { Map3DMeshData.Map3DTokyoSkytreeMesh.encoded }
}
