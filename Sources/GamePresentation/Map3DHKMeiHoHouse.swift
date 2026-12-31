import Map3DMeshData

/// Mei Ho House (美荷樓) in Sham Shui Po, decision 2497, of 1954, the last
/// of Hong Kong's first resettlement blocks, a youth hostel today: two long
/// wings of open galleries joined across the middle, its courts towards the
/// street and the hill, from the author's studio's model, its shape checked
/// against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, way 151356145, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKMeiHoHouse {
    static let latitude = 22.334013583224625, longitude = 114.16369267331406

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-mei-ho-house", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 5.8,
        palette: [
            Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
        ],
        glass: [5],
        source: .packed(Map3DHKMeiHoHouseMesh.self),
        // The small building beside its east wing.
        keeps: [(29.94, 4.96)],
        size: (57.69, 60.71, 24.79),
        // The court behind it, cut into the foot of the hill.
        terraces: [Map3DLandmarkTerrace([(-3.484, 7.6343, 5.8), (8.0664, -2.0295, 5.8), (22.4724, 15.1888, 5.8), (10.9219, 24.8527, 5.8)],
                                        surface: .stone)],
        clearsProps: true)
}
