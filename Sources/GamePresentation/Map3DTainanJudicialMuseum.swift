import Map3DMeshData

/// Decision 1948: the Tainan Judicial Museum (臺南司法博物館, the old Tainan
/// District Court) by Moriyama Matsunosuke: the eastern portico under its
/// pediment and dark dome with a gold ball, the long street front with its
/// slate roof, the western portico, and the wings and courts behind.
/// Modelled by the local studio on OpenStreetMap's outline (way 274594793,
/// ODbL), its heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre
/// --slope=0.0085,-0.0025 --feet-deeper 0.75` (``encoded``). A registered landmark (decision 895).
enum Map3DTainanJudicialMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tainan-judicial-museum", map: "taiwan",
        // The studio's origin, the outline's centroid, is 22.989304,
        // 120.201029; the footprint's middle 12.41 m east and 1.56 m north
        // of it.
        latitude: 22.98931801, longitude: 120.2011501,
        // The map's ground rises 1.3 m from its western end to its eastern:
        // the model leans with it, 9 mm a metre (its upright parts upright),
        // its floor 0.1 m over the ground at the middle, and the foot of its
        // walls 0.75 m deeper.
        sink: 1.46,
        // brick, brickNew, stone, plinth, slate, tile, metal, white, flat,
        // glass, dark and gold: all existing slots.
        palette: [Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.limestoneWarm, Map3DPalette.concrete,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.arcade, Map3DPalette.terrazzo,
                  Map3DPalette.roof, Map3DPalette.paneSky, Map3DPalette.signBracket, Map3DPalette.gold],
        glass: [9], floodlit: [2, 7, 11],
        encoded: encoded,
        // The two real buildings that touch its back: the enforcement
        // agency's offices (OpenStreetMap relation 7598521) and the one west
        // of them, in the same 4 m squares as its plan.
        keeps: [(50.1, -35.0), (1.8, -37.4)],
        // 22.95 m over its floor to the gold ball.
        size: (140.43, 59.73, 24.55))
}

extension Map3DTainanJudicialMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DTainanJudicialMuseumMesh.encoded }
}
