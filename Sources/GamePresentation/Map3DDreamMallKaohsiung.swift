import Map3DMeshData

/// Decision 1926: Dream Mall (夢時代) beside the light rail's Dream Mall
/// stop, Kaohsiung: the main hall with the Kaohsiung Eye (高雄之眼), a
/// 50 m wheel of 36 cabins, on its roof (102.5 m to its top), the Blue
/// Whale hall's long wave of blue glass, and the two bridges between
/// them round an open court. Modelled by the local studio on
/// OpenStreetMap's outline (way 205030322, ODbL), its shape read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py`
/// with its feet 1.25 m deeper (decision 1926 has the command)
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DDreamMallKaohsiung {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-dream-mall-kaohsiung", map: "taiwan",
        // The studio's origin is 22.5950695, 120.3069189; the footprint's
        // middle 5.96 m west and 3.06 m north of it.
        latitude: 22.5950972, longitude: 120.3068609,
        // The map's ground is level under most of it and falls 1 m to the
        // west: its floor is on that ground and its own walls go 1.5 m
        // down. No `plinth`: that is a base over the open court too, in
        // the plane of the ground.
        sink: 1.5,
        // stone, stoneJoint, cream, opening, whaleGlass, windowGlass,
        // drumBlue, frame, roof, skylight, garden, wheelSteel, wheelRed,
        // cabinYellow, cabinGreen, lamp: all existing slots.
        palette: [Map3DPalette.houseWalls[3].color, Map3DPalette.timber, Map3DPalette.terrazzo, Map3DPalette.arcade,
                  Map3DPalette.water, Map3DPalette.paneSky, Map3DPalette.hallRoofs[3], Map3DPalette.cityConcreteWalls[4],
                  Map3DPalette.cityRoof, Map3DPalette.officeWalls[0], Map3DPalette.park, Map3DPalette.tankSteel,
                  Map3DPalette.hallWalls[3], Map3DPalette.hallWalls[4], Map3DPalette.hallRoofs[1], Map3DPalette.tunnelLamp],
        glass: [4, 5], floodlit: [7], glowing: [15],
        encoded: encoded,
        // 102.5 m over its floor.
        size: (310.38, 180.66, 104.00))
}

extension Map3DDreamMallKaohsiung {
    static var encoded: [String: String] { Map3DMeshData.Map3DDreamMallKaohsiungMesh.encoded }
}
