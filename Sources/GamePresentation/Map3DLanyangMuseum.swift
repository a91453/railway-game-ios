import Map3DMeshData

/// Decision 1940: the Lanyang Museum (蘭陽博物館) by Toucheng's Wushi
/// harbour in Yilan: a row of leaning wedges like the coast's own cuesta
/// rocks, their roofs falling 20° to the north-west, in courses of grey and
/// brown stone with dark blue glass between them, and the lookout box in
/// the south face (31.2 m). Modelled by the local studio inside
/// OpenStreetMap's outline (way 196842735, ODbL), its shape read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.19 --centre --slope=-0.029,0.0142 --feet-deeper 5.8`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DLanyangMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-lanyang-museum", map: "taiwan",
        // The studio's origin is 24.8686884, 121.8326326; the footprint's
        // middle 17.44 m west and 11.75 m north of it.
        latitude: 24.86879395, longitude: 121.83245992,
        // The map's ground falls 4 m from its western end to its entrance:
        // the model leans with it, 2.9 cm a metre (its upright parts
        // upright), its ground floor 0.25 m over the ground at the middle.
        // The harbour beside it lets the ground at its eastern end down by
        // up to 5 m more, where a game's 64 m cells fall so, and the foot
        // of its walls reaches down to that.
        sink: 8.49,
        // stoneWarm, stoneBrown, stoneCool, stoneIron, curtain, curtainPale,
        // curtainDeep, frame, pane and recess: all existing slots. The
        // curtain leans back 12°, so only the upright `pane` is glass.
        palette: [Map3DPalette.trackPaving, Map3DPalette.ballast, Map3DPalette.rail, Map3DPalette.slateRoofTile,
                  Map3DPalette.breezyBlue, Map3DPalette.wenhuBlue, Map3DPalette.r100BreezyNavy, Map3DPalette.steel,
                  Map3DPalette.breezyBlue, Map3DPalette.tymetroDark],
        glass: [8],
        encoded: encoded,
        // 31.20 m over its ground.
        size: (137.97, 97.77, 37.61))
}

extension Map3DLanyangMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DLanyangMuseumMesh.encoded }
}
