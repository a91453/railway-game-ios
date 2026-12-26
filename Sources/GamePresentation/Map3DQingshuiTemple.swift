import Map3DMeshData

/// 艋舺清水巖祖師廟, since decision 1929 the local studio's model in place
/// of the simplified city government one (decisions 725 and 1085): the
/// front hall's three swallowtail roofs behind its red railing, the open
/// courtyard between its galleries, the main hall under its double roof
/// (11.95 m to its ridge's tips), the rear hall and the side wings, and,
/// 47 m to the west, its gate over the path in from Kangding Road, where
/// the real one stands. Its plan and heights are measured on the Taipei
/// City Government Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 108004.kmz; no mesh of theirs in it), clear of OpenStreetMap's
/// buildings and paths round it (ODbL), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --centre --slope 0,0
/// --feet-deeper 1.25` (``encoded``). A registered landmark (decision 895).
enum Map3DQingshuiTemple {
    /// roofTerracotta, roofSlate, ridgeRed, ridgeGreen, ridgeGold,
    /// wallBrick, wallRedwood, wallDarkwood, columnDeep, wallStone,
    /// soffitDark, openingDark, openingWarm and pavingGrey.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleRidgeGreen,
        Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleWallDarkwood,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleOpeningDark,
        Map3DPalette.taipeiTempleOpeningWarm, Map3DPalette.taipeiTemplePavingGrey,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-qingshui", map: "taiwan",
        // The middle of the temple and its gate together: 24.18 m west and
        // 0.15 m north of the studio's origin (25.0402380, 121.5028041).
        latitude: 25.04023935, longitude: 121.50256435,
        // The map's ground falls up to 0.7 m from the temple to its gate:
        // its floor 0.25 m over the ground at the middle, on the highest
        // under it, its walls and the gate's pillars 1.25 m down into the
        // ground. No base: one would cover the forecourt between them.
        sink: 1,
        palette: palette,
        floodlit: [3, 4, 8, 9],
        encoded: encoded,
        // The two rows of houses on either side of the lane from the gate
        // to the temple (OpenStreetMap ways 399155200, north, and
        // 399155202, south): inside the box of the two together, but clear
        // of both.
        keeps: [(-17, 16.5), (-19, -8.5)],
        // The temple alone is 42.97 m by 39.22 m; 11.95 m over its floor.
        size: (93.80, 39.22, 13.20))
}

extension Map3DQingshuiTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DQingshuiTempleMesh.encoded }
}
