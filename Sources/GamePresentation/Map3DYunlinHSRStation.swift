import Map3DMeshData

/// Decision 2377: the high-speed Yunlin Station (高鐵雲林站) in Huwei, in place
/// of decision 929's model: its hall under three tiers of silver-white roofs
/// that wave along the front on thirty-seven leaning columns, the covered
/// ways that run on from it to both sides, and behind it the viaduct with its
/// two side platforms under wave-edged canopies and the tracks open to the
/// sky. Modelled by the local studio on OpenStreetMap's outlines (ways
/// 580143150, 607932982 and 607932985) and tracks (ODbL), heights,
/// photographs and an aerial picture, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.5`.
///
/// The rails are 12 m over the plaza (decision 2254's estimate), and the
/// plaza 1.8 m over the model's own 0.
enum Map3DYunlinHSRStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-yunlin", map: "taiwan",
        latitude: 23.736341, longitude: 120.416328,
        sink: 3.3,
        palette: [Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground,
                  Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform,
                  Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.tankSteel],
        // patinaGreen: the hall's upright panes. Lit at night: the braced
        // columns. (The leaning columns share their colours with the roofs,
        // which stay dark.)
        glass: [5], floodlit: [11],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 15.3, suppressesPlatforms: .elevated, keepsBelow: 2.5,
                                      ownsPlatforms: true, middle: (-16.18, -3.2)),
        size: (164.7, 336.94, 23.06))
}

extension Map3DYunlinHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DYunlinHSRStationMesh.encoded }
}
