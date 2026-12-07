import Map3DMeshData

/// Decisions 725 & 1085: 濟南基督長老教會, from the Taipei City Government
/// Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 100005.kmz). Shape only, painted in the game's softened temple palette
/// and registered as an individual landmark (decision 895).
enum Map3DJinanChurch {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleRoofSlate,
        Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleSoffitWarm, Map3DPalette.taipeiTempleWallBrick,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-church-jinan", map: "taiwan",
        latitude: 25.0434648, longitude: 121.5194850,
        palette: palette,
        encoded: encoded,
        size: (28.54, 22.66, 19.05))
}

extension Map3DJinanChurch {
    static var encoded: [String: String] { Map3DMeshData.Map3DJinanChurchMesh.encoded }
}
