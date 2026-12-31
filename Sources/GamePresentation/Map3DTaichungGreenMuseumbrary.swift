import Map3DMeshData

/// The Taichung Green Museumbrary (臺中綠美圖) in Taichung's Central Park,
/// decision 2477: the art museum and the main public library as eight white
/// boxes, a double bow and a drum, joined by five glazed links with gardens
/// on their roofs, the author's own model. Its outlines and place ©
/// OpenStreetMap contributors, ways 1307220340 to 1307220346, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DTaichungGreenMuseumbrary {
    static let latitude = 24.192898961956846, longitude = 120.65458141870567

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-green-museumbrary", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is the low side of its site, 0.55 m under the
        // ground at its middle; its paving slopes with the ground, clear of
        // the park's grass. Decision 2517: 0.1 m less than it was, as the
        // convention center's level ground beside it (112 m) reaches under
        // its middle and took it 0.13 m to 0.17 m down.
        sink: 2.15,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.roof, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        glass: [6],
        floodlit: [11],
        source: .packed(Map3DTaichungGreenMuseumbraryMesh.self),
        size: (127.82, 119.80, 39.74),
        clearsProps: true)
}
