import Map3DMeshData

/// Decision 1935: Chung Tai Chan Monastery (中台禪寺) in Puli, Nantou: the
/// granite tower in steps under four bronze eaves, a lotus petal window
/// front and back, its gold petals, jewel and spire (136 m, the architect's
/// figure); the great hall before it, the long wings down either side to
/// their pavilions, and the two Dharma wheel columns at the forecourt.
/// Modelled by the local studio inside OpenStreetMap's outline (way
/// 287892695, ODbL), its heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py` laid on the slope of its ground
/// (decision 1935 has the command) (``encoded``). Decision 895: a
/// registered landmark.
enum Map3DChungTaiChanMonastery {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-chung-tai-chan-monastery", map: "taiwan",
        // The studio's origin is 24.0092231, 120.9444806; the footprint's
        // middle 5.80 m west and 10.53 m north of it. Moved with it: the
        // drive that crosses the forecourt runs between its two parts.
        latitude: 24.00931769, longitude: 120.94442356,
        // The map's ground falls 4 m from its northern wing to its
        // forecourt: the model leans with it, 1.4 cm a metre to the front
        // and 0.4 cm along it (its upright parts upright), its ground floor
        // 0.75 m over the ground at the middle and the foot of its walls
        // 2.5 m deeper, into the ground. No `plinth`: that is a base over
        // the drive and the open corners too.
        sink: 3.42,
        // granite, slate, bronze, bronzeGlow, lip, gold, goldLeaf,
        // glassDark, opening, roofTile, roofPale, paving, skylight: all
        // existing slots.
        palette: [Map3DPalette.hallWalls[1], Map3DPalette.cityRoofs[1].color, Map3DPalette.cityRoofs[2].color, Map3DPalette.trunk,
                  Map3DPalette.concrete, Map3DPalette.gold, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.signBracket, Map3DPalette.houseWalls[6].color, Map3DPalette.terrazzo, Map3DPalette.platform,
                  Map3DPalette.patinaGreen],
        glass: [7], floodlit: [5, 6],
        encoded: encoded,
        // The small building 1.5 m behind its northern wing.
        keeps: [(-2.9, 94.2)],
        // 136 m over its ground floor.
        size: (206.87, 223.43, 140.58))
}

extension Map3DChungTaiChanMonastery {
    static var encoded: [String: String] { Map3DMeshData.Map3DChungTaiChanMonasteryMesh.encoded }
}
