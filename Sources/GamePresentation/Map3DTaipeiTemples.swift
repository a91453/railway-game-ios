// The colours of nine of Taipei's temples and a church. Their meshes are the
// studio's own models (decisions 1921-1943), written by
// `tools/landmarks/glb_to_swift.py`; the city government's simplified ones
// (decisions 725 and 1085) are gone. The Taipei City Government Department of
// Civil Affairs' "臺北市宗教建築 3D 模型庫" (data.gov.tw dataset 121136, Open
// Government Data License version 1.0) is only what heights and other
// measurements were taken from. Each is registered individually in
// ``Map3DLandmarkRegistry`` (decision 895) in its own `Map3D<Landmark>.swift`.

extension Map3DPalette {
    /// Decisions 725 & 1085: the game colours for Taipei's temples and church,
    /// lightened in CIE L*a*b* toward decision 720's paving (#E4E3DF, L* 35%
    /// closer, openings half as far, a*/b* kept at 90%) so they sit naturally
    /// in the pale 3D map while keeping roof contrast above ΔL* 12.
    static let taipeiTempleRoofTerracotta = Map3DColor.rgb(0xDB9E7F)
    static let taipeiTempleRoofSlate = Map3DColor.rgb(0xAAB0B8)
    static let taipeiTempleRoofGreen = Map3DColor.rgb(0x9AB8A5)
    static let taipeiTempleRidgeGold = Map3DColor.rgb(0xE5C581)
    static let taipeiTempleRidgeGreen = Map3DColor.rgb(0x8EB6A3)
    static let taipeiTempleRidgeRed = terracottaTile
    static let taipeiTempleWallPale = Map3DColor.rgb(0xEDE6DC)
    static let taipeiTempleWallBrick = heritageBrick
    static let taipeiTempleWallRedwood = Map3DColor.rgb(0xC67868)
    static let taipeiTempleWallDarkwood = Map3DColor.rgb(0x9E7A70)
    static let taipeiTempleWallStone = Map3DColor.rgb(0xC9C4BB)
    static let taipeiTempleColumnRose = Map3DColor.rgb(0xE6A499)
    static let taipeiTempleColumnDeep = Map3DColor.rgb(0xD37566)
    static let taipeiTempleSoffitWarm = Map3DColor.rgb(0xD2A695)
    static let taipeiTempleSoffitDark = Map3DColor.rgb(0xA5867C)
    static let taipeiTempleOpeningWarm = Map3DColor.rgb(0x827470)
    static let taipeiTempleOpeningDark = Map3DColor.rgb(0x595453)
    static let taipeiTemplePavingWarm = Map3DColor.rgb(0xE3DCCF)
    static let taipeiTemplePavingGrey = Map3DColor.rgb(0xC8C4BD)
}

/// Decision 1085: the ten Taipei temples and church registered in
/// ``Map3DLandmarkRegistry``.
enum Map3DTaipeiTemples {
    static let registrations: [Map3DLandmarkRegistration] = [
        Map3DLongshanTemple.registration,
        Map3DXingtianTemple.registration,
        Map3DZhinanTemple.registration,
        Map3DProvincialCityGodTemple.registration,
        Map3DXiahaiCityGodTemple.registration,
        Map3DTianhouTemple.registration,
        Map3DQingshuiTemple.registration,
        Map3DJinanChurch.registration,
        Map3DCixianTemple.registration,
        Map3DHuijiTemple.registration,
    ]
}
