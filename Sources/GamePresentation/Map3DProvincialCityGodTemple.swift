import Map3DMeshData

/// Decisions 725 & 1085: 臺灣省城隍廟, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 100001.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DProvincialCityGodTemple {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-provincial-city-god", map: "taiwan",
        // Decision 1175 (LANDMARK-OSM-ALIGN): shifted 8 m south onto OSM way 552620589.
        latitude: 25.0438099, longitude: 121.5126806,
        palette: palette,
        encoded: encoded,
        size: (16.98, 30.54, 12.05))
}

extension Map3DProvincialCityGodTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DProvincialCityGodTempleMesh.encoded }
}
