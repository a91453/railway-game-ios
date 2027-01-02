import Map3DMeshData

/// King's College (英皇書院) on Bonham Road, decision 2571, of 1926: four wings of
/// red brick round a court, two storeys of white colonnades over round arches
/// towards its garden, and a curved porch of paired columns at the corner of
/// Western Street, from the author's own model, its shape checked against the
/// Lands Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 181770892, ODbL 1.0; its fronts from photographs. No
/// writing or badge is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --centre --wide-roofs-as
/// terrazzo:limestoneWarm:1 --pack`: after dark its columns and cornices are
/// lit, and the floors of its galleries, in the same stone, stay dark. The
/// model's origin is the threshold of its porch; the middle of its plan is
/// 25.21 m west and 30.01 m north of it, and the place, the body, the houses
/// and the terraces move with it. It is 1.7 cm from the pavement, so the place
/// keeps every digit.
enum Map3DHKKingsCollege {
    static let latitude = 22.28447318016372, longitude = 114.14028007696778

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kings-college", map: "hongkong", latitude: latitude, longitude: longitude,
        // 16.9 under the ground at the model's own origin, the porch's threshold;
        // here, 39 m away down the hillside, the ground is 5.28 m lower, and it
        // stands as high as there.
        sink: 11.62,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.roof, Map3DPalette.steel,
            Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.trunk,
        ],
        glass: [5], floodlit: [10],
        source: .packed(Map3DHKKingsCollegeMesh.self),
        // Itself and the two small blocks at its north-east corner.
        replaces: [(1.64, -3.46), (19.94, 34.58), (31.88, 25.72)],
        // The houses to its west, and those behind it.
        keeps: [(-39.39, -19.88), (-46.71, -8.24), (-49.71, 6.31), (5.69, 66.69), (31.18, 34.32)],
        body: [
            (-31.41, 20.42), (-31.1, 26.16), (-19.31, 25.53), (-17.92, 27.64), (-14.72, 37.55), (14.82, 36.34), (23.44, 33.86),
            (29.3, 33.54), (29.5, 33.1), (29.77, 32.95), (30.04, 31.96), (30.68, 31.78), (34.03, 25.81), (33.99, 25.06),
            (34.15, 25.05), (32.72, -1.56), (32.56, -1.55), (31.88, -14.2), (32.04, -14.21), (31.56, -23.03), (31.28, -23.02),
            (29.53, -24.61), (28.93, -26.51), (27.99, -28.27), (27.62, -28.02), (26.43, -29.53), (26.21, -29.33),
            (24.83, -30.57), (23.23, -31.54), (23.38, -31.83), (21.6, -32.54), (20.58, -32.76), (17.94, -35.16),
            (17.93, -35.41), (17.3, -35.72), (8.88, -35.27), (8.89, -35.04), (-1.11, -36.67), (-1.12, -36.84), (-2.06, -37.54),
            (-4.06, -37.44), (-4.92, -36.64), (-4.91, -36.49), (-14.46, -33.95), (-14.47, -34.18), (-22.74, -33.74),
            (-23.42, -33.42), (-23.4, -33.08), (-26.75, -29.04), (-33.55, -28.67), (-34.14, -28.39), (-33.33, -13.36),
            (-33.03, -13.38), (-32.09, 4.04), (-32.77, 4.08), (-31.89, 20.44),
        ],
        size: (68.29, 75.09, 33.4),
        // Cut into the hill: its court, its garden on Bonham Road and the lawn there.
        terraces: [
            Map3DLandmarkTerrace([(-25.421, -15.657, 9), (14.521, -17.806, 9), (17.064, 29.456, 9), (-15.04, 31.183, 9), (-23.602, 18.164, 9)], surface: .stone),
            Map3DLandmarkTerrace([(-14.678, -24.447, 11.05), (-15.167, -33.534, 11.05), (-13.272, -37.391, 11.05), (7.398, -38.503, 11.05), (9.602, -34.766, 11.05), (10.086, -25.779, 11.05)], surface: .stone),
            Map3DLandmarkTerrace([(-7.504, -28.839, 11.15), (-7.767, -33.732, 11.15), (2.218, -34.269, 11.15), (2.482, -29.376, 11.15)], surface: .lawn),
        ],
        clearsProps: true)
}
