import Map3DMeshData

/// The Museum of Contemporary Art Taipei (臺北當代藝術館), decision 2539: the
/// Jiancheng primary school of 1921 along Chang'an West Road, 124 m of red
/// brick under slate roofs, a stepped clock tower with a spire over its middle
/// and a door with white columns at each end, the author's own model. Its
/// outline and place © OpenStreetMap contributors, way 217690234, ODbL 1.0;
/// its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.6 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaipeiMOCA {
    static let latitude = 25.050777, longitude = 121.519014

    /// The ground under it level at 3.3 m, where the map's own lies within
    /// 0.2 m of it, and so with the lines bought too: their tunnels would put
    /// the ground of their cells back to the world's whole 3 m and take the
    /// building down with it.
    static let ground = {
        var ground = Map3DSurveyedGround(id: registration.id, latitude: latitude, longitude: longitude, corners: [],
                                         level: (height: 3.3, outline: (registration.body ?? []).map { ($0.x, $0.y) }))
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-moca", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 0.83,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terrazzo,
        ],
        // Its windows, and the pale stone of its doors, sills and column heads.
        glass: [4], floodlit: [9],
        source: .packed(Map3DTaipeiMOCAMesh.self),
        // The two school blocks behind it, ways 444235220 and 444235216, and
        // the small house at its east end, way 1005298312.
        keeps: [(-41.1, 57), (67.2, 39.6), (70.5, -13.8)],
        body: [
            (52.61, -26.52), (57.63, -25.33), (63.05, -3.64), (48.75, -0.06), (-57.62, 26.53), (-63.05, 4.84), (-59.18, 1.43), (-7.33, -14.43),
            (-0.6, -16.11),
        ],
        size: (125.96, 52.92, 23.9),
        clearsProps: true)
}
