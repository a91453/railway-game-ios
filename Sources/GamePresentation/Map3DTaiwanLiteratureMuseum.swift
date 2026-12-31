import Map3DMeshData

/// The National Museum of Taiwan Literature (國立臺灣文學館) in Tainan,
/// decision 2473, the prefecture hall of 1916 on the roundabout of Tang
/// Te-chang Memorial Park: the porch and copper mansard between two round
/// towers, the brick and stone wings down both streets, the glazed court and
/// the conservation centre behind, the author's own model. Its outlines and
/// place © OpenStreetMap contributors, way 161025892 and relation 7943588,
/// ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.95 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DTaiwanLiteratureMuseum {
    static let latitude = 22.991549518891517, longitude = 120.20434876220646

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-national-museum-taiwan-literature", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.95,
        palette: [
            Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.plaza,
            Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel,
        ],
        glass: [12], floodlit: [8],
        source: .packed(Map3DTaiwanLiteratureMuseumMesh.self),
        size: (79.46, 135.54, 24.35),
        clearsProps: true)
}
