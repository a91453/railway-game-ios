import Map3DMeshData

/// Decision 1940: Eluanbi Lighthouse (鵝鑾鼻燈塔) at Taiwan's southern tip:
/// the white iron tower of 1883 under its black dome (21.4 m, the Maritime
/// Port Bureau's figure; its vane 22.9 m), and the whole fort round it: the
/// loopholed wall with its two corner blockhouses and its gate, the arcaded
/// keepers' hall, the dormitory and the two smaller white buildings.
/// Modelled by the local studio inside OpenStreetMap's wall (way 310320728,
/// ODbL), its shape read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.11 --centre
/// --slope=0.066,0.0215 --feet-deeper 1.8` (``encoded``). A registered
/// landmark (decision 895).
enum Map3DEluanbiLighthouse {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-eluanbi-lighthouse", map: "taiwan",
        // The studio's origin, the tower's middle, is 21.9022361,
        // 120.8526589; the fort's middle 0.12 m west and 13.95 m south of it.
        latitude: 21.90211079, longitude: 120.85265774,
        // The map's hill rises 4 to 6 m from its south-western corner to
        // its north-eastern: the fort leans with it, 6.6 cm a metre east and
        // 2.15 cm north (the tower and every wall upright), its yard 0.25 m
        // over the ground at the middle and the foot of its walls 1.8 m
        // deeper, into the ground. No `plinth`: that stands the whole fort
        // on a bank up to 5 m high.
        sink: 4.33,
        // towerWhite, wallWhite, shadeWhite, concrete, brick, ironBlack,
        // pane, door, lanternGlass, shutter and roofGrey: all existing slots.
        palette: [Map3DPalette.ground, Map3DPalette.hallWalls[0], Map3DPalette.concreteWalls[2], Map3DPalette.concrete,
                  Map3DPalette.heritageBrick, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.rail,
                  Map3DPalette.officeWalls[0], Map3DPalette.arcade, Map3DPalette.hallWalls[1]],
        floodlit: [0], glowing: [8],
        encoded: encoded,
        // 22.91 m over its ground.
        size: (61.35, 55.66, 27.80))
}

extension Map3DEluanbiLighthouse {
    static var encoded: [String: String] { Map3DMeshData.Map3DEluanbiLighthouseMesh.encoded }
}
