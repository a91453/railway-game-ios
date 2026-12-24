import Map3DMeshData

/// Decision 1965: the Science Centre Pilke beside Arktikum: the long wooden
/// house with its green window bars and folded roof, the box that juts out at
/// its corner, and the entrance under it. Modelled by the local studio on the
/// National Land Survey of Finland's Buildings 3D (2022, CC BY 4.0),
/// photographs and OpenStreetMap's outline (way 201173549, ODbL), and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DRovaniemiPilke {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-pilke", map: "rovaniemi",
        // The studio's origin, in the lower lobby, is 66.507450, 25.725135; the
        // footprint's middle 19.94 m west and 8.28 m north of it.
        latitude: 66.50752451, longitude: 25.72468488,
        // The street is 10 m over the courtyard behind it; the map's 64 m
        // ground makes 2 m of that. It stands on its street: the entrance at
        // the corner on the ground, the lower lobby under it.
        sink: 9,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.concrete,
                  Map3DPalette.limestoneWarm, Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.crown,
                  Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paneSky],
        glass: [11],
        encoded: encoded,
        // The shed 3.5 m behind it (way 1544153795), in the same 4 m squares
        // as its plan.
        keeps: [(-13.96, 47.61)],
        // 27.62 m over the courtyard, 17.62 m over the street.
        size: (59.53, 81.09, 27.87))
}

extension Map3DRovaniemiPilke {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiPilkeMesh.encoded }
}
