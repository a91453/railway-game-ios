import Map3DMeshData

/// Decision 2377: the high-speed Changhua Station (高鐵彰化站) in Tianzhong,
/// in place of decision 929's model: its hall of blue-grey glass under a wide
/// roof with three rows of six white petal skylights, on slender columns
/// under the eaves; behind it the viaduct with its two side platforms, their
/// long canopies on braced columns, and the four tracks open to the sky.
/// Modelled by the local studio on OpenStreetMap's outlines and tracks
/// (ODbL), heights, photographs and an aerial picture, with no lettering, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.1`.
///
/// The real rails are 13 m over the street (decision 2254). The line is laid
/// straight along the platforms here (``HighSpeedStationTracks``).
enum Map3DChanghuaHSRStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-changhua", map: "taiwan",
        latitude: 23.8743, longitude: 120.5747,
        sink: 2.1,
        palette: [Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete,
                  Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.ground, Map3DPalette.paneSky,
                  Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slatGold,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
                  Map3DPalette.tunnelLining, Map3DPalette.water],
        // paneSky: upright panes only. Lit at night: the columns and braces
        // under the eaves and the platforms' canopies.
        glass: [7], floodlit: [13],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 15.1, suppressesPlatforms: .elevated, keepsBelow: 3.5, maxShift: 0.5,
                                      ownsPlatforms: true, middle: (20.52, -35.29)),
        size: (294.98, 215.08, 24.62))
}

extension Map3DChanghuaHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChanghuaHSRStationMesh.encoded }
}
