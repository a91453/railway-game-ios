import Map3DMeshData

/// Decision 1934: Hsinchu's East Gate (竹塹城迎曦門), in the middle of the
/// roundabout 350 m from the railway station: the granite gatehouse with
/// its vaulted passage and brick battlements, under an open hall of red
/// columns and two tiers of swallow-tailed roofs (10.8 m). Modelled by the
/// local studio inside OpenStreetMap's outline (way 288147742, ODbL), its
/// shape read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25` (``encoded``).
/// Decision 895: a registered landmark.
enum Map3DHsinchuEastGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-hsinchu-east-gate", map: "taiwan",
        // The outline's centroid, which the studio built it round.
        latitude: 24.8042108, longitude: 120.970256,
        sink: 0.25,
        // granite, graniteSand, graniteWarm, graniteGrey, archRing, tunnel,
        // cornice, deck, merlonBrick, merlonCap, plaque, inscription,
        // stele, columnStone, timberRed, soffit, plaster, opening, frieze,
        // ridgeBlue, ridgeBand, tile, tileShade: all existing slots.
        palette: [Map3DPalette.houseWalls[3].color, Map3DPalette.limestoneWarm, Map3DPalette.houseWalls[6].color, Map3DPalette.hallWalls[1],
                  Map3DPalette.houseWalls[4].color, Map3DPalette.ballast, Map3DPalette.terrazzo, Map3DPalette.concrete,
                  Map3DPalette.hallWalls[3], Map3DPalette.hallWalls[1], Map3DPalette.plaza, Map3DPalette.trunk,
                  Map3DPalette.cityOfficeWalls[3], Map3DPalette.timber, Map3DPalette.heritageBrick, Map3DPalette.cityRoofs[2].color,
                  Map3DPalette.paved, Map3DPalette.signBracket, Map3DPalette.hallWalls[0], Map3DPalette.hallRoofs[0],
                  Map3DPalette.patinaGreen, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick],
        glass: [], floodlit: [9, 12, 13, 16, 18],
        encoded: encoded,
        // 10.78 m over its ground.
        size: (8.90, 12.38, 11.03))
}

extension Map3DHsinchuEastGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DHsinchuEastGateMesh.encoded }
}
