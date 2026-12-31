import Map3DMeshData

/// The Taichung Seventh District Diamond Tower (臺中七期鑽石雙塔), decision
/// 2519: two towers of 38 storeys and 225 m with
/// slanting crowns, the canyon between them open from front to back and
/// eight glass boxes hung across it, from the author's own model. Its outline
/// © OpenStreetMap contributors, way 1529973208, ODbL 1.0; its colours from a
/// photograph. No name, sign or emblem is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DTaichungDiamondTower {
    static let latitude = 24.16128813895535, longitude = 120.63614550493072

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-diamond-tower", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.7,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.platform,
            Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.tunnelWall,
        ],
        // Its windows; its steel and stone stay dark.
        glass: [3],
        source: .packed(Map3DTaichungDiamondTowerMesh.self),
        // The tower's old outline and the three low blocks guessed round it.
        replaces: [(30.13, -8.81), (1.9, 0.93), (-19.18, -21.27), (9.7, -31.55)],
        size: (71.36, 65.27, 226.70),
        clearsProps: true)
}
