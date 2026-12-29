import Map3DMeshData

/// Decision 1925: the National Palace Museum's main building in Waishuangxi
/// (國立故宮博物院正館, 27.2 m over its front plaza): the green-tiled
/// palace hall between its square pavilions, the cream walls under tiled
/// eaves, and the two broad flights of steps up to the white-railed
/// terrace. The museum of `AttractionCatalog`'s `t003`. Modelled by the
/// local studio on OpenStreetMap's outline (way 203799171, ODbL), its
/// shape and heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DNationalPalaceMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-national-palace-museum", map: "taiwan",
        // The studio's origin is 25.1022111, 121.5485529; the footprint's
        // middle 2.84 m east and 2.27 m south of it.
        latitude: 25.1021906, longitude: 121.5485811,
        // Its base reaches 3 m under its plaza, which is set a metre under
        // the ground at its middle: the map's hillside falls 3.9 m from
        // there to its east corner, and at 3 that corner hung in the air.
        sink: 4,
        // tile, ridge, wall, marble, bracket, redBase, redDoor, roofDeck,
        // paving, stone, lawn, paneGlass, skylight: all existing slots.
        palette: [Map3DPalette.hallRoofs[1], Map3DPalette.terracottaTile, Map3DPalette.houseWalls[4].color, Map3DPalette.paved,
                  Map3DPalette.patinaGreen, Map3DPalette.heritageBrick, Map3DPalette.trainRed, Map3DPalette.cityRoof,
                  Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.park, Map3DPalette.paneSky, Map3DPalette.paneSky],
        glass: [11], floodlit: [3],
        source: .packed(Map3DNationalPalaceMuseumMesh.self),
        // 27.2 m over the plaza, its base 3 m down the hillside.
        size: (136.76, 118.17, 30.2))
}

extension Map3DNationalPalaceMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DNationalPalaceMuseumMesh.encoded }
}
