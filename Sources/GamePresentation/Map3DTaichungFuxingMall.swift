import Map3DMeshData

/// The shopping centre on Fuxing Road behind Taichung Station
/// (臺中復興路商場), decision 2492: eleven storeys stepped back from the
/// street, the round glass tower on posts at the corner, the open atrium
/// under its trusses and the plant on its roof, the author's own model. Its
/// outline and place © OpenStreetMap contributors, relation 11523334, ODbL
/// 1.0; its fronts from photographs. No name, sign or mark of any business
/// is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DTaichungFuxingMall {
    static let latitude = 24.135830149594195, longitude = 120.68767889203811

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-fuxing-mall", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is the low side of its site, 1.2 m under the ground
        // at its middle.
        sink: 2.8,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        glass: [3], floodlit: [7],
        source: .packed(Map3DTaichungFuxingMallMesh.self),
        // The four storeys across the lane to the west.
        keeps: [(-34.7, 28.9)],
        size: (111.74, 116.99, 58.68),
        clearsProps: true)
}
