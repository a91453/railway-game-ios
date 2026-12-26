import Map3DMeshData

/// 艋舺龍山寺, since decision 1921 the local studio's model in place of the
/// simplified city government one (decisions 725 and 1085): the gate and
/// its low wall on Guangzhou Street, the front hall between the two drum
/// towers, the open courtyard with its side wings, the main hall under its
/// double roof (15.25 m to the little pagoda on its ridge) and the rear
/// hall. Laid on OpenStreetMap's six outlines (ODbL), its heights measured
/// on the Taipei City Government Department of Civil Affairs' "臺北市宗教建築
/// 3D 模型庫" (https://data.gov.tw/dataset/121136, Open Government Data
/// License v1.0; 108003.kmz, 108003A.kmz; no mesh of theirs in it), written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DLongshanTemple {
    /// roofTerracotta, ridgeGreen, ridgeGold, ridgeRed, roofGreen,
    /// roofSlate, wallStone, wallPale, wallBrick, wallRedwood, columnDeep,
    /// soffitDark, openingDark, pavingWarm and pavingGrey.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleRidgeRed,
        Map3DPalette.taipeiTempleRoofGreen, Map3DPalette.taipeiTempleRoofSlate, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleWallPale,
        Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTemplePavingWarm, Map3DPalette.taipeiTemplePavingGrey,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-longshan", map: "taiwan",
        // The middle of the model's footprint: 2.01 m west and 1.59 m
        // south of the studio's origin (25.0371740, 121.4998949).
        latitude: 25.0371597, longitude: 121.4998750,
        palette: palette,
        floodlit: [2, 7, 10],
        encoded: encoded,
        size: (46.22, 87.82, 15.25))
}

extension Map3DLongshanTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DLongshanTempleMesh.encoded }
}
