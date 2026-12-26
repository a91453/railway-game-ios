import Map3DMeshData

/// Decision 2231: the Hong Kong Cultural Centre at Tsim Sha Tsui: its two
/// wings under one roof of rose tiles that falls to a saddle between them
/// and sweeps up to the west and the south, the walls without a window in
/// three shades of tile, the row of slanted buttresses round their foot
/// with a walk through behind them, three upright slits of glass, and the
/// two steps of paving round it. From the studio's model (its outline from
/// OpenStreetMap way 37664345, ODbL 1.0; the heights along its walls from
/// the Lands Department's 3D Visualisation Map, checked on photographs). No
/// writing is on it.
///
/// It takes the place of the open shell decision 791 stood here in
/// ``Map3DHongKongLandmark``. Converted with `glb_to_swift.py --turn 0
/// --raise 3.20`, not `--centre`: the box round it is centred already, and
/// its bearing is in the mesh.
enum Map3DHKCulturalCentre {
    static let latitude = 22.2937031, longitude = 114.1702099

    /// The 64 m corners round it at the promenade's surveyed 4.32 m, with
    /// those the clock tower fixes under its south-western side
    /// (``Map3DHKTSTClockTower/ground``). The four cells round its
    /// south-eastern corner are land: the map's 64 m cells count them as
    /// harbour, and a corner beside a cell of water is not raised.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-cultural-centre", latitude: latitude, longitude: longitude, corners: [
        (-62.1, 41.2, 4.32), (1.9, 41.2, 4.32), (65.9, 41.2, 4.32),
        (65.9, -22.8, 4.32), (129.9, -22.8, 4.32),
        (65.9, -86.8, 4.32), (129.9, -86.8, 4.32),
    ], land: [(98, -55), (98, -119), (162, -55), (162, -119)])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-cultural-centre", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 0, the paving of the promenade, is 3.2 m over the
        // model's foot.
        sink: 3.20,
        palette: [Map3DPalette.terrazzo, Map3DPalette.plaza, Map3DPalette.limestoneWarm, Map3DPalette.redBrick,
                  Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.slateRoofTile,
                  Map3DPalette.signBracket, Map3DPalette.steel, Map3DPalette.arcade],
        glass: [6], floodlit: [2],
        encoded: encoded,
        // The glass hall against its eastern wall is a building of its own.
        keeps: [(83, 0)],
        // The outline of its paving: the clock tower stands inside the box
        // round it, in the bend of its south-western side.
        body: [(-13.13, 61.77), (-12.88, 61.79), (-12.41, 56.01), (41.41, 60.34), (59.23, 37.37), (64.92, 37.83),
               (72.58, -57.61), (20.98, -62.27), (-0.39, -18.84), (-3.25, -13.98), (-6.72, -9.58), (-11.30, -5.24),
               (-17.37, -0.98), (-24.89, 2.91), (-33.65, 5.77), (-69.84, 14.56), (-72.60, 57.49), (-13.17, 62.27)],
        size: (145.19, 124.54, 59.50),
        // The map's street trees keep out of the walk behind the buttresses.
        clearsProps: true)
}

extension Map3DHKCulturalCentre {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKCulturalCentreMesh.encoded }
}
