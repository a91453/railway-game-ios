import Map3DMeshData

/// 台北霞海城隍廟, since decision 1921 the local studio's model in place of
/// the simplified city government one (decisions 725 and 1085): the two
/// halls one behind the other under their swallowtail ridges (8.45 m), the
/// lower rooms beside them with the signboard and red awnings, and the
/// little forecourt on Dihua Street. Laid on OpenStreetMap's outline (way
/// 201280869, ODbL), its roofs read from photographs and the Taipei City
/// Government Department of Civil Affairs' "臺北市宗教建築 3D 模型庫"
/// (https://data.gov.tw/dataset/121136, Open Government Data License v1.0;
/// 103002.kmz; no mesh of theirs in it), written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``).
/// A registered landmark (decision 895).
enum Map3DXiahaiCityGodTemple {
    /// roofTerracotta, ridgeGold, ridgeRed, ridgeGreen, roofSlate,
    /// wallBrick, wallRedwood, wallDarkwood, columnDeep, columnRose,
    /// wallStone, soffitWarm, soffitDark, openingDark and pavingGrey.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleRidgeGreen,
        Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleWallDarkwood,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleColumnRose, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTemplePavingGrey,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-xiahai-city-god", map: "taiwan",
        // The middle of the model's footprint: 0.59 m east and 1.33 m
        // south of the studio's origin (25.0556098, 121.5101518).
        latitude: 25.0555979, longitude: 121.5101577,
        palette: palette,
        floodlit: [1, 8, 9],
        encoded: encoded,
        size: (24.31, 14.85, 8.45))
}

extension Map3DXiahaiCityGodTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DXiahaiCityGodTempleMesh.encoded }
}
