import Map3DMeshData

/// The former Marine Police Headquarters (前水警總區總部) on its knoll at
/// Tsim Sha Tsui, decision 2579, of 1884, its whole compound: the main building
/// with an arcade under two storeys of colonnades round a court, the stables, the
/// signal tower, the old fire station of red brick, and the tall arches and the
/// terraces that carry them over Canton Road and the plaza, from the author's own
/// model, its shape measured on the Lands Department's 3D Visualisation Map. Its
/// outlines © OpenStreetMap contributors, relation 2460795 and the ways it is
/// made of, ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --pack`: the model's
/// origin is the middle of its footprint already. It is 3 cm from the house
/// beside it, so the place keeps every digit.
enum Map3DHKOldMarinePoliceHQ {
    static let latitude = 22.295262641609522, longitude = 114.16994101050057

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-old-kowloon-police-hq", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.plaza, Map3DPalette.redBrick,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.water,
        ],
        glass: [9], floodlit: [0],
        source: .packed(Map3DHKOldMarinePoliceHQMesh.self),
        replaces: [(-33.2, 58.37), (-10.57, -48.99), (-16.12, -55.75), (0.87, 22.83), (-10.05, 2.87), (38.81, -36.35), (1.07, -44.01), (39.24, -51.12)],
        keeps: [(-10.764, 82.767)],
        body: [
            (-20.13, -70.68), (-21.97, -70.55), (-28.58, -67.79), (-32.11, -59.43), (-32.2, -59), (-33.87, -50.62),
            (-39.6, -19.53), (-39.91, -17.81), (-52.37, 52.23), (-52.39, 56.59), (-52.39, 62.93), (15.89, 70.67),
            (16.02, 70.68), (17.46, 70.68), (25.91, 70.48), (31.1, 63.74), (49.99, -5.09), (52.38, -16.1),
            (52.39, -17.28), (52.39, -39.94), (52.38, -40.11), (49.67, -56.68), (14.69, -64.46), (-14.23, -70.68),
        ],
        size: (104.78, 141.36, 29.8),
        clearsProps: true)

    /// Four slopes of the knoll that the survey has where the model's own walls and
    /// plinths stand, and its garden terrace, surveyed as a covered footbridge.
    /// The rings follow the walls and run on past them, for the game lays the
    /// survey's grid 0.8 m west and 0.5 m north of where the model was fitted to it.
    static let clearing = Map3DHongKongClearing(slopes: [
        .init(face: 28_113, first: .init(easting: 8_355_020, northing: 8_174_284), rings: [
            [(-42.947, 63.796), (-52.5, 64), (-52.5, 45), (-39.268, 45.117)],
            [(-53.13, 61.478), (-52.5, 45), (-39, 45), (-39.58, 62.653)],
        ]),
        .init(face: 28_199, first: .init(easting: 8_355_219, northing: 8_173_073), rings: [
            [(-28.554, -67.685), (-26.169, -68.515), (-23, -64.4), (-27, -60.9), (-28.528, -61.09)],
            [(-27.881, -66.578), (-23, -64.4), (-27, -60.9), (-29.679, -61.442)],
            [(-27.77, -64.892), (-27, -60.9), (-30.014, -62.083)],
        ]),
        .init(face: 28_208, first: .init(easting: 8_355_240, northing: 8_172_986), rings: [
            [(-28.2, -67.792), (-20.685, -70.492), (-19.5, -67.3), (-24.8, -63.4)],
        ]),
        .init(face: 28_259, first: .init(easting: 8_355_357, northing: 8_174_374), rings: [
            [(23.242, 70.531), (16.018, 70.7), (15.887, 70.69), (9.779, 68.841), (10.3, 68.3), (22.3, 69.4)],
        ]),
    ], bridges: [.init(number: 759, first: .init(easting: 83_551_937, northing: 81_741_696, level: 1_489))])
}
