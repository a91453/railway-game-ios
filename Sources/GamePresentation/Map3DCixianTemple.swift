import Map3DMeshData

/// Decisions 725 & 1085: 士林慈諴宮, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 111001_01.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DCixianTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTemplePavingWarm, Map3DPalette.taipeiTempleColumnRose,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-cixian", map: "taiwan",
        latitude: 25.0896045, longitude: 121.5247044,
        palette: palette,
        encoded: encoded,
        size: (44.24, 47.74, 13.44))
}

extension Map3DCixianTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DCixianTempleMesh.encoded }
}
