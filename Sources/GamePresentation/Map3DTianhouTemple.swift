import Map3DMeshData

/// Decisions 725 & 1085: 臺北天后宮, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 108001.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DTianhouTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleRoofTerracotta,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-tianhou", map: "taiwan",
        latitude: 25.0430484, longitude: 121.5063997,
        palette: palette,
        encoded: encoded,
        size: (18.78, 25.48, 12.39))
}

extension Map3DTianhouTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DTianhouTempleMesh.encoded }
}
