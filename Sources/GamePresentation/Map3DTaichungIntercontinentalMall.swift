import Map3DMeshData

/// The shopping centre beside the Intercontinental Baseball Stadium
/// (臺中洲際購物廣場) in Taichung's Beitun District, decision 2477: two long
/// halls folded in bronze either side of a glazed atrium, the concave front
/// it turns to the ballpark, the lawn down its roofs, the author's own
/// model. Its outline and place © OpenStreetMap contributors, way
/// 1307220384, ODbL 1.0; its fronts from photographs. No name, sign or mark
/// of any business is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.5 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DTaichungIntercontinentalMall {
    static let latitude = 24.199333656072525, longitude = 120.68589238591834

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-intercontinental-mall", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is the low side of its site, 1.6 m under the ground
        // at its middle.
        sink: 4.1,
        palette: [
            Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.timber,
            Map3DPalette.trunk, Map3DPalette.tunnelWall,
        ],
        glass: [2],
        floodlit: [9],
        source: .packed(Map3DTaichungIntercontinentalMallMesh.self),
        size: (100.47, 248.84, 51.80),
        clearsProps: true)
}
