import Map3DMeshData

/// Decisions 725 & 1085: 行天宮, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 104001.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DXingtianTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone,
        Map3DPalette.taipeiTempleSoffitWarm, Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleRoofTerracotta,
        Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTemplePavingWarm, Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleColumnRose,
        Map3DPalette.taipeiTempleWallPale,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-xingtian", map: "taiwan",
        latitude: 25.0630501, longitude: 121.5338409,
        palette: palette,
        encoded: encoded,
        size: (82.34, 83.22, 16.77))
}

extension Map3DXingtianTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DXingtianTempleMesh.encoded }
}
