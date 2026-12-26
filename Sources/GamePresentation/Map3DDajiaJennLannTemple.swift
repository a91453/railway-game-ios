import Map3DMeshData

/// Decision 1958: Dajia Jenn Lann Temple (大甲鎮瀾宮): the front hall over its
/// steps between the drum and bell towers, the worship and main halls round
/// the inner court, the three-storey wings either side, the rear hall and the
/// two furnaces on the forecourt. Modelled by the local studio on
/// OpenStreetMap's outlines (way 1386956855 and those round it, ODbL), its
/// heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre --slope 0,0
/// --feet-deeper 0.5` (``encoded``). A registered landmark (decision 895).
enum Map3DDajiaJennLannTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-dajia-jenn-lann-temple", map: "taiwan",
        // The studio's origin, in the inner court, is 24.345211146,
        // 120.623613967; the footprint's middle 0.34 m west and 0.84 m
        // south of it.
        latitude: 24.3452036, longitude: 120.62361061,
        // The map's ground falls up to 0.5 m from its middle to the front
        // and rises up to 0.4 m to the back: its walls go 0.5 m deeper than
        // the studio's, and it stands 0.1 m lower, for its steps to reach
        // the forecourt.
        sink: 0.85,
        // Its materials' names are the palette's own, but for glassDark
        // (15), which is signBracket too.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.slatGold, Map3DPalette.heritageBrick, Map3DPalette.redBrick,
                  Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.terrazzo, Map3DPalette.platform,
                  Map3DPalette.arcade, Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen, Map3DPalette.crown,
                  Map3DPalette.canopy, Map3DPalette.trainRed, Map3DPalette.gold, Map3DPalette.signBracket,
                  Map3DPalette.signBracket],
        glass: [15], floodlit: [1, 4, 13, 14],
        encoded: encoded,
        // 16.95 m over the street.
        size: (45.72, 41.26, 17.70))
}

extension Map3DDajiaJennLannTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DDajiaJennLannTempleMesh.encoded }
}
