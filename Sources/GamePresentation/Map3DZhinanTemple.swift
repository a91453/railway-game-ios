import Map3DMeshData

/// Decisions 725 & 1085: 指南宮, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 116001.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DZhinanTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm, Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleColumnRose, Map3DPalette.taipeiTempleWallPale,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-zhinan", map: "taiwan",
        latitude: 24.9804021, longitude: 121.5887423,
        palette: palette,
        encoded: encoded,
        size: (55.68, 61.18, 28.59))
}

extension Map3DZhinanTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DZhinanTempleMesh.encoded }
}
