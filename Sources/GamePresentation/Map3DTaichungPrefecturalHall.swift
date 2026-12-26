import Map3DMeshData

/// Decision 2004: the former Taichung Prefectural Hall (臺中州廳, 1913) at
/// Minquan and Shifu Roads: the white entrance front across the corner with
/// its columns and porch, the two long wings of red brick with white bands
/// under a dark mansard roof, the court of lawn and paving behind them, the
/// assembly hall across it and the low buildings on its south side.
/// Modelled by the local studio on OpenStreetMap's outlines (ways
/// 1240137344, 1240347186, 1240344546, 1240344547 and 294961645, ODbL), its
/// heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py` (``encoded``; decision 2004 has the
/// command). Decision 895: a registered landmark.
enum Map3DTaichungPrefecturalHall {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-prefectural-hall", map: "taiwan",
        // The studio's origin, on the entrance's axis, is 24.1385523,
        // 120.6783099; the footprint's middle, the court and the assembly
        // hall in it, 27.94 m west and 12.26 m south of it.
        latitude: 24.13844217, longitude: 120.67803486,
        // The map's ground rises 1.2 cm a metre to the north under it, 1.5 m
        // across: it leans with it, its upright parts upright, 0.28 m over the
        // ground at its middle, so that what the map lays on the ground there
        // (up to 0.21 m) does not cover its court.
        sink: 1.24,
        // brick, brickDark, white, trim, stone, slate, metal, window, plinth,
        // tin, timber, pole, lawn: all existing slots.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paved, Map3DPalette.limestoneWarm,
                  Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.signBracket,
                  Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.timber, Map3DPalette.steel, Map3DPalette.park],
        glass: [7], floodlit: [2],
        encoded: encoded,
        // 23.22 m over the street, to the middle flagpole's top.
        size: (109.83, 125.74, 24.90))
}

extension Map3DTaichungPrefecturalHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaichungPrefecturalHallMesh.encoded }
}
