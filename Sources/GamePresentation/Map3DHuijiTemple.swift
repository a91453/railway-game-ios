import Map3DMeshData

/// Decisions 725 & 1085: 芝山岩惠濟宮, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 111003.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DHuijiTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleRoofGreen, Map3DPalette.taipeiTempleWallDarkwood,
        Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-huiji", map: "taiwan",
        latitude: 25.1030869, longitude: 121.5307957,
        palette: palette,
        encoded: encoded,
        size: (49.68, 53.06, 14.53))
}

extension Map3DHuijiTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DHuijiTempleMesh.encoded }
}
