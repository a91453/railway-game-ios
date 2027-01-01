import Map3DMeshData

/// Keelung Tower (基隆塔), decision 2524: the lift tower like a harbour crane
/// by Yi 2nd Road, 67 m tall, its red screen and glass shaft, the open truss
/// of its sky bridge 87 m long and the stair tower that carries the bridge's
/// end over Zhongzheng Park's hill, the author's own model. Its outline and
/// place © OpenStreetMap contributors, way 770012483, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DKeelungTower {
    static let latitude = 25.1326789800327, longitude = 121.74702360651291

    /// The ground under its tower level at 8 m, the street's: the map's 64 m
    /// ground lays the hill's side over the foot of the cliff it stands at.
    static let ground = Map3DSurveyedGround(
        id: "tw-landmark-keelung-tower", latitude: latitude, longitude: longitude, corners: [],
        level: (height: 8, outline: [
            (-12.3, 26.65), (-5.74, 0.39), (-1.17, -0.89), (0.24, -0.54), (2, 2.66), (2.84, 5.94), (2.22, 9.23), (-0.5, 20.1), (-4.85, 28.51),
        ]))

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-keelung-tower", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.64,
        palette: [
            Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.plaza,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
        ],
        glass: [2],
        // The orange cladding of its screen and its bridge.
        floodlit: [8],
        source: .packed(Map3DKeelungTowerMesh.self),
        // The old outline of the tower alone, beside its bridge's middle.
        replaces: [(-4.76, 14.39)],
        // The hall of the Zhupu Altar beside its bridge.
        keeps: [(19.8, -58.78)],
        body: [
            (5.71, -42.87), (0.98, -25.65), (-7.12, 6.41), (-7.15, 6.53), (-7.32, 7.21), (-8.14, 10.49), (-8.31, 11.17), (-9.35, 15.33),
            (-10.02, 18.01), (-11.52, 24.01), (-12.05, 26.13), (-13.07, 42.11), (-12.94, 42.27), (-10.5, 42.88), (-10.35, 42.79), (0.07, 16.41),
            (1.84, 9.33), (13.07, -41.03),
        ],
        size: (26.14, 85.75, 68.6),
        clearsProps: true)
}
