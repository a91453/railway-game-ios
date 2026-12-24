import Map3DMeshData

/// Decision 1940: the National Museum of Marine Biology and Aquarium
/// (國立海洋生物博物館) in Checheng, Pingtung: the Waters of Taiwan hall, the
/// lobby behind its red steel porch and the Coral Kingdom hall under five
/// overlapping blue roofs like waves (17.9 m, read from aerial photographs),
/// and the Whale Plaza before them, its shallow pool with five leaping
/// whales. Modelled by the local studio inside OpenStreetMap's outlines
/// (relations 2885539 to 2885541 and way 217847908, ODbL), and written here
/// by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre
/// --slope=0.004,0.003 --feet-deeper 4` (``encoded``). A registered landmark
/// (decision 895).
enum Map3DNmmbaAquarium {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-nmmba-aquarium", map: "taiwan",
        // The studio's origin, the three halls' centroid, is 22.0463270,
        // 120.6967354; the middle of the halls and the plaza together
        // 18.98 m east and 1.78 m north of it.
        latitude: 22.04634299, longitude: 120.69691935,
        // The map's ground is near level under the halls and the plaza and
        // falls 3 to 4 m to the sea at its south-western corner: the model
        // leans 4 mm a metre with it, its floor 0.5 m over the ground at the
        // middle, so that the plaza's own pool lies over the water the map
        // draws there (0.25 m over the ground), and the foot of its walls
        // 4 m deeper, down to the shore.
        sink: 4.21,
        // roofBlue, roofEdge, stone, stoneTan, baseDark, concrete, strut,
        // steelRed, band, flatRoof, canopyGlass, opening, paving and glass:
        // all existing slots.
        palette: [Map3DPalette.water, Map3DPalette.portal, Map3DPalette.terrazzo, Map3DPalette.houseWalls[4].color,
                  Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.hallWalls[2], Map3DPalette.trainRed,
                  Map3DPalette.hallWalls[0], Map3DPalette.cityRoof, Map3DPalette.patinaGreen, Map3DPalette.signBracket,
                  Map3DPalette.tankSteel, Map3DPalette.slateRoofTile],
        glass: [13],
        encoded: encoded,
        // The offices between the halls (OpenStreetMap way 618469329) and
        // the three small buildings behind them stand inside its box.
        keeps: [(37.9, 46.06), (-85.11, 39.21), (-80.83, 26.82), (-91.13, 22.67)],
        // 17.93 m over its forecourt.
        size: (179.79, 196.62, 22.66))
}

extension Map3DNmmbaAquarium {
    static var encoded: [String: String] { Map3DMeshData.Map3DNmmbaAquariumMesh.encoded }
}
