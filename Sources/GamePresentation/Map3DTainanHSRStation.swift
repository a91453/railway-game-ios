import Map3DMeshData

/// Decision 2273: the high-speed Tainan Station (高鐵臺南站) and TRA's
/// Shalun Station (臺鐵沙崙站) beside it, in Gueiren, Tainan, in place of
/// decision 625's study: the high-speed station's hall with its two long
/// skylights, the oval light well and the steep metal slope down to the
/// street on its east, the two long roofs over the side platforms on their
/// viaduct, and the passage south under its curved roof; and Shalun's
/// lopsided grey roof over its one island platform. Modelled by the local
/// studio on OpenStreetMap's outlines (relation 9351022, ways 266850895 and
/// 316034163) and tracks (ODbL), the Ministry of the Interior's heights,
/// photographs and an aerial picture, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.20`: their feet
/// reach 1.2 m under the street.
///
/// The real rails are 12.5 m over the street at the high-speed station and
/// 8 m at Shalun. A station is put on the rails drawn under it, so the two
/// are landmarks of their own and each goes with its own line. The two
/// lines are near enough for Shalun to reach the high-speed rails too, and
/// it reads none over 11.3 m (``Map3DStationLandmark/maxRailAboveGround``,
/// from its foot): the game draws Shalun's between 8 m and 10.85 m, and the
/// high-speed station's at 12.5 m (decision 2254).
enum Map3DTainanHSRStation {
    /// The high-speed station: its hall, platforms and viaduct, the
    /// passages over to Shalun and the bus shelters round the hall. Its
    /// origin is the study's, between the two stations; the middle of its
    /// footprint is off it.
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-tainan", map: "taiwan",
        latitude: 22.92464555, longitude: 120.28626105,
        baseHeight: 24, sink: 1.2,
        palette: [Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.paneSky,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.bridge, Map3DPalette.platform, Map3DPalette.slatGold],
        // paneSky: upright panes only.
        glass: [4], floodlit: [7],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 13.7, suppressesPlatforms: .all, keepsBelow: 2.5, maxShift: 0, ownsPlatforms: true,
                                      middle: (-9.75, 28.27)),
        size: (214.81, 323.68, 22.34))

    /// Shalun: its building across the end of the line, its island platform
    /// and its viaduct.
    static let shalun = Map3DLandmarkRegistration(
        id: "tw-station-shalun", map: "taiwan",
        latitude: 22.92357960, longitude: 120.28647076,
        baseHeight: 24, sink: 1.2,
        palette: [Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.paneSky,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.platform, Map3DPalette.slatGold, Map3DPalette.canopy],
        glass: [4], floodlit: [6],
        encoded: shalunEncoded,
        station: Map3DStationLandmark(railHeight: 9.2, suppressesPlatforms: .all, keepsBelow: 1.2, maxRailAboveGround: 12.5, maxShift: 0,
                                      ownsPlatforms: true),
        size: (90.46, 156.25, 19.26))
}

extension Map3DTainanHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTainanHSRStationMesh.encoded }
    static var shalunEncoded: [String: String] { Map3DMeshData.Map3DShalunStationMesh.encoded }
}
