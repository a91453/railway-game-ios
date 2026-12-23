import Map3DMeshData

/// Decision 1922: the Hayashi Department Store (林百貨, 1932) at Zhongzheng
/// and Zhongyi roads, Tainan: five brown tiled storeys with pale balconies
/// and eaves, the cut corner with its round windows towards the crossing
/// (north-east), and the shrine's gate on its roof. Modelled by the local
/// studio on OpenStreetMap's outline (way 203987696, ODbL), its shape read
/// from photographs (the height, 24.8 m, is the studio's estimate: none is
/// published), and written here by `tools/landmarks/glb_to_swift.py --turn
/// 0 --raise 0.25 --centre` (``encoded``). Decision 895: a registered
/// landmark.
enum Map3DHayashiDepartmentStore {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-hayashi-department-store", map: "taiwan",
        // The studio's origin is 22.9917298, 120.2025292; the footprint's
        // middle 0.62 m west and 0.16 m north of it.
        latitude: 22.9917312, longitude: 120.2025231,
        // timber (its brown tiles), limestoneWarm, concrete, arcade,
        // paneSky, terracottaTile, slateRoofTile: all existing slots.
        palette: [Map3DPalette.timber, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.arcade,
                  Map3DPalette.paneSky, Map3DPalette.terracottaTile, Map3DPalette.slateRoofTile],
        glass: [4],
        encoded: encoded,
        // The map's ground falls 0.6 m across it: it stands on a base of
        // its arcade floor's concrete, or that floor would be 0.4 m in
        // the ground on one side.
        plinth: Map3DPalette.concrete,
        // 24.8 m over its arcade floor, its foot 0.25 m under it.
        size: (25.64, 27.66, 25.05))
}

extension Map3DHayashiDepartmentStore {
    static var encoded: [String: String] { Map3DMeshData.Map3DHayashiDepartmentStoreMesh.encoded }
}
