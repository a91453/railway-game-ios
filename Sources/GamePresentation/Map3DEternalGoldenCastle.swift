import Map3DMeshData

/// Decision 1943: the Eternal Golden Castle (億載金城, 二鯤鯓砲臺) in Tainan: the
/// square fort with a bastion at each corner, its grass ramparts and drill
/// ground, the brick gate with its tunnel and bridge, the three great guns
/// and four small ones, inside its moat. Modelled by the local studio on
/// OpenStreetMap's outlines (relations 2138696 and 2138697, ODbL), its
/// heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre --slope 0,0
/// --feet-deeper 0.75` (``encoded``). A registered landmark (decision 895).
enum Map3DEternalGoldenCastle {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-eternal-golden-castle", map: "taiwan",
        // The studio's origin is 22.98757, 120.15885; the footprint's middle
        // 1.44 m east and 1.66 m north of it.
        latitude: 22.98758491, longitude: 120.15886405,
        // The map's ground is level but for its western bank, where it falls
        // up to 0.6 m: the moat's banks go 1 m down into it.
        sink: 1,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
                  Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.park,
                  Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.plaza, Map3DPalette.redBrick,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
                  Map3DPalette.water],
        floodlit: [4, 5, 15],
        encoded: encoded,
        // 7.48 m over the ground.
        size: (257.40, 256.96, 8.48))
}

extension Map3DEternalGoldenCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DEternalGoldenCastleMesh.encoded }
}
