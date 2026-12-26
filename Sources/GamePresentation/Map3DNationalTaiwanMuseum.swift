import Map3DMeshData

/// Decision 1961: the National Taiwan Museum (國立臺灣博物館) at the north end
/// of 228 Peace Park, facing Taipei Main Station down Guanqian Road: the
/// Doric portico and pediment over its steps, the green copper dome on its
/// square drum, the long wings with their stepped corner roofs, the lift by
/// the portico, and the two bronze oxen on the forecourt. Modelled by the
/// local studio on OpenStreetMap's outlines (way 1050624691 and the two on
/// it, ODbL), its heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py` (``encoded``; decision 1961 has the
/// command). Decision 895: a registered landmark.
enum Map3DNationalTaiwanMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-national-taiwan-museum", map: "taiwan",
        // The studio's origin, the hall's middle, is 25.0427464,
        // 121.5150023; the footprint's, the oxen in it, 0.15 m east and
        // 18.46 m north of it.
        latitude: 25.04291223, longitude: 121.51500379,
        // The map's ground rises up to 1 m from its west end to its east:
        // it stands level, its walls and the oxen's bases 0.75 m deeper than
        // the studio's.
        sink: 1,
        // wall, trim, panel, copper, seam, granite, plinth, window,
        // liftGlass, steel, bronze, horn, globe: all existing slots.
        palette: [Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.patinaGreen,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.ballast, Map3DPalette.signBracket,
                  Map3DPalette.paneSky, Map3DPalette.steel, Map3DPalette.signBracket, Map3DPalette.timber,
                  Map3DPalette.ground],
        glass: [7, 8], floodlit: [1],
        encoded: encoded,
        // 31.5 m over the street, to its lightning rod.
        size: (91.01, 68.94, 32.50))
}

extension Map3DNationalTaiwanMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DNationalTaiwanMuseumMesh.encoded }
}
