import Map3DMeshData

/// 芝山巖惠濟宮, since decision 1943 the local studio's model in place of the
/// simplified city government one (decisions 725 and 1085): the front hall
/// with its swallowtail ridges between two six-sided drum and bell towers,
/// the red colonnades with their lanterns, the second hall and the two-storey
/// rear hall round their courts, all on a stone terrace down the hillside.
/// Its plan is within OpenStreetMap's outline (way 259901806, ODbL), its
/// heights measured on the Taipei City Government Department of Civil
/// Affairs' "臺北市宗教建築 3D 模型庫" (https://data.gov.tw/dataset/121136, Open
/// Government Data License v1.0; 111003.kmz; no mesh of theirs in it), and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 6
/// --centre --slope 0,0 --feet-deeper 0.5` (``encoded``). A registered
/// landmark (decision 895).
enum Map3DHuijiTemple {
    /// roofTerracotta, ridgeRed, ridgeGreen, ridgeGold, columnDeep,
    /// wallDarkwood, wallStone, wallSlate, pavingWarm, pavingGrey,
    /// soffitWarm, soffitDark, openingWarm and openingDark.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleRidgeGold,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleRoofSlate,
        Map3DPalette.taipeiTemplePavingWarm, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleSoffitWarm, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleOpeningWarm, Map3DPalette.taipeiTempleOpeningDark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-huiji", map: "taiwan",
        // The studio's origin is 25.1030869, 121.5307957; the footprint's
        // middle 0.05 m west and 3.61 m north of it.
        latitude: 25.10311933, longitude: 121.5307952,
        // The map's hillside falls up to 4.5 m from its middle to the front
        // corner and rises up to 1.8 m to the back. The top of its terrace,
        // 6.5 m over its foot, is 1.5 m over the ground at the middle: the
        // least that keeps the hill out of its courts.
        sink: 5,
        palette: palette,
        floodlit: [3, 4], glowing: [12],
        encoded: encoded,
        // The small building 6 m off the front corner of its terrace, in
        // the same 4 m squares as its plan.
        keeps: [(15.82, -22.62)],
        // 13.20 m over the top of its terrace.
        size: (47.92, 55.00, 19.70))
}

extension Map3DHuijiTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DHuijiTempleMesh.encoded }
}
