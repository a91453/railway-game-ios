import Map3DMeshData

/// Decision 1969: Tainan's Confucius Temple (臺南孔子廟, 全臺首學), the whole
/// precinct: the main hall in its cloister behind the Dacheng Gate, the
/// Minglun Hall and the three-storey Wenchang Pavilion east of them, the
/// gates and archways, and the red walls round it. "Tainan Confucius Temple"
/// of `AttractionCatalog`. Modelled by the local studio on OpenStreetMap's
/// outlines (relation 3705175 and those round it, ODbL), its heights read
/// from photographs, and written here by `tools/landmarks/glb_to_swift.py`
/// (``encoded``; decision 1969 has the command). Decision 895: a registered
/// landmark.
enum Map3DTainanConfuciusTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tainan-confucius-temple", map: "taiwan",
        // The studio's origin, in the main hall, is 22.9905277,
        // 120.2040912; the middle of the whole precinct 14.84 m east and
        // 28.07 m south of it.
        latitude: 22.99027559, longitude: 120.20423606,
        // The map's ground rises 1.6 m from its south-west corner to its
        // north-east one, and it leans with it; its feet 0.25 m deeper than
        // the studio's.
        sink: 1.27,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.terracottaTile, Map3DPalette.limestoneWarm,
                  Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.ballast, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.timber, Map3DPalette.signBracket],
        floodlit: [3, 4, 9],
        encoded: encoded,
        // 13.8 m over the street, to the top of the Wenchang Pavilion.
        size: (96.07, 108.59, 15.65))
}

extension Map3DTainanConfuciusTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DTainanConfuciusTempleMesh.encoded }
}
