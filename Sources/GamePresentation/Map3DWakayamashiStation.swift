import Map3DMeshData

/// Decision 2121: Wakayamashi Station (南海 和歌山市駅), the end of Nankai's
/// Main Line in Wakayama on Kansai's map, with the complex built over its
/// entrance: the three-storey shops with a car park on their roof, the open
/// entrance hall under its deep canopy, the twelve-storey hotel tower, the
/// library with its planted terraces, and behind them the ticket hall, the
/// footbridge and three platforms with their canopies. Modelled by the local
/// studio on OpenStreetMap's outlines and tracks (ODbL), the Geospatial
/// Information Authority of Japan's heights and photographs, its signs plain
/// panels with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.0 --centre`
/// (``encoded``): its feet reach 3 m under the plaza before it.
enum Map3DWakayamashiStation {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-wakayamashi", map: "kansai",
        // The middle of the model's footprint: 26.85 m west and 16.83 m
        // north, in the game's metres, of the studio's origin
        // (34.2363901, 135.1668646).
        latitude: 34.2365426, longitude: 135.1665703,
        // Its plaza 0.35 m over the ground at its middle: the map's ground
        // is 1 m higher under its western end, and with the studio's 2.82
        // the ends of its platforms there would be under it.
        sink: 2.65,
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.concrete,
                  Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.paneSky, Map3DPalette.paved,
                  Map3DPalette.platform, Map3DPalette.playerRoof, Map3DPalette.portal, Map3DPalette.shutterGrey,
                  Map3DPalette.signBracket, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
                  Map3DPalette.trunk],
        // paneSky: upright panes only.
        glass: [6],
        encoded: encoded,
        // On its plaza, not set on the rails, and not moved off its survey.
        // The game lays five tracks 6 m apart where the real Main Line has
        // three round one platform: that platform makes way for them and
        // the game's own stand between them, or two of the five would have
        // none to stop at. The model's other two, on the side of JR's line
        // (not on sale), stay.
        station: Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .none, maxShift: 0),
        // The office block beside its western corner (OpenStreetMap's way
        // 475642327), which it does not stand on.
        keeps: [(east: -44.0, north: -77.6)],
        size: (219.95, 156.42, 52.60))
}

extension Map3DWakayamashiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DWakayamashiStationMesh.encoded }
}
