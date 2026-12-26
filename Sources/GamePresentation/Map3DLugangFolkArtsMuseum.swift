import Map3DMeshData

/// Decision 1953: the Lugang Folk Arts Museum (鹿港民俗文物館), the Koo
/// family's house in Lugang, Changhua: the western mansion between its two
/// octagonal corner towers (18.2 m, read from photographs), the Hokkien
/// houses behind it, the garden with its pavilion and pond, and the wall
/// and gate round them. Modelled by the local studio inside
/// OpenStreetMap's site outline (way 322992910, ODbL) on aerial
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.25` (``encoded``). A registered landmark (decision
/// 895).
enum Map3DLugangFolkArtsMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-lugang-folk-arts-museum", map: "taiwan",
        latitude: 24.054172005, longitude: 120.436194740,
        // Its walls go 0.25 m into the ground, which is level here.
        sink: 0.25,
        // The materials have their slots' names, but the last, the glass
        // (glassDark).
        palette: [Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
                  Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen,
                  Map3DPalette.timber, Map3DPalette.arcade, Map3DPalette.plaza, Map3DPalette.park, Map3DPalette.water,
                  Map3DPalette.crown, Map3DPalette.trunk, Map3DPalette.steel, Map3DPalette.signBracket],
        glass: [16], floodlit: [3],
        encoded: encoded,
        // The two rows of houses along the lane at its south-western corner
        // (ways 654380606 and 654380603) reach within a metre or two of it.
        keeps: [(-36, -27), (-42, -44.8)],
        size: (87.52, 83.03, 18.45))
}

extension Map3DLugangFolkArtsMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DLugangFolkArtsMuseumMesh.encoded }
}
