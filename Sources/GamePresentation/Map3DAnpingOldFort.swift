import Map3DMeshData

/// Decision 1933: Anping Old Fort (安平古堡, Fort Zeelandia) in Tainan: the
/// red brick terraces in three steps with their stairs, the square white
/// watchtower under its red pointed roof (28.6 m, read from photographs),
/// the arcaded Japanese-era hall under dark tiles, Koxinga's statue and the
/// two cannon. Modelled by the local studio on OpenStreetMap's outlines
/// (way 303616608 and those on it, ODbL), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.18 --centre --slope 0,0
/// --feet-deeper 1.5` (``encoded``). A registered landmark (decision 895).
enum Map3DAnpingOldFort {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-anping-old-fort", map: "taiwan",
        // The studio's origin is 23.0015414, 120.1609177; the footprint's
        // middle 1.34 m west and 2.93 m north of it.
        latitude: 23.00156772, longitude: 120.16090462,
        // The map's ground falls up to 1.4 m from its middle to its edges:
        // the paving at its western entrance level with the ground at the
        // middle, its terraces' walls 1.75 m down into the ground.
        sink: 1.75,
        // brickWall, brickCoping, brickPaving, brickRed, lattice, stone,
        // towerWhite, towerTile, towerPane, towerFrame, glassDark, hallWall,
        // hallColumn, hallTile, hallRidge, soffit, granite, bronze, lawn,
        // crown and trunk: all existing slots.
        palette: [Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.houseWalls[6].color, Map3DPalette.hallWalls[3],
                  Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.cityRoofs[5].color,
                  Map3DPalette.paneSky, Map3DPalette.signBracket, Map3DPalette.playerRim, Map3DPalette.houseWalls[1].color,
                  Map3DPalette.terrazzo, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.timber,
                  Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.embankment, Map3DPalette.crown,
                  Map3DPalette.trunk],
        glass: [10], floodlit: [6, 11],
        encoded: encoded,
        // The small building 1.6 m from its eastern wall (OpenStreetMap way
        // 303616610).
        keeps: [(54.07, -24.35)],
        // 28.62 m over its entrance's paving.
        size: (106.28, 99.54, 30.37))
}

extension Map3DAnpingOldFort {
    static var encoded: [String: String] { Map3DMeshData.Map3DAnpingOldFortMesh.encoded }
}
