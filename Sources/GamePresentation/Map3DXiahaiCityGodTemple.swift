import Map3DMeshData

/// Decisions 725 & 1085: 台北霞海城隍廟, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 103002.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DXiahaiCityGodTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleRoofSlate,
        Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTemplePavingWarm,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-xiahai-city-god", map: "taiwan",
        latitude: 25.0556098, longitude: 121.5101518,
        palette: palette,
        encoded: encoded,
        size: (28.74, 21.40, 8.41))
}

extension Map3DXiahaiCityGodTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DXiahaiCityGodTempleMesh.encoded }
}
