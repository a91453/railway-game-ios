import Map3DMeshData

/// The twin department store on Taiwan Boulevard in Taichung's seventh
/// redevelopment zone (臺中七期百貨雙館), decision 2604: two halls set off from
/// each other, the northern one's silver front of close louvres leaning back
/// under a deep band of windows, the blue glass of its corner, the glazed
/// court between them and the southern hall's five ledges, the author's own
/// model. Its outline and place © OpenStreetMap contributors, way 224955652,
/// ODbL 1.0; its fronts from photographs. No name, sign or mark of any
/// business is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaichungQiqiTwinStore {
    static let latitude = 24.1641717, longitude = 120.6444841

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-qiqi-twin-department-store", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.55,
        palette: [
            Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.ground, Map3DPalette.paneSky,
            Map3DPalette.paved, Map3DPalette.roof, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
        ],
        // Its glass; lit at night (decision 2242), the terracotta crown and
        // pillar that frame the northern front, not the front itself, one
        // blank bright wall.
        glass: [4], floodlit: [11],
        source: .packed(Map3DTaichungQiqiTwinStoreMesh.self),
        replaces: [(1.19, -14.47)],
        // The single-storey house on its south-western side.
        keeps: [(-12.39, -72.5)],
        body: [
            (-46.02, 29.36), (-41.47, -42.59), (-21.45, -59.05), (-8.9, -67.4), (0.34, -73.12), (14.25, -81.15),
            (20.9, -81.2), (22.23, -79.99), (23.46, -78.13), (44.52, -44.11), (45.63, -42.19), (46.12, -40.46),
            (42.24, 46.18), (26.75, 56.35), (0.71, 72.47), (-14.04, 81.02), (-20.34, 70.97), (-42.7, 34.85),
        ],
        size: (92.14, 162.22, 71.90),
        clearsProps: true)
}
