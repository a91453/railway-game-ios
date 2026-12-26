import Map3DMeshData

/// Decision 2132: Kemijärvi's church of 1950 and the bell tower of 1774 east
/// of it, at the far end of the line from Rovaniemi: a white plastered nave
/// under a steep orange tiled roof with snow along its ridge, a tall tower
/// at its eastern end with a green copper spire and a golden cross, the
/// three-tiered timber bell tower in ochre and white on lower ground, and
/// between them the snowy flagged path, the low stone wall and six spruces.
/// Modelled by the local studio on OpenStreetMap's outlines (way 220594337,
/// way 399213988, ODbL), the National Land Survey of Finland's elevation
/// model, laser scanning and aerial photographs (CC BY 4.0) and photographs,
/// and written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.0
/// --centre --slope=0.008,0.004` (``encoded``). A registered landmark
/// (decision 895).
enum Map3DKemijarviChurch {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-kemijarvi-church", map: "rovaniemi",
        // The studio's origin is 66.715450, 27.439780; the footprint's middle
        // 3.15 m west and 1.79 m south of it.
        latitude: 66.71543389, longitude: 27.43970889,
        // The churchyard climbs 1.7 m from the bell tower to the church, the
        // map's ground 0.6 m: the model leans by the difference (its walls
        // upright), so both stand on the ground.
        sink: 4.35,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick,
                  Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.portal,
                  Map3DPalette.shutterGrey, Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.terracottaTile, Map3DPalette.timber],
        glass: [4], floodlit: [6, 10],
        encoded: encoded,
        // 54.10 m over the bell tower's ground; the rest is the slope and its
        // bases.
        size: (141.36, 42.86, 57.41))
}

extension Map3DKemijarviChurch {
    static var encoded: [String: String] { Map3DMeshData.Map3DKemijarviChurchMesh.encoded }
}
