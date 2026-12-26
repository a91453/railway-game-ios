import Map3DMeshData

/// Decision 1924: 臺灣省城隍廟 (12 m) on Wuchang Street, modelled by the
/// local studio: the gate with its golden tiles before the hall's second
/// golden roof, the brick street wall, the vaults over the court and the
/// terracotta hall behind. Its plan is OpenStreetMap's outline (way
/// 552620589, ODbL), its heights read from photographs and the Taipei City
/// Government's religious buildings' 3D models (data.gov.tw dataset 121136,
/// Open Government Data License v1.0); no mesh or picture of theirs is in
/// it. Written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DProvincialCityGodTemple {
    /// ridgeGold, roofTerracotta, ridgeRed, ridgeGreen, roofSlate,
    /// roofGreen, wallBrick, wallRedwood, wallDarkwood, columnDeep,
    /// wallStone, soffitWarm, soffitDark, openingDark, pavingGrey.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed,
        Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleRoofGreen,
        Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleWallDarkwood,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTemplePavingGrey,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-provincial-city-god", map: "taiwan",
        // The studio's origin (25.0438099, 121.5126806, decision 1175) moved
        // 1.91 m south and 0.01 m west to the middle of the model.
        latitude: 25.0437926, longitude: 121.5126805,
        palette: palette,
        floodlit: [0, 9],
        encoded: encoded,
        size: (14.74, 25.38, 12.00))
}

extension Map3DProvincialCityGodTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DProvincialCityGodTempleMesh.encoded }
}
