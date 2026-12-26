import Map3DMeshData

/// 士林慈諴宮, since decision 1933 the local studio's model in place of the
/// simplified city government one (decisions 725 and 1085): the front
/// hall's double swallowtail roofs over its dark stone dragon columns, the
/// middle hall and the taller rear one (13.40 m to its ridge's tips), the
/// side wings round two open courts, all under the same warm tiles, and the
/// forecourt's low wall with its two small gates. Its plan is within
/// OpenStreetMap's outline (way 308417775, ODbL), its heights measured on
/// the Taipei City Government Department of Civil Affairs' "臺北市宗教建築
/// 3D 模型庫" (https://data.gov.tw/dataset/121136, Open Government Data
/// License v1.0; 111001_01.kmz; no mesh of theirs in it), and written here
/// by `tools/landmarks/glb_to_swift.py --turn 0 --centre --slope 0,0
/// --feet-deeper 1.25` (``encoded``). A registered landmark (decision 895).
enum Map3DCixianTemple {
    /// roofTerracotta, ridgeRed, ridgeGreen, ridgeGold, wallBrick,
    /// wallRedwood, wallDarkwood, columnDeep, wallStone, wallPale,
    /// soffitDark, openingDark, openingWarm and pavingGrey.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleRidgeGreen, Map3DPalette.taipeiTempleRidgeGold,
        Map3DPalette.taipeiTempleWallBrick, Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleWallPale, Map3DPalette.taipeiTempleSoffitDark, Map3DPalette.taipeiTempleOpeningDark,
        Map3DPalette.taipeiTempleOpeningWarm, Map3DPalette.taipeiTemplePavingGrey,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-cixian", map: "taiwan",
        // The studio's origin is 25.0896045, 121.5247044; the footprint's
        // middle 1.54 m east and 3.05 m north of it.
        latitude: 25.08963190, longitude: 121.52471968,
        // The map's ground lies up to 0.44 m over and under its middle's:
        // its yard 0.4 m over the ground at the middle, on the highest under
        // it, its base 0.85 m down into the ground.
        sink: 0.85,
        palette: palette,
        floodlit: [2, 3, 7, 9],
        encoded: encoded,
        // The building 1.8 m from its western wall (OpenStreetMap way
        // 658689773).
        keeps: [(-28.09, -0.40)],
        // 13.40 m over its yard's foot.
        size: (39.06, 37.74, 14.65))
}

extension Map3DCixianTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DCixianTempleMesh.encoded }
}
