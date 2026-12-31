import Map3DMeshData

/// Decision 2446: the high-speed Hsinchu Station (高鐵新竹站), in place of
/// decision 625's study: the two great curved wings of roof that come down to
/// a white hinge at either end, the tracks open to the sky between them under
/// bare steel trusses, the round glass hall under the platforms and, across
/// the street, the curved white bridge to Taiwan Railway's Liujia
/// (``Map3DLiujiaTRAStation``). Modelled by the local studio on
/// OpenStreetMap's outlines (ways 321663134 and 321663135, the platforms, the
/// bridge) and tracks (ODbL), the open bare-ground heights, photographs and
/// an aerial picture, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.8 --pack`: its feet
/// reach 1.8 m under its street, and the game's ground is 1 m over that.
enum Map3DHsinchuHSRStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-hsinchu", map: "taiwan",
        latitude: 24.8083231, longitude: 121.04001555,
        sink: 2.8,
        palette: [Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground,
                  Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail,
                  Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel],
        // patinaGreen: the halls' upright panes only (paneSky is railings and
        // the escalators' sides). At night the bare steel is lit, not the roofs.
        glass: [6], floodlit: [12],
        source: .packed(Map3DHsinchuHSRStationMesh.self),
        // On rails lower than 11.2 m over its foot its floors would leave
        // the streets under it less than 4.5 m, and it is not drawn.
        station: Map3DStationLandmark(railHeight: 13.6, suppressesPlatforms: .all, keepsBelow: 2.5, minRailHeight: 11.2,
                                      ownsPlatforms: true, middle: (15.825, -24.355), connection: bridge),
        // The long low building beside the tracks, 4 m from the real ones:
        // the game's lie up to 5 m further east.
        replaces: [(42.47, -121.4)],
        size: (125.67, 389.83, 28.94))

    /// The curved bridge: its near end is the high-speed station's concourse
    /// and stays with it, its far end stands at Liujia's, and it climbs
    /// evenly between the two. The feet of its columns and its stair stay on
    /// the street.
    static let bridge = Map3DStationLandmark.Connection(
        landmark: Map3DLiujiaTRAStation.registration.id,
        seam: (-45.8, -72.8, 9.26), otherSeam: (15.765, 50.715, 9.26),
        outline: [(-47.1, -70.4), (-44.6, -75.3), (-34.9, -71.4), (-23, -59.8), (-8.2, -28.2), (-7.3, -23.5), (-24.7, -9.7), (-28.2, -9.7)],
        above: 5.5, easing: ((-22, -33), (-43, -70)), climbs: true)
}

/// Decision 2446: Taiwan Railway's Liujia (臺鐵六家站) beside the high-speed
/// station: a porch on five branching columns, a hall between two white
/// wings with green glass, and its one island platform behind under a roof
/// hung from masts. A landmark of its own, as Songzhu's two are (decision
/// 2312): its rails are 3.6 m under the high-speed station's, and the game
/// draws them 2 m under. From the same model, by the same command with
/// `--centre`.
enum Map3DLiujiaTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-liujia", map: "taiwan",
        latitude: 24.80721355, longitude: 121.03940628,
        sink: 1.8,
        palette: [Map3DPalette.arcade, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.patinaGreen,
                  Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel],
        // patinaGreen: the hall's and the wings' upright panes. At night the
        // window frames and the platform's steel are lit.
        glass: [4], floodlit: [10],
        source: .packed(Map3DLiujiaTRAStationMesh.self),
        station: Map3DStationLandmark(railHeight: 10, suppressesPlatforms: .all, keepsBelow: 2.5, minRailHeight: 7.2,
                                      ownsPlatforms: true),
        size: (38.11, 132.98, 23.89))
}
