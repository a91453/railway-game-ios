import Map3DMeshData

/// 木柵指南宮's Lingxiao Hall (凌霄寶殿), since decision 1935 the local
/// studio's model in place of the simplified city government one
/// (decisions 725 and 1085): the hall's four tiers of golden tiles under a
/// hip-and-gable roof with swallowtail ridges (28.50 m over its court), the
/// octagonal bell and drum towers, the side halls, the court with its white
/// gate, and the two flights of steps down to the lower terrace on the
/// retaining wall that holds it all on the hillside. Its plan is within
/// OpenStreetMap's outline (way 242840558, ODbL), its heights measured on
/// the Taipei City Government Department of Civil Affairs' "臺北市宗教建築
/// 3D 模型庫" (https://data.gov.tw/dataset/121136, Open Government Data
/// License v1.0; 116001.kmz; no mesh of theirs in it), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 10 --centre --slope 0,0
/// --feet-deeper 9.5` (``encoded``). A registered landmark (decision 895);
/// its woods are ``Map3DZhinanTempleGrove``.
enum Map3DZhinanTemple {
    /// ridgeGold, roofTerracotta, ridgeRed, ridgeGreen, wallPale,
    /// wallStone, pavingGrey, columnDeep, wallRedwood, wallDarkwood,
    /// soffitWarm, soffitDark and openingDark.
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeRed, Map3DPalette.taipeiTempleRidgeGreen,
        Map3DPalette.taipeiTempleWallPale, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTemplePavingGrey, Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.taipeiTempleWallRedwood, Map3DPalette.taipeiTempleWallDarkwood, Map3DPalette.taipeiTempleSoffitWarm, Map3DPalette.taipeiTempleSoffitDark,
        Map3DPalette.taipeiTempleOpeningDark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-zhinan", map: "taiwan",
        // The studio's origin is 24.9804021, 121.5887423; the footprint's
        // middle 0.24 m west and 2.93 m north of it.
        latitude: 24.98042842, longitude: 121.58873992,
        // The map's hillside falls 16 to 22 m under it, from the back of
        // the hall to the corner of the lower terrace. Its court, 19.5 m
        // over the foot of its wall, is 5 m over the ground at the middle:
        // the least that keeps the hill off the court before the hall. The
        // wall goes 9.5 m deeper than the studio's, into the ground at its
        // lowest corner; the back of the hall stands in the hill.
        sink: 14.5,
        palette: palette,
        floodlit: [0, 2, 7],
        encoded: encoded,
        // 28.50 m over its court.
        size: (54.99, 59.68, 48.00))
}

extension Map3DZhinanTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DZhinanTempleMesh.encoded }
}
