import Map3DMeshData

/// Murray House (美利樓) on the waterfront of Stanley, Hong Kong, decision
/// 2519: the stone barracks of 1846, taken down in Central and built again
/// here in 2000, its two storeys of colonnades over an arcade, the double
/// stairs to the sea and eight chimneys on the tiled roof, from the author's
/// studio's model, its shape checked against the Lands Department's 3D
/// Visualisation Map. Its outline © OpenStreetMap contributors, way 96843417,
/// ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.22 --centre --pack`:
/// the studio's origin is the middle of its ridge, 1.6 m west of the middle
/// of its plan with the stairs, and the place moves with it.
enum Map3DHKMurrayHouse {
    static let latitude = 22.218085677694585, longitude = 114.20976566309798

    /// The quay it stands on, level, 7.12 m over the datum.
    static let ground = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-murray-house", latitude: latitude, longitude: longitude, corners: [])
        ground.level = (7.12, [
            (9.89, 5.09), (9.88, 4.97), (10.05, 4.95), (10.86, 14.27), (13.69, 14.02), (12.88, 4.74),
            (14.86, 4.57), (13.82, -7.16), (11.76, -6.98), (10.95, -16.19), (8.12, -15.95), (8.93, -6.66),
            (8.84, -6.65), (8.81, -7), (8.21, -6.94), (5.96, -32.11), (-14.85, -30.23), (-9.31, 32.11),
            (11.43, 30.42), (9.24, 5.15),
        ])
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-murray-house", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 1.31,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.rail,
            Map3DPalette.redBrick, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo, Map3DPalette.trunk,
        ],
        // Its windows between the columns, and the columns themselves.
        glass: [4], floodlit: [8],
        source: .packed(Map3DHKMurrayHouseMesh.self),
        // The shed by its west side, under the footbridge.
        keeps: [(-13.7, 17.3)],
        // Its own outline: the footbridge to the pier meets its west side.
        body: [
            (5.93, -32.08), (-14.82, -30.2), (-9.28, 32.08), (11.4, 30.39), (13.66, 13.99), (14.83, 4.54),
            (13.79, -7.13),
        ],
        size: (29.65, 64.16, 20.68),
        clearsProps: true)
}
