import Map3DMeshData

/// Decision 1974: Taoyuan's new main public library (桃園市立圖書館新總館) at
/// the Taoyuan Arts Plaza: the library and the lower cinema building beside
/// it, both wrapped in waving bands of wood-coloured slats that rise to sharp
/// corners, the footbridge over the lane between them, the garden and solar
/// panels on the library's roof round the round glass top of its "Tree of
/// Life" light well, and the pool by its glass entrance. Modelled by the
/// local studio on OpenStreetMap's outlines (way 1396499204 and the parts in
/// it, ODbL), its heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py` (``encoded``; decision 1974 has the
/// command). Decision 895: a registered landmark.
enum Map3DTaoyuanMainLibrary {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taoyuan-main-library", map: "taiwan",
        // The studio's origin, the outline's centroid, is 25.0181919,
        // 121.3001346; the footprint's middle 0.97 m west and 1.60 m south
        // of it.
        latitude: 25.01817753, longitude: 121.30012498,
        // The map's ground falls 0.7 m from its south side to its north, and
        // it leans with it, 0.25 m over the ground at its middle, so that
        // the park the map draws there (0.21 m up) does not cover its paving.
        sink: 0.57,
        // Its materials' names are the palette's own; the last three, the
        // upright panes, are paneSky, patinaGreen and slateRoofTile again.
        palette: [Map3DPalette.slatGold, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.plaza,
                  Map3DPalette.limestoneWarm, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.arcade,
                  Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.park, Map3DPalette.terrazzo,
                  Map3DPalette.concrete, Map3DPalette.cityRoof, Map3DPalette.steel, Map3DPalette.patinaGreen,
                  Map3DPalette.officeWalls[1], Map3DPalette.officeWalls[0],
                  Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile],
        glass: [18, 19, 20],
        encoded: encoded,
        // 39.55 m over the street, to the top of the light well.
        size: (100.93, 123.60, 40.50))
}

extension Map3DTaoyuanMainLibrary {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaoyuanMainLibraryMesh.encoded }
}
