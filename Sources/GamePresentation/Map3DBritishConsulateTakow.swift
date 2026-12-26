import Map3DMeshData

/// Decision 1943: the Former British Consular Residence at Takow (打狗英國領事館
/// 官邸) on its hill over Kaohsiung's harbour mouth: the L of red brick
/// verandas with round arches and pierced balustrades, the hipped tile roof
/// behind its parapet, the front steps, and the four arches of the lower
/// floor on the west. Modelled by the local studio at the real building's
/// size and bearing (OpenStreetMap's outline, way 205060859, ODbL, is a
/// third smaller), its heights read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.1 --centre --slope 0,0
/// --feet-deeper 3.25` (``encoded``). A registered landmark (decision 895).
enum Map3DBritishConsulateTakow {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-british-consulate-takow", map: "taiwan",
        // The studio's origin is its footprint's middle.
        latitude: 22.6188498, longitude: 120.2668902,
        // The map's hill falls up to 2.3 m from its middle to the front
        // corners and rises up to 2.4 m to the back. Its lowest floor, 3.5 m
        // over its foot, is 1 m over the ground at the middle, between the
        // lower arches on the high side and the terrace wall on the low one.
        sink: 2.5,
        // brick, brickPale, roofTile, floorTile, stone, rubble, step, white,
        // ceiling, pipe and glassDark: all existing slots.
        palette: [Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.terracottaTile, Map3DPalette.hallWalls[3],
                  Map3DPalette.limestoneWarm, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.ground,
                  Map3DPalette.terrazzo, Map3DPalette.hallWalls[1], Map3DPalette.slateRoofTile],
        glass: [10], floodlit: [3, 7],
        encoded: encoded,
        // The middle of OpenStreetMap's own, smaller outline of it, off the
        // real building's east side.
        replaces: [(11.6, -6.9)],
        // 10.20 m over its lowest floor.
        size: (27.37, 35.91, 13.70))
}

extension Map3DBritishConsulateTakow {
    static var encoded: [String: String] { Map3DMeshData.Map3DBritishConsulateTakowMesh.encoded }
}
