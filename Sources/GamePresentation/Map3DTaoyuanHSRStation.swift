import Map3DMeshData

/// Decision 2248: High Speed Rail Taoyuan Station (高鐵桃園站) and the Airport
/// MRT's A18 station (機場捷運 A18 高鐵桃園站) beside it, in Zhongli, Taoyuan,
/// in place of decision 625's study: the high-speed station's glass hall
/// behind its two rows of twenty-five white columns, the solar panels and
/// three rows of skylights on its silver roof, the low brick wings, the
/// four corners' bus shelters and the plaza's curled steel sculpture; and
/// A18 on its viaduct, its slanted dark roof with the white band of
/// skylights down the middle, the concourse under the tracks, the passages
/// over the road, the stairs and the glass lift tower. The high-speed line's
/// platforms are under the ground and not modelled. Modelled by the local
/// studio on OpenStreetMap's outlines (ways 23547222 and 560119012) and
/// tracks (ODbL), the Ministry of the Interior's heights and photographs,
/// with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --centre --raise 0.98
/// --deeper-bases=-0.18:0.8` (``encoded``, ``airportMRTEncoded``): each
/// half round its own middle, its feet 0.8 m deeper than the studio's, for
/// the slope between the two.
///
/// The game lays the Airport MRT lower than A18's real rails, 15.4 m up, and
/// presses a station landmark down onto the rails it draws. In one piece the
/// hall was pressed with it, so the two are landmarks of their own: the hall
/// keeps its height, A18 goes with its rails.
enum Map3DTaoyuanHSRStation {
    /// The high-speed station: its hall, wings, bus shelters and plaza.
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-taoyuan", map: "taiwan",
        latitude: 25.01301027, longitude: 121.21485519,
        sink: 2.21,
        palette: [Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.cityRoof,
                  Map3DPalette.bridge, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.tunnelLining,
                  Map3DPalette.paneSky, Map3DPalette.heritageBrick, Map3DPalette.roof],
        // paneSky: upright panes only. Floodlit: the white columns, and the
        // rims of the main roof, its skylights and the bus shelters.
        glass: [8], floodlit: [1, 4],
        encoded: encoded,
        station: Map3DStationLandmark(maxShift: 0, ownsPlatforms: true),
        size: (218.72, 230.06, 13.66))

    /// The Airport MRT's A18, its side platforms on the viaduct and the
    /// passages to it over the road.
    static let airportMRT = Map3DLandmarkRegistration(
        id: "tw-station-a18-taoyuan-hsr", map: "taiwan",
        latitude: 25.01376268, longitude: 121.21419506,
        sink: 1.33,
        palette: [Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.cityRoof,
                  Map3DPalette.bridge, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.tunnelLining,
                  Map3DPalette.paneSky, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paved],
        // Floodlit: the white skylights along the roof and the white struts
        // under it.
        glass: [8], floodlit: [1],
        encoded: airportMRTEncoded,
        // The foot of the columns keeps its height. Up to the concourse's
        // floor (8.7) the trackbed was pressed into the trains' room.
        // The game's second track runs through the inner edge of the
        // south-eastern platform: none of it is left between the two.
        station: Map3DStationLandmark(railHeight: 16.38, suppressesPlatforms: .all, keepsBelow: 5, maxShift: 0, ownsPlatforms: true,
                                      clearsBetweenTracks: true),
        // The building at the northern stairs, not the station's.
        keeps: [(-54.80, 34.29)],
        size: (145.23, 154.32, 25.70))
}

extension Map3DTaoyuanHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaoyuanHSRStationMesh.encoded }
    static var airportMRTEncoded: [String: String] { Map3DMeshData.Map3DTaoyuanHSRStationA18Mesh.encoded }
}
