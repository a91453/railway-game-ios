import Map3DMeshData

/// The central building of the Executive Yuan (行政院中央大樓), decision 2539:
/// Taipei's city hall of 1940 on Zhongxiao East Road, a tower over a stone
/// porch the cars drive through, two wings of three open floors and two
/// courts inside, the author's own model. Its outline and place ©
/// OpenStreetMap contributors, relation 7814100, ODbL 1.0; its fronts from
/// photographs. No writing, flag or badge is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.36 --low-panes
/// shopInterior:slateRoofTile:100 --pack`: the model's origin is the middle of
/// its footprint already, and its far windows are the near ones' glass.
enum Map3DExecutiveYuan {
    static let latitude = 25.046314874161073, longitude = 121.52095760305704

    /// The ground under it level at 4.2 m, where the map's own lies within
    /// 0.2 m of it, and so with the lines bought too: their tunnels would put
    /// the ground of their cells back to the world's whole 4 m and take the
    /// building down with it.
    static let ground = {
        var ground = Map3DSurveyedGround(id: registration.id, latitude: latitude, longitude: longitude, corners: [],
                                         level: (height: 4.2, outline: (registration.body ?? []).map { ($0.x, $0.y) }))
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-executive-yuan", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.54,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.redBrick,
            Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo, Map3DPalette.timber,
        ],
        // Its windows, the columns of its porch and the line along its foot.
        // Not the pale stone: its two courts are of it, and would be lit
        // whole.
        glass: [6], floodlit: [4],
        source: .packed(Map3DExecutiveYuanMesh.self),
        // Blocks A, B and C, the canteen, the two reception houses and the
        // canopy behind it.
        keeps: [(-64.13, 19.04), (-25.62, 59.49), (12.92, 51.38), (73.35, 30.87), (67.98, -22.41), (65.61, -54.91), (9.42, 37.56)],
        body: [
            (-3.79, -38.09), (31.32, -34.76), (35.37, -33.43), (38.66, -30.13), (49.54, 10.67), (49.48, 11.65), (48.49, 15.77), (45.8, 17.13),
            (13.84, 32.24), (3.04, 35.12), (-32.2, 37.93), (-35.21, 38.09), (-38.12, 35.01), (-38.66, 34.19), (-38.7, 34.04), (-49.54, -6.61),
            (-48.33, -11.11), (-45.48, -14.28), (-16.69, -34.65),
        ],
        size: (99.08, 76.18, 24.16),
        clearsProps: true)
}
