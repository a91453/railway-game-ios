import Map3DMeshData

/// Fort San Domingo (淡水紅毛城, decision 926) at Tamsui, since decision 1974
/// the local studio's second model: the red fort on the east with its
/// battlements, its two brick corner turrets on stone corbels and its
/// flagpole, the brick veranda under a tiled roof along its south side over
/// the stone retaining wall and steps, and on the west the walled yard with
/// its two whitewashed houses. (The model before had the fort on the west.)
/// Its plan is OpenStreetMap's (relation 3986680, ODbL), its heights read from
/// photographs, and it is written here by `tools/landmarks/glb_to_swift.py`
/// (``encoded``; decision 1974 has the command).
enum Map3DFortSanDomingo {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-fort-san-domingo", map: "taiwan",
        // The studio's origin, the outline's centroid, is 25.1753878,
        // 121.4329061; the footprint's middle 0.04 m east and 1.31 m south
        // of it.
        latitude: 25.17537603, longitude: 121.4329065,
        // Its floor is 4 m over the foot of its walls and its yard 2 m under
        // that floor. It stands level, its floor 2.45 m over the map's
        // ground at its middle, so that the hillside, 2 m higher at its
        // north-east corner than at its western one, stays under the yard;
        // the foot of its walls is 1 m deeper than the studio's.
        sink: 1.55,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.terracottaTile, Map3DPalette.concrete,
                  Map3DPalette.ballast, Map3DPalette.rail, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo,
                  Map3DPalette.ground, Map3DPalette.railTop, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile,
                  Map3DPalette.signBracket, Map3DPalette.embankment],
        glass: [12], floodlit: [3, 6], glowing: [0],
        encoded: encoded,
        // 21.3 m over its floor, to the top of the flagpole.
        size: (30.59, 27.06, 25.30))
}

extension Map3DFortSanDomingo {
    static var encoded: [String: String] { Map3DMeshData.Map3DFortSanDomingoMesh.encoded }
}
