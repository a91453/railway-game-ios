import Map3DMeshData

/// Decision 1934: the Shihsanhang Museum of Archaeology (新北市立十三行博物館)
/// by the river mouth in Bali: the eight-sided sandstone tower leaning 17°
/// to the south-east with its glazed lookout, the long hall under one
/// curved metal back, and the stepped roof deck between two blades of
/// fair-faced concrete. Modelled by the local studio inside
/// OpenStreetMap's outline (way 230093070, ODbL), its shape read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.04 --centre --slope 0,0 --feet-deeper 0.75`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DShihsanhangMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-shihsanhang-museum", map: "taiwan",
        // The studio's origin is 25.1570135, 121.4048123; the footprint's
        // middle 0.42 m west and 5.58 m north of it.
        latitude: 25.15706363, longitude: 121.40480813,
        // The map's ground rises up to 0.63 m from its middle to the foot of
        // its steps, south, and falls 0.25 m to the north: its plaza's level
        // 0.2 m over the ground at the middle, its walls 1 m down from that.
        sink: 0.8,
        // concrete, concreteShade, stoneBrown, stoneTan, metalRoof,
        // metalWall, metalSeam, soffit, deck, stair, handrail, roofWhite,
        // roofDark, skylight, blueSteel, opening, plinth, glass: all
        // existing slots.
        palette: [Map3DPalette.concrete, Map3DPalette.hallWalls[1], Map3DPalette.trunk, Map3DPalette.timber,
                  Map3DPalette.shutterGrey, Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.timber,
                  Map3DPalette.cityRoofs[2].color, Map3DPalette.ballast, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
                  Map3DPalette.cityRoofs[1].color, Map3DPalette.slateRoofTile, Map3DPalette.playerRim, Map3DPalette.signBracket,
                  Map3DPalette.arcade, Map3DPalette.paneSky],
        glass: [17],
        encoded: encoded,
        // 26.20 m over its plaza.
        size: (86.37, 80.64, 27.20))
}

extension Map3DShihsanhangMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DShihsanhangMuseumMesh.encoded }
}
