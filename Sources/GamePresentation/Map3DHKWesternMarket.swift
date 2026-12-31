import Map3DMeshData

/// Western Market (西港城) in Sheung Wan, Hong Kong, decision 2414, the north
/// block of the market of 1906: red brick with white bands, a square tower at
/// each corner, great arches at both ends and the long lantern on its tiled
/// roof, from the author's studio's model. Its outline and place ©
/// OpenStreetMap contributors, ODbL 1.0; its heights and proportions checked
/// against the 3D Visualisation Map, Lands Department, Government of the Hong
/// Kong SAR; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.8 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKWesternMarket {
    static let latitude = 22.287303713580066, longitude = 114.15037433245497

    /// The 64 m corners under it, as the map levels them with no track by,
    /// but for the one north of it, a metre too high there. They stay with
    /// the Island Line in its tunnel to the south: the ground of its cells
    /// would be 2.4 m over the floor at one end and 1.4 m under it at the
    /// other.
    static let ground = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-western-market", latitude: latitude, longitude: longitude, corners: [
            (-68, 49.21, 6.7), (-4, 49.21, 7), (-68, -14.79, 6.8), (-4, -14.79, 6.7), (60, -14.79, 6.7), (-4, -78.79, 7.1), (60, -78.79, 6.8),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-western-market", map: OverseasMap.hongKong.packFolder, latitude: latitude, longitude: longitude,
        sink: 1.8,
        palette: [
            Map3DPalette.arcade, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo,
        ],
        // Lit at night (decision 2242): the stone bands, sills and parapets,
        // and the windows. Not the brick, which light turns yellow.
        glass: [4], floodlit: [2],
        source: .packed(Map3DHKWesternMarketMesh.self),
        // Its neighbours either side, close by its walls.
        keeps: [(-28.41, 17.91), (-8.96, -29.61)],
        body: [(6.071, -27.216), (7.099, -23.608), (7.739, -21.208), (17.609, 16.653), (18.446, 20.361), (2.358, 24.809), (1.798, 24.959), (-4.202, 26.559), (-5.402, 26.879), (-5.852, 26.999), (-6.711, 27.216), (-17.519, -10.612), (-18.44, -14.066), (-18.279, -20.723), (6.042, -27.209)],
        size: (36.82, 54.36, 21.82),
        clearsProps: true)
}
