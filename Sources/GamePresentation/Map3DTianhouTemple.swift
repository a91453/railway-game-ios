import Map3DMeshData

/// Decision 1927: 臺北天后宮 (12.4 m) in Ximending, modelled by the local
/// studio: the three-storey brick gate with its lanterns, the red-roofed
/// walks along the court, and the main hall's two tiers of terracotta
/// tiles behind its porch. Its plan is OpenStreetMap's outline (way
/// 527996174, ODbL), its heights read from photographs and the Taipei City
/// Government's religious buildings' 3D models (data.gov.tw dataset 121136,
/// Open Government Data License v1.0); no mesh or picture of theirs is in
/// it. Written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DTianhouTemple {
    /// roofTerracotta, ridgeRed, ridgeGreen, ridgeGold, wallBrick,
    /// wallRedwood, columnDeep, wallStone, soffitWarm, soffitDark,
    /// openingDark, openingWarm, pavingGrey.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleRidgeGreen,
        Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleWallRedwood,
        Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.taipeiTempleOpeningWarm,
        Map3DPalette.taipeiTemplePavingGrey,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-tianhou", map: "taiwan",
        // The studio's origin is 25.0430484, 121.5063997; the footprint's
        // middle 0.97 m west and 2.49 m south of it.
        latitude: 25.0430260, longitude: 121.5063901,
        palette: palette,
        floodlit: [3, 5, 7], glowing: [11],
        encoded: encoded,
        // The five houses on Chengdu Road before its gate and beside it
        // (ways 527996175 and 527996177 to 527996180, the third of them
        // the temple's library) stand 2.6 to 4.7 m from it: near enough
        // for the map's cells to take them for its own, so each is kept,
        // by a point inside it.
        keeps: [(10.18, -16.34), (-12.20, -22.76), (-5.46, -23.22), (0.18, -26.35), (4.98, -27.56)],
        size: (20.04, 28.68, 12.40))
}

extension Map3DTianhouTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DTianhouTempleMesh.encoded }
}
