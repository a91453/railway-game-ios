import Map3DMeshData

/// Decision 1953: the Great South Gate of Tainan's old city wall (臺灣府城
/// 大南門, 寧南門) in Nanmen Park: the gate and its two-eaved tower (14.8 m,
/// read from photographs), the half-moon enclosure before it with its outer
/// gate, both passages open, and the gallery of old steles beside them.
/// Modelled by the local studio on aerial photographs, in the place of
/// OpenStreetMap's gate and wall (ways 203964308 and 203964309, ODbL), and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre --slope=0.0064,-0.0072 --feet-deeper 1.25` (``encoded``). A registered landmark (decision 895).
enum Map3DTainanSouthGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tainan-south-gate", map: "taiwan",
        // The studio's origin is 22.986739, 120.20348; the footprint's
        // middle 14.25 m west and 7.25 m south of it.
        latitude: 22.98667387, longitude: 120.20334095,
        // The map's ground falls 0.6 to 1.6 m under it to the north-west: the
        // lawns lean with it, 6.4 mm a metre up to the east and 7.2 mm down
        // to the north (the walls upright), 0.1 m over the ground at the
        // middle, and the foot of its walls reaches 1.25 m deeper.
        sink: 1.68,
        // The materials have their slots' names.
        palette: [Map3DPalette.limestoneWarm, Map3DPalette.plaza, Map3DPalette.ballast, Map3DPalette.terrazzo,
                  Map3DPalette.concrete, Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.terracottaTile,
                  Map3DPalette.slateRoofTile, Map3DPalette.arcade, Map3DPalette.signBracket, Map3DPalette.park,
                  Map3DPalette.crown, Map3DPalette.trunk],
        floodlit: [0, 3],
        encoded: encoded,
        size: (90.50, 78.50, 16.50))
}

extension Map3DTainanSouthGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DTainanSouthGateMesh.encoded }
}
