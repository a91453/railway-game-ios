import Map3DMeshData

/// Decision 1953: the North Gate (承恩門, 北門) of Taipei's old city wall,
/// west of Taipei Main Station: its stone base with an open round arch
/// through it, the walled brick gatehouse over it and its swallowtail roof
/// (13.8 m, read from photographs), on the plan of the heritage record.
/// It takes the place of decision 457's (``Map3DTaipeiLandmark``). Modelled
/// by the local studio at the middle of OpenStreetMap's outline (way
/// 238316480, ODbL), its outer side facing 15° east of north, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DTaipeiNorthGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-north-gate", map: "taiwan",
        latitude: 25.0477291, longitude: 121.5112235,
        // Its base goes 0.25 m into the ground, which is level here.
        sink: 0.25,
        // The materials have their slots' names.
        palette: [Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.portal, Map3DPalette.concrete, Map3DPalette.terrazzo,
                  Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.terracottaTile, Map3DPalette.signBracket,
                  Map3DPalette.timber],
        floodlit: [4, 6, 9],
        encoded: encoded,
        size: (19.40, 16.72, 14.05))
}

extension Map3DTaipeiNorthGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiNorthGateMesh.encoded }
}
