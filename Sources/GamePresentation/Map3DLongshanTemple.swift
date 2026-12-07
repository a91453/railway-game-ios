import Map3DMeshData

/// Decisions 725 & 1085: 艋舺龍山寺（含牌坊）, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 108003.kmz, 108003A.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DLongshanTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-longshan", map: "taiwan",
        latitude: 25.0371740, longitude: 121.4998949,
        palette: palette,
        encoded: encoded,
        size: (47.78, 89.38, 15.15))
}

extension Map3DLongshanTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DLongshanTempleMesh.encoded }
}
