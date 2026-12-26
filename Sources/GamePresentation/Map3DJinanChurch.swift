import Map3DMeshData

/// Decision 1924: 濟南基督長老教會 (the flagpole on its tower 20.7 m),
/// modelled by the local studio: the red brick nave between its buttresses,
/// the pale stone round its pointed windows and the square tower with its
/// battlements. Its plan is OpenStreetMap's outline (way 192642995, ODbL),
/// its heights read from photographs and the Taipei City Government's
/// religious buildings' 3D models (data.gov.tw dataset 121136, Open
/// Government Data License v1.0); no mesh or picture of theirs is in it.
/// Written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre` (``encoded``). Decision 895: a registered landmark.
enum Map3DJinanChurch {
    static let palette: [UInt32] = [
        Map3DPalette.taipeiTempleWallBrick, Map3DPalette.limestoneWarm, Map3DPalette.taipeiTempleWallStone, Map3DPalette.taipeiTempleRoofSlate,
        Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.taipeiTempleOpeningDark, Map3DPalette.trunk,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "tpe-church-jinan", map: "taiwan",
        // The studio's origin (25.0434648, 121.5194850) moved 0.69 m north
        // and 1.30 m east to the middle of the model.
        latitude: 25.0434710, longitude: 121.5194979,
        // Its foundation reaches 0.25 m under its ground.
        sink: 0.25,
        palette: palette,
        // paneSky: the windows, lit at night; the slate roof is not glass.
        glass: [5], floodlit: [1],
        encoded: encoded,
        size: (26.67, 20.84, 20.95))
}

extension Map3DJinanChurch {
    static var encoded: [String: String] { Map3DMeshData.Map3DJinanChurchMesh.encoded }
}
