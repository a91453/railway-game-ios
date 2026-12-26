import Map3DMeshData

/// 行天宮, since decision 1921 the local studio's model in place of the
/// simplified city government one (decisions 725 and 1085): the brick wall
/// with its green tiles and two gates of three openings, the front hall's
/// roof in three steps, the grey shelter over the courtyard between its
/// side halls, and the main hall (16.77 m). The halls stand 1.5° off the
/// wall round them, as they really do. Measured on photographs and on the
/// Taipei City Government Department of Civil Affairs' "臺北市宗教建築 3D
/// 模型庫" (https://data.gov.tw/dataset/121136, Open Government Data License
/// v1.0; 104001.kmz; no mesh of theirs in it), written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``).
/// A registered landmark (decision 895).
enum Map3DXingtianTemple {
    /// roofTile, roofSlate, roofGreen, ridgeRed, ridgeGreen, ridgeGold,
    /// wallPale, wallBrick, woodRed, stoneGrey, stoneDark (the dragon
    /// columns and the front hall's stone wall), columnRed, soffitDark,
    /// openingDark, pavingGrey and pavingWarm.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleRoofGreen, Map3DPalette.taipeiTempleRidgeRed,
        Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleWallPale, Map3DPalette.taipeiTempleWallBrick,
        Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleOpeningWarm, Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTemplePavingWarm,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-xingtian", map: "taiwan",
        // The middle of the model's footprint: 0.28 m west and 0.25 m
        // north of the studio's origin (25.0630501, 121.5338409).
        latitude: 25.0630523, longitude: 121.5338381,
        palette: palette,
        floodlit: [5, 6, 11],
        encoded: encoded,
        size: (82.48, 82.56, 16.77))
}

extension Map3DXingtianTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DXingtianTempleMesh.encoded }
}
