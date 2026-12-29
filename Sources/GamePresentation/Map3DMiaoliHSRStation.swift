import Map3DMeshData

/// Decision 2290: the high-speed Miaoli Station (高鐵苗栗站) in Houlong, in
/// place of decision 929's model: its hall under the wide white sun louvres
/// that run round three sides of it, on nineteen white columns that taper to
/// both ends, the two high roofs over the platforms with the tracks open to
/// the sky between them, the platforms' long canopies on their viaduct, and
/// the bus shelter beside it. Modelled by the local studio on
/// OpenStreetMap's outline (way 393303365) and tracks (ODbL), the Ministry
/// of the Interior's heights, photographs and an aerial picture, with no
/// lettering, and written here by `tools/landmarks/glb_to_swift.py --turn 0
/// --raise 4.1`: the ground falls three metres under it, and its feet reach
/// 4.1 m under the street.
///
/// The real rails are 12.4 m over the street (decision 2254). The line is
/// laid over the real tracks here (``HighSpeedStationTracks``).
enum Map3DMiaoliHSRStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-miaoli", map: "taiwan",
        latitude: 24.605436, longitude: 120.825565,
        sink: 4.1,
        palette: [Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown,
                  Map3DPalette.ground, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved,
                  Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.roof, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo],
        // paneSky: upright panes only. Lit at night: the platforms' columns
        // and parapets, and the granite piers of the two fronts. (The white
        // columns and louvres share their colour with the roofs, which stay
        // dark.)
        glass: [7], floodlit: [16, 17],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 16.5, suppressesPlatforms: .elevated, keepsBelow: 4.5, minRailHeight: 9.9, maxShift: 0.5,
                                      ownsPlatforms: true, middle: (-7.1, 3.41)),
        size: (304.27, 169.90, 29.81))
}

extension Map3DMiaoliHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiaoliHSRStationMesh.encoded }
}
