import Map3DMeshData

/// Tsang Tai Uk (曾大屋) in Sha Tin, Hong Kong, decision 2299: the walled
/// Hakka village of 1874 beside the Tuen Ma Line, its four corner towers
/// with their wok-handle gables, the three arched gates on the forecourt,
/// the halls in three rows and the ranges of houses round them. From the
/// author's studio's model, its outline and place © OpenStreetMap
/// contributors, ODbL 1.0, its heights and proportions checked against the
/// Lands Department's 3D Visualisation Map. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 11 --centre`: the
/// studio's origin is 22.3738171, 114.1905784; it is registered at the
/// middle of its footprint, 1.16 m east and 1.87 m south of that.
enum Map3DHKTsangTaiUk {
    static let latitude = 22.3738003015, longitude = 114.1905896672

    /// The 64 m corners round it, for the foot of the hill to be where it
    /// is. The village lies 2.65 m over the datum with the streets before it
    /// at 2.6 m and the road up the hill behind it at 13 to 14 m (the street
    /// levels surveyed there); the terrain file's coarse grid smears the
    /// slope across it, the scene's levelling lays that another 3 m higher,
    /// and buying the Tuen Ma Line 109 m to the north brought it down again.
    /// The northern row is as the file has it, where the line's cells hold
    /// it.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-tsang-tai-uk", latitude: latitude, longitude: longitude, corners: [
        (-112.3, 86.1, 10), (-48.3, 86.1, 8), (15.7, 86.1, 9), (79.7, 86.1, 9),
        (-112.3, 22.1, 13), (-48.3, 22.1, 2.5), (15.7, 22.1, 1.5), (79.7, 22.1, 4),
        (-112.3, -41.9, 13), (-48.3, -41.9, 11), (15.7, -41.9, 11), (79.7, -41.9, 15),
        (-112.3, -105.9, 13), (-48.3, -105.9, 20), (15.7, -105.9, 42), (79.7, -105.9, 58),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tsang-tai-uk", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // Its foot 8.35 m under the datum whatever the ground at its middle,
        // so that the studio's 0, 11 m over it, is at the surveyed 2.65 m.
        baseHeight: 8, sink: 16.35,
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.portal, Map3DPalette.cityRoof,
            Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.paved, Map3DPalette.ballast, Map3DPalette.arcade,
            Map3DPalette.trunk, Map3DPalette.playerRim, Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.limestoneWarm,
        ],
        floodlit: [6, 13, 14],
        source: .packed(Map3DHKTsangTaiUkMesh.self),
        // The houses beside its walls, some of them 10 cm off.
        keeps: [
            (-47.9, 17.8), (-58.9, 8.5), (45.3, 37.2), (44.7, 27.1), (47.2, 24.1), (48.4, 20.7), (49.6, 17.4),
            (49.0, 13.7), (50.2, 10.3), (53.9, -0.9), (56.1, -4.1), (57.1, -7.8), (63.3, -14.2), (57.0, -11.8),
            (59.1, -15.4), (54.5, -18.1), (33.8, -22.8), (25.8, -20.5), (-35.3, -41.6), (-34.2, -45.1), (-37.2, -46.6)
        ],
        size: (106.84, 79.38, 23.97),
        terraces: terraces,
        clearsProps: true)

    /// Its courts, for the hill over them to be cut away: metres east and
    /// north of its middle, level with the paving.
    static let terraces: [Map3DLandmarkTerrace] = [
        court([(21.72, -18.85), (22.44, -21.37), (-31.18, -36.69)]),
        court([(-31.18, -36.69), (-30.98, -37.39), (-39.03, -39.69)]),
        court([(-39.03, -39.69), (-41.49, -31.08), (-41.00, -30.94)]),
        court([(-50.18, 1.19), (-51.30, 0.87), (-53.42, 8.29)]),
        court([(30.50, 34.16), (-40.87, 19.75), (28.92, 39.69)], open: [1, 2]),
        court([(40.37, 27.97), (38.83, 36.54), (41.21, 28.21)]),
        court([(49.63, -4.44), (50.96, -4.06), (53.42, -12.67)]),
        court([(53.42, -12.67), (44.95, -15.09), (44.91, -14.95)]),
        court([(44.91, -14.95), (35.04, -17.77), (34.70, -16.58)]),
        court([(34.70, -16.58), (28.12, -18.46), (27.74, -17.13)]),
        court([(-31.18, -36.69), (-39.03, -39.69), (-41.00, -30.94)]),
        court([(-50.18, 1.19), (-53.42, 8.29), (-38.79, 12.47)], open: [1]),
        court([(-40.87, 19.75), (30.50, 34.16), (-38.79, 12.47)], open: [2]),
        court([(38.83, 36.54), (40.37, 27.97), (30.50, 34.16)], open: [2]),
        court([(49.63, -4.44), (53.42, -12.67), (44.91, -14.95)]),
        court([(49.63, -4.44), (27.74, -17.13), (40.37, 27.97)]),
        court([(-38.79, 12.47), (-31.18, -36.69), (-41.00, -30.94)]),
        court([(-41.00, -30.94), (-50.18, 1.19), (-38.79, 12.47)]),
        court([(27.74, -17.13), (30.50, 34.16), (40.37, 27.97)]),
        court([(34.70, -16.58), (49.63, -4.44), (44.91, -14.95)]),
        court([(-31.18, -36.69), (-38.79, 12.47), (21.72, -18.85)]),
        court([(21.72, -18.85), (-38.79, 12.47), (30.50, 34.16)]),
        court([(27.74, -17.13), (49.63, -4.44), (34.70, -16.58)]),
        court([(30.50, 34.16), (27.74, -17.13), (21.72, -18.85)]),
    ]

    private static func court(_ ring: [(x: Float, y: Float)], open: Set<Int> = []) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, 11.32) }, open: open)
    }
}
